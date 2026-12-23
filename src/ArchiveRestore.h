// ArchiveRestore.h
//
// Show removed posts and comments: Reddit sends a removed or deleted comment without its text, and a
// removed post without its title and text. With the switch on, they're looked up in Arctic Shift, a
// public archive of Reddit, and put back, marked as recovered. Anything the archive didn't keep (or
// only kept after it was removed) stays as Reddit shows it.

#import <Foundation/Foundation.h>

// What happened when RedditFilter asked the archive, or Reddit on its behalf, for Diagnostics (counts only).
typedef NS_ENUM(NSInteger, RFArchiveEvent) {
  RFArchiveEventAnswered,      // the archive answered
  RFArchiveEventBusy,          // it said it was busy (its 422), or took too long
  RFArchiveEventLimited,       // rate limited or failing (429, 5xx): left alone for a while
  RFArchiveEventFailed,        // any other failure, such as no connection
  RFArchiveEventSkipped,       // not asked: waiting after a limit, or queued too long
  RFArchiveEventCommentsFound, // Reddit's comments lookup answered
  RFArchiveEventCommentsUnknown, // ...answered without its list: it no longer knows the request
  RFArchiveEventCommentsFailed,
  RFArchiveEventPostsFound,    // Reddit's posts lookup answered
  RFArchiveEventPostsUnknown,
  RFArchiveEventPostsFailed,
  RFArchiveEventRestored,      // posts or comments put back (count)
};

#ifdef __cplusplus
extern "C" {
#endif

// Who hears about each event (Diagnostics, set by Tweak.xm, so this file doesn't need it). Any thread.
void RFArchiveSetObserver(void (*observer)(RFArchiveEvent event, NSUInteger count));
void RFArchiveNote(RFArchiveEvent event, NSUInteger count);

// Whether the archive is answering, going by its last response. Nothing is sent to find out, so it's
// unknown until something has been looked up since the app opened.
typedef NS_ENUM(NSInteger, RFArchiveStatus) { RFArchiveStatusUnknown, RFArchiveStatusAnswering, RFArchiveStatusNotAnswering };
RFArchiveStatus RFArchiveCurrentStatus(void);
// Posted on the main thread when it changes.
extern NSNotificationName const RFArchiveStatusDidChangeNotification;
// The status after a request: its HTTP status (0 for no response), its error if any, and whether the answer
// could be read. A refusal ("slow down") still counts as answering, and no connection on this device's side
// says nothing about the archive, so `previous` stays.
RFArchiveStatus RFArchiveStatusAfter(RFArchiveStatus previous, NSInteger httpStatus, NSError *error, BOOL answered);

// The posts and comments in a post page's answer (PostInfoById, PostInfoByIdComments) that Reddit
// sent without their text, as full names ("t1_abc", "t3_abc"), in order and without repeats.
NSArray<NSString *> *RFArchiveMissingNames(NSData *data);

// The answer with the posts and comments in `archived` ({full name: the archive's copy}) given back
// their text (and a post its title), marked as recovered. Copies the archive only has removed too are
// skipped. nil if nothing changed.
NSData *RFArchiveRestored(NSData *data, NSDictionary<NSString *, NSDictionary *> *archived);

// The same, saying whether it's the first page of a post's comments: a post its author deleted gets its
// archived copy as a pinned first comment there (its own page can't be filled in).
NSData *RFArchiveRestoredPage(NSData *data, NSDictionary<NSString *, NSDictionary *> *archived, BOOL firstPage);

// The same, with a live post of a deleted post's community (from RFArchiveLivePostTemplate), for a post
// RFArchiveCanShowWhole said yes to: the post answer (PostInfoById, postAnswer YES) then has the post
// made whole, copied from it, and neither answer gets the pinned comment. nil livePost works as
// RFArchiveRestoredPage.
NSData *RFArchiveRestoredPostPage(NSData *data, NSDictionary<NSString *, NSDictionary *> *archived, BOOL firstPage, NSDictionary *livePost,
                                  BOOL postAnswer);

// The answer with the removed comments in `names` (those RFArchiveWithoutCopy gave) saying "Not in the
// archive" where their text would be. Only comments Reddit still sends most of: one its author deleted
// comes without even a time, so it stays as Reddit shows it. nil if nothing changed.
NSData *RFArchiveLabelled(NSData *data, NSSet<NSString *> *names);

// Whether the post its author deleted in a post page's answer can be made whole from the archive's
// copy and the live post. Decided once per post, so its two answers agree.
BOOL RFArchiveCanShowWhole(NSData *data, NSDictionary *copy, NSDictionary *livePost);

// For a post page's answer about a post its author deleted: its community, as {id: "t5_…", name, post:
// the post's full name}. nil
// for any other answer.
NSDictionary<NSString *, NSString *> *RFArchiveDeletedPostCommunity(NSData *data);

// The post from a PostInfoById answer about a live post of that community (by ID), when it's a whole one
// that can be copied. nil otherwise.
NSDictionary *RFArchiveLivePostTemplate(NSData *data, NSString *communityId);

// The newest posts the archive has from a community (its name), as full names, leaving out those with
// no author. nil when the archive couldn't be asked. Waits its turn with the other searches.
void RFArchiveFetchCommunityPosts(NSString *community, void (^completion)(NSArray<NSString *> *names));

// Reddit's rich text (the JSON string its app reads) for markdown, with an italic label paragraph
// first when label is given. Exposed for the tests.
NSString *RFArchiveRichText(NSString *markdown, NSString *label);

// Looks the full names up in the archive and calls completion with {full name: the archive's copy}
// for those it has. Never fails, gives up after a few seconds, and remembers answers for a while.
// Waits out the archive's rate limit rather than asking again.
void RFArchiveFetch(NSArray<NSString *> *names, void (^completion)(NSDictionary<NSString *, NSDictionary *> *found));

// The copies RFArchiveFetch or RFArchiveFetchUserPage already found of these, without asking.
NSDictionary<NSString *, NSDictionary *> *RFArchiveCachedCopies(NSArray<NSString *> *names);

// Those the archive has said it can't help with: it answered without them in the last couple of minutes
// (it saves new comments with a delay, so that doesn't last), or only has them removed too. Not ones it
// couldn't be asked about.
NSSet<NSString *> *RFArchiveWithoutCopy(NSArray<NSString *> *names);

// One page (up to limit) of a user's archived posts or comments (kind "posts" or "comments"), newest
// first, between the given times (seconds since 1970; 0 for no limit). nil when the archive couldn't be
// asked. Searches run one at a time, as the archive asks.
void RFArchiveFetchUserPage(NSString *kind, NSString *username, double after, double before, NSUInteger limit,
                            void (^completion)(NSArray<NSDictionary *> *items));

#ifdef __cplusplus
}
#endif
