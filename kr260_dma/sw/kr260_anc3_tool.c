// SPDX-License-Identifier: MIT
// ANC3-specific fork: only image 0x414e4333 is accepted.
// Modes 2/6/7 select FxLMS/anc-engine/reference-only; Aurras commands are rejected.
// The legacy helper code is retained for minimal divergence, but mode 5 is never entered.
// KR260 combined live-FxLMS-ANC + WAV-record/playback control tool, for
// the kr260_axil_dma design ("Stage C" of docs/kr260_axil_live_anc_port.md,
// merging kr260_axil and kr260_audio into one hardware app). Merges
// kr260_axil_tool.c and kr260_audio_tool.c into one binary, with zero
// behavior change to any individual command's semantics except:
//
//   - Every command that touches the WAV datapath (play/record/wav-loopback)
//     now writes MODE=4 (WAV) on entry and restores MODE=2 (Phase 5 live,
//     the reset default) on exit, since the shared FxLMS core and the WAV
//     DMA path now coexist on one register file and MODE arbitrates which
//     one is active (see kr260_axil_regs.sv, kr260_axil_dma_top.sv).
//   - REPLAY_ENABLE/RECORD_ENABLE/the WAV-specific reset now go through
//     kr260_axil_regs.sv's CW_WAV_CTRL word instead of kr260_audio_tool.c's
//     axi_gpio -- there is no axi_gpio in this design at all, one control
//     interface for everything. Playback/record overflow/underflow status
//     moves from axi_gpio's live GPIO status levels to SW_AUDIO_STATUS's
//     new sticky bits [8:5] (cleared the same way the pre-existing adc/dac
//     sticky bits already are, via STATUS_CLEAR_COMMIT).
//   - kr260_audio_tool.c's WAV-file "loopback" command is renamed
//     "wav-loopback" here to resolve the name collision with
//     kr260_axil_tool.c's own live ADC->DAC "loopback" command (a real,
//     user-visible behavior-surface change -- update any scripts).
//   - A few getopt letters that meant different things in the two original
//     tools have been resolved (see usage()): kr260_audio_tool.c's DMA
//     transfer timeout moves from -t to -w (axil's -t is the much more
//     commonly used "seconds" duration knob), and its u-dma-buf sysfs path
//     override moves from -s to -U (axil's -s is the commonly used shat.hex
//     path). kr260_audio_tool.c's separate axi_gpio UIO device flag (-c) is
//     dropped entirely -- there is no longer a separate control device to
//     point at, -r (regs UIO) already covers it.
//
// Everything else below is copied close to verbatim from the two source
// tools; see their own header comments (still present in git history) for
// the full rationale behind each piece.
#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <getopt.h>
#include <inttypes.h>
#include <math.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

// ---------------------------------------------------------------------
// kr260_axil_regs.sv register map (from kr260_axil_tool.c, unchanged,
// plus CW_WAV_CTRL for this design's WAV datapath).
// ---------------------------------------------------------------------
#define REG_MAP 0x1000u

#define CW_SCRATCH             0x00u
#define CW_DMA_RESET           0x04u
#define CW_AUDIO_ENABLE        0x08u
#define CW_AUDIO_CTRL          0x0Cu
#define CW_OUTPUT_GAIN         0x10u
#define CW_OUTPUT_CTRL         0x14u
#define CW_LIMITER_THRESHOLD   0x18u
#define CW_ID_ENABLE           0x1Cu
#define CW_WATCHDOG_CYCLES     0x20u
#define CW_HEARTBEAT_COMMIT    0x24u
#define CW_COEF_ADDR           0x28u
#define CW_COEF_DATA           0x2Cu
#define CW_COEF_COMMIT         0x30u
#define CW_SHAT_READ_ADDR      0x34u
#define CW_RECORD_SOURCE_RAW   0x38u
#define CW_STATUS_CLEAR_COMMIT 0x3Cu
#define CW_LOOPBACK_CTRL       0x64u
#define CW_MODE                0x68u
#define CW_DPLANT_COEF_ADDR    0x6Cu
#define CW_DPLANT_COEF_DATA    0x70u
#define CW_DPLANT_COEF_COMMIT  0x74u
#define CW_P4_X_IN             0x78u
#define CW_P4_D_IN             0x7Cu
#define CW_P4_SAMPLE_COMMIT    0x80u
#define CW_WAV_CTRL            0x94u
#define CW_REF_INPUT_GAIN      0x98u
#define CW_ERR_INPUT_GAIN      0x9Cu
// Input gains are unsigned Q16.16 (unity=65536, maximum=16x).
static double engine_id_gain = 0.0, engine_id_err_gain = 0.0;
static const char *coef_manifest;
static int trace_output, id_reference;
static unsigned manifest_limiter, manifest_ramp;
static unsigned engine_mu = 24576;
// FxLMS NLMS normalized step (Q1.23, 0 = original fixed-mu update). Upload
// address 1004; readback 850 mu, 851 capability 'NLM', 852 gain Q19, 853/854 power.
// Default 25166 (~0.003): best tested real-noise setting without guard trips
// (lab/results/2026-11-21_fxlms_nlms). Images without NLMS fall back to legacy
// unless a nonzero mu was given explicitly.
#define FXLMS_NLMS_DEFAULT_MU 25166u
static unsigned fxlms_nlms_mu = FXLMS_NLMS_DEFAULT_MU;
static int fxlms_nlms_mu_explicit;
#define FXLMS_NLMS_MAGIC 0x4E4C4Du
static double engine_shat_scale;
static uint32_t engine_source_hash, engine_effective_hash;
static uint32_t ref_input_gain_q16 = 65536, err_input_gain_q16 = 65536;

#define SW_VERSION            0x40u
#define SW_AUDIO_STATUS       0x44u
#define SW_ID_COMPLETED       0x48u
#define SW_LIVE_FAULTS        0x4Cu
#define SW_ADC_PEAK           0x50u
#define SW_DAC_PEAK           0x54u
#define SW_SHAT_READ_DATA     0x58u
#define SW_CAPTURE_DROP_COUNT 0x5Cu
#define SW_SCRATCH_ECHO       0x60u
#define SW_P4_Y_OUT           0x84u
#define SW_P4_E_OUT           0x88u
#define SW_P4_RESULT_COUNT    0x8Cu
#define SW_CORE_IDLE          0x90u

#define VERSION_EXPECT 0x46584C31u /* "FXL1" */
#define VERSION_AURRAS 0x46584131u /* "FXA1": MODE=5 fixed FIR */
#define VERSION_ENGINE 0x46584531u /* "FXE1": MODE=6 anc-engine */
#define VERSION_ENGINE3 0x414e4333u /* ANC3: FxLMS, anc-engine, reference-only */
#define VERSION_ENGINE2 0x46584532u /* FXE2: Q24 and physical guard */
static int version_ok(uint32_t v) { return v == VERSION_ENGINE3; }
enum { CORE_FXLMS, CORE_AURRAS, CORE_ENGINE, CORE_REFERENCE };
static unsigned reference_fraction, reference_ramp;
#define MODE_REFERENCE 7u

#define MODE_PHASE4 1u
#define MODE_LIVE   2u
#define MODE_IDLE   3u
#define MODE_WAV    4u
#define MODE_ENGINE 6u
#define MODE_AURRAS 5u /* fixed impulse-response convolution in the new combined image */

#define WAV_BIT_REPLAY_ENABLE 0u
#define WAV_BIT_RECORD_ENABLE 1u
#define WAV_BIT_FABRIC_RESET  2u

// ---------------------------------------------------------------------
// axi_dma register map (from kr260_audio_tool.c, unchanged). Its own
// AXI4-Lite slave, a separate UIO device from kr260_axil_regs above --
// software drives it directly, same as before, not proxied through the
// register file.
// ---------------------------------------------------------------------
#define DMA_MAP 0x1000u
#define FRAME_BYTES 8u
#define CHUNK_FRAMES 2000u
#define RECORD_CHUNK_FRAMES 256u /* REC2 hardware packet size, including final short packet */
#define SW_RECORD_CAPS 0xA0u
#define CW_RECORD_FRAMES 0xA4u
#define RECORD_CAPS_V2 0x52454332u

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

static volatile uint32_t *regs; // kr260_axil_regs
static volatile uint32_t *dma;  // axi_dma control

static inline uint32_t reg_r(unsigned o) { return regs[o / 4]; }
static int require_aurras_image(void) {
    fprintf(stderr,"Aurras is not present in ANC3; mode 5 is reserved and muted\n");
    return 1;
}

static int require_engine_image(void) {
    if (reg_r(SW_VERSION) == VERSION_ENGINE2 || reg_r(SW_VERSION) == VERSION_ENGINE3) return 0;
    fprintf(stderr, "anc-engine requires FXE2 combined bitstream (use the old tool for FXE1)\n");
    return 1;
}
static inline void reg_w(unsigned o, uint32_t v) { regs[o / 4] = v; __sync_synchronize(); }
static inline uint32_t dr(unsigned o) { return dma[o / 4]; }
static inline void dw(unsigned o, uint32_t v) { dma[o / 4] = v; __sync_synchronize(); }

static uint64_t now_ns(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (uint64_t)t.tv_sec * 1000000000ull + t.tv_nsec; }
static void delay_ms(unsigned ms) { struct timespec t = {ms / 1000, (long)(ms % 1000) * 1000000L}; nanosleep(&t, NULL); }
static int32_t sext24(uint32_t v) { v &= 0xffffffu; return (v & 0x800000u) ? (int32_t)(v | 0xff000000u) : (int32_t)v; }

static uint32_t g_doorbell = 1;
static uint32_t next_doorbell(void) { return g_doorbell++; }

