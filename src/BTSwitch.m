#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>
#include "Chord.h"
#include "Guard.h"
#include "WinMotion.h"
#include "AudioRoute.h"
#include "KeyRefresh.h"
#include "Rules.h"
#import "ClipboardBridge.h"
#include <dlfcn.h>
// 优先查询操作 BT Remote 的权限。鼠标事件处理另用 CGPreflightPostEventAccess 检查。
static BOOL permitted(BOOL ask){
    CFStringRef *target=dlsym(RTLD_DEFAULT,"kAXTrustedCheckOptionTargetBundleIdentifier");
    NSMutableDictionary *options=[@{(__bridge NSString*)kAXTrustedCheckOptionPrompt:@(ask)} mutableCopy];
    if(target && *target) options[(__bridge NSString*)*target]=@"io.github.jqssun.btremote";
    return AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
}
static void status(NSString *text) {
    // Overwrite one non-sensitive health field. No event history or device names.
    [NSUserDefaults.standardUserDefaults setObject:text forKey:@"Health"];
}

static NSString *const targetID=@"io.github.jqssun.btremote";
static NSString *const targetPath=@"/Applications/BTRemote.app";
static NSRunningApplication *remote(void) {
    for (NSRunningApplication *app in [NSRunningApplication runningApplicationsWithBundleIdentifier:targetID])
        if ([app.bundleURL.path isEqual:targetPath] && !app.terminated) return app;
    return nil;
}
static id attr(id item,NSString *key){
    if(!item)return nil;
    CFTypeRef res=NULL;
    if(AXUIElementCopyAttributeValue((__bridge AXUIElementRef)item,(__bridge CFStringRef)key,&res)!=kAXErrorSuccess) return nil;
    return CFBridgingRelease(res);
}
static NSString *label(id item) {
    for(NSString *key in @[@"AXTitle",@"AXDescription",@"AXValue"]){
        id v=attr(item,key);
        if([v isKindOfClass:NSString.class] && [v length])return v;
    }
    id title=attr(item,@"AXTitleUIElement");
    id value=attr(title,@"AXValue");
    return [value isKindOfClass:NSString.class]?value:@"";
}
static int boolean(id item) {
    id v=attr(item,@"AXValue");
    return [v respondsToSelector:@selector(intValue)] && ([v isEqual:@0]||[v isEqual:@1]||[v isEqual:@"0"]||[v isEqual:@"1"])?[v intValue]:-1;
}
static bool press(id item) {
    return item && AXUIElementPerformAction((__bridge AXUIElementRef)item,kAXPressAction)==kAXErrorSuccess;
}
@interface Screen:NSObject {
@public struct Snapshot s;
}
@property(strong) id toggle,setup,extra,window,startButton;
@property BOOL le,advertising;
@property int minimized;
@property int extras;
@property int remaining;
@property BOOL blocked;
@end
@implementation Screen
// 遍历辅助功能树生成设备快照。上游标签会随语言和版本变化，识别失败时不猜测控件位置。
- (void)walk:(id)el level:(int)level {
    if(--_remaining<=0 || level>16){_blocked=YES;return;}
    NSString *role=attr(el,@"AXRole");
    if([role isEqual:@"AXSheet"]||[role isEqual:@"AXDialog"]){_blocked=YES;return;}
    NSString *name=label(el);
    if([name isEqual:@"Low Energy"] && [role isEqual:@"AXRadioButton"] && boolean(el)==1)self.le=YES;
    if([name isEqual:@"Start Advertising"] && [role isEqual:@"AXButton"])self.startButton=el;
    if([name isEqual:@"Stop Advertising"] && [role isEqual:@"AXButton"])self.advertising=YES;
    if([name isEqual:@"Direct Input"] && ([role isEqual:@"AXCheckBox"]||[role isEqual:@"AXSwitch"]||[attr(el,@"AXSubrole") isEqual:@"AXSwitch"])){
        self.toggle=el; s.switches++;s.value=boolean(el);s.enabled=[attr(el,@"AXEnabled") boolValue];
    }
    if([name isEqual:@"Setup"] && ([role isEqual:@"AXRadioButton"]||[role isEqual:@"AXButton"]||[role isEqual:@"AXTab"])){
        self.setup=el; s.setupTab=boolean(el)!=1;
    }
    if([role isEqual:@"AXButton"]){
        if([name isEqual:@"Information"])s.deviceRows++;
        else {
            BOOL windows=[name isEqualToString:@"Windows"];
            if(windows)s.windowsRows++;
            if([attr(el,@"AXSelected") boolValue] || boolean(el)==1){
                s.selected++;
                if(windows)s.windowsSelected=true;
                else if([name isEqualToString:@"[Unknown]"]){
                    self.extras++;
                    if(!self.extra)self.extra=el;
                }
            }
        }
    }
    if([name containsString:@"device is active and subscribed"])s.subscribedLegend=true;
    if([role isEqual:@"AXScrollBar"]||[role isEqual:@"AXMenuBar"])return;
    for(id child in attr(el,@"AXChildren")) [self walk:child level:level+1];
}
@end

