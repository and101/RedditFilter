#import <Comment.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <os/lock.h>
#import "ColoredComments.h"
#import "DebugMenu.h"
#import "FeedCache.h"
#import "FeedPosition.h"
#import "JSONFilter.h"
#import "LinkPanel.h"
#import "LiquidGlass.h"
#import "RefreshPill.h"
#import "HomeStartFeed.h"
#import "Preferences.h"
#import "PostPageFeed.h"
#import "ScreenRestore.h"
#import "ProfileCommentsRefresh.h"
#import "TrackerBlock.h"
#import "Redgifs.h"
#import "SwipeCollapse.h"
#import "FeedSwipe.h"
#import "FollowingSort.h"
#import "ProfileFavourites.h"
#import "SavedPosts.h"
#import "ArchiveRestore.h"
#import "ArchiveProfiles.h"
#import "ArchiveAsk.h"
#import "NotificationsPrompt.h"

#pragma mark - Preferences

// Cached copy of the settings, read by the network hook on background threads.
static RFPrefs globalPrefs;
static os_unfair_lock globalPrefsLock = OS_UNFAIR_LOCK_INIT;

// Set while the Games tab is (or was) hidden here, so showing it again forgets the app's saved answer,
// which may be the filtered one.
static NSString *const kRFGamesTabHiddenKey = @"RFGamesTabHidden";

extern "C" void RFReloadPreferences(void) {
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  RFPrefs prefs;
  prefs.promoted = [defaults boolForKey:kRedditFilterPromoted];
  prefs.recommended = [defaults boolForKey:kRedditFilterRecommended];
  prefs.nsfw = [defaults boolForKey:kRedditFilterNSFW];
  prefs.awards = [defaults boolForKey:kRedditFilterAwards];
  prefs.scores = [defaults boolForKey:kRedditFilterScores];
  prefs.automod = [defaults boolForKey:kRedditFilterAutoCollapseAutoMod];
  prefs.pinnedComments = [defaults boolForKey:kRedditFilterCollapsePinned];
  prefs.videosForYou = [defaults boolForKey:kRedditFilterVideosForYou];
  prefs.extraCards = [defaults boolForKey:kRedditFilterExtraCards];
  NSArray *keywords = [defaults arrayForKey:kRedditFilterKeywords];
  RFSetFilterKeywords(keywords);
  prefs.keywords = keywords.count > 0;
  prefs.keywordComments = [defaults boolForKey:kRedditFilterKeywordComments];
  prefs.keywordCommentReplies = [defaults boolForKey:kRedditFilterKeywordCommentReplies];
  prefs.redgifsDirect = [defaults boolForKey:kRedditFilterRedgifsDirect];
  prefs.redgifsHD = [defaults boolForKey:kRedditFilterRedgifsHD];
  prefs.redgifsHDWiFiOnly = [defaults boolForKey:kRedditFilterRedgifsHDWiFiOnly];
  prefs.cleanShareLinks = [defaults boolForKey:kRedditFilterCleanShareLinks];
  prefs.archiveRestore = [defaults boolForKey:kRedditFilterArchiveRestore];
  prefs.archiveAsk = prefs.archiveRestore && [defaults boolForKey:kRedditFilterArchiveAsk];
  RFArchiveAskSetOn(prefs.archiveAsk);
  prefs.archiveProfiles = prefs.archiveRestore && [defaults boolForKey:kRedditFilterArchiveProfiles];
  prefs.followingSort = [defaults boolForKey:kRedditFilterFollowingSort];
  prefs.classicCommentViewer = [defaults boolForKey:kRedditFilterClassicCommentViewer];
  prefs.gamesTab = [defaults boolForKey:kRedditFilterGamesTab];
  prefs.bananaCounter = [defaults boolForKey:kRedditFilterBananaCounter];
  prefs.notificationsPrompt = [defaults boolForKey:kRedditFilterNotificationsPrompt];
  prefs.communitiesTab = [defaults boolForKey:kRedditFilterCommunitiesTab];
  prefs.noTranslations = [defaults boolForKey:kRedditFilterTranslations];
  // Hidden during a session, Reddit can save the filtered answer before the next launch.
  if (prefs.gamesTab && ![defaults boolForKey:kRFGamesTabHiddenKey]) [defaults setBool:YES forKey:kRFGamesTabHiddenKey];
  RFSetTrackerBlocking([defaults boolForKey:kRedditFilterBlockTrackers]);
  // Keep feed position: the kept posts were filtered with the old settings, so a change forgets them
  // (otherwise posts the new settings hide could come back). Not at launch, only when they change.
  static NSArray *lastFilters;
  // Scores and awards too: kept posts carry them already hidden, so turning either off must forget them.
  NSArray *filters = @[ @(prefs.promoted), @(prefs.recommended), @(prefs.nsfw), @(prefs.videosForYou),
                        @(prefs.extraCards), @(prefs.awards), @(prefs.scores), keywords ?: @[] ];
  if (lastFilters && ![lastFilters isEqualToArray:filters]) RFFeedCacheForget();
  lastFilters = filters;
  // Likewise the kept comments, filtered with the old comment settings.
  static NSArray *lastCommentFilters;
  NSArray *commentFilters = @[ @(prefs.keywordComments), @(prefs.keywordCommentReplies), @(prefs.awards),
                               @(prefs.scores), keywords ?: @[] ];
  if (lastCommentFilters && ![lastCommentFilters isEqualToArray:commentFilters]) RFScreenRestoreForgetComments();
  lastCommentFilters = commentFilters;
  os_unfair_lock_lock(&globalPrefsLock);
  globalPrefs = prefs;
  os_unfair_lock_unlock(&globalPrefsLock);
  RFSetDiagnosticsEnabled([defaults boolForKey:kRedditFilterDiagnostics]);
  // Start watching the network now, so the first page already knows whether it's on Wi-Fi.
  if (prefs.redgifsDirect && prefs.redgifsHD && prefs.redgifsHDWiFiOnly) RFRedgifsOnWiFi();
  // RedGIFs needs a token before the first lookup: fetch it now, not while the first page waits.
  // Once per launch, so changing other settings doesn't ask again while RedGIFs can't be reached.
  static BOOL redgifsWarmedUp;
  if (prefs.redgifsDirect && !redgifsWarmedUp) {
    redgifsWarmedUp = YES;
    RFRedgifsWarmUp();
  }
  RFSetColoredComments([defaults boolForKey:kRedditFilterColoredComments],
                       [defaults boolForKey:kRedditFilterColoredCommentsApollo]);
  RFSetHideLinkPanel([defaults boolForKey:kRedditFilterHideLinkPanel]);
  RFSetHideRefreshPill([defaults boolForKey:kRedditFilterRefreshPill]);
  RFSetHideNotificationsPrompt(prefs.notificationsPrompt);
  RFSetStartOnFollowing([defaults boolForKey:kRedditFilterStartOnFollowing]);
  RFSetHidePostPageFeed(prefs.recommended); // "From your feed" below a post's comments
  RFSetKeepFeedPosition([defaults boolForKey:kRedditFilterKeepFeedPosition]);
  RFSetRestoreScreens([defaults boolForKey:kRedditFilterKeepFeedPosition] &&
                      [defaults boolForKey:kRedditFilterRestoreScreens]);
  RFSetRestoreOptions([defaults boolForKey:kRedditFilterRestoreAfterSwipe], [defaults integerForKey:kRedditFilterRestoreHours]);
  RFSetSwipeCollapse([defaults boolForKey:kRedditFilterSwipeToCollapse],
                     [defaults boolForKey:kRedditFilterTapToCollapse],
                     [defaults boolForKey:kRedditFilterSwipeCollapseHaptics],
                     [defaults boolForKey:kRedditFilterSwipeLeftToCollapse],
                     [defaults boolForKey:kRedditFilterSwipeRightToCollapse]);
  RFSetFeedSwipe([defaults boolForKey:kRedditFilterSwipePosts], [defaults boolForKey:kRedditFilterSwipeCollapseHaptics]);
}

#pragma mark - Helpers shared with the settings screen

extern "C" Class CoreClass(NSString *name) {
  Class cls = NSClassFromString(name);
  for (NSString *prefix in @[ @"Reddit.", @"RedditCore.", @"RedditCoreModels.", @"RedditCore_RedditCoreModels.",
                              @"RedditUI.", @"Palette_RedditPalette." ]) {
    if (cls) break;
    cls = NSClassFromString([prefix stringByAppendingString:name]);
  }
  return cls;
}

@interface CUICatalog : NSObject
- (NSArray<NSString *> *)allImageNames;
- (instancetype)initWithName:(NSString *)name fromBundle:(NSBundle *)bundle error:(NSError **)error;
@end

// Every bundle in the app that can hold icons. Built the first time an icon is
// needed (when the settings screen opens) instead of on every app launch.
static NSArray<NSBundle *> *RFAssetBundles(void) {
  static NSArray *bundles;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    NSMutableArray *found = [NSMutableArray arrayWithObject:NSBundle.mainBundle];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *appPath = NSBundle.mainBundle.bundlePath;
    NSString *frameworksPath = [appPath stringByAppendingPathComponent:@"Frameworks"];
    NSMutableArray *dirs = [NSMutableArray arrayWithObject:appPath];
    for (NSString *file in [fm contentsOfDirectoryAtPath:frameworksPath error:nil])
      if ([file hasSuffix:@".framework"]) [dirs addObject:[frameworksPath stringByAppendingPathComponent:file]];
    for (NSString *dir in dirs) {
      if (dir != appPath) {
        NSBundle *framework = [NSBundle bundleWithPath:dir];
        if (framework) [found addObject:framework];
      }
      for (NSString *file in [fm contentsOfDirectoryAtPath:dir error:nil]) {
        if (![file hasSuffix:@".bundle"]) continue;
        NSBundle *bundle = [NSBundle bundleWithPath:[dir stringByAppendingPathComponent:file]];
        if (bundle) [found addObject:bundle];
      }
    }
    bundles = found;
  });
  return bundles;
}

static NSArray<CUICatalog *> *RFAssetCatalogs(void) {
  static NSArray *catalogs;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    NSMutableArray *found = [NSMutableArray array];
    Class catalogClass = objc_getClass("CUICatalog");
    for (NSBundle *bundle in RFAssetBundles()) {
      NSError *error = nil;
      CUICatalog *catalog = [[catalogClass alloc] initWithName:@"Assets" fromBundle:bundle error:&error];
      if (catalog && !error) [found addObject:catalog];
    }
    catalogs = found;
  });
  return catalogs;
}

// The bundle holding Reddit's current icons. The app has so many bundles that going through them
// took about 55ms for each icon, so look here first.
static NSBundle *RFIconBundle(void) {
  static NSBundle *iconBundle;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    for (NSBundle *bundle in RFAssetBundles()) {
      if (![UIImage imageNamed:@"rpl3/filter" inBundle:bundle compatibleWithTraitCollection:nil]) continue;
      iconBundle = bundle;
      break;
    }
  });
  return iconBundle;
}

