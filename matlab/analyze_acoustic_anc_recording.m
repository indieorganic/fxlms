function report = analyze_acoustic_anc_recording(capture_dir)
% Analyze a real live-record trial with the existing Q1.23 MATLAB model.
% The physical plant is assumed equal to identified shat (including ID gain).
% This is a sign-consistency experiment, not a bit-exact hardware comparison:
% DAC samples and an independently measured acoustic plant were not captured.
if nargin<1
 capture_dir=fullfile(fileparts(fileparts(mfilename('fullpath'))),'lab','results','2026-09-30_142723_300hz_acoustic_anc_lower');
end
addpath(fileparts(mfilename('fullpath')));
out=fullfile(capture_dir,'matlab_analysis');if ~exist(out,'dir'),mkdir(out);end
diary(fullfile(out,'analysis.log'));cleanup=onCleanup(@() diary('off'));
Q=8388608;fs=24000;
[x,fx]=load_wav_q23(fullfile(capture_dir,'ref_mic.wav'));
[e,fe]=load_wav_q23(fullfile(capture_dir,'err_mic.wav'));
sh=load_shat_hex(fullfile(capture_dir,'shat.hex'));
assert(fx==fs && fe==fs && numel(x)==numel(e) && numel(sh)==750);
[a,fa]=audioread(fullfile(capture_dir,'err_mic.wav'));
assert(fa==fs && max(abs(a-double(e)/Q))==0,'WAV loader cross-check failed');
meta=jsondecode(fileread(fullfile(capture_dir,'summary.json')));
first=meta.markers.anc_first_frame;last=meta.markers.anc_last_frame;
assert(first>2*fs && last+2*fs<numel(x));
pre=(first-2*fs:first-fs-1)+1;late=(last-2*fs:last-fs-1)+1;post=(last+fs:last+2*fs-1)+1;
report=struct('capture',capture_dir,'sample_rate',fs,'model_assumption','Identified shat equals the effective physical plant, including output/input gains; one sample causal delay. No independently measured plant or DAC capture.');
report.reference_clipped=nnz(x==-Q | x==Q-1);report.error_clipped=nnz(e==-Q | e==Q-1);
report.measured_tone_amplitudes=arrayfun(@(k) 0,1:3);
windows={pre,late,post};
for k=1:3
 report.measured_tone_amplitudes(k)=abs(phasor(double(e(windows{k}))/Q,fs));
 report.measured_rms(k)=sqrt(mean((double(e(windows{k}))/Q).^2));
 report.reference_tone_amplitudes(k)=abs(phasor(double(x(windows{k}))/Q,fs));
