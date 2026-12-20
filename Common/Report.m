#import "Report.h"
#import <sys/sysctl.h>

NSString *LDModel(void) {
    char model[128] = {0};
    size_t n = sizeof(model);
    return sysctlbyname("hw.model", model, &n, NULL, 0) == 0 ? @(model) : @"unknown";
}
NSString *LDSystemVersion(void) {
    NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
    return [NSString stringWithFormat:@"%ld.%ld.%ld", v.majorVersion, v.minorVersion, v.patchVersion];
}
NSString *LDVersion(void) {
    return [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"dev";
}
NSArray<NSString *> *LDReportKeys(void) {
    return @[ @"samples", @"display", @"input", @"lock", @"brightness", @"release" ];
}
static BOOL numeric(id value) {
    return [value isKindOfClass:NSNumber.class] && isfinite([value doubleValue]);
}
static BOOL secondsValue(id value) {
    return numeric(value) && [value doubleValue] >= 0 && [value doubleValue] <= INT_MAX &&
           floor([value doubleValue]) == [value doubleValue];
}
static NSDictionary *dict(id obj) { return [obj isKindOfClass:NSDictionary.class] ? obj : @{}; }
static NSString *safeString(id s) {
    if (![s isKindOfClass:NSString.class] || ![s length] || [s length] > 32)
        return @"unknown";
    NSCharacterSet *allowed =
        [NSCharacterSet characterSetWithCharactersInString:
                            @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789,.-"];
    return [s rangeOfCharacterFromSet:allowed.invertedSet].location == NSNotFound ? s : @"unknown";
}
NSDictionary *LDPublicCard(NSString *tool, NSDictionary *facts, NSDictionary *checks) {
    NSMutableDictionary *observations = [NSMutableDictionary dictionary];
    for (NSString *k in LDReportKeys()) {
        NSString *result = checks[k];
        observations[k] =
            [@[ @"pass", @"failed", @"unknown", @"skipped" ] containsObject:result] ? result : @"unknown";
    }
    id drop = facts[@"drop"];
    id elapsed = facts[@"closedSeconds"];
    return @{
        @"schema" : @1,
        @"tool" : [tool isEqual:@"LidDesk Check"] ? tool : @"LidDesk",
        @"version" : safeString(facts[@"version"]),
        @"model" : safeString(facts[@"model"]),
        @"macOS" : safeString(facts[@"macOS"]),
        @"seconds" : secondsValue(elapsed) ? elapsed : @0,
        @"power" : [@[ @"battery", @"ac", @"mixed" ] containsObject:facts[@"power"]] ? facts[@"power"]
                                                                                     : @"unknown",
        @"batteryDrop" : numeric(drop) && fabs([drop doubleValue]) <= 100 ? drop : NSNull.null,
        @"checks" : observations
    };
}
static BOOL record(id last) {
    return [last isKindOfClass:NSDictionary.class] && [last[@"state"] isEqual:@"ended"] &&
           [last[@"closed"] isEqual:@YES] && [last[@"token"] isKindOfClass:NSString.class] &&
           [[NSUUID alloc] initWithUUIDString:last[@"token"]] && secondsValue(last[@"closedSeconds"]) &&
           secondsValue(last[@"duration"]) && numeric(last[@"finished"]) &&
           [last[@"closedSeconds"] doubleValue] <= [last[@"duration"] doubleValue];
}
BOOL LDVerifiedInput(NSDictionary *last, NSDictionary *verification) {
    if (!record(last) || ![verification isKindOfClass:NSDictionary.class] ||
        ![last[@"token"] isEqual:verification[@"token"]] || !numeric(verification[@"at"]) ||
        !secondsValue(verification[@"closedSeconds"]) || ![last[@"message"] isEqual:@"已开盖"])
        return NO;
    double t = [verification[@"at"] doubleValue], end = [last[@"finished"] doubleValue];
    NSInteger elapsed = [verification[@"closedSeconds"] integerValue];
    NSDictionary *device = dict(last[@"device"]);
    return elapsed >= 30 && elapsed <= [last[@"closedSeconds"] integerValue] &&
           t >= end - [last[@"closedSeconds"] doubleValue] - 1 && t <= end && numeric(device[@"screen"]) &&
           [device[@"screen"] intValue] > 0 && [device[@"screen"] isEqual:verification[@"screen"]] &&
           [device[@"screen"] isEqual:last[@"panel"]] && [device[@"lid"] isEqual:@0] &&
           [device[@"active"] isEqual:@YES] && [device[@"online"] isEqual:@1];
}
NSDictionary *LDReport(NSDictionary *last, NSDictionary *verification) {
    if (!record(last))
        return nil;
    NSDictionary *after = dict(last[@"device"]);
    NSDictionary *facts = dict(last[@"facts"]);
    BOOL matched = [last[@"token"] isEqual:dict(verification)[@"token"]];
    NSString *input = !matched ? @"skipped" : LDVerifiedInput(last, verification) ? @"pass" : @"failed";
    NSString *lock = [last[@"lockConfirmed"] isEqual:@YES] && [after[@"login"] isEqual:@3] ? @"pass"
                     : numeric(last[@"lockConfirmed"])                                     ? @"failed"
                                                                                           : @"unknown";
    NSString *light = !numeric(facts[@"lightOK"])              ? @"unknown"
                      : ![facts[@"changedLight"] isEqual:@YES] ? @"skipped"
                      : [facts[@"lightOK"] isEqual:@YES] && numeric(after[@"brightness"]) &&
                              [after[@"brightness"] doubleValue] > 0
                          ? @"pass"
                          : @"failed";
    NSString *release =
        numeric(last[@"clearCode"]) && numeric(last[@"pending"])
            ? ([last[@"clearCode"] isEqual:@0] && [last[@"pending"] isEqual:@NO] ? @"pass" : @"failed")
            : @"unknown";
    NSMutableDictionary *f = [facts mutableCopy];
    f[@"closedSeconds"] = last[@"closedSeconds"];
    return LDPublicCard(@"LidDesk", f, @{
        @"input" : input,
        @"lock" : lock,
        @"brightness" : light,
        @"release" : release,
        @"samples" : facts[@"samples"] ?: @"unknown",
        @"display" : facts[@"display"] ?: @"unknown"
    });
}
NSString *LDReportMarkdown(NSDictionary *report) {
    if (!report)
        return @"";
    NSMutableString *s = [NSMutableString
        stringWithFormat:@"### %@ %@ · %@ · macOS %@\n\n%@ s · %@", report[@"tool"], report[@"version"],
                         report[@"model"], report[@"macOS"], report[@"seconds"], report[@"power"]];
    if (numeric(report[@"batteryDrop"]))
        [s appendFormat:@" · Battery drop %@ pp", report[@"batteryDrop"]];
    [s appendString:@"\n\n| Observation | Result |\n| --- | --- |\n"];
    NSArray *names = @[
        @"Sampling continuity", @"Display sampled active", @"New code accepted", @"Lock observed",
        @"Brightness restoration", @"Lid control released"
    ];
    NSUInteger i = 0;
    for (NSString *k in LDReportKeys())
        [s appendFormat:@"| %@ | %@ |\n", names[i++], report[@"checks"][k]];
    [s appendString:
            @"\nOne local trial. No verification of screenshot origin, actor or actual system sleep.\n\n"
            @"[LidDesk](https://github.com/wycheng-aq/LidDesk) · "
            @"[wycheng](https://github.com/wycheng-aq)\n"];
    return s;
}