extern "C" void RFWarmIcons(void) {
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ RFIconBundle(); });
}

static UIImage *RFFindIcon(NSString *iconName) {
  UIImage *found = [UIImage imageNamed:iconName inBundle:RFIconBundle() compatibleWithTraitCollection:nil];
  if (found) return found;
  for (NSBundle *bundle in RFAssetBundles()) {
    UIImage *image = [UIImage imageNamed:iconName inBundle:bundle compatibleWithTraitCollection:nil];
    if (image) return image;
  }
  // Fallback: search the private asset catalogs for a name like "icon_tag" or "icon_tag_20".
  for (CUICatalog *catalog in RFAssetCatalogs()) {
    Ivar bundleIvar = class_getInstanceVariable(object_getClass(catalog), "_bundle");
    NSBundle *bundle = bundleIvar ? object_getIvar(catalog, bundleIvar) : nil;
    if (!bundle || ![catalog respondsToSelector:@selector(allImageNames)]) continue;
    for (NSString *imageName in [catalog allImageNames]) {
      if (![imageName hasPrefix:iconName] ||
          (imageName.length != iconName.length && imageName.length != iconName.length + 3))
        continue;
      UIImage *image = [UIImage imageNamed:imageName inBundle:bundle compatibleWithTraitCollection:nil];
      if (image) return image;
    }
  }
  return nil;
}

extern "C" UIImage *iconWithName(NSString *iconName) {
  if (!iconName) return nil;
  static NSCache *cache;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ cache = [NSCache new]; });
  id cached = [cache objectForKey:iconName];
  if (cached) return cached == NSNull.null ? nil : cached;
  UIImage *image = RFFindIcon(iconName);
  [cache setObject:(image ?: NSNull.null) forKey:iconName]; // remember misses too
  return image;
}

#pragma mark - Network filtering

// A drawn icon as a data: URL, which Reddit's app shows like a downloaded one.
static NSString *RFIconDataURL(UIImage *icon) {
  NSData *png = UIImagePNGRepresentation(icon);
  return png.length ? [@"data:image/png;base64," stringByAppendingString:[png base64EncodedStringWithOptions:0]] : nil;
}

// Hidden profiles: the community icon on archived post cards, a grey circle with "r/".
static void RFDrawArchiveCommunityIcon(void) {
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 3;
    CGRect bounds = CGRectMake(0, 0, 32, 32);
    UIImage *icon = [[[UIGraphicsImageRenderer alloc] initWithBounds:bounds format:format]
        imageWithActions:^(UIGraphicsImageRendererContext *context) {
          [[UIColor colorWithWhite:0.55 alpha:1] setFill];
          [[UIBezierPath bezierPathWithOvalInRect:bounds] fill];
          NSDictionary *attributes = @{NSFontAttributeName : [UIFont systemFontOfSize:15 weight:UIFontWeightBold],
                                       NSForegroundColorAttributeName : UIColor.whiteColor};
          CGSize size = [@"r/" sizeWithAttributes:attributes];
          [@"r/" drawAtPoint:CGPointMake((32 - size.width) / 2, (32 - size.height) / 2) withAttributes:attributes];
        }];
    RFArchiveSetCommunityIcon(RFIconDataURL(icon));
  });
}

// Marks the requests RedditFilter makes itself. Kept on the device, never sent.
static NSString *const kRFOwnRequest = @"RedditFilterOwnRequest";
// Home's extra first-page fetch (topUpAndFinish): a copy of an earlier request, so its login token can be
// from before an account switch and mustn't count as the account in use.
static NSString *const kRFTopUpRequest = @"RedditFilterTopUpRequest";

static NSURLRequest *RFOwnRequest(NSURLRequest *request) {
  NSMutableURLRequest *own = [request mutableCopy];
  [NSURLProtocol setProperty:@YES forKey:kRFOwnRequest inRequest:own];
  return own;
}

static BOOL RFIsOK(NSURLResponse *response, NSError *error) {
  return !error && [response isKindOfClass:NSHTTPURLResponse.class] &&
         ((NSHTTPURLResponse *)response).statusCode == 200;
}

// How long a page waits for RedditFilter's extra steps (RedGIFs videos, full post text, the next
// page) before it's shown without the ones that haven't finished.
static const double kRFExtraStepsDeadline = 5.0;

#pragma mark - A live post to copy a deleted one from

// The app's last post request (PostInfoById): its body and Apollo labels, to ask for another post the
// same way. Only kept in memory: the app makes one each time a post is opened.
static NSDictionary *gRFPostInfoRequest;

static void RFRememberPostInfoRequest(NSURLRequest *request) {
  NSDictionary *variables = RFArchiveRequestVariables(request);
  if (![variables[@"id"] isKindOfClass:NSString.class]) return;
  NSMutableDictionary *headers = [NSMutableDictionary dictionary];
  [request.allHTTPHeaderFields enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSString *value, BOOL *stop) {
    if ([name.uppercaseString hasPrefix:@"X-APOLLO-"]) headers[name] = value;
  }];
  @synchronized(kRFOwnRequest) {
    gRFPostInfoRequest = @{@"body" : request.HTTPBody, @"headers" : headers};
  }
}

// That request for another post, signed in as this request (any of the app's GraphQL requests) is.
static NSURLRequest *RFPostInfoRequest(NSURLRequest *signedIn, NSString *postId) {
  NSDictionary *saved;
  @synchronized(kRFOwnRequest) {
    saved = gRFPostInfoRequest;
  }
  NSMutableDictionary *body = saved ? [[NSJSONSerialization JSONObjectWithData:saved[@"body"] options:NSJSONReadingMutableContainers error:NULL] mutableCopy] : nil;
  NSMutableDictionary *variables = [body isKindOfClass:NSDictionary.class] && [body[@"variables"] isKindOfClass:NSDictionary.class]
                                       ? [body[@"variables"] mutableCopy]
                                       : nil;
  if (!variables || !signedIn) return nil;
  variables[@"id"] = postId;
  body[@"variables"] = variables;
  NSData *newBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];
  if (!newBody) return nil;
  NSMutableURLRequest *request = [signedIn mutableCopy];
  request.HTTPBody = newBody;
  NSMutableDictionary *headers = [request.allHTTPHeaderFields mutableCopy];
  for (NSString *name in request.allHTTPHeaderFields)
    if ([name.uppercaseString hasPrefix:@"X-APOLLO-"]) [headers removeObjectForKey:name];
  [headers addEntriesFromDictionary:saved[@"headers"]];
  headers[@"Content-Length"] = [NSString stringWithFormat:@"%lu", (unsigned long)newBody.length];
  request.allHTTPHeaderFields = headers;
  return RFOwnRequest(request);
}

// Asks Reddit for the candidates in turn, from index, until one is a whole live post of the community.
// Says whether Reddit answered at all (so a miss is worth remembering).
static void RFArchiveTryLivePost(NSURLSession *session, NSURLRequest *signedIn, NSArray<NSString *> *candidates, NSUInteger index,
                                 NSString *communityId, BOOL answered, void (^finish)(NSDictionary *post, BOOL answered)) {
  NSURLRequest *request = index < candidates.count ? RFPostInfoRequest(signedIn, candidates[index]) : nil;
  if (!request) return finish(nil, answered);
  [[session dataTaskWithRequest:request
              completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                BOOL ok = RFIsOK(response, error);
                NSDictionary *post = ok ? RFArchiveLivePostTemplate(data, communityId) : nil;
                if (post) return finish(post, YES);
                RFArchiveTryLivePost(session, signedIn, candidates, index + 1, communityId, answered || ok, finish);
              }] resume];
}

// A live post of the community ({id, name}) to copy a post its author deleted from: one of the
// archive's newest posts there, as Reddit shows it now. Kept for a while per account and community (it
// says whether the account has joined it); one lookup at a time, shared by the answers waiting for it.
// nil when there's none (or it took too long).
static void RFArchiveLivePost(NSURLSession *session, NSURLRequest *signedIn, NSDictionary *community, void (^done)(NSDictionary *post)) {
  static NSMutableDictionary<NSString *, NSDictionary *> *found; // {key: {post, at}}
  static NSMutableDictionary<NSString *, NSDate *> *failedAt;
  static NSMutableDictionary<NSString *, NSMutableArray *> *waiting;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    found = [NSMutableDictionary dictionary];
    failedAt = [NSMutableDictionary dictionary];
    waiting = [NSMutableDictionary dictionary];
  });
  NSString *communityId = community[@"id"], *name = community[@"name"];
  NSString *account = RFFeedAccount(signedIn);
  // Without knowing the account, nothing is shared or kept (the live post says whether it has joined).
  NSString *key = account.length ? [NSString stringWithFormat:@"%@|%@", account, communityId] : [NSUUID UUID].UUIDString;
  BOOL keep = account.length > 0;
  NSObject *lock = [NSObject new];
  __block BOOL answered = NO;
  void (^answerOnce)(NSDictionary *) = ^(NSDictionary *post) {
    @synchronized(lock) {
      if (answered) return;
      answered = YES;
    }
    done(post);
  };
  BOOL first;
  @synchronized(waiting) {
    NSDictionary *kept = found[key];
    if (kept && -[kept[@"at"] timeIntervalSinceNow] < 600) return done(kept[@"post"]);
    // Not asked again for a while after Reddit had none.
    NSDate *failed = failedAt[key];
    if (failed && -failed.timeIntervalSinceNow < 300) return done(nil);
    first = !waiting[key];
    if (first) waiting[key] = [NSMutableArray array];
    [waiting[key] addObject:answerOnce];
  }
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRFExtraStepsDeadline * NSEC_PER_SEC)),
                 dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                   answerOnce(nil);
                 });
  if (!first) return;
  void (^finish)(NSDictionary *, BOOL) = ^(NSDictionary *post, BOOL redditAnswered) {
    NSArray *blocks;
    @synchronized(waiting) {
      blocks = waiting[key];
      [waiting removeObjectForKey:key];
      // Old entries go, so neither grows for good.
      for (NSString *old in [failedAt allKeys])
        if (-failedAt[old].timeIntervalSinceNow >= 300) [failedAt removeObjectForKey:old];
      if (found.count >= 50) [found removeAllObjects];
      if (post && keep) {
        found[key] = @{@"post" : post, @"at" : [NSDate date]};
        [failedAt removeObjectForKey:key];
      } else if (!post && redditAnswered && keep) {
        failedAt[key] = [NSDate date];
      }
    }
    for (void (^block)(NSDictionary *) in blocks) block(post);
  };
  RFArchiveFetchCommunityPosts(name, ^(NSArray<NSString *> *names) {
    // Tried in turn, up to three: the newest can already be removed.
    RFArchiveTryLivePost(session, signedIn, names.count > 3 ? [names subarrayWithRange:NSMakeRange(0, 3)] : names, 0, communityId, NO, finish);
  });
}

