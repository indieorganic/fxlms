function report=analyze_synchronized_sweep_delay(folder)
fs=24000;report=struct('probe','200-3000 Hz swept sine, 50% peak DAC amplitude',...
 'reference','raw left ADC electrical DAC reference','response','raw right ADC err_mic',...
 'note','Cross-correlation peak measures dominant band-limited response delay relative to the electrical-reference ADC, not exact impulse onset.');
for k=1:numel(dir(fullfile(folder,'probe_*_left.wav')))
 [x,fx]=audioread(fullfile(folder,sprintf('probe_%d_left.wav',k)));[y,fy]=audioread(fullfile(folder,sprintf('probe_%d_right.wav',k)));assert(fx==fs && fy==fs && numel(x)==numel(y));
 a=struct('run',k,'left_peak',max(abs(x)),'right_peak',max(abs(y)),...
 'left_clips',nnz(x<=-1|x>=8388607/8388608),'right_clips',nnz(y<=-1|y>=8388607/8388608));
 raw_y=y; x=x-mean(x(1:fs/2));y=y-mean(y(1:fs/2));N=2^nextpow2(2*numel(x));
 r=real(ifft(fft(y,N).*conj(fft(x,N))));lags=(-fs:fs)';rr=r(mod(lags,N)+1);normval=sqrt(sum(x.^2)*sum(y.^2));
 [~,ii]=max(abs(rr));lag=lags(ii);a.peak_delay_samples=lag;a.peak_delay_ms=lag/fs*1000;a.normalized_peak_correlation=rr(ii)/normval;
 a.background_error_rms_dbfs=20*log10(rms(y(1:fs/2)));a.active_error_rms_dbfs=20*log10(rms(y(2*fs:7*fs)));
 % Response spectrum on full zero-padded records; only assess excited band.
 X=fft(x,N);Y=fft(y,N);f=(0:N-1)'*fs/N;reg=max(abs(X).^2)*1e-5;H=Y.*conj(X)./(abs(X).^2+reg);
 for j=1:2
  ff=[300 440];ff=ff(j);ids=find(abs(f-ff)<2);z=mean(H(ids));a.tones(j)=struct('frequency_hz',ff,'gain',abs(z),'phase_deg',angle(z)*180/pi);
 end
 % Independently check the late high-frequency portion if it is unclipped.
 ix=(6*fs+1:8*fs)';u=x(ix);v=y(ix);nn=2^nextpow2(2*numel(ix));
 cc=real(ifft(fft(v,nn).*conj(fft(u,nn))));ll=(-round(.1*fs):round(.1*fs))';
 [~,ip]=max(abs(cc(mod(ll,nn)+1)));
 a.late_window_seconds=[6 8];a.late_window_raw_clips=nnz(raw_y(ix)<=-1 | raw_y(ix)>=8388607/8388608);
 a.late_window_delay_ms=ll(ip)/fs*1000;a.late_window_correlation=cc(mod(ll(ip),nn)+1)/sqrt(sum(u.^2)*sum(v.^2));
 report.runs(k)=a;
 fig=figure('Visible','off','Position',[100 100 1000 700]);subplot(2,1,1);t=(0:numel(x)-1)/fs;plot(t,x,t,y);legend('Electrical reference','Error mic');xlabel('s');grid on;
 subplot(2,1,2);plot(lags/fs*1000,rr/normval);xlim([-10 max(100,a.peak_delay_ms+20)]);xline(31.25,'--','750-tap window');xline(a.peak_delay_ms,':','Response peak');xlabel('Error lag relative to reference (ms)');ylabel('Normalized correlation');grid on;
 exportgraphics(fig,fullfile(folder,sprintf('delay_%d.png',k)),'Resolution',120);close(fig);
 fprintf('RUN %d delay=%.6f ms corr=%.5f clips=%d/%d\n',k,a.peak_delay_ms,a.normalized_peak_correlation,a.left_clips,a.right_clips);
end
report.median_peak_delay_ms=median([report.runs.peak_delay_ms]);report.peak_delay_range_ms=range([report.runs.peak_delay_ms]);
fid=fopen(fullfile(folder,'delay_report.json'),'w');fwrite(fid,jsonencode(report,PrettyPrint=true));fclose(fid);
end
