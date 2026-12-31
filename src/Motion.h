#pragma once
#include <stdint.h>
#include <stdbool.h>
// 167 Hz is the rounded name for one window every six milliseconds.
// 单位为纳秒。该间隔只用于 Windows 会话的鼠标合并，不改变硬件或蓝牙参数。
static inline uint64_t motionPeriod(long hz) {
    switch(hz) {
        case 0:return 0;
        case 125:return 8000000;
        case 167:return 6000000;
        case 200:return 5000000;
        case 250:return 4000000;
        default:return 6000000;
    }
}
typedef struct { int x,y; uint64_t due,period; } Motion;
typedef struct { int x,y; } Delta;
static inline int inReport(int v){return v < -127 ? -127 : v > 127 ? 127 : v;}
static inline bool hasDelta(Motion m){return m.x || m.y;}
static inline Delta takeDelta(Motion *m,uint64_t now){
    Delta d={m->x,m->y};
    if(hasDelta(*m))m->due=now+m->period;
    m->x=m->y=0;
    return d;
}
// Count relative motion only, never average it. Split before the 8-bit
// HID report would clip. Never build a queue of positions to replay.
// 若累加会溢出单次 HID 报告范围，调用方先发送上一批位移，再累加当前事件。
static inline bool wouldClip(Motion m,int dx,int dy){
    return inReport(m.x+dx)!=m.x+dx || inReport(m.y+dy)!=m.y+dy;
}
static inline bool addDelta(Motion *m,int dx,int dy,uint64_t now){
    m->x+=dx; m->y+=dy;
    return hasDelta(*m) && now>=m->due;
}
