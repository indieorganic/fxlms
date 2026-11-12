function run_wave_comparison(name)
P=fileparts(mfilename('fullpath'));root=fileparts(fileparts(fileparts(P)));addpath(fullfile(root,'matlab'));addpath(P);O=fullfile(P,[name '_analysis']);
if ~isfile(fullfile(P,['fxlms_wave_mex.' mexext]))
 mex('-R2018a','-O',fullfile(root,'matlab/fxlms_wave_mex.c'),'-outdir',P);
end
I=load(fullfile(O,'inputs.mat'));for key={'x0','d0','x_hw','e_hw','u_hw'},I.(key{1})=I.(key{1})(:);end;A=readmatrix(fullfile(O,'transactions.txt'),FileType='text');
v=hex2dec(strtrim(splitlines(strtrim(fileread(fullfile(P,'capture_shat.hex'))))));v(v>=2^23)=v(v>=2^23)-2^24;
M=load(fullfile(fileparts(P),'2026-11-11_secondary_delay_validation/measured_paths.mat'));S=M.delay_error(:);F=M.delay_reference(:);fs=24000;N=size(A,1);gain=-65536;limit=65536;
% Exact recorded-input replay is an arithmetic check, not an acoustic prediction.
[yrep,~,~,~,~]=fxlms_wave_mex(A(:,2),A(:,3),v,S,F,gain,limit,0);
assert(all(yrep==A(:,4)),'MEX/FPGA controller output mismatch');
native=replay_fxlms_q23(fullfile(P,'capture_shat.hex'),fullfile(O,'transactions.txt'),fullfile(O,'native_matlab_replay.json'),4096);
% Independent prediction from matched OFF recording and previously measured S/F.
[ysim,usim,esim,xsim,stats]=fxlms_wave_mex(I.x0(:),I.d0(:),v,S,F,gain,limit,1);
econditional=I.d0(:)+filter(S,1,I.u_hw(:));
ii=(N-6*fs+1:N-24)';[b,a]=butter(3,[180 1000]/(fs/2));db=filtfilt(b,a,I.d0(:));eb=filtfilt(b,a,I.e_hw(:));sb=filtfilt(b,a,esim);
reduction=@(d,e)20*log10(std(d(ii))/max(std(e(ii)),eps));al=jsondecode(fileread(fullfile(O,'alignment.json')));
r=struct('wave',name,'transactions',N,'matlab_mex_replay_mismatches',nnz(yrep~=A(:,4)),'native_matlab_prefix_samples',native.samples,'native_matlab_prefix_mismatches',native.mismatches,'fpga_overall_reduction_db',reduction(I.d0,I.e_hw),'matlab_overall_reduction_db',reduction(I.d0,esim),'fpga_band180_1000_reduction_db',reduction(db,eb),'matlab_band180_1000_reduction_db',reduction(db,sb),'closed_loop_error_prediction_snr_db',10*log10(var(I.e_hw(ii))/var(I.e_hw(ii)-esim(ii))),'conditional_plant_prediction_snr_db',10*log10(var(I.e_hw(ii))/var(I.e_hw(ii)-econditional(ii))),'fpga_dac_peak',max(abs(I.u_hw)),'model_dac_peak',max(abs(usim)),'model_limiter_samples',stats(1),'model_adc_clip_samples',stats(2),'model_external_guard_trip',logical(stats(3)),'alignment',al,'score','final6 seconds of adaptation excluding last24 samples; RMS removes DC','model','Integer existing FxLMS plus floating measured S/F, one-frame output schedule, Q16 input gains0.5; S/F frozen from prior calibration','limits','Independent ambient noise between matched recordings; provisional feedback model; no tuning on ANC-on error. Exact replay is not an independent acoustic prediction.');
if ~al.usable
 r.fpga_overall_reduction_db=NaN;r.fpga_band180_1000_reduction_db=NaN;r.closed_loop_error_prediction_snr_db=NaN;r.conditional_plant_prediction_snr_db=NaN;
 r.limits=[r.limits ' Baseline alignment rejected; model result is standalone OFF-recording prediction; no measured matched attenuation claimed.'];
end
fid=fopen(fullfile(O,'comparison.json'),'w');fprintf(fid,'%s\n',jsonencode(r,PrettyPrint=true));fclose(fid);
fig=figure('Visible','off','Position',[20 20 1200 700]);B=fs/4;nn=floor(N/B)*B;t=(1:nn/B)/4;rr=@(x)std(reshape(x(1:nn),B,[]));
subplot(2,2,1);plot(t,rr(I.d0),t,rr(I.e_hw),t,rr(esim));legend('Matched ANC off','FPGA ANC','MATLAB prediction');xlabel('ANC seconds');ylabel('Error RMS FS');grid on;title(name,'Interpreter','none');
subplot(2,2,2);[pd,f]=pwelch(I.d0(ii),hann(4096),2048,8192,fs);ph=pwelch(I.e_hw(ii),hann(4096),2048,8192,fs);ps=pwelch(esim(ii),hann(4096),2048,8192,fs);plot(f,10*log10(pd),f,10*log10(ph),f,10*log10(ps));xlim([100 5000]);legend('Off','FPGA','Model');xlabel('Hz');ylabel('PSD dBFS/Hz');grid on;
subplot(2,2,3);plot((1:N)/fs,I.u_hw,(1:N)/fs,usim);legend('FPGA DAC','Predicted DAC');xlabel('Seconds');ylabel('DAC FS');grid on;
subplot(2,2,4);bar([r.fpga_overall_reduction_db r.matlab_overall_reduction_db;r.fpga_band180_1000_reduction_db r.matlab_band180_1000_reduction_db]);set(gca,'XTickLabel',{'Overall','180–1000Hz'});legend('FPGA','MATLAB');ylabel('Reduction dB');grid on;
exportgraphics(fig,fullfile(O,'comparison.png'));close(fig);
save(fullfile(O,'simulation.mat'),'ysim','usim','esim','xsim','econditional','r','-v7');
fprintf('WAVE_COMPARE %s FPGA %.3f dB MATLAB %.3f dB BAND FPGA %.3f MATLAB %.3f REPLAY_MISMATCH %d\n',name,r.fpga_overall_reduction_db,r.matlab_overall_reduction_db,r.fpga_band180_1000_reduction_db,r.matlab_band180_1000_reduction_db,r.matlab_mex_replay_mismatches);
end