static int map_regs(const char *dev) {
    int fd = open(dev, O_RDWR | O_SYNC);
    if (fd < 0) { perror("regs UIO open"); return -1; }
    regs = mmap(NULL, REG_MAP, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (regs == MAP_FAILED) { perror("regs UIO mmap"); return -1; }
    return 0;
}

// Maps the axi_dma control UIO window plus the u-dma-buf transfer buffer.
// Unlike kr260_audio_tool.c's map_buffer(), there is no separate "ctrl"
// UIO device to map here -- control now goes through regs/reg_w() above.
static int map_dma_buffer(const char *dma_uio, const char *buf_dev, const char *phys_sysfs,
                           int *ufd, int *bfd, unsigned char **mem, size_t *map_n, uint64_t *phys) {
    *ufd = open(dma_uio, O_RDWR | O_SYNC); *bfd = open(buf_dev, O_RDWR | O_SYNC);
    if (*ufd < 0 || *bfd < 0) { perror("dma/udmabuf open"); return -1; }
    dma = mmap(NULL, DMA_MAP, PROT_READ | PROT_WRITE, MAP_SHARED, *ufd, 0);
    if (dma == MAP_FAILED) { perror("dma UIO mmap"); return -1; }
    char p[512];
    snprintf(p, sizeof p, "%s/phys_addr", phys_sysfs);
    FILE *f = fopen(p, "r"); if (!f || fscanf(f, "0x%" SCNx64, phys) != 1) return -1; fclose(f);
    snprintf(p, sizeof p, "%s/size", phys_sysfs);
    f = fopen(p, "r"); uint64_t n; if (!f || fscanf(f, "%" SCNu64, &n) != 1) return -1; fclose(f);
    *map_n = (size_t)n;
    *mem = mmap(NULL, *map_n, PROT_READ | PROT_WRITE, MAP_SHARED, *bfd, 0);
    return *mem == MAP_FAILED ? -1 : 0;
}

// Real registers have well-defined AXI4-Lite reset values (see
// kr260_axil_regs.sv: mute=1, audio_enable=0, gain=0 out of reset) so this
// is less strictly required than the BRAM design's equivalent safe_init()
// (CTRL_BRAM had no hardware-guaranteed reset value at all), but kept for
// safety on repeated invocations against a board that's already running.
static void safe_init(void) {
    reg_w(CW_AUDIO_ENABLE, 0);
    reg_w(CW_ID_ENABLE, 0);
    reg_w(CW_OUTPUT_CTRL, 0x1); // mute=1, ramp_step=0
    reg_w(CW_OUTPUT_GAIN, 0);
    reg_w(CW_LIMITER_THRESHOLD, 0x00FFFFFF);
    reg_w(CW_AUDIO_CTRL, 0);
    reg_w(CW_RECORD_SOURCE_RAW, 0);
    reg_w(CW_WATCHDOG_CYCLES, 0);
    reg_w(CW_STATUS_CLEAR_COMMIT, next_doorbell());
    reg_w(CW_DMA_RESET, 1);
    delay_ms(1);
    reg_w(CW_DMA_RESET, 0);
    reg_w(CW_REF_INPUT_GAIN, ref_input_gain_q16);
    reg_w(CW_ERR_INPUT_GAIN, err_input_gain_q16);
    delay_ms(1);
}

// WAV datapath control (kr260_axil_dma_top.sv's Stage C addition): a
// software-held shadow of CW_WAV_CTRL, same read-modify-write-by-shadow
// idiom kr260_audio_tool.c used for its axi_gpio control word, since a
// single register write here sets/clears one of three independent bits.
static uint32_t wav_ctrl_shadow = 0;
static void wav_ctrl_write_bit(unsigned bit, int val) {
    if (val) wav_ctrl_shadow |= (1u << bit); else wav_ctrl_shadow &= ~(1u << bit);
    reg_w(CW_WAV_CTRL, wav_ctrl_shadow);
}

// Own, independent reset pulse for the WAV fabric (i2s_record_stream/
// i2s_playback_stream), separate from CW_DMA_RESET's shared-core reset --
// see kr260_axil_regs.sv's wav_fabric_reset comment for why.
static void wav_reset(void) {
    wav_ctrl_write_bit(WAV_BIT_FABRIC_RESET, 1);
    delay_ms(1);
    wav_ctrl_write_bit(WAV_BIT_FABRIC_RESET, 0);
    delay_ms(1);
}

// Common entry sequence for every WAV command: reset the shared ANC core
// to a known state (safe_init) and the WAV fabric separately (wav_reset),
// clear any stale sticky playback/record fault bits from a previous run,
// select MODE=WAV (structurally forces the shared FxLMS core idle -- see
// kr260_axil_dma_top.sv's arbiter_mode translation), then enable the
// shared I2S front end and wait for the clock to lock.
static int wav_enter(void) {
    safe_init();
    wav_reset();
    reg_w(CW_STATUS_CLEAR_COMMIT, next_doorbell());
    reg_w(CW_MODE, MODE_WAV);
    reg_w(CW_AUDIO_ENABLE, 1);
    // safe_init() above just forced CW_OUTPUT_CTRL's mute bit to 1 --
    // the DAC-source mux in kr260_axil_dma_top.sv forces silence whenever
    // that bit is set, regardless of MODE, so WAV playback would be
    // unconditionally silent without this. Matches cmd_live/cmd_loopback's
    // own unmute-before-running convention. Harmless for record (mute only
    // affects the DAC output stage, not the ADC/record path).
    reg_w(CW_OUTPUT_CTRL, 0);
    uint64_t end = now_ns() + 2000000000ull;
    while (now_ns() < end) { if (reg_r(SW_AUDIO_STATUS) & 1u) return 0; delay_ms(10); }
    return -1;
}
static void wav_exit(void) {
    wav_ctrl_write_bit(WAV_BIT_REPLAY_ENABLE, 0);
    wav_ctrl_write_bit(WAV_BIT_RECORD_ENABLE, 0);
    reg_w(CW_OUTPUT_CTRL, 0x1); // re-mute, mirroring cmd_live/cmd_loopback's own restore-mute-before-disabling
    reg_w(CW_AUDIO_ENABLE, 0);
    reg_w(CW_MODE, MODE_LIVE); // restore Phase 5 live default
}

static int wait_clk_locked(unsigned timeout_ms) {
    uint64_t end = now_ns() + (uint64_t)timeout_ms * 1000000ull;
    while (now_ns() < end) {
        if (reg_r(SW_AUDIO_STATUS) & 1u) return 0;
        delay_ms(10);
    }
    return -1;
}

static void print_status(void) {
    uint32_t ver = reg_r(SW_VERSION);
    uint32_t st = reg_r(SW_AUDIO_STATUS);
    printf("version=0x%08x (%s)\n", ver, version_ok(ver) ? "ok" : "MISMATCH");
    printf("audio_clk_locked=%u adc_ovf=%u adc_udf=%u dac_ovf=%u dac_udf=%u\n",
           st & 1u, (st >> 1) & 1u, (st >> 2) & 1u, (st >> 3) & 1u, (st >> 4) & 1u);
    printf("wav_playback_ovf=%u wav_playback_udf=%u wav_record_ovf=%u wav_record_udf=%u\n",
           (st >> 5) & 1u, (st >> 6) & 1u, (st >> 7) & 1u, (st >> 8) & 1u);
    printf("record_caps=0x%08x record_frames=%u\n", reg_r(SW_RECORD_CAPS), reg_r(CW_RECORD_FRAMES));
    printf("id_completed=%u live_faults=0x%x\n", reg_r(SW_ID_COMPLETED), reg_r(SW_LIVE_FAULTS));
    printf("adc_peak_q23=%d dac_peak_q23=%d\n", sext24(reg_r(SW_ADC_PEAK)), sext24(reg_r(SW_DAC_PEAK)));
    printf("ref_input_gain=%.4f err_input_gain=%.4f\n",
           reg_r(CW_REF_INPUT_GAIN) / 65536.0, reg_r(CW_ERR_INPUT_GAIN) / 65536.0);
    printf("capture_drop_count=%u\n", reg_r(SW_CAPTURE_DROP_COUNT));
}

static int read_hex24_lines(const char *path, int32_t **out, size_t *count) {
    FILE *f=fopen(path,"r");if(!f) { perror(path);return -1; }
    size_t cap=1024,n=0;int32_t *buf=malloc(cap*sizeof *buf);char line[128];
    if(!buf) { fclose(f);return -1; }
    while(fgets(line,sizeof line,f)) {
        char *start=line,*end;while(*start==' ' || *start=='\t' || *start=='\r' || *start=='\n') start++;
        if(!*start) continue;
        errno=0;unsigned long v=strtoul(start,&end,16);
        while(*end==' ' || *end=='\t' || *end=='\r' || *end=='\n') end++;
        if(errno || *start=='-' || *start=='+' || end==start || *end || v>0xffffffu) {
            fprintf(stderr,"Invalid 24-bit coefficient in %s\n",path);free(buf);fclose(f);return -1;
        }
        if(n==cap) { cap*=2;int32_t *next=realloc(buf,cap*sizeof *buf);if(!next) {free(buf);fclose(f);return -1;}buf=next; }
        buf[n++]=sext24((uint32_t)v);
    }
    int bad=ferror(f);fclose(f);if(bad){free(buf);return -1;}
    *out=buf;*count=n;return 0;
}

static void load_shat(const int32_t *coefs, size_t count) {
    reg_w(CW_COEF_ADDR, 0);
    for (size_t i = 0; i < count; i++) {
        reg_w(CW_COEF_DATA, (uint32_t)coefs[i] & 0xFFFFFFu);
        reg_w(CW_COEF_COMMIT, next_doorbell());
    }
}

static int32_t read_shat(unsigned addr) {
    reg_w(CW_SHAT_READ_ADDR, addr);
    return sext24(reg_r(SW_SHAT_READ_DATA));
}

static int fxlms_nlms_capable(void) {
    return reg_r(SW_VERSION) == VERSION_ENGINE3 && (uint32_t)read_shat(851) == FXLMS_NLMS_MAGIC;
}
// Must run after safe_init() (DMA reset clears the register) while the core is idle.
static int fxlms_nlms_configure(void) {
    if (!fxlms_nlms_capable()) {
        if (fxlms_nlms_mu_explicit && fxlms_nlms_mu) { fprintf(stderr, "--fxlms-nlms-mu requires an ANC3 image with FxLMS NLMS (capability word 851 missing)\n"); return -1; }
        fxlms_nlms_mu = 0;
        printf("fxlms_update=legacy (image has no NLMS)\n");
        return 0;
    }
    reg_w(CW_COEF_ADDR, 1004); reg_w(CW_COEF_DATA, fxlms_nlms_mu);
    reg_w(CW_COEF_COMMIT, next_doorbell());
    if ((uint32_t)read_shat(850) != fxlms_nlms_mu) { fprintf(stderr, "FxLMS NLMS mu readback mismatch\n"); return -1; }
    printf("fxlms_update=%s fxlms_nlms_mu_q23=%u\n", fxlms_nlms_mu ? "nlms" : "legacy", fxlms_nlms_mu);
    return 0;
}
static void fxlms_nlms_telemetry(FILE *f) {
    if (!fxlms_nlms_capable()) { fprintf(f, "fxlms_update=legacy\n"); return; }
    uint64_t pwr = ((uint64_t)((uint32_t)read_shat(854) & 0xFFFFFFu) << 24) | ((uint32_t)read_shat(853) & 0xFFFFFFu);
    fprintf(f, "fxlms_update=%s\nfxlms_nlms_mu_q23=%u\nfxlms_nlms_gain_q19=%u\nfxlms_xf_power_q23=%llu\n",
            fxlms_nlms_mu ? "nlms" : "legacy", (uint32_t)read_shat(850) & 0xFFFFFFu,
            (uint32_t)read_shat(852) & 0xFFFFFFu, (unsigned long long)pwr);
}

// FNV-1a over little-endian 24-bit words: detects wrong files, not authentication.
static uint32_t coefficient_hash(const int32_t *v, size_t n) {
    uint32_t h=2166136261u;
    for(size_t i=0;i<n;i++) for(unsigned b=0;b<3;b++)
        h=(h^(((uint32_t)v[i]>>(8*b))&255))*16777619u;
    return h;
}
static int parse_gain(const char *text, int32_t *gain) {
    char *end; errno=0; long long v=strtoll(text,&end,0);
    if(errno || end==text || *end || v < -8388608 || v > 8388607) return -1;
    *gain=(int32_t)v;return 0;
}
static int32_t default_gain(const char *cmd) {
    if(!strcmp(cmd,"identify") || !strcmp(cmd,"identify-record")) return 4194304;
    if(!strcmp(cmd,"aurras-live") || !strcmp(cmd,"aurras-record") ||
       !strcmp(cmd,"engine-live") || !strcmp(cmd,"engine-record") || !strcmp(cmd,"reference-record")) return 0;
    return 8388607;
}
// Deliberately small, strict manifest ABI. Rich calibration provenance lives in
// the adjacent JSON. No silent rescaling, unknown/duplicate fields, or wrong types.
static int aurras_manifest_check(const int32_t *c,size_t n,int32_t gain) {
    if(!coef_manifest) { fprintf(stderr,"Aurras requires --coef-manifest\n");return -1; }
    FILE *f=fopen(coef_manifest,"r");if(!f) { perror(coef_manifest);return -1; }
    char line[256],tail;unsigned hash=0,ref=0,err=0,limit=0,ramp=0;
    int expected=0;unsigned seen=0;int bad=0;
    while(fgets(line,sizeof line,f)) {
        unsigned bit=0;
        if(!strcmp(line,"format=anc-coeff-v1\n")) bit=1;
        else if(!strcmp(line,"type=aurras_fir\n")) bit=2;
        else if(!strcmp(line,"sample_rate=24000\n")) bit=4;
        else if(!strcmp(line,"taps=750\n")) bit=8;
        else if(sscanf(line,"fnv1a32=%x %c",&hash,&tail)==1) bit=16;
        else if(sscanf(line,"output_gain_q23=%d %c",&expected,&tail)==1) bit=32;
        else if(sscanf(line,"ref_gain_q16=%u %c",&ref,&tail)==1) bit=64;
        else if(sscanf(line,"err_gain_q16=%u %c",&err,&tail)==1) bit=128;
        else if(sscanf(line,"limiter_q23=%u %c",&limit,&tail)==1) bit=256;
        else if(sscanf(line,"ramp_step=%u %c",&ramp,&tail)==1) bit=512;
        else bad=1;
        if(seen&bit) bad=1;
        seen|=bit;
    }
    bad |= ferror(f);fclose(f);
    if(bad || seen!=1023 || n!=750 || hash!=coefficient_hash(c,n) ||
       expected!=gain || ref!=ref_input_gain_q16 || err!=err_input_gain_q16 ||
       limit!=manifest_limiter || ramp!=manifest_ramp) {
        fprintf(stderr,"Aurras coefficient manifest mismatch\n");return -1;
    }
    return 0;
}
// Dedicated ANC3 manifest: all runtime scaling is explicit; error mic is analysis-only.
static int reference_manifest_check(const int32_t *c,size_t n,int32_t gain) {
    if(!coef_manifest) { fprintf(stderr,"reference-record requires --coef-manifest\n");return -1; }
    FILE *f=fopen(coef_manifest,"r");if(!f){perror(coef_manifest);return -1;}
    char line[256],tail;unsigned hash=0,ref=0,limit=0,guard=0,fraction=0,ramp=0,seen=0;int expected=0,bad=0;
    while(fgets(line,sizeof line,f)) {
        unsigned bit=0;
        if(!strcmp(line,"format=reference-only-fir-v1\n"))bit=1;
        else if(!strcmp(line,"taps=256\n"))bit=2;
        else if(!strcmp(line,"sample_rate=24000\n"))bit=4;
        else if(sscanf(line,"fnv1a32=%x %c",&hash,&tail)==1)bit=8;
        else if(sscanf(line,"coefficient_fraction=%u %c",&fraction,&tail)==1)bit=16;
        else if(sscanf(line,"ramp_step_q16=%u %c",&ramp,&tail)==1)bit=32;
        else if(sscanf(line,"ref_gain_q16=%u %c",&ref,&tail)==1)bit=64;
        else if(sscanf(line,"output_enable_q23=%d %c",&expected,&tail)==1)bit=128;
        else if(sscanf(line,"limiter_q23=%u %c",&limit,&tail)==1)bit=256;
        else if(sscanf(line,"guard_q23=%u %c",&guard,&tail)==1)bit=512;
        else bad=1;
        if(seen&bit)bad=1;
        seen|=bit;
    }
    bad|=ferror(f);fclose(f);
    if(bad || seen!=1023 || n!=256 || hash!=coefficient_hash(c,n) || fraction>30 ||
       !ramp || ramp>65536 || ref!=65536 || ref_input_gain_q16!=ref || expected!=gain ||
       (gain!=0 && gain!=8388607) || limit!=65536 || manifest_limiter!=limit ||
       guard!=58982 || manifest_ramp!=0) {
        fprintf(stderr,"Reference-only coefficient manifest mismatch\n");return -1;
    }
    reference_fraction=fraction;reference_ramp=ramp;return 0;
}
static void reference_load_begin(void) {
    reg_w(CW_COEF_ADDR,1003);reg_w(CW_COEF_DATA,reference_fraction|(reference_ramp<<6));
    reg_w(CW_COEF_COMMIT,next_doorbell());
}
static void select_bank(unsigned bank) {
    reg_w(CW_COEF_ADDR,1001);reg_w(CW_COEF_DATA,bank);
    reg_w(CW_COEF_COMMIT,next_doorbell());
}
static int verify_bank(const int32_t *c,size_t n,unsigned bank) {
    if(reg_r(SW_VERSION)!=VERSION_ENGINE3) return 0;
    select_bank(bank);int bad=0;
    for(size_t i=0;i<n;i++) {
        int32_t expected=bank==2 ? (c[i] & ~255) : c[i];
        if(read_shat((unsigned)i)!=expected) { bad=1;break; }
    }
    select_bank(0);
    if(bad) fprintf(stderr,"actual coefficient bank %u readback mismatch\n",bank);
    return bad;
}
static int marker_contract(const uint8_t *m,size_t n,size_t *first,size_t *last,size_t *count) {
    *first=n;*last=0;*count=0;
    for(size_t i=0;i<n;i++) if(m[i]) {
        if(*first==n) *first=i;
        *last=i;(*count)++;
    }
    return *count && *first>0 && *last<n-1 && *count==*last-*first+1;
}

// SHAT identified using probe before output gain, and mic after input gain.
// Rescale to the actual controller-output -> gained-error path; reject clipping.
static int engine_prepare(int32_t *coefs, size_t n, int32_t gain) {
    if (gain < -8388608 || gain > 8388607) { fprintf(stderr,"engine output gain must be signed Q1.23\n");return -1; }
    if (!isfinite(engine_id_gain) || engine_id_gain == 0 ||
        !isfinite(engine_id_err_gain) || engine_id_err_gain <= 0) {
        fprintf(stderr, "FXE2 requires --engine-id-gain and --engine-id-err-gain from identification metadata\n");
        return -1;
    }
    engine_shat_scale = ((double)gain / 8388608.0 / engine_id_gain) *
                        ((double)err_input_gain_q16 / 65536.0 / engine_id_err_gain);
    unsigned nonzero=0;
    engine_source_hash=engine_effective_hash=2166136261u;
    for (size_t i=0;i<n;i++) {
        for(unsigned b=0;b<3;b++) engine_source_hash=(engine_source_hash^(((uint32_t)coefs[i]>>(b*8))&255))*16777619u;
        double c=round(coefs[i]*engine_shat_scale);
        if (!isfinite(c) || c < -8388608 || c > 8388607) {
            fprintf(stderr,"effective SHAT clips at tap %zu; reduce gain or re-identify\n",i); return -1;
        }
        coefs[i]=(int32_t)c;
        for(unsigned b=0;b<3;b++) engine_effective_hash=(engine_effective_hash^(((uint32_t)coefs[i]>>(b*8))&255))*16777619u;
        if ((coefs[i] >> 8)!=0) nonzero++;
    }
    if (gain && !nonzero) { fprintf(stderr,"effective SHAT quantized to zero\n");return -1; }
    reg_w(CW_COEF_ADDR,1000);reg_w(CW_COEF_DATA,engine_mu);
    reg_w(CW_COEF_COMMIT,next_doorbell());
    printf("engine_shat_scale=%.12g engine_mu_q15=%u effective_nonzero_taps=%u\n",engine_shat_scale,engine_mu,nonzero);
    return 0;
}
static int engine_verify(const int32_t *coefs,size_t n) {
    for(size_t i=0;i<n;i++) if(read_shat((unsigned)i)!=coefs[i]) {
        fprintf(stderr,"effective SHAT readback mismatch at tap %zu\n",i);return -1;
    }
    if((unsigned)read_shat(782)!=engine_mu) {
        fprintf(stderr,"engine mu readback mismatch\n");return -1;
    }
    return 0;
}
static void engine_provenance(FILE *f) {
    fprintf(f,"engine_source_fnv1a32=%08x\nengine_effective_fnv1a32=%08x\n",engine_source_hash,engine_effective_hash);
    fprintf(f,"engine_id_gain=%.12g\nengine_id_err_gain=%.12g\nengine_shat_scale=%.12g\nengine_requested_mu_q15=%u\n",
            engine_id_gain,engine_id_err_gain,engine_shat_scale,engine_mu);
}

static void guard_telemetry(FILE *f) {
    static const char *guard[] = {"trip", "raw_error_peak", "dac_active", "physical_dac_peak",
        "baseline_frames", "baseline_ref_power", "baseline_err_power", "baseline_hf_power", "trip_frame", "limiter_count"};
    for(unsigned k=0;k<(reg_r(SW_VERSION)==VERSION_ENGINE3?10u:8u);k++) {
        uint32_t lo=(uint32_t)read_shat(800+2*k)&0xffffffu;
        uint32_t hi=(uint32_t)read_shat(801+2*k)&0xffu;
        fprintf(f,"engine_guard_%s=%u\n",guard[k],lo|(hi<<24));
    }
}

// Read after stopping the core: split 24/8-bit reads then form one signed word.
static void engine_telemetry(FILE *f) {
    static const char *names[] = {"sat_out", "sat_aux", "w_clamps", "wd_trips",
        "wd_muted", "fxd_pow", "x_pow", "e_pow", "norm_shift", "sup_trips",
        "y_pow", "samples", "nonzero_updates", "max_update", "weight_peak", "weight_q", "mu_q15"};
    for (unsigned k=0; k<17; k++) {
        uint32_t lo=(uint32_t)read_shat(750+2*k)&0xffffffu;
        uint32_t hi=(uint32_t)read_shat(751+2*k)&0xffu;
        fprintf(f, "engine_%s=%d\n", names[k], (int32_t)(lo|(hi<<24)));
    }
    guard_telemetry(f);
    engine_provenance(f);
}

// Plain decimal signed integers, one per line (MATLAB's *_q23_int.txt
// reference vectors -- x/d/s_true/y/e), as opposed to read_hex24_lines'
// hex format (shat_final_q23_hex.txt).
static int read_int_lines(const char *path, int32_t **out, size_t *count) {
    FILE *f = fopen(path, "r"); if (!f) { perror(path); return -1; }
    size_t cap = 1024, n = 0; int32_t *buf = malloc(cap * sizeof *buf);
    char line[64];
    while (fgets(line, sizeof line, f)) {
        char *end; long v = strtol(line, &end, 10);
        if (end == line) continue;
        if (n == cap) { cap *= 2; buf = realloc(buf, cap * sizeof *buf); }
        buf[n++] = (int32_t)v;
    }
    fclose(f); *out = buf; *count = n; return 0;
}

static void load_dplant(const int32_t *coefs, size_t count) {
    reg_w(CW_DPLANT_COEF_ADDR, 0);
    for (size_t i = 0; i < count; i++) {
        reg_w(CW_DPLANT_COEF_DATA, (uint32_t)coefs[i] & 0xFFFFFFu);
        reg_w(CW_DPLANT_COEF_COMMIT, next_doorbell());
    }
}

static int wait_core_idle(unsigned timeout_ms) {
    uint64_t end = now_ns() + (uint64_t)timeout_ms * 1000000ull;
    while (now_ns() < end) {
        if (reg_r(SW_CORE_IDLE) & 1u) return 0;
    }
    return -1;
}

// zu15mini's Phase 4 digital closed-loop regression, ported onto this
// project's register-driven (no-DMA) delivery mechanism -- see
// docs/kr260_axil_live_anc_port.md and axil_phase4_bridge.sv. Submits
// x[n]/d[n] one sample at a time via P4_X_IN/P4_D_IN/P4_SAMPLE_COMMIT,
// polls P4_RESULT_COUNT for completion (same idiom as id_completed), and
// compares y[n]/e[n] against MATLAB reference vectors for exact integer
// equality -- PASS requires zero mismatches on both, matching zu15mini's
// own phase4_closed_loop_test.c pass criterion exactly.
static int cmd_phase4(const char *shat_path, const char *splant_path,
                       const char *x_path, const char *d_path,
                       const char *y_ref_path, const char *e_ref_path) {
    int32_t *shat, *splant, *x, *d, *y_ref, *e_ref;
    size_t n_shat, n_splant, n_x, n_d, n_y_ref, n_e_ref;
    if (read_hex24_lines(shat_path, &shat, &n_shat)) return 1;
    if (read_int_lines(splant_path, &splant, &n_splant)) return 1;
    if (read_int_lines(x_path, &x, &n_x)) return 1;
    if (read_int_lines(d_path, &d, &n_d)) return 1;
    if (read_int_lines(y_ref_path, &y_ref, &n_y_ref)) return 1;
    if (read_int_lines(e_ref_path, &e_ref, &n_e_ref)) return 1;
    if (n_x != n_d || n_x != n_y_ref || n_x != n_e_ref) {
        fprintf(stderr, "vector length mismatch: x=%zu d=%zu y=%zu e=%zu\n", n_x, n_d, n_y_ref, n_e_ref);
        return 1;
    }

    safe_init(); // audio_enable=0, id_enable=0, mute=1, dma_reset pulsed -- resets the shared core
    if (wait_core_idle(2000)) { fprintf(stderr, "core did not go idle after reset\n"); return 1; }

    printf("loading %zu shat coefficients...\n", n_shat);
    load_shat(shat, n_shat);
    printf("loading %zu digital-plant (s_test) coefficients...\n", n_splant);
    load_dplant(splant, n_splant);

    reg_w(CW_MODE, MODE_PHASE4);

    printf("running %zu samples...\n", n_x);
    uint32_t last_count = reg_r(SW_P4_RESULT_COUNT);
    int y_mismatch = 0, e_mismatch = 0;
    // ANC performance: disturbance-vs-residual energy ratio (attenuation,
    // in dB), the standard noise-reduction figure for an ANC regression --
    // accumulated both from the actual hardware-captured e[n] and from the
    // MATLAB reference e[n], as a sanity-check baseline.
    double sum_d2 = 0.0, sum_e2_hw = 0.0, sum_e2_ref = 0.0, sum_y2_hw = 0.0;
    for (size_t i = 0; i < n_x; i++) {
        reg_w(CW_P4_X_IN, (uint32_t)x[i] & 0xFFFFFFu);
        reg_w(CW_P4_D_IN, (uint32_t)d[i] & 0xFFFFFFu);
        reg_w(CW_P4_SAMPLE_COMMIT, next_doorbell());
        uint32_t cur;
        while ((cur = reg_r(SW_P4_RESULT_COUNT)) == last_count) ; // busy-poll, same core turnaround as zu15mini's own DMA-paced wait
        last_count = cur;
        int32_t y = sext24(reg_r(SW_P4_Y_OUT));
        int32_t e = sext24(reg_r(SW_P4_E_OUT));
        if (y != y_ref[i]) { if (y_mismatch < 10) printf("Y MISMATCH i=%zu got=%d expect=%d\n", i, y, y_ref[i]); y_mismatch++; }
        if (e != e_ref[i]) { if (e_mismatch < 10) printf("E MISMATCH i=%zu got=%d expect=%d\n", i, e, e_ref[i]); e_mismatch++; }
        sum_d2 += (double)d[i] * (double)d[i];
        sum_e2_hw += (double)e * (double)e;
        sum_e2_ref += (double)e_ref[i] * (double)e_ref[i];
        sum_y2_hw += (double)y * (double)y;
    }

    reg_w(CW_MODE, MODE_LIVE); // restore Phase 5 live default

    printf("Y_COMPARE total=%zu mismatches=%d\n", n_x, y_mismatch);
    printf("E_COMPARE total=%zu mismatches=%d\n", n_x, e_mismatch);
    int fail = (y_mismatch != 0) || (e_mismatch != 0);
    printf(fail ? "PHASE4_CLOSED_LOOP: FAIL\n" : "PHASE4_CLOSED_LOOP: PASS\n");

    double atten_hw_db = 10.0 * log10(sum_d2 / sum_e2_hw);
    double atten_ref_db = 10.0 * log10(sum_d2 / sum_e2_ref);
    printf("ANC_PERFORMANCE: disturbance_rms=%.1f residual_rms(hw)=%.1f residual_rms(matlab_ref)=%.1f output_rms(hw)=%.1f\n",
           sqrt(sum_d2 / n_x), sqrt(sum_e2_hw / n_x), sqrt(sum_e2_ref / n_x), sqrt(sum_y2_hw / n_x));
    printf("ANC_PERFORMANCE: attenuation(hw)=%.2f dB  attenuation(matlab_ref)=%.2f dB\n", atten_hw_db, atten_ref_db);
    return fail;
}

static int cmd_clock_check(unsigned timeout_ms) {
    safe_init();
    reg_w(CW_AUDIO_ENABLE, 1);
    int rc = wait_clk_locked(timeout_ms);
    printf(rc ? "audio clock did NOT lock\n" : "audio clock locked\n");
    reg_w(CW_AUDIO_ENABLE, 0);
    return rc;
}

static int cmd_status(void) { print_status(); return 0; }

// Bare register self-test, kept from Stage A: write distinct values to a
// few CTRL words and read them back, plus the SCRATCH -> SCRATCH_ECHO
// round trip.
static int cmd_selftest(void) {
    int errors = 0;
    uint32_t got;
    reg_w(CW_SCRATCH, 0xDEADBEEFu);
    got = reg_r(SW_SCRATCH_ECHO);
    printf("scratch echo: wrote=0xdeadbeef got=0x%08x %s\n", got, got == 0xDEADBEEFu ? "OK" : "FAIL");
    if (got != 0xDEADBEEFu) errors++;
    printf("version: 0x%08x (%s)\n", reg_r(SW_VERSION), version_ok(reg_r(SW_VERSION)) ? "OK" : "FAIL");
    if (!version_ok(reg_r(SW_VERSION))) errors++;
    for (uint32_t i = 1; i <= 5; i++) {
        reg_w(CW_SCRATCH, i * 0x01010101u);
        got = reg_r(SW_SCRATCH_ECHO);
        printf("iter %u: wrote=0x%08x got=0x%08x %s\n", i, i * 0x01010101u, got,
               got == i * 0x01010101u ? "OK" : "FAIL");
        if (got != i * 0x01010101u) errors++;
    }
    printf(errors == 0 ? "SELFTEST_PASS\n" : "SELFTEST_FAIL: %d error(s)\n", errors);
    return errors ? 1 : 0;
}

static int cmd_version_loop(int n) {
    int bad = 0, first_bad = -1;
    for (int i = 0; i < n; i++) {
        uint32_t v = reg_r(SW_VERSION);
        if (!version_ok(v)) {
            bad++;
            if (first_bad < 0) first_bad = i;
            if (bad <= 5) printf("iter %d: version=0x%08x\n", i, v);
        }
    }
    printf("total=%d bad=%d first_bad_iter=%d\n", n, bad, first_bad);
    return bad ? 1 : 0;
}

static int cmd_monitor(unsigned seconds) {
    safe_init();
    reg_w(CW_AUDIO_ENABLE, 1);
    if (wait_clk_locked(2000)) { fprintf(stderr, "audio clock did not lock\n"); return 1; }
    printf("monitoring muted (mute stays asserted) for %us -- peak meters should move if there is real signal on the ADC\n", seconds);
    for (unsigned i = 0; i < seconds; i++) { delay_ms(1000); print_status(); }
    reg_w(CW_AUDIO_ENABLE, 0);
    return 0;
}

static int cmd_identify(unsigned seconds, const char *out_path, int32_t gain_q23) {
    safe_init();
    reg_w(CW_ID_ENABLE, 1);
    reg_w(CW_OUTPUT_GAIN, (uint32_t)gain_q23 & 0xFFFFFFu);
    reg_w(CW_OUTPUT_CTRL, 0); // unmute the identification probe
    reg_w(CW_AUDIO_ENABLE, 1);
    if (wait_clk_locked(2000)) {
        reg_w(CW_OUTPUT_CTRL, 1); reg_w(CW_AUDIO_ENABLE, 0);
        fprintf(stderr, "audio clock did not lock\n"); return 1;
    }
    printf("identifying for up to %us...\n", seconds);
    uint32_t last = reg_r(SW_ID_COMPLETED);
    for (unsigned i = 0; i < seconds; i++) {
        delay_ms(1000);
        uint32_t cur = reg_r(SW_ID_COMPLETED);
        printf("id_completed=%u (+%u) dac_peak_q23=%d live_faults=0x%x\n", cur, cur - last,
               sext24(reg_r(SW_DAC_PEAK)), reg_r(SW_LIVE_FAULTS));
        last = cur;
    }
    int probe_peak = sext24(reg_r(SW_DAC_PEAK));
    reg_w(CW_OUTPUT_CTRL, 1);
    reg_w(CW_AUDIO_ENABLE, 0);
    if (!probe_peak) { fprintf(stderr, "identification probe never reached the DAC\n"); return 1; }
    if (out_path) {
        FILE *f = fopen(out_path, "w");
        if (!f) { perror(out_path); return 1; }
        for (unsigned a = 0; a < 750; a++) fprintf(f, "%06x\n", read_shat(a) & 0xFFFFFFu);
        fclose(f);
        printf("wrote %s\n", out_path);
    }
    return 0;
}

// Live direct ADC->DAC loopback, bypassing the FxLMS core entirely (see
// kr260_axil_dma_top.sv's loopback mux). err_select picks the error-mic
// channel instead of the reference-mic channel; gain/limiter/ramp still
// apply, same as "live", since the mux sits ahead of audio_output_stage.
// Named "loopback" -- see cmd_wav_loopback below for the unrelated,
// WAV-file-based "wav-loopback" command from kr260_audio_tool.c.
static int cmd_loopback(int err_select, int32_t gain_q23, uint32_t limiter, uint8_t ramp_step, unsigned seconds) {
    safe_init();
    reg_w(CW_LOOPBACK_CTRL, (err_select ? 0x3u : 0x1u));
    reg_w(CW_OUTPUT_GAIN, (uint32_t)gain_q23 & 0xFFFFFFu);
    reg_w(CW_LIMITER_THRESHOLD, limiter & 0xFFFFFFu);
    reg_w(CW_OUTPUT_CTRL, ((uint32_t)ramp_step << 8)); // mute=0
    reg_w(CW_AUDIO_ENABLE, 1);
    if (wait_clk_locked(2000)) { fprintf(stderr, "audio clock did not lock\n"); return 1; }
    printf("live loopback (%s channel) running for %us\n", err_select ? "error-mic" : "reference-mic", seconds);
    for (unsigned i = 0; i < seconds; i++) { delay_ms(1000); print_status(); }
    reg_w(CW_OUTPUT_CTRL, 0x1); // re-mute before disabling
    delay_ms(50);
    reg_w(CW_AUDIO_ENABLE, 0);
    reg_w(CW_LOOPBACK_CTRL, 0);
    return 0;
}

static int cmd_live(int32_t gain_q23, uint32_t limiter, uint8_t ramp_step, unsigned seconds,
                     const char *shat_path, int algorithm) {
    if (algorithm != CORE_FXLMS && !shat_path) { fprintf(stderr, "alternative core requires -s with exactly 750 Q1.23 coefficients\n"); return 2; }
    if (algorithm == CORE_AURRAS && require_aurras_image()) return 1;
    if (algorithm == CORE_ENGINE && require_engine_image()) return 1;
    safe_init();
    // Load shat AFTER safe_init(), not before: safe_init() pulses
    // CW_DMA_RESET, which resets the whole shared FxLMS core (a walking-
    // clear that zeroes shat along with everything else -- see
    // anc_fxlms_24k_bram.sv's CLR_ALL state). Loading shat before this
    // point (the previous, longstanding bug -- present verbatim in the
    // original kr260_axil_tool.c too, not something Stage C introduced)
    // meant the coefficients were always wiped before live ever
    // processed a sample: with shat=0, xf_hist=dot(shat,x_hist) is
    // always 0, so every w_ctrl update term (mu*e*xf) is 0, so the
    // adaptive filter can never move off zero and y_out stays exactly 0
    // forever, regardless of the actual input signal. Confirmed via RTL
    // simulation (tb_live_calibration_investigate.sv): sa_dout read 0
    // for every tap despite a real, nonzero shat_final_q23_hex.txt.
    // Safe to load here: safe_init()'s own delay_ms(1)+delay_ms(1) take
    // ~2ms, while the hardware's post-reset walking-clear (CTRL_LEN=1050
    // cycles at ~100MHz) completes in ~10.5us -- ample margin for the
    // core to have already returned to idle by the time this runs.
    if (shat_path) {
        int32_t *coefs; size_t n2;
        if (read_hex24_lines(shat_path, &coefs, &n2)) { fprintf(stderr, "failed to read %s\n", shat_path); return 1; }
        if (algorithm != CORE_FXLMS && n2 != 750) { fprintf(stderr, "alternative core requires exactly 750 taps\n"); free(coefs); return 2; }
        if (algorithm == CORE_AURRAS && aurras_manifest_check(coefs,n2,gain_q23)) { free(coefs);return 2; }
        if (algorithm == CORE_ENGINE && engine_prepare(coefs,n2,gain_q23)) { free(coefs); return 2; }
        load_shat(coefs, n2);
        if (algorithm != CORE_FXLMS && verify_bank(coefs,n2,algorithm==CORE_AURRAS?1:2)) { free(coefs);return 1; }
        if (algorithm == CORE_ENGINE && engine_verify(coefs,n2)) { free(coefs); return 1; }
        free(coefs);
    }
    if (algorithm == CORE_FXLMS && fxlms_nlms_configure()) return 2;
    reg_w(CW_MODE, algorithm == CORE_ENGINE ? MODE_ENGINE : algorithm == CORE_AURRAS ? MODE_AURRAS : MODE_LIVE);
    reg_w(CW_OUTPUT_GAIN, (uint32_t)gain_q23 & 0xFFFFFFu);
    if (algorithm == CORE_ENGINE) printf("anc-engine output_gain_q23=%d\n", sext24(reg_r(CW_OUTPUT_GAIN)));
    reg_w(CW_LIMITER_THRESHOLD, limiter & 0xFFFFFFu);
    if (algorithm != CORE_FXLMS) {
        reg_w(CW_MODE, MODE_IDLE); reg_w(CW_OUTPUT_CTRL,1);
        reg_w(CW_AUDIO_ENABLE,1);
        if(wait_clk_locked(2000)) { reg_w(CW_AUDIO_ENABLE,0); return 1; }
        delay_ms(1500);
        reg_w(CW_MODE,algorithm==CORE_ENGINE?MODE_ENGINE:MODE_AURRAS);
    }
    reg_w(CW_OUTPUT_CTRL, ((uint32_t)ramp_step << 8)); // mute=0
    reg_w(CW_AUDIO_ENABLE, 1);
    if (wait_clk_locked(2000)) { fprintf(stderr, "audio clock did not lock\n"); return 1; }
    printf("%s running for %us (Ctrl-C to stop early is not handled -- runs exactly this long)\n",
           algorithm == CORE_ENGINE ? "anc-engine" : algorithm == CORE_AURRAS ? "Aurras fixed FIR" : "live ANC", seconds);
    for (unsigned i = 0; i < seconds; i++) { delay_ms(1000); print_status(); }
    reg_w(CW_OUTPUT_CTRL, 0x1); // re-mute before disabling
    delay_ms(50);
    reg_w(CW_AUDIO_ENABLE, 0);
    delay_ms(1);
    if (algorithm == CORE_ENGINE) engine_telemetry(stdout);
    else if(algorithm==CORE_AURRAS) guard_telemetry(stdout);
    else fxlms_nlms_telemetry(stdout);
    reg_w(CW_MODE, MODE_LIVE);
    return (algorithm != CORE_FXLMS && read_shat(800)) ? 3 : 0;
}

// ---------------------------------------------------------------------
// WAV playback/record (from kr260_audio_tool.c), driven onto the shared
// axi_dma UIO region mapped by map_dma_buffer() above. Frame format
// unchanged: one 64-bit beat per stereo frame, left in bits [23:0], right
// in bits [55:32].
// ---------------------------------------------------------------------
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

static void suffixed_path(char *out, size_t out_sz, const char *base, const char *suffix) {
    const char *slash = strrchr(base, '/'), *dot = strrchr(base, '.');
    if (dot && (!slash || dot > slash)) snprintf(out, out_sz, "%.*s_%s%s", (int)(dot - base), base, suffix, dot);
    else snprintf(out, out_sz, "%s_%s", base, suffix);
}

// Software volume: scales each 24-bit sample by `volume` (1.0 = 100%,
// unity) before it's written to the DMA buffer. There's no gain stage in
// the WAV playback path's RTL (a plain DMA->i2s_playback_stream->i2s_tx
// passthrough, distinct from the ANC path's audio_output_stage -- see
// kr260_axil_dma_top.sv's DAC-source mux comment), so this is done
// entirely in software on the PCM data itself.
static int32_t apply_volume(int32_t sample, double volume) {
    double scaled = (double)sample * volume;
    if (scaled > 8388607.0) scaled = 8388607.0;
    if (scaled < -8388608.0) scaled = -8388608.0;
    return (int32_t)scaled;
}

// do_reset must be 0 when the other channel may be concurrently in flight:
// axi_dma's Reset (RS) bit in EITHER channel's control register resets the
// whole IP core, not just that channel (PG021) -- issuing it from both a
// play and a record thread running concurrently makes each transfer
// destroy the other's in-progress one. Sequential-only callers (cmd_play/
// cmd_record) keep do_reset=1, matching the original, separately-verified
// behavior; cmd_wav_loopback resets the core once up front, then runs both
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

static int cmd_play(const char *in, unsigned bits_out, unsigned dma_timeout_ms, double volume,
                     const char *du, const char *bu, const char *su) {
    struct wav w; if (read_wav(in, &w)) return 1;
    int ufd, bfd; unsigned char *mem; size_t map_n; uint64_t phys;
    if (map_dma_buffer(du, bu, su, &ufd, &bfd, &mem, &map_n, &phys)) return 1;
    if (wav_enter()) { fprintf(stderr, "audio clock did not lock\n"); return 1; }
    wav_ctrl_write_bit(WAV_BIT_REPLAY_ENABLE, 1);
    unsigned char *src = mem; uint32_t status_accum = 0;
    // Reset the axi_dma core once, before the first chunk only. i2s_
    // playback_stream's FIFO is 16 entries (~0.7ms of margin at 24kHz) --
    // resetting the whole DMA core (do_reset=1) between every CHUNK_FRAMES
    // (2000 frames, ~83ms) transfer stalls M_AXIS_MM2S just long enough for
    // that tiny FIFO to run dry at every chunk boundary, causing a sticky
    // playback underflow (and silent/garbled output) for any file spanning
    // more than one chunk. Once the core is running, a fresh SA/LEN/RUN
    // write for the next chunk (do_reset=0) starts immediately with no
    // stall -- no reset is needed between back-to-back transfers.
    for (size_t base = 0; base < w.frames; base += CHUNK_FRAMES) {
        size_t n = w.frames - base < CHUNK_FRAMES ? w.frames - base : CHUNK_FRAMES;
        for (size_t i = 0; i < n; i++) {
            int32_t l = apply_volume(wav_sample(&w, base + i, 0), volume);
            int32_t r = apply_volume(w.channels == 2 ? wav_sample(&w, base + i, 1) : wav_sample(&w, base + i, 0), volume);
            uint64_t frame = ((uint64_t)((uint32_t)r & 0xffffffu) << 32) | ((uint32_t)l & 0xffffffu);
            memcpy(src + i * FRAME_BYTES, &frame, FRAME_BYTES);
        }
        __sync_synchronize();
        if (mm2s_transfer(phys, n * FRAME_BYTES, dma_timeout_ms, base == 0)) { fprintf(stderr, "playback DMA failed\n"); return 1; }
        status_accum |= reg_r(SW_AUDIO_STATUS);
    }
    // SW_AUDIO_STATUS's playback ovf/udf bits are sticky (unlike
    // kr260_audio_tool.c's original axi_gpio live-level status), so this
    // polling loop is no longer strictly necessary to catch a transient
    // fault -- kept anyway for a minimal diff and because it costs nothing.
    unsigned tail_ms = (unsigned)((w.frames * 1000ull) / 24000ull + 100);
    for (unsigned waited = 0; waited < tail_ms; waited += 5) { status_accum |= reg_r(SW_AUDIO_STATUS); delay_ms(5); }
    fprintf(stderr, "playback status (accumulated over run): clk_locked=%u overflow=%u underflow=%u\n",
        status_accum & 1u, (status_accum >> 5) & 1u, (status_accum >> 6) & 1u);
    wav_exit();
    free(w.data); munmap(mem, map_n); munmap((void *)dma, DMA_MAP); close(bfd); close(ufd);
    (void)bits_out;
    return 0;
}

// Never send 256-frame transfers to an older one-frame-TLAST image.
static int record_contract(size_t frames) {
    if (!frames || frames > UINT32_MAX) {
        fprintf(stderr, "record frame count must be 1..UINT32_MAX\n"); return -1;
    }
    if (reg_r(SW_RECORD_CAPS) != RECORD_CAPS_V2) {
        fprintf(stderr, "record requires REC2 packet/finite-capture FPGA image\n"); return -1;
    }
    return 0;
}
static int record_arm(size_t frames) {
    reg_w(CW_RECORD_FRAMES, (uint32_t)frames);
    if (reg_r(CW_RECORD_FRAMES) != frames) {
        fprintf(stderr, "record frame-limit readback failed\n"); return -1;
    }
    return 0;
}

static int cmd_record(const char *out, size_t frames, unsigned bits, unsigned dma_timeout_ms,
                       const char *du, const char *bu, const char *su) {
    if (bits != 16 && bits != 24) return 2;
    if (record_contract(frames)) return 1;
    int ufd, bfd; unsigned char *mem; size_t map_n; uint64_t phys;
    if (map_dma_buffer(du, bu, su, &ufd, &bfd, &mem, &map_n, &phys)) return 1;
    size_t half = map_n / 2;
    int rc = 1;
    int32_t *left_samples = NULL, *right_samples = NULL;
    if (half < RECORD_CHUNK_FRAMES * FRAME_BYTES) {
        fprintf(stderr, "u-dma-buf is too small for REC2 packets\n"); goto record_done;
    }
    left_samples = calloc(frames, sizeof *left_samples);
    right_samples = calloc(frames, sizeof *right_samples);
    if (!left_samples || !right_samples) goto record_done;
    if (wav_enter()) { fprintf(stderr, "audio clock did not lock\n"); goto record_done; }
    if (record_arm(frames)) goto record_done;
    wav_ctrl_write_bit(WAV_BIT_RECORD_ENABLE, 1);
    unsigned char *dst = mem + half;
    for (size_t done = 0; done < frames; done += RECORD_CHUNK_FRAMES) {
        size_t n = frames - done < RECORD_CHUNK_FRAMES ? frames - done : RECORD_CHUNK_FRAMES;
        if (s2mm_transfer(phys + half, n * FRAME_BYTES, dma_timeout_ms, done == 0)) {
            fprintf(stderr, "record DMA failed at frame %zu\n", done); goto record_done;
        }
        for (size_t i = 0; i < n; i++) {
            uint64_t frame; memcpy(&frame, dst + i * FRAME_BYTES, FRAME_BYTES);
            left_samples[done + i] = sext24((uint32_t)frame);
            right_samples[done + i] = sext24((uint32_t)(frame >> 32));
        }
    }
    wav_exit();
    if ((reg_r(SW_AUDIO_STATUS) >> 7) & 1u) {
        fprintf(stderr, "record FIFO overflow; capture is incomplete\n"); goto record_done;
    }
    char left_path[600], right_path[600];
    suffixed_path(left_path, sizeof left_path, out, "left");
    suffixed_path(right_path, sizeof right_path, out, "right");
    rc = write_wav(left_path, left_samples, frames, bits) || write_wav(right_path, right_samples, frames, bits);
    if (!rc) printf("Recorded %zu frames to %s, %s\n", frames, left_path, right_path);
record_done:
    wav_exit();
    free(left_samples); free(right_samples);
    munmap(mem, map_n); munmap((void *)dma, DMA_MAP); close(bfd); close(ufd);
    return rc;
}

// Analog loopback test: play a WAV out the DAC while simultaneously
// capturing on the ADC, to check the round trip through the actual codec
// hardware. Renamed from kr260_audio_tool.c's "loopback" to "wav-loopback"
// here to resolve the collision with the ANC's own live ADC->DAC
// "loopback" command above.
struct play_thread_arg { const struct wav *w; unsigned char *src; uint64_t phys; unsigned timeout; int rc; };
struct record_thread_arg { unsigned char *dst; uint64_t phys; size_t frames; unsigned timeout; int32_t *left, *right; int rc; uint8_t *markers; unsigned char *trace; size_t completed; };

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
    size_t stride=a->trace?32u:FRAME_BYTES;
    uint32_t previous=0;
    for (size_t done = 0; done < a->frames; done += RECORD_CHUNK_FRAMES) {
        size_t n = a->frames - done < RECORD_CHUNK_FRAMES ? a->frames - done : RECORD_CHUNK_FRAMES;
        if (s2mm_transfer(a->phys, n * stride, a->timeout, 0)) { a->rc = 1; return NULL; }
        if(a->trace) memcpy(a->trace+done*stride,a->dst,n*stride);
        for (size_t i = 0; i < n; i++) {
            uint64_t frame; memcpy(&frame, a->dst + i * stride, FRAME_BYTES);
            a->left[done + i] = sext24((uint32_t)frame);
            a->right[done + i] = sext24((uint32_t)(frame >> 32));
            if (a->markers) a->markers[done+i]=(uint8_t)((frame>>24)&1u);
            if(a->trace) {
                uint32_t w[8];memcpy(w,a->dst+i*stride,32);
                if((w[2]>>24)!=0xd3 || (w[0]&(1u<<26)) ||
                    ((done+i)>0 && w[3]!=previous+1)) a->rc=1;
                previous=w[3];
            }
        }
        a->completed=done+n;
        if(a->rc) return NULL;
    }
    return NULL;
}

