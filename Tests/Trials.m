#import "Trial.h"
#import "Cards.h"
#define CHECK(x)                                                                                           \
    do {                                                                                                   \
        if (!(x)) {                                                                                        \
            NSLog(@"Failure %d: %s", __LINE__, #x);                                                        \
            abort();                                                                                       \
        }                                                                                                  \
    } while (0)
static LDTrial *simulate(NSMutableDictionary *snapshot) {
    LDTrial *t = [LDTrial new];
    snapshot[@"lid"] = @0;
    snapshot[@"active"] = @YES;
    snapshot[@"locked"] = @NO;
    snapshot[@"screen"] = @7;
    [t sample:snapshot.copy now:1];
    snapshot[@"lid"] = @1;
    for (int i = 2; i <= 31; i++) {
        [t sample:snapshot.copy now:i];
        CHECK(t.code == nil);
    }
    [t sample:snapshot.copy now:32];
    CHECK(t.code.length == 6 && !t.interrupted);
    return t;
}
int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSMutableDictionary *s =
            [@{@"screen" : @7,
               @"online" : @1,
               @"battery" : @79,
               @"ac" : @NO} mutableCopy];
        LDTrial *trial = simulate(s);
        CHECK(![trial submit:@"x" sample:s.copy now:32.1]);
        CHECK(!trial.accepted && !trial.code);
        [trial sample:s.copy now:32.25];
        CHECK([trial submit:trial.code sample:s.copy now:32.5]);
        CHECK(trial.accepted && !trial.code);
        s[@"lid"] = @0;
        [trial sample:s.copy now:33];
        CHECK([trial.report[@"checks"][@"lock"] isEqual:@"unknown"]);
        s[@"locked"] = @YES;
        [trial sample:s.copy now:34];
        CHECK([trial.report[@"checks"][@"lock"] isEqual:@"pass"]);
        CHECK([trial.report[@"checks"][@"input"] isEqual:@"pass"]);
        CHECK([trial.report[@"checks"][@"release"] isEqual:@"skipped"]);
        CHECK([trial.report[@"seconds"] isEqual:@31]);
        CHECK(argc >= 2);
        CHECK([LDCardPNG(trial.report) writeToFile:@(argv[1]) atomically:YES]);
        for (int mode = 0; mode < 6; mode++) {
            LDTrial *t = simulate(s);
            NSString *code = t.code;
            if (mode == 0)
                s[@"lid"] = @0;
            if (mode == 1)
                s[@"active"] = @NO;
            if (mode == 2)
                s[@"screen"] = @9;
            if (mode == 3)
                s[@"locked"] = @YES;
            if (mode == 4)
                [t interrupt];
            CHECK(![t submit:code sample:s.copy now:mode == 5 ? 44 : 33]);
            CHECK(!t.accepted);
        }
        s[@"ac"] = @(-1);
        LDTrial *unknown = simulate(s);
        s[@"lid"] = @0;
        [unknown sample:s now:33];
        CHECK([unknown.report[@"power"] isEqual:@"unknown"]);
        NSString *uuid = NSUUID.UUID.UUIDString;
        NSDictionary *v = @{@"token" : uuid, @"screen" : @7, @"at" : @199, @"closedSeconds" : @32};
        NSMutableDictionary *last = [@{
            @"token" : uuid,
            @"closed" : @YES,
            @"state" : @"ended",
            @"panel" : @7,
            @"finished" : @200,
            @"duration" : @44,
            @"closedSeconds" : @33,
            @"message" : @"已开盖",
            @"device" : @{@"lid" : @0, @"screen" : @7, @"online" : @1, @"active" : @YES, @"login" : @3},
            @"private" : @"never-public"
        } mutableCopy];
        CHECK(LDVerifiedInput(last, v));
        CHECK(!LDVerifiedInput(last, @{}));
        CHECK(!LDVerifiedInput(@{}, v));
        NSDictionary *card = LDReport(last, v);
        CHECK([card[@"checks"][@"brightness"] isEqual:@"unknown"]);
        CHECK([card[@"checks"][@"release"] isEqual:@"unknown"]);
        CHECK(![card.description containsString:uuid] &&
              ![card.description containsString:@"never-public"]);
        CHECK(![LDReportMarkdown(card) containsString:uuid]);
        for (NSString *key in
             @[ @"token", @"panel", @"duration", @"message", @"closedSeconds", @"finished", @"device" ]) {
            NSMutableDictionary *bad = last.mutableCopy;
            bad[key] = NSNull.null;
            CHECK(!LDVerifiedInput(bad, v));
        }
        puts("PASS supervised test: fresh answer, stale code, timing, monitor interruption, display "
             "change, lock and public export");
    }
}
