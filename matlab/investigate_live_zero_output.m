% investigate_live_zero_output
%
% Fast, authoritative numerical check for the "dac_peak_q23 stays at 0"
% observation during a live-mode calibration test on real hardware
% (kr260_axil_dma, board 192.168.2.226): feed the exact
% shat_final_q23_hex.txt / x_q23_int.txt / d_q23_int.txt content through
% the same bit-exact FxLMS live-mode update math this project's own RTL
% testbenches (tb_phase5_serial.sv's software oracle,
% kr260_dma/fpga/tb/phase5_math_pkg.sv's sat/mul) check the RTL against,
% with err_in fed directly from d[n] every sample (err_valid tied high
% in live mode -- see fxlms_live_stream.sv/anc_fxlms_24k_bram.sv) --
% exactly matching what actually happens in the real open-loop
% host-injected test (the injected disturbance IS the "error mic"
% reading, with no real secondary-path filtering in between).
%
% If this predicts a clearly nonzero y[n], the RTL (already bit-exact
% verified against this same math) should be producing one too, and the
% mismatch against real hardware needs an actual RTL simulation to find.
% If it predicts a genuinely near-zero y[n], the observed hardware
% behavior is correct/expected for this specific mismatched-shat,
% open-loop scenario, not a bug.

PATH_LEN = 750;
CTRL_LEN = 1050;
MU_ANC_Q23 = int64(280);

script_dir = fileparts(mfilename('fullpath'));
vec_dir = fullfile(script_dir, 'matlab_out_bittrue_fixed_v2_24k');

x_one = int64(readmatrix(fullfile(vec_dir, 'x_q23_int.txt')));
d_one = int64(readmatrix(fullfile(vec_dir, 'd_q23_int.txt')));
assert(numel(x_one) == numel(d_one));

% The real hardware test loops the 2s calibration_anc_demo WAV pair
% continuously (host-side `sox ... repeat`) for tens of seconds, and the
% adaptive filter's w_ctrl state carries across those loop boundaries --
% match that here rather than simulating just one 2s pass.
N_REPEATS = 20; % ~40s at 24kHz, matching the longest real hardware run
x = repmat(x_one, N_REPEATS, 1);
d = repmat(d_one, N_REPEATS, 1);
N = numel(x);
fprintf('Simulating %d repeats of the %d-sample calibration_anc_demo pair (%d total samples, %.1fs @ 24kHz)\n', ...
    N_REPEATS, numel(x_one), N, N/24000);

shat_hex = readlines(fullfile(vec_dir, 'shat_final_q23_hex.txt'));
shat_hex = shat_hex(strlength(shat_hex) > 0);
assert(numel(shat_hex) == PATH_LEN, 'expected %d shat taps, got %d', PATH_LEN, numel(shat_hex));
sh = zeros(PATH_LEN, 1, 'int64');
for k = 1:PATH_LEN
    v = uint32(hex2dec(shat_hex(k)));
    if bitand(v, uint32(hex2dec('800000'))) ~= 0
        v = int64(v) - int64(16777216); % sign-extend 24-bit
    else
        v = int64(v);
    end
    sh(k) = v;
end

sat = @(v) max(min(v, int64(8388607)), int64(-8388608));
mulq = @(a,b) sat(bitshift(int64(a).*int64(b), -23)); % elementwise, vectorizable

wh = zeros(CTRL_LEN, 1, 'int64');
xh = zeros(CTRL_LEN, 1, 'int64');
fh = zeros(CTRL_LEN, 1, 'int64');

y = zeros(N, 1, 'int64');
w_peak = zeros(N, 1, 'int64');

t0 = tic;
for n = 1:N
    xh = [x(n); xh(1:end-1)];

    acc = sum(mulq(wh, xh));                    % dot(w_ctrl, x_hist), per-term saturated
    xf  = sum(mulq(sh, xh(1:PATH_LEN)));         % dot(shat, x_hist), per-term saturated

    y(n) = sat(acc);
    fh = [sat(xf); fh(1:end-1)];

    ein = d(n);
    wh = sat(wh + mulq(MU_ANC_Q23, mulq(ein, fh)));
    w_peak(n) = max(abs(wh));

    if mod(n, 4000) == 0
        fprintf('n=%6d  y=%9d  |y| running max=%9d  max|w|=%9d  (%.1fs elapsed)\n', ...
            n, y(n), max(abs(y(1:n))), w_peak(n), toc(t0));
    end
end

fprintf('\n=== Summary over %d samples ===\n', N);
fprintf('max |y|   = %d  (%.2f%% FS, %.1f dBFS)\n', max(abs(y)), ...
    100*double(max(abs(y)))/8388607, 20*log10(double(max(1,max(abs(y))))/8388607));
fprintf('rms y     = %.1f\n', sqrt(mean(double(y).^2)));
fprintf('max |x|   = %d, max |d| = %d\n', max(abs(x)), max(abs(d)));
fprintf('max |w_ctrl| reached = %d (%.2f%% of Q1.23 full scale)\n', ...
    max(w_peak), 100*double(max(w_peak))/8388607);
fprintf('final |w_ctrl| max   = %d\n', w_peak(end));
