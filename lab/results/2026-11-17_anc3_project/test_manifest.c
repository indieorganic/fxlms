#define main board_tool_main
#include "../../../kr260_dma/sw/kr260_anc3_tool.c"
#undef main
int main(int argc,char **argv) {
    if(argc!=3)return 2;
    int32_t *c=NULL;size_t n=0;
    if(read_hex24_lines(argv[1],&c,&n))return 2;
    coef_manifest=argv[2];ref_input_gain_q16=65536;manifest_limiter=65536;manifest_ramp=0;
    if(reference_manifest_check(c,n,8388607))return 3;
    if(!reference_manifest_check(c,n,0))return 4;
    ref_input_gain_q16=32768;
    if(!reference_manifest_check(c,n,8388607))return 5;
    ref_input_gain_q16=65536;
    if(!reference_manifest_check(c,n-1,8388607))return 6;
    c[0]^=1;
    if(!reference_manifest_check(c,n,8388607))return 7;
    c[0]^=1;manifest_limiter=65535;
    if(!reference_manifest_check(c,n,8388607))return 8;
    manifest_limiter=65536;manifest_ramp=1;
    if(!reference_manifest_check(c,n,8388607))return 9;
    free(c);puts("REFERENCE_MANIFEST_TEST_PASS valid+6_mismatches");return 0;
}
