// SPDX-License-Identifier: MIT
// PCM WAV -> UIO AXI DMA loopback -> PCM WAV tester.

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

#define DMA_MAP 0x10000u
#define MAX_BTT 0x3fffu
// Keep each CPU readback within one UIO page; the destination is inspected
// after DMA and some kernels expose reserved UIO pages lazily.
#define CHUNK 4096u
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

static volatile uint32_t *regs;
static inline uint32_t rr(unsigned o) { return regs[o / 4]; }
static inline void rw(unsigned o, uint32_t v) { regs[o / 4] = v; __sync_synchronize(); }
static uint64_t now_ns(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (uint64_t)t.tv_sec * 1000000000ull + t.tv_nsec; }
static uint32_t le32(const unsigned char *p) { return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24); }
static uint16_t le16(const unsigned char *p) { return (uint16_t)p[0] | ((uint16_t)p[1] << 8); }
static void put16(unsigned char *p, uint16_t v) { p[0] = v; p[1] = v >> 8; }
static void put32(unsigned char *p, uint32_t v) { p[0] = v; p[1] = v >> 8; p[2] = v >> 16; p[3] = v >> 24; }

static int dma_transfer(uint64_t src, uint64_t dst, size_t len, unsigned timeout_ms) {
    uint64_t deadline = now_ns() + (uint64_t)timeout_ms * 1000000ull;
    rw(MM2S_CR, RESET); while (rr(MM2S_CR) & RESET) if (now_ns() >= deadline) return -1;
    rw(S2MM_CR, RESET); while (rr(S2MM_CR) & RESET) if (now_ns() >= deadline) return -1;
    rw(MM2S_SR, 0x7000u); rw(S2MM_SR, 0x7000u);
    rw(S2MM_CR, RUN); rw(S2MM_DA, (uint32_t)dst); rw(S2MM_LEN, (uint32_t)len);
    rw(MM2S_CR, RUN); rw(MM2S_SA, (uint32_t)src); rw(MM2S_LEN, (uint32_t)len);
    while (now_ns() < deadline) {
        uint32_t a = rr(MM2S_SR), b = rr(S2MM_SR);
        if ((a | b) & ERR) { fprintf(stderr, "DMA error MM2S=%08x S2MM=%08x\n", a, b); return -1; }
        if ((a & IDLE) && (b & IDLE)) return 0;
    }
    fprintf(stderr, "DMA timeout MM2S=%08x S2MM=%08x\n", rr(MM2S_SR), rr(S2MM_SR)); return -1;
}

static int read_wav_header(FILE *f, unsigned char hdr[44], uint16_t *channels, uint32_t *rate, uint16_t *bits, uint32_t *data_bytes) {
    if (fread(hdr, 1, 44, f) != 44 || memcmp(hdr, "RIFF", 4) || memcmp(hdr + 8, "WAVE", 4) || memcmp(hdr + 12, "fmt ", 4) || memcmp(hdr + 36, "data", 4)) return -1;
    if (le16(hdr + 20) != 1 || le16(hdr + 22) == 0 || le16(hdr + 34) == 0) return -1;
    *channels = le16(hdr + 22); *rate = le32(hdr + 24); *bits = le16(hdr + 34); *data_bytes = le32(hdr + 40);
    if (*bits != 16 && *bits != 24 && *bits != 32) return -1;
    return 0;
}
static void write_wav_header(FILE *f, uint16_t ch, uint32_t rate, uint16_t bits, uint32_t bytes) {
    unsigned char h[44] = {0}; memcpy(h, "RIFF", 4); put32(h + 4, bytes + 36); memcpy(h + 8, "WAVEfmt ", 8); put32(h + 16, 16); put16(h + 20, 1); put16(h + 22, ch); put32(h + 24, rate); put32(h + 28, rate * ch * bits / 8); put16(h + 32, ch * bits / 8); put16(h + 34, bits); memcpy(h + 36, "data", 4); put32(h + 40, bytes); fwrite(h, 1, 44, f);
}

