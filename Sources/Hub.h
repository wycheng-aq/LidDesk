#import "Cards.h"
#import "Automation.h"
@interface LDHub : NSObject
@property(readonly) NSWindow *window;
- (instancetype)initWithCoordinator:(LDCoordinator *)coordinator;
- (void)show;
- (void)update;
- (void)selectPage:(NSInteger)index;
@end
