#import "NotificationsPrompt.h"

static BOOL gHideNotificationsPrompt;

// Reddit's screen for asking to turn notifications on (NotificationsPrompting's
// RequestPermissionViewController). It is the same in every language, and Swift's runtime class name is
// the mangled one; the metadata also has the module-qualified spelling.
static NSString *const kRFNotificationPromptClass =
    @"_TtC45Notifications_NotificationsPrompting_Internal31RequestPermissionViewController";
static NSString *const kRFNotificationPromptTypeName =
    @"Notifications_NotificationsPrompting_Internal.RequestPermissionViewController";

void RFSetHideNotificationsPrompt(BOOL hide) {
  gHideNotificationsPrompt = hide;
}

BOOL RFShouldHideNotificationsPrompt(NSString *className) {
  if (!gHideNotificationsPrompt || !className.length) return NO;
  return [className isEqualToString:kRFNotificationPromptClass] ||
         [className isEqualToString:kRFNotificationPromptTypeName];
}
