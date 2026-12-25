// RedditTheme.m

#import "RedditTheme.h"
#import <objc/message.h>

// Reddit's own.
@interface UIView ()
- (void)associatePropertySetter:(SEL)propertySetter withThemePropertyGetter:(SEL)themePropertyGetter;
@end

@interface UIView (RFRedditTheme)
- (void)rfMatchThemeBackground:(UIColor *)background;
@end

@implementation UIView (RFRedditTheme)
- (void)rfMatchThemeBackground:(UIColor *)background {
  // While the app is launching, the colour passed can still be the light theme's: the palette knows better.
  self.overrideUserInterfaceStyle = RFStyleForBackground(RFPaletteColor(self, @"background") ?: background);
}
@end

static id RFObjectProperty(id object, NSString *name) {
  SEL selector = NSSelectorFromString(name);
  NSMethodSignature *signature = [object methodSignatureForSelector:selector];
  if (signature.numberOfArguments != 2 || signature.methodReturnType[0] != '@') return nil;
  return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

UIColor *RFPaletteColor(UIView *view, NSString *token) {
  id object = view;
  for (NSString *key in @[@"rui", @"color", @"rpl", @"neutral", token]) {
    object = RFObjectProperty(object, key);
    if (!object) return nil;
  }
  return [object isKindOfClass:UIColor.class] ? object : nil;
}

UIUserInterfaceStyle RFStyleForBackground(UIColor *background) {
  CGFloat red, green, blue;
  UIColor *colour = [background resolvedColorWithTraitCollection:UIScreen.mainScreen.traitCollection];
  if (![colour getRed:&red green:&green blue:&blue alpha:NULL]) return UIUserInterfaceStyleUnspecified;
  return 0.299 * red + 0.587 * green + 0.114 * blue < 0.5 ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
}

UIUserInterfaceStyle RFRedditStyle(UIView *view) {
  UIUserInterfaceStyle style = RFStyleForBackground(RFPaletteColor(view, @"background"));
  return style == UIScreen.mainScreen.traitCollection.userInterfaceStyle ? UIUserInterfaceStyleUnspecified : style;
}

UIUserInterfaceStyle RFRedditStyleAtLaunch(void) {
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  // Never set is off for both, as Reddit has it.
  if ([defaults boolForKey:@"kAutoThemeEnabledKey"]) return UIUserInterfaceStyleUnspecified;
  return [defaults boolForKey:@"kUseNightKey"] ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
}

void RFFollowRedditTheme(UIView *view) {
  view.overrideUserInterfaceStyle = RFRedditStyle(view);
  // Reddit calls the setter with the theme's background now, and again whenever the theme changes.
  if ([view respondsToSelector:@selector(associatePropertySetter:withThemePropertyGetter:)])
    [view associatePropertySetter:@selector(rfMatchThemeBackground:) withThemePropertyGetter:NSSelectorFromString(@"bodyColor")];
}
