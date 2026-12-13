#import <CoreAudio/CATapDescription.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import "Mixer.h"
#import "Render.h"
#import <AppKit/AppKit.h>
#import <AudioToolbox/AudioHardwareService.h>
#import <libproc.h>
#import <unistd.h>

static const AudioObjectID systemID = kAudioObjectSystemObject;
static const UInt32 global = kAudioObjectPropertyScopeGlobal;
static const UInt32 input = kAudioDevicePropertyScopeInput;
static const UInt32 output = kAudioDevicePropertyScopeOutput;

static BOOL readValue(AudioObjectID obj, UInt32 prop, UInt32 scope, void *dst, UInt32 size) {
    AudioObjectPropertyAddress addr = {prop, scope, kAudioObjectPropertyElementMain};
    UInt32 actual = size;
    return obj && !AudioObjectGetPropertyData(obj, &addr, 0, NULL, &actual, dst) && actual == size;
}
static UInt32 number(AudioObjectID obj, UInt32 prop) {
    UInt32 value = 0;
    return readValue(obj, prop, global, &value, sizeof value) ? value : 0;
}
static NSString *stringValue(AudioObjectID obj, UInt32 prop) {
    CFStringRef value = NULL;
    return readValue(obj, prop, global, &value, sizeof value) && value ? CFBridgingRelease(value) : @"";
}
static NSArray<NSNumber *> *objectList(AudioObjectID obj, UInt32 prop, UInt32 scope) {
    AudioObjectPropertyAddress addr = {prop, scope, 0};
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(obj, &addr, 0, NULL, &size) || !size) return @[];
    NSMutableData *data = [NSMutableData dataWithLength:size];
    AudioObjectID *ids = data.mutableBytes;
    if (AudioObjectGetPropertyData(obj, &addr, 0, NULL, &size, ids)) return @[];
    NSMutableArray *values = [NSMutableArray array];
    for (UInt32 i=0; i<size/sizeof(*ids); i++) [values addObject:@(ids[i])];
    return values;
}

@implementation Device
@end

static BOOL writable(UInt32 dev, UInt32 prop, UInt32 scope) {
    AudioObjectPropertyAddress addr = {prop, scope, 0};
    Boolean yes = false;
    return dev && !AudioObjectIsPropertySettable(dev, &addr, &yes) && yes;
}
static UInt32 volumeKey(UInt32 dev, UInt32 scope) {
    if (writable(dev, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope))
        return kAudioHardwareServiceDeviceProperty_VirtualMainVolume;
    return kAudioDevicePropertyVolumeScalar;
}
static Device *deviceInfo(BOOL mic) {
    Device *d = [Device new];
    UInt32 dev = number(systemID, mic ? kAudioHardwarePropertyDefaultInputDevice :
                                        kAudioHardwarePropertyDefaultOutputDevice);
    d.identifier = dev;
    d.name = dev ? stringValue(dev, kAudioObjectPropertyName) : (mic ? @"未找到输入设备" : @"未找到输出设备");
    UInt32 scope = mic ? input : output, key = volumeKey(dev, scope);
    Float32 v; UInt32 m;
    d.volume = writable(dev,key,scope) && readValue(dev,key,scope,&v,sizeof v) ? lround(v*100) : -1;
    d.muted = writable(dev,kAudioDevicePropertyMute,scope) &&
        readValue(dev,kAudioDevicePropertyMute,scope,&m,sizeof m) ? !!m : -1;
    return d;
}

// The HAL calls this on a realtime thread. No allocations, logging or Objective-C calls.
static OSStatus processAudio(AudioDeviceID dev, const AudioTimeStamp *now,
    const AudioBufferList *in, const AudioTimeStamp *inTime,
    AudioBufferList *out, const AudioTimeStamp *outTime, void *ctx) {
    render(ctx, in, out);
    return noErr;
}

static unsigned streamChannels(NSNumber *stream) {
    AudioStreamBasicDescription f = {};
    if (!readValue(stream.unsignedIntValue, kAudioStreamPropertyVirtualFormat, global, &f, sizeof f)
        || f.mFormatID != kAudioFormatLinearPCM || !(f.mFormatFlags & kAudioFormatFlagIsFloat)
        || f.mBitsPerChannel != 32 || f.mBytesPerFrame != 4*f.mChannelsPerFrame) return 0;
    return f.mChannelsPerFrame;
}

@interface Route : NSObject {
    AudioObjectID _tap, _aggregate;
    AudioDeviceIOProcID _proc;
    RenderState _state;
    BOOL _started;
    double _lastCallback;
}
@property (copy) NSArray<NSNumber *> *processes;
@property (copy) NSString *uid;
@property double rate;
@property (copy) NSString *error;
- (void)stop;
- (void)start:(float)gain device:(AudioObjectID)device;
- (void)adjust:(float)gain;
@end

