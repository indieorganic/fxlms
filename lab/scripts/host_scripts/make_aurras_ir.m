function make_aurras_ir(ref_wav, err_wav, shat_hex, out_hex, delay_samples)
% Estimate Aurras's fixed feed-forward FIR from an ANC-off capture.
% Output is the positive Q1.23 filter H=P/S; the FPGA negates its output.
% Example: make_aurras_ir('off_left.wav','off_right.wav', ...
%                         'id_shat.hex','aurras_ir.hex',8)
if nargin < 5, delay_samples = 0; end
if delay_samples < 0 || delay_samples >= 750 || fix(delay_samples) ~= delay_samples
    error('delay_samples must be an integer in 0..749');
end
[x, fsx] = audioread(ref_wav);
[d, fsd] = audioread(err_wav);
if fsx ~= 24000 || fsd ~= 24000 || size(x,2) ~= 1 || size(d,2) ~= 1
    error('Both WAVs must be 24 kHz mono raw reference/error channels');
end
n = min([length(x), length(d), 3*24000]); % first 3 s: ANC-off baseline in live-record
x = x(1:n) - mean(x(1:n));
d = d(1:n) - mean(d(1:n));
if n < 32768, error('Need at least 32768 ANC-off frames'); end
fid = fopen(shat_hex,'r');
if fid < 0, error('Cannot open shat file'); end
shex = textscan(fid,'%s'); fclose(fid);
if numel(shex{1}) ~= 750, error('SHAT file must contain 750 hex taps'); end
s = zeros(750,1);
for k=1:750
    v = hex2dec(shex{1}{k});
    if v >= 2^23, v = v - 2^24; end
    s(k) = v / 2^23;
end
N = 4096; hop = N/2;
w = 0.5 - 0.5*cos(2*pi*(0:N-1)'/N);
Sxx = zeros(N,1); Sxd = zeros(N,1); blocks = 0;
for first = 1:hop:(n-N+1)
    X = fft(x(first:first+N-1).*w);
    D = fft(d(first:first+N-1).*w);
    Sxx = Sxx + abs(X).^2;
    Sxd = Sxd + conj(X).*D;
    blocks = blocks + 1;
end
P = Sxd ./ (Sxx + max(Sxx)*1e-5);
S = fft(s,N);
% Tikhonov floor avoids exploding where the speaker path has a null.
H = P .* conj(S) ./ (abs(S).^2 + max(abs(S).^2)*1e-2);
H = H .* exp(-1i*2*pi*(0:N-1)'*delay_samples/N);
hfull = real(ifft(H));
h = hfull(1:750);
lost = sum(hfull(751:end).^2) / max(sum(hfull.^2),eps);
fprintf('Unused circular impulse energy: %.1f%%; peak tap: %.4f\n',100*lost,max(abs(h)));
if max(abs(h)) >= 1, error('IR exceeds Q1.23 range; revisit gains/path estimate'); end
q = round(h*2^23);
fid = fopen(out_hex,'w');
if fid < 0, error('Cannot create output file'); end
for k=1:750, fprintf(fid,'%06x\n',mod(q(k),2^24)); end
fclose(fid);
end
