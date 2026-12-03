// ArchiveProfiles.h
//
// Hidden profiles: Reddit lets people hide their posts and comments from their profile. Their Posts tab
// then only says they "keep their posts hidden", and their Comments tab is empty. With the switch on,
// both tabs are filled from Arctic Shift, the archive Show removed uses (ArchiveRestore.h), with what
// it saved of their posts and comments, newest first.

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

// The request's GraphQL variables, or nil.
NSDictionary *RFArchiveRequestVariables(NSURLRequest *request);

// YES when a profile's Posts answer (ProfileFeedSdui) is Reddit hiding them: just its "keeps their posts
// hidden" banner.
BOOL RFArchiveProfileIsHidden(NSData *data);

// YES when a Comments answer (UserComments) lists none, as Reddit's answer for a hidden profile does.
BOOL RFArchiveUserCommentsIsEmpty(NSData *data);

// Remembers whether a profile is hidden from the account looking at it (from its Posts answer), so its
// Comments answer, which doesn't say, is filled only while it is. Names are compared ignoring case.
void RFArchiveNoteProfile(NSString *username, NSString *account, BOOL hidden);
BOOL RFArchiveIsHiddenProfile(NSString *username, NSString *account);

// The cursor RedditFilter hands out for the next page of archived items (older than `before`, seconds
// since 1970), and back. A cursor that isn't one of these gives 0.
NSString *RFArchiveCursor(double before);
double RFArchiveCursorTime(id cursor);

// The cursor RedditFilter adds to the last page of a profile that isn't hidden, when the archive has
// more older items than one search gives: the pages after it are only the archive's items older than
// `before` that Reddit says are gone. And back; 0 for any other cursor (RFArchiveCursor's included).
NSString *RFArchiveRecoverCursor(double before);
double RFArchiveRecoverCursorTime(id cursor);

// The cursor for the page after these archive items: older than the oldest of them. It names the
// ones from that second, so the next search can take in that second again (the archive's `before`
// leaves it out, and more from the same second may come after them) without those.
NSString *RFArchiveRecoverCursorFor(NSArray<NSDictionary *> *items);
NSSet<NSString *> *RFArchiveRecoverCursorSeen(id cursor);
// The items without the seen ones (by archive id).
NSArray<NSDictionary *> *RFArchiveUnseen(NSArray<NSDictionary *> *items, NSSet<NSString *> *seen);

// A Posts or Comments answer with its next page asked for with `cursor`. nil if it has no list.
NSData *RFArchiveWithNextCursor(NSData *data, NSString *cursor);

// Reddit's last page is cut where the archive's first search ends, and its posts or comments older
// than that (`before`, seconds) are held back for the pages after it, so everything stays newest
// first. RFArchiveCutPage gives {"page": the page without them, "held": their list entries} (nil
// without data); they're kept with the cursor of the page after it (a few lists' worth, oldest
// forgotten first) and read back, not taken, so a page asked for again is the same.
NSDictionary *RFArchiveCutPage(NSData *data, double before);
void RFArchiveHoldEdges(NSString *kind, NSString *username, NSString *account, NSString *cursor, NSArray *edges);
NSArray *RFArchiveHeldEdges(NSString *kind, NSString *username, NSString *account, NSString *cursor);
// The pages of RedditFilter's own within one of Reddit's pages (not its last): where that page starts
// (floor, seconds) and Reddit's cursor for the page after it, kept with the cursor of RedditFilter's
// page the same way. nil when there are none.
void RFArchiveNoteResume(NSString *kind, NSString *username, NSString *account, NSString *cursor, double floor, NSString *redditCursor);
NSDictionary *RFArchiveResume(NSString *kind, NSString *username, NSString *account, NSString *cursor);
// Of the held entries, {"due": the ones from `before` on (all when before is 0), "rest": the older ones}.
NSDictionary *RFArchiveDueEdges(NSArray *held, double before);
// The page with these list entries put in by date. nil without either.
NSData *RFArchiveWithEdges(NSData *page, NSArray *edges);

// The created time (seconds since 1970) of the oldest of the archive's items, or 0.
double RFArchiveOldestTime(NSArray<NSDictionary *> *items);

// The community icon on the archive's post cards (the archive doesn't keep communities' own), as a URL
// (a data: URL works). Cards need one: without it the app shows none of them. Set from Tweak.xm,
// which can draw it.
void RFArchiveSetCommunityIcon(NSString *url);

