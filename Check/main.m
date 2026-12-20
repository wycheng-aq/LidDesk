#import "Cards.h"
#import "Trial.h"
#import <IOKit/IOKitLib.h>
#include <time.h>
#include <sys/stat.h>

static double now(void) { return clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) / 1e9; }
static NSNumber *readNumber(io_service_t service, CFStringRef key) {
    if (!service)
        return @(-1);
    id v = CFBridgingRelease(IORegistryEntryCreateCFProperty(service, key, NULL, 0));
    return [v isKindOfClass:NSNumber.class] ? v : @(-1);
}
@interface CheckController : NSObject <NSApplicationDelegate>
@end
@implementation CheckController {
    NSWindow *window;
    LDCardWindow *card;
    LDTrial *trial;
    NSTextField *digits, *subtitle, *input;
    NSButton *verifyButton, *reportButton;
    NSString *practice;
    io_service_t root, battery;
    BOOL rehearsed;
}
- (NSDictionary *)snapshot {
    CGDirectDisplayID list[4] = {0};
    uint32_t count = 0;
    if (CGGetOnlineDisplayList(4, list, &count) != kCGErrorSuccess)
        count = 0;
    CGDirectDisplayID display = count == 1 && CGDisplayIsBuiltin(list[0]) ? list[0] : 0;
    NSDictionary *session = CFBridgingRelease(CGSessionCopyCurrentDictionary());
    BOOL known =
        [session[@"kCGSSessionOnConsoleKey"] boolValue] && [session[@"kCGSessionLoginDoneKey"] boolValue];
    BOOL locked = [session[@"CGSSessionScreenIsLocked"] boolValue];
    id time = session[@"CGSSessionScreenLockedTime"];
    BOOL confirmed = locked && [time isKindOfClass:NSNumber.class] && [time doubleValue] > 1 &&
                     [time doubleValue] <= NSDate.date.timeIntervalSince1970;
    return @{
        @"lid" : readNumber(root, CFSTR("AppleClamshellState")),
        @"screen" : @(display),
        @"online" : @(count),
        @"active" : @(display && CGDisplayIsActive(display) && !CGDisplayIsAsleep(display)),
        @"locked" : known && (!locked || confirmed) ? @(locked) : NSNull.null,
        @"battery" : readNumber(battery, CFSTR("CurrentCapacity")),
        @"ac" : readNumber(battery, CFSTR("ExternalConnected"))
    };
}
- (void)practiceCode {
    practice = [NSString stringWithFormat:@"%06u", arc4random_uniform(1000000)];
    input.stringValue = @"";
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"));
    battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"));
    trial = [LDTrial new];
    window = LDWindow(482, 415, @"LidDesk Check");
    NSView *v = window.contentView;
    LDLabel(v, LDT(@"合盖测试"), NSMakeRect(26, 352, 427, 37), 24, NSFontWeightBold);
    LDLabel(v, LDT(@"只读检测 · 不阻止休眠 · 不截屏"), NSMakeRect(27, 328, 427, 22), 13, NSFontWeightMedium)
        .textColor = NSColor.secondaryLabelColor;
    digits = LDLabel(v, @"", NSMakeRect(20, 242, 442, 72), 48, NSFontWeightBold);
    digits.alignment = NSTextAlignmentCenter;
    digits.font = [NSFont monospacedDigitSystemFontOfSize:48 weight:NSFontWeightSemibold];
    digits.textColor = NSColor.systemTealColor;
    input = [[NSTextField alloc] initWithFrame:NSMakeRect(30, 198, 245, 38)];
    input.alignment = NSTextAlignmentCenter;
    input.placeholderString = LDT(@"输入六位数字");
    input.font = [NSFont monospacedDigitSystemFontOfSize:19 weight:NSFontWeightMedium];
    [v addSubview:input];
    verifyButton = LDButton(v, LDT(@"验证"), self, @selector(verify:), NSMakeRect(287, 193, 171, 46));
    verifyButton.controlSize = NSControlSizeLarge;
    subtitle = [NSTextField wrappingLabelWithString:@""];
    subtitle.frame = NSMakeRect(30, 141, 425, 49);
    subtitle.font = [NSFont systemFontOfSize:14 weight:NSFontWeightMedium];
    [v addSubview:subtitle];
    NSTextField *warn =
        [NSTextField wrappingLabelWithString:LDT(@"仅在通风、有人照看的桌面测试。保持桌面的工具可能让 Mac "
                                                 @"处于解锁状态，请在开盖后检查锁屏。")];
    warn.textColor = NSColor.secondaryLabelColor;
    warn.frame = NSMakeRect(30, 81, 425, 58);
    [v addSubview:warn];
    reportButton =
        LDButton(v, LDT(@"查看结果…"), self, @selector(showReport:), NSMakeRect(143, 43, 196, 35));
    LDCredits(v, 13);
    [self practiceCode];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self
                                                       selector:@selector(interrupt:)
                                                           name:NSWorkspaceWillSleepNotification
                                                         object:nil];
    [self tick:nil];
    [window makeKeyAndOrderFront:nil];
    [window makeFirstResponder:input];
    [NSApp activate];
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.25
                                             target:self
                                           selector:@selector(tick:)
                                           userInfo:nil
                                            repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}
