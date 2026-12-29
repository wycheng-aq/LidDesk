#import "Link.h"
#import <IOKit/IOMessage.h>
#import <IOKit/pwr_mgt/IOPMLib.h>
#include <sys/stat.h>
#include <unistd.h>
#include <fcntl.h>
#include <signal.h>

static volatile sig_atomic_t stopSignal;
static void onSignal(int signo) { stopSignal = signo; }
static void nonblock(int fd) { fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK); }

static void post(NSDictionary *event) {
    NSMutableData *data = [LDJSON(event) mutableCopy];
    [data appendBytes:"\n" length:1];
    if (write(STDOUT_FILENO, data.bytes, data.length) != (ssize_t)data.length)
        stopSignal = SIGPIPE;
}
static int fail(NSString *reason) {
    post(@{@"state" : @"refused", @"message" : reason});
    return 1;
}

// Delivered on the worker run loop. Give the session one final checked tick
// before acknowledging forced sleep, so it can lock and clean up before the
// watchdog clocks jump. Never veto idle sleep or try to wake the computer.
typedef struct {
    io_connect_t connection;
    IONotificationPortRef port;
    io_object_t notifier;
    BOOL pending;
    intptr_t notification;
} SleepMonitor;

#ifndef LD_TEST
static void sleepEvent(void *context, io_service_t service, natural_t type, void *arg) {
    SleepMonitor *monitor = context;
    if (type == kIOMessageCanSystemSleep)
        IOAllowPowerChange(monitor->connection, (intptr_t)arg);
    else if (type == kIOMessageSystemWillSleep) {
        monitor->notification = (intptr_t)arg;
        monitor->pending = YES;
    }
}
#endif

int LDWorker(NSString *token, int duration, BOOL recover, double limit) {
    struct stat st = {0};
    if (![[NSUUID alloc] initWithUUIDString:token] || fstat(STDIN_FILENO, &st) < 0 || !S_ISFIFO(st.st_mode))
        return fail(@"需要主程序的监控管道");
    signal(SIGPIPE, SIG_IGN);
    signal(SIGTERM, onSignal);
    signal(SIGINT, onSignal);
    signal(SIGHUP, onSignal);
    nonblock(STDIN_FILENO);
    nonblock(STDOUT_FILENO);
    int fd = LDClaim();
    if (fd < 0)
        return fail(@"会话已占用或无法创建恢复目录");
    id activity =
        [NSProcessInfo.processInfo beginActivityWithOptions:NSActivityUserInitiatedAllowingIdleSystemSleep
                                                     reason:@"Supervise LidDesk"];
    LDDevice *device = LDMakeDevice();
    LDSession *session = [[LDSession alloc] initWithDevice:device
                                                     token:token
                                                     event:^(NSDictionary *e) {
                                                         post(e);
                                                     }];
    NSString *options = NSProcessInfo.processInfo.environment[@"LIDDESK_WORKER_OPTIONS"];
    if (!recover && options) {
        id p = [NSJSONSerialization JSONObjectWithData:[options dataUsingEncoding:NSUTF8StringEncoding]
                                               options:0
                                                 error:nil];
        if (![p isKindOfClass:NSDictionary.class])
            return fail(@"不支持的会话配置");
        session.policy = p;
    }
    if (recover)
        [session recover:LDRead(LDPending)];
    else {
        double beat = LDTime();
        pid_t owner = getppid();
        if (owner <= 1) {
            close(fd);
            return fail(@"主程序已退出");
        }
        [session begin:duration now:beat until:limit == 0 ? beat + duration : limit];
        SleepMonitor sleep = {0};
#ifndef LD_TEST
        if (session.running && ![session.policy[@"mode"] isEqual:@"open"]) {
            sleep.connection = IORegisterForSystemPower(&sleep, &sleep.port, sleepEvent, &sleep.notifier);
            if (sleep.connection)
                CFRunLoopAddSource(CFRunLoopGetCurrent(), IONotificationPortGetRunLoopSource(sleep.port),
                                   kCFRunLoopDefaultMode);
        }
#endif
        while (session.running)
            @autoreleasepool {
                char bytes[256];
                ssize_t n = read(STDIN_FILENO, bytes, sizeof bytes);
                double now = LDTime();
                if (n > 0)
                    beat = now;
                if (stopSignal || n == 0 || (n < 0 && errno != EAGAIN && errno != EINTR) ||
                    getppid() != owner)
                    [session stop:@"主程序退出或连接中断"];
                else if (n > 0 && bytes[n - 1] != '.' && bytes[n - 1] != '+')
                    [session stop:LDStopReason(bytes[n - 1])];
                else if (now - beat > 6)
                    [session stop:@"主程序响应超时"];
                else {
                    if (n > 0 && bytes[n - 1] == '+')
                        [session noteWork:now];
                    [session tick:now willSleep:sleep.pending];
                }
                if (sleep.pending) {
                    IOAllowPowerChange(sleep.connection, sleep.notification);
                    sleep.pending = NO;
                }
                if (session.running)
                    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.25, true);
            }
        if (sleep.notifier)
            IODeregisterForSystemPower(&sleep.notifier);
        if (sleep.port)
            IONotificationPortDestroy(sleep.port);
        if (sleep.connection)
            IOServiceClose(sleep.connection);
    }
    [NSProcessInfo.processInfo endActivity:activity];
    close(fd);
    return [session.result[@"state"] isEqual:@"ended"] && ![session.result[@"pending"] boolValue] &&
                   ![session.result[@"warning"] length]
               ? 0
               : 1;
}

