// SPDX-License-Identifier: MIT
// Phase-II ZynqMP AXI DMA -> custom RTL -> AXI DMA loopback test.
//
// This program intentionally does not DMA from malloc() memory. It requires a
// physically contiguous udmabuf allocation and a UIO mapping for the AXI DMA
// register bank at 0xA0020000.

#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#define DMA_MAP_SIZE       0x10000u
#define DMA_MAX_LENGTH     0x3fffu /* Current AXI DMA c_sg_length_width = 14. */
#define DMA_CR_RUNSTOP     (1u << 0)
#define DMA_CR_RESET       (1u << 2)
#define DMA_CR_IOC_IRQ_EN  (1u << 12)
#define DMA_CR_ERR_IRQ_EN  (1u << 14)
#define DMA_SR_HALTED      (1u << 0)
#define DMA_SR_IDLE        (1u << 1)
#define DMA_SR_INT_ERR     (1u << 4)
#define DMA_SR_SLV_ERR     (1u << 5)
#define DMA_SR_DEC_ERR     (1u << 6)
#define DMA_SR_SG_INT_ERR  (1u << 8)
#define DMA_SR_SG_SLV_ERR  (1u << 9)
#define DMA_SR_SG_DEC_ERR  (1u << 10)
#define DMA_SR_IOC_IRQ     (1u << 12)
#define DMA_SR_DLY_IRQ     (1u << 13)
#define DMA_SR_ERR_IRQ     (1u << 14)
#define DMA_SR_ERROR_MASK  (DMA_SR_INT_ERR | DMA_SR_SLV_ERR | DMA_SR_DEC_ERR | \
                            DMA_SR_SG_INT_ERR | DMA_SR_SG_SLV_ERR | DMA_SR_SG_DEC_ERR | \
                            DMA_SR_ERR_IRQ)
#define DMA_SR_IRQ_MASK    (DMA_SR_IOC_IRQ | DMA_SR_DLY_IRQ | DMA_SR_ERR_IRQ)

#define MM2S_DMACR         0x00u
#define MM2S_DMASR         0x04u
#define MM2S_SA            0x18u
#define MM2S_SA_MSB        0x1cu
#define MM2S_LENGTH        0x28u
#define S2MM_DMACR         0x30u
#define S2MM_DMASR         0x34u
#define S2MM_DA            0x48u
#define S2MM_DA_MSB        0x4cu
#define S2MM_LENGTH        0x58u

struct options {
    const char *uio_dev;
    const char *dma_dev;
    const char *sysfs_dir;
    size_t frames;
    unsigned iterations;
    unsigned timeout_ms;
};

static volatile uint32_t *regs;

static uint32_t reg_read(unsigned offset)
{
    return regs[offset / sizeof(uint32_t)];
}

static void reg_write(unsigned offset, uint32_t value)
{
    regs[offset / sizeof(uint32_t)] = value;
    __sync_synchronize();
}

static uint64_t monotonic_ms(void)
{
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
        perror("clock_gettime");
        exit(EXIT_FAILURE);
    }
    return (uint64_t)ts.tv_sec * 1000u + (uint64_t)ts.tv_nsec / 1000000u;
}

static int read_u64_file(const char *path, uint64_t *value)
{
    FILE *fp = fopen(path, "r");
    char text[80];
    char *end;
    unsigned long long parsed;

    if (!fp)
        return -1;
    if (!fgets(text, sizeof(text), fp)) {
        fclose(fp);
        return -1;
    }
    fclose(fp);
    errno = 0;
    parsed = strtoull(text, &end, 0);
    if (errno || end == text)
        return -1;
    *value = (uint64_t)parsed;
    return 0;
}

static int write_text_file(const char *path, const char *text)
{
    int fd = open(path, O_WRONLY);
    size_t length = strlen(text);
    ssize_t count;

    if (fd < 0)
        return -1;
    count = write(fd, text, length);
    close(fd);
    return count == (ssize_t)length ? 0 : -1;
}

