#define main board_tool_main
#include "../kr260_anc_tool.c"
#undef main
#include <assert.h>
int main(void) {
 int32_t g;
 assert(!parse_gain("8388607",&g) && g==8388607);
 assert(!parse_gain("-8388608",&g) && g==-8388608);
 const char *bad[]={"8388608","-8388609","1x","","99999999999999999999","0.5"};
 for(unsigned i=0;i<sizeof bad/sizeof *bad;i++) assert(parse_gain(bad[i],&g));
 assert(default_gain("aurras-live")==0 && default_gain("aurras-record")==0);
 assert(default_gain("engine-record")==0 && default_gain("live")==8388607);
 size_t a,b,n;uint8_t good[]={0,1,1,0},fragment[]={0,1,0,1,0},empty[]={0,0};
 assert(marker_contract(good,4,&a,&b,&n) && a==1 && b==2 && n==2);
 assert(!marker_contract(fragment,5,&a,&b,&n) && n==2);
 assert(!marker_contract(empty,2,&a,&b,&n));
 assert(!marker_contract(empty,0,&a,&b,&n));
 int32_t taps[750]={1,-1};char path[]="/tmp/anc-manifest-XXXXXX";
 int fd=mkstemp(path);assert(fd>=0);FILE *f=fdopen(fd,"w");
 fprintf(f,"format=anc-coeff-v1\ntype=aurras_fir\nsample_rate=24000\ntaps=750\nfnv1a32=%08x\noutput_gain_q23=0\nref_gain_q16=65536\nerr_gain_q16=65536\nlimiter_q23=65536\nramp_step=0\n",coefficient_hash(taps,750));
 fclose(f);coef_manifest=path;manifest_limiter=65536;manifest_ramp=0;
 assert(!aurras_manifest_check(taps,750,0));
 assert(aurras_manifest_check(taps,750,1));
 taps[1]=0;assert(aurras_manifest_check(taps,750,0));unlink(path);
 uint32_t fake[1024]={0};regs=fake;fake[SW_VERSION/4]=VERSION_ENGINE2;
 assert(require_aurras_image());fake[SW_VERSION/4]=VERSION_ENGINE3;assert(!require_aurras_image());
 puts("SHARED_CONFIG_PASS");
}
