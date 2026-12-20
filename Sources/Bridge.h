#pragma once
#import <Foundation/Foundation.h>

// One same-user, same-executable, length-delimited JSON request per connection.
// Nothing here listens on a network interface.
typedef NSDictionary * (^LDBridgeHandler)(NSDictionary *request);
BOOL LDServe(LDBridgeHandler handler);
void LDShutdownBridge(void);
int LDCallBridge(void);