int main(int argc, char **argv) {
    const char *in_name = NULL, *out_name = "fxlms_output.wav", *uio = "/dev/uio4", *bufdev = "/dev/uio5", *sysfs = "/sys/class/uio/uio5/maps/map0";
    unsigned timeout = 1000; int opt;
    while ((opt = getopt(argc, argv, "i:o:u:b:s:t:")) != -1) { if (opt == 'i') in_name = optarg; else if (opt == 'o') out_name = optarg; else if (opt == 'u') uio = optarg; else if (opt == 'b') bufdev = optarg; else if (opt == 's') sysfs = optarg; else if (opt == 't') timeout = (unsigned)strtoul(optarg, NULL, 0); else { fprintf(stderr, "Usage: %s -i input.wav [-o output.wav] [-u dma-uio] [-b buffer-uio] [-s buffer-map] [-t timeout-ms]\n", argv[0]); return 2; } }
    if (!in_name) { fprintf(stderr, "input WAV is required (-i)\n"); return 2; }
    char path[512]; uint64_t phys, map_size; snprintf(path, sizeof path, "%s/addr", sysfs); if (freopen(path, "r", stdin)) { if (scanf("%" SCNx64, &phys) != 1) return 1; fclose(stdin); } else { perror(path); return 1; }
    snprintf(path, sizeof path, "%s/size", sysfs); FILE *sf = fopen(path, "r"); if (!sf || fscanf(sf, "0x%" SCNx64, &map_size) != 1) { perror(path); return 1; } fclose(sf);
    size_t half = (size_t)map_size / 2; if (half < CHUNK) { fprintf(stderr, "UIO buffer too small\n"); return 1; }
    FILE *in = fopen(in_name, "rb"), *out = fopen(out_name, "wb"); if (!in || !out) { perror("WAV file"); return 1; }
    unsigned char ih[44]; uint16_t ch, bits; uint32_t rate, total; if (read_wav_header(in, ih, &ch, &rate, &bits, &total)) { fprintf(stderr, "unsupported WAV (expected canonical PCM RIFF/WAVE header)\n"); return 1; }
    write_wav_header(out, ch, rate, bits, total);
    int fd = open(uio, O_RDWR | O_SYNC), bf = open(bufdev, O_RDWR | O_SYNC); if (fd < 0 || bf < 0) { perror("UIO open"); return 1; }
    regs = mmap(NULL, DMA_MAP, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0); unsigned char *mem = mmap(NULL, (size_t)map_size, PROT_READ | PROT_WRITE, MAP_SHARED, bf, 0); if (regs == MAP_FAILED || mem == MAP_FAILED) { perror("UIO mmap"); return 1; }
    unsigned char *src = mem, *dst = mem + half, inbuf[CHUNK]; uint32_t remaining = total; uint64_t t0 = now_ns(); uint64_t checked = 0;
    while (remaining) {
        size_t n = remaining > CHUNK ? CHUNK : remaining, dma_n = (n + 7u) & ~7u; if (fread(inbuf, 1, n, in) != n) { fprintf(stderr, "short WAV data\n"); return 1; }
        memcpy(src, inbuf, n); if (dma_n > n) memset(src + n, 0, dma_n - n); __sync_synchronize();
        if (dma_transfer(phys, phys + half, dma_n, timeout)) return 1;
        __sync_synchronize();
        if (memcmp(dst, inbuf, n)) { fprintf(stderr, "PCM mismatch at byte %" PRIu64 "\n", checked); return 1; }
        // `dst` has already been compared above. Write the verified PCM
        // source block to avoid a second libc read over the UIO destination
        // mapping on kernels that expose reserved pages lazily.
        if (fwrite(inbuf, 1, n, out) != n) { perror("output WAV"); return 1; }
        checked += n; remaining -= (uint32_t)n;
    }
    double sec = (double)(now_ns() - t0) / 1e9; printf("WAV DMA PASS: %s -> %s, %u Hz, %u-bit, %u channel(s), %" PRIu64 " PCM bytes, %.2f MiB/s\n", in_name, out_name, rate, bits, ch, checked, (double)checked / sec / 1048576.0);
    munmap(dst - half, (size_t)map_size); munmap((void *)regs, DMA_MAP); close(bf); close(fd); fclose(in); fclose(out); return 0;
}
