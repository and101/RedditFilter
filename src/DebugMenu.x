// DebugMenu.x
//
// Implementation of RFSchemaDebug, which records only while Diagnostics is on.

#import "DebugMenu.h"
#import "PreferenceKeys.h"
#include <stdatomic.h>

static atomic_bool gRFDiagnosticsEnabled;

BOOL RFDiagnosticsEnabled(void) { return atomic_load_explicit(&gRFDiagnosticsEnabled, memory_order_relaxed); }

void RFSetDiagnosticsEnabled(BOOL enabled) {
  BOOL was = atomic_exchange(&gRFDiagnosticsEnabled, (bool)enabled);
  if (was && !enabled) [[RFSchemaDebug shared] reset];
}

NSString *const kRFDebugOp = @"op";
NSString *const kRFDebugExpected = @"expected";
NSString *const kRFDebugHits = @"hits";
NSString *const kRFDebugMisses = @"misses";
NSString *const kRFDebugErrors = @"errors";
NSString *const kRFDebugDiscovered = @"discovered";
NSString *const kRFDebugLastResolved = @"lastResolved";
// The archive row: whether its latest answer was a failure, so one earlier success doesn't hide an outage.
static NSString *const kRFDebugArchiveLastFailed = @"archiveLastFailed";
NSString *const kRFDebugSeen = @"seen";
NSString *const kRFDebugFailedJSON = @"failedJSON";
NSString *const kRFDebugUnfiltered = @"unfiltered";
NSString *const kRFDebugFeedCards = @"feedCards";
NSString *const kRFDebugSummary = @"summary";

// The row that lists GraphQL requests the filter let through. Always first.
static NSString *const kRFUnfilteredRow = @"Unfiltered requests";
// The row that lists feed cards that aren't posts or ads. Always last.
static NSString *const kRFFeedCardsRow = @"Other feed cards";
static NSString *const kRFArticleSafariRow = @"Article links";
// Parts of a post page RedditFilter doesn't know, listed like the feed cards. Just before them.
static NSString *const kRFPostPartsRow = @"Other post page parts";
static NSString *const kRFArchiveRow = @"Archive";
enum { kRFArchiveEvents = RFArchiveEventRestored + 1 };
static NSString *const kRFSettingsScrollRow = @"Settings scrolling";
static const NSUInteger kRFMaxScrollEvents = 30;
static const NSUInteger kRFMaxCardTypes = 30;

// "1 card", "3 cards".
static NSString *RFCountOf(NSNumber *count, NSString *thing) {
  return [NSString stringWithFormat:@"%ld %@%@", (long)count.integerValue, thing, count.integerValue == 1 ? @"" : @"s"];
}

// Bounds for discovery so a broken path can never turn into an expensive walk
// on every response.
static const NSInteger kRFMaxVisited = 6000; // total nodes inspected
static const NSInteger kRFMaxDepth = 9;      // key-path depth
static const NSUInteger kRFMaxArrayProbe = 6; // array elements descended into

@implementation RFSchemaDebug {
  dispatch_queue_t _queue;             // serializes all access to the stores
  NSMutableArray<NSString *> *_order;  // operation names, in display order
  NSMutableDictionary<NSString *, NSMutableDictionary *> *_records;
  // Address (plus why, if not the address) -> { count, last operation }
  NSMutableDictionary<NSString *, NSMutableDictionary *> *_unfiltered;
  // Card type -> { count, known, last operation }
  NSMutableDictionary<NSString *, NSMutableDictionary *> *_feedCards;
  NSMutableDictionary<NSString *, NSMutableDictionary *> *_postParts; // the same for post page parts
  NSUInteger _archive[kRFArchiveEvents];
  RFArticleSafariHooks _articleSafariHooks;
  RFArticleSafariResult _articleSafariResult;
  NSMutableArray<NSString *> *_scrollEvents; // oldest first
  NSString *_scrollState;                   // after the latest touch
  NSString *_scrollStuck;                   // after the latest drag that didn't scroll
}

+ (instancetype)shared {
  static RFSchemaDebug *instance;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    instance = [[RFSchemaDebug alloc] init];
  });
  return instance;
}

