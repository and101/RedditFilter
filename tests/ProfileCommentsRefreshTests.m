// Runs in the iOS Simulator from tests/run-sim.sh, which passes ProfileCommentsRefresh.x through Logos and
// includes it here, to test the room kept for the spinner. Its hooks aren't installed: Reddit's classes don't exist.
#include PROFILE_COMMENTS_SOURCE

// ScreenRestore.x isn't part of this test.
NSString *RFScreenRestoreProfileName(id profile) { return nil; }

static void Check(BOOL condition, NSString *message) {
  if (!condition) {
    NSLog(@"FAIL: %@", message);
    exit(1);
  }
}

@interface RFTestSpinner : UIRefreshControl
@property(nonatomic) BOOL spinning;
@end
@implementation RFTestSpinner
- (BOOL)isRefreshing { return self.spinning; }
@end

@interface RFTestList : UIScrollView
@property(nonatomic) RFTestSpinner *spinner;
@end
@implementation RFTestList
- (UIRefreshControl *)refreshControl { return (UIRefreshControl *)self.spinner; }
@end

int main(void) {
  @autoreleasepool {
    RFTestList *list = [[RFTestList alloc] initWithFrame:CGRectMake(0, 0, 402, 800)];
    list.spinner = [RFTestSpinner new];
    // What the list's layout does, through the hook.
    void (^Layout)(CGFloat, CGFloat) = ^(CGFloat top, CGFloat bottom) {
      list.contentInset = RFInsetKeepingSpinner(list, UIEdgeInsetsMake(top, 0, bottom, 0));
    };
    Layout(10, 80);
    Check(list.contentInset.top == 10, @"Nothing is added when it isn't refreshing");

    list.spinner.spinning = YES;
    list.contentInset = UIEdgeInsetsMake(70, 0, 80, 0); // UIKit makes 60 points of room
    Layout(10, 80);
    Layout(10, 80);
    Check(list.contentInset.top == 70, @"The room stays through each layout");
    Layout(list.contentInset.top, 100); // reads the inset and changes only the bottom
    Check(list.contentInset.top == 70 && list.contentInset.bottom == 100, @"The room isn't added twice");
    Layout(20, 100);
    Check(list.contentInset.top == 80, @"A new top of the screen's own still has the room on top");

    list.spinner.spinning = NO;
    Layout(10, 80);
    Check(list.contentInset.top == 10, @"The room goes when the refresh ends");

    list.spinner.spinning = YES;
    list.contentInset = UIEdgeInsetsMake(58, 0, 80, 0);
    Layout(10, 80);
    Check(list.contentInset.top == 58, @"The next refresh measures its own room");
    // Pulled again with no layout in between.
    list.contentInset = UIEdgeInsetsMake(70, 0, 80, 0);
    RFForgetSpinnerRoom(list);
    Layout(10, 80);
    Check(list.contentInset.top == 70, @"So does one that starts before another layout");
    NSLog(@"All profile comments refresh tests passed.");
  }
  return 0;
}
