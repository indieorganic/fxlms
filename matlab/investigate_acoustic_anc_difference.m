function report=investigate_acoustic_anc_difference(capture_dir)
% Export actual-input MATLAB predictions for independent RTL replay and
% quantify the effective acoustic response required by the measured error.
a=load(fullfile(capture_dir,'matlab_analysis','analysis.mat'));
out=fullfile(capture_dir,'difference_investigation');if ~exist(out,'dir'),mkdir(out);end
fs=24000;Q=8388608;meta=jsondecode(fileread(fullfile(capture_dir,'summary.json')));
f=a.report.fitted_baseline_frequency_hz;N=numel(a.xx);
fid=fopen(fullfile(out,'replay_vectors.bin'),'wb');fwrite(fid,int32([a.xx,a.ee,a.y])','int32');fclose(fid);
fid=fopen(fullfile(out,'shat.bin'),'wb');fwrite(fid,int32(a.sh),'int32');fclose(fid);
% Compare the steady window used in the prior report, with globally aligned
% phasors so the acoustic ratio retains its phase.
first=meta.markers.anc_first_frame;last=meta.markers.anc_last_frame;
idx=(last-2*fs:last-fs-1)+1-first;
ydel=[0;double(a.y(1:end-1))/Q];
z=filter(double(a.sh)/Q,1,ydel);
required=double(a.dd-a.ee)/Q;
H=sum(double(a.sh)/Q.*exp(-1i*2*pi*f/fs*(0:numel(a.sh)-1)'));
ratio=tone(required(idx),fs,f)/tone(z(idx),fs,f);
report=struct('frequency_hz',f,'shat_gain',abs(H),'shat_phase_deg',angle(H)*180/pi, ...
 'required_path_relative_to_shat_gain',abs(ratio),'required_path_relative_to_shat_phase_deg',angle(ratio)*180/pi, ...
 'required_effective_path_gain',abs(ratio*H),'required_effective_path_phase_deg',angle(ratio*H)*180/pi);
report.note='Inferred response assumes replayed DAC command is the board command and baseline-derived primary disturbance remains valid. It is not an independent plant measurement.';
% Test whether a few samples of assumed extra delay can explain the replay
% discrepancy without changing the measured identification coefficients.
delays=0:8;
me=tone(double(a.ee(idx))/Q,fs,f);
for k=1:numel(delays)
 delay=delays(k);v=[zeros(delay,1);double(a.y(1:end-delay))/Q];
 pred=double(a.dd)/Q-filter(double(a.sh)/Q,1,v);
 c=tone(pred(idx),fs,f);
 report.delay_sweep(k)=struct('delay_samples',delay,'magnitude_error_db',20*log10(abs(c)/abs(me)),'phase_error_deg',angle(c/me)*180/pi);
end
% Same transfer ratio at half-second windows throughout adaptation.
B=fs/2;K=floor(N/B);
for k=1:K
 idx=(k-1)*B+(1:B);zph=tone(z(idx),fs,f);req=tone(required(idx),fs,f);
 report.path_ratio_over_time(k)=struct('anc_time_s',(k-.5)*B/fs,'gain',abs(req/zph),'phase_deg',angle(req/zph)*180/pi);
end
fid=fopen(fullfile(out,'path_comparison.json'),'w');fwrite(fid,jsonencode(report,PrettyPrint=true));fclose(fid);
disp(report);fprintf('REPLAY_EXPORT_COMPLETE samples=%d\n',N);
end
function c=tone(v,fs,f)
n=(0:numel(v)-1)';b=[cos(2*pi*f/fs*n),sin(2*pi*f/fs*n),ones(size(n))]\v;c=b(1)-1i*b(2);
end
