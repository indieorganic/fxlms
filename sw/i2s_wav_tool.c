// SPDX-License-Identifier: MIT
// Fixed-rate I2S WAV playback and capture for the Phase 5 FPGA design.
//
// play: 16/24-bit mono or stereo PCM WAV -> I2S TX (MODE=3).
// record: fixed number of ADC frames from I2S RX -> two mono PCM WAVs, one
// per microphone channel, from a single capture pass (MODE=2).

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
#define DMA_MAP 0x10000u
#define FRAME_BYTES 8u
#define CHUNK_FRAMES 2000u
#define RECORD_CHUNK_FRAMES 1u /* live tap asserts TLAST on every frame */
#define CTRL_DMA_RESET 0x08u
#define CTRL_REPLAY_ENABLE 0x0cu
#define CTRL_MODE 0x24u
#define CTRL_AUDIO_ENABLE 0x28u
#define CTRL_OUTPUT_CTRL 0x38u
#define CTRL_RECORD_ENABLE 0x40u
#define CTRL_RECORD_SOURCE 0x78u
#define CTRL_LOOPBACK_CTRL 0x7cu
#define CTRL_LOOPBACK_VOLUME 0x80u
#define CTRL_WATCHDOG_CYCLES 0x6cu
#define CTRL_HEARTBEAT 0x70u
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
#define MODE_LIVE 2u
#define MODE_PLAYBACK 3u

static volatile uint32_t *ctrl, *dma;
static inline uint32_t cr(unsigned o) { return ctrl[o / 4]; }
static inline void cw(unsigned o, uint32_t v) { ctrl[o / 4] = v; __sync_synchronize(); }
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

static int mm2s_transfer(uint64_t src, size_t len, unsigned timeout_ms) {
    uint64_t end = now_ns() + (uint64_t)timeout_ms * 1000000ull; dw(MM2S_CR, RESET); while (dr(MM2S_CR) & RESET) if (now_ns() >= end) return -1; dw(MM2S_SR, 0x7000u); dw(MM2S_CR, RUN); dw(MM2S_SA, (uint32_t)src); dw(MM2S_LEN, (uint32_t)len); while (now_ns() < end) { uint32_t a = dr(MM2S_SR); if (a & ERR) return -1; if (a & IDLE) return dr(MM2S_LEN) == len ? 0 : -1; } return -1;
}
static int s2mm_transfer(uint64_t dst, size_t len, unsigned timeout_ms) {
    uint64_t end = now_ns() + (uint64_t)timeout_ms * 1000000ull; dw(S2MM_CR, RESET); while (dr(S2MM_CR) & RESET) if (now_ns() >= end) return -1; dw(S2MM_SR, 0x7000u); dw(S2MM_CR, RUN); dw(S2MM_DA, (uint32_t)dst); dw(S2MM_LEN, (uint32_t)len); while (now_ns() < end) { uint32_t s = dr(S2MM_SR); if (s & ERR) return -1; if (s & IDLE) return dr(S2MM_LEN) == len ? 0 : -1; } return -1;
}

static int map_buffer(const char *ctrl_uio, const char *dma_uio, const char *buf_uio, const char *sysfs, int *cfd, int *ufd, int *bfd, unsigned char **mem, size_t *map_n, uint64_t *phys) {
    *cfd = open(ctrl_uio, O_RDWR | O_SYNC); *ufd = open(dma_uio, O_RDWR | O_SYNC); *bfd = open(buf_uio, O_RDWR | O_SYNC); if (*cfd < 0 || *ufd < 0 || *bfd < 0) { perror("UIO open"); return -1; }
    ctrl = mmap(NULL, CTRL_MAP, PROT_READ | PROT_WRITE, MAP_SHARED, *cfd, 0); dma = mmap(NULL, DMA_MAP, PROT_READ | PROT_WRITE, MAP_SHARED, *ufd, 0); if (ctrl == MAP_FAILED || dma == MAP_FAILED) { perror("UIO mmap"); return -1; }
    char p[512]; snprintf(p, sizeof p, "%s/addr", sysfs); FILE *f = fopen(p, "r"); if (!f || fscanf(f, "0x%" SCNx64, phys) != 1) return -1; fclose(f); snprintf(p, sizeof p, "%s/size", sysfs); f = fopen(p, "r"); uint64_t n; if (!f || fscanf(f, "0x%" SCNx64, &n) != 1) return -1; fclose(f); *map_n = (size_t)n; *mem = mmap(NULL, *map_n, PROT_READ | PROT_WRITE, MAP_SHARED, *bfd, 0); return *mem == MAP_FAILED ? -1 : 0;
}

static void reset_core(void) { cw(CTRL_DMA_RESET, 1); delay_ms(1); cw(CTRL_DMA_RESET, 0); delay_ms(1); }
static int wait_lock(unsigned timeout_ms) { uint64_t end = now_ns() + (uint64_t)timeout_ms * 1000000ull; while (now_ns() < end) { if (cr(0x2c) & 1u) return 0; delay_ms(10); } return -1; }

