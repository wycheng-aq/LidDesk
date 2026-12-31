#import "Automation.h"
#import "Report.h"
#import <Cocoa/Cocoa.h>

static NSString *const historyFile = @"timeline.json";
static NSDictionary *failure(NSString *message) {
    return @{@"ok" : @NO, @"error" : message};
}
static NSArray *states(void) {
    return @[
        @"armed",   @"closing",     @"closed",     @"restoring", @"waiting", @"refused",
        @"ended",   @"starting",    @"stopping",   @"verified",  @"working", @"done",
        @"failed",  @"interrupted", @"unknown",    @"lost",      @"expired", @"waitLimit",
        @"release", @"trigger",     @"manualStop", @"reopened"
    ];
}
static NSDictionary *reasons(void) {
    static NSDictionary *known;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        known = @{
            @"手动结束" : @"manual",
            @"已开盖" : @"reopened",
            @"锁屏暂停" : @"locked",
            @"计时结束" : @"timer",
            @"任务已结束" : @"tasks",
            @"已退出自动保活条件" : @"trigger",
            @"任务信号中断" : @"lost",
            @"任务等待超时" : @"waitLimit",
            @"超过会话上限" : @"limit",
            @"本次会话仅限接电" : @"unplugged",
            @"本次电量预算已用完" : @"budget",
            @"键鼠空闲超时" : @"idle",
            @"热压力升高或未知" : @"thermal",
            @"电池温度达到 40°C 或读数异常" : @"temperature",
            @"电量不高于 30% 或未知" : @"battery",
            @"请接电或充至 30% 以上，并检查电量读数" : @"battery",
            @"请断开额外显示器和虚拟屏" : @"display",
            @"检测到睡眠或监控中断" : @"gap",
            @"主程序响应超时" : @"timeout",
            @"仅开盖模式已结束" : @"lid",
            @"合盖后锁屏未确认" : @"lock",
            @"已尝试异常恢复" : @"recovery",
            @"内屏已变化" : @"display",
            @"内屏连接或亮度已变化" : @"display",
            @"无法读取盖子状态" : @"lidUnknown",
            @"请先开盖" : @"lidClosed",
            @"当前实验仅支持 macOS 26" : @"unsupportedOS",
            @"当前实验仅支持 macOS 26 或 27" : @"unsupportedOS",
            @"会话已锁定或不可用" : @"unavailable",
            @"系统睡眠已被禁用或状态未知" : @"systemSleep",
            @"请先调亮内屏，或检查亮度读取" : @"brightness",
            @"没有可用的内屏" : @"display",
            @"亮度或锁屏接口不可用" : @"interfaces"
        };
    });
    return known;
}
static NSString *cause(NSString *s) {
    if (!s.length)
        return @"none";
    return reasons()[s] ?: @"other";
}
static NSArray *loadTimeline(void) {
    id raw = LDRead(historyFile)[@"events"];
    if (![raw isKindOfClass:NSArray.class] || [raw count] > 150)
        return @[];
    NSMutableArray *valid = [NSMutableArray array];
    NSMutableSet *allowed = [NSMutableSet setWithArray:reasons().allValues];
    [allowed
        addObjectsFromArray:@[ @"none", @"other", @"recovery-required", @"launch-failed", @"bad-options" ]];
    NSSet *keys = [NSSet setWithArray:@[ @"time", @"event", @"source", @"reason", @"battery" ]];
    for (NSDictionary *row in raw) {
        if (![row isKindOfClass:NSDictionary.class] ||
            ![keys isEqualToSet:[NSSet setWithArray:row.allKeys]] ||
            ![row[@"time"] isKindOfClass:NSNumber.class] ||
            ![row[@"battery"] isKindOfClass:NSNumber.class] || ![states() containsObject:row[@"event"]] ||
            ![@[
                @"system", @"codex", @"claude", @"cli", @"mcp", @"run", @"watch", @"manual", @"tasks",
                @"rules"
            ] containsObject:row[@"source"]] ||
            ![allowed containsObject:row[@"reason"]] || [row[@"battery"] doubleValue] < -1 ||
            [row[@"battery"] doubleValue] > 100 || [row[@"time"] doubleValue] <= 0 ||
            [row[@"time"] doubleValue] > 32503680000.0)
            continue;
        [valid addObject:row];
    }
    return valid.copy;
}
@implementation LDCoordinator {
    LDLink *link;
    LDDevice *hw;
    NSDictionary *last;
    NSNumber *sessionPanel;
    NSString *lastPhase;
    double nextTick, releaseAt, taskDeadline;
    char releaseReason;
    BOOL everArmed, wasClosed, hasJobs;
}
- (instancetype)initWithLink:(LDLink *)source device:(LDDevice *)device {
    if ((self = [super init])) {
        link = source;
        hw = device;
        _tasks = [LDTasks new];
#ifdef LD_TEST
        NSMutableDictionary *options = LDDefaults().mutableCopy;
        [options addEntriesFromDictionary:LDRead(@"options.json") ?: @{}];
        _settings = LDValidSettings(options) ? options.copy : LDDefaults();
#else
        _settings = LDSettings();
#endif
        _history = [_settings[@"history"] boolValue] ? loadTimeline() : @[];
        _owner = @"none";
        _matches = @[];
        _pendingRelease = -1;
    }
    return self;
}
- (double)now {
    return LDTime();
}
- (void)publish {
    if (self.changed)
        self.changed();
}
- (void)append:(NSString *)event source:(NSString *)source reason:(NSString *)reason {
    if (![_settings[@"history"] boolValue] || ![states() containsObject:event])
        return;
    NSMutableArray *next = _history.mutableCopy;
    if (next.count >= 150)
        [next removeObjectAtIndex:0];
    NSNumber *battery = last[@"device"][@"battery"] ?: @(-1);
    [next addObject:@{
        @"time" : @((long long)NSDate.date.timeIntervalSince1970),
        @"source" : source ?: @"system",
        @"event" : event,
        @"reason" : reason ?: @"none",
        @"battery" : battery
    }];
    _history = next.copy;
    LDWrite(historyFile, @{@"events" : _history});
}
- (void)eraseHistory {
    _history = @[];
    LDRemove(historyFile);
    [self publish];
}
- (BOOL)configure:(NSDictionary *)settings {
    if (!LDValidSettings(settings) || _automatic ||
        (_following && [_settings[@"observe"] boolValue] && ![settings[@"observe"] boolValue]))
        return NO;
    _settings = settings.copy;
#ifdef LD_TEST
    LDWrite(@"options.json", _settings);
#else
    [NSUserDefaults.standardUserDefaults setObject:_settings forKey:@"settingsV1"];
#endif
    if (![_settings[@"observe"] boolValue])
        [_tasks clearAgents];
    if (![_settings[@"history"] boolValue])
        [self eraseHistory];
    [self publish];
    return YES;
}
- (void)markInput {
    [self append:@"verified" source:@"system" reason:nil];
}
- (BOOL)pollingNeeded {
    return _automatic || _tasks.activeCount > 0 || releaseAt > 0 || _tasks.publicRows.count > 0;
}
- (void)clearOwnership {
    _owner = @"none";
    _following = NO;
    _activePolicy = nil;
    taskDeadline = releaseAt = 0;
    _pendingRelease = -1;
    hasJobs = everArmed = wasClosed = NO;
}
- (void)cancel {
    _automatic = NO;
    _matches = @[];
    [_tasks cancelLeases];
    if (link.busy) {
        [self append:@"manualStop" source:@"manual" reason:@"manual"];
        [link stop];
    } else
        [self clearOwnership];
    [self publish];
}
- (BOOL)setRulesEnabled:(BOOL)enabled {
    if (!enabled) {
        if (_automatic)
            [self cancel];
        return YES;
    }
    NSDictionary *pending = LDRead(LDPending);
    if (link.busy || (pending && !LDStalePending(pending)) || LDCheck(hw.snapshot, YES))
        return NO;
    if (![_settings[@"agents"] boolValue] && ![_settings[@"acTrigger"] boolValue] &&
        ![_settings[@"remote"] boolValue] && ![_settings[@"app"] length] &&
        ![_settings[@"network"] length] && ![_settings[@"hours"] length] && ![_settings[@"volume"] length])
        return NO;
    _automatic = YES;
    nextTick = 0;
    [self tick];
    [self publish];
    return _automatic;
}
- (BOOL)followCurrent {
    if (!link.busy || link.stopping || !_tasks.activeCount || !everArmed)
        return NO;
    _following = YES;
    _automatic = NO;
    _matches = @[];
    _owner = @"tasks";
    hasJobs = YES;
    if (!taskDeadline)
        taskDeadline = [self now] + 14400;
    [self publish];
    return YES;
}
- (NSDictionary *)begin:(NSDictionary *)options owner:(NSString *)newOwner {
    if (link.busy)
        return failure(@"already-active");
    NSDictionary *s = hw.snapshot;
    NSString *problem = LDCheck(s, YES);
    if (problem)
        return failure(cause(problem));
    NSDictionary *saved = LDRead(LDPending);
    if (saved && !LDStalePending(saved))
        return failure(@"recovery-required");
    NSMutableDictionary *config = _settings.mutableCopy;
    for (NSString *k in @[ @"mode", @"minutes", @"idle", @"budget", @"acOnly" ]) {
        if (options[k])
            config[k] = options[k];
    }
    if (!LDValidSettings(config))
        return failure(@"bad-options");
    int budget = [config[@"budget"] intValue], seconds = 60 * [config[@"minutes"] intValue];
    int startingBattery = [s[@"battery"] intValue];
    NSDictionary *p = @{
        @"mode" : config[@"mode"],
        @"acOnly" : config[@"acOnly"],
        @"hasBudget" : @(budget > 0),
        @"floor" : @(budget ? MAX(30, startingBattery - budget) : 30),
        @"idle" : @(60 * [config[@"idle"] intValue]),
        @"minutes" : config[@"minutes"],
        @"mute" : config[@"mute"],
        @"powerChime" : config[@"powerChime"],
        @"sound" : config[@"sound"],
        @"closeShortcut" : config[@"closeShortcut"],
        @"openShortcut" : config[@"openShortcut"]
    };
    problem = LDPolicyIssue(s, p);
    if (problem)
        return failure(cause(problem));
    link.jobActive = _tasks.activeCount > 0;
    _activePolicy = p;
    sessionPanel = s[@"screen"];
    _owner = newOwner;
    _following = _automatic && [_settings[@"agents"] boolValue];
    everArmed = wasClosed = NO;
    hasJobs = _tasks.leaseCount > 0 || (_following && _tasks.agentCount > 0);
    last = nil;
    lastPhase = nil;
    _pendingRelease = -1;
    releaseAt = 0;
    if ([newOwner isEqual:@"tasks"])
        taskDeadline = [self now] + 14400;
    [self append:@"starting" source:_owner reason:nil];
    [link startTimed:seconds ?: LDContinuous device:hw policy:p];
    [self publish];
    return link.busy ? [self status] : failure(@"launch-failed");
}
- (BOOL)readyForSnapshot:(NSDictionary *)s {
    NSString *phase = last[@"state"];
    double age = [self now] - [last[@"sampleTime"] doubleValue];
    BOOL closed = [phase isEqual:@"closed"] && [last[@"ready"] boolValue] && [s[@"lid"] isEqual:@1];
    BOOL armed = [phase isEqual:@"armed"] && [s[@"lid"] isEqual:@0];
    BOOL background = [_activePolicy[@"mode"] isEqual:@"background"];
    BOOL valid = closed && background
                     ? [s[@"login"] isEqual:@(LDLocked)]
                     : ![_activePolicy[@"mode"] isEqual:@"desktop"] ||
                           ([s[@"login"] isEqual:@(LDUnlocked)] && [s[@"active"] boolValue] &&
                            [s[@"screen"] isEqual:last[@"device"][@"screen"]]);
    return link.busy && !link.stopping && (armed || closed) && valid && age >= 0 && age < 3 &&
           !LDPolicyIssue(s, _activePolicy) && !LDCheckResume(s, sessionPanel);
}
- (NSDictionary *)status {
    NSDictionary *s = hw.snapshot;
    NSString *phase = link.busy ? (link.stopping ? @"stopping" : last[@"state"] ?: @"starting") : @"off";
    BOOL ready = [self readyForSnapshot:s];
    NSDictionary *journal = !link.busy ? LDRead(LDPending) : nil;
    BOOL pending = journal && !LDStalePending(journal);
    NSString *issue = !link.busy ? LDCheck(s, YES) : nil;
    NSNumber *power = [s[@"acKnown"] isEqual:@NO] ? nil : s[@"ac"];
    NSString *reason = issue ? cause(issue) : [phase isEqual:@"off"] ? cause(last[@"message"]) : @"none";
    return @{
        @"ok" : @YES,
        @"version" : LDVersion(),
        @"phase" : phase,
        @"on" : @(link.busy),
        @"ready" : @(ready),
        @"mode" : _activePolicy[@"mode"] ?: _settings[@"mode"],
        @"owner" : _owner,
        @"automatic" : @(_automatic),
        @"triggers" : _matches,
        @"following" : @(_following),
        @"tasks" : _tasks.publicRows,
        @"powerChime" : _activePolicy[@"powerChime"] ?: _settings[@"powerChime"],
        @"agentInput" : [_settings[@"observe"] boolValue] ? @"enabled" : @"disabled",
        @"releaseIn" : @(_pendingRelease),
        @"secondsLeft" : last[@"remaining"] ?: @(-1),
        @"lid" : s[@"lid"] ?: @(-1),
        @"battery" : s[@"battery"] ?: @(-1),
        @"ac" : power ?: NSNull.null,
        @"batteryC" : s[@"batteryC"] ?: @(-1),
        @"thermal" : s[@"thermal"] ?: @(-1),
        @"closedSeconds" : last[@"closedSeconds"] ?: @0,
        @"recoveryPending" : @(pending),
        @"reason" : reason,
        @"warning" : [last[@"warning"] length] > 0 ? @YES : @NO
    };
}
- (NSDictionary *)command:(NSDictionary *)r {
    NSString *op = r[@"op"];
    if ([op isEqual:@"status"])
        return [self status];
    if ([op isEqual:@"timeline"])
        return @{@"ok" : @YES, @"events" : _history};
    if ([op isEqual:@"report"])
        return @{
            @"ok" : @YES,
            @"report" : LDReport(LDRead(@"last-closed.json"), LDRead(@"verification.json")) ?: NSNull.null
        };
    if ([op isEqual:@"stop"]) {
        [self cancel];
        return [self status];
    }
    if ([op isEqual:@"start"]) {
        if (link.busy) {
            if (link.stopping || ![_owner isEqual:@"manual"])
                return failure(@"already-active");
            for (NSString *k in @[ @"mode", @"minutes", @"budget", @"acOnly", @"idle" ])
                if (r[k])
                    return failure(@"already-active");
            return [self status];
        }
        _automatic = NO;
        _matches = @[];
        return [self begin:r owner:@"manual"];
    }
    if ([op isEqual:@"follow"])
        return [self followCurrent] ? [self status] : failure(@"no-active-task");
    if ([op isEqual:@"observe"]) {
        if (![_settings[@"observe"] boolValue])
            return failure(@"monitor-disabled");
        if (![_tasks observe:r now:[self now]])
            return failure(@"ignored-event");
        NSString *change = _tasks.lastTransition;
        if (change) {
            [self append:change source:r[@"source"] reason:nil];
            if ([_settings[@"alert"] boolValue] &&
                [@[ @"done", @"waiting", @"failed" ] containsObject:change]) {
#ifndef LD_TEST
                [[NSSound soundNamed:@"Tink"] play];
#endif
            }
        }
        nextTick = 0;
        [self tick];
        [self publish];
        return @{@"ok" : @YES};
    }
    if ([op isEqual:@"acquire"]) {
        if (link.busy &&
            (link.stopping || [last[@"state"] isEqual:@"restoring"] || [last[@"state"] isEqual:@"waiting"]))
            return failure(@"not-ready");
        if (link.busy && r[@"mode"] && ![_activePolicy[@"mode"] isEqual:r[@"mode"]])
            return failure(@"mode-conflict");
        if (![r[@"seconds"] isKindOfClass:NSNumber.class] ||
            [r[@"seconds"] doubleValue] != [r[@"seconds"] integerValue])
            return failure(@"bad-duration");
        NSString *token = [_tasks acquire:r[@"source"] seconds:[r[@"seconds"] integerValue] now:[self now]];
        if (!token)
            return failure(@"invalid-or-too-many-tasks");
        if (!link.busy) {
            NSDictionary *started = [self begin:@{@"mode" : r[@"mode"] ?: @"background"} owner:@"tasks"];
            if (![started[@"ok"] boolValue]) {
                [_tasks releaseLease:token];
                return started;
            }
        }
        [self append:@"working" source:r[@"source"] reason:nil];
        hasJobs = YES;
        releaseAt = 0;
        _pendingRelease = -1;
        [self publish];
        return @{@"ok" : @YES, @"lease" : token, @"owner" : _owner};
    }
    if ([op isEqual:@"renew"] || [op isEqual:@"release"]) {
        BOOL release = [op isEqual:@"release"];
        BOOL found =
            release ? [_tasks releaseLease:r[@"lease"]] : [_tasks renew:r[@"lease"] now:[self now]];
        if (!found)
            return failure(@"unknown-lease");
        if (release) {
            [self append:@"release" source:@"system" reason:nil];
            if (![_owner isEqual:@"manual"] && !_tasks.leaseCount && !_following && !_matches.count &&
                link.busy)
                [link stopWithReason:'T'];
            else if (_following) {
                nextTick = 0;
                [self tick];
            }
            [self publish];
        }
        return @{@"ok" : @YES, @"active" : @(link.busy && !link.stopping), @"owner" : _owner};
    }
    return failure(@"unsupported-operation");
}
- (void)runShortcut:(NSString *)name {
#ifndef LD_TEST
    if (!name.length || [name hasPrefix:@"-"])
        return;
    NSTask *t = [NSTask new];
    t.executableURL = [NSURL fileURLWithPath:@"/usr/bin/shortcuts"];
    t.arguments = @[ @"run", name ];
    t.standardInput = t.standardOutput = t.standardError = NSFileHandle.fileHandleWithNullDevice;
    [t launchAndReturnError:nil];
#endif
}
- (void)record:(NSDictionary *)event {
    last = event;
    NSString *phase = event[@"state"];
    if ([phase isEqual:lastPhase])
        return;
    lastPhase = phase;
    if ([phase isEqual:@"waiting"] && [event[@"reopened"] boolValue])
        [self append:@"reopened" source:@"system" reason:nil];
    BOOL terminal = [phase isEqual:@"ended"] || [phase isEqual:@"refused"];
    [self append:phase source:@"system" reason:terminal ? cause(event[@"message"]) : nil];
    if ([phase isEqual:@"armed"])
        everArmed = YES;
    if ([phase isEqual:@"closed"] && !wasClosed) {
        wasClosed = YES;
#ifndef LD_TEST
        if ([_activePolicy[@"sound"] boolValue])
            [[NSSound soundNamed:@"Pop"] play];
#endif
        [self runShortcut:_activePolicy[@"closeShortcut"]];
    }
    if (([phase isEqual:@"waiting"] || terminal) && wasClosed) {
        wasClosed = NO;
        if (hw.lid == 0 && ![event[@"warning"] length])
            [self runShortcut:_activePolicy[@"openShortcut"]];
    }
    if (terminal) {
        BOOL expected = [@[ @"任务已结束", @"已退出自动保活条件" ] containsObject:event[@"message"]];
        if (!expected || [event[@"warning"] length] || [event[@"pending"] boolValue]) {
            _automatic = NO;
            _matches = @[];
            [_tasks cancelLeases];
        }
        [self clearOwnership];
    }
}
- (void)tick {
    double now = [self now];
    if (now < nextTick)
        return;
    nextTick = now + 1;
    [_tasks advance:now];
    link.jobActive = _tasks.activeCount > 0;
    NSString *transition = _tasks.lastTransition;
    if (transition)
        [self append:transition source:@"system" reason:nil];
    if (_automatic) {
        NSDictionary *s = hw.snapshot;
        _matches = LDMatches(_settings, LDContext(_settings, s));
        BOOL triggered = _matches.count || ([_settings[@"agents"] boolValue] && [_tasks hasFreshWork]);
        // Evaluate the current condition, not just its rising edge. A match
        // first seen while locked or stopping must be checked again on return.
        if (!link.busy && triggered && [s[@"lid"] isEqual:@0] && [s[@"login"] isEqual:@(LDUnlocked)] &&
            [s[@"active"] boolValue] && (![_settings[@"acOnly"] boolValue] || [s[@"ac"] isEqual:@YES])) {
            NSDictionary *reply = [self begin:@{} owner:@"rules"];
            if (![reply[@"ok"] boolValue]) {
                [self append:@"refused" source:@"rules" reason:reply[@"error"]];
                _automatic = NO;
                _matches = @[];
            } else
                [self append:@"trigger" source:@"rules" reason:nil];
        }
    }
    if (!link.busy || link.stopping || [_owner isEqual:@"manual"] || [_owner isEqual:@"none"])
        return;
    if (taskDeadline && now >= taskDeadline) {
        [link stopWithReason:'L'];
        return;
    }
    if (_matches.count || _tasks.leaseCount || (_following && _tasks.agentCount)) {
        if (_tasks.leaseCount || (_following && _tasks.agentCount))
            hasJobs = YES;
        releaseAt = 0;
        _pendingRelease = -1;
        return;
    }
    if (!releaseAt) {
        releaseReason = hasJobs ? 'T' : 'A';
        if ([transition isEqual:@"lost"])
            releaseReason = 'U';
        if ([transition isEqual:@"waitLimit"])
            releaseReason = 'W';
        if ([transition isEqual:@"expired"])
            releaseReason = 'L';
        releaseAt = now + (releaseReason == 'T' && _following ? 120 : 0);
    }
    _pendingRelease = MAX(0, (int)ceil(releaseAt - now));
    if (now >= releaseAt)
        [link stopWithReason:releaseReason];
}
@end
