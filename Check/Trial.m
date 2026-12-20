#import "Trial.h"
#import "Report.h"

@implementation LDTrial {
    double closedAt, previous, reopenedAt;
    NSDictionary *first, *onClose;
    BOOL hasSample, missed, online, powerChanged, powerUnknown;
}
- (void)interrupt {
    if (_closed) {
        _interrupted = YES;
        _code = nil;
    }
    missed = YES;
}
- (void)sample:(NSDictionary *)s now:(double)now {
    BOOL gap = hasSample && (now < previous || now - previous > 3);
    previous = now;
    hasSample = YES;
    if (![s[@"lid"] isEqual:@0] && ![s[@"lid"] isEqual:@1]) {
        [self interrupt];
        return;
    }
    if ([s[@"lid"] isEqual:@0]) {
        if (_closed) {
            if (gap)
                [self interrupt];
            _elapsed = MAX(0, (NSInteger)(now - closedAt));
            _closed = NO;
            _code = nil;
            reopenedAt = now;
            [self finish:s];
        } else if (onClose && now >= reopenedAt && now - reopenedAt <= 3 && [s[@"locked"] isEqual:@YES] &&
                   ![_report[@"checks"][@"lock"] isEqual:@"pass"]) {
            [self finish:s];
        }
        first = s;
        missed = NO;
        return;
    }
    if (!_closed) {
        _closed = YES;
        closedAt = now;
        _code = nil;
        _accepted = powerChanged = powerUnknown = NO;
        _interrupted = !first || gap || missed || ![first[@"online"] isEqual:@1] ||
                       ![first[@"active"] isEqual:@YES] || ![first[@"locked"] isEqual:@NO];
        online = YES;
        onClose = s;
    }
    if (gap || ![s[@"screen"] isEqual:first[@"screen"]] || [s[@"screen"] intValue] <= 0 ||
        ![s[@"online"] isEqual:@1])
        [self interrupt];
    BOOL ready = [s[@"active"] isEqual:@YES] && [s[@"locked"] isEqual:@NO];
    if (!ready) {
        online = NO;
        _code = nil;
    }
    if (![s[@"ac"] isEqual:@0] && ![s[@"ac"] isEqual:@1])
        powerUnknown = YES;
    if (![s[@"ac"] isEqual:onClose[@"ac"]])
        powerChanged = YES;
    _elapsed = MAX(0, (NSInteger)(now - closedAt));
    if (!_interrupted && ready && !_accepted && _elapsed >= 30 && !_code)
        _code = [NSString stringWithFormat:@"%06u", arc4random_uniform(1000000)];
}
- (BOOL)submit:(NSString *)answer sample:(NSDictionary *)s now:(double)now {
    NSString *previousCode = _code;
    [self sample:s now:now];
    if (!_closed || _interrupted || !previousCode || ![_code isEqual:previousCode])
        return NO;
    BOOL match = [_code isEqual:answer];
    _code = nil;
    if (match)
        _accepted = YES;
    return match;
}
- (void)finish:(NSDictionary *)s {
    BOOL battery = [s[@"battery"] intValue] > 0 && [s[@"battery"] intValue] <= 100 &&
                   [onClose[@"battery"] intValue] > 0 && [onClose[@"battery"] intValue] <= 100;
    if (![s[@"ac"] isEqual:@0] && ![s[@"ac"] isEqual:@1])
        powerUnknown = YES;
    BOOL changed = powerChanged || ![onClose[@"ac"] isEqual:s[@"ac"]];
    NSDictionary *f = @{
        @"model" : LDModel(),
        @"macOS" : LDSystemVersion(),
        @"version" : LDVersion(),
        @"power" : powerUnknown ? @"unknown"
        : changed               ? @"mixed"
        : [s[@"ac"] boolValue]  ? @"ac"
                                : @"battery",
        @"closedSeconds" : @(_elapsed),
        @"drop" : battery ? @([onClose[@"battery"] intValue] - [s[@"battery"] intValue]) : NSNull.null
    };
    _report = LDPublicCard(@"LidDesk Check", f, @{
        @"samples" : _interrupted ? @"failed" : @"pass",
        @"display" : !online ? @"failed"
        : _interrupted       ? @"unknown"
                             : @"pass",
        @"input" : _accepted ? @"pass" : @"skipped",
        @"brightness" : @"skipped",
        @"release" : @"skipped",
        @"lock" : [s[@"locked"] isEqual:@YES] ? @"pass" : @"unknown"
    });
}
@end
