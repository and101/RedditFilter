// ArchiveAsk.x
//
// See ArchiveAsk.h. Comments are loaded ahead from feeds, before their post is opened, and reopened posts
// can come from the app's GraphQL cache, so what's missing is remembered per post rather than per screen.
// A tap allows the post and refreshes its page the way a pull does, which skips that cache: the page's
// answers then go through the archive as they do without this mode (Tweak.xm).

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "ArchiveAsk.h"
#import "ScreenRestore.h"

static NSString *const kRFAskPostClass = @"PDP_Impl.PDPViewController";
// Posts whose missing items are remembered, oldest dropped first.
static const NSUInteger kRFAskPosts = 300;
// How long a tap waits for the page before the button comes back.
static const double kRFAskDeadline = 15.0;

@interface RFAskPostScreen : UIViewController
- (id)initialPostPk;
- (UIScrollView *)majorContentScrollView;
@end

#pragma mark - What's missing and allowed (any thread)

static BOOL gAskOn;
static NSMutableOrderedSet<NSString *> *gAskMissing; // posts with something missing, newest last
static NSMapTable<NSString *, id> *gAskAllowed;      // {post: the permission its screen holds}

static NSObject *RFAskLock(void) {
  static NSObject *lock;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    lock = [NSObject new];
    gAskMissing = [NSMutableOrderedSet orderedSet];
    gAskAllowed = [NSMapTable strongToWeakObjectsMapTable];
  });
  return lock;
}

static BOOL RFAskOffers(NSString *post) {
  @synchronized(RFAskLock()) {
    return gAskOn && post && [gAskMissing containsObject:post] && ![gAskAllowed objectForKey:post];
  }
}

BOOL RFArchiveAskAllows(NSString *post) {
  if (![post isKindOfClass:NSString.class]) return NO;
  @synchronized(RFAskLock()) {
    return [gAskAllowed objectForKey:post] != nil;
  }
}

#pragma mark - The button (main thread)

typedef NS_ENUM(NSInteger, RFAskState) { RFAskOffered, RFAskWorking, RFAskMessage };

static __weak UIViewController *gAskScreen; // the post page showing
static __weak UIButton *gAskButton;
static NSUInteger gAskTap; // counts taps, so an old deadline does nothing
static const char kRFAskPermissionKey = 0, kRFAskWatchKey = 0;

static void RFAskUpdate(void);

static NSString *RFAskPostOf(UIViewController *screen) {
  id post = [screen respondsToSelector:@selector(initialPostPk)] ? [(RFAskPostScreen *)screen initialPostPk] : nil;
  return [post isKindOfClass:NSString.class] && [post hasPrefix:@"t3_"] ? post : nil;
}

static UIScrollView *RFAskListOf(UIViewController *screen) {
  id list = [screen respondsToSelector:@selector(majorContentScrollView)] ? [(RFAskPostScreen *)screen majorContentScrollView] : nil;
  if ([list isKindOfClass:UIScrollView.class] && ((UIScrollView *)list).refreshControl) return list;
  // Otherwise the first list on the page that can be pulled to refresh.
  NSMutableArray<UIView *> *queue = [NSMutableArray array];
  if (screen.viewIfLoaded) [queue addObject:screen.viewIfLoaded];
  for (NSUInteger seen = 0; queue.count && seen < 2000; seen++) {
    UIView *view = queue.firstObject;
    [queue removeObjectAtIndex:0];
    if ([view isKindOfClass:UIScrollView.class] && ((UIScrollView *)view).refreshControl) return (UIScrollView *)view;
    [queue addObjectsFromArray:view.subviews];
  }
  return nil;
}

static void RFAskSetLook(UIButton *button, RFAskState state, NSString *title) {
  UIButtonConfiguration *config = button.configuration;
  config.title = title;
  config.image = state == RFAskOffered ? [UIImage systemImageNamed:@"clock.arrow.circlepath"] : nil;
  config.showsActivityIndicator = state == RFAskWorking;
  button.configuration = config;
  button.tag = state;
  button.userInteractionEnabled = state == RFAskOffered;
  button.accessibilityLabel = title;
}

