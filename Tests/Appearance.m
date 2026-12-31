// Offscreen AppKit checks, built as a separate test bundle with a fake device.
#ifndef LD_TEST
#error Only for the appearance test
#endif
#import "App.m"
#define REQUIRE(expr)                                                                                      \
    do {                                                                                                   \
        if (!(expr)) {                                                                                     \
            NSLog(@"Failed: %s", #expr);                                                                   \
            abort();                                                                                       \
        }                                                                                                  \
    } while (0)
#import "Fake.h"

LDDevice *LDTestDevice(void) { return [Fake new]; }

@interface PreviewLink : LDLink
@end
@implementation PreviewLink
- (BOOL)busy {
    return YES;
}
@end

static void render(NSWindow *window, NSString *path) {
    [window.effectiveAppearance performAsCurrentDrawingAppearance:^{
        NSView *view = window.contentView;
        view.wantsLayer = YES;
        view.layer.backgroundColor = NSColor.windowBackgroundColor.CGColor;
        [view layoutSubtreeIfNeeded];
        NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
        [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
        NSData *data = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        REQUIRE([data writeToFile:path atomically:YES]);
    }];
}

int main(int argc, char **argv) {
    @autoreleasepool {
        REQUIRE(argc == 4);
        [NSApplication sharedApplication];
        NSString *prefix = @(argv[1]);
        BOOL en = [prefix.lastPathComponent isEqual:@"en"];
        REQUIRE([LDText(@"深色") isEqual:en ? @"Dark" : @"深色"]);
        LDController *controller = [LDController new];
        Fake *f = [Fake new];
        f.s[@"width"] = @1440;
        f.s[@"height"] = @900;
        f.s[@"ac"] = @YES;
        [controller setValue:f forKey:@"device"];
        [controller buildPanel];
        [controller buildTest];
        [controller resetChallenge:NO];
        PreviewLink *link = [PreviewLink new];
        [controller setValue:link forKey:@"link"];
        LDCoordinator *model = [[LDCoordinator alloc] initWithLink:link device:f];
        [controller setValue:model forKey:@"coordinator"];
        [model eraseHistory];
        [model.tasks acquire:@"run" seconds:3600 now:LDTime()];
        [model.tasks observe:@{
            @"event" : @"start",
            @"session" : @"00000000000000000000000000000000",
            @"source" : @"codex"
        }
                         now:LDTime()];
        LDHub *hub = [[LDHub alloc] initWithCoordinator:model];
        NSDictionary *fields = [hub valueForKey:@"fields"];
        NSButton *chime = (NSButton *)fields[@"powerChime"];
        REQUIRE(chime && chime.fittingSize.width <= chime.frame.size.width);
        chime.state = NSControlStateValueOn;
        [(NSButton *)[hub valueForKey:@"saveButton"] performClick:nil];
        REQUIRE([model.settings[@"powerChime"] boolValue] && [LDRead(@"options.json")[@"powerChime"] boolValue]);
        [(NSButton *)fields[@"agents"] performClick:nil];
        REQUIRE([(NSButton *)fields[@"observe"] state] == NSControlStateValueOn);
        [(NSButton *)fields[@"mute"] performClick:nil];
        [(NSButton *)fields[@"sound"] performClick:nil];
        REQUIRE([(NSButton *)fields[@"mute"] state] == NSControlStateValueOff);
        [(NSButton *)fields[@"sound"] performClick:nil];
        [hub.window.contentView layoutSubtreeIfNeeded];
        [model setValue:@1 forKey:@"sessionPanel"];
        [controller receive:@{
            @"state" : @"armed",
            @"message" : @"可合盖 · 仅限通风桌面",
            @"sampleTime" : @(LDTime() - 5),
            @"device" : f.snapshot
        }];
        REQUIRE([[[controller valueForKey:@"stateBadge"] stringValue] isEqual:LDT(@"等待确认")]);
        [controller receive:@{
            @"state" : @"armed",
            @"message" : @"可合盖 · 仅限通风桌面",
            @"sampleTime" : @(LDTime()),
            @"device" : f.snapshot
        }];
        REQUIRE([[[controller valueForKey:@"stateBadge"] stringValue] isEqual:LDT(@"持续运行")]);
        NSPopUpButton *picker = [controller valueForKey:@"appearancePicker"];
        NSWindow *panel = [controller valueForKey:@"panel"];
        NSWindow *test = [controller valueForKey:@"testWindow"];
        for (NSInteger mode = LDLight; mode <= LDDark; mode++) {
            [picker selectItemAtIndex:mode];
            [controller changeAppearance:picker];
            REQUIRE(savedAppearance() == mode);
            NSAppearanceName expected = mode == LDLight ? NSAppearanceNameAqua : NSAppearanceNameDarkAqua;
            REQUIRE([panel.effectiveAppearance.name isEqual:expected]);
            REQUIRE([test.effectiveAppearance.name isEqual:expected]);
            NSString *out = [prefix stringByAppendingString:mode == LDLight ? @"-light" : @"-dark"];
            render(panel, [out stringByAppendingString:@".png"]);
            render(test, [out stringByAppendingString:@"-test.png"]);
            for (NSInteger i = 0; i < 5; i++) {
                [hub selectPage:i];
                [hub.window.contentView setNeedsDisplay:YES];
                render(hub.window, [out stringByAppendingFormat:@"-hub%ld.png", (long)i]);
            }
        }
        NSMenuItem *system = [NSMenuItem new];
        system.tag = LDSystem;
        [controller changeAppearance:system];
        REQUIRE(NSApp.appearance == nil && picker.indexOfSelectedItem == LDSystem);
        REQUIRE(!f.calls.count);
        NSLog(@"PASS %@ appearance changes and system reset", prefix.lastPathComponent);
    }
    return 0;
}
