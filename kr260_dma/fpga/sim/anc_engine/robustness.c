/* Model-only closed loop. Measured effective SHAT, synthetic disturbance,
 * explicit extra transport delay, fractional delay, feedback and DAC limiting.
 * Not an acoustic acceptance result. Units are gained Q15 core boundaries. */
#include "anc_core.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
static int16_t clip(double v) { return v>32767?32767:v< -32768?-32768:(int16_t)lrint(v); }
static uint32_t rng=17;
static double noise(void) { rng^=rng<<13;rng^=rng>>17;rng^=rng<<5;return (rng/(double)UINT32_MAX)*2-1; }
int main(int argc,char **argv) {
 if(argc!=4)return 2;
 FILE *f=fopen(argv[1],"r");if(!f)return 2;
 int16_t sh[ANC_SHAT_TAPS];unsigned h;
 for(unsigned k=0;k<ANC_SHAT_TAPS;k++) {if(fscanf(f,"%x",&h)!=1)return 2;int32_t q=(h&0x800000)?(int32_t)(h|0xff000000):h;sh[k]=clip((q/256.)*.5);}
 fclose(f);anc_set_shat(sh,ANC_SHAT_TAPS);anc_init();
 int scenario=atoi(argv[2]),n=atoi(argv[3]);
 double gain=scenario==1?.5:scenario==2?2:scenario==3?-1:1;
 int delay=scenario==4?2:scenario==5?8:0;
 double fraction=scenario==6?.5:0;
 double src[4096]={0},ys[4096]={0},lp=0,hp=0;
 double off=0,on=0,peak=0;unsigned clipped=0,limited=0;
 for(int i=0;i<n;i++) {
   lp+=.2*(noise()-lp);hp+=.04*(lp-hp);
   double x=500*sin(2*M_PI*300*i/ANC_FS_HZ)+400*sin(2*M_PI*440*i/ANC_FS_HZ)+300*sin(2*M_PI*600*i/ANC_FS_HZ)+1000*(lp-hp);
   if(scenario==8 && i>n/2 && i<n*3/4)x*=4;
   src[i&4095]=x;
   double disturbance=.3*src[(i-60)&4095],plant=0;
   for(int k=0;k<ANC_SHAT_TAPS;k++) {
     double v=(1-fraction)*ys[(i-1-delay-k)&4095]+fraction*ys[(i-2-delay-k)&4095];
     if(scenario==10)v+=.3*ys[(i-21-k)&4095];
     plant+=sh[k]/32768.*v*gain;
   }
   double e=disturbance+plant;
   double ref=x+(scenario==7?.2*ys[(i-20)&4095]:0);
   if(scenario==9 && i>n/2 && i<n*3/4)ref*=.01;
   if(fabs(e)>32767 || fabs(ref)>32767)clipped++;
   int16_t y=anc_process(clip(ref),clip(e));
   double limit=scenario==11?512:16384;
   if(abs(y)>limit)limited++;
   ys[i&4095]=fmin(limit,fmax(-limit,y));
   if(fabs(y)>peak)peak=fabs(y);
   if(i>=n/2){off+=disturbance*disturbance;on+=e*e;}
 }
 int32_t w[ANC_NUM_TAPS],tm[ANC_TM_COUNT];anc_get_weights(w,ANC_NUM_TAPS);anc_get_telemetry(tm,ANC_TM_COUNT);
 long long wpeak=0;for(int k=0;k<ANC_NUM_TAPS;k++)if(llabs(w[k])>wpeak)wpeak=llabs(w[k]);
 printf("{\"scenario\":%d,\"samples\":%d,\"mu_q15\":%d,\"reduction_db\":%.9g,\"core_y_peak\":%.0f,\"limiter_count\":%u,\"adc_clipping\":%u,\"weight_peak\":%lld,\"sat_out\":%d,\"sat_aux\":%d,\"weight_clamps\":%d}\n",scenario,n,ANC_MU_Q15,10*log10(fmax(off,1e-20)/fmax(on,1e-20)),peak,limited,clipped,wpeak,tm[0],tm[1],tm[2]);
 return 0;
}