// A Posts answer (ProfileFeedSdui) with the archive's posts as Reddit's post cards, after the banner
// in Reddit's answer when there's one (nil for later pages). NSFW posts are left out when hideNSFW.
// nextCursor is nil when there are no more. No cards without a community icon.
NSData *RFArchiveProfilePostsAnswer(NSData *redditAnswer, NSArray<NSDictionary *> *posts, BOOL hideNSFW, NSString *nextCursor);

// A Comments answer (UserComments) with the archive's comments. postTitles is {"t3_…": title} for the
// posts they're on, where known.
NSData *RFArchiveUserCommentsAnswer(NSArray<NSDictionary *> *comments, NSDictionary<NSString *, NSString *> *postTitles,
                                    NSString *nextCursor);

// Deleted posts on profiles: the posts on a page of a profile's Posts answer (ProfileFeedSdui) and
// the span of time they cover, as {"posts": set of "t3_…", "oldest": seconds, "newest": seconds,
// "hasNextPage": bool}. nil without post cards.
NSDictionary *RFArchiveProfilePageSpan(NSData *data);

// The archived posts within that span that aren't on the page, as "t3_…". (Including ones the request
// asked Reddit to leave out: RFArchiveGonePosts tells which are really gone.)
NSArray<NSString *> *RFArchiveMissingProfilePosts(NSArray<NSDictionary *> *archived, NSSet<NSString *> *shown, double oldest, double newest);

// Of those, the ones Reddit's details answer (FeedPostDetailsByIds) shows are gone: removed, or deleted
// (no author). One missing from the answer counts only when the archive's copy (in archived) says it
// was removed or deleted later. Anything else was left out for another reason (a filter, its author
// hiding it, or Reddit not showing it here), so it isn't brought back. Nothing without an answer.
NSSet<NSString *> *RFArchiveGonePosts(NSData *details, NSArray<NSString *> *candidates, NSArray<NSDictionary *> *archived);

// The page with the post cards of `cards` (a Posts answer made by RFArchiveProfilePostsAnswer, and
// filtered) put back in date order. nil if nothing changed.
NSData *RFArchiveProfileWithRecovered(NSData *data, NSData *cards);

// Where each page of a profile's tab (kind "posts" or "comments") ended, so the next page's search
// starts there and nothing between two pages is missed: noted with the cursor Reddit gave for the next
// page, and read back with the cursor that page is asked for with. 0 when unknown.
void RFArchiveNotePageBoundary(NSString *kind, NSString *username, NSString *account, NSString *nextCursor, double oldest);
double RFArchivePageBoundary(NSString *kind, NSString *username, NSString *account, NSString *cursor);
// The cursor for the next page in a Posts answer, or nil.
NSString *RFArchiveNextCursor(NSData *data);

// Deleted and removed comments on profiles, the same way: the comments on a page of a profile's
// Comments answer (UserComments) and the span of time they cover, as {"comments": set of "t1_…",
// "oldest": seconds, "newest": seconds, "hasNextPage": bool, "endCursor": cursor or missing}. A page
// with no comments and no next page gives an empty set and 0 for both times (everything is missing
// from it). nil for anything else, such as a profile Reddit can't show.
NSDictionary *RFArchiveCommentsPageSpan(NSData *data);

// The archived comments within that span that aren't on the page, as "t1_…".
NSArray<NSString *> *RFArchiveMissingProfileComments(NSArray<NSDictionary *> *archived, NSSet<NSString *> *shown, double oldest,
                                                     double newest);

// RFArchiveCommentsByIdsRequest asks Reddit about comments by id (LiveCommentsByIds, which the app has
// but doesn't ask with itself, so the request is built here), signed in as signedIn (any of the app's
// GraphQL requests). nil without ids. At most 100.
NSURLRequest *RFArchiveCommentsByIdsRequest(NSURLRequest *signedIn, NSArray<NSString *> *ids);

// Of the candidates, the ones Reddit's answer to that request shows are gone: removed (by anyone,
// including their author) or without an author. One missing from the answer counts only when the
// archive's copy says it was removed or deleted later. Nothing without an answer.
NSSet<NSString *> *RFArchiveGoneComments(NSData *answer, NSArray<NSString *> *candidates, NSArray<NSDictionary *> *archived);

// The page with the comments of `recovered` (a Comments answer made by RFArchiveUserCommentsAnswer,
// and filtered) put back in date order. nil if nothing changed.
NSData *RFArchiveCommentsWithRecovered(NSData *data, NSData *recovered);

#ifdef __cplusplus
}
#endif
