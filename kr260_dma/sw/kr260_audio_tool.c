// SPDX-License-Identifier: MIT
// KR260 UIO-driven WAV playback and fixed-length capture, ported from
// fpga/audio_dma's sw/i2s_wav_tool.c: a plain axi_dma (simple/non-SG mode,
// exposed via UIO, not the xilinx_dma kernel driver -- see kr260_top.sv's
// header comment) is driven directly by mmap'ing its AXI-Lite registers and
// polling MM2S_SR/S2MM_SR, exactly like the original tool's mm2s_transfer()/
// s2mm_transfer(). The DMA source/destination buffer comes from the
// u-dma-buf kernel module instead of a PetaLinux reserved-memory region
// (KR260's stock Ubuntu/xmutil image has no such reservation for a
// dynamically loaded overlay app) -- same idea (a physically-contiguous,
// userspace-mappable buffer with its physical address in sysfs), different
// sysfs layout (/sys/class/u-dma-buf/<name>/phys_addr, not
// /sys/class/uio/uioN/maps/map0/addr).
//
// Frame format is unchanged from the original: one 64-bit beat per stereo
// frame, left in bits [23:0], right in bits [55:32] (see
// i2s_playback_stream.sv/i2s_record_stream.sv). This design has no MODE
// register or FxLMS core -- REPLAY_ENABLE/RECORD_ENABLE directly gate the
// one playback path and one record path.
//
// Control/status is a plain Xilinx axi_gpio, not a hand-written AXI4-Lite
// register block -- the original custom kr260_audio_ctrl_regs.sv hung the
// whole board on every single register access on real hardware (passed
// simulation fine; an axi_gpio swapped onto the identical UIO/bridging path
// worked immediately), so it was dropped in favor of this proven IP. See
// kr260_top.sv's gpio_ctrl_out/gpio_status_in comment for the bit map.

#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

// Both UIO resources decode a real 4KB AXI-Lite register footprint (axi_gpio
// and axi_dma_0 alike -- confirmed in the generated device tree's "reg"
// property). mmap()'ing more than the UIO resource's actual size can fail
// outright.
#define CTRL_MAP 0x1000u
#define DMA_MAP 0x1000u
#define FRAME_BYTES 8u
#define CHUNK_FRAMES 2000u
#define RECORD_CHUNK_FRAMES 1u /* the record path asserts TLAST on every frame */

// axi_gpio dual-channel register map: channel 1 (GPIO_DATA, all-outputs) is
// the 4-bit control word; channel 2 (GPIO2_DATA, all-inputs) is the 8-bit
// status word. See kr260_top.sv's gpio_ctrl_out/gpio_status_in comment.
#define GPIO_DATA 0x0000u
#define GPIO2_DATA 0x0008u
#define CTRL_BIT_AUDIO_ENABLE 0u
#define CTRL_BIT_REPLAY_ENABLE 1u
#define CTRL_BIT_RECORD_ENABLE 2u
#define CTRL_BIT_DMA_RESET 3u
#define STATUS_BIT_AUDIO_CLK_LOCKED 0u
#define STATUS_BIT_PLAYBACK_OVERFLOW 1u
#define STATUS_BIT_PLAYBACK_UNDERFLOW 2u
#define STATUS_BIT_RECORD_OVERFLOW 3u
#define STATUS_BIT_RECORD_UNDERFLOW 4u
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
static uint32_t ctrl_shadow; /* axi_gpio's GPIO_DATA is write-only in effect: it packs
                                 four independently-set enable/reset bits, so a
                                 read-modify-write needs a software-held copy rather
                                 than reading back the register itself. */
static inline uint32_t status_read(void) { return ctrl[GPIO2_DATA / 4]; }
static inline void ctrl_write_bit(unsigned bit, int val) {
    if (val) ctrl_shadow |= (1u << bit); else ctrl_shadow &= ~(1u << bit);
    ctrl[GPIO_DATA / 4] = ctrl_shadow; __sync_synchronize();
}
static inline uint32_t dr(unsigned o) { return dma[o / 4]; }
static inline void dw(unsigned o, uint32_t v) { dma[o / 4] = v; __sync_synchronize(); }
static uint64_t now_ns(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (uint64_t)t.tv_sec * 1000000000ull + t.tv_nsec; }
static void delay_ms(unsigned ms) { struct timespec t = {ms / 1000, (long)(ms % 1000) * 1000000L}; nanosleep(&t, NULL); }
static int32_t sext24(uint32_t v) { v &= 0xffffffu; return (v & 0x800000u) ? (int32_t)(v | 0xff000000u) : (int32_t)v; }

