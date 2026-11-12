function design_reference_only_fir(outdir)
% Offline fixed FIR design. Independent validation is never used for selection.
root=fileparts(fileparts(mfilename('fullpath')));
if nargin==0,outdir=fullfile(root,'lab/results/2026-11-12_reference_only_fir');end
if ~isfolder(outdir),mkdir(outdir);end
addpath(outdir);src=fullfile(root,'lab/results/2026-11-12_moved_reference_noise');
mex('-R2018a','-O',fullfile(root,'matlab/reference_only_fir_mex.c'),'-outdir',outdir);
fs=24000;[x,d]=pair(src,'train',fs);[xv,dv]=pair(src,'validation',fs);
P=load(fullfile(src,'measured_paths.mat'));S=[0;P.delay_error(:)];
N=18*fs;hold=(N+1050):numel(x);scoreidx=(2*fs+1):numel(xv);
[b,a]=butter(3,[180 1000]/(fs/2));
q=filter(S,1,x);qb=filter(b,a,q);db=filter(b,a,d);
maxL=1050;rqq=corrpos(q(1:N),q(1:N),maxL)+4*corrpos(qb(1:N),qb(1:N),maxL);
rqy= -corrpos(d(1:N),q(1:N),maxL)-4*corrpos(db(1:N),qb(1:N),maxL);
rxx=corrpos(x(1:N),x(1:N),maxL);
headroom=.0035; tapset=[128 256 512 750 1050]; rows=[];bank={};
for L=tapset
 for effort=[.001 .01 .1 1]
  for ridge=[.0001 .01]
   r=rqq(1:L)+effort*rqq(1)/rxx(1)*rxx(1:L);r(1)=r(1)+ridge*rqq(1);
   w=toeplitz(r)\rqy(1:L);
   u=fftfilt(w,x);
   % Continuous-frequency upper bound: nearest FFT bin plus derivative bound.
   % Both calibration repeats, including factor-two feedback sensitivity, have
   % small-gain margin after scaling. This does not bound unknown physical F.
   fb=max(loopbound(w,P.delay_reference(:)),loopbound(w,P.delay_reference_repeat(:)));
   scale=min([1,headroom/max(abs(u)),.35/max(fb,eps)]);w=w*scale;u=u*scale;
   e=d+filter(S,1,u);m=metrics(d,e,u,hold,fs);
   eligible=m.band_db>.1 && m.overall_db>=0 && m.outband_db>=-.5;
   z=struct('taps',L,'effort',effort,'ridge',ridge,'radial_scale',scale,'feedback_upper_bound',fb*scale,'eligible',eligible,'metrics',m);
   rows=[rows z];bank{end+1}=w; %#ok<AGROW>
   fprintf('CANDIDATE L%d effort%g ridge%g band%.3f overall%.3f peak%.6f eligible%d\n',L,effort,ridge,m.band_db,m.overall_db,m.peak_dac,eligible);
  end
 end
end
eligible=find([rows.eligible]);assert(~isempty(eligible),'No eligible fixed FIR candidate');
scores=arrayfun(@(z)z.metrics.band_db,rows);best=max(scores(eligible));
near=eligible(scores(eligible)>=best-.15);len=[rows(near).taps];short=min(len);near=near(len==short);
[~,k]=max(scores(near));chosen=near(k);w=bank{chosen};L=numel(w);
frac=min(30,floor(log2((2^23-1)/max(abs(w)))));assert(frac>=0);
c=round(w*2^frac);assert(all(c>=-2^23 & c<2^23));
ramp=64;limit=65536;guard=58982;
% Arithmetic and frame-origin checks before accepting acoustic metrics.
[tie,~,~,~]=reference_only_fir_mex([1;3;-1;-3;5;-5]/2^23,zeros(6,1),1,1,65536,100,200,0,0,0);
assert(isequal(tie*2^23,[0;2;0;-2;2;-2]),'Ties-to-even failed');
[raw,~,~,~]=reference_only_fir_mex(xv,zeros(size(xv)),c,frac,ramp,limit,guard,0,0,0);
[scheduled,identity,~,~]=reference_only_fir_mex(xv,dv,c,frac,ramp,limit,guard,0,0,1);
assert(isequal(scheduled,[0;raw(1:end-1)]) && isequal(identity,dv),'Frame schedule/zero plant check');
% Native MATLAB integer oracle: dot products stay int64, no per-product shifts.
K=4096;xx=round(xv(1:K)*2^23);hist=zeros(L,1,'int64');expected=zeros(K,1);rr=0;
for n=1:K
 hist=[int64(xx(n));hist(1:end-1)];acc=sum(hist.*int64(c),'native');rr=min(65536,rr+ramp);
 % The measured-vector magnitudes fit exactly in int64 including ramp.
 assert(abs(double(acc))*rr<2^63);z=round_even_int(acc*int64(rr),frac+16);expected(n)=double(z);
