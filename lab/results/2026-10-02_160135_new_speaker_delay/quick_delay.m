p='/data/github/fxlms/lab/results/2026-10-02_160135_new_speaker_delay';
x=audioread(fullfile(p,'id_1_left.wav'));y=audioread(fullfile(p,'id_1_right.wav'));fs=24000;
x=x(4*fs+1:12*fs);y=y(4*fs+1:12*fs);x=x-mean(x);y=y-mean(y);
N=2^nextpow2(2*numel(x));r=real(ifft(fft(y,N).*conj(fft(x,N))));lags=(-fs:fs)';rr=r(mod(lags,N)+1);[~,i]=max(abs(rr));
fprintf('FIRST_RUN_DELAY samples=%d ms=%.6f correlation=%.6f\n',lags(i),1000*lags(i)/fs,rr(i)/sqrt(sum(x.^2)*sum(y.^2)));
