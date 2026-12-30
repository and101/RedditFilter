// LiquidGlass.m
//
// Turns off iOS's Liquid Glass design for the app.
//
// iOS decides once per launch. Apple's own way out is UIDesignRequiresCompatibility in Info.plist, but
// iOS 27 ignores it in apps built with the iOS 27 SDK, as Reddit is. SwiftUI makes the decision, for UIKit
// too, from the SDK the app was built with, and has an override for that SDK. So the app is made to look
// older for just long enough for iOS to decide and keep the answer, then the override is put back.
//
// Reddit lays out its own bars for Liquid Glass on any iOS 26 or later, whatever iOS decided, so its two
// checks are answered here as well. Their hooks go in first and only change the answer once iOS has decided
// against glass, so iOS's design and Reddit's layout always match.

#import "LiquidGlass.h"
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>
#import "../RedditSideloadFix/fishhook/fishhook.h"

typedef BOOL (*RFCheck)(void);

BOOL RFLiquidGlassIsOn(void) {
  if (@available(iOS 26.0, *)) {
    RFCheck enabled = (RFCheck)dlsym(RTLD_DEFAULT, "_UISolariumEnabled");
    return !enabled || enabled();
  }
  return NO;
}

#pragma mark - Reddit's checks

static BOOL gGlassOff; // iOS decided against Liquid Glass because of RFTurnOffLiquidGlass

// Bundle.isLiquidGlassEnabled
static RFCheck gRedditGlassEnabled;
static BOOL RFRedditGlassEnabled(void) { return !gGlassOff && gRedditGlassEnabled(); }

// LiquidGlassEnvironment.current: two Bools returned together, isAvailable then isPadIdiom.
static uint32_t (*gRedditGlassEnvironment)(void);
static uint32_t RFRedditGlassEnvironment(void) {
  uint32_t environment = gRedditGlassEnvironment();
  return gGlassOff ? environment & ~0xffu : environment;
}

static void RFRebindRedditsChecks(void **enabled, void **environment) {
  // Both are calls from the app's own binary into its ExtensionDependencies framework. The binary isn't
  // always the first image: in LiveContainer it's loaded later.
  const char *path = NSBundle.mainBundle.executablePath.fileSystemRepresentation;
  const char *name = path ? strrchr(path, '/') : NULL;
  if (!name) return;
  struct rebinding checks[] = {
      {"$sSo8NSBundleC16RedditFoundationE20isLiquidGlassEnabledSbvg", (void *)RFRedditGlassEnabled, enabled},
      {"$s16RedditFoundation22LiquidGlassEnvironmentV7currentACvgZ", (void *)RFRedditGlassEnvironment, environment},
  };
  for (uint32_t i = 0; i < _dyld_image_count(); i++) {
    const char *image = _dyld_get_image_name(i);
    const char *imageName = image ? strrchr(image, '/') : NULL;
    if (imageName && strcmp(imageName, name) == 0)
      rebind_symbols_image((void *)_dyld_get_image_header(i), _dyld_get_image_vmaddr_slide(i), checks, 2);
  }
}

static BOOL RFHookRedditsChecks(void) {
  RFRebindRedditsChecks((void **)&gRedditGlassEnabled, (void **)&gRedditGlassEnvironment);
  if (!gRedditGlassEnabled || !gRedditGlassEnvironment) return NO;
  // fishhook doesn't say when it couldn't write. Going again finds the originals only if it couldn't.
  void *enabled = NULL, *environment = NULL;
  RFRebindRedditsChecks(&enabled, &environment);
  return !enabled && !environment;
}

#pragma mark - iOS's check

// Apple's key, which iOS 26 goes by. Added here, not to the app's Info.plist, so the switch can change it.
// Kept for the whole launch, in case iOS looks more than once.
static NSBundle *gMainBundle;
static NSDictionary *(*gInfoDictionary)(NSBundle *, SEL);
static NSDictionary *RFInfoDictionary(NSBundle *self, SEL cmd) {
  NSDictionary *info = gInfoDictionary(self, cmd);
  if (self != gMainBundle) return info;
  static NSDictionary *changed;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    NSMutableDictionary *copy = [info mutableCopy] ?: [NSMutableDictionary dictionary];
    copy[@"UIDesignRequiresCompatibility"] = @YES;
    changed = [copy copy];
  });
  return changed;
}

static void RFAddCompatibilityKey(void) {
  gMainBundle = NSBundle.mainBundle;
  Method info = class_getInstanceMethod(NSBundle.class, @selector(infoDictionary));
  gInfoDictionary = (NSDictionary * (*)(NSBundle *, SEL)) method_getImplementation(info);
  method_setImplementation(info, (IMP)RFInfoDictionary);
}

