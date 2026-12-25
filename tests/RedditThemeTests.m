// Runs in the iOS Simulator from tests/run-sim.sh: matching Reddit's dark or light (src/RedditTheme.m).
#import "RedditTheme.h"

static void Check(BOOL condition, NSString *message) {
  if (!condition) {
    NSLog(@"FAIL: %@", message);
    exit(1);
  }
}

// Stands in for Reddit's theme: view.rui.color.rpl.neutral.background.
@interface RFTestThemed : UIView
@property(nonatomic, strong) id rui, color, rpl, neutral, background;
@end
@implementation RFTestThemed {
  SEL _setter;
}
- (void)associatePropertySetter:(SEL)setter withThemePropertyGetter:(SEL)getter { _setter = setter; }
- (void)changeTheme:(UIColor *)background {
  self.background = background;
  ((void (*)(id, SEL, id))[self methodForSelector:_setter])(self, _setter, background);
}
@end

int main(void) {
  @autoreleasepool {
    UIColor *night = [UIColor colorWithRed:0.055 green:0.067 blue:0.075 alpha:1];
    Check(RFStyleForBackground(night) == UIUserInterfaceStyleDark, @"Reddit's dark theme is dark");
    Check(RFStyleForBackground(UIColor.blackColor) == UIUserInterfaceStyleDark, @"So is its black one");
    Check(RFStyleForBackground(UIColor.whiteColor) == UIUserInterfaceStyleLight, @"Its light one is light");
    Check(RFStyleForBackground(nil) == UIUserInterfaceStyleUnspecified, @"No colour, no answer");

    UIUserInterfaceStyle system = UIScreen.mainScreen.traitCollection.userInterfaceStyle;
    BOOL dark = system == UIUserInterfaceStyleDark;
    RFTestThemed *view = [RFTestThemed new];
    view.rui = view.color = view.rpl = view.neutral = view;
    view.background = dark ? UIColor.whiteColor : night;
    Check(RFRedditStyle(view) == (dark ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark), @"Match Reddit when iOS looks different");
    view.background = dark ? night : UIColor.whiteColor;
    Check(RFRedditStyle(view) == UIUserInterfaceStyleUnspecified, @"Follow iOS when it looks the same");
    view.rpl = nil;
    Check(RFRedditStyle(view) == UIUserInterfaceStyleUnspecified && !RFPaletteColor(view, @"background"), @"Follow iOS when Reddit's theme can't be read");
    view.rpl = @"changed";
    Check(RFRedditStyle(view) == UIUserInterfaceStyleUnspecified, @"Or has changed");

    RFTestThemed *button = [RFTestThemed new];
    RFFollowRedditTheme(button);
    [button changeTheme:night];
    Check(button.overrideUserInterfaceStyle == UIUserInterfaceStyleDark, @"Follow Reddit's theme");
    [button changeTheme:UIColor.whiteColor];
    Check(button.overrideUserInterfaceStyle == UIUserInterfaceStyleLight, @"And when it changes");

    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    void (^set)(id, id) = ^(id automatic, id night) {
      NSMutableDictionary *values = [NSMutableDictionary dictionary];
      values[@"kAutoThemeEnabledKey"] = automatic;
      values[@"kUseNightKey"] = night;
      [defaults setVolatileDomain:values forName:NSArgumentDomain];
    };
    set(@NO, @YES);
    Check(RFRedditStyleAtLaunch() == UIUserInterfaceStyleDark, @"Dark at launch with Dark Mode on");
    set(@NO, @NO);
    Check(RFRedditStyleAtLaunch() == UIUserInterfaceStyleLight, @"Light with it off");
    set(@YES, @NO);
    Check(RFRedditStyleAtLaunch() == UIUserInterfaceStyleUnspecified, @"As iOS when it's automatic");
    set(nil, @YES);
    Check(RFRedditStyleAtLaunch() == UIUserInterfaceStyleDark, @"Automatic never set is off");
    set(nil, nil);
    Check(RFRedditStyleAtLaunch() == UIUserInterfaceStyleLight, @"So is Dark Mode");
    puts("Reddit theme tests passed");
  }
  return 0;
}
