// Run in the iOS Simulator: ./tests/run-sim.sh
//
// Drives the real NSURLSession hook from Tweak.xm against stubbed Reddit responses, to check that a
// feed page is handed to the app once, and never held back long by RedditFilter's extra requests.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "DebugMenu.h"
#import "FeedCache.h"
#import "Preferences.h"
#import "Redgifs.h"
#import "UpdateChecker.h"

// LinkPanel.x hooks Reddit's player, which isn't part of this test.
void RFSetHideLinkPanel(BOOL hide) {}
void RFSetHideRefreshPill(BOOL hide) {}
void RFSetHideNotificationsPrompt(BOOL hide) {}
void RFSetStartOnFollowing(BOOL start) {}
NSString *RFFollowingAddedSort(NSString **time) { return nil; }
// FeedPosition.x hooks Reddit's scene delegate, which isn't part of this test.
void RFSetKeepFeedPosition(BOOL keep) {}
// PostPageFeed.x hides part of Reddit's post page, which isn't part of this test.
void RFSetHidePostPageFeed(BOOL hide) {}
void RFProfileCommentsNoteRequest(void) {}
// ScreenRestore.x reopens Reddit's screens, which isn't part of this test.
void RFSetRestoreScreens(BOOL restore) {}
void RFSetRestoreOptions(BOOL afterSwipe, NSInteger hours) {}
BOOL RFScreenRestoreWantsComments(void) { return NO; }
NSData *RFScreenRestoreCommentsPage(NSURLRequest *request, NSData *page, unsigned generation) { return nil; }
unsigned RFScreenRestoreCommentsGeneration(void) { return 0; }
NSData *RFScreenRestoreSearchPage(NSURLRequest *request, NSData *page, unsigned generation, unsigned long long order) { return nil; }
unsigned long long RFScreenRestoreNextSearchOrder(void) { return 0; }
unsigned RFScreenRestoreSearchGeneration(void) { return 0; }
void RFScreenRestoreCustomFeedRequest(NSURLRequest *request) {}
void RFScreenRestoreFeedPage(NSString *operation, NSURLRequest *request) {}
void RFScreenRestoreForgetComments(void) {}

// "Only when asked" (ArchiveAsk.x) puts its button above this one of ScreenRestore.x's.
NSNotificationName const RFScreenRestoreJumpDidChangeNotification = @"RFScreenRestoreJumpDidChange";
static BOOL gOffersJump;
UIButtonConfiguration *RFScreenRestoreButtonConfiguration(void) { return [UIButtonConfiguration filledButtonConfiguration]; }
BOOL RFScreenRestoreOffersJump(void) { return gOffersJump; }
// Hidden profiles fill profiles from the archive (ArchiveProfiles.m), which isn't part of this test.
NSDictionary *RFArchiveRequestVariables(NSURLRequest *request) {
  id body = request.HTTPBody.length ? [NSJSONSerialization JSONObjectWithData:request.HTTPBody options:0 error:NULL] : nil;
  return [body isKindOfClass:NSDictionary.class] && [body[@"variables"] isKindOfClass:NSDictionary.class] ? body[@"variables"] : nil;
}
BOOL RFArchiveProfileIsHidden(NSData *data) { return NO; }
BOOL RFArchiveUserCommentsIsEmpty(NSData *data) { return NO; }
void RFArchiveNoteProfile(NSString *username, NSString *account, BOOL hidden) {}
BOOL RFArchiveIsHiddenProfile(NSString *username, NSString *account) { return NO; }
void RFArchiveNotePageBoundary(NSString *kind, NSString *username, NSString *account, NSString *nextCursor, double oldest) {}
double RFArchivePageBoundary(NSString *kind, NSString *username, NSString *account, NSString *cursor) { return 0; }
NSString *RFArchiveNextCursor(NSData *data) { return nil; }
NSString *RFArchiveCursor(double before) { return nil; }
double RFArchiveCursorTime(id cursor) { return 0; }
NSString *RFArchiveRecoverCursor(double before) { return nil; }
NSString *RFArchiveRecoverCursorFor(NSArray *items) { return nil; }
NSSet *RFArchiveRecoverCursorSeen(id cursor) { return [NSSet set]; }
NSArray *RFArchiveUnseen(NSArray *items, NSSet *seen) { return items; }
double RFArchiveRecoverCursorTime(id cursor) {
  return [cursor isKindOfClass:NSString.class] && [cursor hasPrefix:@"RedditFilterRecover:"] ? [[cursor substringFromIndex:20] doubleValue] : 0;
}
NSData *RFArchiveWithNextCursor(NSData *data, NSString *cursor) { return nil; }
NSDictionary *RFArchiveCutPage(NSData *data, double before) { return nil; }
void RFArchiveHoldEdges(NSString *kind, NSString *username, NSString *account, NSString *cursor, NSArray *edges) {}
NSArray *RFArchiveHeldEdges(NSString *kind, NSString *username, NSString *account, NSString *cursor) { return @[]; }
NSDictionary *RFArchiveDueEdges(NSArray *held, double before) { return @{@"due" : @[], @"rest" : @[]}; }
NSData *RFArchiveWithEdges(NSData *page, NSArray *edges) { return nil; }
void RFArchiveNoteResume(NSString *kind, NSString *username, NSString *account, NSString *cursor, double floor, NSString *redditCursor) {}
NSDictionary *RFArchiveResume(NSString *kind, NSString *username, NSString *account, NSString *cursor) { return nil; }
double RFArchiveOldestTime(NSArray *items) { return 0; }
void RFArchiveSetCommunityIcon(NSString *url) {}
NSData *RFArchiveProfilePostsAnswer(NSData *redditAnswer, NSArray *posts, BOOL hideNSFW, NSString *nextCursor) { return nil; }
NSData *RFArchiveUserCommentsAnswer(NSArray *comments, NSDictionary *postTitles, NSString *nextCursor) { return nil; }
NSDictionary *RFArchiveProfilePageSpan(NSData *data) { return nil; }
NSArray *RFArchiveMissingProfilePosts(NSArray *archived, NSSet *shown, double oldest, double newest) { return @[]; }
NSSet *RFArchiveGonePosts(NSData *details, NSArray *candidates, NSArray *archived) { return [NSSet set]; }
NSData *RFArchiveProfileWithRecovered(NSData *data, NSData *cards) { return nil; }
NSDictionary *RFArchiveCommentsPageSpan(NSData *data) { return nil; }
NSArray *RFArchiveMissingProfileComments(NSArray *archived, NSSet *shown, double oldest, double newest) { return @[]; }
NSURLRequest *RFArchiveCommentsByIdsRequest(NSURLRequest *signedIn, NSArray *ids) { return nil; }
NSSet *RFArchiveGoneComments(NSData *answer, NSArray *candidates, NSArray *archived) { return [NSSet set]; }
NSData *RFArchiveCommentsWithRecovered(NSData *data, NSData *recovered) { return nil; }

// Browser login lives in LoginHelper.x, which isn't part of this test.
NSString *RFPendingWebSession(void) { return nil; }
void RFClearPendingWebSession(void) {}
BOOL RFIsBrowserLoginPassword(NSString *password) { return NO; }