// Insert _suffix before the base path's extension (or append it if there is
// none), e.g. "mic.wav" + "ref" -> "mic_ref.wav".
static void suffixed_path(char *out, size_t out_sz, const char *base, const char *suffix) {
    const char *slash = strrchr(base, '/'), *dot = strrchr(base, '.');
    if (dot && (!slash || dot > slash)) snprintf(out, out_sz, "%.*s_%s%s", (int)(dot - base), base, suffix, dot);
    else snprintf(out, out_sz, "%s_%s", base, suffix);
}

static int cmd_play(const char *in, unsigned bits_out, unsigned timeout, const char *cu, const char *du, const char *bu, const char *su) {
    struct wav w; if (read_wav(in, &w)) return 1; int cfd, ufd, bfd; unsigned char *mem; size_t map_n; uint64_t phys; if (map_buffer(cu, du, bu, su, &cfd, &ufd, &bfd, &mem, &map_n, &phys)) return 1; reset_core(); cw(CTRL_AUDIO_ENABLE, 1); if (wait_lock(2000)) { fprintf(stderr, "audio clock did not lock\n"); return 1; } cw(CTRL_OUTPUT_CTRL, 1); cw(CTRL_MODE, MODE_PLAYBACK); cw(CTRL_REPLAY_ENABLE, 1);
    // MODE=3 playback is MM2S-only: the S2MM mux has no producer in this
    // mode, so a two-way dma_transfer() would spin until S2MM times out.
    unsigned char *src = mem; for (size_t base = 0; base < w.frames; base += CHUNK_FRAMES) { size_t n = w.frames - base < CHUNK_FRAMES ? w.frames - base : CHUNK_FRAMES; for (size_t i = 0; i < n; i++) { int32_t l = wav_sample(&w, base + i, 0), r = w.channels == 2 ? wav_sample(&w, base + i, 1) : l; uint64_t frame = ((uint64_t)((uint32_t)r & 0xffffffu) << 32) | ((uint32_t)l & 0xffffffu); memcpy(src + i * FRAME_BYTES, &frame, FRAME_BYTES); } __sync_synchronize(); if (mm2s_transfer(phys, n * FRAME_BYTES, timeout)) { fprintf(stderr, "playback DMA failed\n"); return 1; } }
    delay_ms((unsigned)((w.frames * 1000ull) / 24000ull + 100)); cw(CTRL_REPLAY_ENABLE, 0); cw(CTRL_OUTPUT_CTRL, 1); free(w.data); munmap(mem, map_n); munmap((void *)dma, DMA_MAP); munmap((void *)ctrl, CTRL_MAP); close(bfd); close(ufd); close(cfd); (void)bits_out; return 0;
}

// Every captured frame already carries both microphone channels (RX
// left/reference in the low 24 bits, RX right/error in the high 24 bits --
// see fxlms_live_stream.sv's record_source_raw tap), so a single capture
// pass always writes both out as separate mono WAV files. Two invocations
// of `record` (one per channel) would each reset the core and stream their
// own fresh window of frames, so the two files would not be time-aligned;
// running them concurrently would race on the same UIO/DMA registers.
static int cmd_record(const char *out, size_t frames, unsigned bits, unsigned timeout, const char *cu, const char *du, const char *bu, const char *su) {
    if (bits != 16 && bits != 24) return 2;
    int cfd, ufd, bfd; unsigned char *mem; size_t map_n; uint64_t phys;
    if (map_buffer(cu, du, bu, su, &cfd, &ufd, &bfd, &mem, &map_n, &phys)) return 1;
    size_t half = map_n / 2;
    int32_t *ref_samples = calloc(frames, sizeof *ref_samples);
    int32_t *err_samples = calloc(frames, sizeof *err_samples);
    if (!ref_samples || !err_samples) { free(ref_samples); free(err_samples); return 1; }
    reset_core(); cw(CTRL_AUDIO_ENABLE, 1);
    if (wait_lock(2000)) { fprintf(stderr, "audio clock did not lock\n"); free(ref_samples); free(err_samples); return 1; }
    cw(CTRL_OUTPUT_CTRL, 1); cw(CTRL_MODE, MODE_LIVE); cw(CTRL_RECORD_SOURCE, 1); cw(CTRL_WATCHDOG_CYCLES, 160000000u); cw(CTRL_HEARTBEAT, 1); cw(CTRL_RECORD_ENABLE, 1); cw(CTRL_REPLAY_ENABLE, 1);
    unsigned char *dst = mem + half; size_t done = 0;
    while (done < frames) {
        size_t n = frames - done < RECORD_CHUNK_FRAMES ? frames - done : RECORD_CHUNK_FRAMES;
        cw(CTRL_HEARTBEAT, 1);
        if (s2mm_transfer(phys + half, n * FRAME_BYTES, timeout)) { fprintf(stderr, "record DMA failed at frame %zu\n", done); free(ref_samples); free(err_samples); return 1; }
        for (size_t i = 0; i < n; i++) {
            uint64_t frame; memcpy(&frame, dst + i * FRAME_BYTES, FRAME_BYTES);
            ref_samples[done + i] = sext24((uint32_t)frame);
            err_samples[done + i] = sext24((uint32_t)(frame >> 24));
        }
        done += n;
    }
    cw(CTRL_RECORD_ENABLE, 0); cw(CTRL_REPLAY_ENABLE, 0);
    char ref_path[600], err_path[600];
    suffixed_path(ref_path, sizeof ref_path, out, "ref");
    suffixed_path(err_path, sizeof err_path, out, "err");
    int rc = write_wav(ref_path, ref_samples, frames, bits) || write_wav(err_path, err_samples, frames, bits);
    if (!rc) printf("Recorded %zu frames to %s, %s\n", frames, ref_path, err_path);
    free(ref_samples); free(err_samples);
    munmap(mem, map_n); munmap((void *)dma, DMA_MAP); munmap((void *)ctrl, CTRL_MAP); close(bfd); close(ufd); close(cfd);
    return rc;
}

