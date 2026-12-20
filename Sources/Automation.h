#pragma once
#import "Tasks.h"
#import "Link.h"
NSDictionary *LDSettings(void);
NSDictionary *LDDefaults(void);
BOOL LDValidSettings(NSDictionary *settings);
BOOL LDWithinHours(NSString *hours, NSInteger minute);
NSArray *LDMatches(NSDictionary *settings, NSDictionary *context);
NSDictionary *LDContext(NSDictionary *settings, NSDictionary *snapshot);

@interface LDCoordinator : NSObject
@property(readonly) LDTasks *tasks;
@property(readonly) NSDictionary *settings, *activePolicy;
@property(readonly) NSArray *history, *matches;
@property(readonly) NSString *owner;
@property(readonly) BOOL automatic, following, pollingNeeded;
@property(readonly) NSInteger pendingRelease;
@property(copy) void (^changed)(void);
- (instancetype)initWithLink:(LDLink *)link device:(LDDevice *)device;
- (BOOL)configure:(NSDictionary *)settings;
- (BOOL)setRulesEnabled:(BOOL)enabled;
- (BOOL)followCurrent;
- (void)record:(NSDictionary *)event;
- (NSDictionary *)command:(NSDictionary *)request;
- (void)tick;
- (void)cancel;
- (void)eraseHistory;
- (NSDictionary *)status;
- (BOOL)readyForSnapshot:(NSDictionary *)snapshot;
- (void)markInput;
@end
