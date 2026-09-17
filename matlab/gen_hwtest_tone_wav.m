function manifest = gen_hwtest_tone_wav(out_path, freq_hz, duration_s, amp_fraction, fs)
% Pure-sine test-tone WAV for the host-speaker -> board-mic hardware test
% flow (kr260_dma/fpga/LAB_GUIDE.md section 7, "pattern 1"). Unlike this
% project's other generators, output is a normalized-float WAV via
% audiowrite -- NOT pre-scaled by 2^23 -- since audiowrite itself handles
% the 24-bit PCM quantization. A 24-bit PCM sample written this way is a
% native Q1.23 two's-complement integer when read back with load_wav_q23.
if nargin < 5, fs = 24000; end
if nargin < 4, amp_fraction = 0.25; end
if nargin < 3, duration_s = 15; end
if nargin < 2, freq_hz = 1000; end
assert(abs(amp_fraction) < 1, 'amp_fraction must be in (-1,1) to avoid clipping');
assert(freq_hz > 0 && freq_hz < fs/2, 'freq_hz must be below Nyquist');
n = round(duration_s*fs);
t = (0:n-1)'/fs;
x = amp_fraction*sin(2*pi*freq_hz*t);
audiowrite(out_path, x, fs, 'BitsPerSample', 24);
manifest = struct('out_path', out_path, 'freq_hz', freq_hz, 'duration_s', duration_s, ...
    'amp_fraction', amp_fraction, 'fs', fs, 'samples', n, ...
    'expected_q23_peak', round(amp_fraction*2^23));
fprintf('HWTEST_TONE_WAV freq_hz=%g duration_s=%g amp_fraction=%g expected_q23_peak=%d -> %s\n', ...
    freq_hz, duration_s, amp_fraction, manifest.expected_q23_peak, out_path);
end
