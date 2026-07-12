function stats = gen_fxlms_online_path_id_bittrue_fs_fixed(Fs, outdir, do_plots)
% gen_fxlms_online_path_id_bittrue_fs_fixed
% Corrected fully bit-true Q1.23 ANC/FxLMS MATLAB model with:
%   1) Fs-consistent discrete-time path scaling (approx Ts scaling)
%   2) normalized FxLMS controller update
%   3) overflow/saturation counters
%   4) summary stats returned for sweep automation
%
% Usage:
%   stats = gen_fxlms_online_path_id_bittrue_fs_fixed(48000)
%   stats = gen_fxlms_online_path_id_bittrue_fs_fixed(48000,'out_48k',false)
%
% Notes:
%   - PATH_LEN and CTRL_LEN still scale with Fs to preserve time span.
%   - Discrete path amplitudes are additionally scaled by BASE_FS/Fs to keep
%     the sampled FIR gain approximately comparable across sample rates.
%   - ANC update uses normalized FxLMS gain based on filtered-x power.

if nargin < 1 || isempty(Fs)
    Fs = 16000;
end
if nargin < 2 || isempty(outdir)
    outdir = sprintf('matlab_out_bittrue_fixed_%dk', round(Fs/1000));
end
if nargin < 3 || isempty(do_plots)
    do_plots = true;
end

BASE_FS        = 8000;
BASE_PATH_LEN  = 250;
BASE_CTRL_LEN  = 350;
SIM_TIME_SEC   = 1.5;

tap_scale = Fs / BASE_FS;

% Allow arbitrary sample rates. Preserve approximate physical time span by
% rounding the tap counts to the nearest integer.
PATH_LEN = max(16, round(BASE_PATH_LEN * tap_scale));
CTRL_LEN = max(16, round(BASE_CTRL_LEN * tap_scale));
NS_ID    = round(SIM_TIME_SEC * Fs);
NS_ANC   = round(SIM_TIME_SEC * Fs);

if ~exist(outdir, 'dir')
    mkdir(outdir);
end

Q = 23;
mu_id_real   = 0.10;
mu_anc_real  = 1.0e-4;   % keep analog-scale target, normalization handles power
mu_id_q23    = real_to_q23(mu_id_real);
mu_anc_q23   = real_to_q23(mu_anc_real);
pwr_eps      = int64(1);
path_amp_fix = BASE_FS / Fs;  % key Fs-consistent correction

fprintf('Generating corrected bit-true vectors in %s\n', outdir);
fprintf('Fs=%d Hz PATH_LEN=%d CTRL_LEN=%d NS_ID=%d NS_ANC=%d\n', ...
    Fs, PATH_LEN, CTRL_LEN, NS_ID, NS_ANC);

%% Build deterministic continuous-time plants, then apply Ts scaling fix

tS = (0:PATH_LEN-1)' / Fs;

tau_s1 = 35 / BASE_FS;
tau_s2 = 22 / BASE_FS;
f_s1   = 0.045 * BASE_FS;
f_s2   = 0.11  * BASE_FS;

s_true_real = ...
      0.55 * exp(-tS / tau_s1) .* sin(2*pi*f_s1*tS) ...
    + 0.18 * exp(-tS / tau_s2) .* cos(2*pi*f_s2*tS);
s_true_real = s_true_real / max(abs(s_true_real)) * 0.75 * path_amp_fix;

tau_p1 = 42 / BASE_FS;
tau_p2 = 28 / BASE_FS;
f_p1   = 0.035 * BASE_FS;
f_p2   = 0.085 * BASE_FS;

p_true_real = ...
      0.65 * exp(-tS / tau_p1) .* cos(2*pi*f_p1*tS) ...
    + 0.22 * exp(-tS / tau_p2) .* sin(2*pi*f_p2*tS);
p_true_real = p_true_real / max(abs(p_true_real)) * 0.80 * path_amp_fix;

s_true = int32(arrayfun(@(x) real_to_q23(x), s_true_real));
p_true = int32(arrayfun(@(x) real_to_q23(x), p_true_real));

%% Phase A: Online secondary-path identification (unchanged NLMS structure)
rng(7);
probe_real = 0.25 * randn(NS_ID,1);
probe_real = max(min(probe_real, 0.95), -0.95);
probe_i = int32(arrayfun(@(x) real_to_q23(x), probe_real));

z_mic_i = fir_run_int(probe_i, s_true);

