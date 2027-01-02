#import <Cocoa/Cocoa.h>
#import <CoreAudio/CoreAudio.h>
#import "AudioRoute.h"
#include <assert.h>
static bool onBT;
static bool mic;
#define bluetoothMicRunning(fallback) (mic)
#define bluetoothOutput(fallback) (onBT)
#define main BTSwitchAppMain
#import "BTSwitch.m"
#undef main
@interface Sim : Agent
-(void)verify;
@end
@implementation Sim
-(void)verify {
    self.watch=[NSTimer timerWithTimeInterval:86400 repeats:NO block:^(NSTimer *t){}];
    sessionBase=167;motion.active=YES;motion.m=(Motion){.x=9,.y=-5,.period=6000000,.due=2006000000};
    audioRoute=NO;
    for(int i=0;i<100;i++){
        onBT=true; [self outputChanged]; [self outputChanged];
        assert(motion.m.period==16000000 && motion.m.due==2016000000 && motion.m.x==9 && motion.m.y==-5);
        onBT=false; [self outputChanged];
        assert(motion.m.period==6000000 && motion.m.due==2006000000 && motion.m.x==9 && motion.m.y==-5);
    }
    onBT=true;mic=true;[self outputChanged];assert(motion.m.period==25000000);
    mic=false;[self outputChanged];assert(motion.m.period==25000000);
    voiceUntil=0;[self outputChanged];assert(motion.m.period==16000000);
    onBT=false;[self outputChanged];assert(motion.m.period==6000000);
    assert(selectedHz()==167);
    [self stopWatching];onBT=true;[self outputChanged];assert(!motion.active && !motion.tap && !self.watch && !motion.m.period);
}
@end
int main(void){@autoreleasepool{[[Sim new] verify];puts("PASS 100 simulated route cycles, outstanding deltas and deadlines preserved, inactive after return");}}
