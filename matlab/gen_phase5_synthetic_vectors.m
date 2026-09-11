function manifest = gen_phase5_synthetic_vectors(outdir, ns, path_len, ctrl_len)
% Deterministic Phase 5 inputs and an independent integer ID oracle.
% MATLAB integer operations specify arithmetic floor shifts; no floating
% arithmetic participates in the ID recurrence. Existing v2 outputs are intact.
if nargin < 1, outdir = 'phase5_vectors'; end
if nargin < 2, ns = 48000; end
if nargin < 3, path_len = 750; end
if nargin < 4, ctrl_len = 1050; end
assert(ns > 0 && path_len >= 32 && ctrl_len >= path_len && mod(ctrl_len,2)==0);
if ~exist(outdir,'dir'), mkdir(outdir); end
q = int64(2^23); rng(7,'twister');
probe = int64(floor((2*rand(ns,1)-1)*double(q)/8));
rng(19,'twister'); x = int64(floor((2*rand(ns,1)-1)*double(q)/8));
rng(31,'twister'); measurement_noise = int64(floor((2*rand(ns,1)-1)*128));
paths = zeros(path_len,6,'int64');
paths(1,2)=q/2; paths(8,3)=q/2;
paths([4 12 30],4)=[q/2;-q/4;q/8];
m=(0:path_len-9)'; h=exp(-m/40).*sin(2*pi*600*m/24000);
paths(9:end,5)=int64(round(h/sum(abs(h))*0.75*double(q)));
paths(path_len-8,6)=q/2;
writevec(outdir,'probe',probe); writevec(outdir,'x',x);
writevec(outdir,'measurement_noise',measurement_noise);
t=(0:ns-1)'/24000;
x_tone=int64(round(double(q)*(0.35*sin(2*pi*120*t)+0.25*sin(2*pi*240*t+0.2))));
writevec(outdir,'x_tone',x_tone);
for c=1:6
    prefix=sprintf('s%d',c-1); s=paths(:,c);
    writevec(outdir,[prefix '_true'],s);
    hist=zeros(path_len,1,'int64'); shat=hist;
    mic=zeros(ns,1,'int64'); zhat=mic; eid=mic; gain=mic;
    for n=1:ns
        hist=[probe(n);hist(1:end-1)];
        mic(n)=sat(sum(bitshift(s.*hist,-23),'native'));
        zhat(n)=sat(sum(bitshift(shat.*hist,-23),'native'));
        eid(n)=sat(mic(n)-zhat(n));
        power=int64(1)+sum(bitshift(hist.*hist,-23),'native');
        % Matches nlms_gain_div_q23: wide gain, denominator floor 1024.
        gain(n)=idivide(int64(838861)*q,max(power,int64(1024)),'floor');
        eu=bitshift(eid(n).*hist,-23);
        shat=sat(shat+bitshift(gain(n).*eu+int64(4194304),-23));
    end
    writevec(outdir,[prefix '_mic'],mic);
    writevec(outdir,[prefix '_zhat'],zhat);
    writevec(outdir,[prefix '_eid'],eid);
    writevec(outdir,[prefix '_shat'],shat);
    if any(s)
        nmse=10*log10(sum(double(shat-s).^2)/sum(double(s).^2));
        fprintf('PHASE5_ID_QUALITY %s nmse_db=%.3f\n',prefix,nmse);
        if ns>=48000,assert(nmse<=-30,'ID quality failed for %s',prefix);end
    else
        assert(~any(shat),'Zero plant learned nonzero coefficients');
    end
    f=fopen(fullfile(outdir,[prefix '_gain_int.txt']),'w'); fprintf(f,'%d\n',gain); fclose(f);
end
s_eff=zeros(path_len,1,'int64'); s_eff(4:end)=paths(1:end-3,4);
reference=phase5_live_reference(x_tone,s_eff,paths(:,4),3);
save(fullfile(outdir,'tone_reference.mat'),'reference');
fprintf('PHASE5_TONE_REFERENCE nr_db=%.3f\n',reference.nr_db);
manifest=struct('sample_rate',24000,'pl_hz',80000000,'audio_hz',24576000, ...
    'samples',ns,'path_len',path_len,'ctrl_len',ctrl_len,'mu_id',838861, ...
    'mu_anc',280,'prng','MATLAB twister','seeds',[7 19 31], ...
    'probe_peak',0.125,'power_floor',1024,'gain_format','signed wide Q23','id_increment_rounding','nearest, ties toward positive infinity', ...
    'cases',{{'zero','gain','delay','echoes','ringing','tail'}});
f=fopen(fullfile(outdir,'manifest.json'),'w');fprintf(f,'%s\n',jsonencode(manifest));fclose(f);
f=fopen(fullfile(outdir,'config.svh'),'w');
fprintf(f,'`define P5_NS %d\n`define P5_PATH %d\n`define P5_CTRL %d\n',ns,path_len,ctrl_len);fclose(f);
fprintf('PHASE5_VECTORS samples=%d path=%d ctrl=%d\n',ns,path_len,ctrl_len);
end
function y=sat(x)
y=max(int64(-8388608),min(int64(8388607),x));
end
function writevec(d,n,v)
f=fopen(fullfile(d,[n '_int.txt']),'w'); assert(f>=0); fprintf(f,'%d\n',v); fclose(f);
f=fopen(fullfile(d,[n '_hex.txt']),'w'); assert(f>=0);
fprintf(f,'%06X\n',uint32(mod(v,int64(2^24)))); fclose(f);
end