static int booleanWindow(id window){
    id v=attr(window,@"AXMinimized");
    return [v respondsToSelector:@selector(boolValue)]?[v boolValue]:-1;
}
// This alert is shown for a new subscribed central, including unknown
// devices. Decline only this exact prompt; never accept a connection or
// change permissions. The cancel action navigates to Keyboard.
// 仅在标题、正文和两个按钮同时匹配时选 Not Now，避免替用户确认未知设备。
static BOOL declinePrompt(id sheet){
    NSMutableArray *queue=[NSMutableArray arrayWithObject:sheet];
    BOOL title=NO, message=NO;int cancels=0,enables=0,buttons=0;
    id cancel=nil;
    for(NSUInteger n=0;n<queue.count;n++){
        if(queue.count>60)return NO;
        id node=queue[n];NSString *role=attr(node,@"AXRole");
        if([role isEqual:@"AXStaticText"]){
            NSString *v=label(node);
            title|=[v containsString:@"New device connected"];
            message|=[v containsString:@"Enable Direct Input to use the device with your current keyboard and mouse."];
        }
        if([role isEqual:@"AXButton"]){
            ++buttons;
            if([label(node) isEqual:@"Not Now"]){cancel=node;++cancels;}
            if([label(node) isEqual:@"Enable"])++enables;
        }
        NSArray *kids=attr(node,@"AXChildren");if(kids.count)[queue addObjectsFromArray:kids];
    }
    return dismissNewPeer(title,message,cancels,enables,buttons) &&
        [label(cancel) isEqual:@"Not Now"] && [attr(cancel,@"AXEnabled") boolValue] && press(cancel);
}
static BOOL declineStartupPrompt(NSRunningApplication *app){
    if(!app || app.terminated || !permitted(NO))return NO;
    id root=CFBridgingRelease(AXUIElementCreateApplication(app.processIdentifier));
    AXUIElementSetMessagingTimeout((__bridge AXUIElementRef)root,0.4);
    NSMutableArray *queue=[NSMutableArray arrayWithArray:attr(root,@"AXWindows")?:@[]];
    id focused=attr(root,@"AXFocusedWindow");if(focused)[queue addObject:focused];
    for(NSUInteger i=0;i<queue.count && i<120;i++){
        id item=queue[i];id role=attr(item,@"AXRole");
        if([role isEqual:@"AXSheet"] || [role isEqual:@"AXDialog"] ||
           [attr(item,@"AXSubrole") isEqual:@"AXDialog"])return declinePrompt(item);
        if([role isEqual:@"AXWindow"] || [role isEqual:@"AXGroup"]){
            NSArray *kids=attr(item,@"AXChildren");if(kids.count)[queue addObjectsFromArray:kids];
        }
    }
    return NO;
}
static NSString *scanResult=@"unknown";
static Screen *scan(NSRunningApplication *a) {
    scanResult=@"未找到 Bluetooth Remote 进程";
    if(!a)return nil;
    scanResult=@"请检查辅助功能授权";
    if(!permitted(NO))return nil;
    id root=CFBridgingRelease(AXUIElementCreateApplication(a.processIdentifier));
    AXUIElementSetMessagingTimeout((__bridge AXUIElementRef)root,1.0);
    CFTypeRef raw=NULL;
    AXError err=AXUIElementCopyAttributeValue((__bridge AXUIElementRef)root,kAXWindowsAttribute,&raw);
    NSArray *wins=CFBridgingRelease(raw);
    if(!wins.count){
        id mainWin=attr(root,@"AXMainWindow")?:attr(root,@"AXFocusedWindow");
        if(mainWin)wins=@[mainWin];
    }
    scanResult=[NSString stringWithFormat:@"请显示 BT Remote 主窗口 (%d, %lu)",err,(unsigned long)wins.count];
    for(id win in wins){
        if([attr(win,@"AXRole") isEqual:@"AXSheet"]||[attr(win,@"AXSubrole") isEqual:@"AXDialog"]){scanResult=@"请先关闭 BT Remote 的提示框";return nil;}
        // A minimized window can still expose its controls. Never infer its switch state from visibility.
        Screen *page=[Screen new]; page.remaining=460;page->s.value=-1;
        page.window=win; page.minimized=booleanWindow(win);
        [page walk:win level:0];
        if(page.blocked){scanResult=@"请关闭 BT Remote 的提示框或多余窗口";continue;}
        scanResult=[NSString stringWithFormat:@"窗口节点 %d, mini %d",460-page.remaining,page.minimized];
        if(page->s.switches || page.setup || page->s.deviceRows)return page;
    }
    return nil;
}
static BOOL clearOne(Screen *page) {
    id extra=page.extra;
    if(!extra || ![label(extra) isEqual:@"[Unknown]"] || ![attr(extra,@"AXRole") isEqual:@"AXButton"])return NO;
    if(![attr(extra,@"AXSelected") boolValue] && boolean(extra)!=1)return NO;
    return boolean(page.toggle)==0 && press(extra);
}
static NSString *describe(Screen *page){
    if(!permitted(NO))return @"请为 BTSwitch 开启辅助功能权限";
    if(!page)return scanResult;
    if(page->s.switches==1 && page->s.value==0 && page->s.windowsRows==0)
        return page.advertising?@"广播中，等待 Windows 连接":@"未见 Windows，请检查蓝牙广播";
    switch(decide(page->s)){
        case NeedSetup:return @"切换时将自动选中 Setup";
        case CheckConnection:
            if(canDeselect(page->s,page.extras,6))return @"切换时自动取消未知设备";
            return @"请在 Setup 里只勾选 Windows";
        case EnableInput:return @"已就绪 · 按 ⌃⌥ 切到 Windows";
        case LeaveAlone:return @"Direct Input 已开启 · 按 ⌃⌥ 返回";
        default:return @"请检查 BT Remote 的 Direct Input 开关";
    }
}
// 只取系统计数，用于判断组合键期间有无其他输入，不读取文本。
static uint32_t counter(void){
    CGEventSourceStateID st=kCGEventSourceStateCombinedSessionState;
    return CGEventSourceCounterForEventType(st,kCGEventKeyDown)+
           CGEventSourceCounterForEventType(st,kCGEventLeftMouseDown)+
           CGEventSourceCounterForEventType(st,kCGEventRightMouseDown);
}
static BOOL foreground(NSRunningApplication *app) {
    return app && !app.terminated && app.active && NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier==app.processIdentifier;
}
// Accessory apps without a key window may fail to become active. This
// focus target draws nothing, receives no clicks and handles no events.
@interface FocusWindow:NSWindow
@end
@implementation FocusWindow
- (BOOL)canBecomeKeyWindow{return YES;}
- (BOOL)canBecomeMainWindow{return YES;}
@end
static NSArray<NSNumber *> *rateChoices(void) { return @[@63,@125,@167,@200,@250,@0]; }
static NSString *const disableAudioKey=@"DisableAudioPriority";
static BOOL automaticAudio(void){
    return ![NSUserDefaults.standardUserDefaults boolForKey:disableAudioKey];
}
static NSString *const rateKey=@"WinMotionHz";
// 0 代表用户明确选择不限频。缺少值或档位无效时才用 167 Hz。
static NSInteger selectedHz(void) {
    NSNumber *saved=[NSUserDefaults.standardUserDefaults objectForKey:rateKey];
    return saved && [rateChoices() containsObject:saved] ? saved.integerValue : 167;
}
static NSString *rateName(NSInteger hz) {
    return hz ? [NSString stringWithFormat:@"%ld Hz",(long)hz] : @"不限频";
}
@interface Agent:NSObject <NSApplicationDelegate,NSMenuDelegate>{
    WinMotion motion;
    NSInteger sessionBase;
    BOOL audioRoute,voiceRoute;
    double voiceUntil;
    Recheck recheck;
    NSTimer *recovery;
    AudioObjectPropertyListenerBlock outputListener;
    Chord chord;
    BOOL pending,quietSession,locked;
    int cleanupLeft;
    int startupBudget;
    BOOL resumed,shown;
    int prompts,setupRetries;
    double startedAt;
}
@property(strong) ClipboardBridge *clipboard;
@property(strong) NSTimer *watch;
@property(strong) FocusWindow *focus;
@property(strong) NSRunningApplication *previous;
@property(strong) NSStatusItem *item;
@property(strong) NSMenuItem *state;
@property(strong) NSMenuItem *rateRoot;
@property(strong) id monitor;