@implementation Route
- (void)stop {
    if (_started) AudioDeviceStop(_aggregate, _proc);
    if (_proc) AudioDeviceDestroyIOProcID(_aggregate, _proc);
    if (_aggregate) AudioHardwareDestroyAggregateDevice(_aggregate);
    if (_tap) AudioHardwareDestroyProcessTap(_tap);
    _started = NO;
    _proc = NULL;
    _aggregate = _tap = 0;
}
- (void)dealloc { [self stop]; }
- (void)fail:(NSString *)reason code:(OSStatus)code {
    [self stop];
    _error = code ? [NSString stringWithFormat:@"%@ (%d)", reason, (int)code] : reason;
}
- (void)start:(float)gain device:(AudioObjectID)device {
    _state.target = gain;
    _state.current = fminf(gain,1.f);
    _state.release = expf(-1.f / (float)(0.15 * MAX(8000, _rate)));
    _state.step = 1.0f / (float)(0.012 * MAX(8000, _rate));
    CATapDescription *tap = [[CATapDescription alloc] initStereoMixdownOfProcesses:_processes];
    tap.name = @"DuoMix";
    tap.privateTap = YES;
    tap.muteBehavior = CATapMutedWhenTapped;
    OSStatus err = AudioHardwareCreateProcessTap(tap, &_tap);
    if (err) return [self fail:@"无法接入应用声音" code:err];
    NSString *tapID = stringValue(_tap, kAudioTapPropertyUID);
    if (!tapID.length) return [self fail:@"未找到音频流" code:0];
    NSDictionary *spec = @{
        @kAudioAggregateDeviceNameKey: @"DuoMix",
        @kAudioAggregateDeviceUIDKey: NSUUID.UUID.UUIDString,
        @kAudioAggregateDeviceIsPrivateKey: @YES,
        @kAudioAggregateDeviceIsStackedKey: @NO,
        @kAudioAggregateDeviceTapAutoStartKey: @NO,
        @kAudioAggregateDeviceMainSubDeviceKey: _uid,
        @kAudioAggregateDeviceSubDeviceListKey: @[@{
            @kAudioSubDeviceUIDKey: _uid, @kAudioSubDeviceInputChannelsKey: @0
        }],
        @kAudioAggregateDeviceTapListKey: @[@{
            @kAudioSubTapUIDKey: tapID, @kAudioSubTapDriftCompensationKey: @YES
        }]
    };
    err = AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)spec, &_aggregate);
    if (err) return [self fail:@"无法创建播放设备" code:err];

    // Physical input streams can precede the tap on duplex hardware. Disable them.
    NSArray *ins = objectList(_aggregate, kAudioDevicePropertyStreams, input);
    NSArray *outs = objectList(_aggregate, kAudioDevicePropertyStreams, output);
    if (!ins.count || !outs.count) return [self fail:@"设备没有可用音频流" code:0];
    unsigned last = streamChannels(ins.lastObject);
    unsigned first = streamChannels(outs.firstObject);
    if (last == 2) _state.inputCount = 1;
    else if (last == 1 && ins.count >= 2 && streamChannels(ins[ins.count-2]) == 1)
        _state.inputCount = 2;
    else return [self fail:@"不支持此输入格式" code:0];
    _state.inputIndex = (unsigned)ins.count - _state.inputCount;
    if (_state.inputIndex && _state.inputIndex != objectList(device,kAudioDevicePropertyStreams,input).count)
        return [self fail:@"无法区分设备输入" code:0];
    if (first == 2 || (first == 1 && outs.count == 1)) _state.outputCount = 1;
    else if (first == 1 && streamChannels(outs[1]) == 1) _state.outputCount = 2;
    else return [self fail:@"不支持此输出格式" code:0];

    err = AudioDeviceCreateIOProcID(_aggregate, processAudio, &_state, &_proc);
    if (err) return [self fail:@"无法连接播放设备" code:err];
    if (_state.inputIndex) {
        UInt32 bytes = (UInt32)(sizeof(AudioHardwareIOProcStreamUsage) + (ins.count-1)*sizeof(UInt32));
        NSMutableData *data = [NSMutableData dataWithLength:bytes];
        AudioHardwareIOProcStreamUsage *usage = data.mutableBytes;
        usage->mIOProc = (void *)_proc;
        usage->mNumberStreams = (UInt32)ins.count;
        for (unsigned i=_state.inputIndex; i<ins.count; i++) usage->mStreamIsOn[i] = 1;
        AudioObjectPropertyAddress address = {kAudioDevicePropertyIOProcStreamUsage,input,0};
        err = AudioObjectSetPropertyData(_aggregate,&address,0,NULL,bytes,usage);
        if (err) return [self fail:@"无法隔离输入设备" code:err];
    }
    err = AudioDeviceStart(_aggregate, _proc);
    if (err) return [self fail:@"启动失败，请检查录音权限" code:err];
    _started = YES;
    _lastCallback = NSProcessInfo.processInfo.systemUptime;
}
- (void)adjust:(float)gain {
    _state.target = gain;
    if (!_started) return;
    double now = NSProcessInfo.processInfo.systemUptime;
    if (atomic_exchange(&_state.callbacks,0)) _lastCallback = now;
    if (_state.invalid) [self fail:@"音频格式已改变" code:0];
    else if (now - _lastCallback > 3) [self fail:@"音频无响应，请检查权限" code:0];
}
- (BOOL)hasSignal { return atomic_exchange(&_state.audible, false); }
- (BOOL)limiting { return atomic_exchange(&_state.reducing, false); }
@end

