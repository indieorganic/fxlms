function report = analyze_acoustic_anc_trial(capture_dir)
% Gain-aware recorded-input replay and assumed-plant closed-loop comparison.
% Not bit-exact board verification: DAC samples and independent plant absent.
root=fileparts(mfilename('fullpath'));addpath(root);
meta=jsondecode(fileread(fullfile(capture_dir,'summary.json')));
out=fullfile(capture_dir,'matlab_analysis');if ~exist(out,'dir'),mkdir(out);end
diary(fullfile(out,'analysis.log'));cleanup=onCleanup(@() diary('off'));
Q=8388608;[x,fs]=load_wav_q23(fullfile(capture_dir,'ref_mic.wav'));
[e,fe]=load_wav_q23(fullfile(capture_dir,'err_mic.wav'));sh=load_shat_hex(fullfile(capture_dir,'shat.hex'));
assert(fs==fe && numel(x)==numel(e) && numel(sh)==750);
[a,fa]=audioread(fullfile(capture_dir,'err_mic.wav'));assert(fa==fs && isequal(a,double(e)/Q));
first=meta.markers.anc_first_frame;last=meta.markers.anc_last_frame;
sel=(first:last)+1;N=numel(sel);pre=(first-2*fs:first-fs-1)+1;
late=(last-2*fs:last-fs-1)+1;post=(last+fs:last+2*fs-1)+1;
f=meta.host_tone_hz;
% Fit baseline frequency on a fine grid then refine locally; host/ADC clocks differ.
freq_grid=f+(-1:.05:1);scores=arrayfun(@(v) fitres(double(x(pre))/Q,fs,v),freq_grid);
[~,k]=min(scores);fitted=fminbnd(@(v) fitres(double(x(pre))/Q,fs,v),freq_grid(k)-.05,freq_grid(k)+.05);
report=struct('capture',capture_dir,'nominal_frequency_hz',f,'fitted_baseline_frequency_hz',fitted, ...
 'anc_samples',N,'anc_seconds',N/fs,'ref_gain',meta.ref_gain,'err_gain',meta.err_gain, ...
 'output_gain_q23',meta.output_gain_q23,'identification_gain_q23',meta.identification_gain_q23);
report.assumptions='750-tap shat is the effective plant including identification DAC and error input gains. Same input gains during ID/live. One additional sample causal delay; zero controller history at enable. Measured reference may contain speaker feedback. No recorded DAC or independently measured plant; not bit-exact board verification.';
report.raw_error_clipped_samples=nnz(e==-Q | e==Q-1);
report.raw_reference_clipped_samples=nnz(x==-Q | x==Q-1);
windows={pre,late,post};
for k=1:3
 report.measured_tone_amplitude(k)=abs(tone(double(e(windows{k}))/Q,fs,f));
 report.measured_fitted_tone_amplitude(k)=abs(tone(double(e(windows{k}))/Q,fs,fitted));
 report.measured_rms(k)=sqrt(mean((double(e(windows{k}))/Q).^2));
 report.window_error_clipped_samples(k)=nnz(e(windows{k})==-Q | e(windows{k})==Q-1);