static void RFAskRemove(UIButton *button) {
  if (!button.superview) return;
  if (gAskButton == button) gAskButton = nil;
  [UIView animateWithDuration:0.2
      animations:^{
        button.alpha = 0;
      }
      completion:^(BOOL finished) {
        [button removeFromSuperview];
      }];
}

// Says something for a moment, then goes, or offers again when there's still something to ask about.
static void RFAskSay(NSString *message) {
  UIButton *button = gAskButton;
  if (!button) return RFAskUpdate();
  RFAskSetLook(button, RFAskMessage, message);
  UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, message);
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
    if (button.tag == RFAskMessage) RFAskRemove(button);
    RFAskUpdate();
  });
}

// Keeps the button out of the way while reading: it goes as the page is scrolled down, and comes back as
// it's scrolled up. Not with VoiceOver, which couldn't find it then.
@interface RFAskScrollWatch : NSObject
@end
@implementation RFAskScrollWatch {
  UIScrollView *_list;
  __weak UIButton *_button;
  CGFloat _last, _moved;
}
- (instancetype)initWithList:(UIScrollView *)list button:(UIButton *)button {
  if ((self = [super init])) {
    _list = list;
    _button = button;
    _last = list.contentOffset.y;
    [list addObserver:self forKeyPath:@"contentOffset" options:0 context:NULL];
  }
  return self;
}
- (void)dealloc {
  [_list removeObserver:self forKeyPath:@"contentOffset"];
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
  CGFloat offset = _list.contentOffset.y, step = offset - _last;
  _last = offset;
  UIButton *button = _button;
  if (!button || button.tag != RFAskOffered || !(_list.isDragging || _list.isDecelerating) || UIAccessibilityIsVoiceOverRunning()) return;
  _moved = (step > 0) == (_moved > 0) ? _moved + step : step;
  // Pulled past the top, the page springs back down by itself.
  BOOL atTop = offset <= -_list.adjustedContentInset.top + 1;
  BOOL hide = _moved > 30 && !atTop, show = _moved < -30 || atTop;
  if ((!hide && !show) || hide == !button.userInteractionEnabled) return;
  button.userInteractionEnabled = !hide;
  [UIView animateWithDuration:0.2
                        delay:0
                      options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                   animations:^{
                     button.alpha = hide ? 0 : 1;
                   }
                   completion:nil];
}
@end

@interface RFAskButtonTarget : NSObject
@end
@implementation RFAskButtonTarget
+ (void)ask:(UIButton *)button {
  UIViewController *screen = gAskScreen;
  NSString *post = RFAskPostOf(screen);
  UIRefreshControl *refresh = RFAskListOf(screen).refreshControl;
  if (!post || !refresh) return;
  // Held by the page, so it ends with it.
  NSObject *permission = [NSObject new];
  objc_setAssociatedObject(screen, &kRFAskPermissionKey, permission, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  @synchronized(RFAskLock()) {
    [gAskAllowed setObject:permission forKey:post];
  }
  RFAskSetLook(button, RFAskWorking, @"Looking…");
  NSUInteger tap = ++gAskTap;
  [refresh sendActionsForControlEvents:UIControlEventValueChanged];
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRFAskDeadline * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
    if (tap == gAskTap && button.tag == RFAskWorking) RFArchiveAskFailed(post);
  });
}
@end

static UIButton *RFAskMakeButton(void) {
  // As the "Back to where you were" button (ScreenRestore.x).
  UIButton *button = [UIButton buttonWithConfiguration:RFScreenRestoreButtonConfiguration() primaryAction:nil];
  [button addTarget:RFAskButtonTarget.class action:@selector(ask:) forControlEvents:UIControlEventTouchUpInside];
  button.translatesAutoresizingMaskIntoConstraints = NO;
  return button;
}

