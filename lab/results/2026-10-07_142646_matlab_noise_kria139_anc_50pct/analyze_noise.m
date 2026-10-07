out=fileparts(mfilename('fullpath'));
meta=jsondecode(fileread(fullfile(out,'capture.json')));
fs=meta.markers.sample_rate; first=meta.markers.anc_first_frame; last=meta.markers.anc_last_frame;
labels={'off_before','on_early','on_middle','on_late','off_after'};
bounds=[first-2.5*fs first-.5*fs; first+fs first+3*fs;first+10*fs first+12*fs;last-2.5*fs last-.5*fs;last+.5*fs last+2.5*fs];
freqs=[60 120 180 240];names={'ref_mic','err_mic'};allx=[]; spectra=cell(2,5);
report=struct('board',meta.board,'bounds_zero_based_end_exclusive',bounds,'window_labels',{labels},...
 'tone_hz',freqs,'tone_band_half_width_hz',5,'valid_transport',meta.valid_transport,'unclipped',meta.unclipped);
for c=1:2
 [x,Fs]=audioread(fullfile(out,[names{c} '.wav']));assert(Fs==fs && numel(x)==720000);allx(:,c)=x;
 for k=1:5
  z=x((bounds(k,1):bounds(k,2)-1)+1); mu=mean(z);z=z-mu;N=numel(z);
  w=.5-.5*cos(2*pi*(0:N-1)'/(N-1)); F=fft(z.*w);P=abs(F(1:N/2+1)).^2/(fs*sum(w.^2));P(2:end-1)=2*P(2:end-1);f=(0:N/2)'*fs/N;df=fs/N;
  tone=zeros(1,4);bands=zeros(1,4);t=(0:N-1)'/fs;mask=f>=20;
  for j=1:4
   tone(j)=2*abs(sum(z.*exp(-2i*pi*freqs(j)*t)))/N;
   ix=abs(f-freqs(j))<=5;bands(j)=sqrt(sum(P(ix))*df);mask=mask & ~ix;
  end
  item=struct('mean',mu,'ac_rms',sqrt(mean(z.^2)),'total_rms',sqrt(mean((z+mu).^2)),...
   'coherent_tone_amplitude',tone,'tone_band_rms',bands,'nontone_20hz_to_nyquist_rms',sqrt(sum(P(mask))*df));
  report.channels.(names{c}).(labels{k})=item;spectra{c,k}=P;
 end
end
e=report.channels.err_mic;r=report.channels.ref_mic;
report.error_ac_rms_reduction_db=20*log10(e.off_before.ac_rms/e.on_late.ac_rms);
report.error_total_rms_reduction_db=20*log10(e.off_before.total_rms/e.on_late.total_rms);
report.error_tone_band_reduction_db=20*log10(e.off_before.tone_band_rms./e.on_late.tone_band_rms);
report.error_coherent_tone_reduction_db=20*log10(e.off_before.coherent_tone_amplitude./e.on_late.coherent_tone_amplitude);
report.error_nontone_reduction_db=20*log10(e.off_before.nontone_20hz_to_nyquist_rms/e.on_late.nontone_20hz_to_nyquist_rms);
report.error_post_vs_pre_ac_rms_db=20*log10(e.off_after.ac_rms/e.off_before.ac_rms);
report.reference_on_vs_off_ac_rms_db=20*log10(r.on_late.ac_rms/r.off_before.ac_rms);
report.note='Real acoustic trial; same stimulus structure as MATLAB, different measured plant. Spectral band powers use a Hann periodogram over equal 2s windows, exclude DC; no assumed MATLAB attenuation.';
fid=fopen(fullfile(out,'analysis.json'),'w');fprintf(fid,'%s\n',jsonencode(report,PrettyPrint=true));fclose(fid);
fig=figure('Visible','off','Position',[0 0 1200 450]);tiledlayout(1,2);
nexttile;N=fs/2;sec=(0.25:.5:29.75)';rms_t=zeros(60,2);
for k=1:60
 a=allx((k-1)*N+(1:N),:);rms_t(k,:)=sqrt(mean((a-mean(a)).^2));
end
plot(sec,20*log10(max(rms_t,1e-12)));xline(first/fs,'--');xline(last/fs,'--');grid on;
xlabel('Time (s)');ylabel('AC RMS (dBFS)');legend('ref mic','err mic');title('ANC off / on / off');
nexttile;plot(f,10*log10(max([spectra{2,1},spectra{2,4},spectra{2,5}],1e-20)));xlim([20 1000]);grid on;
xlabel('Frequency (Hz)');ylabel('Error mic PSD (dBFS/Hz)');legend('Before','Late ANC','After');title('Synthetic noise spectrum');
exportgraphics(fig,fullfile(out,'analysis.png'));close(fig);
fprintf('ERROR_AC_RMS_REDUCTION_DB %.3f\n',report.error_ac_rms_reduction_db);
fprintf('TONE_BAND_REDUCTION_DB [60 120 180 240] %.3f %.3f %.3f %.3f\n',report.error_tone_band_reduction_db);
fprintf('NONTONE_REDUCTION_DB %.3f\n',report.error_nontone_reduction_db);
fprintf('BASELINE_POST_VS_PRE_DB %.3f\n',report.error_post_vs_pre_ac_rms_db);
disp('NOISE_ANALYSIS_PASS');