static int udmabuf_sync(const char *dir, size_t offset, size_t size,
                        unsigned direction, bool for_device)
{
    char path[512];
    char value[64];

#define WRITE_ATTR(name, format, item) do {                                      \
    snprintf(path, sizeof(path), "%s/%s", dir, name);                           \
    snprintf(value, sizeof(value), format, item);                                \
    if (write_text_file(path, value) != 0) {                                     \
        fprintf(stderr, "cannot write %s: %s\n", path, strerror(errno));        \
        return -1;                                                               \
    }                                                                            \
} while (0)

    WRITE_ATTR("sync_offset", "%zu", offset);
    WRITE_ATTR("sync_size", "%zu", size);
    WRITE_ATTR("sync_direction", "%u", direction);
    snprintf(path, sizeof(path), "%s/%s", dir,
             for_device ? "sync_for_device" : "sync_for_cpu");
    if (write_text_file(path, "1") != 0) {
        fprintf(stderr, "cannot write %s: %s\n", path, strerror(errno));
        return -1;
    }
#undef WRITE_ATTR
    return 0;
}

static uint64_t test_frame(size_t n, unsigned iteration)
{
    uint32_t left = (0x800000u + (uint32_t)n + iteration * 17u) & 0xffffffu;
    uint32_t right = (0x7fffffu - (uint32_t)(n * 3u) - iteration) & 0xffffffu;
    return ((uint64_t)0x5au << 56) | ((uint64_t)right << 32) |
           ((uint64_t)0xa5u << 24) | left;
}

static void describe_status(const char *name, uint32_t status)
{
    fprintf(stderr, "%s status 0x%08" PRIx32 ":%s%s%s%s%s%s%s%s%s\n",
            name, status,
            status & DMA_SR_HALTED ? " halted" : "",
            status & DMA_SR_IDLE ? " idle" : "",
            status & DMA_SR_INT_ERR ? " internal-error" : "",
            status & DMA_SR_SLV_ERR ? " slave-error" : "",
            status & DMA_SR_DEC_ERR ? " decode-error" : "",
            status & DMA_SR_SG_INT_ERR ? " sg-internal-error" : "",
            status & DMA_SR_SG_SLV_ERR ? " sg-slave-error" : "",
            status & DMA_SR_SG_DEC_ERR ? " sg-decode-error" : "",
            status & DMA_SR_IOC_IRQ ? " complete" : "");
}

static int reset_channel(unsigned control, unsigned status, unsigned timeout_ms)
{
    uint64_t deadline = monotonic_ms() + timeout_ms;
    reg_write(control, DMA_CR_RESET);
    while (reg_read(control) & DMA_CR_RESET) {
        if (monotonic_ms() >= deadline) {
            describe_status("reset timeout", reg_read(status));
            return -1;
        }
    }
    reg_write(status, DMA_SR_IRQ_MASK);
    return 0;
}

static int wait_for_dma(unsigned timeout_ms)
{
    uint64_t deadline = monotonic_ms() + timeout_ms;
    for (;;) {
        uint32_t mm2s = reg_read(MM2S_DMASR);
        uint32_t s2mm = reg_read(S2MM_DMASR);

        if ((mm2s | s2mm) & DMA_SR_ERROR_MASK) {
            describe_status("MM2S", mm2s);
            describe_status("S2MM", s2mm);
            return -1;
        }
        if ((mm2s & DMA_SR_IDLE) && (s2mm & DMA_SR_IDLE))
            return 0;
        if (monotonic_ms() >= deadline) {
            fprintf(stderr, "DMA completion timeout\n");
            describe_status("MM2S", mm2s);
            describe_status("S2MM", s2mm);
            return -1;
        }
    }
}