- (instancetype)init {
  self = [super init];
  if (self) {
    _queue = dispatch_queue_create("com.level3tjg.redditfilter.schemadebug", DISPATCH_QUEUE_SERIAL);
    _order = [NSMutableArray array];
    _records = [NSMutableDictionary dictionary];
    _unfiltered = [NSMutableDictionary dictionary];
    _feedCards = [NSMutableDictionary dictionary];
    _postParts = [NSMutableDictionary dictionary];
    _scrollEvents = [NSMutableArray array];
    [self seedOperation:kRFUnfilteredRow expected:@"no GraphQL requests to other Reddit addresses"];

    // Seed the known operations so the menu lists every path up front, even
    // before any matching traffic has been observed. Keep these in sync with
    // the hardcoded paths in JSONFilter.m.
    [self seedOperation:@"HomeFeedSdui" expected:@"data.homeV3.elements.edges"];
    [self seedOperation:@"PopularFeedSdui" expected:@"data.popularV3.elements.edges"];
    [self seedOperation:@"FollowingFeed" expected:@"data.homeV3.elements.edges"];
    [self seedOperation:@"FeedPostDetailsByIds" expected:@"data.postsInfoByIds"];
    [self seedOperation:@"PostInfoById" expected:@"data.postInfoById.commentForest.trees"];
    [self seedOperation:@"PdpCommentsAds" expected:@"data.*.pdpCommentsAds"];
    [self seedOperation:kRFArticleSafariRow expected:@"article hook compatibility"];
    [self seedOperation:kRFArchiveRow expected:@"archive and lookups"];
    [self seedOperation:kRFSettingsScrollRow expected:@"settings page scrolling"];
    [self seedOperation:kRFPostPartsRow expected:@"post page parts RedditFilter doesn't know"];
    [self seedOperation:kRFFeedCardsRow expected:@"feed cards that aren't posts or ads"];
  }
  return self;
}

// Caller must be on _queue (or constructing, as in init where there is no
// contention yet).
- (void)seedOperation:(NSString *)op expected:(NSString *)expected {
  if (_records[op]) {
    _records[op][kRFDebugExpected] = expected;
    return;
  }
  [_order addObject:op];
  _records[op] = [@{
    kRFDebugOp : op,
    kRFDebugExpected : expected,
    kRFDebugHits : @0,
    kRFDebugMisses : @0,
    kRFDebugErrors : @0,
    kRFDebugLastResolved : @NO,
    kRFDebugSeen : @NO,
  } mutableCopy];
}

- (void)recordOperation:(NSString *)operation
           expectedPath:(NSString *)expectedPath
               resolved:(BOOL)resolved
                   json:(id)json
              signature:(RFSchemaSig)signature {
  if (operation.length == 0) return;

  // An error instead of the data says nothing about where the data lives now.
  id errors = [json isKindOfClass:NSDictionary.class] ? json[@"errors"] : nil;
  BOOL redditError = !resolved && [errors isKindOfClass:NSArray.class] && [errors count] > 0;

  __block BOOL needsDiscovery = NO;
  dispatch_sync(_queue, ^{
    NSMutableDictionary *record = _records[operation];
    if (record && redditError) {
      record[kRFDebugSeen] = @YES;
      record[kRFDebugErrors] = @([record[kRFDebugErrors] integerValue] + 1);
    } else if (record) {
        // 1. Update the stats so it no longer says "untested"
        record[kRFDebugSeen] = @YES;
        record[kRFDebugLastResolved] = @(resolved);
        
        if (resolved) {
            record[kRFDebugHits] = @([record[kRFDebugHits] integerValue] + 1);
        } else {
            record[kRFDebugMisses] = @([record[kRFDebugMisses] integerValue] + 1);
            // If it missed and we haven't discovered a new path yet, arm discovery
            if (!record[kRFDebugDiscovered]) {
                needsDiscovery = YES;
            }
        }
    }
  });

  if (!needsDiscovery) return;

  // 2. Run the actual discovery process outside the lock
  NSString *discovered = [[self class] discoverPathForSignature:signature in:json];
  
  dispatch_sync(_queue, ^{
    NSMutableDictionary *record = _records[operation];
    // Re-check: another thread may have filled it in the meantime.
    if (record && !record[kRFDebugDiscovered]) {
      if (discovered.length) {
        record[kRFDebugDiscovered] = discovered;
      } else {
        // 3. If discovery failed, capture the raw JSON so you can inspect it
        NSData *jsonData = [NSJSONSerialization dataWithJSONObject:json options:NSJSONWritingPrettyPrinted error:nil];
        if (jsonData) {
            record[kRFDebugFailedJSON] = [[NSString alloc] initWithData:jsonData encoding:NSUTF8StringEncoding];
        }
      }
    }
  });
}

- (void)recordUnfilteredRequest:(NSURLRequest *)request hasHandler:(BOOL)hasHandler {
  NSString *op = [request valueForHTTPHeaderField:@"X-APOLLO-OPERATION-NAME"];
  NSString *host = request.URL.host.lowercaseString;
  if (!op.length || !([host isEqualToString:@"reddit.com"] || [host hasSuffix:@".reddit.com"])) return;
  NSString *key = hasHandler ? host : [host stringByAppendingString:@" (no completion handler)"];
  dispatch_sync(_queue, ^{
    NSMutableDictionary *entry = _unfiltered[key];
    if (!entry) entry = _unfiltered[key] = [@{@"count" : @0} mutableCopy];
    entry[@"count"] = @([entry[@"count"] integerValue] + 1);
    entry[@"op"] = op;
    NSMutableDictionary *record = _records[kRFUnfilteredRow];
    record[kRFDebugSeen] = @YES;
    record[kRFDebugMisses] = @([record[kRFDebugMisses] integerValue] + 1);
  });
}