// The browser sheet for the app's own login (sideloaded builds): counts how often it's asked and
// answers with gBrowserSession, as the sheet does, on the main queue.
static NSUInteger gBrowserLogins;
static NSString *gBrowserUsername, *gBrowserPassword, *gBrowserSession;
void RFBrowserLoginWithCredentials(NSString *username, NSString *password, void (^completion)(NSString *session)) {
  gBrowserLogins++;
  gBrowserUsername = username;
  gBrowserPassword = password;
  NSString *session = gBrowserSession;
  dispatch_async(dispatch_get_main_queue(), ^{
    completion(session);
  });
}
void RFSetColoredComments(BOOL enabled, BOOL apolloStyle) {}
void RFSetSwipeCollapse(BOOL enabled, BOOL tapToo, BOOL haptics) {}
void RFSetFeedSwipe(BOOL enabled, BOOL haptics) {}
BOOL RFFeedSwipeEnabled(void) { return YES; }

static void Check(BOOL condition, NSString *message) {
  if (!condition) { NSLog(@"FAIL: %@", message); exit(1); }
}

#pragma mark - Stubbed server

// operation, request body, URL -> @[status, delay in seconds, JSON]
static NSArray *(^gRoute)(NSString *operation, NSDictionary *body, NSURL *url);

@interface RFStubProtocol : NSURLProtocol
@end

@implementation RFStubProtocol {
  BOOL _stopped;
}
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return YES; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
  NSData *bodyData = self.request.HTTPBody;
  NSInputStream *stream = self.request.HTTPBodyStream;
  if (!bodyData && stream) {
    NSMutableData *read = [NSMutableData data];
    uint8_t buffer[4096];
    [stream open];
    for (NSInteger n; (n = [stream read:buffer maxLength:sizeof buffer]) > 0;) [read appendBytes:buffer length:n];
    [stream close];
    bodyData = read;
  }
  NSDictionary *body = bodyData.length ? [NSJSONSerialization JSONObjectWithData:bodyData options:0 error:NULL] : nil;
  NSArray *(^route)(NSString *, NSDictionary *, NSURL *) = gRoute;
  NSArray *reply = route ? route([self.request valueForHTTPHeaderField:@"X-APOLLO-OPERATION-NAME"], body, self.request.URL) : nil;
  // A request made before a test sets its route (such as the RedGIFs token fetched ahead of time)
  // fails like an unreachable server.
  if (reply.count < 3) {
    [self.client URLProtocol:self didFailWithError:[NSError errorWithDomain:NSURLErrorDomain
                                                                       code:NSURLErrorCannotConnectToHost
                                                                   userInfo:nil]];
    return;
  }
  NSData *data = [NSJSONSerialization dataWithJSONObject:reply[2] options:0 error:NULL];
  NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL
                                                            statusCode:[reply[0] integerValue]
                                                           HTTPVersion:@"HTTP/1.1"
                                                          headerFields:@{@"Content-Type" : @"application/json"}];
  // The client expects to hear back on the thread that started loading.
  CFRunLoopRef loop = CFRunLoopGetCurrent();
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)([reply[1] doubleValue] * NSEC_PER_SEC)),
                 dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
                   CFRunLoopPerformBlock(loop, kCFRunLoopCommonModes, ^{
                     if (self->_stopped) return;
                     [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
                     [self.client URLProtocol:self didLoadData:data];
                     [self.client URLProtocolDidFinishLoading:self];
                   });
                   CFRunLoopWakeUp(loop);
                 });
}
- (void)stopLoading {
  _stopped = YES;
}
@end

// RedGIFs has a session of its own, which doesn't ask registered protocols, so give every new
// ephemeral configuration the stub too.
@implementation NSURLSessionConfiguration (RFStub)
+ (NSURLSessionConfiguration *)rf_ephemeralSessionConfiguration {
  NSURLSessionConfiguration *config = [self rf_ephemeralSessionConfiguration]; // the original
  config.protocolClasses = [@[ RFStubProtocol.class ] arrayByAddingObjectsFromArray:config.protocolClasses];
  return config;
}
+ (void)load {
  method_exchangeImplementations(class_getClassMethod(self, @selector(ephemeralSessionConfiguration)),
                                 class_getClassMethod(self, @selector(rf_ephemeralSessionConfiguration)));
}
@end

#pragma mark - Fixtures

static NSString *CardId(NSString *postId) {
  return [[postId dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
}

// A Home page with these posts, and a next page after it when cursor is set.
static NSDictionary *Page(NSArray<NSString *> *postIds, NSString *cursor) {
  NSMutableArray *edges = [NSMutableArray array];
  for (NSString *postId in postIds)
    [edges addObject:@{@"node" : @{@"__typename" : @"CellGroup", @"id" : CardId(postId),
                                   @"cells" : @[ @{@"__typename" : @"TitleCell", @"title" : @"Car advice"} ]}}];
  NSDictionary *pageInfo = @{@"endCursor" : cursor ?: NSNull.null, @"hasNextPage" : @(cursor != nil)};
  return @{@"data" : @{@"homeV3" : @{@"elements" : @{@"edges" : edges, @"pageInfo" : pageInfo}}}};
}

static NSDictionary *Details(NSString *postId, NSString *text) {
  return @{@"data" : @{@"postsInfoByIds" : @[ @{@"id" : postId, @"content" : @{@"markdown" : text}} ]}};
}

static NSArray *Edges(NSDictionary *json) { return json[@"data"][@"homeV3"][@"elements"][@"edges"]; }

static void SetPrefs(NSArray *keywords, BOOL redgifs) {
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  [defaults setBool:YES forKey:kRedditFilterPromoted];
  [defaults setBool:redgifs forKey:kRedditFilterRedgifsDirect];
  [defaults setObject:keywords forKey:kRedditFilterKeywords];
  [defaults setBool:YES forKey:kRedditFilterDiagnostics];
  RFReloadPreferences();
}

#pragma mark - Running a request

typedef struct {
  NSTimeInterval seconds; // until the app got the page
  NSUInteger calls;       // times the app's completion handler ran
} RFTiming;

static NSString *gHost = @"gql-fed.reddit.com";

// Marks the session's delegate queue, where NSURLSession calls completion handlers (on its dispatch
// queue, not as operations), so the tests can tell a page arrived there.
static char kRFDelegateQueueKey;

// Loads a Home page the way the app does and returns what the app got. Waits `settle` seconds after
// the page arrives to catch a second delivery.
static NSDictionary *LoadOperation(NSURLSession *session, NSString *operation, NSDictionary *variables,
                                   NSTimeInterval settle, RFTiming *timing) {
  NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"https://%@/", gHost]]];
  request.HTTPMethod = @"POST";
  [request setValue:operation forHTTPHeaderField:@"X-APOLLO-OPERATION-NAME"];
  [request setValue:@"loid-test" forHTTPHeaderField:@"x-reddit-loid"]; // the account, for Keep feed position
  request.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"operationName" : operation, @"variables" : variables}
                                                     options:0
                                                       error:NULL];
  dispatch_semaphore_t arrived = dispatch_semaphore_create(0);
  NSObject *lock = [NSObject new];
  __block NSUInteger calls = 0;
  __block NSData *page = nil;
  NSDate *start = [NSDate date];
  __block NSTimeInterval seconds = -1;
  __block BOOL onDelegateQueue = NO;
  [[session dataTaskWithRequest:request
              completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                @synchronized(lock) {
                  if (++calls > 1) return;
                  seconds = -start.timeIntervalSinceNow;
                  page = data;
                  onDelegateQueue = dispatch_get_specific(&kRFDelegateQueueKey) != NULL;
                }
                dispatch_semaphore_signal(arrived);
              }] resume];
  Check(dispatch_semaphore_wait(arrived, dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC)) == 0, @"The page arrives");
  @synchronized(lock) {
    Check(onDelegateQueue, [NSString stringWithFormat:@"Hand the page from %@ over on the session's delegate queue", gHost]);
  }
  [NSThread sleepForTimeInterval:settle];
  @synchronized(lock) {
    timing->seconds = seconds;
    timing->calls = calls;
  }
  return [NSJSONSerialization JSONObjectWithData:page options:0 error:NULL];
}

