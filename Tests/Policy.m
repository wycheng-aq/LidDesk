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
static void testBatteryTemperature(double t) {
    NSDictionary *cool = @{@"Temperature" : @3229};
    NSDictionary *hot = @{@"Temperature" : @4000};
    REQUIRE(LDBatteryCelsius(@3140, nil, nil) == 31.4);
    REQUIRE(LDBatteryCelsius(@4000, @1, @[ cool ]) == 40);
    REQUIRE(LDBatteryCelsius(nil, @1, @[ cool ]) == 32.29);
    REQUIRE(LDBatteryCelsius(nil, nil, nil) < 0);
    REQUIRE(LDBatteryCelsius(nil, @2, @[ cool ]) < 0);
    REQUIRE(LDBatteryCelsius(nil, @YES, @[ cool ]) < 0);
    REQUIRE(LDBatteryCelsius(nil, @1, @[ NSNull.null ]) < 0);
    REQUIRE(LDBatteryCelsius(nil, @1, @[ @{@"VirtualTemperature" : @3000} ]) < 0);
    for (id invalid in @[ @0, @(-1), @YES, @"3100", NSNull.null, @(NAN), @(INFINITY) ]) {
        REQUIRE(LDBatteryCelsius(invalid, @1, @[ cool ]) < 0);
        REQUIRE(LDBatteryCelsius(nil, @1, @[ @{@"Temperature" : invalid} ]) < 0);
    }
    NSArray *mixed = @[ hot, cool ];
    REQUIRE(LDBatteryCelsius(nil, @2, mixed) == 40);
    for (NSArray *packs in @[ mixed, @[ cool, @{} ] ]) {
        Fake *f = [Fake new];
        f.s[@"os"] = @27;
        f.s[@"batteryC"] = @(LDBatteryCelsius(nil, @1, @[ cool ]));
        NSDictionary *audit = LDReadiness(f.snapshot, nil);
        REQUIRE([audit[@"canStart"] boolValue] && [audit[@"checks"][@"supportedOS"] boolValue]);
        REQUIRE(!LDCheckResume(f.snapshot, @1));
        LDSession *s = start(f, @"desktop", NO, 30, 0, t);
        REQUIRE(s.running);
        f.s[@"batteryC"] = @(LDBatteryCelsius(nil, @2, packs));
        [s tick:t + 1];
        REQUIRE(!s.running && !LDRead(LDPending) && [f.calls containsObject:@"off"]);
        REQUIRE([s.result[@"message"] isEqual:@"电池温度达到 40°C 或读数异常"]);
        REQUIRE(![LDReadiness(f.snapshot, nil)[@"canStart"] boolValue]);
        REQUIRE(LDCheckResume(f.snapshot, @1));
    }
    puts("PASS macOS 27 readiness, direct and pack temperatures, missing data and 40 C cutoff");
}
static void testPowerChime(double t) {
    for (NSString *test in @[ @"desktop", @"background", @"open", @"mute", @"disabled", @"optOut",
                               @"pauseFailed", @"restoreFailed", @"crash", @"userChange", @"hot" ]) {
        Fake *f = [Fake new];
        f.s[@"acKnown"] = @YES;
        f.s[@"ac"] = @YES;
        BOOL background = [test isEqual:@"background"];
        BOOL open = [test isEqual:@"open"];
        BOOL mute = [test isEqual:@"mute"];
        BOOL optIn = ![test isEqual:@"optOut"];
        f.s[@"audio"] = @"sim-output";
        f.chimeSetting = [test isEqual:@"disabled"] ? @"disabled" : background ? @"enabled" : @"unset";
        NSString *before = f.chimeSetting;
        f.failPauseChime = [test isEqual:@"pauseFailed"];
        f.failRestoreChime = [test isEqual:@"restoreFailed"];
        LDSession *s = [[LDSession alloc] initWithDevice:f token:NSUUID.UUID.UUIDString event:nil];
        s.policy = @{@"mode" : open || background ? test : @"desktop", @"mute" : @(mute),
                     @"acOnly" : @NO, @"floor" : @30, @"idle" : @0, @"powerChime" : @(optIn)};
        REQUIRE([s begin:60 now:t]);
        [s tick:t + 3.1];
        REQUIRE(![f.calls containsObject:@"pauseChime"]);
        REQUIRE([[NSCountedSet setWithArray:f.calls] countForObject:@"on"] == (open ? 0 : optIn ? 2 : 1));
        f.s[@"lid"] = @1;
        [s tick:t + 4];
        if (open || f.failPauseChime) {
            REQUIRE(!s.running && !LDRead(LDPending) && [f.chimeSetting isEqual:before]);
            REQUIRE([f.calls containsObject:@"restoreChime"] == f.failPauseChime);
            continue;
        }
        [s tick:t + 5];
        BOOL owns = optIn && ![before isEqual:@"disabled"];
        REQUIRE(s.ready && [f.calls containsObject:@"pauseChime"] == owns);
        REQUIRE(![f.calls containsObject:@"chime"]);
        // Unplug, bounce on AC, lose the sensor briefly, then settle on AC.
        f.s[@"ac"] = @NO;
        [s tick:t + 5.3];
        f.s[@"ac"] = @YES;
        [s tick:t + 5.6];
        f.s[@"acKnown"] = @NO;
        [s tick:t + 6.1];
        f.s[@"acKnown"] = @YES;
        f.s[@"ac"] = @NO;
        [s tick:t + 6.4];
        f.s[@"ac"] = @YES;
        [s tick:t + 6.7];
        [s tick:t + 6.9];
        REQUIRE(![f.calls containsObject:@"chime"]);
        if ([test isEqual:@"hot"]) {
            f.s[@"thermal"] = @2;
            [s tick:t + 7.2];
            REQUIRE(!s.running && ![f.calls containsObject:@"chime"] && !LDRead(LDPending));
            REQUIRE([f.chimeSetting isEqual:before]);
            continue;
        }
        [s tick:t + 7.2];
        f.s[@"ac"] = @NO;
        [s tick:t + 7.3];
        f.s[@"ac"] = @YES;
        [s tick:t + 7.4];
        [s tick:t + 7.9];
        [s tick:t + 9.5];
        REQUIRE(s.ready && s.running && s.closed);
        REQUIRE([[NSCountedSet setWithArray:f.calls] countForObject:@"chime"] == (owns && !mute ? 1 : 0));
        if ([test isEqual:@"userChange"])
            f.chimeSetting = before = @"enabled";
        if (![test isEqual:@"crash"]) {
            f.s[@"lid"] = @0;
            [s tick:t + 10];
            REQUIRE(!s.running && !!LDRead(LDPending) == f.failRestoreChime);
        }
        if (LDRead(LDPending)) {
            NSDictionary *record = LDRead(LDPending);
            REQUIRE([record[@"chimeOriginal"] isEqual:before]);
            f.failRestoreChime = NO;
            s = [[LDSession alloc] initWithDevice:f token:record[@"token"] event:nil];
            [s recover:record];
        }
        REQUIRE([f.chimeSetting isEqual:before] && !LDRead(LDPending));
        REQUIRE([f.calls containsObject:@"restoreChime"] == owns);
    }
    puts("PASS PowerChime opt-in, AC debounce, mute, safety, restoration and worker recovery");
}
static void powerTransitions(double t) {
    for (NSNumber *initial in @[ @NO, @YES ]) {
        Fake *f = [Fake new];
        f.s[@"acKnown"] = @YES;
        f.s[@"ac"] = initial;
        LDSession *s = start(f, @"desktop", NO, 30, 0, t);
        NSString *token = LDRead(LDPending)[@"token"];
        f.s[@"lid"] = @1;
        [s tick:t + 1];
        [s tick:t + 2];
        REQUIRE(s.ready);
        f.s[@"ac"] = @(!initial.boolValue);
        [s tick:t + 4];
        // A delayed powerd write can put the same, still-dark panel to sleep.
        f.s[@"active"] = @NO;
        [s tick:t + 5.5];
        REQUIRE(s.running && !s.ready && s.closed);
        f.s[@"active"] = @YES;
        [s tick:t + 5.75];
        REQUIRE(s.ready && [LDRead(LDPending)[@"token"] isEqual:token]);
        [s tick:t + 6.5];
        REQUIRE(s.ready && [f.s[@"brightness"] isEqual:@0]);
        // The power profile may raise brightness on every switch. A
        // successfully darkened panel is not a consecutive dimming failure.
        for (int i = 0; i < 5; i++) {
            f.s[@"ac"] = @(![f.s[@"ac"] boolValue]);
            f.s[@"brightness"] = @0.2;
            [s tick:t + 8 + i];
            [s tick:t + 8.25 + i];
            REQUIRE(s.running && s.ready && [f.s[@"brightness"] isEqual:@0]);
        }
        // Repeated flips cannot grant unlimited attempts without a black sample.
        for (int i = 0; i < 4; i++) {
            f.s[@"ac"] = @(![f.s[@"ac"] boolValue]);
            f.s[@"brightness"] = @0.2;
            [s tick:t + 14 + i];
        }
        REQUIRE(!s.running && [s.result[@"message"] isEqual:@"内屏无法保持黑屏"]);
        REQUIRE([s.result[@"facts"][@"power"] isEqual:@"mixed"] && !LDRead(LDPending));
    }
    for (NSString *mode in @[ @"desktop", @"background", @"open" ]) {
        Fake *f = [Fake new];
        f.s[@"acKnown"] = @YES;
        f.s[@"ac"] = @NO;
        LDSession *s = start(f, mode, NO, 30, 0, t);
        for (int i = 1; i <= 4; i++) {
            f.s[@"ac"] = @(i % 2);
            [s tick:t + i];
            REQUIRE(s.running && !s.closed);
        }
        [s tick:t + 6.5];
        [s tick:t + 8];
        [s stop:@"test"];
        NSCountedSet *calls = [NSCountedSet setWithArray:f.calls];
        BOOL open = [mode isEqual:@"open"];
        // Initial write, four edges and one coalesced refresh.
        REQUIRE([calls countForObject:@"on"] == (open ? 0 : 6));
        REQUIRE([calls countForObject:@"off"] == (open ? 0 : 1));
        REQUIRE([calls countForObject:@"release"] == 1 && ![calls containsObject:@"dim"]);
        REQUIRE(!LDRead(LDPending));
    }
    // Timed sessions also pause for confirmed sleep. Manual stop, stale
    // power events, bad sensors and a failed lock must never authorize resume.
    for (NSString *test in @[ @"sleep", @"thermal", @"battery", @"panel", @"lock", @"manual",
                               @"external", @"stale", @"refreshDenied" ]) {
        Fake *f = [Fake new];
        f.s[@"acKnown"] = @YES;
        f.s[@"ac"] = @YES;
        LDSession *s = [[LDSession alloc] initWithDevice:f token:NSUUID.UUID.UUIDString event:nil];
        REQUIRE([s begin:30 now:t]);
        f.s[@"lid"] = @1;
        [s tick:t + 1];
        [s tick:t + 2];
        f.s[@"ac"] = @NO;
        f.failOn = [test isEqual:@"refreshDenied"];
        [s tick:t + 3];
        REQUIRE(f.failOn ? !s.running : s.ready);
        f.s[@"active"] = @NO;
        if ([test isEqual:@"thermal"])
            f.s[@"thermal"] = @2;
        if ([test isEqual:@"battery"])
            f.s[@"battery"] = @30;
        if ([test isEqual:@"panel"])
            f.s[@"screen"] = @2;
        if ([test isEqual:@"lock"])
            f.failLock = YES;
        if ([test isEqual:@"manual"])
            [s stop:@"手动结束"];
        if ([test isEqual:@"external"])
            f.s[@"online"] = @2;
        [s tick:t + ([test isEqual:@"stale"] ? 7 : 4) willSleep:YES];
        REQUIRE(!s.running && [s.result[@"pausedForLock"] boolValue] == [test isEqual:@"sleep"]);
        REQUIRE(!LDRead(LDPending) && ![LDRead(@"mock.json")[@"override"] boolValue]);
    }
    puts("PASS forced sleep, lock failure, power window, manual stop and safety limits");
    puts("PASS AC attach/detach, delayed panel recovery, repeated edges and open-only isolation");
}
int main(void) {
    @autoreleasepool {
        int fd = LDClaim();
        REQUIRE(fd >= 0);
        double t = LDTime();
        testBatteryTemperature(t);
        testPowerChime(t);
        powerTransitions(t);
        Fake *f = [Fake new];
        REQUIRE([LDReadiness(f.snapshot, nil)[@"canStart"] boolValue]);
        REQUIRE(![LDReadiness(f.snapshot, @{})[@"canStart"] boolValue]);
        f.s[@"os"] = @28;
        REQUIRE(![LDReadiness(f.snapshot, nil)[@"canStart"] boolValue]);
        REQUIRE(!start(f, @"desktop", NO, 30, 0, t).running && f.calls.count == 0);
        f.s[@"os"] = @26;
        REQUIRE(!start(f, @"unknown", NO, 30, 0, t).running && f.calls.count == 0);
        REQUIRE(!start(f, @"desktop", YES, 30, 0, t).running && f.calls.count == 0);
        REQUIRE(!start(f, @"desktop", NO, 75, 0, t).running && f.calls.count == 0);
        f.s[@"acKnown"] = @YES;
        f.s[@"ac"] = @YES;
        LDSession *s = start(f, @"desktop", YES, 30, 0, t);
        REQUIRE(s.running);
        f.s[@"ac"] = @NO;
        [s tick:t + 1];
        REQUIRE(!s.running && !LDRead(LDPending) && [s.result[@"message"] isEqual:@"本次会话仅限接电"]);
        REQUIRE([[f.calls componentsJoinedByString:@","] isEqual:@"assert,on,off,release"]);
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
