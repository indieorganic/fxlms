function compare_reference_only_baseline(outdir)
% Same raw data, plant, one-frame schedule and scoring windows for both cores.
root=fileparts(fileparts(mfilename('fullpath')));
if nargin==0,outdir=fullfile(root,'lab/results/2026-11-12_reference_only_fir');end
addpath(outdir);src=fullfile(root,'lab/results/2026-11-12_moved_reference_noise');
mex('-R2018a','-O',fullfile(root,'matlab/fxlms_wave_mex.c'),'-outdir',outdir);
M=load(fullfile(outdir,'design.mat'));fs=M.fs;
[x,f]=audioread(fullfile(src,'validation_off_left.wav'));[d,g]=audioread(fullfile(src,'validation_off_right.wav'));assert(f==fs&&g==fs);
x=x(4*fs+1:28*fs);d=d(4*fs+1:28*fs);
v=hex2dec(strtrim(splitlines(strtrim(fileread(fullfile(src,'capture_shat.hex'))))));v(v>=2^23)=v(v>=2^23)-2^24;
[~,u,e,~,st]=fxlms_wave_mex(x,d,v,M.Sphys,M.F,-65536,65536,1);
assert(~any(st),'Existing FxLMS baseline failed modeled guard/clip/limiter');
[b,a]=butter(3,[180 1000]/(fs/2));db=filtfilt(b,a,d);fb=filtfilt(b,a,M.e);eb=filtfilt(b,a,e);
rows=[];
for last=[false true]
 i=2*fs+1:numel(d);label='seconds2_to24';if last,i=numel(d)-6*fs+1:numel(d)-24;label='final6seconds_minus24samples';end
 rows=[rows struct('window',label,'fixed_fir_overall_db',20*log10(std(d(i))/std(M.e(i))),'fixed_fir_band_db',20*log10(std(db(i))/std(fb(i))),'fxlms_overall_db',20*log10(std(d(i))/std(e(i))),'fxlms_band_db',20*log10(std(db(i))/std(eb(i))))]; %#ok<AGROW>
end
r=struct('scope','Simulation only; identical validation raw inputs, measured plant and score windows. Fixed FIR pretrained offline; FxLMS begins with zero adaptive weights. FxLMS gains0.5/0.5,-1/128 and mu280/Q23; fixed FIR uses exported raw-to-DAC coefficients.','rows',rows,'fxlms_peak_dac',max(abs(u)),'fxlms_stats',st);
fid=fopen(fullfile(outdir,'matched_baseline.json'),'w');fprintf(fid,'%s\n',jsonencode(r,PrettyPrint=true));fclose(fid);disp(r.rows);
end
