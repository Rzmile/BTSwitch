#pragma once
#include <stdbool.h>
enum GuardPlan { Active, Released, ReleaseForFocus, ReleaseForPointer, ReleaseForPeer, VerifyState };
static inline bool mayEnable(bool front, bool stable, bool windowsOnly, bool off, bool idle) {
    return front && stable && windowsOnly && off && idle;
}
// 先检查转发开关，区分正常退出与焦点丢失。无法确定开关状态时交给上层停止转发。
static inline enum GuardPlan guardPlan(int on, bool front, bool moved, bool windowsOnly) {
    if(on==0) return Released;
    if(on!=1) return VerifyState;
    if(!front) return ReleaseForFocus;
    if(!windowsOnly) return ReleaseForPeer;
    if(moved) return ReleaseForPointer;
    return Active;
}


static inline bool sessionFocus(bool quiet,bool live,bool helperActive,bool remoteActive) {
    return live && (quiet ? helperActive : remoteActive);
}

static inline bool shouldFallback(bool quiet,bool front,int remaining,bool idle,bool live) {
    return quiet && !front && remaining==17 && idle && live;
}

// A reconnect never restarts Direct Input. Require several successful
// observations of the same safe state, then wait for a new shortcut.
typedef struct { double until,first; unsigned seen; } Recheck;
static inline bool reconnectReady(Recheck *r,double now,bool verified,bool held){
    if(!verified || held){ r->first=0;r->seen=0;return false; }
    if(!r->seen)r->first=now;
    r->seen++;
    return r->seen>=3 && now-r->first>=1.0;
}
