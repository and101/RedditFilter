// ArchiveAsk.h
//
// Show removed, "Only when asked": nothing about a post is sent to the archive until you tap "Show
// removed" on its page. The button shows when Reddit sent something on the page without its text. The
// tap counts for that post until you leave it.

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

// Turns the mode on or off. Any thread.
void RFArchiveAskSetOn(BOOL on);

// Whether the archive may be asked about this post ("t3_…") now. Any thread.
BOOL RFArchiveAskAllows(NSString *post);

// Names Reddit sent without their text on this post's page, not looked up. Any thread.
void RFArchiveAskNoteMissing(NSString *post, NSArray<NSString *> *names);

// The comments of a post you asked about (or the post itself, comments NO) were handed over: whether the
// archive answered about everything missing, and whether anything came back. Only for what was asked for
// after the tap. The button says how it went once the comments are in, and the post too if it was missing.
// Any thread.
void RFArchiveAskFinished(NSString *post, BOOL comments, BOOL answered, BOOL recovered);

// The post or its comments didn't load. Any thread.
void RFArchiveAskFailed(NSString *post);

#ifdef __cplusplus
}
#endif