u_hist = zeros(PATH_LEN,1,'int32');
shat   = zeros(PATH_LEN,1,'int32');

zhat_i = zeros(NS_ID,1,'int32');
e_id_i = zeros(NS_ID,1,'int32');
gain_id_i = zeros(NS_ID,1,'int32');
sat_cnt = struct('mul',0,'dot',0,'id',0,'anc',0);

for n = 1:NS_ID
    u_hist = [probe_i(n); u_hist(1:end-1)];

    [zhat_i(n), sat_hit] = dot_q23_cnt(shat, u_hist); sat_cnt.dot = sat_cnt.dot + sat_hit;
    [e_id_i(n), sat_hit] = sat24_cnt(int64(z_mic_i(n)) - int64(zhat_i(n))); sat_cnt.id = sat_cnt.id + sat_hit;

    pwr_acc = pwr_eps;
    for k = 1:PATH_LEN
        [tmp, sat_hit] = mul_q23_cnt(u_hist(k), u_hist(k)); sat_cnt.mul = sat_cnt.mul + sat_hit;
        pwr_acc = pwr_acc + int64(tmp);
    end

    if pwr_acc ~= 0
        g_tmp = idivide(bitshift(int64(mu_id_q23), Q), pwr_acc, 'floor');
    else
        g_tmp = int64(0);
    end
    [gain_id_i(n), sat_hit] = sat24_cnt(g_tmp); sat_cnt.id = sat_cnt.id + sat_hit;

    for k = 1:PATH_LEN
        [eu, sat_hit] = mul_q23_cnt(e_id_i(n), u_hist(k)); sat_cnt.mul = sat_cnt.mul + sat_hit;
        [dsh, sat_hit] = mul_q23_cnt(gain_id_i(n), eu); sat_cnt.mul = sat_cnt.mul + sat_hit;
        [shat(k), sat_hit] = sat24_cnt(int64(shat(k)) + int64(dsh)); sat_cnt.id = sat_cnt.id + sat_hit;
    end
end
shat_final = shat;

%% Phase B: Normalized FxLMS ANC

t = (0:NS_ANC-1)' / Fs;
x_real = ...
    0.18*sin(2*pi*60*t) + ...
    0.14*sin(2*pi*120*t + 0.2) + ...
    0.12*sin(2*pi*180*t + 0.4) + ...
    0.08*sin(2*pi*240*t + 0.6) + ...
    0.05*randn(NS_ANC,1);
x_real = max(min(x_real, 0.95), -0.95);
x_i = int32(arrayfun(@(x) real_to_q23(x), x_real));

d_i = fir_run_int(x_i, p_true);

w_ctrl   = zeros(CTRL_LEN,1,'int32');
x_hist   = zeros(CTRL_LEN,1,'int32');
xf_hist  = zeros(CTRL_LEN,1,'int32');
y_hist   = zeros(PATH_LEN,1,'int32');

y_i      = zeros(NS_ANC,1,'int32');
ysec_i   = zeros(NS_ANC,1,'int32');
e_i      = zeros(NS_ANC,1,'int32');
xf_i     = zeros(NS_ANC,1,'int32');
gain_anc_i = zeros(NS_ANC,1,'int32');
w0_anc   = zeros(NS_ANC,1,'int32');

for n = 1:NS_ANC
    x_hist = [x_i(n); x_hist(1:end-1)];

    [y_i(n), sat_hit] = dot_q23_cnt(w_ctrl, x_hist); sat_cnt.dot = sat_cnt.dot + sat_hit;
    [xf_i(n), sat_hit] = dot_q23_cnt(shat_final, x_hist(1:PATH_LEN)); sat_cnt.dot = sat_cnt.dot + sat_hit;

    xf_hist = [xf_i(n); xf_hist(1:end-1)];
    y_hist  = [y_i(n); y_hist(1:end-1)];

    [ysec_i(n), sat_hit] = dot_q23_cnt(s_true, y_hist); sat_cnt.dot = sat_cnt.dot + sat_hit;
    [e_i(n), sat_hit] = sat24_cnt(int64(d_i(n)) - int64(ysec_i(n))); sat_cnt.anc = sat_cnt.anc + sat_hit;

    xf_pwr = pwr_eps;
    for k = 1:CTRL_LEN
        [tmp, sat_hit] = mul_q23_cnt(xf_hist(k), xf_hist(k)); sat_cnt.mul = sat_cnt.mul + sat_hit;
        xf_pwr = xf_pwr + int64(tmp);
    end

    if xf_pwr ~= 0
        g_tmp = idivide(bitshift(int64(mu_anc_q23), Q), xf_pwr, 'floor');
    else
        g_tmp = int64(0);
    end
    [gain_anc_i(n), sat_hit] = sat24_cnt(g_tmp); sat_cnt.anc = sat_cnt.anc + sat_hit;

    for k = 1:CTRL_LEN
        [exf, sat_hit] = mul_q23_cnt(e_i(n), xf_hist(k)); sat_cnt.mul = sat_cnt.mul + sat_hit;
        [dw,  sat_hit] = mul_q23_cnt(gain_anc_i(n), exf); sat_cnt.mul = sat_cnt.mul + sat_hit;
        [w_ctrl(k), sat_hit] = sat24_cnt(int64(w_ctrl(k)) + int64(dw)); sat_cnt.anc = sat_cnt.anc + sat_hit;
    end

    w0_anc(n) = w_ctrl(1);
