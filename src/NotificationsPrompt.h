#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif
// Stops Reddit's own prompts asking to turn notifications on, before iOS asks for permission. The system
// permission prompt is left alone, so notifications can still be turned on from Reddit's settings.
void RFSetHideNotificationsPrompt(BOOL hide);
BOOL RFHidesNotificationsPrompt(void);

// Whether a view controller with this runtime class name is Reddit's full-screen notifications prompt.
BOOL RFIsNotificationsPromptClass(NSString *className);

// The words Reddit's notifications prompts use, in every language it has.
@interface RFNotificationsPromptTexts : NSObject
// Reads them from Reddit's string files. Empty if they aren't where they're expected.
- (instancetype)initWithAppPath:(NSString *)appPath;
// Where "Not now" is among an alert's buttons, or NSNotFound if it isn't one of Reddit's notifications
// prompts or has no such button.
- (NSUInteger)notNowIndexForTitle:(NSString *)title message:(NSString *)message buttons:(NSArray<NSString *> *)buttons;
@end
#ifdef __cplusplus
}
#endif
