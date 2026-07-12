function gen_fxlms_online_path_id_bittrue_fs(Fs, outdir)
% gen_fxlms_online_path_id_bittrue_fs
% Fully bit-true Q1.23 integer MATLAB model for online secondary-path
% identification using NLMS, followed by ANC/FxLMS vector generation.
%
% This version is updated for arbitrary sample rate support and defaults to
% 48 kHz. The modeled acoustic-path time constants, resonant frequencies,
% and simulation durations are preserved in real time when moving from
% 8 kHz to 48 kHz.
%
% Usage:
%   gen_fxlms_online_path_id_bittrue_fs
%   gen_fxlms_online_path_id_bittrue_fs(48000)
%   gen_fxlms_online_path_id_bittrue_fs(48000, 'matlab_out_bittrue_48k')
%
% Key changes vs the 8 kHz version:
%   - Fs defaults to 48 kHz
%   - PATH_LEN and CTRL_LEN scale with Fs to preserve real-time duration
%   - NS_ID and NS_ANC preserve 1.5 s duration each
%   - plant models are defined in seconds / Hz instead of sample index
%   - ANC step size scales as 8000/Fs for similar stability margin
%
% Generated files:
%   probe_q23_int.txt
%   z_mic_q23_int.txt
%   zhat_q23_int.txt
%   e_id_q23_int.txt
%   shat_final_q23_int.txt
%   x_q23_int.txt
%   d_q23_int.txt
%   y_q23_int.txt
%   ysec_q23_int.txt
%   e_q23_int.txt
%   xf_q23_int.txt
%   w_final_q23_int.txt
%
% Notes:
%   - All inner-loop FIR/update arithmetic is integer-style Q1.23.
%   - This script is suitable for 48 kHz vector generation for RTL/Xcelium.
%   - At 48 kHz the default lengths become:
%       PATH_LEN = 1500
%       CTRL_LEN = 2100

if nargin < 1 || isempty(Fs)
    Fs = 8000;
end
if nargin < 2 || isempty(outdir)
    outdir = sprintf('matlab_out_bittrue_%dk', round(Fs/1000));
end

clc;

%% ------------------------------------------------------------------------
% Configuration
% -------------------------------------------------------------------------
BASE_FS        = 8000;
BASE_PATH_LEN  = 250;
BASE_CTRL_LEN  = 350;
SIM_TIME_SEC   = 1.5;

tap_scale = Fs / BASE_FS;
assert(abs(tap_scale - round(tap_scale)) < 1e-9, ...
    'Fs should be an integer multiple of 8 kHz for tap scaling.');
tap_scale = round(tap_scale);

PATH_LEN = BASE_PATH_LEN * tap_scale;
CTRL_LEN = BASE_CTRL_LEN * tap_scale;
NS_ID    = round(SIM_TIME_SEC * Fs);
NS_ANC   = round(SIM_TIME_SEC * Fs);

if ~exist(outdir, 'dir')
    mkdir(outdir);
end

% Q1.23 constants
Q = 23;
SAT_MAX = int64(2^23 - 1); %#ok<NASGU>
SAT_MIN = int64(-2^23);    %#ok<NASGU>

% Step sizes
% NLMS is normalized, so keeping mu_id stable is generally fine.
% FxLMS controller uses more taps at higher Fs, so scale mu_anc by 8k/Fs.
mu_id_real  = 0.1;
mu_anc_real = 1e-4 * (BASE_FS / Fs);

mu_id_q23   = real_to_q23(mu_id_real);
mu_anc_q23  = real_to_q23(mu_anc_real);

% Small integer epsilon in Q1.23 power domain
pwr_eps = int64(1);

fprintf('Generating fully bit-true vectors in %s\n', outdir);
fprintf('Fs=%d Hz PATH_LEN=%d CTRL_LEN=%d NS_ID=%d NS_ANC=%d\n', ...
    Fs, PATH_LEN, CTRL_LEN, NS_ID, NS_ANC);

%% ------------------------------------------------------------------------
% Build deterministic plant models in continuous-time terms
% -------------------------------------------------------------------------
tS = (0:PATH_LEN-1)' / Fs;

% Translate the original 8 kHz sample-domain model to real Hz / seconds.
% Original secondary path:
%   exp(-n/35), exp(-n/22), sin(2*pi*0.045*n), cos(2*pi*0.11*n)
tau_s1 = 35 / BASE_FS;
tau_s2 = 22 / BASE_FS;
f_s1   = 0.045 * BASE_FS;
f_s2   = 0.11  * BASE_FS;

