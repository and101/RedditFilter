// ProfileCommentsRefresh.h
//
// Pull to refresh on a profile's Comments tab: Reddit's app (since 2026.49.0) takes the pull but answers it
// from its cache, without asking Reddit. The pull is made to skip the cache. If no request starts even
// so, the profile is opened again on the same tab, which does ask.

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

// Called from the network hook as the app asks for a profile's comments (UserComments). Any thread.
void RFProfileCommentsNoteRequest(void);

#ifdef __cplusplus
}
#endif