struct wav { unsigned rate, bits, channels; size_t frames; uint8_t *data; size_t bytes; };
static uint32_t le32(const uint8_t *p) { return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24); }
static uint16_t le16(const uint8_t *p) { return (uint16_t)(p[0] | ((uint16_t)p[1] << 8)); }

static int read_wav(const char *path, struct wav *w) {
    memset(w, 0, sizeof *w); FILE *f = fopen(path, "rb"); if (!f) { perror(path); return -1; }
    uint8_t h[12]; if (fread(h, 1, 12, f) != 12 || memcmp(h, "RIFF", 4) || memcmp(h + 8, "WAVE", 4)) { fprintf(stderr, "%s: not RIFF/WAVE\n", path); fclose(f); return -1; }
    int got_fmt = 0, got_data = 0; uint16_t block = 0;
    while (!got_data) {
        uint8_t ch[8]; if (fread(ch, 1, 8, f) != 8) break; uint32_t n = le32(ch + 4);
        if (!memcmp(ch, "fmt ", 4)) { uint8_t b[40]; if (n < 16 || n > sizeof b || fread(b, 1, n, f) != n) break; if (le16(b) != 1) { fprintf(stderr, "%s: only PCM WAV is supported\n", path); fclose(f); return -1; } w->channels = le16(b + 2); w->rate = le32(b + 4); block = le16(b + 12); w->bits = le16(b + 14); got_fmt = 1; }
        else if (!memcmp(ch, "data", 4)) { w->data = malloc(n); if (!w->data || fread(w->data, 1, n, f) != n) { free(w->data); fclose(f); return -1; } w->bytes = n; got_data = 1; }
        else if (fseek(f, n + (n & 1u), SEEK_CUR)) break;
    }
    fclose(f); if (!got_fmt || !got_data || (w->channels != 1 && w->channels != 2) || (w->bits != 16 && w->bits != 24) || block != w->channels * w->bits / 8 || w->rate != 24000) { fprintf(stderr, "%s: require 24 kHz mono/stereo 16/24-bit PCM WAV\n", path); free(w->data); return -1; }
    w->frames = w->bytes / block; return 0;
}

static int32_t wav_sample(const struct wav *w, size_t frame, unsigned channel) {
    size_t bps = w->bits / 8, off = frame * w->channels * bps + channel * bps; const uint8_t *p = w->data + off;
    if (w->bits == 16) return (int32_t)(int16_t)le16(p) << 8;
    return sext24((uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16));
}

static int write_wav(const char *path, const int32_t *samples, size_t n, unsigned bits) {
    FILE *f = fopen(path, "wb"); if (!f) { perror(path); return -1; } unsigned bps = bits / 8; uint32_t data_n = (uint32_t)(n * bps), riff_n = 36u + data_n;
    uint16_t fmt = 1, channels = 1, block = (uint16_t)bps, depth = (uint16_t)bits; uint32_t rate = 24000, byte_rate = rate * bps;
    fwrite("RIFF", 1, 4, f); fwrite(&riff_n, 4, 1, f); fwrite("WAVEfmt ", 1, 8, f); uint32_t fmt_n = 16; fwrite(&fmt_n, 4, 1, f); fwrite(&fmt, 2, 1, f); fwrite(&channels, 2, 1, f); fwrite(&rate, 4, 1, f); fwrite(&byte_rate, 4, 1, f); fwrite(&block, 2, 1, f); fwrite(&depth, 2, 1, f); fwrite("data", 1, 4, f); fwrite(&data_n, 4, 1, f);
    for (size_t i = 0; i < n; i++) { if (bits == 16) { int64_t v = ((int64_t)samples[i] * 32767 + (samples[i] >= 0 ? (1 << 22) : -(1 << 22))) >> 23; if (v > 32767) v = 32767; if (v < -32768) v = -32768; int16_t s = (int16_t)v; fwrite(&s, 2, 1, f); } else { uint32_t v = (uint32_t)samples[i] & 0xffffffu; uint8_t b[3] = {(uint8_t)v, (uint8_t)(v >> 8), (uint8_t)(v >> 16)}; fwrite(b, 1, 3, f); } }
    int rc = ferror(f) ? -1 : 0; fclose(f); return rc;
}

