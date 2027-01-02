#import <Cocoa/Cocoa.h>
#include <assert.h>
static NSPasteboard *simBoard;
#import "src/ClipboardBridge.h"

@interface Sim : ClipboardBridge
@property(copy) NSString *last;
@end
@implementation Sim
- (void)show:(NSString *)msg mark:(NSString *)mark {
    self.last=mark;
    if([mark isEqual:@"!"]&&!getenv("BTS_SIM_MEMORY"))fprintf(stderr,"status: %s\n", msg.UTF8String);
}
@end
static void waitDone(Sim *b) {
    NSDate *stop=[NSDate dateWithTimeIntervalSinceNow:45];
    while ((b.preparing || b.worker || b.link.reply || b.waitForLink) && stop.timeIntervalSinceNow>0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.002]];
    assert(!b.preparing && !b.worker && !b.link.reply && !b.waitForLink);
}
static void put(NSString *s) {
    [simBoard clearContents];assert([simBoard setString:s forType:NSPasteboardTypeString]);
}
static void benchmark(NSString *key) {
    for(NSNumber *length in @[@256,@1024,@10240,@65536]) {
        NSString *mode=[NSString stringWithFormat:@"speed-%@",length];
        NSString *out=[@"" stringByPaddingToLength:length.unsignedIntegerValue withString:@"m" startingAtIndex:0];
        NSString *in=[@"" stringByPaddingToLength:length.unsignedIntegerValue withString:@"w" startingAtIndex:0];
        for(int trial=0;trial<7;trial++) {
            @autoreleasepool {
                Sim *client=[Sim new];
                client.timing=[[NSMenuItem alloc] initWithTitle:@"test" action:nil keyEquivalent:@""];
                client.previous=simBoard.changeCount;
                client.pair=@{@"Address":mode,@"Port":@27,@"Key":key};
                put(out);
                [client enterWindows];
                waitDone(client);
                assert([client.last isEqual:@"✓"]&&client.toWindowsMS>0);
                [client returnMac];
                waitDone(client);
                assert([client.last isEqual:@"✓"]&&client.toMacMS>0);
                assert([[simBoard stringForType:NSPasteboardTypeString] isEqual:in]);
                assert(!client.timing.hidden&&[client.timing.title containsString:@"ms"]);
                printf("%lu %.3f %.3f\n",length.unsignedLongValue,client.toWindowsMS,client.toMacMS);
            }
        }
    }
}
#include <libproc.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <unistd.h>

static uint64_t footprint(pid_t pid) {
    struct rusage_info_v2 u={0};
    if(proc_pid_rusage(pid,RUSAGE_INFO_V2,(rusage_info_t *)&u)!=0)return 0;
    return u.ri_phys_footprint;
}
static void cancelStress(Sim *client) {
    NSString *data=[@"" stringByPaddingToLength:65536 withString:@"\\n" startingAtIndex:0];
    for(int i=0;i<25;i++){
        @autoreleasepool {
            put(data);
            [client enterWindows];
            NSTask *old=client.worker;
            assert(old);
            [client cancel];
            assert(!client.worker&&client.retiring==old);
            [client enterWindows];
            assert(!client.worker&&!client.session&&client.retiring==old);
            [client cancel];
            NSDate *until=[NSDate dateWithTimeIntervalSinceNow:5];
            while(client.retiring && until.timeIntervalSinceNow>0)
                [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.003]];
            assert(!client.retiring&&!old.running);
        }
    }
    assert(waitpid(-1,NULL,WNOHANG)==-1&&errno==ECHILD);
    puts("PASS 25 cancelled large writes with immediate re-entry, no overlapping helpers");
}
static void memoryTest(NSString *key) {
    Sim *client=[Sim new];
    client.timing=[[NSMenuItem alloc] initWithTitle:@"memory" action:nil keyEquivalent:@""];
    client.previous=simBoard.changeCount;
    NSString *small=[@"" stringByPaddingToLength:1024 withString:@"m" startingAtIndex:0];
    NSString *large=[@"" stringByPaddingToLength:65536 withString:@"\n" startingAtIndex:0];
    uint64_t base=0,helper=0;
    int baseFD=0;
    client.pair=@{@"Address":@"limit",@"Port":@27,@"Key":key};
    cancelStress(client);
    for(int pass=1;pass<=500;pass++){
        @autoreleasepool {
            BOOL full=pass%5==0;
            client.pair=@{@"Address":full?@"limit":@"speed-1024",@"Port":@27,@"Key":key};
            put(full?large:small);
            for(int leg=0;leg<2;leg++){
                if(leg==0)[client enterWindows];else [client returnMac];
                NSTask *task=client.worker;
                assert(task);
                NSDate *end=[NSDate dateWithTimeIntervalSinceNow:10];
                while(client.worker&&end.timeIntervalSinceNow>0){
                    if(task.running){uint64_t sample=footprint(task.processIdentifier);if(sample>helper)helper=sample;}
                    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.004]];
                }
                if(client.worker||task.running||![client.last isEqual:@"✓"]){
                    fprintf(stderr,"pass %d leg %d, worker=%d running=%d exit=%d mark=%s\n",
                        pass,leg,client.worker!=nil,task.running,task.running?-1:task.terminationStatus,
                        client.last.UTF8String);
                }
                assert(!client.worker&&!task.running&&[client.last isEqual:@"✓"]);
            }
        }
        if(pass==10||pass==50||pass%100==0){
            @autoreleasepool {
                [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.12]];
                assert(!client.worker&&!client.session);
                assert(waitpid(-1,NULL,WNOHANG)==-1&&errno==ECHILD);
                struct proc_fdinfo fds[512];
                int n=proc_pidinfo(getpid(),PROC_PIDLISTFDS,0,fds,sizeof(fds));
                assert(n>0&&n<sizeof(fds));
                int count=n/sizeof(fds[0]);
                uint64_t host=footprint(getpid());
                assert(host>0);
                if(!base){base=host;baseFD=count;}
                printf("%d switches: host %.2f MiB, sampled helper peak %.2f MiB, fds %d, no remaining children\n",
                    pass*2,host/1048576.0,helper/1048576.0,count);
                fflush(stdout);
                assert(count<=baseFD+2 && host<=base+8*1024*1024);
            }
        }
    }
}

