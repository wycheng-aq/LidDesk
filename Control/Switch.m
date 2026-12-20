#import <Cocoa/Cocoa.h>
#import "Switch.h"

// This launch target can be selected by the built-in Open App control. It has
// no permissions, power code, URL handlers, scripts or persistent background role.
@interface SwitchController : NSObject <NSApplicationDelegate>
@end
@implementation SwitchController {
    NSString *ticket;
    NSTimer *retry;
    int attempts;
    BOOL done;
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    ticket = NSUUID.UUID.UUIDString;
    NSURL *mainURL = [NSBundle.mainBundle.bundleURL.URLByDeletingLastPathComponent
        URLByAppendingPathComponent:@"LidDesk.app"];
    if (![[NSBundle bundleWithURL:mainURL].bundleIdentifier isEqual:LDMainBundle]) {
        [self fail:@"请把 LidDesk 和 LidDesk Switch 放在同一文件夹。"];
        return;
    }
    [NSDistributedNotificationCenter.defaultCenter
               addObserver:self
                  selector:@selector(accepted:)
                      name:LDAccepted
                    object:ticket
        suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
    for (NSRunningApplication *app in
         [NSRunningApplication runningApplicationsWithBundleIdentifier:LDMainBundle]) {
        if ([app.bundleURL.path isEqual:mainURL.path] && !app.terminated) {
            [self connect];
            return;
        }
    }
    NSWorkspaceOpenConfiguration *config = [NSWorkspaceOpenConfiguration configuration];
    config.activates = NO;
    config.arguments = @[ @"--control-launch" ];
    [NSWorkspace.sharedWorkspace
        openApplicationAtURL:mainURL
               configuration:config
           completionHandler:^(NSRunningApplication *application, NSError *error) {
               dispatch_async(dispatch_get_main_queue(), ^{
                   if (application && !error && [application.bundleURL.path isEqual:mainURL.path])
                       [self connect];
                   else
                       [self fail:@"无法启动同一目录中的 LidDesk，请打开主程序检查。"];
               });
           }];
}
- (void)connect {
    retry = [NSTimer scheduledTimerWithTimeInterval:0.15
                                             target:self
                                           selector:@selector(sendRequest:)
                                           userInfo:nil
                                            repeats:YES];
    [self sendRequest:nil];
}
- (void)sendRequest:(NSTimer *)timer {
    if (done)
        return;
    if (++attempts > 35) {
        [self fail:@"LidDesk 没有响应。请在主程序检查当前会话状态。"];
        return;
    }
    [NSDistributedNotificationCenter.defaultCenter postNotificationName:LDRequest
                                                                 object:ticket
                                                               userInfo:@{@"pid" : @(getpid())}
                                                     deliverImmediately:YES];
}
- (void)accepted:(NSNotification *)note {
    done = YES;
    [retry invalidate];
    [NSApp terminate:nil];
}
- (void)fail:(NSString *)text {
    done = YES;
    [retry invalidate];
    NSLog(@"LidDesk Switch: %@", NSLocalizedString(text, nil));
    [NSApp terminate:nil];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        SwitchController *controller = [SwitchController new];
        NSApp.delegate = controller;
        [NSApp run];
        return 0;
    }
}
