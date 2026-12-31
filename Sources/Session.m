#import "Session.h"
#import "Report.h"
#include <unistd.h>
#include <sys/sysctl.h>
#include <sys/stat.h>
NSString *const LDPending = @"pending.json";
NSString *const LDLast = @"last.json";

// Fixed limits travel with the worker and survive lock / unlock cycles.
// The absolute battery threshold is computed once, never reset by reopening.
NSString *LDPolicyIssue(NSDictionary *s, NSDictionary *p) {
    if (!p)
        return nil;
    if (![p isKindOfClass:NSDictionary.class] ||
        ![@[ @"desktop", @"background", @"open" ] containsObject:p[@"mode"]] ||
        (p[@"powerChime"] && ![p[@"powerChime"] isKindOfClass:NSNumber.class]) ||
        (p[@"mute"] && ![p[@"mute"] isKindOfClass:NSNumber.class]) ||
        ![p[@"acOnly"] isKindOfClass:NSNumber.class] || ![p[@"floor"] isKindOfClass:NSNumber.class] ||
        [p[@"floor"] intValue] < 30 || [p[@"floor"] intValue] > 100 ||
        ![p[@"idle"] isKindOfClass:NSNumber.class] || [p[@"idle"] intValue] < 0 ||
        [p[@"idle"] intValue] > 86400)
        return @"不支持的会话配置";
    if ([p[@"acOnly"] boolValue] && (![s[@"ac"] isEqual:@YES] || [s[@"acKnown"] isEqual:@NO]))
        return @"本次会话仅限接电";
    if ([s[@"battery"] intValue] <= [p[@"floor"] intValue] &&
        ([p[@"floor"] intValue] > 30 || [p[@"hasBudget"] isEqual:@YES]))
        return @"本次电量预算已用完";
    return nil;
}
NSString *LDStopReason(char reason) {
    switch (reason) {
    case 'T':
        return @"任务已结束";
    case 'A':
        return @"已退出自动保活条件";
    case 'W':
        return @"任务等待超时";
    case 'U':
        return @"任务信号中断";
    case 'L':
        return @"超过会话上限";
    default:
        return @"手动结束";
    }
}
// Only a confirmed external supply can substitute for the battery reserve.
static BOOL chargeOK(NSDictionary *s) {
    int level = [s[@"battery"] intValue];
    return level > 0 && level <= 100 &&
           (level > 30 || ([s[@"acKnown"] isEqual:@YES] && [s[@"ac"] isEqual:@YES]));
}
static NSNumber *knownPower(NSDictionary *s) {
    return [s[@"acKnown"] isEqual:@YES] && [s[@"ac"] isKindOfClass:NSNumber.class] ? s[@"ac"] : nil;
}
static BOOL supportedOS(NSDictionary *s) {
    return [s[@"os"] isEqual:@26] || [s[@"os"] isEqual:@27];
}
static BOOL temperatureOK(NSDictionary *s) {
    double temperature = [s[@"batteryC"] doubleValue];
    return temperature > 0 && temperature < 40;
}
static NSString *checkHardware(NSDictionary *s, BOOL starting, BOOL allowLock) {
    if (!supportedOS(s))
        return @"当前实验仅支持 macOS 26 或 27";
    if (![s[@"interfaces"] boolValue])
        return @"亮度或锁屏接口不可用";
    if (![s[@"sleepDisabled"] isEqual:@0])
        return @"系统睡眠已被禁用或状态未知";
    if (![s[@"lid"] isEqual:@0] && ![s[@"lid"] isEqual:@1])
        return @"无法读取盖子状态";
    if (starting && [s[@"lid"] boolValue])
        return @"请先开盖";
    if (![s[@"login"] isEqual:@(LDUnlocked)] &&
        !(allowLock && ([s[@"login"] isEqual:@(LDLocked)] || [s[@"login"] isEqual:@(LDShielded)])))
        return @"会话已锁定或不可用";
    if (![s[@"thermal"] isEqual:@(NSProcessInfoThermalStateNominal)])
        return @"热压力升高或未知";
    if (!chargeOK(s))
        return @"请接电或充至 30% 以上，并检查电量读数";
    if (!temperatureOK(s))
        return @"电池温度达到 40°C 或读数异常";
    if ([s[@"online"] intValue] > 1)
        return @"请断开额外显示器和虚拟屏";
    if (starting && (![s[@"online"] isEqual:@1] || ![s[@"active"] boolValue] || ![s[@"screen"] intValue]))
        return @"没有可用的内屏";
    if (starting && ([s[@"brightness"] doubleValue] <= 0 || [s[@"brightness"] doubleValue] > 1))
        return @"请先调亮内屏，或检查亮度读取";
    return nil;
}

