// SPDX-License-Identifier: MIT
// KR260 live FxLMS control tool. Talks to kr260_fxlms_regs_bridge.sv
// through two plain memory-mapped UIO regions (CTRL_BRAM, PS write /
// core read; STATUS_BRAM, core write / PS read) -- not an AXI4-Lite
// register bank. See docs/kr260_fxlms_live_anc_port.md and
// kr260_fxlms_regs_bridge.sv's header comment for why: a hand-written
// AXI4-Lite slave hard-hung this exact board on every access earlier in
// this project.
//
// Word offsets below mirror kr260_fxlms_regs_bridge.sv's own CW_*/SW_*
// localparams exactly -- keep the two in sync if either changes.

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

#define BRAM_MAP 0x1000u /* both axi_bram_ctrl UIO regions decode a 4KB window; the BRAMs themselves are 2KB (512x32b) */

// CTRL_BRAM word offsets (byte offset = word index * 4).
#define CW_SCRATCH             (0*4)
#define CW_DMA_RESET           (1*4)
#define CW_AUDIO_ENABLE        (2*4)
#define CW_AUDIO_CTRL          (3*4)
#define CW_OUTPUT_GAIN         (4*4)
#define CW_OUTPUT_CTRL         (5*4)
#define CW_LIMITER_THRESHOLD   (6*4)
#define CW_ID_ENABLE           (7*4)
#define CW_WATCHDOG_CYCLES     (8*4)
#define CW_HEARTBEAT_COMMIT    (9*4)
#define CW_COEF_ADDR           (10*4)
#define CW_COEF_DATA           (11*4)
#define CW_COEF_COMMIT         (12*4)
#define CW_SHAT_READ_ADDR      (13*4)
#define CW_RECORD_SOURCE_RAW   (14*4)
#define CW_STATUS_CLEAR_COMMIT (15*4)

// STATUS_BRAM word offsets.
#define SW_VERSION            (0*4)
#define SW_AUDIO_STATUS       (1*4)
#define SW_ID_COMPLETED       (2*4)
#define SW_LIVE_FAULTS        (3*4)
#define SW_ADC_PEAK           (4*4)
#define SW_DAC_PEAK           (5*4)
#define SW_SHAT_READ_DATA     (6*4)
#define SW_CAPTURE_DROP_COUNT (7*4)
#define SW_SCRATCH_ECHO       (8*4)

#define VERSION_EXPECT 0x46584B31u /* "FXK1" */

static volatile uint32_t *ctrl, *status;

static inline uint32_t ctrl_r(unsigned o) { return ctrl[o / 4]; }
static inline void ctrl_w(unsigned o, uint32_t v) { ctrl[o / 4] = v; __sync_synchronize(); }
static inline uint32_t status_r(unsigned o) { return status[o / 4]; }

static uint64_t now_ns(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (uint64_t)t.tv_sec * 1000000000ull + t.tv_nsec; }
static void delay_ms(unsigned ms) { struct timespec t = {ms / 1000, (long)(ms % 1000) * 1000000L}; nanosleep(&t, NULL); }
static int32_t sext24(uint32_t v) { v &= 0xffffffu; return (v & 0x800000u) ? (int32_t)(v | 0xff000000u) : (int32_t)v; }

// Doorbell words need a fresh, distinct value on every commit -- a
// free-running counter, per kr260_fxlms_regs_bridge.sv's documented
// caveat (repeating the same value is silently not a new event).
static uint32_t g_doorbell = 1;
static uint32_t next_doorbell(void) { return g_doorbell++; }

static int map_regions(const char *cu, const char *su, int *cfd, int *sfd) {
    *cfd = open(cu, O_RDWR | O_SYNC);
    *sfd = open(su, O_RDWR | O_SYNC);
    if (*cfd < 0 || *sfd < 0) { perror("UIO open"); return -1; }
    ctrl = mmap(NULL, BRAM_MAP, PROT_READ | PROT_WRITE, MAP_SHARED, *cfd, 0);
    status = mmap(NULL, BRAM_MAP, PROT_READ | PROT_WRITE, MAP_SHARED, *sfd, 0);
    if (ctrl == MAP_FAILED || status == MAP_FAILED) { perror("UIO mmap"); return -1; }
    return 0;
}

// Software's own required init discipline, since CTRL_BRAM is real memory
// with whatever content it last held (possibly garbage), not a register
// bank with a hardware-guaranteed reset value -- see
// kr260_fxlms_regs_bridge.sv's header comment. Always run this before
// touching AUDIO_ENABLE.
static void safe_init(void) {
    ctrl_w(CW_AUDIO_ENABLE, 0);
    ctrl_w(CW_ID_ENABLE, 0);
    ctrl_w(CW_OUTPUT_CTRL, 0x1); // mute=1, ramp_step=0
    ctrl_w(CW_OUTPUT_GAIN, 0);
    ctrl_w(CW_LIMITER_THRESHOLD, 0x00FFFFFF);
    ctrl_w(CW_AUDIO_CTRL, 0);
    ctrl_w(CW_RECORD_SOURCE_RAW, 0);
    ctrl_w(CW_WATCHDOG_CYCLES, 0);
    ctrl_w(CW_DMA_RESET, 1);
    delay_ms(1);
    ctrl_w(CW_DMA_RESET, 0);
    delay_ms(1);
}

