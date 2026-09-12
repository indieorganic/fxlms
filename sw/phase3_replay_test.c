// SPDX-License-Identifier: MIT
// Phase-III FxLMS deterministic replay tester.
//
// Loads the MATLAB-identified secondary-path coefficients into the FPGA
// core through the COEF_ADDR/COEF_DATA AXI-Lite window, then streams the
// bit-true x[n]/e[n] ANC vectors through the real AXI DMA + fxlms_replay_stream
// datapath and compares the captured y[n] stream against MATLAB's y_q23_int.txt
// bit-exactly. This mirrors sim/run_x's ANC-phase check (tb_anc_fxlms_24k_merged.sv)
// but drives the actual hardware path used by PetaLinux.
//
// Like phase2_dma_test.c, this program does not DMA from malloc() memory: it
// maps the AXI DMA registers, the FxLMS control registers, and a device-tree-
// reserved DDR window through UIO.

#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#define CTRL_MAP 0x10000u
#define DMA_MAP  0x10000u
#define DMA_MAX_BTT 0x3fffu /* c_sg_length_width = 14 */
#define FRAME_BYTES 8u
#define CHUNK_FRAMES 2000u  /* 16000 bytes/chunk, under DMA_MAX_BTT */

#define CTRL_DMA_RESET     0x08u
#define CTRL_REPLAY_ENABLE 0x0cu
#define CTRL_COEF_ADDR     0x14u
#define CTRL_COEF_DATA     0x18u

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

static int dma_transfer(uint64_t src, uint64_t dst, size_t len, unsigned timeout_ms) {
    uint64_t deadline = now_ns() + (uint64_t)timeout_ms * 1000000ull;
    dma_rw(MM2S_CR, RESET); while (dma_rr(MM2S_CR) & RESET) if (now_ns() >= deadline) return -1;
    dma_rw(S2MM_CR, RESET); while (dma_rr(S2MM_CR) & RESET) if (now_ns() >= deadline) return -1;
    dma_rw(MM2S_SR, 0x7000u); dma_rw(S2MM_SR, 0x7000u);
    dma_rw(S2MM_CR, RUN); dma_rw(S2MM_DA, (uint32_t)dst); dma_rw(S2MM_LEN, (uint32_t)len);
    dma_rw(MM2S_CR, RUN); dma_rw(MM2S_SA, (uint32_t)src); dma_rw(MM2S_LEN, (uint32_t)len);
    while (now_ns() < deadline) {
        uint32_t a = dma_rr(MM2S_SR), b = dma_rr(S2MM_SR);
        if ((a | b) & ERR) { fprintf(stderr, "DMA error MM2S=%08x S2MM=%08x\n", a, b); return -1; }
        if ((a & IDLE) && (b & IDLE)) return 0;
    }
    fprintf(stderr, "DMA timeout MM2S=%08x S2MM=%08x\n", dma_rr(MM2S_SR), dma_rr(S2MM_SR)); return -1;
}

static int32_t sext24(uint32_t v) { v &= 0xffffffu; return (v & 0x800000u) ? (int32_t)(v | 0xff000000u) : (int32_t)v; }

// One integer (decimal, possibly negative) per line, matching sim's *_q23_int.txt format.
static int read_int_lines(const char *path, int32_t **out, size_t *count) {
    FILE *f = fopen(path, "r");
    if (!f) { perror(path); return -1; }
    size_t cap = 65536, n = 0;
    int32_t *buf = malloc(cap * sizeof *buf);
    if (!buf) { fclose(f); return -1; }
    long v;
    while (fscanf(f, "%ld", &v) == 1) {
        if (n == cap) { cap *= 2; buf = realloc(buf, cap * sizeof *buf); if (!buf) { fclose(f); return -1; } }
        buf[n++] = (int32_t)v;
    }
    fclose(f);
    *out = buf; *count = n;
    return 0;
}

// 24-bit hex coefficients, one per line, matching shat_final_q23_hex.txt.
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

static void usage(const char *prog) {
    fprintf(stderr,
        "Usage: %s -k shat_hex.txt -x x_q23_int.txt -e e_q23_int.txt\n"
        "          [-y y_ref_q23_int.txt] [-o y_out.txt]\n"
        "          [-c ctrl-uio] [-u dma-uio] [-b buffer-uio] [-s buffer-sysfs]\n"
        "          [-n max-samples] [-t timeout-ms]\n"
        "Defaults: -c /dev/uio5 -u /dev/uio4 -b /dev/uio6\n"
        "          -s /sys/class/uio/uio6/maps/map0 -t 1000\n", prog);
}

