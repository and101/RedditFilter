// ProfileCommentsRefresh.x
//
// See ProfileCommentsRefresh.h. The Comments list gets the pull (listingStateController:didPullToRefresh:)
// and asks for its first page again, but with the default cache policy of the app's GraphQL client
// library (Apollo GraphQL, built into Reddit's app), returnCacheDataElseFetch, so it's answered from the
// cache and no request goes out. Other lists (Saved comments, profile posts, feeds) say to skip the cache.
// So for the length of the pull the default is set to fetchIgnoringCacheData: the list asks Reddit and
// refreshes in place, with Reddit's own spinner.
//
// The spinner needs help to stay while that's loading: each time the Comments screen is laid out, it sets
// its list's top inset back to its own value, which takes away the room UIKit made for the spinner, so it
// closes as soon as you let go. (With the cached answer it was over too soon to notice.) While the list is
// refreshing, that room is kept, and UIKit takes it away again as the refresh ends.
//
// If that's not possible in some build (no such setting) and nothing has been asked for a moment after
// the pull, the profile is opened again (through the app's own link handling), the old one is taken out
// from under it, and the new one is moved to the tab that was showing. A picture of the screen covers the
// swap, and the toast the app shows while the new profile loads ("Failed to load user profile", though it
// does load) is hidden. Other toasts are left alone.

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import "ProfileCommentsRefresh.h"
#import "ScreenRestore.h"

static NSString *const kRFCommentListClass = @"Profiles_Legacy.CommentListViewController";
static NSString *const kRFProfileScreenClass = @"Profiles.ProfileCoreStackViewController";
static NSString *const kRFListClass = @"BaseCollectionView";
static NSString *const kRFTabItemClass = @"PagedTab.SegmentItem";
// How long the app has to ask after the pull before the profile is opened again.
static const double kRFRequestWait = 1.0;
// How long the new profile has to show up before giving up (the cover goes either way).
static const double kRFReopenDeadline = 4.0;

// The GraphQL client library's default cache policy (Apollo GraphQL's CachePolicy_v1.default), one byte.
// Its cases in order: returnCacheDataElseFetch (0), fetchIgnoringCacheData (1),
// fetchIgnoringCacheCompletely, returnCacheDataDontFetch, returnCacheDataAndFetch.
static const uint8_t kRFPolicyCacheElseFetch = 0;
static const uint8_t kRFPolicyIgnoreCache = 1;
static uint8_t *RFApolloDefaultPolicy(void) {
  static uint8_t *policy;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    policy = (uint8_t *)dlsym(RTLD_DEFAULT, "$s6Apollo14CachePolicy_v1O7defaultACvpZ");
  });
  return policy;
}

static double gLastRequest; // CACurrentMediaTime() of the last UserComments request; main thread
static BOOL gReopening;
// Reopening the profile makes the app show "Failed to load user profile" (a toast) even though the new
// profile loads. While the cover's up nothing can be tapped, so any toast then is the reopen's own and
// is hidden. For a moment after a successful swap, only one about the profile is (CACurrentMediaTime()).
static double gHideToastsUntil;
static const double kRFToastGrace = 3.0;
static NSHashTable<UIView *> *gHeldToasts; // hidden while reopening, until it's known whether it worked
static __weak UIWindow *gReopenWindow;      // the window being reopened in: toasts elsewhere are left alone

// Whether a toast's text is the profile error ("Failed to load user profile"). English only: in another
// language it's shown.
static BOOL RFToastIsAboutProfile(UIView *toast) {
  NSMutableArray<UIView *> *pending = [NSMutableArray arrayWithObject:toast];
  for (NSUInteger seen = 0; pending.count && seen < 100; seen++) {
    UIView *view = pending.firstObject;
    [pending removeObjectAtIndex:0];
    NSString *label = [view isKindOfClass:UILabel.class] ? ((UILabel *)view).text : nil;
    for (NSString *text in @[ label ?: @"", view.accessibilityLabel ?: @"" ])
      if (text.length && [text rangeOfString:@"user profile" options:NSCaseInsensitiveSearch].location != NSNotFound) return YES;
    [pending addObjectsFromArray:view.subviews];
  }
  return NO;
}

// The reopen is over: after a swap, toasts held back that are about the profile go and the rest come
// back (for a moment more, new ones about the profile are hidden too); after a failure they all come back.
static void RFEndToastHiding(BOOL swapped) {
  gReopening = NO;
  gHideToastsUntil = swapped ? CACurrentMediaTime() + kRFToastGrace : 0;
  for (UIView *toast in gHeldToasts.allObjects) {
    if (swapped && RFToastIsAboutProfile(toast)) [toast removeFromSuperview];
    else toast.hidden = NO;
  }
  [gHeldToasts removeAllObjects];
}

