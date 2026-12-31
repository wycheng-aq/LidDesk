#import <Cocoa/Cocoa.h>
#import "Link.h"
#import "Cards.h"
#import "Bridge.h"
#import "Automation.h"
#import "Hub.h"
#import "../Control/Switch.h"
#import "../Control/LiveState.h"
#import "../Control/Commands.h"
// Localize at the presentation boundary. Keep worker messages and previous
// journals stable so switching languages never changes session decisions.
static NSString *LDText(NSString *key) { return key.length ? NSLocalizedString(key, nil) : key; }

static NSString *LDMessage(NSString *message) {
    if (![message isKindOfClass:NSString.class] || !message.length)
        return nil;
    if ([message hasPrefix:@"系统拒绝合盖控制 (0x"]) {
        NSScanner *scanner = [NSScanner scannerWithString:message];
        unsigned code;
        if ([scanner scanUpToString:@"0x" intoString:NULL] && [scanner scanHexInt:&code])
            return [NSString stringWithFormat:LDText(@"系统拒绝合盖控制 (0x%08x)"), code];
    }
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *part in [message componentsSeparatedByString:@"。"]) {
        if (part.length)
            [parts addObject:LDText(part)];
    }
    return [parts componentsJoinedByString:LDText(@"。")];
}

typedef NS_ENUM(NSInteger, LDAppearance) { LDSystem, LDLight, LDDark };

static NSArray<NSString *> *appearanceTitles(void) {
    return @[ LDText(@"跟随系统"), LDText(@"浅色"), LDText(@"深色") ];
}

static LDAppearance savedAppearance(void) {
    NSInteger mode = [NSUserDefaults.standardUserDefaults integerForKey:@"appearanceMode"];
    return mode == LDLight || mode == LDDark ? mode : LDSystem;
}

static void applyAppearance(LDAppearance mode) {
    // nil lets AppKit follow later system changes, including scheduled switches.
    NSApp.appearance = mode == LDSystem
                           ? nil
                           : [NSAppearance appearanceNamed:mode == LDDark ? NSAppearanceNameDarkAqua
                                                                          : NSAppearanceNameAqua];
}

