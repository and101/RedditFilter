#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif
// Sort Following: Reddit's own sort menu on the Following tab has Best and New. This adds Top, with a
// time range, to it. Returns the time range Top is set to ("HOUR" to "ALL"), or nil when Reddit's own
// sort is used. Thread-safe.
NSString *RFFollowingTopTime(void);
#ifdef __cplusplus
}
#endif