// do_reset must be 0 when the other channel may be concurrently in flight:
// axi_dma's Reset (RS) bit in EITHER channel's control register resets the
// whole IP core, not just that channel (PG021) -- issuing it from both a
// play and a record thread running concurrently makes each transfer
// destroy the other's in-progress one. Sequential-only callers (cmd_play/
// cmd_record) keep do_reset=1, matching the original, separately-verified
// behavior; cmd_loopback resets the core once up front, then runs both
// channels with do_reset=0.
static int mm2s_transfer(uint64_t src, size_t len, unsigned timeout_ms, int do_reset) {
    uint64_t end = now_ns() + (uint64_t)timeout_ms * 1000000ull;
    if (do_reset) { dw(MM2S_CR, RESET); while (dr(MM2S_CR) & RESET) if (now_ns() >= end) return -1; }
    dw(MM2S_SR, 0x7000u); dw(MM2S_CR, RUN); dw(MM2S_SA, (uint32_t)src); dw(MM2S_LEN, (uint32_t)len); while (now_ns() < end) { uint32_t a = dr(MM2S_SR); if (a & ERR) return -1; if (a & IDLE) return dr(MM2S_LEN) == len ? 0 : -1; } return -1;
}
static int s2mm_transfer(uint64_t dst, size_t len, unsigned timeout_ms, int do_reset) {
    uint64_t end = now_ns() + (uint64_t)timeout_ms * 1000000ull;
    if (do_reset) { dw(S2MM_CR, RESET); while (dr(S2MM_CR) & RESET) if (now_ns() >= end) return -1; }
    dw(S2MM_SR, 0x7000u); dw(S2MM_CR, RUN); dw(S2MM_DA, (uint32_t)dst); dw(S2MM_LEN, (uint32_t)len); while (now_ns() < end) { uint32_t s = dr(S2MM_SR); if (s & ERR) return -1; if (s & IDLE) return dr(S2MM_LEN) == len ? 0 : -1; } return -1;
}

// Maps the control and DMA UIO register windows plus the u-dma-buf transfer
// buffer, reading the buffer's physical address from
// /sys/class/u-dma-buf/<name>/phys_addr (u-dma-buf's own sysfs layout,
// unlike the original tool's /sys/class/uio/uioN/maps/map0/addr).
static int map_buffer(const char *ctrl_uio, const char *dma_uio, const char *buf_dev, const char *phys_sysfs, int *cfd, int *ufd, int *bfd, unsigned char **mem, size_t *map_n, uint64_t *phys) {
    *cfd = open(ctrl_uio, O_RDWR | O_SYNC); *ufd = open(dma_uio, O_RDWR | O_SYNC); *bfd = open(buf_dev, O_RDWR | O_SYNC); if (*cfd < 0 || *ufd < 0 || *bfd < 0) { perror("UIO/udmabuf open"); return -1; }
    ctrl = mmap(NULL, CTRL_MAP, PROT_READ | PROT_WRITE, MAP_SHARED, *cfd, 0); dma = mmap(NULL, DMA_MAP, PROT_READ | PROT_WRITE, MAP_SHARED, *ufd, 0); if (ctrl == MAP_FAILED || dma == MAP_FAILED) { perror("UIO mmap"); return -1; }
    char p[512]; snprintf(p, sizeof p, "%s/phys_addr", phys_sysfs); FILE *f = fopen(p, "r"); if (!f || fscanf(f, "0x%" SCNx64, phys) != 1) return -1; fclose(f); snprintf(p, sizeof p, "%s/size", phys_sysfs); f = fopen(p, "r"); uint64_t n; if (!f || fscanf(f, "%" SCNu64, &n) != 1) return -1; fclose(f); *map_n = (size_t)n; *mem = mmap(NULL, *map_n, PROT_READ | PROT_WRITE, MAP_SHARED, *bfd, 0); return *mem == MAP_FAILED ? -1 : 0;
}