void RFProfileCommentsNoteRequest(void) {
  double now = CACurrentMediaTime();
  dispatch_async(dispatch_get_main_queue(), ^{
    gLastRequest = now;
  });
}

static UIViewController *RFProfileScreenOf(UIViewController *vc) {
  Class profile = NSClassFromString(kRFProfileScreenClass);
  for (UIViewController *up = vc; up; up = up.parentViewController)
    if (profile && [up isKindOfClass:profile]) return up;
  return nil;
}

// The profile's tab items (Posts, Comments, ...), each tagged with its index.
static NSArray<UIControl *> *RFTabItems(UIView *root) {
  Class itemClass = NSClassFromString(kRFTabItemClass);
  if (!itemClass || !root) return @[];
  NSMutableArray *items = [NSMutableArray array];
  NSMutableArray<UIView *> *pending = [NSMutableArray arrayWithObject:root];
  for (NSUInteger seen = 0; pending.count && seen < 2000; seen++) {
    UIView *view = pending.firstObject;
    [pending removeObjectAtIndex:0];
    if ([view isKindOfClass:itemClass] && [view isKindOfClass:UIControl.class]) [items addObject:view];
    else [pending addObjectsFromArray:view.subviews];
  }
  return items;
}

static NSInteger RFSelectedTab(UIView *root) {
  for (UIControl *item in RFTabItems(root))
    if (item.isSelected) return item.tag;
  return NSNotFound;
}

static void RFRemoveCover(UIView *cover) {
  if (!cover.superview) return;
  [UIView animateWithDuration:0.2
      animations:^{
        cover.alpha = 0;
      }
      completion:^(BOOL finished) {
        [cover removeFromSuperview];
      }];
}

// Selects the tab holding a stack, as a tap on it would (Reddit's own tab bar code is told too).
static void RFSelectStackTab(UITabBarController *tabs, UINavigationController *stack) {
  if (!tabs || !stack || tabs.selectedViewController == stack || ![tabs.viewControllers containsObject:stack]) return;
  id<UITabBarControllerDelegate> delegate = tabs.delegate;
  if ([delegate respondsToSelector:@selector(tabBarController:shouldSelectViewController:)] &&
      ![delegate tabBarController:tabs shouldSelectViewController:stack])
    return;
  tabs.selectedViewController = stack;
  if ([delegate respondsToSelector:@selector(tabBarController:didSelectViewController:)])
    [delegate tabBarController:tabs didSelectViewController:stack];
}

