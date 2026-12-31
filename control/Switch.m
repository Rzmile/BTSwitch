#import <AppKit/AppKit.h>
#include <unistd.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <errno.h>
#include <string.h>

enum Operation { Toggle, Start, Stop, Status };
enum Target { Remote, Helper };
#ifndef UNIT_TEST
// 限定路径和标识，避免误退出用户正在调试的另一份应用。
static NSString *const paths[] = {@"/Applications/BTRemote.app", @"/Applications/BTSwitch.app"};
static NSString *const ids[] = {@"io.github.jqssun.btremote", @"local.btswitch.mac"};
#endif
static NSString *failure;
static BOOL fail(NSString *s){failure=s; return NO;}
#ifndef UNIT_TEST
static NSRunningApplication *running(enum Target n) {
    for(NSRunningApplication *a in [NSRunningApplication runningApplicationsWithBundleIdentifier:ids[n]])
        if(!a.terminated && [a.bundleURL.path isEqualToString:paths[n]])return a;
    return nil;
}
static BOOL installed(enum Target n) {
    NSBundle *bundle=[NSBundle bundleWithPath:paths[n]];
    return [bundle.bundleIdentifier isEqualToString:ids[n]] &&
        [NSFileManager.defaultManager isExecutableFileAtPath:bundle.executablePath];
}
static BOOL live(enum Target n){return running(n)!=nil;}
static void waitStep(void){
    @autoreleasepool{[NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.06]];}
}
static BOOL coldStart;
static BOOL ensureRunning(enum Target n) {
    NSRunningApplication *a=running(n);
    if(!a){
        NSWorkspaceOpenConfiguration *c=[NSWorkspaceOpenConfiguration configuration];
        c.activates=NO; c.hides=(n==Remote); c.addsToRecentItems=NO;
        c.allowsRunningApplicationSubstitution=NO;
        if(n==Remote)coldStart=YES;
        if(n==Helper && coldStart)c.arguments=@[@"--bt-cold-start"];
        __block BOOL done=NO;
        __block NSRunningApplication *launched=nil;
        [NSWorkspace.sharedWorkspace openApplicationAtURL:[NSURL fileURLWithPath:paths[n]]
                configuration:c completionHandler:^(NSRunningApplication *app,NSError *err){
            launched=app; done=YES;
        }];
        double end=NSProcessInfo.processInfo.systemUptime+8;
        while(!done && NSProcessInfo.processInfo.systemUptime<end)waitStep();
        if(![launched.bundleURL.path isEqualToString:paths[n]] ||
           ![launched.bundleIdentifier isEqualToString:ids[n]])return NO;
        a=launched;
    }
    double end=NSProcessInfo.processInfo.systemUptime+6;
    while(!a.terminated && !a.finishedLaunching && NSProcessInfo.processInfo.systemUptime<end)waitStep();
    return !a.terminated && a.finishedLaunching && live(n);
}
static BOOL quit(enum Target n){
    NSRunningApplication *a=running(n);
    if(!a)return YES;
    if(![a terminate] && !a.terminated)return NO;
    double end=NSProcessInfo.processInfo.systemUptime+6;
    while(!a.terminated && NSProcessInfo.processInfo.systemUptime<end)waitStep();
    return a.terminated && !live(n);
}
#else
#include <assert.h>
static int state,available,broken,trace;
static BOOL live(enum Target n){return !!(state&(1<<n));}
static BOOL installed(enum Target n){return !!(available&(1<<n));}
static BOOL ensureRunning(enum Target n){
    if(live(n))return YES;
    trace=trace*10+n+1; if(broken==n+1)return NO;
    state|=1<<n;return YES;
}
static BOOL quit(enum Target n){
    if(!live(n))return YES;
    trace=trace*10+n+3;if(broken==n+3)return NO;
    state&=~(1<<n);return YES;
}
#endif
// 两款应用都在运行时才关闭。只开了一个则补齐另一个，启动失败只撤销本次启动的进程。
static BOOL perform(enum Operation op) {
    BOOL r=live(Remote), h=live(Helper);
    if(op==Status)return YES;
    if(op==Toggle)op=(r && h)?Stop:Start;
    if(op==Stop){
        // The helper's regular termination handler reconnects the local
        // pointer and ends Direct Input before the BLE peripheral exits.
        if(!quit(Helper))return fail(@"BTSwitch 还在运行。请先按 Control + Option 回到 Mac，再关闭。");
        if(!quit(Remote))return fail(@"BTSwitch 已退出。请在 BT Remote 中确认退出。");
        return YES;
    }
    if(!installed(Remote) || !installed(Helper))return fail(@"请检查应用程序文件夹中的 BTRemote.app 和 BTSwitch.app。");
    if(!ensureRunning(Remote))return fail(@"BT Remote 未能启动，请检查应用是否可用。");
    if(!ensureRunning(Helper) || !live(Remote)){
        if(!h && live(Helper))quit(Helper);
        if(!r && !live(Helper))quit(Remote);
        return fail(@"未能同时启动两款应用，请检查 BTSwitch 和 BT Remote。");
    }
    return YES;
}
#ifndef UNIT_TEST
int main(int argc,char **argv){@autoreleasepool{
    enum Operation op=Toggle;
    BOOL cli=argc>1 && strncmp(argv[1],"-psn_",5)!=0;
    if(cli){
        if(!strcmp(argv[1],"on"))op=Start;
        else if(!strcmp(argv[1],"off"))op=Stop;
        else if(!strcmp(argv[1],"status"))op=Status;
        else if(strcmp(argv[1],"toggle"))return 64;
    }
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    // Serialize rapid clicks. A user-private lock is released on exit.
    NSString *path=[NSTemporaryDirectory() stringByAppendingPathComponent:@"local.btcontrol.lock"];
    int fd=open(path.fileSystemRepresentation,O_RDWR|O_CREAT|O_CLOEXEC|O_NOFOLLOW,0600);
    if(fd<0)return 73;
    if(flock(fd,LOCK_EX|LOCK_NB)!=0){close(fd);return 75;}
    BOOL ok=perform(op);
    if(!ok){
        if(cli)fprintf(stderr,"%s\n",failure.UTF8String);
        else{
            NSAlert *alert=[NSAlert new];alert.messageText=@"键鼠开关";alert.informativeText=failure;
            [NSApp activateIgnoringOtherApps:YES];[alert runModal];
        }
    }else if(cli){
        BOOL r=live(Remote),h=live(Helper);
        puts(r&&h?"程序已启动 · 请等菜单栏 ⇄ 后再按 Control + Option":r||h?"仅一个程序在运行":"已关闭");
    }
    if(!cli && ok)usleep(400000);
    close(fd);return ok?0:1;
}}
#else
int main(void){@autoreleasepool{
    available=3;
    for(int i=0;i<4;i++){
        state=i;trace=0;assert(perform(Toggle));assert(state==(i==3?0:3));
        assert((trace==(int[]){12,2,1,43}[i]));
        state=i;trace=0;assert(perform(Start)&&state==3);assert(perform(Start)&&state==3);
        trace=0;assert(perform(Stop)&&state==0&&trace==43);assert(perform(Stop)&&trace==43);
        state=i;trace=0;assert(perform(Status)&&state==i&&!trace);
    }
    state=0;available=1;assert(!perform(Start)&&state==0);
    available=3;broken=1;assert(!perform(Start)&&state==0);
    broken=2;assert(!perform(Start)&&state==0);
    state=1;assert(!perform(Start)&&state==1);
    state=3;broken=4;assert(!perform(Stop)&&state==3);
    broken=3;assert(!perform(Stop)&&state==1);
    puts("PASS: toggle, startup, shutdown, status, partial state, rollback and quit refusal");
}}
#endif
