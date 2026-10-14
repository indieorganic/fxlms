/**
 * anc_core.c — Fixed-point adaptive FxLMS Active Noise Cancellation engine
 *              with input-level normalization and an output safety watchdog.
 *
 * Signal/sign convention (must match the physical plant):
 *
 *   d[n] = P(z) x[n]            primary noise reaching the error mic
 *   y[n] = W(z) x[n]            anti-noise emitted by this engine
 *   e[n] = d[n] + S(z) y[n]     residual measured by the error mic
 *
 * Since the speaker output ADDS at the error mic, gradient descent on
 * E{e^2} gives the update  w[k] -= mu * eD[n] * fxD[n-k],  where
 * fxD = D(z) S_hat(z) x and eD = D(z) e are the decorrelated filtered-x
 * and filtered-error signals, D(z) = 1 - z^-1 (update path only).
 *
 * Input-level normalization: the effective step is reduced one binary
 * order per doubling of filtered-x power above the certified reference
 * level (and boosted symmetrically below it, within clamps). This keeps
 * the loop inside its stability bound across cabin loudness changes
 * without any division — see anc_core.h for the knobs.
 *
 * Watchdog: if the error mic is persistently louder than the reference
 * (the loop is ADDING noise), the output is muted, the weights are
 * cleared, and adaptation re-engages after a hold-off. A diverging loop
 * produces a few milliseconds of artifact instead of sustained screech.
 *
 * Determinism: no division, no float, no heap, no libc calls. Loop trip
 * counts are compile-time constants; data-dependent branches are clamps,
 * the attack/release selects, and the watchdog state machine, all with
 * constant-bounded cost.
 */

#include "anc_core.h"

#define RING_MASK   (ANC_NUM_TAPS - 1u)

/* --------------------------- engine state -------------------------- */

static int16_t  x_hist[ANC_NUM_TAPS];   /* reference mic history, Q15  */
static int16_t  fxd_hist[ANC_NUM_TAPS]; /* decorrelated filtered-x,Q15 */
static int32_t  w_q14[ANC_NUM_TAPS];    /* adaptive weights,      Q14  */
static int16_t  fx_prev;                /* fx[n-1] for differencing    */
static int16_t  err_prev;               /* e[n-1]  for differencing    */
static uint32_t buf_idx;                /* ring write index            */
static uint32_t sample_count;           /* samples since init          */

/* power trackers (Q30 = sample^2 units) */
static int32_t  fxd_pow;                /* filtered-x power (normalizer) */
static int32_t  x_pow;                  /* reference power  (watchdog)   */
static int32_t  e_pow;                  /* error power      (watchdog)   */
static int32_t  y_pow;                  /* output power     (watchdog)   */
static int32_t  norm_shift;             /* current normalization shift   */

/* watchdog + supervisor state */
static uint32_t wd_fast_over;           /* consecutive fast-tier samples */
static uint32_t wd_slow_over;           /* consecutive slow-tier samples */
static uint32_t sup_over;               /* consecutive e_pow > x_pow     */
static uint32_t wd_mute;                /* remaining mute samples        */

/* telemetry counters */
static uint32_t sat_out;                /* DAC output saturations        */
static uint32_t sat_aux;                /* fx / fxd / eD saturations     */
static uint32_t w_clamps;               /* weight clamp events           */
static uint32_t wd_trips;               /* watchdog trips                */
static uint32_t sup_trips;              /* supervisor soft resets        */

/*
 * Secondary-path model S_hat(z), Q15.
 * Default models the DAC -> power amp -> speaker -> air gap -> error mic
 * chain: 8 samples of bulk transport delay (0.5 ms @ 16 kHz ~= 17 cm),
 * then the speaker's impulse response (dominant tap 0.85, light ringing).
 * Overwritable at runtime by a measured calibration via anc_set_shat();
 * deliberately NOT reset by anc_init() so calibration survives resets.
 */
