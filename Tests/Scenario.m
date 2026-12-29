#import "Link.h"
#define REQUIRE(expr)                                                                                      \
    do {                                                                                                   \
        if (!(expr))                                                                                       \
            abort();                                                                                       \
    } while (0)
#import "Fake.h"
// This fixture only reads commands in the isolated LD_TEST_TMP folder.
@interface Scenario : Fake
@end
@implementation Scenario
- (NSInteger)lid {
    return [LDRead(@"input.json")[@"lid"] intValue];
}
- (NSDictionary *)snapshot {
    NSDictionary *input = LDRead(@"input.json");
    self.s[@"lid"] = @(self.lid);
    for (NSString *key in @[ @"battery", @"batteryC", @"ac", @"acKnown", @"active",
                              @"idle", @"thermal", @"login", @"online" ]) {
        if ([input[key] isKindOfClass:NSNumber.class])
            self.s[key] = input[key];
    }
    NSDictionary *level = LDRead(@"panel.json");
    if (level)
        self.s[@"brightness"] = level[@"brightness"];
    self.s[@"width"] = @1440;
    self.s[@"height"] = @900;
    return [self.s copy];
}
- (BOOL)setBrightness:(double)level display:(CGDirectDisplayID)display {
    if (![super setBrightness:level display:display])
        return NO;
    return LDWrite(@"panel.json", @{@"brightness" : @(level)});
}
@end
LDDevice *LDTestDevice(void) {
    REQUIRE([LDDataFolder().lastPathComponent isEqual:@"lab-data"]);
    return [Scenario new];
}