end

%% Save vectors
write_int_file(fullfile(outdir,'probe_q23_int.txt'), probe_i);
write_int_file(fullfile(outdir,'z_mic_q23_int.txt'), z_mic_i);
write_int_file(fullfile(outdir,'zhat_q23_int.txt'), zhat_i);
write_int_file(fullfile(outdir,'e_id_q23_int.txt'), e_id_i);
write_int_file(fullfile(outdir,'shat_final_q23_int.txt'), shat_final);
write_int_file(fullfile(outdir,'s_true_q23_int.txt'), s_true);
write_int_file(fullfile(outdir,'p_true_q23_int.txt'), p_true);
write_int_file(fullfile(outdir,'x_q23_int.txt'), x_i);
write_int_file(fullfile(outdir,'d_q23_int.txt'), d_i);
write_int_file(fullfile(outdir,'y_q23_int.txt'), y_i);
write_int_file(fullfile(outdir,'ysec_q23_int.txt'), ysec_i);
write_int_file(fullfile(outdir,'e_q23_int.txt'), e_i);
write_int_file(fullfile(outdir,'xf_q23_int.txt'), xf_i);
write_int_file(fullfile(outdir,'gain_anc_q23_int.txt'), gain_anc_i);
write_int_file(fullfile(outdir,'w_final_q23_int.txt'), w_ctrl);

%% Stats
s_true_f = q23_to_real_vec(s_true);
p_true_f = q23_to_real_vec(p_true);
shat_f   = q23_to_real_vec(shat_final);
d_f      = q23_to_real_vec(d_i);
e_f      = q23_to_real_vec(e_i);
xf_f     = q23_to_real_vec(xf_i);

win = max(256, round(Fs/20));
dr = mov_rms(d_f, win);
er = mov_rms(e_f, win);

settle0 = max(1, round(0.20 * NS_ANC));
settle1 = max(settle0+1, round(0.50 * NS_ANC));
steady_idx = settle1:NS_ANC;

before_rms = rms(d_f(steady_idx));
after_rms  = rms(e_f(steady_idx));
noise_red_db = 20*log10((before_rms + 1e-12)/(after_rms + 1e-12));
shat_err = rms(shat_f - s_true_f);

stats = struct();
stats.Fs = Fs;
stats.PATH_LEN = PATH_LEN;
stats.CTRL_LEN = CTRL_LEN;
stats.path_amp_fix = path_amp_fix;
stats.s_l1 = sum(abs(s_true_f));
stats.p_l1 = sum(abs(p_true_f));
stats.shat_rms_err = shat_err;
stats.before_rms = before_rms;
stats.after_rms = after_rms;
stats.noise_reduction_db = noise_red_db;
stats.mean_abs_xf = mean(abs(xf_f));
stats.mean_gain_anc = mean(double(gain_anc_i)) / 2^23;
stats.sat_mul = sat_cnt.mul;
stats.sat_dot = sat_cnt.dot;
stats.sat_id = sat_cnt.id;
stats.sat_anc = sat_cnt.anc;

save(fullfile(outdir,'summary_stats.mat'),'stats');