- (void)recordFeedCardType:(NSString *)type known:(BOOL)known operation:(NSString *)operation {
  if (!type.length) return;
  dispatch_sync(_queue, ^{
    NSMutableDictionary *entry = _feedCards[type];
    if (!entry) {
      if (_feedCards.count >= kRFMaxCardTypes) return;
      entry = _feedCards[type] = [@{@"count" : @0} mutableCopy];
    }
    entry[@"count"] = @([entry[@"count"] integerValue] + 1);
    entry[@"known"] = @(known);
    entry[@"op"] = operation ?: @"";
    _records[kRFFeedCardsRow][kRFDebugSeen] = @YES;
  });
}

- (void)recordPostPartType:(NSString *)type known:(BOOL)known {
  if (!type.length) return;
  dispatch_sync(_queue, ^{
    NSMutableDictionary *entry = _postParts[type];
    if (!entry) {
      if (_postParts.count >= kRFMaxCardTypes) return;
      entry = _postParts[type] = [@{@"count" : @0} mutableCopy];
    }
    entry[@"count"] = @([entry[@"count"] integerValue] + 1);
    entry[@"known"] = @(known);
    entry[@"op"] = @"post page";
    _records[kRFPostPartsRow][kRFDebugSeen] = @YES;
  });
}

- (void)recordArchiveEvent:(RFArchiveEvent)event count:(NSUInteger)count {
  if (!RFDiagnosticsEnabled() || event < 0 || (NSUInteger)event >= kRFArchiveEvents) return;
  dispatch_sync(_queue, ^{
    if (!RFDiagnosticsEnabled()) return;
    _archive[event] += count;
    NSMutableDictionary *record = _records[kRFArchiveRow];
    record[kRFDebugSeen] = @YES;
    // Found: anything answered. Missed: a lookup Reddit no longer knows, which stops it working.
    record[kRFDebugHits] = @(_archive[RFArchiveEventAnswered] + _archive[RFArchiveEventCommentsFound] + _archive[RFArchiveEventPostsFound]);
    record[kRFDebugMisses] = @(_archive[RFArchiveEventCommentsUnknown] + _archive[RFArchiveEventPostsUnknown]);
    record[kRFDebugErrors] = @(_archive[RFArchiveEventBusy] + _archive[RFArchiveEventLimited] + _archive[RFArchiveEventFailed] +
                               _archive[RFArchiveEventSkipped] + _archive[RFArchiveEventCommentsFailed] + _archive[RFArchiveEventPostsFailed]);
    switch (event) {
      case RFArchiveEventAnswered:
      case RFArchiveEventCommentsFound:
      case RFArchiveEventPostsFound: record[kRFDebugArchiveLastFailed] = @NO; break;
      case RFArchiveEventBusy:
      case RFArchiveEventLimited:
      case RFArchiveEventFailed:
      case RFArchiveEventSkipped:
      case RFArchiveEventCommentsFailed:
      case RFArchiveEventPostsFailed:
        if (count) record[kRFDebugArchiveLastFailed] = @YES;
        break;
      default: break;
    }
  });
}

// Caller is on _queue. Counts only: no usernames, IDs or text.
- (NSString *)archiveSummary {
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  BOOL restore = [defaults boolForKey:kRedditFilterArchiveRestore];
  NSString *(^n)(RFArchiveEvent) = ^NSString *(RFArchiveEvent event) { return [NSString stringWithFormat:@"%lu", (unsigned long)_archive[event]]; };
  return [NSString stringWithFormat:@"\"Show removed\": %@ \u00b7 \"Profiles too\": %@\n"
                                    @"Arctic Shift: %@ answered \u00b7 %@ busy \u00b7 %@ rate limited \u00b7 %@ failed \u00b7 %@ not asked\n"
                                    @"Comments lookup (LiveCommentsByIds): %@ answered \u00b7 %@ not recognised \u00b7 %@ failed\n"
                                    @"Posts lookup (FeedPostDetailsByIds): %@ answered \u00b7 %@ not recognised \u00b7 %@ failed\n"
                                    @"Put back: %@",
      restore ? @"on" : @"off", restore && [defaults boolForKey:kRedditFilterArchiveProfiles] ? @"on" : @"off",
      n(RFArchiveEventAnswered), n(RFArchiveEventBusy), n(RFArchiveEventLimited), n(RFArchiveEventFailed), n(RFArchiveEventSkipped),
      n(RFArchiveEventCommentsFound), n(RFArchiveEventCommentsUnknown), n(RFArchiveEventCommentsFailed),
      n(RFArchiveEventPostsFound), n(RFArchiveEventPostsUnknown), n(RFArchiveEventPostsFailed), n(RFArchiveEventRestored)];
}

- (void)setArticleSafariHooks:(RFArticleSafariHooks)hooks {
  dispatch_sync(_queue, ^{ _articleSafariHooks = hooks; });
}