static int cmd_loopback(unsigned seconds, unsigned error_channel, unsigned volume, const char *cu, const char *du, const char *bu, const char *su) {
    int cfd, ufd, bfd; unsigned char *mem; size_t map_n; uint64_t phys;
    if (map_buffer(cu, du, bu, su, &cfd, &ufd, &bfd, &mem, &map_n, &phys)) return 1;
    reset_core(); cw(CTRL_AUDIO_ENABLE, 1);
    if (wait_lock(2000)) { fprintf(stderr, "audio clock did not lock\n"); return 1; }
    cw(CTRL_OUTPUT_CTRL, 1); cw(CTRL_MODE, MODE_PLAYBACK);
    cw(CTRL_LOOPBACK_VOLUME, volume & 0xfu);
    cw(CTRL_LOOPBACK_CTRL, 1u | ((error_channel & 1u) << 1));
    cw(CTRL_REPLAY_ENABLE, 1);
    printf("Loopbacking RX %s channel to both I2S TX channels at volume %u/15 for %u s\n", error_channel ? "error/right" : "reference/left", volume, seconds);
    delay_ms(seconds * 1000u);
    cw(CTRL_REPLAY_ENABLE, 0); cw(CTRL_LOOPBACK_CTRL, 0);
    munmap(mem, map_n); munmap((void *)dma, DMA_MAP); munmap((void *)ctrl, CTRL_MAP); close(bfd); close(ufd); close(cfd); return 0;
}

static void usage(const char *p) { fprintf(stderr, "Usage: %s play -i input.wav [-t timeout-ms]\n       %s record -o output.wav -n frames [-B 16|24]\n       %s loopback [-S ref|err] [-n seconds] [-v 0..15]\n", p, p, p); fprintf(stderr, "WAV playback/recording is fixed at 24 kHz. record always writes two mono files from one capture: <output>_ref.wav (RX left/reference) and <output>_err.wav (RX right/error). loopback duplicates one RX channel to both TX channels; -v sets loopback volume (0=mute, 15=unity).\n"); }
int main(int argc, char **argv) {
    if (argc < 2) { usage(argv[0]); return 2; } const char *cmd = argv[1], *in = NULL, *out = NULL, *source = "ref"; const char *cu = "/dev/uio5", *du = "/dev/uio4", *bu = "/dev/uio6", *su = "/sys/class/uio/uio6/maps/map0"; unsigned timeout = 2000, bits = 16, volume = 15; long frames = -1; int opt; optind = 2;
    while ((opt = getopt(argc, argv, "i:o:n:B:S:t:v:c:u:b:s:")) != -1) { switch (opt) { case 'i': in = optarg; break; case 'o': out = optarg; break; case 'n': frames = strtol(optarg, NULL, 0); break; case 'B': bits = (unsigned)strtoul(optarg, NULL, 0); break; case 'S': source = optarg; break; case 't': timeout = (unsigned)strtoul(optarg, NULL, 0); break; case 'v': { char *end = NULL; unsigned long parsed = strtoul(optarg, &end, 0); if (*optarg == '\0' || *end != '\0' || parsed > 15) { fprintf(stderr, "loopback volume must be an integer in the range 0..15\n"); return 2; } volume = (unsigned)parsed; break; } case 'c': cu = optarg; break; case 'u': du = optarg; break; case 'b': bu = optarg; break; case 's': su = optarg; break; default: usage(argv[0]); return 2; } }
    if (volume > 15) { fprintf(stderr, "loopback volume must be in the range 0..15\n"); return 2; }
    if (!strcmp(cmd, "play")) return in ? cmd_play(in, bits, timeout, cu, du, bu, su) : 2;
    if (!strcmp(cmd, "record")) return out && frames > 0 ? cmd_record(out, (size_t)frames, bits, timeout, cu, du, bu, su) : 2;
    if (!strcmp(cmd, "loopback")) return frames >= 0 && (!strcmp(source, "ref") || !strcmp(source, "err")) ? cmd_loopback((unsigned)frames, !strcmp(source, "err"), volume, cu, du, bu, su) : 2;
    usage(argv[0]); return 2;
}