static int16_t s_hat_q15[ANC_SHAT_TAPS] = {
        0,      0,      0,      0,
        0,      0,      0,      0,
    27853,   3932,  -1638,      0,   /* 0.85, 0.12, -0.05 */
        0,      0,      0,      0
};

/* ------------------------------ helpers ---------------------------- */

static inline int16_t sat16c(int32_t v, uint32_t *cnt)
{
    if (v >  32767) { (*cnt)++; return  (int16_t)32767;  }
    if (v < -32768) { (*cnt)++; return (int16_t)-32768;  }
    return (int16_t)v;
}

static inline int32_t clamp_w(int32_t v)
{
    if (v >  ANC_W_CLAMP) { w_clamps++; return  ANC_W_CLAMP; }
    if (v < -ANC_W_CLAMP) { w_clamps++; return -ANC_W_CLAMP; }
    return v;
}

/** floor(log2(v)) for v >= 1, constant-time 5-step binary search.      */
static inline int32_t ilog2_u32(uint32_t v)
{
    int32_t r = 0;
    if (v >= (1u << 16)) { v >>= 16; r += 16; }
    if (v >= (1u <<  8)) { v >>=  8; r +=  8; }
    if (v >= (1u <<  4)) { v >>=  4; r +=  4; }
    if (v >= (1u <<  2)) { v >>=  2; r +=  2; }
    if (v >= (1u <<  1)) {           r +=  1; }
    return r;
}

/* ------------------------------- API ------------------------------- */

void anc_init(void)
{
    uint32_t k;
    for (k = 0u; k < ANC_NUM_TAPS; k++) {
        x_hist[k]   = 0;
        fxd_hist[k] = 0;
        w_q14[k]    = 0;
    }
    fx_prev      = 0;
    err_prev     = 0;
    buf_idx      = 0u;
    sample_count = 0u;
    /* start the normalizer at its anchor: cold start = certified nominal
     * step; boost for quiet input is granted only after the estimator
     * has measured it (see ANC_NORM_REF_LOG2 doc in anc_core.h).       */
    fxd_pow      = (int32_t)1 << ANC_NORM_REF_LOG2;
    x_pow        = 0;
    e_pow        = 0;
    y_pow        = 0;
    norm_shift   = 0;
    wd_fast_over = 0u;
    wd_slow_over = 0u;
    sup_over     = 0u;
    wd_mute      = 0u;
    sat_out      = 0u;
    sat_aux      = 0u;
    w_clamps     = 0u;
    wd_trips     = 0u;
    sup_trips    = 0u;
    /* s_hat_q15 is intentionally NOT reset: calibration persists.     */
}

