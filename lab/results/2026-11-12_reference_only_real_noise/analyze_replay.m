function analyze_replay()
P=fileparts(mfilename('fullpath'));addpath(fullfile(fileparts(P),'2026-11-12_reference_only_fir'));
names=dir(fullfile(P,'*_analysis'));rows=[];
for k=1:numel(names)
 A=fullfile(P,names(k).name);T=readmatrix(fullfile(A,'transactions.txt'));name=erase(names(k).name,'_analysis');coef='full';if contains(name,'quarter'),coef='quarter';end
 c=hex2dec(strtrim(splitlines(strtrim(fileread(fullfile(P,[coef '.hex']))))));c(c>=2^23)=c(c>=2^23)-2^24;
 [u,~,st,~]=reference_only_fir_mex(T(:,2)/2^23,zeros(size(T,1),1),c,29,64,65536,58982,0,0,0);
 r=struct('name',name,'samples',size(T,1),'mismatches',nnz(round(u*2^23)~=T(:,4)),'max_error_q23',max(abs(round(u*2^23)-T(:,4))),'stats',st);
 rows=[rows r];assert(r.mismatches==0,'Physical core differs from integer oracle');
end
f=fopen(fullfile(P,'replay_results.json'),'w');fprintf(f,'%s\n',jsonencode(rows,PrettyPrint=true));fclose(f);disp(rows);
end
