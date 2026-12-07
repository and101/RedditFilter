// SideMenuSections.x
//
// Hides sections of the side menu (behind the sidebar button at the top left of Home): "Recently
// visited", "Games on Reddit", "Resources" and "Reddit Pro".
//
// The side menu is a table fed by a diffable data source. Its sections are values of the Swift enum
// CommunityDrawer.CommunityDrawerViewSection, which describe themselves as e.g.
//   CommunityDrawer.CommunityDrawerViewSection.gamesOnReddit(isCollapsed: false)
// Every snapshot passes through the private class hooked below before it's shown, so the hidden
// sections are deleted from it there. Other lists leave after one look at their first section.
// Sections that can be collapsed (Resources, Reddit Pro) also get their rows in a snapshot of their
// own, which would add the section back, so those are dropped too.

#import <UIKit/UIKit.h>
#import "PreferenceKeys.h"

@interface __UIDiffableDataSource : NSObject
@end

@interface NSObject (RFDiffableSnapshot)
- (NSArray *)sectionIdentifiers;
- (void)deleteSectionsWithIdentifiers:(NSArray *)identifiers;
@end

static NSString *const kRFSideMenuSectionPrefix = @"CommunityDrawer.CommunityDrawerViewSection.";

// The setting that hides this side menu section, or nil for other sections and other lists.
static NSString *RFSideMenuSetting(id section) {
  NSString *name = [section description];
  if (![name hasPrefix:kRFSideMenuSectionPrefix]) return nil;
  name = [[name substringFromIndex:kRFSideMenuSectionPrefix.length] componentsSeparatedByString:@"("].firstObject;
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

static void RFRemoveHiddenSideMenuSections(id snapshot) {
  if (![snapshot respondsToSelector:@selector(sectionIdentifiers)] ||
      ![snapshot respondsToSelector:@selector(deleteSectionsWithIdentifiers:)])
    return;
  NSArray *sections = [snapshot sectionIdentifiers];
  if (![[sections.firstObject description] hasPrefix:kRFSideMenuSectionPrefix]) return;

  NSMutableArray *hidden = [NSMutableArray array];
  for (id section in sections)
    if (RFSideMenuSectionHidden(section)) [hidden addObject:section];
  if (hidden.count) [snapshot deleteSectionsWithIdentifiers:hidden];
}

%hook __UIDiffableDataSource
- (void)applyDifferencesFromSnapshot:(id)snapshot {
  RFRemoveHiddenSideMenuSections(snapshot);
  %orig;
}
- (void)applyDifferencesFromSnapshot:(id)snapshot animatingDifferences:(BOOL)animated {
  RFRemoveHiddenSideMenuSections(snapshot);
  %orig;
}
- (void)applyDifferencesFromSnapshot:(id)snapshot animatingDifferences:(BOOL)animated completion:(void (^)(void))completion {
  RFRemoveHiddenSideMenuSections(snapshot);
  %orig;
}
- (void)applyDifferencesFromSnapshot:(id)snapshot completion:(void (^)(void))completion {
  RFRemoveHiddenSideMenuSections(snapshot);
  %orig;
}
- (void)reloadFromSnapshot:(id)snapshot {
  RFRemoveHiddenSideMenuSections(snapshot);
  %orig;
}
- (void)reloadFromSnapshot:(id)snapshot completion:(void (^)(void))completion {
  RFRemoveHiddenSideMenuSections(snapshot);
  %orig;
}
- (void)applySnapshot:(id)snapshot {
  RFRemoveHiddenSideMenuSections(snapshot);
  %orig;
}
// A collapsible section's own rows: applying them would add the section back.
- (void)applySnapshot:(id)sectionSnapshot toSection:(id)section animatingDifferences:(BOOL)animated completion:(void (^)(void))completion {
  if (!RFSideMenuSectionHidden(section)) {
    %orig;
    return;
  }
  if (completion) dispatch_async(dispatch_get_main_queue(), completion);
}
%end
