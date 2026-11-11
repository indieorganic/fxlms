function rerun_measured_model()
P=fileparts(mfilename('fullpath'));C=fullfile(fileparts(P),'2026-11-11_replaced_setup_path_calibration');M=load(fullfile(P,'measured_paths.mat'));fs=24000;
% Measured FIR maps accepted physical DAC commands to raw ADC; retain input gain .5.
S=.5*M.delay_error(:);F=.5*M.delay_reference(:);Sa=.5*M.delay_error_repeat(:);Fa=.5*M.delay_reference_repeat(:);
cfg=struct('name','normalized_fxlms_mu_0.001','mu',.001,'normalized',true,'leak',1e-7,'gain',.015625,'feedback_compensation',0);results=[];
for k=1:4
 label='validation';if k==2,label='repeat';end
 [x,d]=pair(C,label,fs);st=S;ft=F;tag='measured_plant';if k==3,st=Sa;ft=Fa;tag='independent_plant_repeat';end;if k==4,ft=zeros(size(F));tag='no_feedback_sensitivity';end
 z=simulate(x,d,S,F,st,ft,cfg,fs);z.dataset=label;z.scenario=tag;if isempty(results),results=z;else,results(end+1)=z;end
 fprintf('%s %s overall %.3f band %.3f trip %d\n',label,tag,z.overall_db,z.band_db,z.tripped);
end
r=struct('controller','unchanged floating normalized FxLMS from previous simulation; mu frozen at .001','secondary_delay','Full accepted-command-to-ADC FIR; no arbitrary leading zero added','limits','Controller scheduling/quantization not hardware matched; reference feedback has weak identification SNR; these are predictions, not acoustic acceptance','results',results);fid=fopen(fullfile(P,'measured_model_simulation.json'),'w');fprintf(fid,'%s\n',jsonencode(r,PrettyPrint=true));fclose(fid);save(fullfile(P,'updated_simulation_models.mat'),'S','F','Sa','Fa','cfg','r');
end
function [x,d]=pair(C,label,fs)
[x,a]=audioread(fullfile(C,[label '_left.wav']));[d,b]=audioread(fullfile(C,[label '_right.wav']));assert(a==fs&&b==fs);ii=fs+(1:24*fs);x=.5*(x(ii)-mean(x(ii)));d=.5*(d(ii)-mean(d(ii)));end
function [z,e,u]=simulate(x0,d,Sm,Fm,St,Ft,cfg,fs)
L=1050;K=numel(Sm);N=numel(x0);w=zeros(L,1);xh=w;fh=w;uh=zeros(K-1,1);sx=uh;e=zeros(N,1);u=e;limited=0;clamps=0;tripped=false;limit=58982/2^23;
for n=1:N
 x=x0(n)+Ft(2:end)'*uh-cfg.feedback_compensation*(Fm(2:end)'*uh);xh=[x;xh(1:end-1)];xf=cfg.gain*(Sm(2:end)'*sx);sx=[x;sx(1:end-1)];fh=[xf;fh(1:end-1)];
 raw=-cfg.gain*(w'*xh);u(n)=max(-limit,min(limit,raw));e(n)=d(n)+St(2:end)'*uh;uh=[u(n);uh(1:end-1)];limited=limited+(abs(raw)>limit);
 if ~isfinite(e(n))||abs(e(n))>.45,tripped=true;e(n:end)=d(n:end);u(n:end)=0;break;end
 if abs(raw)>limit,w=w*(limit/abs(raw));continue;end
 den=1;if cfg.normalized,den=max(1e-10,fh'*fh);end
 nw=(1-cfg.leak)*w+min(1000,cfg.mu/den)*e(n)*fh;clamps=clamps+nnz(abs(nw)>1);w=max(-1,min(1,nw));
end
i=max(1,N-6*fs+1):N;[b,a]=butter(3,[180 1000]/(fs/2));db=filtfilt(b,a,d);eb=filtfilt(b,a,e);[b,a]=butter(3,[100 5000]/(fs/2));dw=filtfilt(b,a,d);ew=filtfilt(b,a,e);
z=struct('algorithm',cfg.name,'overall_db',20*log10(std(d(i))/max(std(e(i)),eps)),'band_db',20*log10(std(db(i))/max(std(eb(i)),eps)),'wideband_db',20*log10(std(dw(i))/max(std(ew(i)),eps)),'peak_dac',max(abs(u)),'limited_fraction',limited/N,'coefficient_clamps',clamps,'tripped',tripped);
end
