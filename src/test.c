#include <assert.h>
#include "Rules.h"
int main(void) {
  assert(dismissNewPeer(true,true,1,1,2));
  assert(!dismissNewPeer(true,false,1,1,2));
  assert(!dismissNewPeer(false,true,1,1,2));
  assert(!dismissNewPeer(true,true,2,1,3));
  assert(!dismissNewPeer(true,true,1,0,2));
  assert(!dismissNewPeer(true,true,1,1,3));
  struct Snapshot s = {.switches=1,.value=0,.deviceRows=3,.setupTab=true,
      .subscribedLegend=true,.enabled=true,.windowsRows=1,.selected=1,.windowsSelected=true};
  assert(decide(s)==EnableInput);
  s.value=1; assert(decide(s)==LeaveAlone);
  s.value=-1; assert(decide(s)==UnknownState);
  s.value=0; s.deviceRows=0; assert(decide(s)==CheckConnection);
  s.deviceRows=2; assert(decide(s)==EnableInput);
  s.deviceRows=1; assert(decide(s)==EnableInput);
  s.windowsSelected=false; assert(decide(s)==CheckConnection);
  s.windowsSelected=true; s.subscribedLegend=false; assert(decide(s)==CheckConnection);
  s.subscribedLegend=true; s.enabled=false; assert(decide(s)==UnknownState);
  s.switches=0; assert(decide(s)==NeedSetup);
  s.setupTab=false; assert(decide(s)==UnknownState);
  s.switches=2; assert(decide(s)==UnknownState);
  s.switches=1; s.enabled=true;s.deviceRows=3;s.selected=2;assert(decide(s)==CheckConnection);
  s.selected=3;assert(decide(s)==CheckConnection);
  s.selected=0;assert(decide(s)==CheckConnection);
  s.selected=1;s.windowsRows=0;assert(decide(s)==CheckConnection);
  s.windowsRows=2;assert(decide(s)==CheckConnection);
  s.windowsRows=1;assert(decide(s)==EnableInput);

  assert(!canDeselect(s,0,6));
  s.selected=3;assert(canDeselect(s,2,6));
  assert(!canDeselect(s,1,6));
  assert(!canDeselect(s,2,0));
  s.windowsSelected=false;assert(!canDeselect(s,2,6));
  s.windowsSelected=true;s.windowsRows=2;assert(!canDeselect(s,2,6));
  s.windowsRows=1;s.value=1;assert(!canDeselect(s,2,6));
  s.value=-1;assert(!canDeselect(s,2,6));
  s.value=0;s.deviceRows=2;assert(!canDeselect(s,2,6));
  s.deviceRows=3;s.subscribedLegend=false;assert(!canDeselect(s,2,6));
  s.subscribedLegend=true;s.selected=2;assert(canDeselect(s,1,5));
  s.selected=1;assert(!canDeselect(s,1,4));assert(decide(s)==EnableInput);

  assert(startupPlan(s,0,false,true,5)==PeerReady);
  s.windowsRows=0;s.windowsSelected=false;s.deviceRows=2;s.selected=0;
  assert(startupPlan(s,0,false,true,5)==WaitForPeer);
  assert(startupPlan(s,0,true,true,5)==ResumeAdvertising);
  assert(startupPlan(s,0,true,false,5)==SkipStartup);
  s.selected=2;
  assert(startupPlan(s,2,false,true,5)==ExcludeUnknown);
  assert(startupPlan(s,2,false,true,0)==WaitForPeer);
  s.value=1;
  assert(startupPlan(s,2,false,true,5)==SkipStartup);
  s.value=-1;
  assert(startupPlan(s,2,true,true,5)==SkipStartup);
  s.value=0;s.windowsRows=1;s.windowsSelected=false;s.selected=0;
  assert(startupPlan(s,0,false,true,5)==WaitForPeer);
}
