/**
 * anc_core.h — Fixed-point adaptive FxLMS Active Noise Cancellation engine
 *              with input-level normalization and an output safety watchdog.
 *
 * Target class: bare-metal high-speed MCU (Cortex-M4/M7, C2000, SHARC-lite).
 * All arithmetic is integer fixed-point. No division, no floating point,
 * no dynamic allocation, fixed loop bounds. The only data-dependent
 * branches are saturation clamps, the power-tracker attack/release
 * selects, and the watchdog state machine — worst-case execution time per
 * call is constant-bounded and suitable for a hard-real-time audio ISR.
 *
 * Number formats
 * --------------
 *   Audio samples (ref mic, err mic, anti-noise out) : int16_t, Q15  [-1, +1)
 *   Adaptive weights w[]                             : int32_t, Q14  (±2.0
 *                                                      nominal, clamped ±4.0)
 *   Secondary-path model S_hat                       : int16_t, Q15
 *   Step size (mu)                                   : Q15 scalar
 *   Power estimates (x, e, fxd)                      : int32_t, Q30 (sample^2)
 *
 * Tuning knobs (values set during the tuning campaign — spec §5)
 * --------------------------------------------------------------
 *   ANC_MU_Q15     adaptation step size, Q15 (32768 == 1.0)
 *   ANC_GRAD_SHIFT total right-shift applied to the 64-bit gradient product
 *   ANC_NORM_*     input-level normalization (division-free NLMS)
 *   ANC_WD_*       output watchdog (anti-screech mute + relearn)
 *   ANC_LEAK_SHIFT coefficient leakage, 0 disables
 */
#ifndef ANC_CORE_H
#define ANC_CORE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* ------------------------------------------------------------------ */
/* Compile-time configuration                                          */
/* ------------------------------------------------------------------ */

/** Adaptive FIR length. MUST be a power of two (ring-buffer masking). */
#define ANC_NUM_TAPS    32u

/** Secondary-path (S_hat) FIR model length. Must be <= ANC_NUM_TAPS.  */
#define ANC_SHAT_TAPS   16u

/**
 * Nominal deployment sample rate. The sample-count time constants below
 * (watchdog holds, mute duration, supervisor window) derive from it so
 * their wall-clock meaning survives a rate change. NOTE: the EMA shifts
 * (ANC_NORM_ATTACK/RELEASE, ANC_WD_POW_SHIFT) and the ANC_NORM_MIN boost
 * clamp do NOT auto-scale — revalidate those at a new deployment rate.
 */
#define ANC_FS_HZ       16000u

/** Adaptation step size mu, Q15. 32768 == 1.0.                        */
#define ANC_MU_Q15      24576

/**
 * Right-shift applied to the 64-bit product  err(Q15) * fx(Q15) * mu(Q15)
 * to land the weight increment in Q14.  The mathematically neutral value
 * is 31 (15 + 15 + 15 - 14); raising it halves the effective step per
 * increment, lowering it doubles it.  Tuned by the optimization loop.
 * The normalizer below adds a signed, input-level-dependent offset.
 */
#define ANC_GRAD_SHIFT  29

/** Weight fractional bits (Q14: weight 1.0 == 16384).                 */
#define ANC_WEIGHT_Q    14

/** Hard clamp on |w| in Q14 units (4.0) — runaway / overflow guard.   */
#define ANC_W_CLAMP     ((int32_t)4 << ANC_WEIGHT_Q)

/** Leakage: w -= w >> ANC_LEAK_SHIFT per sample. 0 disables leakage.  */
#define ANC_LEAK_SHIFT  0

/* ---- Input-level normalization (division-free NLMS) ----------------
 * LMS stability scales inversely with input power, so a fixed step that
 * is certified at one drone level diverges when the cabin gets louder
 * and crawls when it gets quieter. The engine tracks the filtered-x
 * (fxd) power with a fast-attack / slow-release exponential average and
 * adds  floor(log2(p)) - ANC_NORM_REF_LOG2  to the gradient shift —
 * i.e. the effective step is halved per doubling of input power, with
 * no division. ANC_NORM_REF_LOG2 anchors the certified tuning point.
 * The tracker is INITIALIZED at the reference level: a cold start runs
 * at the certified nominal step, and quiet-input boost is only granted
 * once the estimator has actually measured quiet input (a zero-init
 * would hand out maximum boost during the first millisecond, which
 * combined with a hot plant produces an avoidable onset overshoot).   */
