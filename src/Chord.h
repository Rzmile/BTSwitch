#pragma once
#include <stdbool.h>
#include <stdint.h>
// Only modifier events delivered to regular apps reach this recognizer.
// BT Remote consumes the press on return; isolated releases must be ignored.
// 阶段 1/2/3 分别为按下一键、两键同时按下、松开一键。最后一键松开时才触发。
typedef struct { int phase, first, last; double start; uint32_t serial; } Chord;
static bool step(Chord *c, int bits, double now, uint32_t serial) {
    if (!bits) {
        bool fire = c->phase==3 && now-c->start<=2.2 && now>=c->start && c->serial==serial;
        *c=(Chord){0};
        return fire;
    }
    if (c->phase==0 && (bits==1 || bits==2)) {
        *c=(Chord){1,bits,bits,now,serial};
        return false;
    }
    if (c->serial!=serial || now-c->start>2.2 || bits>3) c->phase=-1;
    if (bits==c->last) return false;
    if (c->phase==1 && bits==3) c->phase=2;
    else if (c->phase==2 && (bits==1 || bits==2)) c->phase=3;
    else c->phase=-1;
    c->last=bits;
    return false;
}