s_true_real = ...
      0.55 * exp(-tS / tau_s1) .* sin(2*pi*f_s1*tS) ...
    + 0.18 * exp(-tS / tau_s2) .* cos(2*pi*f_s2*tS);
s_true_real = s_true_real / max(abs(s_true_real)) * 0.75;

% Original primary path:
%   exp(-n/42), exp(-n/28), cos(2*pi*0.035*n), sin(2*pi*0.085*n)
tau_p1 = 42 / BASE_FS;
tau_p2 = 28 / BASE_FS;
f_p1   = 0.035 * BASE_FS;
f_p2   = 0.085 * BASE_FS;

p_true_real = ...
      0.65 * exp(-tS / tau_p1) .* cos(2*pi*f_p1*tS) ...
    + 0.22 * exp(-tS / tau_p2) .* sin(2*pi*f_p2*tS);
p_true_real = p_true_real / max(abs(p_true_real)) * 0.80;

s_true = int32(arrayfun(@(x) real_to_q23(x), s_true_real));
p_true = int32(arrayfun(@(x) real_to_q23(x), p_true_real));

%% ------------------------------------------------------------------------
% Phase A: Online secondary-path identification
% -------------------------------------------------------------------------
rng(7);  % deterministic
probe_real = 0.25 * randn(NS_ID,1);
probe_real = max(min(probe_real, 0.95), -0.95);
probe_i = int32(arrayfun(@(x) real_to_q23(x), probe_real));

% True measured secondary-path response z_mic = S * probe
z_mic_i = fir_run_int(probe_i, s_true);

u_hist = zeros(PATH_LEN,1,'int32');
shat   = zeros(PATH_LEN,1,'int32');

zhat_i  = zeros(NS_ID,1,'int32');
e_id_i  = zeros(NS_ID,1,'int32');
gain_i  = zeros(NS_ID,1,'int32');
pwr_i   = zeros(NS_ID,1,'int64'); %#ok<NASGU>
sh0_i   = zeros(NS_ID,1,'int32'); %#ok<NASGU>

for n = 1:NS_ID
    % Match the intended RTL ordering:
    % 1) shift in u[n]
    % 2) compute zhat[n]
    % 3) compute e[n]
    % 4) power / gain
    % 5) update shat
    u_hist = [probe_i(n); u_hist(1:end-1)];

    zhat_i(n) = dot_q23(shat, u_hist);
    e_id_i(n) = sat24(int64(z_mic_i(n)) - int64(zhat_i(n)));

    pwr_acc = pwr_eps;
    for k = 1:PATH_LEN
        pwr_acc = pwr_acc + int64(mul_q23(u_hist(k), u_hist(k)));
    end
    pwr_i(n) = pwr_acc;

    if pwr_acc ~= 0
        g_tmp = idivide(bitshift(int64(mu_id_q23), Q), pwr_acc, 'floor');
    else
        g_tmp = int64(0);
    end
    gain_i(n) = sat24(g_tmp);

    for k = 1:PATH_LEN
        eu   = mul_q23(e_id_i(n), u_hist(k));
        dsh  = mul_q23(gain_i(n), eu);
        shat(k) = sat24(int64(shat(k)) + int64(dsh));
    end

    sh0_i(n) = shat(1);
end

shat_final = shat;

%% ------------------------------------------------------------------------
% Phase B: FxLMS ANC using identified Shat
% -------------------------------------------------------------------------
t = (0:NS_ANC-1)' / Fs;

% Motor-like reference mixture, defined in Hz, so it is naturally portable
% from 8 kHz to 48 kHz.
x_real = ...
    0.18*sin(2*pi*60*t) + ...
    0.14*sin(2*pi*120*t + 0.2) + ...
    0.12*sin(2*pi*180*t + 0.4) + ...
    0.08*sin(2*pi*240*t + 0.6) + ...
    0.05*randn(NS_ANC,1);
x_real = max(min(x_real, 0.95), -0.95);
x_i = int32(arrayfun(@(x) real_to_q23(x), x_real));

d_i = fir_run_int(x_i, p_true);

w_ctrl  = zeros(CTRL_LEN,1,'int32');
x_hist  = zeros(CTRL_LEN,1,'int32');
xf_hist = zeros(CTRL_LEN,1,'int32');
y_hist  = zeros(PATH_LEN,1,'int32');

