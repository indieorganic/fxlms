function analyze_acoustic_ab
out=fileparts(mfilename('fullpath')); fs=24000;
names={'aurras','fxlms'};
if isfile(fullfile(out,'aurras_reverse_right.wav')), names{end+1}='aurras_reverse'; end
freqs=[300 440 600]; report=struct();
figure('Visible','off','Position',[0 0 1200 450]); tiledlayout(1,2);
curves=gobjects(numel(names),1);
for j=1:numel(names)
 name=names{j};
 [r,fr]=audioread(fullfile(out,[name '_left.wav']));
 [e,fe]=audioread(fullfile(out,[name '_right.wav']));
 assert(fr==fs && fe==fs && length(r)==480000 && length(e)==480000);
 meta=fileread(fullfile(out,[name '_markers.txt']));
 first=str2double(regexp(meta,'anc_first_frame=(\d+)','tokens','once'));
 last=str2double(regexp(meta,'anc_last_frame=(\d+)','tokens','once'));
 assert(first>0 && last>first);
 % Two-second windows, separated from the start/stop transients.
 bounds=round([first-2.5*fs first-.5*fs; ...
               first+.5*fs first+2.5*fs; ...
               last-2.5*fs last-.5*fs; ...
               last+.5*fs last+2.5*fs]);
 labels={'off_before','on_early','on_late','off_after'};
 for k=1:4
  idx=(bounds(k,1):bounds(k,2)-1)+1;
  report.(name).windows.(labels{k}).ref=metrics(r(idx),fs,freqs);
  report.(name).windows.(labels{k}).err=metrics(e(idx),fs,freqs);
 end
 b=report.(name).windows.off_before.err;
 a=report.(name).windows.on_late.err;
 report.(name).error_ac_rms_reduction_db=20*log10(b.ac_rms/a.ac_rms);
 report.(name).tone_reduction_db=20*log10(b.tone_rms./a.tone_rms);
 report.(name).nontone_180_1000_reduction_db=20*log10(b.nontone_180_1000_rms/a.nontone_180_1000_rms);
 report.(name).ref_change_db=20*log10(report.(name).windows.on_late.ref.ac_rms/ ...
                                    report.(name).windows.off_before.ref.ac_rms);
 report.(name).err_post_vs_pre_db=20*log10(report.(name).windows.off_after.err.ac_rms/b.ac_rms);
 report.(name).raw_clipped_samples=sum(abs(r)>=1)+sum(abs(e)>=1);
 N=fs/2; rms_time=zeros(40,1);
 for k=1:40
  z=e((k-1)*N+(1:N)); rms_time(k)=sqrt(mean((z-mean(z)).^2));
 end
 nexttile(1); curves(j)=plot((.25:.5:19.75)',20*log10(max(rms_time,1e-12))); hold on;
 if j==1
  nexttile(2);
  [f,p0]=spectrum(e((bounds(1,1):bounds(1,2)-1)+1),fs);
  [~,p1]=spectrum(e((bounds(3,1):bounds(3,2)-1)+1),fs);
  plot(f,10*log10(max(p0,1e-20)),'k',f,10*log10(max(p1,1e-20)),'b');
 end
 fprintf('%s: AC_RMS %.3f dB, non-tone 180-1000 %.3f dB, 300/440/600 [%.3f %.3f %.3f] dB, ref drift %.3f dB, post/pre %.3f dB\n',...
  name,report.(name).error_ac_rms_reduction_db,report.(name).nontone_180_1000_reduction_db,...
  report.(name).tone_reduction_db,report.(name).ref_change_db,report.(name).err_post_vs_pre_db);
end
nexttile(1); xline(3,'--');xline(17,'--');grid on; xlabel('Time (s)');ylabel('Error AC RMS (dBFS)');
legend(curves,names,'Location','southwest');title('Host-noise trial');
nexttile(2);xlim([180 1000]);grid on;xlabel('Frequency (Hz)');ylabel('Error PSD (dBFS/Hz)');
legend('Aurras before','Aurras late');title('Aurras error spectrum');
exportgraphics(gcf,fullfile(out,'acoustic_analysis.png'));close(gcf);
fid=fopen(fullfile(out,'acoustic_analysis.json'),'w');
fprintf(fid,'%s\n',jsonencode(report,PrettyPrint=true));fclose(fid);
end

function m=metrics(x,fs,freqs)
 z=x-mean(x); m.ac_rms=sqrt(mean(z.^2));
 [f,p]=spectrum(x,fs); df=fs/length(x);
 m.tone_rms=zeros(1,numel(freqs)); mask=f>=180 & f<=1000;
 for t=1:numel(freqs)
  bin=abs(f-freqs(t))<=5;
  m.tone_rms(t)=sqrt(sum(p(bin))*df);
  mask=mask & ~bin;
 end
 m.nontone_180_1000_rms=sqrt(sum(p(mask))*df);
end

function [f,p]=spectrum(x,fs)
 z=x-mean(x); N=length(z);
 w=.5-.5*cos(2*pi*(0:N-1)'/(N-1)); F=fft(z.*w);
 p=abs(F(1:N/2+1)).^2/(fs*sum(w.^2));p(2:end-1)=2*p(2:end-1);
 f=(0:N/2)'*fs/N;
end
