/* Pure configuration checks; fake register backing, no /dev/mem access. */
#define main board_tool_main
#include "../kr260_anc_tool.c"
#undef main
#include <assert.h>
int main(void) {
    uint32_t fake[1024]={0};regs=fake;
    int32_t c[]={1048576,-1048576};
    engine_id_gain=.03125;engine_id_err_gain=.5;err_input_gain_q16=32768;
    assert(!engine_prepare(c,2,131072));
    assert(c[0]==524288 && c[1]==-524288 && engine_shat_scale==.5);
    c[0]=1048576;c[1]=-1048576;
    assert(!engine_prepare(c,2,-131072));assert(c[0]==-524288 && c[1]==524288);
    c[0]=1048576;err_input_gain_q16=65536;
    assert(!engine_prepare(c,1,131072));assert(c[0]==1048576);
    c[0]=8388607;assert(engine_prepare(c,1,8388607));
    engine_id_gain=0;assert(engine_prepare(c,1,131072));
    fake[SW_VERSION/4]=VERSION_ENGINE;assert(require_engine_image());
    fake[SW_VERSION/4]=VERSION_ENGINE2;assert(!require_engine_image());
    puts("ENGINE_CONFIG_PASS");return 0;
}