- (void)interrupt:(NSNotification *)n {
    [trial interrupt];
}
- (void)tick:(NSTimer *)t {
    NSDictionary *s = [self snapshot];
    BOOL before = trial.closed;
    NSDictionary *old = trial.report;
    [trial sample:s now:now()];
    if (old != trial.report)
        [card update:trial.report];
    if (before != trial.closed) {
        [self practiceCode];
        rehearsed = NO;
    }
    NSString *text = nil;
    NSString *hint = nil;
    if (trial.closed) {
        if (trial.interrupted)
            hint = LDT(@"采样中断或屏幕已变化，请开盖重试。");
        else if (trial.accepted)
            hint = LDT(@"已接受合盖输入，请开盖检查结果。");
        else if (trial.elapsed < 30) {
            hint = LDT(@"倒计时结束后再读取新的六位数字。");
            text = [NSString stringWithFormat:@"00:%02ld", 30 - trial.elapsed];
        } else if (trial.code) {
            text = trial.code;
            hint = LDT(@"合盖时，请通过桌面输入数字并点击验证。");
        } else
            hint = LDT(@"正在等待内屏可用…");
    } else if ([s[@"lid"] isEqual:@0] && [s[@"screen"] intValue] && [s[@"locked"] isEqual:@NO]) {
        text = practice;
        hint = rehearsed      ? LDT(@"开盖测试通过。可合盖等待新的数字。")
               : trial.report ? LDT(@"本次已结束。可查看结果或再次合盖。")
                              : LDT(@"先在开盖时输入测试数字，再合盖 30 秒。");
    } else
        hint = LDT(@"请先开盖并确认只有一块内屏。");
    digits.stringValue = text ?: (trial.closed && trial.accepted ? @"✓" : @"—");
    subtitle.stringValue = hint;
    verifyButton.enabled = (trial.closed ? trial.code : text) != nil;
    reportButton.enabled = trial.report != nil && !trial.closed;
}
- (void)verify:(id)sender {
    NSDictionary *s = [self snapshot];
    if (trial.closed) {
        [trial submit:input.stringValue sample:s now:now()];
    } else if ([s[@"lid"] isEqual:@0]) {
        rehearsed = [practice isEqual:input.stringValue];
        [self practiceCode];
    }
    input.stringValue = @"";
    [self tick:nil];
}
- (void)showReport:(id)sender {
    if (!card)
        card = [LDCardWindow new];
    [card present:trial.report];
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    return YES;
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag {
    [window makeKeyAndOrderFront:nil];
    return NO;
}
- (void)applicationWillTerminate:(NSNotification *)n {
    if (root)
        IOObjectRelease(root);
    if (battery)
        IOObjectRelease(battery);
}
@end
int main(void) {
    @autoreleasepool {
        umask(0077);
        [NSApplication sharedApplication];
        CheckController *c = [CheckController new];
        NSApp.delegate = c;
        [NSApp run];
        (void)c;
    }
    return 0;
}