static NSColor *accent(void) {
    return [NSColor
          colorWithName:@"LidDeskAccent"
        dynamicProvider:^NSColor *(NSAppearance *a) {
            BOOL dark =
                [[a bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]]
                    isEqual:NSAppearanceNameDarkAqua];
            return dark ? [NSColor colorWithSRGBRed:0.25 green:0.79 blue:0.71 alpha:1]
                        : [NSColor colorWithSRGBRed:0.02 green:0.43 blue:0.38 alpha:1];
        }];
}
static NSTextField *label(NSView *view, NSString *text, NSRect frame, CGFloat size, NSFontWeight weight) {
    NSTextField *l = [NSTextField labelWithString:text];
    l.frame = frame;
    l.font = [NSFont systemFontOfSize:size weight:weight];
    l.lineBreakMode = NSLineBreakByTruncatingTail;
    [view addSubview:l];
    return l;
}
static NSTextField *detail(NSView *v, NSString *text, NSRect f) {
    NSTextField *l = label(v, text, f, 13, NSFontWeightRegular);
    l.textColor = NSColor.secondaryLabelColor;
    l.lineBreakMode = NSLineBreakByWordWrapping;
    l.usesSingleLineMode = NO;
    l.maximumNumberOfLines = 3;
    return l;
}
static NSButton *button(NSView *v, NSString *title, id target, SEL action, NSRect frame) {
    NSButton *b = [NSButton buttonWithTitle:title target:target action:action];
    b.controlSize = NSControlSizeLarge;
    b.frame = frame;
    [v addSubview:b];
    return b;
}
static NSWindow *makeWindow(CGFloat width, CGFloat height, NSString *title) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, width, height)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
    w.title = title;
    w.releasedWhenClosed = NO;
    [w center];
    return w;
}
static NSString *clockString(NSInteger seconds) {
    if (seconds >= 3600)
        return [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)seconds / 3600, (long)seconds / 60 % 60,
                                          (long)seconds % 60];
    return [NSString stringWithFormat:@"%02ld:%02ld", (long)seconds / 60, (long)seconds % 60];
}
static NSString *timeString(NSDate *date) {
    return [NSDateFormatter localizedStringFromDate:date
                                          dateStyle:NSDateFormatterNoStyle
                                          timeStyle:NSDateFormatterShortStyle];
}
static NSString *lastStatus(void) {
    NSDictionary *last = LDRead(LDLast);
    if (!last || ![last[@"finished"] isKindOfClass:NSNumber.class])
        return LDText(@"等待首次会话");
    NSDate *when = [NSDate dateWithTimeIntervalSince1970:[last[@"finished"] doubleValue]];
    NSString *status =
        [last[@"closed"] boolValue]
            ? ([last[@"lockConfirmed"] boolValue] ? LDText(@"已确认锁屏") : LDText(@"锁屏未确认"))
            : LDText(@"未合盖");
    NSString *summary = [NSString
        stringWithFormat:@"%@  ·  %@  ·  %@", timeString(when), LDMessage(last[@"message"]), status];
    if ([last[@"closed"] boolValue]) {
        BOOL ok = LDVerifiedInput(last, LDRead(@"verification.json"));
        return [summary stringByAppendingFormat:LDText(@"\n合盖 %@ 秒  ·  %@"), last[@"closedSeconds"],
                                                ok ? LDText(@"交互已验证") : LDText(@"交互未验证")];
    }
    NSDictionary *closed = LDRead(@"last-closed.json");
    if ([closed[@"closed"] boolValue]) {
        BOOL verified = LDVerifiedInput(closed, LDRead(@"verification.json"));
        return [summary
            stringByAppendingFormat:LDText(@"\n上次合盖 %@ 秒 · %@ · %@"), closed[@"closedSeconds"],
                                    verified ? LDText(@"交互已验证") : LDText(@"交互未验证"),
                                    [closed[@"lockConfirmed"] boolValue] ? LDText(@"已确认锁屏")
                                                                         : LDText(@"锁屏未确认")];
    }
    return summary;
}
@interface LDController : NSObject <NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate>
@end
@implementation LDController {
    LDDevice *device;
    LDLink *link;
    NSStatusItem *item;
    NSMenuItem *statusMenu, *stopMenu, *restoreMenu;
    NSWindow *panel, *testWindow;
    LDCardWindow *card;
    LDHub *hub;
    LDCoordinator *coordinator;
    NSTextField *durationValue;
    NSMenuItem *taskMenu;
    NSTextField *headline, *subtitle, *screenValue, *powerValue, *heatValue, *lastValue, *stateBadge;
    NSTextField *codeLabel, *entry, *testInfo, *testStatus;
    NSButton *startButton, *verifyButton;
    NSString *code, *challengeToken, *notice;
    NSDictionary *event;
    BOOL quitting, awaitingQuit, lastClosed, challenged;
    NSTimer *poll;
    double nextRefresh;
    NSMutableOrderedSet<NSString *> *handledTickets;
    BOOL nativeRequested, publishedActive;
    NSUInteger wakeGeneration;
    NSTimer *controlRetry;
    uint64_t controlChanged;
    double retryAfter, retryUntil;
    int visibleAttempts;
    NSButton *tray;
    NSPopUpButton *appearancePicker;
    NSMenu *appearanceMenu;
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    applyAppearance(savedAppearance());
    device = LDMakeDevice();
    // A power preference can outlive a reboot. Never touch a live worker's
    // journal, or replay its display and lid settings during app launch.
    if (LDRead(LDPending)[@"chimeOriginal"]) {
        int fd = LDClaim();
        if (fd >= 0) {
            NSMutableDictionary *record = LDRead(LDPending).mutableCopy;
            if (LDValidRecord(record) && record[@"chimeOriginal"] &&
                [device restorePowerChime:record[@"chimeOriginal"]]) {
                [record removeObjectForKey:@"chimeOriginal"];
                LDWrite(LDPending, record);
            }
            close(fd);
        }
    }
    handledTickets = [NSMutableOrderedSet orderedSet];
    __weak LDController *weakSelf = self;
    link = [[LDLink alloc] initWithEvent:^(NSDictionary *e) {
        [weakSelf receive:e];
    }];
    coordinator = [[LDCoordinator alloc] initWithLink:link device:device];
    coordinator.changed = ^{
        [weakSelf refresh];
    };
    if (!LDServe(^NSDictionary *(NSDictionary *request) {
            LDController *strong = weakSelf;
            if (!strong || strong->quitting)
                return @{@"ok" : @NO, @"error" : @"quitting"};
            return [strong handleCommand:request];
        })) {
        NSLog(@"Local command endpoint is unavailable");
    }
    item = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    item.button.image = [NSImage imageWithSystemSymbolName:@"sun.horizon"
                                  accessibilityDescription:@"LidDesk"];
    item.button.imagePosition = NSImageLeft;
    item.button.toolTip = LDText(@"LidDesk · 内屏会话");
    item.menu = [NSMenu new];
    item.menu.delegate = self;
    statusMenu = [item.menu addItemWithTitle:@"LidDesk" action:nil keyEquivalent:@""];
    NSMenuItem *overview = [item.menu addItemWithTitle:LDText(@"打开 LidDesk…")
                                                action:@selector(show:)
                                         keyEquivalent:@""];
    [item.menu addItemWithTitle:LDT(@"模块与记录…") action:@selector(showModules:) keyEquivalent:@","]
        .target = self;
    NSMenuItem *test = [item.menu addItemWithTitle:LDText(@"Agent 交互验证…")
                                            action:@selector(showTest:)
                                     keyEquivalent:@""];
    [item.menu addItemWithTitle:LDT(@"查看结果…") action:@selector(showReport:) keyEquivalent:@""].target =
        self;
    [item.menu addItemWithTitle:LDT(@"关于 LidDesk") action:@selector(about:) keyEquivalent:@""].target =
        self;
    taskMenu = [item.menu addItemWithTitle:@"" action:@selector(showTasks:) keyEquivalent:@""];
    taskMenu.target = self;
    stopMenu = [item.menu addItemWithTitle:LDText(@"结束会话") action:@selector(stop:) keyEquivalent:@""];
    restoreMenu = [item.menu addItemWithTitle:LDText(@"恢复中断的会话…")
                                       action:@selector(recover:)
                                keyEquivalent:@""];
    [item.menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *appearance = [item.menu addItemWithTitle:LDText(@"外观") action:nil keyEquivalent:@""];
    appearanceMenu = [[NSMenu alloc] initWithTitle:appearance.title];
    appearance.submenu = appearanceMenu;
    for (NSString *title in appearanceTitles()) {
        NSMenuItem *choice = [appearanceMenu addItemWithTitle:title
                                                       action:@selector(changeAppearance:)
                                                keyEquivalent:@""];
        choice.tag = appearanceMenu.numberOfItems - 1;
        choice.target = self;
    }
    [self syncAppearanceControls];
    [item.menu addItemWithTitle:LDText(@"退出 LidDesk") action:@selector(terminate:) keyEquivalent:@"q"];
    for (NSMenuItem *m in @[ overview, test, stopMenu, restoreMenu ])
        m.target = self;
    [self buildPanel];
    panel.delegate = self;
    [NSDistributedNotificationCenter.defaultCenter
               addObserver:self
                  selector:@selector(control:)
                      name:LDRequest
                    object:nil
        suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
#ifndef LD_TEST
    [NSDistributedNotificationCenter.defaultCenter
               addObserver:self
                  selector:@selector(setControl:)
                      name:@"io.github.wycheng-aq.LidDesk.control.set"
                    object:nil
        suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
    [NSDistributedNotificationCenter.defaultCenter addObserver:self
                                                      selector:@selector(controlRead:)
                                                          name:@"io.github.wycheng-aq.LidDesk.control.read"
                                                        object:nil];
    // Screen events only invalidate the cached tile. They never authorize resume.
    for (NSNotificationName name in @[
             NSWorkspaceDidWakeNotification, NSWorkspaceScreensDidWakeNotification,
             NSWorkspaceSessionDidBecomeActiveNotification
         ]) {
        [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self
                                                           selector:@selector(syncAfterWake:)
                                                               name:name
                                                             object:nil];
    }
    [NSDistributedNotificationCenter.defaultCenter addObserver:self
                                                      selector:@selector(syncAfterWake:)
                                                          name:@"com.apple.screenIsUnlocked"
                                                        object:nil];
    [self syncAfterWake:nil];
#endif
    [self refresh];
    if (![NSProcessInfo.processInfo.arguments containsObject:@"--control-launch"]) {
        // A sandboxed control cannot set launch arguments. Give its request
        // a moment to arrive before treating a cold launch as a normal open.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 450 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if (!self->nativeRequested && !self->quitting)
                [self openSilently];
        });
    }
}
#ifndef LD_TEST
// macOS can reject reloads while Control Center is hidden. Only look for
// panel geometry while a state change is unacknowledged. No screen capture.
- (void)awaitControlRead {
    controlChanged = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW);
    visibleAttempts = 0;
    retryAfter = LDTime() + 0.6;
    retryUntil = LDTime() + 300;
    if (controlRetry)
        return;
    controlRetry = [NSTimer scheduledTimerWithTimeInterval:0.6
                                                    target:self
                                                  selector:@selector(retryControl:)
                                                  userInfo:nil
                                                   repeats:YES];
    controlRetry.tolerance = 0.12;
}
- (void)controlRead:(NSNotification *)note {
    if (![note.object isKindOfClass:NSString.class])
        return;
    NSArray<NSString *> *fields = [note.object componentsSeparatedByString:@"/"];
    if (fields.count != 2)
        return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!LDReadMatches(self->publishedActive, self->controlChanged, fields.firstObject.boolValue,
                           fields.lastObject.longLongValue, clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)))
            return;
        [self->controlRetry invalidate];
        self->controlRetry = nil;
        self->controlChanged = 0;
    });
}
- (void)retryControl:(NSTimer *)timer {
    // Bound the cost if the tile was removed or the extension is unavailable.
    if (LDTime() >= retryUntil) {
        [timer invalidate];
        controlRetry = nil;
        return;
    }
    if (quitting || LDTime() < retryAfter || device.login != LDUnlocked)
        return;
    pid_t pid = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.controlcenter"]
                    .firstObject.processIdentifier;
    if (!pid)
        return;
    NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    for (NSDictionary *w in windows) {
        if ([w[(id)kCGWindowOwnerPID] intValue] != pid)
            continue;
        NSDictionary *bounds = w[(id)kCGWindowBounds];
        if ([bounds[@"Height"] doubleValue] < 220 || [bounds[@"Width"] doubleValue] < 220)
            continue;
        if (visibleAttempts < 2) {
            visibleAttempts++;
            retryAfter = LDTime() + 1.5;
            LDReloadControl();
        }
        return;
    }
    visibleAttempts = 0;
}
#endif
- (void)syncAfterWake:(NSNotification *)notification {
#ifndef LD_TEST
    // A refresh requested while locked can remain deferred by WidgetKit.
    // Coalesce a burst of lid/screen notifications and reload after unlock.
    dispatch_async(dispatch_get_main_queue(), ^{
        NSUInteger generation = ++self->wakeGeneration;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 900 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if (generation != self->wakeGeneration || self->quitting || self->device.login != LDUnlocked)
                return;
            if (self->controlChanged)
                [self awaitControlRead];
            LDRefreshControls();
        });
    });