static int wait_clk_locked(unsigned timeout_ms) {
    uint64_t end = now_ns() + (uint64_t)timeout_ms * 1000000ull;
    while (now_ns() < end) {
        if (status_r(SW_AUDIO_STATUS) & 1u) return 0;
        delay_ms(10);
    }
    return -1;
}

static void print_status(void) {
    uint32_t ver = status_r(SW_VERSION);
    uint32_t st = status_r(SW_AUDIO_STATUS);
    printf("version=0x%08x (%s)\n", ver, ver == VERSION_EXPECT ? "ok" : "MISMATCH");
    printf("audio_clk_locked=%u adc_ovf=%u adc_udf=%u dac_ovf=%u dac_udf=%u\n",
           st & 1u, (st >> 1) & 1u, (st >> 2) & 1u, (st >> 3) & 1u, (st >> 4) & 1u);
    printf("id_completed=%u live_faults=0x%x\n", status_r(SW_ID_COMPLETED), status_r(SW_LIVE_FAULTS));
    printf("adc_peak_q23=%d dac_peak_q23=%d\n", sext24(status_r(SW_ADC_PEAK)), sext24(status_r(SW_DAC_PEAK)));
    printf("capture_drop_count=%u\n", status_r(SW_CAPTURE_DROP_COUNT));
}

static int read_hex24_lines(const char *path, int32_t **out, size_t *count) {
    FILE *f = fopen(path, "r"); if (!f) { perror(path); return -1; }
    size_t cap = 1024, n = 0; int32_t *buf = malloc(cap * sizeof *buf);
    char line[64];
    while (fgets(line, sizeof line, f)) {
        char *end; long v = strtol(line, &end, 16);
        if (end == line) continue;
        if (n == cap) { cap *= 2; buf = realloc(buf, cap * sizeof *buf); }
        buf[n++] = (int32_t)sext24((uint32_t)v);
    }
    fclose(f); *out = buf; *count = n; return 0;
}

// Load shat[0..count-1] via the COEF_ADDR/COEF_DATA/COEF_COMMIT doorbell
// protocol: set the start address once, then for each coefficient write
// DATA then a fresh COMMIT value -- the bridge auto-increments its own
// active address after every commit, mirroring the original AXI register
// bank's auto-increment convenience.
static void load_shat(const int32_t *coefs, size_t count) {
    ctrl_w(CW_COEF_ADDR, 0);
    delay_ms(1); // let the bridge's round-robin scanner pick up the new address at least once
    for (size_t i = 0; i < count; i++) {
        ctrl_w(CW_COEF_DATA, (uint32_t)coefs[i] & 0xFFFFFFu);
        ctrl_w(CW_COEF_COMMIT, next_doorbell());
        delay_ms(0); // scanner services this within ~16 pl_clk cycles, well under 1ms
    }
}

static int32_t read_shat(unsigned addr) {
    ctrl_w(CW_SHAT_READ_ADDR, addr);
    delay_ms(1);
    return sext24(status_r(SW_SHAT_READ_DATA));
}

static int cmd_clock_check(unsigned timeout_ms) {
    safe_init();
    ctrl_w(CW_AUDIO_ENABLE, 1);
    int rc = wait_clk_locked(timeout_ms);
    printf(rc ? "audio clock did NOT lock\n" : "audio clock locked\n");
    ctrl_w(CW_AUDIO_ENABLE, 0);
    return rc;
}

static int cmd_status(void) {
    print_status();
    return 0;
}

static int cmd_monitor(unsigned seconds) {
    safe_init();
    ctrl_w(CW_AUDIO_ENABLE, 1);
    if (wait_clk_locked(2000)) { fprintf(stderr, "audio clock did not lock\n"); return 1; }
    printf("monitoring muted (mute stays asserted) for %us -- peak meters should move if there is real signal on the ADC\n", seconds);
    for (unsigned i = 0; i < seconds; i++) { delay_ms(1000); print_status(); }
    ctrl_w(CW_AUDIO_ENABLE, 0);
    return 0;
}

static int cmd_identify(unsigned seconds, const char *out_path) {
    safe_init();
    ctrl_w(CW_ID_ENABLE, 1);
    ctrl_w(CW_AUDIO_ENABLE, 1);
    if (wait_clk_locked(2000)) { fprintf(stderr, "audio clock did not lock\n"); return 1; }
    printf("identifying for up to %us...\n", seconds);
    uint32_t last = status_r(SW_ID_COMPLETED);
    for (unsigned i = 0; i < seconds; i++) {
        delay_ms(1000);
        uint32_t cur = status_r(SW_ID_COMPLETED);
        printf("id_completed=%u (+%u)\n", cur, cur - last);
        last = cur;
    }
    ctrl_w(CW_AUDIO_ENABLE, 0);
    if (out_path) {
        FILE *f = fopen(out_path, "w");
        if (!f) { perror(out_path); return 1; }
        for (unsigned a = 0; a < 750; a++) fprintf(f, "%06x\n", read_shat(a) & 0xFFFFFFu);
        fclose(f);
        printf("wrote %s\n", out_path);
    }
    return 0;
}

