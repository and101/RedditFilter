// Runs in the iOS Simulator from tests/run-sim.sh, which passes NotificationsPrompt.x through Logos and includes
// it here: the real hook, on real alerts. The app path it reads Reddit's words from is this test's own folder.
#include NOTIFICATIONS_PROMPT_SOURCE

static void Check(BOOL condition, NSString *message) {
  if (!condition) {
    NSLog(@"FAIL: %@", message);
    exit(1);
  }
}

// Stands in for UIKit, so nothing has to be on screen: counts what gets past the hook.
static NSUInteger gShown;
@interface RFTestScreen : UIViewController
@end
@interface UIViewController (RFTest)
- (void)rfTestShow:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion;
@end
@implementation UIViewController (RFTest)
- (void)rfTestShow:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
  gShown++;
}
// Before the hook is installed (constructors run after +load), so %orig ends up above.
+ (void)load {
  method_setImplementation(class_getInstanceMethod(self, @selector(presentViewController:animated:completion:)),
                           class_getMethodImplementation(self, @selector(rfTestShow:animated:completion:)));
}
@end
@implementation RFTestScreen
@end

static void Write(NSString *path, id json) {
  NSString *file = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:path];
  [NSFileManager.defaultManager createDirectoryAtPath:file.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
  NSData *data = [NSJSONSerialization dataWithJSONObject:json options:0 error:nil];
  Check([[data compressedDataUsingAlgorithm:NSDataCompressionAlgorithmLZFSE error:nil] writeToFile:file atomically:YES], @"Write Reddit's words");
}

static void Settle(void) { [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]]; }

int main(void) {
  @autoreleasepool {
    Write(@"RedditAppAssetsBundle.bundle/RedditAppAssetsBundle_lzfse_en.keys.json.lzfse",
          @{@"notifications" : @[ @"prompt.title.regularStyle.text", @"prompt.allowButton.title", @"prompt.denyButton.title" ]});
    Write(@"RedditAppAssetsBundle.bundle/RedditAppAssetsBundle_lzfse_en.values.json.lzfse",
          @{@"notifications" : @[ @"Please turn on notifications", @"OK", @"Not now" ]});

    __block NSMutableString *order = [NSMutableString string];
    UIAlertController *(^Alert)(NSString *, BOOL) = ^(NSString *title, BOOL answers) {
      UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:@"Words" preferredStyle:UIAlertControllerStyleAlert];
      [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { [order appendString:@"ok "]; }]];
      [alert addAction:[UIAlertAction actionWithTitle:@"Not now" style:UIAlertActionStyleCancel handler:answers ? ^(UIAlertAction *action) {
        [order appendFormat:@"%@ ", action.title];
      } : (void (^)(UIAlertAction *))nil]];
      return alert;
    };
    RFTestScreen *screen = [RFTestScreen new];
    void (^completion)(void) = ^{ [order appendString:@"presented "]; };

    RFSetHideNotificationsPrompt(NO);
    [screen presentViewController:Alert(@"Please turn on notifications", YES) animated:YES completion:completion];
    Settle();
    Check(gShown == 1 && !order.length, @"Reddit's prompt is shown by default");

    RFSetHideNotificationsPrompt(YES);
    gShown = 0;
    __weak UIAlertController *weakAlert;
    @autoreleasepool {
      UIAlertController *alert = Alert(@"Please turn on notifications", YES);
      weakAlert = alert;
      [screen presentViewController:alert animated:YES completion:completion];
      Check(!order.length, @"It's answered later, not while it's being presented");
    }
    Check(weakAlert != nil, @"The alert stays until it's answered");
    Settle();
    Check(gShown == 0, @"It isn't shown when hidden");
    Check([order isEqualToString:@"presented Not now "], @"It's answered once with Not now, after it counts as presented");
    Check(weakAlert == nil, @"The alert goes once it's answered");

    [order setString:@""];
    [screen presentViewController:Alert(@"Please turn on notifications", YES) animated:YES completion:nil];
    Settle();
    Check(gShown == 0 && [order isEqualToString:@"Not now "], @"It works with no completion");

    [order setString:@""];
    [screen presentViewController:Alert(@"Please turn on notifications", NO) animated:YES completion:completion];
    Check(gShown == 1, @"A prompt that can't be answered is shown");
    [screen presentViewController:Alert(@"Delete this post?", YES) animated:YES completion:completion];
    [screen presentViewController:[UIViewController new] animated:YES completion:completion];
    Settle();
    Check(gShown == 3 && !order.length, @"Other alerts and screens are shown and not answered");
    NSLog(@"All notifications prompt hook tests passed.");
  }
  return 0;
}
