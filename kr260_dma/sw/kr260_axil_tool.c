// SPDX-License-Identifier: MIT
// KR260 live FxLMS control tool, on the AXI4-Lite register interface
// (kr260_axil_regs.sv, docs/kr260_axil_live_anc_port.md) that replaces
// kr260_fxlms_tool.c's axi_bram_ctrl + BRAM interface. Same command set
// and register semantics as kr260_fxlms_tool.c (word-for-word behavior),
// just talking to one plain UIO region (real AXI4-Lite registers, no
// round-robin BRAM scanner) instead of two.
//
// One real behavioral difference, a genuine improvement: doorbell words
// (HEARTBEAT_COMMIT, COEF_COMMIT, COEF_ADDR, STATUS_CLEAR_COMMIT) fire on
// every write here, including a repeated identical value -- unlike the
// BRAM design, no "must write a fresh, distinct value" discipline is
// needed, though load_shat()'s doorbell counter is kept anyway since it's
// harmless and keeps the two tools' source close to identical.
#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <math.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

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

static volatile uint32_t *regs;

static inline uint32_t reg_r(unsigned o) { return regs[o / 4]; }
static inline void reg_w(unsigned o, uint32_t v) { regs[o / 4] = v; __sync_synchronize(); }

static uint64_t now_ns(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (uint64_t)t.tv_sec * 1000000000ull + t.tv_nsec; }
static void delay_ms(unsigned ms) { struct timespec t = {ms / 1000, (long)(ms % 1000) * 1000000L}; nanosleep(&t, NULL); }
static int32_t sext24(uint32_t v) { v &= 0xffffffu; return (v & 0x800000u) ? (int32_t)(v | 0xff000000u) : (int32_t)v; }

static uint32_t g_doorbell = 1;
static uint32_t next_doorbell(void) { return g_doorbell++; }

