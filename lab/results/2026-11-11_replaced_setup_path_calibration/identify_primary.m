function identify_primary()
p=fileparts(mfilename('fullpath'));fs=24000;
C=jsondecode(fileread(fullfile(p,'capture.json')));assert(C.complete);
[x,d]=pair(p,'train',fs);[xv,dv]=pair(p,'validation',fs);[xr,dr]=pair(p,'repeat',fs);
% Check correlation orientation independently before estimating measured paths.
rng(91);tx=randn(20000,1);td=filter([zeros(7,1);.7;-.2],1,tx);th=fitfir(tx,td,32,1e-6);assert(norm(th(8:9)-[.7;-.2])<.02);
% Internal training/selection split; the separate validation recording is not used for selection.
n=18*fs;lengths=[1,32,128,512];ridges=[1e-5,1e-3,.1];best=inf;k=0;selection=repmat(struct('length',0,'ridge',0,'selection_mse',0),12,1);
for L=lengths
 for ridge=ridges
  h=fitfir(x(1:n),d(1:n),L,ridge);pred=filter(h,1,x(n+1:end));idx=(L+1):numel(pred);m=mean((d(n+idx)-pred(idx)).^2);k=k+1;
  selection(k)=struct('length',L,'ridge',ridge,'selection_mse',m);
  if m<best,best=m;bestL=L;bestR=ridge;end
 end
end
h=fitfir(x,d,bestL,bestR);hv=fitfir(xv,dv,bestL,bestR);hr=fitfir(xr,dr,bestL,bestR);
train=score(x,d,h,fs);validation=score(xv,dv,h,fs);repeat=score(xr,dr,h,fs);
[c,lags]=xcorr(dv,xv,240,'coeff');[~,j]=max(abs(c));lag=lags(j);
win=hann(4096,'periodic');[coh,f]=mscohere(xv,dv,win,2048,8192,fs);[px,~]=pwelch(xv,win,2048,8192,fs);[pd,~]=pwelch(dv,win,2048,8192,fs);[pxd,~]=cpsd(xv,dv,win,2048,8192,fs);H=pxd./max(px,eps);band=f>=100&f<=5000;anc=f>=180&f<=1000;
report=struct('sample_rate',fs,'definition','raw reference microphone x -> raw error microphone d; ANC off','discard_seconds_each_end',1,'selected_length',bestL,'selected_ridge',bestR,'selection',selection,'train',train,'validation',validation,'repeat',repeat,'peak_cross_correlation_lag_samples',lag,'peak_cross_correlation',c(j),'median_coherence_100_5000',median(coh(band)),'median_coherence_180_1000',median(coh(anc)),'repeat_coefficient_relative_difference',norm(h-hr)/norm(h),'validation_refit_relative_difference',norm(h-hv)/norm(h),'host_to_mic_absolute_delays_measured',false,'microphone_independence_verified',true,'channel_validation_basis','Complementary single-connected microphone checks and subsequent both-connected check on 2026-11-11');
fid=fopen(fullfile(p,'primary_report.json'),'w');fprintf(fid,'%s\n',jsonencode(report,PrettyPrint=true));fclose(fid);
writematrix(h,fullfile(p,'primary_fir.csv'));save(fullfile(p,'primary_model.mat'),'h','fs','report','f','H','coh','xv','dv');
fig=figure('Visible','off','Position',[10 10 1200 800]);subplot(2,2,1);stem((0:numel(h)-1)/fs*1000,h,'.');xlabel('Delay (ms)');title('Causal primary FIR');grid on;
subplot(2,2,2);plot(f,20*log10(abs(H)+eps),f,20*log10(abs(freqz(h,1,f,fs))+eps));xlim([100 5000]);legend('Spectral estimate','Causal FIR');ylabel('dB');grid on;
subplot(2,2,3);plot(f,coh);xlim([100 5000]);ylim([0 1.01]);title('Independent recording coherence');grid on;
subplot(2,2,4);pred=filter(h,1,xv);ii=2*fs+(1:2400);plot((ii-1)/fs,dv(ii),(ii-1)/fs,pred(ii));legend('Measured error','Predicted error');title('Held-out prediction');grid on;
exportgraphics(fig,fullfile(p,'primary_model.png'));close(fig);disp(report);
end
function [x,d]=pair(p,label,fs)
[x,a]=audioread(fullfile(p,[label '_left.wav']));[d,b]=audioread(fullfile(p,[label '_right.wav']));assert(a==fs&&b==fs&&numel(x)==numel(d));assert(max(abs(x))<.8&&max(abs(d))<.8);x=x(fs+1:end-fs);d=d(fs+1:end-fs);x=x-mean(x);d=d-mean(d);
end
function h=fitfir(x,d,L,ridge)
r=xcorr(x,L-1,'biased');r=r(L:end);q=xcorr(d,x,L-1,'biased');q=q(L:end);h=(toeplitz(r)+ridge*r(1)*eye(L))\q;
end
function m=score(x,d,h,fs)
y=filter(h,1,x);i=max(fs,numel(h))+1:numel(x);e=d(i)-y(i);m=struct('r2',1-var(e)/var(d(i)),'prediction_snr_db',10*log10(var(d(i))/var(e)),'error_rms',std(e),'measured_rms',std(d(i)),'reference_error_correlation',corr(x(i),d(i)));
[b,a]=butter(3,[100 5000]/(fs/2));db=filtfilt(b,a,d);yb=filtfilt(b,a,y);m.prediction_snr_100_5000_db=20*log10(std(db(i))/std(db(i)-yb(i)));end
