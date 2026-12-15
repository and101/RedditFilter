// Reddit's own prompts asking to turn notifications on, shown before iOS asks for permission: at launch,
// after a few launches, and after things like commenting or following a post. They're ordinary alerts, so
// they're told apart by their words, read from Reddit's string files so it works in every language. A
// full-screen version has a class of its own. Hiding one answers "Not now" for the user, which is what
// Reddit waits for and records. Anything that isn't certainly one of them is shown as normal.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import "PreferenceKeys.h"
#import "NotificationsPrompt.h"

// What answers "Not now" to this prompt, or nil if it isn't one.
static dispatch_block_t RFNotNowAnswer(UIViewController *controller) {
  if (RFIsNotificationsPromptClass(NSStringFromClass(controller.class))) {
    SEL cancel = NSSelectorFromString(@"cancelButtonAction");
    if (![controller respondsToSelector:cancel]) return nil;
    return ^{ ((void (*)(id, SEL))objc_msgSend)(controller, cancel); };
  }
  if (![controller isKindOfClass:UIAlertController.class]) return nil;
  UIAlertController *alert = (UIAlertController *)controller;
  if (alert.actions.count < 2) return nil;
  static RFNotificationsPromptTexts *texts;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ texts = [[RFNotificationsPromptTexts alloc] initWithAppPath:NSBundle.mainBundle.bundlePath]; });
  NSMutableArray<NSString *> *buttons = [NSMutableArray array];
  for (UIAlertAction *action in alert.actions) [buttons addObject:action.title ?: @""];
  NSUInteger index = [texts notNowIndexForTitle:alert.title message:alert.message buttons:buttons];
  if (index == NSNotFound) return nil;
  UIAlertAction *notNow = alert.actions[index];
  void (^handler)(UIAlertAction *) = nil;
  @try {
    handler = [notNow valueForKey:@"handler"];
  } @catch (NSException *exception) {
  }
  // Without its handler, Reddit would wait for an answer that never comes.
  if (!handler) return nil;
  // Keeps the alert until then: Reddit gives its own answer if the alert goes before it's answered.
  return ^{
    handler(notNow);
    (void)alert;
  };
}

%hook UIViewController

- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
  dispatch_block_t notNow = RFHidesNotificationsPrompt() ? RFNotNowAnswer(controller) : nil;
  if (!notNow) {
    %orig;
    return;
  }
  // Later, as if it had been shown and tapped.
  dispatch_async(dispatch_get_main_queue(), ^{
    if (completion) completion();
    notNow();
  });
}
%end

%ctor {
  %init;
  RFSetHideNotificationsPrompt([NSUserDefaults.standardUserDefaults boolForKey:kRedditFilterNotificationsPrompt]);
}
