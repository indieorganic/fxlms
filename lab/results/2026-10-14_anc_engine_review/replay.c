/* Diagnostic harness for temporary configured copies of the vendored C core.
 * No board access. Input: 750 int16 SHAT words, then interleaved Q15 x/e.
 * In replay mode e is fixed recorded data: output is NOT an attenuation claim.
 */
#include "anc_core.h"
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <math.h>
extern uint64_t review_updates, review_nonzero, review_max_product;
int main(int argc,char **argv) {
    if(argc<4) return 2;
    FILE *in=fopen(argv[1],"rb"),*out=fopen(argv[2],"wb");
    if(!in||!out) return 3;
    int limit=atoi(argv[3]),closed=argc>4?atoi(argv[4]):0;
    double scale=argc>5?atof(argv[5]):0.5;
    int delay=argc>6?atoi(argv[6]):0;
    int output_limit=argc>8?atoi(argv[8]):0;
    int16_t sh[ANC_SHAT_TAPS],pair[2];
    double history[2048]={0};
    if(fread(sh,2,ANC_SHAT_TAPS,in)!=ANC_SHAT_TAPS)return 4;
    anc_set_shat(sh,ANC_SHAT_TAPS);anc_init();
    FILE *vectors=argc>7?fopen(argv[7],"w"):NULL;
    if(vectors) {
        fprintf(vectors,"0 %d\n",limit);
        for(unsigned k=0;k<ANC_SHAT_TAPS;k++)fprintf(vectors,"%d\n",sh[k]);
        for(unsigned k=0;k<ANC_NUM_TAPS;k++)fprintf(vectors,"0\n");
    }
    unsigned n=0,nonzero_y=0,peak=0,limited=0,error_clipped=0,tail_count=0;double sy=0,se=0,sd=0;
    int32_t tm[ANC_TM_COUNT],weights[ANC_NUM_TAPS];
    while(fread(pair,2,2,in)==2 && (limit==0 || (int)n<limit)) {
        int e=pair[1];
        if(closed) {
            double response=0;
            for(unsigned k=0;k<ANC_SHAT_TAPS;k++)
                response+=(double)sh[k]/32768*history[(n-k-1-delay)&2047];
            e=(int)lrint(pair[1]+scale*response);
            if(e>32767){e=32767;error_clipped++;}
            if(e< -32768){e=-32768;error_clipped++;}
        }
        int16_t y=anc_process(pair[0],(int16_t)e);
        history[n&2047]=y;
        if(output_limit && abs(y)>output_limit) {
            history[n&2047]=y>0?output_limit:-output_limit;
            limited++;
        }
        fwrite(&y,2,1,out);
        if(vectors) {
            anc_get_telemetry(tm,ANC_TM_COUNT);
            fprintf(vectors,"%d %d %d",pair[0],e,y);
            for(unsigned k=0;k<ANC_TM_COUNT;k++)fprintf(vectors," %d",tm[k]);
            fprintf(vectors," %u\n",n+1);
        }
        if(y) nonzero_y++;
        if(abs(y)>(int)peak) peak=abs(y);
        if(limit && (int)n>=limit-48000) {sy+=(double)y*y;se+=(double)e*e;sd+=(double)pair[1]*pair[1];tail_count++;}
        n++;
    }
    anc_get_telemetry(tm,ANC_TM_COUNT);anc_get_weights(weights,ANC_NUM_TAPS);
    if(vectors) {
        for(unsigned k=0;k<ANC_NUM_TAPS;k++)fprintf(vectors,"%d\n",weights[k]);
        fclose(vectors);
    }
    unsigned active=0;int32_t wp=0;
    for(unsigned k=0;k<ANC_NUM_TAPS;k++){if(weights[k])active++;if(abs(weights[k])>wp)wp=abs(weights[k]);}
    printf("{\"samples\":%u,\"nonzero_outputs\":%u,\"peak_y_q15\":%u,\"active_weights\":%u,\"peak_weight_int\":%d,\"weight_q\":%d,\"updates\":%llu,\"nonzero_updates\":%llu,\"max_ed_fxd_product\":%llu,\"tail_y_rms_q15\":%.9g,\"tail_error_rms_q15\":%.9g,\"plant_limited_samples\":%u,\"error_clipped_samples\":%u,\"model_reduction_db\":",n,nonzero_y,peak,active,wp,ANC_WEIGHT_Q,(unsigned long long)review_updates,(unsigned long long)review_nonzero,(unsigned long long)review_max_product,sqrt(sy/(tail_count?tail_count:1)),sqrt(se/(tail_count?tail_count:1)),limited,error_clipped);
    if(closed && se==0) printf("null");
    else printf("%.9g",closed?10*log10((sd+1e-20)/(se+1e-20)):0);
    printf(",\"quantized_zero_error\":%s,\"telemetry\":[",closed&&se==0?"true":"false");
    for(unsigned k=0;k<ANC_TM_COUNT;k++)printf("%s%d",k?",":"",tm[k]);
    printf("]}\n");
    fclose(in);fclose(out);return 0;
}