static NSDictionary *LoadHome(NSURLSession *session, NSTimeInterval settle, RFTiming *timing) {
  return LoadOperation(session, @"HomeFeedSdui", @{}, settle, timing);
}

// Looks up videos without going through the page hook, so the quality choice can be checked directly.
static NSDictionary *FetchRedgifs(NSArray<NSString *> *ids, BOOL hd) {
  dispatch_semaphore_t finished = dispatch_semaphore_create(0);
  __block NSDictionary *found = nil;
  RFFetchRedgifsVideos(ids, hd, ^(NSDictionary *videoURLs) {
    found = videoURLs;
    dispatch_semaphore_signal(finished);
  });
  Check(dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) == 0,
        @"RedGIFs lookup finishes");
  return found;
}

// Checks GitHub for the latest release, as tapping "Check for updates" does. Its answer comes on the
// main queue, so keep the main run loop going until then.
static RFUpdateStatus FetchLatestRelease(void) {
  __block BOOL done = NO;
  __block RFUpdateStatus result = RFUpdateStatusFailed;
  RFFetchLatestRelease(^(RFUpdateStatus status) {
    result = status;
    done = YES;
  });
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
  while (!done && deadline.timeIntervalSinceNow > 0)
    [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  Check(done, @"The update check finishes");
  return result;
}

// Sends the app's password login with this body and returns what the app got back. The browser
// sheet answers on the main queue, so keep the main run loop going until then.
static NSHTTPURLResponse *PasswordLogin(NSURLSession *session, NSData *body, NSString *contentType) {
  NSMutableURLRequest *request =
      [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://www.reddit.com/auth/v2/login/password"]];
  request.HTTPMethod = @"POST";
  [request setValue:contentType forHTTPHeaderField:@"Content-Type"];
  request.HTTPBody = body;
  __block NSHTTPURLResponse *answer = nil;
  __block NSUInteger calls = 0;
  [[session dataTaskWithRequest:request
              completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                calls++;
                answer = (NSHTTPURLResponse *)response;
              }] resume];
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
  while (!calls && deadline.timeIntervalSinceNow > 0)
    [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
  Check(calls == 1, @"Answer the app's password login exactly once");
  return answer;
}

static NSData *JSONBody(NSDictionary *fields) {
  return [NSJSONSerialization dataWithJSONObject:fields options:0 error:NULL];
}

static void TestPasswordLogin(NSURLSession *session) {
  __block NSArray *reddit = nil;
  __block NSDictionary *sent = nil;
  gRoute = ^NSArray *(NSString *operation, NSDictionary *body, NSURL *url) {
    sent = body;
    return reddit;
  };
  NSData *credentials = JSONBody(@{@"username" : @"someone", @"password" : @"pass word+1"});

  // Accepted: the app gets Reddit's answer and the browser isn't involved.
  gBrowserLogins = 0;
  reddit = @[ @200, @0.01, @{@"success" : @YES} ];
  NSHTTPURLResponse *answer = PasswordLogin(session, credentials, @"application/json");
  Check(answer.statusCode == 200 && gBrowserLogins == 0, @"Pass an accepted login straight through");
  Check([sent[@"password"] isEqual:@"pass word+1"], @"Send the app's login to Reddit unchanged");

  // A wrong password, or too many tries: reddit.com would say the same, so show Reddit's answer.
  reddit = @[ @400, @0.01, @{@"error" : @{@"params" : @{@"password" : @"INCORRECT"}}} ];
  answer = PasswordLogin(session, credentials, @"application/json");
  Check(answer.statusCode == 400 && gBrowserLogins == 0, @"Show Reddit's answer for a wrong password");
  // What Reddit actually answers for a wrong username or password.
  reddit = @[ @401, @0.01, @{@"error" : @{@"message" : @"unauthorized", @"id" : @"KWZcMt"}} ];
  answer = PasswordLogin(session, credentials, @"application/json");
  Check(answer.statusCode == 401 && gBrowserLogins == 0, @"Show Reddit's answer for an unauthorised login");
  reddit = @[ @429, @0.01, @{} ];
  answer = PasswordLogin(session, credentials, @"application/json");
  Check(answer.statusCode == 429 && gBrowserLogins == 0, @"Show Reddit's answer for too many tries");

  // Refused over the app itself: log in through the browser and hand its session to the app.
  reddit = @[ @400, @0.01, @{@"error" : @{@"params" : @{@"identifier" : @"OK", @"recaptcha_token" : @"INVALID"}}} ];
  gBrowserSession = @"browser-session";
  answer = PasswordLogin(session, credentials, @"application/json");
  Check(gBrowserLogins == 1 && [gBrowserUsername isEqual:@"someone"] && [gBrowserPassword isEqual:@"pass word+1"],
        @"Log in through the browser with the same username and password");
  Check(answer.statusCode == 200 &&
            [[answer valueForHTTPHeaderField:@"Set-Cookie"] hasPrefix:@"reddit_session=browser-session;"],
        @"Answer the app with the browser's session");
  // What Reddit actually answers when the app's attestation is refused: also 401 unauthorized, but
  // the reCAPTCHA token is named, so it isn't taken for a wrong password.
  reddit = @[ @401, @0.01, @{@"error" : @{@"message" : @"unauthorized", @"params" : @{@"recaptcha_token" : @"INVALID"}, @"id" : @"cQ3qdR"}} ];
  answer = PasswordLogin(session, credentials, @"application/json");
  Check(gBrowserLogins == 2 && answer.statusCode == 200, @"Log in through the browser when the attestation is refused");

  // Browser closed without logging in: the app gets Reddit's own answer.
  gBrowserSession = nil;
  answer = PasswordLogin(session, credentials, @"application/json");
  Check(gBrowserLogins == 3 && answer.statusCode == 401, @"Show Reddit's answer when the browser is closed");

  // A form body: + is a space.
  gBrowserSession = @"browser-session";
  NSData *form = [@"username=some+one&password=a+b%2Bc" dataUsingEncoding:NSUTF8StringEncoding];
  answer = PasswordLogin(session, form, @"application/x-www-form-urlencoded");
  Check([gBrowserUsername isEqual:@"some one"] && [gBrowserPassword isEqual:@"a b+c"],
        @"Read + as a space in a form body");
  gBrowserSession = nil;
}

#pragma mark - Show removed

// Reddit's post page, as far as ArchiveAsk.x needs it: a post, and a list that can be pulled to refresh.
static void (^gPulled)(void);
@interface RFTestRefresh : UIRefreshControl
@end
@implementation RFTestRefresh
- (void)sendActionsForControlEvents:(UIControlEvents)events { gPulled(); }
@end
__attribute__((objc_runtime_name("PDP_Impl.PDPViewController")))
@interface RFTestPostPage : UIViewController
@property(nonatomic, copy) NSString *initialPostPk;
@property(nonatomic) UIScrollView *majorContentScrollView;
@end
@implementation RFTestPostPage
- (void)viewDidLoad {
  [super viewDidLoad];
  self.majorContentScrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
  self.majorContentScrollView.refreshControl = [RFTestRefresh new];
  [self.view addSubview:self.majorContentScrollView];
}
@end

static void RunFor(NSTimeInterval seconds) { [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]]; }

static UIButton *AskButton(UIViewController *page) {
  for (UIView *view in page.view.subviews.reverseObjectEnumerator)
    if ([view isKindOfClass:UIButton.class]) return (UIButton *)view;
  return nil;
}

// Loads one of a post page's answers the way the app does, off the main thread.
static NSURLSessionDataTask *LoadPart(NSURLSession *session, NSString *operation, NSString *post, void (^done)(NSDictionary *answer, NSError *error)) {
  NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://gql-fed.reddit.com/"]];
  request.HTTPMethod = @"POST";
  [request setValue:operation forHTTPHeaderField:@"X-APOLLO-OPERATION-NAME"];
  [request setValue:@"loid-test" forHTTPHeaderField:@"x-reddit-loid"];
  request.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"operationName" : operation, @"variables" : @{@"id" : post}} options:0 error:NULL];
  NSURLSessionDataTask *task = [session dataTaskWithRequest:request
                                          completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                                            NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
                                            dispatch_async(dispatch_get_main_queue(), ^{
                                              if (done) done(json[@"data"][@"postInfoById"], error);
                                            });
                                          }];
  [task resume];
  return task;
}

