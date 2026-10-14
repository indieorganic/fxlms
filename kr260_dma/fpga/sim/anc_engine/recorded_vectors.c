/* Replay a measured Q15 input fixture; output activity is not attenuation. */
#include "anc_core.h"
#include <stdio.h>
#include <stdlib.h>
int main(int argc,char **argv) {
    if(argc!=3) return 2;
    FILE *s=fopen(argv[1],"r"),*in=fopen(argv[2],"r");
    if(!s||!in) return 2;
    int16_t sh[ANC_SHAT_TAPS]; int v,x,e; int32_t tm[ANC_TM_COUNT],w[ANC_NUM_TAPS];
    for(unsigned k=0;k<ANC_SHAT_TAPS;k++){if(fscanf(s,"%d",&v)!=1)return 3;sh[k]=v;}
    anc_set_shat(sh,ANC_SHAT_TAPS);anc_init();
    printf("0 24000\n");
    for(unsigned k=0;k<ANC_SHAT_TAPS;k++)printf("%d\n",sh[k]);
    for(unsigned k=0;k<ANC_NUM_TAPS;k++)puts("0");
    unsigned activity=0;
    for(unsigned j=0;j<24000;j++) {
        if(fscanf(in,"%d %d",&x,&e)!=2)return 3;
        int y=anc_process(x,e);activity+=y!=0;anc_get_telemetry(tm,ANC_TM_COUNT);
        printf("%d %d %d",x,e,y);
        for(unsigned k=0;k<ANC_TM_COUNT;k++)printf(" %d",tm[k]);
        printf(" %u\n",j+1);
    }
    anc_get_weights(w,ANC_NUM_TAPS);
    for(unsigned k=0;k<ANC_NUM_TAPS;k++)printf("%d\n",w[k]);
    fprintf(stderr,"RECORDED_ACTIVITY q=%d nonzero_outputs=%u\n",ANC_WEIGHT_Q,activity);
    return ANC_WEIGHT_Q==24 ? activity<20000 : activity!=0;
}
