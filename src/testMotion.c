#include "Motion.h"
#include <assert.h>
#include <stdio.h>
static void check(int target,int hz,int n,int dx,int dy,int expect){
    Motion m={.period=motionPeriod(target)}; int count=0,totalX=0,totalY=0;
    uint64_t now=0;
    for(int i=0;i<n;i++){
        now=1000000000ULL*i/hz;
        if(wouldClip(m,dx,dy)){
            Delta d=takeDelta(&m,now);totalX+=d.x;totalY+=d.y;count++;
        }
        if(addDelta(&m,dx,dy,now)){
            Delta d=takeDelta(&m,now);totalX+=d.x;totalY+=d.y;count++;
        }
        assert(m.x>=-127&&m.x<=127&&m.y>=-127&&m.y<=127);
    }
    assert(count==expect);
    if(hasDelta(m)){Delta d=takeDelta(&m,m.due);totalX+=d.x;totalY+=d.y;}
    assert(totalX==dx*n && totalY==dy*n && !hasDelta(m));
    printf("%d Hz / %d events -> %d (+ final flush if needed), displacement preserved\n",hz,n,count);
}
int main(void){
    assert(motionPeriod(-1)==6000000 && motionPeriod(999)==6000000);
    check(125,1000,1000,3,-5,125);check(125,500,500,1,0,125);
    check(167,1000,1000,3,-5,167);
    check(200,1000,1000,3,-5,200);
    check(250,1000,1000,3,-5,250);
    check(0,1000,1000,3,-5,1000);
    check(125,125,125,-5,2,125);check(167,100,100,1,1,100);
    check(167,1000,1000,85,-67,999);
    Motion m={.period=motionPeriod(167)};assert(addDelta(&m,1,0,0));takeDelta(&m,0);
    assert(!addDelta(&m,9,-4,1000000));assert(!addDelta(&m,-9,4,2000000));
    assert(!hasDelta(m));assert(!addDelta(&m,2,1,3000000));
    m=(Motion){0};assert(!hasDelta(m));assert(addDelta(&m,-3,1,4000000));
    assert(m.x==-3 && m.y==1);assert(inReport(200)==127 && inReport(-150)==-127);
}