static void RFReopenProfile(UIViewController *list) {
  UIViewController *old = RFProfileScreenOf(list);
  UINavigationController *nav = old.navigationController;
  NSString *name = old ? RFScreenRestoreProfileName(old) : nil;
  NSInteger tab = RFSelectedTab(old.viewIfLoaded);
  // Only the screen on top of its stack. That can be the first screen of a tab (your own profile in the
  // You tab), which the reopened profile (opened on Home) then takes the place of.
  if (gReopening || !nav || !name.length || tab == NSNotFound || nav.topViewController != old || !old.view.window) return;
  NSString *escaped = [name stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet];
  NSURL *url = escaped ? [NSURL URLWithString:[NSString stringWithFormat:@"https://www.reddit.com/user/%@/", escaped]] : nil;
  id<UIApplicationDelegate> delegate = UIApplication.sharedApplication.delegate;
  if (!url || ![delegate respondsToSelector:@selector(application:openURL:options:)]) return;

  gReopening = YES;
  gHideToastsUntil = 0;
  UIWindow *window = old.view.window;
  gReopenWindow = window;
  UIView *cover = [window snapshotViewAfterScreenUpdates:NO];
  if (cover) [window addSubview:cover];
  if (![delegate application:UIApplication.sharedApplication openURL:url options:@{}]) {
    // The app didn't take the link: leave the old screen as it is.
    RFEndToastHiding(NO);
    [cover removeFromSuperview];
    return;
  }

  // Waits for the new profile (with its tabs), then swaps it in. Reddit opens links on Home, so it's either
  // straight above the old one on the same stack (Home, or a stack over Home), or, for a profile at the
  // root of another tab (your own, in the You tab), on top of Home, and is moved over.
  __weak UINavigationController *weakNav = nav;
  __weak UIViewController *weakOld = old;
  __weak UITabBarController *weakTabs = nav.tabBarController;
  NSHashTable<UIViewController *> *before = [NSHashTable weakObjectsHashTable]; // screens already open
  for (UIViewController *tabRoot in nav.tabBarController.viewControllers)
    if ([tabRoot isKindOfClass:UINavigationController.class])
      for (UIViewController *screen in ((UINavigationController *)tabRoot).viewControllers) [before addObject:screen];
  __block NSInteger ticks = 0;
  __block __weak UIViewController *tappedOn = nil; // the new profile, once its tab has been tapped
  __block void (^check)(void);
  void (^step)(void) = ^{
    UINavigationController *stack = weakNav;
    UIViewController *previous = weakOld;
    UITabBarController *tabs = weakTabs;
    // Where the new screen is: on top of a stack, new since the link was opened. On the old one's stack it
    // has to be straight above it.
    UINavigationController *host = nil;
    NSMutableArray<UINavigationController *> *stacks = [NSMutableArray array];
    if (stack) [stacks addObject:stack];
    for (UIViewController *tabRoot in tabs.viewControllers)
      if ([tabRoot isKindOfClass:UINavigationController.class] && tabRoot != stack) [stacks addObject:(UINavigationController *)tabRoot];
    for (UINavigationController *candidate in stacks) {
      UIViewController *top = candidate.topViewController;
      if (!top || top == previous || [before containsObject:top] || RFProfileScreenOf(top) != top) continue;
      if (candidate == stack) {
        NSUInteger below = previous ? [candidate.viewControllers indexOfObject:previous] : NSNotFound;
        if (below == NSNotFound || below + 2 != candidate.viewControllers.count) continue;
      }
      host = candidate;
      break;
    }
    UIViewController *top = host.topViewController;
    // Its tabs, and its header showing the name: the profile's loaded (switching tabs before that makes the
    // app say it couldn't load the profile).
    NSString *shown = host ? RFScreenRestoreProfileName(top) : nil;
    UIControl *item = nil;
    NSUInteger matches = 0;
    if (shown.length && [shown caseInsensitiveCompare:name] == NSOrderedSame)
      for (UIControl *candidate in RFTabItems(top.viewIfLoaded))
        if (candidate.tag == tab && !matches++) item = candidate;
    if (matches != 1) item = nil; // not sure which tab it is
    BOOL done = ++ticks * 0.1 >= kRFReopenDeadline || !stack || !previous;
    if (item && !host.transitionCoordinator && !stack.transitionCoordinator) {
      // First the same tab, then (once it's showing) the old screen goes.
      if (!item.isSelected && tappedOn != top) {
        [item sendActionsForControlEvents:UIControlEventTouchUpInside];
        tappedOn = top;
      }
      if (item.isSelected || done) {
        BOOL swapped = item.isSelected && previous && [stack.viewControllers containsObject:previous];
        NSMutableArray *hostScreens = [host.viewControllers mutableCopy];
        if (swapped && host == stack) {
          // Comments showing: the old screen goes.
          [hostScreens removeObject:previous];
          [stack setViewControllers:hostScreens animated:NO];
        } else if (swapped) {
          // Opened on Home: it takes the old one's place on its own tab, which is selected again, and Home
          // is left as it was.
          [hostScreens removeObject:top];
          [host setViewControllers:hostScreens animated:NO];
          NSMutableArray *screens = [stack.viewControllers mutableCopy];
          screens[[screens indexOfObject:previous]] = top;
          [stack setViewControllers:screens animated:NO];
          RFSelectStackTab(tabs, stack);
        } else {
          // Still not after the tap: the new one goes instead (it's on another tab), the old one stays.
          [hostScreens removeObject:top];
          [host setViewControllers:hostScreens animated:NO];
          if (host != stack) RFSelectStackTab(tabs, stack);
        }
        RFEndToastHiding(swapped);
        check = nil;
        // A moment for the tab to move before the cover goes.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
          RFRemoveCover(cover);
        });
        return;
      }
    }
    if (done) {
      // It didn't work: the old screen stays, and any toast held back may be a real error, so it's shown.
      // (If the link left you on Home, you're taken back.)
      if (stack && tabs.selectedViewController != stack) RFSelectStackTab(tabs, stack);
      RFEndToastHiding(NO);
      check = nil;
      RFRemoveCover(cover);
      return;
    }
    void (^again)(void) = check;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), again);
  };
  check = step;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), step);
}

@interface RFCommentList : UIViewController
- (UIScrollView *)majorContentScrollView;
@end
@interface RFCommentCollection : UICollectionView
@end

// The Comments list whose screen is being laid out, so an inset set now is the screen's own (not
// UIKit's, for the spinner). Main thread only.
static __unsafe_unretained UIScrollView *gListInLayout;
// The most room a spinner can take: anything more isn't the spinner's.
static const CGFloat kRFMaxSpinnerRoom = 200;
static const char kRFSpinnerRoomKey = 0; // on the list, while it's refreshing: the room UIKit made

