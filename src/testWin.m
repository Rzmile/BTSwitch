#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>
#include <assert.h>
#include "WinMotion.h"
#include "KeyRefresh.h"
static void testRefresh(void){
    KeyRefresh state={.releases=12};
    for(int i=0;i<5000;++i)assert(!refreshDue(&state,12,false)); // held or idle
    // One pending radio slot: a move overwrites the original key release.
    // The first refresh is also dropped. The second preserves a held key.
    unsigned remote=3, windows=3, pending=0;
    remote &= ~2U;
    pending=remote;
    pending=0; // mouse transaction
    assert(refreshDue(&state,13,false));
    pending=remote;
    pending=0;
    assert(windows==3 && pending==0);
    assert(refreshDue(&state,13,false));
    windows=remote;
    assert(windows==1 && !refreshDue(&state,13,false));
    assert(!refreshDue(&state,14,true)); // skip shortcuts
    assert(!refreshDue(&state,14,true));
    assert(refreshDue(&state,14,false));
    assert(!refreshDue(&state,14,true)); // new modifier cancels retry
    state=(KeyRefresh){.releases=UINT32_MAX}; // new session
    assert(!refreshDue(&state,UINT32_MAX,false));
    assert(refreshDue(&state,0,false));
    for(int i=0;i<10000;++i)assert(refreshDue(&state,i+1,false));
    assert(refreshDue(&state,10000,false));
    assert(!refreshDue(&state,10000,false));
    assert(!makeRefresh(kCGEventFlagMaskAlternate | kCGEventFlagMaskControl));
    assert(!makeRefresh(kCGEventFlagMaskShift));
    CGEventRef e=makeRefresh(kCGEventFlagMaskAlphaShift);
    assert(e && CGEventGetType(e)==kCGEventFlagsChanged && CGEventGetFlags(e)==kCGEventFlagMaskAlphaShift);
    CFRelease(e);
    CGEventTapInformation t={.tappingProcess=123,.tapPoint=kCGSessionEventTap,.enabled=true,
        .eventsOfInterest=CGEventMaskBit(kCGEventKeyDown)|CGEventMaskBit(kCGEventKeyUp)|CGEventMaskBit(kCGEventFlagsChanged)};
    assert(directTap(t,123) && !directTap(t,124));
    t.enabled=false;assert(!directTap(t,123));
    t.enabled=true;t.options=kCGEventTapOptionListenOnly;assert(!directTap(t,123));
    puts("PASS dropped release, retry limit, long hold, chord, tap identity, no key injection (offline)");
}
int main(void){
 @autoreleasepool {
    testRefresh();
    WinMotion f={0};
    // 不限频时不申请权限，也不创建事件监听器。
    assert(!beginMoves(&f,NO,0,0) && !f.tap && !f.timer);
    f.m.period=motionPeriod(167);
    CGEventRef e=CGEventCreateMouseEvent(NULL,kCGEventMouseMoved,CGPointZero,kCGMouseButtonLeft);
    assert(e);
    putDelta(e,(Delta){4,-3});
    CGEventSetFlags(e,0);
    assert(moveCallback(NULL,kCGEventMouseMoved,e,&f)==e);
    assert(!f.active && !hasDelta(f.m));
    f.active=YES;f.remotePID=NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
    assert(moveCallback(NULL,kCGEventMouseMoved,e,&f)==e);
    assert(f.active && f.m.due);
    f.armed=YES;f.m.due=UINT64_MAX;
    assert(!moveCallback(NULL,kCGEventMouseMoved,e,&f));
    f.m.due=1000000000ULL+motionPeriod(167);
    changeMoveRate(&f,63);
    assert(f.active && f.m.due==1016000000ULL && f.m.x==4 && f.m.y==-3);
    changeMoveRate(&f,167);
    assert(f.active && f.m.due==1006000000ULL && f.m.x==4 && f.m.y==-3);
    f.m.due=0;
    assert(moveCallback(NULL,kCGEventMouseMoved,e,&f)==e);
    assert(CGEventGetIntegerValueField(e,kCGMouseEventDeltaX)==8);
    assert(CGEventGetIntegerValueField(e,kCGMouseEventDeltaY)==-6);
    assert(moveCallback(NULL,kCGEventScrollWheel,e,&f)==e);
    assert(moveCallback(NULL,kCGEventLeftMouseDown,e,&f)==e);
    // Exercise real drag event types without publishing events to the system.
    f.m=(Motion){.period=motionPeriod(40),.due=UINT64_MAX};
    assert(moveCallback(NULL,kCGEventLeftMouseDown,e,&f)==e);
    f.m.due=UINT64_MAX;
    for(int i=0;i<25;i++){
        putDelta(e,(Delta){9,-3});
        assert(moveCallback(NULL,kCGEventLeftMouseDragged,e,&f)==NULL);
    }
    f.m.due=0;
    assert(moveCallback(NULL,kCGEventLeftMouseDragged,e,&f)==e);
    assert(CGEventGetIntegerValueField(e,kCGMouseEventDeltaX)==127);
    assert(CGEventGetIntegerValueField(e,kCGMouseEventDeltaY)==-42);
    assert(moveCallback(NULL,kCGEventLeftMouseUp,e,&f)==e);
    assert(!hasDelta(f.m));
    puts("PASS 40 Hz left down, 26 drag samples, left up (offline)");
    CGEventSetFlags(e,kCGEventFlagMaskAlternate|kCGEventFlagMaskControl);
    assert(moveCallback(NULL,kCGEventFlagsChanged,e,&f)==e);
    assert(!f.active && !hasDelta(f.m));endMoves(&f);CFRelease(e);
    puts("PASS inactive, first, combine, axes, wheel, button, release (memory only)");
 }
}
