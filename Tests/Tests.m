#import "Link.h"
#import "../Control/LiveState.h"
#import "../Control/Commands.h"
#include <sys/wait.h>
#include <unistd.h>

#define REQUIRE(x)                                                                                         \
    do {                                                                                                   \
        if (!(x)) {                                                                                        \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #x);                                           \
            exit(1);                                                                                       \
        }                                                                                                  \
    } while (0)
#import "Fake.h"
// Worker-only scripted lid. The controller has its own independent login
// snapshot so the test can delay authentication for as long as needed.
@interface CycleFake : Fake
@end
@implementation CycleFake
- (NSDictionary *)snapshot {
    NSDictionary *script = LDRead(@"cycle.json");
    self.s[@"lid"] = script[@"lid"] ?: @0;
    if (script[@"workerLogin"])
        self.s[@"login"] = script[@"workerLogin"];
    self.failLock = [script[@"failLock"] boolValue];
    return [super snapshot];
}
@end
LDDevice *LDTestDevice(void) { return LDRead(@"cycle.json") ? [CycleFake new] : [Fake new]; }
static LDSession *session(Fake *f) {
    return [[LDSession alloc] initWithDevice:f token:NSUUID.UUID.UUIDString event:nil];
}
static void closed(Fake *f, LDSession *s, double t) {
    REQUIRE([s begin:60 now:t]);
    f.s[@"lid"] = @1;
    f.observer(YES);
    [s tick:t + 1];
    REQUIRE(s.closed && !s.ready);
    [s tick:t + 2];
    REQUIRE(s.ready);
}
static void controlTests(void) {
    uint64_t start = 11 * NSEC_PER_SEC;
    REQUIRE(LDReadMatches(false, start, false, start + 1, start + 2));
    REQUIRE(!LDReadMatches(true, start, false, start + 1, start + 2));
    REQUIRE(!LDReadMatches(false, start, false, start - 1, start + 2));
    REQUIRE(!LDReadMatches(false, start, false, start + 3, start + 2));
    REQUIRE(!LDHeartbeatFresh(start, 0));
    REQUIRE(!LDHeartbeatFresh(start, start + 1));
    REQUIRE(LDHeartbeatFresh(start, start));
    REQUIRE(LDHeartbeatFresh(start + 6 * NSEC_PER_SEC - 1, start));
    REQUIRE(!LDHeartbeatFresh(start + 6 * NSEC_PER_SEC, start));
    NSString *path = NSBundle.mainBundle.executablePath;
    NSString *uuid = NSUUID.UUID.UUIDString;
    NSString *packet = [NSString stringWithFormat:@"%d/1/%@/100", getpid(), uuid];
    REQUIRE([LDParseControlRequest(packet, path, 101)[2] isEqual:uuid]);
    REQUIRE(!LDParseControlRequest(packet, path, 106));
    REQUIRE(!LDParseControlRequest(packet, path, 99));
    REQUIRE(!LDParseControlRequest(packet, @"/another/program", 100));
    REQUIRE(!LDParseControlRequest(@123, path, 100));
    REQUIRE(!LDParseControlRequest([packet stringByAppendingString:@"x"], path, 101));
    REQUIRE(!LDParseControlRequest([packet stringByReplacingOccurrencesOfString:@"/1/" withString:@"/2/"],
                                   path, 101));
    REQUIRE(!LDParseControlRequest([packet stringByReplacingOccurrencesOfString:uuid withString:@"invalid"],
                                   path, 101));
    NSMutableOrderedSet *seen = [NSMutableOrderedSet orderedSet];
    REQUIRE(LDShouldApply(seen, @"open", @YES, NO));
    REQUIRE(!LDShouldApply(seen, @"open", @YES, NO));
    REQUIRE(!LDShouldApply(seen, @"already", @YES, YES));
    REQUIRE(LDShouldApply(seen, @"close", @NO, YES));
    REQUIRE(!LDShouldApply(seen, @"already", @YES, NO));
    REQUIRE(!LDShouldApply(seen, @"off", @NO, NO));
    REQUIRE(LDShouldApply(seen, @"helper", nil, YES));
    for (int i = 0; i < 80; i++)
        REQUIRE(LDShouldApply(seen, @(i).stringValue, @YES, NO));
    REQUIRE(seen.count == 64);
    puts(
        "PASS native control heartbeat, requests, stale data, sender path, replay and set-state semantics");
}

