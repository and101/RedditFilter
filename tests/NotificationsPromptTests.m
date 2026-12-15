// Run on macOS: ./tests/run.sh
#import <Foundation/Foundation.h>
#import "NotificationsPrompt.h"

static void Check(BOOL condition, NSString *message) {
  if (!condition) {
    NSLog(@"FAIL: %@", message);
    exit(1);
  }
}

int main(void) {
  @autoreleasepool {
    NSString *mangled = @"_TtC45Notifications_NotificationsPrompting_Internal31RequestPermissionViewController";
    NSString *qualified = @"Notifications_NotificationsPrompting_Internal.RequestPermissionViewController";

    RFSetHideNotificationsPrompt(NO);
    Check(!RFShouldHideNotificationsPrompt(mangled), @"Leave Reddit's prompt alone by default");
    Check(!RFShouldHideNotificationsPrompt(qualified), @"Leave the qualified class name alone by default");

    RFSetHideNotificationsPrompt(YES);
    Check(RFShouldHideNotificationsPrompt(mangled), @"Hide the mangled notifications prompt class");
    Check(RFShouldHideNotificationsPrompt(qualified), @"Hide the module-qualified notifications prompt class");
    Check(!RFShouldHideNotificationsPrompt(@"UIAlertController"), @"Leave alerts alone");
    Check(!RFShouldHideNotificationsPrompt(@"FeedFilterSettingsViewController"), @"Leave RedditFilter's own screens alone");
    Check(!RFShouldHideNotificationsPrompt(@"RequestPermissionViewController"), @"Only hide Reddit's own class");
    Check(!RFShouldHideNotificationsPrompt(nil) && !RFShouldHideNotificationsPrompt(@""), @"Ignore a missing class name");
    NSLog(@"NotificationsPromptTests passed");
  }
  return 0;
}