static void print_stats(const char *label, const int32_t *s, size_t n) {
    int32_t mn = s[0], mx = s[0]; double sumsq = 0;
    for (size_t i = 0; i < n; i++) { if (s[i] < mn) mn = s[i]; if (s[i] > mx) mx = s[i]; sumsq += (double)s[i] * s[i]; }
    printf("%s: min=%d max=%d rms=%.1f\n", label, mn, mx, sqrt(sumsq / n));
}

// Keep the ADC/DMA running while the shared FxLMS core switches from idle
// (baseline) to live and back. Samples live in ordinary DDR-backed process
// memory after each DMA beat; bit 24 tags the live interval in hardware.
// REC2 uses 256-frame packets with TLAST on the final short packet.
// Hardware stops ADC writes after the requested number of frames.
// Never reset the shared core after loading shat. identify-record uses the
// same transport, starts ID instead of ANC, and saves the final coefficients.
// The REC2 marker denotes ANC only: ID metadata intentionally has no claimed
// sample-accurate probe-start frame. Both raw ADC channels remain synchronized.
static int cmd_live_record(const char *out, const char *shat_path, unsigned live_seconds,
                           int32_t gain_q23, uint32_t limiter, uint8_t ramp_step,
                           unsigned dma_timeout_ms, const char *du, const char *bu, const char *su, int identification, int algorithm) {
    if (algorithm == CORE_REFERENCE && reg_r(SW_VERSION)!=VERSION_ENGINE3) { fprintf(stderr,"reference-record requires ANC3 image\n");return 2; }
    if (algorithm == CORE_AURRAS && require_aurras_image()) return 1;
    if (algorithm == CORE_ENGINE && require_engine_image()) return 1;
    if(trace_output==4 && (identification || (algorithm!=CORE_FXLMS && algorithm!=CORE_REFERENCE))) { fprintf(stderr,"--trace-three requires FxLMS or reference-only record\n");return 2; }
    if(trace_output && ((identification && trace_output==1) || reg_r(SW_VERSION)!=VERSION_ENGINE3)) {
        fprintf(stderr,"Trace capture requires ANC3; identify-record supports DAC/mic traces only\n");return 2;
    }
    const unsigned baseline_seconds = 3, after_seconds = 3;
    if (!out || (!identification && !shat_path) || live_seconds == 0 || live_seconds > 24) {
        fprintf(stderr, "capture requires -o, live-record also -s, with -t in 1..24 (30s total)\n");
        return 2;
    }
    size_t frames = (size_t)(baseline_seconds + live_seconds + after_seconds) * 24000u;
    int ufd = -1, bfd = -1, rc = 1;
    unsigned char *mem = NULL;
    size_t map_n = 0;
    uint64_t phys = 0;
    int32_t *left = NULL, *right = NULL;
    unsigned char *trace_data=NULL;
    uint8_t *markers = NULL;
    pthread_t thread;
    int thread_started = 0;
    if (map_dma_buffer(du, bu, su, &ufd, &bfd, &mem, &map_n, &phys)) goto done;
    if (record_contract(frames)) goto done;
    if (map_n / 2 < RECORD_CHUNK_FRAMES * (trace_output==4?32u:FRAME_BYTES)) { fprintf(stderr, "u-dma-buf is too small\n"); goto done; }
    left = calloc(frames, sizeof *left);
    right = calloc(frames, sizeof *right);
    markers = calloc(frames, 1);
    if(trace_output==4) trace_data=calloc(frames,32);
    if (!left || !right || !markers || (trace_output==4&&!trace_data)) goto done;
    safe_init();
    if(identification && id_reference) reg_w(CW_AUDIO_CTRL,1);
    wav_reset();
    reg_w(CW_STATUS_CLEAR_COMMIT, next_doorbell());
    reg_w(CW_MODE, MODE_IDLE);
    int32_t *coefs = NULL; size_t ncoefs = 0;
    if (!identification) {
        if (read_hex24_lines(shat_path, &coefs, &ncoefs)) goto done;
        if (algorithm != CORE_FXLMS && ncoefs != (algorithm==CORE_REFERENCE?256u:750u)) { fprintf(stderr, "alternative core requires exactly 750 taps\n"); free(coefs); goto done; }
        if (algorithm == CORE_AURRAS && aurras_manifest_check(coefs,ncoefs,gain_q23)) { free(coefs);goto done; }
        if (algorithm == CORE_ENGINE && engine_prepare(coefs,ncoefs,gain_q23)) { free(coefs); goto done; }
        if(algorithm==CORE_REFERENCE) { if(reference_manifest_check(coefs,ncoefs,gain_q23)){free(coefs);goto done;} reference_load_begin(); }
        load_shat(coefs, ncoefs);
        if (algorithm != CORE_FXLMS && verify_bank(coefs,ncoefs,algorithm==CORE_AURRAS?1:algorithm==CORE_REFERENCE?3:2)) { free(coefs);goto done; }
        if(algorithm==CORE_REFERENCE && ((read_shat(841)&1)==0 || read_shat(840) || read_shat(842)!=(int)reference_fraction || read_shat(843)!=(int)reference_ramp)){fprintf(stderr,"reference core load/status mismatch\n");free(coefs);goto done;}
        if (algorithm == CORE_ENGINE && engine_verify(coefs,ncoefs)) { free(coefs); goto done; }
        if (algorithm == CORE_FXLMS && fxlms_nlms_configure()) { free(coefs); rc = 2; goto done; }
    }
    free(coefs);
    if(trace_output) { reg_w(CW_COEF_ADDR,1002);reg_w(CW_COEF_DATA,trace_output);reg_w(CW_COEF_COMMIT,next_doorbell()); }
    reg_w(CW_OUTPUT_GAIN, (uint32_t)gain_q23 & 0xffffffu);
    reg_w(CW_LIMITER_THRESHOLD, limiter & 0xffffffu);
    uint64_t end = now_ns() + (uint64_t)dma_timeout_ms * 1000000ull;
    dw(S2MM_CR, RESET);
    while (dr(S2MM_CR) & RESET) {
        if (now_ns() >= end) { fprintf(stderr, "S2MM reset timed out\n"); goto done; }
    }
    if (record_arm(frames)) goto done;
    struct record_thread_arg arg = { .dst = mem + map_n / 2, .phys = phys + map_n / 2,
        .frames = frames, .timeout = dma_timeout_ms, .left = left, .right = right,
        .markers = markers, .trace=trace_data };
    wav_ctrl_write_bit(WAV_BIT_RECORD_ENABLE, 1);
    if (pthread_create(&thread, NULL, record_thread_fn, &arg)) goto done;
    thread_started = 1;
    reg_w(CW_AUDIO_ENABLE, 1);
    if (wait_clk_locked(2000)) { fprintf(stderr, "audio clock did not lock\n"); goto done; }
    printf("recording baseline %us, %s %us, baseline %us\n",
           baseline_seconds, identification ? "identification" : "ANC", live_seconds, after_seconds);
    delay_ms(baseline_seconds * 1000u);
    reg_w(CW_ID_ENABLE, identification ? 1 : 0);
    reg_w(CW_OUTPUT_CTRL, (uint32_t)ramp_step << 8);
    reg_w(CW_MODE, algorithm == CORE_REFERENCE ? MODE_REFERENCE : algorithm == CORE_ENGINE ? MODE_ENGINE : algorithm == CORE_AURRAS ? MODE_AURRAS : MODE_LIVE);
    delay_ms(live_seconds * 1000u);
    reg_w(CW_OUTPUT_CTRL, 1);
    reg_w(CW_MODE, MODE_IDLE);
    delay_ms(after_seconds * 1000u);
    pthread_join(thread, NULL);
    thread_started = 0;
    wav_ctrl_write_bit(WAV_BIT_RECORD_ENABLE, 0);
    size_t requested_frames=frames;
    frames=arg.completed;
    uint32_t faults=reg_r(SW_LIVE_FAULTS),audio_status=reg_r(SW_AUDIO_STATUS);
    int transport_valid=!arg.rc && frames==requested_frames && !(audio_status&(1u<<7)) && !faults && (audio_status&1u);
    size_t first_on,last_on,on_count;
    int markers_valid=marker_contract(markers,frames,&first_on,&last_on,&on_count);
    if(!frames) { fprintf(stderr,"No completed DMA packets to preserve\n");goto done; }
    if(!transport_valid || (!identification && !markers_valid))
        fprintf(stderr,"Invalid capture: preserving completed raw samples and per-frame markers\n");
    char lp[600], rp[600], mp[600];
    if (snprintf(lp, sizeof lp, "%s_left.wav", out) >= (int)sizeof lp ||
        snprintf(rp, sizeof rp, "%s_right.wav", out) >= (int)sizeof rp ||
        snprintf(mp, sizeof mp, "%s_markers.txt", out) >= (int)sizeof mp) {
        fprintf(stderr, "live-record output path is too long\n"); goto done;
    }
    if (write_wav(lp, left, frames, 24) || write_wav(rp, right, frames, 24)) goto done;
    if(trace_data) {
        char tp[600];if(snprintf(tp,sizeof tp,"%s_trace.bin",out)>=(int)sizeof tp) goto done;
        FILE *tf=fopen(tp,"wb");if(!tf) goto done;
        int bad=fwrite(trace_data,32,frames,tf)!=frames;if(fclose(tf)||bad) goto done;
        int32_t *dac=calloc(frames,sizeof *dac);if(!dac) goto done;
        for(size_t i=0;i<frames;i++){uint32_t w;memcpy(&w,trace_data+32*i+8,4);dac[i]=sext24(w);}
        if(snprintf(tp,sizeof tp,"%s_dac.wav",out)>=(int)sizeof tp){free(dac);goto done;}
        int badwav=write_wav(tp,dac,frames,24);free(dac);if(badwav) goto done;
    }
    char rawmp[600];
    if(snprintf(rawmp,sizeof rawmp,"%s_markers.bin",out)>=(int)sizeof rawmp) goto done;
    FILE *rawmf=fopen(rawmp,"wb");if(!rawmf) goto done;
    int marker_write_bad=fwrite(markers,1,frames,rawmf)!=frames;
    if(fclose(rawmf) || marker_write_bad) goto done;
    FILE *mf = fopen(mp, "w");
    if (!mf) { perror(mp); goto done; }
    fprintf(mf,"capture_layout=%s\n",trace_output==4?"FXD2_THREE_SIGNAL_REPLAY_V1":trace_output==2?"FXD2_DAC_COMMAND_ERROR_V1":trace_output==3?"FXD2_DAC_COMMAND_REFERENCE_V1":trace_output?"FXE3_OUTPUT_SNAPSHOT_V1":"REC2_RAW_STEREO");
    unsigned guard_trip=(!identification && algorithm!=CORE_FXLMS) ? (unsigned)read_shat(algorithm==CORE_REFERENCE?840:800):0;
    fprintf(mf,"capture_valid=%d\ntransport_valid=%d\nmarkers_valid=%d\nrequested_frames=%zu\ncompleted_frames=%zu\non_count=%zu\nlive_faults=%u\naudio_status=%u\nguard_trip=%u\nimage_version=%08x\noutput_gain_q23=%d\nref_gain_q16=%u\nerr_gain_q16=%u\nlimiter_q23=%u\nramp_step=%u\n",
        transport_valid && (identification || markers_valid) && !guard_trip,transport_valid,markers_valid,requested_frames,frames,on_count,faults,audio_status,guard_trip,reg_r(SW_VERSION),gain_q23,ref_input_gain_q16,err_input_gain_q16,limiter,ramp_step);
    if (!identification) {
        fprintf(mf, "sample_rate=24000\nframes=%zu\n", frames);
        if(algorithm==CORE_REFERENCE) fprintf(mf,"algorithm=reference_only_fixed_fir\ncoefficient_manifest=%s\ncoefficient_fraction=%u\ncore_ramp_step_q16=%u\nreference_faults=%u\n",coef_manifest,reference_fraction,reference_ramp,guard_trip);
        if (algorithm == CORE_AURRAS) { fprintf(mf, "algorithm=aurras_fixed_fir\ncoefficient_manifest=%s\n",coef_manifest); guard_telemetry(mf); }
        if (algorithm == CORE_ENGINE) {
            fprintf(mf, "algorithm=anc_engine\nshat_source=%s\noutput_gain_q23=%d\nref_gain_q16=%u\nerr_gain_q16=%u\n",
                    shat_path,gain_q23,ref_input_gain_q16,err_input_gain_q16);
            engine_telemetry(mf); engine_telemetry(stdout);
        }
        if (algorithm == CORE_FXLMS) { fxlms_nlms_telemetry(mf); fxlms_nlms_telemetry(stdout); }
        fprintf(mf, "anc_first_frame=%zu\nanc_last_frame=%zu\n", first_on, last_on);
    }
    if (identification) {
        fprintf(mf,"identified_path=%s\n",id_reference?"reference":"error");
        uint32_t completed = reg_r(SW_ID_COMPLETED);
        int peak = sext24(reg_r(SW_DAC_PEAK));
        fprintf(mf, "sample_rate=24000\nframes=%zu\nid_completed=%u\ndac_peak_q23=%d\noutput_gain_q23=%d\nref_gain_q16=%u\nerr_gain_q16=%u\n", frames, completed, peak, gain_q23, ref_input_gain_q16, err_input_gain_q16);
        if (completed < live_seconds * 23000u || peak == 0) {
            fclose(mf); fprintf(stderr, "identification progress/probe check failed\n"); goto done;
        }
        char sp[600];
        if (snprintf(sp, sizeof sp, "%s_shat.hex", out) >= (int)sizeof sp) { fclose(mf); goto done; }
        FILE *sf = fopen(sp, "w");
        if (!sf) { fclose(mf); goto done; }
        for (unsigned k = 0; k < 750; k++) fprintf(sf, "%06x\n", read_shat(k) & 0xffffffu);
        int write_error = ferror(sf);
        if (fclose(sf) || write_error) { fclose(mf); goto done; }
        printf("ID_RECORD_PASS id_completed=%u dac_peak_q23=%d live_faults=0x%x record_overflow=0\n", completed, peak, faults);
    }
    if (fclose(mf)) goto done;
    printf("Captured %zu stereo frames; files %s %s %s\n", frames, lp, rp, mp);
    rc = !transport_valid || (!identification && !markers_valid) ? 4 : guard_trip ? 3 : 0;
    if (rc) fprintf(stderr,"Capture saved for diagnosis; ANC result invalid (exit %d)\n",rc);
done:
    reg_w(CW_OUTPUT_CTRL, 1);
    reg_w(CW_MODE, MODE_IDLE);
    reg_w(CW_AUDIO_ENABLE, 0);
    wav_ctrl_write_bit(WAV_BIT_RECORD_ENABLE, 0);
    if (thread_started) pthread_join(thread, NULL);
    reg_w(CW_ID_ENABLE, 0);
    reg_w(CW_MODE, MODE_LIVE);
    free(left); free(right); free(markers); free(trace_data);
    if (mem && mem != MAP_FAILED) munmap(mem, map_n);
    if (dma && dma != MAP_FAILED) { munmap((void *)dma, DMA_MAP); dma = NULL; }
    if (bfd >= 0) close(bfd);
    if (ufd >= 0) close(ufd);
    return rc;
}

