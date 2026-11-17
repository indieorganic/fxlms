function design_reference_only_fir_improved(outdir)
% Pooled offline design with explicit frequency constraints and frozen splits.
root=fileparts(fileparts(mfilename('fullpath')));
if nargin==0,outdir=fullfile(root,'lab/results/2026-11-17_reference_only_improvement');end
if strcmp(outdir,'selftest'),selftest();return;end
assert(~isfile(fullfile(outdir,'comparison.json')),'Preserve an existing design run');
split=jsondecode(fileread(fullfile(outdir,'split.json')));fs=24000;L=256;
assert(isempty(intersect({split.records(strcmp({split.records.role},'fit')).group},{split.records(strcmp({split.records.role},'selection')).group})),'Source groups overlap');
paths=load(fullfile(root,split.paths_file));
pathquality=jsondecode(fileread(fullfile(root,split.path_quality_file)));
S={paths.delay_error(:),paths.delay_error_repeat(:)};
F={paths.delay_reference(:),paths.delay_reference_repeat(:),paths.reference_average(:)};
old=load(fullfile(root,'lab/results/2026-11-12_reference_only_fir/design.mat'));
addpath(fullfile(root,'lab/results/2026-11-12_reference_only_fir'));
if exist('reference_only_fir_mex','file')~=3
 mex('-R2018a','-O',fullfile(root,'matlab/reference_only_fir_mex.c'),'-outdir',outdir);addpath(outdir);
end
records=struct([]);hashes=struct([]);
for k=1:numel(split.records)
 r=split.records(k);px=fullfile(root,r.left);pd=fullfile(root,r.right);
 hx=filehash(px);hd=filehash(pd);
 if ~isempty(r.left_sha256),assert(strcmp(hx,r.left_sha256));end
 if ~isempty(r.right_sha256),assert(strcmp(hd,r.right_sha256));end
 [x,f]=audioread(px);[d,g]=audioread(pd);assert(f==fs&&g==fs&&size(x,2)==1&&size(d,2)==1);
 idx=r.start_seconds*fs+1:r.stop_seconds*fs;assert(max(idx)<=numel(x));
 records(k).x=x(idx);records(k).d=d(idx);records(k).name=r.name;records(k).role=r.role;
 hashes(k).name=r.name;hashes(k).left_sha256=hx;hashes(k).right_sha256=hd;