#define ANC_NORM_REF_LOG2   21    /* log2(fxd power, Q30) at certification */
#define ANC_NORM_MIN        (-3)  /* max quiet boost (2^3): boosts are NOT
                                     rate-portable like cuts — revalidate
                                     this clamp at each deployment fs       */
#define ANC_NORM_MAX        8     /* max step cut for loud input  (2^-8)   */
#define ANC_NORM_ATTACK     4     /* fxd-power EMA shift, rising (~1 ms)   */
#define ANC_NORM_RELEASE    7     /* fxd-power EMA shift, falling (~8 ms):
                                     must stay well above the noise period
                                     or trough ripple flickers the shift   */

/* ---- Output watchdog (anti-screech), two tiers ----------------------
 * Cancellation is supposed to make the error mic QUIETER than the
 * reference; a persistently louder error mic means the loop is adding
 * noise. Two trip tiers separate "unmistakable screech" from "loud but
 * possibly a transient disturbance" so that a door slam or speech burst
 * hitting the error mic does not false-trip a 250 ms mute:
 *   FAST: e_pow > 8x x_pow (+9 dB) for ~4 ms   -> certain screech
 *   SLOW: e_pow > 4x x_pow (+6 dB) for ~50 ms  -> persistent divergence
 * Both tiers are additionally gated on  2 * y_pow > e_pow : screech is
 * by definition dominated by the engine's own output (e ~= S(z) y), so
 * the speaker must be carrying at least half the error power. A loud
 * EXTERNAL disturbance (door slam, speech burst at the error mic) fails
 * that gate — the speaker is still emitting ordinary anti-noise — and
 * cannot false-trip a 250 ms mute no matter how loud it is.
 * A trip mutes the output, clears the weights, and re-engages after
 * ANC_WD_MUTE_SAMPLES. Disarmed below ANC_WD_X_FLOOR so mic self-noise
 * in a silent cabin cannot trip it.                                    */
#define ANC_WD_POW_SHIFT    6     /* x/e power EMA shift (~4 ms @ 16 kHz)  */
#define ANC_WD_FAST_LOG2    3     /* fast tier: e_pow > 8 * x_pow          */
#define ANC_WD_FAST_HOLD    (ANC_FS_HZ / 250u)  /* ~4 ms                   */
#define ANC_WD_SLOW_LOG2    2     /* slow tier: e_pow > 4 * x_pow          */
#define ANC_WD_SLOW_HOLD    (ANC_FS_HZ / 20u)   /* 50 ms                   */
#define ANC_WD_MUTE_SAMPLES (ANC_FS_HZ / 4u)    /* mute + hold-off, 250 ms */
#define ANC_WD_X_FLOOR      (1 << 16) /* arming threshold on ref power     */

/* ---- Convergence supervisor -----------------------------------------
 * Catches what the watchdog cannot: a mild divergence or limit cycle
 * that plateaus below the watchdog thresholds (observed: a +1.5 dB limit
 * cycle from an over-generous boost clamp). If the error mic is louder
 * than the reference AT ALL (> 0 dB — ANC is provably not helping) for a
 * full second, the weights are reset for a clean relearn. No mute: this
 * is a soft correction, not a screech response. Normal convergence takes
 * ~50 ms, so a 1 s window cannot false-trip on a cold start.           */
#define ANC_SUP_HOLD        ANC_FS_HZ           /* 1 s of e_pow > x_pow    */