@interface Track ()
@property (strong) NSMutableArray<NSNumber *> *ids;
@property BOOL elsewhere;
@end
@implementation Track
- (instancetype)init {
    if ((self = [super init])) {
        _ids = [NSMutableArray array];
        _path = _key = _status = _name = @"";
    }
    return self;
}
@end

static NSString *const chat = @"com.tencent.xinWeChat";
static NSString *const chrome = @"com.google.Chrome";
static NSString *const safari = @"com.apple.Safari";
static NSString *const webkit = @"com.apple.WebKit.GPU";

static NSString *appKey(NSString *bundle, NSString *owner, NSString *fallback) {
    for (NSString *identifier in @[owner, bundle]) {
        if ([identifier isEqual:chat] || [identifier hasPrefix:@"com.tencent.xinWeChat."] ||
            [identifier hasPrefix:@"com.tencent.flue."]) return chat;
        if ([identifier isEqual:chrome] || [identifier hasPrefix:@"com.google.Chrome.helper"]) return chrome;
        if ([identifier isEqual:safari] || [identifier hasPrefix:@"com.apple.Safari."]) return safari;
        if (identifier.length) return identifier;
    }
    return fallback;
}
static NSInteger effectiveVolume(NSInteger level, BOOL boost) {
    return MAX(0, MIN(600, boost ? lround(level * 1.5) : level));
}

