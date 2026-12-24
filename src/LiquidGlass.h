#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif
// Gives the app the design from before iOS 26. Only works at launch, before anything is on screen.
void RFTurnOffLiquidGlass(void);
// Whether the app has Liquid Glass now: NO before iOS 26, or once it's been turned off.
BOOL RFLiquidGlassIsOn(void);
#ifdef __cplusplus
}
#endif
