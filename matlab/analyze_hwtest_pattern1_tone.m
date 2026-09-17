function summary = analyze_hwtest_pattern1_tone(capture_prefix, shat_hex_path, freq_hz, delay, ctrl_len, window_len, do_plots)
% Pattern-1 (single-tone) hardware<->simulation alignment check, the
% analysis half of kr260_dma/fpga/LAB_GUIDE.md section 7. capture_prefix
% matches kr260_anc_tool record's own output naming convention directly
% (<prefix>_left.wav = reference mic = x[n], <prefix>_right.wav = error
% mic = d[n], per the fixed RTL channel mapping in LAB_GUIDE.md section 2)
% so a board capture can be passed through unrenamed.
if nargin < 7, do_plots = true; end
if nargin < 6, window_len = 12000; end
if nargin < 5, ctrl_len = 1050; end
if nargin < 4, delay = 3; end

x = load_wav_q23([capture_prefix '_left.wav']);
d = load_wav_q23([capture_prefix '_right.wav']);
shat = load_shat_hex(shat_hex_path);
fs = 24000;

% -- (a) FFT sanity check: does the captured reference-mic signal actually
% show the known tone at the known frequency, at a plausible amplitude? --
ns = numel(x);
mag = abs(fft(double(x)));
half = floor(ns/2) + 1;
bin_hz = fs/ns;
[peak_mag, peak_bin] = max(mag(2:half)); % skip the DC bin
peak_bin = peak_bin + 1;
peak_freq_hz = (peak_bin-1)*bin_hz;
peak_amp_q23 = 2*peak_mag/ns; % single-tone amplitude estimate from the FFT peak
freq_ok = abs(peak_freq_hz - freq_hz) <= bin_hz;
fprintf('HWTEST_FFT_CHECK peak_freq_hz=%.2f expected_freq_hz=%.2f bin_hz=%.2f match=%d peak_amp_q23=%.0f\n', ...
    peak_freq_hz, freq_hz, bin_hz, freq_ok, peak_amp_q23);

% -- (b) run the FxLMS simulation against the real captured x[n]/d[n],
% passing the real identified shat for BOTH the shat and s arguments: no
% independently-known "true" secondary path exists for real hardware, and
% s stays load-bearing in phase5_live_reference.m (its z=dotq(s,vh) line
% closes the negative-feedback term the weight update depends on) even
% though disturbance overrides d(n). --
result = phase5_live_reference(x, shat, shat, delay, d, ctrl_len);
fprintf('HWTEST_SIM_RESULT nr_db=%.3f\n', result.nr_db);

% -- (c) phase/amplitude alignment: fit both the simulated antinoise y[n]
% and the real captured disturbance d[n] to a sinusoid at freq_hz over the
% trailing window_len samples (post-convergence), and compare. This is
% the actual pattern-1 deliverable: for a pure tone, y[n] should converge
% to the same frequency with ~180 degree phase offset from d[n], and
% amp_ratio is the gain that would cancel it on real hardware. --
window = max(1, ns-window_len+1):ns;
[amp_y, phase_y] = fit_sinusoid(result.y(window), freq_hz, fs);
[amp_d, phase_d] = fit_sinusoid(d(window), freq_hz, fs);
raw_diff = mod(phase_y - phase_d, 360);
phase_diff_deg = min(raw_diff, 360-raw_diff); % 0=in-phase, 180=perfect anti-phase
amp_ratio = amp_y/amp_d;

% Secondary sanity cross-check only (coarser than the least-squares fit
% above, which isn't limited by integer-sample lag quantization) -- not
% required to succeed for the primary result to be valid.
xcorr_min = NaN; xcorr_lag = NaN;
try
    [xc, lags] = xcorr(double(result.y(window)), double(d(window)), 'coeff');
    [xcorr_min, xc_idx] = min(xc);
    xcorr_lag = lags(xc_idx);
catch err
    warning('xcorr cross-check unavailable (%s) -- skipping; primary phase/amplitude fit above is unaffected', err.message);
end

fprintf(['HWTEST_TONE_ANALYSIS freq_hz=%g amp_ratio=%.4f phase_diff_deg=%.2f ' ...
    'nr_db=%.3f xcorr_min=%.4f xcorr_lag=%d\n'], ...
    freq_hz, amp_ratio, phase_diff_deg, result.nr_db, xcorr_min, xcorr_lag);

if do_plots
    figure;
    subplot(2,1,1); plot(double(result.y)); title('simulated antinoise y[n]'); ylabel('Q1.23');
    subplot(2,1,2); plot(double(result.e)); title('simulated residual e[n]'); ylabel('Q1.23'); xlabel('sample');
end

summary = struct('freq_hz', freq_hz, 'peak_freq_hz', peak_freq_hz, 'freq_ok', freq_ok, ...
    'peak_amp_q23', peak_amp_q23, 'nr_db', result.nr_db, 'amp_y', amp_y, 'amp_d', amp_d, ...
    'amp_ratio', amp_ratio, 'phase_diff_deg', phase_diff_deg, 'xcorr_min', xcorr_min, ...
    'xcorr_lag', xcorr_lag, 'result', result, 'x', x, 'd', d, 'shat', shat);
end

function [amp, phase_deg] = fit_sinusoid(sig, freq_hz, fs)
% Least-squares fit of sig(t) ~= amp*cos(2*pi*freq_hz*t + phase_deg), t
% zeroed at the start of the given window -- exact phase/amplitude
% recovery, not limited by integer-sample lag quantization the way a pure
% cross-correlation lag search would be.
n = numel(sig);
t = (0:n-1)'/fs;
A = [cos(2*pi*freq_hz*t), sin(2*pi*freq_hz*t)];
coefs = A \ double(sig(:));
a = coefs(1); b = coefs(2);
amp = hypot(a, b);
phase_deg = atan2(-b, a) * 180/pi;
end
