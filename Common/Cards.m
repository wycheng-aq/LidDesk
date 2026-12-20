#import "Cards.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
static NSString *const repoURL = @"https://github.com/wycheng-aq/LidDesk";
static NSString *const authorURL = @"https://github.com/wycheng-aq";
NSTextField *LDLabel(NSView *v, NSString *title, NSRect f, CGFloat size, NSFontWeight weight) {
    NSTextField *l = [NSTextField labelWithString:title];
    l.frame = f;
    l.font = [NSFont systemFontOfSize:size weight:weight];
    l.lineBreakMode = NSLineBreakByTruncatingTail;
    [v addSubview:l];
    return l;
}
NSButton *LDButton(NSView *v, NSString *title, id target, SEL action, NSRect frame) {
    NSButton *b = [NSButton buttonWithTitle:title target:target action:action];
    b.frame = frame;
    [v addSubview:b];
    return b;
}
NSWindow *LDWindow(CGFloat w, CGFloat h, NSString *title) {
    NSWindow *window =
        [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, w, h)
                                    styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
    window.title = title;
    window.releasedWhenClosed = NO;
    [window center];
    return window;
}
static NSMutableAttributedString *credits(void) {
    NSString *text = [NSString stringWithFormat:@"LidDesk  %@    ·    wycheng    ·    %@    ·    MIT",
                                                LDVersion(), LDT(@"项目仓库")];
    NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
    p.alignment = NSTextAlignmentCenter;
    NSMutableAttributedString *s = [[NSMutableAttributedString alloc]
        initWithString:text
            attributes:@{
                NSParagraphStyleAttributeName : p,
                NSForegroundColorAttributeName : NSColor.secondaryLabelColor,
                NSFontAttributeName : [NSFont systemFontOfSize:12]
            }];
    for (NSArray *pair in @[
             @[ @"wycheng", authorURL ], @[ LDT(@"项目仓库"), repoURL ],
             @[ @"MIT", [repoURL stringByAppendingString:@"/blob/main/LICENSE"] ]
         ]) {
        [s addAttributes:@{
            NSLinkAttributeName : [NSURL URLWithString:pair[1]],
            NSForegroundColorAttributeName : NSColor.linkColor
        }
                   range:[text rangeOfString:pair[0]]];
    }
    return s;
}
void LDCredits(NSView *parent, CGFloat y) {
    NSTextField *l =
        LDLabel(parent, @"", NSMakeRect(8, y, parent.bounds.size.width - 16, 19), 12, NSFontWeightRegular);
    l.selectable = YES;
    l.allowsEditingTextAttributes = YES;
    l.attributedStringValue = credits();
    l.alignment = NSTextAlignmentCenter;
}
void LDAbout(void) {
    [NSApp activate];
    [NSApp orderFrontStandardAboutPanelWithOptions:@{
        NSAboutPanelOptionCredits : credits(),
        @"Copyright" : @"Copyright © 2026 wycheng (wycheng-aq)"
    }];
}
static NSColor *rgb(unsigned c) {
    return [NSColor colorWithSRGBRed:((c >> 16) & 255) / 255.0
                               green:((c >> 8) & 255) / 255.0
                                blue:(c & 255) / 255.0
                               alpha:1];
}
static void drawLine(NSString *s, CGFloat x, CGFloat top, CGFloat width, CGFloat size, NSFontWeight weight,
                     unsigned color, NSTextAlignment alignment) {
    NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
    p.alignment = alignment;
    p.lineBreakMode = NSLineBreakByTruncatingTail;
    NSDictionary *a = @{
        NSFontAttributeName : [NSFont systemFontOfSize:size weight:weight],
        NSForegroundColorAttributeName : rgb(color),
        NSParagraphStyleAttributeName : p
    };
    [s drawInRect:NSMakeRect(x, top, width, ceil(size * 1.6)) withAttributes:a];
}
@interface LDCardView : NSView
@property(copy) NSDictionary *report;
@end
@implementation LDCardView
- (BOOL)isFlipped {
    return YES;
}
- (void)drawRect:(NSRect)dirty {
    NSDictionary *r = self.report;
    NSBezierPath *bg = [NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:18 yRadius:18];
    [rgb(0x132442) setFill];
    [bg fill];
    [NSGraphicsContext saveGraphicsState];
    [bg addClip];
    [[NSBezierPath bezierPathWithRect:NSMakeRect(0, 0, 520, 87)] addClip];
    for (int j = 0; j < 4; j++) {
        CGFloat radius = 42 + j * 16;
        NSBezierPath *circle = [NSBezierPath
            bezierPathWithOvalInRect:NSMakeRect(439 - radius, 87 - radius, 2 * radius, 2 * radius)];
        if (j == 0) {
            NSGradient *sun = [[NSGradient alloc] initWithStartingColor:rgb(0xffc978)
                                                            endingColor:rgb(0xff7845)];
            [sun drawInBezierPath:circle angle:90];
        } else {
            [rgb(0x30486a) setStroke];
            [circle stroke];
        }
    }
    [NSGraphicsContext restoreGraphicsState];
    drawLine(r[@"tool"] ?: @"LidDesk", 26, 18, 310, 14, NSFontWeightSemibold, 0xffb578,
             NSTextAlignmentLeft);
    drawLine(LDT(@"单次合盖记录"), 26, 41, 350, 24, NSFontWeightBold, 0xffffff, NSTextAlignmentLeft);
    if (!r) {
        drawLine(LDT(@"尚无合盖结果"), 0, 190, 520, 18, NSFontWeightMedium, 0xffffff,
                 NSTextAlignmentCenter);
        drawLine(LDT(@"开盖后，这里会显示上次的检测结果。"), 0, 225, 520, 14, NSFontWeightRegular, 0xb9c9ef,
                 NSTextAlignmentCenter);
        return;
    }
    [rgb(0x354966) setFill];
    NSRectFill(NSMakeRect(0, 87, 520, 1));
    NSString *power =
        @{@"ac" : LDT(@"接电"), @"battery" : LDT(@"电池"), @"mixed" : LDT(@"供电切换")}[r[@"power"]]
            ?: LDT(@"未知");
    NSString *duration = [NSString stringWithFormat:LDT(@"合盖 %@ 秒"), r[@"seconds"]];
    NSString *hardware =
        [NSString stringWithFormat:@"%@  ·  macOS %@  ·  %@", r[@"model"], r[@"macOS"], power];
    drawLine(hardware, 26, 102, 319, 13, NSFontWeightMedium, 0xbccde3, NSTextAlignmentLeft);
    drawLine(duration, 339, 102, 155, 13, NSFontWeightSemibold, 0xffc187, NSTextAlignmentRight);
    NSArray *labels = @[
        LDT(@"持续采样"), LDT(@"内屏采样在线"), LDT(@"新数字输入"), LDT(@"开盖锁屏"), LDT(@"亮度恢复"),
        LDT(@"合盖控制释放")
    ];
    NSDictionary *values = @{
        @"pass" : LDT(@"通过"),
        @"unknown" : LDT(@"未确认"),
        @"failed" : LDT(@"未通过"),
        @"skipped" : LDT(@"未测")
    };
    NSInteger i = 0;
    for (NSString *k in LDReportKeys()) {
        CGFloat y = 137 + i * 34;
        NSString *state = r[@"checks"][k];
        unsigned color = [state isEqual:@"pass"]     ? 0x6be0c7
                         : [state isEqual:@"failed"] ? 0xff986e
                                                     : 0xa9b9d5;
        [rgb(color) setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(27, y + 7, 7, 7)] fill];
        drawLine(labels[i++], 46, y, 282, 15, NSFontWeightRegular, 0xf4f6ff, NSTextAlignmentLeft);
        drawLine(values[state] ?: LDT(@"未确认"), 320, y, 174, 15, NSFontWeightSemibold, color,
                 NSTextAlignmentRight);
    }
    [rgb(0x354966) setFill];
    NSRectFill(NSMakeRect(26, 345, 468, 1));
    drawLine(LDT(@"仅限本次观察。无法证明截图来源、操作者或系统睡眠。"), 26, 358, 468, 12,
             NSFontWeightRegular, 0xc6d3e6, NSTextAlignmentLeft);
    drawLine([NSString stringWithFormat:@"github.com/wycheng-aq/LidDesk   ·   v%@", r[@"version"]], 26, 383,
             330, 12, NSFontWeightMedium, 0xffbd88, NSTextAlignmentLeft);
    if ([r[@"batteryDrop"] isKindOfClass:NSNumber.class]) {
        drawLine([NSString stringWithFormat:@"Δ  %+d pp", -[r[@"batteryDrop"] intValue]], 360, 383, 133, 12,
                 NSFontWeightMedium, 0xbccde3, NSTextAlignmentRight);
    }
}
@end
NSData *LDCardPNG(NSDictionary *report) {
    if (!report)
        return nil;
    LDCardView *card = [[LDCardView alloc] initWithFrame:NSMakeRect(0, 0, 520, 420)];
    card.report = report;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                    pixelsWide:1040
                                                                    pixelsHigh:840
                                                                 bitsPerSample:8
                                                               samplesPerPixel:4
                                                                      hasAlpha:YES
                                                                      isPlanar:NO
                                                                colorSpaceName:NSCalibratedRGBColorSpace
                                                                   bytesPerRow:0
                                                                  bitsPerPixel:0];
    rep.size = card.bounds.size;
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    NSAffineTransform *t = [NSAffineTransform transform];
    [t translateXBy:0 yBy:420];
    [t scaleXBy:1 yBy:-1];
    [t concat];
    // AppKit text drawing follows the flippedness of the current context.
    NSGraphicsContext.currentContext =
        [NSGraphicsContext graphicsContextWithCGContext:NSGraphicsContext.currentContext.CGContext
                                                flipped:YES];
    [card drawRect:card.bounds];
    [NSGraphicsContext restoreGraphicsState];
    return [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}
