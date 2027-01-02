#pragma once
#import <CoreAudio/CoreAudio.h>
#include <stdbool.h>

// 只查系统默认输出的传输类型。无需打开音频流、读取声音或匹配耳机名称。
static const AudioObjectPropertyAddress outputRouteProperty={
    kAudioHardwarePropertyDefaultOutputDevice,kAudioObjectPropertyScopeGlobal,kAudioObjectPropertyElementMain
};
static inline bool isBluetoothTransport(UInt32 kind) {
    return kind==kAudioDeviceTransportTypeBluetooth || kind==kAudioDeviceTransportTypeBluetoothLE;
}
static inline bool bluetoothOutput(bool fallback) {
    AudioDeviceID device=kAudioObjectUnknown;
    UInt32 size=sizeof(device);
    if(AudioObjectGetPropertyData(kAudioObjectSystemObject,&outputRouteProperty,0,NULL,&size,&device)!=noErr ||
       device==kAudioObjectUnknown)return fallback;
    AudioObjectPropertyAddress transport={kAudioDevicePropertyTransportType,kAudioObjectPropertyScopeGlobal,kAudioObjectPropertyElementMain};
    UInt32 kind=0;
    size=sizeof(kind);
    if(AudioObjectGetPropertyData(device,&transport,0,NULL,&size,&kind)!=noErr)return fallback;
    return isBluetoothTransport(kind);
}

// Read device metadata only. Never open an input stream or request audio samples.
static inline bool bluetoothMicRunning(bool fallback) {
    AudioDeviceID device=kAudioObjectUnknown;
    AudioObjectPropertyAddress a={kAudioHardwarePropertyDefaultInputDevice,kAudioObjectPropertyScopeGlobal,kAudioObjectPropertyElementMain};
    UInt32 size=sizeof(device),kind=0,running=0;
    if(AudioObjectGetPropertyData(kAudioObjectSystemObject,&a,0,NULL,&size,&device)!=noErr ||
       device==kAudioObjectUnknown)return fallback;
    a.mSelector=kAudioDevicePropertyTransportType;
    size=sizeof(kind);
    if(AudioObjectGetPropertyData(device,&a,0,NULL,&size,&kind)!=noErr)return fallback;
    if(!isBluetoothTransport(kind))return false;
    a.mSelector=kAudioDevicePropertyDeviceIsRunningSomewhere;
    size=sizeof(running);
    if(AudioObjectGetPropertyData(device,&a,0,NULL,&size,&running)!=noErr)return fallback;
    return running!=0;
}
