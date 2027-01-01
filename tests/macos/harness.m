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
    if([mark isEqual:@"!"])fprintf(stderr,"status: %s\n", msg.UTF8String);
}
@end
static void waitDone(Sim *b) {
    NSDate *stop=[NSDate dateWithTimeIntervalSinceNow:20];
    while (b.worker && stop.timeIntervalSinceNow>0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.002]];
    assert(!b.worker);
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
int main(void){
    @autoreleasepool {
        [NSApplication sharedApplication];
        simBoard=[NSPasteboard pasteboardWithUniqueName];
        assert(simBoard);
        NSString *key=NSProcessInfo.processInfo.environment[@"BTS_SIM_KEY"];
        assert(key.length==26);
        if(getenv("BTS_SIM_RATE")){
            benchmark(key);
            [simBoard releaseGlobally];
            return 0;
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
