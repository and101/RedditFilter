#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif
// Sort Following: Reddit's own sort menu on the Following tab has Best and New. This adds Hot, and Top
// and Controversial with a time range, to it. Returns the sort picked from those ("HOT", "TOP",
// "CONTROVERSIAL") with its time range in *time ("HOUR" to "ALL", nil for Hot), or nil when Reddit's
// own sort is used. Thread-safe.
NSString *RFFollowingAddedSort(NSString **time);
#ifdef __cplusplus
}
#endif
