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
