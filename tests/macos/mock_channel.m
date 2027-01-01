#include <time.h>
// Synthetic bytes/s pacing in the mock only. Both directions include TLS.
static void paceChunk(size_t n) {
    const char *value=getenv("BTS_SIM_RATE");
    if(!value)return;
    long rate=strtol(value,NULL,10);
    if(rate<10000||rate>1000000)return;
    struct timespec delay={0,(long)(n*1000000000ULL/(unsigned long)rate)};
    nanosleep(&delay,NULL);
}
static int bridgePair[2];
int peerFD(void) { return bridgePair[1]; }
@interface LocalLoop : NSObject
@end
@implementation LocalLoop
- (UInt16)getMTU {
    return 990;
}
- (IOReturn)writeSync:(void *)p length:(UInt16)len {
    paceChunk(len);
    return write(bridgePair[0], p, len) == len ? kIOReturnSuccess : kIOReturnError;
}
- (void)setDelegate:(id)x {
}
- (void)closeChannel {
    close(bridgePair[0]);
}
@end
int btOpen(char *address, int port) {
    @autoreleasepool {
        int fds[2];
        if (socketpair(AF_UNIX, SOCK_STREAM, 0, fds) ||
            socketpair(AF_UNIX, SOCK_STREAM, 0, bridgePair))
            return -2;
        sink = fds[1];
        receiver = [TextChannel new];
        channel = (IOBluetoothRFCOMMChannel *)[LocalLoop new];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
          char buf[990];
          ssize_t count;
          while ((count = read(bridgePair[0], buf, sizeof(buf))) > 0) {
              paceChunk((size_t)count);
              [receiver rfcommChannelData:channel data:buf length:count];
          }
          [receiver rfcommChannelClosed:channel];
        });
        return fds[0];
    }
}