// Whether a post its author deleted is shown whole: decided once per account and post (for a while),
// from the archive's copy and a live post of its community, with one deadline, so its post and comments
// answers agree (the whole post, or the pinned comment, never both or neither). Calls done with the
// archive's copy (nil when it has none in time) and the live post (nil unless it can be made whole).
static void RFArchiveDeletedPostDecision(NSURLSession *session, NSURLRequest *request, NSData *data, NSString *postName,
                                         NSDictionary *community, void (^done)(NSDictionary *copy, NSDictionary *livePost)) {
  static NSMutableDictionary<NSString *, NSDictionary *> *decided; // {key: {copy?, live?, at}}
  static NSMutableDictionary<NSString *, NSMutableArray *> *waiting;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    decided = [NSMutableDictionary dictionary];
    waiting = [NSMutableDictionary dictionary];
  });
  NSString *account = RFFeedAccount(request);
  NSString *key = account.length ? [NSString stringWithFormat:@"%@|%@", account, postName] : [NSUUID UUID].UUIDString;
  BOOL keep = account.length > 0;
  void (^hand)(NSDictionary *) = ^(NSDictionary *decision) {
    done(decision[@"copy"], decision[@"live"]);
  };
  @synchronized(waiting) {
    NSDictionary *kept = decided[key];
    if (kept && -[kept[@"at"] timeIntervalSinceNow] < [kept[@"for"] doubleValue]) return hand(kept);
    BOOL first = !waiting[key];
    if (first) waiting[key] = [NSMutableArray array];
    [waiting[key] addObject:hand];
    if (!first) return;
  }
  NSObject *lock = [NSObject new];
  __block NSDictionary *copy = nil, *livePost = nil;
  __block BOOL settled = NO;
  void (^settle)(void) = ^{
    NSDictionary *decisionCopy, *decisionLive;
    @synchronized(lock) {
      if (settled) return;
      settled = YES;
      decisionCopy = copy;
      decisionLive = RFArchiveCanShowWhole(data, copy, livePost) ? livePost : nil;
    }
    NSMutableDictionary *decision = [NSMutableDictionary dictionaryWithObject:[NSDate date] forKey:@"at"];
    if (decisionCopy) decision[@"copy"] = decisionCopy;
    if (decisionLive) decision[@"live"] = decisionLive;
    // With no answer from the archive, only long enough for the post and its comments to agree, so asking
    // again (its button comes back after a couple of seconds, ArchiveAsk.x) looks it up again.
    BOOL answered = decisionCopy || [RFArchiveWithoutCopy(@[ postName ]) containsObject:postName];
    decision[@"for"] = answered ? @600 : @2;
    NSArray *blocks;
    @synchronized(waiting) {
      blocks = waiting[key];
      [waiting removeObjectForKey:key];
      for (NSString *old in [decided allKeys])
        if (-[decided[old][@"at"] timeIntervalSinceNow] >= [decided[old][@"for"] doubleValue]) [decided removeObjectForKey:old];
      if (keep) decided[key] = decision;
    }
    for (void (^block)(NSDictionary *) in blocks) block(decision);
  };
  dispatch_group_t group = dispatch_group_create();
  dispatch_group_enter(group);
  RFArchiveFetch(@[ postName ], ^(NSDictionary *found) {
    @synchronized(lock) {
      if (!settled) copy = [found[postName] isKindOfClass:NSDictionary.class] ? found[postName] : nil;
    }
    dispatch_group_leave(group);
  });
  dispatch_group_enter(group);
  RFArchiveLivePost(session, request, community, ^(NSDictionary *post) {
    @synchronized(lock) {
      if (!settled) livePost = post;
    }
    dispatch_group_leave(group);
  });
  dispatch_group_notify(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), settle);
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRFExtraStepsDeadline * NSEC_PER_SEC)),
                 dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), settle);
}

extern "C" NSString *RFPendingWebSession(void);
extern "C" void RFClearPendingWebSession(void);
extern "C" BOOL RFIsBrowserLoginPassword(NSString *password);
extern "C" void RFBrowserLoginWithCredentials(NSString *username, NSString *password,
                                              void (^completion)(NSString *session));

// Reddit's answer to a password login, as if it had accepted it and set this session cookie.
static NSHTTPURLResponse *RFLoginResponse(NSURL *url, NSString *session) {
  return [[NSHTTPURLResponse alloc]
       initWithURL:url
        statusCode:200
       HTTPVersion:@"HTTP/1.1"
      headerFields:@{
        @"Content-Type" : @"application/json",
        @"Set-Cookie" : [NSString stringWithFormat:@"reddit_session=%@; Domain=.reddit.com; Path=/; Secure; HttpOnly",
                                                   session],
      }];
}

// Login notes for testing: field names, statuses and Reddit's error codes only, never what was typed.
#if REDDITFILTER_DEBUG
#import <os/log.h>
// os_log with public text, so the notes aren't shown as <private> on a device.
#define RFLoginLog(...) os_log(OS_LOG_DEFAULT, "%{public}@", [NSString stringWithFormat:__VA_ARGS__])
#else
#define RFLoginLog(...) ((void)0)
#endif

// The username and password from the app's password login request, or NO if they aren't there.
// A streamed body is read into *request so it can still be sent if they aren't.
static BOOL RFLoginCredentials(NSURLRequest **request, NSString **username, NSString **password) {
  NSData *body = (*request).HTTPBody;
  if (!body && (*request).HTTPBodyStream) {
    NSMutableData *read = [NSMutableData data];
    NSInputStream *stream = (*request).HTTPBodyStream;
    uint8_t buffer[4096];
    NSInteger n;
    [stream open];
    while ((n = [stream read:buffer maxLength:sizeof buffer]) > 0) [read appendBytes:buffer length:n];
    BOOL complete = n == 0 && !stream.streamError;
    [stream close];
    // Only part of it could be read: send what there is rather than nothing, and leave it to Reddit.
    if (!complete) RFLoginLog(@"[RedditFilter] Couldn't read the whole password login request");
    NSMutableURLRequest *copy = [*request mutableCopy];
    copy.HTTPBodyStream = nil;
    copy.HTTPBody = read;
    *request = copy;
    if (!complete) return NO;
    body = read;
  }
  if (!body.length) return NO;
  NSDictionary *fields = nil;
  id json = [NSJSONSerialization JSONObjectWithData:body options:0 error:nil];
  if ([json isKindOfClass:NSDictionary.class]) {
    fields = json;
  } else {
    NSURLComponents *form = [NSURLComponents new];
    // In a form body, + stands for a space.
    form.percentEncodedQuery = [[[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding]
        stringByReplacingOccurrencesOfString:@"+"
                                  withString:@"%20"];
    NSMutableDictionary *parsed = [NSMutableDictionary dictionary];
    for (NSURLQueryItem *item in form.queryItems)
      if (item.value) parsed[item.name] = item.value;
    fields = parsed;
  }
  id user = nil;
  for (NSString *key in @[ @"username", @"identifier", @"email", @"login" ])
    if ((user = fields[key])) break;
  id pass = fields[@"password"];
  if (![user isKindOfClass:NSString.class] || ![pass isKindOfClass:NSString.class] || ![user length] ||
      ![pass length]) {
    // Field names only, never their values.
    RFLoginLog(@"[RedditFilter] Password login request without a username and password: %@", fields.allKeys);
    return NO;
  }
  *username = user;
  *password = pass;
  return YES;
}

#if RF_SIDELOADED
// Whether logging in through reddit.com could get past Reddit refusing the app's password login.
// Not when it's about the username or password themselves, or too many tries: reddit.com would only
// say the same, so the app shows Reddit's answer. When unsure, try the browser.
// A wrong username or password gets 401 {"error":{"message":"unauthorized"}}; a refused attestation
// gets the same plus "params":{"recaptcha_token":"INVALID"}, so check for captcha first.
static BOOL RFBrowserCanHelpWithLogin(NSInteger status, NSData *data) {
  if (status == 429) return NO;
  NSString *text = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding].lowercaseString : nil;
  if (!text.length) return YES;
  for (NSString *word in @[ @"captcha", @"attest", @"integrity" ])
    if ([text containsString:word]) return YES;
  for (NSString *word in @[ @"unauthorized", @"password", @"identifier", @"username", @"credential", @"otp" ])
    if ([text containsString:word]) return NO;
  return YES;
}
#endif

// Reddit tells its servers with this header whether to machine-translate posts and comments into the
// app's language ("enabled" or "disabled"). With Translations off, it always says "disabled".
static NSString *const kRFTranslationsHeader = @"X-Reddit-Translations";

static NSURLRequest *RFRequestWithoutTranslations(NSURLRequest *request) {
  if (![[request valueForHTTPHeaderField:kRFTranslationsHeader] isEqualToString:@"enabled"]) return request;
  NSMutableURLRequest *changed = [request mutableCopy];
  [changed setValue:@"disabled" forHTTPHeaderField:kRFTranslationsHeader];
  return changed;
}

// Reddit's API hosts: gql-fed, oauth, and cf.gql-fed, the Cloudflare route that the ios_graphql_uri_v2
// experiment moves some users onto.
static BOOL RFIsAPIHost(NSString *host) {
  if (![host hasSuffix:@".reddit.com"]) return NO;
  for (NSString *label in [[host substringToIndex:host.length - 11] componentsSeparatedByString:@"."])
    if ([label hasPrefix:@"gql"] || [label hasPrefix:@"oauth"]) return YES;
  return NO;
}