static void reset_core(void) { ctrl_write_bit(CTRL_BIT_DMA_RESET, 1); delay_ms(1); ctrl_write_bit(CTRL_BIT_DMA_RESET, 0); delay_ms(1); }
static int wait_lock(unsigned timeout_ms) { uint64_t end = now_ns() + (uint64_t)timeout_ms * 1000000ull; while (now_ns() < end) { if (status_read() & (1u << STATUS_BIT_AUDIO_CLK_LOCKED)) return 0; delay_ms(10); } return -1; }

static void suffixed_path(char *out, size_t out_sz, const char *base, const char *suffix) {
    const char *slash = strrchr(base, '/'), *dot = strrchr(base, '.');
    if (dot && (!slash || dot > slash)) snprintf(out, out_sz, "%.*s_%s%s", (int)(dot - base), base, suffix, dot);
    else snprintf(out, out_sz, "%s_%s", base, suffix);
}

// Software volume: scales each 24-bit sample by `volume` (1.0 = 100%,
// unity) before it's written to the DMA buffer. There's no gain stage
// anywhere in this design's RTL (kr260_top.sv's playback path is a plain
// DMA->i2s_playback_stream->i2s_tx passthrough), so this is done entirely
// in software on the PCM data itself -- no FPGA rebuild needed. Clamped
// to the signed 24-bit range to avoid wraparound distortion if volume>1.0
// pushes a sample past full scale.
static int32_t apply_volume(int32_t sample, double volume) {
    double scaled = (double)sample * volume;
    if (scaled > 8388607.0) scaled = 8388607.0;
    if (scaled < -8388608.0) scaled = -8388608.0;
    return (int32_t)scaled;
}

static int cmd_play(const char *in, unsigned bits_out, unsigned timeout, double volume, const char *cu, const char *du, const char *bu, const char *su) {
    struct wav w; if (read_wav(in, &w)) return 1; int cfd, ufd, bfd; unsigned char *mem; size_t map_n; uint64_t phys; if (map_buffer(cu, du, bu, su, &cfd, &ufd, &bfd, &mem, &map_n, &phys)) return 1;
    reset_core(); ctrl_write_bit(CTRL_BIT_AUDIO_ENABLE, 1); if (wait_lock(2000)) { fprintf(stderr, "audio clock did not lock\n"); return 1; }
    ctrl_write_bit(CTRL_BIT_REPLAY_ENABLE, 1);
    unsigned char *src = mem; uint32_t status_accum = 0; for (size_t base = 0; base < w.frames; base += CHUNK_FRAMES) { size_t n = w.frames - base < CHUNK_FRAMES ? w.frames - base : CHUNK_FRAMES; for (size_t i = 0; i < n; i++) { int32_t l = apply_volume(wav_sample(&w, base + i, 0), volume), r = apply_volume(w.channels == 2 ? wav_sample(&w, base + i, 1) : wav_sample(&w, base + i, 0), volume); uint64_t frame = ((uint64_t)((uint32_t)r & 0xffffffu) << 32) | ((uint32_t)l & 0xffffffu); memcpy(src + i * FRAME_BYTES, &frame, FRAME_BYTES); } __sync_synchronize(); if (mm2s_transfer(phys, n * FRAME_BYTES, timeout, 1)) { fprintf(stderr, "playback DMA failed\n"); return 1; } status_accum |= status_read(); }
    // gpio_status_in's overflow/underflow bits are live levels, not sticky (kr260_top.sv),
    // so a one-shot read after the transfer loop can miss a transient fault -- poll in small
    // increments across the tail-out wait (same total delay as before) and OR everything together.
    unsigned tail_ms = (unsigned)((w.frames * 1000ull) / 24000ull + 100); for (unsigned waited = 0; waited < tail_ms; waited += 5) { status_accum |= status_read(); delay_ms(5); }
    fprintf(stderr, "playback status (accumulated over run): clk_locked=%u overflow=%u underflow=%u\n",
        (status_accum >> STATUS_BIT_AUDIO_CLK_LOCKED) & 1u, (status_accum >> STATUS_BIT_PLAYBACK_OVERFLOW) & 1u, (status_accum >> STATUS_BIT_PLAYBACK_UNDERFLOW) & 1u);
    ctrl_write_bit(CTRL_BIT_REPLAY_ENABLE, 0); free(w.data); munmap(mem, map_n); munmap((void *)dma, DMA_MAP); munmap((void *)ctrl, CTRL_MAP); close(bfd); close(ufd); close(cfd); (void)bits_out; return 0;
}

