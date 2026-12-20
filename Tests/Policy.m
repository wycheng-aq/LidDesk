#import "Session.h"
#define REQUIRE(expr)                                                                                      \
    do {                                                                                                   \
        if (!(expr)) {                                                                                     \
            NSLog(@"%d failed %s", __LINE__, #expr);                                                       \
            abort();                                                                                       \
        }                                                                                                  \
    } while (0)
#import "Fake.h"

static LDSession *start(Fake *f, NSString *mode, BOOL ac, int floor, int idle, double now) {
    LDSession *s = [[LDSession alloc] initWithDevice:f token:NSUUID.UUID.UUIDString event:nil];
    s.policy = @{@"mode" : mode, @"acOnly" : @(ac), @"floor" : @(floor), @"idle" : @(idle)};
    [s begin:LDContinuous now:now];
    return s;
}
int main(void) {
    @autoreleasepool {
        int fd = LDClaim();
        REQUIRE(fd >= 0);
        double t = LDTime();
        Fake *f = [Fake new];
        REQUIRE([LDReadiness(f.snapshot, nil)[@"canStart"] boolValue]);
        REQUIRE(![LDReadiness(f.snapshot, @{})[@"canStart"] boolValue]);
        f.s[@"os"] = @27;
        REQUIRE(![LDReadiness(f.snapshot, nil)[@"canStart"] boolValue]);
        REQUIRE(!start(f, @"desktop", NO, 30, 0, t).running && f.calls.count == 0);
        f.s[@"os"] = @26;
        REQUIRE(!start(f, @"unknown", NO, 30, 0, t).running && f.calls.count == 0);
        REQUIRE(!start(f, @"desktop", YES, 30, 0, t).running && f.calls.count == 0);
        REQUIRE(!start(f, @"desktop", NO, 75, 0, t).running && f.calls.count == 0);
        f.s[@"ac"] = @YES;
        LDSession *s = start(f, @"desktop", YES, 30, 0, t);
        REQUIRE(s.running);
        f.s[@"ac"] = @NO;
        [s tick:t + 1];
        REQUIRE(!s.running && !LDRead(LDPending));
        f = [Fake new];
        s = start(f, @"background", NO, 65, 0, t);
        REQUIRE(s.running);
        f.s[@"lid"] = @1;
        [s tick:t + 1];
        REQUIRE(s.running && [f.calls containsObject:@"lock"] && ![f.calls containsObject:@"dim"]);
        f.s[@"active"] = @NO;
        f.s[@"brightness"] = @(-1);
        [s tick:t + 2];
        REQUIRE(s.ready);
        f.s[@"battery"] = @65;
        [s tick:t + 3];
        REQUIRE(!s.running && [s.result[@"message"] isEqual:@"本次电量预算已用完"]);
        REQUIRE(!LDRead(LDPending));
        REQUIRE([[f.calls componentsJoinedByString:@","] isEqual:@"system-only,on,lock,off,release"]);
        f = [Fake new];
        s = start(f, @"background", NO, 30, 0, t);
        f.failLock = YES;
        f.s[@"lid"] = @1;
        [s tick:t + 1];
        [s tick:t + 4];
        REQUIRE(!s.running && [s.result[@"warning"] length] && ![s.result[@"reopenedCleanly"] boolValue]);
        f = [Fake new];
        s = start(f, @"open", NO, 30, 0, t);
        REQUIRE(s.running && ![f.calls containsObject:@"on"]);
        f.s[@"lid"] = @1;
        [s tick:t + 1];
        REQUIRE(!s.running && [[f.calls componentsJoinedByString:@","] isEqual:@"system-only,release"]);
        f = [Fake new];
        s = start(f, @"desktop", NO, 30, 3, t);
        f.s[@"idle"] = @10;
        [s tick:t + 2];
        REQUIRE(s.running);
        [s noteWork:t + 2];
        [s tick:t + 3];
        REQUIRE(s.running);
        [s tick:t + 5];
        REQUIRE(!s.running && !LDRead(LDPending));
        for (int route = 0; route < 4; route++) {
            f = [Fake new];
            f.s[@"audio"] = @"sim-output";
            f.s[@"muted"] = @(route == 1);
            LDSession *audio = [[LDSession alloc] initWithDevice:f token:NSUUID.UUID.UUIDString event:nil];
            audio.policy =
                @{@"mode" : @"desktop",
                  @"acOnly" : @NO,
                  @"floor" : @30,
                  @"idle" : @0,
                  @"mute" : @YES};
            REQUIRE([audio begin:LDContinuous now:LDTime()]);
            double now = LDTime();
            f.s[@"lid"] = @1;
            [audio tick:now + 1];
            [audio tick:now + 2];
            REQUIRE([f.s[@"muted"] boolValue]);
            if (route == 2)
                f.s[@"audio"] = @"new-output";
            if (route == 3) {
                NSDictionary *record = LDRead(LDPending);
                audio = [[LDSession alloc] initWithDevice:f token:record[@"token"] event:nil];
                [audio recover:record];
            } else
                [audio stop:@"test"];
            REQUIRE(!LDRead(LDPending));
            REQUIRE([f.s[@"muted"] boolValue] == (route == 1 || route == 2));
            REQUIRE([f.calls containsObject:@"mute"] == (route != 1));
            REQUIRE([f.calls containsObject:@"unmute"] == (route == 0 || route == 3));
            REQUIRE(([audio.result[@"warning"] length] > 0) == (route == 2));
        }
        puts("PASS mute journal, pre-muted state, route changes, worker recovery");
        puts("PASS background lock, no display changes, open-lid assertion only, AC, battery budget, idle "
             "limit");
    }
}
