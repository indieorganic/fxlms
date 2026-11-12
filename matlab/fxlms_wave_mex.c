/* Existing Q1.23 core plus optional measured floating electroacoustic plant.
 * [y,u,e,x,stats]=fxlms_wave_mex(x0,d0,shat,S,F,gain,limit,closed_loop)
 * Replay x0/d0 are exact Q23 integers. Closed-loop x0/d0 are raw ADC FS;
 * accepted DAC command uses previous controller output (one audio frame).
 */
#include "mex.h"
#include <stdint.h>
#include <math.h>
#define L 1050
#define K 750
static int32_t sat(int64_t x){return x>8388607?8388607:x< -8388608?-8388608:(int32_t)x;}
static int32_t mul(int32_t a,int32_t b){int64_t z=(int64_t)a*b;return sat(z>=0?z/8388608:-((-z+8388607)/8388608));}
void mexFunction(int nlhs,mxArray *plhs[],int nrhs,const mxArray *prhs[]){
 if(nrhs!=8||nlhs!=5)mexErrMsgIdAndTxt("fxlms:args","Eight inputs and five outputs required.");
 for(int k=0;k<8;k++)if(!mxIsDouble(prhs[k])||mxIsComplex(prhs[k]))mexErrMsgIdAndTxt("fxlms:type","Real doubles required.");
 size_t N=mxGetNumberOfElements(prhs[0]),M=mxGetNumberOfElements(prhs[3]);
 if(!N||mxGetNumberOfElements(prhs[1])!=N||mxGetNumberOfElements(prhs[2])!=K||!M||mxGetNumberOfElements(prhs[4])!=M)mexErrMsgIdAndTxt("fxlms:shape","Invalid dimensions.");
 const double *x0=mxGetPr(prhs[0]),*d0=mxGetPr(prhs[1]),*ss=mxGetPr(prhs[2]),*S=mxGetPr(prhs[3]),*F=mxGetPr(prhs[4]);
 int32_t gain=(int32_t)mxGetScalar(prhs[5]),limit=(int32_t)mxGetScalar(prhs[6]);int closed=mxGetScalar(prhs[7])!=0;
 int32_t sh[K],w[L]={0},xh[L]={0},fh[L]={0},previous=0;double *uh=mxCalloc(M,sizeof(double));
 for(int k=0;k<K;k++)sh[k]=(int32_t)ss[k];
 for(int k=0;k<4;k++)plhs[k]=mxCreateDoubleMatrix(N,1,mxREAL);plhs[4]=mxCreateDoubleMatrix(1,3,mxREAL);
 double *Y=mxGetPr(plhs[0]),*U=mxGetPr(plhs[1]),*E=mxGetPr(plhs[2]),*X=mxGetPr(plhs[3]),*stats=mxGetPr(plhs[4]);
 size_t head=0;int tripped=0;
 for(size_t n=0;n<N;n++){
  int32_t cmd=mul(previous,gain);if(cmd>limit){cmd=limit;stats[0]++;}if(cmd< -limit){cmd=-limit;stats[0]++;}
  if(cmd>=58982||cmd<= -58982)tripped=1;if(tripped)cmd=0;
  U[n]=cmd/8388608.0;uh[head]=U[n];double xr=x0[n],er=d0[n];
  if(closed){for(size_t k=0;k<M;k++){size_t j=(head+M-k)%M;xr+=F[k]*uh[j];er+=S[k]*uh[j];}}
  if(closed&&(fabs(xr)>=1||fabs(er)>=1))stats[1]++;
  X[n]=closed?xr:xr/8388608.0;E[n]=closed?er:er/8388608.0;
  int32_t xx=closed?sat((int64_t)floor(fmax(-1,fmin(1,xr))*8388608))/2:(int32_t)xr;
  int32_t ee=closed?sat((int64_t)floor(fmax(-1,fmin(1,er))*8388608))/2:(int32_t)er;
  // Signed Q16 gain0.5 uses arithmetic floor, including odd negative samples.
  if(closed){int32_t rx=sat((int64_t)floor(fmax(-1,fmin(1,xr))*8388608)),re=sat((int64_t)floor(fmax(-1,fmin(1,er))*8388608));xx=rx>=0?rx/2:-((-rx+1)/2);ee=re>=0?re/2:-((-re+1)/2);}
  for(int k=L-1;k>0;k--){xh[k]=xh[k-1];fh[k]=fh[k-1];}xh[0]=xx;
  int64_t yy=0,xf=0;for(int k=0;k<L;k++)yy+=mul(w[k],xh[k]);for(int k=0;k<K;k++)xf+=mul(sh[k],xh[k]);
  previous=sat(yy);fh[0]=sat(xf);Y[n]=previous;
  for(int k=0;k<L;k++)w[k]=sat((int64_t)w[k]+mul(280,mul(ee,fh[k])));
  head=(head+1)%M;
 }
 stats[2]=tripped;mxFree(uh);
}
