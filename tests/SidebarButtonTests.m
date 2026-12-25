// Runs in the iOS Simulator from tests/run-sim.sh, which passes Settings.x through Logos and includes it here:
// holding the sidebar button opens RedditFilter with Liquid Glass and without, where it's another class. And
// the button on Reddit's Settings screen without it.
#import <UIKit/UIKit.h>

void RFWarmIcons(void) {}
BOOL RFLiquidGlassIsOn(void) { return NO; }

__attribute__((objc_runtime_name("RPLComponents.RPLTopAppBarButton")))
@interface RFTestTopBarButton : UIControl
@end
@implementation RFTestTopBarButton
@end
__attribute__((objc_runtime_name("RPLComponents.RPLButton")))
@interface RFTestPlainButton : UIControl
@end
@implementation RFTestPlainButton
@end

#include SETTINGS_SOURCE

static void Check(BOOL condition, NSString *message) {
  if (!condition) {
    NSLog(@"FAIL: %@", message);
    exit(1);
  }
}

static NSUInteger Holds(UIView *button) {
  NSUInteger count = 0;
  for (UIGestureRecognizer *recognizer in button.gestureRecognizers) count += recognizer.delegate == RFSidebarLongPress.shared;
  return count;
}

int main(void) {
  @autoreleasepool {
    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 400, 800)];
    for (Class type in @[ RFTestTopBarButton.class, RFTestPlainButton.class ]) {
      UIView *button = [[type alloc] initWithFrame:CGRectMake(0, 0, 44, 44)];
      button.accessibilityIdentifier = kRFSidebarButtonID;
      [window addSubview:button];
      Check(Holds(button) == 1, [NSString stringWithFormat:@"Hold the sidebar button (%@)", type]);
      Check([[button.accessibilityCustomActions valueForKey:@"name"] isEqual:@[ @"Open RedditFilter" ]], @"The same for VoiceOver");
      [button removeFromSuperview];
      [window addSubview:button];
      Check(Holds(button) == 1 && button.accessibilityCustomActions.count == 1, @"Added once");
    }
    UIView *other = [[RFTestPlainButton alloc] initWithFrame:CGRectMake(0, 0, 44, 44)];
    [window addSubview:other];
    Check(!other.gestureRecognizers.count && !other.accessibilityCustomActions.count, @"Leave Reddit's other buttons alone");

    __block NSUInteger taps = 0;
    UIButton *settings = RFSettingsBarButton([UIAction actionWithHandler:^(UIAction *action) { taps++; }]);
    [settings sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    Check(taps == 1 && [settings.configuration.title isEqualToString:@"RedditFilter"], @"The Settings button opens RedditFilter");
    puts("Sidebar button tests passed");
  }
  return 0;
}
