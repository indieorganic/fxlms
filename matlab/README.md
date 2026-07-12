I checked your MATLAB model, and the biggest reason is not simply “48 kHz is harder.” In this script, the path models become much stronger in discrete time as Fs increases, so the 48 kHz case is no longer an apples-to-apples version of the 8 kHz case.

The key issue is here:

tS = (0:PATH_LEN-1)' / Fs

s_true_real = ... exp(-tS/tau) .* sin(2*pi*f*tS) ...

p_true_real = ...

then both are peak-normalized to fixed amplitudes 0.75 and 0.80

That preserves the continuous-time shape, but it does not preserve the correct discrete-time impulse-response scaling when Fs changes.

For a continuous-time impulse response sampled at a higher rate, the discrete FIR coefficients should shrink roughly with Ts = 1/Fs. Your code samples the same analog-shaped curve more densely, but keeps roughly the same coefficient amplitude. So at 48 kHz you get about 6× more taps with similar magnitude.

That makes the discrete-time plant much “larger” at 48 kHz. I evaluated the formulas in your file:

s_true L1 norm grows from about 21.9 at 8 kHz to about 129.0 at 48 kHz

p_true L1 norm grows from about 20.3 at 8 kHz to about 119.3 at 48 kHz

So the secondary path and primary path are both much stronger at 48 kHz in the discrete model. That directly hurts FxLMS, because:

xf_i(n) = dot_q23(shat_final, x_hist(1:PATH_LEN)) gets much larger

ysec_i(n) = dot_q23(s_true, y_hist) gets much larger

the adaptive update dw = mu_anc * e * xf becomes badly scaled

saturation/truncation in Q1.23 becomes much more likely

Your mu_anc scaling,

mu_anc_real = 1e-4 * (BASE_FS / Fs)

helps, but it only reduces mu by 6×. Meanwhile the effective path gain and filtered-x power rise a lot because the FIR norms rise with Fs. So the compensation is not enough.

There are two more contributors in this model.

First, your FxLMS controller update is not normalized. The ID stage is NLMS-like, but the ANC stage uses plain FxLMS:

dw = mul_q23(mu_anc_q23, mul_q23(e_i(n), xf_hist(k)))

There is no division by filtered-reference power. At 48 kHz, with a much stronger shat and longer filters, this makes convergence much more sensitive.

Second, your arithmetic is quite aggressive for long filters:

mul_q23 truncates after each multiply

dot_q23 accumulates many terms and then saturates back to 24-bit

At 48 kHz, PATH_LEN=1500 and CTRL_LEN=2100, versus 250 and 350 at 8 kHz. So quantization and saturation effects get worse simply because the sums are much larger and longer.

So in this specific model, the root cause is:

the sampled path coefficients are not scaled by 1/Fs, so the 48 kHz plant is effectively much “hotter” than the 8 kHz plant, and plain FxLMS with fixed-point arithmetic degrades badly.

What to change

The most important fix is to scale the sampled path coefficients by BASE_FS / Fs before quantization. For example:

s_true_real = s_true_real / max(abs(s_true_real)) * 0.75 * (BASE_FS / Fs);

p_true_real = p_true_real / max(abs(p_true_real)) * 0.80 * (BASE_FS / Fs);


Then I would also change ANC from plain FxLMS to normalized FxLMS, for example:

xf_pwr = pwr_eps;
for k = 1:CTRL_LEN
    xf_pwr = xf_pwr + int64(mul_q23(xf_hist(k), xf_hist(k)));
end
mu_eff = idivide(bitshift(int64(mu_anc_q23), Q), xf_pwr, 'floor');
dw = mul_q23(mu_eff, mul_q23(e_i(n), xf_hist(k)));

That usually makes the Fs sweep much more consistent.

I would also check whether dot_q23 is saturating often at 48 kHz. If it is, use a wider accumulator internally and only saturate once at the output.

So the short diagnosis for your file is:

PATH_LEN and CTRL_LEN are scaled correctly

simulation time is scaled correctly

frequencies and time constants are preserved correctly

but the discrete-time path amplitude is not scaled with sampling period, so the 48 kHz model is effectively much stronger and more ill-conditioned

That is why 8 kHz looks best and 48 kHz looks poor.

With fixed scripts:


stats = gen_fxlms_online_path_id_bittrue_fs_fixed(48000, 'out_48k', true);

results = sweep_fxlms_online_path_id_bittrue_fs_fixed('sweep_out_fixed');




