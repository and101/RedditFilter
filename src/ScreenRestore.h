// ScreenRestore.h
//
// Restore open community and post: after iOS closes Reddit in the background, reopens the communities,
// profiles and posts that were open on Home, in the You tab or in the Inbox, with a jump back to your comment.

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

// Turns the restore on or off (it also needs Keep feed position).
void RFSetRestoreScreens(BOOL restore);
// For the feeds and these screens: restore even after Reddit was swiped away (otherwise only after iOS
// closed it), and for how many hours after leaving (0 = always).
void RFSetRestoreOptions(BOOL afterSwipe, NSInteger hours);
// Whether comment pages should be passed to RFScreenRestoreCommentsPage.
BOOL RFScreenRestoreWantsComments(void);
// Takes a post's comments (PostInfoByIdComments) as they're handed to the app, to note where you are in
// them. Always returns nil.
// generation is RFScreenRestoreCommentsGeneration() as the page was asked for: a page from before the
// comments were forgotten (filters changed, another account) isn't noted.
NSData *RFScreenRestoreCommentsPage(NSURLRequest *request, NSData *page, unsigned generation);
unsigned RFScreenRestoreCommentsGeneration(void);
// Takes a search's results (SearchDynamic) as they're handed to the app, so a post opened from them in the
// full-screen viewer can be named. Always returns nil.
// `generation` is RFScreenRestoreSearchGeneration() as the request was made: an answer from before the
// searches were forgotten (another account) is dropped. `order` is RFScreenRestoreNextSearchOrder() as the
// request was made: an older answer arriving later doesn't change where a newer search looked.
NSData *RFScreenRestoreSearchPage(NSURLRequest *request, NSData *page, unsigned generation, unsigned long long order);
unsigned long long RFScreenRestoreNextSearchOrder(void);
unsigned RFScreenRestoreSearchGeneration(void);
// Takes a custom feed's request (FetchMulti, MultiredditPostsSdui) as it's made, to name the custom feed
// screen being opened.
void RFScreenRestoreCustomFeedRequest(NSURLRequest *request);
// Takes a feed's first page as it's handed to the app, to name the screen it's for: Popular, or Latest from
// the side menu (Reddit's own feed screens are all one class, titled in the app's language).
void RFScreenRestoreFeedPage(NSString *operation, NSURLRequest *request);
// Forgets every post's comments (the comment filters changed, another account, incognito).
void RFScreenRestoreForgetComments(void);

// A profile screen's username, read from the screen (nil if it can't be found).
NSString *RFScreenRestoreProfileName(id profile);

#ifdef __OBJC__
@class UIButtonConfiguration;
// The look of the floating button on a post page ("Back to where you were"), and whether that one's offered.
UIButtonConfiguration *RFScreenRestoreButtonConfiguration(void);
BOOL RFScreenRestoreOffersJump(void);
// Posted on the main thread when that button comes or has gone.
extern NSNotificationName const RFScreenRestoreJumpDidChangeNotification;
#endif

// How the app was last closed, for Diagnostics: "Closed by iOS", "Swiped away", ...
NSString *RFLastCloseStatus(void);
// The same with what iOS kept, what was left open and what was done at launch. What was left open can name
// communities, profiles and posts, so a report leaves it out.
NSString *RFLastCloseDescription(BOOL forReport);

#ifdef __cplusplus
}
#endif
