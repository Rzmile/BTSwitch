#define main BTSwitchAppMain
#import "BTSwitch.m"
#undef main
#include <assert.h>
int main(void){@autoreleasepool{
    [NSApplication sharedApplication];
    Agent *a=[Agent new]; NSMenu *m=[NSMenu new];
    [a addRates:m];NSMenu *choices=a.rateRoot.submenu;
    assert(choices.numberOfItems==6 && selectedHz()==167);
    for(int n=0;n<6;n++){
        NSMenuItem *item=[choices itemAtIndex:n];NSInteger hz=rateChoices()[n].integerValue;
        assert(item.tag==hz && item.target==a && item.action==@selector(chooseRate:));
        [a chooseRate:item];
        assert([a.rateRoot.title containsString:rateName(hz)] && selectedHz()==hz);
        int selected=0;
        for(NSMenuItem *e in choices.itemArray)selected+=e.state==NSControlStateValueOn;
        assert(selected==1 && item.state==NSControlStateValueOn);
        Agent *next=[Agent new];[next addRates:[NSMenu new]];
        assert([next.rateRoot.submenu itemAtIndex:n].state==NSControlStateValueOn);
    }
    [NSUserDefaults.standardUserDefaults removeObjectForKey:rateKey];
    assert(isBluetoothTransport(kAudioDeviceTransportTypeBluetooth));
    assert(isBluetoothTransport(kAudioDeviceTransportTypeBluetoothLE));
    assert(!isBluetoothTransport(kAudioDeviceTransportTypeUSB));
    assert(!isBluetoothTransport(kAudioDeviceTransportTypeBuiltIn));
    NSMenuItem *audio=[NSMenuItem new];
    assert(automaticAudio());
    [a toggleAudio:audio];assert(!automaticAudio() && audio.state==NSControlStateValueOff);
    [a toggleAudio:audio];assert(automaticAudio() && audio.state==NSControlStateValueOn);
    [NSUserDefaults.standardUserDefaults removeObjectForKey:disableAudioKey];
    puts("PASS six rates, menu restore, audio transport detection, preference");
}return 0;}
