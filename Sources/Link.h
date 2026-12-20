#import "Session.h"
int LDWorker(NSString *token, int duration, BOOL recover, double limit);
int LDProbe(void);
@interface LDLink : NSObject
@property(readonly) BOOL busy;
@property(readonly) NSString *token;
@property(readonly) pid_t childPID;
- (instancetype)initWithEvent:(LDEvent)event;
- (void)start:(int)duration;
// Only interactive sessions can resume. Probes and recovery are one-shot.
- (void)startTimed:(int)duration device:(LDDevice *)device;
- (void)restorePending;
- (void)update;
- (void)stop;
@end
