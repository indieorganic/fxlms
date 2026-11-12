/* Independent integer oracle / acoustic simulation for reference-only FIR.
 * [u,e,stats,xq] = reference_only_fir_mex(x,d,c,frac,ramp,limit,guard,S,F,closed)
 * x,d,S,F: raw FS / physical DAC units; c: signed 24-bit integer coefficients.
 * closed=0: u is the controller result without external scheduling.
 * closed=1: accepted DAC uses the previous result (one audio frame delay).
 * Products accumulate exactly in int64; ramp multiplication uses int128;
 * one final round-to-nearest, ties-to-even, followed by guard and limiter.
 */
#include "mex.h"
#include <stdint.h>
#include <math.h>
#include <stdlib.h>

static int64_t even_round(__int128 a, unsigned shift) {
    int neg=a<0; __int128 m=neg?-a:a, q=m>>shift;
    __int128 rem=m- (q<<shift), half=((__int128)1)<<(shift-1);
    if(rem>half || (rem==half && (q&1))) q++;
    return (int64_t)(neg?-q:q);
}
static int32_t adc(double x) {
    if(x>=8388607.0/8388608) return 8388607;
    if(x<=-1) return -8388608;
    return (int32_t)nearbyint(x*8388608);
}
void mexFunction(int nlhs,mxArray **out,int nrhs,const mxArray **in) {
    if(nrhs!=10 || nlhs!=4) mexErrMsgIdAndTxt("reference:args","10 inputs, 4 outputs required");
    for(int i=0;i<10;i++) if(!mxIsDouble(in[i]) || mxIsComplex(in[i]))
        mexErrMsgIdAndTxt("reference:type","Real double inputs required");
    size_t N=mxGetNumberOfElements(in[0]), L=mxGetNumberOfElements(in[2]), M=mxGetNumberOfElements(in[7]);
    int frac=(int)mxGetScalar(in[3]), step=(int)mxGetScalar(in[4]);
    int limit=(int)mxGetScalar(in[5]), guard=(int)mxGetScalar(in[6]), closed=(int)mxGetScalar(in[9]);
    if(!N || !L || L>1050 || mxGetNumberOfElements(in[1])!=N || !M || mxGetNumberOfElements(in[8])!=M ||
       frac<0 || frac>30 || step<1 || step>65536 || limit<1 || limit>8388607 || guard<1 || guard>8388607 || (closed!=0 && closed!=1))
        mexErrMsgIdAndTxt("reference:range","Invalid dimensions/configuration");
    const double *x=mxGetPr(in[0]),*d=mxGetPr(in[1]),*c=mxGetPr(in[2]),*S=mxGetPr(in[7]),*F=mxGetPr(in[8]);
    int32_t *coef=mxCalloc(L,sizeof(int32_t)),*hist=mxCalloc(L,sizeof(int32_t));
    double *uh=mxCalloc(M,sizeof(double));
    for(size_t k=0;k<L;k++) {
        if(!isfinite(c[k]) || c[k]!=floor(c[k]) || c[k]<-8388608 || c[k]>8388607)
            mexErrMsgIdAndTxt("reference:coef","Coefficients must be signed 24-bit integers");
        coef[k]=(int32_t)c[k];
    }
    out[0]=mxCreateDoubleMatrix(N,1,mxREAL);out[1]=mxCreateDoubleMatrix(N,1,mxREAL);
    out[2]=mxCreateDoubleMatrix(1,7,mxREAL);out[3]=mxCreateDoubleMatrix(N,1,mxREAL);
    double *u=mxGetPr(out[0]),*e=mxGetPr(out[1]),*st=mxGetPr(out[2]),*xq=mxGetPr(out[3]);
    size_t head=0,ph=0;int32_t previous=0;int ramp=0,fault=0;
    for(size_t n=0;n<N;n++) {
        double xr=x[n], er=d[n];
        if(closed) {
            u[n]=previous/8388608.0;uh[ph]=u[n];
            size_t j=ph;for(size_t k=0;k<M;k++){xr+=F[k]*uh[j];er+=S[k]*uh[j];j=j?j-1:M-1;}
            ph=(ph+1)%M;
        }
        e[n]=er;st[6]+=fabs(er)>=1;int32_t xx=adc(xr);xq[n]=xx;
        if(xx==8388607 || xx==-8388608){st[1]++;fault=1;if(!st[4])st[4]=n+1;}
        int32_t v=0;
        if(!fault){
            hist[head]=xx;int64_t acc=0;size_t j=head;
            for(size_t k=0;k<L;k++){acc+=(int64_t)coef[k]*hist[j];j=j?j-1:L-1;}
            head=(head+1)%L;ramp=step>65536-ramp?65536:ramp+step;
            if(fabs((double)acc)>st[5])st[5]=fabs((double)acc);
            int64_t z=even_round((__int128)acc*ramp,(unsigned)(frac+16));
            if(fabs((double)z)>st[3])st[3]=fabs((double)z);
            if(z>=guard || z<=-guard){st[2]=1;fault=1;st[4]=n+1;}
            else {if(z>limit){z=limit;st[0]++;}if(z< -limit){z= -limit;st[0]++;}v=(int32_t)z;}
        }
        if(!closed)u[n]=v/8388608.0;
        previous=v;
    }
    mxFree(coef);mxFree(hist);mxFree(uh);
}