static int cmd_record(const char *out, size_t frames, unsigned bits, unsigned timeout, const char *cu, const char *du, const char *bu, const char *su) {
    if (bits != 16 && bits != 24) return 2;
    int cfd, ufd, bfd; unsigned char *mem; size_t map_n; uint64_t phys;
    if (map_buffer(cu, du, bu, su, &cfd, &ufd, &bfd, &mem, &map_n, &phys)) return 1;
    size_t half = map_n / 2;
    int32_t *left_samples = calloc(frames, sizeof *left_samples);
    int32_t *right_samples = calloc(frames, sizeof *right_samples);
    if (!left_samples || !right_samples) { free(left_samples); free(right_samples); return 1; }
    reset_core(); ctrl_write_bit(CTRL_BIT_AUDIO_ENABLE, 1);
    if (wait_lock(2000)) { fprintf(stderr, "audio clock did not lock\n"); free(left_samples); free(right_samples); return 1; }
    ctrl_write_bit(CTRL_BIT_RECORD_ENABLE, 1);
    unsigned char *dst = mem + half; size_t done = 0;
    while (done < frames) {
        size_t n = frames - done < RECORD_CHUNK_FRAMES ? frames - done : RECORD_CHUNK_FRAMES;
        if (s2mm_transfer(phys + half, n * FRAME_BYTES, timeout, 1)) { fprintf(stderr, "record DMA failed at frame %zu\n", done); free(left_samples); free(right_samples); return 1; }
        for (size_t i = 0; i < n; i++) {
            uint64_t frame; memcpy(&frame, dst + i * FRAME_BYTES, FRAME_BYTES);
            left_samples[done + i] = sext24((uint32_t)frame);
            right_samples[done + i] = sext24((uint32_t)(frame >> 32));
        }
        done += n;
    }
    ctrl_write_bit(CTRL_BIT_RECORD_ENABLE, 0);
    char left_path[600], right_path[600];
    suffixed_path(left_path, sizeof left_path, out, "left");
    suffixed_path(right_path, sizeof right_path, out, "right");
    int rc = write_wav(left_path, left_samples, frames, bits) || write_wav(right_path, right_samples, frames, bits);
    if (!rc) printf("Recorded %zu frames to %s, %s\n", frames, left_path, right_path);
    free(left_samples); free(right_samples);
    munmap(mem, map_n); munmap((void *)dma, DMA_MAP); munmap((void *)ctrl, CTRL_MAP); close(bfd); close(ufd); close(cfd);
    return rc;
}

// Analog loopback test: play a WAV out the DAC while simultaneously
// capturing on the ADC, to check the round trip through the actual codec
// hardware (not just the UIO/DMA plumbing -- play and record separately
// already prove that; this proves the DAC output really reaches the ADC
// input, e.g. via a wired loopback or acoustic coupling). play/record must
// run concurrently in one process: two separate `play`+`record` tool
// invocations would race on the shared axi_gpio control register (each
// keeps its own independent ctrl_shadow, so one's reset_core()/enable
// write can silently clobber the other's enable bit).
struct play_thread_arg { const struct wav *w; unsigned char *src; uint64_t phys; unsigned timeout; int rc; };
struct record_thread_arg { unsigned char *dst; uint64_t phys; size_t frames; unsigned timeout; int32_t *left, *right; int rc; };