%% Plots
if do_plots
    probe_f  = q23_to_real_vec(probe_i);
    z_mic_f  = q23_to_real_vec(z_mic_i);
    zhat_f   = q23_to_real_vec(zhat_i);
    e_id_f   = q23_to_real_vec(e_id_i);
    x_f      = q23_to_real_vec(x_i);
    y_f      = q23_to_real_vec(y_i);
    ysec_f   = q23_to_real_vec(ysec_i);
    w0_f     = q23_to_real_vec(w0_anc);

    figure('Name',sprintf('Corrected Secondary Path Identification @ %d Hz', Fs),'Color','w');
    subplot(2,1,1);
    plot(s_true_f,'LineWidth',1.2); hold on; plot(shat_f,'--','LineWidth',1.2);
    grid on; xlabel('Tap'); ylabel('Amplitude');
    title(sprintf('True Secondary Path vs Identified S-hat @ %d Hz', Fs));
    legend('S true','S hat');

    subplot(2,1,2);
    plot(20*log10(mov_rms(double(e_id_f), max(128, round(Fs/100))) + 1e-12), 'LineWidth', 1.2);
    grid on; xlabel('Sample'); ylabel('dBFS'); title('Identification Error Moving RMS');

    figure('Name',sprintf('Corrected ANC @ %d Hz', Fs),'Color','w');
    subplot(4,1,1); plot(x_f); grid on; title('Reference x[n]');
    subplot(4,1,2); plot(d_f); grid on; title('Desired d[n]');
    subplot(4,1,3); plot(y_f); hold on; plot(ysec_f,'--'); grid on; title('y[n] and y_{sec}[n]'); legend('y','ysec');
    subplot(4,1,4); plot(e_f); grid on; title(sprintf('Residual e[n], steady noise reduction = %.2f dB', noise_red_db));

    figure('Name',sprintf('Corrected ANC Adaptation @ %d Hz', Fs),'Color','w');
    subplot(2,1,1); plot(w0_f,'LineWidth',1.2); grid on; title('Controller Weight Evolution w(1)');
    subplot(2,1,2); plot(xf_f,'LineWidth',1.0); grid on; title('Filtered Reference x_f[n]');

    NFFT = 4096;
    [fd, Dspec] = one_sided_db(d_f, Fs, NFFT);
    [fe, Espec] = one_sided_db(e_f, Fs, NFFT);
    figure('Name',sprintf('Corrected ANC Spectrum @ %d Hz', Fs),'Color','w');
    plot(fd, Dspec,'LineWidth',1.2); hold on; plot(fe, Espec,'LineWidth',1.2);
    grid on; xlabel('Hz'); ylabel('dB'); title('Desired vs Residual Spectrum'); legend('Before ANC','After ANC');

    figure('Name',sprintf('Corrected Moving RMS @ %d Hz', Fs),'Color','w');
    plot(20*log10(dr+1e-12),'LineWidth',1.2); hold on; plot(20*log10(er+1e-12),'LineWidth',1.2);
    grid on; xlabel('Sample'); ylabel('dBFS'); title('Moving RMS Before vs After ANC'); legend('Before','After');
end

fprintf('Done. Steady noise reduction = %.2f dB, Shat RMS error = %.6f\n', noise_red_db, shat_err);

end

%% Helpers
function y = real_to_q23(x)
    y = int32(max(min(round(x * 2^23), 2^23-1), -2^23));
end

function [y, sat_hit] = sat24_cnt(x)
    x = int64(x);
    xmax = int64(2^23 - 1);
    xmin = int64(-2^23);
    sat_hit = 0;
    if x > xmax
        y = int32(xmax); sat_hit = 1;
    elseif x < xmin
        y = int32(xmin); sat_hit = 1;
    else
        y = int32(x);
    end
end

function y = sat24(x)
    [y, ~] = sat24_cnt(x);
end

function [y, sat_hit] = mul_q23_cnt(a, b)
    prod = int64(a) * int64(b);
    [y, sat_hit] = sat24_cnt(bitshift(prod, -23));
end

function y = mul_q23(a, b)
    [y, ~] = mul_q23_cnt(a, b);
end

function [y, sat_hit] = dot_q23_cnt(a, b)
    acc = int64(0);
    N = min(length(a), length(b));
    sat_hit = 0;
    for k = 1:N
        [m, sh] = mul_q23_cnt(a(k), b(k));
        sat_hit = sat_hit + sh;
        acc = acc + int64(m);
    end
    [y, sh] = sat24_cnt(acc);
    sat_hit = sat_hit + sh;
end

function y = dot_q23(a, b)
    [y, ~] = dot_q23_cnt(a, b);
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
