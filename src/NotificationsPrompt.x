// Reddit's own prompt asking to turn notifications on. It is a screen of its own
// (NotificationsPrompting's RequestPermissionViewController), shown before iOS asks for permission, both
// when Reddit prompts at launch and for its re-prompts. Its text comes from Reddit's assets, so the
// screen's class is matched rather than its wording, and the system permission prompt isn't touched.
// Answering "Not now" runs the screen's own cancel action, so Reddit carries on as if it had been shown.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import "PreferenceKeys.h"
#import "NotificationsPrompt.h"

%hook UIViewController

- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
  if (!RFShouldHideNotificationsPrompt(NSStringFromClass(controller.class))) {
    %orig;
    return;
  }
  // The screen has its completion block by the time it's presented, and its cancel action answers the
  // block with NO and dismisses itself. It isn't on screen, so the dismissal does nothing.
  dispatch_async(dispatch_get_main_queue(), ^{
    UIViewController *prompt = controller;
    SEL cancel = NSSelectorFromString(@"cancelButtonAction");
    if ([prompt respondsToSelector:cancel]) ((void (*)(id, SEL))objc_msgSend)(prompt, cancel);
    if (completion) completion();
  });
}
%end

%ctor {
  %init;
  RFSetHideNotificationsPrompt([NSUserDefaults.standardUserDefaults boolForKey:kRedditFilterNotificationsPrompt]);
}