static int cmd_wav_loopback(const char *in, const char *out, unsigned tail_ms, unsigned bits, unsigned dma_timeout_ms,
                             const char *du, const char *bu, const char *su) {
    if (bits != 16 && bits != 24) return 2;
    struct wav w; if (read_wav(in, &w)) return 1;
    int ufd, bfd; unsigned char *mem; size_t map_n; uint64_t phys;
    if (map_dma_buffer(du, bu, su, &ufd, &bfd, &mem, &map_n, &phys)) return 1;
    size_t half = map_n / 2;
    size_t record_frames = w.frames + (size_t)tail_ms * 24000u / 1000u;
    if (record_contract(record_frames)) { free(w.data); munmap(mem, map_n); munmap((void *)dma, DMA_MAP); close(bfd); close(ufd); return 1; }
    if (w.frames * FRAME_BYTES > half || record_frames * FRAME_BYTES > half) {
        fprintf(stderr, "input too long for a %zu-byte loopback buffer half\n", half); free(w.data); return 1;
    }
    int32_t *left_samples = calloc(record_frames, sizeof *left_samples);
    int32_t *right_samples = calloc(record_frames, sizeof *right_samples);
    if (!left_samples || !right_samples) { free(left_samples); free(right_samples); free(w.data); return 1; }

    if (wav_enter()) { fprintf(stderr, "audio clock did not lock\n"); free(left_samples); free(right_samples); free(w.data); return 1; }
    if (record_arm(record_frames)) { wav_exit(); free(left_samples); free(right_samples);
        free(w.data); munmap(mem, map_n); munmap((void *)dma, DMA_MAP); close(bfd); close(ufd); return 1; }
    wav_ctrl_write_bit(WAV_BIT_REPLAY_ENABLE, 1);
    wav_ctrl_write_bit(WAV_BIT_RECORD_ENABLE, 1);

    // One shared axi_dma core reset (see mm2s_transfer/s2mm_transfer's
    // do_reset comment) before either channel starts, since MM2S_CR/
    // S2MM_CR's Reset bit resets the whole IP -- can't let either
    // concurrent thread re-issue it once both are running.
    dw(MM2S_CR, RESET);
    uint64_t rst_end = now_ns() + 2000000000ull;
    while ((dr(MM2S_CR) & RESET) && now_ns() < rst_end) {}
    dw(MM2S_SR, 0x7000u); dw(S2MM_SR, 0x7000u);

    struct play_thread_arg pa = { .w = &w, .src = mem, .phys = phys, .timeout = dma_timeout_ms };
    struct record_thread_arg ra = { .dst = mem + half, .phys = phys + half, .frames = record_frames, .timeout = dma_timeout_ms, .left = left_samples, .right = right_samples };
    pthread_t pt, rt;
    pthread_create(&rt, NULL, record_thread_fn, &ra);
    delay_ms(20); /* let the record thread issue its first S2MM burst before playback starts feeding, so the loopback's leading edge isn't missed */
    pthread_create(&pt, NULL, play_thread_fn, &pa);
    pthread_join(pt, NULL); pthread_join(rt, NULL);

    wav_exit();
    int rc = pa.rc || ra.rc;
    if ((reg_r(SW_AUDIO_STATUS) >> 7) & 1u) {
        fprintf(stderr, "wav-loopback FIFO overflow; capture is incomplete\n"); rc = 1;
    }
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
    munmap(mem, map_n); munmap((void *)dma, DMA_MAP); close(bfd); close(ufd);
    return rc;
}

