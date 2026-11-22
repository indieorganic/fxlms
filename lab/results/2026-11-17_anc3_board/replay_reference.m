P='/data/fxlms/lab/results/2026-11-17_anc3_board';
addpath('/data/fxlms/lab/results/2026-11-12_reference_only_fir');
c=hex2dec(strtrim(splitlines(strtrim(fileread('/data/fxlms/lab/results/2026-11-12_reference_only_real_noise/full.hex')))));
c(c>=2^23)=c(c>=2^23)-2^24;
rows=[];
for name=["reference_short","reference_long"]
 T=readmatrix(fullfile(P,name+"_decoded/transactions.txt"));
 [u,~,st,~]=reference_only_fir_mex(T(:,2)/2^23,zeros(size(T,1),1),c,29,64,65536,58982,0,0,0);
 r=struct('name',name,'samples',size(T,1),'mismatches',nnz(round(u*2^23)~=T(:,4)),'max_error_q23',max(abs(round(u*2^23)-T(:,4))),'stats',st);
 rows=[rows r];assert(r.mismatches==0);disp(r);
end
f=fopen(fullfile(P,'reference_replay.json'),'w');fprintf(f,'%s\n',jsonencode(rows,PrettyPrint=true));fclose(f);
disp('ANC3_REFERENCE_REPLAY_PASS');
