function check_model()
P=fileparts(mfilename('fullpath'));addpath(P);I=load(fullfile(P,'airplaneinterior_analysis/inputs.mat'));N=8192;x=I.x0(1:N)';d=I.d0(1:N)';
v=hex2dec(strtrim(splitlines(strtrim(fileread(fullfile(P,'capture_shat.hex'))))));v(v>=2^23)=v(v>=2^23)-2^24;
M=load(fullfile(fileparts(P),'2026-11-11_secondary_delay_validation/measured_paths.mat'));S=M.delay_error(:);F=M.delay_reference(:);g=-65536;lim=65536;
[y,u,e,xx,st]=fxlms_wave_mex(x,d,v,S,F,g,lim,1);assert(~st(3));
assert(max(abs(e-d-filter(S,1,u)))<1e-12);assert(max(abs(xx-x-filter(F,1,u)))<1e-12);
expected=max(-lim,min(lim,floor([0;y(1:end-1)]*g/2^23)))/2^23;assert(isequal(u,expected));
[y0,u0,e0,x0,st0]=fxlms_wave_mex(x,d,v,zeros(size(S)),zeros(size(F)),0,lim,1);
xq=floor(max(-8388608,min(8388607,floor(x*2^23)))/2);dq=floor(max(-8388608,min(8388607,floor(d*2^23)))/2);
[yr,~,~,~,~]=fxlms_wave_mex(xq,dq,v,S,F,0,lim,0);
assert(isequal(y0,yr)&&all(u0==0)&&isequal(e0,d)&&isequal(x0,x)&&all(st0==0));
r=struct('samples',N,'zero_plant_integer_replay_identity',true,'zero_output_identity',true,'one_frame_output_schedule',true,'secondary_and_feedback_convolution_match_matlab_filter',true);
fid=fopen(fullfile(P,'model_checks.json'),'w');fprintf(fid,'%s\n',jsonencode(r,PrettyPrint=true));fclose(fid);disp('MODEL_CHECKS_PASS');
end