@implementation LDCardWindow {
    LDCardView *preview;
    NSButton *copyButton, *pngButton, *jsonButton;
}
- (instancetype)init {
    if ((self = [super init])) {
        _window = LDWindow(560, 510, LDT(@"单次合盖记录"));
        NSView *v = _window.contentView;
        preview = [[LDCardView alloc] initWithFrame:NSMakeRect(20, 72, 520, 420)];
        [v addSubview:preview];
        copyButton =
            LDButton(v, LDT(@"复制 Markdown"), self, @selector(copyReport:), NSMakeRect(15, 21, 175, 34));
        pngButton = LDButton(v, LDT(@"存储 PNG…"), self, @selector(save:), NSMakeRect(271, 21, 137, 34));
        jsonButton = LDButton(v, LDT(@"存储 JSON…"), self, @selector(save:), NSMakeRect(407, 21, 137, 34));
    }
    return self;
}
- (void)update:(NSDictionary *)report {
    preview.report = report;
    preview.needsDisplay = YES;
    copyButton.title = LDT(@"复制 Markdown");
    copyButton.enabled = pngButton.enabled = jsonButton.enabled = report != nil;
}
- (void)present:(NSDictionary *)report {
    [self update:report];
    [NSApp activate];
    [_window makeKeyAndOrderFront:nil];
}
- (void)copyReport:(id)sender {
    [NSPasteboard.generalPasteboard clearContents];
    if ([NSPasteboard.generalPasteboard setString:LDReportMarkdown(preview.report)
                                          forType:NSPasteboardTypeString])
        copyButton.title = LDT(@"已复制");
}
- (void)save:(id)sender {
    BOOL png = sender == pngButton;
    NSDictionary *report = preview.report;
    NSSavePanel *save = NSSavePanel.savePanel;
    save.nameFieldStringValue = png ? @"LidDesk.png" : @"LidDesk.json";
    save.allowedContentTypes = @[ png ? UTTypePNG : UTTypeJSON ];
    [save beginSheetModalForWindow:_window
                 completionHandler:^(NSModalResponse response) {
                     if (response != NSModalResponseOK)
                         return;
                     NSData *bytes =
                         png ? LDCardPNG(report)
                             : [NSJSONSerialization
                                   dataWithJSONObject:report
                                              options:NSJSONWritingSortedKeys | NSJSONWritingPrettyPrinted
                                                error:nil];
                     if (![bytes writeToURL:save.URL atomically:YES])
                         self->_window.title = LDT(@"存储失败");
                 }];
}
@end
