// RedditTheme.h
//
// Reddit can be dark while iOS is light, or the other way round, and doesn't tell iOS. These find out which
// Reddit is, so that what's built from iOS's own colours (sheets, alerts, buttons) can match it.

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif
// A neutral colour of Reddit's theme, such as "background" or "contentStrong". nil if it can't be had.
UIColor *RFPaletteColor(UIView *view, NSString *token);
// What to give overrideUserInterfaceStyle, for something to look as Reddit does: unspecified when that's how
// iOS looks anyway (so it goes on following iOS), or when it can't be told.
UIUserInterfaceStyle RFRedditStyle(UIView *view);
// The same from Reddit's Dark Mode settings, for while it's launching: its theme isn't there yet, and reads as light.
UIUserInterfaceStyle RFRedditStyleAtLaunch(void);
// Whether this background is a dark or a light one.
UIUserInterfaceStyle RFStyleForBackground(UIColor *background);
// Has a view of ours look as Reddit does from now on, also when Reddit's theme changes.
void RFFollowRedditTheme(UIView *view);
#ifdef __cplusplus
}
#endif
