// SideMenuSections.x
//
// Hides sections of the side menu (behind the sidebar button at the top left of Home): "Recently
// visited", "Games on Reddit", "Resources" and "Reddit Pro".
//
// The side menu is a table fed by a diffable data source. Its sections are values of the Swift enum
// CommunityDrawerViewSection, which describe themselves as e.g.
//   CommunityDrawer_Rendering_Internal.CommunityDrawerViewSection.gamesOnReddit(isCollapsed: false)
// (the module was CommunityDrawer before 2026.48, so it's left out when matching).
// Every snapshot passes through the private class hooked below before it's shown, so the hidden
// sections are deleted from it there. Other lists are told apart by their first section, once each.
// Sections that can be collapsed (Resources, Reddit Pro) also get their rows in a snapshot of their
// own, which would add the section back, so those are dropped too.

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "PreferenceKeys.h"

@interface __UIDiffableDataSource : NSObject
@end

@interface NSObject (RFDiffableSnapshot)
- (NSArray *)sectionIdentifiers;
- (void)deleteSectionsWithIdentifiers:(NSArray *)identifiers;
@end

static NSString *const kRFSideMenuSectionType = @".CommunityDrawerViewSection.";

// "gamesOnReddit" for a side menu section, nil for other lists' sections.
static NSString *RFSideMenuSectionName(id section) {
  NSString *description = [section description];
  NSRange type = [description rangeOfString:kRFSideMenuSectionType];
  if (type.location == NSNotFound || type.location > 80) return nil;
  NSString *name = [description substringFromIndex:NSMaxRange(type)];
  return [name componentsSeparatedByString:@"("].firstObject;
}

// The setting that hides this side menu section, or nil for other sections and other lists.
static NSString *RFSideMenuSetting(id section) {
  NSString *name = RFSideMenuSectionName(section);
  if (!name) return nil;
  static NSDictionary<NSString *, NSString *> *settingForSection;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    settingForSection = @{
      @"recentlyVisited" : kRedditFilterSideMenuRecent,
      @"recently" : kRedditFilterSideMenuRecent,
      @"gamesOnReddit" : kRedditFilterSideMenuGames,
      @"resources" : kRedditFilterSideMenuResources,
      @"redditPro" : kRedditFilterSideMenuRedditPro,
    };
  });
  return settingForSection[name];
}

static BOOL RFSideMenuSectionHidden(id section) {
  NSString *setting = RFSideMenuSetting(section);
  return setting && [NSUserDefaults.standardUserDefaults boolForKey:setting];
}

// Whether a data source feeds the side menu: @YES or @NO once one of its snapshots had a section, so
// other lists aren't looked at again; nil before that.
static char kRFSideMenuSourceKey;

static NSNumber *RFIsSideMenuSource(id dataSource, NSArray *sections) {
  NSNumber *known = objc_getAssociatedObject(dataSource, &kRFSideMenuSourceKey);
  if (known || !sections.count) return known;
  known = @(RFSideMenuSectionName(sections.firstObject) != nil);
  objc_setAssociatedObject(dataSource, &kRFSideMenuSourceKey, known, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  return known;
}

static void RFRemoveHiddenSideMenuSections(id dataSource, id snapshot) {
  if (![snapshot respondsToSelector:@selector(sectionIdentifiers)] ||
      ![snapshot respondsToSelector:@selector(deleteSectionsWithIdentifiers:)])
    return;
  NSArray *sections = [snapshot sectionIdentifiers];
  if (![RFIsSideMenuSource(dataSource, sections) boolValue]) return;

  NSMutableArray *hidden = [NSMutableArray array];
  for (id section in sections)
    if (RFSideMenuSectionHidden(section)) [hidden addObject:section];
  if (hidden.count) [snapshot deleteSectionsWithIdentifiers:hidden];
}

%hook __UIDiffableDataSource
- (void)applyDifferencesFromSnapshot:(id)snapshot {
  RFRemoveHiddenSideMenuSections(self, snapshot);
  %orig;
}
- (void)applyDifferencesFromSnapshot:(id)snapshot animatingDifferences:(BOOL)animated {
  RFRemoveHiddenSideMenuSections(self, snapshot);
  %orig;
}
- (void)applyDifferencesFromSnapshot:(id)snapshot animatingDifferences:(BOOL)animated completion:(void (^)(void))completion {
  RFRemoveHiddenSideMenuSections(self, snapshot);
  %orig;
}
- (void)applyDifferencesFromSnapshot:(id)snapshot completion:(void (^)(void))completion {
  RFRemoveHiddenSideMenuSections(self, snapshot);
  %orig;
}
- (void)reloadFromSnapshot:(id)snapshot {
  RFRemoveHiddenSideMenuSections(self, snapshot);
  %orig;
}
- (void)reloadFromSnapshot:(id)snapshot completion:(void (^)(void))completion {
  RFRemoveHiddenSideMenuSections(self, snapshot);
  %orig;
}
- (void)applySnapshot:(id)snapshot {
  RFRemoveHiddenSideMenuSections(self, snapshot);
  %orig;
}
// A collapsible section's own rows: applying them would add the section back.
- (void)applySnapshot:(id)sectionSnapshot toSection:(id)section animatingDifferences:(BOOL)animated completion:(void (^)(void))completion {
  NSNumber *sideMenu = RFIsSideMenuSource(self, nil);
  if ((sideMenu && !sideMenu.boolValue) || !RFSideMenuSectionHidden(section)) {
    %orig;
    return;
  }
  if (completion) dispatch_async(dispatch_get_main_queue(), completion);
}
%end
