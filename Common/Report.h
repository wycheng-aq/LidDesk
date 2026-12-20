#pragma once
#import <Foundation/Foundation.h>

// "pass" means that this specific observation was made. A report does not
// establish who entered the code, where it was read or how often an agent ran.
NSString *LDModel(void);
NSString *LDSystemVersion(void);
NSString *LDVersion(void);
NSDictionary *LDReport(NSDictionary *last, NSDictionary *verification);
BOOL LDVerifiedInput(NSDictionary *last, NSDictionary *verification);
NSDictionary *LDPublicCard(NSString *tool, NSDictionary *facts, NSDictionary *checks);
NSArray<NSString *> *LDReportKeys(void);
NSString *LDReportMarkdown(NSDictionary *report);
