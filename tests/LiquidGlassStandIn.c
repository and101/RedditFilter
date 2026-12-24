// Stands in for Reddit's ExtensionDependencies framework: its two Liquid Glass checks, on an iPad.
#include <stdbool.h>
#include <stdint.h>
bool RedditGlassEnabled(void) __asm("_$sSo8NSBundleC16RedditFoundationE20isLiquidGlassEnabledSbvg");
uint32_t RedditGlassEnvironment(void) __asm("_$s16RedditFoundation22LiquidGlassEnvironmentV7currentACvgZ");
bool RedditGlassEnabled(void) { return true; }
uint32_t RedditGlassEnvironment(void) { return 0x101; } // isAvailable and isPadIdiom
