#include "Guard.h"
#include <assert.h>
int main(void){
    for(unsigned i=0;i<32;i++)
        assert(shouldFallback(i&1,i&2,(i&4)?17:20,i&8,i&16)==(i==29));
    assert(sessionFocus(true,true,true,false));
    assert(!sessionFocus(true,true,false,true));
    assert(!sessionFocus(true,false,true,false));
    assert(sessionFocus(false,true,false,true));
    assert(!sessionFocus(false,true,true,false));
    for(unsigned i=0;i<32;i++)assert(mayEnable(i&1,i&2,i&4,i&8,i&16)==(i==31));
    Recheck r={0};
    assert(!reconnectReady(&r,0,true,false));
    assert(!reconnectReady(&r,.75,true,false));
    assert(!reconnectReady(&r,1,true,true)); // mouse still down
    assert(!reconnectReady(&r,2,true,false));
    assert(!reconnectReady(&r,3,false,false)); // another disconnect
    assert(!reconnectReady(&r,4,true,false));
    assert(!reconnectReady(&r,4.5,true,false));
    assert(!reconnectReady(&r,4.9,true,false));
    assert(reconnectReady(&r,5,true,false));
    assert(guardPlan(1,true,false,true)==Active);
    assert(guardPlan(1,false,false,true)==ReleaseForFocus);
    assert(guardPlan(1,true,true,true)==ReleaseForPointer);
    assert(guardPlan(1,true,false,false)==ReleaseForPeer);
    assert(guardPlan(0,true,false,true)==Released);
    assert(guardPlan(0,false,true,false)==Released);
    assert(guardPlan(-1,true,false,true)==VerifyState);
}
