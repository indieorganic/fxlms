function predict_aurras_ir(ref_wav, err_wav, shat_hex, ir_hex)
% Model-only prediction: e = d + S*y, y = -h*x on an ANC-off capture.
[x, fsx] = audioread(ref_wav); [d, fsd] = audioread(err_wav);
if fsx ~= 24000 || fsd ~= 24000, error('Expected 24 kHz WAVs'); end
n = min([length(x),length(d),3*24000]);
x = x(1:n); d = d(1:n);
s = readq(shat_hex); h = readq(ir_hex);
if length(s) ~= 750 || length(h) ~= 750, error('Expected 750 taps'); end
y = -filter(h,1,x);
e = d + filter(s,1,y);
% Exclude FIR startup so results describe settled processing.
idx = 24001:n;
base = sqrt(mean((d(idx)-mean(d(idx))).^2));
result = sqrt(mean((e(idx)-mean(e(idx))).^2));
fprintf('Model-only error AC RMS: off %.5f, fixed FIR %.5f, reduction %.2f dB\n', ...
    base,result,20*log10(base/max(result,eps)));
end

function q = readq(path)
fid=fopen(path,'r'); if fid<0, error('Cannot open %s',path); end
raw=textscan(fid,'%s'); fclose(fid); q=zeros(numel(raw{1}),1);
for k=1:numel(q)
    v=hex2dec(raw{1}{k}); if v>=2^23, v=v-2^24; end
    q(k)=v/2^23;
end
end