int main(int argc, char **argv) {
    const char *shat_path = NULL, *x_path = NULL, *e_path = NULL, *yref_path = NULL, *yout_path = NULL;
    const char *ctrl_uio = "/dev/uio5", *dma_uio = "/dev/uio4", *buf_uio = "/dev/uio6";
    const char *buf_sysfs = "/sys/class/uio/uio6/maps/map0";
    unsigned timeout = 1000;
    long max_samples = -1;
    int opt;
    while ((opt = getopt(argc, argv, "k:x:e:y:o:c:u:b:s:n:t:")) != -1) {
        switch (opt) {
        case 'k': shat_path = optarg; break;
        case 'x': x_path = optarg; break;
        case 'e': e_path = optarg; break;
        case 'y': yref_path = optarg; break;
        case 'o': yout_path = optarg; break;
        case 'c': ctrl_uio = optarg; break;
        case 'u': dma_uio = optarg; break;
        case 'b': buf_uio = optarg; break;
        case 's': buf_sysfs = optarg; break;
        case 'n': max_samples = strtol(optarg, NULL, 0); break;
        case 't': timeout = (unsigned)strtoul(optarg, NULL, 0); break;
        default: usage(argv[0]); return 2;
        }
    }
    if (!shat_path || !x_path || !e_path) { usage(argv[0]); return 2; }

    uint32_t *shat; size_t shat_n;
    int32_t *x_val, *e_val, *y_ref = NULL;
    size_t x_n, e_n, y_n = 0;
    if (read_hex24_lines(shat_path, &shat, &shat_n)) return 1;
    if (read_int_lines(x_path, &x_val, &x_n)) return 1;
    if (read_int_lines(e_path, &e_val, &e_n)) return 1;
    if (yref_path && read_int_lines(yref_path, &y_ref, &y_n)) return 1;

    size_t n_samples = x_n < e_n ? x_n : e_n;
    if (yref_path && y_n < n_samples) n_samples = y_n;
    if (max_samples >= 0 && (size_t)max_samples < n_samples) n_samples = (size_t)max_samples;
    printf("Loaded %zu shat coefficients, replaying %zu samples\n", shat_n, n_samples);

    int cfd = open(ctrl_uio, O_RDWR | O_SYNC);
    if (cfd < 0) { perror("ctrl UIO open"); return 1; }
    ctrl = mmap(NULL, CTRL_MAP, PROT_READ | PROT_WRITE, MAP_SHARED, cfd, 0);
    if (ctrl == MAP_FAILED) { perror("ctrl UIO mmap"); return 1; }

    // The FxLMS core and replay wrapper only reset on dma_resetn, which is
    // otherwise only asserted at bitstream load. Without this pulse, a
    // second run inherits w_ctrl/x_hist/xf_hist and the wrapper's
    // pending/valid_q/anc_started state left over from the previous run
    // instead of starting from the same all-zero state the reference
    // vectors assume, and the comparison against y_q23_int.txt diverges.
    printf("Resetting FxLMS core state...\n");
    ctrl_rw(CTRL_DMA_RESET, 1);
    { uint64_t until = now_ns() + 10000; while (now_ns() < until) ctrl_rr(CTRL_DMA_RESET); }
    ctrl_rw(CTRL_DMA_RESET, 0);
    { uint64_t until = now_ns() + 10000; while (now_ns() < until) ctrl_rr(CTRL_DMA_RESET); }

    printf("Loading secondary-path coefficients...\n");
    ctrl_rw(CTRL_COEF_ADDR, 0);
    for (size_t i = 0; i < shat_n; i++)
        ctrl_rw(CTRL_COEF_DATA, shat[i]);
    uint32_t addr_after = ctrl_rr(CTRL_COEF_ADDR);
    if (addr_after != shat_n) {
        fprintf(stderr, "COEF_ADDR readback mismatch: wrote %zu, counter=%u\n", shat_n, addr_after);
        return 1;
    }

    ctrl_rw(CTRL_REPLAY_ENABLE, 1);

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
    unsigned char *src = mem, *dst = mem + half;

    FILE *yout = NULL;
    if (yout_path) { yout = fopen(yout_path, "w"); if (!yout) { perror(yout_path); return 1; } }

    size_t total_mismatch = 0, total_compared = 0;
    long double abs_err_sum = 0.0L;
    int32_t max_abs_err = 0;

    uint64_t t0 = now_ns();
    for (size_t base = 0; base < n_samples; base += CHUNK_FRAMES) {
        size_t chunk = n_samples - base < CHUNK_FRAMES ? n_samples - base : CHUNK_FRAMES;
        size_t bytes = chunk * FRAME_BYTES;
        for (size_t i = 0; i < chunk; i++) {
            uint32_t x = (uint32_t)x_val[base + i] & 0xffffffu;
            uint32_t e = (uint32_t)e_val[base + i] & 0xffffffu;
            uint64_t frame = (uint64_t)e << 24 | x;
            memcpy(src + i * FRAME_BYTES, &frame, FRAME_BYTES);
        }
        __sync_synchronize();
        if (dma_transfer(phys, phys + half, bytes, timeout)) return 1;
        __sync_synchronize();
        for (size_t i = 0; i < chunk; i++) {
            uint64_t frame;
            memcpy(&frame, dst + i * FRAME_BYTES, FRAME_BYTES);
            int32_t y = sext24((uint32_t)frame);
            if (yout) fprintf(yout, "%d\n", y);
            if (y_ref) {
                int32_t ref = y_ref[base + i];
                int32_t err = y >= ref ? y - ref : ref - y;
                total_compared++;
                abs_err_sum += err;
                if (err > max_abs_err) max_abs_err = err;
                if (y != ref) {
                    total_mismatch++;
                    if (total_mismatch <= 10)
                        fprintf(stderr, "MISMATCH y[%zu]: dut=%d ref=%d\n", base + i, y, ref);
                }
            }
        }
    }
    double sec = (double)(now_ns() - t0) / 1e9;

    if (yout) fclose(yout);
    munmap(mem, (size_t)map_size); munmap((void *)dma, DMA_MAP); munmap((void *)ctrl, CTRL_MAP);
    close(bfd); close(ufd); close(cfd);

    printf("Replayed %zu samples in %.3f s\n", n_samples, sec);
    if (y_ref) {
        printf("Y_COMPARE total=%zu mismatches=%zu mean_abs_err=%.3Lf max_abs_err=%d\n",
               total_compared, total_mismatch,
               total_compared ? abs_err_sum / total_compared : 0.0L, max_abs_err);
        if (total_mismatch != 0) { printf("PHASE3_REPLAY: FAIL\n"); return 1; }
        printf("PHASE3_REPLAY: PASS\n");
    }
    return 0;
}