@implementation LDLink {
    LDEvent callback;
    NSTask *worker;
    NSFileHandle *readHandle, *writeHandle;
    NSMutableData *input;
    BOOL recovering, stopping;
    double lastBeat, lastReply;
    NSDictionary *finalEvent;
    id activity;
    LDDevice *resumeDevice;
    NSNumber *originalPanel;
    double resumeDeadline, waitReport, openSince;
    BOOL waiting, resuming;
    unsigned unlockRetries;
    char stopReason;
    NSDictionary *sessionPolicy;
}
- (instancetype)initWithEvent:(LDEvent)event {
    if ((self = [super init])) {
        callback = [event copy];
        signal(SIGPIPE, SIG_IGN);
    }
    return self;
}
- (BOOL)busy {
    return worker != nil || waiting;
}
- (pid_t)childPID {
    return worker ? worker.processIdentifier : 0;
}
- (void)notifyError:(NSString *)message {
    callback(@{@"state" : @"refused", @"message" : message});
}
- (void)launch:(int)duration recover:(BOOL)restore {
    NSPipe *to = [NSPipe pipe], *from = [NSPipe pipe];
    worker = [NSTask new];
    worker.executableURL = [NSURL fileURLWithPath:NSProcessInfo.processInfo.arguments.firstObject];
    NSMutableArray *args =
        [@[ restore ? @"--restore-worker" : @"--worker", _token, @(duration).stringValue ] mutableCopy];
    if (!restore && resumeDevice && isfinite(resumeDeadline))
        [args addObject:@(resumeDeadline).stringValue];
    worker.arguments = args;
    NSMutableDictionary *env = NSProcessInfo.processInfo.environment.mutableCopy;
    [env removeObjectForKey:@"LIDDESK_WORKER_OPTIONS"];
    if (!restore && sessionPolicy)
        env[@"LIDDESK_WORKER_OPTIONS"] = [[NSString alloc] initWithData:LDJSON(sessionPolicy)
                                                               encoding:NSUTF8StringEncoding];
    worker.environment = env;
    worker.standardInput = to;
    worker.standardOutput = from;
    readHandle = from.fileHandleForReading;
    writeHandle = to.fileHandleForWriting;
    input = [NSMutableData data];
    recovering = restore;
    stopping = NO;
    finalEvent = nil;
    lastReply = LDTime();
    lastBeat = 0;
    if (![worker launchAndReturnError:nil]) {
        worker = nil;
        readHandle = nil;
        writeHandle = nil;
        [self notifyError:restore ? @"无法启动恢复进程，请重启电脑" : @"无法启动会话进程"];
        return;
    }
    nonblock(readHandle.fileDescriptor);
    nonblock(writeHandle.fileDescriptor);
    activity =
        [NSProcessInfo.processInfo beginActivityWithOptions:NSActivityUserInitiatedAllowingIdleSystemSleep
                                                     reason:@"LidDesk controller"];
}
- (void)start:(int)duration {
    if (self.busy)
        return;
    [self startTimed:duration device:nil];
}
- (void)startTimed:(int)duration device:(LDDevice *)device {
    [self startTimed:duration device:device policy:nil];
}
- (void)startTimed:(int)duration device:(LDDevice *)device policy:(NSDictionary *)policy {
    if (self.busy)
        return;
    // Keep shortcut names in the controller. Only pass worker policy to the child.
    if (policy) {
        NSMutableDictionary *workerPolicy = [policy mutableCopy];
        [workerPolicy removeObjectsForKeys:@[ @"openShortcut", @"closeShortcut", @"sound" ]];
        sessionPolicy = workerPolicy.copy;
    } else
        sessionPolicy = nil;
    resuming = NO;
    stopReason = 'Q';
    resumeDevice = device;
    resumeDeadline = duration == LDContinuous ? INFINITY : LDTime() + duration;
    _token = NSUUID.UUID.UUIDString;
    [self launch:duration recover:NO];
}
- (void)restorePending {
    if (self.busy)
        return;
    NSDictionary *r = LDRead(LDPending);
    if (!LDValidRecord(r) || !LDSameBoot(r)) {
        [self notifyError:@"没有可用的本次启动恢复记录"];
        return;
    }
    _token = r[@"token"];
    resumeDevice = nil;
    [self launch:0 recover:YES];
}
- (BOOL)stopping {
    return stopping;
}
- (void)stop {
    [self stopWithReason:'Q'];
}
- (void)stopWithReason:(char)reason {
    stopReason = reason;
    if (waiting) {
        stopping = YES;
        return;
    }
    if (!worker || recovering || stopping)
        return;
    stopping = YES;
    if (write(writeHandle.fileDescriptor, &reason, 1) != 1)
        [worker terminate];
}
- (void)drain {
    char chunk[4096];
    ssize_t n;
    while ((n = read(readHandle.fileDescriptor, chunk, sizeof chunk)) > 0) {
        [input appendBytes:chunk length:n];
        if (input.length > 65536) {
            [self stop];
            return;
        }
        while (input.length) {
            const char *nl = memchr(input.bytes, '\n', input.length);
            if (!nl)
                break;
            size_t length = nl - (const char *)input.bytes;
            NSData *line = [input subdataWithRange:NSMakeRange(0, length)];
            [input replaceBytesInRange:NSMakeRange(0, length + 1) withBytes:NULL length:0];
            NSDictionary *event = [NSJSONSerialization JSONObjectWithData:line options:0 error:nil];
            if (![event isKindOfClass:NSDictionary.class])
                continue;
            lastReply = LDTime();
            if ([event[@"state"] isEqual:@"ended"] || [event[@"state"] isEqual:@"refused"])
                finalEvent = event;
            else
                callback(event);
        }
    }
}
// While locked there is no child, no modified brightness and no power
// assertion. Only the original absolute deadline survives in memory.
- (void)finishWaiting:(NSString *)reason {
    waiting = NO;
    resumeDevice = nil;
    callback(@{
        @"state" : @"ended",
        @"message" : reason,
        @"token" : _token,
        @"warning" : @"",
        @"closed" : @NO,
        @"pending" : @NO
    });
}
- (void)waitForUnlock:(double)now {
    if (stopping || now >= resumeDeadline) {
        [self finishWaiting:stopping ? LDStopReason(stopReason) : @"计时结束"];
        return;
    }
    int remaining = isinf(resumeDeadline) ? LDContinuous : (int)ceil(resumeDeadline - now);
    NSDictionary *s = resumeDevice.snapshot;
    NSString *problem = LDCheckResume(s, originalPanel) ?: LDPolicyIssue(s, sessionPolicy);
    if (problem || LDRead(LDPending)) {
        [self finishWaiting:problem ?: @"存在其他会话或待恢复记录"];
        return;
    }
    BOOL unlocked = [s[@"login"] isEqual:@(LDUnlocked)] && [s[@"lid"] isEqual:@0];
    if (!unlocked)
        openSince = 0;
    else if (!openSince)
        openSince = now;
    // A single physical opening can generate several lid transitions.
    // Never count those edges as authentication. Check the login session.
    if (unlocked && now - openSince >= (unlockRetries ? 0.9 : 0.3)) {
        NSString *error = LDCheck(s, YES);
        if (!error && [s[@"screen"] isEqual:originalPanel]) {
            waiting = NO;
            resuming = YES;
            _token = NSUUID.UUID.UUIDString;
            [self launch:remaining recover:NO];
            return;
        }
        if (now - openSince >= 3) {
            [self finishWaiting:error ?: @"内屏已变化"];
            return;
        }
    }
    if (!waitReport || now - waitReport >= 1) {
        waitReport = now;
        callback(@{
            @"state" : @"waiting",
            @"reopened" : @([finalEvent[@"reopenedCleanly"] boolValue]),
            @"device" : s,
            @"token" : _token,
            @"remaining" : @(remaining),
            @"message" : @"保活已暂停 · 开盖解锁后恢复"
        });
    }
}
- (void)update {
    if (waiting) {
        [self waitForUnlock:LDTime()];
        return;
    }
    if (!worker)
        return;
    [self drain];
    double now = LDTime();
    if (worker.running) {
        if (now - lastBeat >= 0.75 && !stopping && !recovering) {
            write(writeHandle.fileDescriptor, _jobActive ? "+" : ".", 1);
            lastBeat = now;
        }
        if (now - lastReply > 9) {
            if (now - lastReply > 12)
                kill(worker.processIdentifier, SIGKILL);
            else
                [worker terminate];
        }
        return;
    }
    [self drain];
    [readHandle closeFile];
    [writeHandle closeFile];
    worker = nil;
    readHandle = nil;
    writeHandle = nil;
    [NSProcessInfo.processInfo endActivity:activity];
    activity = nil;
    NSDictionary *r = LDRead(LDPending);
    BOOL ours = LDValidRecord(r) && LDSameBoot(r) && [_token isEqual:r[@"token"]];
    if (ours && !recovering && !finalEvent) {
        [self launch:0 recover:YES];
        if (self.busy)
            callback(@{@"state" : @"restoring", @"message" : @"会话进程异常退出，正在恢复"});
        return;
    }
    // Login snapshots can disagree briefly across processes after unlocking.
    // Only retry a clean, pre-activation refusal of an existing session.
    // No assertions survive the wait. All policy checks still run twice.
    BOOL wasResuming = resuming;
    resuming = NO;
    if (wasResuming && resumeDevice && !recovering && !stopping && !r && now < resumeDeadline &&
        [finalEvent[@"token"] isEqual:_token] && [finalEvent[@"state"] isEqual:@"refused"] &&
        [finalEvent[@"message"] isEqual:@"会话已锁定或不可用"] && unlockRetries < 2) {
        unlockRetries++;
        waiting = YES;
        waitReport = openSince = 0;
        [self waitForUnlock:now];
        return;
    }
    if (resumeDevice && !recovering && !stopping && !r && now < resumeDeadline &&
        [finalEvent[@"token"] isEqual:_token] &&
        ([finalEvent[@"reopenedCleanly"] boolValue] || [finalEvent[@"pausedForLock"] boolValue])) {
        unlockRetries = 0;
        originalPanel = finalEvent[@"panel"];
        waiting = YES;
        waitReport = openSince = 0;
        [self waitForUnlock:now];
        return;
    }
    resumeDevice = nil;
    if (finalEvent)
        callback(finalEvent);
    else
        [self notifyError:ours ? @"恢复失败，请调亮屏幕并重新启动电脑" : @"会话进程异常退出"];
}
@end