%hook NSURLSession
- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request
                            completionHandler:(void (^)(NSData *data, NSURLResponse *response,
                                                        NSError *error))completionHandler {
  NSString *host = request.URL.host;

  // Browser login (LoginHelper.x): answer the app's password login with the session from the
  // browser instead of sending it to Reddit, then let the app exchange it for its token as usual.
  NSString *webSession = RFPendingWebSession();
  if (webSession && completionHandler && ([host isEqualToString:@"reddit.com"] || [host hasSuffix:@".reddit.com"])) {
    if ([request.URL.path isEqualToString:@"/auth/v2/login/password"]) {
      // Only the login the browser sheet filled in (its placeholder password): one typed by hand means
      // that browser login was left, so it's dropped and this one goes to Reddit as usual. (One that
      // can't be read is still answered, so the placeholder is never sent.)
      NSString *username = nil, *password = nil;
      if (RFLoginCredentials(&request, &username, &password) && !RFIsBrowserLoginPassword(password)) {
        RFClearPendingWebSession();
        webSession = nil;
      }
    }
    if (webSession && [request.URL.path isEqualToString:@"/auth/v2/login/password"]) {
      NSHTTPURLResponse *response = RFLoginResponse(request.URL, webSession);
      return %orig([NSURLRequest requestWithURL:[NSURL URLWithString:@"data:application/json,%7B%7D"]],
                   ^(NSData *data, NSURLResponse *_, NSError *error) {
                     completionHandler([@"{}" dataUsingEncoding:NSUTF8StringEncoding], response, nil);
                   });
    }
    if ([request.URL.path isEqualToString:@"/auth/v2/oauth/access-token/session"])
      return %orig(request, ^(NSData *data, NSURLResponse *response, NSError *error) {
        if ([response isKindOfClass:NSHTTPURLResponse.class] &&
            ((NSHTTPURLResponse *)response).statusCode == 200)
          RFClearPendingWebSession();
        completionHandler(data, response, error);
      });
  }

#if RF_SIDELOADED
  // Sideloaded, Reddit may reject the app's own password login. Send it as usual, and if Reddit turns
  // it down, log in with the same username and password in the browser sheet (LoginHelper.x) and
  // answer the app with that session instead.
  if (!webSession && completionHandler && [request.URL.path isEqualToString:@"/auth/v2/login/password"] &&
      ([host isEqualToString:@"reddit.com"] || [host hasSuffix:@".reddit.com"])) {
    NSString *username, *password;
    if (!RFLoginCredentials(&request, &username, &password)) return %orig(request, completionHandler);
    NSURL *url = request.URL;
    NSOperationQueue *queue = self.delegateQueue;
    return %orig(request, ^(NSData *data, NSURLResponse *response, NSError *error) {
      NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
      // Logged in, or the connection failed and the browser wouldn't do any better.
      if (error || status < 400 || status >= 500) {
        RFLoginLog(@"[RedditFilter] Password login: %ld", (long)status);
        return completionHandler(data, response, error);
      }
#if REDDITFILTER_DEBUG
      id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
      id reason = [json isKindOfClass:NSDictionary.class] ? json[@"error"] : nil; // for the login notes
#endif
      // A wrong password, for one: the app shows Reddit's own message.
      if (!RFBrowserCanHelpWithLogin(status, data)) {
        RFLoginLog(@"[RedditFilter] Password login refused (%ld): %@", (long)status, reason);
        return completionHandler(data, response, error);
      }
      RFLoginLog(@"[RedditFilter] Password login refused (%ld): %@; trying the browser", (long)status, reason);
      RFBrowserLoginWithCredentials(username, password, ^(NSString *session) {
        void (^answer)(void) = ^{
          if (session)
            completionHandler([@"{}" dataUsingEncoding:NSUTF8StringEncoding], RFLoginResponse(url, session), nil);
          else
            completionHandler(data, response, error); // closed: show Reddit's own answer
        };
        if (queue) [queue addOperationWithBlock:answer];
        else answer();
      });
    });
  }
#endif

  // Debug builds: note GraphQL requests that would skip the filter, e.g. to a new Reddit address.
  if (!RFIsAPIHost(host) || !completionHandler) RF_RECORD_UNFILTERED(request, completionHandler != nil);

  // One copy of the settings for this request, so a switch flipped halfway through doesn't mix them.
  os_unfair_lock_lock(&globalPrefsLock);
  RFPrefs prefs = globalPrefs;
  os_unfair_lock_unlock(&globalPrefsLock);
  if (prefs.noTranslations && RFIsAPIHost(host)) request = RFRequestWithoutTranslations(request);
  NSString *operation = completionHandler && RFIsAPIHost(host) ? RFOperationName(request) : nil;

  // Sort Following: the sorts Reddit's own menu doesn't have are asked for here (FollowingSort.x).
  // Before anything else sees the request, so a kept Following page is kept for the sort it's really in.
  if (prefs.followingSort && [operation isEqualToString:@"FollowingFeed"]) {
    NSString *time = nil;
    NSString *sort = RFFollowingAddedSort(&time);
    if (sort) request = RFFeedRequestInSort(request, sort, time) ?: request;
  }

  // Clean share links: Reddit turns the link being shared into a /s/ short link tied to the account.
  // Answer here with the plain link instead, so the request never reaches Reddit.
  if (prefs.cleanShareLinks && [operation isEqualToString:@"CreateShareUrl"]) {
    NSData *answer = RFLocalShareURLResponse(request);
    if (answer) {
      NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:request.URL
                                                                statusCode:200
                                                               HTTPVersion:@"HTTP/1.1"
                                                              headerFields:@{@"Content-Type" : @"application/json"}];
      return %orig([NSURLRequest requestWithURL:[NSURL URLWithString:@"data:application/json,%7B%7D"]],
                   ^(NSData *data, NSURLResponse *_, NSError *error) {
                     completionHandler(answer, response, nil);
                   });
    }
  }
  // Pull to refresh on a profile's Comments tab: whether the app asked (ProfileCommentsRefresh.x).
  if ([operation isEqualToString:@"UserComments"] && ![NSURLProtocol propertyForKey:kRFOwnRequest inRequest:request]) RFProfileCommentsNoteRequest();
  // Keep feed position: every request's login token says whether Reddit's in incognito.
  if (operation && RFFeedCacheEnabled() && ![NSURLProtocol propertyForKey:kRFTopUpRequest inRequest:request]) {
    unsigned before = RFFeedCacheGeneration();
    RFFeedCacheNoteRequest(operation, request);
    // Another account, or incognito: the comments noted so far are forgotten now, before this request's
    // own answer is noted (not later on the main queue, which would drop that answer too).
    if (RFFeedCacheGeneration() != before) RFScreenRestoreForgetComments();
  }


  // Restore open community and post (and named feed screens) watches some answers, not just the feeds.
  BOOL restoreWatches = RFScreenRestoreWantsComments();
  // Keep feed position: the pages of Home's feeds are kept, and each feed's first page after iOS closed
  // the app starts where you were (FeedCache.m). Wraps the app's handler, so it sees each page as it's
  // finally handed over (filtered, so kept posts aren't filtered or counted twice).
  // (Not Home's extra page: it's kept as part of the first page it's added to.)
  if (RFFeedCacheEnabled() && RFFeedCacheKeepsOperation(operation) && ![NSURLProtocol propertyForKey:kRFTopUpRequest inRequest:request]) {
    void (^appHandler)(NSData *, NSURLResponse *, NSError *) = completionHandler;
    unsigned generation = RFFeedCacheGeneration(); // as it's asked for, with these filters and this account
    completionHandler = ^(NSData *data, NSURLResponse *response, NSError *error) {
      if (RFIsOK(response, error)) {
        // Which screen it's for: Popular, or Latest from the side menu (both are Reddit's own feed screens).
        if (restoreWatches) RFScreenRestoreFeedPage(operation, request);
        data = RFFeedCachePageFrom(operation, request, data, generation) ?: data;
      }
      appHandler(data, response, error);
    };
  }
  // Restore open community and post: the comments of each post opened, to note where you were in them.
  if (restoreWatches && [operation isEqualToString:@"PostInfoByIdComments"]) {
    void (^appHandler)(NSData *, NSURLResponse *, NSError *) = completionHandler;
    // An answer asked for before another account, incognito or a filter change isn't noted.
    unsigned generation = RFFeedCacheGeneration(), commentsGeneration = RFScreenRestoreCommentsGeneration();
    completionHandler = ^(NSData *data, NSURLResponse *response, NSError *error) {
      if (RFIsOK(response, error) && RFFeedCacheGeneration() == generation)
        RFScreenRestoreCommentsPage(request, data, commentsGeneration);
      appHandler(data, response, error);
    };
  }
  // and each custom feed's request, to name the custom feed screen it's for,
  if (restoreWatches && ([operation isEqualToString:@"FetchMulti"] || [operation isEqualToString:@"MultiredditPostsSdui"]))
    RFScreenRestoreCustomFeedRequest(request);
  // and each search's results, to name a post opened from them in the full-screen viewer (only needed
  // when leaving, so read after the app has them).
  if (restoreWatches && [operation isEqualToString:@"SearchDynamic"]) {
    void (^appHandler)(NSData *, NSURLResponse *, NSError *) = completionHandler;
    unsigned searchGeneration = RFScreenRestoreSearchGeneration();
    unsigned long long searchOrder = RFScreenRestoreNextSearchOrder();
    completionHandler = ^(NSData *data, NSURLResponse *response, NSError *error) {
      appHandler(data, response, error);
      if (RFIsOK(response, error))
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
          RFScreenRestoreSearchPage(request, data, searchGeneration, searchOrder);
        });
    };
  }

  // Show removed posts and comments: what Reddit sent without its text gets it back from the archive
  // (ArchiveRestore.m) before the app sees it. Only waits when there's any, and not for long. The
  // details of posts on a feed too, which the app shows its cards with (so a deleted post put back on
  // a profile isn't dropped again), but not RedditFilter's own, which check what Reddit really says.
  // A post its author deleted is copied from a live post of its community, asked for the way the app
  // asks for posts.
  // Only when asked: a post's page waits for its "Show removed" button (ArchiveAsk.x), and the details of
  // posts on a feed use only what the archive has already sent.
  BOOL ownRequest = [NSURLProtocol propertyForKey:kRFOwnRequest inRequest:request] != nil;
  if (prefs.archiveRestore && [operation isEqualToString:@"PostInfoById"] && !ownRequest) RFRememberPostInfoRequest(request);
  if (prefs.archiveRestore && !ownRequest &&
      ([operation isEqualToString:@"PostInfoByIdComments"] || [operation isEqualToString:@"PostInfoById"] ||
       [operation isEqualToString:@"FeedPostDetailsByIds"])) {
    NSDictionary *commentVariables = RFArchiveRequestVariables(request);
    BOOL firstCommentsPage = ![commentVariables[@"after"] isKindOfClass:NSString.class] && ![commentVariables[@"cursor"] isKindOfClass:NSString.class];
    BOOL ask = prefs.archiveAsk, details = [operation isEqualToString:@"FeedPostDetailsByIds"];
    BOOL comments = [operation isEqualToString:@"PostInfoByIdComments"];
    NSString *postId = [commentVariables[@"id"] isKindOfClass:NSString.class] ? commentVariables[@"id"] : nil;
    // What the button says goes by what was asked for after its tap, not a request already on its way.
    BOOL afterTap = ask && !details && RFArchiveAskAllows(postId);
    NSURLSession *session = self;
    void (^appHandler)(NSData *, NSURLResponse *, NSError *) = completionHandler;
    completionHandler = ^(NSData *data, NSURLResponse *response, NSError *error) {
      NSArray *missing = RFIsOK(response, error) ? RFArchiveMissingNames(data) : nil;
      if (ask && details && missing.count) {
        NSData *known = RFArchiveRestoredPostPage(data, RFArchiveCachedCopies(missing), NO, nil, NO);
        if (known) known = RFFilteredResponseData(known, operation, prefs) ?: known;
        return appHandler(known ?: data, response, error);
      }
      BOOL asked = ask && !details && RFArchiveAskAllows(postId);
      if (ask && !asked) {
        RFArchiveAskNoteMissing(postId, missing);
        return appHandler(data, response, error);
      }
      if (afterTap && !missing.count) {
        if (RFIsOK(response, error)) RFArchiveAskFinished(postId, comments, YES, NO);
        // The app cancels a request to send another.
        else if (error.code != NSURLErrorCancelled) RFArchiveAskFailed(postId);
      }
      if (!missing.count) return appHandler(data, response, error);
      // Handed back on the queue the app expects it on.
      NSOperationQueue *queue = NSOperationQueue.currentQueue;
      // The archive's copies and, for a post its author deleted, whether it's shown whole (decided once
      // for its post and comments answers). Both give up on their own after a few seconds.
      NSDictionary *community = RFArchiveDeletedPostCommunity(data);
      NSString *deletedName = [missing containsObject:community[@"post"]] ? community[@"post"] : nil;
      dispatch_group_t group = dispatch_group_create();
      __block NSDictionary *found = nil, *deletedCopy = nil, *livePost = nil;
      // The deleted post is looked up by the shared decision, so not asked for twice.
      NSMutableArray *others = [missing mutableCopy];
      if (deletedName) [others removeObject:deletedName];
      if (others.count) {
        dispatch_group_enter(group);
        RFArchiveFetch(others, ^(NSDictionary *archived) {
          found = archived;
          dispatch_group_leave(group);
        });
      }
      if (deletedName) {
        dispatch_group_enter(group);
        RFArchiveDeletedPostDecision(session, request, data, deletedName, community, ^(NSDictionary *copy, NSDictionary *post) {
          deletedCopy = copy;
          livePost = post;
          dispatch_group_leave(group);
        });
      }
      dispatch_group_notify(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        if (deletedName) {
          // The deleted post's copy is the shared decision's, whatever this answer's own lookup found.
          NSMutableDictionary *all = [found mutableCopy] ?: [NSMutableDictionary dictionary];
          if (deletedCopy) all[deletedName] = deletedCopy;
          else [all removeObjectForKey:deletedName];
          found = all;
        }
        NSData *restored = RFArchiveRestoredPostPage(data, found, firstCommentsPage, livePost, [operation isEqualToString:@"PostInfoById"]);
        // Diagnostics: how many came back (what's still missing after doesn't count).
        if (restored && RFDiagnosticsEnabled()) {
          NSUInteger before = missing.count, after = RFArchiveMissingNames(restored).count;
          RFArchiveNote(RFArchiveEventRestored, before > after ? before - after : 0);
        }
        if (afterTap) {
          NSMutableSet *unanswered = [NSMutableSet setWithArray:missing];
          [unanswered minusSet:[NSSet setWithArray:found.allKeys ?: @[]]];
          [unanswered minusSet:RFArchiveWithoutCopy(missing)];
          RFArchiveAskFinished(postId, comments, !unanswered.count, restored != nil);
        }
        // What the archive doesn't have says so (after the count above, which it isn't part of).
        NSData *labelled = RFArchiveLabelled(restored ?: data, RFArchiveWithoutCopy(missing));
        if (labelled) restored = labelled;
        // What came back hasn't been through the filters (keywords, hidden scores and the rest).
        if (restored) restored = RFFilteredResponseData(restored, operation, prefs) ?: restored;
        void (^hand)(void) = ^{
          appHandler(restored ?: data, response, error);
        };
        if (queue) [queue addOperationWithBlock:hand];
        else hand();
      });
    };
  }

  // Profiles too: the Posts and Comments tabs of a profile Reddit hides are filled from the archive
  // (ArchiveProfiles.m), and deleted posts and comments are put back on other profiles. The later pages of a hidden
  // profile carry RedditFilter's own cursor, so they're always answered here and never reach Reddit,
  // even after the switch is turned off (the list just ends). So do the pages after the last one of
  // other profiles, of deleted items the archive has more of than one search gives.
  BOOL profileTab = [operation isEqualToString:@"ProfileFeedSdui"] || [operation isEqualToString:@"UserComments"];
  NSDictionary *profileVariables = profileTab ? RFArchiveRequestVariables(request) : nil;
  id afterValue = profileVariables[@"after"];
  NSString *profileAfter = [afterValue isKindOfClass:NSString.class] && [afterValue length] ? afterValue : nil;
  double archiveBefore = RFArchiveCursorTime(profileAfter);
  if (profileTab && (prefs.archiveProfiles || archiveBefore > 0 || RFArchiveRecoverCursorTime(profileAfter) > 0)) {
    RFDrawArchiveCommunityIcon();
    BOOL posts = [operation isEqualToString:@"ProfileFeedSdui"];
    id usernameValue = profileVariables[posts ? @"username" : @"name"];
    NSString *username = [usernameValue isKindOfClass:NSString.class] ? usernameValue : nil;
    NSString *account = RFFeedAccount(request);
    BOOL archiveOn = prefs.archiveProfiles, hideNSFW = prefs.nsfw;
    RFPrefs pagePrefs = prefs;
    void (^appHandler)(NSData *, NSURLResponse *, NSError *) = completionHandler;
    // A page RedditFilter made, through the same filters as Reddit's (keywords, scores and the rest).
    NSData *(^filtered)(NSData *) = ^NSData *(NSData *page) {
      return page ? (RFFilteredResponseData(page, operation, pagePrefs) ?: page) : nil;
    };
    // Hands over a page of the archive's items: after Reddit's answer (its banner) on the first page.
    void (^answer)(NSData *, NSURLResponse *) = ^(NSData *redditAnswer, NSURLResponse *response) {
      NSOperationQueue *queue = NSOperationQueue.currentQueue;
      void (^finish)(NSData *, NSError *) = ^(NSData *page, NSError *failure) {
        void (^hand)(void) = ^{
          appHandler(failure ? nil : page, failure ? nil : response, failure);
        };
        if (queue) [queue addOperationWithBlock:hand];
        else hand();
      };
      if (!archiveOn) // turned off while the list was open: it ends here
        return finish(posts ? RFArchiveProfilePostsAnswer(nil, @[], NO, nil) : RFArchiveUserCommentsAnswer(@[], @{}, nil), nil);
      static const NSUInteger pageSize = 25;
      RFArchiveFetchUserPage(posts ? @"posts" : @"comments", username, 0, archiveBefore, pageSize, ^(NSArray *items) {
        if (!items) {
          // The archive couldn't be asked: the first page is Reddit's own, and a later one fails, so the
          // app can try it again.
          if (archiveBefore > 0) return finish(nil, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil]);
          return finish(redditAnswer, nil);
        }
        NSString *next = items.count >= pageSize ? RFArchiveCursor(RFArchiveOldestTime(items)) : nil;
        if (posts) return finish(filtered(RFArchiveProfilePostsAnswer(archiveBefore > 0 ? nil : redditAnswer, items, hideNSFW, next)), nil);
        // The titles of the posts the comments are on, which the archive keeps with the posts.
        NSMutableOrderedSet *links = [NSMutableOrderedSet orderedSet];
        for (NSDictionary *comment in items)
          if ([comment isKindOfClass:NSDictionary.class] && [comment[@"link_id"] isKindOfClass:NSString.class]) [links addObject:comment[@"link_id"]];
        if (!links.count) return finish(filtered(RFArchiveUserCommentsAnswer(items, @{}, next)), nil);
        RFArchiveFetch(links.array, ^(NSDictionary *found) {
          NSMutableDictionary *titles = [NSMutableDictionary dictionary];
          for (NSString *link in found)
            if ([found[link] isKindOfClass:NSDictionary.class] && [found[link][@"title"] isKindOfClass:NSString.class])
              titles[link] = found[link][@"title"];
          finish(filtered(RFArchiveUserCommentsAnswer(items, titles, next)), nil);
        });
      });
    };
    if (archiveBefore > 0) {
      NSHTTPURLResponse *ok = [[NSHTTPURLResponse alloc] initWithURL:request.URL
                                                          statusCode:200
                                                         HTTPVersion:@"HTTP/1.1"
                                                        headerFields:@{@"Content-Type" : @"application/json"}];
      return %orig([NSURLRequest requestWithURL:[NSURL URLWithString:@"data:application/json,%7B%7D"]],
                   ^(NSData *data, NSURLResponse *_, NSError *error) {
                     if (error) return appHandler(nil, nil, error); // cancelled: nothing is asked
                     answer(nil, ok);
                   });
    }
    NSURLSession *session = self;
    // Of the archive's items (candidates of them, as names), the ones Reddit says are gone, as a page of
    // the tab's own with nextCursor, through the filters (Reddit's page has been already). Comments are
    // asked about with LiveCommentsByIds, and the titles of the posts they're on come from the archive,
    // only for those. page is nil when none are gone; asked is NO when there was nothing to ask, or no
    // way to; failed when Reddit couldn't be asked. Nothing more is asked once stopped says so (the page
    // has gone to the app without waiting).
    void (^goneItems)(NSArray *, NSArray *, NSString *, BOOL (^)(void), void (^)(NSData *, BOOL, BOOL)) =
        ^(NSArray *archived, NSArray *candidates, NSString *next, BOOL (^stopped)(void), void (^done)(NSData *page, BOOL asked, BOOL failed)) {
          NSURLRequest *lookup = posts ? RFPostDetailsRequestForIds(request, candidates) : RFArchiveCommentsByIdsRequest(request, candidates);
          if (!lookup) return done(nil, NO, NO);
          [[session dataTaskWithRequest:RFOwnRequest(lookup)
                      completionHandler:^(NSData *lookupData, NSURLResponse *lookupResponse, NSError *lookupError) {
                        BOOL answered = RFIsOK(lookupResponse, lookupError);
                        // An answer without the list (such as Reddit no longer knowing the request) says nothing.
                        id lookupJSON = answered && lookupData.length ? [NSJSONSerialization JSONObjectWithData:lookupData options:0 error:NULL] : nil;
                        id list = [lookupJSON isKindOfClass:NSDictionary.class] && [lookupJSON[@"data"] isKindOfClass:NSDictionary.class]
                                      ? lookupJSON[@"data"][posts ? @"postsInfoByIds" : @"commentsByIds"]
                                      : nil;
                        BOOL ok = answered && [list isKindOfClass:NSArray.class];
                        RFArchiveNote(!answered ? (posts ? RFArchiveEventPostsFailed : RFArchiveEventCommentsFailed)
                                      : !ok     ? (posts ? RFArchiveEventPostsUnknown : RFArchiveEventCommentsUnknown)
                                                : (posts ? RFArchiveEventPostsFound : RFArchiveEventCommentsFound),
                                      1);
                        NSSet *gone = !ok    ? nil
                                      : posts ? RFArchiveGonePosts(lookupData, candidates, archived)
                                              : RFArchiveGoneComments(lookupData, candidates, archived);
                        NSMutableArray *recovered = [NSMutableArray array];
                        NSMutableOrderedSet *links = [NSMutableOrderedSet orderedSet];
                        for (NSDictionary *item in archived) {
                          if (![item isKindOfClass:NSDictionary.class] || ![item[@"id"] isKindOfClass:NSString.class] ||
                              ![gone containsObject:[(posts ? @"t3_" : @"t1_") stringByAppendingString:item[@"id"]]])
                            continue;
                          [recovered addObject:item];
                          if (!posts && [item[@"link_id"] isKindOfClass:NSString.class]) [links addObject:item[@"link_id"]];
                        }
                        if (!recovered.count) return done(nil, YES, !ok);
                        if (stopped && stopped()) return;
                        RFArchiveNote(RFArchiveEventRestored, recovered.count);
                        if (posts) return done(filtered(RFArchiveProfilePostsAnswer(nil, recovered, hideNSFW, next)), YES, NO);
                        void (^insert)(NSDictionary *) = ^(NSDictionary *titles) {
                          done(filtered(RFArchiveUserCommentsAnswer(recovered, titles ?: @{}, next)), YES, NO);
                        };
                        if (!links.count) return insert(nil);
                        RFArchiveFetch(links.array, ^(NSDictionary *found) {
                          NSMutableDictionary *titles = [NSMutableDictionary dictionary];
                          for (NSString *link in found)
                            if ([found[link] isKindOfClass:NSDictionary.class] && [found[link][@"title"] isKindOfClass:NSString.class])
                              titles[link] = found[link][@"title"];
                          insert(titles);
                        });
                      }] resume];
        };
    // How many posts or comments a page of the tab has.
    NSUInteger (^pageCount)(NSData *) = ^NSUInteger(NSData *page) {
      return posts ? [RFArchiveProfilePageSpan(page)[@"posts"] count] : [RFArchiveCommentsPageSpan(page)[@"comments"] count];
    };
    static const NSUInteger kRFArchiveBatch = 100;
    // Deleted and removed posts and comments on a profile that isn't hidden: Reddit leaves them out. The
    // archive's items from the span of time the page covers (from where the last page ended, and on the
    // last page everything older) that aren't on it are looked up on Reddit, and the ones it says are
    // gone are put back. Only for the newest-first order, the only one the archive has.
    void (^recoverDeleted)(NSData *, NSURLResponse *) = ^(NSData *data, NSURLResponse *response) {
      NSString *kind = posts ? @"posts" : @"comments";
      NSDictionary *span = posts ? RFArchiveProfilePageSpan(data) : RFArchiveCommentsPageSpan(data);
      if (!span) return appHandler(data, response, nil);
      NSOperationQueue *queue = NSOperationQueue.currentQueue;
      NSObject *lock = [NSObject new];
      __block BOOL delivered = NO;
      void (^deliver)(NSData *) = ^(NSData *page) {
        @synchronized(lock) {
          if (delivered) return;
          delivered = YES;
        }
        void (^hand)(void) = ^{
          appHandler(page ?: data, response, nil);
        };
        if (queue) [queue addOperationWithBlock:hand];
        else hand();
      };
      BOOL (^shown)(void) = ^BOOL {
        @synchronized(lock) {
          return delivered;
        }
      };
      // Not worth holding the page up for long.
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRFExtraStepsDeadline * NSEC_PER_SEC)),
                     dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                       deliver(nil);
                     });
      BOOL more = [span[@"hasNextPage"] boolValue];
      double oldest = more ? [span[@"oldest"] doubleValue] : 0;
      // The first page goes up to now, so items newer than its newest that are gone count too. Items from
      // the moment the last page ended at went on that page, so not on this one too.
      double boundary = profileAfter ? RFArchivePageBoundary(kind, username, account, profileAfter) : 0;
      double newest = profileAfter ? (boundary > 0 ? nextafter(boundary, 0) : [span[@"newest"] doubleValue]) : 0;
      // A later page that's empty and has no known start isn't worth a search of everything.
      if (profileAfter && newest == 0) return deliver(nil);
      NSString *redditNext = posts ? RFArchiveNextCursor(data) : span[@"endCursor"];
      RFArchiveNotePageBoundary(kind, username, account, redditNext, [span[@"oldest"] doubleValue]);
      RFArchiveFetchUserPage(kind, username, oldest > 0 ? oldest - 1 : 0, newest > 0 ? newest + 1 : 0, kRFArchiveBatch, ^(NSArray *archived) {
        if (shown()) return; // too late: not worth asking Reddit
        // When the archive has more items from the page's span of time than one search gives (on the last
        // page, everything older), pages of RedditFilter's own go on with them, and then (but for the last
        // page) on to Reddit's next page.
        BOOL reachesBack = archived.count >= kRFArchiveBatch && (!more || RFArchiveOldestTime(archived) > oldest);
        NSString *next = reachesBack && (!more || redditNext.length) ? RFArchiveRecoverCursorFor(archived) : nil;
        NSArray *missing = posts ? RFArchiveMissingProfilePosts(archived, span[@"posts"], oldest, newest)
                                 : RFArchiveMissingProfileComments(archived, span[@"comments"], oldest, newest);
        goneItems(archived, missing, nil, shown, ^(NSData *recovered, BOOL asked, BOOL failed) {
          if (shown()) return;
          if (failed) return deliver(nil);
          NSData *page = !recovered ? nil : posts ? RFArchiveProfileWithRecovered(data, recovered) : RFArchiveCommentsWithRecovered(data, recovered);
          if (!next) return deliver(page);
          // The page's own items older than where the search ended go on the pages after it.
          NSDictionary *cut = RFArchiveCutPage(page ?: data, RFArchiveOldestTime(archived));
          RFArchiveHoldEdges(kind, username, account, next, cut[@"held"]);
          if (more) RFArchiveNoteResume(kind, username, account, next, oldest, redditNext);
          deliver(RFArchiveWithNextCursor(cut[@"page"], next));
        });
      });
    };
    // The pages of RedditFilter's own (RFArchiveRecoverCursor), which never reach Reddit: the archive's
    // older items a search at a time, and of each only the ones Reddit says are gone. Within a page's span
    // of time, they end by handing over to Reddit's next page; after the last page, the list ends. A
    // search that finds none goes on to the next, up to a few, and then they end anyway: after an empty
    // page the app just asks for the next, so a long run of live items (such as past where Reddit's list
    // stops) would go on asking.
    double recoverBefore = RFArchiveRecoverCursorTime(profileAfter);
    if (recoverBefore > 0) {
      NSHTTPURLResponse *ok = [[NSHTTPURLResponse alloc] initWithURL:request.URL
                                                          statusCode:200
                                                         HTTPVersion:@"HTTP/1.1"
                                                        headerFields:@{@"Content-Type" : @"application/json"}];
      return %orig([NSURLRequest requestWithURL:[NSURL URLWithString:@"data:application/json,%7B%7D"]],
                   ^(NSData *_, NSURLResponse *__, NSError *error) {
                     if (error) return appHandler(nil, nil, error); // cancelled: nothing is asked
                     NSOperationQueue *queue = NSOperationQueue.currentQueue;
                     // A failure lets the app try the page again.
                     void (^finish)(NSData *, BOOL) = ^(NSData *page, BOOL failed) {
                       NSData *end = posts ? RFArchiveProfilePostsAnswer(nil, @[], NO, nil) : RFArchiveUserCommentsAnswer(@[], @{}, nil);
                       void (^hand)(void) = ^{
                         if (failed) appHandler(nil, nil, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil]);
                         else appHandler(page ?: end, ok, nil);
                       };
                       if (queue) [queue addOperationWithBlock:hand];
                       else hand();
                     };
                     // Reddit's own items held back from its last page: the list never ends without them.
                     NSString *kind = posts ? @"posts" : @"comments";
                     NSArray *held = RFArchiveHeldEdges(kind, username, account, profileAfter);
                     // Within a page's span: where it starts, and Reddit's cursor for the page after it.
                     NSDictionary *resume = RFArchiveResume(kind, username, account, profileAfter);
                     double floor = [resume[@"floor"] doubleValue];
                     NSString *redditNext = resume[@"cursor"];
                     void (^end)(void) = ^{
                       NSData *last = posts ? RFArchiveProfilePostsAnswer(nil, @[], NO, redditNext) : RFArchiveUserCommentsAnswer(@[], @{}, redditNext);
                       finish(RFArchiveWithEdges(last, held) ?: last, NO);
                     };
                     void (^fail)(void) = ^{
                       if (held.count) end(); // rather than keep Reddit's own waiting on the archive
                       else finish(nil, YES);
                     };
                     if (!archiveOn) return end(); // turned off while the list was open: it ends here
                     static const NSUInteger kRFRecoverSearches = 4;
                     // Handed itself (as me) to go on to the next search.
                     // With items already seen from the second the last search ended at, that second is searched
                     // again without them.
                     void (^search)(id, double, NSSet *, NSUInteger) = ^(id me, double before, NSSet *seen, NSUInteger searches) {
                       RFArchiveFetchUserPage(kind, username, floor > 0 ? floor - 1 : 0, seen.count ? before + 1 : before, kRFArchiveBatch,
                                              ^(NSArray *found) {
                         if (!found) return fail();
                         void (^again)(id, double, NSSet *, NSUInteger) = me;
                         NSArray *archived = RFArchiveUnseen(found, seen);
                         BOOL full = found.count >= kRFArchiveBatch;
                         // A whole search of that second and all seen: on past it.
                         if (!archived.count && full) return searches + 1 < kRFRecoverSearches ? again(me, before, nil, searches + 1) : end();
                         double oldest = RFArchiveOldestTime(archived);
                         NSString *next = full ? RFArchiveRecoverCursorFor(archived) : nil;
                         // Nothing from before the span: that's the next Reddit page's.
                         NSArray *candidates = posts ? RFArchiveMissingProfilePosts(archived, [NSSet set], floor, 0)
                                                     : RFArchiveMissingProfileComments(archived, [NSSet set], floor, 0);
                         NSString *pageNext = next ?: redditNext;
                         goneItems(archived, candidates, pageNext, nil, ^(NSData *page, BOOL asked, BOOL failed) {
                           if (failed) return fail();
                           // The held items from this search's span of time go on this page too.
                           NSDictionary *due = RFArchiveDueEdges(held, next ? oldest : 0);
                           if ((page && pageCount(page)) || [due[@"due"] count]) {
                             NSData *base = page ?: (posts ? RFArchiveProfilePostsAnswer(nil, @[], NO, pageNext) : RFArchiveUserCommentsAnswer(@[], @{}, pageNext));
                             RFArchiveHoldEdges(kind, username, account, next, due[@"rest"]);
                             if (resume && next) RFArchiveNoteResume(kind, username, account, next, floor, redditNext);
                             return finish(RFArchiveWithEdges(base, due[@"due"]) ?: base, NO);
                           }
                           if (next && (asked || !candidates.count) && searches + 1 < kRFRecoverSearches)
                             return again(me, oldest, RFArchiveRecoverCursorSeen(next), searches + 1);
                           end();
                         });
                       });
                     };
                     search(search, recoverBefore, RFArchiveRecoverCursorSeen(profileAfter), 0);
                   });
    }
    completionHandler = ^(NSData *data, NSURLResponse *response, NSError *error) {
      if (!RFIsOK(response, error)) return appHandler(data, response, error);
      BOOL hidden;
      if (posts) {
        hidden = RFArchiveProfileIsHidden(data);
        // Remembered either way: a profile that's public again stops filling its Comments tab.
        if (!profileAfter) RFArchiveNoteProfile(username, account, hidden);
      } else {
        hidden = !profileAfter && RFArchiveIsHiddenProfile(username, account) && RFArchiveUserCommentsIsEmpty(data);
      }
      if (!hidden && [profileVariables[@"sort"] isEqual:@"NEW"]) return recoverDeleted(data, response);
      if (!hidden) return appHandler(data, response, error);
      answer(data, response);
    };
  }

  // Favourites for followed users (ProfileFavourites.h): Reddit turns down the star for every profile, so
  // the change goes through /api/favorite instead, and the app is told it worked.
  if (completionHandler && !ownRequest && [operation isEqualToString:@"CommunityDrawerItemsV2"]) {
    void (^appHandler)(NSData *, NSURLResponse *, NSError *) = completionHandler;
    completionHandler = ^(NSData *data, NSURLResponse *response, NSError *error) {
      if (RFIsOK(response, error)) RFProfileFavouritesNoteDrawer(data);
      appHandler(data, response, error);
    };
  }
  if (completionHandler && !ownRequest && [operation isEqualToString:@"UpdateSubredditFavoriteState"]) {
    void (^appHandler)(NSData *, NSURLResponse *, NSError *) = completionHandler;
    NSURLSession *session = self;
    NSURLRequest *favouriteRequest = request;
    completionHandler = ^(NSData *data, NSURLResponse *response, NSError *error) {
      NSURLRequest *favourite = RFIsOK(response, error) ? RFProfileFavouriteRequest(favouriteRequest, data) : nil;
      if (!favourite) return appHandler(data, response, error);
      [[session dataTaskWithRequest:RFOwnRequest(favourite)
                  completionHandler:^(NSData *favouriteData, NSURLResponse *favouriteResponse, NSError *favouriteError) {
                    BOOL done = RFIsOK(favouriteResponse, favouriteError) && RFProfileFavouriteSucceeded(favouriteData);
                    appHandler(done ? RFProfileFavouriteAnswer(data) : data, response, error);
                  }] resume];
    };
  }

  // Swipe posts: which posts are saved, so a right swipe can say "Unsave" (read after the app has the answer).
  BOOL isPostDetails = [operation isEqualToString:@"FeedPostDetailsByIds"];
  if (completionHandler && (isPostDetails || [operation isEqualToString:@"UpdatePostSaveState"]) && RFFeedSwipeEnabled()) {
    void (^appHandler)(NSData *, NSURLResponse *, NSError *) = completionHandler;
    unsigned long long order = RFSavedPostsNoteRequest(request);
    completionHandler = ^(NSData *data, NSURLResponse *response, NSError *error) {
      appHandler(data, response, error);
      if (!RFIsOK(response, error)) return;
      if (isPostDetails)
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
          RFSavedPostsNoteDetails(request, data, order);
        });
      else
        RFSavedPostsNoteChange(request, data);
    };
  }

  if (!completionHandler || !RFPrefsAnyEnabled(prefs) || !RFIsAPIHost(host)) return %orig(request, completionHandler);

  if ([operation isEqualToString:@"FeedPostDetailsByIds"]) RFRememberPostDetailsRequest(request);

  NSURLSession *session = self;
  // As this was asked for: Home's extra page is only fetched (and added) for the same account.
  unsigned askedGeneration = RFFeedCacheGeneration();
  void (^filteringHandler)(NSData *, NSURLResponse *, NSError *) =
      ^(NSData *data, NSURLResponse *response, NSError *error) {
        if (!error && data.length) {
          NSData *filtered = RFFilteredResponseData(data, operation, prefs);
          if (filtered) data = filtered;
        }
        if (error) return completionHandler(data, response, error);

        // The extra steps below are optional, so the page never waits long for them: once the
        // deadline passes it's shown as far as it got, and whatever finishes later is dropped.
        NSObject *lock = [NSObject new];
        __block NSData *latest = data; // the page as far as it's got
        __block BOOL delivered = NO, deadlineSet = NO;
        // Handed over on NSURLSession's delegate operation queue, whichever step finished last.
        NSOperationQueue *queue = session.delegateQueue;
        void (^deliver)(NSData *) = ^(NSData *page) {
          @synchronized(lock) {
            if (delivered) return;
            delivered = YES;
          }
          void (^hand)(void) = ^{
            completionHandler(page, response, nil);
          };
          if (queue) [queue addOperationWithBlock:hand];
          else hand();
        };
        void (^progress)(NSData *) = ^(NSData *page) {
          @synchronized(lock) {
            latest = page;
            if (deadlineSet) return;
            deadlineSet = YES;
          }
          dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRFExtraStepsDeadline * NSEC_PER_SEC)),
                         dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                           NSData *page;
                           @synchronized(lock) {
                             page = latest;
                           }
                           deliver(page);
                         });
        };

        // A first Home page that's mostly hidden posts can be too short to scroll, and the app only
        // loads more when you scroll. Fetch the next page now and hand both over together.
        void (^topUpAndFinish)(NSData *) = ^(NSData *firstPage) {
          @synchronized(lock) {
            if (delivered) return; // the deadline already handed the page over
          }
          NSMutableURLRequest *topUp = RFFeedCacheGeneration() == askedGeneration
                                           ? [RFFeedTopUpRequest(request, firstPage) mutableCopy]
                                           : nil; // another account or incognito since: not with this one's token
          if (!topUp) return deliver(firstPage);
          [NSURLProtocol setProperty:@YES forKey:kRFTopUpRequest inRequest:topUp];
          progress(firstPage);
          // Goes through this hook too, so the extra page is filtered as well.
          [[session dataTaskWithRequest:topUp
                      completionHandler:^(NSData *nextData, NSURLResponse *nextResponse, NSError *nextError) {
                        NSData *merged = RFIsOK(nextResponse, nextError) && RFFeedCacheGeneration() == askedGeneration
                                             ? RFMergedFeedPages(firstPage, nextData)
                                             : nil;
                        deliver(merged ?: firstPage);
                      }] resume];
        };

        // Feed cards only have the start of each post, so fetch the full posts and check those too
        // before the page is shown. Reddit's copies of RedGIFs videos have no sound, so swap in
        // RedGIFs' own files (skipped for RedditFilter's own full-text checks, which never play
        // anything). The two are fetched side by side, so slow RedGIFs lookups can't use up the
        // keyword check's time, then applied to the page together.
        NSURLRequest *details = RFPostDetailsRequest(request, data, prefs);
        NSArray *redgifs = prefs.redgifsDirect && ![NSURLProtocol propertyForKey:kRFOwnRequest inRequest:request]
                               ? RFRedgifsIds(data)
                               : nil;
        BOOL hd = prefs.redgifsHD && (!prefs.redgifsHDWiFiOnly || RFRedgifsOnWiFi());
        if (!details && !redgifs) return topUpAndFinish(data);
        NSData *page = data;
        __block NSData *detailsData = nil;
        __block NSDictionary *videoURLs = nil;
        __block NSData *checkedPage = nil; // the page with the full-text check applied, done once
        // The page with whatever has come back so far. Call with lock held (it's reentrant, so
        // progress can be called under it too, which keeps the latest page from going backwards).
        NSData *(^pageSoFar)(void) = ^NSData *{
          NSData *result = page;
          if (detailsData) {
            if (!checkedPage) checkedPage = RFFeedHidingFullTextMatches(page, detailsData, prefs) ?: page;
            result = checkedPage;
          }
          if (videoURLs.count) result = RFRedgifsResponse(result, videoURLs) ?: result;
          return result;
        };
        dispatch_group_t group = dispatch_group_create();
        progress(page);
        if (details) {
          dispatch_group_enter(group);
          [[session dataTaskWithRequest:RFOwnRequest(details)
                      completionHandler:^(NSData *fetched, NSURLResponse *detailsResponse, NSError *detailsError) {
                        @synchronized(lock) {
                          // Too late once the page has been handed over: nothing more to work out.
                          if (!delivered) {
                            if (RFIsOK(detailsResponse, detailsError)) detailsData = fetched;
                            progress(pageSoFar());
                          }
                        }
                        dispatch_group_leave(group);
                      }] resume];
        }
        if (redgifs) {
          dispatch_group_enter(group);
          RFFetchRedgifsVideos(redgifs, hd, ^(NSDictionary *found) {
            @synchronized(lock) {
              if (!delivered) {
                videoURLs = found;
                progress(pageSoFar());
              }
            }
            dispatch_group_leave(group);
          });
        }
        dispatch_group_notify(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
          NSData *updated;
          @synchronized(lock) {
            updated = latest;
          }
          topUpAndFinish(updated);
        });
      };
  return %orig(request, filteringHandler);
}
%end

