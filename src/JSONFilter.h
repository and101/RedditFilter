// JSONFilter.h
//
// Pure-Foundation response filtering used by the NSURLSession hook in
// Tweak.xm. Nothing in here touches UIKit or Reddit classes, which keeps the
// logic small, easy to read and testable on its own.

#import <Foundation/Foundation.h>

typedef struct {
  BOOL promoted;
  BOOL recommended;
  BOOL nsfw;
  BOOL awards;
  BOOL scores;
  BOOL automod;
  BOOL videosForYou;
  BOOL extraCards; // hide suggestion, promo and survey cards in feeds
  BOOL keywords; // YES when RFSetFilterKeywords was given at least one keyword
  BOOL keywordComments; // also hide comments that mention a keyword
  BOOL keywordCommentReplies; // ...and their replies. NO: leave a placeholder and keep the replies
  BOOL redgifsDirect; // play RedGIFs videos from RedGIFs, with sound, instead of Reddit's silent copy
  BOOL redgifsHD; // prefer the larger HD file
  BOOL redgifsHDWiFiOnly; // keep HD for Wi-Fi, rather than mobile data or Low Data Mode
  BOOL cleanShareLinks; // share plain links instead of Reddit's /s/ links tied to the account
  BOOL archiveProfiles; // ...and fill hidden profiles from it (not a filter)
  BOOL archiveRestore; // put back removed posts' and comments' text from an archive (not a filter)
  BOOL followingSort; // turn on Reddit's own sort menu on the Following tab (an experiment)
  BOOL classicCommentViewer; // the full-screen media viewer from before the vertical post feed
  BOOL mediaSameSubreddit; // the full-screen viewer opened from a subreddit only moves through its posts (not a filter)
  BOOL gamesTab; // hide the Games tab: the account is told it isn't eligible for it
} RFPrefs;

