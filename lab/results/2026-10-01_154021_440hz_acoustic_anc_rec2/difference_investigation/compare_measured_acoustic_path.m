function report=compare_measured_acoustic_path(capture_dir)
addpath(fileparts(mfilename('fullpath')));
a=load(fullfile(capture_dir,'matlab_analysis','analysis.mat'));
out=fullfile(capture_dir,'difference_investigation');
p=jsondecode(fileread(fullfile(out,'path_measurement.json')));
f=a.report.fitted_baseline_frequency_hz;fs=24000;Q=8388608;
g=[p.right.on1.tone_amplitude,p.right.on2.tone_amplitude]/p.dac_peak_fraction*.25*.5;
scale=mean(g)/a.report.shat_tone_gain;
plant=int64(floor(double(a.sh)*scale));
fprintf('Independent effective gain range %.6f..%.6f; plant scale %.6f\n',min(g),max(g),scale);
% Keep the controller's ORIGINAL shat: only the simulated physical plant changes.
model=phase5_live_reference(a.xx,a.sh,plant,1,a.dd,1050);
meta=jsondecode(fileread(fullfile(capture_dir,'summary.json')));
first=meta.markers.anc_first_frame;last=meta.markers.anc_last_frame;
idx=(last-2*fs:last-fs-1)+1-first;
base=a.report.measured_fitted_tone_amplitude(1)*meta.err_gain;
z=filter(double(plant)/Q,1,[0;double(a.y(1:end-1))/Q]);pred=double(a.dd)/Q-z;
report=struct('measured_effective_gain_range',g,'plant_scale',scale, ...
 'measured_hardware_reduction_db',a.report.measured_fitted_tone_reduction_db, ...
 'original_model_reduction_db',a.report.closed_loop.tone_reduction_db, ...
 'measured_gain_model_reduction_db',20*log10(base/abs(tone(double(model.e(idx))/Q,fs,f))), ...
 'measured_gain_replay_reduction_db',20*log10(base/abs(tone(pred(idx),fs,f))));
report.controller_shat_unchanged=true;
report.note='Only plant magnitude is scaled from the independent WAV speaker measurement; original shat remains in controller. Phase/delay are still assumed, not measured. Background tone and playback underflow flag limit path-measurement precision.';
report.model_controller_peak=max(abs(double(model.y)))/Q;
report.model_controller_clipped=nnz(model.y==-Q | model.y==Q-1);
fid=fopen(fullfile(out,'corrected_plant_comparison.json'),'w');fwrite(fid,jsonencode(report,PrettyPrint=true));fclose(fid);
save(fullfile(out,'corrected_plant.mat'),'model','plant','pred','report');
B=fs/2;N=numel(a.xx);K=floor(N/B);t=((0:K-1)'+.5)*B/fs;tr=zeros(K,3);
for k=1:K
 j=(k-1)*B+(1:B);tr(k,:)=[abs(tone(double(a.ee(j))/Q,fs,f)),abs(tone(double(model.e(j))/Q,fs,f)),abs(tone(pred(j),fs,f))];
end
fig=figure('Visible','off');plot(t,20*log10(tr/meta.err_gain));grid on;
xlabel('Seconds after ANC enable');ylabel('Error tone amplitude (dBFS, raw ADC scale)');
legend('Hardware','Model with measured plant gain','Recorded-input replay with measured plant gain','Location','best');
title('440 Hz: original controller shat, independently measured plant gain');
exportgraphics(fig,fullfile(out,'measured_gain_comparison.png'),'Resolution',150);close(fig);
disp(report);fprintf('MEASURED_PLANT_COMPARISON_COMPLETE\n');
end
function c=tone(v,fs,f)
n=(0:numel(v)-1)';b=[cos(2*pi*f/fs*n),sin(2*pi*f/fs*n),ones(size(n))]\v;c=b(1)-1i*b(2);
end