int LDProbe(void) {
    LDDevice *hw = LDMakeDevice();
    NSDictionary *before = hw.snapshot;
    __block BOOL armed = NO, ended = NO;
    LDLink *link = [[LDLink alloc] initWithEvent:^(NSDictionary *e) {
        puts([[NSString alloc] initWithData:LDJSON(e) encoding:NSUTF8StringEncoding].UTF8String);
        fflush(stdout);
        if ([e[@"state"] isEqual:@"armed"])
            armed = YES;
        if ([e[@"state"] isEqual:@"ended"] && ![e[@"pending"] boolValue] && ![e[@"closed"] boolValue] &&
            [e[@"message"] isEqual:@"计时结束"] && [e[@"clearCode"] isEqual:@0])
            ended = YES;
    }];
    [link start:3];
    while (link.busy)
        @autoreleasepool {
            [link update];
            usleep(50000);
        }
    NSDictionary *after = hw.snapshot;
    BOOL stable = YES;
    for (NSString *k in @[ @"online", @"active", @"screen", @"width", @"height", @"sleepDisabled", @"lid" ])
        if (![before[k] isEqual:after[k]])
            stable = NO;
    BOOL ok = armed && ended && stable && !LDRead(LDPending) && !LDCheck(after, YES);
    fprintf(stderr, "Open-lid timed IOKit round trip: %s\n", ok ? "PASS" : "NOT COMPLETED");
    return ok ? 0 : 1;
}
