#import "Link.h"
#import "Bridge.h"
#import "Report.h"
#import "../Control/LiveState.h"
#include <sys/stat.h>
int LDApp(void);
int main(int argc, char **argv) {
    @autoreleasepool {
        umask(0077);
        if (argc == 2 && !strcmp(argv[1], "--doctor")) {
            NSData *bytes = LDJSON(LDReadiness(LDMakeDevice().snapshot, LDRead(LDPending)));
            fwrite(bytes.bytes, 1, bytes.length, stdout);
            putchar('\n');
            return 0;
        }
        if (argc == 2 && !strcmp(argv[1], "--public-report")) {
            id card = LDReport(LDRead(@"last-closed.json"), LDRead(@"verification.json")) ?: NSNull.null;
            NSData *bytes = LDJSON(@{@"ok" : @YES, @"report" : card});
            fwrite(bytes.bytes, 1, bytes.length, stdout);
            putchar('\n');
            return 0;
        }
        if (argc == 2 && !strcmp(argv[1], "--bridge"))
            return LDCallBridge();
        if ((argc == 4 || argc == 5) &&
            (!strcmp(argv[1], "--worker") || !strcmp(argv[1], "--restore-worker")))
            return LDWorker(@(argv[2]), atoi(argv[3]), !strcmp(argv[1], "--restore-worker"),
                            argc == 5 ? strtod(argv[4], NULL) : 0);
        if (argc == 2 && !strcmp(argv[1], "--status")) {
            NSDictionary *s = LDMakeDevice().snapshot;
            NSDictionary *r = LDRead(LDPending);
            NSDictionary *info = @{
                @"device" : s,
                @"preflight" : LDCheck(s, YES) ?: @"ok",
                @"pending" : @(r != nil),
                @"sameBoot" : @(LDSameBoot(r)),
                @"controlOn" : @(LDControlIsOn()),
                @"lastClosed" : LDRead(@"last-closed.json") ?: @{},
                @"last" : LDRead(LDLast) ?: @{},
                @"lastVerification" : LDRead(@"verification.json") ?: @{}
            };
            puts([[NSString alloc] initWithData:LDJSON(info) encoding:NSUTF8StringEncoding].UTF8String);
            return 0;
        }
        if (argc == 2 && !strcmp(argv[1], "--probe"))
            return LDProbe();
        if (argc != 1 && !(argc == 2 && !strcmp(argv[1], "--control-launch"))) {
            fprintf(stderr, "Usage: LidDesk [--doctor | --status | --public-report | --probe]\n");
            return 2;
        }
        return LDApp();
    }
}