NSString *LDCheck(NSDictionary *s, BOOL starting) { return checkHardware(s, starting, NO); }

NSString *LDCheckResume(NSDictionary *s, NSNumber *panel) {
    if (!panel.unsignedIntValue || ([s[@"screen"] unsignedIntValue] && ![panel isEqual:s[@"screen"]]))
        return @"内屏已变化";
    return checkHardware(s, NO, YES);
}

// Read-only startup audit. No device handles, screen IDs, paths or session tokens.
NSDictionary *LDReadiness(NSDictionary *s, NSDictionary *pending) {
    BOOL blocked = pending && !LDStalePending(pending);
    BOOL single = [s[@"online"] isEqual:@1] && [s[@"active"] boolValue] && [s[@"screen"] intValue] > 0;
    double light = [s[@"brightness"] doubleValue];
    NSDictionary *checks = @{
        @"supportedOS" : @(supportedOS(s)),
        @"interfaces" : @([s[@"interfaces"] boolValue]),
        @"sleepEnabled" : @([s[@"sleepDisabled"] isEqual:@0]),
        @"lidOpen" : @([s[@"lid"] isEqual:@0]),
        @"unlocked" : @([s[@"login"] isEqual:@(LDUnlocked)]),
        @"oneBuiltin" : @(single),
        @"brightness" : (light > 0 && light <= 1 ? @YES : @NO),
        @"charge" : @(chargeOK(s)),
        @"batteryTemperature" : @(temperatureOK(s)),
        @"thermal" : @([s[@"thermal"] isEqual:@(NSProcessInfoThermalStateNominal)]),
        @"noSessionRecord" : blocked ? @NO : @YES
    };
    return @{
        @"ok" : @YES,
        @"model" : LDModel(),
        @"macOS" : LDSystemVersion(),
        @"version" : LDVersion(),
        @"canStart" : (!blocked && !LDCheck(s, YES) && ![checks.allValues containsObject:@NO] ? @YES : @NO),
        @"checks" : checks
    };
}
BOOL LDValidRecord(NSDictionary *r) {
    if (![r[@"token"] isKindOfClass:NSString.class] || ![[NSUUID alloc] initWithUUIDString:r[@"token"]] ||
        ![r[@"boot"] isKindOfClass:NSString.class] || ![[NSUUID alloc] initWithUUIDString:r[@"boot"]])
        return NO;
    for (NSString *k in @[ @"screen", @"level", @"override", @"dimmed", @"closed" ])
        if (![r[k] isKindOfClass:NSNumber.class])
            return NO;
    return [r[@"screen"] unsignedIntValue] > 0 && [r[@"level"] doubleValue] > 0 &&
           [r[@"level"] doubleValue] <= 1;
}

// A malformed journal must never supply a device ID or a level to a setter.
// Allow it to be quarantined only if the boot is demonstrably newer than the file.
BOOL LDStalePending(NSDictionary *record) {
    if (!record || !LDBootID().length)
        return NO;
    if (LDValidRecord(record))
        return !LDSameBoot(record);
    struct timeval boot = {0};
    size_t n = sizeof boot;
    struct stat st;
    NSString *p = [LDDataFolder() stringByAppendingPathComponent:LDPending];
    return !sysctlbyname("kern.boottime", &boot, &n, NULL, 0) && !lstat(p.fileSystemRepresentation, &st) &&
           S_ISREG(st.st_mode) && st.st_mtimespec.tv_sec < boot.tv_sec;
}

