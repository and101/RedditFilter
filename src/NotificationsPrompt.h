#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif
// Stops Reddit's own prompt asking to turn notifications on, before iOS asks for permission. The system
// permission prompt is left alone, so notifications can still be turned on from Reddit's settings.
void RFSetHideNotificationsPrompt(BOOL hide);
// Whether a view controller with this runtime class name is Reddit's notifications prompt and is hidden.
BOOL RFShouldHideNotificationsPrompt(NSString *className);
#ifdef __cplusplus
}
#endif
