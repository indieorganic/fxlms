function predict_aurras_ir(ref_wav, err_wav, shat_hex, ir_hex, calibration_json)
% Exact Q23 FIR/output arithmetic, followed by a linear measured plant model.
% Calibration is required; model output is not acoustic validation.
if nargin ~= 5, error('Supply ref, err, SHAT, FIR and calibration JSON'); end
script = fullfile(fileparts(mfilename('fullpath')), 'predict_aurras.py');
args = {script, ref_wav, err_wav, shat_hex, ir_hex, calibration_json};
cmd = 'OPENBLAS_NUM_THREADS=1 /usr/bin/python3';
for k=1:numel(args), cmd=[cmd ' ' quote(args{k})]; end %#ok<AGROW>
[status, output] = system(cmd); fprintf('%s', output);
if status ~= 0, error('Aurras prediction failed'); end
end
function s = quote(s)
s = ['''' strrep(char(s), '''', '''"''"''') ''''];
end