end
fit=find(strcmp({records.role},'fit'));sel=find(strcmp({records.role},'selection'));assert(~isempty(fit)&&~isempty(sel));
writejson(fullfile(outdir,'input_hashes.json'),struct('records',hashes,'split_sha256',filehash(fullfile(outdir,'split.json')),'paths_sha256',filehash(fullfile(root,split.paths_file))));
X={records(fit).x};rows=struct([]);banks={};
base=make_row('baseline',old.c,old.frac,'frozen',0,0,1,F);
base.solver=struct('exitflag',1,'iterations',0,'certificate_pass',true,'method','existing frozen baseline');
rows=base;banks={old.c};
for emphasis=[0 1]
 [R,p,Rx]=pooled(records(fit),S,L,fs,emphasis);
 for effort=[.01 .1]
  H=R+effort*R(1,1)/max(Rx(1,1),eps)*Rx+.01*R(1,1)*eye(L);H=(H+H')/2;
  w0=H\p;
  for method={'radial','constrained','constrained_zero_dc'}
   name=sprintf('%s_low%d_effort%g',method{1},emphasis,effort);
   if strcmp(method{1},'radial')
    peak=0;for j=1:numel(X),peak=max(peak,max(abs(fftfilt(w0,X{j}))));end
    fb=max(cellfun(@(f)certificate(w0,f),F));scale=min([1,.0035/max(peak,eps),(.35-1e-5)/max(fb,eps)]);w=w0*scale;
    info=struct('exitflag',1,'iterations',0,'certificate_pass',true,'method','fit then radial scaling');
   else
    [w,info]=solve_constrained(H,p,F,X,strcmp(method{1},'constrained_zero_dc'));scale=1;
   end
   frac=min(30,floor(log2((2^23-1)/max(max(abs(w)),eps)))) ;frac=max(0,frac);c=round(w*2^frac);
   if strcmp(method{1},'constrained_zero_dc'),c(end)=c(end)-sum(c);end
   assert(all(c>=-2^23&c<2^23));r=make_row(name,c,frac,method{1},emphasis,effort,scale,F);r.solver=info;
   rows(end+1)=r;banks{end+1}=c;
   fprintf('FIT %s bound %.6f solver %d\n',name,r.feedback_bound,info.exitflag);
  end
 end
end
% Select only after all candidate definitions are fixed. Errors never enter runtime.
for k=1:numel(rows)
 c=banks{k};rows(k).selection=struct([]);rows(k).training=struct([]);
 for j=fit
  u=fftfilt(c/2^rows(k).fraction,records(j).x);e=records(j).d+fftfilt([0;S{1}],u);
  z=metrics(records(j).d,e,u,fs);z.name=records(j).name;rows(k).training=[rows(k).training z];
 end
 for j=sel
  [u,e,st,~]=reference_only_fir_mex(records(j).x,records(j).d,c,rows(k).fraction,64,65536,58982,S{1},F{3},1);
  z=metrics(records(j).d,e,u,fs);z.name=records(j).name;z.stats=st;rows(k).selection=[rows(k).selection z];
 end
 fprintf('SCORE %s band %s\n',rows(k).name,mat2str([rows(k).selection.band_db],4));
end
policy=split.selection_policy;eligible=[];
for k=2:numel(rows)
 r=rows(k);delta=[r.selection.band_db]-[rows(1).selection.band_db];overall=[r.selection.overall_db]-[rows(1).selection.overall_db];outside=[r.selection.outband_db]-[rows(1).selection.outband_db];stats=vertcat(r.selection.stats);
 rows(k).eligible=r.solver.exitflag>0&&r.solver.certificate_pass&&r.feedback_bound<=.35&&all([r.selection.peak_dac]<=.0035)&&~any(stats(:,[1 2 3 7]),'all')&&mean(delta)>=policy.mean_band_improvement_db&&all(delta>=policy.minimum_per_record_band_improvement_db)&&all(overall>=-policy.max_overall_regression_db)&&all(outside>=-policy.max_outband_regression_db);
 if rows(k).eligible,eligible(end+1)=k;end
end
rows(1).eligible=false;
if isempty(eligible)
 chosen=1;reason='No candidate passed the predeclared selection gates; retain baseline.';
else
 [~,ii]=max(arrayfun(@(k)mean([rows(k).selection.band_db]),eligible));chosen=eligible(ii);reason='Highest mean selection band score among candidates passing every declared gate.';
end
% Freeze diagnostics even if not eligible for promotion, with an explicit status.
if chosen==1
 [~,diagnostic]=max(arrayfun(@(r)mean([r.selection.band_db]),rows));
else,diagnostic=chosen;end
c=banks{diagnostic};fraction=rows(diagnostic).fraction;
sensitivity=struct([]);variants={S{2},.9*S{1},1.1*S{1},[0;S{1}(1:end-1)],[S{1}(2:end);0],S{1}};names={'measured_secondary_repeat','gain_minus10pct','gain_plus10pct','delay_plus1','delay_minus1','feedback_times2','reference_repeat','reference_third','reference_fourth'};variants=[variants {S{1},S{1},S{1}}];
for k=1:numel(variants)
 for j=sel
  ff=F{3};if k==6,ff=2*ff;elseif k==7,ff=F{2};elseif k==8,ff=paths.delay_reference_third(:);elseif k==9,ff=paths.delay_reference_fourth(:);end
  [u,e,st,~]=reference_only_fir_mex(records(j).x,records(j).d,c,fraction,64,65536,58982,variants{k},ff,1);z=metrics(records(j).d,e,u,fs);z.variant=names{k};z.record=records(j).name;z.stats=st;sensitivity=[sensitivity z];
 end
end
fid=fopen(fullfile(outdir,'candidate.hex'),'w');fprintf(fid,'%06X\n',mod(c,2^24));fclose(fid);
% Prefix of a fresh selection record exercises real inputs and all ramp states.
j=sel(1);n=min(48000,numel(records(j).x));xx=records(j).x(1:n);dd=records(j).d(1:n);
[u,~,st,~]=reference_only_fir_mex(xx,zeros(n,1),c,fraction,64,65536,58982,0,0,0);assert(~any(st([1 2 3 7])));
fid=fopen(fullfile(outdir,'replay.txt'),'w');fprintf(fid,'%d %d\n',[round(xx*2^23),round(u*2^23)]');fclose(fid);
fid=fopen(fullfile(outdir,'analysis_error.txt'),'w');fprintf(fid,'%d\n',round(dd*2^23));fclose(fid);
save(fullfile(outdir,'candidate.mat'),'c','fraction','rows','chosen','diagnostic','sensitivity');
sst=vertcat(sensitivity.stats);safety=~any(sst(:,[1 2 3 7]),'all')&&all([sensitivity.peak_dac]<=.0035);
manifest=struct('format','REFERENCE_ONLY_FIR_DESIGN_V2','taps',L,'sample_rate',fs,'coefficient_fraction',fraction,'ramp_step_q16',64,'limiter_q23',65536,'guard_q23',58982,'external_command_delay_frames',1,'coefficient_sha256',filehash(fullfile(outdir,'candidate.hex')),'candidate_name',rows(diagnostic).name,'selection_gate_pass',chosen~=1,'sensitivity_safety_pass',safety,'feedback_measurement_adequate',pathquality.feedback_measurement_adequate,'hardware_acoustically_accepted',false,'deployment_allowed',false,'reason','Design artifact only; requires adequate path evidence, verification and independent acoustic acceptance.');
writejson(fullfile(outdir,'candidate_manifest.json'),manifest);
writejson(fullfile(outdir,'comparison.json'),struct('selection_reason',reason,'chosen_index',chosen,'diagnostic_export_index',diagnostic,'candidates',rows,'sensitivity',sensitivity,'path_quality',pathquality,'limits','Selection uses fresh recordings but historical source clips were inspected previously. This is development, not final acoustic acceptance. Training objective neglects feedback; selection and sensitivity use quantized closed-loop feedback.'));
fprintf('DESIGN_COMPLETE chosen=%s export=%s selection_pass=%d\n',rows(chosen).name,rows(diagnostic).name,chosen~=1);
end

function [R,p,Rx]=pooled(records,S,L,fs,emphasis)
R=zeros(L);p=zeros(L,1);Rx=zeros(L);[b,a]=butter(3,[180 1000]/(fs/2));[bl,al]=butter(3,[180 400]/(fs/2));
for j=1:numel(records)
 x=records(j).x;d=records(j).d;normal=max(var(d),1e-12);Rx=Rx+toeplitz(cp(x,x,L))/normal/numel(records);
 for k=1:numel(S)
  q=fftfilt([0;S{k}],x);qb=filter(b,a,q);db=filter(b,a,d);ql=filter(bl,al,q);dl=filter(bl,al,d);
  rr=cp(q,q,L)+4*cp(qb,qb,L)+4*emphasis*cp(ql,ql,L);pp=-cp(d,q,L)-4*cp(db,qb,L)-4*emphasis*cp(dl,ql,L);
  R=R+toeplitz(rr)/normal/numel(records)/numel(S);p=p+pp/normal/numel(records)/numel(S);
 end
end
end
function r=cp(a,b,L)
v=xcorr(a,b,L-1,'none')/numel(a);r=v(L:end);
end
function r=make_row(name,c,frac,method,low,effort,scale,F)
r=struct('name',name,'fraction',frac,'method',method,'low_emphasis',low,'effort',effort,'radial_scale',scale,'feedback_bound',max(cellfun(@(f)certificate(c/2^frac,f),F)),'dc_gain',sum(c)/2^frac,'solver',struct(),'training',struct([]),'selection',struct([]),'eligible',false);
end
function [w,info]=solve_constrained(H,p,F,X,zero_dc)
L=numel(p);fs=24000;grid=unique([0:8:200 240:120:12000]);radii=.30*ones(1,numel(F));At=[];bt=[];w=zeros(L,1);success=false;flag=-1;
opts=optimoptions('quadprog','Display','off','MaxIterations',200,'ConstraintTolerance',1e-8,'OptimalityTolerance',1e-8);
% Suppression is a fitting constraint, never a post-fit subtraction.
lowf=0:8:80;El=exp(-2i*pi/fs*lowf(:)*(0:L-1));[Al,bl]=polygon(El,.02);
Ae=[];be=[];if zero_dc,Ae=ones(1,L);be=0;end
for iteration=1:12
 A=Al;bb=bl;
 for k=1:numel(F)
  ff=[0;F{k}(:)];E=exp(-2i*pi/fs*grid(:)*(0:L-1));resp=exp(-2i*pi/fs*grid(:)*(0:numel(ff)-1))*ff;
  [aa,bv]=polygon(E.*resp,radii(k));A=[A;aa];bb=[bb;bv];
 end
 sc=max(diag(H));[w,~,flag]=quadprog(2*H/sc,-2*p/sc,[A;At],[bb;bt],Ae,be,-.25*ones(L,1),.25*ones(L,1),[],opts);
 if isempty(w)||flag<=0,w=zeros(L,1);break;end
 bounds=zeros(1,numel(F));
 for k=1:numel(F)
  [bounds(k),allowance,imax]=certificate(w,F{k});
  if bounds(k)>.35-1e-5
   radii(k)=min(radii(k),max(1e-5,.35-allowance-1e-4));grid=unique([grid imax*fs/16384]);
  end
 end
 peak=0;
 for j=1:numel(X)
  u=fftfilt(w,X{j});peak=max(peak,max(abs(u)));bad=find(abs(u)>.0035-1e-6);
  if ~isempty(bad)
   [~,order]=sort(abs(u(bad)),'descend');bad=bad(order(1:min(32,numel(order))));xx=[zeros(L-1,1);X{j}(:)];T=xx(bad(:)+(L-1)-(0:L-1));At=[At;T;-T];bt=[bt;repmat(.0035-1e-6,2*numel(bad),1)];
  end
 end
 if max(bounds)<=.35-1e-5&&peak<=.0035-1e-6,success=true;break;end
end
info=struct('exitflag',flag,'iterations',iteration,'certificate_pass',success,'method','QP with inscribed eight-facet frequency constraints, low-frequency suppression, temporal peak cuts and continuous-bound refinement');
end
function [A,b]=polygon(E,radius)
A=[];for theta=(0:7)*2*pi/8,A=[A;real(exp(-1i*theta)*E)];end
b=ones(size(A,1),1)*radius*cos(pi/8);
end
function [b,allowance,imax]=certificate(w,f)
h=conv(w(:),[0;f(:)]);N=16384;v=abs(fft(h,N));[v,ii]=max(v(1:N/2+1));imax=ii-1;allowance=pi/N*sum((0:numel(h)-1)'.*abs(h));b=v+allowance;
end
function z=metrics(d,e,u,fs)
i=2*fs+1:numel(d);[b,a]=butter(3,[180 1000]/(fs/2));db=filtfilt(b,a,d);eb=filtfilt(b,a,e);
z=struct('overall_db',20*log10(std(d(i))/std(e(i))),'band_db',20*log10(std(db(i))/std(eb(i))),'outband_db',20*log10(std(d(i)-db(i))/std(e(i)-eb(i))),'peak_dac',max(abs(u)));
end
function writejson(p,r)
f=fopen(p,'w');assert(f>=0);fprintf(f,'%s\n',jsonencode(r,PrettyPrint=true));fclose(f);
end
function h=filehash(p)
f=fopen(p,'rb');assert(f>=0);v=fread(f,inf,'*uint8');fclose(f);md=java.security.MessageDigest.getInstance('SHA-256');md.update(v);h=lower(reshape(dec2hex(typecast(md.digest(),'uint8'),2)',1,[]));
end

function selftest()
% Independent checks of constraint geometry, feedback certification and peak cuts.
rng(171117);L=8;H=eye(L);p=.08*(-1).^(0:L-1)';X={.2*randn(2048,1)};F={20,18};
[w,info]=solve_constrained(H,p,F,X,true);
assert(info.exitflag>0&&info.certificate_pass&&abs(sum(w))<1e-8);
assert(max(abs(filter(w,1,X{1})))<=.0035+1e-8);
for k=1:numel(F)
 bound=certificate(w,F{k});dense=max(abs(fft(conv(w,[0;F{k}]),2^20)));
 assert(dense<=bound+1e-12&&bound<=.35);
end
[A,b]=polygon(1,.35);theta=(0:7)'*2*pi/8+pi/8;vertices=.35*exp(1i*theta);
% Check each exact inscribed-polygon vertex against the analytic face distances.
for z=vertices.',assert(all(real(exp(-1i*(0:7)'*pi/4)*z)<=.35*cos(pi/8)+1e-12));end
assert(all(abs(A)<=1)&&numel(b)==8);
x=randn(20000,1);truth=[.02;-.015;.006;zeros(5,1)];d=-filter([0;1],1,filter(truth,1,x));record=struct('x',x,'d',d);
[R,q,~]=pooled(record,{1},L,24000,0);fit=R\q;
assert(norm(fit-truth)/norm(truth)<.02,'Correlation orientation or frame delay mismatch');
fprintf('REFERENCE_IMPROVED_SELFTEST_PASS geometry certificate zero_dc temporal_peak objective_sign\n');
end
