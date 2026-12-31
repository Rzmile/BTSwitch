#include <assert.h>
#include "Chord.h"
static int run(const char *seq) {
    Chord c={0}; int n=0; double t=0; uint32_t serial=0;
    for (;*seq;seq++,t+=.04) {
        if (*seq=='k') serial++;
        else if (*seq=='h') t+=3;
        else n+=step(&c,*seq-'0',t,serial);
    }
    return n;
}
int main(void){
    assert(run("1310")==1);assert(run("1320")==1);
    assert(run("2310")==1);assert(run("2320")==1);
    assert(run("131010")==1);assert(run("132020")==1);
    assert(run("133310")==1);assert(run("13h10")==0);
    assert(run("13k10")==0);assert(run("132k0")==0);
    assert(run("13131310")==0);assert(run("23101320")==2);
    assert(run("137310")==0);assert(run("10")==0);assert(run("20")==0);
    assert(run("310")==0);assert(run("00")==0);assert(run("1210")==0);
    assert(run("131020232010")==2); assert(run("1k310")==0);
}
