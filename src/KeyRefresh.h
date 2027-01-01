#pragma once
// Use the existing 150 ms capture check. Never inspect a key code, type
// characters or infer which keys are held from a difference of counters.
typedef struct {
    uint32_t releases;
    bool modifiers;
    unsigned remaining;
} KeyRefresh;

static inline bool refreshDue(KeyRefresh *s, uint32_t releases, bool modifiers) {
    if (modifiers) s->remaining=0;
    else if (releases!=s->releases || s->modifiers) s->remaining=2;
    s->releases=releases;
    s->modifiers=modifiers;
    if (!s->remaining) return false;
    --s->remaining;
    return true;
}

static inline uint32_t hardwareReleases(void) {
    return CGEventSourceCounterForEventType(kCGEventSourceStateHIDSystemState,kCGEventKeyUp);
}
static const CGEventFlags shortcutFlags = kCGEventFlagMaskControl | kCGEventFlagMaskAlternate |
    kCGEventFlagMaskCommand | kCGEventFlagMaskShift | kCGEventFlagMaskSecondaryFn;

static inline bool directTap(CGEventTapInformation t, pid_t pid) {
    CGEventMask needed=CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventKeyUp) |
                       CGEventMaskBit(kCGEventFlagsChanged);
    return pid>0 && t.enabled && t.tappingProcess==pid && t.tapPoint==kCGSessionEventTap &&
        t.options==kCGEventTapOptionDefault && (t.eventsOfInterest & needed)==needed;
}
static inline bool hasDirectTap(pid_t pid) {
    CGEventTapInformation taps[128];
    uint32_t count=0;
    if(CGGetEventTapList(128,taps,&count)!=kCGErrorSuccess || count>128)return false;
    for(uint32_t i=0;i<count;++i)if(directTap(taps[i],pid))return true;
    return false;
}
// In BT Remote 0.0.4 a flags update republishes its held-key set unchanged.
// Do not synthesize a key press or a key release, even when another key
// remains held. Recheck modifiers after looking up the active capture tap.
static inline CGEventRef makeRefresh(CGEventFlags flags) {
    if(flags & shortcutFlags)return NULL;
    CGEventRef e=CGEventCreate(NULL);
    if(e){
        CGEventSetType(e,kCGEventFlagsChanged);
        CGEventSetFlags(e,flags);
    }
    return e;
}
static inline void refreshIfNeeded(KeyRefresh *s,pid_t pid) {
    const CGEventSourceStateID hid=kCGEventSourceStateHIDSystemState;
    if(!refreshDue(s,hardwareReleases(),(CGEventSourceFlagsState(hid)&shortcutFlags)!=0))return;
    if(!CGPreflightPostEventAccess() || !hasDirectTap(pid))return;
    CGEventFlags flags=CGEventSourceFlagsState(hid);
    if((flags ^ CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState)) & shortcutFlags)return;
    CGEventRef e=makeRefresh(flags);
    if(e){CGEventPost(kCGSessionEventTap,e);CFRelease(e);}
}