static void unit(void) {
    int lock = LDClaim();
    REQUIRE(lock >= 0 && LDClaim() < 0);
    NSMutableDictionary *login =
        [@{@"kCGSSessionOnConsoleKey" : @YES,
           @"kCGSessionLoginDoneKey" : @YES} mutableCopy];
    REQUIRE(LDLoginState(nil, 100) == LDUnknown);
    REQUIRE(LDLoginState(login, 100) == LDUnlocked);
    login[@"CGSSessionScreenIsLocked"] = @YES;
    REQUIRE(LDLoginState(login, 100) == LDShielded);
    login[@"CGSSessionScreenLockedTime"] = @YES;
    REQUIRE(LDLoginState(login, 100) == LDShielded);
    login[@"CGSSessionScreenLockedTime"] = @101;
    REQUIRE(LDLoginState(login, 100) == LDShielded && LDLoginState(login, 101) == LDLocked);
    double t = LDTime();
    Fake *fixture = [Fake new];
    fixture.s[@"lid"] = @1;
    fixture.s[@"brightness"] = @0;
    NSMutableDictionary *event = [@{
        @"token" : @"test",
        @"state" : @"closed",
        @"ready" : @YES,
        @"closedSeconds" : @29,
        @"remaining" : @10,
        @"sampleTime" : @(t),
        @"device" : fixture.snapshot
    } mutableCopy];
    REQUIRE(!LDChallengeReady(event, @"test", fixture.snapshot, t));
    event[@"closedSeconds"] = @30;
    REQUIRE(LDChallengeReady(event, @"test", fixture.snapshot, t + 1));
    REQUIRE(!LDChallengeReady(event, @"different", fixture.snapshot, t));
    REQUIRE(!LDChallengeReady(event, @"test", fixture.snapshot, t + 2));
    fixture.s[@"lid"] = @0;
    REQUIRE(!LDChallengeReady(event, @"test", fixture.snapshot, t));
    fixture.s[@"lid"] = @1;
    fixture.s[@"brightness"] = @0.2;
    REQUIRE(!LDChallengeReady(event, @"test", fixture.snapshot, t));
    for (NSDictionary *bad in @[
             @{@"os" : @25},
             @{@"os" : @28},
             @{@"login" : @0},
             @{@"login" : @(LDShielded)},
             @{@"lid" : @1},
             @{@"lid" : @(-1)},
             @{@"sleepDisabled" : @1},
             @{@"thermal" : @1},
             @{@"battery" : @30},
             @{@"batteryC" : @40},
             @{@"batteryC" : @0},
             @{@"online" : @2},
             @{@"screen" : @0},
             @{@"active" : @NO},
             @{@"brightness" : @0},
             @{@"interfaces" : @NO}
         ]) {
        Fake *f = [Fake new];
        [f.s addEntriesFromDictionary:bad];
        REQUIRE(![session(f) begin:60 now:t] && !f.calls.count && !LDRead(LDPending));
    }
    Fake *f = [Fake new];
    LDSession *s = session(f);
    REQUIRE([s begin:60 now:t]);
    [s stop:@"manual"];
    [s stop:@"duplicate"];
    REQUIRE([[f.calls componentsJoinedByString:@","] isEqual:@"assert,on,off,release"] &&
            !LDRead(LDPending));
    f = [Fake new];
    s = session(f);
    closed(f, s, t);
    f.s[@"lid"] = @0;
    [s tick:t + 3];
    REQUIRE([[f.calls componentsJoinedByString:@","] isEqual:@"assert,on,dim,lock,light,off,release"]);
    REQUIRE(!s.running && [s.result[@"lockConfirmed"] boolValue] && !LDRead(LDPending));
    f = [Fake new];
    NSDictionary *physical = LDRead(@"last-closed.json");
    REQUIRE([physical[@"closed"] boolValue] && [physical[@"lockConfirmed"] boolValue]);
    s = session(f);
    REQUIRE([s begin:LDContinuous now:t]);
    f.s[@"acKnown"] = @YES;
    f.s[@"ac"] = @YES;
    for (NSNumber *invalid in @[ @(-1), @0, @101 ]) {
        f.s[@"battery"] = invalid;
        REQUIRE(LDCheck(f.snapshot, YES));
    }
    f.s[@"battery"] = @18;
    REQUIRE(LDPolicyIssue(f.snapshot, @{@"mode": @"desktop", @"floor": @30, @"hasBudget": @YES,
                                        @"acOnly": @NO, @"idle": @0}));
    [f.s removeObjectForKey:@"acKnown"];
    f.s[@"ac"] = @YES;
    REQUIRE(![LDReadiness(f.snapshot, nil)[@"canStart"] boolValue]);
    f.s[@"acKnown"] = @YES;
    REQUIRE([LDReadiness(f.snapshot, nil)[@"canStart"] boolValue]);
    [s tick:t + 1];
    REQUIRE(s.running);
    f.s[@"ac"] = @NO;
    [s tick:t + 2];
    REQUIRE(!s.running && !LDRead(LDPending));
    f = [Fake new];
    s = session(f);
    REQUIRE([s begin:LDContinuous now:t]);
    f.s[@"lid"] = @1;
    [s tick:t + 1];
    f.s[@"login"] = @(LDLocked);
    [s tick:t + 2];
    REQUIRE(!s.running && [s.result[@"pausedForLock"] boolValue] && !LDRead(LDPending));
    f = [Fake new];
    s = session(f);
    REQUIRE([s begin:LDContinuous now:t]);
    for (int i = 1; i <= 7200; i++)
        [s tick:t + i];
    REQUIRE(s.running);
    f.s[@"login"] = @(LDLocked);
    [s tick:t + 7201];
    REQUIRE(!s.running && [s.result[@"pausedForLock"] boolValue] && !LDRead(LDPending));
    f = [Fake new];
    s = session(f);
    REQUIRE([s begin:5 now:t]);
    [s tick:t + 5];
    REQUIRE(!s.running);
    f = [Fake new];
    s = session(f);
    REQUIRE([s begin:30 now:t]);
    [s tick:t + 7];
    REQUIRE(!s.running);
    f = [Fake new];
    s = session(f);
    REQUIRE([s begin:30 now:t]);
    f.observer(YES);
    f.observer(NO);
    [s tick:t + 1];
    REQUIRE(!s.running && [f.calls containsObject:@"lock"]);
    f = [Fake new];
    f.failOn = YES;
    REQUIRE(![session(f) begin:30 now:t] && !LDRead(LDPending));
    REQUIRE(![f.calls containsObject:@"off"] && [f.calls containsObject:@"release"]);
    f = [Fake new];
    f.failListen = YES;
    REQUIRE(![session(f) begin:30 now:t] && !f.calls.count);
    f = [Fake new];
    f.race = YES;
    REQUIRE(![session(f) begin:30 now:t] && ![f.calls containsObject:@"on"] && !LDRead(LDPending));
    f = [Fake new];
    f.failIdle = YES;
    REQUIRE(![session(f) begin:30 now:t] && !LDRead(LDPending));
    for (NSDictionary *bad in @[
             @{@"thermal" : @2},
             @{@"battery" : @27},
             @{@"batteryC" : @41.1},
             @{@"online" : @2},
             @{@"login" : @(LDLocked)},
             @{@"active" : @NO},
             @{@"screen" : @5},
             @{@"brightness" : @(-1)},
             @{@"lid" : @(-1)}
         ]) {
        f = [Fake new];
        s = session(f);
        closed(f, s, t);
        [f.s addEntriesFromDictionary:bad];
        [s tick:t + 4];
        REQUIRE(!s.running && [f.calls containsObject:@"off"] && !LDRead(LDPending));
    }
    f = [Fake new];
    s = session(f);
    closed(f, s, t);
    f.failRestore = YES;
    [s stop:@"restore failure"];
    REQUIRE([LDRead(LDPending)[@"dimmed"] boolValue] && ![LDRead(LDPending)[@"override"] boolValue]);
    NSDictionary *record = LDRead(LDPending);
    REQUIRE(![session([Fake new]) begin:60 now:t]);
    f.failRestore = NO;
    LDSession *restore = [[LDSession alloc] initWithDevice:f token:record[@"token"] event:nil];
    [restore recover:record];
    REQUIRE(!LDRead(LDPending));
    f = [Fake new];
    s = session(f);
    REQUIRE([s begin:60 now:t]);
    f.failOff = YES;
    [s stop:@"fail"];
    REQUIRE([LDRead(LDPending)[@"override"] boolValue] && [s.result[@"pending"] boolValue]);
    record = LDRead(LDPending);
    [session(f) recover:record];
    REQUIRE(LDRead(LDPending));
    REQUIRE(LDWrite(LDPending, @{}));
    REQUIRE(![session([Fake new]) begin:60 now:t]);
    REQUIRE(!LDStalePending(LDRead(LDPending)));
    [NSFileManager.defaultManager
        setAttributes:@{NSFileModificationDate : [NSDate dateWithTimeIntervalSince1970:1]}
         ofItemAtPath:[LDDataFolder() stringByAppendingPathComponent:LDPending]
                error:nil];
    REQUIRE(LDStalePending(LDRead(LDPending)));
    f = [Fake new];
    s = session(f);
    REQUIRE([s begin:60 now:t]);
    NSDictionary *previous = LDRead(@"last-closed.json");
    [s stop:@"new boot"];
    REQUIRE([LDRead(@"last-closed.json") isEqual:previous]);
    REQUIRE(LDRead(@"previous-boot.json") && !LDRead(LDPending));
    f = [Fake new];
    s = session(f);
    f.failDim = YES;
    REQUIRE([s begin:60 now:t]);
    f.s[@"lid"] = @1;
    [s tick:t + 1];
    REQUIRE(!s.running && [f.calls containsObject:@"lock"] && !LDRead(LDPending));
    f = [Fake new];
    s = session(f);
    closed(f, s, t);
    f.failLock = YES;
    [s stop:@"timeout"];
    REQUIRE([s.result[@"warning"] length] && ![s.result[@"lockConfirmed"] boolValue] && !LDRead(LDPending));
    close(lock);
    puts("PASS preflight, login grace, open/close, burst events, timers, heat, battery, screen, rollback, "
         "lock timeout");
}

