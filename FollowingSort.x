// Sort Following: Hot, Top and Controversial.
//
// With "Sort Following" on, Reddit shows its own sort menu on the Following tab (an experiment it gives
// some accounts, see JSONFilter.m), with Best and New. Reddit's server also takes Hot, and Top and
// Controversial with a time range, for that feed, but the menu has no such options. This adds them to
// Reddit's menu. The choice is kept in kRedditFilterFollowingPick, and Following's requests are then
// asked for in that sort (Tweak.xm). Picking Best or New goes back to Reddit's own sort. (The server
// takes Rising too, but with only the communities joined it's nearly always empty, so it's left out.)
//
// The menu is Reddit's RPLTab control's context menu, built in -contextMenuInteraction:
// configurationForMenuAtLocation:. Its actions are wrapped so a pick of Best or New also clears the sort
// added.
#import <UIKit/UIKit.h>
#import "FollowingSort.h"
#import "PreferenceKeys.h"

// The sort picked from those added, with its time range if it has one ("HOT", "TOP|WEEK"), unset for
// Reddit's own sort. Like Reddit's own choice of sort, it's where the feed was left rather than a
// setting, so backups leave it out.
static NSString *const kRedditFilterFollowingPick = @"kRedditFilterFollowingPick";
static NSString *const kRFFollowingTabId = @"feed-chip-id.following";
static NSString *const kRFFollowingSurfaceId = @"reddit_feed__content_view_following_surface";

// Reddit's time ranges for Top and Controversial, with the words its community sort menu uses.
static NSArray<NSArray<NSString *> *> *RFSortTimes(void) {
  return @[ @[ @"HOUR", @"Now" ], @[ @"DAY", @"Today" ], @[ @"WEEK", @"This week" ], @[ @"MONTH", @"This month" ],
            @[ @"YEAR", @"This year" ], @[ @"ALL", @"All time" ] ];
}

// Whether Reddit's menu could be hooked: without it, a sort added couldn't be changed back, so none is
// used.
static BOOL gMenuHooked;

static BOOL RFKnownTime(NSString *time) {
  for (NSArray *known in RFSortTimes())
    if ([known[0] isEqualToString:time]) return YES;
  return NO;
}

NSString *RFFollowingAddedSort(NSString **time) {
  if (time) *time = nil;
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  if (!gMenuHooked || ![defaults boolForKey:kRedditFilterFollowingSort]) return nil;
  NSArray<NSString *> *pick = [[defaults stringForKey:kRedditFilterFollowingPick] componentsSeparatedByString:@"|"];
  NSString *sort = pick.firstObject;
  NSString *pickedTime = pick.count == 2 ? pick[1] : nil;
  if ([sort isEqualToString:@"HOT"] && pick.count == 1) return sort;
  if (([sort isEqualToString:@"TOP"] || [sort isEqualToString:@"CONTROVERSIAL"]) && RFKnownTime(pickedTime)) {
    if (time) *time = pickedTime;
    return sort;
  }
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

// Picks one of the sorts added (time nil for Hot), or nil to go back to Reddit's own.
static void RFSetAddedSort(NSString *sort, NSString *time) {
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  if (sort) [defaults setObject:time ? [NSString stringWithFormat:@"%@|%@", sort, time] : sort forKey:kRedditFilterFollowingPick];
  else [defaults removeObjectForKey:kRedditFilterFollowingPick];
}

static UIAction *RFSortAction(NSString *title, NSString *sort, NSString *time, BOOL picked, __weak UIView *weakTab) {
  UIAction *action = [UIAction actionWithTitle:title image:nil identifier:nil handler:^(UIAction *a) {
    RFSetAddedSort(sort, time);
    RFReloadFollowing(weakTab);
  }];
  if (picked) action.state = UIMenuElementStateOn;
  return action;
}

// A submenu of time ranges for Top or Controversial, the range picked ticked and shown under its name.
static UIMenu *RFTimesMenu(NSString *title, NSString *sort, NSString *currentSort, NSString *currentTime,
                           __weak UIView *weakTab) {
  NSMutableArray *times = [NSMutableArray array];
  NSString *currentTitle = nil;
  for (NSArray<NSString *> *time in RFSortTimes()) {
    BOOL picked = [sort isEqualToString:currentSort] && [time[0] isEqualToString:currentTime];
    if (picked) currentTitle = time[1];
    [times addObject:RFSortAction(time[1], sort, time[0], picked, weakTab)];
  }
  UIMenu *menu = [UIMenu menuWithTitle:title image:nil identifier:nil options:0 children:times];
  if (@available(iOS 15.0, *)) menu.subtitle = currentTitle;
  return menu;
}

// Reddit's sort menu with Hot, Top and Controversial added after its own sorts. nil if it isn't the menu
// expected (no actions, or their handlers can't be reached), so Reddit's own is shown.
static UIMenu *RFMenuWithAddedSorts(UIMenu *menu, __weak UIView *weakTab) {
  NSString *time = nil;
  NSString *added = RFFollowingAddedSort(&time);
  NSMutableArray *children = [NSMutableArray array];
  BOOL hasActions = NO;
  for (NSUInteger i = 0; i < menu.children.count; i++) {
    UIMenuElement *child = menu.children[i];
    // The sorts may sit in a section of their own.
    if ([child isKindOfClass:UIMenu.class]) {
      UIMenu *inner = RFMenuWithAddedSorts((UIMenu *)child, weakTab);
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
                                           BOOL hadAdded = RFFollowingAddedSort(NULL) != nil;
                                           RFSetAddedSort(nil, nil);
                                           handler(original);
                                           // Already Reddit's sort: Reddit won't load it again by itself.
                                           if (hadAdded && wasPicked) RFReloadFollowing(weakTab);
                                         }];
    action.attributes = original.attributes;
    action.discoverabilityTitle = original.discoverabilityTitle;
    if (@available(iOS 15.0, *)) action.subtitle = original.subtitle;
    action.state = added ? UIMenuElementStateOff : original.state;
    [children addObject:action];
  }
  if (!hasActions) return nil;
  [children addObject:RFSortAction(@"Hot", @"HOT", nil, [added isEqualToString:@"HOT"], weakTab)];
  [children addObject:RFTimesMenu(@"Top", @"TOP", added, time, weakTab)];
  [children addObject:RFTimesMenu(@"Controversial", @"CONTROVERSIAL", added, time, weakTab)];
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
                                                    UIMenu *withAdded = menu ? RFMenuWithAddedSorts(menu, weakTab) : nil;
                                                    // Reddit's menu isn't as expected: a sort added couldn't be
                                                    // changed back, so it's dropped (the feed shows Reddit's
                                                    // sort from its next load).
                                                    if (!withAdded) RFSetAddedSort(nil, nil);
                                                    return withAdded ?: menu;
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