static void *play_thread_fn(void *arg) {
    struct play_thread_arg *a = arg; const struct wav *w = a->w; a->rc = 0;
    for (size_t base = 0; base < w->frames; base += CHUNK_FRAMES) {
        size_t n = w->frames - base < CHUNK_FRAMES ? w->frames - base : CHUNK_FRAMES;
        for (size_t i = 0; i < n; i++) {
            int32_t l = wav_sample(w, base + i, 0), r = w->channels == 2 ? wav_sample(w, base + i, 1) : l;
            uint64_t frame = ((uint64_t)((uint32_t)r & 0xffffffu) << 32) | ((uint32_t)l & 0xffffffu);
            memcpy(a->src + i * FRAME_BYTES, &frame, FRAME_BYTES);
        }
        __sync_synchronize();
        if (mm2s_transfer(a->phys, n * FRAME_BYTES, a->timeout, 0)) { a->rc = 1; return NULL; }
    }
    return NULL;
}

static void *record_thread_fn(void *arg) {
    struct record_thread_arg *a = arg; a->rc = 0;
    for (size_t done = 0; done < a->frames; done += RECORD_CHUNK_FRAMES) {
        size_t n = a->frames - done < RECORD_CHUNK_FRAMES ? a->frames - done : RECORD_CHUNK_FRAMES;
        if (s2mm_transfer(a->phys, n * FRAME_BYTES, a->timeout, 0)) { a->rc = 1; return NULL; }
        for (size_t i = 0; i < n; i++) {
            uint64_t frame; memcpy(&frame, a->dst + i * FRAME_BYTES, FRAME_BYTES);
            a->left[done + i] = sext24((uint32_t)frame);
            a->right[done + i] = sext24((uint32_t)(frame >> 32));
        }
    }
    return NULL;
}

static void print_stats(const char *label, const int32_t *s, size_t n) {
    int32_t mn = s[0], mx = s[0]; double sumsq = 0;
    for (size_t i = 0; i < n; i++) { if (s[i] < mn) mn = s[i]; if (s[i] > mx) mx = s[i]; sumsq += (double)s[i] * s[i]; }
    printf("%s: min=%d max=%d rms=%.1f\n", label, mn, mx, sqrt(sumsq / n));
}

static int cmd_loopback(const char *in, const char *out, unsigned tail_ms, unsigned bits, unsigned timeout, const char *cu, const char *du, const char *bu, const char *su) {
    if (bits != 16 && bits != 24) return 2;
    struct wav w; if (read_wav(in, &w)) return 1;
    int cfd, ufd, bfd; unsigned char *mem; size_t map_n; uint64_t phys;
    if (map_buffer(cu, du, bu, su, &cfd, &ufd, &bfd, &mem, &map_n, &phys)) return 1;
    size_t half = map_n / 2;
    size_t record_frames = w.frames + (size_t)tail_ms * 24000u / 1000u;
    if (w.frames * FRAME_BYTES > half || record_frames * FRAME_BYTES > half) {
        fprintf(stderr, "input too long for a %zu-byte loopback buffer half\n", half); free(w.data); return 1;
    }
    int32_t *left_samples = calloc(record_frames, sizeof *left_samples);
    int32_t *right_samples = calloc(record_frames, sizeof *right_samples);
    if (!left_samples || !right_samples) { free(left_samples); free(right_samples); free(w.data); return 1; }

    reset_core(); ctrl_write_bit(CTRL_BIT_AUDIO_ENABLE, 1);
    if (wait_lock(2000)) { fprintf(stderr, "audio clock did not lock\n"); free(left_samples); free(right_samples); free(w.data); return 1; }
    ctrl_write_bit(CTRL_BIT_REPLAY_ENABLE, 1);
    ctrl_write_bit(CTRL_BIT_RECORD_ENABLE, 1);

    // One shared axi_dma core reset (see mm2s_transfer/s2mm_transfer's
    // do_reset comment) before either channel starts, since MM2S_CR/
    // S2MM_CR's Reset bit resets the whole IP -- can't let either
    // concurrent thread re-issue it once both are running.
    dw(MM2S_CR, RESET);
    uint64_t rst_end = now_ns() + 2000000000ull;
    while ((dr(MM2S_CR) & RESET) && now_ns() < rst_end) {}
    dw(MM2S_SR, 0x7000u); dw(S2MM_SR, 0x7000u);

    struct play_thread_arg pa = { .w = &w, .src = mem, .phys = phys, .timeout = timeout };
    struct record_thread_arg ra = { .dst = mem + half, .phys = phys + half, .frames = record_frames, .timeout = timeout, .left = left_samples, .right = right_samples };
    pthread_t pt, rt;
    pthread_create(&rt, NULL, record_thread_fn, &ra);
    delay_ms(20); /* let the record thread issue its first S2MM burst before playback starts feeding, so the loopback's leading edge isn't missed */
    pthread_create(&pt, NULL, play_thread_fn, &pa);
    pthread_join(pt, NULL); pthread_join(rt, NULL);

    ctrl_write_bit(CTRL_BIT_REPLAY_ENABLE, 0); ctrl_write_bit(CTRL_BIT_RECORD_ENABLE, 0);
    int rc = pa.rc || ra.rc;
    if (pa.rc) fprintf(stderr, "playback DMA failed\n");
    if (ra.rc) fprintf(stderr, "record DMA failed\n");
    if (!rc) {
        char left_path[600], right_path[600];
        suffixed_path(left_path, sizeof left_path, out, "left"); suffixed_path(right_path, sizeof right_path, out, "right");
        rc = write_wav(left_path, left_samples, record_frames, bits) || write_wav(right_path, right_samples, record_frames, bits);
        if (!rc) {
            printf("Loopback captured %zu frames to %s, %s\n", record_frames, left_path, right_path);
            print_stats("left", left_samples, record_frames); print_stats("right", right_samples, record_frames);
        }
    }
    free(left_samples); free(right_samples); free(w.data);
    munmap(mem, map_n); munmap((void *)dma, DMA_MAP); munmap((void *)ctrl, CTRL_MAP); close(bfd); close(ufd); close(cfd);
    return rc;
}