static void images(NSString *key){
    Sim *client=[Sim new];
    client.link=[TextLink new];
    client.previous=simBoard.changeCount;
    client.audioPriority=^BOOL{ return YES; };
    client.forceSlowPictures=^BOOL{ return YES; };
    client.pair=@{@"Address":@"image",@"Port":@27,@"Key":key};
    [client connectKnown];waitDone(client);
    assert(client.link.ready&&client.link.supportsImages);
    NSData *sample=pictureSample();
    assert(sample.length>150000);
    NSInteger prev=simBoard.changeCount;
    __block int updates=0;
    client.link.progress=^(NSInteger percent,BOOL sending){assert(percent>=0&&percent<=100);updates++;};
    [client measureImages:nil];waitDone(client);
    assert(simBoard.changeCount==prev&&[client.last isEqual:@"✓"]&&updates>=4);
    NSString *bench=[NSUserDefaults.standardUserDefaults stringForKey:@"ImageBenchmark"];
    printf("PASS echo without clipboard mutation: %s (%d progress updates)\n",bench.UTF8String,updates);
    for(int turn=0;turn<2;turn++){@autoreleasepool{
        if(turn)[client stopLink];
        [simBoard clearContents];assert([simBoard setData:sample forType:NSPasteboardTypePNG]);
        [client enterWindows];
        if(turn)assert(client.waitForLink&&!client.preparing);
        waitDone(client);
        assert([client.last isEqual:@"✓"]);
        [client returnMac];
        if(turn)put(@"keep me");
        waitDone(client);
        if(turn){
            assert([[simBoard stringForType:NSPasteboardTypeString] isEqual:@"keep me"]);
            continue;
        }
        assert([client.last isEqual:@"✓"]);
        assert(client.toWindowsMS>7500 && client.toMacMS>7500);
        NSData *got=[simBoard dataForType:NSPasteboardTypePNG];
        assert(got.length>150000&&!pictureType(simBoard));
        NSBitmapImageRep *a=[NSBitmapImageRep imageRepWithData:sample],*b=[NSBitmapImageRep imageRepWithData:got];
        assert(a.pixelsWide==b.pixelsWide&&a.pixelsHigh==b.pixelsHigh);
        for(int y=0;y<220;y+=13)for(int x=0;x<256;x+=7){
            NSUInteger first[5],second[5];
            [a getPixel:first atX:x y:y];[b getPixel:second atX:x y:y];
            for(int j=0;j<3;j++)assert(labs((long)first[j]-(long)second[j])<=2);
        }
        printf("PASS PNG -> DIB -> PNG sample %lu B, to Windows %.0f ms, Mac %.0f ms, helper %.2f MiB\n",(unsigned long)sample.length,client.toWindowsMS,client.toMacMS,footprint(client.link.task.processIdentifier)/1048576.0);
    }}
    [simBoard clearContents];assert([simBoard setData:sample forType:NSPasteboardTypePNG]);
    [client enterWindows];[client returnMac];waitDone(client);
    assert(!client.session&&!client.inWindows&&[simBoard dataForType:NSPasteboardTypePNG]);
    [client stopLink];
    [simBoard clearContents];assert([simBoard setData:sample forType:NSPasteboardTypePNG]);
    int before=updates;
    [client enterWindows];assert(client.waitForLink);
    put(@"changed during reconnect");waitDone(client);
    assert(updates==before&&[client.last isEqual:@"–"]);
    assert([[simBoard stringForType:NSPasteboardTypeString] isEqual:@"changed during reconnect"]);
    [client cancel];[client stopLink];
    [simBoard clearContents];assert([simBoard setData:sample forType:NSPasteboardTypePNG]);
    [client enterWindows];assert(client.waitForLink);
    [client returnMac];waitDone(client);
    assert(!client.waitForLink&&!client.session&&!client.inWindows&&!client.link.task&&updates==before);
    [client stopLink];
    puts("PASS reconnect delivers pending image, newer copy wins, switch cancels pending and active preparation");
}
int main(void){
    @autoreleasepool {
        [NSApplication sharedApplication];
        simBoard=[NSPasteboard pasteboardWithUniqueName];
        assert(simBoard);
        NSString *key=NSProcessInfo.processInfo.environment[@"BTS_SIM_KEY"];
        assert(key.length==26);
        if(getenv("BTS_SIM_PICTURES")){
            images(key);[simBoard releaseGlobally];return 0;
        }
        if(getenv("BTS_SIM_MEMORY")){
            memoryTest(key);
            [simBoard releaseGlobally];
            return 0;
        }
        if(getenv("BTS_SIM_RATE")){
            benchmark(key);
            [simBoard releaseGlobally];
            return 0;
        }
        for(NSString *mode in @[@"normal",@"legacy",@"limit"]){
            Sim *client=[Sim new];
            client.link=[TextLink new];client.previous=simBoard.changeCount;
            client.pair=@{@"Address":mode,@"Port":@27,@"Key":key};
            [client connectKnown];waitDone(client);
            if([mode isEqual:@"legacy"]){assert(!client.link.ready&&client.legacy);continue;}
            assert(client.link.ready&&!client.legacy);
            NSTask *only=client.link.task;
            BOOL full=[mode isEqual:@"limit"];
            int n=full?3:500;
            NSString *out=full?[@"" stringByPaddingToLength:65536 withString:@"\n" startingAtIndex:0]:@"你好 Windows 🧑‍💻\nhttps://example.invalid/a?x=1&y=2\n\tprint(\"<test>\")\n";
            NSString *back=full?[@"" stringByPaddingToLength:65536 withString:@"w" startingAtIndex:0]:@"你好 Mac 🍊\n  next();\n";
            for(int k=0;k<n;k++){@autoreleasepool{
                put(out);[client enterWindows];waitDone(client);
                assert([client.last isEqual:@"✓"]&&client.link.task==only);
                [client returnMac];waitDone(client);
                assert([client.last isEqual:@"✓"]&&client.link.task==only);
                assert([[simBoard stringForType:NSPasteboardTypeString] isEqual:back]);
            }}
            printf("PASS %d switches on one %s link, helper %.2f MiB\n",2*n,mode.UTF8String,footprint(only.processIdentifier)/1048576.0);fflush(stdout);
            [client togglePause:nil];
            [only waitUntilExit];assert(!client.link.task&&!client.link.ready);
            [NSUserDefaults.standardUserDefaults removeObjectForKey:@"TextPairPaused"];
        }
        for(NSString *which in @[@"normal",@"limit",@"unchanged",@"race",@"cancel"]){
            Sim *client=[Sim new];
            client.previous=simBoard.changeCount;
            client.pair=@{@"Address":which,@"Port":@27,@"Key":key};
            NSString *s=@"你好 Windows 🧑‍💻\nhttps://example.invalid/a?x=1&y=2\n\tprint(\"<test>\")\n";
            NSString *expected=@"你好 Mac 🍊\n  next();\n";
            if([which isEqual:@"limit"]){
                s=[@"" stringByPaddingToLength:65536 withString:@"\n" startingAtIndex:0];
                expected=[@"" stringByPaddingToLength:65536 withString:@"w" startingAtIndex:0];
            }
            BOOL idle=[which isEqual:@"unchanged"];
            if(!idle)put(s);
            NSTimeInterval start=NSProcessInfo.processInfo.systemUptime;
            [client enterWindows];
            waitDone(client);
            NSTimeInterval turn=NSProcessInfo.processInfo.systemUptime;
            assert([client.last isEqual:(idle?@"":@"✓")]);
            assert(idle?client.toWindowsMS==0:client.toWindowsMS>0);
            NSInteger before=simBoard.changeCount;
            [client returnMac];
            if([which isEqual:@"race"])put(@"new local");
            if([which isEqual:@"cancel"]){
                NSTask *child=client.worker;
                assert(child);
                [client cancel];
                [child waitUntilExit];
                [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
                assert(!client.session&&!client.worker&&simBoard.changeCount==before);
            }else{
                waitDone(client);
                if([which isEqual:@"race"]){
                    assert(client.toMacMS==0);
                    assert([client.last isEqual:@"!"]);
                    assert([[simBoard stringForType:NSPasteboardTypeString] isEqual:@"new local"]);
                }else if(idle) {
                    assert(simBoard.changeCount==before&&[client.last isEqual:@""]);
                }else {
                    assert([client.last isEqual:@"✓"]);
                    assert([[simBoard stringForType:NSPasteboardTypeString] isEqual:expected]);
                    assert(!copiedText(simBoard,client.previous,NULL));
                }
            }
            printf("PASS %s, helper + simulated link, to Win %.1f ms, return %.1f ms\n",which.UTF8String,
                   (turn-start)*1000,(NSProcessInfo.processInfo.systemUptime-turn)*1000);
        }
        [simBoard releaseGlobally];
    }
    return 0;
}
