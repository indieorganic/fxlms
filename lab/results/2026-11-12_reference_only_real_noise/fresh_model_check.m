function fresh_model_check()
P=fileparts(mfilename('fullpath'));root=fileparts(fileparts(fileparts(P)));
old=fullfile(fileparts(P),'2026-11-12_reference_only_fir');addpath(old);
M=load(fullfile(old,'design.mat'));N=load(fullfile(fileparts(P),'2026-11-12_reference_only_real_noise_calibration/measured_paths.mat'));
src=fullfile(fileparts(P),'2026-11-12_moved_reference_noise');
[x,fs]=audioread(fullfile(src,'validation_off_left.wav'));[d,~]=audioread(fullfile(src,'validation_off_right.wav'));
x=x(4*fs+1:28*fs);d=d(4*fs+1:28*fs);
if ~isfile(fullfile(old,['reference_only_fir_mex.' mexext])),mex('-R2018a','-O',fullfile(root,'matlab/reference_only_fir_mex.c'),'-outdir',old);end
rows=[];
for scale=[.25 1]
 file='full.hex';if scale==.25,file='quarter.hex';end
 c=hex2dec(strtrim(splitlines(strtrim(fileread(fullfile(P,file))))));c(c>=2^23)=c(c>=2^23)-2^24;
 [u,e,st,~]=reference_only_fir_mex(x,d,c,M.frac,M.ramp,M.limit,M.guard,N.delay_error(:),N.delay_reference(:),1);
 [b,a]=butter(3,[180 1000]/(fs/2));db=filtfilt(b,a,d);eb=filtfilt(b,a,e);i=2*fs+1:numel(x);
 r=struct('coefficient_scale',scale,'overall_db',20*log10(std(d(i))/std(e(i))),'band_db',20*log10(std(db(i))/std(eb(i))),'dac_peak',max(abs(u)),'stats',st);rows=[rows r];
 assert(~any(st([1 2 3 7])) && r.dac_peak<.0035,'Fresh plant model failed bounded-output check');
end
r=struct('scope','Frozen controller, earlier validation input, newly measured secondary/reference feedback; preflight only, not fresh real-noise performance','rows',rows,'secondary_relative_change',norm(N.delay_error(:)-M.Sphys)/norm(M.Sphys));
f=fopen(fullfile(P,'fresh_model_check.json'),'w');fprintf(f,'%s\n',jsonencode(r,PrettyPrint=true));fclose(f);disp(r);
end