int16_t anc_process(int16_t ref_in, int16_t err_in)
{
    uint32_t k;
    int32_t  acc32;
    int64_t  acc64;
    int16_t  y_out;
    int16_t  fxd;
    int32_t  sq;

    /* 1. push the new reference sample into the history ring          */
    buf_idx = (buf_idx + 1u) & RING_MASK;
    x_hist[buf_idx] = ref_in;

    /* 2. filtered-x generation: fx[n] = S_hat(z) x[n]   (Q15 * Q15)
     *    followed by the decorrelating first difference D(z) = 1 - z^-1
     *    (filtered-error LMS structure, update path only — see header). */
    acc32 = 0;
    for (k = 0u; k < ANC_SHAT_TAPS; k++) {
        acc32 += (int32_t)s_hat_q15[k] * (int32_t)x_hist[(buf_idx - k) & RING_MASK];
    }
    {
        int16_t fx_new = sat16c((acc32 + (1 << 14)) >> 15, &sat_aux);
        fxd = sat16c((int32_t)fx_new - (int32_t)fx_prev, &sat_aux);
        fx_prev = fx_new;
        fxd_hist[buf_idx] = fxd;
    }

    /* 3. power trackers + normalization shift.
     *    fxd: fast attack / slow release (peak-hold-ish) so a sudden
     *    loud onset throttles the step within ~1 ms, while decay is
     *    slow enough not to pump the step on every waveform trough.   */
    sq = (int32_t)fxd * (int32_t)fxd;
    if (sq > fxd_pow) fxd_pow += (sq - fxd_pow) >> ANC_NORM_ATTACK;
    else              fxd_pow -= (fxd_pow - sq) >> ANC_NORM_RELEASE;

    sq = (int32_t)ref_in * (int32_t)ref_in;
    x_pow += (sq - x_pow) >> ANC_WD_POW_SHIFT;

    sq = (int32_t)err_in * (int32_t)err_in;
    e_pow += (sq - e_pow) >> ANC_WD_POW_SHIFT;

    norm_shift = ilog2_u32((uint32_t)(fxd_pow > 0 ? fxd_pow : 1))
               - ANC_NORM_REF_LOG2;
    if (norm_shift < ANC_NORM_MIN) norm_shift = ANC_NORM_MIN;
    if (norm_shift > ANC_NORM_MAX) norm_shift = ANC_NORM_MAX;

    /* 4. anti-noise synthesis: y[n] = sum w[k] * x[n-k] (Q14 * Q15)   */
    acc64 = 0;
    for (k = 0u; k < ANC_NUM_TAPS; k++) {
        acc64 += (int64_t)w_q14[k] * (int64_t)x_hist[(buf_idx - k) & RING_MASK];
    }
    y_out = sat16c((int32_t)((acc64 + ((int64_t)1 << (ANC_WEIGHT_Q - 1)))
                             >> ANC_WEIGHT_Q), &sat_out);

    sq = (int32_t)y_out * (int32_t)y_out;
    y_pow += (sq - y_pow) >> ANC_WD_POW_SHIFT;

    /* 5. watchdog (two tiers) + convergence supervisor                */
    if (wd_mute > 0u) {
        wd_mute--;
        y_out = 0;                       /* muted: no output, no update */
    } else {
        int armed = (x_pow > ANC_WD_X_FLOOR);
        /* screech gate: the engine's own output must carry at least
         * half the error power (e ~= S*y when diverging). An external
         * burst at the error mic fails this and cannot trip a mute.   */
        int own   = ((int64_t)y_pow * 2) > (int64_t)e_pow;
        if (armed && own && (e_pow >> ANC_WD_FAST_LOG2) > x_pow) wd_fast_over++;
        else                                                     wd_fast_over = 0u;
        if (armed && own && (e_pow >> ANC_WD_SLOW_LOG2) > x_pow) wd_slow_over++;
        else                                                     wd_slow_over = 0u;
        if (armed && e_pow > x_pow)                       sup_over++;
        else                                              sup_over = 0u;

        if (wd_fast_over >= ANC_WD_FAST_HOLD ||
            wd_slow_over >= ANC_WD_SLOW_HOLD) {
            for (k = 0u; k < ANC_NUM_TAPS; k++) {
                w_q14[k] = 0;
            }
            wd_trips++;
            wd_fast_over = 0u;
            wd_slow_over = 0u;
            sup_over     = 0u;
            wd_mute = ANC_WD_MUTE_SAMPLES;
            y_out   = 0;
        } else if (sup_over >= ANC_SUP_HOLD) {
            /* ANC has provably not helped for a full second: soft
             * relearn — clear weights, keep running, no mute.         */
            for (k = 0u; k < ANC_NUM_TAPS; k++) {
                w_q14[k] = 0;
            }
            sup_trips++;
            sup_over = 0u;
        } else {
            /* 6. FxLMS update: w[k] -= mu * eD[n] * fxD[n-k], with the
             *    normalized shift. eD(Q15)*fxD(Q15)*mu(Q15) = Q45;
             *    >> (ANC_GRAD_SHIFT + norm) -> Q14, round-to-nearest. */
            int16_t ed = sat16c((int32_t)err_in - (int32_t)err_prev, &sat_aux);
            int32_t sh = ANC_GRAD_SHIFT + norm_shift;
            int64_t rnd = (int64_t)1 << (sh - 1);
            for (k = 0u; k < ANC_NUM_TAPS; k++) {
                int64_t grad = (int64_t)ed
                             * (int64_t)fxd_hist[(buf_idx - k) & RING_MASK]
                             * (int64_t)ANC_MU_Q15;
                int32_t dw   = (int32_t)((grad + rnd) >> sh);
#if ANC_LEAK_SHIFT > 0
                w_q14[k] = clamp_w(w_q14[k] - (w_q14[k] >> ANC_LEAK_SHIFT) - dw);
#else
                w_q14[k] = clamp_w(w_q14[k] - dw);
#endif
            }
        }
    }

    err_prev = err_in;     /* keep D(z) state fresh even while muted   */
    sample_count++;
    return y_out;
}

