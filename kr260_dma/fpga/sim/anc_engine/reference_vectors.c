/* Independent upstream C oracle. Compiled against a configured temporary copy. */
#include "anc_core.h"
#include <math.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
static uint32_t rng=1234567;
static int noise(void) { rng^=rng<<13; rng^=rng>>17; rng^=rng<<5; return (int)(rng%12001)-6000; }
static int16_t clip(int n) { return n>32767?32767:n< -32768?-32768:n; }
int main(void) {
    int16_t sh[ANC_SHAT_TAPS], yh[2048]={0};
    int32_t w[ANC_NUM_TAPS], tm[ANC_TM_COUNT];
    unsigned total_wd=0,total_sup=0,total_sat=0;
    for(int c=0;c<5;c++) {
        int n=c==3?ANC_FS_HZ+100: c==2?ANC_FS_HZ/4+500:4000;
        for(unsigned k=0;k<ANC_SHAT_TAPS;k++) sh[k]=0;
        sh[8]=27853; sh[9]=3932; sh[10]=-1638;
        if(c==1) { for(unsigned k=0;k<ANC_SHAT_TAPS;k++) sh[k]=(int16_t)(noise()/80); sh[ANC_SHAT_TAPS-1]=8192; }
        if(c==2 || c==3) for(unsigned k=0;k<ANC_SHAT_TAPS;k++) sh[k]=0;
        if(c==4) for(unsigned k=0;k<ANC_SHAT_TAPS;k++) sh[k]=32767; // wide accumulator / saturation
        anc_set_shat(sh,ANC_SHAT_TAPS); anc_init();
        for(unsigned k=0;k<ANC_NUM_TAPS;k++) w[k]=c==2?(4<<ANC_WEIGHT_Q):0;
        anc_set_weights(w,ANC_NUM_TAPS);
        printf("%d %d\n",c,n);
        for(unsigned k=0;k<ANC_SHAT_TAPS;k++) printf("%d\n",sh[k]);
        for(unsigned k=0;k<ANC_NUM_TAPS;k++) printf("%d\n",w[k]);
        for(int j=0;j<n;j++) {
            int x=noise(),e=noise();
            if(c==0) { x=(int)(6000*sin(2*3.141592653589793*400*j/ANC_FS_HZ)); e=clip(x+(yh[(j-8)&2047]*27853+yh[(j-9)&2047]*3932-yh[(j-10)&2047]*1638)/32768); }
            if(c==2) { x=3000; e=20000; }
            if(c==3) { x=1000; e=4000; }
            if(c==4) { x=(j%100<50)?32767:-32768; e=(j&1)?32767:-32768; }
            int y=anc_process((int16_t)x,(int16_t)e); yh[j&2047]=(int16_t)y;
            anc_get_telemetry(tm,ANC_TM_COUNT);
            printf("%d %d %d",x,e,y);
            for(int k=0;k<ANC_TM_COUNT;k++) printf(" %d",tm[k]);
            printf(" %u\n",anc_get_sample_count());
        }
        anc_get_weights(w,ANC_NUM_TAPS);
        for(unsigned k=0;k<ANC_NUM_TAPS;k++) printf("%d\n",w[k]);
        total_wd+=tm[ANC_TM_WD_TRIPS];total_sup+=tm[ANC_TM_SUP_TRIPS];total_sat+=anc_get_sat_count();
    }
    fprintf(stderr,"C_ORACLE coverage watchdog=%u supervisor=%u saturations=%u\n",total_wd,total_sup,total_sat);
    #ifdef ENGINE_Q24
    return !total_sat || total_wd || total_sup;
#else
    return !(total_wd && total_sup && total_sat);
#endif
}