static void waitFor(LDLink *link, BOOL running) {
    double until = LDTime() + 18;
    while (LDTime() < until)
        @autoreleasepool {
            [link update];
            if (running ? [LDRead(@"mock.json")[@"override"] boolValue] : !link.busy)
                return;
            usleep(30000);
        }
    REQUIRE(0);
}
static void spinUntil(LDLink *link, BOOL (^complete)(void), double seconds) {
    double until = LDTime() + seconds;
    while (LDTime() < until)
        @autoreleasepool {
            [link update];
            if (complete())
                return;
            usleep(30000);
        }
    REQUIRE(complete());
}
static void multiCycle(void) {
    __block NSDictionary *e = nil;
    Fake *controller = [Fake new];
    LDLink *a = [[LDLink alloc] initWithEvent:^(NSDictionary *event) {
        e = event;
    }];
    BOOL (^armed)(void) = ^BOOL {
        return [e[@"state"] isEqual:@"armed"] && [e[@"token"] isEqual:a.token];
    };
    BOOL (^dimmed)(void) = ^BOOL {
        return [LDRead(LDPending)[@"dimmed"] boolValue];
    };
    BOOL (^paused)(void) = ^BOOL {
        return !a.childPID && [e[@"state"] isEqual:@"waiting"];
    };
    BOOL (^ended)(void) = ^BOOL {
        return !a.busy;
    };
    REQUIRE(LDWrite(@"cycle.json", @{@"lid" : @0}));
    double start = LDTime();
    [a startTimed:9 device:controller];
    spinUntil(a, armed, 3);
    for (int i = 0; i < 2; i++) {
        NSString *previous = a.token;
        REQUIRE(LDWrite(@"cycle.json", @{@"lid" : @1}));
        spinUntil(a, dimmed, 2);
        controller.s[@"login"] = @(LDLocked);
        REQUIRE(LDWrite(@"cycle.json", @{@"lid" : @0}));
        spinUntil(a, paused, 3);
        REQUIRE(!LDRead(LDPending) && ![LDRead(@"mock.json")[@"override"] boolValue]);
        REQUIRE([LDRead(LDLast)[@"reopenedCleanly"] boolValue] &&
                [LDRead(LDLast)[@"token"] isEqual:previous]);
        for (int n = 0; n < 6; n++) {
            controller.s[@"lid"] = @(n % 2);
            [a update];
            REQUIRE(paused());
            usleep(90000);
        }
        controller.s[@"login"] = @(LDUnlocked);
        [a update];
        REQUIRE(paused()); // still closed
        controller.s[@"lid"] = @0;
        [a update];
        REQUIRE(paused()); // first unlocked sample alone is insufficient
        spinUntil(a, armed, 2);
        REQUIRE(![previous isEqual:a.token]);
        REQUIRE([e[@"remaining"] intValue] <= (int)ceil(start + 9 - LDTime() + 0.25));
    }
    spinUntil(a, ended, 10);
    REQUIRE(LDTime() - start < 10.5 && LDTime() - start >= 9 && [e[@"message"] isEqual:@"计时结束"]);
    REQUIRE(!LDRead(LDPending));
    puts("PASS two close/lock/unlock cycles with bouncing lid, distinct tokens and original deadline");
    [a startTimed:LDContinuous device:controller];
    spinUntil(a, armed, 2);
    REQUIRE([e[@"remaining"] intValue] == LDContinuous);
    REQUIRE(LDWrite(@"cycle.json", @{@"lid" : @1}));
    spinUntil(a, dimmed, 2);
    controller.s[@"login"] = @(LDLocked);
    REQUIRE(LDWrite(@"cycle.json", @{@"lid" : @0}));
    spinUntil(a, paused, 3);
    controller.s[@"login"] = @(LDUnlocked);
    spinUntil(a, armed, 2);
    REQUIRE([e[@"remaining"] intValue] == LDContinuous);
    [a stop];
    spinUntil(a, ended, 3);
    REQUIRE(!LDRead(LDPending));
    puts("PASS continuous mode across unlock and manual stop");
    // Parent sees unlock first, but the new worker still sees the lock screen.
    for (int attempt = 0; attempt < 3; attempt++) {
        controller.s[@"login"] = @(LDUnlocked);
        REQUIRE(LDWrite(@"cycle.json", @{@"lid" : @0}));
        [a startTimed:LDContinuous device:controller];
        spinUntil(a, armed, 2);
        REQUIRE(LDWrite(@"cycle.json", @{@"lid" : @1}));
        spinUntil(a, dimmed, 2);
        controller.s[@"login"] = @(LDLocked);
        REQUIRE(LDWrite(@"cycle.json", @{@"lid" : @0}));
        spinUntil(a, paused, 2);
        NSString *first = a.token;
        REQUIRE(LDWrite(@"cycle.json", @{@"lid" : @0, @"workerLogin" : @(LDLocked)}));
        controller.s[@"login"] = @(LDUnlocked);
        spinUntil(
            a,
            ^BOOL {
                return ![first isEqual:a.token] && !a.childPID;
            },
            3);
        REQUIRE(paused() && !LDRead(LDPending) && ![LDRead(@"mock.json")[@"override"] boolValue]);
        if (attempt == 0) {
            REQUIRE(LDWrite(@"cycle.json", @{@"lid" : @0}));
            spinUntil(a, armed, 3);
            REQUIRE([e[@"remaining"] intValue] == LDContinuous);
        }
        if (attempt < 2)
            [a stop];
        spinUntil(a, ended, 5);
        REQUIRE(!a.childPID && !LDRead(LDPending));
        if (attempt == 2)
            REQUIRE([e[@"state"] isEqual:@"refused"]);
    }
    REQUIRE(LDWrite(@"cycle.json", @{@"lid" : @0}));
    puts("PASS transient unlock disagreement, manual cancellation and bounded retry");

    for (int mode = 0; mode < 5; mode++) {
        controller.s[@"login"] = @(LDUnlocked);
        controller.s[@"thermal"] = @0;
        controller.s[@"screen"] = @1;
        [a startTimed:mode == 4 ? 3 : 20 device:controller];
        spinUntil(a, armed, 2);
        REQUIRE(LDWrite(@"cycle.json", @{@"lid" : @1}));
        spinUntil(a, dimmed, 2);
        controller.s[@"login"] = @(LDLocked);
        NSDictionary *reopen = @{@"lid" : @0, @"failLock" : @(mode == 3)};
        REQUIRE(LDWrite(@"cycle.json", reopen));
        if (mode == 3) {
            spinUntil(a, ended, 5);
            REQUIRE(![e[@"lockConfirmed"] boolValue] && ![e[@"reopenedCleanly"] boolValue]);
            REQUIRE(LDWrite(@"cycle.json", @{@"lid" : @0}));
            continue;
        }
        spinUntil(a, paused, 2);
        if (mode == 0)
            [a stop];
        if (mode == 1)
            controller.s[@"thermal"] = @2;
        if (mode == 2)
            controller.s[@"screen"] = @2;
        spinUntil(a, ended, 4);
        REQUIRE(!a.childPID && !LDRead(LDPending));
        controller.s[@"login"] = @(LDUnlocked);
        [a update];
        REQUIRE(!a.busy);
    }
    REQUIRE(LDRemove(@"cycle.json"));
    puts("PASS no auto-resume on manual cancel, heat, panel change, lock failure or expiry while locked");
}