static int cmd_live(int32_t gain_q23, uint32_t limiter, uint8_t ramp_step, unsigned seconds) {
    safe_init();
    ctrl_w(CW_OUTPUT_GAIN, (uint32_t)gain_q23 & 0xFFFFFFu);
    ctrl_w(CW_LIMITER_THRESHOLD, limiter & 0xFFFFFFu);
    ctrl_w(CW_OUTPUT_CTRL, ((uint32_t)ramp_step << 8)); // mute=0
    ctrl_w(CW_AUDIO_ENABLE, 1);
    if (wait_clk_locked(2000)) { fprintf(stderr, "audio clock did not lock\n"); return 1; }
    printf("live ANC running for %us (Ctrl-C to stop early is not handled -- runs exactly this long)\n", seconds);
    for (unsigned i = 0; i < seconds; i++) { delay_ms(1000); print_status(); }
    ctrl_w(CW_OUTPUT_CTRL, 0x1); // re-mute before disabling
    delay_ms(50);
    ctrl_w(CW_AUDIO_ENABLE, 0);
    return 0;
}

static void usage(const char *p) {
    fprintf(stderr,
        "Usage: %s clock-check\n"
        "       %s status\n"
        "       %s monitor -t seconds\n"
        "       %s identify -t seconds [-o shat.hex]\n"
        "       %s live -t seconds [-g gain-q23] [-l limiter-q23] [-r ramp-step] [-s shat.hex]\n"
        "       %s load-shat -s shat.hex\n"
        "Options: -c ctrl-uio (default /dev/uio5), -u status-uio (default /dev/uio6)\n",
        p, p, p, p, p, p);
}

int main(int argc, char **argv) {
    if (argc < 2) { usage(argv[0]); return 2; }
    const char *cmd = argv[1];
    const char *cu = "/dev/uio5", *su = "/dev/uio6", *shat_path = NULL, *out_path = NULL;
    unsigned seconds = 5, ramp_step = 0;
    int32_t gain_q23 = (int32_t)0x800000 >> 1; /* placeholder overwritten below if -g given; default unity handled after parse */
    uint32_t limiter = 0x00FFFFFF;
    int have_gain = 0;
    int opt; optind = 2;
    while ((opt = getopt(argc, argv, "t:g:l:r:s:o:c:u:")) != -1) {
        switch (opt) {
            case 't': seconds = (unsigned)strtoul(optarg, NULL, 0); break;
            case 'g': gain_q23 = (int32_t)strtol(optarg, NULL, 0); have_gain = 1; break;
            case 'l': limiter = (uint32_t)strtoul(optarg, NULL, 0); break;
            case 'r': ramp_step = (unsigned)strtoul(optarg, NULL, 0); break;
            case 's': shat_path = optarg; break;
            case 'o': out_path = optarg; break;
            case 'c': cu = optarg; break;
            case 'u': su = optarg; break;
            default: usage(argv[0]); return 2;
        }
    }
    if (!have_gain) gain_q23 = 1 << 23; /* unity gain, Q1.23 */

    int cfd, sfd;
    if (map_regions(cu, su, &cfd, &sfd)) return 1;

    int rc;
    if (!strcmp(cmd, "clock-check")) rc = cmd_clock_check(2000);
    else if (!strcmp(cmd, "status")) rc = cmd_status();
    else if (!strcmp(cmd, "monitor")) rc = cmd_monitor(seconds);
    else if (!strcmp(cmd, "identify")) rc = cmd_identify(seconds, out_path);
    else if (!strcmp(cmd, "load-shat")) {
        if (!shat_path) { usage(argv[0]); rc = 2; }
        else {
            int32_t *coefs; size_t n;
            if (read_hex24_lines(shat_path, &coefs, &n)) rc = 1;
            else { load_shat(coefs, n); free(coefs); printf("loaded %zu coefficients\n", n); rc = 0; }
        }
    } else if (!strcmp(cmd, "live")) {
        if (shat_path) {
            int32_t *coefs; size_t n;
            if (read_hex24_lines(shat_path, &coefs, &n)) { rc = 1; goto done; }
            load_shat(coefs, n); free(coefs);
        }
        rc = cmd_live(gain_q23, limiter, (uint8_t)ramp_step, seconds);
    } else { usage(argv[0]); rc = 2; }

done:
    munmap((void *)ctrl, BRAM_MAP); munmap((void *)status, BRAM_MAP);
    close(cfd); close(sfd);
    return rc;
}
