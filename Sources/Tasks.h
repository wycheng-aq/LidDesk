#pragma once
#import <Foundation/Foundation.h>

// Main-thread-only. A process may have multiple conversations, turns and children.
// Opaque identifiers and renewal handles are memory-only.
@interface LDTasks : NSObject
@property(readonly) NSInteger activeCount;
@property(readonly) NSInteger leaseCount;
@property(readonly) NSInteger agentCount;
@property(readonly) NSArray *publicRows;
@property(readonly) NSString *lastTransition;
- (NSString *)acquire:(NSString *)kind seconds:(NSInteger)limit now:(double)now;
- (BOOL)hasLease:(NSString *)identifier;
- (BOOL)renew:(NSString *)identifier now:(double)now;
- (BOOL)releaseLease:(NSString *)identifier;
- (BOOL)observe:(NSDictionary *)event now:(double)now;
- (void)advance:(double)now;
- (void)cancelAll;
- (void)cancelLeases;
- (void)clearAgents;
- (BOOL)hasFreshWork;
@end
