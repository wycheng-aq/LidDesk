#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

typedef NS_ENUM(NSInteger, LDLogin) { LDUnknown, LDUnlocked, LDShielded, LDLocked };
LDLogin LDLoginState(NSDictionary *session, NSTimeInterval now);
double LDBatteryCelsius(id direct, id packCount, NSArray *packs);
double LDTime(void);
NSString *LDBootID(void);
NSString *LDDataFolder(void);
NSData *LDJSON(id object);
NSDictionary *LDRead(NSString *name);
BOOL LDWrite(NSString *name, NSDictionary *record);
BOOL LDRemove(NSString *name);
int LDClaim(void);
BOOL LDSameBoot(NSDictionary *record);

@interface LDDevice : NSObject
- (NSDictionary *)snapshot;
- (NSInteger)lid;
- (LDLogin)login;
- (double)brightness:(CGDirectDisplayID)display;
- (BOOL)setBrightness:(double)level display:(CGDirectDisplayID)display;
- (void)lockScreen;
- (NSString *)powerChimeSetting;
- (BOOL)pausePowerChime:(NSString *)original;
- (BOOL)restorePowerChime:(NSString *)original;
- (BOOL)playPowerChime;
- (NSDictionary *)audioOutput;
- (BOOL)setMuted:(BOOL)muted matching:(NSString *)identity;
- (BOOL)beginAssertions;
- (BOOL)beginSystemAssertion;
- (void)endAssertions;
- (int)setLidOverride:(BOOL)enable;
- (BOOL)listen:(void (^)(BOOL closed))handler;
- (void)stopListening;
@end
#ifdef LD_TEST
LDDevice *LDTestDevice(void);
#define LDMakeDevice() LDTestDevice()
#define LD_APP_NAME NSLocalizedString(@"LidDesk Lab · 模拟", nil)
#else
#define LDMakeDevice() [LDDevice new]
#define LD_APP_NAME @"LidDesk"
#endif