end
report.measured_tone_change_db=20*log10(report.measured_tone_amplitudes(2)/report.measured_tone_amplitudes(1));
report.measured_rms_change_db=20*log10(report.measured_rms(2)/report.measured_rms(1));
H=sum(double(sh)/Q.*exp(-1i*2*pi*300/fs*(0:numel(sh)-1)'));
report.shat_300hz_gain=abs(H);report.shat_300hz_phase_deg=angle(H)*180/pi;
[~,tap]=max(abs(sh));report.shat_peak_tap_zero_based=tap-1;
report.shat_nonzero_taps=nnz(sh);report.shat_saturated_taps=nnz(sh==-Q | sh==Q-1);
P=phasor(double(e(pre))/Q,fs)/phasor(double(x(pre))/Q,fs);
report.baseline_primary_gain=abs(P);report.baseline_primary_phase_deg=angle(P)*180/pi;
% Narrowband baseline transfer: a quarter-period delayed x has phase -pi/2.
% This removes the ANC contribution from the disturbance estimate, rather
% than incorrectly feeding measured ANC-on error as independent disturbance.
xd=double(x)/Q; xquarter=[zeros(20,1);xd(1:end-20)];
dest=real(P)*xd-imag(P)*xquarter;
sel=(first+1):(first+20*fs);assert(sel(end)<=last+1);
xx=x(sel);ee=e(sel);dd=sat(int64(floor(dest(sel)*Q)));
fprintf('Measured error tone change: %+0.3f dB; RMS change: %+0.3f dB\n',report.measured_tone_change_db,report.measured_rms_change_db);
fprintf('Clipped samples ref/error: %d/%d; shat H300=%g angle=%g deg\n',report.reference_clipped,report.error_clipped,abs(H),angle(H)*180/pi);
fprintf('Running 20 s closed-loop models with the existing phase5_live_reference...\n');
tic;
% Existing model: e=d-S*y and positive coefficient update. shat already
% contains the output gain used during identification; do not apply it twice.
negative=phase5_live_reference(xx,sh,sh,1,dd,1050);
fprintf('Subtract-response model finished in %.1f s\n',toc);
positive=phase5_live_reference(xx,sh,-sh,1,dd,1050);
fprintf('Add-response model finished in %.1f s\n',toc);
report.subtract_response=metrics(negative,dd,fs,Q);
report.add_response=metrics(positive,dd,fs,Q);
fprintf('Replaying measured x and measured error through the adaptive controller...\n');
y_replay=replay(xx,ee,sh);z_replay=filter(double(sh)/Q,1,[0;double(y_replay(1:end-1))/Q]);
report.replay_output_clipped_samples=nnz(y_replay==-Q | y_replay==Q-1);
report.replay_output_peak_fraction=max(abs(double(y_replay)))/Q;
report=acoustic_anc_model_metrics(report,dd,ee,z_replay,fs,Q);
report.replay_note='Controller output reconstructed from ADC inputs; not measured DAC output. Initial sample/latency and physical plant are uncertain.';
N=numel(xx);t=(0:N-1)'/fs;
[tx,reftrace]=trace300(x,fs,Q);[~,errtrace]=trace300(e,fs,Q);
[tm,plus]=trace300(positive.e,fs,Q);[~,minus]=trace300(negative.e,fs,Q);
fig=figure('Visible','off','Position',[100 100 1100 900]);
subplot(3,1,1);plot(tx,20*log10(max(errtrace,1e-10)),tx,20*log10(max(reftrace,1e-10)));xline(first/fs,'--');xline((last+1)/fs,'--');grid on;ylabel('300 Hz amplitude (dBFS)');legend('Error mic','Reference mic','Location','best');title('Recorded acoustic trial: dashed lines mark ANC on/off');
subplot(3,1,2);plot(tm,20*log10(max(plus,1e-10)),tm,20*log10(max(minus,1e-10)));grid on;ylabel('300 Hz amplitude (dBFS)');legend('Model: e=d+S*y','Model: e=d-S*y','Location','best');title('Sign comparison using the identified effective path (assumed plant)');
subplot(3,1,3);plot((0:749)/fs*1000,double(sh)/Q);grid on;xlabel('Time (ms)');ylabel('shat coefficient');title('Measured secondary-path estimate');
exportgraphics(fig,fullfile(out,'anc_model_comparison.png'),'Resolution',150);close(fig);
save(fullfile(out,'analysis.mat'),'report','negative','positive','y_replay','z_replay','xx','ee','dd','sh','t');
fid=fopen(fullfile(out,'report.json'),'w');fwrite(fid,jsonencode(report,PrettyPrint=true));fclose(fid);
disp(report);disp(report.subtract_response);disp(report.add_response);fprintf('ANALYSIS_COMPLETE %s\n',out);
end
function y=sat(x),y=max(int64(-8388608),min(int64(8388607),x));end
function y=mul(a,b),y=sat(bitshift(int64(a).*int64(b),-23));end
function c=phasor(x,fs)
n=(0:numel(x)-1)';ab=[cos(2*pi*300*n/fs),sin(2*pi*300*n/fs),ones(size(n))]\x;c=ab(1)-1i*ab(2);
end
function m=metrics(r,d,fs,Q)
idx=(numel(d)-2*fs+1):(numel(d)-fs);a=abs(phasor(double(r.e(idx))/Q,fs));b=abs(phasor(double(d(idx))/Q,fs));
m=struct('late_error_tone_amplitude',a,'late_disturbance_tone_amplitude',b,'tone_change_db',20*log10(max(a,1e-15)/max(b,1e-15)),'error_clipped_samples',nnz(r.e==-Q | r.e==Q-1),'controller_output_clipped_samples',nnz(r.y==-Q | r.y==Q-1));
end
function [t,a]=trace300(v,fs,Q)
B=fs/2;K=floor(numel(v)/B);a=zeros(K,1);t=((0:K-1)'+.5)*B/fs;
for k=1:K,a(k)=abs(phasor(double(v((k-1)*B+1:k*B))/Q,fs));end
end
function y=replay(x,e,sh)
C=1050;L=numel(sh);xh=zeros(C,1,'int64');fh=xh;w=xh;y=zeros(size(x),'int64');
for n=1:numel(x)
 xh=[x(n);xh(1:end-1)];y(n)=sat(sum(mul(w,xh),'native'));
 fh=[sat(sum(mul(sh,xh(1:L)),'native'));fh(1:end-1)];w=sat(w+mul(int64(280),mul(e(n),fh)));
end
end
