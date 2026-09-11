// SPDX-License-Identifier: MIT
// Phase-V synthetic ANC listener.
//
// Streams manifest-listed x[n]/d[n] Q1.23 vectors through the FPGA Phase-IV
// digital closed-loop route and writes one pair of mono WAV files per pattern:
//   <name>_before.wav = primary disturbance d[n]
//   <name>_after.wav  = residual error e[n] returned by the FPGA
//
// This is intentionally a small PetaLinux userspace tool.  It uses the same
// UIO and reserved-DDR interfaces as phase4_closed_loop_test.c, so the files
// can be listened to without an analogue codec or an I2S stimulus source.

#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define CTRL_MAP 0x10000u
#define DMA_MAP 0x10000u
#define FRAME_BYTES 8u
#define CHUNK_FRAMES 2000u
#define CTRL_DMA_RESET 0x08u
#define CTRL_REPLAY_ENABLE 0x0cu
#define CTRL_COEF_ADDR 0x14u
#define CTRL_COEF_DATA 0x18u
#define CTRL_DPLANT_COEF_ADDR 0x1cu
#define CTRL_DPLANT_COEF_DATA 0x20u
#define CTRL_MODE 0x24u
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

static volatile uint32_t *ctrl, *dma;
static inline uint32_t cr(unsigned o) { return ctrl[o / 4]; }
static inline void cw(unsigned o, uint32_t v) { ctrl[o / 4] = v; __sync_synchronize(); }
static inline uint32_t dr(unsigned o) { return dma[o / 4]; }
static inline void dw(unsigned o, uint32_t v) { dma[o / 4] = v; __sync_synchronize(); }
static uint64_t now_ns(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (uint64_t)t.tv_sec * 1000000000ull + (uint64_t)t.tv_nsec; }
static void delay_us(long us) { struct timespec t = { us / 1000000, (us % 1000000) * 1000 }; nanosleep(&t, NULL); }

struct pattern { char name[128], x[512], d[512]; };

static int32_t sext24(uint32_t v) { v &= 0xffffffu; return (v & 0x800000u) ? (int32_t)(v | 0xff000000u) : (int32_t)v; }

static int read_ints(const char *path, int32_t **out, size_t *n_out) {
    FILE *f = fopen(path, "r"); if (!f) { perror(path); return -1; }
    size_t cap = 65536, n = 0; int32_t *v = malloc(cap * sizeof *v); long x;
    if (!v) { fclose(f); return -1; }
    while (fscanf(f, "%ld", &x) == 1) {
        if (n == cap) { cap *= 2; int32_t *p = realloc(v, cap * sizeof *v); if (!p) { free(v); fclose(f); return -1; } v = p; }
        v[n++] = (int32_t)x;
    }
    fclose(f); *out = v; *n_out = n; return 0;
}

static int read_hex(const char *path, uint32_t **out, size_t *n_out) {
    FILE *f = fopen(path, "r"); if (!f) { perror(path); return -1; }
    size_t cap = 4096, n = 0; uint32_t *v = malloc(cap * sizeof *v); unsigned long x;
    if (!v) { fclose(f); return -1; }
    while (fscanf(f, "%lx", &x) == 1) {
        if (n == cap) { cap *= 2; uint32_t *p = realloc(v, cap * sizeof *v); if (!p) { free(v); fclose(f); return -1; } v = p; }
        v[n++] = (uint32_t)x & 0xffffffu;
    }
    fclose(f); *out = v; *n_out = n; return 0;
}

static int load_window(unsigned ar, unsigned drg, const uint32_t *v, size_t n) {
    cw(ar, 0); for (size_t i = 0; i < n; i++) cw(drg, v[i]);
    if (cr(ar) != n) { fprintf(stderr, "coefficient window 0x%x count mismatch\n", ar); return -1; }
    return 0;
}

static int dma_transfer(uint64_t src, uint64_t dst, size_t len, unsigned timeout_ms) {
    uint64_t end = now_ns() + (uint64_t)timeout_ms * 1000000ull;
    dw(MM2S_CR, RESET); dw(S2MM_CR, RESET); while ((dr(MM2S_CR) & RESET) || (dr(S2MM_CR) & RESET)) if (now_ns() >= end) return -1;
    dw(MM2S_SR, 0x7000u); dw(S2MM_SR, 0x7000u); dw(S2MM_CR, RUN); dw(S2MM_DA, (uint32_t)dst); dw(S2MM_LEN, (uint32_t)len);
    dw(MM2S_CR, RUN); dw(MM2S_SA, (uint32_t)src); dw(MM2S_LEN, (uint32_t)len);
    while (now_ns() < end) { uint32_t a = dr(MM2S_SR), b = dr(S2MM_SR); if ((a | b) & ERR) return -1; if ((a & IDLE) && (b & IDLE)) return 0; }
    return -1;
}

