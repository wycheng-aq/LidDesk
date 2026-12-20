#import "Automation.h"
#define CHECK(expr)                                                                                        \
    do {                                                                                                   \
        if (!(expr)) {                                                                                     \
            NSLog(@"Failed line %d: %s", __LINE__, #expr);                                                 \
            abort();                                                                                       \
        }                                                                                                  \
    } while (0)
int main(void) {
    @autoreleasepool {
        LDTasks *tasks = [LDTasks new];
        NSString *x = @"11111111111111111111111111111111", *y = @"22222222222222222222222222222222";
        NSMutableDictionary *e =
            [@{@"source" : @"codex", @"session" : x, @"turn" : x, @"event" : @"start"} mutableCopy];
        CHECK([tasks observe:e now:1]);
        e[@"session"] = y;
        CHECK([tasks observe:e now:2] && tasks.agentCount == 2);
        e[@"event"] = @"done";
        CHECK([tasks observe:e now:3] && tasks.agentCount == 1);
        CHECK(![tasks observe:e now:4]);
        e[@"session"] = x;
        e[@"child"] = y;
        e[@"event"] = @"childStart";
        CHECK([tasks observe:e now:4]);
        [e removeObjectForKey:@"child"];
        e[@"event"] = @"done";
        CHECK([tasks observe:e now:5] && tasks.agentCount == 1);
        e[@"child"] = y;
        e[@"event"] = @"childEnd";
        CHECK([tasks observe:e now:6] && tasks.agentCount == 0);
        [e removeObjectForKey:@"child"];
        e[@"turn"] = y;
        e[@"event"] = @"start";
        CHECK([tasks observe:e now:7]);
        e[@"turn"] = x;
        e[@"event"] = @"done";
        CHECK(![tasks observe:e now:8] && tasks.agentCount == 1);
        e[@"turn"] = y;
        e[@"event"] = @"wait";
        CHECK([tasks observe:e now:9]);
        [tasks advance:908];
        CHECK(tasks.agentCount == 1);
        [tasks advance:909];
        CHECK(tasks.agentCount == 0 && [tasks.lastTransition isEqual:@"waitLimit"]);
        [tasks clearAgents];
        e[@"source"] = @"claude";
        e[@"event"] = @"start";
        CHECK([tasks observe:e now:10]);
        [tasks advance:1811];
        CHECK(tasks.agentCount == 1 && !tasks.hasFreshWork);
        [tasks advance:2111];
        CHECK(tasks.agentCount == 0 && [tasks.lastTransition isEqual:@"lost"]);
        NSString *one = [tasks acquire:@"run" seconds:3600 now:1];
        NSString *two = [tasks acquire:@"mcp" seconds:80 now:2];
        CHECK(tasks.leaseCount == 2 && [tasks renew:one now:40]);
        [tasks advance:50];
        CHECK(tasks.leaseCount == 1 && ![tasks hasLease:two]);
        [tasks advance:85];
        CHECK(tasks.leaseCount == 0);
        CHECK(![tasks acquire:@"run" seconds:14401 now:3]);
        CHECK(![tasks.publicRows.description containsString:x]);
        CHECK(LDWithinHours(@"23:00-07:00", 0));
        CHECK(!LDWithinHours(@"23:00-07:00", 420));
        CHECK(!LDWithinHours(@"12:00-12:00", 750));
        CHECK(!LDWithinHours(@"7:06-20:21", 439));
        NSMutableDictionary *settings = LDDefaults().mutableCopy;
        [settings addEntriesFromDictionary:@{
            @"acTrigger" : @YES,
            @"remote" : @YES,
            @"network" : @"abc",
            @"app" : @"test",
            @"volume" : @"USB",
            @"hours" : @"00:30-17:00"
        }];
        NSDictionary *context = @{
            @"ac" : @YES,
            @"remote" : @YES,
            @"apps" : @[ @"test" ],
            @"volumes" : @[ @"USB" ],
            @"network" : @"abc",
            @"minute" : @60
        };
        CHECK(LDValidSettings(settings));
        CHECK(LDMatches(settings, context).count == 6);
        CHECK(!LDMatches(settings, @{}).count);
        settings[@"budget"] = @(-1);
        CHECK(!LDValidSettings(settings));
        puts("PASS concurrent conversations, children, old turns, approvals, signal loss, renewal, six "
             "automation triggers");
    }
}
