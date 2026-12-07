// SideMenuSections.x
//
// Hides sections of the side menu (behind the sidebar button at the top left of Home): "Games on
// Reddit", "Resources" and "Reddit Pro".
//
// The side menu is a table fed by a diffable data source. Its sections are values of the Swift enum
// CommunityDrawer.CommunityDrawerViewSection, which describe themselves as e.g.
//   CommunityDrawer.CommunityDrawerViewSection.gamesOnReddit(isCollapsed: false)
// Every snapshot passes through the private class hooked below before it's shown, so the hidden
// sections are deleted from it there. Other lists leave after one look at their first section.

#import <UIKit/UIKit.h>
#import "PreferenceKeys.h"

@interface __UIDiffableDataSource : NSObject
@end

@interface NSObject (RFDiffableSnapshot)
- (NSArray *)sectionIdentifiers;
- (void)deleteSectionsWithIdentifiers:(NSArray *)identifiers;
@end

static NSString *const kRFSideMenuSectionPrefix = @"CommunityDrawer.CommunityDrawerViewSection.";

static void RFRemoveHiddenSideMenuSections(id snapshot) {
  if (![snapshot respondsToSelector:@selector(sectionIdentifiers)] ||
      ![snapshot respondsToSelector:@selector(deleteSectionsWithIdentifiers:)])
    return;
  NSArray *sections = [snapshot sectionIdentifiers];
  if (![[sections.firstObject description] hasPrefix:kRFSideMenuSectionPrefix]) return;

  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  NSDictionary<NSString *, NSString *> *settingForSection = @{
    @"gamesOnReddit" : kRedditFilterSideMenuGames,
    @"resources" : kRedditFilterSideMenuResources,
    @"redditPro" : kRedditFilterSideMenuRedditPro,
  };
  NSMutableArray *hidden = [NSMutableArray array];
  for (id section in sections) {
    NSString *name = [section description];
    if (![name hasPrefix:kRFSideMenuSectionPrefix]) continue;
    name = [[name substringFromIndex:kRFSideMenuSectionPrefix.length] componentsSeparatedByString:@"("].firstObject;
    NSString *setting = settingForSection[name];
    if (setting && [defaults boolForKey:setting]) [hidden addObject:section];
  }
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
%end
