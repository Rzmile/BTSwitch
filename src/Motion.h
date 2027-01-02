#pragma once
#include <stdint.h>
#include <stdbool.h>
// 167 Hz is the rounded name for one window every six milliseconds.
// 单位为纳秒。该间隔只用于 Windows 会话的鼠标合并，不改变硬件或蓝牙参数。
static inline uint64_t motionPeriod(long hz) {
    switch(hz) {
        case 0:return 0;
        case 40:return 25000000; // 开麦时降低发送密度。
        case 63:return 16000000; // 62.5 Hz，减少蓝牙音频与鼠标连续争用。
        case 125:return 8000000;
        case 167:return 6000000;
        case 200:return 5000000;
        case 250:return 4000000;
        default:return 6000000;
    }
}
typedef struct { int x,y; uint64_t due,period; } Motion;
// “不限频”保留原意。自动降频只影响本次会话，不覆写用户保存的档位。
static inline long sessionHz(long base,bool automatic,bool bluetooth) {
    return automatic && bluetooth && base>63 ? 63 : base;
}
// 只在蓝牙输入实际运行时临时采用 40 Hz，不改已保存的基础档。
static inline long voiceHz(long base,bool automatic,bool bluetooth,bool mic) {
    if(automatic && mic && base>40)return 40;
    return sessionHz(base,automatic,bluetooth);
}
// 换输出时保留未送出的位移。按上一次实际发送时间重算到期点。
static inline void retimeMotion(Motion *m,long hz) {
    uint64_t period=motionPeriod(hz);
    if(m->due>=m->period && m->period)m->due=m->due-m->period+period;
    m->period=period;
}
typedef struct { int x,y; } Delta;
static inline int inReport(int v){return v < -127 ? -127 : v > 127 ? 127 : v;}
static inline bool hasDelta(Motion m){return m.x || m.y;}
static inline Delta takeDelta(Motion *m,uint64_t now){
    Delta d={m->x,m->y};
    // A fast flick can exceed one HID report. Fit both axes together at
    // dispatch (also when leaving 63 Hz), never replay a backlog after stop.
    int64_t x=d.x,y=d.y,ax=x<0?-x:x,ay=y<0?-y:y;
    int64_t peak=ax>ay?ax:ay;
    if(peak>127)d=(Delta){(int)(127*x/peak),(int)(127*y/peak)};
    if(hasDelta(*m))m->due=now+m->period;
    m->x=m->y=0;
    return d;
}
// 40/63 Hz 档优先保护音频。保留窗口内的净位移，反向移动可以抵消。
// 其他档仍提前拆包，避免丢失高速位移。
static inline bool wouldClip(Motion m,int dx,int dy){
    if(m.period>=motionPeriod(63))return false;
    return inReport(m.x+dx)!=m.x+dx || inReport(m.y+dy)!=m.y+dy;
}
static inline bool addDelta(Motion *m,int dx,int dy,uint64_t now){
    m->x+=dx; m->y+=dy;
    return hasDelta(*m) && now>=m->due;
}