static int write_wav(const char *path, const int32_t *q23, size_t n, unsigned rate, unsigned bits) {
    FILE *f = fopen(path, "wb"); if (!f) { perror(path); return -1; }
    unsigned bytes = bits / 8; uint32_t data_bytes = (uint32_t)(n * bytes), riff = 36u + data_bytes;
    uint16_t fmt = 1, channels = 1, bps = (uint16_t)bits; uint32_t br = rate * bytes, block = bytes;
    fwrite("RIFF", 1, 4, f); fwrite(&riff, 4, 1, f); fwrite("WAVEfmt ", 1, 8, f); uint32_t fmt_len = 16; fwrite(&fmt_len, 4, 1, f); fwrite(&fmt, 2, 1, f); fwrite(&channels, 2, 1, f); fwrite(&rate, 4, 1, f); fwrite(&br, 4, 1, f); fwrite(&block, 2, 1, f); fwrite(&bps, 2, 1, f); fwrite("data", 1, 4, f); fwrite(&data_bytes, 4, 1, f);
    for (size_t i = 0; i < n; i++) {
        int32_t v = q23[i]; if (bits == 16) { int64_t t = ((int64_t)v * 32767 + (v >= 0 ? (1 << 22) : -(1 << 22))) >> 23; if (t > 32767) t = 32767; if (t < -32768) t = -32768; int16_t s = (int16_t)t; fwrite(&s, 2, 1, f); }
        else { uint32_t u = (uint32_t)v & 0xffffffu; unsigned char b[3] = { (unsigned char)u, (unsigned char)(u >> 8), (unsigned char)(u >> 16) }; fwrite(b, 1, 3, f); }
    }
    int ok = ferror(f) ? -1 : 0; fclose(f); return ok;
}

static void usage(const char *p) {
    fprintf(stderr, "Usage: %s -m patterns.csv -k shat_hex.txt -p s_true_q23_int.txt -o out_dir [-r rate] [-B 16|24] [-n max] [-t timeout]\n", p);
    fprintf(stderr, "CSV rows: name,x_q23_int.txt,d_q23_int.txt (blank/# rows ignored).\n");
}

static int read_manifest(const char *path, struct pattern **out, size_t *n_out) {
    FILE *f = fopen(path, "r"); if (!f) { perror(path); return -1; }
    size_t cap = 8, n = 0; struct pattern *v = calloc(cap, sizeof *v); char line[1200];
    while (fgets(line, sizeof line, f)) {
        char *s = line; while (*s == ' ' || *s == '\t') s++; if (*s == '#' || *s == '\n' || *s == '\0') continue;
        if (n == cap) { cap *= 2; struct pattern *p = realloc(v, cap * sizeof *v); if (!p) { free(v); fclose(f); return -1; } v = p; }
        if (sscanf(s, " %127[^,] , %511[^,] , %511[^\r\n]", v[n].name, v[n].x, v[n].d) != 3) { fprintf(stderr, "bad manifest row: %s", line); free(v); fclose(f); return -1; }
        n++;
    }
    fclose(f); *out = v; *n_out = n; return n ? 0 : -1;
}