static int map_regs(const char *dev) {
    int fd = open(dev, O_RDWR | O_SYNC);
    if (fd < 0) { perror("UIO open"); return -1; }
    regs = mmap(NULL, REG_MAP, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (regs == MAP_FAILED) { perror("UIO mmap"); return -1; }
    return 0;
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
    reg_w(CW_DMA_RESET, 1);
    delay_ms(1);
    reg_w(CW_DMA_RESET, 0);
    delay_ms(1);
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
    printf("version=0x%08x (%s)\n", ver, ver == VERSION_EXPECT ? "ok" : "MISMATCH");
    printf("audio_clk_locked=%u adc_ovf=%u adc_udf=%u dac_ovf=%u dac_udf=%u\n",
           st & 1u, (st >> 1) & 1u, (st >> 2) & 1u, (st >> 3) & 1u, (st >> 4) & 1u);
    printf("id_completed=%u live_faults=0x%x\n", reg_r(SW_ID_COMPLETED), reg_r(SW_LIVE_FAULTS));
    printf("adc_peak_q23=%d dac_peak_q23=%d\n", sext24(reg_r(SW_ADC_PEAK)), sext24(reg_r(SW_DAC_PEAK)));
    printf("capture_drop_count=%u\n", reg_r(SW_CAPTURE_DROP_COUNT));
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

    reg_w(CW_MODE, 1); // select Phase 4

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

    reg_w(CW_MODE, 2); // restore Phase 5 live default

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
    printf("version: 0x%08x (%s)\n", reg_r(SW_VERSION), reg_r(SW_VERSION) == VERSION_EXPECT ? "OK" : "FAIL");
    if (reg_r(SW_VERSION) != VERSION_EXPECT) errors++;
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
        if (v != VERSION_EXPECT) {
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
// kr260_axil_top.sv's loopback mux). err_select picks the error-mic
// channel instead of the reference-mic channel; gain/limiter/ramp still
// apply, same as "live", since the mux sits ahead of audio_output_stage.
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
                     const char *shat_path) {
    safe_init();
    // Load shat AFTER safe_init(), not before: safe_init() pulses
    // CW_DMA_RESET, which resets the whole shared FxLMS core (a walking-
    // clear that zeroes shat along with everything else -- see
    // anc_fxlms_24k_bram.sv's CLR_ALL state). Loading shat before this
    // point (the previous, longstanding bug -- fixed the same way in
    // kr260_anc_tool.c, see kr260_dma/fpga/tb/tb_live_shat_persistence.sv
    // and docs/kr260_axil_live_anc_port.md section 12) meant the
    // coefficients were always wiped before live ever processed a
    // sample: with shat=0, xf_hist=dot(shat,x_hist) is always 0, so
    // every w_ctrl update term (mu*e*xf) is 0, so the adaptive filter
    // can never move off zero and y_out stays exactly 0 forever,
    // regardless of the actual input signal. Safe to load here:
    // safe_init()'s own delay_ms(1)+delay_ms(1) take ~2ms, while the
    // hardware's post-reset walking-clear (CTRL_LEN cycles at ~100MHz)
    // completes in ~10.5us -- ample margin for the core to have already
    // returned to idle by the time this runs.
    if (shat_path) {
        int32_t *coefs; size_t n2;
        if (read_hex24_lines(shat_path, &coefs, &n2)) { fprintf(stderr, "failed to read %s\n", shat_path); return 1; }
        load_shat(coefs, n2); free(coefs);
    }
    reg_w(CW_OUTPUT_GAIN, (uint32_t)gain_q23 & 0xFFFFFFu);
    reg_w(CW_LIMITER_THRESHOLD, limiter & 0xFFFFFFu);
    reg_w(CW_OUTPUT_CTRL, ((uint32_t)ramp_step << 8)); // mute=0
    reg_w(CW_AUDIO_ENABLE, 1);
    if (wait_clk_locked(2000)) { fprintf(stderr, "audio clock did not lock\n"); return 1; }
    printf("live ANC running for %us (Ctrl-C to stop early is not handled -- runs exactly this long)\n", seconds);
    for (unsigned i = 0; i < seconds; i++) { delay_ms(1000); print_status(); }
    reg_w(CW_OUTPUT_CTRL, 0x1); // re-mute before disabling
    delay_ms(50);
    reg_w(CW_AUDIO_ENABLE, 0);
    return 0;
}

static void usage(const char *p) {
    fprintf(stderr,
        "Usage: %s clock-check\n"
        "       %s status\n"
        "       %s selftest\n"
        "       %s version-loop [n]\n"
        "       %s monitor -t seconds\n"
        "       %s identify -t seconds [-o shat.hex]\n"
        "       %s live -t seconds [-g gain-q23] [-l limiter-q23] [-R ramp-step] [-s shat.hex]\n"
        "       %s loopback -t seconds [-E] [-g gain-q23] [-l limiter-q23] [-R ramp-step]\n"
        "       %s load-shat -s shat.hex\n"
        "       %s phase4 -k shat.hex -p s_true.txt -x x.txt -d d.txt -y y_ref.txt -e e_ref.txt\n"
        "Options: -r reg-uio (default /dev/uio5). loopback: -E selects the error-mic\n"
        "channel instead of the reference-mic channel; bypasses the FxLMS core\n"
        "entirely (direct ADC->DAC), for verifying the live I2S path alone.\n"
        "phase4: digital closed-loop regression against MATLAB reference vectors\n"
        "(see docs/kr260_axil_live_anc_port.md) -- PASS requires zero y/e mismatches.\n",
        p, p, p, p, p, p, p, p, p, p);
}

int main(int argc, char **argv) {
    if (argc < 2) { usage(argv[0]); return 2; }
    const char *cmd = argv[1];
    const char *dev = "/dev/uio5", *shat_path = NULL, *out_path = NULL;
    const char *splant_path = NULL, *x_path = NULL, *d_path = NULL, *y_ref_path = NULL, *e_ref_path = NULL;
    unsigned seconds = 5, ramp_step = 0;
    int32_t gain_q23 = 0;
    uint32_t limiter = 0x00FFFFFF;
    int have_gain = 0, n = 5000, err_select = 0;
    int opt; optind = 2;
    while ((opt = getopt(argc, argv, "t:g:l:R:s:o:r:Ek:p:x:d:y:e:")) != -1) {
        switch (opt) {
            case 't': seconds = (unsigned)strtoul(optarg, NULL, 0); break;
            case 'g': {
                char *end;errno=0;long long v=strtoll(optarg,&end,0);
                if(errno || end==optarg || *end || v < -8388608 || v > 8388607) {
                    fprintf(stderr,"gain must be an integer in -8388608..8388607\n");return 2;
                }
                gain_q23=(int32_t)v;have_gain=1;break;
            }
            case 'l': limiter = (uint32_t)strtoul(optarg, NULL, 0); break;
            case 'R': ramp_step = (unsigned)strtoul(optarg, NULL, 0); break;
            case 's': shat_path = optarg; break;
            case 'o': out_path = optarg; break;
            case 'r': dev = optarg; break;
            case 'E': err_select = 1; break;
            case 'k': shat_path = optarg; break;
            case 'p': splant_path = optarg; break;
            case 'x': x_path = optarg; break;
            case 'd': d_path = optarg; break;
            case 'y': y_ref_path = optarg; break;
            case 'e': e_ref_path = optarg; break;
            default: usage(argv[0]); return 2;
        }
    }
    if (!have_gain) gain_q23 = !strcmp(cmd, "identify") ? 4194304 : 8388607;
    if (argc > 2 && cmd[0] != 0 && !strcmp(cmd, "version-loop") && argv[2][0] != '-') n = atoi(argv[2]);

    if (map_regs(dev)) return 1;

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
    } else if (!strcmp(cmd, "live")) {
        rc = cmd_live(gain_q23, limiter, (uint8_t)ramp_step, seconds, shat_path);
    } else if (!strcmp(cmd, "loopback")) rc = cmd_loopback(err_select, gain_q23, limiter, (uint8_t)ramp_step, seconds);
    else if (!strcmp(cmd, "phase4")) {
        if (!shat_path || !splant_path || !x_path || !d_path || !y_ref_path || !e_ref_path) { usage(argv[0]); rc = 2; }
        else rc = cmd_phase4(shat_path, splant_path, x_path, d_path, y_ref_path, e_ref_path);
    } else { usage(argv[0]); rc = 2; }

    munmap((void *)regs, REG_MAP);
    return rc;
}
