// SPDX-License-Identifier: MIT
// Phase-V live I2S ANC control/monitoring tool.
//
// Unlike phase3_replay_test.c/phase4_closed_loop_test.c, there is no
// input-vector file to replay and no bit-exact reference to compare
// against here -- the acoustic secondary path is not deterministic. This
// is a control/monitoring tool exercising the register-level bring-up
// sequence from docs/zu15mini_fl1010_pmod_i2s2_connection_plan.md section
// 12, not a vector-replay-and-compare tool. Every subcommand corresponds
// directly to one step of that bring-up procedure.
//
// Identification uses a seeded RTL probe and exports the learned effective
// path. See docs/phase5_synthetic_verification_plan.md for reproducible tests.
//
// Like phase3_replay_test.c, this program maps the FxLMS control
// registers (and, for `record`, the AXI DMA + reserved DDR buffer) through
// UIO.

#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#define CTRL_MAP 0x10000u
#define DMA_MAP  0x10000u
#define DMA_MAX_BTT 0x3fffu
#define FRAME_BYTES 8u
#define CHUNK_FRAMES 1u /* live stream packets contain exactly one frame */

#define CTRL_DMA_RESET          0x08u
#define CTRL_REPLAY_ENABLE      0x0cu
#define CTRL_COEF_ADDR          0x14u
#define CTRL_COEF_DATA          0x18u
#define CTRL_MODE               0x24u
#define CTRL_AUDIO_ENABLE       0x28u
#define CTRL_AUDIO_STATUS       0x2cu
#define CTRL_AUDIO_CTRL         0x30u
#define CTRL_OUTPUT_GAIN        0x34u
#define CTRL_OUTPUT_CTRL        0x38u
#define CTRL_LIMITER_THRESHOLD  0x3cu
#define CTRL_RECORD_ENABLE      0x40u
#define CTRL_ADC_FRAME_COUNT    0x44u
#define CTRL_DAC_FRAME_COUNT    0x48u
#define CTRL_SATURATION_COUNT   0x4cu
#define CTRL_CAPTURE_DROP_COUNT 0x50u
#define CTRL_ADC_PEAK           0x54u
#define CTRL_DAC_PEAK           0x58u

#define CTRL_ID_ENABLE 0x5cu
#define CTRL_ID_COMPLETED 0x60u
#define CTRL_SHAT_READ_ADDR 0x64u
#define CTRL_SHAT_READ_DATA 0x68u
#define CTRL_WATCHDOG_CYCLES 0x6cu
#define CTRL_HEARTBEAT 0x70u
#define CTRL_LIVE_FAULTS 0x74u
#define MODE_LIVE 2u

#define MM2S_CR 0x00u
#define MM2S_SR 0x04u
#define MM2S_SA 0x18u
#define MM2S_LEN 0x28u
#define S2MM_CR 0x30u
#define S2MM_SR 0x34u
#define S2MM_DA 0x48u
#define S2MM_LEN 0x58u
#define RUN 1u
#define RESET 4u
#define IDLE 2u
#define ERR 0x770u

static volatile uint32_t *ctrl;
static volatile uint32_t *dma;
static inline uint32_t ctrl_rr(unsigned o) { return ctrl[o / 4]; }
static inline void ctrl_rw(unsigned o, uint32_t v) { ctrl[o / 4] = v; __sync_synchronize(); }
static inline uint32_t dma_rr(unsigned o) { return dma[o / 4]; }
static inline void dma_rw(unsigned o, uint32_t v) { dma[o / 4] = v; __sync_synchronize(); }
static uint64_t now_ns(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (uint64_t)t.tv_sec * 1000000000ull + t.tv_nsec; }
static void sleep_ms(unsigned ms) { struct timespec t = {.tv_sec = ms / 1000, .tv_nsec = (long)(ms % 1000) * 1000000L}; nanosleep(&t, NULL); }

static int32_t sext24(uint32_t v) { v &= 0xffffffu; return (v & 0x800000u) ? (int32_t)(v | 0xff000000u) : (int32_t)v; }

static void safe_stop(void) {
    if (ctrl && ctrl != MAP_FAILED) {
        ctrl_rw(CTRL_OUTPUT_CTRL,1);
        ctrl_rw(CTRL_REPLAY_ENABLE,0);
        ctrl_rw(CTRL_RECORD_ENABLE,0);
    }
}
static volatile sig_atomic_t g_stop;
static void on_sigint(int sig) { (void)sig; g_stop = 1; }