// Shows or takes away the button on the post page that's showing.
static void RFAskUpdate(void) {
  UIViewController *screen = gAskScreen;
  UIView *container = screen.viewIfLoaded;
  BOOL offer = container.window && RFAskOffers(RFAskPostOf(screen));
  UIButton *button = gAskButton;
  if (button && button.superview != container) {
    [button removeFromSuperview];
    button = gAskButton = nil;
  }
  if (!offer) {
    if (button.tag == RFAskOffered) RFAskRemove(button);
    return;
  }
  if (button) return;
  button = RFAskMakeButton();
  gAskButton = button;
  RFAskSetLook(button, RFAskOffered, @"Show removed");
  [container addSubview:button];
  // Above the comment bar, and above "Back to where you were" when that's there too.
  [NSLayoutConstraint activateConstraints:@[
    [button.centerXAnchor constraintEqualToAnchor:container.centerXAnchor],
    [button.bottomAnchor constraintEqualToAnchor:container.safeAreaLayoutGuide.bottomAnchor
                                        constant:RFScreenRestoreOffersJump() ? -128 : -72],
  ]];
  UIScrollView *list = RFAskListOf(screen);
  if (list)
    objc_setAssociatedObject(button, &kRFAskWatchKey, [[RFAskScrollWatch alloc] initWithList:list button:button],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  button.alpha = 0;
  [UIView animateWithDuration:0.25
                   animations:^{
                     button.alpha = 1;
                   }];
}

static void RFAskOnMain(dispatch_block_t block) {
  if (NSThread.isMainThread) block();
  else dispatch_async(dispatch_get_main_queue(), block);
}

#pragma mark - From the network hook and the settings

void RFArchiveAskSetOn(BOOL on) {
  @synchronized(RFAskLock()) {
    if (gAskOn == on) return;
    gAskOn = on;
    [gAskAllowed removeAllObjects];
  }
  RFAskOnMain(^{
    RFAskUpdate();
  });
}

void RFArchiveAskNoteMissing(NSString *post, NSArray<NSString *> *names) {
  if (![post isKindOfClass:NSString.class] || !names.count) return;
  @synchronized(RFAskLock()) {
    [gAskMissing removeObject:post];
    [gAskMissing addObject:post];
    while (gAskMissing.count > kRFAskPosts) [gAskMissing removeObjectAtIndex:0];
  }
  RFAskOnMain(^{
    RFAskUpdate();
  });
}

static void RFAskEnd(NSString *post, BOOL keep, NSString *message) {
  RFAskOnMain(^{
    BOOL showing = [RFAskPostOf(gAskScreen) isEqualToString:post] && gAskButton.tag == RFAskWorking;
    @synchronized(RFAskLock()) {
      if (keep) {
        // Offered again, so asked again.
        [gAskAllowed removeObjectForKey:post];
        if (post) [gAskMissing addObject:post];
      } else {
        [gAskMissing removeObject:post];
      }
    }
    if (!showing) return RFAskUpdate();
    gAskTap++;
    if (message) RFAskSay(message);
    else RFAskRemove(gAskButton);
  });
}

void RFArchiveAskFinished(NSString *post, BOOL answered, BOOL recovered) {
  RFAskEnd(post, !answered, !answered ? @"The archive didn't answer" : recovered ? nil : @"Nothing in the archive");
}

void RFArchiveAskFailed(NSString *post) { RFAskEnd(post, YES, @"Couldn't load the comments"); }

#pragma mark - Post pages

%group RFAskScreenHooks
%hook RFAskPostScreen
- (void)viewDidAppear:(BOOL)animated {
  %orig;
  gAskScreen = (UIViewController *)self;
  RFAskUpdate();
}
%end
%end

%ctor {
  Class screen = NSClassFromString(kRFAskPostClass);
  if ([screen isSubclassOfClass:UIViewController.class]) %init(RFAskScreenHooks, RFAskPostScreen = screen);
}
