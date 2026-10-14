function make_aurras_ir(calibration_json, out_hex, taps)
% Fit a gain-calibrated causal FIR with held-out validation and feedback bounds.
% Replaces the historical five-argument P/S truncation helper.
% See docs/shared_anc_fxe3.md for calibration JSON fields and sample boundaries.
if nargin < 3, taps = 128; end
if ~isscalar(taps) || taps < 1 || taps > 750 || taps ~= fix(taps)
    error('taps must be an integer in 1..750');
end
script = fullfile(fileparts(mfilename('fullpath')), 'anc_calibration.py');
cmd = sprintf('OPENBLAS_NUM_THREADS=1 /usr/bin/python3 %s %s %s --taps %d', ...
    quote(script), quote(calibration_json), quote(out_hex), taps);
[status, output] = system(cmd); fprintf('%s',output);
if status ~= 0, error('Calibrated Aurras fitting failed'); end
end
function s = quote(s)
% POSIX shell single-quote escaping, including embedded apostrophes.
s = ['''' strrep(char(s), '''', '''"''"''') ''''];
end
