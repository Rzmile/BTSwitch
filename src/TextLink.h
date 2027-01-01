#pragma once
// All state is owned by the main queue. Exactly one reader sleeps on the
// helper's pipe. Never enqueue more than one operation or save text to disk.
@interface TextLink : NSObject
@property(strong) NSTask *task;
@property(strong) NSFileHandle *writer;
@property(copy) void (^reply)(NSDictionary *);
@property(copy) void (^lost)(void);
@property BOOL ready;
@end

@implementation TextLink
- (void)stop {
    NSTask *t=self.task;
    self.task=nil;self.ready=NO;self.reply=nil;self.lost=nil;
    if(t.running)[t terminate];
    self.writer=nil;
}
- (void)receive:(NSDictionary *)response task:(NSTask *)t {
    if(t!=self.task)return;
    void (^done)(NSDictionary*)=self.reply;
    void (^end)(void)=self.lost;
    self.reply=nil;
    if(!response||![response[@"Keep"] boolValue]||[response[@"Error"] length])[self stop];
    else self.ready=YES;
    if(done)done(response?:@{@"Error":@"文字连接中断或超时",@"Retry":@YES});
    else if(end){[self stop];end();}
}
- (void)send:(NSDictionary*)q done:(void(^)(NSDictionary*))done {
    if(!self.task||self.reply){done(@{@"Error":@"文字连接尚未就绪"});return;}
    self.reply=done;
    NSTask *t=self.task;
    NSFileHandle *w=self.writer;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        @autoreleasepool {
            NSMutableData *line=[[NSJSONSerialization dataWithJSONObject:q options:0 error:nil] mutableCopy];
            [line appendBytes:"\n" length:1];
            if(!line||![w writeData:line error:nil]){
                dispatch_async(dispatch_get_main_queue(),^{[self receive:nil task:t];});
            }
        }
    });
}
- (void)start:(NSDictionary*)config done:(void(^)(NSDictionary*))done lost:(void(^)(void))lost {
    [self stop];
    NSTask *t=[NSTask new]; NSPipe *in=[NSPipe pipe],*out=[NSPipe pipe];
    t.executableURL=[NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:@"Contents/Helpers/TextBridge"];
    t.standardInput=in;t.standardOutput=out;t.standardError=NSFileHandle.fileHandleWithNullDevice;
    if(fcntl(in.fileHandleForWriting.fileDescriptor,F_SETNOSIGPIPE,1)<0||![t launchAndReturnError:nil]){
        done(@{@"Error":@"无法启动文字组件，请检查应用包"});return;
    }
    self.task=t; self.writer=in.fileHandleForWriting; self.lost=lost;
    NSFileHandle *reader=out.fileHandleForReading;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        NSMutableData *line=[NSMutableData data];
        for(;;){@autoreleasepool {
            uint8_t buf[8192];
            ssize_t n=read(reader.fileDescriptor,buf,sizeof(buf));
            if(n<0&&errno==EINTR)continue;
            if(n<=0 || line.length+n>524288)break;
            [line appendBytes:buf length:n];
            if(((const uint8_t*)line.bytes)[line.length-1]!='\n')continue;
            NSDictionary *res=[NSJSONSerialization JSONObjectWithData:line options:0 error:nil];
            if(![res isKindOfClass:NSDictionary.class])break;
            line=[NSMutableData data];
            dispatch_async(dispatch_get_main_queue(),^{[self receive:res task:t];});
        }}
        [reader closeFile];
        dispatch_async(dispatch_get_main_queue(),^{[self receive:nil task:t];});
        [t waitUntilExit];
    });
    NSMutableDictionary *q=config.mutableCopy;
    q[@"Live"]=@YES;q[@"Op"]=@"test";
    [self send:q done:done];
}
@end

// Lookup scoped to this service on a previously paired computer. Never scan
// RFCOMM ports or use a Bluetooth display name as an identity.
static IOBluetoothSDPUUID *textUUID(void){
    const unsigned char bytes[]={0x7e,0xd6,0xa5,0xbe,0x83,0x1f,0x47,0x39,0x94,0xfd,0xfb,0x34,0x57,0x67,0xcb,0x6a};
    return [IOBluetoothSDPUUID uuidWithBytes:bytes length:sizeof(bytes)];
}
@interface TextSearch:NSObject
@property(copy) void (^callback)(IOBluetoothDevice *,int);
@property(strong) IOBluetoothDevice *target;
@end
@implementation TextSearch
- (void)sdpQueryComplete:(IOBluetoothDevice *)device status:(IOReturn)status {
    dispatch_async(dispatch_get_main_queue(),^{
        if(!self.callback||self.target!=device)return;
        BluetoothRFCOMMChannelID port=0;
        IOBluetoothSDPServiceRecord *record=[device getServiceRecordForUUID:textUUID()];
        if(status!=kIOReturnSuccess || !device.isPaired || !record ||
           [record getRFCOMMChannelID:&port]!=kIOReturnSuccess||port>30)port=0;
        void (^finish)(IOBluetoothDevice*,int)=self.callback;self.callback=nil;finish(device,port);
    });
}
- (void)find:(IOBluetoothDevice*)device done:(void(^)(IOBluetoothDevice*,int))done {
    self.callback=done;self.target=device;
    if(!device.isPaired||[device performSDPQuery:self uuids:@[textUUID()]]!=kIOReturnSuccess){
        self.callback=nil;done(device,0);return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        if(self.callback){self.callback=nil;done(device,0);}
    });
}
@end