static void processes(void) {
    __block NSDictionary *last;
    LDLink *a = [[LDLink alloc] initWithEvent:^(NSDictionary *e) {
        last = e;
    }];
    [a start:30];
    waitFor(a, YES);
    LDLink *b = [[LDLink alloc] initWithEvent:^(NSDictionary *e) {
        REQUIRE([e[@"state"] isEqual:@"refused"]);
    }];
    [b start:30];
    waitFor(b, NO);
    REQUIRE([LDRead(@"mock.json")[@"override"] boolValue]);
    [a stop];
    waitFor(a, NO);
    REQUIRE([last[@"message"] isEqual:@"手动结束"] && !LDRead(LDPending));
    [a start:30];
    waitFor(a, YES);
    REQUIRE(a.childPID > 1 && kill(a.childPID, SIGKILL) == 0);
    waitFor(a, NO);
    REQUIRE(![LDRead(@"mock.json")[@"override"] boolValue] && !LDRead(LDPending));
    REQUIRE([last[@"message"] isEqual:@"已尝试异常恢复"]);
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:NSProcessInfo.processInfo.arguments.firstObject];
    task.arguments = @[ @"--parent-test" ];
    REQUIRE([task launchAndReturnError:nil]);
    waitFor(a, YES);
    REQUIRE(task.running && kill(task.processIdentifier, SIGKILL) == 0);
    [task waitUntilExit];
    double deadline = LDTime() + 4;
    while (LDRead(LDPending) && LDTime() < deadline)
        usleep(50000);
    REQUIRE(!LDRead(LDPending) && ![LDRead(@"mock.json")[@"override"] boolValue]);
    puts("PASS concurrent start rejected, manual stop, SIGKILL worker, SIGKILL supervisor");
    // A paused worker cannot respond to SIGTERM. The UI has to reap it and restore.
    [a start:30];
    waitFor(a, YES);
    REQUIRE(a.childPID > 1 && kill(a.childPID, SIGSTOP) == 0);
    waitFor(a, NO);
    REQUIRE([last[@"message"] isEqual:@"已尝试异常恢复"] && !LDRead(LDPending));
    // A hung UI still has open descriptors, so only a missed heartbeat detects it.
    [a start:30];
    waitFor(a, YES);
    deadline = LDTime() + 9;
    while (LDRead(LDPending) && LDTime() < deadline)
        usleep(50000);
    REQUIRE(!LDRead(LDPending));
    waitFor(a, NO);
    REQUIRE([last[@"message"] isEqual:@"主程序响应超时"]);
    puts("PASS unresponsive worker and missed controller heartbeats");
}
int main(int argc, char **argv) {
    @autoreleasepool {
        if (!LDDataFolder().length)
            return 2;
        if (argc == 4 || argc == 5)
            return LDWorker(@(argv[2]), atoi(argv[3]), !strcmp(argv[1], "--restore-worker"),
                            argc == 5 ? strtod(argv[4], NULL) : 0);
        if (argc == 2 && !strcmp(argv[1], "--parent-test")) {
            LDLink *link = [[LDLink alloc] initWithEvent:^(NSDictionary *e){
            }];
            [link start:30];
            while (link.busy) {
                [link update];
                usleep(20000);
            }
            return 0;
        }
        controlTests();
        unit();
        multiCycle();
        processes();
        return 0;
    }
}
