// Tests src/LiquidGlass.m against the simulator's own iOS. iOS decides once per process, so run-sim.sh runs
// this once for each case: on, off, late (iOS was asked first), and off in a build without Reddit's checks.
#import <UIKit/UIKit.h>
#import "../src/LiquidGlass.m"

static int failures;
static void Check(BOOL ok, NSString *what) {
  if (ok) return;
  failures++;
  NSLog(@"FAIL: %@", what);
}

#ifndef WITHOUT_REDDITS_CHECKS
extern BOOL RedditGlassEnabled(void) __asm("_$sSo8NSBundleC16RedditFoundationE20isLiquidGlassEnabledSbvg");
extern uint32_t RedditGlassEnvironment(void) __asm("_$s16RedditFoundation22LiquidGlassEnvironmentV7currentACvgZ");
#endif

static RFForcedSemantics Forced(void) {
  RFForcedSemantics forced = {0};
  ((RFForcedGetter)dlsym(RTLD_DEFAULT, "$s7SwiftUI9SemanticsV6forcedAC6ForcedVvgZ"))(&forced);
  return forced;
}

// Reddit's screens: a post says it wants the tab bar hidden, the media viewer is known by its class.
@interface RFTestPost : UIViewController
@property(nonatomic) BOOL prefersTabBarHidden;
@end
@implementation RFTestPost
@end
__attribute__((objc_runtime_name("_TtGC14RedditSliceKit24RedditBaseViewControllerC18Video_FBP_Internal16FBPListViewModel_")))
@interface RFTestViewer : UIViewController
@end
@implementation RFTestViewer
@end

// Whether the bar is still hidden once Reddit has hidden it, then shown it again, with this screen on top.
static BOOL StaysHidden(UITabBarController *tabs, UIViewController *screen) {
  UINavigationController *navigation = tabs.viewControllers[0];
  UIViewController *feed = navigation.viewControllers[0];
  navigation.viewControllers = screen ? @[ feed, screen ] : @[ feed ];
  tabs.tabBar.hidden = YES;
  tabs.tabBar.hidden = NO;
  BOOL hidden = tabs.tabBar.hidden;
  navigation.viewControllers = @[ feed ];
  tabs.tabBar.hidden = NO;
  Check(!tabs.tabBar.hidden, @"the tab bar comes back on the feed");
  return hidden;
}

static void CheckTabBar(BOOL off) {
  UITabBarController *tabs = [UITabBarController new];
  UINavigationController *home = [[UINavigationController alloc] initWithRootViewController:[UIViewController new]];
  tabs.viewControllers = @[ home, [UINavigationController new] ];
  RFTestPost *post = [RFTestPost new];
  post.prefersTabBarHidden = YES;
  Check(StaysHidden(tabs, post) == off, @"the tab bar stays hidden on a post only with glass off");
  Check(StaysHidden(tabs, [RFTestViewer new]) == off, @"the same in the media viewer");
  Check(!StaysHidden(tabs, [RFTestPost new]), @"it shows on a screen that doesn't want it hidden");
  Check(!StaysHidden(tabs, [UIViewController new]) && !StaysHidden(tabs, nil), @"it shows on other screens");
  home.viewControllers = @[ home.viewControllers[0], post ];
  tabs.tabBar.hidden = YES;
  tabs.selectedIndex = 1;
  tabs.tabBar.hidden = NO;
  Check(!tabs.tabBar.hidden, @"it shows on another tab");
  UITabBar *alone = [UITabBar new];
  alone.hidden = YES;
  alone.hidden = NO;
  Check(!alone.hidden, @"other tab bars are left alone");
}

int main(int argc, char **argv) {
  @autoreleasepool {
    NSString *mode = argc > 1 ? @(argv[1]) : @"";
    if (@available(iOS 26.0, *)) {
    } else {
      NSLog(@"Skipped the Liquid Glass tests: this simulator is older than iOS 26.");
      return 0;
    }
    dlopen("/System/Library/Frameworks/SwiftUI.framework/SwiftUI", RTLD_NOW);
    RFCheck swiftUI = (RFCheck)dlsym(RTLD_DEFAULT, "$s7SwiftUI8SolariumVAAE9isEnabledSbvgZ");
    Check(dlsym(RTLD_DEFAULT, "_UISolariumEnabled") && swiftUI, @"iOS still has the checks");
    Check(RFForcedSemanticsFits(), @"SwiftUI's SDK override is laid out as expected");
    if (failures) return 1;

    BOOL off = [mode isEqualToString:@"off"];
    if ([mode isEqualToString:@"late"]) Check(RFLiquidGlassIsOn(), @"glass is on when asked first");
    RFForcedSemantics before = Forced();
    if (![mode isEqualToString:@"on"]) RFTurnOffLiquidGlass();
    RFForcedSemantics after = Forced();
    Check(before.sdk == after.sdk && before.sdkIsNil == after.sdkIsNil && before.deploymentTarget == after.deploymentTarget &&
              before.deploymentTargetIsNil == after.deploymentTargetIsNil,
          @"the SDK override is put back");

#ifdef WITHOUT_REDDITS_CHECKS
    Check(RFLiquidGlassIsOn() && swiftUI(), @"iOS keeps glass when Reddit's checks can't be hooked");
#else
    Check(RFLiquidGlassIsOn() == !off, @"UIKit's design");
    Check(RedditGlassEnabled() == !off, @"Reddit's first check matches iOS");
    Check(RedditGlassEnvironment() == (off ? 0x100 : 0x101), @"Reddit's second check matches iOS, and keeps the iPad part");
    if (![mode isEqualToString:@"late"]) Check(swiftUI() == !off, @"SwiftUI's design");
#endif

    CheckTabBar(off);

    // Apple's key, for iOS 26.
    NSString *version = NSBundle.mainBundle.infoDictionary[@"CFBundleVersion"];
    RFAddCompatibilityKey();
    Check([NSBundle.mainBundle.infoDictionary[@"UIDesignRequiresCompatibility"] isEqual:@YES], @"the app has Apple's key");
    Check(version == NSBundle.mainBundle.infoDictionary[@"CFBundleVersion"], @"the rest of Info.plist stays");
    Check(![NSBundle bundleForClass:UIView.class].infoDictionary[@"UIDesignRequiresCompatibility"], @"other bundles don't have the key");
    if (!failures) NSLog(@"Liquid Glass tests passed (%@).", mode);
  }
  return failures != 0;
}