- (void)recordArticleSafariResult:(RFArticleSafariResult)result {
  if (!RFDiagnosticsEnabled() || result > RFArticleSafariReturnSkipped) return;
  dispatch_sync(_queue, ^{
    if (RFDiagnosticsEnabled()) _articleSafariResult = result;
  });
}

- (void)addSettingsScrollEvent:(NSString *)line {
  if (!RFDiagnosticsEnabled() || !line.length) return;
  dispatch_sync(_queue, ^{
    if (!RFDiagnosticsEnabled()) return;
    [_scrollEvents addObject:line];
    if (_scrollEvents.count > kRFMaxScrollEvents) [_scrollEvents removeObjectAtIndex:0];
  });
}

- (void)setSettingsScrollState:(NSString *)state drag:(BOOL)drag stuck:(BOOL)stuck {
  if (!RFDiagnosticsEnabled() || !state.length) return;
  dispatch_sync(_queue, ^{
    if (!RFDiagnosticsEnabled()) return;
    _scrollState = [state copy];
    if (stuck) _scrollStuck = [state copy];
    if (!drag) return;
    NSMutableDictionary *record = _records[kRFSettingsScrollRow];
    NSString *count = stuck ? kRFDebugMisses : kRFDebugHits;
    record[kRFDebugSeen] = @YES;
    record[count] = @([record[count] integerValue] + 1);
  });
}

// Caller is on _queue.
- (NSString *)settingsScrollSummary {
  if (!_scrollEvents.count && !_scrollState)
    return @"Nothing yet. Try scrolling a RedditFilter settings page, then come back here.";
  return [NSString stringWithFormat:@"Latest:\n%@\n\nLast drag that didn't scroll:\n%@\n\nRecent, oldest first:\n%@",
                                    _scrollState ?: @"none", _scrollStuck ?: @"none",
                                    [_scrollEvents componentsJoinedByString:@"\n"]];
}

// Caller is on _queue. This is a single fixed outcome, not a browsing history.
- (NSString *)articleSafariSummary {
  NSArray<NSString *> *results = @[
    @"none yet with \"Diagnostics\" on",
    @"Safari presented (legacy article)",
    @"Safari presented (post-page article)",
    @"native behaviour kept (option off or transition cancelled)",
    @"native behaviour kept (URL isn't HTTP or HTTPS)",
    @"native behaviour kept (expected getter missing)",
    @"native behaviour kept (presenter, scene or transition unavailable)",
    @"native behaviour kept (navigation stack changed)",
    @"native behaviour kept (no visible initial article)",
    @"native behaviour kept (initial article URL not ready)",
    @"native behaviour kept (several visible article candidates)",
    @"native behaviour kept (Safari presentation declined)",
    @"Safari presented (post-page article, original post restored)",
    @"native stack kept (presentation or navigation changed)",
  ];
  NSString *(^found)(RFArticleSafariHooks) = ^NSString *(RFArticleSafariHooks hook) {
    return (_articleSafariHooks & hook) ? @"found" : @"missing";
  };
  return [NSString stringWithFormat:@"Setting: %@\nLegacy hook: %@\nPost-page push hook: %@\n"
                                    @"Article load hook: %@\nArticle policy hook: %@\nLast result: %@",
      [NSUserDefaults.standardUserDefaults boolForKey:kRedditFilterSafariLinks]      ? @"Safari"
      : [NSUserDefaults.standardUserDefaults boolForKey:kRedditFilterHideLinkPanel] ? @"Reddit's viewer, full page"
                                                                                     : @"Reddit's viewer",
      found(RFArticleSafariHookLegacy), found(RFArticleSafariHookPush), found(RFArticleSafariHookStart),
      found(RFArticleSafariHookPolicy), results[_articleSafariResult]];
}

// Caller must be on _queue.
- (NSArray<NSString *> *)typeLines:(NSDictionary<NSString *, NSDictionary *> *)store noun:(NSString *)noun {
  NSArray *types = [store.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
    NSComparisonResult order = [store[a][@"known"] compare:store[b][@"known"]]; // unknown first
    return order != NSOrderedSame ? order : [store[b][@"count"] compare:store[a][@"count"]];
  }];
  NSMutableArray *lines = [NSMutableArray array];
  for (NSString *type in types)
    [lines addObject:[NSString stringWithFormat:@"%@ %@ \u00b7 %@ \u00b7 %@",
                                                [store[type][@"known"] boolValue] ? @"\u2713" : @"?", type,
                                                RFCountOf(store[type][@"count"], noun), store[type][@"op"]]];
  return lines;
}

