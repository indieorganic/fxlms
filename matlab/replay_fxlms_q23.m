function report=replay_fxlms_q23(shat_file,transaction_file,output_file,max_samples)
% Bit-accurate existing KR260 FxLMS arithmetic; no floating-point multiplies.
% Input columns: sequence, accepted x, accepted error, board y, latency.
% The plant is already present in recorded error; do not filter it again.
if nargin<4,max_samples=inf;end
v=hex2dec(strtrim(splitlines(strtrim(fileread(shat_file)))));v(v>=2^23)=v(v>=2^23)-2^24;assert(numel(v)==750);s=int64(v);
a=readmatrix(transaction_file,FileType='text');N=min(size(a,1),max_samples);assert(N>0&&all(a(1:N,1)==(1:N)'));
w=zeros(1050,1,'int64');x=w;f=w;mismatch=0;nonzero=0;first=0;
for n=1:N
 x=[int64(a(n,2));x(1:end-1)];
 % Sum int64 explicitly (MATLAB sum defaults to double for integer input).
 y=sat(sum(mul(w,x),'native'));xf=sat(sum(mul(s,x(1:750)),'native'));f=[xf;f(1:end-1)];
 w=sat(w+mul(int64(280),mul(int64(a(n,3)),f)));
 if y~=int64(a(n,4)),mismatch=mismatch+1;if first==0,first=n;end;end
 nonzero=nonzero+(y~=0);
end
report=struct('samples',N,'mismatches',mismatch,'first_mismatch',first,'nonzero_outputs',nonzero,'arithmetic','Q1.23 per-product saturation and arithmetic right shifts; int64 accumulators','scope','existing fixed-step FxLMS core; no output stage or controller scheduling model');
fid=fopen(output_file,'w');assert(fid>=0);fprintf(fid,'%s\n',jsonencode(report,PrettyPrint=true));fclose(fid);assert(mismatch==0,'Recorded replay differs at sample %d',first);fprintf('MATLAB_Q23_REPLAY_PASS samples=%d nonzero=%d\n',N,nonzero);
end
function y=sat(x),y=max(int64(-8388608),min(int64(8388607),x));end
function y=mul(a,b),y=sat(bitshift(a.*b,-23));end
