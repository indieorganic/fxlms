// SPDX-License-Identifier: MIT
// Phase-IV FxLMS digital closed-loop tester.
//
// Loads the MATLAB-identified secondary-path coefficients (shat) into the
// FxLMS core and the true secondary-path model (s_test) into the
// digital-plant FIR, selects the closed-loop path via MODE, then streams
// the bit-true x[n]/d[n] vectors through the real AXI DMA +
// fxlms_closed_loop_stream datapath. Unlike phase3_replay_test.c, e[n] is
// not supplied by software: it is computed on-chip from the core's own
// y[n] by secondary_path_fir, so both the captured y[n] and e[n] streams
// are compared against MATLAB's y_q23_int.txt/e_q23_int.txt. This mirrors
// tb_anc_fxlms_24k_merged.sv's ANC-phase closed loop (s_true, d_vec, a
// y_hist-driven err_in) but drives the actual hardware path used by
// PetaLinux.
//
// Like phase2_dma_test.c and phase3_replay_test.c, this program does not
// DMA from malloc() memory: it maps the AXI DMA registers, the FxLMS
// control registers, and a device-tree-reserved DDR window through UIO.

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

#define CTRL_DMA_RESET        0x08u
#define CTRL_REPLAY_ENABLE    0x0cu
#define CTRL_COEF_ADDR        0x14u
#define CTRL_COEF_DATA        0x18u
#define CTRL_DPLANT_COEF_ADDR 0x1cu
#define CTRL_DPLANT_COEF_DATA 0x20u
#define CTRL_MODE             0x24u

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

// Load coefficients through an ADDR (auto-reset to 0)/DATA (auto-increment) pair.
static int load_coef_window(unsigned addr_reg, unsigned data_reg, const uint32_t *coef, size_t n) {
    ctrl_rw(addr_reg, 0);
    for (size_t i = 0; i < n; i++) ctrl_rw(data_reg, coef[i]);
    uint32_t after = ctrl_rr(addr_reg);
    if (after != n) {
        fprintf(stderr, "coef window 0x%02x readback mismatch: wrote %zu, counter=%u\n", addr_reg, n, after);
        return -1;
    }
    return 0;
}

static void usage(const char *prog) {
    fprintf(stderr,
        "Usage: %s -k shat_hex.txt -p s_true_q23_int.txt -x x_q23_int.txt -d d_q23_int.txt\n"
        "          [-y y_ref_q23_int.txt] [-e e_ref_q23_int.txt] [-o y_out.txt] [-r e_out.txt]\n"
        "          [-c ctrl-uio] [-u dma-uio] [-b buffer-uio] [-s buffer-sysfs]\n"
        "          [-n max-samples] [-t timeout-ms]\n"
        "Defaults: -c /dev/uio5 -u /dev/uio4 -b /dev/uio6\n"
        "          -s /sys/class/uio/uio6/maps/map0 -t 1000\n"
        "-k is 24-bit hex, one coefficient per line (matching\n"
        "shat_final_q23_hex.txt); -p is decimal Q23 ints, one per line\n"
        "(matching s_true_q23_int.txt) -- MATLAB does not emit a hex form\n"
        "of the digital-plant coefficients.\n", prog);
}