y_i    = zeros(NS_ANC,1,'int32');
ysec_i = zeros(NS_ANC,1,'int32');
e_i    = zeros(NS_ANC,1,'int32');
xf_i   = zeros(NS_ANC,1,'int32');
w0_anc = zeros(NS_ANC,1,'int32'); %#ok<NASGU>

for n = 1:NS_ANC
    x_hist = [x_i(n); x_hist(1:end-1)];

    y_i(n)  = dot_q23(w_ctrl, x_hist);
    xf_i(n) = dot_q23(shat_final, x_hist(1:PATH_LEN));

    xf_hist = [xf_i(n); xf_hist(1:end-1)];

    y_hist = [y_i(n); y_hist(1:end-1)];
    ysec_i(n) = dot_q23(s_true, y_hist);

    e_i(n) = sat24(int64(d_i(n)) - int64(ysec_i(n)));

    for k = 1:CTRL_LEN
        dw = mul_q23(mu_anc_q23, mul_q23(e_i(n), xf_hist(k)));
        w_ctrl(k) = sat24(int64(w_ctrl(k)) + int64(dw));
    end

    w0_anc(n) = w_ctrl(1);
end

%% ------------------------------------------------------------------------
% Save vectors
% -------------------------------------------------------------------------
write_int_file(fullfile(outdir,'probe_q23_int.txt'), probe_i);
write_int_file(fullfile(outdir,'z_mic_q23_int.txt'), z_mic_i);
write_int_file(fullfile(outdir,'zhat_q23_int.txt'), zhat_i);
write_int_file(fullfile(outdir,'e_id_q23_int.txt'), e_id_i);
write_int_file(fullfile(outdir,'shat_final_q23_int.txt'), shat_final);
write_int_file(fullfile(outdir,'s_true_q23_int.txt'), s_true);

write_int_file(fullfile(outdir,'x_q23_int.txt'), x_i);
write_int_file(fullfile(outdir,'d_q23_int.txt'), d_i);
write_int_file(fullfile(outdir,'y_q23_int.txt'), y_i);
write_int_file(fullfile(outdir,'ysec_q23_int.txt'), ysec_i);
write_int_file(fullfile(outdir,'e_q23_int.txt'), e_i);
write_int_file(fullfile(outdir,'xf_q23_int.txt'), xf_i);
write_int_file(fullfile(outdir,'w_final_q23_int.txt'), w_ctrl);

%% ------------------------------------------------------------------------
% Plots
% -------------------------------------------------------------------------
s_true_f = q23_to_real_vec(s_true);
shat_f   = q23_to_real_vec(shat_final);
probe_f  = q23_to_real_vec(probe_i);
z_mic_f  = q23_to_real_vec(z_mic_i);
zhat_f   = q23_to_real_vec(zhat_i);
e_id_f   = q23_to_real_vec(e_id_i);
x_f      = q23_to_real_vec(x_i);
d_f      = q23_to_real_vec(d_i);
y_f      = q23_to_real_vec(y_i);
ysec_f   = q23_to_real_vec(ysec_i);
e_f      = q23_to_real_vec(e_i);
xf_f     = q23_to_real_vec(xf_i);
w0_f     = q23_to_real_vec(w0_anc);

figure('Name',sprintf('Secondary Path Identification @ %d Hz', Fs),'Color','w');
subplot(2,1,1);
plot(s_true_f, 'LineWidth', 1.2); hold on;
plot(shat_f, '--', 'LineWidth', 1.2);
grid on; xlabel('Tap'); ylabel('Amplitude');
title(sprintf('True Secondary Path vs Identified hat{S} @ %d Hz', Fs));
legend('S true','S hat');

subplot(2,1,2);
plot(20*log10(mov_rms(double(e_id_f), max(128, round(Fs/100))) + 1e-12), 'LineWidth', 1.2);
grid on; xlabel('Sample'); ylabel('dBFS');
title('Identification Error Moving RMS');

figure('Name','ID Traces','Color','w');
subplot(3,1,1);
plot(probe_f); grid on; title('Probe Input'); xlabel('Sample'); ylabel('Q1.23');
subplot(3,1,2);
plot(z_mic_f); hold on; plot(zhat_f, '--');
grid on; title('z\_mic vs z\_hat'); xlabel('Sample'); ylabel('Q1.23');
legend('z\_mic','z\_hat');
subplot(3,1,3);
plot(e_id_f); grid on; title('ID Error e\_id'); xlabel('Sample'); ylabel('Q1.23');