static NSDictionary *TestComment(NSString *name, NSString *text, NSString *removedBy) {
  return @{@"depth" : @0, @"node" : @{@"__typename" : @"Comment", @"id" : name, @"isRemoved" : @(removedBy != nil),
                                      @"removedByCategory" : removedBy ?: NSNull.null,
                                      @"authorInfo" : @{@"__typename" : @"Redditor", @"id" : @"t2_a", @"displayName" : @"a"},
                                      @"content" : @{@"__typename" : @"Content", @"markdown" : text, @"preview" : text, @"richtext" : @"{}"}}};
}

static NSDictionary *With(NSDictionary *base, NSDictionary *more) {
  NSMutableDictionary *all = [base mutableCopy];
  [all addEntriesFromDictionary:more];
  return all;
}

// "Show removed" and "Only when asked", from the button to the archive and back: the real hook, ArchiveRestore.m
// and ArchiveAsk.x, against a stand-in archive.
static void TestShowRemoved(NSURLSession *session) {
  NSDictionary *community = @{@"__typename" : @"Subreddit", @"id" : @"t5_x", @"name" : @"x", @"prefixedName" : @"r/x", @"type" : @"PUBLIC",
                              @"isQuarantined" : @NO, @"activeCount" : @0, @"allowedPostTypes" : @[ @"TEXT" ]};
  NSDictionary *live = @{
    @"__typename" : @"SubredditPost", @"id" : @"t3_live", @"title" : @"Live", @"permalink" : @"/r/x/comments/live/live/",
    @"url" : @"https://www.reddit.com/r/x/comments/live/live/", @"createdAt" : @"2026-12-01T21:50:44.925000+0000", @"commentCount" : @1,
    @"score" : @1, @"isHidden" : @NO, @"isSelfPost" : @YES, @"removedByCategory" : NSNull.null, @"media" : NSNull.null,
    @"outboundLink" : @{@"__typename" : @"OutboundLink", @"url" : @"https://www.reddit.com/r/x/comments/live/live/"},
    @"content" : @{@"__typename" : @"Content", @"markdown" : @"Live", @"preview" : @"Live", @"richtext" : @"{}", @"richtextMedia" : @[]},
    @"authorInfo" : @{@"__typename" : @"Redditor", @"id" : @"t2_l", @"displayName" : @"l", @"attributes" : @{
      @"__typename" : @"RedditorAttributes", @"redditHandleInfo" : @{@"__typename" : @"RedditorHandleInfo", @"username" : @"l"}}},
    @"subreddit" : community,
  };
  NSDictionary *(^removed)(NSString *) = ^(NSString *name) {
    return With(live, @{@"id" : name, @"title" : @"[ Removed by moderator ]", @"removedByCategory" : @"MODERATOR", @"content" : NSNull.null});
  };
  NSDictionary *(^deleted)(NSString *) = ^(NSString *name) {
    return @{@"__typename" : @"DeletedSubredditPost", @"id" : name, @"title" : @"[deleted by user]", @"commentCount" : @1,
             @"createdAt" : @"2025-09-23T13:23:31.765000+0000", @"isSelfPost" : @YES, @"url" : NSNull.null,
             @"subreddit" : @{@"__typename" : @"Subreddit", @"id" : @"t5_x", @"name" : @"x"}};
  };
  NSDictionary *posts = @{
    @"t3_live" : live, @"t3_rem" : removed(@"t3_rem"), @"t3_remlate" : removed(@"t3_remlate"), @"t3_unknown" : removed(@"t3_unknown"),
    @"t3_del" : deleted(@"t3_del"), @"t3_deldown" : deleted(@"t3_deldown"),
    @"t3_label" : With(live, @{@"id" : @"t3_label"}), @"t3_cancel" : With(live, @{@"id" : @"t3_cancel"}),
  };
  NSDictionary *fine = TestComment(@"t1_fine", @"Fine", nil);
  NSDictionary *trees = @{
    @"t3_label" : @[ TestComment(@"t1_nocopy", @"[removed]", @"MODERATOR"), TestComment(@"t1_copy", @"[removed]", @"MODERATOR"), fine ],
    @"t3_cancel" : @[ TestComment(@"t1_copy", @"[removed]", @"MODERATOR"), fine ],
  };
  NSDictionary *(^kept)(NSString *) = ^(NSString *name) {
    return @{@"id" : name, @"title" : @"Real title", @"selftext" : @"Real text", @"author" : @"p", @"author_fullname" : @"t2_p", @"is_self" : @YES};
  };
  NSDictionary *archive = @{
    @"rem" : kept(@"rem"), @"remlate" : kept(@"remlate"), @"del" : kept(@"del"), @"deldown" : kept(@"deldown"),
    @"copy" : @{@"id" : @"copy", @"body" : @"Real comment", @"author" : @"p", @"author_fullname" : @"t2_p"},
  };
  __block BOOL archiveUp = YES;
  __block NSUInteger asked = 0;
  __block NSTimeInterval postDelay = 0.01, commentsDelay = 0.01;
  gRoute = ^NSArray *(NSString *operation, NSDictionary *body, NSURL *url) {
    if ([url.host containsString:@"arctic-shift"]) {
      asked++;
      if (!archiveUp) return nil;
      if ([url.path containsString:@"search"]) return @[ @200, @0.01, @{@"data" : @[ @{@"id" : @"live", @"author" : @"l"} ]} ];
      NSMutableArray *found = [NSMutableArray array];
      for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems)
        if ([item.name isEqual:@"ids"])
          for (NSString *name in [item.value componentsSeparatedByString:@","]) {
            NSDictionary *copy = archive[[name hasPrefix:@"t"] && [name containsString:@"_"] ? [name substringFromIndex:3] : name];
            if (copy) [found addObject:copy];
          }
      return @[ @200, @0.01, @{@"data" : found} ];
    }
    NSString *name = body[@"variables"][@"id"];
    NSDictionary *post = posts[name];
    if ([operation isEqual:@"PostInfoById"]) return @[ @200, @(postDelay), @{@"data" : @{@"postInfoById" : post}} ];
    if ([operation isEqual:@"PostInfoByIdComments"]) {
      // Only a reference to the post, unless its author deleted it.
      NSDictionary *holder = [post[@"__typename"] isEqual:@"SubredditPost"] ? @{@"__typename" : @"SubredditPost", @"id" : name} : post;
      return @[ @200, @(commentsDelay), @{@"data" : @{@"postInfoById" : With(holder, @{@"commentForest" : @{@"trees" : trees[name] ?: @[ fine ]}})}} ];
    }
    return @[ @200, @0.01, @{@"data" : @{@"postsInfoByIds" : @[ removed(@"t3_rem") ]}} ];
  };

  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  [defaults setBool:YES forKey:kRedditFilterArchiveRestore];
  [defaults setBool:YES forKey:kRedditFilterArchiveAsk];
  RFReloadPreferences();
  UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 402, 874)];
  __block NSDictionary *post = nil, *comments = nil;
  __block RFTestPostPage *page = nil;
  void (^load)(void) = ^{
    post = comments = nil;
    LoadPart(session, @"PostInfoById", page.initialPostPk, ^(NSDictionary *answer, NSError *error) { post = answer; });
    LoadPart(session, @"PostInfoByIdComments", page.initialPostPk, ^(NSDictionary *answer, NSError *error) { comments = answer; });
  };
  gPulled = load;
  void (^open)(NSString *) = ^(NSString *name) {
    [page.view removeFromSuperview];
    page = [RFTestPostPage new];
    page.initialPostPk = name;
    page.view.frame = window.bounds;
    [window addSubview:page.view];
    [page viewDidAppear:NO];
    load();
    RunFor(0.3);
  };
  // Taps the button, and waits for it to say something else than that it's looking.
  NSString * (^tap)(void) = ^NSString * {
    UIButton *button = AskButton(page);
    Check([button.configuration.title isEqual:@"Show removed"], [NSString stringWithFormat:@"%@ offers to look: %@", page.initialPostPk, button.configuration.title]);
    [NSClassFromString(@"RFAskButtonTarget") performSelector:@selector(ask:) withObject:button];
    Check([button.configuration.title isEqual:@"Looking…"], @"The button says it's looking");
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
    while (AskButton(page) == button && button.alpha > 0 && [button.configuration.title isEqual:@"Looking…"] && deadline.timeIntervalSinceNow > 0) RunFor(0.02);
    NSString *said = button.alpha > 0 && AskButton(page) == button ? button.configuration.title : @"(gone)";
    RunFor(0.1);
    return said;
  };
  void (^expect)(NSString *, NSString *) = ^(NSString *said, NSString *want) {
    Check([said isEqual:want], [NSString stringWithFormat:@"%@: the button says \"%@\", not \"%@\"", page.initialPostPk, want, said]);
  };

  // Nothing goes to the archive until the button's tapped. Details of posts on a feed never do.
  open(@"t3_rem");
  RFTiming timing;
  LoadOperation(session, @"FeedPostDetailsByIds", @{}, 0, &timing);
  Check(asked == 0 && [post[@"title"] hasPrefix:@"[ Removed"], @"Nothing's asked before the tap");
  // A post that was removed itself, with nothing missing from its comments: whichever comes first.
  expect(tap(), @"(gone)");
  Check(asked > 0 && [post[@"title"] isEqual:@"Real title"], @"The tap brings the removed post back");
  open(@"t3_remlate");
  postDelay = 0.5;
  expect(tap(), @"(gone)");
  Check([post[@"title"] isEqual:@"Real title"], @"The button waits for the post when its comments come first");
  postDelay = 0.01;
  // One its author deleted, made whole on its page. Its comments answer stays as it was.
  open(@"t3_del");
  expect(tap(), @"(gone)");
  Check([post[@"__typename"] isEqual:@"SubredditPost"] && [post[@"title"] isEqual:@"Real title"], @"The tap brings the deleted post back");
  // One the archive doesn't have.
  open(@"t3_unknown");
  expect(tap(), @"Nothing in the archive");

  // Down for the first tap, back for the second.
  open(@"t3_deldown");
  archiveUp = NO;
  expect(tap(), @"The archive didn't answer");
  archiveUp = YES;
  asked = 0;
  RunFor(2.4); // until the button offers again
  expect(tap(), @"(gone)");
  Check(asked > 0 && [post[@"title"] isEqual:@"Real title"], @"Tapping again asks the archive again");

  // A request from before the tap, cancelled after it, doesn't end the tap.
  open(@"t3_cancel");
  commentsDelay = 1;
  __block NSInteger code = 0;
  NSURLSessionDataTask *early = LoadPart(session, @"PostInfoByIdComments", @"t3_cancel", ^(NSDictionary *answer, NSError *error) { code = error.code; });
  RunFor(0.1);
  commentsDelay = 0.3;
  gPulled = ^{
    load();
    [early cancel];
  };
  expect(tap(), @"(gone)");
  Check(code == NSURLErrorCancelled && [comments[@"commentForest"][@"trees"][0][@"node"][@"content"][@"markdown"] hasSuffix:@"Real comment"],
        @"The comments come back after an earlier request is cancelled");
  gPulled = load;
  commentsDelay = 0.01;

  // The button moves above "Back to where you were" whenever that comes, and back down.
  open(@"t3_label");
  UIButton *button = AskButton(page);
  [page.view layoutIfNeeded];
  CGFloat low = CGRectGetMaxY(button.frame);
  gOffersJump = YES;
  [NSNotificationCenter.defaultCenter postNotificationName:RFScreenRestoreJumpDidChangeNotification object:nil];
  Check(button && CGRectGetMaxY(button.frame) == low - 56, @"Show removed makes room for the other button");
  gOffersJump = NO;
  [NSNotificationCenter.defaultCenter postNotificationName:RFScreenRestoreJumpDidChangeNotification object:nil];
  Check(CGRectGetMaxY(button.frame) == low, @"It goes back down when the other has gone");

  // With Filter comments too, a keyword is looked for in what people wrote, not in RedditFilter's own labels.
  [defaults setBool:YES forKey:kRedditFilterKeywordComments];
  [defaults setBool:YES forKey:kRedditFilterKeywordCommentReplies];
  [defaults setObject:@[ @"archive", @"moderators" ] forKey:kRedditFilterKeywords];
  RFReloadPreferences();
  expect(tap(), @"(gone)");
  NSArray *shown = [comments[@"commentForest"][@"trees"] valueForKeyPath:@"node.content.markdown"];
  Check([shown isEqual:(@[ @"*Removed by moderators \u00b7 Not in the archive*", @"*Removed by moderators*\n\nReal comment", @"Fine" ])],
        [NSString stringWithFormat:@"Labels aren't matched: %@", shown]);
  [defaults setObject:@[ @"real" ] forKey:kRedditFilterKeywords];
  RFReloadPreferences();
  load();
  RunFor(0.3);
  Check([comments[@"commentForest"][@"trees"] count] == 2, @"What came back is still matched");

  // Without Only when asked, it's all done as pages load.
  [page.view removeFromSuperview];
  page = nil;
  SetPrefs(@[], NO);
  [defaults setBool:NO forKey:kRedditFilterKeywordComments];
  [defaults setBool:NO forKey:kRedditFilterArchiveAsk];
  RFReloadPreferences();
  NSDictionary *details = LoadOperation(session, @"FeedPostDetailsByIds", @{}, 0, &timing);
  Check([details[@"data"][@"postsInfoByIds"][0][@"title"] isEqual:@"Real title"], @"Without Only when asked, nothing waits for a tap");
  [defaults setBool:NO forKey:kRedditFilterArchiveRestore];
  RFReloadPreferences();
}