/* ------------------------------------------------------------------ */
/* Telemetry layout (anc_get_telemetry)                                */
/* ------------------------------------------------------------------ */
enum {
    ANC_TM_SAT_OUT = 0,   /* DAC output saturation events               */
    ANC_TM_SAT_AUX,       /* internal fx / fxd / eD saturation events   */
    ANC_TM_W_CLAMP,       /* weight clamp events                        */
    ANC_TM_WD_TRIPS,      /* watchdog trips since init                  */
    ANC_TM_WD_MUTED,      /* samples remaining in current mute (0=live) */
    ANC_TM_FXD_POW,       /* fxd power estimate, Q30                    */
    ANC_TM_X_POW,         /* reference power estimate, Q30              */
    ANC_TM_E_POW,         /* error power estimate, Q30                  */
    ANC_TM_NORM_SHIFT,    /* current normalization shift (signed)       */
    ANC_TM_SUP_TRIPS,     /* convergence-supervisor soft resets         */
    ANC_TM_Y_POW,         /* anti-noise output power estimate, Q30      */
    ANC_TM_COUNT
};

/* ------------------------------------------------------------------ */
/* Public API                                                          */
/* ------------------------------------------------------------------ */

/** Reset all state: weights, histories, trackers, telemetry.          */
void     anc_init(void);

/**
 * Process one sample frame. Call once per ADC tick.
 *
 * @param ref_in  Reference-microphone sample (upstream noise), Q15.
 * @param err_in  Error-microphone sample (residual at quiet zone), Q15.
 * @return        Anti-noise sample to drive the cancellation speaker, Q15
 *                (forced to 0 while the watchdog mute is active).
 *
 * Internally performs, in fixed order:
 *   1. push ref_in into the reference history ring
 *   2. filtered-x generation: fx = S_hat * x       (Q15 FIR), then
 *      fxD = D(z) fx with D(z) = 1 - z^-1 (decorrelating first difference)
 *   3. power tracking (fxd / ref / err) and normalization-shift update
 *   4. anti-noise synthesis:  y  = w   * x         (Q14xQ15 FIR, sat to Q15)
 *   5. watchdog evaluation (may mute output and reset weights)
 *   6. decorrelated FxLMS update, filtered-error structure:
 *        w[k] -= (mu * eD[n] * fxD[n-k]) >> (ANC_GRAD_SHIFT + norm),
 *      eD = D(z) err. D(z) acts on the UPDATE PATH ONLY: it equalizes
 *      per-tone convergence rates without changing the cancellation
 *      optimum. Skipped while the watchdog mute is active.
 */
int16_t  anc_process(int16_t ref_in, int16_t err_in);

/* ------------------- calibration / persistence --------------------- */

/**
 * Load a measured secondary-path model (Q15), e.g. from a startup
 * calibration that identified the real speaker->error-mic response.
 * Copies up to ANC_SHAT_TAPS taps, zero-fills the rest; returns the
 * number of taps stored. NOT cleared by anc_init() — calibrate once,
 * then init/reset the adaptive state as often as needed.
 */
int32_t  anc_set_shat(const int16_t *src, int32_t n_taps);

/**
 * Warm-start: restore previously saved weights (Q14, each clamped to
 * +/-ANC_W_CLAMP). Call AFTER anc_init(). Returns taps stored.
 */
int32_t  anc_set_weights(const int32_t *src, int32_t n_taps);

/* ---------------- telemetry / host-simulation hooks ---------------- */

/** Copy up to max_taps of the Q15 S_hat model into dst; returns count. */
int32_t  anc_get_shat(int16_t *dst, int32_t max_taps);

/** Copy up to max_taps of the live Q14 weights into dst; returns count.*/
int32_t  anc_get_weights(int32_t *dst, int32_t max_taps);

/** Copy up to max_items of the ANC_TM_* telemetry; returns count.      */
int32_t  anc_get_telemetry(int32_t *dst, int32_t max_items);

/** Legacy aggregate: output + internal saturation events since init.   */
uint32_t anc_get_sat_count(void);

/** Number of samples processed since anc_init().                       */
uint32_t anc_get_sample_count(void);

#ifdef __cplusplus
}
#endif

#endif /* ANC_CORE_H */