static void usage(const char *p) {
    fprintf(stderr, "Usage: %s play -i input.wav [-t timeout-ms] [-V volume-percent]\n       %s record -o output.wav -n frames [-B 16|24]\n       %s loopback -i input.wav -o output.wav [-B 16|24] [-T tail-ms]\n", p, p, p);
    fprintf(stderr, "WAV playback/recording is fixed at 24 kHz mono/stereo 16/24-bit PCM. record/loopback write two mono files: <output>_left.wav, <output>_right.wav. loopback plays -i while recording, for round-trip DAC->ADC testing.\n");
    fprintf(stderr, "play -V: software volume scale applied to samples before DMA, 100=unity (default), e.g. -V 50 for half volume, -V 150 for 150%% (clamped to full scale, no RTL gain stage exists in this design).\n");
}
int main(int argc, char **argv) {
    if (argc < 2) { usage(argv[0]); return 2; } const char *cmd = argv[1], *in = NULL, *out = NULL;
    const char *cu = "/dev/uio6", *du = "/dev/uio5", *bu = "/dev/udmabuf0", *su = "/sys/class/u-dma-buf/udmabuf0";
    unsigned timeout = 2000, bits = 16, tail_ms = 300; long frames = -1; double volume_pct = 100.0; int opt; optind = 2;
    while ((opt = getopt(argc, argv, "i:o:n:B:t:T:c:u:b:s:V:")) != -1) { switch (opt) { case 'i': in = optarg; break; case 'o': out = optarg; break; case 'n': frames = strtol(optarg, NULL, 0); break; case 'B': bits = (unsigned)strtoul(optarg, NULL, 0); break; case 't': timeout = (unsigned)strtoul(optarg, NULL, 0); break; case 'T': tail_ms = (unsigned)strtoul(optarg, NULL, 0); break; case 'c': cu = optarg; break; case 'u': du = optarg; break; case 'b': bu = optarg; break; case 's': su = optarg; break; case 'V': volume_pct = strtod(optarg, NULL); break; default: usage(argv[0]); return 2; } }
    if (!strcmp(cmd, "play")) return in ? cmd_play(in, bits, timeout, volume_pct / 100.0, cu, du, bu, su) : 2;
    if (!strcmp(cmd, "record")) return out && frames > 0 ? cmd_record(out, (size_t)frames, bits, timeout, cu, du, bu, su) : 2;
    if (!strcmp(cmd, "loopback")) return in && out ? cmd_loopback(in, out, tail_ms, bits, timeout, cu, du, bu, su) : 2;
    usage(argv[0]); return 2;
}
