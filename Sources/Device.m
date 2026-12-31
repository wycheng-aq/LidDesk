#import "Device.h"
#ifndef LD_TEST
#import <CoreAudio/CoreAudio.h>
#import <CommonCrypto/CommonDigest.h>
#endif
#import <IOKit/IOMessage.h>
#import <IOKit/pwr_mgt/IOPM.h>
#import <IOKit/pwr_mgt/IOPMLib.h>
#import <IOKit/pwr_mgt/IOPMLibDefs.h>
#include <dlfcn.h>
#include <mach/mach_time.h>
#include <sys/sysctl.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

double LDTime(void) {
    static mach_timebase_info_data_t scale;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        mach_timebase_info(&scale);
    });
    return (double)mach_continuous_time() * scale.numer / scale.denom / 1e9;
}

NSString *LDBootID(void) {
    char idbuf[128] = {0};
    size_t n = sizeof idbuf;
    return sysctlbyname("kern.bootsessionuuid", idbuf, &n, NULL, 0) == 0 ? @(idbuf) : @"";
}

NSString *LDDataFolder(void) {
#ifdef LD_TEST
    return NSProcessInfo.processInfo.environment[@"LD_TEST_TMP"];
#else
    return [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES)
                .firstObject stringByAppendingPathComponent:@"LidDesk"];
#endif
}

static NSString *path(NSString *name) { return [LDDataFolder() stringByAppendingPathComponent:name]; }

NSData *LDJSON(id object) {
    return [NSJSONSerialization dataWithJSONObject:object options:NSJSONWritingSortedKeys error:nil];
}
NSDictionary *LDRead(NSString *name) {
    NSData *data = [NSData dataWithContentsOfFile:path(name)];
    if (!data)
        return [NSFileManager.defaultManager fileExistsAtPath:path(name)] ? @{} : nil;
    id value = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [value isKindOfClass:NSDictionary.class] ? value : @{};
}
BOOL LDWrite(NSString *name, NSDictionary *record) {
    return [LDJSON(record) writeToFile:path(name) options:NSDataWritingAtomic error:nil];
}
BOOL LDRemove(NSString *name) {
    return unlink(path(name).fileSystemRepresentation) == 0 || errno == ENOENT;
}
int LDClaim(void) {
    NSString *folder = LDDataFolder();
    if (!folder || ![NSFileManager.defaultManager createDirectoryAtPath:folder
                                            withIntermediateDirectories:YES
                                                             attributes:@{
                                                                 NSFilePosixPermissions : @0700
                                                             }
                                                                  error:nil])
        return -1;
    struct stat s;
    if (lstat(folder.fileSystemRepresentation, &s) != 0 || !S_ISDIR(s.st_mode) || s.st_uid != getuid() ||
        (s.st_mode & 0022))
        return -1;
    int fd = open(path(@"session.lock").fileSystemRepresentation, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC,
                  0600);
    if (fd >= 0 && flock(fd, LOCK_EX | LOCK_NB) < 0) {
        close(fd);
        return -1;
    }
    return fd;
}
BOOL LDSameBoot(NSDictionary *record) {
    NSString *boot = LDBootID();
    return boot.length && [boot isEqual:record[@"boot"]];
}

LDLogin LDLoginState(NSDictionary *session, NSTimeInterval now) {
    if (![session[@"kCGSSessionOnConsoleKey"] boolValue] || ![session[@"kCGSessionLoginDoneKey"] boolValue])
        return LDUnknown;
    if (![session[@"CGSSessionScreenIsLocked"] boolValue])
        return LDUnlocked;
    id at = session[@"CGSSessionScreenLockedTime"];
    if ([at isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)at) == CFNumberGetTypeID() &&
        [at doubleValue] >= 1 && [at doubleValue] <= now)
        return LDLocked;
    return LDShielded;
}

