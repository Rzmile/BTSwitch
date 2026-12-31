#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>
#include <assert.h>
#include "WinMotion.h"
int main(void){
 @autoreleasepool {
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
    f.m.due=0;
    assert(moveCallback(NULL,kCGEventMouseMoved,e,&f)==e);
    assert(CGEventGetIntegerValueField(e,kCGMouseEventDeltaX)==8);
    assert(CGEventGetIntegerValueField(e,kCGMouseEventDeltaY)==-6);
    assert(moveCallback(NULL,kCGEventScrollWheel,e,&f)==e);
    assert(moveCallback(NULL,kCGEventLeftMouseDown,e,&f)==e);
    CGEventSetFlags(e,kCGEventFlagMaskAlternate|kCGEventFlagMaskControl);
    assert(moveCallback(NULL,kCGEventFlagsChanged,e,&f)==e);
    assert(!f.active && !hasDelta(f.m));endMoves(&f);CFRelease(e);
    puts("PASS inactive, first, combine, axes, wheel, button, release (memory only)");
 }
}