@end
@implementation Agent
- (void)note:(NSString*)text {
    self.item.button.toolTip=text;
    self.state.title=text;
}
- (void)showHelp:(id)sender{
    NSAlert *alert=[NSAlert new];alert.messageText=@"BTSwitch  ·  ⌃ + ⌥";
    alert.informativeText=@"按住 Control 和 Option，再一起松开，就能切到已连接的 Windows。再按这两个键返回 Mac。\n\n保持 Bluetooth Remote 运行，Setup 内勾选自己的 Windows。切换时会自动取消 [Unknown] 的勾选。快捷键不负责蓝牙配对。\n\n默认不显示 BT Remote。菜单栏显示 Win 后即可操作。若遇到兼容问题，取消勾选“无窗口切换”。菜单「Windows 鼠标频率」可选 63、125、167、200、250 Hz 或不限频。默认 167 Hz。启用蓝牙音频优先时，蓝牙播放时临时降到 63 Hz，蓝牙麦克风运行时降到 40 Hz（不限频档除外），同时减慢图片传输。配对剪贴板后，复制新文字或图片再切换。Win✓ 时在 Windows 按 Ctrl+V，⇄✓ 时在 Mac 按 ⌘V。跳过文件。复制敏感内容前请暂停剪贴板同步。";
    [NSApp activateIgnoringOtherApps:YES];[alert runModal];
}
// 监听修饰键变化。切回 Mac 由 BT Remote 处理，避免在松键时重复触发。
- (void)installMonitor {
    if(!permitted(NO) || self.monitor)return;
    chord=(Chord){0};
    __weak Agent *weak=self;
    self.monitor=[NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskFlagsChanged handler:^(NSEvent*e){
        Agent *a=weak; if(!a || a.watch)return;
        NSUInteger f=e.modifierFlags;
        int b=(f&NSEventModifierFlagControl?1:0)|(f&NSEventModifierFlagOption?2:0)|
        (f&(NSEventModifierFlagShift|NSEventModifierFlagCommand|NSEventModifierFlagFunction)?4:0);
        uint32_t count=counter();
        if(step(&a->chord,b,e.timestamp,count) && !a->pending)[a trigger:count];
    }];
    [self note:self.monitor?@"已启用 · ⌃⌥":@"无法注册快捷键，请重开 BTSwitch"];
}
// Only the standard Setup page is used. A process launch does not prove
// subscription. Never click Direct Input, pair a host or pick a device here.
// 冷启动时等蓝牙订阅更新。限次重试，只允许取消多余的勾选，不代替用户选择接收端。
- (void)checkStartup {
    if(pending || self.watch || recovery || !permitted(NO))return;
    NSRunningApplication *app=remote();
    if(!app){[self check:nil];return;}
    Screen *p=scan(app);
    double elapsed=NSProcessInfo.processInfo.systemUptime-startedAt;
    if(p && p->s.switches==1 && p->s.value==1)return;
    BOOL cold=[NSProcessInfo.processInfo.arguments containsObject:@"--bt-cold-start"];
    enum StartupPlan plan=p?startupPlan(p->s,p.extras,p.startButton!=nil,p.le,startupBudget):SkipStartup;
    if(p && decide(p->s)==EnableInput)plan=PeerReady;
    if(!p && prompts<3 && declineStartupPrompt(app)){
        ++prompts;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,240*NSEC_PER_MSEC),dispatch_get_main_queue(),^{[self checkStartup];});
        return;
    }
    if(p && decide(p->s)==NeedSetup && (prompts || cold) && setupRetries<3 &&
       [label(p.setup) isEqual:@"Setup"] && press(p.setup)){
        ++setupRetries;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),dispatch_get_main_queue(),^{[self checkStartup];});
        return;
    }
    if(plan==PeerReady){
        self.item.button.title=@"⇄";[self check:nil];return;
    }
    int delay=800;
    if(plan==ExcludeUnknown){
        --startupBudget;
        if(clearOne(p))delay=180;
    } else if(plan==ResumeAdvertising && cold && !resumed && elapsed>=2 && elapsed<=5 &&
              [label(p.startButton) isEqual:@"Start Advertising"] && boolean(p.toggle)==0 &&
              [attr(p.startButton,@"AXEnabled") boolValue]){
        resumed=YES;press(p.startButton);
    }
    if(!shown && cold && app.hidden && elapsed>=(p?9:3)){
        shown=YES;[app unhide];
    }
    if(elapsed>=24){
        self.item.button.title=@"Win ?";
        [self note:describe(p)];status(describe(p));return;
    }
    self.item.button.title=@"…";
    [self note:describe(p)];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,delay*NSEC_PER_MSEC),dispatch_get_main_queue(),^{[self checkStartup];});
}
- (void)check:(id)sender {
    if(!permitted(NO)){status(@"Waiting for BT Remote accessibility permission");[self note:describe(nil)];return;}
    [self installMonitor];
    dispatch_async(dispatch_get_main_queue(), ^{
        Screen *page=scan(remote()); NSString *message=describe(page);
        dispatch_async(dispatch_get_main_queue(), ^{
            if(self.watch || self->pending)return;
            if(page && decide(page->s)==EnableInput)self.item.button.title=@"⇄";
            [self note:message];
            status([NSString stringWithFormat:@"%@, monitor %d, app %d, setup %d, switch %d, value %d, rows %d, target %d, checked %d, target checked %d, subscribed %d, plan %d, motion permission %d, rate %ld",scanResult,self.monitor!=nil,remote()!=nil,page!=nil,page?page->s.switches:0,page?page->s.value:-1,page?page->s.deviceRows:0,page?page->s.windowsRows:0,page?page->s.selected:0,page?page->s.windowsSelected:0,page?page->s.subscribedLegend:0,page?(int)decide(page->s):-1,CGPreflightPostEventAccess(),(long)selectedHz()]);
            if(sender){
                [self showResult:page message:message];
            }
        });
    });
}
- (void)showResult:(Screen*)page message:(NSString*)message {
                NSAlert *alert=[NSAlert new];alert.messageText=message;
                alert.informativeText=page?[NSString stringWithFormat:@"快捷键%@   开关 %d   设备 %d   已选 %d   Windows %@   订阅 %@\n检查不会切换键鼠。",self.monitor?@"已注册":@"未注册",page->s.switches,page->s.deviceRows,page->s.selected,page->s.windowsSelected?@"是":@"否",page->s.subscribedLegend?@"是":@"否"]:@"请确认已打开 Bluetooth Remote，并关闭配对弹窗。";
                [NSApp activateIgnoringOtherApps:YES];[alert runModal];
}
- (void)permission:(id)sender {
    if(permitted(NO)){[self check:nil];return;}
    permitted(YES);
    [self note:describe(nil)];
}
// 使用透明小窗口承接焦点，避免把 BT Remote 的设置窗口带到前台。
- (void)takeFocus {
    if(!self.focus){
        self.focus=[[FocusWindow alloc] initWithContentRect:NSMakeRect(0,0,1,1)
            styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        self.focus.opaque=NO;self.focus.backgroundColor=NSColor.clearColor;
        self.focus.hasShadow=NO;self.focus.ignoresMouseEvents=YES;
        self.focus.excludedFromWindowsMenu=YES;self.focus.animationBehavior=NSWindowAnimationBehaviorNone;
        self.focus.collectionBehavior=NSWindowCollectionBehaviorMoveToActiveSpace |
              NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle |
              NSWindowCollectionBehaviorTransient;
    }
    [self.focus makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}
- (BOOL)ownsFocus:(NSRunningApplication*)app {
    return sessionFocus(quietSession,app && !app.terminated,NSApp.active,!quietSession && foreground(app));
}
- (void)unlock {
    endMoves(&motion);
    if(locked){
        CGAssociateMouseAndMouseCursorPosition(true);
        locked=NO;
    }
}
- (void)restoreFocus:(NSRunningApplication*)app {
    NSRunningApplication *previous=self.previous;
    self.previous=nil;
    if([self ownsFocus:app] || (quietSession && NSApp.active)){
        if(previous && !previous.terminated && previous.processIdentifier!=getpid())
            [previous activateWithOptions:0];
        else if(quietSession)[NSApp deactivate];
    }
}
- (void)finish:(NSString*)message issue:(BOOL)issue{
    if(!self.watch){
        [self unlock];
        if(self.previous)[self restoreFocus:remote()];
        [self.focus orderOut:nil];
    }
    dispatch_async(dispatch_get_main_queue(),^{
        self->pending=NO;[self note:message];status(message);
        if(issue){
            self.item.button.title=self->recovery?@"…":@"Win ?";

            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{if(!self.watch && !self->pending && !self->recovery){Screen *p=scan(remote());self.item.button.title=p && decide(p->s)==EnableInput?@"⇄":@"Win ?";}});
        }
    });
}
- (void)stopWatching {
    [self unlock];
    [self.watch invalidate];
    self.watch=nil;
    self->chord=(Chord){0};
    self.item.button.title=@"⇄";
}
// 返回时清理捕获和光标状态，不把上一段会话的位移补发到本机。
- (void)returnToMac:(NSRunningApplication*)app {
    BOOL used=motion.tap!=NULL;
    [self stopWatching];
    [self restoreFocus:app];
    if(app.terminated)[self.clipboard cancel];else [self.clipboard returnMac];
    [self finish:used?@"已返回 Mac · 鼠标合并已停止":@"已返回 Mac" issue:NO];
}
// Never enter a session while a physical button is down. In particular,
// don't carry a drag from a disconnected session into a new one.
static BOOL buttonHeld(void){
    for(CGMouseButton b=0;b<5;b++)
        if(CGEventSourceButtonState(kCGEventSourceStateHIDSystemState,b))return YES;
    return NO;
}
- (void)awaitPeer:(NSRunningApplication *)app {
    [recovery invalidate];
    recheck=(Recheck){.until=NSProcessInfo.processInfo.systemUptime+12};
    self.item.button.title=@"…";
    __weak Agent *weak=self;
    __block BOOL declined=NO;
    __block unsigned promptsLeft=3;
    recovery=[NSTimer scheduledTimerWithTimeInterval:.25 repeats:YES block:^(NSTimer *t){
        Agent *a=weak;
        if(!a || t!=a->recovery){[t invalidate];return;}
        double now=NSProcessInfo.processInfo.systemUptime;
        if(app.terminated || a.watch || now>=a->recheck.until){
            [t invalidate];a->recovery=nil;
            if(!a.watch){a.item.button.title=@"Win ?";[a note:@"请检查 Windows 连接，再按 ⌃⌥"];}
            return;
        }
        if(a->pending)return;
        Screen *p=scan(app);
        // Same narrowly matched 'Not Now' as on startup. Never accept a
        // new device or enable forwarding based on a reconnect notification.
        if(promptsLeft && (!p || p.blocked || decide(p->s)!=EnableInput) && declineStartupPrompt(app)){
            --promptsLeft;declined=YES;
        }else if(declined && p && decide(p->s)==NeedSetup &&
                 [label(p.setup) isEqual:@"Setup"] && press(p.setup)){
            declined=NO;
        }
        BOOL direct=p && p->s.switches==1 && p->s.value==1;
        if(direct){
            // A user-enabled external session is not ours to toggle.
            [t invalidate];a->recovery=nil;a.item.button.title=@"Win ?";
            [a note:@"BT Remote 已单独开启，请先按 ⌃⌥ 返回"];return;
        }
        BOOL valid=p && decide(p->s)==EnableInput && !hasDirectTap(app.processIdentifier);
        if(reconnectReady(&a->recheck,now,valid,buttonHeld())){
            [t invalidate];a->recovery=nil;
            a.item.button.title=@"⇄";
            [a note:@"Windows 已恢复，请按 ⌃⌥ 重新切换"];
            status(@"Windows 已恢复，等待手动切换");
        }
    }];
}
- (void)abortCapture:(NSRunningApplication*)app reason:(NSString*)reason {
    pending=YES;
    [self.clipboard cancel];
    [self stopWatching];
    Screen *now=scan(app);
    // Do not toggle an already released or ambiguous switch.
    if(now && now->s.switches==1 && boolean(now.toggle)==1)press(now.toggle);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,120*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        Screen *check=scan(app);
        BOOL off=app.terminated || (check && check->s.switches==1 && boolean(check.toggle)==0);
        [self finish:off?reason:@"请立即按 ⌃⌥ 退出 Direct Input" issue:YES];
    });
}
// Direct Input 已开启。监测焦点、设备选择和本机光标，异常时尽快退出。
- (void)watchCapture:(NSRunningApplication*)app page:(Screen*)initial {
    self->chord=(Chord){0};
    self.item.button.title=@"Win";

    __block id toggle=initial.toggle;
    __block unsigned cycle=0;
    __block BOOL peerOK=YES;
    __block KeyRefresh refresh={.releases=hardwareReleases()};
    BOOL recoverKeys=![NSUserDefaults.standardUserDefaults boolForKey:@"DisableKeyRefresh"];
    if(!quietSession && initial.minimized==0 && foreground(app)){
        id button=attr(initial.window,@"AXMinimizeButton");
        if(!button || !press(button))
            AXUIElementSetAttributeValue((__bridge AXUIElementRef)initial.window,kAXMinimizedAttribute,kCFBooleanTrue);
    }
    sessionBase=selectedHz();
    audioRoute=automaticAudio() && bluetoothOutput(true);
    voiceRoute=automaticAudio() && bluetoothMicRunning(false);
    voiceUntil=voiceRoute?NSProcessInfo.processInfo.systemUptime+2:0;
    NSInteger hz=voiceHz(sessionBase,automaticAudio(),audioRoute,voiceRoute);
    BOOL paced=hz && beginMoves(&motion,quietSession,app.processIdentifier,hz);
    if(hz && !paced){
        [self abortCapture:app reason:@"鼠标限频未启动，已停止转发，请检查辅助功能授权"];return;
    }
    [self.clipboard enterWindows];
    const NSPoint anchor=[NSEvent mouseLocation];
    __weak Agent *weak=self;
    self.watch=[NSTimer scheduledTimerWithTimeInterval:.15 repeats:YES block:^(NSTimer *timer){
        Agent *a=weak;
        if(!a){[timer invalidate];return;}
        if(app.terminated){[a returnToMac:app];return;}
        int on=boolean(toggle);
        if(on!=0 && (on<0 || (++cycle%4)==0)){
            Screen *p=scan(app);
            if(p && p->s.switches==1){
                toggle=p.toggle;on=boolean(toggle);
                struct Snapshot snapshot=p->s;snapshot.value=0;
                peerOK=decide(snapshot)==EnableInput;
            } else {on=-1;}
        }
        NSPoint pos=[NSEvent mouseLocation];
        BOOL moved=fabs(pos.x-anchor.x)>1 || fabs(pos.y-anchor.y)>1;
        switch(guardPlan(on,[a ownsFocus:app],moved,peerOK)){
            case Active:
                // Recheck on the existing watchdog if a route notification was lost.
                if(paced && (!a->motion.active || !a->motion.tap || !CGEventTapIsEnabled(a->motion.tap))){
                    [a abortCapture:app reason:@"鼠标限频中断，已停止转发"];return;
                }
                if(cycle && cycle%4==0)[a outputChanged];
                if(recoverKeys)refreshIfNeeded(&refresh,app.processIdentifier);
                break;
            case Released:
                if(!peerOK){
                    [a.clipboard cancel];[a stopWatching];[a restoreFocus:app];
                    [a awaitPeer:app];[a finish:@"等待 Windows 恢复连接" issue:YES];
                }else [a returnToMac:app];
                break;
            case ReleaseForPointer:[a abortCapture:app reason:@"Mac 指针未锁定，已停止转发"];break;
            case ReleaseForFocus:[a abortCapture:app reason:@"前台应用已变化，已停止转发"];break;
            case ReleaseForPeer:
                [a abortCapture:app reason:@"已选设备变化，已停止转发"];
                [a awaitPeer:app];break;
            case VerifyState:
                [a abortCapture:app reason:@"已停止转发，请检查 BT Remote"];
                [a awaitPeer:app];break;
        }
    }];
    NSString *mode=quietSession?@"无窗口":@"兼容模式";
    NSString *rate=paced?[rateName(hz) stringByAppendingString:@" 合并已启用"]:hz?@"合并未生效，当前原速":@"不限频";
    if(paced && hz!=sessionBase)rate=[@"蓝牙音频优先 · " stringByAppendingString:rate];
    [self finish:[NSString stringWithFormat:@"Win · %@ · %@",mode,rate] issue:NO];
}
// 响应默认输出变化，转发时用已有计时器低频复核，不在高频鼠标回调中访问 Core Audio。
- (void)outputChanged {
    if(!self.watch || !motion.active || !automaticAudio())return;
    BOOL current=bluetoothOutput(audioRoute);
    double now=NSProcessInfo.processInfo.systemUptime;
    if(bluetoothMicRunning(voiceRoute))voiceUntil=now+2;
    BOOL voice=now<voiceUntil;
    if(current==audioRoute && voice==voiceRoute)return;
    voiceRoute=voice;
    audioRoute=current;
    NSInteger hz=voiceHz(sessionBase,YES,current,voice);
    if(motion.m.period==motionPeriod(hz))return;
    changeMoveRate(&motion,hz);
    NSString *message=[NSString stringWithFormat:@"Win · %@%@ 合并已启用",
        hz==sessionBase?@"":@"蓝牙音频优先 · ",rateName(hz)];
    [self note:message];status(message);
}
- (void)toggleAudio:(NSMenuItem *)item {
    if(self.watch || pending)return;
    BOOL disable=automaticAudio();
    [NSUserDefaults.standardUserDefaults setBool:disable forKey:disableAudioKey];
    item.state=disable?NSControlStateValueOff:NSControlStateValueOn;
}
- (void)applicationDidResignActive:(NSNotification*)n {
    if(quietSession && locked){
        [self unlock];
        if(self.watch)[self abortCapture:remote() reason:@"前台应用已变化，已停止转发"];
    }
}
- (void)verifyOn:(NSRunningApplication*)app tries:(int)tries {
    Screen *page=scan(app);
    if(page && page->s.switches==1 && boolean(page.toggle)==1) {
        if(![self ownsFocus:app]){
            [self abortCapture:app reason:@"未保持前台，已停止转发"];return;
        }
        struct Snapshot snap=page->s;snap.value=0;
        if(decide(snap)!=EnableInput){
            [self abortCapture:app reason:@"设备选择变化，已停止转发"];return;
        }
        // BT Remote owns its existing BLE event tap. A windowless accessory
        // in the foreground can keep the Mac cursor stationary without
        // activating BT Remote or injecting any mouse or key events.
        // BT Remote inserts its own tap at the head. Install ours after it,
        // so the initial mouse stream cannot bypass coalescing.
        if(selectedHz() && !hasDirectTap(app.processIdentifier)){
            if(!tries){[self abortCapture:app reason:@"未确认 BT Remote 输入状态，已停止转发"];return;}
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,25*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                [self verifyOn:app tries:tries-1];
            });
            return;
        }
        if(quietSession){
            if(CGAssociateMouseAndMouseCursorPosition(false)!=kCGErrorSuccess){
                [self abortCapture:app reason:@"无法锁定指针，请关闭无窗口切换"];return;
            }
            locked=YES;
        }
        [self watchCapture:app page:page];return;
    }
    if(!tries){[self abortCapture:app reason:@"未确认开启，请查看 BT Remote"];return;}
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,70*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        [self verifyOn:app tries:tries-1];
    });
}
// 焦点切换、辅助功能树刷新都可能延迟。每次重试都要重新检查状态，避免重复点击开关。
- (void)enter:(NSRunningApplication*)app serial:(uint32_t)serial tries:(int)tries stable:(BOOL)stable {
    BOOL front=[self ownsFocus:app];
    if(!front || !stable){
        if(quietSession && !front && tries==20 && counter()==serial)
            [NSRunningApplication.currentApplication activateWithOptions:NSApplicationActivateIgnoringOtherApps];
        // Change modes only before touching Direct Input, never while live.
        if(shouldFallback(quietSession,front,tries,counter()==serial,!app.terminated)){
            quietSession=NO;
            [self.focus orderOut:nil];
            if(app.hidden)[app unhide];
            [app activateWithOptions:NSApplicationActivateIgnoringOtherApps];
        }
        if(!quietSession && !front && tries==18 && counter()==serial && !app.terminated)
            [app activateWithOptions:NSApplicationActivateIgnoringOtherApps];
        if(!tries || app.terminated){[self finish:@"未能取得前台，已取消切换" issue:YES];return;}
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,45*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            [self enter:app serial:serial tries:tries-1 stable:front];
        });
        return;
    }
    Screen *page=scan(app);
    if(!page && tries>0 && !app.terminated){
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,65*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            [self enter:app serial:serial tries:tries-1 stable:YES];
        });
        return;
    }
    if(!quietSession && page && decide(page->s)==NeedSetup && tries>0 && press(page.setup)){
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,130*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            [self enter:app serial:serial tries:0 stable:YES];
        });
        return;
    }
    if(page && canDeselect(page->s,page.extras,cleanupLeft)){
        if(counter()!=serial || ![self ownsFocus:app] || !clearOne(page)){
            [self finish:@"未能排除未知设备，已取消切换" issue:YES];return;
        }
        --cleanupLeft;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            [self enter:app serial:serial tries:tries stable:YES];
        });
        return;
    }
    if(!page || decide(page->s)!=EnableInput){
        [self finish:describe(page) issue:!page||decide(page->s)!=LeaveAlone];return;
    }
    BOOL idle=counter()==serial && !buttonHeld() && !([NSEvent modifierFlags] & (NSEventModifierFlagControl|NSEventModifierFlagOption|NSEventModifierFlagShift|NSEventModifierFlagCommand));
    if(!mayEnable([self ownsFocus:app],stable,decide(page->s)==EnableInput,boolean(page.toggle)==0,idle) || !press(page.toggle)){
        [self finish:@"未能安全开启，已取消切换" issue:YES];return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,12*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        [self verifyOn:app tries:6];
    });
}
// 一次完整的快捷键只发起一次切换。先确认接收端，再把焦点从当前应用转走。
- (void)trigger:(uint32_t)serial {
    if(self.watch || self.clipboard.configuring)return;
    if(recovery || buttonHeld()){
        [self note:recovery?@"正在核对 Windows 连接，等 ⇄ 后再切换":@"请先松开鼠标按键再切换"];
        return;
    }
    if([self.item.button.title isEqual:@"Win ?"] && !scan(remote()) && declineStartupPrompt(remote())){
        ++prompts;startupBudget=6;setupRetries=0;startedAt=NSProcessInfo.processInfo.systemUptime;
        [self note:@"已拒绝自动转发，正在核对 Windows"];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),dispatch_get_main_queue(),^{[self checkStartup];});
        return;
    }
    pending=YES;cleanupLeft=6;
    quietSession=![NSUserDefaults.standardUserDefaults boolForKey:@"ShowRemoteWindow"];
    NSRunningApplication *app=remote();
    if(!app){
        [self finish:@"请先打开 BT Remote，连接 Windows" issue:YES];return;
    }
    self.previous=NSWorkspace.sharedWorkspace.frontmostApplication;
    if(quietSession){
        // No unhide, reopen, Dock operation or AXFrontmost on BT Remote.
        Screen *p=scan(app);
        if(!p || (decide(p->s)!=EnableInput && !canDeselect(p->s,p.extras,cleanupLeft))){
            self.previous=nil;
            [self finish:p && decide(p->s)==NeedSetup?@"请先打开 Setup 页":describe(p) issue:YES];return;
        }
        if(counter()!=serial){
            self.previous=nil;
            [self finish:@"输入变化，已取消切换" issue:YES];return;
        }
        [self takeFocus];
    }else{
        if(app.hidden)[app unhide];
        if(!foreground(app))[app activateWithOptions:NSApplicationActivateIgnoringOtherApps];
    }
    [self enter:app serial:serial tries:22 stable:NO];
}
- (void)requestMotion:(id)sender {
    if(self.watch || pending)return;
    if(!CGPreflightPostEventAccess())CGRequestPostEventAccess();
    BOOL enabled=CGPreflightPostEventAccess();
    NSString *msg=enabled?@"已允许鼠标合并":@"鼠标合并需要系统允许控制鼠标";
    status(msg);[self note:msg];
    if(!enabled){
        __weak Agent *weak=self;
        __block unsigned tries=0;
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t){
            Agent *a=weak;
            if(!a || a.watch || ++tries>120){[t invalidate];return;}
            if(CGPreflightPostEventAccess()){[t invalidate];[a check:nil];}
        }];
    }
}
- (void)refreshRate {
    NSInteger hz=selectedHz();
    self.rateRoot.title=[NSString stringWithFormat:@"Windows 鼠标频率   %@",rateName(hz)];
    for(NSMenuItem *row in self.rateRoot.submenu.itemArray)
        row.state=row.tag==hz?NSControlStateValueOn:NSControlStateValueOff;
}
- (void)chooseRate:(NSMenuItem*)item {
    if(self.watch || pending || ![rateChoices() containsObject:@(item.tag)])return;
    [NSUserDefaults.standardUserDefaults setInteger:item.tag forKey:rateKey];
    [self refreshRate];
}
- (void)addRates:(NSMenu *)menu {
    self.rateRoot=[menu addItemWithTitle:@"Windows 鼠标频率" action:nil keyEquivalent:@""];
    NSMenu *choices=[[NSMenu alloc] initWithTitle:@"Windows 鼠标频率"];
    self.rateRoot.submenu=choices;
    for(NSNumber *n in rateChoices()){
        NSMenuItem *choice=[choices addItemWithTitle:rateName(n.integerValue) action:@selector(chooseRate:) keyEquivalent:@""];
        choice.tag=n.integerValue;choice.target=self;
    }
    [self refreshRate];
}
- (void)toggleKeyRefresh:(NSMenuItem*)item {
    if(self.watch || pending)return;
    BOOL disable=item.state==NSControlStateValueOn;
    [NSUserDefaults.standardUserDefaults setBool:disable forKey:@"DisableKeyRefresh"];
    item.state=disable?NSControlStateValueOff:NSControlStateValueOn;
}
- (void)toggleQuiet:(NSMenuItem*)item {
    if(self.watch || pending)return;
    BOOL show=item.state==NSControlStateValueOn;
    [NSUserDefaults.standardUserDefaults setBool:show forKey:@"ShowRemoteWindow"];
    item.state=show?NSControlStateValueOff:NSControlStateValueOn;
}
- (void)menuWillOpen:(NSMenu*)menu{[self check:nil];}
- (void)applicationDidFinishLaunching:(NSNotification*)n {

    if([NSRunningApplication runningApplicationsWithBundleIdentifier:NSBundle.mainBundle.bundleIdentifier].count>1){
        NSAlert *notice=[NSAlert new];notice.messageText=@"已有键鼠切换程序正在运行";
        notice.informativeText=@"请先返回 Mac，退出正在运行的 BTSwitch，再启动本应用。";
        [notice runModal];[NSApp terminate:nil];return;
    }
    self.item=[NSStatusBar.systemStatusBar statusItemWithLength:60];
    self.item.button.title=@"⇄";self.item.button.accessibilityLabel=@"BTSwitch";
    NSMenu *menu=[NSMenu new];menu.delegate=self;
    self.state=[menu addItemWithTitle:@"BTSwitch  ·  ⌃⌥" action:nil keyEquivalent:@""];
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *quiet=[menu addItemWithTitle:@"无窗口切换" action:@selector(toggleQuiet:) keyEquivalent:@""];
    quiet.target=self;
    quiet.state=[NSUserDefaults.standardUserDefaults boolForKey:@"ShowRemoteWindow"]?NSControlStateValueOff:NSControlStateValueOn;
    [self addRates:menu];
    NSMenuItem *audio=[menu addItemWithTitle:@"蓝牙音频优先" action:@selector(toggleAudio:) keyEquivalent:@""];
    audio.target=self;
    audio.state=automaticAudio()?NSControlStateValueOn:NSControlStateValueOff;
    audio.toolTip=@"Mac 使用蓝牙音频输出时，减慢图片传输，Windows 鼠标播放时 63 Hz、蓝牙开麦时 40 Hz（不限频档除外）。手选 63 Hz 也会减慢图片。";
    __weak Agent *routeAgent=self;
    outputListener=^(UInt32 count,const AudioObjectPropertyAddress *changes){ [routeAgent outputChanged]; };
    if(AudioObjectAddPropertyListenerBlock(kAudioObjectSystemObject,&outputRouteProperty,dispatch_get_main_queue(),outputListener)!=noErr)
        outputListener=nil; // 保留进入时检查和定时复核。
    NSMenuItem *refresh=[menu addItemWithTitle:@"松键后补发键盘状态" action:@selector(toggleKeyRefresh:) keyEquivalent:@""];
    refresh.target=self;
    refresh.state=[NSUserDefaults.standardUserDefaults boolForKey:@"DisableKeyRefresh"]?NSControlStateValueOff:NSControlStateValueOn;
    refresh.toolTip=@"缓解蓝牙繁忙时的连续输入。仅在转发时尝试，下一次切换生效。";
    self.clipboard=[ClipboardBridge new];
    self.clipboard.audioPriority=^BOOL{ return automaticAudio(); };
    self.clipboard.forceSlowPictures=^BOOL{ return selectedHz()==63; };
    [self.clipboard attach:menu status:self.item];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"检查鼠标合并权限" action:@selector(requestMotion:) keyEquivalent:@""].target=self;
    [menu addItemWithTitle:@"检查连接（不切换）" action:@selector(check:) keyEquivalent:@""].target=self;
    [menu addItemWithTitle:@"检查辅助功能权限" action:@selector(permission:) keyEquivalent:@""].target=self;
    [menu addItemWithTitle:@"使用说明" action:@selector(showHelp:) keyEquivalent:@""].target=self;
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"退出 BTSwitch" action:@selector(terminate:) keyEquivalent:@"q"].target=NSApp;
    self.item.menu=menu;
    self.item.button.title=@"…";status(@"Starting");startupBudget=6;startedAt=NSProcessInfo.processInfo.systemUptime;
    if(permitted(NO))[self installMonitor];
    if([NSProcessInfo.processInfo.arguments containsObject:@"--request-win-motion"]){
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,1200*NSEC_PER_MSEC),dispatch_get_main_queue(),^{[self requestMotion:nil];});
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 650*NSEC_PER_MSEC),dispatch_get_main_queue(),^{[self checkStartup];});
    if(!permitted(NO)){
        status(@"等待辅助功能授权");[self permission:nil];
        [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:YES block:^(NSTimer *timer){
            if(permitted(NO)){[timer invalidate];[self check:nil];}
        }];
    }
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)app hasVisibleWindows:(BOOL)visible {
    if(!visible){if(!permitted(NO))[self permission:nil];else [self check:self];}
    return NO;
}
- (void)applicationWillTerminate:(NSNotification*)n {
    [recovery invalidate];recovery=nil;
    if(outputListener)AudioObjectRemovePropertyListenerBlock(kAudioObjectSystemObject,&outputRouteProperty,dispatch_get_main_queue(),outputListener);
    [self.clipboard stopLink];[self.clipboard cancel];
    BOOL wasActive=self.watch!=nil;
    [self stopWatching];
    [self.focus orderOut:nil];
    if(wasActive){
        Screen *p=scan(remote());
        if(p && p->s.switches==1 && boolean(p.toggle)==1)press(p.toggle);
    }
    if(self.monitor)[NSEvent removeMonitor:self.monitor];
}
@end
int main(void){
    @autoreleasepool{NSApplication *app=[NSApplication sharedApplication];[app setActivationPolicy:NSApplicationActivationPolicyAccessory];Agent *a=[Agent new];app.delegate=a;[app run];(void)a;}
    return 0;
}
