function run_models()
P=fileparts(mfilename('fullpath'));root=fileparts(fileparts(fileparts(P)));addpath(P);addpath(fullfile(root,'matlab'));old=fullfile(fileparts(P),'2026-11-11_five_wave_matlab_fpga');addpath(old);
for label={'train','validation'}
 alignment=jsondecode(fileread(fullfile(P,[label{1} '_analysis/alignment.json'])));
 assert(alignment.usable&&alignment.alignment_applied,'Matched FPGA comparison requires valid reference-only alignment');
end
mex('-R2018a','-O',fullfile(P,'compare_algorithms_mex.c'),'-outdir',P);
if ~isfile(fullfile(old,['fxlms_wave_mex.' mexext])),mex('-R2018a','-O',fullfile(root,'matlab/fxlms_wave_mex.c'),'-outdir',old);end
M=load(fullfile(fileparts(P),'2026-11-11_secondary_delay_validation/measured_paths.mat'));S=M.delay_error(:);F=M.delay_reference(:);fs=24000;
v=hex2dec(strtrim(splitlines(strtrim(fileread(fullfile(P,'capture_shat.hex'))))));v(v>=2^23)=v(v>=2^23)-2^24;
T=load(fullfile(P,'train_analysis/inputs.mat'));T.x0=T.x0(:);T.d0=T.d0(:);
% New Q23 simulator must reproduce the previously validated plant/controller simulator.
N=8192;[e,u,st]=compare_algorithms_mex(T.x0(1:N),T.d0(1:N),v,S,F,0,280/2^23);[~,uu,ee,~,~]=fxlms_wave_mex(T.x0(1:N),T.d0(1:N),v,S,F,-65536,65536,1);assert(isequal(e,ee)&&isequal(u,uu),'Q23 simulator regression');
% With no output path both floating algorithms must leave physical error unchanged.
[e0,u0,~]=compare_algorithms_mex(zeros(N,1),T.d0(1:N),v,S,F,1,280/2^23);assert(isequal(e0,T.d0(1:N))&&all(u0==0));
training=[];mus=[.0001 .001 .01 .05];best=-inf;chosen=NaN;
for k=1:numel(mus)
 [e,u,st]=compare_algorithms_mex(T.x0,T.d0,v,S,F,2,mus(k));z=metric(T.d0,e,u,st,fs);z.mu=mus(k);training=[training z];
 fprintf('TRAIN normalized mu%g band%.3f total%.3f guard%d\n',mus(k),z.band_db,z.overall_db,z.guard_trip);
 if ~z.guard_trip&&z.limiter_fraction==0&&z.adc_clip_samples==0&&z.band_db>best,best=z.band_db;chosen=mus(k);end
end
assert(isfinite(chosen),'No eligible normalized candidate');results=[];replay=[];
for label={'train','validation'}
 name=label{1};I=load(fullfile(P,[name '_analysis/inputs.mat']));x=I.x0(:);d=I.d0(:);h=I.e_hw(:);A=readmatrix(fullfile(P,[name '_analysis/transactions.txt']),FileType='text');
 [yr,~,~,~,~]=fxlms_wave_mex(A(:,2),A(:,3),v,S,F,-65536,65536,0);assert(all(yr==A(:,4)));replay=[replay struct('dataset',name,'samples',size(A,1),'mismatches',nnz(yr~=A(:,4)))];
 for mode=0:2
  mu=280/2^23;if mode==2,mu=chosen;end
  [e,u,st]=compare_algorithms_mex(x,d,v,S,F,mode,mu);z=metric(d,e,u,st,fs);z.dataset=name;z.algorithm={'q23_fixed','float_fixed','normalized_float'};z.algorithm=z.algorithm{mode+1};z.mu=mu;z.sub_lsb_update_fraction=st(7)/(numel(x)*1050);z.zero_updates=st(4);z.minus_one_lsb_updates=st(5);z.other_updates=st(6);z.weight_clamps=st(8);results=[results z];
  fprintf('RESULT %s %s overall%.3f band%.3f subLSB%.6f\n',name,z.algorithm,z.overall_db,z.band_db,z.sub_lsb_update_fraction);
  if strcmp(name,'validation'),save(fullfile(P,[z.algorithm '_validation.mat']),'e','u','z');end
 end
 hw=metric(d,h,I.u_hw(:),zeros(1,8),fs);hw.dataset=name;hw.algorithm='FPGA';hw.mu=280/2^23;hw.sub_lsb_update_fraction=NaN;hw.zero_updates=NaN;hw.minus_one_lsb_updates=NaN;hw.other_updates=NaN;hw.weight_clamps=NaN;results=[results hw];
end
% Feedback uncertainty sensitivity on held-out data with fixed chosen mu.
I=load(fullfile(P,'validation_analysis/inputs.mat'));[e,u,st]=compare_algorithms_mex(I.x0(:),I.d0(:),v,S,zeros(size(F)),2,chosen);sensitivity=metric(I.d0(:),e,u,st,fs);
r=struct('selected_normalized_mu',chosen,'selection','training final6-second180–1000Hz score; no guard trip, clipping or limiting; validation seed never used to tune','training',training,'results',results,'recorded_replay',replay,'normalized_without_feedback_sensitivity',sensitivity,'model_checks','Q23 exact identity with previously verified simulator; floating zero-reference identity','limits','Floating and normalized variants are MATLAB simulations only; hardware remains current Q23 core. Fixed mu preserves same scalar scaling. Normalized uses capped step1000, power floor1e-10, leak1e-7 and weight bounds[-1,1). Feedback estimate remains provisional.');
fid=fopen(fullfile(P,'algorithm_comparison.json'),'w');fprintf(fid,'%s\n',jsonencode(r,PrettyPrint=true));fclose(fid);
end
function z=metric(d,e,u,st,fs)
i=max(1,numel(d)-6*fs+1):numel(d)-24;[b,a]=butter(3,[180 1000]/(fs/2));db=filtfilt(b,a,d);eb=filtfilt(b,a,e);[b,a]=butter(3,[100 5000]/(fs/2));dw=filtfilt(b,a,d);ew=filtfilt(b,a,e);
z=struct('overall_db',20*log10(std(d(i))/std(e(i))),'band_db',20*log10(std(db(i))/std(eb(i))),'wideband_db',20*log10(std(dw(i))/std(ew(i))),'dac_peak',max(abs(u)),'limiter_fraction',st(1)/numel(d),'adc_clip_samples',st(2),'guard_trip',logical(st(3)));
end