/* --------------------- telemetry / host hooks ---------------------- */

int32_t anc_set_shat(const int16_t *src, int32_t n_taps)
{
    int32_t k;
    int32_t n = (n_taps < (int32_t)ANC_SHAT_TAPS) ? n_taps
                                                  : (int32_t)ANC_SHAT_TAPS;
    if (n < 0) n = 0;
    for (k = 0; k < n; k++)                      s_hat_q15[k] = src[k];
    for (k = n; k < (int32_t)ANC_SHAT_TAPS; k++) s_hat_q15[k] = 0;
    return n;
}

int32_t anc_set_weights(const int32_t *src, int32_t n_taps)
{
    int32_t k;
    int32_t n = (n_taps < (int32_t)ANC_NUM_TAPS) ? n_taps
                                                 : (int32_t)ANC_NUM_TAPS;
    if (n < 0) n = 0;
    for (k = 0; k < n; k++)                     w_q14[k] = clamp_w(src[k]);
    for (k = n; k < (int32_t)ANC_NUM_TAPS; k++) w_q14[k] = 0;
    return n;
}

int32_t anc_get_shat(int16_t *dst, int32_t max_taps)
{
    int32_t k;
    int32_t n = (max_taps < (int32_t)ANC_SHAT_TAPS) ? max_taps
                                                    : (int32_t)ANC_SHAT_TAPS;
    for (k = 0; k < n; k++) dst[k] = s_hat_q15[k];
    return n;
}

int32_t anc_get_weights(int32_t *dst, int32_t max_taps)
{
    int32_t k;
    int32_t n = (max_taps < (int32_t)ANC_NUM_TAPS) ? max_taps
                                                   : (int32_t)ANC_NUM_TAPS;
    for (k = 0; k < n; k++) dst[k] = w_q14[k];
    return n;
}

int32_t anc_get_telemetry(int32_t *dst, int32_t max_items)
{
    int32_t tm[ANC_TM_COUNT];
    int32_t k;
    int32_t n = (max_items < (int32_t)ANC_TM_COUNT) ? max_items
                                                    : (int32_t)ANC_TM_COUNT;
    tm[ANC_TM_SAT_OUT]    = (int32_t)sat_out;
    tm[ANC_TM_SAT_AUX]    = (int32_t)sat_aux;
    tm[ANC_TM_W_CLAMP]    = (int32_t)w_clamps;
    tm[ANC_TM_WD_TRIPS]   = (int32_t)wd_trips;
    tm[ANC_TM_WD_MUTED]   = (int32_t)wd_mute;
    tm[ANC_TM_FXD_POW]    = fxd_pow;
    tm[ANC_TM_X_POW]      = x_pow;
    tm[ANC_TM_E_POW]      = e_pow;
    tm[ANC_TM_NORM_SHIFT] = norm_shift;
    tm[ANC_TM_SUP_TRIPS]  = (int32_t)sup_trips;
    tm[ANC_TM_Y_POW]      = y_pow;
    for (k = 0; k < n; k++) dst[k] = tm[k];
    return n;
}

uint32_t anc_get_sat_count(void)    { return sat_out + sat_aux; }
uint32_t anc_get_sample_count(void) { return sample_count;      }
