// ArchiveRestore.h
//
// Show removed posts and comments: Reddit sends a removed or deleted comment without its text, and a
// removed post without its title and text. With the switch on, they're looked up in Arctic Shift, a
// public archive of Reddit, and put back, marked as recovered. Anything the archive didn't keep (or
// only kept after it was removed) stays as Reddit shows it.

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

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

// The icon for the "Recovered" badge on comments, as a URL (a data: URL works). Without one, comments
// get a plain text badge instead. Set from Tweak.xm, which can draw it.
void RFArchiveSetBadgeIcon(NSString *url);

// Reddit's rich text (the JSON string its app reads) for markdown, with an italic label paragraph
// first when label is given. Exposed for the tests.
NSString *RFArchiveRichText(NSString *markdown, NSString *label);

// Looks the full names up in the archive and calls completion with {full name: the archive's copy}
// for those it has. Never fails, gives up after a few seconds, and remembers answers for a while.
// Waits out the archive's rate limit rather than asking again.
void RFArchiveFetch(NSArray<NSString *> *names, void (^completion)(NSDictionary<NSString *, NSDictionary *> *found));

// One page (up to limit) of a user's archived posts or comments (kind "posts" or "comments"), newest
// first, between the given times (seconds since 1970; 0 for no limit). nil when the archive couldn't be
// asked. Searches run one at a time, as the archive asks.
void RFArchiveFetchUserPage(NSString *kind, NSString *username, double after, double before, NSUInteger limit,
                            void (^completion)(NSArray<NSDictionary *> *items));

#ifdef __cplusplus
}
#endif
