#import <Foundation/Foundation.h>
#import <IOBluetooth/IOBluetooth.h>
#include <sys/socket.h>
#include <unistd.h>

// The helper owns one RFCOMM channel per switch. Keep IOBluetooth on its main
// run loop, entirely outside the process handling keyboard/mouse events.
static IOBluetoothRFCOMMChannel *channel;
static int sink=-1;
@interface TextChannel:NSObject<IOBluetoothRFCOMMChannelDelegate>
@end
@implementation TextChannel
-(void)rfcommChannelData:(IOBluetoothRFCOMMChannel*)ch data:(void*)bytes length:(size_t)n {
    while(n){
        ssize_t k=write(sink,bytes,n);
        if(k<=0){shutdown(sink,SHUT_WR);return;}
        bytes=(char*)bytes+k;n-=k;
    }
}
-(void)rfcommChannelClosed:(IOBluetoothRFCOMMChannel*)ch {shutdown(sink,SHUT_WR);}
@end
static TextChannel *receiver;
int btOpen(char *address,int port){
 @autoreleasepool{
    IOBluetoothDevice *device=[IOBluetoothDevice deviceWithAddressString:[NSString stringWithUTF8String:address]];
    if(!device || !device.isPaired || port<1 || port>30)return -1;
    int fds[2];
    if(socketpair(AF_UNIX,SOCK_STREAM,0,fds))return -2;
    sink=fds[1];
    struct timeval timeout={20,0};
    setsockopt(sink,SOL_SOCKET,SO_SNDTIMEO,&timeout,sizeof(timeout));
    receiver=[TextChannel new];
    if([device openRFCOMMChannelSync:&channel withChannelID:port delegate:receiver]!=kIOReturnSuccess || !channel){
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