#pragma mark - Cached experiments

// Reddit keeps each account's experiments in <group container>/Library/Application Support/<account>/
// ExperimentVariants and applies them at launch, before it fetches fresh ones.
static NSArray<NSString *> *RFExperimentCachePaths(void) {
  NSMutableArray<NSString *> *paths = [NSMutableArray array];
  NSFileManager *fm = NSFileManager.defaultManager;
  NSString *group = @"group.com.reddit.Reddit";
  NSMutableOrderedSet<NSString *> *containers = [NSMutableOrderedSet orderedSet];
  NSString *shared = [fm containerURLForSecurityApplicationGroupIdentifier:group].path;
  if (shared) [containers addObject:shared];
  // Sideloaded: RedditSideloadFix moves the group container here, and may load after this tweak.
  [containers addObject:[NSHomeDirectory() stringByAppendingPathComponent:
                                               [@"Documents/FakeGroupContainers" stringByAppendingPathComponent:group]]];
  for (NSString *container in containers) {
    NSString *support = [container stringByAppendingPathComponent:@"Library/Application Support"];
    for (NSString *account in [fm contentsOfDirectoryAtPath:support error:nil])
      [paths addObject:[[support stringByAppendingPathComponent:account] stringByAppendingPathComponent:@"ExperimentVariants"]];
  }
  return paths;
}

