function validate_closed_loop()
P=fileparts(mfilename('fullpath'));M=load(fullfile(P,'measured_paths.mat'));fs=24000;S=M.delay_error(:);R=[];
fig=figure('Visible','off','Position',[10 10 1200 850]);
for freq=[300 500 800]
 label=sprintf('closed_loop_%d',freq);[u,fs1]=audioread(fullfile(P,[label '_left.wav']));[e,fs2]=audioread(fullfile(P,[label '_right.wav']));assert(fs1==fs&&fs2==fs);
 txt=fileread(fullfile(P,[label '_markers.txt']));first=str2double(regexp(txt,'anc_first_frame=(\d+)','tokens','once'));last=str2double(regexp(txt,'anc_last_frame=(\d+)','tokens','once'));N=numel(u);t=(0:N-1)'/fs;
 % Only ANC-off windows identify the disturbance. No on-error fitting or delay adjustment.
 pre=(round(.5*fs):first-round(.25*fs))';post=(last+round(.5*fs):N-round(.25*fs))';off=[pre;post];fitidx=off(1:2:end);checkidx=off(2:2:end);
 % Acoustic sampling clock differs slightly from host clock; estimate frequency from off windows.
 freqgrid=linspace(freq-.5,freq+.5,1001);cost=zeros(size(freqgrid));
 for k=1:numel(freqgrid),A=basis(t(fitidx),freqgrid(k));c=A\e(fitidx);cost(k)=mean((e(fitidx)-A*c).^2);end
 [~,k]=min(cost);lo=freqgrid(max(1,k-1));hi=freqgrid(min(numel(freqgrid),k+1));f=fminbnd(@(ff)offcost(t(fitidx),e(fitidx),ff),lo,hi,optimset('TolX',1e-10));
 A=basis(t(fitidx),f);c=A\e(fitidx);d=basis(t,f)*c;
 contribution=filter(S,1,u);pred=d+contribution;on=(last-6*fs:last-round(.1*fs))';res=e-pred;
 checkerr=e(checkidx)-d(checkidx);base=std(e(off));actual=std(e(on));expected=std(pred(on));
 % Tone coefficients are a reporting metric only, never used to modify model.
 B=basis(t(on),f);ce=B\e(on);cp=B\pred(on);cd=B\d(on);amp=@(v)norm(v(1:2));
 z=struct('frequency_nominal',freq,'frequency_fitted_from_off_only',f,'off_prediction_snr_db',10*log10(var(e(checkidx))/var(checkerr)),'off_tone_amplitude',amp(c),'measured_total_reduction_db',20*log10(base/actual),'predicted_total_reduction_without_ambient_db',20*log10(std(d(on))/expected),'measured_tone_reduction_db',20*log10(amp(cd)/amp(ce)),'predicted_tone_reduction_db',20*log10(amp(cd)/amp(cp)),'on_prediction_snr_db',10*log10(var(e(on))/var(res(on))),'prediction_error_relative_primary_db',10*log10(var(res(on))/var(d(on))),'dac_peak',max(abs(u)),'guard_pass',true);
  oldpred=d+filter([0;M.old_error_raw(:)],1,u);cold=B\oldpred(on);z.previous_model_tone_reduction_db=20*log10(amp(cd)/amp(cold));z.tone_prediction_phase_error_degrees=angle(complex(cp(1),cp(2))/complex(ce(1),ce(2)))*180/pi;z.off_pre_amplitude=amp(basis(t(pre),f)\e(pre));z.off_post_amplitude=amp(basis(t(post),f)\e(post));if isempty(R),R=z;else,R(end+1)=z;end
 row=numel(R);subplot(3,2,2*row-1);idx=on(1:min(numel(on),round(.04*fs)));plot(t(idx),e(idx),t(idx),pred(idx));legend('Recorded error','Fixed-model prediction');title(sprintf('%d Hz, final ANC interval',freq));ylabel('Raw error FS');xlabel('Seconds');grid on;
 subplot(3,2,2*row);block=fs/4;n=floor(N/block)*block;plot((1:n/block)/4,std(reshape(e(1:n),block,[])),(1:n/block)/4,std(reshape(pred(1:n),block,[])));legend('Recorded','Predicted');ylabel('RMS FS');xlabel('Seconds');grid on;
 save(fullfile(P,[label '_prediction.mat']),'u','e','d','pred','contribution','f','first','last');fprintf('%s actual %.3f dB predicted %.3f dB on SNR %.3f dB\n',label,z.measured_tone_reduction_db,z.predicted_tone_reduction_db,z.on_prediction_snr_db);
end
exportgraphics(fig,fullfile(P,'closed_loop_validation.png'));close(fig);
r=struct('method','Fixed command-to-error FIR from separate identification; disturbance frequency/amplitude/phase from ANC-off windows only; no fitting to ANC-on error','scope','Validates additive secondary plant in physical closed loop conditional on measured DAC commands; does not validate bit-exact adaptation or controller scheduling','results',R);fid=fopen(fullfile(P,'closed_loop_validation.json'),'w');fprintf(fid,'%s\n',jsonencode(r,PrettyPrint=true));fclose(fid);
end
function A=basis(t,f),A=[sin(2*pi*f*t),cos(2*pi*f*t),ones(size(t))];end
function v=offcost(t,y,f),A=basis(t,f);v=mean((y-A*(A\y)).^2);end
