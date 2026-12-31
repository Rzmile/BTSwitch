#pragma once
#include <stdbool.h>
// The list may contain other unselected peripherals. Count selected device
// buttons, not the number of rows or their position in the dynamic list.
enum Plan { LeaveAlone, NeedSetup, CheckConnection, EnableInput, UnknownState };
struct Snapshot {
    int switches, value, deviceRows;
    bool setupTab, subscribedLegend, enabled;
    int windowsRows, selected;
    bool windowsSelected;
};
// 设备行顺序会变。要求只有一行名为 Windows，且它是唯一勾选的设备。别名不能验证身份。
static enum Plan decide(struct Snapshot s) {
    if (s.switches == 0 && s.setupTab) return NeedSetup;
    if (s.switches != 1) return UnknownState;
    if (s.value == 1) return LeaveAlone;
    if (s.value != 0 || !s.enabled) return UnknownState;
    if (!s.subscribedLegend || s.deviceRows < 1 || s.windowsRows != 1 ||
        !s.windowsSelected || s.selected != 1) return CheckConnection;
    return EnableInput;
}

// Only remove automatic [Unknown] selections while Direct Input is OFF.
// An unrecognized named target, a duplicate Windows or any uncertainty blocks.
static inline bool canDeselect(struct Snapshot s, int selectedUnknown, int retries) {
    return retries>0 && s.switches==1 && s.value==0 && s.enabled &&
           s.subscribedLegend && s.windowsRows==1 && s.windowsSelected &&
           s.deviceRows>=s.selected && selectedUnknown>0 &&
           s.selected==selectedUnknown+1;
}

// Startup can remove unintended recipients, but cannot enable forwarding.
enum StartupPlan { WaitForPeer, SkipStartup, ExcludeUnknown, PeerReady, ResumeAdvertising };
static inline enum StartupPlan startupPlan(struct Snapshot s, int extras, bool startButton, bool le, int tries) {
    if (s.switches != 1 || s.value != 0 || !le) return SkipStartup;
    if (decide(s)==EnableInput) return PeerReady;
    if (tries > 0 && extras > 0 && s.selected>=extras && s.selected<=s.deviceRows && s.subscribedLegend)
        return ExcludeUnknown;
    if (startButton && s.windowsRows==0 && s.selected==0) return ResumeAdvertising;
    return WaitForPeer;
}

static inline bool dismissNewPeer(bool title,bool message,int cancelCount,int enableCount,int buttons) {
    return title && message && cancelCount==1 && enableCount==1 && buttons==2;
}