- (NSArray<NSDictionary *> *)snapshot {
  __block NSArray *result;
  dispatch_sync(_queue, ^{
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:_order.count];
    for (NSString *op in _order) {
      // Deep-ish copy: the values are immutable, so a shallow copy is a safe
      // immutable snapshot for the UI to read on the main thread.
      NSMutableDictionary *record = [_records[op] mutableCopy];
      if ([op isEqualToString:kRFArticleSafariRow]) {
        record[kRFDebugSummary] = [self articleSafariSummary];
        NSInteger missing = 0;
        for (NSNumber *hook in @[ @(RFArticleSafariHookLegacy), @(RFArticleSafariHookPush), @(RFArticleSafariHookStart),
                                  @(RFArticleSafariHookPolicy) ])
          missing += !(_articleSafariHooks & hook.unsignedIntegerValue);
        record[kRFDebugMisses] = @(missing);
      }
      if ([op isEqualToString:kRFSettingsScrollRow]) record[kRFDebugSummary] = [self settingsScrollSummary];
      if ([op isEqualToString:kRFUnfilteredRow]) {
        NSArray *keys = [_unfiltered keysSortedByValueUsingComparator:^NSComparisonResult(id a, id b) {
          return [b[@"count"] compare:a[@"count"]];
        }];
        NSMutableArray *lines = [NSMutableArray array];
        for (NSString *key in keys)
          [lines addObject:[NSString stringWithFormat:@"%@ \u00b7 %@ \u00b7 last %@", key, RFCountOf(_unfiltered[key][@"count"], @"request"),
                                                      _unfiltered[key][@"op"]]];
        record[kRFDebugUnfiltered] = lines;
      }
      if ([op isEqualToString:kRFFeedCardsRow]) record[kRFDebugFeedCards] = [self typeLines:_feedCards noun:@"card"];
      if ([op isEqualToString:kRFPostPartsRow]) record[kRFDebugFeedCards] = [self typeLines:_postParts noun:@"part"];
      if ([op isEqualToString:kRFArchiveRow]) record[kRFDebugSummary] = [self archiveSummary];
      [out addObject:[record copy]];
    }
    result = out;
  });
  return result;
}

- (NSString *)reportText {
  NSMutableArray<NSString *> *lines = [NSMutableArray array];
  for (NSDictionary *record in [self snapshot]) {
    NSString *op = record[kRFDebugOp];
    NSString *summary = record[kRFDebugSummary];
    NSArray<NSString *> *unfiltered = record[kRFDebugUnfiltered];
    NSArray<NSString *> *feedCards = record[kRFDebugFeedCards];
    NSInteger hits = [record[kRFDebugHits] integerValue], misses = [record[kRFDebugMisses] integerValue];
    NSInteger errors = [record[kRFDebugErrors] integerValue];
    NSString *errorNote = errors ? [NSString stringWithFormat:@", %ld Reddit error%@", (long)errors, errors == 1 ? @"" : @"s"] : @"";
    if (summary) {
      [lines addObject:[NSString stringWithFormat:@"%@:\n%@", op, summary]];
    } else if (unfiltered) {
      [lines addObject:[NSString stringWithFormat:@"%@: %@", op, unfiltered.count ? @"add these addresses to RFIsAPIHost" : @"none"]];
      for (NSString *line in unfiltered) [lines addObject:[@"  " stringByAppendingString:line]];
    } else if (feedCards) {
      [lines addObject:[NSString stringWithFormat:@"%@: %@", op, feedCards.count ? @"" : @"none"]];
      for (NSString *line in feedCards)
        [lines addObject:[NSString stringWithFormat:@"  %@ %@", [line hasPrefix:@"?"] ? @"not recognised:" : @"known:",
                                                    [line substringFromIndex:2]]];
    } else if (![record[kRFDebugSeen] boolValue]) {
      [lines addObject:[NSString stringWithFormat:@"%@: untested", op]];
    } else if ([record[kRFDebugLastResolved] boolValue]) {
      [lines addObject:[NSString stringWithFormat:@"%@: OK, %ld hits, %ld misses%@", op, (long)hits, (long)misses, errorNote]];
    } else if (!misses) {
      [lines addObject:[NSString stringWithFormat:@"%@: only Reddit errors so far%@", op, errorNote]];
    } else {
      [lines addObject:[NSString stringWithFormat:@"%@: MISS, %ld hits, %ld misses%@", op, (long)hits, (long)misses, errorNote]];
      [lines addObject:[@"  expected: " stringByAppendingString:record[kRFDebugExpected] ?: @""]];
      if ([record[kRFDebugDiscovered] length])
        [lines addObject:[@"  found at: " stringByAppendingString:record[kRFDebugDiscovered]]];
    }
  }
  return [lines componentsJoinedByString:@"\n"];
}

- (void)reset {
  dispatch_sync(_queue, ^{
    for (NSString *op in _order) {
      NSMutableDictionary *record = _records[op];
      record[kRFDebugHits] = @0;
      record[kRFDebugMisses] = @0;
      record[kRFDebugErrors] = @0;
      record[kRFDebugLastResolved] = @NO;
      record[kRFDebugSeen] = @NO;
      [record removeObjectForKey:kRFDebugDiscovered];
	  [record removeObjectForKey:kRFDebugFailedJSON];
    }
    [_unfiltered removeAllObjects];
    [_feedCards removeAllObjects];
    [_postParts removeAllObjects];
    memset(_archive, 0, sizeof _archive);
    _articleSafariResult = RFArticleSafariNotObserved;
    [_scrollEvents removeAllObjects];
    _scrollState = nil;
    _scrollStuck = nil;
  });
}

