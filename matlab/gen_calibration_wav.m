% gen_calibration_wav
%
% Generates WAV files for the host-injected reference/error-mic test mode
% used for KR260 lab level alignment (see kr260_dma/fpga/LAB_GUIDE.md's
% calibration section): play these from a host computer's line-out
% directly into the Pmod I2S2 ADC input (left/tip = reference mic,
% right/ring = error mic, matching LAB_GUIDE.md section 2's channel
% convention) in place of live acoustic mics, to align ADC input gain and
% DAC output level with a known, reproducible signal before trusting any
% live-ANC measurement.
%
% Two pairs are produced:
%   calibration_tone_{left,right}.wav  -- a plain 1 kHz tone pair, for
%     straightforward clipping/level alignment by ear and on the peak
%     meter. shat state doesn't matter for this one.
%   calibration_anc_demo_{left,right}.wav -- the existing Phase4
%     reference/disturbance vectors (x_q23_int.txt/d_q23_int.txt), a
%     physically consistent pair (d = x filtered through a synthetic
%     primary path, see gen_fxlms_online_path_id_bittrue_fs_fixed_v2.m),
%     for actually hearing the ANC core cancel something meaningful once
%     levels are aligned. Load shat_final_q23_hex.txt (not a fresh
%     identify) before running `live` against this pair -- the injected
%     d[n] bypasses the real acoustic secondary path entirely, so only
%     the pre-trained shat this content was validated against in Phase4
%     is meaningful here.

Fs = 24000;
q23_full_scale = 2^23;

script_dir = fileparts(mfilename('fullpath'));
vec_dir = fullfile(script_dir, 'matlab_out_bittrue_fixed_v2_24k');
out_dir = fullfile(script_dir, '..', 'kr260_dma', 'wav', 'calibration');
if ~exist(out_dir, 'dir')
    mkdir(out_dir);
end

%% 1. calibration_tone: plain 1 kHz tone pair for level/clipping alignment
tone_dur_s = 3;
tone_freq_hz = 1000;
t = (0:round(tone_dur_s*Fs)-1)' / Fs;
% -6 dBFS on the reference channel, -12 dBFS (quieter, phase-shifted) on
% the error channel -- distinguishable by ear/level, not meant to model
% any real acoustic path.
ref_tone = 0.50 * sin(2*pi*tone_freq_hz*t);
err_tone = 0.25 * sin(2*pi*tone_freq_hz*t + pi/4);

audiowrite(fullfile(out_dir, 'calibration_tone_left.wav'),  ref_tone, Fs, 'BitsPerSample', 24);
audiowrite(fullfile(out_dir, 'calibration_tone_right.wav'), err_tone, Fs, 'BitsPerSample', 24);
fprintf('wrote calibration_tone_{left,right}.wav: %d frames, %.1fs @ %d Hz\n', ...
    numel(t), tone_dur_s, Fs);

%% 2. calibration_anc_demo: real Phase4 reference/disturbance vectors
x_i = readmatrix(fullfile(vec_dir, 'x_q23_int.txt'));
d_i = readmatrix(fullfile(vec_dir, 'd_q23_int.txt'));
assert(numel(x_i) == numel(d_i), 'x_q23_int.txt and d_q23_int.txt frame counts differ');

x_real = double(x_i) / q23_full_scale;
d_real = double(d_i) / q23_full_scale;

audiowrite(fullfile(out_dir, 'calibration_anc_demo_left.wav'),  x_real, Fs, 'BitsPerSample', 24);
audiowrite(fullfile(out_dir, 'calibration_anc_demo_right.wav'), d_real, Fs, 'BitsPerSample', 24);
fprintf('wrote calibration_anc_demo_{left,right}.wav: %d frames, %.1fs @ %d Hz\n', ...
    numel(x_i), numel(x_i)/Fs, Fs);

fprintf('Output directory: %s\n', out_dir);
