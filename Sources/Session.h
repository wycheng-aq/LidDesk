#import "Device.h"
enum { LDContinuous = -1 };
extern NSString *const LDPending;
extern NSString *const LDLast;
NSString *LDCheck(NSDictionary *snapshot, BOOL starting);
NSString *LDCheckResume(NSDictionary *snapshot, NSNumber *panel);
BOOL LDChallengeReady(NSDictionary *event, NSString *token, NSDictionary *snapshot, double now);
BOOL LDStalePending(NSDictionary *record);
BOOL LDValidRecord(NSDictionary *record);
typedef void (^LDEvent)(NSDictionary *event);

@interface LDSession : NSObject
@property(readonly) BOOL running;
@property(readonly) BOOL closed;
@property(readonly) BOOL ready;
@property(readonly) NSDictionary *result;
- (instancetype)initWithDevice:(LDDevice *)device token:(NSString *)token event:(LDEvent)event;
- (BOOL)begin:(int)seconds now:(double)now;
- (BOOL)begin:(int)seconds now:(double)now until:(double)limit;
- (void)tick:(double)now;
- (void)stop:(NSString *)reason;
- (void)recover:(NSDictionary *)record;
@end
