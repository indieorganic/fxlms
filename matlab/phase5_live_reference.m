function result=phase5_live_reference(x, shat, s, delay, disturbance, ctrl_len)
% Independent causal sample model of the live wrapper (fixed settled gain).
% ADC error n is available before command y[n]; S sees y[n-delay].
% ctrl_len must match the RTL's CTRL_LEN (config.svh's P5_CTRL) for the
% caller's run -- default 1050 matches sim/run_phase5_synthetic.sh's
% gen_phase5_synthetic_vectors(...,750,1050) call.
if nargin < 6, ctrl_len = 1050; end
L=numel(shat);C=ctrl_len;ns=numel(x);q=int64(8388607);
xh=zeros(C,1,'int64');fh=xh;w=xh;vh=zeros(L,1,'int64');
y=zeros(ns,1,'int64');e=y;d=y;
for n=1:ns
    xh=[int64(x(n));xh(1:end-1)];
    v=int64(0);if n>delay,v=mul(y(n-delay),q);end
    vh=[v;vh(1:end-1)];
    z=dotq(s,vh);
    d(n)=mul(dotq(s,xh(13:12+numel(s))),int64(4194304));
    if nargin>=5 && ~isempty(disturbance), d(n)=int64(disturbance(n)); end
    e(n)=sat(d(n)-z);
    y(n)=dotq(w,xh);
    fh=[dotq(shat,xh(1:L));fh(1:end-1)];
    w=sat(w+mul(int64(280),mul(e(n),fh)));
end
window=max(1,ns-11999):ns;
result=struct('y',y,'e',e,'d',d,'w',w,'nr_db', ...
    10*log10(sum(double(d(window)).^2)/sum(double(e(window)).^2)));
end
function y=sat(x),y=max(int64(-8388608),min(int64(8388607),x));end
function y=mul(a,b),y=sat(bitshift(int64(a).*int64(b),-23));end
function y=dotq(a,b),y=sat(sum(mul(a,b),'native'));end
