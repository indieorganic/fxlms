function [x_q23, fs, info] = load_wav_q23(wav_path)
% Bit-exact 24-bit-PCM-WAV -> Q1.23 integer loader, matching the sample
% interpretation of the Python reference already documented in
% kr260_dma/fpga/LAB_GUIDE.md section 6: a 24-bit PCM sample already IS a
% Q1.23 two's-complement integer -- read raw bytes and sign-extend, no
% rescaling. Deliberately does NOT use audioread(...,'native') as the
% primary path, since its handling of 24-bit PCM isn't trusted to be
% bit-exact across MATLAB versions; use it only as a one-time manual
% cross-check against this function's output on a known WAV, not a
% per-call dependency.
f = fopen(wav_path, 'rb');
assert(f >= 0, 'could not open %s', wav_path);
cleanup = onCleanup(@() fclose(f));

riff_id = fread(f, 4, 'uint8=>char')';
assert(strcmp(riff_id, 'RIFF'), 'not a RIFF file: %s', wav_path);
fread(f, 1, 'uint32'); % overall RIFF chunk size, unused
wave_id = fread(f, 4, 'uint8=>char')';
assert(strcmp(wave_id, 'WAVE'), 'not a WAVE file: %s', wav_path);

fmt_found = false; data_found = false;
num_channels = 0; sampwidth = 0; fs = 0; data_bytes = uint8([]);
while ~feof(f)
    chunk_id = fread(f, 4, 'uint8=>char')';
    if numel(chunk_id) < 4, break; end
    chunk_size = fread(f, 1, 'uint32');
    if isempty(chunk_size), break; end
    pad = mod(chunk_size, 2); % chunks are word-aligned; odd sizes get a pad byte
    if strcmp(chunk_id, 'fmt ')
        fmt_bytes = fread(f, chunk_size, 'uint8=>double');
        assert(numel(fmt_bytes) >= 16, 'fmt chunk too short in %s', wav_path);
        audio_format = fmt_bytes(1) + fmt_bytes(2)*256;
        assert(audio_format == 1, 'expected PCM (format=1), got %d in %s', audio_format, wav_path);
        num_channels = fmt_bytes(3) + fmt_bytes(4)*256;
        fs = fmt_bytes(5) + fmt_bytes(6)*256 + fmt_bytes(7)*65536 + fmt_bytes(8)*16777216;
        bits_per_sample = fmt_bytes(15) + fmt_bytes(16)*256;
        sampwidth = bits_per_sample/8;
        fmt_found = true;
        if pad, fread(f, 1, 'uint8'); end
    elseif strcmp(chunk_id, 'data')
        data_bytes = fread(f, chunk_size, 'uint8=>uint8');
        data_found = true;
        break; % this is all load_wav_q23 needs; ignore any trailing chunks
    else
        fseek(f, double(chunk_size) + pad, 'cof');
    end
end
assert(fmt_found, 'no fmt chunk found in %s', wav_path);
assert(data_found, 'no data chunk found in %s', wav_path);
assert(sampwidth == 3, 'expected 24-bit PCM (3 bytes/sample), got %d: %s', sampwidth, wav_path);
assert(num_channels == 1, 'expected mono, got %d channels: %s', num_channels, wav_path);
assert(fs == 24000, 'expected 24000 Hz, got %d: %s', fs, wav_path);

n = numel(data_bytes)/3;
assert(n == round(n), 'data chunk size not a multiple of 3 bytes: %s', wav_path);
b = reshape(double(data_bytes), 3, n);
v = b(1,:) + b(2,:)*256 + b(3,:)*65536;
v(v >= 2^23) = v(v >= 2^23) - 2^24; % sign-extend from 24-bit two's complement
x_q23 = int64(v)';

info = struct('num_channels', num_channels, 'sampwidth', sampwidth, 'fs', fs, 'samples', n);
end
