function coeffs = load_shat_hex(hex_path)
% Loads a 6-hex-digit-per-line Q1.23 coefficient file, compatible with
% both this project's own gen_*.m outputs (writevec's *_hex.txt, uppercase,
% see gen_phase5_synthetic_vectors.m) and a real board-measured
% kr260_anc_tool identify -o shat.hex (lowercase) -- hex2dec is
% case-insensitive, so either is readable here unmodified.
lines = strtrim(splitlines(fileread(hex_path)));
lines = lines(~cellfun(@isempty, lines));
n = numel(lines);
if n ~= 750
    fprintf('WARNING: load_shat_hex read %d lines from %s (expected 750 -- path_len may have changed)\n', n, hex_path);
end
v = cellfun(@hex2dec, lines); % Nx1 double, each in [0, 2^24)
v(v >= 2^23) = v(v >= 2^23) - 2^24; % sign-extend from 24-bit two's complement
coeffs = int64(v);
end