// Cleaned here so the experiments RedditFilter removes (ad-leaking ones, the vertical media viewer) are
// gone from the first launch, not just the one after. Returns YES if any were removed (an app that has
// already read them keeps using them until it's reopened).
BOOL RFCleanCachedExperiments(void) {
  os_unfair_lock_lock(&globalPrefsLock);
  RFPrefs prefs = globalPrefs;
  os_unfair_lock_unlock(&globalPrefsLock);
  BOOL removed = NO;
  for (NSString *path in RFExperimentCachePaths()) {
    NSData *cleaned = RFCachedExperimentsForPrefs([NSData dataWithContentsOfFile:path], prefs);
    if (cleaned && [cleaned writeToFile:path options:NSDataWritingAtomic error:nil]) removed = YES;
  }
  return removed;
}

// YES when Reddit's cached experiments say this device's accounts already have the classic viewer: at
// least one cache was read and none puts its account in the vertical one. Only meaningful with Classic
// comment viewer off, as that removes the experiment from the cache.
BOOL RFAccountsHaveClassicViewer(void) {
  BOOL read = NO;
  for (NSString *path in RFExperimentCachePaths()) {
    int viewer = RFCachedVerticalViewer([NSData dataWithContentsOfFile:path]);
    if (viewer == 1) return NO;
    if (viewer == 0) read = YES;
  }
  return read;
}