static void usage(const char *p) {
    fprintf(stderr,
        "Usage: %s clock-check\n"
        "       %s status\n"
        "       %s selftest\n"
        "       %s version-loop [n]\n"
        "       %s monitor -t seconds\n"
        "       %s identify -t seconds [-o shat.hex] [-g gain-q23]\n"
        "       %s live -t seconds [-g gain-q23] [-l limiter-q23] [-R ramp-step] [-s shat.hex]\n"
        "       %s reference-record -t 1..24 -s coefficients.hex --coef-manifest FILE -o output [-g 0|8388607]\n"
        "       %s live-record -t 1..24 -s shat.hex -o output [-g gain-q23]\n"
        "       %s engine-record -t 1..24 -s shat.hex -o output [-g gain-q23]\n"
        "       %s loopback -t seconds [-E] [-g gain-q23] [-l limiter-q23] [-R ramp-step]\n"
        "       %s load-shat -s shat.hex\n"
        "       %s phase4 -k shat.hex -p s_true.txt -x x.txt -d d.txt -y y_ref.txt -e e_ref.txt\n"
        "       %s play -i input.wav [-w dma-timeout-ms] [-V volume-percent]\n"
        "       %s record -o output.wav -n frames [-B 16|24]\n"
        "       %s wav-loopback -i input.wav -o output.wav [-B 16|24] [-T tail-ms]\n"
        "       identify-record -t 1..24 -o prefix [-g gain-q23]: records ADC + saves prefix_shat.hex\n"
        "       engine-live -t seconds -s shat.hex [-g gain-q23]\n"
        "       engine-record -t 1..24 -s shat.hex -o output [-g gain-q23]\n"
        "       engine commands default to -g 0 (silent); initial acoustic trial diverged.\n"
        "FXE2 engine requires --engine-id-gain G --engine-id-err-gain E\n"
        "from identify-record metadata; --engine-mu 0..32767 (default 24576).\n"
        "Options: -r reg-uio (default /dev/uio5, kr260_axil_regs), -u dma-uio\n"
        "(default /dev/uio6, axi_dma -- verify actual numbers on the board with\n"
        "ls /sys/class/uio/*/name), -b udmabuf-dev (default /dev/udmabuf0),\n"
        "-U udmabuf-sysfs (default /sys/class/u-dma-buf/udmabuf0).\n"
        "--ref-gain X and --err-gain X set independent live/ID input gains\n"
        "(0..16, unity=1; raw WAV/DDR recordings are unaffected).\n"
        "loopback: -E selects the error-mic channel instead of the reference-mic\n"
        "channel; bypasses the FxLMS core entirely (direct ADC->DAC), for verifying\n"
        "the live I2S path alone. Not to be confused with wav-loopback below.\n"
        "phase4: digital closed-loop regression against MATLAB reference vectors\n"
        "(see docs/kr260_axil_live_anc_port.md) -- PASS requires zero y/e mismatches.\n"
        "WAV playback/recording is fixed at 24 kHz mono/stereo 16/24-bit PCM.\n"
        "record/wav-loopback write two mono files: <output>_left.wav, <output>_right.wav.\n"
        "live-record also writes <output>_markers.txt; 3s baseline before/after live.\n"
        "wav-loopback plays -i while recording, for round-trip DAC->ADC testing --\n"
        "unrelated to the ANC's own \"loopback\" command above.\n"
        "play -V: software volume scale applied to samples before DMA, 100=unity\n"
        "(default), e.g. -V 50 for half volume (no RTL gain stage in the WAV path).\n"
        "-w overrides the axi_dma per-transfer timeout (default 2000ms, an internal\n"
        "safety net, rarely needs changing).\n",
        p, p, p, p, p, p, p, p, p, p, p, p, p, p, p, p);
    fprintf(stderr,"  ANC3 provides FxLMS, anc-engine and reference-only; mode5 is reserved.\n"
                   "  --id-reference: identify DAC-to-reference path; raw WAV order unchanged.\n"
                   "  reference-record: requires256 coefficients and --coef-manifest; -g0 silent or -g8388607 enabled; MODE7.\n  --trace-three: raw reference/error, DAC command and exact controller replay transactions (ANC3).\n  --trace-output: live capture of held y/DAC instead of microphones (ANC3).\n  --trace-dac-error / --trace-dac-reference: DAC command + raw selected mic (ANC3).\n"
                   "  Capture exit 3=guard, 4=invalid transport/markers; completed data preserved.\n"
                   "  --fxlms-nlms-mu N: FxLMS live/live-record normalized (NLMS) step, Q1.23 integer\n"
                   "    1..8388607 (e.g. 83886=0.01); default 25166 (~0.003) on NLMS-capable ANC3 images,\n"
                   "    0 = original fixed-mu update. Images without NLMS use the original update unless a\n"
                   "    nonzero value is given explicitly (then rejected). Live gain must be negative when SHAT was identified at\n"
                   "    positive gain (the core converges for path = -SHAT).\n");
}

