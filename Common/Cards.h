#pragma once
#import <Cocoa/Cocoa.h>
#import "Report.h"
#define LDT(k) NSLocalizedString((k), nil)
NSTextField *LDLabel(NSView *v, NSString *title, NSRect frame, CGFloat size, NSFontWeight weight);
NSButton *LDButton(NSView *v, NSString *title, id target, SEL action, NSRect frame);
NSWindow *LDWindow(CGFloat width, CGFloat height, NSString *title);
void LDCredits(NSView *parent, CGFloat y);
void LDAbout(void);
NSData *LDCardPNG(NSDictionary *report);
@interface LDCardWindow : NSObject
@property(readonly) NSWindow *window;
- (void)present:(NSDictionary *)report;
- (void)update:(NSDictionary *)report;
@end