// S2MM-only drain: unlike phase3_replay_test.c/phase4_closed_loop_test.c
// (which pace a real input stream, so both channels genuinely run
// together), Phase 5 live mode ties dma_mm2s_tready permanently low in
// fpga_top.sv's router (there is no MM2S consumer -- audio is paced by
// LRCLK, not DMA, see fxlms_live_stream.sv). Arming MM2S here would just
// wait forever for a tready that never comes, so cmd_record only ever
// touches S2MM.
static int s2mm_drain(uint64_t dst, size_t len, unsigned timeout_ms) {
    uint64_t deadline = now_ns() + (uint64_t)timeout_ms * 1000000ull;
    dma_rw(S2MM_CR, RESET); while (dma_rr(S2MM_CR) & RESET) if (now_ns() >= deadline) return -1;
    dma_rw(S2MM_SR, 0x7000u);
    dma_rw(S2MM_CR, RUN); dma_rw(S2MM_DA, (uint32_t)dst); dma_rw(S2MM_LEN, (uint32_t)len);
    while (now_ns() < deadline) {
        uint32_t b = dma_rr(S2MM_SR);
        if (b & ERR) { fprintf(stderr, "DMA error S2MM=%08x\n", b); return -1; }
        if (b & IDLE) return dma_rr(S2MM_LEN) == len ? 0 : -1;
    }
    fprintf(stderr, "S2MM drain timeout S2MM=%08x\n", dma_rr(S2MM_SR));
    return -1;
}