int main(int argc, char **argv) {
    if (argc < 2) { usage(argv[0]); return 2; }
    const char *cmd = argv[1];
    if(!strcmp(cmd,"aurras-live") || !strcmp(cmd,"aurras-record")) {
        fprintf(stderr,"Aurras is not present in ANC3; no hardware access performed\n");
        return 2;
    }
    const char *reg_dev = "/dev/uio5", *dma_dev = "/dev/uio6";
    const char *udmabuf_dev = "/dev/udmabuf0", *udmabuf_sysfs = "/sys/class/u-dma-buf/udmabuf0";
    const char *shat_path = NULL, *out_path = NULL, *in_path = NULL;
    const char *splant_path = NULL, *x_path = NULL, *d_path = NULL, *y_ref_path = NULL, *e_ref_path = NULL;
    unsigned seconds = 5, ramp_step = 0, dma_timeout_ms = 2000, wav_bits = 16, tail_ms = 300;
    long frames = -1;
    double volume_pct = 100.0;
    int32_t gain_q23 = 0;
    uint32_t limiter = 0x007FFFFF;
    int have_gain = 0, n = 5000, err_select = 0;
    static const struct option long_opts[] = {
        {"ref-gain", required_argument, NULL, 1000},
        {"err-gain", required_argument, NULL, 1001},
        {"engine-id-gain", required_argument, NULL, 1002},
        {"engine-id-err-gain", required_argument, NULL, 1003},
        {"engine-mu", required_argument, NULL, 1004},
        {"coef-manifest", required_argument, NULL, 1005},
        {"trace-output", no_argument, NULL, 1006},
        {"trace-three", no_argument, NULL, 1010},
        {"trace-dac-error", no_argument, NULL, 1008},
        {"trace-dac-reference", no_argument, NULL, 1009},
        {"id-reference", no_argument, NULL, 1007},
        {"fxlms-nlms-mu", required_argument, NULL, 1011},
        {NULL, 0, NULL, 0}
    };
    int opt; optind = 2;
    while ((opt = getopt_long(argc, argv, "t:g:l:R:s:o:r:Ek:p:x:d:y:e:i:n:B:T:u:b:U:V:w:", long_opts, NULL)) != -1) {
        switch (opt) {
            case 1005: coef_manifest=optarg;break;
            case 1006: trace_output=1;break;
            case 1010: trace_output=4; break;
        case 1008: trace_output=2;break;
            case 1009: trace_output=3;break;
            case 1007: id_reference=1;break;
            case 1011: {
                char *end; long v = strtol(optarg, &end, 0);
                if (end == optarg || *end || v < 0 || v > 8388607) {
                    fprintf(stderr, "--fxlms-nlms-mu must be an integer Q1.23 step 0..8388607\n"); return 2;
                }
                fxlms_nlms_mu = (unsigned)v; fxlms_nlms_mu_explicit = 1; break;
            }
            case 1002: case 1003: case 1004: {
                char *end; double v=strtod(optarg,&end);
                if (*end || end==optarg || !isfinite(v) ||
                    (opt==1002 && (v==0 || fabs(v)>1)) ||
                    (opt==1003 && (v<=0 || v>16)) ||
                    (opt==1004 && (v<0 || v>32767 || v!=floor(v)))) {
                    fprintf(stderr,"invalid engine option value\n"); return 2;
                }
                if(opt==1002) engine_id_gain=v;
                if(opt==1003) engine_id_err_gain=v;
                if(opt==1004) engine_mu=(unsigned)v;
                break;
            }
            case 1000:
            case 1001: {
                char *end;
                double gain = strtod(optarg, &end);
                if (end == optarg || *end || !isfinite(gain) || gain < 0 || gain > 16) {
                    fprintf(stderr, "input gain must be a finite number from 0 to 16\n");
                    return 2;
                }
                uint32_t q16 = (uint32_t)llround(gain * 65536.0);
                if (opt == 1000) ref_input_gain_q16 = q16;
                else err_input_gain_q16 = q16;
                break;
            }
            case 't': seconds = (unsigned)strtoul(optarg, NULL, 0); break;
            case 'g': if(parse_gain(optarg,&gain_q23)) { fprintf(stderr,"gain must be an integer in -8388608..8388607\n");return 2; } have_gain=1;break;
            case 'l': limiter = (uint32_t)strtoul(optarg, NULL, 0); break;
            case 'R': ramp_step = (unsigned)strtoul(optarg, NULL, 0); break;
            case 's': shat_path = optarg; break;
            case 'o': out_path = optarg; break;
            case 'r': reg_dev = optarg; break;
            case 'E': err_select = 1; break;
            case 'k': shat_path = optarg; break;
            case 'p': splant_path = optarg; break;
            case 'x': x_path = optarg; break;
            case 'd': d_path = optarg; break;
            case 'y': y_ref_path = optarg; break;
            case 'e': e_ref_path = optarg; break;
            case 'i': in_path = optarg; break;
            case 'n': frames = strtol(optarg, NULL, 0); break;
            case 'B': wav_bits = (unsigned)strtoul(optarg, NULL, 0); break;
            case 'T': tail_ms = (unsigned)strtoul(optarg, NULL, 0); break;
            case 'u': dma_dev = optarg; break;
            case 'b': udmabuf_dev = optarg; break;
            case 'U': udmabuf_sysfs = optarg; break;
            case 'V': volume_pct = strtod(optarg, NULL); break;
            case 'w': dma_timeout_ms = (unsigned)strtoul(optarg, NULL, 0); break;
            default: usage(argv[0]); return 2;
        }
    }
    if(!have_gain) gain_q23=default_gain(cmd);
    manifest_limiter=limiter;manifest_ramp=ramp_step;
    if(limiter>8388607 || ramp_step>255) { fprintf(stderr,"limiter/ramp out of range\n");return 2; }
    printf("output_gain_requested_q23=%d output_gain_interpreted_q23=%d\n",gain_q23,sext24((uint32_t)gain_q23));
    if (argc > 2 && cmd[0] != 0 && !strcmp(cmd, "version-loop") && argv[2][0] != '-') n = atoi(argv[2]);

    if(trace_output && strcmp(cmd,"reference-record") && strcmp(cmd,"live-record") && strcmp(cmd,"aurras-record") && strcmp(cmd,"engine-record") && strcmp(cmd,"identify-record")) {
        fprintf(stderr,"--trace-output is a live recording option\n");return 2;
    }
    if(id_reference && strcmp(cmd,"identify-record")) { fprintf(stderr,"--id-reference requires identify-record\n");return 2; }
    if (map_regs(reg_dev)) return 1;
    if (!version_ok(reg_r(SW_VERSION))) {
        fprintf(stderr,"This tool requires ANC3 (0x414e4333); found 0x%08x. No register writes performed.\n",reg_r(SW_VERSION));
        munmap((void *)regs, REG_MAP);
        return 2;
    }

    int rc;
    if (!strcmp(cmd, "clock-check")) rc = cmd_clock_check(2000);
    else if (!strcmp(cmd, "status")) rc = cmd_status();
    else if (!strcmp(cmd, "selftest")) rc = cmd_selftest();
    else if (!strcmp(cmd, "version-loop")) rc = cmd_version_loop(n);
    else if (!strcmp(cmd, "monitor")) rc = cmd_monitor(seconds);
    else if (!strcmp(cmd, "identify")) rc = cmd_identify(seconds, out_path, gain_q23);
    else if (!strcmp(cmd, "load-shat")) {
        if (!shat_path) { usage(argv[0]); rc = 2; }
        else {
            int32_t *coefs; size_t n2;
            if (read_hex24_lines(shat_path, &coefs, &n2)) rc = 1;
            else { load_shat(coefs, n2); free(coefs); printf("loaded %zu coefficients\n", n2); rc = 0; }
        }
    } else if (!strcmp(cmd, "live") || !strcmp(cmd, "aurras-live") || !strcmp(cmd, "engine-live")) {
        rc = cmd_live(gain_q23, limiter, (uint8_t)ramp_step, seconds, shat_path, !strcmp(cmd, "engine-live") ? CORE_ENGINE : !strcmp(cmd, "aurras-live") ? CORE_AURRAS : CORE_FXLMS);
    } else if (!strcmp(cmd,"reference-record") || !strcmp(cmd, "live-record") || !strcmp(cmd, "identify-record") || !strcmp(cmd, "aurras-record") || !strcmp(cmd, "engine-record")) {
        rc = cmd_live_record(out_path, shat_path, seconds, gain_q23, limiter,
                             (uint8_t)ramp_step, dma_timeout_ms,
                             dma_dev, udmabuf_dev, udmabuf_sysfs, !strcmp(cmd, "identify-record"), !strcmp(cmd,"reference-record") ? CORE_REFERENCE : !strcmp(cmd, "engine-record") ? CORE_ENGINE : !strcmp(cmd, "aurras-record") ? CORE_AURRAS : CORE_FXLMS);
    } else if (!strcmp(cmd, "loopback")) rc = cmd_loopback(err_select, gain_q23, limiter, (uint8_t)ramp_step, seconds);
    else if (!strcmp(cmd, "phase4")) {
        if (!shat_path || !splant_path || !x_path || !d_path || !y_ref_path || !e_ref_path) { usage(argv[0]); rc = 2; }
        else rc = cmd_phase4(shat_path, splant_path, x_path, d_path, y_ref_path, e_ref_path);
    } else if (!strcmp(cmd, "play")) {
        rc = in_path ? cmd_play(in_path, wav_bits, dma_timeout_ms, volume_pct / 100.0, dma_dev, udmabuf_dev, udmabuf_sysfs) : 2;
    } else if (!strcmp(cmd, "record")) {
        rc = (out_path && frames > 0) ? cmd_record(out_path, (size_t)frames, wav_bits, dma_timeout_ms, dma_dev, udmabuf_dev, udmabuf_sysfs) : 2;
    } else if (!strcmp(cmd, "wav-loopback")) {
        rc = (in_path && out_path) ? cmd_wav_loopback(in_path, out_path, tail_ms, wav_bits, dma_timeout_ms, dma_dev, udmabuf_dev, udmabuf_sysfs) : 2;
    } else { usage(argv[0]); rc = 2; }

    munmap((void *)regs, REG_MAP);
    return rc;
}
