function check_dc()
P=fileparts(mfilename('fullpath'));root=fileparts(fileparts(fileparts(P)));old=fullfile(root,'lab/results/2026-11-12_reference_only_fir');addpath(old);
D=load(fullfile(old,'design.mat'));src=fullfile(root,'lab/results/2026-11-12_moved_reference_noise');M=load(fullfile(src,'measured_paths.mat'));
[x,fs]=audioread(fullfile(src,'train_off_left.wav'));d=audioread(fullfile(src,'train_off_right.wav'));x=x(4*fs+1:28*fs);d=d(4*fs+1:28*fs);
xv=audioread(fullfile(src,'validation_off_left.wav'));dv=audioread(fullfile(src,'validation_off_right.wav'));xv=xv(4*fs+1:28*fs);dv=dv(4*fs+1:28*fs);
w=D.c/2^D.frac;w=w(:);wz=w-mean(w);[b,a]=butter(3,[180 1000]/(fs/2));rows=[];bank={};
for gain=[.25 .5 .55 .59 1 1.25 1.5 2]
 ww=wz*gain;frac=min(30,floor(log2((2^23-1)/max(abs(ww)))));c=round(ww*2^frac);c(end)=c(end)-sum(c);ww=c/2^frac;
 bound=max(lb(ww,M.delay_reference),lb(ww,M.delay_reference_repeat));
 r=struct('gain',gain,'fraction',frac,'feedback_bound',bound,'eligible',false,'train_band_db',NaN,'train_overall_db',NaN,'peak',NaN,'stats',zeros(1,7));
 if bound<=.35 && all(c>=-2^23&c<2^23)
 [u,e,st,~]=reference_only_fir_mex(x,d,c,frac,64,65536,58982,M.delay_error(:),M.delay_reference(:),1);i=18*fs+1050:numel(x);eb=filtfilt(b,a,e);db=filtfilt(b,a,d);r.train_band_db=20*log10(std(db(i))/std(eb(i)));r.train_overall_db=20*log10(std(d(i))/std(e(i)));r.peak=max(abs(u));r.stats=st;r.eligible=~any(st([1 2 3 7]))&&r.peak<=.0035&&r.train_overall_db>=0;
 end
 rows=[rows r];bank{end+1}=c;
end
ok=find([rows.eligible]);assert(~isempty(ok));[~,k]=max([rows(ok).train_band_db]);k=ok(k);c=bank{k};frac=rows(k).fraction;
validation=[];
for baseline=[true false]
 cc=c;ff=frac;if baseline,cc=D.c;ff=D.frac;end
 [u,e,st,~]=reference_only_fir_mex(xv,dv,cc,ff,64,65536,58982,M.delay_error(:),M.delay_reference(:),1);i=2*fs+1:numel(xv);eb=filtfilt(b,a,e);db=filtfilt(b,a,dv);
 r=struct('baseline',baseline,'band_db',20*log10(std(db(i))/std(eb(i))),'overall_db',20*log10(std(dv(i))/std(e(i))),'peak',max(abs(u)),'stats',st);validation=[validation r];
end
report=struct('scope','Exploratory review on reused data; gain selected on original training holdout only. Not independent validation or hardware acceptance.','construction','Subtract coefficient mean and enforce exact zero integer sum; test gain grid under unchanged .35 feedback bound and .0035 output peak','original_dc_gain',sum(w),'selected_index',k,'candidates',rows,'validation',validation);
f=fopen(fullfile(P,'dc_review.json'),'w');fprintf(f,'%s\n',jsonencode(report,PrettyPrint=true));fclose(f);disp(report);disp(validation);
end
function y=lb(w,f)
h=conv(w,[0;f(:)]);N=16384;y=max(abs(fft(h,N)))+pi/N*sum((0:numel(h)-1)'.*abs(h));
end