static void RFForgetSpinnerRoom(UIScrollView *list) {
  if (list) objc_setAssociatedObject(list, &kRFSpinnerRoomKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// The inset to use instead of the one the screen asks for.
static UIEdgeInsets RFInsetKeepingSpinner(UIScrollView *list, UIEdgeInsets asked) {
  if (!list.refreshControl.isRefreshing) {
    RFForgetSpinnerRoom(list);
    return asked;
  }
  // The screen can also read the inset, change only its bottom and write it back: the room's already in it.
  if (fabs(asked.top - list.contentInset.top) < 0.5) return asked;
  NSNumber *room = objc_getAssociatedObject(list, &kRFSpinnerRoomKey);
  if (!room) {
    // The first time since it started: what UIKit added is still on top of the screen's own inset.
    CGFloat added = list.contentInset.top - asked.top;
    if (added <= 0 || added > kRFMaxSpinnerRoom) return asked;
    room = @(added);
    objc_setAssociatedObject(list, &kRFSpinnerRoomKey, room, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  }
  asked.top += room.doubleValue;
  return asked;
}
@interface RFToast : UIView
@end

%group RFCommentListHooks
%hook RFCommentList
- (void)listingStateController:(id)controller didPullToRefresh:(id)refreshControl {
  double pulled = CACurrentMediaTime();
  // Each refresh measures the spinner's room for itself.
  if ([self respondsToSelector:@selector(majorContentScrollView)]) RFForgetSpinnerRoom([self majorContentScrollView]);
  // The list asks for the page while the pull is handled (on the main thread, before it returns), so the
  // default is only changed for that long. Left alone if it isn't the usual one.
  uint8_t *policy = RFApolloDefaultPolicy();
  BOOL skipCache = policy && *policy == kRFPolicyCacheElseFetch;
  if (skipCache) *policy = kRFPolicyIgnoreCache;
  %orig;
  if (skipCache && *policy == kRFPolicyIgnoreCache) *policy = kRFPolicyCacheElseFetch;
  __weak UIViewController *weakSelf = (UIViewController *)self;
  // The profile and tab as they were pulled, so moving on during the wait leaves things alone.
  UIViewController *profile = RFProfileScreenOf((UIViewController *)self);
  __weak UIViewController *weakProfile = profile;
  NSInteger tab = RFSelectedTab(profile.viewIfLoaded);
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRFRequestWait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
    UIViewController *list = weakSelf;
    // Reddit asked (the cache was skipped, or a later version fixes it): nothing to do.
    if (!list.viewIfLoaded.window || gLastRequest >= pulled) return;
    UIViewController *now = RFProfileScreenOf(list);
    if (!now || now != weakProfile || tab == NSNotFound || RFSelectedTab(now.viewIfLoaded) != tab) return;
    RFReopenProfile(list);
  });
}
%end
%end

%group RFSpinnerHooks
%hook RFCommentList
- (void)viewDidLayoutSubviews {
  UIScrollView *before = gListInLayout;
  UIScrollView *list = [self majorContentScrollView];
  gListInLayout = list;
  %orig;
  gListInLayout = before;
}
%end

%hook RFCommentCollection
- (void)setContentInset:(UIEdgeInsets)inset {
  %orig((UIScrollView *)self == gListInLayout ? RFInsetKeepingSpinner((UIScrollView *)self, inset) : inset);
}
%end
%end

%group RFToastHooks
%hook RFToast
- (void)didMoveToWindow {
  %orig;
  UIView *toast = (UIView *)self;
  if (!toast.window) return;
  if (gReopenWindow && toast.window != gReopenWindow) return;
  if (gReopening) {
    // Most likely the reopen's own: held back until it's known whether the reopen worked.
    toast.hidden = YES;
    if (!gHeldToasts) gHeldToasts = [NSHashTable weakObjectsHashTable];
    [gHeldToasts addObject:toast];
    return;
  }
  if (CACurrentMediaTime() > gHideToastsUntil) return;
  // Just after the swap: hidden while its text is read (it may be set after it's added), and only taken
  // away if it's about the profile. Anything else (say "Saved") comes back.
  toast.hidden = YES;
  dispatch_async(dispatch_get_main_queue(), ^{
    if (RFToastIsAboutProfile(toast)) [toast removeFromSuperview];
    else toast.hidden = NO;
  });
}
%end
%end

%ctor {
  Class list = NSClassFromString(kRFCommentListClass);
  if ([list isSubclassOfClass:UIViewController.class] &&
      [list instancesRespondToSelector:@selector(listingStateController:didPullToRefresh:)])
    %init(RFCommentListHooks, RFCommentList = list);
  Class collection = NSClassFromString(kRFListClass);
  if ([list isSubclassOfClass:UIViewController.class] && [list instancesRespondToSelector:@selector(majorContentScrollView)] &&
      [collection isSubclassOfClass:UICollectionView.class])
    %init(RFSpinnerHooks, RFCommentList = list, RFCommentCollection = collection);
  Class toast = NSClassFromString(@"RPLComponents.RPLToast");
  if ([toast isSubclassOfClass:UIView.class]) %init(RFToastHooks, RFToast = toast);
}
