function run_calibrated_anc()
P=fileparts(mfilename('fullpath'));root=fileparts(fileparts(fileparts(P)));C=fullfile(root,'lab/results/2026-11-11_replaced_setup_path_calibration');fs=24000;M=load(fullfile(C,'primary_model.mat'));
S=readhex(fullfile(C,'error_repeat_shat.hex'))/.015625;F=readhex(fullfile(C,'reference_shat.hex'))/.015625;
Sa=readhex(fullfile(C,'error_shat.hex'))/.015625;Fa=readhex(fullfile(C,'reference_repeat_shat.hex'))/.015625;
% Models retain input gain0.5 and are normalized to physical DAC command.
S=[0;S];F=[0;F];Sa=[0;Sa];Fa=[0;Fa];
[x,d]=pair(C,'train',fs);cfg=struct('name','fixed_step_fxlms','mu',280/2^23,'normalized',false,'leak',0,'gain',.015625,'feedback_compensation',0);
mus=[.001,.01,.05];for k=1:3,cfg(k+1)=struct('name',sprintf('normalized_fxlms_mu_%g',mus(k)),'mu',0,'normalized',true,'leak',1e-7,'gain',.015625,'feedback_compensation',0);end
mus=[.001,.01,.05];mus=[.001,.01,.05];for k=1:3,cfg(k+1).mu=mus(k);end
training=[];best=-inf;chosen=2;
for k=1:4
 z=simulate(x,d,S,F,S,F,cfg(k),fs);if k==1,training=z;else,training(k)=z;end
 fprintf('TRAIN %s overall%.3f band%.3f limit%.5f trip%d\n',z.algorithm,z.overall_db,z.band_db,z.limited_fraction,z.tripped);
 if k>1 && ~z.tripped && z.limited_fraction<.001 && z.band_db>best,best=z.band_db;chosen=k;end
end
results=[];j=0;
for label={'validation','repeat'}
 [x,d]=pair(C,label{1},fs);
 for k=[1,chosen]
  [z,e,u]=simulate(x,d,S,F,S,F,cfg(k),fs);z.dataset=label{1};j=j+1;if j==1,results=z;else,results(j)=z;end
  if strcmp(label{1},'validation')&&k==chosen,save(fullfile(P,'validation_timeseries.mat'),'x','d','e','u','fs');end
  fprintf('TEST %s %s overall%.3f band%.3f trip%d\n',label{1},z.algorithm,z.overall_db,z.band_db,z.tripped);
 end
end
[x,d]=pair(C,'validation',fs);dm=filter(M.h,1,x);z=simulate(x,dm,S,F,S,F,cfg(chosen),fs);z.dataset='primary_model_only_optimistic';results(end+1)=z;
% Keep controller model fixed while changing true plant/feedback to independently identified repeats.
sens=[];tags={'alternate_secondary','alternate_feedback','both_alternate','feedback_absent','extra_delay_4','extra_delay_24'};
for k=1:numel(tags)
 st=S;ft=F;sm=S;fm=F;
 if k==1||k==3,st=Sa;end
 if k==2||k==3,ft=Fa;end
 if k==4,ft=zeros(size(F));end
 if k>=5,del=[4,24];n=del(k-4);st=[zeros(n,1);st];ft=[zeros(n,1);ft];sm=[sm;zeros(n,1)];fm=[fm;zeros(n,1)];end
 z=simulate(x,d,sm,fm,st,ft,cfg(chosen),fs);z.scenario=tags{k};if k==1,sens=z;else,sens(k)=z;end
 fprintf('SENS %s overall%.3f band%.3f trip%d\n',tags{k},z.overall_db,z.band_db,z.tripped);
end
% Sign and no-adaptation checks on a known plant; independent from measured data.
t=(0:4*fs-1)'/fs;xx=.01*sin(2*pi*300*t);off=cfg(1);off.mu=0;z=simulate(xx,xx,[0;1],[0;0],[0;1],[0;0],off,fs);assert(abs(z.overall_db)<1e-10&&z.peak_dac==0);
test=cfg(chosen);test.mu=.01;z=simulate(xx,xx,[0;1],[0;0],[0;1],[0;0],test,fs);assert(z.band_db>3&&~z.tripped&&z.peak_dac<=58982/2^23);
r=struct('sample_rate',fs,'controller_taps',1050,'simulation_seconds',24,'score_final_seconds',6,'input_gains',[.5 .5],'output_gain_magnitude',.015625,'dac_bound',58982/2^23,'added_command_delay_samples',1,'primary_validation_r2',M.report.validation.r2,'selected_configuration',cfg(chosen),'selection_metric','training final-six-second 180-1000Hz reduction with no trip and <0.1% limiting','training',training,'validation',results,'sensitivity',sens,'bit_exact_hardware_model',false,'simulation_peak_stop_definition','tripped means nonfinite error or scaled error peak above0.45; hardware growth/ADC guards are not modeled','output_limit_definition','physical DAC command is clamped at58982/Q23; limited_fraction counts attempted exceedances, not live hardware acceptance','eligible_training_candidate',isfinite(best),'absolute_delay_verified',false,'feedback_model_confidence','Provisional; repeated models differ substantially','test_checks','zero-adaptation identity; known-plant sign/convergence; output bound');
fid=fopen(fullfile(P,'report.json'),'w');fprintf(fid,'%s\n',jsonencode(r,PrettyPrint=true));fclose(fid);writetable(struct2table(results),fullfile(P,'results.csv'));save(fullfile(P,'models_and_results.mat'),'S','F','Sa','Fa','cfg','r');
A=load(fullfile(P,'validation_timeseries.mat'));fig=figure('Visible','off','Position',[10 10 1200 700]);subplot(2,2,1);block=fs/4;dd=std(reshape(A.d,block,[]));ee=std(reshape(A.e,block,[]));plot((1:numel(dd))/4,20*log10(dd), (1:numel(ee))/4,20*log10(ee));legend('ANC off','Modeled ANC');ylabel('RMS dBFS');xlabel('Seconds');grid on;
subplot(2,2,2);ii=numel(A.d)-6*fs+1:numel(A.d);[pd,f]=pwelch(A.d(ii),hann(4096),2048,8192,fs);pe=pwelch(A.e(ii),hann(4096),2048,8192,fs);plot(f,10*log10(pd),f,10*log10(pe));xlim([100 5000]);legend('ANC off','Modeled ANC');xlabel('Hz');ylabel('PSD dBFS/Hz');grid on;
subplot(2,2,3);plot((1:numel(A.u))/fs,A.u);yline(58982/2^23,'r--');yline(-58982/2^23,'r--');xlabel('Seconds');ylabel('Physical DAC FS');grid on;
subplot(2,2,4);bar([[results(1:4).overall_db]' [results(1:4).band_db]']);set(gca,'XTickLabel',{'Validation fixed','Validation normalized','Repeat fixed','Repeat normalized'},'XTickLabelRotation',20);legend('Overall','180–1000Hz');ylabel('Modeled reduction dB');grid on;sgtitle('Current calibration — floating-point simulation only');exportgraphics(fig,fullfile(P,'simulation.png'));close(fig);
end
function h=readhex(p)
v=hex2dec(strtrim(splitlines(strtrim(fileread(p)))));v(v>=2^23)=v(v>=2^23)-2^24;h=v/2^23;assert(numel(h)==750);end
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