#ifdef __cplusplus
extern "C" {
#endif

// YES if at least one filter is switched on.
BOOL RFPrefsAnyEnabled(RFPrefs prefs);

// Posts whose title or text contains one of these words or phrases are hidden
// (and comments too with keywordComments). Matching is whole-word and ignores
// case and accents. Thread-safe.
void RFSetFilterKeywords(NSArray<NSString *> *keywords);

// A keyword entry that's a rule on a post's website or flair ("site:example.com", "flair:Meme",
// "r/gaming flair:Meme"), or nil for ordinary words. Rules are checked against feed posts' details.
NSDictionary *RFPostRule(NSString *entry);

// Best-effort GraphQL operation name for a request: the Apollo
// X-APOLLO-OPERATION-NAME header, then "operationName" in the JSON body, then
// the ?operationName= query item. Returns @"Unknown" when none is found.
NSString *RFOperationName(NSURLRequest *request);

// A link with its tracking query items (utm_*, share_id and the like) removed; nil if it isn't a link.
NSString *RFCleanShareURL(NSString *url);

// Block trackers: whether a request goes to an analytics, ad-conversion or crash-report service (AppsFlyer,
// Firebase, Crashlytics, Google and Facebook ad services). Nothing the app needs to work: logging in, feeds,
// media and notifications all use other addresses. Reddit's own event logging isn't blocked, as Home relies
// on its "seen" events not to show the same posts again.
BOOL RFIsTrackerURL(NSURL *url);

// Clean share links: the answer to the app's CreateShareUrl request, made here instead of by Reddit,
// whose /s/ short links are tied to the account that shared them. The plain link the app asked to
// shorten, without tracking. Returns nil if the request isn't one RedditFilter recognises.
NSData *RFLocalShareURLResponse(NSURLRequest *request);

// Sort Following: the same feed request asked for in another sort ("HOT", "TOP") and time ("WEEK",
// "ALL" and so on; nil leaves it out). nil if the request has no variables to change.
NSURLRequest *RFFeedRequestInSort(NSURLRequest *request, NSString *sort, NSString *time);

// Filters a GraphQL response. Returns the new response bytes, or nil when the
// response was left untouched (not JSON, ignored operation, nothing to change),
// in which case the caller should pass the original data through.
NSData *RFFilteredResponseData(NSData *data, NSString *operationName, RFPrefs prefs);

// Reddit's cached copy of its experiments (an ExperimentVariants file), edited as the fresh ones are
// in RFFilteredResponseData: without the ones that make the app load ads where the filter can't see
// them (promoted) or the vertical media feed (classicCommentViewer), and with the Following sort menu's
// experiment (followingSort). The app reads it at launch, before it fetches fresh ones. Returns nil if
// nothing changed.
NSData *RFCachedExperimentsForPrefs(NSData *data, RFPrefs prefs);

// Whether a cached experiments file puts the account in Reddit's vertical media viewer (the experiment
// Classic comment viewer removes): 1 if it does, 0 if it doesn't, -1 if the file can't be read.
int RFCachedVerticalViewer(NSData *data);

// Stay in the subreddit: the full-screen viewer asks for its next posts with RecommendedMedia, which
// mixes in posts from similar subreddits. These are the subreddits (t5_ ids) a request is seeded with
// when the viewer was opened from a subreddit, or nil for other requests.
NSSet<NSString *> *RFMediaFeedCommunities(NSDictionary *variables);

// A RecommendedMedia page with only those subreddits' posts (ads are left to Promoted), after the
// posts of `earlier` (a page made here before) when given. *posts is how many posts it then has, and
// *nextCursor the cursor of the page after it (nil at the end). nil if the page can't be read.
NSData *RFMediaPageInCommunities(NSData *data, NSSet<NSString *> *communities, NSData *earlier, NSUInteger *posts,
                                 NSString **nextCursor);

// The same RecommendedMedia request for the page after `cursor`, or nil.
NSURLRequest *RFMediaFeedRequestAfter(NSURLRequest *request, NSString *cursor);

// Feed cards only carry the first 300 characters of a post's text. Returns a request for the full
// posts on a feed page (the one the app itself makes after showing the page), or nil when there are
// no keywords or no posts to check.
NSURLRequest *RFPostDetailsRequest(NSURLRequest *feedRequest, NSData *feedData, RFPrefs prefs);

// Hides the cards on a feed page whose full post text mentions a keyword. Returns nil if nothing
// changed.
NSData *RFFeedHidingFullTextMatches(NSData *feedData, NSData *detailsData, RFPrefs prefs);

// Keeps the app's own request for full posts as the model for RFPostDetailsRequest, so it stays
// right when Reddit changes it.
void RFRememberPostDetailsRequest(NSURLRequest *request);

// A request for the full details (FeedPostDetailsByIds) of these posts ("t3_…"), signed in as the feed
// request is. nil without IDs.
NSURLRequest *RFPostDetailsRequestForIds(NSURLRequest *feedRequest, NSArray<NSString *> *ids);

// Reddit plays RedGIFs posts from its own copy of the video, which has no sound. Returns the
// RedGIFs IDs of those videos in a response (lowercase, no duplicates), or nil if there are none.
NSArray<NSString *> *RFRedgifsIds(NSData *data);

// Points those videos at RedGIFs' own files instead ({RedGIFs ID: video URL}). Returns nil if
// nothing changed.
NSData *RFRedgifsResponse(NSData *data, NSDictionary<NSString *, NSString *> *videoURLs);

// Hidden posts take no space, so a first Home page that's mostly hidden can be too short to scroll,
// and the app only loads more when you scroll. Returns the request for the next page when the
// (already filtered) first page has fewer than a screenful of visible posts, else nil.
NSURLRequest *RFFeedTopUpRequest(NSURLRequest *request, NSData *filteredData);

// Appends the next page's posts to the first page and takes its pagination info.
// Returns nil if either page can't be read.
NSData *RFMergedFeedPages(NSData *firstPage, NSData *nextPage);

#ifdef __cplusplus
}
#endif