static id property(io_service_t service, CFStringRef key) {
    if (!service)
        return nil;
    return CFBridgingRelease(IORegistryEntryCreateCFProperty(service, key, NULL, 0));
}

static NSNumber *number(io_service_t service, CFStringRef key) {
    id value = property(service, key);
    return [value isKindOfClass:NSNumber.class] ? value : nil;
}

// Both registry layouts report hundredths of a degree Celsius. Reject booleans,
// malformed values and partial pack readings instead of treating them as cool.
static BOOL numeric(id value) {
    return [value isKindOfClass:NSNumber.class] &&
           CFGetTypeID((__bridge CFTypeRef)value) == CFNumberGetTypeID();
}

static double celsius(id raw) {
    if (!numeric(raw))
        return -1;
    double value = [raw doubleValue];
    return isfinite(value) && value > 0 ? value / 100.0 : -1;
}

double LDBatteryCelsius(id direct, id packCount, NSArray *packs) {
    if (direct)
        return celsius(direct);
    if (!packs.count || !numeric(packCount) || ![packCount isEqual:@(packs.count)])
        return -1;
    double hottest = -1;
    for (id data in packs) {
        double temp = [data isKindOfClass:NSDictionary.class] ? celsius(data[@"Temperature"]) : -1;
        if (temp <= 0)
            return -1;
        hottest = MAX(hottest, temp);
    }
    return hottest;
}

static double batteryCelsius(io_service_t battery) {
    id direct = property(battery, CFSTR("Temperature"));
    if (direct || !battery)
        return LDBatteryCelsius(direct, nil, nil);

    // Some MacBooks on macOS 27 expose Temperature only in BatteryData on
    // AppleSmartBatteryPack children. Read live values from this battery only.
    io_iterator_t children = IO_OBJECT_NULL;
    if (IORegistryEntryGetChildIterator(battery, kIOServicePlane, &children) != KERN_SUCCESS)
        return -1;
    NSMutableArray *packs = [NSMutableArray array];
    io_object_t child;
    while ((child = IOIteratorNext(children))) {
        if (IOObjectConformsTo(child, "AppleSmartBatteryPack"))
            [packs addObject:property(child, CFSTR("BatteryData")) ?: NSNull.null];
        IOObjectRelease(child);
    }
    BOOL valid = IOIteratorIsValid(children);
    IOObjectRelease(children);
    return valid ? LDBatteryCelsius(nil, property(battery, CFSTR("BatteryPackCount")), packs) : -1;
}

static void lidEvent(void *refcon, io_service_t service, natural_t type, void *arg) {
    if (type != kIOPMMessageClamshellStateChange)
        return;
    void (^handler)(BOOL) = (__bridge id)refcon;
    handler(((uintptr_t)arg & kClamshellStateBit) != 0);
}

#ifndef LD_TEST
// Only touch a settable, output-wide mute flag. Resolve the default device
// again before every write. No device name or raw UID goes in the journal.
static const AudioObjectPropertyAddress muteProperty = {
    kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput, kAudioObjectPropertyElementMain};
