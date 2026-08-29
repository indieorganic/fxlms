// SPDX-License-Identifier: MIT
// UIO-only AXI DMA throughput benchmark for the Phase-II loopback.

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
#include <ctype.h>
#include <unistd.h>

#define MAP_LEN 0x10000u
#define MAX_BTT 0x3fffu
#define CHUNK_BTT (MAX_BTT & ~7u)
#define MM2S_CR 0x00u
#define MM2S_SR 0x04u
#define MM2S_SA 0x18u
#define MM2S_LEN 0x28u
#define S2MM_CR 0x30u
#define S2MM_SR 0x34u
#define S2MM_DA 0x48u
#define S2MM_LEN 0x58u
#define RUNSTOP 1u
#define RESET 4u
#define IDLE 2u
#define ERR (0x70u | 0x700u)

static volatile uint32_t *r;
static inline uint32_t rd(unsigned o) { return r[o / 4]; }
static inline void wr(unsigned o, uint32_t v) { r[o / 4] = v; __sync_synchronize(); }
static uint64_t ns(void) {
    struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t);
    return (uint64_t)t.tv_sec * 1000000000ull + (uint64_t)t.tv_nsec;
}
static uint64_t number(const char *p) {
    char *e; errno = 0; while (isspace((unsigned char)*p)) ++p;
    uint64_t v = strtoull(p, &e, 0);
    while (isspace((unsigned char)*e)) ++e;
    if (errno || *p == '\0' || *e) { fprintf(stderr, "invalid number: %s\n", p); exit(2); }
    return v;
}
static int file_number(const char *path, uint64_t *v) {
    FILE *f = fopen(path, "r"); char b[80];
    if (!f || !fgets(b, sizeof b, f)) { if (f) fclose(f); return -1; }
    fclose(f); *v = number(b); return 0;
}
static int dma_once(uint64_t src, uint64_t dst, size_t len, unsigned timeout_ms) {
    uint64_t end = ns() + (uint64_t)timeout_ms * 1000000ull;
    wr(MM2S_CR, RESET);
    while (rd(MM2S_CR) & RESET) if (ns() >= end) return -1;
    wr(S2MM_CR, RESET);
    while (rd(S2MM_CR) & RESET) if (ns() >= end) return -1;
    wr(MM2S_SR, 0x00007000u);
    wr(S2MM_SR, 0x00007000u);
    wr(S2MM_CR, RUNSTOP); wr(S2MM_DA, (uint32_t)dst); wr(S2MM_LEN, (uint32_t)len);
    wr(MM2S_CR, RUNSTOP); wr(MM2S_SA, (uint32_t)src); wr(MM2S_LEN, (uint32_t)len);
    while (ns() < end) {
        uint32_t a = rd(MM2S_SR), b = rd(S2MM_SR);
        if ((a | b) & ERR) { fprintf(stderr, "DMA error MM2S=%08x S2MM=%08x\n", a, b); return -1; }
        if ((a & IDLE) && (b & IDLE)) return 0;
    }
    fprintf(stderr, "DMA timeout MM2S=%08x S2MM=%08x\n", rd(MM2S_SR), rd(S2MM_SR));
    return -1;
}
int main(int argc, char **argv) {
    const char *dev = "/dev/uio4", *bufdev = "/dev/uio5", *sysfs = "/sys/class/uio/uio5/maps/map0";
    size_t bytes = 1024 * 1024; unsigned loops = 100, timeout = 1000;
    for (int i = 1; i < argc; ++i) {
        if (!strcmp(argv[i], "--uio") && i + 1 < argc) dev = argv[++i];
        else if (!strcmp(argv[i], "--buffer-uio") && i + 1 < argc) bufdev = argv[++i];
        else if (!strcmp(argv[i], "--buffer-sysfs") && i + 1 < argc) sysfs = argv[++i];
        else if (!strcmp(argv[i], "--bytes") && i + 1 < argc) bytes = (size_t)number(argv[++i]);
        else if (!strcmp(argv[i], "--loops") && i + 1 < argc) loops = (unsigned)number(argv[++i]);
        else if (!strcmp(argv[i], "--timeout-ms") && i + 1 < argc) timeout = (unsigned)number(argv[++i]);
        else { fprintf(stderr, "Usage: %s [--bytes N] [--loops N] [--uio DEV] [--buffer-uio DEV] [--buffer-sysfs DIR]\n", argv[0]); return 2; }
    }
    char path[512]; uint64_t base, map_size;
    snprintf(path, sizeof path, "%s/addr", sysfs); if (file_number(path, &base)) { perror(path); return 1; }
    snprintf(path, sizeof path, "%s/size", sysfs); if (file_number(path, &map_size)) { perror(path); return 1; }
    size_t half = (size_t)map_size / 2u; if (!half || bytes > half || bytes < 8 || (bytes & 7u)) { fprintf(stderr, "bytes must be at least 8, 8-byte aligned, and fit in one half of the UIO buffer (%zu)\n", half); return 1; }
    int fd = open(dev, O_RDWR | O_SYNC), bf = open(bufdev, O_RDWR | O_SYNC); if (fd < 0 || bf < 0) { perror("open UIO"); return 1; }
    r = mmap(NULL, MAP_LEN, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0); uint8_t *m = mmap(NULL, (size_t)map_size, PROT_READ | PROT_WRITE, MAP_SHARED, bf, 0);
    if (r == MAP_FAILED || m == MAP_FAILED) { perror("mmap UIO"); return 1; }
    for (size_t i = 0; i < bytes; ++i)
        m[i] = (uint8_t)(i * 37u + 11u);
    __sync_synchronize();
    uint64_t t0 = ns();
    for (unsigned i = 0; i < loops; ++i) {
        for (size_t offset = 0; offset < bytes; offset += CHUNK_BTT) {
            size_t chunk = bytes - offset;
            if (chunk > CHUNK_BTT) chunk = CHUNK_BTT;
            if (dma_once(base + offset, base + half + offset, chunk, timeout)) return 1;
        }
    }
    uint64_t elapsed = ns() - t0;
    double moved = (double)bytes * loops; double sec = (double)elapsed / 1e9;
    printf("DMA benchmark: %zu bytes x %u loops, %.3f ms, %.2f MiB/s (%.2f MB/s)\n", bytes, loops, (double)elapsed / 1e6, moved / sec / 1048576.0, moved / sec / 1000000.0);
    munmap((void *)r, MAP_LEN); munmap(m, (size_t)map_size); close(bf); close(fd); return 0;
}
