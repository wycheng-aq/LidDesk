#pragma once
#import <Foundation/Foundation.h>

// The caller provides observations and a continuous clock. No power assertion,
// screen capture, keyboard injection or changes to the login state.
@interface LDTrial : NSObject
@property(readonly) BOOL closed, accepted, interrupted;
@property(readonly) NSInteger elapsed;
@property(readonly) NSString *code;
@property(readonly) NSDictionary *report;
- (void)sample:(NSDictionary *)snapshot now:(double)now;
- (BOOL)submit:(NSString *)answer sample:(NSDictionary *)snapshot now:(double)now;
- (void)interrupt;
@end
