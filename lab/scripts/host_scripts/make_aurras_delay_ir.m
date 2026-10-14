function make_aurras_delay_ir(out_hex, delay_samples, gain)
% Aurras's unconvolved core mode: inverted, delayed reference.
% Example: make_aurras_delay_ir('delay_ir.hex',12,0.1)
if delay_samples < 0 || delay_samples >= 750 || fix(delay_samples) ~= delay_samples
    error('delay_samples must be an integer in 0..749');
end
if ~isfinite(gain) || gain < 0 || gain >= 1
    error('gain must be in [0,1)');
end
q=zeros(750,1); q(delay_samples+1)=round(gain*2^23);
if any(~isfinite(q) | q < -2^23 | q > 2^23-1), error('Rounded Q1.23 tap out of range'); end
fid=fopen(out_hex,'w'); if fid<0, error('Cannot create output'); end
for k=1:750, fprintf(fid,'%06x\n',mod(q(k),2^24)); end
fclose(fid);
end