#pragma mark - Discovery

// Returns YES if `value` matches the shape described by `signature`.
+ (BOOL)value:(id)value matchesSignature:(RFSchemaSig)signature {
  switch (signature) {
    case RFSchemaSigEdges:
    case RFSchemaSigTrees: {
      if (![value isKindOfClass:NSArray.class]) return NO;
      for (id element in (NSArray *)value) {
        if (![element isKindOfClass:NSDictionary.class]) continue;
        if (((NSDictionary *)element)[@"node"]) return YES;
      }
      return NO;
    }
    case RFSchemaSigNodeArray: {
      if (![value isKindOfClass:NSArray.class]) return NO;
      for (id element in (NSArray *)value) {
        if (![element isKindOfClass:NSDictionary.class]) continue;
        if (((NSDictionary *)element)[@"__typename"]) return YES;
      }
      return NO;
    }
    case RFSchemaSigCommentsAds:
      return [value isKindOfClass:NSArray.class] ||
             ([value isKindOfClass:NSDictionary.class] &&
              [value[@"adPosts"] isKindOfClass:NSArray.class]);
  }
  return NO;
}

// The key that breakages most commonly leave intact (only the ancestors get
// renamed). Discovery prefers a key match so the suggested path stays a clean,
// index-free, drop-in replacement.
+ (NSString *)preferredKeyForSignature:(RFSchemaSig)signature {
  switch (signature) {
    case RFSchemaSigEdges:       return @"edges";
    case RFSchemaSigTrees:       return @"trees";
    case RFSchemaSigNodeArray:   return @"postsInfoByIds";
    case RFSchemaSigCommentsAds: return @"pdpCommentsAds";
  }
  return nil;
}

+ (NSString *)discoverPathForSignature:(RFSchemaSig)signature in:(id)json {
  if (![json isKindOfClass:NSDictionary.class] && ![json isKindOfClass:NSArray.class]) {
    return nil;
  }
  NSString *preferredKey = [self preferredKeyForSignature:signature];

  // First try to locate the data by its (stable) key, validating the value
  // against the expected shape. This is the common ancestor-rename case.
  if (preferredKey) {
    NSString *byKey = [self breadthFirstPathIn:json
                                       testing:^BOOL(NSString *key, id value) {
                                         return [key isEqualToString:preferredKey] &&
                                                [self value:value matchesSignature:signature];
                                       }];
    if (byKey) return byKey;
  }

  // Fall back to a purely structural search (the key itself was renamed).
  return [self breadthFirstPathIn:json
                          testing:^BOOL(NSString *key, id value) {
                            return [self value:value matchesSignature:signature];
                          }];
}

// Breadth-first walk that returns the shallowest key path whose (key, value)
// satisfies `test`. Dict children are addressed as `.key`; array elements as
// `[i]`. Because the search returns as soon as a matching *container* is
// dequeued, the resulting path points at that container and contains no array
// indices (making it a valid -valueForKeyPath: replacement).
+ (NSString *)breadthFirstPathIn:(id)root testing:(BOOL (^)(NSString *key, id value))test {
  // Each queue entry: @[ key-or-NSNull, value, pathString ].
  NSMutableArray *queue = [NSMutableArray array];
  [queue addObject:@[ [NSNull null], root, @"" ]];
  NSInteger visited = 0;

  while (queue.count) {
    NSArray *entry = queue.firstObject;
    [queue removeObjectAtIndex:0];
    id key = entry[0];
    id value = entry[1];
    NSString *path = entry[2];

    if (++visited > kRFMaxVisited) break;

    // Skip the synthetic root entry; only test real (key, value) pairs.
    if (path.length && test([key isKindOfClass:NSString.class] ? key : @"", value)) {
      return path;
    }

    if (path.length && [self depthOfPath:path] >= kRFMaxDepth) continue;

    if ([value isKindOfClass:NSDictionary.class]) {
      [(NSDictionary *)value enumerateKeysAndObjectsUsingBlock:^(id childKey, id childValue, BOOL *stop) {
        if (![childKey isKindOfClass:NSString.class]) return;
        if (!path.length && [childKey isEqualToString:@"errors"]) return; // Reddit's errors, never its data
        NSString *childPath = path.length
                                  ? [NSString stringWithFormat:@"%@.%@", path, childKey]
                                  : (NSString *)childKey;
        [queue addObject:@[ childKey, childValue ?: [NSNull null], childPath ]];
      }];
    } else if ([value isKindOfClass:NSArray.class]) {
      NSArray *array = (NSArray *)value;
      NSUInteger limit = MIN(array.count, kRFMaxArrayProbe);
      for (NSUInteger i = 0; i < limit; i++) {
        NSString *childPath = [NSString stringWithFormat:@"%@[%lu]", path, (unsigned long)i];
        [queue addObject:@[ [NSNull null], array[i] ?: [NSNull null], childPath ]];
      }
    }
  }
  return nil;
}

