#import "Automation.h"
#ifndef LD_TEST
#error Only use virtual time with a simulated link and fake device.
#endif
#define REQUIRE(...)                                                                                       \
    do {                                                                                                   \
        if (!(__VA_ARGS__)) {                                                                              \
            NSLog(@"Line %d: %s", __LINE__, #__VA_ARGS__);                                                 \
            abort();                                                                                       \
        }                                                                                                  \
    } while (0)
#import "Fake.h"

LDDevice *LDTestDevice(void) { return [Fake new]; }
@interface Clocked : LDCoordinator
@property double time;
@end
@implementation Clocked
- (double)now {
    return self.time;
}
@end

@interface MockLink : LDLink
@property int starts;
@property char reason;
@property BOOL active;
@property NSDictionary *policy;
@end
@implementation MockLink
- (BOOL)busy {
    return self.active;
}
- (BOOL)stopping {
    return self.reason != 0;
}
- (void)startTimed:(int)duration device:(LDDevice *)device policy:(NSDictionary *)policy {
    REQUIRE(!self.active);
    self.policy = policy;
    self.active = YES;
    self.starts++;
    self.reason = 0;
}
- (void)stop {
    [self stopWithReason:'Q'];
}
- (void)stopWithReason:(char)reason {
    REQUIRE(self.active);
    if (!self.reason)
        self.reason = reason;
}
@end
static void advance(Clocked *model, double seconds) {
    model.time += seconds;
    [model tick];
}
static void arm(Clocked *model, Fake *f) {
    [model record:@{@"state" : @"armed", @"device" : f.snapshot, @"sampleTime" : @(model.time)}];
    REQUIRE([model.status[@"ready"] boolValue]);
}
static void finish(Clocked *model, MockLink *link, NSString *message) {
    link.active = NO;
    [model record:@{
        @"state" : @"ended",
        @"message" : message ?: LDStopReason(link.reason),
        @"pending" : @NO
    }];
    link.reason = 0;
    REQUIRE(![model.status[@"on"] boolValue]);
}
static NSString *key(int i) { return [NSString stringWithFormat:@"%032x", i]; }
static BOOL event(Clocked *model, int kind, NSString *name, int id, int turn, int child) {
    NSMutableDictionary *e = [@{
        @"op" : @"observe",
        @"source" : kind ? @"claude" : @"codex",
        @"event" : name,
        @"session" : key(id),
        @"turn" : key(turn)
    } mutableCopy];
    if (child)
        e[@"child"] = key(child);
    return [[model command:e][@"ok"] boolValue];
}
// Ten kinds of synthetic traces for each adapter, each with five timing variants.
static void replay(int kind, int scenario, int variant) {
    Fake *f = [Fake new];
    MockLink *link = [MockLink new];
    Clocked *model = [[Clocked alloc] initWithLink:link device:f];
    model.time = 100;
    NSMutableDictionary *settings = LDDefaults().mutableCopy;
    [settings addEntriesFromDictionary:@{@"observe" : @YES, @"agents" : @YES, @"history" : @NO}];
    REQUIRE([model configure:settings]);
    REQUIRE([model setRulesEnabled:YES] && !link.busy);
    int x = 100 * kind + scenario * 5 + variant + 1, y = x + 120;
    REQUIRE(event(model, kind, @"start", x, 1, 0));
    REQUIRE(link.busy && model.following && model.automatic && link.starts == 1);
    arm(model, f);
    advance(model, 1 + variant);
    REQUIRE(!link.stopping);
    char reason = 'T';
    switch (scenario) {
    case 0:
        REQUIRE(event(model, kind, @"start", y, 1, 0));
        REQUIRE(event(model, kind, @"done", x, 1, 0));
        advance(model, 130);
        REQUIRE(model.tasks.agentCount == 1 && !link.stopping);
        REQUIRE(event(model, kind, @"done", y, 1, 0));
        break;
    case 1:
        REQUIRE(event(model, kind, @"childStart", x, 1, y));
        REQUIRE(event(model, kind, @"childStart", x, 1, y));
        REQUIRE(event(model, kind, @"done", x, 1, 0));
        advance(model, 150);
        REQUIRE(!link.stopping && model.tasks.agentCount == 1);
        REQUIRE(event(model, kind, @"childEnd", x, 1, y));
        REQUIRE(!event(model, kind, @"childEnd", x, 1, y));
        break;
    case 2:
        REQUIRE(event(model, kind, @"wait", x, 1, 0));
        advance(model, 899);
        REQUIRE(!link.stopping && model.tasks.agentCount == 1);
        advance(model, 1);
        reason = 'W';
        break;
    case 3:
        advance(model, 1800);
        REQUIRE(!link.stopping && [model.tasks.publicRows.firstObject[@"state"] isEqual:@"unknown"]);
        advance(model, 299);
        REQUIRE(!link.stopping);
        advance(model, 1);
        reason = 'U';
        break;
    case 4:
        REQUIRE(event(model, kind, @"failed", x, 1, 0));
        REQUIRE([model.tasks.publicRows.firstObject[@"state"] isEqual:@"failed"]);
        break;
    case 5:
        REQUIRE(event(model, kind, @"done", x, 1, 0));
        REQUIRE(model.pendingRelease == 120);
        advance(model, 114 + variant);
        REQUIRE(event(model, kind, @"start", x, 2, 0));
        REQUIRE(model.pendingRelease == -1 && !event(model, kind, @"done", x, 1, 0));
        advance(model, 120);
        REQUIRE(!link.stopping && model.tasks.agentCount == 1);
        REQUIRE(event(model, kind, @"cancel", x, 2, 0));
        break;
    case 6:
        REQUIRE(event(model, kind, @"childStart", x, 1, y));
        REQUIRE(event(model, kind, @"start", x, 2, 0));
        REQUIRE(event(model, kind, @"done", x, 2, 0));
        REQUIRE(model.tasks.agentCount == 1);
        REQUIRE(event(model, kind, @"childEnd", x, 1, y));
        break;
    case 7:
        REQUIRE(event(model, kind, @"wait", x, 1, 0));
        advance(model, 100);
        REQUIRE(event(model, kind, @"busy", x, 1, 0));
        advance(model, 850);
        REQUIRE(!link.stopping && model.tasks.agentCount == 1);
        REQUIRE(event(model, kind, @"done", x, 1, 0));
        break;
    case 8:
        [model cancel];
        REQUIRE(!model.automatic && link.reason == 'Q');
        finish(model, link, nil);
        REQUIRE(event(model, kind, @"busy", x, 1, 0));
        advance(model, 360);
        REQUIRE(!link.busy && link.starts == 1);
        return;
    case 9:
        finish(model, link, @"电池温度达到 40°C 或读数异常");
        REQUIRE(!model.automatic);
        REQUIRE(event(model, kind, @"start", y, 2, 0));
        advance(model, 120);
        REQUIRE(!link.busy && link.starts == 1);
        return;
    }
    if (reason == 'T') {
        REQUIRE(model.pendingRelease == 120 && !link.stopping && model.tasks.agentCount == 0);
        advance(model, 119);
        REQUIRE(!link.stopping);
        advance(model, 1);
    }
    REQUIRE(link.reason == reason && link.starts == 1);
    finish(model, link, nil);
    REQUIRE(model.automatic == (reason == 'T'));
    advance(model, 180);
    REQUIRE(link.starts == 1 && !link.busy);
}
static void settingsAndSafety(void) {
    Fake *f = [Fake new];
    MockLink *link = [MockLink new];
    Clocked *model = [[Clocked alloc] initWithLink:link device:f];
    model.time = 50;
    NSMutableDictionary *s = LDDefaults().mutableCopy;
    REQUIRE([model configure:s]);
    REQUIRE(![model setRulesEnabled:YES]);
    s[@"acTrigger"] = @YES;
    s[@"budget"] = @10;
    f.s[@"ac"] = @NO;
    REQUIRE([model configure:s]);
    REQUIRE([model setRulesEnabled:YES] && !link.busy);
    // A match can first be observed during lock. Never start while locked,
    // and never consume that match before the user has returned.
    f.s[@"login"] = @(LDLocked);
    f.s[@"ac"] = @YES;
    advance(model, 2);
    REQUIRE(!link.busy && model.automatic);
    f.s[@"login"] = @(LDUnlocked);
    advance(model, 2);
    REQUIRE(link.busy && [link.policy[@"floor"] intValue] == 65);
    arm(model, f);
    f.s[@"batteryC"] = @42;
    REQUIRE(![model.status[@"ready"] boolValue]);
    f.s[@"batteryC"] = @30;
    advance(model, 4);
    REQUIRE(![model.status[@"ready"] boolValue]);
    arm(model, f);
    f.s[@"ac"] = @NO;
    advance(model, 1);
    REQUIRE(link.reason == 'A');
    // A match that comes back during cleanup gets re-evaluated only after release.
    f.s[@"ac"] = @YES;
    advance(model, 1);
    REQUIRE(link.starts == 1);
    finish(model, link, nil);
    REQUIRE(model.automatic);
    advance(model, 1);
    REQUIRE(link.starts == 2);
    arm(model, f);
    [model cancel];
    finish(model, link, nil);
    REQUIRE(!model.automatic);
    f.s[@"ac"] = @NO;
    advance(model, 1);
    f.s[@"ac"] = @YES;
    advance(model, 1);
    REQUIRE(!link.busy && link.starts == 2);
    REQUIRE(model.history.count);
    REQUIRE(LDWrite(
        @"timeline.json", @{
            @"events" : @[
                @{
                    @"source" : @"manual",
                    @"event" : @"ended",
                    @"reason" : @"sensitive",
                    @"battery" : @55,
                    @"time" : @1234
                },
                @{
                    @"source" : @"manual",
                    @"event" : @"ended",
                    @"reason" : @"timer",
                    @"battery" : @55,
                    @"time" : @1234
                }
            ]
        }));
    Clocked *reloaded = [[Clocked alloc] initWithLink:link device:f];
    REQUIRE(reloaded.history.count == 1 && [reloaded.history.firstObject[@"reason"] isEqual:@"timer"]);
    f.s[@"ac"] = @NO;
    REQUIRE([model setRulesEnabled:YES]);
    f.s[@"ac"] = @YES;
    f.s[@"batteryC"] = @42;
    advance(model, 2);
    REQUIRE(!model.automatic && !link.busy);
    f.s[@"batteryC"] = @32;
    advance(model, 2);
    REQUIRE(!link.busy && link.starts == 2);
    s[@"history"] = @NO;
    REQUIRE([model configure:s]);
    REQUIRE(!model.history.count && !LDRead(@"timeline.json"));
    REQUIRE(![[model command:@{
        @"op" : @"acquire",
        @"source" : @"cli",
        @"seconds" : @1.5
    }][@"ok"] boolValue]);
    REQUIRE([[model command:@{@"op" : @"start"}][@"ok"] boolValue]);
    arm(model, f);
    REQUIRE([model.owner isEqual:@"manual"] && !model.automatic);
    advance(model, 86401);
    REQUIRE(link.busy && !link.stopping && !model.history.count);
    [model cancel];
}
int main(void) {
    @autoreleasepool {
        REQUIRE(LDClaim() >= 0);
        for (int kind = 0; kind < 2; kind++)
            for (int scenario = 0; scenario < 10; scenario++)
                for (int timing = 0; timing < 5; timing++)
                    @autoreleasepool {
                        replay(kind, scenario, timing);
                    }
        settingsAndSafety();
        puts("PASS 100 synthetic traces, two sources, late child exits, grace, lost signals, manual stop, "
             "AC, privacy");
    }
}
