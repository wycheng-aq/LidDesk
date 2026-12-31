#ifndef LD_TEST
#error Test device must never be linked into a release.
#endif
@interface Fake : LDDevice
@property NSMutableDictionary *s;
@property NSMutableArray *calls;
@property(copy) void (^observer)(BOOL);
@property NSString *chimeSetting;
@property BOOL failPauseChime, failRestoreChime;
@property BOOL failOn, failOff, failDim, failRestore, failLock, failIdle, failListen, race;
@end
@implementation Fake
- (instancetype)init {
    if ((self = [super init])) {
        _calls = [NSMutableArray array];
        _s = [@{
            @"os" : @26,
            @"login" : @(LDUnlocked),
            @"online" : @1,
            @"screen" : @1,
            @"active" : @YES,
            @"brightness" : @0.45,
            @"lid" : @0,
            @"sleepDisabled" : @0,
            @"thermal" : @0,
            @"battery" : @75,
            @"interfaces" : @YES,
            @"batteryC" : @31.6
        } mutableCopy];
    }
    return self;
}
- (BOOL)listen:(void (^)(BOOL))handler {
    if (_failListen)
        return NO;
    self.observer = handler;
    return YES;
}
- (void)stopListening {
    self.observer = nil;
}
- (NSDictionary *)snapshot {
    return [_s copy];
}
- (NSInteger)lid {
    return [_s[@"lid"] integerValue];
}
- (LDLogin)login {
    return [_s[@"login"] integerValue];
}
- (double)brightness:(CGDirectDisplayID)display {
    return [_s[@"brightness"] doubleValue];
}
- (BOOL)setBrightness:(double)level display:(CGDirectDisplayID)display {
    REQUIRE(display == 1);
    [_calls addObject:level == 0 ? @"dim" : @"light"];
    if (level == 0)
        REQUIRE([LDRead(LDPending)[@"dimmed"] boolValue]);
    if (level == 0 ? _failDim : _failRestore)
        return NO;
    _s[@"brightness"] = @(level);
    return YES;
}
- (NSString *)powerChimeSetting {
    return _chimeSetting ?: @"unset";
}
- (BOOL)pausePowerChime:(NSString *)original {
    REQUIRE([LDRead(LDPending)[@"chimeOriginal"] isEqual:original]);
    REQUIRE([self.powerChimeSetting isEqual:original]);
    [_calls addObject:@"pauseChime"];
    _chimeSetting = @"disabled";
    return !_failPauseChime;
}
- (BOOL)restorePowerChime:(NSString *)original {
    REQUIRE([LDRead(LDPending)[@"chimeOriginal"] isEqual:original]);
    [_calls addObject:@"restoreChime"];
    if (_failRestoreChime)
        return NO;
    if ([_chimeSetting isEqual:@"disabled"])
        _chimeSetting = original;
    return YES;
}
- (BOOL)playPowerChime {
    REQUIRE([_chimeSetting isEqual:@"disabled"] && self.lid == 1 && [_s[@"ac"] boolValue]);
    [_calls addObject:@"chime"];
    return YES;
}
- (NSDictionary *)audioOutput {
    return _s[@"audio"] ? @{@"device" : _s[@"audio"], @"muted" : _s[@"muted"] ?: @NO} : nil;
}
- (BOOL)setMuted:(BOOL)muted matching:(NSString *)identity {
    if (![_s[@"audio"] isEqual:identity])
        return NO;
    REQUIRE([LDRead(LDPending)[@"muteDevice"] isEqual:identity]);
    [_calls addObject:muted ? @"mute" : @"unmute"];
    _s[@"muted"] = @(muted);
    return YES;
}
- (BOOL)beginSystemAssertion {
    [_calls addObject:@"system-only"];
    return !_failIdle;
}
- (BOOL)beginAssertions {
    [_calls addObject:@"assert"];
    if (_race)
        _s[@"lid"] = @1;
    return !_failIdle;
}
- (void)endAssertions {
    [_calls addObject:@"release"];
}
- (void)lockScreen {
    [_calls addObject:@"lock"];
    if (!_failLock)
        _s[@"login"] = @(LDLocked);
}
- (int)setLidOverride:(BOOL)enable {
    REQUIRE([LDRead(LDPending)[@"override"] boolValue]);
    [_calls addObject:enable ? @"on" : @"off"];
    if (enable ? _failOn : _failOff)
        return 5;
    LDWrite(@"mock.json", @{@"override" : @(enable)});
    return 0;
}
@end