+ (NSInteger)depthOfPath:(NSString *)path {
  if (path.length == 0) return 0;
  NSInteger depth = 1;
  NSUInteger length = path.length;
  for (NSUInteger i = 0; i < length; i++) {
    unichar c = [path characterAtIndex:i];
    if (c == '.' || c == '[') depth++;
  }
  return depth;
}

@end

#pragma mark - The Diagnostics page

static BOOL RFIsRow(NSDictionary *record, NSString *row) { return [record[kRFDebugOp] isEqualToString:row]; }

// "1 miss", "3 misses".
static NSString *RFPlural(NSInteger count, NSString *one, NSString *many) {
  return [NSString stringWithFormat:@"%ld %@", (long)count, count == 1 ? one : many];
}

static NSInteger RFUnknownCards(NSDictionary *record) {
  NSInteger unknown = 0;
  for (NSString *line in record[kRFDebugFeedCards]) unknown += [line hasPrefix:@"?"];
  return unknown;
}

NSString *RFDebugTitle(NSDictionary *record) {
  NSString *op = record[kRFDebugOp] ?: @"";
  return @{
    @"HomeFeedSdui" : @"Home",
    @"PopularFeedSdui" : @"Popular",
    @"FollowingFeed" : @"Following",
    @"FeedPostDetailsByIds" : @"Post details",
    @"PostInfoById" : @"Comments",
    @"PdpCommentsAds" : @"Comment ads",
  }[op] ?: op;
}

NSString *RFDebugStatus(NSDictionary *record, RFDebugLevel *level) {
  NSInteger hits = [record[kRFDebugHits] integerValue], misses = [record[kRFDebugMisses] integerValue];
  RFDebugLevel result = RFDebugLevelNone;
  NSString *status;
  if (RFIsRow(record, kRFArticleSafariRow)) {
    result = misses ? RFDebugLevelBad : RFDebugLevelGood;
    status = misses ? [NSString stringWithFormat:@"\u2717 %ld missing", (long)misses] : @"\u2713 Ready";
  } else if (RFIsRow(record, kRFArchiveRow)) {
    NSInteger errors = [record[kRFDebugErrors] integerValue];
    BOOL lately = hits && [record[kRFDebugArchiveLastFailed] boolValue]; // worked, but not the last time
    result = misses ? RFDebugLevelBad : hits && !lately ? RFDebugLevelGood : RFDebugLevelNone;
    status = misses ? @"\u2717 Not recognised" : lately ? @"No answer lately" : hits ? @"\u2713 Working" : errors ? @"No answer" : @"Not checked";
  } else if (RFIsRow(record, kRFSettingsScrollRow)) {
    result = misses ? RFDebugLevelBad : hits ? RFDebugLevelGood : RFDebugLevelNone;
    status = misses ? [@"\u2717 " stringByAppendingFormat:@"%@ stuck", RFPlural(misses, @"drag", @"drags")]
             : hits ? @"\u2713 Working"
                    : @"Not checked";
  } else if (record[kRFDebugUnfiltered]) {
    result = misses ? RFDebugLevelBad : RFDebugLevelGood;
    status = misses ? [NSString stringWithFormat:@"\u2717 %ld", (long)misses] : @"\u2713 None";
  } else if (record[kRFDebugFeedCards]) {
    NSInteger unknown = RFUnknownCards(record), known = [record[kRFDebugFeedCards] count] - unknown;
    result = unknown || known ? RFDebugLevelNone : RFDebugLevelGood;
    status = unknown ? [NSString stringWithFormat:@"%ld to report", (long)unknown]
             : known ? [NSString stringWithFormat:@"%ld known", (long)known]
                     : @"\u2713 None";
  } else if (![record[kRFDebugSeen] boolValue]) {
    status = @"Not checked";
  } else if ([record[kRFDebugLastResolved] boolValue]) {
    result = RFDebugLevelGood;
    status = @"\u2713 Working";
  } else if (!misses) {
    status = @"Reddit error";
  } else {
    result = RFDebugLevelBad;
    status = [record[kRFDebugDiscovered] length] ? @"\u2717 Moved" : @"\u2717 Not found";
  }
  if (level) *level = result;
  return status;
}

