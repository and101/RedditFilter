// Sort Following: Top.
//
// With "Sort Following" on, Reddit shows its own sort menu on the Following tab (an experiment it gives
// some accounts, see JSONFilter.m), with Best and New. Reddit's server also takes Top, with a time
// range, for that feed, but the menu has no such option. This adds a Top submenu to Reddit's menu. Its
// choice is kept in kRedditFilterFollowingTop, and Following's requests are then asked for in that sort
// (Tweak.xm). Picking Best or New goes back to Reddit's own sort.
//
// The menu is Reddit's RPLTab control's context menu, built in -contextMenuInteraction:
// configurationForMenuAtLocation:. Its actions are wrapped so a pick of Best or New also clears Top.
#import <UIKit/UIKit.h>
#import "FollowingSort.h"
#import "PreferenceKeys.h"

// The Top time range picked ("HOUR" to "ALL"), unset for Reddit's own sort. Like Reddit's own choice of
// sort, it's where the feed was left rather than a setting, so backups leave it out.
static NSString *const kRedditFilterFollowingTop = @"kRedditFilterFollowingTop";
static NSString *const kRFFollowingTabId = @"feed-chip-id.following";
static NSString *const kRFFollowingSurfaceId = @"reddit_feed__content_view_following_surface";

// Reddit's time ranges for Top, with the words its community sort menu uses.
static NSArray<NSArray<NSString *> *> *RFTopTimes(void) {
  return @[ @[ @"HOUR", @"Now" ], @[ @"DAY", @"Today" ], @[ @"WEEK", @"This week" ], @[ @"MONTH", @"This month" ],
            @[ @"YEAR", @"This year" ], @[ @"ALL", @"All time" ] ];
}

// Whether Reddit's menu could be hooked: without it, Top couldn't be changed back, so it isn't used.
static BOOL gMenuHooked;

NSString *RFFollowingTopTime(void) {
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  if (!gMenuHooked || ![defaults boolForKey:kRedditFilterFollowingSort]) return nil;
  NSString *time = [defaults stringForKey:kRedditFilterFollowingTop];
  for (NSArray *known in RFTopTimes())
    if ([known[0] isEqualToString:time]) return time;
  return nil;
}

// The Following feed's list, found from Home's tab bar: the one scroll view with a refresh control in
// the Following surface.
static UIScrollView *RFFollowingList(UIView *from) {
  UIView *root = from.window;
  if (!root) return nil;
  NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
  for (NSUInteger seen = 0; queue.count && seen < 5000; seen++) {
    UIView *view = queue.firstObject;
    [queue removeObjectAtIndex:0];
    if ([view isKindOfClass:UIScrollView.class] && ((UIScrollView *)view).refreshControl) {
      for (UIView *up = view; up; up = up.superview)
        if ([up.accessibilityIdentifier isEqualToString:kRFFollowingSurfaceId]) return (UIScrollView *)view;
    }
    [queue addObjectsFromArray:view.subviews];
  }
  return nil;
}

// Loads Following again from the top, as a pull to refresh does, so its first page is asked for in the
// new sort.
static void RFReloadFollowing(UIView *tab) {
  UIScrollView *list = RFFollowingList(tab);
  UIRefreshControl *refresh = list.refreshControl;
  if (!refresh) return;
  [list setContentOffset:CGPointMake(list.contentOffset.x, -list.adjustedContentInset.top) animated:NO];
  [refresh sendActionsForControlEvents:UIControlEventValueChanged];
}

typedef void (^RFActionHandler)(UIAction *);

// A UIAction's handler (private, so looked up carefully: nil if UIKit ever changes it).
static RFActionHandler RFHandlerOf(UIAction *action) {
  @try {
    id handler = [action valueForKey:@"handler"];
    return handler;
  } @catch (NSException *e) {
    return nil;
  }
}

static void RFSetTopTime(NSString *time) {
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  if (time) [defaults setObject:time forKey:kRedditFilterFollowingTop];
  else [defaults removeObjectForKey:kRedditFilterFollowingTop];
}

