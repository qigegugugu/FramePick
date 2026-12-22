// Gate 3B microbenchmark: lightweight cb_inspect_raw vs full cb_inspect_raw_preview.
#include "birdcull_raw.h"
#include <stdio.h>
#include <time.h>
#include <stdlib.h>
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec+t.tv_nsec/1e9;}
int main(int argc,char**argv){if(argc<2)return 2;int n=argc>2?atoi(argv[2]):100;
 double t0=now();int ok1=0;for(int i=0;i<n;i++){CBRawInspectInfo x=cb_inspect_raw(argv[1]);ok1+=x.ok;}
 double t1=now();int ok2=0;for(int i=0;i<n;i++){CBRawInspectInfo x=cb_inspect_raw_preview(argv[1]);ok2+=x.ok;}
 double t2=now();
 printf("INSPECT_BENCH n=%d lightweight_ms=%.2f (%.2f ms/call, ok=%d) full_ms=%.2f (%.2f ms/call, ok=%d) speedup=%.1fx\n",n,(t1-t0)*1000,(t1-t0)*1000/n,ok1,(t2-t1)*1000,(t2-t1)*1000/n,ok2,((t2-t1)>0?(t2-t1)/(t1-t0):0));
 return ok1==n&&ok2==n?0:1;}
