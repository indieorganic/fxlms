#include "Vanc_fxlms_24k_bram.h"
#include "verilated.h"
#include <cstdio>
#include <cstdint>
#include <cstdlib>
#include <string>
int main(int argc,char**argv){
 if(argc<2)return 2;
 Verilated::commandArgs(argc,argv);Vanc_fxlms_24k_bram d;
 auto cycle=[&](){d.clk=0;d.eval();d.clk=1;d.eval();};
 d.rst_n=0;d.sample_tick=0;d.start_id=0;d.start_anc=0;d.load_shat=0;
 d.shat_load_addr=0;d.shat_load_data=0;d.shat_read_addr=0;
 d.probe_in=0;d.mic_in=0;d.x_in=0;d.err_in=0;d.err_valid=1;
 for(int i=0;i<5;i++)cycle();d.rst_n=1;
 for(int i=0;!d.idle && i<2000;i++)cycle();if(!d.idle)return 3;
 std::string base=argv[1];FILE*f=fopen((base+"/shat.bin").c_str(),"rb");if(!f)return 4;
 for(int i=0;i<750;i++){int32_t v;if(fread(&v,4,1,f)!=1)return 5;d.shat_load_addr=i;d.shat_load_data=v&0xffffff;d.load_shat=1;cycle();}
 fclose(f);d.load_shat=0;cycle();d.start_anc=1;cycle();d.start_anc=0;cycle();
 f=fopen((base+"/replay_vectors.bin").c_str(),"rb");if(!f)return 6;
 int32_t row[3];int n=0,mismatch=0,maxlat=0;
 int limit=argc>2?atoi(argv[2]):1000000;
 while(n<limit && fread(row,4,3,f)==3){
  if(!d.idle)return 7;
  d.x_in=row[0]&0xffffff;d.err_in=row[1]&0xffffff;d.sample_tick=1;cycle();d.sample_tick=0;
  bool seen=false;int latency=0;
  do {cycle();latency++;if(d.y_valid){seen=true;int32_t got=d.y_out;if(got&0x800000)got-=0x1000000;
    if(got!=row[2]){if(mismatch<5)printf("MISMATCH sample=%d rtl=%d matlab=%d\n",n,got,row[2]);mismatch++;}}
    if(latency>4096){printf("TIMEOUT sample=%d\n",n);return 8;}
  }while(!d.idle);
  if(!seen)return 9;if(latency>maxlat)maxlat=latency;n++;
  if(n%24000==0){printf("PROGRESS samples=%d mismatches=%d max_cycles=%d\n",n,mismatch,maxlat);fflush(stdout);}
 }
 fclose(f);d.final();printf("RTL_REPLAY_%s samples=%d mismatches=%d max_cycles=%d\n",mismatch?"FAIL":"PASS",n,mismatch,maxlat);
 return mismatch?1:0;
}
