"""Bit-true integer model of anc_fxlms_24k_bram live ANC (legacy and NLMS).

Mirrors kr260_dma/fpga/rtl/anc_fxlms_24k_bram.sv: per sample, y = sat24(sum_k
sat24(w[k]*x[n-k]>>23)) over CTRL_LEN with PRE-update weights; xf =
sat24(sum_{k<PATH_LEN} sat24(shat[k]*x[n-k]>>23)); then the update over all
CTRL_LEN taps using xf_hist (newest first). >> is floor (arithmetic) shift.
Legacy:  w += sat24((MU * sat24(e*xf >> 23)) >> 23), MU = 280.
NLMS (mu>0): P = EPS + sum sat24(xf^2>>23) over the xf window,
  q = floor((mu<<23)/max(P,1024)), g = min(8388607, q >> (23-F)),
  w += sat24((g * sat24((e*xf + 2^22) >> 23) + 2^(F-1)) >> F), F=19.
Weights saturate to 24 bits (satcoef).
"""
import numpy as np
LO,HI=-(1<<23),(1<<23)-1
def sat(v):return np.clip(v,LO,HI)
class FxLMS:
    def __init__(self,shat,mu_nlms=0,path=750,ctrl=1050,mu_legacy=280,frac=19,eps=1):
        self.s=np.asarray(shat,np.int64);assert len(self.s)==path
        self.P,self.C,self.mu,self.MU,self.F,self.eps=path,ctrl,int(mu_nlms),mu_legacy,frac,eps
        self.nlms=0<self.mu<(1<<23)
        self.w=np.zeros(ctrl,np.int64);self.x=np.zeros(ctrl,np.int64);self.xf=np.zeros(ctrl,np.int64)
        self.pwr=0;self.gain=0
    def forward(self,x):
        """Shift x in, return y (pre-update weights), compute and store new xf."""
        self.x=np.roll(self.x,1);self.x[0]=x
        y=int(sat(np.sum(sat((self.w*self.x)>>23))))
        xf=int(sat(np.sum(sat((self.s*self.x[:self.P])>>23))))
        self._old=int(self.xf[-1]);self.xf=np.roll(self.xf,1);self.xf[0]=xf
        return y
    def update(self,e):
        if self.nlms:
            xf=int(self.xf[0]);old=self._old
            self.pwr+=int(sat(xf*xf>>23))-int(sat(old*old>>23))
            q=(self.mu<<23)//max(self.pwr+self.eps,1024)
            self.gain=min(HI,q>>(23-self.F))
            p=sat((e*self.xf+(1<<22))>>23)
            dw=sat((self.gain*p+(1<<(self.F-1)))>>self.F)
        else:
            p=sat((e*self.xf)>>23);dw=sat((self.MU*p)>>23)
        self.w=sat(self.w+dw)
    def step(self,x,e):
        y=self.forward(x);self.update(e);return y
