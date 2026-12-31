#import "Automation.h"
#import <Cocoa/Cocoa.h>
#import <CoreWLAN/CoreWLAN.h>
#include <utmpx.h>

NSDictionary *LDDefaults(void) {
    return @{
        @"mode" : @"desktop",
        @"acOnly" : @NO,
        @"budget" : @0,
        @"minutes" : @0,
        @"idle" : @0,
        @"observe" : @NO,
        @"agents" : @NO,
        @"alert" : @NO,
        @"acTrigger" : @NO,
        @"remote" : @NO,
        @"app" : @"",
        @"network" : @"",
        @"volume" : @"",
        @"hours" : @"",
        @"sound" : @NO,
        @"mute" : @NO,
        @"powerChime" : @NO,
        @"closeShortcut" : @"",
        @"openShortcut" : @"",
        @"history" : @YES
    };
}
static BOOL minutesOfDay(NSString *part, int *minute) {
    if (part.length != 5 || [part characterAtIndex:2] != ':')
        return NO;
    for (int i = 0; i < 5; i++) {
        if (i == 2)
            continue;
        unichar c = [part characterAtIndex:i];
        if (c < '0' || c > '9')
            return NO;
    }
    int h = [part substringToIndex:2].intValue, m = [part substringFromIndex:3].intValue;
    if (h >= 24 || m >= 60)
        return NO;
    *minute = h * 60 + m;
    return YES;
}
static BOOL parseHours(NSString *hours, int *a, int *b) {
    NSArray *parts = [hours componentsSeparatedByString:@"-"];
    return parts.count == 2 && minutesOfDay(parts[0], a) && minutesOfDay(parts[1], b) && *a != *b;
}
BOOL LDWithinHours(NSString *hours, NSInteger minute) {
    int start, end;
    if (!parseHours(hours, &start, &end) || minute < 0 || minute >= 1440)
        return NO;
    return start < end ? (minute >= start && minute < end) : (minute >= start || minute < end);
}
BOOL LDValidSettings(NSDictionary *s) {
    NSDictionary *fallback = LDDefaults();
    if (![s isKindOfClass:NSDictionary.class] || fallback.count != s.count)
        return NO;
    for (NSString *k in fallback) {
        if ([fallback[k] isKindOfClass:NSString.class]) {
            if (![s[k] isKindOfClass:NSString.class] || [s[k] length] > 150 ||
                [s[k] rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound)
                return NO;
        } else {
            if (![s[k] isKindOfClass:NSNumber.class] || [s[k] doubleValue] != [s[k] intValue] ||
                [s[k] intValue] < 0)
                return NO;
            int limit = [k isEqual:@"minutes"] || [k isEqual:@"idle"] ? 1440
                        : [k isEqual:@"budget"]                       ? 70
                                                                      : 1;
            if ([s[k] intValue] > limit)
                return NO;
        }
    }
    int a, b;
    return [@[ @"desktop", @"background", @"open" ] containsObject:s[@"mode"]] &&
           (![s[@"hours"] length] || parseHours(s[@"hours"], &a, &b)) &&
           !([s[@"sound"] boolValue] && [s[@"mute"] boolValue]) && ![s[@"openShortcut"] hasPrefix:@"-"] &&
           ![s[@"closeShortcut"] hasPrefix:@"-"] &&
           (![s[@"agents"] boolValue] || [s[@"observe"] boolValue]);
}
NSDictionary *LDSettings(void) {
    NSDictionary *s = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"settingsV1"];
    if (s && !s[@"powerChime"]) {
        NSMutableDictionary *upgraded = s.mutableCopy;
        upgraded[@"powerChime"] = @NO;
        s = upgraded.copy;
    }
    return LDValidSettings(s) ? s : LDDefaults();
}
// Triggers are a union. AC-only and safety rules are hard constraints, never triggers.
NSArray *LDMatches(NSDictionary *s, NSDictionary *c) {
    NSMutableArray *result = [NSMutableArray array];
    if ([s[@"acTrigger"] boolValue] && [c[@"ac"] boolValue])
        [result addObject:@"ac"];
    if ([s[@"remote"] boolValue] && [c[@"remote"] boolValue])
        [result addObject:@"remote"];
    if ([s[@"app"] length] && [c[@"apps"] containsObject:s[@"app"]])
        [result addObject:@"app"];
    if ([s[@"network"] length] && [c[@"ac"] boolValue] && [c[@"network"] isEqual:s[@"network"]])
        [result addObject:@"network"];
    if ([s[@"volume"] length] && [c[@"volumes"] containsObject:s[@"volume"]])
        [result addObject:@"volume"];
    if ([s[@"hours"] length] && c[@"minute"] && LDWithinHours(s[@"hours"], [c[@"minute"] intValue]))
        [result addObject:@"hours"];
    return result.copy;
}
NSDictionary *LDContext(NSDictionary *settings, NSDictionary *s) {
    NSDateComponents *time =
        [NSCalendar.currentCalendar components:NSCalendarUnitHour | NSCalendarUnitMinute
                                      fromDate:NSDate.date];
    NSMutableDictionary *c =
        [@{@"ac" : s[@"ac"] ?: @NO,
           @"minute" : @(time.hour * 60 + time.minute)} mutableCopy];
#ifndef LD_TEST
    if ([settings[@"app"] length])
        c[@"apps"] = [NSRunningApplication runningApplicationsWithBundleIdentifier:settings[@"app"]].count
                         ? @[ settings[@"app"] ]
                         : @[];
    if ([settings[@"volume"] length]) {
        NSArray *urls = [NSFileManager.defaultManager
            mountedVolumeURLsIncludingResourceValuesForKeys:@[
                NSURLVolumeIsInternalKey, NSURLVolumeIsLocalKey
            ]
                                                    options:NSVolumeEnumerationSkipHiddenVolumes];
        NSMutableArray *volumes = [NSMutableArray array];
        for (NSURL *url in urls) {
            NSNumber *internal, *local;
            if ([url getResourceValue:&internal forKey:NSURLVolumeIsInternalKey error:nil] &&
                [url getResourceValue:&local forKey:NSURLVolumeIsLocalKey error:nil] &&
                [internal isEqual:@NO] && [local isEqual:@YES])
                [volumes addObject:url.lastPathComponent];
        }
        c[@"volumes"] = volumes;
    }
    if ([settings[@"network"] length] && [s[@"ac"] boolValue]) {
        // No scanning or location prompt. Missing permission means no match.
        NSString *ssid = [CWWiFiClient.sharedWiFiClient interface].ssid;
        if (ssid)
            c[@"network"] = ssid;
    }
    if ([settings[@"remote"] boolValue]) {
        setutxent();
        struct utmpx *entry;
        while ((entry = getutxent())) {
            if (entry->ut_type == USER_PROCESS && entry->ut_host[0] &&
                !strncmp(entry->ut_user, NSUserName().UTF8String, sizeof entry->ut_user)) {
                c[@"remote"] = @YES;
                break;
            }
        }
        endutxent();
    }
#endif
    return c.copy;
}
