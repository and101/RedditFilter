// ProfileFavourites.h
//
// Favourites for followed users. The star next to a followed user in the side menu sends
// UpdateSubredditFavoriteState with the user's profile ID (t5_...), and Reddit's server answers
// {"ok": false} for every profile, so the app says "Sorry, can't reach Reddit" (the official app too).
// Reddit's older /api/favorite still works for profiles, but it takes the profile's name, so the names
// are noted from the side menu's list of followed users. Foundation only, so the macOS tests can use it.

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

// Notes each followed user's profile ID and name from the side menu's CommunityDrawerItemsV2 answer.
void RFProfileFavouritesNoteDrawer(NSData *response);

// For an UpdateSubredditFavoriteState that Reddit turned down for a followed user's profile, the same
// change through /api/favorite, with the app's sign-in. Nil when it wasn't turned down, or isn't a
// profile noted from the side menu.
NSURLRequest *RFProfileFavouriteRequest(NSURLRequest *request, NSData *response);

// Whether /api/favorite's answer (with a 200) says it worked: {} or {"json": {"errors": []}}.
BOOL RFProfileFavouriteSucceeded(NSData *response);

// The app's answer when /api/favorite made the change: Reddit's own, with "ok" true.
NSData *RFProfileFavouriteAnswer(NSData *response);

void RFProfileFavouritesForget(void); // for the tests

#ifdef __cplusplus
}
#endif