static int run_transfer(uint64_t src_phys, uint64_t dst_phys, size_t bytes,
                        unsigned timeout_ms)
{
    uint32_t run = DMA_CR_RUNSTOP | DMA_CR_IOC_IRQ_EN | DMA_CR_ERR_IRQ_EN;

    if (reset_channel(MM2S_DMACR, MM2S_DMASR, timeout_ms) != 0 ||
        reset_channel(S2MM_DMACR, S2MM_DMASR, timeout_ms) != 0)
        return -1;

    /* Arm the receive channel before allowing MM2S to produce a frame. */
    reg_write(S2MM_DMACR, run);
    reg_write(S2MM_DA, (uint32_t)dst_phys);
    reg_write(S2MM_DA_MSB, (uint32_t)(dst_phys >> 32));
    reg_write(S2MM_LENGTH, (uint32_t)bytes);

    reg_write(MM2S_DMACR, run);
    reg_write(MM2S_SA, (uint32_t)src_phys);
    reg_write(MM2S_SA_MSB, (uint32_t)(src_phys >> 32));
    reg_write(MM2S_LENGTH, (uint32_t)bytes);

    return wait_for_dma(timeout_ms);
}

static void usage(const char *program)
{
    fprintf(stderr,
            "Usage: %s [--uio DEV] [--udmabuf DEV] [--sysfs DIR]\n"
            "          [--frames N] [--iterations N] [--timeout-ms N]\n"
            "Defaults: /dev/uio0, /dev/udmabuf0,\n"
            "          /sys/class/u-dma-buf/udmabuf0, 257 frames, 1 iteration\n",
            program);
}

static unsigned parse_unsigned(const char *text, const char *name)
{
    char *end;
    unsigned long value;
    errno = 0;
    value = strtoul(text, &end, 0);
    if (errno || *text == '\0' || *end != '\0' || value == 0 || value > UINT32_MAX) {
        fprintf(stderr, "invalid %s: %s\n", name, text);
        exit(EXIT_FAILURE);
    }
    return (unsigned)value;
}