#endif
}
- (void)setControl:(NSNotification *)notification {
    if (quitting)
        return;
    NSString *expected = [NSBundle.mainBundle.bundlePath
        stringByAppendingPathComponent:@"Contents/PlugIns/LidControl.appex/Contents/MacOS/LidControl"];
    NSArray<NSString *> *fields =
        LDParseControlRequest(notification.object, expected, NSDate.date.timeIntervalSince1970);
    if (!fields)
        return;
    nativeRequested = YES;
    [self requestTicket:fields[2] desired:@(fields[1].boolValue)];
}
- (void)control:(NSNotification *)notification {
    if (quitting || ![notification.object isKindOfClass:NSString.class] ||
        ![[NSUUID alloc] initWithUUIDString:notification.object] ||
        ![notification.userInfo[@"pid"] isKindOfClass:NSNumber.class])
        return;
    NSRunningApplication *sender = [NSRunningApplication
        runningApplicationWithProcessIdentifier:[notification.userInfo[@"pid"] intValue]];
    NSString *expected = [NSBundle.mainBundle.bundlePath.stringByDeletingLastPathComponent
        stringByAppendingPathComponent:@"LidDesk Switch.app"];
    if (!sender || sender.terminated || ![sender.bundleIdentifier isEqual:LDControlBundle] ||
        ![sender.bundleURL.path isEqual:expected])
        return;
    [NSDistributedNotificationCenter.defaultCenter postNotificationName:LDAccepted
                                                                 object:notification.object
                                                               userInfo:nil
                                                     deliverImmediately:YES];
    [self requestTicket:notification.object desired:nil];
}
- (void)applicationWillTerminate:(NSNotification *)notification {
    LDShutdownBridge();
}
- (NSDictionary *)handleCommand:(NSDictionary *)request {
    if ([request[@"op"] isEqual:@"start"] || [request[@"op"] isEqual:@"acquire"] ||
        [request[@"op"] isEqual:@"stop"])
        nativeRequested = YES;
    return [coordinator command:request];
}
- (void)requestTicket:(NSString *)ticket desired:(NSNumber *)desired {
    BOOL duplicate = [handledTickets containsObject:ticket];
    if (!LDShouldApply(handledTickets, ticket, desired, link.busy)) {
#ifndef LD_TEST
        if (!duplicate && desired)
            LDRefreshControls();
#else
        (void)duplicate;
#endif
        return;
    }
    if ([event[@"state"] isEqual:@"restoring"] && link.busy) {
        if (desired && !desired.boolValue)
            [link stop];
        return;
    }
    NSDictionary *saved = LDRead(LDPending);
    if (!link.busy && saved && !LDStalePending(saved)) {
        return;
    }
    [self toggle:nil];
    if (!link.busy && notice.length)
        [self show:nil];
}
- (void)syncAppearanceControls {
    LDAppearance mode = savedAppearance();
    [appearancePicker selectItemAtIndex:mode];
    for (NSMenuItem *choice in appearanceMenu.itemArray)
        choice.state = choice.tag == mode ? NSControlStateValueOn : NSControlStateValueOff;
}
- (void)changeAppearance:(id)sender {
    NSInteger mode = sender == appearancePicker ? appearancePicker.indexOfSelectedItem : [sender tag];
    if (mode < LDSystem || mode > LDDark)
        return;
    [NSUserDefaults.standardUserDefaults setInteger:mode forKey:@"appearanceMode"];
    applyAppearance(mode);
    [self syncAppearanceControls];
}
- (void)trayChanged:(NSButton *)sender {
    BOOL enabled = sender.state == NSControlStateValueOn;
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:@"showTray"];
    item.visible = enabled;
}
- (void)schedulePoll:(BOOL)visible {
    double delay = link.busy ? 0.2 : (coordinator.pollingNeeded ? 1 : visible ? 3.0 : 0);
    if (poll && fabs(poll.timeInterval - delay) < 0.001)
        return;
    [poll invalidate];
    poll = nil;
    if (delay == 0)
        return;
    poll = [NSTimer timerWithTimeInterval:delay
                                   target:self
                                 selector:@selector(update:)
                                 userInfo:nil
                                  repeats:YES];
    poll.tolerance = link.busy ? 0.02 : 0.5;
    [NSRunLoop.mainRunLoop addTimer:poll forMode:NSRunLoopCommonModes];
}
- (void)windowWillClose:(NSNotification *)notification {
    if (notification.object == panel)
        [self schedulePoll:hub.window.visible];
    else if (notification.object == hub.window)
        [self schedulePoll:panel.visible];
}
- (void)openSilently {
    if (quitting)
        return;
    tray.state = NSControlStateValueOn;
    item.visible = YES;
    if (!link.busy && (!LDRead(LDPending) || LDStalePending(LDRead(LDPending))))
        [self toggle:nil];
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)app hasVisibleWindows:(BOOL)flag {
    [self openSilently];
    return YES;
}
- (BOOL)validateMenuItem:(NSMenuItem *)m {
    if (m == stopMenu)
        return link.busy || coordinator.automatic;
    if (m == restoreMenu)
        return !link.busy && LDSameBoot(LDRead(LDPending));
    return YES;
}
- (void)menuWillOpen:(NSMenu *)menu {
    [self refresh];
    restoreMenu.hidden = !LDSameBoot(LDRead(LDPending)) || link.busy;
}
- (void)buildPanel {
    panel = makeWindow(456, 594, LD_APP_NAME);
    LDCredits(panel.contentView, 9);
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 120, 456, 474)];
    [panel.contentView addSubview:v];
    NSBox *line = [NSBox new];
    line.boxType = NSBoxSeparator;
    line.frame = NSMakeRect(25, 79, 406, 1);
    [panel.contentView addSubview:line];
    tray = [NSButton checkboxWithTitle:LDText(@"显示菜单栏图标")
                                target:self
                                action:@selector(trayChanged:)];
    tray.frame = NSMakeRect(25, 38, 158, 28);
    tray.state = [NSUserDefaults.standardUserDefaults boolForKey:@"showTray"] ? NSControlStateValueOn
                                                                              : NSControlStateValueOff;
    item.visible = tray.state == NSControlStateValueOn;
    [panel.contentView addSubview:tray];
    appearancePicker = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(184, 37, 114, 28) pullsDown:NO];
    [appearancePicker addItemsWithTitles:appearanceTitles()];
    NSArray *symbols = @[ @"circle.lefthalf.filled", @"sun.max", @"moon.fill" ];
    for (NSInteger i = 0; i < appearancePicker.numberOfItems; i++) {
        NSImage *image = [NSImage imageWithSystemSymbolName:symbols[i] accessibilityDescription:nil];
        [appearancePicker itemAtIndex:i].image = image;
    }
    appearancePicker.accessibilityLabel = LDText(@"外观");
    appearancePicker.toolTip = LDText(@"外观");
    appearancePicker.target = self;
    appearancePicker.action = @selector(changeAppearance:);
    [panel.contentView addSubview:appearancePicker];
    [self syncAppearanceControls];
    NSButton *exitButton = button(panel.contentView, LDText(@"退出 LidDesk"), NSApp, @selector(terminate:),
                                  NSMakeRect(305, 34, 131, 35));
    exitButton.controlSize = NSControlSizeRegular;
    NSString *iconPath = [NSBundle.mainBundle pathForResource:@"LidDesk" ofType:@"icns"];
    NSImage *logo = iconPath ? [[NSImage alloc] initWithContentsOfFile:iconPath] : nil;
    NSImageView *icon = [NSImageView imageViewWithImage:logo ?: NSApp.applicationIconImage];
    icon.imageScaling = NSImageScaleProportionallyUpOrDown;
    icon.frame = NSMakeRect(17, 398, 58, 58);
    [v addSubview:icon];
    label(v, LD_APP_NAME, NSMakeRect(80, 416, 240, 34), 25, NSFontWeightBold);
    detail(v, LDText(@"Agent 内屏会话"), NSMakeRect(81, 395, 220, 21));
    stateBadge = label(v, LDText(@"待机"), NSMakeRect(290, 415, 137, 24), 15, NSFontWeightSemibold);
    stateBadge.alignment = NSTextAlignmentRight;
    NSBox *box = [NSBox new];
    box.boxType = NSBoxCustom;
    box.cornerRadius = 14;
    box.borderWidth = 1;
    box.borderColor = NSColor.separatorColor;
    box.fillColor = NSColor.controlBackgroundColor;
    box.contentViewMargins = NSZeroSize;
    box.frame = NSMakeRect(24, 274, 408, 107);
    [v addSubview:box];
    NSView *inside = box.contentView;
    NSArray *names = @[ LDText(@"内置显示器"), LDText(@"电量"), LDText(@"电池温度") ];
    CGFloat xs[] = {16, 186, 307};
    for (int i = 0; i < 3; i++)
        detail(inside, names[i], NSMakeRect(xs[i], 65, 112, 20));
    screenValue = label(inside, @"—", NSMakeRect(16, 27, 167, 29), 19, NSFontWeightMedium);
    powerValue = label(inside, @"—", NSMakeRect(186, 27, 116, 29), 19, NSFontWeightMedium);
    heatValue = label(inside, @"—", NSMakeRect(307, 27, 98, 29), 19, NSFontWeightMedium);
    headline = label(v, @"", NSMakeRect(25, 232, 406, 26), 17, NSFontWeightSemibold);
    headline.allowsDefaultTighteningForTruncation = YES;
    subtitle = detail(v, @"", NSMakeRect(25, 173, 406, 56));
    label(v, LDText(@"会话时长"), NSMakeRect(25, 136, 111, 24), 14, NSFontWeightMedium);
    durationValue = detail(v, LDText(@"持续运行，直到手动关闭或触发保护"), NSMakeRect(142, 136, 291, 24));
    startButton = button(v, LDText(@"启动合盖会话"), self, @selector(toggle:), NSMakeRect(19, 71, 237, 44));
    button(v, LDText(@"交互验证…"), self, @selector(showTest:), NSMakeRect(270, 71, 167, 44));
    LDButton(panel.contentView, LDT(@"模块与记录…"), self, @selector(showModules:),
             NSMakeRect(19, 85, 237, 32));
    LDButton(panel.contentView, LDT(@"查看结果…"), self, @selector(showReport:),
             NSMakeRect(270, 85, 167, 32));
    lastValue = detail(v, @"", NSMakeRect(26, 4, 406, 58));
}
- (void)showTasks:(id)sender {
    [self showModules:sender];
    [hub selectPage:1];
}
- (void)showModules:(id)sender {
    if (!hub) {
        hub = [[LDHub alloc] initWithCoordinator:coordinator];
        hub.window.delegate = self;
    }
    [hub show];
    [self schedulePoll:YES];
}
- (void)about:(id)sender {
    LDAbout();
}
- (void)showReport:(id)sender {
    if (!card)
        card = [LDCardWindow new];
    [card present:LDReport(LDRead(@"last-closed.json"), LDRead(@"verification.json"))];
}
- (void)show:(id)sender {
    [self refresh];
    [NSApp activate];
    [panel makeKeyAndOrderFront:nil];
    [self schedulePoll:YES];
}
- (void)refresh {
    NSDictionary *s = device.snapshot;
    NSString *problem = LDMessage(LDCheck(s, YES));
    NSDictionary *saved = LDRead(LDPending);
    BOOL pending = saved && !LDStalePending(saved);
    NSString *state = event[@"state"];
    BOOL busy = link.busy;
    BOOL restoring = [state isEqual:@"restoring"];
    BOOL waiting = [state isEqual:@"waiting"];
    NSString *remaining = waiting                                  ? LDText(@"已暂停")
                          : [event[@"remaining"] integerValue] > 0 ? LDT(@"定时运行")
                                                                   : LDText(@"持续运行");
    NSString *mode = coordinator.activePolicy[@"mode"] ?: coordinator.settings[@"mode"] ?: @"desktop";
    BOOL background = [mode isEqual:@"background"], openOnly = [mode isEqual:@"open"];
    durationValue.stringValue = LDText(@"持续运行，直到手动关闭或触发保护");
    if (busy && [event[@"remaining"] integerValue] > 0)
        durationValue.stringValue =
            [NSString stringWithFormat:LDT(@"剩余 %@"), clockString([event[@"remaining"] integerValue])];
    else if (coordinator && coordinator.pendingRelease >= 0)
        durationValue.stringValue = [NSString
            stringWithFormat:LDT(@"任务已结束，%@ 后停止"), clockString(coordinator.pendingRelease)];
    else if (coordinator.following || [coordinator.owner isEqual:@"tasks"])
        durationValue.stringValue = LDT(@"跟随任务，全部结束后释放");
    else if (coordinator.automatic)
        durationValue.stringValue = LDT(@"按自动化规则运行");
    else if (!busy && [coordinator.settings[@"minutes"] intValue] > 0)
        durationValue.stringValue =
            [NSString stringWithFormat:LDT(@"%@ 分钟"), coordinator.settings[@"minutes"]];
    screenValue.stringValue = [s[@"active"] boolValue]
                                  ? [NSString stringWithFormat:@"%@ × %@", s[@"width"], s[@"height"]]
                                  : LDText(@"不在线");
    powerValue.stringValue =
        [s[@"battery"] intValue] < 0
            ? LDText(@"未知")
            : [NSString stringWithFormat:@"%@%%%@", s[@"battery"], [s[@"ac"] boolValue] ? @" · AC" : @""];
    double temp = [s[@"batteryC"] doubleValue];
    NSUInteger heat = [s[@"thermal"] unsignedIntegerValue];
    heatValue.stringValue = temp > 0 ? [NSString stringWithFormat:@"%.1f°C", temp] : LDText(@"未知");
    heatValue.textColor = (heat || temp >= 40) ? NSColor.systemOrangeColor : NSColor.labelColor;
    if (busy) {
        stateBadge.stringValue = restoring ? LDText(@"正在恢复") : event ? remaining : LDText(@"正在启动");
        headline.stringValue = LDMessage(event[@"message"]) ?: LDText(@"正在检查内屏和电源状态");
        subtitle.stringValue =
            waiting ? LDText(@"锁屏期间不保活。解锁后请等到显示“可合盖”再合盖。")
                    : LDText(@"合盖时账户保持解锁。开盖会锁屏，手动解锁后自动恢复。请勿放入包中。");
        startButton.title = waiting ? LDText(@"取消自动恢复") : LDText(@"结束会话");
        startButton.bezelColor = NSColor.systemRedColor;
        BOOL needsConfirmation =
            ([state isEqual:@"armed"] || [state isEqual:@"closed"]) && ![coordinator readyForSnapshot:s];
        if (needsConfirmation || [state isEqual:@"ended"] || [state isEqual:@"refused"]) {
            stateBadge.stringValue = LDT(@"等待确认");
            headline.stringValue = LDT(@"正在检查内屏和电源状态");
        }
        if (link.stopping && !restoring) {
            stateBadge.stringValue = LDT(@"已请求停止");
            headline.stringValue = LDT(@"正在恢复");
        }
        startButton.enabled = !restoring && !link.stopping;
    } else {
        stateBadge.stringValue = pending   ? LDText(@"待恢复")
                                 : problem ? LDText(@"不可启动")
                                           : LDText(@"待机");
        headline.stringValue = pending ? LDText(@"上次会话需要检查") : problem ?: LDText(@"可多次合盖，保留当前桌面");
        subtitle.stringValue =
            pending
                ? LDText(
                      @"请先退出其他合盖工具，再尝试恢复。若屏幕太暗请按调亮键；无法恢复时请重新启动 Mac。")
                : LDText(@"仅限通风桌面，勿放入包中。合盖时账户保持解锁。开盖会请求锁屏，手动解锁后自动恢复"
                         @"。");
        startButton.title = pending ? LDText(@"检查恢复…") : LDText(@"启动合盖会话");
        startButton.bezelColor = accent();
        startButton.enabled = pending || !problem;
    }
    if (!waiting && !restoring && !pending && !busy && coordinator.automatic) {
        stateBadge.stringValue = LDT(@"监听条件");
        headline.stringValue = LDT(@"等待自动化条件");
        startButton.title = LDT(@"停止自动化");
        startButton.enabled = YES;
    }
    if (!waiting && (!pending || busy) && !restoring) {
        if (background)
            subtitle.stringValue =
                LDT(@"合盖时请求锁屏，允许显示器休眠。只用于不需要桌面的任务。请勿放入包中。");
        if (openOnly)
            subtitle.stringValue = LDT(@"只阻止系统空闲睡眠，不接管合盖。合盖就结束。");
        if (!busy && !problem && !coordinator.automatic && (background || openOnly)) {
            headline.stringValue =
                background ? LDT(@"后台任务 · 合盖时请求锁屏") : LDT(@"仅开盖 · 合盖后结束");
            startButton.title = LDT(@"开启会话");
        }
    }
    NSArray *jobs = coordinator.tasks.publicRows;
    taskMenu.hidden = jobs.count == 0;
    NSInteger waitingCount = 0, unknownCount = 0;
    for (NSDictionary *job in jobs) {
        if ([job[@"state"] isEqual:@"waiting"])
            waitingCount++;
        if ([job[@"state"] isEqual:@"unknown"])
            unknownCount++;
    }
    NSInteger count = coordinator.tasks.activeCount;
    taskMenu.title =
        waitingCount   ? [NSString stringWithFormat:LDT(@"等待你的操作 · %@ 项…"), @(waitingCount)]
        : unknownCount ? [NSString stringWithFormat:LDT(@"任务状态未知 · %@ 项…"), @(unknownCount)]
        : count        ? [NSString stringWithFormat:LDT(@"跟踪中 · %@ 个任务"), @(count)]
                       : LDT(@"查看最近任务…");
    stateBadge.textColor = !busy && (pending || problem) ? NSColor.systemOrangeColor : accent();
    lastValue.stringValue =
        notice.length
            ? notice
            : (busy ? LDText(@"未接电且电量 ≤ 30%、电池温度 ≥ 40°C 或系统热压力升高时停止。") : lastStatus());
    lastValue.toolTip = lastValue.stringValue;
    headline.toolTip = headline.stringValue;
    lastValue.textColor = notice.length ? NSColor.systemOrangeColor : NSColor.secondaryLabelColor;
    statusMenu.title = [@"LidDesk  ·  " stringByAppendingString:stateBadge.stringValue];
    item.button.title = waitingCount ? [NSString stringWithFormat:@" %ld", (long)waitingCount] : @"";
    NSString *symbol = publishedActive ? @"sun.horizon.fill" : @"sun.horizon";
    item.button.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:@"LidDesk"];
    item.button.imagePosition = waitingCount ? NSImageLeft : NSImageOnly;
    item.button.contentTintColor = waitingCount      ? NSColor.systemBlueColor
                                   : publishedActive ? NSColor.systemOrangeColor
                                                     : nil;
    item.button.toolTip =
        [NSString stringWithFormat:@"LidDesk · %@ · %@", stateBadge.stringValue, headline.stringValue];
    nextRefresh = LDTime() + (busy ? 1 : 2.5);
    if (hub.window.visible)
        [hub update];
    [self schedulePoll:panel.visible || hub.window.visible];
}
- (void)toggle:(id)sender {
    if (link.busy || (coordinator.automatic && sender == startButton)) {
        [self stop:nil];
        return;
    }
    NSDictionary *r = LDRead(LDPending);
    if (r && !LDStalePending(r)) {
        [self recover:nil];
        return;
    }
    event = nil;
    notice = nil;
    lastClosed = NO;
    challenged = NO;
    NSDictionary *reply = [coordinator command:@{@"op" : @"start"}];
    if (![reply[@"ok"] boolValue]) {
        notice = LDMessage(LDCheck(device.snapshot, YES))
                     ?: ([reply[@"error"] isEqual:@"unplugged"] ? LDT(@"本次会话仅限接电")
                                                                : LDT(@"无法启动会话，请检查模块设置"));
    }
    [self refresh];
}
- (void)recover:(id)sender {
    if (link.busy)
        return;
    if (!LDValidRecord(LDRead(LDPending))) {
        notice = LDText(@"恢复记录无法读取，请先重新启动 Mac 并检查内屏亮度。");
        [self refresh];
        return;
    }
    NSAlert *a = [NSAlert new];
    a.messageText = LDText(@"恢复中断的内屏会话？");
    a.informativeText =
        LDText(@"将尝试锁屏、恢复保存的亮度并撤销合盖控制。请确保没有其他合盖工具正在运行。");
    [a addButtonWithTitle:LDText(@"取消")];
    [a addButtonWithTitle:LDText(@"恢复")];
    if ([a runModal] == NSAlertSecondButtonReturn) {
        event = nil;
        [link restorePending];
        [self refresh];
    }
}
- (void)stop:(id)sender {
    [coordinator cancel];
}
- (void)receive:(NSDictionary *)e {
    BOOL wasWaiting = [event[@"state"] isEqual:@"waiting"];
    event = e;
    [coordinator record:e];
    NSString *state = e[@"state"];
#ifndef LD_TEST
    // Keep the control on during cleanup until the worker reports its final result.
    BOOL active = [state isEqual:@"waiting"] || [state isEqual:@"armed"] || [state isEqual:@"closed"] ||
                  [state isEqual:@"closing"] || (publishedActive && [state isEqual:@"restoring"]);
    if (active || publishedActive) {
        LDControlPublish(active);
        if (active != publishedActive) {
            publishedActive = active;
            [self awaitControlRead];
            LDReloadControl();
        }
    }
#endif
    if (wasWaiting && [state isEqual:@"armed"]) {
        [self syncAfterWake:nil];
    }
    if ([state isEqual:@"refused"])
        notice = LDMessage(e[@"message"]);
    if ([state isEqual:@"closed"] && ![e[@"mode"] isEqual:@"background"] && [e[@"ready"] boolValue]) {
        lastClosed = YES;
        if (!challenged && testWindow.visible)
            [self prepareChallenge];
    }
    if ([state isEqual:@"ended"] || [state isEqual:@"waiting"]) {
        if (lastClosed && card.window.visible)
            [card update:LDReport(LDRead(@"last-closed.json"), LDRead(@"verification.json"))];
        notice = LDMessage(e[@"warning"]);
        if (lastClosed && challengeToken && (code || !challenged)) {
            testStatus.stringValue = LDText(@"本次合盖验证未完成");
            code = nil;
            codeLabel.stringValue = @"—";
            verifyButton.enabled = NO;
        }
        lastClosed = NO;
        challenged = NO;
        challengeToken = nil;
    }
    [self refresh];
}
- (void)update:(NSTimer *)timer {
    [link update];
    if (!quitting)
        [coordinator tick];
    if (!link.busy && awaitingQuit) {
        awaitingQuit = NO;
        [NSApp replyToApplicationShouldTerminate:YES];
        return;
    }
    if (LDTime() >= nextRefresh &&
        (panel.visible || hub.window.visible || link.busy || coordinator.pollingNeeded))
        [self refresh];
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    quitting = YES;
    if (!link.busy)
        return NSTerminateNow;
    awaitingQuit = YES;
    [link stop];
    return NSTerminateLater;
}
- (void)buildTest {
    testWindow = makeWindow(420, 270, [LD_APP_NAME stringByAppendingString:LDText(@" · Agent 验证")]);
    NSView *v = testWindow.contentView;
    testInfo = detail(v, @"", NSMakeRect(25, 210, 370, 42));
    codeLabel = label(v, @"", NSMakeRect(23, 137, 370, 62), 42, NSFontWeightBold);
    codeLabel.font = [NSFont monospacedDigitSystemFontOfSize:42 weight:NSFontWeightBold];
    codeLabel.textColor = accent();
    codeLabel.alignment = NSTextAlignmentCenter;
    entry = [[NSTextField alloc] initWithFrame:NSMakeRect(26, 81, 220, 38)];
    entry.font = [NSFont monospacedDigitSystemFontOfSize:20 weight:NSFontWeightMedium];
    entry.placeholderString = LDText(@"输入六位数字");
    entry.alignment = NSTextAlignmentCenter;
    [v addSubview:entry];
    verifyButton = button(v, LDText(@"验证"), self, @selector(verify:), NSMakeRect(254, 77, 144, 45));
    verifyButton.bezelColor = accent();
    testStatus = detail(v, @"", NSMakeRect(25, 13, 370, 49));
}
- (void)resetChallenge:(BOOL)closed {
    challengeToken = closed ? link.token : nil;
    code = [NSString stringWithFormat:@"%06u", arc4random_uniform(1000000)];
    codeLabel.stringValue = code;
    entry.stringValue = @"";
    verifyButton.enabled = YES;
    testInfo.stringValue = closed ? LDText(@"合盖验证 · 读取新数字，输入并点击「验证」。")
                                  : LDText(@"开盖验证 · 合盖满 30 秒后会生成新的六位数字。");
    testStatus.stringValue =
        closed ? LDText(@"正在等待合盖状态下的交互。") : LDText(@"开盖通过只证明当前桌面可以操作。");
}
- (void)prepareChallenge {
    if (link.busy && LDChallengeReady(event, link.token, device.snapshot, LDTime())) {
        [self resetChallenge:YES];
        challenged = YES;
        return;
    }
    challengeToken = link.token;
    challenged = NO;
    code = nil;
    verifyButton.enabled = NO;
    entry.stringValue = @"";
    NSInteger wait = MAX(0, 30 - [event[@"closedSeconds"] integerValue]);
    codeLabel.stringValue = clockString(wait);
    testInfo.stringValue = LDText(@"合盖验证 · 等待内屏持续在线 30 秒。");
    testStatus.stringValue = LDText(@"倒计时结束后再读取新的六位数字。");
}
- (void)showTest:(id)sender {
    if (!testWindow)
        [self buildTest];
    if (link.busy && device.lid == 1)
        [self prepareChallenge];
    else {
        [self resetChallenge:NO];
        challenged = NO;
    }
    [NSApp activate];
    [testWindow makeKeyAndOrderFront:nil];
    [testWindow makeFirstResponder:entry];
}
- (void)verify:(id)sender {
    if (!code)
        return;
    if (![entry.stringValue isEqual:code]) {
        [self resetChallenge:challengeToken != nil];
        testStatus.stringValue = LDText(@"数字未匹配，已刷新。");
        return;
    }
    NSDictionary *s = device.snapshot;
    BOOL closed = challenged && [challengeToken isEqual:link.token] && link.busy &&
                  LDChallengeReady(event, challengeToken, s, LDTime());
    if (!closed && (challengeToken || ![s[@"lid"] isEqual:@0])) {
        testStatus.stringValue = LDText(@"内屏或盖子状态已变化，未记录合盖通过。");
        return;
    }
    NSDate *now = NSDate.date;
    testStatus.stringValue =
        [NSString stringWithFormat:LDText(@"%@验证通过 · %@"), closed ? LDText(@"合盖") : LDText(@"开盖"),
                                   timeString(now)];
    if (closed && !LDWrite(@"verification.json", @{
            @"token" : challengeToken,
            @"at" : @((long long)now.timeIntervalSince1970),
            @"closedSeconds" : event[@"closedSeconds"] ?: @0,
            @"screen" : s[@"screen"]
        }))
        testStatus.stringValue = LDText(@"合盖验证通过，但记录写入失败。");
    else if (closed)
        [coordinator markInput];
    entry.stringValue = @"";
    code = nil;
    verifyButton.enabled = NO;
    codeLabel.stringValue = @"✓";
}
@end
int LDApp(void) {
    [NSApplication sharedApplication];
    LDController *controller = [LDController new];
    NSApp.delegate = controller;
    [NSApp run];
    return 0;
}
