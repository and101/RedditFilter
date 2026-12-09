// RedgifsViewer.x
//
// Part of "Play RedGIFs directly". The full-screen viewer decides by itself that a RedGIFs post is a
// GIF, and it plays GIFs muted, without a sound button, even when the file it plays (RedGIFs' own,
// swapped in by RFRedgifsResponse) has a sound track. So for those files it's told it's a video.

#import <Foundation/Foundation.h>
#import "Redgifs.h"

@interface TheatreMediaItem : NSObject
@property(nonatomic, strong) id contentUrl;
@end

static BOOL RFIsRedgifsFile(id url) {
  if ([url isKindOfClass:NSString.class]) url = [NSURL URLWithString:url];
  if (![url isKindOfClass:NSURL.class]) return NO;
  NSString *host = [url host].lowercaseString;
  return [host isEqualToString:@"redgifs.com"] || [host hasSuffix:@".redgifs.com"];
}

%hook TheatreMediaItem
- (BOOL)isGif {
  return RFRedgifsViewerSound() && RFIsRedgifsFile(self.contentUrl) ? NO : %orig;
}
%end