int main(int argc, char **argv)
{
    struct options opt = {
        .uio_dev = "/dev/uio0",
        .dma_dev = "/dev/udmabuf0",
        .sysfs_dir = "/sys/class/u-dma-buf/udmabuf0",
        .frames = 257,
        .iterations = 1,
        .timeout_ms = 1000,
    };
    char path[512];
    uint64_t phys_addr, buffer_size_u64;
    size_t buffer_size, half_size, bytes;
    uint8_t *buffer;
    uint64_t *source, *destination;
    int uio_fd, dma_fd;
    unsigned iteration;
    int result = EXIT_FAILURE;

    for (int i = 1; i < argc; ++i) {
        if (!strcmp(argv[i], "--help")) {
            usage(argv[0]);
            return EXIT_SUCCESS;
        } else if (!strcmp(argv[i], "--uio") && ++i < argc) opt.uio_dev = argv[i];
        else if (!strcmp(argv[i], "--udmabuf") && ++i < argc) opt.dma_dev = argv[i];
        else if (!strcmp(argv[i], "--sysfs") && ++i < argc) opt.sysfs_dir = argv[i];
        else if (!strcmp(argv[i], "--frames") && ++i < argc)
            opt.frames = parse_unsigned(argv[i], "frame count");
        else if (!strcmp(argv[i], "--iterations") && ++i < argc)
            opt.iterations = parse_unsigned(argv[i], "iteration count");
        else if (!strcmp(argv[i], "--timeout-ms") && ++i < argc)
            opt.timeout_ms = parse_unsigned(argv[i], "timeout");
        else {
            usage(argv[0]);
            return EXIT_FAILURE;
        }
    }

    snprintf(path, sizeof(path), "%s/phys_addr", opt.sysfs_dir);
    if (read_u64_file(path, &phys_addr) != 0) {
        fprintf(stderr, "cannot read udmabuf physical address from %s\n", path);
        return EXIT_FAILURE;
    }
    snprintf(path, sizeof(path), "%s/size", opt.sysfs_dir);
    if (read_u64_file(path, &buffer_size_u64) != 0 || buffer_size_u64 > SIZE_MAX) {
        fprintf(stderr, "cannot read valid udmabuf size from %s\n", path);
        return EXIT_FAILURE;
    }
    buffer_size = (size_t)buffer_size_u64;
    half_size = (buffer_size / 2u) & ~(size_t)4095u;
    bytes = opt.frames * sizeof(uint64_t);
    if (opt.frames > UINT32_MAX / sizeof(uint64_t) || half_size == 0 ||
        bytes > half_size || bytes > DMA_MAX_LENGTH) {
        fprintf(stderr, "requested transfer does not fit in two udmabuf halves\n");
        fprintf(stderr, "current DMA maximum is %u bytes (%u complete frames)\n",
                DMA_MAX_LENGTH, DMA_MAX_LENGTH / 8u);
        return EXIT_FAILURE;
    }

    uio_fd = open(opt.uio_dev, O_RDWR | O_SYNC);
    if (uio_fd < 0) {
        fprintf(stderr, "cannot open %s: %s\n", opt.uio_dev, strerror(errno));
        return EXIT_FAILURE;
    }
    regs = mmap(NULL, DMA_MAP_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, uio_fd, 0);
    if (regs == MAP_FAILED) {
        fprintf(stderr, "cannot map %s: %s\n", opt.uio_dev, strerror(errno));
        close(uio_fd);
        return EXIT_FAILURE;
    }

    dma_fd = open(opt.dma_dev, O_RDWR | O_SYNC);
    if (dma_fd < 0) {
        fprintf(stderr, "cannot open %s: %s\n", opt.dma_dev, strerror(errno));
        munmap((void *)regs, DMA_MAP_SIZE);
        close(uio_fd);
        return EXIT_FAILURE;
    }
    buffer = mmap(NULL, buffer_size, PROT_READ | PROT_WRITE, MAP_SHARED, dma_fd, 0);
    if (buffer == MAP_FAILED) {
        fprintf(stderr, "cannot map %s: %s\n", opt.dma_dev, strerror(errno));
        close(dma_fd);
        munmap((void *)regs, DMA_MAP_SIZE);
        close(uio_fd);
        return EXIT_FAILURE;
    }
    source = (uint64_t *)buffer;
    destination = (uint64_t *)(buffer + half_size);

    printf("DMA regs=%s, buffer=%s phys=0x%016" PRIx64 " size=%zu\n",
           opt.uio_dev, opt.dma_dev, phys_addr, buffer_size);
    printf("Testing %zu frames (%zu bytes), %u iteration(s)\n",
           opt.frames, bytes, opt.iterations);

    for (iteration = 0; iteration < opt.iterations; ++iteration) {
        size_t bad = 0;
        for (size_t i = 0; i < opt.frames; ++i) {
            source[i] = test_frame(i, iteration);
            destination[i] = UINT64_C(0xdeadbeefdeadbeef);
        }
        if (udmabuf_sync(opt.sysfs_dir, 0, bytes, 1, true) != 0 ||
            udmabuf_sync(opt.sysfs_dir, half_size, bytes, 2, true) != 0)
            goto cleanup;

        if (run_transfer(phys_addr, phys_addr + half_size, bytes, opt.timeout_ms) != 0)
            goto cleanup;

        if (udmabuf_sync(opt.sysfs_dir, half_size, bytes, 2, false) != 0)
            goto cleanup;
        for (size_t i = 0; i < opt.frames; ++i) {
            if (destination[i] != source[i]) {
                if (bad < 8)
                    fprintf(stderr,
                            "mismatch iteration %u frame %zu: got %016" PRIx64
                            " expected %016" PRIx64 "\n",
                            iteration, i, destination[i], source[i]);
                ++bad;
            }
        }
        if (bad) {
            fprintf(stderr, "FAIL: iteration %u has %zu mismatched frames\n",
                    iteration, bad);
            goto cleanup;
        }
        printf("PASS: iteration %u, %zu frames bit-exact\n", iteration, opt.frames);
    }

    printf("PASS: all %u Phase-II DMA loopback iteration(s) completed\n", opt.iterations);
    result = EXIT_SUCCESS;

cleanup:
    reset_channel(MM2S_DMACR, MM2S_DMASR, opt.timeout_ms);
    reset_channel(S2MM_DMACR, S2MM_DMASR, opt.timeout_ms);
    munmap(buffer, buffer_size);
    close(dma_fd);
    munmap((void *)regs, DMA_MAP_SIZE);
    close(uio_fd);
    return result;
}
