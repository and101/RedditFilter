// Runs in the iOS Simulator from tests/run-sim.sh, which passes FeedSwipe.x through Logos and includes it here:
// finding a post's ⋯ button, which Reddit gives no name of its own.
#include FEED_SWIPE_SOURCE

// The swipe's helpers in SwipeCollapse.x, not used here.
BOOL RFTouchBelongsToOwnHorizontalGesture(UIView *view, UIView *card) { return NO; }
void RFSuppressPagerRecognizersForSwipe(UIView *card, UIPanGestureRecognizer *swipe, BOOL right) {}
void RFRestorePagerRecognizersForSwipe(UIPanGestureRecognizer *swipe) {}
void RFRestorePagersIfSwipeNeverBegan(UIPanGestureRecognizer *swipe, NSInteger checksLeft) {}

static void Check(BOOL condition, NSString *message) {
  if (!condition) {
    NSLog(@"FAIL: %@", message);
    exit(1);
  }
}

// As on a phone without VoiceOver, where iOS doesn't name the view after its image.
@interface RFTestIcon : UIImageView
@end
@implementation RFTestIcon
- (NSString *)accessibilityIdentifier { return nil; }
@end

static UIImage *Icon(NSString *name) {
  NSString *file = [NSBundle.mainBundle.bundlePath stringByAppendingFormat:@"/%@.png", name];
  [NSFileManager.defaultManager createDirectoryAtPath:file.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
  UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(16, 16)];
  [[renderer PNGDataWithActions:^(UIGraphicsImageRendererContext *context) { [context fillRect:CGRectMake(0, 0, 16, 16)]; }] writeToFile:file atomically:YES];
  UIImage *image = [UIImage imageNamed:name];
  Check(image != nil, @"Load a test icon");
  return image;
}

static UIControl *Button(UIImage *image) {
  UIControl *button = [[UIControl alloc] initWithFrame:CGRectMake(0, 0, 32, 32)];
  [button addSubview:[[RFTestIcon alloc] initWithImage:image]];
  return button;
}

int main(void) {
  @autoreleasepool {
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 400, 200)], *bar = [[UIView alloc] initWithFrame:card.bounds];
    [card addSubview:bar];
    [bar addSubview:Button(Icon(@"rpl3/share"))];
    Check(RFOverflowButton(card) == nil, @"No ⋯ button on a post without one");
    UIControl *more = Button(Icon(@"rpl3/overflowHorizontal"));
    [bar addSubview:more];
    Check(RFOverflowButton(card) == more, @"Find the ⋯ button by its icon with accessibility off");
    more.hidden = YES;
    Check(RFOverflowButton(card) == nil, @"Leave a hidden ⋯ button");
    puts("Feed swipe tests passed");
  }
  return 0;
}