int main(int argc, char **argv) {
    const char *shat_path = NULL, *splant_path = NULL, *x_path = NULL, *d_path = NULL;
    const char *yref_path = NULL, *eref_path = NULL, *yout_path = NULL, *eout_path = NULL;
    const char *ctrl_uio = "/dev/uio5", *dma_uio = "/dev/uio4", *buf_uio = "/dev/uio6";
    const char *buf_sysfs = "/sys/class/uio/uio6/maps/map0";
    unsigned timeout = 1000;
    long max_samples = -1;
    int opt;
    while ((opt = getopt(argc, argv, "k:p:x:d:y:e:o:r:c:u:b:s:n:t:")) != -1) {
        switch (opt) {
        case 'k': shat_path = optarg; break;
        case 'p': splant_path = optarg; break;
        case 'x': x_path = optarg; break;
        case 'd': d_path = optarg; break;
        case 'y': yref_path = optarg; break;
        case 'e': eref_path = optarg; break;
        case 'o': yout_path = optarg; break;
        case 'r': eout_path = optarg; break;
        case 'c': ctrl_uio = optarg; break;
        case 'u': dma_uio = optarg; break;
        case 'b': buf_uio = optarg; break;
        case 's': buf_sysfs = optarg; break;
        case 'n': max_samples = strtol(optarg, NULL, 0); break;
        case 't': timeout = (unsigned)strtoul(optarg, NULL, 0); break;
        default: usage(argv[0]); return 2;
        }
    }
    if (!shat_path || !splant_path || !x_path || !d_path) { usage(argv[0]); return 2; }

    uint32_t *shat, *splant; size_t shat_n, splant_n;
    int32_t *x_val, *d_val, *y_ref = NULL, *e_ref = NULL;
    size_t x_n, d_n, y_n = 0, e_n = 0;
    if (read_hex24_lines(shat_path, &shat, &shat_n)) return 1;
    // s_true (the digital-plant coefficients) is only published as decimal
    // Q23 ints (s_true_q23_int.txt) unlike shat, which MATLAB also emits
    // as shat_final_q23_hex.txt -- accept either representation for -p.
    {
        int32_t *splant_dec; size_t n;
        if (read_int_lines(splant_path, &splant_dec, &n)) return 1;
        splant = malloc(n * sizeof *splant);
        for (size_t i = 0; i < n; i++) splant[i] = (uint32_t)splant_dec[i] & 0xffffffu;
        free(splant_dec);
        splant_n = n;
    }
    if (read_int_lines(x_path, &x_val, &x_n)) return 1;
    if (read_int_lines(d_path, &d_val, &d_n)) return 1;
    if (yref_path && read_int_lines(yref_path, &y_ref, &y_n)) return 1;
    if (eref_path && read_int_lines(eref_path, &e_ref, &e_n)) return 1;

    size_t n_samples = x_n < d_n ? x_n : d_n;
    if (yref_path && y_n < n_samples) n_samples = y_n;
    if (eref_path && e_n < n_samples) n_samples = e_n;
    if (max_samples >= 0 && (size_t)max_samples < n_samples) n_samples = (size_t)max_samples;
    printf("Loaded %zu shat + %zu s_true coefficients, running %zu closed-loop samples\n",
           shat_n, splant_n, n_samples);

    int cfd = open(ctrl_uio, O_RDWR | O_SYNC);
    if (cfd < 0) { perror("ctrl UIO open"); return 1; }
    ctrl = mmap(NULL, CTRL_MAP, PROT_READ | PROT_WRITE, MAP_SHARED, cfd, 0);
    if (ctrl == MAP_FAILED) { perror("ctrl UIO mmap"); return 1; }

    // Both cores (Phase 3's and Phase 4's) only reset on dma_resetn, which
    // is otherwise only asserted at bitstream load -- see
    // sw/README_phase3_replay.md for why this is needed on every run, not
    // just the first one after boot.
    printf("Resetting FxLMS core state...\n");
    ctrl_rw(CTRL_DMA_RESET, 1);
    { uint64_t until = now_ns() + 10000; while (now_ns() < until) ctrl_rr(CTRL_DMA_RESET); }
    ctrl_rw(CTRL_DMA_RESET, 0);
    { uint64_t until = now_ns() + 10000; while (now_ns() < until) ctrl_rr(CTRL_DMA_RESET); }

    printf("Loading FxLMS (shat) coefficients...\n");
    if (load_coef_window(CTRL_COEF_ADDR, CTRL_COEF_DATA, shat, shat_n)) return 1;
    printf("Loading digital-plant (s_true) coefficients...\n");
    if (load_coef_window(CTRL_DPLANT_COEF_ADDR, CTRL_DPLANT_COEF_DATA, splant, splant_n)) return 1;

    ctrl_rw(CTRL_MODE, 1);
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

    FILE *yout = NULL, *eout = NULL;
    if (yout_path) { yout = fopen(yout_path, "w"); if (!yout) { perror(yout_path); return 1; } }
    if (eout_path) { eout = fopen(eout_path, "w"); if (!eout) { perror(eout_path); return 1; } }

    size_t y_mismatch = 0, y_compared = 0, e_mismatch = 0, e_compared = 0;
    long double y_abs_err_sum = 0.0L, e_abs_err_sum = 0.0L;
    int32_t y_max_abs_err = 0, e_max_abs_err = 0;

    uint64_t t0 = now_ns();
    for (size_t base = 0; base < n_samples; base += CHUNK_FRAMES) {
        size_t chunk = n_samples - base < CHUNK_FRAMES ? n_samples - base : CHUNK_FRAMES;
        size_t bytes = chunk * FRAME_BYTES;
        for (size_t i = 0; i < chunk; i++) {
            uint32_t x = (uint32_t)x_val[base + i] & 0xffffffu;
            uint32_t d = (uint32_t)d_val[base + i] & 0xffffffu;
            uint64_t frame = (uint64_t)d << 24 | x;
            memcpy(src + i * FRAME_BYTES, &frame, FRAME_BYTES);
        }
        __sync_synchronize();
        if (dma_transfer(phys, phys + half, bytes, timeout)) return 1;
        __sync_synchronize();
        for (size_t i = 0; i < chunk; i++) {
            uint64_t frame;
            memcpy(&frame, dst + i * FRAME_BYTES, FRAME_BYTES);
            int32_t y = sext24((uint32_t)frame);
            int32_t e = sext24((uint32_t)(frame >> 24));
            if (yout) fprintf(yout, "%d\n", y);
            if (eout) fprintf(eout, "%d\n", e);
            if (y_ref) {
                int32_t ref = y_ref[base + i];
                int32_t err = y >= ref ? y - ref : ref - y;
                y_compared++; y_abs_err_sum += err;
                if (err > y_max_abs_err) y_max_abs_err = err;
                if (y != ref) {
                    y_mismatch++;
                    if (y_mismatch <= 10) fprintf(stderr, "MISMATCH y[%zu]: dut=%d ref=%d\n", base + i, y, ref);
                }
            }
            if (e_ref) {
                int32_t ref = e_ref[base + i];
                int32_t err = e >= ref ? e - ref : ref - e;
                e_compared++; e_abs_err_sum += err;
                if (err > e_max_abs_err) e_max_abs_err = err;
                if (e != ref) {
                    e_mismatch++;
                    if (e_mismatch <= 10) fprintf(stderr, "MISMATCH e[%zu]: dut=%d ref=%d\n", base + i, e, ref);
                }
            }
        }
    }
    double sec = (double)(now_ns() - t0) / 1e9;

    if (yout) fclose(yout);
    if (eout) fclose(eout);
    munmap(mem, (size_t)map_size); munmap((void *)dma, DMA_MAP); munmap((void *)ctrl, CTRL_MAP);
    close(bfd); close(ufd); close(cfd);

    printf("Ran %zu closed-loop samples in %.3f s\n", n_samples, sec);
    int fail = 0;
    if (y_ref) {
        printf("Y_COMPARE total=%zu mismatches=%zu mean_abs_err=%.3Lf max_abs_err=%d\n",
               y_compared, y_mismatch, y_compared ? y_abs_err_sum / y_compared : 0.0L, y_max_abs_err);
        if (y_mismatch != 0) fail = 1;
    }
    if (e_ref) {
        printf("E_COMPARE total=%zu mismatches=%zu mean_abs_err=%.3Lf max_abs_err=%d\n",
               e_compared, e_mismatch, e_compared ? e_abs_err_sum / e_compared : 0.0L, e_max_abs_err);
        if (e_mismatch != 0) fail = 1;
    }
    if (y_ref || e_ref) printf(fail ? "PHASE4_CLOSED_LOOP: FAIL\n" : "PHASE4_CLOSED_LOOP: PASS\n");
    return fail;
}
