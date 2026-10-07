function report=prepare_300hz_matlab_shat(calibration_dir)
% 300 Hz-only phase-preserving reduction; not a broadband 72 ms path model.
root=fileparts(fileparts(mfilename('fullpath')));fs=24000;f=300;Q=8388608;
source=fullfile(root,'lab','results','2026-10-02_153250_identification_record','matlab_identification');
cal=zeros(750,3);Hcal=zeros(3,1);physical=zeros(4000,3);
for k=1:3
 cal(:,k)=double(load_shat_hex(fullfile(calibration_dir,sprintf('line_%d.hex',k))))/Q;
 Hcal(k)=sum(cal(:,k).*exp(-2i*pi*f/fs*(0:749)'));
 a=load(fullfile(source,sprintf('delayed_run_%d.mat',k)));
 h=[zeros(a.offset,1);a.h];physical(1:numel(h),k)=h;
end
phase_range=max(abs(angle(Hcal./Hcal.')))*180/pi;
report=struct('frequency_hz',f,'calibration_gain',abs(Hcal),'calibration_phase_deg',angle(Hcal)*180/pi,...
 'calibration_gain_range_db',20*log10(max(abs(Hcal))/min(abs(Hcal))),...
 'calibration_phase_range_deg',max(phase_range));
assert(report.calibration_gain_range_db<2 && report.calibration_phase_range_deg<15,'Electrical calibration is not repeatable; refuse candidate');
full_path=conv(mean(physical,2),mean(cal,2));
% At 300 Hz the sampled period is exactly 80 samples. Folding preserves its
% complex response while fitting hardware's 750 taps; broadband delay is lost.
folded=zeros(750,1);for k=1:numel(full_path),ix=mod(k-1,80)+1;folded(ix)=folded(ix)+full_path(k);end
q=round(folded*Q);assert(all(q>=-Q & q<Q),'Folded coefficients clip');
H=sum(full_path.*exp(-2i*pi*f/fs*(0:numel(full_path)-1)'));Hq=sum(q/Q.*exp(-2i*pi*f/fs*(0:749)'));
report.full_path_gain=abs(H);report.full_path_phase_deg=angle(H)*180/pi;
report.quantized_gain=abs(Hq);report.quantized_phase_deg=angle(Hq)*180/pi;
report.scope='300 Hz steady tone only. Composite MATLAB electrical-to-error model and measured hardware digital-to-electrical calibration. Not valid broadband delay compensation.';
fid=fopen(fullfile(calibration_dir,'candidate_300hz_shat.hex'),'w');fprintf(fid,'%06x\n',mod(q,2^24));fclose(fid);
save(fullfile(calibration_dir,'candidate_model.mat'),'full_path','folded','q','report');
fid=fopen(fullfile(calibration_dir,'candidate_report.json'),'w');fwrite(fid,jsonencode(report,PrettyPrint=true));fclose(fid);disp(report);
end
