/* Independent integer oracle for anc_fxlms_24k_bram, not a cycle simulator.
 * Arguments: 750-word hex SHAT, transactions.txt, output prefix.
 * Input rows: sequence x e recorded_y latency. All samples signed Q1.23.
 * Rounding is arithmetic shift (floor), with per-product saturation exactly
 * matching the deployed core. No output-gain/physical-plant model is implied.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <inttypes.h>
#define L 1050
#define K 750
static int32_t sat(int64_t x){return x>8388607?8388607:x< -8388608?-8388608:(int32_t)x;}
static int32_t mul(int32_t a,int32_t b){int64_t z=(int64_t)a*b;int64_t q=z>=0?z/8388608:-((-z+8388607)/8388608);return sat(q);}
int main(int argc,char **argv){
 if(argc!=4){fprintf(stderr,"usage: %s shat.hex transactions.txt output_prefix\n",argv[0]);return 2;}
 int32_t s[K],w[L]={0},x[L]={0},f[L]={0};FILE *sf=fopen(argv[1],"r"),*in=fopen(argv[2],"r");if(!sf||!in)return 2;
 for(int k=0;k<K;k++){unsigned v;if(fscanf(sf,"%x",&v)!=1||v>0xffffff)return 2;s[k]=(v&0x800000)?(int32_t)v-0x1000000:(int32_t)v;}fclose(sf);
 char path[2048];snprintf(path,sizeof path,"%s_vectors.txt",argv[3]);FILE *vec=fopen(path,"w");if(!vec)return 2;
 unsigned seq,lat,n=0,mismatch=0,nonzero=0;int32_t xx,ee,recorded;int fields;
 while((fields=fscanf(in,"%u %" SCNd32 " %" SCNd32 " %" SCNd32 " %u",&seq,&xx,&ee,&recorded,&lat))==5){
  if(seq!=n+1||xx< -8388608||xx>8388607||ee< -8388608||ee>8388607){fprintf(stderr,"invalid transaction %u\n",seq);return 2;}
  for(int k=L-1;k>0;k--){x[k]=x[k-1];f[k]=f[k-1];}x[0]=xx;
  int64_t yy=0,xf=0;for(int k=0;k<L;k++)yy+=mul(w[k],x[k]);for(int k=0;k<K;k++)xf+=mul(s[k],x[k]);
  int32_t y=sat(yy);f[0]=sat(xf);
  for(int k=0;k<L;k++)w[k]=sat((int64_t)w[k]+mul(280,mul(ee,f[k])));
  if(y!=recorded){if(mismatch<5)fprintf(stderr,"mismatch seq=%u model=%d recorded=%d\n",seq,y,recorded);mismatch++;}
  nonzero+=y!=0;n++;fprintf(vec,"%d %d %d %u\n",xx,ee,y,lat);
 }
 if(fields!=EOF||!n)return 2;
 fclose(in);if(fclose(vec))return 2;
 snprintf(path,sizeof path,"%s_oracle.json",argv[3]);FILE *r=fopen(path,"w");if(!r)return 2;
 fprintf(r,"{\"transactions\":%u,\"mismatches\":%u,\"nonzero_outputs\":%u,\"coefficient_q\":23,\"mu_q23\":280}\n",n,mismatch,nonzero);fclose(r);
 printf("Q23_REPLAY_%s transactions=%u mismatches=%u nonzero=%u\n",mismatch?"FAIL":"PASS",n,mismatch,nonzero);return mismatch?1:0;
}