static NSDictionary *readOutput(AudioDeviceID *out) {
    AudioObjectPropertyAddress p = {kAudioHardwarePropertyDefaultOutputDevice,
                                    kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    AudioDeviceID device = kAudioObjectUnknown;
    UInt32 n = sizeof(device);
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &p, 0, NULL, &n, &device) != noErr ||
        !device || n != sizeof(device))
        return nil;
    Boolean canWrite = false;
    if (AudioObjectIsPropertySettable(device, &muteProperty, &canWrite) != noErr || !canWrite)
        return nil;
    UInt32 muted = 0;
    n = sizeof(muted);
    if (AudioObjectGetPropertyData(device, &muteProperty, 0, NULL, &n, &muted) != noErr ||
        n != sizeof(muted))
        return nil;
    p.mSelector = kAudioDevicePropertyDeviceUID;
    CFStringRef raw = NULL;
    n = sizeof(raw);
    if (AudioObjectGetPropertyData(device, &p, 0, NULL, &n, &raw) != noErr || !raw)
        return nil;
    NSString *uid = CFBridgingRelease(raw);
    NSData *data = [uid dataUsingEncoding:NSUTF8StringEncoding];
    if (!data.length)
        return nil;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    if (out)
        *out = device;
    return @{
        @"device" : [[NSData dataWithBytes:digest length:sizeof(digest)] base64EncodedStringWithOptions:0],
        @"muted" : @(muted != 0)
    };
}
#endif
@implementation LDDevice {
    io_service_t root, battery;
    IOPMAssertionID systemAssertion, displayAssertion;
    void *ds, *loginFramework;
    int (*getLevel)(CGDirectDisplayID, float *);
    int (*setLevel)(CGDirectDisplayID, float);
    void (*requestLock)(void);
    IONotificationPortRef port;
    io_object_t notifier;
    void (^lidHandler)(BOOL);
}
- (instancetype)init {
    if ((self = [super init])) {
        root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"));
        battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"));
        ds = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
                    RTLD_LAZY | RTLD_LOCAL);
        loginFramework =
            dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_LAZY | RTLD_LOCAL);
        if (ds) {
            getLevel = dlsym(ds, "DisplayServicesGetBrightness");
            setLevel = dlsym(ds, "DisplayServicesSetBrightness");
        }
        if (loginFramework)
            requestLock = dlsym(loginFramework, "SACLockScreenImmediate");
    }
    return self;
}
- (void)dealloc {
    [self stopListening];
    [self endAssertions];
    if (root)
        IOObjectRelease(root);
    if (battery)
        IOObjectRelease(battery);
    // The frameworks and their Objective-C classes stay loaded for process lifetime.
}
- (BOOL)listen:(void (^)(BOOL))handler {
    [self stopListening];
    port = IONotificationPortCreate(kIOMainPortDefault);
    if (!port || !root) {
        [self stopListening];
        return NO;
    }
    lidHandler = [handler copy];
    if (IOServiceAddInterestNotification(port, root, kIOGeneralInterest, lidEvent,
                                         (__bridge void *)lidHandler, &notifier) != KERN_SUCCESS) {
        [self stopListening];
        return NO;
    }
    CFRunLoopAddSource(CFRunLoopGetCurrent(), IONotificationPortGetRunLoopSource(port),
                       kCFRunLoopCommonModes);
    return YES;
}
- (void)stopListening {
    if (notifier) {
        IOObjectRelease(notifier);
        notifier = 0;
    }
    if (port) {
        IONotificationPortDestroy(port);
        port = NULL;
    }
    lidHandler = nil;
}
- (NSInteger)lid {
    NSNumber *closed = number(root, CFSTR("AppleClamshellState"));
    return closed ? closed.integerValue : -1;
}
- (LDLogin)login {
    return LDLoginState(CFBridgingRelease(CGSessionCopyCurrentDictionary()),
                        NSDate.date.timeIntervalSince1970);
}
- (double)brightness:(CGDirectDisplayID)display {
    float level = 0;
    if (!getLevel || !display || !CGDisplayIsBuiltin(display) || getLevel(display, &level) != 0 ||
        !isfinite(level) || level < 0 || level > 1)
        return -1;
    return level;
}
- (BOOL)setBrightness:(double)level display:(CGDirectDisplayID)display {
    return setLevel && display && CGDisplayIsBuiltin(display) && level >= 0 && level <= 1 &&
           setLevel(display, (float)level) == 0;
}
- (void)lockScreen {
    if (requestLock)
        requestLock();
}
- (BOOL)beginSystemAssertion {
    if (IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep, kIOPMAssertionLevelOn,
                                    CFSTR("LidDesk • active session"),
                                    &systemAssertion) != kIOReturnSuccess)
        return NO;
    return YES;
}
- (BOOL)beginAssertions {
    if (![self beginSystemAssertion])
        return NO;
    if (IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep, kIOPMAssertionLevelOn,
                                    CFSTR("LidDesk • built-in display"),
                                    &displayAssertion) != kIOReturnSuccess) {
        [self endAssertions];
        return NO;
    }
    return YES;
}
- (void)endAssertions {
    if (displayAssertion) {
        IOPMAssertionRelease(displayAssertion);
        displayAssertion = 0;
    }
    if (systemAssertion) {
        IOPMAssertionRelease(systemAssertion);
        systemAssertion = 0;
    }
}
- (int)setLidOverride:(BOOL)enable {
    io_connect_t c = IOPMFindPowerManagement(kIOMainPortDefault);
    if (!c)
        return kIOReturnNotOpen;
    uint64_t value = enable ? 1 : 0;
    kern_return_t result =
        IOConnectCallMethod(c, kPMSetClamshellSleepState, &value, 1, NULL, 0, NULL, NULL, NULL, NULL);
    IOServiceClose(c);
    return result;
}
- (NSDictionary *)snapshot {
    CGDirectDisplayID ids[16] = {0};
    uint32_t n = 0;
    BOOL valid = CGGetOnlineDisplayList(16, ids, &n) == kCGErrorSuccess;
    CGDirectDisplayID panel = 0;
    if (valid)
        for (unsigned i = 0; i < n; i++)
            if (CGDisplayIsBuiltin(ids[i])) {
                panel = ids[i];
                break;
            }
    BOOL visible = panel && CGDisplayIsActive(panel) && !CGDisplayIsAsleep(panel);
    NSNumber *ac = number(battery, CFSTR("ExternalConnected"));
    NSInteger bat = (number(battery, CFSTR("CurrentCapacity")) ?: @(-1)).integerValue;
    NSInteger disabled = (number(root, CFSTR("SleepDisabled")) ?: @(-1)).integerValue;
    return @{
        @"lid" : @(self.lid),
        @"login" : @(self.login),
        @"battery" : @(bat),
        @"ac" : @(ac.boolValue),
        @"acKnown" : @(ac != nil),
        @"batteryC" : @(batteryCelsius(battery)),
        @"thermal" : @(NSProcessInfo.processInfo.thermalState),
        @"sleepDisabled" : @(disabled),
        @"screen" : @(panel),
        @"online" : @(n),
        @"active" : @(visible),
        @"width" : @(panel ? CGDisplayPixelsWide(panel) : 0),
        @"height" : @(panel ? CGDisplayPixelsHigh(panel) : 0),
        @"brightness" : @([self brightness:panel]),
        @"interfaces" : @(requestLock && getLevel && setLevel),
        @"os" : @(NSProcessInfo.processInfo.operatingSystemVersion.majorVersion),
        @"idle" : @(CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState,
                                                           kCGAnyInputEventType))
    };
}
- (NSDictionary *)audioOutput {
#ifdef LD_TEST
    return nil;
#else
    return readOutput(NULL);
#endif
}
- (BOOL)setMuted:(BOOL)muted matching:(NSString *)identity {
#ifdef LD_TEST
    return NO;
#else
    AudioDeviceID device = kAudioObjectUnknown;
    NSDictionary *state = readOutput(&device);
    if (!state || ![state[@"device"] isEqual:identity])
        return NO;
    if ([state[@"muted"] boolValue] == muted)
        return YES;
    UInt32 value = muted;
    if (AudioObjectSetPropertyData(device, &muteProperty, 0, NULL, sizeof(value), &value) != noErr)
        return NO;
    for (int i = 0; i < 4; i++) {
        usleep(25000);
        NSDictionary *current = readOutput(NULL);
        if (![current[@"device"] isEqual:identity])
            return NO;
        if ([current[@"muted"] boolValue] == muted)
            return YES;
    }
    return NO;
#endif
}
@end
