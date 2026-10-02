function report=investigate_identification_delay(folder)
fs=24000;out=fullfile(folder,'matlab_identification');report=struct('note','Electrical-reference ADC to error ADC delay model; not directly deployable as digital-probe shat. Peak delay is a response-lobe location, not exact propagation onset.','hardware_path_taps',750,'hardware_window_ms',750/24000*1000);
for k=1:3
 x=audioread(fullfile(folder,sprintf('id_%d_left.wav',k)));y=audioread(fullfile(folder,sprintf('id_%d_right.wav',k)));
 x=x-mean(x);y=y-mean(y);tr=(4*fs+1:12*fs)';te=(17*fs+1:22*fs)';
 N=2^nextpow2(2*numel(tr));r=real(ifft(fft(y(tr),N).*conj(fft(x(tr),N))));
 lags=(-fs:fs)';ix=mod(lags,N)+1;rr=r(ix);[~,peak]=max(abs(rr));delay=lags(peak);
 a=struct('run',k,'peak_delay_samples',delay,'peak_delay_ms',1000*delay/fs,'normalized_peak_correlation',rr(peak)/sqrt(sum(x(tr).^2)*sum(y(tr).^2)));
 % Fit 750 taps around the cross-correlation peak; permit negative delay to diagnose channel reversal.
 offset=delay-64;z=zeros(size(x));dst=max(1,1+offset):min(numel(x),numel(x)+offset);z(dst)=x(dst-offset);
 X=fft(z(tr),N);Y=fft(y(tr),N);rxx=real(ifft(abs(X).^2))/numel(tr);ryx=real(ifft(Y.*conj(X)))/numel(tr);
 h=(toeplitz(rxx(1:750))+eye(750)*1e-3*rxx(1))\ryx(1:750);pred=filter(h,1,z);
 a.fir_offset_samples=offset;a.test_explained_variance=1-mean((y(te)-pred(te)).^2)/mean(y(te).^2);a.test_correlation=corr(y(te),pred(te));
 % Delay stability, independent one-second blocks.
 for sec=4:21
  jj=(sec*fs+1:(sec+1)*fs)';nf=2^nextpow2(2*numel(jj));cc=real(ifft(fft(y(jj),nf).*conj(fft(x(jj),nf))));
  ll=(-fs/2:fs/2)';[~,im]=max(abs(cc(mod(ll,nf)+1)));a.block_delay_samples(sec-3)=ll(im);
 end
 for j=1:2
  f=[300 440];f=f(j);H=sum(h.*exp(-2i*pi*f/fs*(offset+(0:749)')));a.tones(j)=struct('frequency_hz',f,'gain',abs(H),'phase_deg',angle(H)*180/pi);
 end
 report.runs(k)=a;writematrix([(offset+(0:749))',h],fullfile(out,sprintf('delayed_run_%d_fir.csv',k)));save(fullfile(out,sprintf('delayed_run_%d.mat',k)),'h','offset','a');
 fig=figure('Visible','off');plot(lags/fs*1000,rr/sqrt(sum(x(tr).^2)*sum(y(tr).^2)));xlabel('Error lag relative to electrical reference (ms)');ylabel('Normalized cross-correlation');grid on;xlim([-10 150]);xline(750/fs*1000,'--','Hardware path window');xline(delay/fs*1000,':','Measured response peak');exportgraphics(fig,fullfile(out,sprintf('delay_%d.png',k)));close(fig);
 fprintf('DELAY run=%d samples=%d ms=%.3f corr=%.5f explained_variance=%.4f\n',k,delay,delay/fs*1000,a.normalized_peak_correlation,a.test_explained_variance);
end
fid=fopen(fullfile(out,'delay_report.json'),'w');fwrite(fid,jsonencode(report,PrettyPrint=true));fclose(fid);
end
