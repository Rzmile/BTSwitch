#pragma once
#include "Motion.h"
#include <time.h>
// All state lives on the main run loop. The tap exists only after BT Remote
// has entered Direct Input, ahead of its session tap. No key events.
typedef struct {
    CFMachPortRef tap;
    CFRunLoopSourceRef source;
    CFRunLoopTimerRef timer;
    CGEventSourceRef origin;
    Motion m;
    BOOL active,quiet,armed;
    pid_t remotePID;
} WinMotion;
static uint64_t moveNow(void){return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);}
// 为补发事件加标记，避免被自己的事件回调再次合并。
static const int64_t moveTag=0x425453313235;
static void cancelMoves(WinMotion *f){
    f->active=NO;
    f->m=(Motion){0};
    if(f->tap)CGEventTapEnable(f->tap,false);
}
static void endMoves(WinMotion *f){
    cancelMoves(f);
    if(f->timer){CFRunLoopTimerInvalidate(f->timer);CFRelease(f->timer);}
    if(f->source){CFRunLoopSourceInvalidate(f->source);CFRelease(f->source);}
    if(f->tap){CFMachPortInvalidate(f->tap);CFRelease(f->tap);}
    if(f->origin)CFRelease(f->origin);
    *f=(WinMotion){0};
}
static bool canMove(WinMotion *f){
    return f->active && (f->quiet ? NSApp.active :
        NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier==f->remotePID);
}
static void putDelta(CGEventRef e,Delta d){
    CGEventSetIntegerValueField(e,kCGMouseEventDeltaX,d.x);
    CGEventSetIntegerValueField(e,kCGMouseEventDeltaY,d.y);
}
static void flushMove(WinMotion *f,CGEventTapProxy proxy){
    if(!hasDelta(f->m))return;
    // A synthetic tail has relative motion only. No buttons, no scroll,
    // no key events. Use the current cursor rather than a stored position.
    CGEventRef pos=CGEventCreate(NULL);
    if(!pos){cancelMoves(f);return;}
    CGPoint here=CGEventGetLocation(pos);CFRelease(pos);
    CGEventRef e=CGEventCreateMouseEvent(f->origin,kCGEventMouseMoved,here,kCGMouseButtonLeft);
    if(!e){cancelMoves(f);return;}
    CGEventSetFlags(e,CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState));
    CGEventSetIntegerValueField(e,kCGEventSourceUserData,moveTag);
    putDelta(e,takeDelta(&f->m,moveNow()));
    if(proxy)CGEventTapPostEvent(proxy,e);
    else CGEventPost(kCGSessionEventTap,e);
    CFRelease(e);
}
// 优先借用下一次真实移动发送合计值。停手时用一次定时回调送出余量。
static void armMove(WinMotion *f,uint64_t now){
    if(f->armed || !hasDelta(f->m))return;
    // Prefer editing the next physical event in place. If the device stops,
    // deliver the final partial sample once, with no continuous idle timer.
    double delay=(f->m.due>now ? (double)(f->m.due-now)*1e-9 : 0)+0.001;
    CFRunLoopTimerSetNextFireDate(f->timer,CFAbsoluteTimeGetCurrent()+delay);
    f->armed=YES;
}
static void changeMoveRate(WinMotion *f,long hz){
    if(!f->active || !hz || f->m.period==motionPeriod(hz))return;
    retimeMotion(&f->m,hz);
    if(f->timer && hasDelta(f->m)){
        f->armed=NO;
        armMove(f,moveNow());
    }
}
static void moveTail(CFRunLoopTimerRef timer,void *ctx){
    WinMotion *f=ctx;f->armed=NO;
    if(!hasDelta(f->m))return;
    if(!canMove(f) || !CGEventTapIsEnabled(f->tap)){cancelMoves(f);return;}
    uint64_t now=moveNow();
    if(now<f->m.due){armMove(f,now);return;}
    flushMove(f,NULL);
}
static CGEventRef moveCallback(CGEventTapProxy proxy,CGEventType type,CGEventRef e,void *ctx){
    WinMotion *f=ctx;
    if(type==kCGEventTapDisabledByTimeout || type==kCGEventTapDisabledByUserInput){
        cancelMoves(f);return e;
    }
    if(!e || !f->active)return e;
    CGEventFlags chord=kCGEventFlagMaskControl | kCGEventFlagMaskAlternate;
    if((CGEventGetFlags(e)&chord)==chord || !canMove(f)){cancelMoves(f);return e;}
    if(CGEventGetIntegerValueField(e,kCGEventSourceUserData)==moveTag)return e;
    if(type==kCGEventFlagsChanged)return e;
    if(type!=kCGEventMouseMoved && type!=kCGEventLeftMouseDragged &&
       type!=kCGEventRightMouseDragged && type!=kCGEventOtherMouseDragged){
        // Keep click and wheel boundaries in order, always pass them intact.
        flushMove(f,proxy);
        // Give a button transition priority over the first new drag sample.
        // Never combine buttons, delay the release or replay an interrupted drag.
        if(f->active && type!=kCGEventScrollWheel && f->m.period>=motionPeriod(63))
            f->m.due=moveNow()+f->m.period;
        return e;
    }
    int x=inReport((int)CGEventGetIntegerValueField(e,kCGMouseEventDeltaX));
    int y=inReport((int)CGEventGetIntegerValueField(e,kCGMouseEventDeltaY));
    if(!x && !y)return e;
    if(wouldClip(f->m,x,y))flushMove(f,proxy);
    if(!f->active)return e;
    uint64_t now=moveNow();
    if(addDelta(&f->m,x,y,now)){putDelta(e,takeDelta(&f->m,now));return e;}
    armMove(f,now);
    return NULL;
}
// 仅在确认转给 Windows 之后安装事件监听。任一步失败都清理资源并保留原速。
static BOOL beginMoves(WinMotion *f,BOOL quiet,pid_t pid,long hz){
    endMoves(f);
    f->m.period=motionPeriod(hz);
    if(!f->m.period)return NO;
    f->quiet=quiet;f->remotePID=pid;
    CGEventMask mask=CGEventMaskBit(kCGEventMouseMoved) | CGEventMaskBit(kCGEventLeftMouseDragged)
        | CGEventMaskBit(kCGEventRightMouseDragged) | CGEventMaskBit(kCGEventOtherMouseDragged)
        | CGEventMaskBit(kCGEventFlagsChanged) | CGEventMaskBit(kCGEventScrollWheel)
        | CGEventMaskBit(kCGEventLeftMouseDown) | CGEventMaskBit(kCGEventLeftMouseUp)
        | CGEventMaskBit(kCGEventRightMouseDown) | CGEventMaskBit(kCGEventRightMouseUp)
        | CGEventMaskBit(kCGEventOtherMouseDown) | CGEventMaskBit(kCGEventOtherMouseUp);
    f->origin=CGEventSourceCreate(kCGEventSourceStatePrivate);
    if(!f->origin || !CGPreflightPostEventAccess()){endMoves(f);return NO;}
    CGEventSourceSetLocalEventsSuppressionInterval(f->origin,0);
    f->tap=CGEventTapCreate(kCGSessionEventTap,kCGHeadInsertEventTap,kCGEventTapOptionDefault,mask,moveCallback,f);
    if(!f->tap){endMoves(f);return NO;}
    f->source=CFMachPortCreateRunLoopSource(NULL,f->tap,0);
    CFRunLoopTimerContext c={0,f,NULL,NULL,NULL};
    f->timer=CFRunLoopTimerCreate(NULL,CFAbsoluteTimeGetCurrent()+86400,86400,0,0,moveTail,&c);
    if(!f->source || !f->timer){endMoves(f);return NO;}
    CFRunLoopAddTimer(CFRunLoopGetMain(),f->timer,kCFRunLoopCommonModes);
    CFRunLoopAddSource(CFRunLoopGetMain(),f->source,kCFRunLoopCommonModes);
    f->active=YES;CGEventTapEnable(f->tap,true);
    if(!CGEventTapIsEnabled(f->tap)){endMoves(f);return NO;}
    return YES;
}