#pragma mark - Games tab

// Reddit keeps each account's answer to GamesTabEligibility in its settings (AccountSettings-<name>) for a
// day, and builds the tab bar from it before asking again. Hiding sets a saved "eligible" to no, so the tab
// goes at this launch. Showing it again (once it was hidden here) forgets the saved answers, so the app
// asks the server.
static void RFApplyGamesTabSwitch(BOOL hide) {
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  if (!hide && ![defaults boolForKey:kRFGamesTabHiddenKey]) return;
  // CFBundle's ID, not NSBundle's: a re-signed app saves under its new ID, but NSBundle tells code in the
  // app the original one (RedditSideloadFix).
  NSString *domain = (__bridge NSString *)CFBundleGetIdentifier(CFBundleGetMainBundle());
  NSDictionary *all = domain ? [defaults persistentDomainForName:domain] : nil;
  for (NSString *key in all) {
    if (![key isKindOfClass:NSString.class] || ![key hasPrefix:@"AccountSettings-"] ||
        ![all[key] isKindOfClass:NSDictionary.class])
      continue;
    NSMutableDictionary *settings = [all[key] mutableCopy];
    if (hide) {
      id cached = settings[@"gamesTabGQLEligibilityCachedValueKey2"];
      if (![cached isKindOfClass:NSNumber.class] || ![cached boolValue]) continue;
      settings[@"gamesTabGQLEligibilityCachedValueKey2"] = @NO;
    } else {
      if (!settings[@"gamesTabGQLEligibilityFetchedAtKey2"] && !settings[@"gamesTabGQLEligibilityCachedValueKey2"]) continue;
      [settings removeObjectsForKeys:@[ @"gamesTabGQLEligibilityFetchedAtKey2", @"gamesTabGQLEligibilityCachedValueKey2" ]];
    }
    [defaults setObject:settings forKey:key];
  }
  if (hide) [defaults setBool:YES forKey:kRFGamesTabHiddenKey];
  else [defaults removeObjectForKey:kRFGamesTabHiddenKey];
}