int main(int argc, char **argv) {
  @autoreleasepool {
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config];
    Check(session.delegateQueue.underlyingQueue != nil, @"The session's delegate queue has a dispatch queue");
    dispatch_queue_set_specific(session.delegateQueue.underlyingQueue, &kRFDelegateQueueKey, &kRFDelegateQueueKey, NULL);
    // Run next to the rest by run-sim.sh, as a program of another name (so with settings of its own).
    if (argc > 1 && !strcmp(argv[1], "show-removed")) {
      TestShowRemoved(session);
      NSLog(@"All Show removed tests passed.");
      return 0;
    }
    RFTiming timing;
    NSArray *full = @[ @"t3_a", @"t3_b" ]; // no next page, so no top-up

    // RedGIFs quality: SD by default, HD when asked, and the other file when the preferred one is
    // missing. Each video has a separate server entry; RedGIFs IDs are lowercase in the cache.
    NSString *hdFile = @"https://media.redgifs.com/Both.mp4";
    NSString *sdFile = @"https://media.redgifs.com/Both-mobile.mp4";
    NSString *hdOnly = @"https://media.redgifs.com/HdOnly.mp4";
    NSString *sdOnly = @"https://media.redgifs.com/SdOnly-mobile.mp4";
    NSString *freshHD = @"https://media.redgifs.com/Fresh.mp4";
    gRoute = ^NSArray *(NSString *operation, NSDictionary *body, NSURL *url) {
      if ([url.path hasSuffix:@"/auth/temporary"]) return @[ @200, @0.01, @{@"token" : @"t"} ];
      NSString *identifier = url.path.lastPathComponent;
      NSDictionary *urls = @{
        @"both" : @{@"hd" : hdFile, @"sd" : sdFile},
        @"hdonly" : @{@"hd" : hdOnly},
        @"sdonly" : @{@"sd" : sdOnly},
        @"bothfresh" : @{@"hd" : freshHD, @"sd" : sdFile},
      }[identifier];
      return @[ @200, @0.01, @{@"gif" : @{@"hasAudio" : @YES, @"urls" : urls ?: @{}}} ];
    };
    NSArray *qualityIds = @[ @"both", @"hdonly", @"sdonly" ];
    NSDictionary *sd = FetchRedgifs(qualityIds, NO);
    Check([sd[@"both"] isEqual:sdFile], @"Use SD by default");
    Check([sd[@"hdonly"] isEqual:hdOnly], @"Fall back to HD when SD is missing");
    Check([sd[@"sdonly"] isEqual:sdOnly], @"Keep SD when HD is missing");

    NSDictionary *fresh = FetchRedgifs(@[ @"bothfresh" ], YES);
    Check([fresh[@"bothfresh"] isEqual:freshHD], @"Use HD when asked");

    NSDictionary *hd = FetchRedgifs(qualityIds, YES);
    Check([hd[@"both"] isEqual:hdFile], @"Use cached HD when asked");
    Check([hd[@"hdonly"] isEqual:hdOnly], @"Keep HD when SD is missing");
    Check([hd[@"sdonly"] isEqual:sdOnly], @"Fall back to SD when HD is missing");

    // A response without a usable file isn't cached, so the next page asks again.
    __block NSInteger lookups = 0;
    __block BOOL fixed = NO;
    gRoute = ^NSArray *(NSString *operation, NSDictionary *body, NSURL *url) {
      if ([url.path hasSuffix:@"/auth/temporary"]) return @[ @200, @0.01, @{@"token" : @"t"} ];
      lookups++;
      NSDictionary *urls = fixed ? @{@"sd" : sdOnly} : @{@"sd" : @"http://insecure.example/x.mp4"};
      return @[ @200, @0.01, @{@"gif" : @{@"hasAudio" : @YES, @"urls" : urls}} ];
    };
    Check(FetchRedgifs(@[ @"empty" ], NO).count == 0, @"Play nothing when no file is usable");
    fixed = YES;
    NSDictionary *retried = FetchRedgifs(@[ @"empty" ], NO);
    Check(lookups == 2 && [retried[@"empty"] isEqual:sdOnly], @"Look up again after a response without a usable file");

    // Today's counts for the RedGIFs page: only with "Count videos" on, and each video once per launch.
    gRoute = ^NSArray *(NSString *operation, NSDictionary *body, NSURL *url) {
      if ([url.path hasSuffix:@"/auth/temporary"]) return @[ @200, @0.01, @{@"token" : @"t"} ];
      NSString *identifier = url.path.lastPathComponent;
      if ([identifier isEqual:@"countdown"]) return @[ @500, @0.01, @{} ];
      BOOL loud = [identifier isEqual:@"countloud"];
      return @[ @200, @0.01, @{@"gif" : @{@"hasAudio" : @(loud), @"urls" : @{@"sd" : sdOnly}}} ];
    };
    NSArray *countIds = @[ @"countloud", @"countquiet", @"countdown" ];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setBool:NO forKey:kRedditFilterRedgifsStats];
    RFRedgifsClearToday();
    FetchRedgifs(countIds, NO);
    RFRedgifsCounts none = RFRedgifsToday();
    Check(none.played == 0 && none.silent == 0 && none.failed == 0, @"Count nothing while Count videos is off");
    [defaults setBool:YES forKey:kRedditFilterRedgifsStats];
    FetchRedgifs(countIds, NO);
    RFRedgifsCounts counted = RFRedgifsToday();
    Check(counted.played == 1 && counted.silent == 1 && counted.failed == 1,
          @"Count played, silent and unanswered RedGIFs videos");
    FetchRedgifs(countIds, NO); // the same page again, now from the cache (the failure is asked again)
    RFRedgifsCounts again = RFRedgifsToday();
    Check(again.played == 1 && again.silent == 1 && again.failed == 1, @"Count each video once per launch");
    RFRedgifsClearToday();
    RFRedgifsCounts cleared = RFRedgifsToday();
    Check(cleared.played == 0 && cleared.failed == 0, @"Forget today's counts when counting is turned off");
    [defaults setBool:NO forKey:kRedditFilterRedgifsStats];

    // Full post text
    SetPrefs(@[ @"tesla" ], NO);
    __block NSTimeInterval detailsDelay = 0.1;
    __block NSInteger detailsStatus = 200;
    gRoute = ^NSArray *(NSString *operation, NSDictionary *body, NSURL *url) {
      if ([operation isEqualToString:@"FeedPostDetailsByIds"])
        return @[ @(detailsStatus), @(detailsDelay), Details(@"t3_a", @"...ended up buying a Tesla.") ];
      return @[ @200, @0.05, Page(full, nil) ];
    };
    NSDictionary *json = LoadHome(session, 0.5, &timing);
    NSLog(@"full text, quick: %.2fs, %lu call(s)", timing.seconds, (unsigned long)timing.calls);
    Check([Edges(json)[0][@"node"][@"cells"] count] == 0, @"Hide a post with a keyword further down its text");
    Check([Edges(json)[1][@"node"][@"cells"] count] == 1, @"Keep other posts");
    Check(timing.seconds < 1.5 && timing.calls == 1, @"Hand over a quickly checked page once, right away");

    // Every API address the app can use, e.g. cf.gql-fed, which the ios_graphql_uri_v2 experiment
    // moves some users onto. tests/check-ipa.sh passes the ones it finds in a new Reddit build.
    NSString *hosts = NSProcessInfo.processInfo.environment[@"RF_API_HOSTS"];
    if (!hosts.length) hosts = @"gql-fed.reddit.com,cf.gql-fed.reddit.com,gql-realtime.reddit.com,oauth.reddit.com";
    for (NSString *host in [hosts componentsSeparatedByString:@","]) {
      gHost = host;
      json = LoadHome(session, 0.5, &timing);
      Check([Edges(json)[0][@"node"][@"cells"] count] == 0, [NSString stringWithFormat:@"Filter responses from %@", host]);
    }

    // The Debug section lists GraphQL requests that skip the filter, so a new address shows up there
    NSArray *(^unfiltered)(void) = ^NSArray * {
      for (NSDictionary *row in [[RFSchemaDebug shared] snapshot])
        if (row[kRFDebugUnfiltered]) return row[kRFDebugUnfiltered];
      return nil;
    };
    Check(unfiltered().count == 0, @"Don't list addresses the filter handles as unfiltered");
    gHost = @"gql-new.example.reddit.com.evil.net";
    LoadHome(session, 0.2, &timing);
    gHost = @"api-v9.reddit.com";
    json = LoadHome(session, 0.2, &timing);
    Check([Edges(json)[0][@"node"][@"cells"] count] == 1, @"Pass requests to other addresses through");
    Check(unfiltered().count == 1 && [unfiltered()[0] hasPrefix:@"api-v9.reddit.com \u00b7 1 request \u00b7 last HomeFeedSdui"],
          @"List a GraphQL request to an unknown Reddit address in the Debug section");
    // Diagnostics off: what was recorded is cleared and nothing new is recorded
    [NSUserDefaults.standardUserDefaults setBool:NO forKey:kRedditFilterDiagnostics];
    RFReloadPreferences();
    Check(unfiltered().count == 0, @"Clear the diagnostics when they're turned off");
    LoadHome(session, 0.2, &timing);
    Check(unfiltered().count == 0, @"Record nothing while diagnostics are off");
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:kRedditFilterDiagnostics];
    RFReloadPreferences();
    gHost = @"gql-fed.reddit.com";

    detailsDelay = 8;
    json = LoadHome(session, 4.5, &timing);
    NSLog(@"full text, slow: %.2fs, %lu call(s)", timing.seconds, (unsigned long)timing.calls);
    Check(timing.seconds > 4.5 && timing.seconds < 6, @"Stop waiting for a slow full-text check after 5s");
    Check([Edges(json)[0][@"node"][@"cells"] count] == 1, @"Show the page unchecked when the check is too slow");
    Check(timing.calls == 1, @"Don't hand over the page again when the slow check finishes");

    detailsDelay = 0.1;
    detailsStatus = 500;
    json = LoadHome(session, 0.5, &timing);
    NSLog(@"full text, failed: %.2fs, %lu call(s)", timing.seconds, (unsigned long)timing.calls);
    Check(timing.seconds < 1.5 && timing.calls == 1 && [Edges(json)[0][@"node"][@"cells"] count] == 1,
          @"Show the page unchecked right away when the check fails");

    // Topping up a short first page
    SetPrefs(@[], NO);
    __block NSTimeInterval topUpDelay = 0.1;
    gRoute = ^NSArray *(NSString *operation, NSDictionary *body, NSURL *url) {
      if (body[@"variables"][@"after"]) return @[ @200, @(topUpDelay), Page(@[ @"t3_c", @"t3_d", @"t3_e" ], nil) ];
      return @[ @200, @0.05, Page(full, @"c1") ];
    };
    json = LoadHome(session, 0.5, &timing);
    NSLog(@"top-up, quick: %.2fs, %lu call(s)", timing.seconds, (unsigned long)timing.calls);
    Check(Edges(json).count == 5 && timing.calls == 1, @"Hand over both pages together, once");

    topUpDelay = 8;
    json = LoadHome(session, 4.5, &timing);
    NSLog(@"top-up, slow: %.2fs, %lu call(s)", timing.seconds, (unsigned long)timing.calls);
    Check(timing.seconds > 4.5 && timing.seconds < 6, @"Stop waiting for a slow next page after 5s");
    Check(Edges(json).count == 2 && timing.calls == 1, @"Show just the first page, once");

    // Keep feed position: the first Home page after a relaunch starts at the post you were on, once.
    NSString *feedDirectory = [NSTemporaryDirectory() stringByAppendingPathComponent:
                                                          [NSString stringWithFormat:@"feedcache-%@", NSUUID.UUID.UUIDString]];
    RFFeedCacheSetDirectory(feedDirectory);
    RFFeedCacheSetEnabled(YES);
    RFFeedCacheSetColdReplayAllowed(YES);
    __block NSArray *homePosts = @[ @"t3_a", @"t3_b" ];
    gRoute = ^NSArray *(NSString *operation, NSDictionary *body, NSURL *url) {
      return @[ @200, @0.05, Page(homePosts, nil) ];
    };
    json = LoadHome(session, 0.3, &timing);
    Check(Edges(json).count == 2 && timing.calls == 1, @"Hand the first page over as it is with nothing kept");
    dispatch_semaphore_t left = dispatch_semaphore_create(0);
    RFFeedCacheNoteLeaving(@[ @[ @"r/cars, Car advice, 3 upvotes" ] ], @[ @[ @0 ] ], ^{
      dispatch_semaphore_signal(left);
    });
    Check(dispatch_semaphore_wait(left, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0, @"Save the feed when leaving");
    RFFeedCacheSetDirectory(feedDirectory); // relaunch
    homePosts = @[ @"t3_c" ];
    json = LoadHome(session, 0.3, &timing);
    Check(Edges(json).count == 3 && [Edges(json)[0][@"node"][@"id"] isEqual:CardId(@"t3_a")] && timing.calls == 1,
          @"Show the kept feed in the first page after a relaunch, once");
    RFFeedCacheEndRestore(@"HomeFeedSdui");
    json = LoadHome(session, 0.3, &timing);
    Check(Edges(json).count == 1, @"Refresh as usual after that");
    RFFeedCacheSetEnabled(NO);

    // RedGIFs videos and the full text together: fetched side by side, so slow RedGIFs lookups
    // don't use up the keyword check's time.
    SetPrefs(@[ @"tesla" ], YES);
    NSString *sound = @"https://media.redgifs.com/Lark.mp4";
    gRoute = ^NSArray *(NSString *operation, NSDictionary *body, NSURL *url) {
      if ([url.path hasSuffix:@"/auth/temporary"]) return @[ @200, @0.05, @{@"token" : @"t"} ];
      if ([url.path hasPrefix:@"/v2/gifs/"])
        return @[ @200, @3.5, @{@"gif" : @{@"hasAudio" : @YES, @"urls" : @{@"hd" : sound}}} ];
      if ([operation isEqualToString:@"FeedPostDetailsByIds"])
        return @[ @200, @3, Details(@"t3_a", @"...ended up buying a Tesla.") ];
      NSMutableDictionary *video = [@{@"__typename" : @"CellGroup", @"id" : CardId(@"t3_v"), @"cells" : @[
        @{@"__typename" : @"MetadataCell", @"mediaDomain" : @"redgifs", @"mediaPath" : @"https://www.redgifs.com/watch/lark"},
        @{@"__typename" : @"LegacyVideoCell", @"isGif" : @YES, @"media" : @{@"path" : @"https://v.redd.it/x/HLSPlaylist.m3u8"}},
      ]} mutableCopy];
      NSMutableDictionary *home = [Page(@[ @"t3_a" ], nil) mutableCopy];
      NSArray *edges = [Edges(home) arrayByAddingObject:@{@"node" : video}];
      return @[ @200, @0.05, @{@"data" : @{@"homeV3" : @{@"elements" : @{@"edges" : edges,
                                                                       @"pageInfo" : @{@"hasNextPage" : @NO}}}}} ];
    };
    json = LoadHome(session, 0.5, &timing);
    NSLog(@"RedGIFs and full text, both slow: %.2fs, %lu call(s)", timing.seconds, (unsigned long)timing.calls);
    Check([Edges(json)[0][@"node"][@"cells"] count] == 0, @"Still hide keyword posts when RedGIFs is slow");
    Check([Edges(json)[1][@"node"][@"cells"][1][@"media"][@"path"] isEqual:sound], @"Swap in the RedGIFs video too");
    Check(timing.seconds < 4.5 && timing.calls == 1, @"Wait for the slower of the two, not both in turn");

    // Update check (built as RedditFilter 1.3.4). Pre-releases never come from /releases/latest.
    __block NSArray *github = nil;
    gRoute = ^NSArray *(NSString *operation, NSDictionary *body, NSURL *url) {
      Check([url.absoluteString isEqualToString:@"https://api.github.com/repos/and101/RedditFilter/releases/latest"],
            @"Ask GitHub for the latest release");
      return github;
    };
    NSString *page = @"https://github.com/and101/RedditFilter/releases/tag/v2026.44.0-1.3.5";
    github = @[ @200, @0.05, @{@"tag_name" : @"v2026.44.0-1.3.5", @"html_url" : page} ];
    Check(FetchLatestRelease() == RFUpdateStatusAvailable, @"Report a newer release");
    Check([RFAvailableUpdate() isEqual:@"1.3.5 for Reddit 2026.44.0"], @"Describe the newer release");
    Check([RFUpdateURL().absoluteString isEqual:page], @"Link to the newer release's page");
    github = @[ @403, @0.05, @{@"message" : @"API rate limit exceeded"} ];
    Check(FetchLatestRelease() == RFUpdateStatusFailed, @"Report a GitHub error as a failed check");
    Check([RFAvailableUpdate() isEqual:@"1.3.5 for Reddit 2026.44.0"] && [RFUpdateURL().absoluteString isEqual:page],
          @"Keep the last good answer after a failed check");
    github = @[ @200, @0.05, @{@"tag_name" : @"v2026.43.0-1.3.4", @"html_url" : @"https://github.com/x"} ];
    Check(FetchLatestRelease() == RFUpdateStatusUpToDate && RFAvailableUpdate() == nil, @"Report being up to date");
    github = @[ @200, @0.05, @{@"tag_name" : @"nightly"} ];
    Check(FetchLatestRelease() == RFUpdateStatusFailed, @"Ignore a tag that isn't a release");

    // The pages after a profile's last one that RedditFilter adds are its own: they never reach Reddit.
    // Here the archive can't be asked (its stub answers nothing), so the page fails for the app to try
    // again; with Profiles too off, the list just ends.
    __block NSUInteger redditAsked = 0;
    gRoute = ^NSArray *(NSString *operation, NSDictionary *body, NSURL *url) {
      // The stub sees the archive's requests and RedditFilter's own data: request too.
      if (![url.scheme isEqual:@"data"] && ![url.host containsString:@"arctic-shift"]) redditAsked++;
      return @[ @200, @0.01, @{} ];
    };
    NSMutableURLRequest *recoverPage = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"https://%@/", gHost]]];
    recoverPage.HTTPMethod = @"POST";
    [recoverPage setValue:@"UserComments" forHTTPHeaderField:@"X-APOLLO-OPERATION-NAME"];
    recoverPage.HTTPBody = JSONBody(@{@"operationName" : @"UserComments",
                                      @"variables" : @{@"name" : @"someone", @"sort" : @"NEW", @"after" : @"RedditFilterRecover:1700000000"}});
    for (NSNumber *archiveOn in @[ @YES, @NO ]) {
      [NSUserDefaults.standardUserDefaults setBool:archiveOn.boolValue forKey:kRedditFilterArchiveRestore];
      [NSUserDefaults.standardUserDefaults setBool:archiveOn.boolValue forKey:kRedditFilterArchiveProfiles];
      RFReloadPreferences();
      redditAsked = 0;
      __block NSUInteger calls = 0;
      __block NSError *failure = nil;
      dispatch_semaphore_t answered = dispatch_semaphore_create(0);
      [[session dataTaskWithRequest:recoverPage
                  completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                    calls++;
                    failure = error;
                    dispatch_semaphore_signal(answered);
                  }] resume];
      Check(dispatch_semaphore_wait(answered, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) == 0, @"Answer a recovered page");
      [NSThread sleepForTimeInterval:0.3];
      Check(calls == 1 && redditAsked == 0,
            [NSString stringWithFormat:@"Answer a recovered page once, without asking Reddit (%lu, %lu)", (unsigned long)calls, (unsigned long)redditAsked]);
      Check(archiveOn.boolValue ? failure != nil : failure == nil,
            archiveOn.boolValue ? @"Fail a recovered page when the archive can't be asked" : @"End the list when Profiles too is off");
    }
    [NSUserDefaults.standardUserDefaults setBool:NO forKey:kRedditFilterArchiveRestore];
    [NSUserDefaults.standardUserDefaults setBool:NO forKey:kRedditFilterArchiveProfiles];
    RFReloadPreferences();

    // The app's own password login, sideloaded.
    TestPasswordLogin(session);

    NSLog(@"All network pipeline tests passed.");
  }
  return 0;
}
