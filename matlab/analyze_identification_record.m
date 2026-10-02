function report=analyze_identification_record(folder)
% Identify line-reference ADC -> error ADC; not calibrated digital probe -> ADC.
fs=24000; out=fullfile(folder,'matlab_identification');if ~exist(out,'dir'),mkdir(out);end
report=struct; report.note='FIR input is recorded electrical-reference ADC, not internal digital probe. Digital timing/gain calibration is required before loading into ANC.';
for k=1:3
 [x,fx]=audioread(fullfile(folder,sprintf('id_%d_left.wav',k)));
 [y,fy]=audioread(fullfile(folder,sprintf('id_%d_right.wav',k)));
 assert(fx==fs && fy==fs && numel(x)==numel(y));
 x=x-mean(x); y=y-mean(y);
 tr=(4*fs+1:12*fs)'; va=(12*fs+1:17*fs)'; te=(17*fs+1:22*fs)'; bg=(fs+1:2*fs)';
 nfft=2^nextpow2(2*numel(tr));X=fft(x(tr),nfft);Y=fft(y(tr),nfft);
 rxx=real(ifft(X.*conj(X)))/numel(tr); ryx=real(ifft(Y.*conj(X)))/numel(tr);
 best=inf; candidates=[];
 for L=[128,256,750]
  for ridge=[1e-4,1e-3,1e-2]
   h=(toeplitz(rxx(1:L))+eye(L)*ridge*rxx(1))\ryx(1:L);
   prediction=filter(h,1,x);mse=mean((y(va)-prediction(va)).^2);
   candidates=[candidates;L,ridge,mse]; %#ok<AGROW>
   if mse<best,best=mse;chosen=h;chosenL=L;chosenRidge=ridge;end
  end
 end
 pred=filter(chosen,1,x); resid=y-pred;
 a=struct('run',k,'selected_taps',chosenL,'ridge',chosenRidge,...
 'raw_left_peak',max(abs(x)),'raw_error_peak',max(abs(y)),...
 'background_error_rms_dbfs',20*log10(rms(y(bg))),...
 'active_error_rms_dbfs',20*log10(rms(y(te))),...
 'test_explained_variance',1-mean(resid(te).^2)/mean(y(te).^2),...
 'test_prediction_rms_dbfs',20*log10(rms(pred(te))),...
 'test_residual_rms_dbfs',20*log10(rms(resid(te))),...
 'test_correlation',corr(pred(te),y(te)),'candidates',candidates);
 % Independent segment-averaged spectral response and coherence.
 N=2400;win=.5-.5*cos(2*pi*(0:N-1)'/(N-1));Pxx=zeros(N,1);Pyy=Pxx;Pxy=Pxx;
 for first=tr(1):N/2:te(end)-N+1
  ix=first:first+N-1;xx=fft(x(ix).*win);yy=fft(y(ix).*win);
  Pxx=Pxx+abs(xx).^2;Pyy=Pyy+abs(yy).^2;Pxy=Pxy+yy.*conj(xx);
 end
 spec=Pxy./max(Pxx,eps);coh=abs(Pxy).^2./max(Pxx.*Pyy,eps);
 sh=load_shat_hex(fullfile(folder,sprintf('id_%d_shat.hex',k)));sh=double(sh)/8388608;
 for j=1:2
  f=[300,440];f=f(j);bin=round(f*N/fs)+1;
  H=sum(chosen.*exp(-2i*pi*f/fs*(0:numel(chosen)-1)'));
  S=sum(sh.*exp(-2i*pi*f/fs*(0:numel(sh)-1)'));
  a.tones(j)=struct('frequency_hz',f,'fir_gain',abs(H),'fir_phase_deg',angle(H)*180/pi,...
  'spectral_gain',abs(spec(bin)),'spectral_phase_deg',angle(spec(bin))*180/pi,...
  'coherence',coh(bin),'hardware_shat_gain',abs(S),'hardware_shat_phase_deg',angle(S)*180/pi);
 end
 report.runs(k)=a;
 % Candidate is explicitly labelled electrical-reference path, not deployable shat.
 h_line_to_error=chosen;save(fullfile(out,sprintf('run_%d.mat',k)),'h_line_to_error','sh','a');
 writematrix(chosen,fullfile(out,sprintf('run_%d_line_to_error_fir.csv',k)));
 fig=figure('Visible','off','Position',[100 100 1000 800]);
 subplot(3,1,1);plot((0:numel(chosen)-1)/fs*1000,chosen);grid on;xlabel('ms');title('Electrical-reference ADC to error ADC FIR');
 subplot(3,1,2);ix=te(1)+(0:2399);plot((ix-te(1))/fs,y(ix), (ix-te(1))/fs,pred(ix));legend('Measured error','Held-out prediction');grid on;
 subplot(3,1,3);faxis=(0:N/2)'*fs/N;plot(faxis,coh(1:N/2+1));xlim([0 2000]);ylim([0 1]);grid on;xlabel('Hz');ylabel('Coherence');
 exportgraphics(fig,fullfile(out,sprintf('run_%d.png',k)),'Resolution',130);close(fig);
 fprintf('RUN %d taps=%d explained_variance=%.4f correlation=%.4f\n',k,chosenL,a.test_explained_variance,a.test_correlation);disp(a.tones);
end
fid=fopen(fullfile(out,'report.json'),'w');fwrite(fid,jsonencode(report,PrettyPrint=true));fclose(fid);
fprintf('IDENTIFICATION_ANALYSIS_COMPLETE\n');
end
