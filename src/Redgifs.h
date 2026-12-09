// Redgifs.h
//
// Looks up RedGIFs' own video files, which keep the sound that Reddit's copies drop.

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

// Calls completion with {RedGIFs ID: video URL} for the IDs that have sound. With hd, uses each
// video's HD file when there is one, then SD. Otherwise prefers SD, then HD. Videos that couldn't be
// looked up are left out, so the caller keeps Reddit's version for them. Never fails, and gives up
// after a few seconds.
void RFFetchRedgifsVideos(NSArray<NSString *> *ids, BOOL hd,
                          void (^completion)(NSDictionary<NSString *, NSString *> *videoURLs));

// YES on Wi-Fi, without Low Data Mode. Starts a network monitor on first use, and is NO until it has
// heard from the network, so a caller preferring HD falls back to SD rather than using extra data.
BOOL RFRedgifsOnWiFi(void);

// Fetches the temporary RedGIFs token ahead of time, so the first page with RedGIFs videos only waits
// for the lookups themselves. Does nothing while there's a token or one is being fetched.
void RFRedgifsWarmUp(void);

// Today's RedGIFs videos, for the RedGIFs settings page: how many were swapped to RedGIFs' file as pages
// loaded (seen or not), how many have no sound on RedGIFs (Reddit's copy is kept), and how many RedGIFs
// didn't answer in time for (Reddit's silent copy played). Each video counts once per launch for each of these. Only counted while "Count
// videos" is on, and kept on the device only, for the current day.
typedef struct {
  NSInteger played, silent, failed;
} RFRedgifsCounts;
RFRedgifsCounts RFRedgifsToday(void);

// Where today's counts are saved (not a setting, so not in PreferenceKeys.h or backups).
#define kRFRedgifsTodayKey @"kRedditFilterRedgifsToday"

// Forgets today's counts (when "Count videos" is turned off).
void RFRedgifsClearToday(void);

// Posted on the main queue when today's counts change.
extern NSString *const RFRedgifsTodayDidChangeNotification;

#ifdef __cplusplus
}
#endif