#pragma mark - Banana Counter

// Reddit's Banana Counter is a Live Activity that counts the posts you view, shown on the Lock Screen and in
// the Dynamic Island. Reddit turns it on from its own settings (bananaCounterEnabled in AccountSettings-<name>)
// and checks it only through this getter, together with the system Live Activities switch. Answering no stops
// a new one starting, but Reddit only ends one already showing when its own switch is turned off, so that is
// turned off too, once.
@interface NSObject (RFBananaCounter)
- (void)setIsBananaCounterOn:(BOOL)on;
@end

%group BananaCounter

%hook AccountSettings
- (BOOL)isBananaCounterOn {
  BOOL on = %orig;
  if (!on || !globalPrefs.bananaCounter) return on;
  static BOOL turningOff;
  if (!turningOff && [self respondsToSelector:@selector(setIsBananaCounterOn:)]) {
    turningOff = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
      [self setIsBananaCounterOn:NO];
      turningOff = NO;
    });
  }
  return NO;
}
%end

%end

#pragma mark - Communities tab

// Reddit puts a Communities tab in the tab bar for accounts it doesn't give Reddit Answers (in neither the
// answers_geo_allow_list nor the answers_locale_allow_list experiment). Taken out here as the tab bar gets
// its view controllers. Reddit finds its tabs by view controller, not position, so switching to Inbox or You
// and their badges still line up.
static NSString *const kRFCommunitiesTabIdentifier = @"reddit_tab_bar__browse_button";

static NSArray *RFTabsWithoutCommunities(NSArray *controllers) {
  if (!globalPrefs.communitiesTab) return controllers;
  NSIndexSet *found = [controllers indexesOfObjectsPassingTest:^BOOL(id controller, NSUInteger index, BOOL *stop) {
    return [controller isKindOfClass:UIViewController.class] &&
           [((UIViewController *)controller).tabBarItem.accessibilityIdentifier isEqualToString:kRFCommunitiesTabIdentifier];
  }];
  if (!found.count || found.count == controllers.count) return controllers;
  NSMutableArray *kept = [controllers mutableCopy];
  [kept removeObjectsAtIndexes:found];
  return kept;
}

%group CommunitiesTab

%hook MainTabBarController
- (void)setViewControllers:(NSArray *)controllers {
  %orig(RFTabsWithoutCommunities(controllers));
}
- (void)setViewControllers:(NSArray *)controllers animated:(BOOL)animated {
  %orig(RFTabsWithoutCommunities(controllers), animated);
}
%end

%end

#pragma mark - Swift model and UI hooks

%group SwiftClasses

%hook Post
- (NSArray *)awardingTotals {
  return globalPrefs.awards ? nil : %orig;
}
- (NSUInteger)totalAwardsReceived {
  return globalPrefs.awards ? 0 : %orig;
}
- (BOOL)canAward {
  return globalPrefs.awards ? NO : %orig;
}
- (BOOL)isScoreHidden {
  return globalPrefs.scores ? YES : %orig;
}
%end

%hook Comment
- (NSArray *)awardingTotals {
  return globalPrefs.awards ? nil : %orig;
}
- (NSUInteger)totalAwardsReceived {
  return globalPrefs.awards ? 0 : %orig;
}
- (BOOL)canAward {
  return globalPrefs.awards ? NO : %orig;
}
- (BOOL)isScoreHidden {
  return globalPrefs.scores ? YES : %orig;
}
- (BOOL)shouldAutoCollapse {
  if (!globalPrefs.automod || ![self respondsToSelector:@selector(authorPk)]) return %orig;
  id author = ((Comment *)self).authorPk;
  return [author isKindOfClass:NSString.class] && [author isEqualToString:@"t2_6l4z3"] ? YES : %orig;
}
%end


%end

// Diagnostics hears how "Show removed" and "Profiles too" asked the archive.
static void RFArchiveObserve(RFArchiveEvent event, NSUInteger count) {
  if (RFDiagnosticsEnabled()) [[RFSchemaDebug shared] recordArchiveEvent:event count:count];
}

%ctor {
  RFArchiveSetObserver(RFArchiveObserve);
  [NSUserDefaults.standardUserDefaults registerDefaults:@{
    kRedditFilterPromoted : @YES,
    kRedditFilterRecommended : @NO,
    kRedditFilterNSFW : @NO,
    kRedditFilterAwards : @NO,
    kRedditFilterScores : @NO,
    kRedditFilterAutoCollapseAutoMod : @NO,
    kRedditFilterCollapsePinned : @NO,
    kRedditFilterSwipeToCollapse : @NO,
    kRedditFilterSwipeCollapseHaptics : @YES,
    kRedditFilterTapToCollapse : @NO,
    kRedditFilterSwipeLeftToCollapse : @YES,
    kRedditFilterSwipeRightToCollapse : @NO,
    kRedditFilterSwipePosts : @NO,
    kRedditFilterVideosForYou : @NO,
    kRedditFilterExtraCards : @NO,
    kRedditFilterRefreshPill : @NO,
    kRedditFilterStartOnFollowing : @NO,
    kRedditFilterFollowingSort : @NO,
    kRedditFilterKeywordComments : @NO,
    kRedditFilterKeywordCommentReplies : @YES,
    kRedditFilterRedgifsDirect : @NO,
    kRedditFilterRedgifsHD : @NO,
    kRedditFilterRedgifsHDWiFiOnly : @YES,
    kRedditFilterRedgifsStats : @NO,
    kRedditFilterColoredComments : @NO,
    kRedditFilterColoredCommentsApollo : @NO,
    kRedditFilterHideLinkPanel : @NO,
    kRedditFilterKeepFeedPosition : @NO,
    kRedditFilterRestoreScreens : @NO,
    kRedditFilterRestoreAfterSwipe : @NO,
    kRedditFilterRestoreHours : @12,
    kRedditFilterSafariLinks : @NO,
    kRedditFilterCheckUpdates : @YES,
    kRedditFilterCleanShareLinks : @NO,
    kRedditFilterArchiveRestore : @NO,
    kRedditFilterArchiveAsk : @NO,
    kRedditFilterArchiveProfiles : @NO,
    kRedditFilterBlockTrackers : @NO,
    kRedditFilterClassicCommentViewer : @NO,
    kRedditFilterGamesTab : @NO,
    kRedditFilterBananaCounter : @NO,
    kRedditFilterNotificationsPrompt : @NO,
    kRedditFilterCommunitiesTab : @NO,
    kRedditFilterLiquidGlass : @NO,
    kRedditFilterTranslations : @NO,
    kRedditFilterSideMenuRecent : @NO,
    kRedditFilterSideMenuGames : @NO,
    kRedditFilterSideMenuResources : @NO,
    kRedditFilterSideMenuRedditPro : @NO,
  }];
  RFReloadPreferences();
  if ([NSUserDefaults.standardUserDefaults boolForKey:kRedditFilterLiquidGlass]) RFTurnOffLiquidGlass();
  RFApplyGamesTabSwitch(globalPrefs.gamesTab);
  if (globalPrefs.promoted || globalPrefs.followingSort || globalPrefs.classicCommentViewer) RFCleanCachedExperiments();

  %init;
  %init(SwiftClasses, Post = CoreClass(@"Post"), Comment = CoreClass(@"Comment"));
  Class accountSettings = objc_getClass("_TtC15AccountSettings15AccountSettings"); // AccountSettings.AccountSettings
  if (class_getInstanceMethod(accountSettings, @selector(isBananaCounterOn))) %init(BananaCounter, AccountSettings = accountSettings);
  Class mainTabBar = objc_getClass("_TtC10MainTabBar24MainTabBarControllerImpl"); // MainTabBar.MainTabBarControllerImpl
  if (mainTabBar) %init(CommunitiesTab, MainTabBarController = mainTabBar);
}