figure('Name','ANC Time Domain','Color','w');
subplot(4,1,1);
plot(x_f); grid on; title('Reference x[n]'); xlabel('Sample'); ylabel('Q1.23');
subplot(4,1,2);
plot(d_f); grid on; title('Desired d[n]'); xlabel('Sample'); ylabel('Q1.23');
subplot(4,1,3);
plot(y_f); hold on; plot(ysec_f, '--');
grid on; title('Controller y[n] and Secondary Output y\_sec[n]');
xlabel('Sample'); ylabel('Q1.23'); legend('y','y\_sec');
subplot(4,1,4);
plot(e_f); grid on; title('Residual Error e[n]'); xlabel('Sample'); ylabel('Q1.23');

figure('Name','ANC Adaptation','Color','w');
subplot(2,1,1);
plot(w0_f, 'LineWidth', 1.2);
grid on; xlabel('Sample'); ylabel('Q1.23');
title('Controller Weight Evolution w(1)');
subplot(2,1,2);
plot(xf_f, 'LineWidth', 1.0);
grid on; xlabel('Sample'); ylabel('Q1.23');
title('Filtered Reference x\_f[n]');

NFFT = 4096;
[fd, Dspec] = one_sided_db(d_f, Fs, NFFT);
[fe, Espec] = one_sided_db(e_f, Fs, NFFT);

figure('Name','ANC Spectrum Before/After','Color','w');
plot(fd, Dspec, 'LineWidth', 1.2); hold on;
plot(fe, Espec, 'LineWidth', 1.2);
grid on; xlabel('Hz'); ylabel('dB');
title(sprintf('Desired vs Residual Spectrum @ %d Hz', Fs));
legend('Before ANC (d)','After ANC (e)');

win = max(256, round(Fs/20));
dr = mov_rms(d_f, win);
er = mov_rms(e_f, win);

figure('Name','Moving RMS Noise Reduction','Color','w');
plot(20*log10(dr + 1e-12), 'LineWidth', 1.2); hold on;
plot(20*log10(er + 1e-12), 'LineWidth', 1.2);
grid on; xlabel('Sample'); ylabel('dBFS');
title('Moving RMS Before vs After ANC');
legend('Before ANC','After ANC');

fprintf('Done.\n');
fprintf('Fs=%d Hz PATH_LEN=%d CTRL_LEN=%d\n', Fs, PATH_LEN, CTRL_LEN);
fprintf('ID final shat[0] = %d\n', shat_final(1));
fprintf('ANC final w[0]   = %d\n', w_ctrl(1));

end

%% =========================================================================
% Helper functions
% =========================================================================
function y = real_to_q23(x)
    y = int32(max(min(round(x * 2^23), 2^23-1), -2^23));
end

function y = sat24(x)
    x = int64(x);
    xmax = int64(2^23 - 1);
    xmin = int64(-2^23);
    if x > xmax
        y = int32(xmax);
    elseif x < xmin
        y = int32(xmin);
    else
        y = int32(x);
    end
end

function y = mul_q23(a, b)
    prod = int64(a) * int64(b);
    y = sat24(bitshift(prod, -23));
end

function y = dot_q23(a, b)
    acc = int64(0);
    N = min(length(a), length(b));
    for k = 1:N
        acc = acc + int64(mul_q23(a(k), b(k)));
    end
    y = sat24(acc);
end

function y = fir_run_int(x, h)
    L = length(h);
    hist = zeros(L,1,'int32');
    y = zeros(length(x),1,'int32');
    for n = 1:length(x)
        hist = [x(n); hist(1:end-1)];
        y(n) = dot_q23(h, hist);
    end
end

function write_int_file(fname, vec)
    fid = fopen(fname, 'w');
    assert(fid >= 0, 'Cannot open %s for writing.', fname);
    for k = 1:numel(vec)
        fprintf(fid, '%d\n', vec(k));
    end
    fclose(fid);
end

function y = q23_to_real_vec(x)
    y = double(x) / 2^23;
end

function r = mov_rms(x, win)
    x = double(x(:));
    r = sqrt(filter(ones(win,1)/win, 1, x.^2));
end

function [f, mag_db] = one_sided_db(x, Fs, NFFT)
    x = double(x(:));
    X = fft(x(1:min(end, NFFT)), NFFT);
    X = X(1:NFFT/2+1);
    mag = abs(X) + 1e-12;
    mag_db = 20*log10(mag);
    f = (0:NFFT/2)' * Fs / NFFT;
end
