#pragma once
#import <Foundation/Foundation.h>
#include <libproc.h>

// Only handle requests originating from the installed widget inside our
// containing bundle. PID/path checks limit accidental cross-talk between
// copies. They do not authenticate other software running as this user.
static inline NSArray<NSString *> *LDParseControlRequest(id value, NSString *expected, double now) {
    if (![value isKindOfClass:NSString.class] || [value length] > 100 || !expected.length)
        return nil;
    NSArray<NSString *> *parts = [value componentsSeparatedByString:@"/"];
    if (parts.count != 4 || (![parts[1] isEqual:@"0"] && ![parts[1] isEqual:@"1"]) ||
        ![[NSUUID alloc] initWithUUIDString:parts[2]])
        return nil;
    pid_t pid = parts[0].intValue;
    long long issued = parts[3].longLongValue;
    if (pid < 2 || ![@(pid).stringValue isEqual:parts[0]] || ![@(issued).stringValue isEqual:parts[3]] ||
        issued <= 0 || now < issued || now - issued > 5)
        return nil;
    char executable[PROC_PIDPATHINFO_MAXSIZE] = {0};
    if (proc_pidpath(pid, executable, sizeof executable) <= 0 ||
        ![@(executable).stringByResolvingSymlinksInPath isEqual:expected.stringByResolvingSymlinksInPath])
        return nil;
    return parts;
}

// Consume a UUID even if the current state already matches. Replaying a
// delayed delivery after a different, newer request must not reverse it.
static inline BOOL LDShouldApply(NSMutableOrderedSet<NSString *> *handled, NSString *ticket,
                                 NSNumber *desired, BOOL busy) {
    if ([handled containsObject:ticket])
        return NO;
    [handled addObject:ticket];
    if (handled.count > 64)
        [handled removeObjectAtIndex:0];
    return !desired || desired.boolValue != busy;
}