@implementation Mixer {
    NSMutableDictionary<NSString *, Route *> *_routes;
}
- (instancetype)init {
    if ((self = [super init])) _routes = [NSMutableDictionary dictionary];
    return self;
}
- (void)stop {
    for (Route *route in _routes.allValues) [route stop];
    [_routes removeAllObjects];
}
- (BOOL)setDevice:(UInt32)dev input:(BOOL)mic volume:(NSInteger)volume mute:(NSInteger)mute {
    if (!dev || dev != number(systemID, mic ? kAudioHardwarePropertyDefaultInputDevice :
                                               kAudioHardwarePropertyDefaultOutputDevice)) return NO;
    UInt32 scope = mic ? input : output;
    if (volume >= 0 && volume <= 100) {
        AudioObjectPropertyAddress addr = {volumeKey(dev,scope),scope,0};
        float val = volume/100.f;
        if (AudioObjectSetPropertyData(dev,&addr,0,NULL,sizeof val,&val)) return NO;
    }
    if (mute >= 0) {
        AudioObjectPropertyAddress addr = {kAudioDevicePropertyMute,scope,0};
        UInt32 val = !!mute;
        if (AudioObjectSetPropertyData(dev,&addr,0,NULL,sizeof val,&val)) return NO;
    }
    return YES;
}
- (void)refresh:(NSDictionary<NSString *,NSNumber *> *)levels boost:(NSString *)boost enabled:(BOOL)enabled {
    _output = deviceInfo(NO);
    _input = deviceInfo(YES);
    _calling = NO;
    AudioObjectID device = _output.identifier;
    NSString *uid = stringValue(device,kAudioDevicePropertyDeviceUID);
    double rate = 0;
    readValue(device,kAudioDevicePropertyNominalSampleRate,global,&rate,sizeof rate);
    NSMutableDictionary<NSString *,Track *> *groups = [NSMutableDictionary dictionary];
    for (NSString *key in @[chat,chrome,safari]) {
        Track *track = [Track new];
        track.key = key;
        track.name = [key isEqual:chat] ? @"微信" : ([key isEqual:chrome] ? @"Google Chrome" : @"Safari");
        track.path = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:key].path ?: @"";
        groups[key] = track;
    }
    NSArray *pids = objectList(systemID,kAudioHardwarePropertyProcessObjectList,global);
    for (NSNumber *obj in pids) {
        UInt32 oid = obj.unsignedIntValue;
        pid_t pid = (pid_t)number(oid,kAudioProcessPropertyPID);
        if (pid <= 1 || pid == getpid()) continue;
        BOOL playing = number(oid,kAudioProcessPropertyIsRunningOutput);
        BOOL recording = number(oid,kAudioProcessPropertyIsRunningInput);
        if (!playing && !recording) continue;
        NSString *bundle = stringValue(oid,kAudioProcessPropertyBundleID);
        char buffer[PROC_PIDPATHINFO_MAXSIZE] = {};
        proc_pidpath(pid,buffer,sizeof buffer);
        NSString *exe = [NSString stringWithUTF8String:buffer] ?: @"";
        if ([exe.lastPathComponent isEqual:@"coreaudiod"]) continue;
        NSRange range = [exe rangeOfString:@".app/" options:NSCaseInsensitiveSearch];
        NSString *path = range.location == NSNotFound ? @"" : [exe substringToIndex:NSMaxRange(range)-1];
        NSBundle *app = path.length ? [NSBundle bundleWithPath:path] : nil;
        NSString *key = appKey(bundle,app.bundleIdentifier ?: @"",exe.length ? exe : [NSString stringWithFormat:@"PID %d",pid]);
        if ([key isEqual:chat] && recording) _calling = YES;
        if (!playing) continue;
        Track *track = groups[key];
        if (!track) {
            track = [Track new];
            track.key = key;
            track.path = path;
            track.name = [app objectForInfoDictionaryKey:@"CFBundleDisplayName"] ?:
                         [app objectForInfoDictionaryKey:@"CFBundleName"] ?:
                         [NSRunningApplication runningApplicationWithProcessIdentifier:pid].localizedName ?:
                         (exe.length ? exe.lastPathComponent : key);
            if ([key isEqual:webkit]) track.name = @"WebKit · 可能含 Safari";
            groups[key] = track;
        }
        track.playing = YES;
        NSArray *devices = objectList(oid,kAudioProcessPropertyDevices,output);
        // A stereo mixdown would move other devices' sound. Leave those processes alone.
        if (devices.count && (devices.count > 1 || ![devices containsObject:@(device)])) {
            track.elsewhere = YES;
            continue;
        }
        [track.ids addObject:obj];
    }
    NSMutableSet *keep = [NSMutableSet set];
    for (Track *t in groups.allValues) {
        NSInteger base = levels[t.key] ? levels[t.key].integerValue : 100;
        t.effective = effectiveVolume(base,enabled && _calling && [boost isEqual:t.key] && ![t.key isEqual:chat]);
        if (!enabled || !t.playing || !t.ids.count || !uid.length || t.effective == 100) {
            if (!enabled) t.status = @"已暂停";
            else if (!t.playing) t.status = @"等待播放";
            else if (!uid.length) t.status = @"无可用输出";
            else if (t.elsewhere) t.status = @"其他输出设备";
            else t.status = @"原声播放";
            continue;
        }
        [keep addObject:t.key];
        [t.ids sortUsingSelector:@selector(compare:)];
        Route *route = _routes[t.key];
        float gain = t.effective/100.f;
        if (![route.processes isEqual:t.ids] || ![route.uid isEqual:uid] || route.rate != rate) {
            [route stop];
            route = [Route new];
            route.uid = uid;
            route.rate = rate;
            route.processes = t.ids;
            _routes[t.key] = route;
            [route start:gain device:device];
        } else [route adjust:gain];
        t.failed = route.error.length > 0;
        BOOL signal = route.hasSignal, limitedNow = route.limiting;
        if (t.failed) t.status = route.error;
        else if (!signal) t.status = @"等待声音或授权";
        else if (t.elsewhere) t.status = @"部分进程已调节";
        else if (!t.effective) t.status = @"已静音";
        else if (t.effective <= 100) t.status = @"调节中";
        else t.status = [NSString stringWithFormat:@"%@ · +%.1f dB",
                           limitedNow ? @"峰值保护" : @"放大中", 20*log10(gain)];
    }
    for (NSString *key in _routes.allKeys) {
        if (![keep containsObject:key]) {
            [_routes[key] stop];
            [_routes removeObjectForKey:key];
        }
    }
    _tracks = [groups.allValues sortedArrayUsingComparator:^NSComparisonResult(Track *a, Track *b) {
        NSArray *top = @[chat,chrome,safari];
        NSUInteger x = [top indexOfObject:a.key], y = [top indexOfObject:b.key];
        if (x != y) return x < y ? NSOrderedAscending : NSOrderedDescending;
        return [a.name localizedStandardCompare:b.name];
    }];
}
@end