end
report.measured_tone_reduction_db=20*log10(report.measured_tone_amplitude(1)/report.measured_tone_amplitude(2));
report.measured_fitted_tone_reduction_db=20*log10(report.measured_fitted_tone_amplitude(1)/report.measured_fitted_tone_amplitude(2));
report.measured_rms_reduction_db=20*log10(report.measured_rms(1)/report.measured_rms(2));
H=sum(double(sh)/Q.*exp(-1i*2*pi*fitted/fs*(0:numel(sh)-1)'));
report.shat_tone_gain=abs(H);report.shat_tone_phase_deg=angle(H)*180/pi;
report.shat_clipped_taps=nnz(sh==-Q | sh==Q-1);
% Input gains are Q16.16 with arithmetic right shift and saturating output.
xx=sat(bitshift(x(sel)*int64(round(meta.ref_gain*65536)),-16));
ee=sat(bitshift(e(sel)*int64(round(meta.err_gain*65536)),-16));
% Fit primary transfer on ANC-off only. Construct narrowband disturbance from
% half-second reference phasors; never treat ANC-on error as disturbance.
P=tone(double(e(pre))/Q,fs,fitted)/tone(double(x(pre))/Q,fs,fitted);
report.primary_tone_gain=abs(P);report.primary_tone_phase_deg=angle(P)*180/pi;
basis=exp(1i*2*pi*fitted/fs*(0:numel(x)-1)');env=zeros(size(basis));B=fs/2;
for a=1:B:numel(x)
 idx=a:min(a+B-1,numel(x));c=tone(double(x(idx))/Q,fs,fitted);
 env(idx)=c*exp(-1i*2*pi*fitted/fs*(a-1));
end
draw=real(P*env(sel).*basis(sel));dd=sat(int64(floor(draw*Q*meta.err_gain)));
ratio=meta.output_gain_q23/meta.identification_gain_q23;
assert(ratio==-1,'This experiment expects reversed, equal-magnitude output gain');
fprintf('Measured reduction: tone %.3f dB, RMS %.3f dB; fitted frequency %.6f Hz\n',report.measured_tone_reduction_db,report.measured_rms_reduction_db,fitted);
fprintf('Running existing Q1.23 phase5_live_reference for %.3f seconds...\n',N/fs);tic;
% e=d-S*y matches reversed DAC. sh already includes positive ID output gain
% and error gain, so neither is applied to the plant a second time.
model=phase5_live_reference(xx,sh,sh,1,dd,1050);
fprintf('Closed-loop model completed after %.1f s\n',toc);
fprintf('Replaying actual scaled ADC x/e through Q1.23 controller...\n');
y=replay(xx,ee,sh,fs);
% Effective sh maps controller command to scaled ADC response at ID gain.
z=filter(double(sh)/Q,1,[0;double(y(1:end-1))/Q]);
pred=double(dd)/Q+ratio*z;
local=late-first;
base=report.measured_fitted_tone_amplitude(1)*meta.err_gain;
report.closed_loop=modelmetrics(double(model.e)/Q,double(model.y)/Q,local,fs,fitted,base);
report.recorded_input_replay=modelmetrics(pred,double(y)/Q,local,fs,fitted,base);
me=tone(double(ee(local))/Q,fs,fitted);pr=tone(pred(local),fs,fitted);
report.replay_tone_magnitude_error_db=20*log10(abs(pr)/abs(me));
report.replay_tone_phase_error_deg=angle(pr/me)*180/pi;
report.replay_note='Replayed controller uses measured error, so is a consistency check, not an independent closed-loop prediction. Floating-point FIR used only for assumed acoustic response.';
report.closed_loop_note='Closed-loop simulation uses narrowband baseline-derived disturbance, not measured ANC-on error. Broadband RMS cannot be predicted from this narrowband plant/disturbance approximation.';
[t,at]=trace(double(e)/Q,fs,fitted);[~,rt]=trace(double(x)/Q,fs,fitted);
[tm,mt]=trace(double(model.e)/Q/meta.err_gain,fs,fitted);[~,pt]=trace(pred/meta.err_gain,fs,fitted);
fig=figure('Visible','off','Position',[100 100 1100 850]);
subplot(3,1,1);plot(t,20*log10(max(at,1e-12)),t,20*log10(max(rt,1e-12)));xline(first/fs,'--');xline((last+1)/fs,'--');grid on;legend('Error mic','Reference mic');ylabel('Tone dBFS');title(sprintf('%g Hz capture: dashed lines mark ANC enable/disable',f));
subplot(3,1,2);plot(t-first/fs,20*log10(max(at,1e-12)),tm,20*log10(max(mt,1e-12)),tm,20*log10(max(pt,1e-12)));xlim([0 N/fs]);grid on;legend('Measured error','Closed-loop model','Recorded-input replay');ylabel('Tone dBFS, raw mic scale');xlabel('Seconds after ANC enable');
subplot(3,1,3);plot((0:749)/fs*1000,double(sh)/Q);grid on;xlabel('Tap time (ms)');ylabel('Q1.23 coefficient');title('Identified effective secondary path');
exportgraphics(fig,fullfile(out,'comparison.png'),'Resolution',150);close(fig);
save(fullfile(out,'analysis.mat'),'report','model','xx','ee','dd','sh','y','pred');
fid=fopen(fullfile(out,'report.json'),'w');fwrite(fid,jsonencode(report,PrettyPrint=true));fclose(fid);
disp(report);disp(report.closed_loop);disp(report.recorded_input_replay);fprintf('ANALYSIS_COMPLETE\n');
end
function v=sat(v),v=max(int64(-8388608),min(int64(8388607),v));end
function v=mul(a,b),v=sat(bitshift(a.*b,-23));end
function [c,res]=tone(v,fs,f)
n=(0:numel(v)-1)';A=[cos(2*pi*f/fs*n),sin(2*pi*f/fs*n),ones(size(n))];b=A\v;c=b(1)-1i*b(2);res=sum((v-A*b).^2);
end
function res=fitres(v,fs,f),[~,res]=tone(v,fs,f);end
function m=modelmetrics(e,y,idx,fs,f,baseline)
a=abs(tone(e(idx),fs,f));m=struct('late_tone_amplitude_scaled',a,'tone_reduction_db',20*log10(baseline/max(a,1e-15)),'controller_peak_fraction',max(abs(y)),'controller_saturated_samples',nnz(y<=-1 | y>=8388607/8388608));
end
function [t,a]=trace(v,fs,f)
B=fs/2;K=floor(numel(v)/B);t=((0:K-1)'+.5)*B/fs;a=zeros(K,1);
for k=1:K,a(k)=abs(tone(v((k-1)*B+1:k*B),fs,f));end
end
function y=replay(x,e,sh,fs)
C=1050;L=numel(sh);xh=zeros(C,1,'int64');fh=xh;w=xh;y=zeros(size(x),'int64');
for n=1:numel(x)
 xh=[x(n);xh(1:end-1)];y(n)=sat(sum(mul(w,xh),'native'));
 fh=[sat(sum(mul(sh,xh(1:L)),'native'));fh(1:end-1)];w=sat(w+mul(int64(280),mul(e(n),fh)));
 if mod(n,fs*3)==0,fprintf('Replayed %d seconds\n',n/fs);end
end
end
