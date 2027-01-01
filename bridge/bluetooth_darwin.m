#import <Foundation/Foundation.h>
#import <IOBluetooth/IOBluetooth.h>
#import <CoreBluetooth/CoreBluetooth.h>
#include <sys/socket.h>
#include <unistd.h>

// The helper owns one reusable RFCOMM channel. Keep IOBluetooth on its main
// run loop, entirely outside the process handling keyboard/mouse events.
static IOBluetoothRFCOMMChannel *channel;
static int sink=-1;
extern void btLost(void);
@interface TextChannel:NSObject<IOBluetoothRFCOMMChannelDelegate>
@property(atomic) int opening;
@end
@implementation TextChannel
-(void)rfcommChannelOpenComplete:(IOBluetoothRFCOMMChannel*)ch status:(IOReturn)err {
    self.opening=err==kIOReturnSuccess?1:-1;
}
-(void)rfcommChannelData:(IOBluetoothRFCOMMChannel*)ch data:(void*)bytes length:(size_t)n {
    while(n){
        ssize_t k=write(sink,bytes,n);
        if(k<=0){shutdown(sink,SHUT_WR);return;}
        bytes=(char*)bytes+k;n-=k;
    }
}
-(void)rfcommChannelClosed:(IOBluetoothRFCOMMChannel*)ch {shutdown(sink,SHUT_WR);btLost();}
@end
static TextChannel *receiver;

@interface TextRadio : NSObject<CBCentralManagerDelegate>
@property(atomic) BOOL reported;
@end
@implementation TextRadio
-(void)centralManagerDidUpdateState:(CBCentralManager *)central {self.reported=YES;}
@end
int btOpen(char *address,int port){
 @autoreleasepool{
    if(port<1 || port>30)return -1;
    // IOBluetooth can already report ON while the underlying CoreBluetooth
    // manager still rejects opens. Let both stacks deliver their callbacks.
    TextRadio *radio=[[[TextRadio alloc] init] autorelease];
    CBCentralManager *manager=[[[CBCentralManager alloc] initWithDelegate:radio queue:nil
        options:@{CBCentralManagerOptionShowPowerAlertKey:@NO}] autorelease];
    [IOBluetoothDevice pairedDevices];
    double limit=NSProcessInfo.processInfo.systemUptime+3.0;
    while(NSProcessInfo.processInfo.systemUptime<limit){
        if(radio.reported && manager.state!=CBManagerStateUnknown && manager.state!=CBManagerStateResetting)break;
        @autoreleasepool { CFRunLoopRunInMode(kCFRunLoopDefaultMode,.05,false); }
    }
    if(!radio.reported || manager.state!=CBManagerStatePoweredOn)return -4;
    // Classic peer registration has its own run-loop turn after poweredOn.
    // This runs once per fresh link, never for a switch on a live link.
    CFRunLoopRunInMode(kCFRunLoopDefaultMode,.35,false);
    IOBluetoothDevice *device=[IOBluetoothDevice deviceWithAddressString:[NSString stringWithUTF8String:address]];
    if(!device || !device.isPaired)return -1;
    if(manager.state!=CBManagerStatePoweredOn)return -4;
    int fds[2];
    if(socketpair(AF_UNIX,SOCK_STREAM,0,fds))return -2;
    sink=fds[1];
    int yes=1;setsockopt(sink,SOL_SOCKET,SO_NOSIGPIPE,&yes,sizeof(yes));
    struct timeval timeout={20,0};
    setsockopt(sink,SOL_SOCKET,SO_SNDTIMEO,&timeout,sizeof(timeout));
    receiver=[TextChannel new];
    // The synchronous API timed out at ~3.1s on cold connections. Drive
    // asynchronous establishment on the helper's main run loop instead.
    IOReturn rc=[device openRFCOMMChannelAsync:&channel withChannelID:port delegate:receiver];
    double deadline=NSProcessInfo.processInfo.systemUptime+9;
    while(rc==kIOReturnSuccess&&channel&&!receiver.opening&&NSProcessInfo.processInfo.systemUptime<deadline){
        @autoreleasepool {CFRunLoopRunInMode(kCFRunLoopDefaultMode,0.15,true);}
    }
    if(rc!=kIOReturnSuccess||!channel||receiver.opening!=1||![channel isOpen]){
        if(rc==kIOReturnSuccess&&channel){
            [channel setDelegate:nil];[channel closeChannel];[channel release];channel=nil;
        }
        [receiver release]; receiver=nil;
        close(fds[0]);close(fds[1]);sink=-1;
        return -3;
    }
    return fds[0];
 }
}
int btSend(void *p,int n){
    __block int count=0;
    dispatch_sync(dispatch_get_main_queue(),^{
      @autoreleasepool{
        int mtu=[channel getMTU];
        while(mtu && count<n){
            int len=MIN(mtu,n-count);
            if([channel writeSync:(char*)p+count length:len]!=kIOReturnSuccess)break;
            count+=len;
        }
      }
    });
    return count;
}
void btStop(void){dispatch_async(dispatch_get_main_queue(),^{CFRunLoopStop(CFRunLoopGetMain());});}
void btLoop(void){
 @autoreleasepool{
    CFRunLoopRun();
    [channel setDelegate:nil];[channel closeChannel];
    [channel release];[receiver release];close(sink);
 }
}