static int open_ctrl(const char *ctrl_uio) {
    int fd = open(ctrl_uio, O_RDWR | O_SYNC);
    if (fd < 0) { perror(ctrl_uio); return -1; }
    ctrl = mmap(NULL, CTRL_MAP, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (ctrl == MAP_FAILED) { perror("ctrl mmap"); return -1; }
    return fd;
}

// The core and all three stream wrappers only reset on dma_resetn, which
// is otherwise only asserted at bitstream load -- see
// sw/README_phase3_replay.md. Pulse it before every run, same as
// phase3_replay_test.c/phase4_closed_loop_test.c.
static void pulse_dma_reset(void) {
    ctrl_rw(CTRL_DMA_RESET, 1);
    { uint64_t until = now_ns() + 10000; while (now_ns() < until) ctrl_rr(CTRL_DMA_RESET); }
    ctrl_rw(CTRL_DMA_RESET, 0);
    { uint64_t until = now_ns() + 10000; while (now_ns() < until) ctrl_rr(CTRL_DMA_RESET); }
}

static int read_hex24_lines(const char *path, uint32_t **out, size_t *count) {
    FILE *f = fopen(path, "r");
    if (!f) { perror(path); return -1; }
    size_t cap = 4096, n = 0;
    uint32_t *buf = malloc(cap * sizeof *buf);
    if (!buf) { fclose(f); return -1; }
    unsigned long v;
    while (fscanf(f, "%lx", &v) == 1) {
        if (n == cap) { cap *= 2; buf = realloc(buf, cap * sizeof *buf); if (!buf) { fclose(f); return -1; } }
        buf[n++] = (uint32_t)(v & 0xffffffu);
    }
    fclose(f);
    *out = buf; *count = n;
    return 0;
}

static int load_shat(const char *shat_path) {
    uint32_t *shat; size_t shat_n;
    if (read_hex24_lines(shat_path, &shat, &shat_n)) return -1;
    ctrl_rw(CTRL_COEF_ADDR, 0);
    for (size_t i = 0; i < shat_n; i++) ctrl_rw(CTRL_COEF_DATA, shat[i]);
    uint32_t after = ctrl_rr(CTRL_COEF_ADDR);
    free(shat);
    if (after != shat_n) {
        fprintf(stderr, "shat load readback mismatch: wrote %zu, counter=%u\n", shat_n, after);
        return -1;
    }
    printf("Loaded %zu shat coefficients\n", shat_n);
    return 0;
}

// docs/zu15mini_fl1010_pmod_i2s2_connection_plan.md section 12.2: bring up
// the clock domain in isolation and confirm lock before anything else.
static int cmd_clock_check(unsigned timeout_ms) {
    ctrl_rw(CTRL_AUDIO_ENABLE, 1);
    uint64_t deadline = now_ns() + (uint64_t)timeout_ms * 1000000ull;
    while (now_ns() < deadline) {
        if (ctrl_rr(CTRL_AUDIO_STATUS) & 0x1u) {
            printf("CLOCK_CHECK: PASS (audio_clk_locked)\n");
            return 0;
        }
        sleep_ms(10);
    }
    printf("CLOCK_CHECK: FAIL (timeout waiting for audio_clk_locked)\n");
    return 1;
}

// docs/zu15mini_fl1010_pmod_i2s2_connection_plan.md section 12.3/12.4/12.6:
// with no raw tone-generator bypass available (see the file header
// comment), this is the closest available substitute -- run with the DAC
// muted, watch ADC_PEAK/DAC_PEAK and the fault-status bits update, without
// committing to unmuted output.
static int cmd_monitor(const char *shat_path, unsigned seconds) {
    ctrl_rw(CTRL_REPLAY_ENABLE, 0);
    pulse_dma_reset();
    ctrl_rw(CTRL_ID_ENABLE, 0);
    if (shat_path && load_shat(shat_path)) return 1;
    ctrl_rw(CTRL_AUDIO_ENABLE, 1);
    { uint64_t deadline = now_ns() + 2000000000ull;
      while (!(ctrl_rr(CTRL_AUDIO_STATUS) & 0x1u)) {
          if (now_ns() >= deadline) { fprintf(stderr, "audio_clk never locked\n"); return 1; }
          sleep_ms(10);
      }
    }
    ctrl_rw(CTRL_OUTPUT_GAIN, 0);
    ctrl_rw(CTRL_OUTPUT_CTRL, 0x00000101u); // mute=1, ramp_step=1
    ctrl_rw(CTRL_MODE, MODE_LIVE);
    ctrl_rw(CTRL_WATCHDOG_CYCLES, 160000000u);
    ctrl_rw(CTRL_HEARTBEAT, 1);
    ctrl_rw(CTRL_REPLAY_ENABLE, 1);

    signal(SIGINT, on_sigint);
    printf("Monitoring (DAC muted) -- Ctrl-C to stop early\n");
    uint64_t until = now_ns() + (uint64_t)seconds * 1000000000ull;
    while (!g_stop && now_ns() < until) {
        ctrl_rw(CTRL_HEARTBEAT, 1);
        uint32_t status = ctrl_rr(CTRL_AUDIO_STATUS);
        printf("adc_peak=%6d dac_peak=%6d adc_frames=%u sat=%u drops=%u status=0x%02x\n",
               sext24(ctrl_rr(CTRL_ADC_PEAK)), sext24(ctrl_rr(CTRL_DAC_PEAK)),
               ctrl_rr(CTRL_ADC_FRAME_COUNT), ctrl_rr(CTRL_SATURATION_COUNT),
               ctrl_rr(CTRL_CAPTURE_DROP_COUNT), status);
        if (status & 0x1eu) fprintf(stderr, "WARNING: FIFO fault bits set (status=0x%02x)\n", status);
        sleep(1);
    }
    ctrl_rw(CTRL_REPLAY_ENABLE, 0);
    return 0;
}

// Drains the optional recording tap to a raw file of signed 32-bit
// {e[n], y[n]} pairs (native endianness), reusing the chunked-transfer
// idiom from phase3_replay_test.c/phase4_closed_loop_test.c, but for
// draining only -- there is no MM2S side to arm in this mode, since Phase
// 5 is not DMA-paced for input (see fxlms_live_stream.sv).
static int cmd_record(const char *shat_path, const char *out_path, unsigned seconds,
                       const char *dma_uio, const char *buf_uio, const char *buf_sysfs) {
    ctrl_rw(CTRL_REPLAY_ENABLE, 0);
    pulse_dma_reset();
    ctrl_rw(CTRL_ID_ENABLE, 0);
    if (shat_path && load_shat(shat_path)) return 1;
    ctrl_rw(CTRL_AUDIO_ENABLE, 1);
    { uint64_t deadline = now_ns() + 2000000000ull;
      while (!(ctrl_rr(CTRL_AUDIO_STATUS) & 0x1u)) {
          if (now_ns() >= deadline) { fprintf(stderr, "audio_clk never locked\n"); return 1; }
          sleep_ms(10);
      }
    }
    ctrl_rw(CTRL_MODE, MODE_LIVE);
    ctrl_rw(CTRL_WATCHDOG_CYCLES, 160000000u);
    ctrl_rw(CTRL_HEARTBEAT, 1);
    ctrl_rw(CTRL_REPLAY_ENABLE, 1);
    ctrl_rw(CTRL_RECORD_ENABLE, 1);

    int ufd = open(dma_uio, O_RDWR | O_SYNC), bfd = open(buf_uio, O_RDWR | O_SYNC);
    if (ufd < 0 || bfd < 0) { perror("DMA/buffer UIO open"); return 1; }
    dma = mmap(NULL, DMA_MAP, PROT_READ | PROT_WRITE, MAP_SHARED, ufd, 0);

    char path[512]; uint64_t phys, map_size;
    snprintf(path, sizeof path, "%s/addr", buf_sysfs);
    FILE *af = fopen(path, "r");
    if (!af || fscanf(af, "0x%" SCNx64, &phys) != 1) { perror(path); return 1; }
    fclose(af);
    snprintf(path, sizeof path, "%s/size", buf_sysfs);
    FILE *sf = fopen(path, "r");
    if (!sf || fscanf(sf, "0x%" SCNx64, &map_size) != 1) { perror(path); return 1; }
    fclose(sf);
    size_t half = (size_t)map_size / 2;
    unsigned char *mem = mmap(NULL, (size_t)map_size, PROT_READ | PROT_WRITE, MAP_SHARED, bfd, 0);
    if (dma == MAP_FAILED || mem == MAP_FAILED) { perror("mmap"); return 1; }
    unsigned char *dst = mem + half;

    FILE *out = fopen(out_path, "wb");
    if (!out) { perror(out_path); return 1; }

    signal(SIGINT, on_sigint);
    printf("Recording to %s for %u s (Ctrl-C to stop early)\n", out_path, seconds);
    uint64_t until = now_ns() + (uint64_t)seconds * 1000000000ull;
    while (!g_stop && now_ns() < until) {
        ctrl_rw(CTRL_HEARTBEAT, 1);
        size_t bytes = CHUNK_FRAMES * FRAME_BYTES;
        if (s2mm_drain(phys + half, bytes, 500)) { fclose(out); return 1; }
        for (size_t i = 0; i < CHUNK_FRAMES; i++) {
            uint64_t frame;
            memcpy(&frame, dst + i * FRAME_BYTES, FRAME_BYTES);
            int32_t y = sext24((uint32_t)frame);
            int32_t e = sext24((uint32_t)(frame >> 24));
            if (fwrite(&e, sizeof e, 1, out)!=1 || fwrite(&y, sizeof y, 1, out)!=1) { fclose(out); return 1; }
        }
    }
    fclose(out);
    ctrl_rw(CTRL_RECORD_ENABLE, 0);
    ctrl_rw(CTRL_REPLAY_ENABLE, 0);
    printf("Recording stopped. drops=%u\n", ctrl_rr(CTRL_CAPTURE_DROP_COUNT));
    return 0;
}

// docs/zu15mini_fl1010_pmod_i2s2_connection_plan.md section 12.8: staged
// live ANC. Software sets the TARGET gain once; audio_output_stage.sv
// ramps toward it in hardware at the configured OUTPUT_CTRL ramp step, so
// there is no software-side ramping loop needed here.
static int cmd_live(const char *shat_path, int32_t gain_q23, uint32_t limiter_threshold,
                     unsigned ramp_step, unsigned seconds) {
    ctrl_rw(CTRL_REPLAY_ENABLE, 0);
    pulse_dma_reset();
    ctrl_rw(CTRL_ID_ENABLE, 0);
    if (load_shat(shat_path)) return 1;
    ctrl_rw(CTRL_AUDIO_ENABLE, 1);
    { uint64_t deadline = now_ns() + 2000000000ull;
      while (!(ctrl_rr(CTRL_AUDIO_STATUS) & 0x1u)) {
          if (now_ns() >= deadline) { fprintf(stderr, "audio_clk never locked\n"); return 1; }
          sleep_ms(10);
      }
    }
    ctrl_rw(CTRL_LIMITER_THRESHOLD, limiter_threshold & 0xffffffu);
    ctrl_rw(CTRL_OUTPUT_GAIN, 0);
    ctrl_rw(CTRL_OUTPUT_CTRL, 0x00000001u | ((ramp_step & 0xffu) << 8)); // start muted
    ctrl_rw(CTRL_MODE, MODE_LIVE);
    ctrl_rw(CTRL_WATCHDOG_CYCLES, 160000000u);
    ctrl_rw(CTRL_HEARTBEAT, 1);
    ctrl_rw(CTRL_REPLAY_ENABLE, 1);

    printf("Live ANC starting, muted. Unmuting and setting target gain to %d...\n", gain_q23);
    ctrl_rw(CTRL_OUTPUT_GAIN, (uint32_t)gain_q23 & 0xffffffu);
    ctrl_rw(CTRL_OUTPUT_CTRL, ((ramp_step & 0xffu) << 8)); // mute=0, same ramp step

    signal(SIGINT, on_sigint);
    uint64_t until = now_ns() + (uint64_t)seconds * 1000000000ull;
    while (!g_stop && now_ns() < until) {
        ctrl_rw(CTRL_HEARTBEAT, 1);
        uint32_t status = ctrl_rr(CTRL_AUDIO_STATUS);
        if ((status & 0x1eu) || ctrl_rr(CTRL_LIVE_FAULTS)) {
            fprintf(stderr, "Audio fault (status=0x%02x faults=0x%x) -- muting and stopping\n", status, ctrl_rr(CTRL_LIVE_FAULTS));
            return 1;
        }
        printf("adc_peak=%6d dac_peak=%6d sat=%u\n",
               sext24(ctrl_rr(CTRL_ADC_PEAK)), sext24(ctrl_rr(CTRL_DAC_PEAK)),
               ctrl_rr(CTRL_SATURATION_COUNT));
        sleep(1);
    }
    ctrl_rw(CTRL_OUTPUT_CTRL, 0x00000001u | ((ramp_step & 0xffu) << 8)); // mute again before stopping
    ctrl_rw(CTRL_REPLAY_ENABLE, 0);
    return 0;
}

// Identify the connected secondary path using the RTL xorshift32 probe.
// The caller supplies an external synthetic plant or a measured physical path.
static int cmd_identify(const char *out_path, unsigned seconds, int32_t gain,
                        uint32_t limiter) {
    int rc = 1;
    FILE *out = fopen(out_path, "w");
    if (!out) { perror(out_path); return 1; }
    ctrl_rw(CTRL_OUTPUT_CTRL, 1);
    ctrl_rw(CTRL_REPLAY_ENABLE, 0);
    pulse_dma_reset();
    ctrl_rw(CTRL_ID_ENABLE, 1);
    ctrl_rw(CTRL_MODE, MODE_LIVE);
    ctrl_rw(CTRL_OUTPUT_GAIN, (uint32_t)gain);
    ctrl_rw(CTRL_LIMITER_THRESHOLD, limiter);
    if (cmd_clock_check(2000)) goto stop;
    ctrl_rw(CTRL_WATCHDOG_CYCLES, 160000000u);
    ctrl_rw(CTRL_HEARTBEAT, 1);
    ctrl_rw(CTRL_OUTPUT_CTRL, 0); // fixed gain (ramp_step=0)
    ctrl_rw(CTRL_REPLAY_ENABLE, 1);
    signal(SIGINT, on_sigint);
    uint64_t until = now_ns() + (uint64_t)seconds * 1000000000ull;
    while (!g_stop && now_ns() < until) {
        ctrl_rw(CTRL_HEARTBEAT, 1);
        if (ctrl_rr(CTRL_LIVE_FAULTS)) goto stop;
        sleep_ms(100);
    }
    ctrl_rw(CTRL_REPLAY_ENABLE, 0);
    until = now_ns() + 1000000000ull;
    while (ctrl_rr(0x10) & 1u) if (now_ns() >= until) goto stop;
    if (g_stop || !ctrl_rr(CTRL_ID_COMPLETED)) goto stop;
    for (unsigned k=0;k<750;k++) {
        ctrl_rw(CTRL_SHAT_READ_ADDR,k);
        if (fprintf(out,"%06x\n",ctrl_rr(CTRL_SHAT_READ_DATA)&0xffffffu)<0) goto stop;
    }
    printf("Identification complete: %u samples, coefficients in %s\n",
           ctrl_rr(CTRL_ID_COMPLETED),out_path);
    rc=0;
stop:
    ctrl_rw(CTRL_OUTPUT_CTRL,1);
    ctrl_rw(CTRL_REPLAY_ENABLE,0);
    if (fclose(out)) rc=1;
    return rc;
}

static void usage(const char *prog) {
    fprintf(stderr,
        "Usage: %s <subcommand> [options]\n"
        "Subcommands:\n"
        "  identify -o shat_hex.txt [-n seconds] [-g gain] [-l limiter]\n"
        "  clock-check                          poll audio_clk_locked\n"
        "  monitor -k shat_hex.txt [-n seconds]  DAC muted, watch peaks/status\n"
        "  record  -k shat_hex.txt -o out.raw [-n seconds]\n"
        "                                        drain the recording tap to a raw file\n"
        "  live    -k shat_hex.txt [-g gain_q23] [-l limiter_q23] [-r ramp_step] [-n seconds]\n"
        "                                        full live ANC\n"
        "Common options: -c ctrl-uio (default /dev/uio5), -u dma-uio (default /dev/uio4),\n"
        "                -b buffer-uio (default /dev/uio6), -s buffer-sysfs\n"
        "                (default /sys/class/uio/uio6/maps/map0)\n", prog);
}

int main(int argc, char **argv) {
    if (argc < 2) { usage(argv[0]); return 2; }
    const char *subcmd = argv[1];
    const char *shat_path = NULL, *out_path = NULL;
    const char *ctrl_uio = "/dev/uio5", *dma_uio = "/dev/uio4", *buf_uio = "/dev/uio6";
    const char *buf_sysfs = "/sys/class/uio/uio6/maps/map0";
    unsigned seconds = 10, ramp_step = 4, timeout_ms = 2000;
    int32_t gain_q23 = 8388607; /* near-unity, see audio_output_stage.sv */
    uint32_t limiter_q23 = 0x7FFFFFu;
    int opt;
    optind = 2;
    while ((opt = getopt(argc, argv, "k:o:n:g:l:r:t:c:u:b:s:")) != -1) {
        switch (opt) {
        case 'k': shat_path = optarg; break;
        case 'o': out_path = optarg; break;
        case 'n': seconds = (unsigned)strtoul(optarg, NULL, 0); break;
        case 'g': gain_q23 = (int32_t)strtol(optarg, NULL, 0); break;
        case 'l': limiter_q23 = (uint32_t)strtoul(optarg, NULL, 0); break;
        case 'r': ramp_step = (unsigned)strtoul(optarg, NULL, 0); break;
        case 't': timeout_ms = (unsigned)strtoul(optarg, NULL, 0); break;
        case 'c': ctrl_uio = optarg; break;
        case 'u': dma_uio = optarg; break;
        case 'b': buf_uio = optarg; break;
        case 's': buf_sysfs = optarg; break;
        default: usage(argv[0]); return 2;
        }
    }

    if (open_ctrl(ctrl_uio) < 0) return 1;
    if (atexit(safe_stop)) return 1;

    if (strcmp(subcmd, "clock-check") == 0) {
        return cmd_clock_check(timeout_ms);
    } else if (strcmp(subcmd, "identify") == 0) {
        if (!out_path || gain_q23 <= 0 || gain_q23 > 8388607 || limiter_q23 > 8388607) return 2;
        return cmd_identify(out_path, seconds, gain_q23, limiter_q23);
    } else if (strcmp(subcmd, "monitor") == 0) {
        if (!shat_path) { usage(argv[0]); return 2; }
        return cmd_monitor(shat_path, seconds);
    } else if (strcmp(subcmd, "record") == 0) {
        if (!shat_path || !out_path) { usage(argv[0]); return 2; }
        return cmd_record(shat_path, out_path, seconds, dma_uio, buf_uio, buf_sysfs);
    } else if (strcmp(subcmd, "live") == 0) {
        if (!shat_path) { usage(argv[0]); return 2; }
        return cmd_live(shat_path, gain_q23, limiter_q23, ramp_step, seconds);
    } else {
        usage(argv[0]);
        return 2;
    }
}