int main(int argc, char **argv) {
    const char *manifest = NULL, *shat_path = NULL, *plant_path = NULL, *out_dir = NULL;
    const char *ctrl_uio = "/dev/uio2", *dma_uio = "/dev/uio0", *buf_uio = "/dev/uio1", *buf_sysfs = "/sys/class/uio/uio1/maps/map0";
    unsigned rate = 24000, bits = 16, timeout = 1000; long max_samples = -1; int opt;
    while ((opt = getopt(argc, argv, "m:k:p:o:r:B:n:t:c:u:b:s:")) != -1) { switch (opt) {
        case 'm': manifest = optarg; break; case 'k': shat_path = optarg; break; case 'p': plant_path = optarg; break; case 'o': out_dir = optarg; break;
        case 'r': rate = (unsigned)strtoul(optarg, NULL, 0); break; case 'B': bits = (unsigned)strtoul(optarg, NULL, 0); break; case 'n': max_samples = strtol(optarg, NULL, 0); break; case 't': timeout = (unsigned)strtoul(optarg, NULL, 0); break;
        case 'c': ctrl_uio = optarg; break; case 'u': dma_uio = optarg; break; case 'b': buf_uio = optarg; break; case 's': buf_sysfs = optarg; break; default: usage(argv[0]); return 2; }
    }
    if (!manifest || !shat_path || !plant_path || !out_dir || (bits != 16 && bits != 24)) { usage(argv[0]); return 2; }
    struct pattern *patterns; size_t pattern_n; if (read_manifest(manifest, &patterns, &pattern_n)) return 1;
    uint32_t *shat, *plant; size_t shat_n, plant_n; int32_t *plant_dec;
    if (read_hex(shat_path, &shat, &shat_n) || read_ints(plant_path, &plant_dec, &plant_n)) return 1;
    plant = malloc(plant_n * sizeof *plant); if (!plant) return 1; for (size_t i = 0; i < plant_n; i++) plant[i] = (uint32_t)plant_dec[i] & 0xffffffu; free(plant_dec);
    if (mkdir(out_dir, 0755) && errno != EEXIST) { perror(out_dir); return 1; }
    int cfd = open(ctrl_uio, O_RDWR | O_SYNC), ufd = open(dma_uio, O_RDWR | O_SYNC), bfd = open(buf_uio, O_RDWR | O_SYNC); if (cfd < 0 || ufd < 0 || bfd < 0) { perror("UIO open"); return 1; }
    ctrl = mmap(NULL, CTRL_MAP, PROT_READ | PROT_WRITE, MAP_SHARED, cfd, 0); dma = mmap(NULL, DMA_MAP, PROT_READ | PROT_WRITE, MAP_SHARED, ufd, 0); if (ctrl == MAP_FAILED || dma == MAP_FAILED) { perror("UIO mmap"); return 1; }
    char path[600]; uint64_t phys, map_size; snprintf(path, sizeof path, "%s/addr", buf_sysfs); FILE *f = fopen(path, "r"); if (!f || fscanf(f, "0x%" SCNx64, &phys) != 1) return 1; fclose(f); snprintf(path, sizeof path, "%s/size", buf_sysfs); f = fopen(path, "r"); if (!f || fscanf(f, "0x%" SCNx64, &map_size) != 1) return 1; fclose(f);
    unsigned char *mem = mmap(NULL, (size_t)map_size, PROT_READ | PROT_WRITE, MAP_SHARED, bfd, 0); if (mem == MAP_FAILED) return 1; size_t half = (size_t)map_size / 2; unsigned char *src = mem, *dst = mem + half;
    cw(CTRL_DMA_RESET, 1); delay_us(1000); cw(CTRL_DMA_RESET, 0); if (load_window(CTRL_COEF_ADDR, CTRL_COEF_DATA, shat, shat_n) || load_window(CTRL_DPLANT_COEF_ADDR, CTRL_DPLANT_COEF_DATA, plant, plant_n)) return 1; cw(CTRL_MODE, 1); cw(CTRL_REPLAY_ENABLE, 1);
    for (size_t p = 0; p < pattern_n; p++) {
        int32_t *x, *d; size_t xn, dn; if (read_ints(patterns[p].x, &x, &xn) || read_ints(patterns[p].d, &d, &dn)) return 1; size_t n = xn < dn ? xn : dn; if (max_samples >= 0 && (size_t)max_samples < n) n = (size_t)max_samples; int32_t *e = malloc(n * sizeof *e); if (!e) return 1;
        cw(CTRL_DMA_RESET, 1); delay_us(1000); cw(CTRL_DMA_RESET, 0);
        // The RTL reset clears both coefficient memories as well as the
        // sample histories, so restore the two windows for every pattern.
        if (load_window(CTRL_COEF_ADDR, CTRL_COEF_DATA, shat, shat_n) || load_window(CTRL_DPLANT_COEF_ADDR, CTRL_DPLANT_COEF_DATA, plant, plant_n)) return 1;
        for (size_t base = 0; base < n; base += CHUNK_FRAMES) { size_t chunk = n - base < CHUNK_FRAMES ? n - base : CHUNK_FRAMES; for (size_t i = 0; i < chunk; i++) { uint64_t frame = ((uint64_t)((uint32_t)d[base + i] & 0xffffffu) << 24) | ((uint32_t)x[base + i] & 0xffffffu); memcpy(src + i * FRAME_BYTES, &frame, FRAME_BYTES); } __sync_synchronize(); if (dma_transfer(phys, phys + half, chunk * FRAME_BYTES, timeout)) return 1; for (size_t i = 0; i < chunk; i++) { uint64_t frame; memcpy(&frame, dst + i * FRAME_BYTES, FRAME_BYTES); e[base + i] = sext24((uint32_t)(frame >> 24)); } }
        char before[700], after[700]; snprintf(before, sizeof before, "%s/%s_before.wav", out_dir, patterns[p].name); snprintf(after, sizeof after, "%s/%s_after.wav", out_dir, patterns[p].name); if (write_wav(before, d, n, rate, bits) || write_wav(after, e, n, rate, bits)) return 1; printf("%s: %zu frames -> %s, %s\n", patterns[p].name, n, before, after); free(x); free(d); free(e);
    }
    munmap(mem, (size_t)map_size); munmap((void *)dma, DMA_MAP); munmap((void *)ctrl, CTRL_MAP); close(bfd); close(ufd); close(cfd); free(patterns); free(shat); free(plant); return 0;
}