// SwiftUI's Semantics.Forced: two optional SDK versions, each a number and a byte that's 1 for nil.
typedef struct {
  uint32_t sdk;
  uint8_t sdkIsNil;
  uint32_t deploymentTarget;
  uint8_t deploymentTargetIsNil;
} RFForcedSemantics;
typedef __attribute__((swiftcall)) void (*RFForcedGetter)(__attribute__((swift_indirect_result)) void *);
typedef __attribute__((swiftcall)) void (*RFForcedSetter)(const void *);

// Whether Semantics.Forced is still plain data of that size. Swift keeps a type's size, stride and flags
// after the 8 functions in the table its metadata points to.
static BOOL RFForcedSemanticsFits(void) {
  void **metadata = (void **)dlsym(RTLD_DEFAULT, "$s7SwiftUI9SemanticsV6ForcedVN");
  if (!metadata) return NO;
  const size_t *table = (const size_t *)metadata[-1];
  uint32_t flags = (uint32_t)table[10];
  BOOL plain = !(flags & 0x10000) && (flags & 0xff) == _Alignof(RFForcedSemantics) - 1;
  size_t size = offsetof(RFForcedSemantics, deploymentTargetIsNil) + 1;
  return plain && table[8] == size && table[9] == sizeof(RFForcedSemantics);
}

// Gets iOS to decide, and keep the answer, while the app looks older than any SDK with Liquid Glass.
static void RFDecideWithoutGlass(void) {
  RFForcedGetter getForced = (RFForcedGetter)dlsym(RTLD_DEFAULT, "$s7SwiftUI9SemanticsV6forcedAC6ForcedVvgZ");
  RFForcedSetter setForced = (RFForcedSetter)dlsym(RTLD_DEFAULT, "$s7SwiftUI9SemanticsV6forcedAC6ForcedVvsZ");
  RFCheck swiftUI = (RFCheck)dlsym(RTLD_DEFAULT, "$s7SwiftUI8SolariumVAAE9isEnabledSbvgZ");
  RFForcedSemantics before = {0};
  BOOL force = getForced && setForced && RFForcedSemanticsFits();
  if (force) {
    getForced(&before);
    RFForcedSemantics older = before;
    older.sdk = 0;
    older.sdkIsNil = 0;
    setForced(&older);
  }
  RFLiquidGlassIsOn();
  if (swiftUI) swiftUI();
  if (force) setForced(&before);
}

#pragma mark - Reddit's tab bar

// Reddit hides its tab bar as it opens a post or the full-screen media viewer. Without glass, Home also plays
// its "show the bars" animation as it goes off screen, which ends just after that and puts the bar back, over
// the buttons at the bottom (issue #15). So the bar stays hidden while a screen that wants it hidden is on top.
static BOOL RFWantsTabBarHidden(UIViewController *screen) {
  // Post pages say so themselves.
  SEL prefers = NSSelectorFromString(@"prefersTabBarHidden");
  if ([screen respondsToSelector:prefers] && ((BOOL (*)(id, SEL))objc_msgSend)(screen, prefers)) return YES;
  // The media viewer doesn't.
  return [NSStringFromClass(screen.class) containsString:@"FBPListViewModel"];
}

static void (*gSetTabBarHidden)(UITabBar *, SEL, BOOL);
static void RFSetTabBarHidden(UITabBar *self, SEL cmd, BOOL hidden) {
  id tabs = self.delegate;
  if (!hidden && self.hidden && [tabs isKindOfClass:UITabBarController.class]) {
    UIViewController *screen = ((UITabBarController *)tabs).selectedViewController;
    if ([screen isKindOfClass:UINavigationController.class]) screen = ((UINavigationController *)screen).topViewController;
    if (RFWantsTabBarHidden(screen)) return;
  }
  gSetTabBarHidden(self, cmd, hidden);
}

static void RFKeepTabBarHidden(void) {
  Method setHidden = class_getInstanceMethod(UITabBar.class, @selector(setHidden:));
  gSetTabBarHidden = (void (*)(UITabBar *, SEL, BOOL))method_getImplementation(setHidden);
  // Replaced on UITabBar only, even if the method is UIView's.
  class_replaceMethod(UITabBar.class, @selector(setHidden:), (IMP)RFSetTabBarHidden, method_getTypeEncoding(setHidden));
}

void RFTurnOffLiquidGlass(void) {
  if (@available(iOS 26.0, *)) {
    if (!RFHookRedditsChecks()) return;
    if (@available(iOS 27.0, *)) {
    } else {
      RFAddCompatibilityKey();
    }
    RFDecideWithoutGlass();
    // Still on if something asked before this.
    gGlassOff = !RFLiquidGlassIsOn();
    if (gGlassOff) RFKeepTabBarHidden();
  }
}
