// PreferenceKeys.h
//
// The keys of RedditFilter's own settings. Kept Foundation only (unlike Preferences.h, which
// imports UIKit) so the macOS tests and the backup code can use them.

#import <Foundation/Foundation.h>

#define kRedditFilterPromoted @"kRedditFilterPromoted"
#define kRedditFilterRecommended @"kRedditFilterRecommended"
#define kRedditFilterNSFW @"kRedditFilterNSFW"
#define kRedditFilterAwards @"kRedditFilterAwards"
#define kRedditFilterScores @"kRedditFilterScores"
#define kRedditFilterAutoCollapseAutoMod @"kRedditFilterAutoCollapseAutoMod"
#define kRedditFilterCollapsePinned @"kRedditFilterCollapsePinned"
#define kRedditFilterSwipeToCollapse @"kRedditFilterSwipeToCollapse"
#define kRedditFilterSwipeCollapseHaptics @"kRedditFilterSwipeCollapseHaptics"
#define kRedditFilterTapToCollapse @"kRedditFilterTapToCollapse" // with swipe on, keep tap and long press too
#define kRedditFilterSwipeLeftToCollapse @"kRedditFilterSwipeLeftToCollapse" // with swipe on, left swipes collapse
#define kRedditFilterSwipeRightToCollapse @"kRedditFilterSwipeRightToCollapse" // with swipe on, right swipes collapse
#define kRedditFilterSwipePosts @"kRedditFilterSwipePosts" // swipe posts in feeds to upvote, downvote or save
#define kRedditFilterVideosForYou @"kRedditFilterVideosForYou"
#define kRedditFilterExtraCards @"kRedditFilterExtraCards" // hide suggestion, promo and survey cards in feeds
#define kRedditFilterRefreshPill @"kRedditFilterRefreshPill" // hide the floating "new posts" button on Home
#define kRedditFilterGamesTab @"kRedditFilterGamesTab" // hide the Games tab in the tab bar
#define kRedditFilterCommunitiesTab @"kRedditFilterCommunitiesTab" // hide the Communities tab in the tab bar
#define kRedditFilterBananaCounter @"kRedditFilterBananaCounter" // stop Reddit's Banana Counter Live Activity
#define kRedditFilterNotificationsPrompt @"kRedditFilterNotificationsPrompt" // hide Reddit's prompt asking to turn on notifications
#define kRedditFilterLiquidGlass @"kRedditFilterLiquidGlass" // turn off iOS's Liquid Glass design in the app
#define kRedditFilterTranslations @"kRedditFilterTranslations" // ask Reddit not to machine-translate posts and comments
#define kRedditFilterSideMenuRecent @"kRedditFilterSideMenuRecent" // hide "Recently visited" in the side menu
#define kRedditFilterSideMenuGames @"kRedditFilterSideMenuGames" // hide "Games on Reddit" in the side menu
#define kRedditFilterSideMenuResources @"kRedditFilterSideMenuResources" // hide "Resources" in the side menu
#define kRedditFilterSideMenuRedditPro @"kRedditFilterSideMenuRedditPro" // hide "Reddit Pro" in the side menu
#define kRedditFilterStartOnFollowing @"kRedditFilterStartOnFollowing" // Home opens on Following where it has tabs
#define kRedditFilterFollowingSort @"kRedditFilterFollowingSort" // show Reddit's own sort menu on the Following tab
#define kRedditFilterKeywords @"kRedditFilterKeywords" // array of strings
#define kRedditFilterKeywordComments @"kRedditFilterKeywordComments"
#define kRedditFilterKeywordCommentReplies @"kRedditFilterKeywordCommentReplies"
#define kRedditFilterRedgifsDirect @"kRedditFilterRedgifsDirect"
#define kRedditFilterRedgifsHD @"kRedditFilterRedgifsHD"
#define kRedditFilterRedgifsHDWiFiOnly @"kRedditFilterRedgifsHDWiFiOnly"
#define kRedditFilterRedgifsStats @"kRedditFilterRedgifsStats" // count today's RedGIFs videos for the RedGIFs page
#define kRedditFilterColoredComments @"kRedditFilterColoredComments"
#define kRedditFilterColoredCommentsApollo @"kRedditFilterColoredCommentsApollo"
#define kRedditFilterHideLinkPanel @"kRedditFilterHideLinkPanel"
#define kRedditFilterKeepFeedPosition @"kRedditFilterKeepFeedPosition" // don't reload Home after time away
#define kRedditFilterRestoreScreens @"kRedditFilterRestoreScreens" // reopen the community and post left open
#define kRedditFilterRestoreAfterSwipe @"kRedditFilterRestoreAfterSwipe" // restore even after Reddit was swiped away
#define kRedditFilterRestoreHours @"kRedditFilterRestoreHours" // restore for 12 or 24 hours after leaving, 0 = always
#define kRedditFilterSafariLinks @"kRedditFilterSafariLinks"
#define kRedditFilterClassicCommentViewer @"kRedditFilterClassicCommentViewer" // full-screen media: swipe up for the comments
#define kRedditFilterCheckUpdates @"kRedditFilterCheckUpdates"
#define kRedditFilterArchiveProfiles @"kRedditFilterArchiveProfiles" // with Show removed: fill hidden profiles from the archive
#define kRedditFilterArchiveRestore @"kRedditFilterArchiveRestore" // put back removed posts' and comments' text from an archive
#define kRedditFilterArchiveAsk @"kRedditFilterArchiveAsk" // with Show removed: only for posts you tap its button on
#define kRedditFilterCleanShareLinks @"kRedditFilterCleanShareLinks" // share plain links, not Reddit's /s/ ones
#define kRedditFilterBlockTrackers @"kRedditFilterBlockTrackers" // answer analytics, ad and crash-report requests on the device
#define kRedditFilterDiagnostics @"kRedditFilterDiagnostics" // record schema paths for bug reports