BOOL LDChallengeReady(NSDictionary *event, NSString *token, NSDictionary *s, double now) {
    double age = now - [event[@"sampleTime"] doubleValue];
    return ![event[@"mode"] isEqual:@"background"] && token.length && [event[@"token"] isEqual:token] &&
           [event[@"state"] isEqual:@"closed"] && [event[@"ready"] boolValue] &&
           [event[@"closedSeconds"] integerValue] >= 30 &&
           ([event[@"remaining"] integerValue] > 0 || [event[@"remaining"] integerValue] == LDContinuous) &&
           age >= 0 && age < 2 && [s[@"lid"] isEqual:@1] && [s[@"active"] boolValue] &&
           [s[@"online"] isEqual:@1] && [s[@"screen"] isEqual:event[@"device"][@"screen"]] &&
           [s[@"screen"] intValue] > 0 && s[@"brightness"] && [s[@"brightness"] doubleValue] >= 0 &&
           [s[@"brightness"] doubleValue] <= 0.005 && !LDCheck(s, NO);
}

@implementation LDSession {
    LDDevice *hw;
    NSString *token;
    LDEvent emit;
    double started, deadline, closeTime, lastEvent, lastCheck, lastDim, sampleAt, sample;
    unsigned panel;
    NSInteger dimRetries;
    BOOL asserted, override, dimmed, sawClose, sawReopen, normalReopen;
    NSMutableDictionary *journal;
    NSDictionary *latest, *closeSnapshot;
    BOOL sampleGap, displayLost, powerChanged, powerUnknown;
    BOOL background, openOnly, lockRequested, wasReady, muteMissed;
    double idleStart;
    NSNumber *lastPower;
    double powerUntil, refreshAt, panelRetryUntil, openRefreshAt, chimeAt, lastChime;
    BOOL chimeChecked, chimeMissed;
}
- (instancetype)initWithDevice:(LDDevice *)device token:(NSString *)t event:(LDEvent)event {
    if ((self = [super init])) {
        hw = device;
        token = t;
        emit = [event copy];
    }
    return self;
}
- (void)send:(NSString *)state message:(NSString *)message now:(double)now {
    lastEvent = now;
    NSMutableDictionary *out = [@{
        @"mode" : _policy[@"mode"] ?: @"desktop",
        @"state" : state,
        @"message" : message,
        @"token" : token,
        @"sampleTime" : @(now),
        @"remaining" : @(isinf(deadline) ? LDContinuous : MAX(0, (int)ceil(deadline - now))),
        @"closed" : @(_closed),
        @"ready" : @(_ready),
        @"closedSeconds" : @(closeTime ? MAX(0, (int)(now - closeTime)) : 0)
    } mutableCopy];
    if (latest)
        out[@"device"] = latest;
    if (emit)
        emit(out);
}
- (BOOL)refuse:(NSString *)message {
    _result = @{@"state" : @"refused", @"message" : message, @"token" : token};
    if (emit)
        emit(_result);
    return NO;
}
- (BOOL)begin:(int)seconds now:(double)now {
    return [self begin:seconds now:now until:now + seconds];
}
- (BOOL)begin:(int)seconds now:(double)now until:(double)limit {
    if (_running || _result)
        return NO;
    if (seconds == LDContinuous)
        limit = INFINITY;
    else if (seconds < 1 || seconds > LDMaxSession || !isfinite(limit) || limit <= now)
        return [self refuse:@"计时超出范围"];
    NSDictionary *old = LDRead(LDPending);
    if (old) {
        if (!LDStalePending(old))
            return [self refuse:@"存在未恢复的会话，请先检查恢复记录"];
        if (LDValidRecord(old) && old[@"chimeOriginal"] && ![hw restorePowerChime:old[@"chimeOriginal"]])
            return [self refuse:@"系统接电提示音未恢复"];
        NSString *from = [LDDataFolder() stringByAppendingPathComponent:LDPending];
        NSString *to = [LDDataFolder() stringByAppendingPathComponent:@"previous-boot.json"];
        if (rename(from.fileSystemRepresentation, to.fileSystemRepresentation))
            return [self refuse:@"无法归档上次启动的记录"];
    }
    latest = hw.snapshot;
    NSString *error = LDCheck(latest, YES) ?: LDPolicyIssue(latest, _policy);
    background = [_policy[@"mode"] isEqual:@"background"];
    openOnly = [_policy[@"mode"] isEqual:@"open"];
    idleStart = now;
    if (error)
        return [self refuse:error];
    started = lastCheck = sampleAt = now;
    deadline = seconds == LDContinuous ? INFINITY : MIN(now + seconds, limit);
    panel = [latest[@"screen"] unsignedIntValue];
    sample = [latest[@"brightness"] doubleValue];
    journal = [@{
        @"token" : token,
        @"boot" : LDBootID(),
        @"screen" : @(panel),
        @"level" : @(sample),
        @"override" : @(!openOnly),
        @"dimmed" : @NO,
        @"closed" : @NO
    } mutableCopy];
    if (!LDValidRecord(journal))
        return [self refuse:@"无法验证本次系统启动信息"];
    __weak LDSession *weakSelf = self;
    if (![hw listen:^(BOOL closed) {
            LDSession *owner = weakSelf;
            if (!owner)
                return;
            if (closed)
                owner->sawClose = YES;
            else if (owner->sawClose || owner->_closed)
                owner->sawReopen = YES;
        }])
        return [self refuse:@"无法订阅合盖通知"];
    if (!(background || openOnly ? [hw beginSystemAssertion] : [hw beginAssertions])) {
        [hw stopListening];
        return [self refuse:@"防空闲请求失败"];
    }
    asserted = YES;
    if (!LDWrite(LDPending, journal)) {
        [hw endAssertions];
        [hw stopListening];
        return [self refuse:@"无法写入恢复记录"];
    }
    // Close the gap between preflight and the shared kernel write.
    NSDictionary *check = hw.snapshot;
    error = LDCheck(check, YES) ?: LDPolicyIssue(check, _policy);
    if (error || [check[@"screen"] unsignedIntValue] != panel || sawClose || LDTime() >= deadline) {
        LDRemove(LDPending);
        [hw endAssertions];
        [hw stopListening];
        return [self refuse:error ?: @"启动过程中设备状态发生变化"];
    }
    int rc = openOnly ? 0 : [hw setLidOverride:YES];
    if (rc) {
        LDRemove(LDPending);
        [hw endAssertions];
        [hw stopListening];
        return [self refuse:[NSString stringWithFormat:@"系统拒绝合盖控制 (0x%08x)", rc]];
    }
    lastPower = knownPower(check);
    openRefreshAt = now + 3;
    override = !openOnly;
    _running = YES;
    [self send:@"armed" message:[self readyMessage] now:now];
    return YES;
}
- (NSString *)readyMessage {
    if (openOnly)
        return @"仅开盖 · 合盖后结束";
    if (background)
        return _closed ? @"已锁屏 · 后台工作中" : @"后台任务 · 合盖时请求锁屏";
    return _ready ? @"合盖 · 内屏在线" : @"可合盖 · 仅限通风桌面";
}
- (void)muteIfRequested {
    if (![_policy[@"mute"] boolValue])
        return;
    NSDictionary *audio = hw.audioOutput;
    if (!audio) {
        muteMissed = YES;
        return;
    }
    if ([audio[@"muted"] boolValue])
        return;
    // Write intent first, so worker recovery can undo a completed write.
    journal[@"muteDevice"] = audio[@"device"];
    if (!LDWrite(LDPending, journal)) {
        [journal removeObjectForKey:@"muteDevice"];
        muteMissed = YES;
        return;
    }
    if (![hw setMuted:YES matching:audio[@"device"]])
        muteMissed = YES;
}
// Keep the original preference in the worker's existing crash journal. A
// disabled system sound stays disabled. Never substitute audio in that case.
- (BOOL)takeOverChime {
    if (chimeChecked || ![_policy[@"powerChime"] boolValue])
        return YES;
    chimeChecked = YES;
    NSString *original = hw.powerChimeSetting;
    if ([original isEqual:@"disabled"])
        return YES;
    if ([original isEqual:@"unset"] || [original isEqual:@"enabled"]) {
        journal[@"chimeOriginal"] = original;
        if (!LDWrite(LDPending, journal))
            [journal removeObjectForKey:@"chimeOriginal"];
        else if ([hw pausePowerChime:original])
            return YES;
    }
    [self stop:@"无法接管系统接电提示音"];
    return NO;
}
- (void)noteWork:(double)now {
    // Extend the input-idle window only. A heartbeat cannot extend a power
    // limit, absolute deadline, or change the selected session mode.
    if (_running && isfinite(now) && now >= idleStart)
        idleStart = now;
}
- (void)tick:(double)now {
    [self tick:now willSleep:NO];
}
- (void)tick:(double)now willSleep:(BOOL)willSleep {
    if (!_running)
        return;
    latest = hw.snapshot;
    NSInteger lid = [latest[@"lid"] integerValue];
    if (openOnly && (lid == 1 || sawClose)) {
        [self stop:@"仅开盖模式已结束"];
        return;
    }
    if (lid == 1 || sawClose) {
        if (!_closed) {
            _closed = YES;
            closeTime = now;
            closeSnapshot = latest;
            journal[@"closed"] = @YES;
            if (!LDWrite(LDPending, journal)) {
                [self stop:@"无法记录合盖"];
                return;
            }
        }
    }
    // A delayed refresh can repair an open-lid reset, but cannot prevent
    // synchronous sleep when PowerChime releases DisplayWake under a closed lid.
    NSNumber *power = knownPower(latest);
    BOOL switched = override && power && lastPower && ![power isEqual:lastPower];
    if (power)
        lastPower = power;
    if (switched) {
        // A new power profile may restore brightness. Only a previously
        // confirmed dark panel earns a fresh set of dimming attempts.
        if (_ready && !background)
            dimRetries = 0;
        refreshAt = now + 2;
        powerUntil = now + 3;
    }
    BOOL transition = override && now < powerUntil;
    BOOL samePanel = [latest[@"screen"] unsignedIntValue] == panel && [latest[@"online"] isEqual:@1];
    BOOL panelOff = background && ![latest[@"screen"] intValue];
    BOOL powerPause = transition && _closed && (samePanel || panelOff) && (background ? _ready : wasReady);
    NSString *problem = checkHardware(latest, NO, background || openOnly) ?: LDPolicyIssue(latest, _policy);
    int idleLimit = [_policy[@"idle"] intValue];
    if (idleLimit > 0 && !problem && now - idleStart >= idleLimit &&
        [latest[@"idle"] doubleValue] >= idleLimit)
        problem = @"键鼠空闲超时";
    if (!background && !openOnly && (isinf(deadline) || powerPause) &&
        !LDCheckResume(latest, @(panel)) && !LDPolicyIssue(latest, _policy) &&
        ([latest[@"login"] isEqual:@(LDLocked)] || [latest[@"login"] isEqual:@(LDShielded)]))
        problem = @"锁屏暂停";
    if (!problem && _closed && (lid == 0 || sawReopen)) {
        normalReopen = YES;
        problem = @"已开盖";
    }
    if (!problem && willSleep && powerPause)
        problem = @"锁屏暂停";
    if (now >= deadline)
        problem = @"计时结束";
    if (closeSnapshot &&
        (![latest[@"ac"] isKindOfClass:NSNumber.class] || [latest[@"acKnown"] isEqual:@NO]))
        powerUnknown = YES;
    if (closeSnapshot && ![latest[@"ac"] isEqual:closeSnapshot[@"ac"]])
        powerChanged = YES;
    if (now - lastCheck > 3)
        sampleGap = YES;
    if (now - lastCheck > 6)
        problem = @"检测到睡眠或监控中断";
    lastCheck = now;
    if (problem) {
        [self stop:problem];
        return;
    }
    // Never re-arm after a stop condition, on a replacement display, or in
    // open-only mode. The original journal and deadline remain in force.
    // WindowServer can also clear the shared bit while open without an AC
    // edge. The registry's last clamshell notification may still say "safe".
    BOOL refreshOpen = !_closed && [_policy[@"powerChime"] boolValue] && now >= openRefreshAt;
    if (override && (switched || refreshOpen || (refreshAt && now >= refreshAt)) && !willSleep &&
        (samePanel || panelOff)) {
        openRefreshAt = now + 3;
        if (!switched)
            refreshAt = 0;
        int rc = [hw setLidOverride:YES];
        if (rc) {
            [self stop:[NSString stringWithFormat:@"系统拒绝合盖控制 (0x%08x)", rc]];
            return;
        }
    }
    if (_closed && journal[@"chimeOriginal"] && ![_policy[@"mute"] boolValue]) {
        // Only a known battery-to-AC edge may schedule sound. Let short
        // connector bounces settle, and never replay a delayed event on wake.
        if (!power.boolValue || willSleep)
            chimeAt = 0;
        else if (switched)
            chimeAt = now + 0.35;
        if (chimeAt && now >= chimeAt) {
            if (now - chimeAt < 1 && (!lastChime || now - lastChime >= 2)) {
                lastChime = now;
                if (![hw playPowerChime])
                    chimeMissed = YES;
            }
            chimeAt = 0;
        }
    }
    if (background || openOnly) {
        // A background job may run behind a confirmed lock. Never maintain a
        // desktop assertion or change brightness in these modes.
        if ([latest[@"screen"] intValue] && [latest[@"screen"] unsignedIntValue] != panel) {
            [self stop:@"内屏已变化"];
            return;
        }
        if (_closed && [latest[@"login"] intValue] != LDLocked) {
            if (!lockRequested) {
                lockRequested = YES;
                [hw lockScreen];
                if (![self takeOverChime])
                    return;
                [self send:@"closing" message:@"后台工作中 · 正在确认锁屏" now:now];
            }
            if (_ready || now - closeTime > 2.5)
                [self stop:@"合盖后锁屏未确认"];
            return;
        }
        if (now - lastEvent >= 1 || (_closed && !_ready)) {
            if (_closed && !_ready) {
                if (![self takeOverChime])
                    return;
                [self muteIfRequested];
            }
            _ready = _closed;
            [self send:_closed ? @"closed" : @"armed" message:[self readyMessage] now:now];
        }
        return;
    }
    BOOL same = [latest[@"screen"] unsignedIntValue] == panel && [latest[@"active"] boolValue];
    double light = [latest[@"brightness"] doubleValue];
    // Only a known panel can ride out a brief power-related display sleep.
    // Keep reporting "checking" until a fresh, valid sample arrives.
    if ((transition || panelRetryUntil) && samePanel && !same && light >= 0 &&
        (_closed ? wasReady : light > 0)) {
        if (!panelRetryUntil) {
            panelRetryUntil = now + 0.5;
            if (_closed) {
                displayLost = YES;
                _ready = NO;
                [self send:@"closing" message:@"正在确认内屏" now:now];
            }
        }
        if (now < panelRetryUntil)
            return;
        if (_closed) {
            [self stop:@"锁屏暂停"];
            return;
        }
    } else {
        panelRetryUntil = 0;
    }
    if (!_closed) {
        if (!same || light <= 0) {
            [self stop:@"内屏连接或亮度已变化"];
            return;
        }
        // A sample held back by an interval avoids the ambient light drop while closing.
        if (now - sampleAt >= 2 && light > 0) {
            journal[@"level"] = @(sample);
            sample = light;
            sampleAt = now;
        }
    } else {
        if (!dimmed) {
            journal[@"dimmed"] = @YES;
            if (!LDWrite(LDPending, journal)) {
                [self stop:@"无法记录内屏亮度"];
                return;
            }
            dimmed = YES;
            if (![hw setBrightness:0 display:panel]) {
                [self stop:@"调暗内屏失败"];
                return;
            }
            lastDim = now;
            if (![self takeOverChime])
                return;
            [self send:@"closing" message:@"已合盖，正在确认内屏" now:now];
            return;
        }
        if (!same || light < 0) {
            displayLost = YES;
            _ready = NO;
            if (now - closeTime > 2.0)
                [self stop:@"内屏不再渲染或无法读取亮度"];
            return;
        }
        if (light > 0.005) {
            _ready = NO;
            if (now - lastDim >= 0.5) {
                if (++dimRetries > 3 || ![hw setBrightness:0 display:panel]) {
                    [self stop:@"内屏无法保持黑屏"];
                    return;
                }
                lastDim = now;
            }
            return;
        }
        if (!_ready && now - closeTime >= 0.5) {
            if (!wasReady)
                [self muteIfRequested];
            _ready = wasReady = YES;
            [self send:@"closed" message:@"合盖 · 内屏在线" now:now];
            return;
        }
    }
    if (now - lastEvent >= 1)
        [self send:_ready    ? @"closed"
                   : _closed ? @"closing"
                             : @"armed"
            message:_ready    ? @"合盖 · 内屏在线"
                    : _closed ? @"正在确认内屏"
                              : @"可合盖 · 仅限通风桌面"
                now:now];
}
- (void)stop:(NSString *)reason {
    if (!_running)
        return;
    _running = NO;
    _ready = NO;
    _closed = !openOnly && (_closed || sawClose || hw.lid == 1);
    [hw stopListening];
    double ended = LDTime();
    [self send:@"restoring" message:@"正在恢复" now:ended];
    BOOL confirmed = NO;
    if (_closed) {
        journal[@"closed"] = @YES;
        LDWrite(LDPending, journal);
        if (hw.login != LDLocked)
            [hw lockScreen];
        double until = LDTime() + 2.5;
        // Ambient brightness can jump as the lid reopens. Keep the panel dark
        // during the bounded loginwindow transition, without covering the desktop.
        while (hw.login != LDLocked && LDTime() < until) {
            if (dimmed && [hw brightness:panel] > 0.005)
                [hw setBrightness:0 display:panel];
            usleep(50000);
        }
        confirmed = hw.login == LDLocked;
    }
    // A bounded wait avoids leaving a black display if loginwindow fails.
    BOOL changedLight = dimmed;
    if (dimmed) {
        double original = [journal[@"level"] doubleValue];
        for (int i = 0; i < 3; i++) {
            if ([hw setBrightness:original display:panel]) {
                usleep(100000);
                double actual = [hw brightness:panel];
                if (actual > 0 && fabs(actual - original) < 0.08) {
                    dimmed = NO;
                    break;
                }
            }
            usleep(50000);
        }
        journal[@"dimmed"] = @(dimmed);
        LDWrite(LDPending, journal);
    }
    int clearCode = 0;
    if (override) {
        for (int i = 0; i < 3; i++) {
            clearCode = [hw setLidOverride:NO];
            if (clearCode == 0) {
                override = NO;
                break;
            }
            usleep(50000);
        }
    }
    if (asserted) {
        [hw endAssertions];
        asserted = NO;
    }
    BOOL restoreAudioFailed = NO;
    NSString *device = journal[@"muteDevice"];
    if ([device isKindOfClass:NSString.class] && device.length > 0) {
        restoreAudioFailed = ![hw setMuted:NO matching:device];
        // Never unmute a different route or retry later against a changed device.
        [journal removeObjectForKey:@"muteDevice"];
    }
    journal[@"override"] = @(override);
    NSString *prior = journal[@"chimeOriginal"];
    BOOL restoreChimeFailed = prior && ![hw restorePowerChime:prior];
    if (!restoreChimeFailed)
        [journal removeObjectForKey:@"chimeOriginal"];
    BOOL pending = override || dimmed || restoreChimeFailed;
    if (pending)
        LDWrite(LDPending, journal);
    else
        pending = !LDRemove(LDPending);
    NSMutableArray *warnings = [NSMutableArray array];
    if (restoreChimeFailed)
        [warnings addObject:@"系统接电提示音未恢复"];
    if (chimeMissed)
        [warnings addObject:@"接电提示音播放失败"];
    if (muteMissed)
        [warnings addObject:@"此输出设备未能确认静音"];
    if (restoreAudioFailed)
        [warnings addObject:@"请检查原输出设备的静音状态"];
    if (_closed && !confirmed)
        [warnings addObject:@"未确认锁屏，请立即按 ⌃⌘Q"];
    if (dimmed)
        [warnings addObject:@"亮度恢复未确认，请按调亮键"];
    if (override)
        [warnings addObject:@"合盖控制未恢复，请重启 Mac"];
    if (pending && !warnings.count)
        [warnings addObject:@"恢复记录未清除"];
    NSMutableDictionary *out = [@{
        @"mode" : _policy[@"mode"] ?: @"desktop",
        @"state" : @"ended",
        @"token" : token,
        @"message" : reason,
        @"closed" : @(_closed),
        @"lockConfirmed" : @(confirmed),
        @"pausedForLock" : @(!pending && !warnings.count && (!_closed || confirmed) &&
                             [reason isEqual:@"锁屏暂停"]),
        @"reopenedCleanly" : @(normalReopen && [reason isEqual:@"已开盖"] && confirmed && !pending &&
                               !warnings.count && ended < deadline),
        @"panel" : @(panel),
        @"pending" : @(pending),
        @"warning" : [warnings componentsJoinedByString:@"。"],
        @"clearCode" : @(clearCode),
        @"finished" : @((long long)NSDate.date.timeIntervalSince1970),
        @"duration" : @(MAX(0, (int)(ended - started))),
        @"closedSeconds" : @(closeTime ? MAX(0, (int)(ended - closeTime)) : 0)
    } mutableCopy];
    if (closeSnapshot) {
        int a = [closeSnapshot[@"battery"] intValue], b = [latest[@"battery"] intValue];
        out[@"facts"] = @{
            @"model" : LDModel(),
            @"macOS" : LDSystemVersion(),
            @"version" : LDVersion(),
            @"drop" : a > 0 && a <= 100 && b > 0 && b <= 100 ? @(a - b) : NSNull.null,
            @"power" : powerUnknown            ? @"unknown"
            : powerChanged                     ? @"mixed"
            : [closeSnapshot[@"ac"] boolValue] ? @"ac"
                                               : @"battery",
            @"changedLight" : @(changedLight),
            @"lightOK" : @(!dimmed),
            @"display" : background                                  ? @"skipped"
            : displayLost                                            ? @"failed"
            : wasReady && normalReopen && changedLight && !sampleGap ? @"pass"
                                                                     : @"unknown",
            @"samples" : sampleGap                   ? @"failed"
            : normalReopen && ended - closeTime >= 1 ? @"pass"
                                                     : @"unknown"
        };
    }
    if (latest)
        out[@"beforeRestore"] = latest;
    out[@"device"] = hw.snapshot;
    _result = [out copy];
    LDWrite(LDLast, _result);
    if (_closed)
        LDWrite(@"last-closed.json", _result);
    if (emit)
        emit(_result);
}
- (void)recover:(NSDictionary *)record {
    if (_running || !LDValidRecord(record) || !LDSameBoot(record) || ![token isEqual:record[@"token"]]) {
        [self refuse:@"恢复记录与本次会话不符"];
        return;
    }
    journal = [record mutableCopy];
    panel = [journal[@"screen"] unsignedIntValue];
    _closed = [journal[@"closed"] boolValue];
    override = [journal[@"override"] boolValue];
    dimmed = [journal[@"dimmed"] boolValue];
    started = deadline = LDTime();
    _running = YES;
    [self stop:@"已尝试异常恢复"];
}
@end
