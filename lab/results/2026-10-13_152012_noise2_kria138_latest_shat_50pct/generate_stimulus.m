out=fileparts(mfilename('fullpath'));
Fs=24000;duration=45;N=Fs*duration;t=(0:N-1)'/Fs;
rng(23);z=randn(N,1);Z=fft(z);f=(0:N-1)'*Fs/N;
mask=(f>=180 & f<=1000)|(f>=Fs-1000 & f<=Fs-180);
z=real(ifft(Z.*mask));z=z/sqrt(mean(z.^2));
x=.14*sin(2*pi*300*t)+.12*sin(2*pi*440*t+.4)+.10*sin(2*pi*600*t+.8)+.05*z;
scale=.06/max(abs(x));fade=min(ones(size(t)),min(t/.05,(duration-1/Fs-t)/.05));y=x*scale.*fade;
audiowrite(fullfile(out,'host_noise2.wav'),[y y],Fs,'BitsPerSample',16);
m=struct('sample_rate',Fs,'duration_s',duration,'seed',23,'tone_hz',[300 440 600],...
 'unscaled_tone_amplitudes',[.14 .12 .10],'phases',[0 .4 .8],...
 'noise_band_hz',[180 1000],'unscaled_noise_rms',.05,'scale',scale,...
 'peak',max(abs(y)),'rms',sqrt(mean(y.^2)),...
 'note','Stationary three-tone mixture plus FFT-band-limited Gaussian noise; new seed and spectrum, 50ms endpoint fades.');
f=fopen(fullfile(out,'stimulus.json'),'w');fprintf(f,'%s\n',jsonencode(m,PrettyPrint=true));fclose(f);
disp(m);disp('STIMULUS_READY');
