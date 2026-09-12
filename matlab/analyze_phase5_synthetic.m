function summary=analyze_phase5_synthetic(outdir,scenarios,ctrl_len)
% Cross-check the serial DUT capture with an independent causal MATLAB loop.
% ctrl_len must match the RTL's CTRL_LEN (config.svh's P5_CTRL) for the run
% being analyzed -- default 1050 matches sim/run_phase5_synthetic.sh's
% gen_phase5_synthetic_vectors(...,750,1050) call.
summary=struct; summary.hardware_status='NOT_RUN';
summary.hardware_remaining={'MMCM/timing closure','codec/electrical tests','DMA VIP/DDR','30-minute endurance','acoustic demonstration'};
if nargin<2,scenarios={'white','tone','known'};end
if nargin<3,ctrl_len=1050;end
s=zeros(750,1,'int64');s([4 12 30])=[4194304;-2097152;1048576];
seff=[zeros(3,1,'int64');s(1:end-3)];
for i=1:numel(scenarios)
    name=scenarios{i};d=fullfile(outdir,['serial_' name]);
    if ~exist(fullfile(d,'serial_anc.csv'),'file'),continue;end
    a=readmatrix(fullfile(d,'serial_anc.csv'));
    coeff=readmatrix(fullfile(d,'serial_shat.csv'));shat=int64(coeff(:,2));
    r=phase5_live_reference(int64(a(:,2)),shat,s,3,int64(a(:,3)),ctrl_len);
    save(fullfile(d,'reference.mat'),'r');
    mismatches_y=nnz(r.y~=int64(a(:,5))); mismatches_e=nnz(r.e~=int64(a(:,4)));
    first=find(r.e~=int64(a(:,4)) | r.y~=int64(a(:,5)),1);
    if ~isempty(first),fprintf('FIRST_DIFF n=%d e=%d/%d y=%d/%d\n',first,a(first,4),r.e(first),a(first,5),r.y(first));end
    window=max(1,size(a,1)-11999):size(a,1);
    nr=10*log10(sum(a(window,3).^2)/sum(a(window,4).^2));
    nmse=10*log10(sum(double(shat-seff).^2)/sum(double(seff).^2));
    % Held-out independent seed: compare linear prediction powers, not the
    % training residual; floating-point convolution is only a quality metric.
    rng(101,'twister');probe=0.125*(2*rand(24000,1)-1);
    truth=filter(double(seff)/2^23,1,probe);
    prediction=filter(double(shat)/2^23,1,probe);
    prediction_db=10*log10(sum(truth.^2)/sum((truth-prediction).^2));
    full_run=size(a,1)>=48000;
    quality_pass=~full_run || (nmse<=-30 && prediction_db>=25);
    if ~strcmp(name,'white'),quality_pass=quality_pass && (~full_run || nr>=10);end
    summary.(name)=struct('samples',size(a,1),'y_mismatches',mismatches_y, ...
        'e_mismatches',mismatches_e,'nr_db',nr,'reference_nr_db',r.nr_db, ...
        'shat_nmse_db',nmse,'held_out_prediction_db',prediction_db, ...
        'quality_pass',quality_pass,'arithmetic_pass',mismatches_y==0 && mismatches_e==0);
    fprintf('PHASE5_ANALYSIS %s y_mismatch=%d e_mismatch=%d NR=%.3f ref=%.3f NMSE=%.3f heldout=%.3f\n', ...
        name,mismatches_y,mismatches_e,nr,r.nr_db,nmse,prediction_db);
end
d=fullfile(outdir,'serial_tone');
if exist(fullfile(d,'reid_anc.csv'),'file')
    a=readmatrix(fullfile(d,'reid_anc.csv'));c=readmatrix(fullfile(d,'reid_shat.csv'));
    h=int64(c(:,2));r=phase5_live_reference(int64(a(:,2)),h,-s,3,int64(a(:,3)),ctrl_len);
    nmse=10*log10(sum(double(h+seff).^2)/sum(double(seff).^2));
    pass=all(r.y==int64(a(:,5))) && all(r.e==int64(a(:,4)));
    if size(a,1)>=48000,pass=pass && nmse<=-30 && r.nr_db>=10;end
    summary.reidentification=struct('pass',pass,'nr_db',r.nr_db,'shat_nmse_db',nmse);
    fprintf('PHASE5_REID_ANALYSIS pass=%d NR=%.3f NMSE=%.3f\n',pass,r.nr_db,nmse);
end
f=fopen(fullfile(outdir,'summary.json'),'w');fprintf(f,'%s\n',jsonencode(summary));fclose(f);
if isfield(summary,'reidentification'),assert(summary.reidentification.pass,'Re-identification failed');end
for i=1:numel(scenarios)
    name=scenarios{i};if ~isfield(summary,name),continue;end
    assert(summary.(name).arithmetic_pass,'Phase 5 %s arithmetic mismatch',name);
    assert(summary.(name).quality_pass,'Phase 5 %s quality threshold failed',name);
end
end
