/* [e,u,stats] = compare_algorithms_mex(x0,d0,shat,S,F,mode,mu)
 * mode0 current Q1.23; mode1 floating fixed step; mode2 normalized/leaky.
 * Raw ADC units at ports; physical gain -1/128, input gains0.5.
 * All modes retain the same measured plant and one-frame command scheduling.
 */
#include "mex.h"
#include <stdint.h>
#include <math.h>
#include <stdlib.h>
#define L 1050
#define K 750
static int32_t sat(int64_t x){return x>8388607?8388607:x< -8388608?-8388608:(int32_t)x;}
static int32_t mul(int32_t a,int32_t b){int64_t z=(int64_t)a*b;return sat(z>=0?z/8388608:-((-z+8388607)/8388608));}
static double bound(double x){return fmax(-1,fmin(8388607.0/8388608,x));}
void mexFunction(int nlhs,mxArray *plhs[],int nrhs,const mxArray *prhs[]){
 if(nrhs!=7||nlhs!=3)mexErrMsgIdAndTxt("anc:args","Seven inputs and three outputs required.");
 for(int i=0;i<7;i++)if(!mxIsDouble(prhs[i])||mxIsComplex(prhs[i]))mexErrMsgIdAndTxt("anc:type","Real double input required.");
 size_t N=mxGetNumberOfElements(prhs[0]),M=mxGetNumberOfElements(prhs[3]);
 if(!N||mxGetNumberOfElements(prhs[1])!=N||mxGetNumberOfElements(prhs[2])!=K||!M||mxGetNumberOfElements(prhs[4])!=M)mexErrMsgIdAndTxt("anc:shape","Wrong lengths.");
 const double *x0=mxGetPr(prhs[0]),*d0=mxGetPr(prhs[1]),*ss=mxGetPr(prhs[2]),*S=mxGetPr(prhs[3]),*F=mxGetPr(prhs[4]);int mode=(int)mxGetScalar(prhs[5]);double mu=mxGetScalar(prhs[6]);
 int32_t sh[K],w[L]={0},x[L]={0},f[L]={0},previous=0;
 double wf[L]={0},xf[L]={0},ff[L]={0};double *uh=mxCalloc(M,sizeof(double));
 for(int k=0;k<K;k++)sh[k]=(int32_t)ss[k];
 plhs[0]=mxCreateDoubleMatrix(N,1,mxREAL);plhs[1]=mxCreateDoubleMatrix(N,1,mxREAL);plhs[2]=mxCreateDoubleMatrix(1,8,mxREAL);
 double *E=mxGetPr(plhs[0]),*U=mxGetPr(plhs[1]),*st=mxGetPr(plhs[2]);size_t head=0;int tripped=0;
 for(size_t n=0;n<N;n++){
  int32_t cmd=mul(previous,-65536);int clipped=(cmd>65536||cmd< -65536);if(clipped)st[0]++;cmd=cmd>65536?65536:cmd< -65536?-65536:cmd;
  if(abs(cmd)>=58982)tripped=1;if(tripped)cmd=0;
  U[n]=cmd/8388608.0;uh[head]=U[n];double xr=x0[n],er=d0[n];
  for(size_t k=0;k<M;k++){size_t j=(head+M-k)%M;xr+=F[k]*uh[j];er+=S[k]*uh[j];}
  E[n]=er;if(fabs(xr)>=1||fabs(er)>=1)st[1]++;
  int32_t xx=sat((int64_t)floor(bound(xr)*8388608)),ee=sat((int64_t)floor(bound(er)*8388608));xx=xx>=0?xx/2:-((-xx+1)/2);ee=ee>=0?ee/2:-((-ee+1)/2);
  if(mode==0){
   for(int k=L-1;k>0;k--){x[k]=x[k-1];f[k]=f[k-1];}x[0]=xx;
   int64_t yy=0,fx=0;for(int k=0;k<L;k++)yy+=mul(w[k],x[k]);for(int k=0;k<K;k++)fx+=mul(sh[k],x[k]);previous=sat(yy);f[0]=sat(fx);
   for(int k=0;k<L;k++){int32_t inner=mul(ee,f[k]),delta=mul(280,inner);st[3]+=delta==0;st[4]+=delta== -1;st[5]+=(delta!=0&&delta!= -1);st[6]+=llabs((int64_t)280*inner)<8388608;int64_t next=(int64_t)w[k]+delta;st[7]+=(next>8388607||next< -8388608);w[k]=sat(next);}
  } else {
   for(int k=L-1;k>0;k--){xf[k]=xf[k-1];ff[k]=ff[k-1];}xf[0]=xx/8388608.0;
   double yy=0,fx=0,energy=0;for(int k=0;k<L;k++)yy+=wf[k]*xf[k];for(int k=0;k<K;k++)fx+=ss[k]/8388608.0*xf[k];ff[0]=bound(fx);previous=sat((int64_t)floor(bound(yy)*8388608));
   for(int k=0;k<L;k++)energy+=ff[k]*ff[k];double step=mode==2?fmin(1000,mu/fmax(1e-10,energy)):mu;
   if(!(mode==2&&clipped))for(int k=0;k<L;k++){double delta=step*(ee/8388608.0)*ff[k];double next=(mode==2?1-1e-7:1)*wf[k]+delta;st[6]+=fabs(delta)<1.0/8388608;st[7]+=(next>8388607.0/8388608||next< -1);wf[k]=bound(next);}
  }
  head=(head+1)%M;
 }
 st[2]=tripped;mxFree(uh);
}