end
assert(isequal(raw(1:K)*2^23,expected),'Native MATLAB integer replay differs');
Sphys=P.delay_error(:);F=P.delay_reference(:);
[ut,et,stt,~]=reference_only_fir_mex(x,d,c,frac,ramp,limit,guard,Sphys,F,1);
training_closed=metrics(d,et,ut,hold,fs);training_closed.stats=stt;
assert(~any(stt([1 2 3 7])) && max(abs(ut))<=headroom,'Selected candidate fails training closed-loop gate');
[u,e,st,xq]=reference_only_fir_mex(xv,dv,c,frac,ramp,limit,guard,Sphys,F,1);
nominal=metrics(dv,e,u,scoreidx,fs);nominal.stats=st;
[uf,ef,~,~]=reference_only_fir_mex(xv,dv,c,frac,ramp,limit,guard,Sphys,zeros(size(F)),1);
nofeedback=metrics(dv,ef,uf,scoreidx,fs);
floatu=fftfilt(w,xv).*min((1:numel(xv))'*ramp,65536)/65536;
floate=dv+filter(S,1,floatu);floatmetrics=metrics(dv,floate,floatu,scoreidx,fs);
% Independent calibrated path repeats and explicit gain/delay/feedback sensitivity.
variants={P.delay_error_repeat(:),P.delay_error_half(:),.9*Sphys,1.1*Sphys,[0;Sphys(1:end-1)],[Sphys(2:end);0],Sphys};
names={'measured_repeat','measured_half_probe','gain_minus10pct','gain_plus10pct','delay_plus1','delay_minus1','feedback_times2'};sensitivity=[];
for k=1:numel(variants)
 ff=F;if k==numel(variants),ff=2*F;end
 [uu,ee,ss,~]=reference_only_fir_mex(xv,dv,c,frac,ramp,limit,guard,variants{k},ff,1);
 z=metrics(dv,ee,uu,scoreidx,fs);z.name=names{k};z.stats=ss;sensitivity=[sensitivity z]; %#ok<AGROW>
end
feedback_bound=loopbound(c/2^frac,F);
assert(max(feedback_bound,loopbound(c/2^frac,P.delay_reference_repeat(:)))<.351,'Quantized feedback margin');
% Frozen design exported even if independent validation fails; manifest gates use.
accepted=nominal.band_db>.1 && nominal.overall_db>=0 && nominal.outband_db>=-.5 && max(abs(u))<=headroom && ~any(st([1 2 3 7]));
assert(all(c>=-8388608 & c<=8388607));
fid=fopen(fullfile(outdir,'coefficients.hex'),'w');fprintf(fid,'%06X\n',mod(c,2^24));fclose(fid);
fid=fopen(fullfile(outdir,'replay.txt'),'w');fprintf(fid,'%d %d\n',[round(xv*2^23),round(raw*2^23)]');fclose(fid);
% Acoustic-feedback input can also be replayed; reference alone determines output.
[replayu,~,~,~]=reference_only_fir_mex(xq/2^23,zeros(size(xq)),c,frac,ramp,limit,guard,0,0,0);
assert(isequal(u,[0;replayu(1:end-1)]),'Closed-loop reference replay mismatch');
save(fullfile(outdir,'design.mat'),'w','c','frac','ramp','limit','guard','fs','u','e','xq','nominal','Sphys','F');
manifest=struct('format','REFERENCE_ONLY_FIR_V1','taps',L,'sample_rate',fs,'sample_q_fraction',23,'coefficient_fraction',frac,'ramp_step_q16',ramp,'limiter_q23',limit,'guard_q23',guard,'input_gain',1,'operating_gain','folded into coefficients','polarity','embedded in signed coefficients; no extra inversion','rounding','nearest ties to even after full dot product and Q16 ramp','external_command_delay_frames',1,'headroom_peak_fs',headroom,'simulation_candidate_accepted',logical(accepted),'hardware_acoustically_accepted',false,'source',src,'coefficient_sha256',sha256(fullfile(outdir,'coefficients.hex')));
report=struct('selection','Training first18 seconds fit, remaining training holdout score; shortest within0.15dB of best eligible; candidate scores use training only','optimization','stationary regularized Toeplitz fit, full-band +4x band residual, output and coefficient penalties; training peak and calibrated feedback bound enforced by radial scaling, not exact constrained optimum','selected_index',chosen,'selected',rows(chosen),'candidates',rows,'training_closed_loop',training_closed,'validation',nominal,'floating_no_feedback',floatmetrics,'quantized_no_feedback',nofeedback,'sensitivity',sensitivity,'feedback_frequency_sufficient_bound',feedback_bound,'checks','half-LSB ties; native MATLAB4096 integer replay; zero plant identity; one-frame DAC schedule; exact closed-loop reference-only replay','limitations','First prototype failed feedback guard on validation; preserved in initial_feedback_rejected. Calibration-derived feedback constraint added, then candidate selection repeated on training only. Validation seed is reused, not an untouched final acceptance set. Measured reference feedback is weak/unreliable; bound covers supplied FIR models only. Simulation acceptance does not authorize deployment.');
writejson(fullfile(outdir,'manifest.json'),manifest);writejson(fullfile(outdir,'model_report.json'),report);
fprintf('SELECTED L%d frac%d validation band%.3f overall%.3f peak%.6f accepted%d\n',L,frac,nominal.band_db,nominal.overall_db,nominal.peak_dac,accepted);
end
function [x,d]=pair(p,name,fs)
[x,f]=audioread(fullfile(p,[name '_off_left.wav']));[d,g]=audioread(fullfile(p,[name '_off_right.wav']));assert(f==fs&&g==fs);
x=x(4*fs+1:28*fs);d=d(4*fs+1:28*fs);
end
function r=corrpos(a,b,L)
n=numel(a);v=xcorr(a,b,L-1,'none')/n;r=v(L:end);
end
function z=metrics(d,e,u,i,fs)
[b,a]=butter(3,[180 1000]/(fs/2));db=filtfilt(b,a,d);eb=filtfilt(b,a,e);
% Complementary residual band is explicitly defined as signal minus bandpass.
z=struct('overall_db',20*log10(std(d(i))/std(e(i))),'band_db',20*log10(std(db(i))/std(eb(i))),'outband_db',20*log10(std(d(i)-db(i))/std(e(i)-eb(i))),'peak_dac',max(abs(u)));
end
function z=round_even_int(v,s)
sg=int64(1);if v<0,sg=int64(-1);v=-v;end
q=bitshift(v,-s);r=v-bitshift(q,s);half=bitshift(int64(1),s-1);
if r>half || (r==half&&bitand(q,int64(1))),q=q+1;end
z=sg*q;
end
function b=loopbound(w,f)
h=conv(w,[0;f]);N=16384;
b=max(abs(fft(h,N)))+pi/N*sum((0:numel(h)-1)'.*abs(h));
end
function writejson(p,r)
f=fopen(p,'w');assert(f>=0);fprintf(f,'%s\n',jsonencode(r,PrettyPrint=true));fclose(f);
end
function h=sha256(p)
f=fopen(p,'rb');v=fread(f,inf,'*uint8');fclose(f);md=java.security.MessageDigest.getInstance('SHA-256');md.update(v);h=lower(reshape(dec2hex(typecast(md.digest(),'uint8'),2)',1,[]));
end