static UIMenu *RFTopMenu(NSString *current, __weak UIView *weakTab) {
  NSMutableArray *times = [NSMutableArray array];
  NSString *currentTitle = nil;
  for (NSArray<NSString *> *time in RFTopTimes()) {
    NSString *value = time[0];
    UIAction *action = [UIAction actionWithTitle:time[1] image:nil identifier:nil handler:^(UIAction *a) {
      RFSetTopTime(value);
      RFReloadFollowing(weakTab);
    }];
    if ([value isEqualToString:current]) {
      action.state = UIMenuElementStateOn;
      currentTitle = time[1];
    }
    [times addObject:action];
  }
  UIMenu *top = [UIMenu menuWithTitle:@"Top" image:nil identifier:nil options:0 children:times];
  if (@available(iOS 15.0, *)) top.subtitle = currentTitle;
  return top;
}

// Reddit's sort menu with Top added after its own sorts. nil if it isn't the menu expected (no actions,
// or their handlers can't be reached), so Reddit's own is shown.
static UIMenu *RFMenuWithTop(UIMenu *menu, __weak UIView *weakTab) {
  NSString *top = RFFollowingTopTime();
  NSMutableArray *children = [NSMutableArray array];
  BOOL hasActions = NO;
  for (NSUInteger i = 0; i < menu.children.count; i++) {
    UIMenuElement *child = menu.children[i];
    // The sorts may sit in a section of their own.
    if ([child isKindOfClass:UIMenu.class]) {
      UIMenu *inner = RFMenuWithTop((UIMenu *)child, weakTab);
      if (inner) {
        NSMutableArray *replaced = [menu.children mutableCopy];
        replaced[i] = inner;
        return [menu menuByReplacingChildren:replaced];
      }
      [children addObject:child];
      continue;
    }
    if (![child isKindOfClass:UIAction.class]) {
      [children addObject:child];
      continue;
    }
    UIAction *original = (UIAction *)child;
    RFActionHandler handler = RFHandlerOf(original);
    if (!handler) return nil;
    hasActions = YES;
    BOOL wasPicked = original.state == UIMenuElementStateOn;
    UIAction *action = [UIAction actionWithTitle:original.title image:original.image identifier:original.identifier
                                         handler:^(UIAction *a) {
                                           BOOL hadTop = RFFollowingTopTime() != nil;
                                           RFSetTopTime(nil);
                                           handler(original);
                                           // Already Reddit's sort: Reddit won't load it again by itself.
                                           if (hadTop && wasPicked) RFReloadFollowing(weakTab);
                                         }];
    action.attributes = original.attributes;
    action.discoverabilityTitle = original.discoverabilityTitle;
    if (@available(iOS 15.0, *)) action.subtitle = original.subtitle;
    action.state = top ? UIMenuElementStateOff : original.state;
    [children addObject:action];
  }
  if (!hasActions) return nil;
  [children addObject:RFTopMenu(top, weakTab)];
  return [menu menuByReplacingChildren:children];
}

%group RFFollowingSortHooks
%hook RFTab
- (UIContextMenuConfiguration *)contextMenuInteraction:(UIContextMenuInteraction *)interaction
                        configurationForMenuAtLocation:(CGPoint)location {
  UIContextMenuConfiguration *config = %orig;
  UIView *tab = (UIView *)self;
  if (!config || ![tab.accessibilityIdentifier isEqualToString:kRFFollowingTabId] ||
      ![NSUserDefaults.standardUserDefaults boolForKey:kRedditFilterFollowingSort])
    return config;
  UIContextMenuActionProvider provider = nil;
  UIContextMenuContentPreviewProvider preview = nil;
  @try {
    provider = [config valueForKey:@"actionProvider"];
    preview = [config valueForKey:@"previewProvider"];
  } @catch (NSException *e) {
    return config;
  }
  if (!provider) return config;
  __weak UIView *weakTab = tab;
  return [UIContextMenuConfiguration configurationWithIdentifier:config.identifier
                                                 previewProvider:preview
                                                  actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) {
                                                    UIMenu *menu = provider(suggested);
                                                    UIMenu *withTop = menu ? RFMenuWithTop(menu, weakTab) : nil;
                                                    // Reddit's menu isn't as expected: Top couldn't be changed
                                                    // back, so it's dropped (the feed shows Reddit's sort from
                                                    // its next load).
                                                    if (!withTop) RFSetTopTime(nil);
                                                    return withTop ?: menu;
                                                  }];
}
%end
%end

%ctor {
  Class tab = NSClassFromString(@"RPLComponents.RPLTab");
  if ([tab isSubclassOfClass:UIView.class] &&
      [tab instancesRespondToSelector:@selector(contextMenuInteraction:configurationForMenuAtLocation:)]) {
    %init(RFFollowingSortHooks, RFTab = tab);
    gMenuHooked = YES;
  }
}