NSString *RFDebugExplanation(NSDictionary *record) {
  NSInteger hits = [record[kRFDebugHits] integerValue], misses = [record[kRFDebugMisses] integerValue];
  if (RFIsRow(record, kRFArticleSafariRow))
    return misses ? @"Reddit has changed, so some article links may open differently."
                  : @"Articles can open the way you chose in \"Article links\".";
  if (RFIsRow(record, kRFArchiveRow)) {
    if (misses) return @"Reddit no longer knows a lookup RedditFilter makes, so removed items on profiles can't come back. Please share the report.";
    if (hits && [record[kRFDebugArchiveLastFailed] boolValue])
      return @"It worked earlier, but Arctic Shift or Reddit hasn't answered lately, so removed items may not come back for now.";
    if (hits) return @"Removed posts and comments can come back from the archive.";
    if ([record[kRFDebugErrors] integerValue]) return @"Arctic Shift or Reddit didn't answer, so removed items may not come back for now.";
    return @"Turn on \"Show removed\" and open a removed comment to check this.";
  }
  if (RFIsRow(record, kRFSettingsScrollRow))
    return misses ? @"A drag on a RedditFilter page didn't scroll it. Please share the report."
           : hits ? @"RedditFilter pages scroll when dragged."
                  : @"Scroll a RedditFilter settings page to check this.";
  if (record[kRFDebugUnfiltered])
    return misses ? @"Some of Reddit's requests skipped the filters. Please share the report."
                  : @"No requests have skipped the filters.";
  if (RFIsRow(record, kRFPostPartsRow))
    return RFUnknownCards(record) ? @"A post page has parts RedditFilter doesn't recognise, which could be ads. Please share the report."
           : [record[kRFDebugFeedCards] count] ? @"Every part of the post pages you opened is one RedditFilter knows."
                                               : @"Open a post to check this.";
  if (record[kRFDebugFeedCards]) {
    if (RFUnknownCards(record)) return @"RedditFilter doesn't recognise some cards. Please share the report.";
    return [record[kRFDebugFeedCards] count] ? @"These can be hidden with \"Extra cards\"." : @"Only posts and ads so far.";
  }
  if (![record[kRFDebugSeen] boolValue]) return @"Use Reddit for a minute to check this.";
  if ([record[kRFDebugLastResolved] boolValue]) return @"Reddit's data is where RedditFilter expects it.";
  if (!misses) return @"Reddit has only sent errors so far.";
  return [record[kRFDebugDiscovered] length] ? @"Reddit moved this data. RedditFilter is using a fallback."
                                             : @"RedditFilter couldn't find this data. Please share the report.";
}

NSString *RFDebugDetails(NSDictionary *record) {
  NSString *summary = record[kRFDebugSummary];
  if (summary) return summary;
  NSArray<NSString *> *unfiltered = record[kRFDebugUnfiltered];
  if (unfiltered) return [unfiltered componentsJoinedByString:@"\n"];
  NSArray<NSString *> *cards = record[kRFDebugFeedCards];
  if (cards) {
    NSMutableArray<NSString *> *known = [NSMutableArray array], *unknown = [NSMutableArray array];
    for (NSString *line in cards) [[line hasPrefix:@"?"] ? unknown : known addObject:[line substringFromIndex:2]];
    NSMutableArray<NSString *> *groups = [NSMutableArray array];
    if (unknown.count) [groups addObject:[@"Not recognised:\n" stringByAppendingString:[unknown componentsJoinedByString:@"\n"]]];
    if (known.count)
      [groups addObject:[(RFIsRow(record, kRFPostPartsRow) ? @"Known:\n" : @"Can be hidden with \"Extra cards\":\n")
                            stringByAppendingString:[known componentsJoinedByString:@"\n"]]];
    return [groups componentsJoinedByString:@"\n\n"];
  }
  NSInteger errors = [record[kRFDebugErrors] integerValue];
  NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithObject:[NSString
      stringWithFormat:@"%@\n%ld found \u00b7 %ld missed%@", record[kRFDebugOp], (long)[record[kRFDebugHits] integerValue],
                       (long)[record[kRFDebugMisses] integerValue],
                       errors ? [@" \u00b7 " stringByAppendingString:RFPlural(errors, @"Reddit error", @"Reddit errors")] : @""]];
  [parts addObject:[@"Expected:\n" stringByAppendingString:record[kRFDebugExpected] ?: @""]];
  if ([record[kRFDebugDiscovered] length])
    [parts addObject:[@"Found at:\n" stringByAppendingString:record[kRFDebugDiscovered]]];
  return [parts componentsJoinedByString:@"\n\n"];
}

NSArray<NSDictionary *> *RFDebugChecks(NSArray<NSDictionary *> *snapshot, BOOL app) {
  NSMutableArray *paths = [NSMutableArray array], *lists = [NSMutableArray array], *apps = [NSMutableArray array];
  for (NSDictionary *record in snapshot)
    [record[kRFDebugSummary] ? apps : record[kRFDebugUnfiltered] || record[kRFDebugFeedCards] ? lists : paths addObject:record];
  return app ? apps : [paths arrayByAddingObjectsFromArray:lists];
}

static double RFDragRoom(double dy, double offset, double top, double bottom) {
  return dy > 0 ? offset - top : bottom - offset;
}

BOOL RFDragHasRoom(double dy, double offset, double top, double bottom) {
  return RFDragRoom(dy, offset, top, bottom) >= 8; // less than this can look like not moving
}

BOOL RFDragScrolled(double dy, double offset, double top, double bottom, double moved) {
  double possible = MIN(fabs(dy), RFDragRoom(dy, offset, top, bottom));
  return (dy > 0 ? -moved : moved) >= MAX(possible / 5, 4);
}
