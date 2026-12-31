// Run on macOS: ./tests/run.sh
#import <Foundation/Foundation.h>
#import "DebugMenu.h"
#import "JSONFilter.h"
#import "RFStats.h"
#import "RFVersion.h"

static void Check(BOOL condition, NSString *message) {
  if (!condition) { NSLog(@"FAIL: %@", message); exit(1); }
}

static NSDictionary *Filter(NSDictionary *input, NSString *operation, RFPrefs prefs) {
  NSData *data = [NSJSONSerialization dataWithJSONObject:input options:0 error:NULL];
  NSData *result = RFFilteredResponseData(data, operation, prefs);
  return [NSJSONSerialization JSONObjectWithData:result ?: data options:0 error:NULL];
}

static NSDictionary *Post(NSDictionary *fields) { return @{@"data": @{@"postInfoById": fields}}; }
static NSDictionary *Card(id cell) { return @{@"__typename": @"CellGroup", @"cells": @[cell]}; }
static NSDictionary *Feed(NSArray *cards) {
  NSMutableArray *edges = [NSMutableArray array];
  for (id card in cards) [edges addObject:@{@"node": card}];
  return @{@"data": @{@"homeV3": @{@"elements": @{@"edges": edges}}}};
}

int main(void) {
  @autoreleasepool {
    RFStatsDisableSaving();
    RFPrefs ads = {.promoted = YES};
    RFPrefs nsfw = {.nsfw = YES};
    RFPrefs recommended = {.recommended = YES};
    RFPrefs off = {0};
    NSDictionary *wrapped = @{@"__typename": @"PdpAds", @"adPosts": @[@{@"id": @"ad"}],
                              @"nextCommentsPageAdEligibility": @"keep"};
    for (NSString *op in @[@"PdpCommentsAds", @"PostInfoById", @"Unknown"]) {
      NSDictionary *input = Post(@{@"pdpCommentsAds": wrapped, @"title": @"keep"});
      NSDictionary *post = Filter(input, op, ads)[@"data"][@"postInfoById"];
      Check([post[@"pdpCommentsAds"][@"adPosts"] count] == 0, @"Clear wrapped comment ads");
      Check([post[@"pdpCommentsAds"][@"__typename"] isEqual:@"PdpAds"], @"Keep ad object type");
      Check([post[@"pdpCommentsAds"][@"nextCommentsPageAdEligibility"] isEqual:@"keep"], @"Keep ad pagination metadata");
      Check([post[@"title"] isEqual:@"keep"], @"Keep post content");
      Check([Filter(input, op, off) isEqual:input], @"Disabled filter leaves ads unchanged");
      Check([Filter(Post(@{@"pdpCommentsAds": NSNull.null}), op, ads)[@"data"][@"postInfoById"][@"pdpCommentsAds"] isEqual:NSNull.null], @"Keep null ad payloads");
      Check([Filter(Post(@{@"pdpCommentsAds": @[@1]}), op, ads)[@"data"][@"postInfoById"][@"pdpCommentsAds"] count] == 0, @"Support old ad arrays");
    }
    // Ads among search results: SearchAdPost cards are removed, everything else stays.
    NSDictionary *searchAd = @{@"node": @{@"__typename": @"SearchAdPost", @"id": @"sa",
                                          @"post": @{@"__typename": @"AdPost", @"id": @"t3_ad"}}};
    NSDictionary *searchPost = @{@"node": @{@"__typename": @"SearchPost", @"id": @"sp",
                                            @"post": @{@"__typename": @"SubredditPost", @"id": @"t3_p"}}};
    NSDictionary *search = @{@"data": @{@"search": @{@"dynamic": @{@"components": @{@"main": @{
        @"edges": @[searchPost, searchAd, @{@"node": @{@"__typename": @"SearchNavigationList",
                                                        @"children": @{@"edges": @[searchAd]}}}]}}}}}};
    NSArray *searchEdges = Filter(search, @"SearchDynamic", ads)[@"data"][@"search"][@"dynamic"][@"components"][@"main"][@"edges"];
    Check(searchEdges.count == 2, @"Remove search ad cards");
    Check([searchEdges[0][@"node"][@"id"] isEqual:@"sp"], @"Keep search results");
    Check([searchEdges[1][@"node"][@"children"][@"edges"] count] == 0, @"Remove nested search ads");
    Check([Filter(search, @"SearchDynamic", off) isEqual:search], @"Promoted off leaves search ads");
    // Reddit 2026.46 puts most results, ads included, in a list's children.
    NSDictionary *searchList = @{@"data": @{@"search": @{@"dynamic": @{@"components": @{@"main": @{@"edges": @[
        @{@"node": @{@"__typename": @"SearchListComponent", @"presentation": @{@"isDefaultPresentation": @NO},
                     @"children": @[searchPost[@"node"], searchAd[@"node"], @{@"__typename": @"SearchCommunity", @"id": @"sc"}]}},
        @{@"node": @{@"__typename": @"SearchRowComponent", @"children": @[@{@"__typename": @"SearchChip", @"id": @"chip"}]}}]}}}}}};
    NSArray *lists = Filter(searchList, @"SearchDynamic", ads)[@"data"][@"search"][@"dynamic"][@"components"][@"main"][@"edges"];
    Check([[lists[0][@"node"][@"children"] valueForKey:@"id"] isEqual:@[@"sp", @"sc"]], @"Remove ads from a search list, keep the rest in order");
    Check([lists[0][@"node"][@"presentation"] isEqual:@{@"isDefaultPresentation": @NO}], @"Keep the search list itself");
    Check([lists[1] isEqual:searchList[@"data"][@"search"][@"dynamic"][@"components"][@"main"][@"edges"][1]], @"Keep other search lists");
    Check([Filter(searchList, @"SearchDynamic", off) isEqual:searchList], @"Promoted off leaves ads in a search list");
    // The full-screen media viewer's next posts, from either of its requests. Any other only has its ads marked hidden.
    NSDictionary *mediaAd = @{@"node": @{@"__typename": @"AdPost", @"id": @"t3_ad", @"isHidden": @NO}};
    NSDictionary *mediaPost = @{@"node": @{@"__typename": @"SubredditPost", @"id": @"t3_p", @"isHidden": @NO}};
    NSDictionary *media = @{@"data": @{@"recommendedMediaFeed": @{@"elements": @{@"edges": @[mediaAd, mediaPost]}}}};
    for (NSString *operation in @[@"RecommendedMedia", @"OptimizedRecommendedMedia"]) {
      NSArray *mediaEdges = Filter(media, operation, ads)[@"data"][@"recommendedMediaFeed"][@"elements"][@"edges"];
      Check([mediaEdges isEqual:@[mediaPost]], @"Take ads out of the media viewer's next posts, and keep the posts");
      Check([Filter(media, operation, off) isEqual:media], @"Promoted off leaves the ads there");
    }
    NSArray *otherEdges = Filter(media, @"RenamedRecommendedMedia", ads)[@"data"][@"recommendedMediaFeed"][@"elements"][@"edges"];
    Check(otherEdges.count == 2 && [otherEdges[0][@"node"][@"isHidden"] isEqual:@YES], @"Hide the ads if Reddit renames the request");
    // Promoted feed cards are swapped for an empty card with a filter id, so the post pager
    // (which takes the base64 post id from the card's id) has no ad to swipe on to.
    NSDictionary *promotedCard = @{@"__typename": @"CellGroup", @"id": @"dDNfYWRfMQ==",
                                   @"cells": @[@{@"__typename": @"TitleCell"}], @"adPayload": @{@"id": @"a"}};
    NSDictionary *organicCard = @{@"__typename": @"CellGroup", @"id": @"dDNfcG9zdA==",
                                  @"cells": @[@{@"__typename": @"TitleCell"}]};
    NSDictionary *feedWithAd = Feed(@[organicCard, promotedCard]);
    NSArray *feedEdges = Filter(feedWithAd, @"HomeFeedSdui", ads)[@"data"][@"homeV3"][@"elements"][@"edges"];
    Check(feedEdges.count == 2 && [feedEdges[0][@"node"][@"id"] isEqual:@"dDNfcG9zdA=="], @"Keep organic feed cards");
    NSDictionary *swapped = feedEdges[1][@"node"];
    Check([swapped[@"__typename"] isEqual:@"CellGroup"] && [swapped[@"cells"] count] == 0 &&
              [swapped[@"id"] hasPrefix:@"redditfilter-"] && ![swapped[@"id"] isEqual:promotedCard[@"id"]],
          @"Swap a promoted feed card for an empty card the post pager can't load");
    Check([Filter(feedWithAd, @"HomeFeedSdui", off) isEqual:feedWithAd], @"Promoted off leaves feed cards alone");

    // Block trackers.
    NSURL *(^U)(NSString *) = ^(NSString *s) { return [NSURL URLWithString:s]; };
    Check(RFIsTrackerURL(U(@"https://tpr0m7.conversions.appsflyersdk.com/api/v6")), @"AppsFlyer");
    Check(RFIsTrackerURL(U(@"https://app-analytics-services.com/a?x=1")), @"Firebase analytics");
    Check(RFIsTrackerURL(U(@"https://app-measurement.com/a")), @"Firebase analytics, older address");
    Check(RFIsTrackerURL(U(@"https://firebaselogging-pa.googleapis.com/v1/firelog/legacy/batchlog")), @"Firebase logging");
    Check(RFIsTrackerURL(U(@"https://firebase-settings.crashlytics.com/spi/v2")), @"Crashlytics");
    Check(!RFIsTrackerURL(U(@"https://gql-fed.reddit.com/v2p")), @"Keep Reddit events (Home's seen posts)");
    Check(!RFIsTrackerURL(U(@"https://cf.gql-fed.reddit.com/v2p")), @"Keep Reddit events on the Cloudflare route");
    Check(!RFIsTrackerURL(U(@"https://gql-fed.reddit.com/")), @"Keep GraphQL");
    Check(!RFIsTrackerURL(U(@"https://firebaseinstallations.googleapis.com/v1/projects")), @"Keep Firebase installations");
    Check(!RFIsTrackerURL(U(@"https://www.recaptcha.net/recaptcha/api.js")), @"Keep reCAPTCHA");
    Check(!RFIsTrackerURL(U(@"https://notappsflyersdk.com/")), @"Whole domains only");

    // Clean share links.
    Check([RFCleanShareURL(@"https://www.reddit.com/r/iphone/?utm_source=share&utm_medium=ios_app&utm_name=ioscss&utm_content=1&utm_term=1") isEqual:@"https://www.reddit.com/r/iphone/"], @"Strip utm items");
    Check([RFCleanShareURL(@"https://www.reddit.com/r/a/comments/x/t/?share_id=abc&context=3") isEqual:@"https://www.reddit.com/r/a/comments/x/t/?context=3"], @"Keep other items");
    Check(RFCleanShareURL(@"not a link") == nil, @"Ignore non-links");
    NSMutableURLRequest *shareRequest = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://gql-fed.reddit.com/"]];
    shareRequest.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"operationName": @"CreateShareUrl",
        @"variables": @{@"input": @{@"url": @"https://www.reddit.com/r/iphone/?utm_source=share"}}} options:0 error:NULL];
    NSDictionary *shareAnswer = [NSJSONSerialization JSONObjectWithData:RFLocalShareURLResponse(shareRequest) options:0 error:NULL];
    Check([shareAnswer[@"data"][@"createShareUrl"][@"shareUrl"] isEqual:@"https://www.reddit.com/r/iphone/"], @"Answer with the plain link");
    Check([shareAnswer[@"data"][@"createShareUrl"][@"__typename"] isEqual:@"CreateShareUrlPayload"], @"Answer with Reddit's type");
    shareRequest.HTTPBody = [@"{}" dataUsingEncoding:NSUTF8StringEncoding];
    Check(RFLocalShareURLResponse(shareRequest) == nil, @"Leave unknown share requests to Reddit");

    NSDictionary *unknownAds = Post(@{@"pdpCommentsAds": @{@"futureField": @YES}});
    Check([Filter(unknownAds, @"PdpCommentsAds", ads) isEqual:unknownAds], @"Keep unknown ad shapes");

    // Experiments that load Home ads where the filter can't see them.
    NSDictionary *deferVariant = @{@"experimentName": @"ios_home_feed_defer_query", @"name": @"defer_enabled"};
    NSDictionary *otherVariant = @{@"experimentName": @"ios_home_feed_evo", @"name": @"enabled"};
    NSDictionary *experiments = @{@"data": @{@"experimentVariants": @[otherVariant, deferVariant]}};
    Check([Filter(experiments, @"GetAllExperimentVariants", ads)[@"data"][@"experimentVariants"] isEqual:@[otherVariant]],
          @"Drop the deferred Home feed experiment");
    Check([Filter(experiments, @"GetAllExperimentVariants", nsfw) isEqual:experiments], @"Keep experiments with ads allowed");
    NSDictionary *noDefer = @{@"data": @{@"experimentVariants": @[otherVariant]}};
    NSData *noDeferData = [NSJSONSerialization dataWithJSONObject:noDefer options:0 error:NULL];
    Check(RFFilteredResponseData(noDeferData, @"GetAllExperimentVariants", ads) == nil, @"Leave other experiments untouched");
    NSDictionary *cache = @{@"metadata": @{@"identifier": @"t2_x"}, @"variants": @[deferVariant, otherVariant]};
    NSData *cleaned = RFCachedExperimentsForPrefs([NSJSONSerialization dataWithJSONObject:cache options:0 error:NULL], ads);
    NSDictionary *cleanedCache = [NSJSONSerialization JSONObjectWithData:cleaned options:0 error:NULL];
    Check([cleanedCache[@"variants"] isEqual:@[otherVariant]] && [cleanedCache[@"metadata"] isEqual:cache[@"metadata"]],
          @"Clean the cached experiments file");
    Check(RFCachedExperimentsForPrefs(cleaned, ads) == nil, @"Leave a clean cache alone");
    Check(RFCachedExperimentsForPrefs([@"not json" dataUsingEncoding:NSUTF8StringEncoding], ads) == nil, @"Ignore unreadable caches");

    // Following sort: Reddit's own sort menu, behind an experiment.
    RFPrefs sorting = {0};
    sorting.followingSort = YES;
    NSArray *sortVariants = Filter(experiments, @"GetAllExperimentVariants", sorting)[@"data"][@"experimentVariants"];
    Check(sortVariants.count == 3 && [sortVariants[2][@"experimentName"] isEqual:@"ios_for_you_following_sort_dropdown"] &&
          [sortVariants[2][@"name"] isEqual:@"enabled"], @"Add the Following sort experiment");
    NSDictionary *sortControl = @{@"data": @{@"experimentVariants": @[@{@"experimentName": @"ios_for_you_following_sort_dropdown",
                                                                        @"id": @"7", @"name": @"control_1", @"version": @"3"}]}};
    NSDictionary *sortSwitched = Filter(sortControl, @"GetAllExperimentVariants", sorting)[@"data"][@"experimentVariants"][0];
    Check([sortSwitched isEqual:(@{@"experimentName": @"ios_for_you_following_sort_dropdown", @"id": @"7", @"name": @"enabled",
                                  @"version": @"3"})], @"Switch the account into the sort menu's variant");
    Check([Filter(experiments, @"GetAllExperimentVariants", nsfw) isEqual:experiments], @"Leave experiments alone with Following sort off");
    NSDictionary *sortCache = [NSJSONSerialization JSONObjectWithData:RFCachedExperimentsForPrefs([NSJSONSerialization dataWithJSONObject:cache options:0 error:NULL], sorting) options:0 error:NULL];
    Check([[sortCache[@"variants"] valueForKey:@"experimentName"] isEqual:(@[@"ios_home_feed_defer_query", @"ios_home_feed_evo", @"ios_for_you_following_sort_dropdown"])],
          @"Add the sort experiment to the cache, keeping the rest with ads allowed");
    NSDictionary *addedCache = @{@"variants": sortCache[@"variants"]};
    NSDictionary *offCache = [NSJSONSerialization JSONObjectWithData:RFCachedExperimentsForPrefs([NSJSONSerialization dataWithJSONObject:addedCache options:0 error:NULL], nsfw) options:0 error:NULL];
    Check([[offCache[@"variants"] valueForKey:@"experimentName"] isEqual:(@[@"ios_home_feed_defer_query", @"ios_home_feed_evo"])],
          @"Take the added sort experiment out of the cache when turned off");
    Check(RFFilteredResponseData([NSJSONSerialization dataWithJSONObject:sortControl options:0 error:NULL], @"GetAllExperimentVariants", nsfw) == nil,
          @"Leave the server's own sort experiment alone when turned off");
    // On, then off: the app's cache still has the server's variant switched to "enabled".
    NSDictionary *switchedCache = @{@"variants": @[sortSwitched]};
    NSDictionary *restoredCache = [NSJSONSerialization JSONObjectWithData:RFCachedExperimentsForPrefs([NSJSONSerialization dataWithJSONObject:switchedCache options:0 error:NULL], nsfw) options:0 error:NULL];
    Check([restoredCache[@"variants"][0][@"name"] isEqual:@"control_1"] && [restoredCache[@"variants"][0][@"id"] isEqual:@"7"],
          @"Put the server's own sort variant back in the cache when turned off");
    Check(RFCachedExperimentsForPrefs([NSJSONSerialization dataWithJSONObject:switchedCache options:0 error:NULL], nsfw) == nil,
          @"Put it back only once (a later \"enabled\" is the server's own)");
    NSMutableURLRequest *followingRequest2 = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://gql-fed.reddit.com/"]];
    followingRequest2.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"operationName": @"FollowingFeed", @"variables": @{@"sort": @"NEW", @"after": @"x"}} options:0 error:NULL];
    NSDictionary *topVars = [NSJSONSerialization JSONObjectWithData:RFFeedRequestInSort(followingRequest2, @"TOP", @"WEEK").HTTPBody options:0 error:NULL][@"variables"];
    Check([topVars isEqual:(@{@"sort": @"TOP", @"time": @"WEEK", @"after": @"x"})], @"Ask Following for Top this week");
    NSMutableURLRequest *timedRequest = [followingRequest2 mutableCopy];
    timedRequest.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"variables": @{@"sort": @"TOP", @"time": @"DAY"}} options:0 error:NULL];
    NSDictionary *hotVars = [NSJSONSerialization JSONObjectWithData:RFFeedRequestInSort(timedRequest, @"HOT", nil).HTTPBody options:0 error:NULL][@"variables"];
    Check([hotVars isEqual:(@{@"sort": @"HOT"})], @"Ask Following for Hot, without a time range");
    Check(RFFeedRequestInSort([NSURLRequest requestWithURL:[NSURL URLWithString:@"https://gql-fed.reddit.com/"]], @"TOP", @"WEEK") == nil,
          @"Leave a request without a body alone");

    // The same experiments with their properties, one level deeper (2026.50).
    NSDictionary *(^Nested)(NSArray *) = ^(NSArray *variants) {
      return @{@"data": @{@"experimentsAndProperties": @{@"__typename": @"ExperimentsAndProperties",
                                                         @"defaultProperties": @[@{@"name": @"ios.x", @"value": @{@"boolValue": @NO}}],
                                                         @"experimentVariants": variants}}};
    };
    NSDictionary *(^Full)(NSString *, NSString *) = ^(NSString *experiment, NSString *name) {
      return @{@"__typename": @"ExperimentVariant", @"experimentName": experiment, @"id": @"12", @"name": name,
               @"parentHoldoutGroup": @{@"experimentName": @"holdout"}, @"properties": @[@{@"name": @"p"}], @"version": @"2"};
    };
    NSDictionary *fullOther = Full(@"ios_home_feed_evo", @"enabled"), *fullDefer = Full(@"ios_home_feed_defer_query", @"defer"),
                 *fullViewer = Full(@"ios_fbp_reimagine_m1", @"enabled"),
                 *fullSort = Full(@"ios_for_you_following_sort_dropdown", @"control_1");
    NSString *withProperties = @"GetAllExperimentVariantsAndProperties";
    NSDictionary *nested = Nested(@[fullDefer, fullOther, fullViewer]);
    Check([Filter(nested, withProperties, ads) isEqual:Nested(@[fullOther, fullViewer])],
          @"Drop the deferred Home feed experiment from the answer with properties, keep the rest");
    Check([Filter(nested, withProperties, (RFPrefs){.classicCommentViewer = YES}) isEqual:Nested(@[fullDefer, fullOther])],
          @"Drop the vertical viewer from the answer with properties");
    Check(RFFilteredResponseData([NSJSONSerialization dataWithJSONObject:nested options:0 error:NULL], withProperties, nsfw) == nil,
          @"Leave the answer with properties alone with ads allowed");
    NSDictionary *addedSort = @{@"__typename": @"ExperimentVariant", @"experimentName": @"ios_for_you_following_sort_dropdown",
                                @"id": @"0", @"name": @"enabled", @"parentHoldoutGroup": NSNull.null, @"properties": @[], @"version": @"1"};
    Check([Filter(Nested(@[fullOther]), withProperties, sorting) isEqual:Nested(@[fullOther, addedSort])],
          @"Add the Following sort experiment with every field the answer has");
    NSMutableDictionary *fullSwitched = [fullSort mutableCopy];
    fullSwitched[@"name"] = @"enabled";
    Check([Filter(Nested(@[fullSort]), withProperties, sorting) isEqual:Nested(@[fullSwitched])],
          @"Switch the sort menu's variant in the answer with properties");
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"RFSwitchedFollowingSortVariant"];
    NSDictionary *noExperiments = @{@"data": @{@"experimentsAndProperties": NSNull.null}};
    Check(RFFilteredResponseData([NSJSONSerialization dataWithJSONObject:noExperiments options:0 error:NULL], withProperties, ads) == nil,
          @"Leave an empty answer alone");
    Check([Filter(@{@"data": @{@"firstLaunch": @[fullDefer, fullOther]}}, @"GetFirstLaunchExperimentVariants", ads)
              isEqual:@{@"data": @{@"firstLaunch": @[fullOther]}}],
          @"Find a first-launch answer's list by what's in it");

    // Games tab: the account is told it isn't eligible, so the app leaves the tab out.
    RFPrefs games = {.gamesTab = YES};
    NSDictionary *eligible = @{@"data": @{@"identity": @{@"__typename": @"Identity", @"isGamesTabEligible": @YES}}};
    Check(RFPrefsAnyEnabled(games), @"Games tab counts as a filter");
    Check([Filter(eligible, @"GamesTabEligibility", games)[@"data"][@"identity"][@"isGamesTabEligible"] isEqual:@NO],
          @"Say the account can't have the Games tab");
    Check(RFFilteredResponseData([NSJSONSerialization dataWithJSONObject:eligible options:0 error:NULL], @"GamesTabEligibility", ads) == nil,
          @"Leave the Games tab with the switch off");
    NSDictionary *notEligible = @{@"data": @{@"identity": @{@"isGamesTabEligible": @NO}}};
    Check(RFFilteredResponseData([NSJSONSerialization dataWithJSONObject:notEligible options:0 error:NULL], @"GamesTabEligibility", games) == nil,
          @"Leave an account without the Games tab alone");
    Check(RFFilteredResponseData([NSJSONSerialization dataWithJSONObject:@{@"data": @{@"identity": [NSNull null]}} options:0 error:NULL],
                                 @"GamesTabEligibility", games) == nil,
          @"Leave a logged-out answer alone");

    // Classic comment viewer: only the vertical media feed's experiment goes, not the related ones.
    RFPrefs classic = {.classicCommentViewer = YES};
    NSDictionary *viewer = @{@"experimentName": @"ios_fbp_reimagine_m1", @"name": @"enabled"};
    NSDictionary *scrims = @{@"experimentName": @"ios_fbp_reimagine_scrims", @"name": @"variant_1"};
    NSDictionary *m2m3 = @{@"experimentName": @"ios_fbp_m2_m3_meg", @"name": @"ios_fbp_reimagine_m2"};
    NSDictionary *viewerExperiments =
        @{@"data": @{@"experimentVariants": @[viewer, otherVariant, scrims, deferVariant, m2m3]}};
    Check(RFPrefsAnyEnabled(classic), @"Classic comment viewer counts as a filter");
    Check([Filter(viewerExperiments, @"GetAllExperimentVariants", classic)[@"data"][@"experimentVariants"]
              isEqual:(@[otherVariant, scrims, deferVariant, m2m3])],
          @"Drop the vertical viewer experiment, keep the rest");
    Check([Filter(viewerExperiments, @"GetAllExperimentVariants", ads)[@"data"][@"experimentVariants"]
              isEqual:(@[viewer, otherVariant, scrims, m2m3])],
          @"Keep the vertical viewer with the switch off");
    RFPrefs adsAndClassic = {.promoted = YES, .classicCommentViewer = YES};
    Check([Filter(viewerExperiments, @"GetAllExperimentVariants", adsAndClassic)[@"data"][@"experimentVariants"]
              isEqual:(@[otherVariant, scrims, m2m3])],
          @"Drop both kinds together");
    NSDictionary *viewerCache = @{@"metadata": @{@"identifier": @"t2_x"}, @"variants": @[viewer, otherVariant]};
    NSData *viewerCacheData = [NSJSONSerialization dataWithJSONObject:viewerCache options:0 error:NULL];
    NSDictionary *cleanedViewerCache =
        [NSJSONSerialization JSONObjectWithData:RFCachedExperimentsForPrefs(viewerCacheData, classic) options:0 error:NULL];
    Check([cleanedViewerCache[@"variants"] isEqual:@[otherVariant]], @"Clean the vertical viewer from the cache");
    Check(RFCachedExperimentsForPrefs(viewerCacheData, ads) == nil, @"Leave the cached viewer with the switch off");
    Check(RFCachedVerticalViewer(viewerCacheData) == 1, @"See the vertical viewer in the cache");
    NSDictionary *classicCache = @{@"variants": @[scrims, otherVariant, m2m3]};
    Check(RFCachedVerticalViewer([NSJSONSerialization dataWithJSONObject:classicCache options:0 error:NULL]) == 0,
          @"See an account that already has the classic viewer");
    Check(RFCachedVerticalViewer([@"not json" dataUsingEncoding:NSUTF8StringEncoding]) == -1 && RFCachedVerticalViewer(nil) == -1,
          @"Can't tell from an unreadable cache");

    NSArray *cards = @[
      Card(@{@"__typename": @"IndicatorsCell", @"indicators": @[@"NSFW"]}),
      Card(@{@"__typename": @"TitleWithThumbnailCell", @"indicatorsCell": @{@"indicators": @[@"nsfw"]}}),
      Card(@{@"indicatorsCell": NSNull.null, @"indicators": @[@1, NSNull.null]}),
      Card(@{@"__typename": @"TitleCell", @"text": @"keep"})
    ];
    NSDictionary *feed = Feed(cards);
    for (NSString *op in @[@"HomeFeedSdui", @"Unknown"]) {
      NSArray *edges = Filter(feed, op, nsfw)[@"data"][@"homeV3"][@"elements"][@"edges"];
      Check([edges[0][@"node"][@"cells"] count] == 0 && [edges[1][@"node"][@"cells"] count] == 0, @"Hide direct and nested NSFW indicators");
      Check([edges[2][@"node"][@"cells"] count] == 1 && [edges[3][@"node"][@"cells"] count] == 1, @"Keep ordinary cards and tolerate malformed indicators");
      Check([Filter(feed, op, off) isEqual:feed], @"Disabled NSFW filter preserves cards");
    }
    NSDictionary *forYou = Feed(@[@{@"__typename": @"CellGroup", @"cells": @[@{@"__typename": @"TitleCell"}],
                                     @"recommendationContext": @{@"typeName": @"DefaultRecommendationContext",
                                                                 @"typeIdentifier": @"user_to_post"}}]);
    Check([Filter(forYou, @"HomeFeedSdui", recommended) isEqual:forYou], @"Keep recommended posts in For You");

    RFPrefs keywords = {.keywords = YES};
    RFSetFilterKeywords(@[@" Cafe ", @"new  york", @"", @"c++"]);
    NSArray *keywordCards = @[
      Card(@{@"__typename": @"TitleCell", @"title": @"Best CAFÉ in town"}),
      Card(@{@"__typename": @"TitleWithThumbnailCell", @"titleCell": @{@"title": @"Moving to New\nYork soon"}}),
      Card(@{@"__typename": @"PreviewTextCell", @"text": @"Learning C++ today"}),
      Card(@{@"__typename": @"TitleCell", @"title": @"Cafeteria food and newyork"}),
      Card(@{@"__typename": @"TitleCell", @"title": @"Nothing to see"})
    ];
    NSArray *kept = Filter(Feed(keywordCards), @"HomeFeedSdui", keywords)[@"data"][@"homeV3"][@"elements"][@"edges"];
    for (NSUInteger i = 0; i < 3; i++) Check([kept[i][@"node"][@"cells"] count] == 0, @"Hide titles, nested titles and previews with a keyword");
    Check([kept[3][@"node"][@"cells"] count] == 1, @"Match whole words only");
    Check([kept[4][@"node"][@"cells"] count] == 1, @"Keep posts without keywords");
    Check([Filter(Feed(keywordCards), @"HomeFeedSdui", off) isEqual:Feed(keywordCards)], @"Keyword filter off leaves posts");
    RFSetFilterKeywords(@[]);
    Check([Filter(Feed(keywordCards), @"HomeFeedSdui", keywords) isEqual:Feed(keywordCards)], @"Cleared keywords hide nothing");

    // Swiping sideways on a post page goes through the feed's posts by ID, hidden ones too if they keep theirs.
    RFSetFilterKeywords(@[@"tesla"]);
    NSDictionary *(^namedCard)(NSString *, id, id) = ^NSDictionary *(NSString *name, id cell, id payload) {
      return @{@"__typename": @"CellGroup", @"id": [@"card-" stringByAppendingString:name], @"groupId": name, @"adPayload": payload, @"cells": @[cell]};
    };
    NSDictionary *title = @{@"__typename": @"TitleCell", @"title": @"Hello"};
    NSDictionary *swiped = Feed(@[
      namedCard(@"t3_ad", title, @{@"isBlankAd": @NO}),
      namedCard(@"t3_nsfw", @{@"__typename": @"IndicatorsCell", @"indicators": @[@"NSFW"]}, NSNull.null),
      namedCard(@"t3_word", @{@"__typename": @"TitleCell", @"title": @"My Tesla"}, NSNull.null),
      namedCard(@"t3_kept", title, NSNull.null),
    ]);
    RFPrefs hiding = {.promoted = YES, .nsfw = YES, .keywords = YES};
    for (NSString *op in @[@"HomeFeedSdui", @"SubredditFeedSdui"]) {
      NSArray *edges = Filter(swiped, op, hiding)[@"data"][@"homeV3"][@"elements"][@"edges"];
      Check(edges.count == 4, @"Keep hidden cards' places");
      for (NSUInteger i = 0; i < 3; i++) {
        NSDictionary *card = edges[i][@"node"], *original = [swiped valueForKeyPath:@"data.homeV3.elements.edges"][i][@"node"];
        Check([card[@"cells"] count] == 0 && [card[@"adPayload"] isEqual:NSNull.null], @"Empty a hidden card");
        Check([card[@"id"] isEqual:[@"redditfilter-" stringByAppendingString:original[@"id"]]] &&
                  [card[@"groupId"] isEqual:[@"redditfilter-" stringByAppendingString:original[@"groupId"]]],
              @"Leave no post ID on a hidden card");
      }
      Check([edges[3] isEqual:[swiped valueForKeyPath:@"data.homeV3.elements.edges"][3]], @"Leave a shown card's IDs alone");
    }
    RFSetFilterKeywords(@[]);

    NSDictionary *extras = Post(@{@"detailComponents": @{@"components": @{@"edges": @[
      @{@"node": @{@"__typename": @"RelatedAnswersFeedUnit"}},
      @{@"node": @{@"__typename": @"PostContent"}},
      @{@"node": @{@"__typename": @"RelatedPostsFeedUnit", @"title": @"Related posts", @"components": @[]}}
    ]}}});
    for (NSString *op in @[@"PostInfoById", @"Unknown"]) {
      NSArray *edges = Filter(extras, op, recommended)[@"data"][@"postInfoById"][@"detailComponents"][@"components"][@"edges"];
      Check(edges.count == 1 && [edges[0][@"node"][@"__typename"] isEqual:@"PostContent"], @"Remove related answers and posts and preserve post content");
      Check([Filter(extras, op, off) isEqual:extras], @"Disabled recommendations preserve related answers and posts");
    }
    NSDictionary *pageAds = Post(@{@"detailComponents": @{@"components": @{@"edges": @[
      @{@"node": @{@"__typename": @"ConversationAdFeedUnit", @"id": @"a"}},
      @{@"node": @{@"__typename": @"ConversationAdPlaceholderFeedUnit", @"id": @"p"}},
      @{@"node": @{@"__typename": @"PostContent"}}
    ]}}});
    RFPrefs promotedOnly = {.promoted = YES};
    for (NSString *op in @[@"PostInfoById", @"PostDetailComponents"]) {
      NSArray *pageEdges = Filter(pageAds, op, promotedOnly)[@"data"][@"postInfoById"][@"detailComponents"][@"components"][@"edges"];
      Check(pageEdges.count == 1 && [pageEdges[0][@"node"][@"__typename"] isEqual:@"PostContent"], @"Remove conversation ads from a post page's parts");
    }
    Check([Filter(pageAds, @"PostInfoById", recommended) isEqual:pageAds], @"Leave conversation ads to the ads switch");
    // Post cards in units with a feed of their own: related posts at the end of a post page, and Perspectives.
    RFSetFilterKeywords(@[ @"hideme" ]);
    NSArray *unitCards = @[
      @{@"node": namedCard(@"t3_ad", title, @{@"__typename": @"AdPayload"})},
      @{@"node": namedCard(@"t3_word", @{@"__typename": @"TitleCell", @"title": @"hideme now"}, NSNull.null)},
      @{@"node": namedCard(@"t3_kept", title, NSNull.null)},
    ];
    NSDictionary *relatedUnit = @{@"node": @{@"__typename": @"RelatedPostsFeedUnit", @"title": @"Related posts",
                                             @"components": @{@"edges": unitCards}}};
    NSDictionary *relatedPage = Post(@{@"detailComponents": @{@"components": @{@"edges": @[
      @{@"node": @{@"__typename": @"CommentForestPlaceholderFeedElement"}}, relatedUnit
    ]}}});
    NSDictionary *perspectives = Post(@{@"perspectives": @{@"feed": @{@"edges": @[
      @{@"node": @{@"__typename": @"PostPerspectivesFeedUnit", @"components": @{@"edges": unitCards}}}
    ]}}});
    void (^checkUnit)(NSArray *, NSString *) = ^(NSArray *cards, NSString *where) {
      Check(cards.count == 3, [@"Keep the places of cards hidden in " stringByAppendingString:where]);
      for (NSUInteger i = 0; i < 2; i++)
        Check([cards[i][@"node"][@"cells"] count] == 0 && [cards[i][@"node"][@"id"] hasPrefix:@"redditfilter-"],
              [@"Hide ads and keyword posts in " stringByAppendingString:where]);
      Check([cards[2] isEqual:unitCards[2]], [@"Leave other posts alone in " stringByAppendingString:where]);
    };
    for (NSString *op in @[@"PostDetailComponents", @"PostInfoById"]) {
      NSArray *parts = Filter(relatedPage, op, hiding)[@"data"][@"postInfoById"][@"detailComponents"][@"components"][@"edges"];
      Check(parts.count == 2, @"Keep the related posts themselves");
      checkUnit(parts[1][@"node"][@"components"][@"edges"], @"related posts");
      Check([Filter(relatedPage, op, off) isEqual:relatedPage], @"Leave ads in related posts with the switch off");
    }
    NSArray *perspectivesUnits = Filter(perspectives, @"PostPerspectivesFeed", hiding)[@"data"][@"postInfoById"][@"perspectives"][@"feed"][@"edges"];
    checkUnit(perspectivesUnits[0][@"node"][@"components"][@"edges"], @"Perspectives");
    RFSetFilterKeywords(@[]);

    // A crosspost of an ad: the ad is the card inside.
    NSDictionary *(^crosspost)(id) = ^(id payload) {
      return Feed(@[namedCard(@"t3_cross", @{@"__typename": @"CrossPostCell", @"innerPost": namedCard(@"t3_inner", title, payload)}, NSNull.null)]);
    };
    NSDictionary *adCrosspost = crosspost(@{@"__typename": @"AdPayload"}), *plainCrosspost = crosspost(NSNull.null);
    NSDictionary *hiddenCrosspost = [Filter(adCrosspost, @"HomeFeedSdui", promotedOnly) valueForKeyPath:@"data.homeV3.elements.edges"][0][@"node"];
    Check([hiddenCrosspost[@"cells"] count] == 0 && [hiddenCrosspost[@"id"] hasPrefix:@"redditfilter-"], @"Hide a crosspost of an ad");
    Check([Filter(plainCrosspost, @"HomeFeedSdui", promotedOnly) isEqual:plainCrosspost], @"Keep other crossposts");

    // A search result shown as a feed card.
    NSDictionary *(^searchCard)(id) = ^(id payload) {
      return @{@"__typename": @"SearchPost", @"id": payload == NSNull.null ? @"plain" : @"ad",
               @"presentation": @{@"__typename": @"SearchFeedPostPresentation", @"cellGroup": namedCard(@"t3_s", title, payload)}};
    };
    NSDictionary *cardResults = @{@"data": @{@"search": @{@"dynamic": @{@"components": @{@"main": @{@"edges": @[
        @{@"node": @{@"__typename": @"SearchListComponent",
                     @"children": @[searchCard(@{@"__typename": @"AdPayload"}), searchCard(NSNull.null)]}}]}}}}}};
    NSArray *cardLists = Filter(cardResults, @"SearchDynamic", promotedOnly)[@"data"][@"search"][@"dynamic"][@"components"][@"main"][@"edges"];
    Check([[cardLists[0][@"node"][@"children"] valueForKey:@"id"] isEqual:@[@"plain"]], @"Remove ads shown as feed cards in search");
    NSDictionary *highlights = @{@"data": @{@"subredditInfoByName": @{@"highlightedPosts": @[
      @{@"post": @{@"isNsfw": @YES}}, @{@"post": @{@"isNsfw": @NO}}, NSNull.null
    ]}}};
    Check([Filter(highlights, @"Unknown", nsfw)[@"data"][@"subredditInfoByName"][@"highlightedPosts"] count] == 2, @"Filter NSFW highlights only");

    // Extra feed cards
    RFPrefs extraCards = {.extraCards = YES};
    NSDictionary *plainCard = Card(@{@"__typename": @"ClassicCell"});
    NSDictionary *extraVideos = @{@"__typename": @"PostCarousel", @"id": @"v", @"type": @"VIDEO_RECOMMENDATIONS"};
    NSDictionary *extraFeed = Feed(@[
      @{@"__typename": @"CommunityRecommendationsUnitCell", @"id": @"r", @"communityRecommendations": @[@{@"id": @"x"}]},
      Card(@{@"__typename": @"MerchandisingUnitCell", @"id": @"m"}),
      Card(@{@"__typename": @"FeedSurvey", @"id": @"s"}),
      @{@"__typename": @"PostCarousel", @"id": @"t", @"type": @"TRENDING"},
      @{@"__typename": @"CarouselCommunityRecommendationsFeedUnit", @"id": @"c", @"communityRecommendations": @[@{@"subreddit": @{}}]},
      extraVideos, plainCard,
    ]);
    NSArray *extraEdges = Filter(extraFeed, @"HomeFeedSdui", extraCards)[@"data"][@"homeV3"][@"elements"][@"edges"];
    for (NSUInteger i = 0; i < 5; i++) {
      Check([extraEdges[i][@"node"][@"__typename"] isEqual:@"CellGroup"] && [extraEdges[i][@"node"][@"cells"] count] == 0,
            @"Swap an extra card for an empty one");
      Check(extraEdges.count == 7 && [extraEdges[i][@"node"][@"id"] length] > 0, @"Keep the feed's length and an ID");
    }
    Check([extraEdges[5][@"node"][@"__typename"] isEqual:@"PostCarousel"], @"Videos for you keeps its own switch");
    Check([extraEdges[6][@"node"] isEqual:plainCard], @"Keep posts");
    Check([Filter(extraFeed, @"HomeFeedSdui", off) isEqual:extraFeed], @"Keep extra cards with the filter off");
    NSDictionary *mixedCard = @{@"__typename": @"CellGroup", @"id": @"mixed", @"cells": @[
      @{@"__typename": @"ClassicCell"}, @{@"__typename": @"ActionCell"}, @{@"__typename": @"FeedSurvey", @"id": @"s2"}]};
    Check([Filter(Feed(@[mixedCard]), @"HomeFeedSdui", extraCards) isEqual:Feed(@[mixedCard])], @"A card with a post in it stays");
    NSArray *followingEdges = Filter(extraFeed, @"FollowingFeed", extraCards)[@"data"][@"homeV3"][@"elements"][@"edges"];
    Check([followingEdges[0][@"node"][@"cells"] count] == 0 && [followingEdges[6][@"node"] isEqual:plainCard], @"Filter the Following feed too");

    // A card and the same post's details count once
    RFStatsReset();
    NSDictionary *nsfwCard = @{@"__typename": @"CellGroup", @"id": @"ZGlmZmVyZW50", @"groupId": @"t3_same",
                               @"cells": @[@{@"__typename": @"IndicatorsCell", @"indicators": @[@"NSFW"]}]};
    Filter(Feed(@[nsfwCard]), @"HomeFeedSdui", nsfw);
    Filter(@{@"data": @{@"postsInfoByIds": @[@{@"__typename": @"SubredditPost", @"id": @"t3_same", @"isNsfw": @YES}]}},
           @"FeedPostDetailsByIds", nsfw);
    Check([RFStatsSnapshot()[kRFStatsCounts][RFStatNSFW] integerValue] == 1, @"A card and its post's details count once");

    // Diagnostics lists the cards that aren't posts or ads
    NSDictionary *(^feedCardsRow)(void) = ^NSDictionary *{
      return [[RFSchemaDebug shared] snapshot].lastObject;
    };
    RFSetDiagnosticsEnabled(YES);
    Check([feedCardsRow()[kRFDebugFeedCards] count] == 0, @"No feed cards listed yet");
    NSDictionary *postCard = Card(@{@"__typename": @"ActionCell"});
    NSDictionary *newCard = @{@"__typename": @"CellGroup", @"cells": @[@{@"__typename": @"ShinyNewCell"}, @{@"__typename": @"MarginCell"}]};
    NSDictionary *adCard = @{@"__typename": @"CellGroup", @"adPayload": @{@"id": @"a"}, @"cells": @[@{@"__typename": @"ShinyAdCell"}]};
    Filter(Feed(@[postCard, adCard, newCard, Card(@{@"__typename": @"FeedSurvey"}), extraVideos,
                  @{@"__typename": @"PostCarousel", @"type": @"TRENDING"},
                  @{@"__typename": @"PostPreviewComponent", @"post": @{}}]), @"FollowingFeed", off);
    for (NSString *op in @[@"GamesFeedSdui", @"ProfileFeedSdui", @"SubredditFeedSdui", @"Unknown"])
      Filter(Feed(@[@{@"__typename": @"OwnCardOfThisPage"}]), op, off);
    NSArray *cardLines = feedCardsRow()[kRFDebugFeedCards];
    Check(cardLines.count == 3, @"Only the cards that aren't posts or ads are listed");
    Check([cardLines[0] hasPrefix:@"? ShinyNewCell"] && [cardLines[0] containsString:@"FollowingFeed"], @"An unknown card comes first, with its feed");
    Check([[cardLines componentsJoinedByString:@"|"] containsString:@"\u2713 FeedSurvey"], @"A known card is marked");
    Check([[cardLines componentsJoinedByString:@"|"] containsString:@"\u2713 PostCarousel TRENDING"], @"Carousels name their type");
    Check(![[cardLines componentsJoinedByString:@"|"] containsString:@"VIDEO_RECOMMENDATIONS"], @"Videos for you has its own switch");
    Check(![[cardLines componentsJoinedByString:@"|"] containsString:@"OwnCardOfThisPage"], @"Only the Home tabs are listed");
    NSDictionary *(^adsRow)(void) = ^NSDictionary *{
      for (NSDictionary *row in [[RFSchemaDebug shared] snapshot])
        if ([row[kRFDebugOp] isEqual:@"PdpCommentsAds"]) return row;
      return nil;
    };
    NSDictionary *adsError = @{@"data": @{@"postInfoById": @{@"__typename": @"SubredditPost"}}, @"errors": @[@{@"message": @"Internal error"}]};
    // The Diagnostics page: each check's name, status and details
    NSString *(^status)(NSString *, RFDebugLevel *) = ^NSString *(NSString *op, RFDebugLevel *level) {
      for (NSDictionary *row in [[RFSchemaDebug shared] snapshot])
        if ([row[kRFDebugOp] isEqual:op]) return RFDebugStatus(row, level);
      return nil;
    };
    RFDebugLevel level;
    NSArray *snapshot = [[RFSchemaDebug shared] snapshot];
    Check([[RFDebugChecks(snapshot, NO) valueForKey:kRFDebugOp] isEqual:(@[@"HomeFeedSdui", @"PopularFeedSdui", @"FollowingFeed",
              @"FeedPostDetailsByIds", @"PostInfoById", @"PdpCommentsAds", @"Unfiltered requests", @"Other post page parts", @"Other feed cards"])],
          @"Filter checks, in order");
    Check([[RFDebugChecks(snapshot, YES) valueForKey:kRFDebugOp] isEqual:(@[@"Article links", @"Archive", @"Settings scrolling"])], @"App checks");
    Check([RFDebugTitle(adsRow()) isEqual:@"Comment ads"] && [RFDebugTitle(@{kRFDebugOp: @"New"}) isEqual:@"New"], @"Checks have plain names");
    Check([status(@"PdpCommentsAds", &level) isEqual:@"Not checked"] && level == RFDebugLevelNone, @"An untested check");
    Check([status(@"Other feed cards", &level) isEqual:@"1 to report"] && level == RFDebugLevelNone, @"Unknown cards are worth reporting");
    Check([RFDebugDetails(feedCardsRow()) containsString:@"Not recognised:\nShinyNewCell"], @"Card details group the unknown ones");
    Check([status(@"Unfiltered requests", &level) isEqual:@"\u2713 None"] && level == RFDebugLevelGood, @"No unfiltered requests");
    Check([status(@"Article links", &level) isEqual:@"\u2717 4 missing"] && level == RFDebugLevelBad, @"Missing article hooks");
    Check([status(@"Settings scrolling", &level) isEqual:@"Not checked"] && level == RFDebugLevelNone, @"Scrolling not tried");
    Check(!RFDragHasRoom(193, -94, -94, -82) && !RFDragHasRoom(268, -74, -74, 900), @"Pulling down at the top moves the sheet");
    Check(RFDragHasRoom(-97, -94, -94, 86) && !RFDragHasRoom(-97, 86, -94, 86), @"Dragging up needs room below");
    Check(RFDragHasRoom(350, 91, -94, 91), @"Dragging down from the bottom has room");
    Check(!RFDragScrolled(350, 91, -94, 91, -9.3) && !RFDragScrolled(350, 91, -94, 91, 3), @"Jitter isn't scrolling");
    Check(RFDragScrolled(350, 91, -94, 91, -185) && RFDragScrolled(-161, -93, -94, -82, 11), @"Scrolling to an edge is");
    Check(RFDragScrolled(103, 46, -94, 86, -51) && RFDragScrolled(-250, -94, -94, 86, 114), @"So are ordinary drags");
    Check(!RFDragScrolled(-250, -94, -94, 86, 0), @"A list that stays put isn't");
    [[RFSchemaDebug shared] setSettingsScrollState:@"state" drag:NO stuck:NO];
    Check([status(@"Settings scrolling", NULL) isEqual:@"Not checked"], @"A tap doesn't check scrolling");
    [[RFSchemaDebug shared] setSettingsScrollState:@"state" drag:YES stuck:NO];
    Check([status(@"Settings scrolling", &level) isEqual:@"\u2713 Working"] && level == RFDebugLevelGood, @"A drag that scrolled");
    [[RFSchemaDebug shared] setSettingsScrollState:@"state" drag:YES stuck:YES];
    Check([status(@"Settings scrolling", &level) isEqual:@"\u2717 1 drag stuck"] && level == RFDebugLevelBad, @"A drag that didn't scroll");
    Filter(adsError, @"PdpCommentsAds", ads);
    Check([status(@"PdpCommentsAds", &level) isEqual:@"Reddit error"] && level == RFDebugLevelNone, @"A Reddit error's status");
    Check([adsRow()[kRFDebugErrors] integerValue] == 1 && [adsRow()[kRFDebugMisses] integerValue] == 0, @"A Reddit error isn't a miss");
    Check(adsRow()[kRFDebugDiscovered] == nil, @"A Reddit error isn't a new location");
    Check([[[RFSchemaDebug shared] reportText] containsString:@"PdpCommentsAds: only Reddit errors so far, 1 Reddit error"], @"The report says it was an error");
    Filter(Post(@{@"pdpCommentsAds": @{@"adPosts": @[]}}), @"PdpCommentsAds", ads);
    Check([[[RFSchemaDebug shared] reportText] containsString:@"PdpCommentsAds: OK, 1 hits, 0 misses, 1 Reddit error"], @"Errors stay visible after a hit");
    Check([status(@"PdpCommentsAds", &level) isEqual:@"\u2713 Working"] && level == RFDebugLevelGood, @"A working check");
    Check([RFDebugDetails(adsRow()) isEqual:@"PdpCommentsAds\n1 found \u00b7 0 missed \u00b7 1 Reddit error\n\nExpected:\ndata.*.pdpCommentsAds"],
          @"A check's details");
    [[RFSchemaDebug shared] reset];
    Check([status(@"Settings scrolling", NULL) isEqual:@"Not checked"], @"Reset clears the scrolling check");
    Filter(@{@"data": @{@"postInfoById": @{@"__typename": @"SubredditPost"}}, @"errors": @[]}, @"PdpCommentsAds", ads);
    Check([adsRow()[kRFDebugMisses] integerValue] == 1 && ![adsRow()[kRFDebugDiscovered] isEqual:@"errors"], @"A real miss still counts, and errors is never the new location");
    Filter(Feed(@[newCard, Card(@{@"__typename": @"FeedSurvey"})]), @"HomeFeedSdui", off);
    NSDictionary *secretFeed = @{@"data": @{@"homeV4": @{@"elements": @{@"edges": @"no longer a list", @"author": @"secret_user"}}}};
    Filter(secretFeed, @"HomeFeedSdui", off);
    NSString *report = [[RFSchemaDebug shared] reportText];
    Check([report containsString:@"not recognised: ShinyNewCell"] && [report containsString:@"known: FeedSurvey"], @"The report lists the cards");
    Check([report containsString:@"HomeFeedSdui: MISS"] && [report containsString:@"expected: data.homeV3.elements.edges"], @"The report shows a miss");
    Check([report containsString:@"PopularFeedSdui: untested"], @"The report shows untested paths");
    NSString *capturedJSON = nil;
    for (NSDictionary *row in [[RFSchemaDebug shared] snapshot]) capturedJSON = capturedJSON ?: row[kRFDebugFailedJSON];
    Check([capturedJSON containsString:@"secret_user"], @"A failed response is captured for Copy JSON");
    Check([status(@"HomeFeedSdui", &level) isEqual:@"\u2717 Not found"] && level == RFDebugLevelBad, @"A miss with no new location");
    for (NSDictionary *row in [[RFSchemaDebug shared] snapshot])
      Check(![RFDebugDetails(row) containsString:@"secret_user"] && RFDebugExplanation(row).length, @"Details never include captured JSON");
    [[RFSchemaDebug shared] reset];
    Filter(@{@"data": @{@"homeV4": @{@"elements": @{@"edges": @[@{@"node": @{@"__typename": @"CellGroup"}}]}}}}, @"HomeFeedSdui", off);
    Check([status(@"HomeFeedSdui", &level) isEqual:@"\u2717 Moved"] && level == RFDebugLevelBad, @"A miss with a new location");
    Check(![report containsString:@"secret_user"], @"The report never includes captured JSON");

    // Post page parts RedditFilter doesn't know
    Check([status(@"Other post page parts", &level) isEqual:@"\u2713 None"], @"No post page parts yet");
    Filter(Post(@{@"detailComponents": @{@"components": @{@"edges": @[
      @{@"node": @{@"__typename": @"RelatedPostsFeedUnit"}}, @{@"node": @{@"__typename": @"ShinyAdUnit"}},
      @{@"node": @{@"__typename": @"InlineContinuationFeedUnit", @"cursor": @"c"}}
    ]}}}), @"PostInfoById", off);
    NSDictionary *partsRow = nil;
    for (NSDictionary *row in [[RFSchemaDebug shared] snapshot]) if ([row[kRFDebugOp] isEqual:@"Other post page parts"]) partsRow = row;
    Check([status(@"Other post page parts", &level) isEqual:@"1 to report"] && [RFDebugDetails(partsRow) containsString:@"Not recognised:\nShinyAdUnit"] &&
              [RFDebugDetails(partsRow) containsString:@"Known:\nRelatedPostsFeedUnit \u00b7 1 part"] && [RFDebugExplanation(partsRow) containsString:@"could be ads"],
          [NSString stringWithFormat:@"Unknown post page parts are worth reporting: %@", RFDebugDetails(partsRow)]);
    Check([[[RFSchemaDebug shared] reportText] containsString:@"not recognised: ShinyAdUnit"], @"The report lists post page parts");

    // The archive and the lookups made for it
    Check([status(@"Archive", &level) isEqual:@"Not checked"] && level == RFDebugLevelNone, @"The archive not used yet");
    [[RFSchemaDebug shared] recordArchiveEvent:RFArchiveEventBusy count:1];
    Check([status(@"Archive", &level) isEqual:@"No answer"] && level == RFDebugLevelNone, @"The archive busy");
    [[RFSchemaDebug shared] recordArchiveEvent:RFArchiveEventAnswered count:1];
    [[RFSchemaDebug shared] recordArchiveEvent:RFArchiveEventRestored count:3];
    Check([status(@"Archive", &level) isEqual:@"\u2713 Working"] && level == RFDebugLevelGood, @"The archive answering");
    [[RFSchemaDebug shared] recordArchiveEvent:RFArchiveEventCommentsUnknown count:1];
    Check([status(@"Archive", &level) isEqual:@"\u2717 Not recognised"] && level == RFDebugLevelBad, @"A lookup Reddit no longer knows");
    NSString *archiveReport = [[RFSchemaDebug shared] reportText];
    Check([archiveReport containsString:@"Arctic Shift: 1 answered \u00b7 1 busy \u00b7 0 rate limited \u00b7 0 failed \u00b7 0 not asked"] &&
              [archiveReport containsString:@"Comments lookup (LiveCommentsByIds): 0 answered \u00b7 1 not recognised \u00b7 0 failed"] &&
              [archiveReport containsString:@"Put back: 3"],
          [NSString stringWithFormat:@"The report counts the archive's answers: %@", archiveReport]);
    [[RFSchemaDebug shared] reset];
    Check([status(@"Archive", NULL) isEqual:@"Not checked"] && [status(@"Other post page parts", NULL) isEqual:@"\u2713 None"], @"Reset clears both");
    RFSetDiagnosticsEnabled(NO);
    [[RFSchemaDebug shared] recordArchiveEvent:RFArchiveEventAnswered count:1];
    Check([status(@"Archive", NULL) isEqual:@"Not checked"], @"Nothing is counted with Diagnostics off");
    RFSetDiagnosticsEnabled(YES);
    RFSetDiagnosticsEnabled(NO);
    Check([feedCardsRow()[kRFDebugFeedCards] count] == 0, @"Turning Diagnostics off clears the list");
    Filter(Feed(@[newCard]), @"HomeFeedSdui", off);
    Check([feedCardsRow()[kRFDebugFeedCards] count] == 0, @"Nothing is listed with Diagnostics off");
    NSArray *subredditCards = Filter(@{@"data": @{@"subredditV3": @{@"elements": @{@"edges": @[@{@"node": @{@"__typename": @"PostCarousel", @"id": @"t"}}]}}}},
                                     @"SubredditFeedSdui", extraCards)[@"data"][@"subredditV3"][@"elements"][@"edges"];
    Check([subredditCards[0][@"node"][@"__typename"] isEqual:@"CellGroup"], @"Filter other feeds too");
    Check([Filter(highlights, @"Unknown", off) isEqual:highlights], @"Disabled filter preserves highlights");
    RFPrefs videos = {.videosForYou = YES};
    NSDictionary *videoCarousel = @{@"__typename": @"PostCarousel", @"type": @"VIDEO_RECOMMENDATIONS",
                                    @"carouselTitle": @"Videos for you", @"videoCarouselPosts": @[@{@"id": @"v"}]};
    NSDictionary *otherCarousel = @{@"__typename": @"PostCarousel", @"type": @"OTHER", @"carouselPosts": @[@{@"id": @"o"}]};
    NSDictionary *withCarousels = Feed(@[Card(@{@"__typename": @"TitleCell"}), videoCarousel, otherCarousel]);
    for (NSString *op in @[@"HomeFeedSdui", @"PopularFeedSdui", @"Unknown"]) {
      NSArray *edges = Filter(withCarousels, op, videos)[@"data"][@"homeV3"][@"elements"][@"edges"];
      Check(edges.count == 3, @"Keep every feed element so the feed keeps loading");
      Check([edges[1][@"node"][@"__typename"] isEqual:@"CellGroup"] && [edges[1][@"node"][@"cells"] count] == 0,
            @"Swap the Videos for you carousel for an empty card");
      Check([edges[2][@"node"][@"carouselPosts"] count] == 1, @"Keep other carousels");
      Check([Filter(withCarousels, op, ads) isEqual:withCarousels], @"Other filters keep Videos for you");
      Check([Filter(withCarousels, op, off) isEqual:withCarousels], @"Disabled filter keeps Videos for you");
    }
    // Reddit drops the whole page if a card lacks a field its query asks for (2026.45 added aiDisclosure):
    // an empty card copies the fields of the page's own cards.
    NSDictionary *realCard = @{@"__typename": @"CellGroup", @"id": @"r", @"groupId": @"r", @"cells": @[@{@"__typename": @"TitleCell"}],
                               @"adPayload": NSNull.null, @"recommendationContext": NSNull.null, @"aiDisclosure": NSNull.null,
                               @"futureField": NSNull.null};
    NSArray *withRealCard = Filter(Feed(@[realCard, videoCarousel]), @"HomeFeedSdui", videos)[@"data"][@"homeV3"][@"elements"][@"edges"];
    NSDictionary *emptied = withRealCard[1][@"node"];
    Check([emptied[@"aiDisclosure"] isEqual:NSNull.null] && [emptied[@"futureField"] isEqual:NSNull.null] &&
              [emptied[@"cells"] count] == 0 && [emptied[@"__typename"] isEqual:@"CellGroup"],
          @"An empty card has every field the page's cards have");
    NSArray *alone = Filter(Feed(@[videoCarousel]), @"HomeFeedSdui", videos)[@"data"][@"homeV3"][@"elements"][@"edges"];
    Check([alone[0][@"node"][@"aiDisclosure"] isEqual:NSNull.null], @"Without a card to copy, the empty card still has aiDisclosure");
    // Short first pages get topped up with the next page.
    NSMutableURLRequest *feedRequest = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://gql-fed.reddit.com/"]];
    [feedRequest setValue:@"HomeFeedSdui" forHTTPHeaderField:@"X-APOLLO-OPERATION-NAME"];
    feedRequest.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"operationName": @"HomeFeedSdui", @"variables": @{@"sort": @"BEST"}} options:0 error:NULL];
    NSDictionary *(^Page)(NSUInteger, NSUInteger, NSString *) = ^NSDictionary *(NSUInteger shown, NSUInteger hidden, NSString *cursor) {
      NSMutableArray *edges = [NSMutableArray array];
      for (NSUInteger i = 0; i < shown; i++) [edges addObject:@{@"node": Card(@{@"__typename": @"TitleCell"})}];
      for (NSUInteger i = 0; i < hidden; i++) [edges addObject:@{@"node": @{@"__typename": @"CellGroup", @"cells": @[]}}];
      return @{@"data": @{@"homeV3": @{@"elements": @{@"edges": edges,
        @"pageInfo": @{@"endCursor": cursor ?: NSNull.null, @"hasNextPage": @(cursor != nil)}}}}};
    };
    NSData *(^Data)(NSDictionary *) = ^NSData *(NSDictionary *o) { return [NSJSONSerialization dataWithJSONObject:o options:0 error:NULL]; };
    NSURLRequest *topUp = RFFeedTopUpRequest(feedRequest, Data(Page(6, 3, @"c1")));
    NSDictionary *topUpBody = [NSJSONSerialization JSONObjectWithData:topUp.HTTPBody options:0 error:NULL];
    Check([topUpBody[@"variables"][@"after"] isEqual:@"c1"] && [topUpBody[@"variables"][@"sort"] isEqual:@"BEST"], @"Ask for the next page after a short first page");
    Check(RFFeedTopUpRequest(feedRequest, Data(Page(12, 2, @"c1"))) == nil, @"Leave full first pages alone");
    Check(RFFeedTopUpRequest(feedRequest, Data(Page(3, 0, nil))) == nil, @"Stop at the end of the feed");
    NSURLRequest *nextPageRequest = topUp;
    Check(RFFeedTopUpRequest(nextPageRequest, Data(Page(1, 8, @"c2"))) == nil, @"Only top up the first page");
    NSDictionary *merged = [NSJSONSerialization JSONObjectWithData:RFMergedFeedPages(Data(Page(6, 3, @"c1")), Data(Page(20, 0, @"c2"))) options:0 error:NULL];
    Check([merged[@"data"][@"homeV3"][@"elements"][@"edges"] count] == 29, @"Merge both pages' posts");
    Check([merged[@"data"][@"homeV3"][@"elements"][@"pageInfo"][@"endCursor"] isEqual:@"c2"], @"Continue from the second page");
    Check(RFMergedFeedPages(Data(Page(6, 3, @"c1")), [@"oops" dataUsingEncoding:NSUTF8StringEncoding]) == nil, @"Ignore a bad second page");

    // Full post text: cards only carry the start, so the full posts are fetched and checked.
    RFSetFilterKeywords(@[@"tesla"]);
    NSString *(^CardId)(NSString *) = ^NSString *(NSString *postId) {
      return [[postId dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
    };
    NSDictionary *bodyFeed = Feed(@[
      @{@"__typename": @"CellGroup", @"id": CardId(@"t3_a"), @"cells": @[@{@"__typename": @"TitleCell", @"title": @"Car advice"}]},
      @{@"__typename": @"CellGroup", @"id": CardId(@"t3_b-1234"), @"cells": @[@{@"__typename": @"TitleCell", @"title": @"Other"}]},
      @{@"__typename": @"CellGroup", @"id": CardId(@"t3_c"), @"cells": @[], @"adPayload": NSNull.null},
      @{@"__typename": @"CellGroup", @"id": CardId(@"t3_d"), @"cells": @[@1], @"adPayload": @{@"x": @1}},
    ]);
    NSURLRequest *detailsRequest = RFPostDetailsRequest(feedRequest, Data(bodyFeed), keywords);
    NSDictionary *detailsBody = [NSJSONSerialization JSONObjectWithData:detailsRequest.HTTPBody options:0 error:NULL];
    NSSet *askedIds = [NSSet setWithArray:detailsBody[@"variables"][@"ids"]];
    Check([askedIds isEqual:[NSSet setWithArray:@[@"t3_a", @"t3_b"]]], @"Ask for the full text of visible posts only");
    Check([detailsBody[@"operationName"] isEqual:@"FeedPostDetailsByIds"] && detailsBody[@"extensions"][@"persistedQuery"][@"sha256Hash"],
          @"Ask the way the app does");
    Check([[detailsRequest valueForHTTPHeaderField:@"X-APOLLO-OPERATION-NAME"] isEqual:@"FeedPostDetailsByIds"], @"Label the request");
    Check([detailsRequest.URL isEqual:feedRequest.URL], @"Use the feed's server");
    Check(RFPostDetailsRequest(feedRequest, Data(bodyFeed), off) == nil, @"No full-text check without keywords");
    NSMutableURLRequest *followingRequest = [feedRequest mutableCopy];
    [followingRequest setValue:@"FollowingFeed" forHTTPHeaderField:@"X-APOLLO-OPERATION-NAME"];
    Check(RFPostDetailsRequest(followingRequest, Data(bodyFeed), keywords) != nil, @"Check the Following feed's full text too");
    [followingRequest setValue:@"PostInfoById" forHTTPHeaderField:@"X-APOLLO-OPERATION-NAME"];
    Check(RFPostDetailsRequest(followingRequest, Data(bodyFeed), keywords) == nil, @"Only feeds get a full-text check");
    Check(RFPostDetailsRequest(topUp, Data(bodyFeed), keywords) != nil, @"Check later pages too");

    NSDictionary *details = @{@"data": @{@"postsInfoByIds": @[
      @{@"id": @"t3_a", @"title": @"Car advice", @"content": @{@"markdown": @"Long story... I ended up buying a Tesla."}},
      @{@"id": @"t3_b", @"title": @"Other", @"content": NSNull.null},
    ]}};
    NSDictionary *checked = [NSJSONSerialization JSONObjectWithData:RFFeedHidingFullTextMatches(Data(bodyFeed), Data(details), keywords) options:0 error:NULL];
    NSArray *checkedEdges = checked[@"data"][@"homeV3"][@"elements"][@"edges"];
    Check([checkedEdges[0][@"node"][@"cells"] count] == 0, @"Hide posts with a keyword further down their text");
    Check([checkedEdges[0][@"node"][@"id"] isEqual:[@"redditfilter-" stringByAppendingString:CardId(@"t3_a")]], @"Leave no post ID on those either");
    Check([checkedEdges[1][@"node"][@"cells"] count] == 1, @"Keep posts without keywords in their full text");
    NSArray *detailRows = details[@"data"][@"postsInfoByIds"];
    NSDictionary *twice = @{@"data": @{@"postsInfoByIds": @[ detailRows[0], detailRows[0] ]}};
    NSDictionary *checkedTwice = [NSJSONSerialization JSONObjectWithData:RFFeedHidingFullTextMatches(Data(bodyFeed), Data(twice), keywords) options:0 error:NULL];
    Check([[checkedTwice valueForKeyPath:@"data.homeV3.elements.edges"][0][@"node"][@"id"] isEqual:checkedEdges[0][@"node"][@"id"]],
          @"Change a hidden card's ID only once");
    NSDictionary *previews = Feed(@[
      @{@"__typename": @"PostPreviewComponent", @"id": @"t3_e", @"post": @{@"title": @"Hi", @"content": @{@"markdown": @"...a tesla"}}},
      @{@"__typename": @"PostPreviewComponent", @"id": @"t3_f", @"post": @{@"title": @"Hi", @"content": NSNull.null}},
    ]);
    NSArray *previewEdges = Filter(previews, @"HomeFeedSdui", keywords)[@"data"][@"homeV3"][@"elements"][@"edges"];
    Check([previewEdges[0][@"node"][@"__typename"] isEqual:@"CellGroup"] && [previewEdges[0][@"node"][@"cells"] count] == 0,
          @"Swap whole-post cards with a keyword for an empty card");
    Check([previewEdges[1][@"node"][@"__typename"] isEqual:@"PostPreviewComponent"], @"Keep whole-post cards without keywords");

    // Posts in a FeedCollectionComponent, a short list in one card
    NSDictionary *(^Item)(NSString *, NSString *, NSString *, BOOL) = ^(NSString *postId, NSString *title, NSString *url, BOOL isNsfw) {
      return @{@"__typename": @"CompactFeedPostCollectionItem", @"id": postId,
               @"post": @{@"__typename": @"SubredditPost", @"id": postId, @"title": title, @"url": url, @"isNsfw": @(isNsfw),
                          @"isSelfPost": @([url containsString:@"reddit.com"]), @"isScoreHidden": @NO, @"score": @5}};
    };
    NSDictionary *plainItem = Item(@"t3_l1", @"Hi", @"https://www.reddit.com/r/a/1", NO);
    NSDictionary *wordItem = Item(@"t3_l2", @"My Tesla", @"https://www.reddit.com/r/a/2", NO);
    NSDictionary *nsfwItem = Item(@"t3_l3", @"Hello", @"https://www.reddit.com/r/a/3", YES);
    NSDictionary *siteItem = Item(@"t3_l4", @"News", @"https://www.example.com/story", NO);
    NSDictionary *(^Listed)(NSArray *) = ^(NSArray *items) {
      return Feed(@[@{@"__typename": @"FeedCollectionComponent", @"id": @"list", @"header": @{@"title": @"More"}, @"items": items}]);
    };
    NSDictionary *(^ListAfter)(NSArray *, RFPrefs) = ^NSDictionary *(NSArray *items, RFPrefs prefs) {
      return Filter(Listed(items), @"HomeFeedSdui", prefs)[@"data"][@"homeV3"][@"elements"][@"edges"][0][@"node"];
    };
    NSArray *allItems = @[plainItem, wordItem, nsfwItem, siteItem];
    Check([Filter(Listed(allItems), @"HomeFeedSdui", off) isEqual:Listed(allItems)], @"Leave a list of posts alone with the filters off");
    Check([ListAfter(allItems, keywords)[@"items"] isEqual:(@[plainItem, nsfwItem, siteItem])], @"Take posts with a keyword out of a list");
    Check([ListAfter(allItems, nsfw)[@"items"] isEqual:(@[plainItem, wordItem, siteItem])], @"Take NSFW posts out of a list");
    NSDictionary *emptyList = ListAfter(@[wordItem], keywords);
    Check([emptyList[@"__typename"] isEqual:@"CellGroup"] && [emptyList[@"cells"] count] == 0, @"Swap a list with nothing left for an empty card");
    RFPrefs listScores = off;
    listScores.scores = YES;
    Check([ListAfter(allItems, listScores)[@"items"][0][@"post"][@"isScoreHidden"] isEqual:@YES], @"Hide scores in a list");
    RFSetFilterKeywords(@[@"site:example.com", @"site:reddit.com"]);
    Check([ListAfter(allItems, keywords)[@"items"] isEqual:(@[plainItem, wordItem, nsfwItem])], @"Website rules work in a list, but not on text posts");
    RFSetFilterKeywords(@[@"tesla"]);

    NSDictionary *noMatch = @{@"data": @{@"postsInfoByIds": @[@{@"id": @"t3_a", @"content": @{@"markdown": @"Fine"}}]}};
    Check(RFFeedHidingFullTextMatches(Data(bodyFeed), Data(noMatch), keywords) == nil, @"Leave the page alone when nothing matches");
    NSDictionary *linked = @{@"data": @{@"postsInfoByIds": @[
      @{@"id": @"t3_a", @"content": @{@"markdown": @"Have a look [here](https://example.com/tesla \"Tesla\")."}},
      @{@"id": @"t3_b", @"content": @{@"markdown": @"See [my tesla](https://example.com/car)."}},
    ]}};
    NSArray *linkedEdges = [NSJSONSerialization JSONObjectWithData:RFFeedHidingFullTextMatches(Data(bodyFeed), Data(linked), keywords)
                                                           options:0 error:NULL][@"data"][@"homeV3"][@"elements"][@"edges"];
    Check([linkedEdges[0][@"node"][@"cells"] count] == 1, @"Ignore where links go");
    Check([linkedEdges[1][@"node"][@"cells"] count] == 0, @"Match link labels");
    Check(RFFeedHidingFullTextMatches(Data(bodyFeed), Data(@{@"data": NSNull.null}), keywords) == nil, @"Ignore a failed full-text check");

    // Website and flair rules in the keyword list.
    Check([RFPostRule(@"site:https://www.YouTube.com/watch")[@"site"] isEqual:@"youtube.com"], @"Read a site rule");
    Check([RFPostRule(@"r/Gaming flair:Meme")[@"subreddit"] isEqual:@"gaming"], @"Read a subreddit-only rule");
    Check(RFPostRule(@"meme") == nil && RFPostRule(@"r/gaming") == nil && RFPostRule(@"site:") == nil, @"Plain words aren't rules");
    RFSetFilterKeywords(@[@"site:x.com", @"r/gaming flair:meme"]);
    Check(RFPostDetailsRequest(feedRequest, Data(bodyFeed), keywords) != nil, @"Rules alone get the details check");
    NSDictionary *ruleTitled = Feed(@[@{@"__typename": @"PostPreviewComponent", @"id": @"t3_g",
                                       @"post": @{@"title": @"site:x.com flair meme", @"content": NSNull.null}}]);
    Check([Filter(ruleTitled, @"HomeFeedSdui", keywords) isEqual:ruleTitled], @"Rules alone don't hide by words");
    NSDictionary *ruled = @{@"data": @{@"postsInfoByIds": @[
      @{@"id": @"t3_a", @"title": @"site:x.com", @"domain": @"mobile.x.com", @"subreddit": @{@"name": @"news"}},
      @{@"id": @"t3_b", @"title": @"Hi", @"domain": @"self.gaming", @"subreddit": @{@"name": @"Gaming"},
        @"flair": @{@"text": @"Meme"}},
    ]}};
    NSArray *ruledEdges = [NSJSONSerialization JSONObjectWithData:RFFeedHidingFullTextMatches(Data(bodyFeed), Data(ruled), keywords)
                                                          options:0 error:NULL][@"data"][@"homeV3"][@"elements"][@"edges"];
    Check([ruledEdges[0][@"node"][@"cells"] count] == 0, @"Hide posts linking to a site's subdomains");
    Check([ruledEdges[1][@"node"][@"cells"] count] == 0, @"Hide a flair in its subreddit");
    NSDictionary *elsewhere = @{@"data": @{@"postsInfoByIds": @[
      @{@"id": @"t3_a", @"title": @"About x.com", @"domain": @"notx.com", @"subreddit": @{@"name": @"news"}},
      @{@"id": @"t3_b", @"title": @"Hi", @"subreddit": @{@"name": @"memes"}, @"flair": @{@"text": @"Meme"}},
    ]}};
    Check(RFFeedHidingFullTextMatches(Data(bodyFeed), Data(elsewhere), keywords) == nil,
          @"Rules don't match other sites, other subreddits or the words themselves");
    RFSetFilterKeywords(@[@"tesla"]);

    // Comments
    RFPrefs keywordComments = {.keywords = YES, .keywordComments = YES, .keywordCommentReplies = YES};
    RFPrefs keepReplies = {.keywords = YES, .keywordComments = YES};
    NSDictionary *(^Tree)(NSInteger, NSInteger, NSString *) = ^NSDictionary *(NSInteger depth, NSInteger children, NSString *text) {
      return @{@"__typename": @"CommentTree", @"depth": @(depth), @"childCount": @(children),
               @"node": text ? @{@"__typename": @"Comment", @"content": @{@"markdown": text}} : NSNull.null};
    };
    NSDictionary *comments = Post(@{@"commentForest": @{@"trees": @[
      Tree(0, 4, @"Top"),
      Tree(1, 2, @"My TESLA broke"),
      Tree(2, 0, @"Sorry to hear"),
      Tree(2, 0, nil), // "more replies"
      Tree(1, 0, @"Unrelated reply"),
      Tree(0, 0, @"Tesla again"),
      Tree(0, 0, @"Teslas are different"),
    ]}});
    for (NSString *op in @[@"PostInfoByIdComments", @"Unknown"]) {
      NSArray *trees = Filter(comments, op, keywordComments)[@"data"][@"postInfoById"][@"commentForest"][@"trees"];
      Check(trees.count == 3, @"Hide comments with a keyword along with their replies");
      Check([trees[0][@"node"][@"content"][@"markdown"] isEqual:@"Top"] && [trees[0][@"childCount"] isEqual:@1],
            @"Lower the reply count of the comments above");
      Check([trees[1][@"node"][@"content"][@"markdown"] isEqual:@"Unrelated reply"], @"Keep other replies");
      Check([trees[2][@"node"][@"content"][@"markdown"] isEqual:@"Teslas are different"], @"Comments match whole words only");
      Check([Filter(comments, op, keywords) isEqual:comments], @"Comments are kept unless the comments switch is on");
      NSArray *placeheld = Filter(comments, op, keepReplies)[@"data"][@"postInfoById"][@"commentForest"][@"trees"];
      Check(placeheld.count == 7 && [placeheld[0][@"childCount"] isEqual:@4], @"Keep every reply when replies aren't hidden");
      Check([placeheld[1][@"node"][@"content"][@"markdown"] isEqual:@"Hidden by keyword filter"] &&
            placeheld[1][@"node"][@"authorInfo"] == NSNull.null &&
            [placeheld[1][@"node"][@"content"][@"richtext"] containsString:@"Hidden by keyword filter"],
            @"Swap a matching comment's text and author for a placeholder");
      Check([placeheld[2][@"node"][@"content"][@"markdown"] isEqual:@"Sorry to hear"], @"Keep its replies");
      Check([placeheld[5][@"node"][@"content"][@"markdown"] isEqual:@"Hidden by keyword filter"], @"Placehold every match");
    }
    RFSetFilterKeywords(@[]);
    Check([Filter(comments, @"PostInfoByIdComments", keywordComments) isEqual:comments], @"No keywords, no hidden comments");

    // RedGIFs: swap Reddit's silent copy for RedGIFs' own video.
    NSDictionary *(^RedgifsPost)(NSString *, NSString *) = ^NSDictionary *(NSString *postId, NSString *link) {
      return @{@"id": postId, @"domain": @"redgifs.com", @"url": link, @"media": @{
        @"typeHint": @"EMBED",
        @"video": @{@"url": link},
        @"download": @{@"url": @"https://packaged-media.redd.it/x/dl.mp4"},
        @"packagedMedia": @{
          @"muxedMp4s": @{@"high": @{@"url": @"https://packaged-media.redd.it/x/muxed-high.mp4"}, @"low": @{@"url": @"https://packaged-media.redd.it/x/muxed-low.mp4"}},
          @"playbackMp4s": @{@"permutations": @[@{@"source": @{@"url": @"https://packaged-media.redd.it/x/m2-res_844p.mp4", @"dimensions": @{@"width": @480}}}]}},
        @"streaming": @{@"hlsUrl": @"https://v.redd.it/x/HLSPlaylist.m3u8", @"isGif": @YES, @"scrubberMediaUrl": @"https://v.redd.it/x/CMAF_96.mp4"}}};
    };
    NSDictionary *redgifsDetails = @{@"data": @{@"postsInfoByIds": @[
      RedgifsPost(@"t3_r1", @"https://www.redgifs.com/watch/JovialRewardingEnglishsetter"),
      RedgifsPost(@"t3_r2", @"https://www.redgifs.com/watch/scientificsupportivelark?utm=x"),
      RedgifsPost(@"t3_r3", @"https://www.redgifs.com/watch/jovialrewardingenglishsetter"),
      @{@"id": @"t3_v", @"domain": @"v.redd.it", @"url": @"https://v.redd.it/abc", @"media": @{@"streaming": @{@"hlsUrl": @"keep", @"isGif": @NO}}},
      @{@"id": @"t3_l", @"domain": @"redgifs.com", @"url": @"https://www.redgifs.com/watch/nostream", @"media": NSNull.null},
    ]}};
    NSArray *redgifsIds = RFRedgifsIds(Data(redgifsDetails));
    Check([redgifsIds isEqual:(@[@"jovialrewardingenglishsetter", @"scientificsupportivelark"])],
          @"Find each RedGIFs video Reddit streams, once");
    Check(RFRedgifsIds(Data(Feed(keywordCards))) == nil, @"No RedGIFs, nothing to look up");
    NSDictionary *lookalikes = @{@"data": @{@"postsInfoByIds": @[
      RedgifsPost(@"t3_a", @"https://evilredgifs.com/watch/lookalikeone"),
      RedgifsPost(@"t3_b", @"https://redgifs.com.example.net/watch/lookaliketwo"),
      RedgifsPost(@"t3_c", @"https://redgifs.com/watch/barehost"),
    ]}};
    Check([RFRedgifsIds(Data(lookalikes)) isEqual:@[@"barehost"]], @"Only RedGIFs' own addresses count as RedGIFs");
    NSString *sound = @"https://media.redgifs.com/JovialRewardingEnglishsetter.mp4";
    NSDictionary *swapped = [NSJSONSerialization JSONObjectWithData:RFRedgifsResponse(Data(redgifsDetails), @{@"jovialrewardingenglishsetter": sound}) options:0 error:NULL];
    NSArray *swappedPosts = swapped[@"data"][@"postsInfoByIds"];
    for (NSUInteger i = 0; i < 3; i += 2) {
      NSDictionary *media = swappedPosts[i][@"media"];
      Check([media[@"streaming"][@"hlsUrl"] isEqual:sound] && [media[@"streaming"][@"isGif"] isEqual:@YES],
            @"Play RedGIFs' own video, still looping like a GIF");
      Check([media[@"download"][@"url"] isEqual:sound], @"Save the version with sound");
      NSDictionary *packaged = media[@"packagedMedia"];
      Check([packaged[@"muxedMp4s"][@"high"][@"url"] isEqual:sound] && [packaged[@"muxedMp4s"][@"low"][@"url"] isEqual:sound] &&
                [packaged[@"playbackMp4s"][@"permutations"][0][@"source"][@"url"] isEqual:sound] &&
                [packaged[@"playbackMp4s"][@"permutations"][0][@"source"][@"dimensions"][@"width"] isEqual:@480],
            @"Point Reddit's packaged MP4s at RedGIFs' own video too");
      Check([media[@"streaming"][@"scrubberMediaUrl"] hasPrefix:@"https://v.redd.it"], @"Keep Reddit's scrubbing previews");
    }
    Check([swappedPosts[1][@"media"][@"streaming"][@"hlsUrl"] hasPrefix:@"https://v.redd.it"], @"Keep Reddit's version when RedGIFs had nothing");
    Check([swappedPosts[3][@"media"][@"streaming"][@"hlsUrl"] isEqual:@"keep"], @"Leave other videos alone");
    Check(RFRedgifsResponse(Data(redgifsDetails), @{}) == nil, @"Nothing found, nothing changed");
    NSDictionary *cardFeed = Feed(@[@{@"__typename": @"CellGroup", @"cells": @[
      @{@"__typename": @"MetadataCell", @"mediaDomain": @"redgifs", @"mediaPath": @"https://www.redgifs.com/watch/jovialrewardingenglishsetter"},
      @{@"__typename": @"LegacyVideoCell", @"isGif": @YES, @"type": @"HLS", @"media": @{@"path": @"https://v.redd.it/x/HLSPlaylist.m3u8"}},
    ]}]);
    Check([RFRedgifsIds(Data(cardFeed)) isEqual:@[@"jovialrewardingenglishsetter"]], @"Find RedGIFs videos in card view");
    NSDictionary *cardCell = [NSJSONSerialization JSONObjectWithData:RFRedgifsResponse(Data(cardFeed), @{@"jovialrewardingenglishsetter": sound}) options:0 error:NULL][@"data"][@"homeV3"][@"elements"][@"edges"][0][@"node"][@"cells"][1];
    Check([cardCell[@"media"][@"path"] isEqual:sound] && [cardCell[@"isGif"] isEqual:@YES], @"Play RedGIFs' own video in card view");

    // Update check: versions from release tags
    Check([RFTweakVersionFromTag(@"v2026.43.0-1.3.1") isEqual:@"1.3.1"], @"Read RedditFilter's version from a release tag");
    Check([RFTweakVersionFromTag(@"v2026.43.0-1.3.2-beta2") isEqual:@"1.3.2-beta2"], @"Keep a beta suffix");
    Check(RFTweakVersionFromTag(@"v2026.43.0") == nil && RFTweakVersionFromTag(@"1.2.7") == nil,
          @"Ignore tags without RedditFilter's version");
    Check(RFVersionIsNewer(@"1.3.2", @"1.3.1") && RFVersionIsNewer(@"1.4", @"1.3.9") && RFVersionIsNewer(@"1.10.0", @"1.9.0"),
          @"Compare versions by number");
    Check(!RFVersionIsNewer(@"1.3.1", @"1.3.1") && !RFVersionIsNewer(@"1.3.0", @"1.3.1"), @"Same or older isn't an update");
    Check(RFVersionIsNewer(@"1.3.2", @"1.3.2-beta2") && RFVersionIsNewer(@"1.3.2-beta2", @"1.3.1") &&
              RFVersionIsNewer(@"1.3.2-beta10", @"1.3.2-beta2") && !RFVersionIsNewer(@"1.3.2-beta2", @"1.3.2"),
          @"Order betas before their release");
    Check(!RFVersionIsNewer(@"1.3.2", @"dev") && !RFVersionIsNewer(nil, @"1.3.1") && !RFVersionIsNewer(@"x", @"1.3.1"),
          @"Never offer an update to or from something that isn't a version");
    Check([RFRedditVersionFromTag(@"v2026.45.0-1.3.2") isEqual:@"2026.45.0"] && RFRedditVersionFromTag(@"v2026.43.0") == nil,
          @"Read Reddit's version from a release tag");
    Check(RFReleaseIsNewer(@"v2026.43.0-1.3.3", @"1.3.2", @"2026.43.0") &&
              RFReleaseIsNewer(@"v2026.41.0-1.3.3", @"1.3.2", @"2026.43.0"),
          @"A later RedditFilter is an update, whatever Reddit it's built for");
    Check(RFReleaseIsNewer(@"v2026.45.0-1.3.2", @"1.3.2", @"2026.43.0"),
          @"The same RedditFilter built for a later Reddit is an update");
    Check(!RFReleaseIsNewer(@"v2026.43.0-1.3.2", @"1.3.2", @"2026.43.0") &&
              !RFReleaseIsNewer(@"v2026.43.0-1.3.2", @"1.3.2", @"2026.45.0") &&
              !RFReleaseIsNewer(@"v2026.45.0-1.3.1", @"1.3.2", @"2026.43.0"),
          @"Same or older release, or an older RedditFilter for a later Reddit, isn't an update");
    Check(RFReleaseIsNewer(@"v2026.43.0-1.3.2", @"1.3.2-beta5", @"2026.43.0") &&
              !RFReleaseIsNewer(@"v2026.45.0-1.3.2", @"dev", @"2026.43.0") &&
              !RFReleaseIsNewer(@"v2026.45.0-1.3.2", @"1.3.2", nil) && !RFReleaseIsNewer(@"v2026.45.0", @"1.3.2", @"2026.43.0"),
          @"Betas update to their release; development builds, unknown Reddit versions and untagged releases don't");

    // Stats: one count per hidden item, and an item Reddit sends again isn't counted twice.
    RFStatsReset();
    NSDictionary *counted = Feed(@[
      @{@"__typename": @"CellGroup", @"id": @"ad1", @"adPayload": @{}, @"cells": @[@{@"__typename": @"TitleCell"}]},
      @{@"__typename": @"CellGroup", @"id": @"n1", @"cells": @[@{@"__typename": @"IndicatorsCell", @"indicators": @[@"NSFW"]}]},
      @{@"__typename": @"CellGroup", @"id": @"k1", @"cells": @[@{@"__typename": @"TitleCell", @"title": @"keep"}]},
    ]);
    RFPrefs adsAndNSFW = {.promoted = YES, .nsfw = YES};
    Filter(counted, @"HomeFeedSdui", adsAndNSFW);
    Filter(counted, @"HomeFeedSdui", adsAndNSFW);
    Filter(Post(@{@"pdpCommentsAds": @{@"adPosts": @[@{@"id": @"a1"}, @{@"id": @"a2"}]}}), @"PdpCommentsAds", ads);
    NSDictionary *stats = RFStatsSnapshot();
    NSArray *statCounts = stats[kRFStatsCounts];
    Check([statCounts[RFStatFeedAds] integerValue] == 1 && [statCounts[RFStatNSFW] integerValue] == 1,
          @"Count each hidden feed post once");
    Check([statCounts[RFStatCommentAds] integerValue] == 2, @"Count each comment ad");
    Check([statCounts[RFStatKeywordPosts] integerValue] == 0, @"Don't count posts that stay");
    Check([stats[kRFStatsDays][RFStatsDayKey([NSDate date])] integerValue] == 4, @"Add today's counts up");
    RFStatsReset();
    Check([[RFStatsSnapshot()[kRFStatsCounts] valueForKeyPath:@"@sum.self"] integerValue] == 0 &&
              [RFStatsSnapshot()[kRFStatsDays] count] == 0,
          @"Reset the stats");

    // Pinned comments: collapsed, but not the copy of a deleted post that Show removed pins itself.
    NSDictionary *(^pinned)(NSString *, BOOL, NSString *) = ^NSDictionary *(NSString *identifier, BOOL sticky, NSString *flair) {
      return @{@"node": @{@"__typename": @"Comment", @"id": identifier, @"isStickied": @(sticky), @"isInitiallyCollapsed": @NO,
                          @"authorFlair": flair ? @{@"text": flair} : NSNull.null}};
    };
    NSDictionary *pinnedPage = Post(@{@"commentForest": @{@"trees": @[pinned(@"t1_mod", YES, nil), pinned(@"t1_rfabc", YES, @"Recovered"),
                                                                     pinned(@"t1_rfreal", YES, nil), pinned(@"t1_plain", NO, nil)]}});
    RFPrefs collapsePinned = {.pinnedComments = YES};
    NSArray *pinnedStates = [Filter(pinnedPage, @"PostInfoByIdComments", collapsePinned)[@"data"][@"postInfoById"][@"commentForest"][@"trees"]
        valueForKeyPath:@"node.isInitiallyCollapsed"];
    Check([pinnedStates isEqual:(@[@YES, @NO, @YES, @NO])], @"Collapse pinned comments, except the recovered post");
    Check([Filter(pinnedPage, @"PostInfoByIdComments", off) isEqual:pinnedPage], @"Pinned comments off leaves them open");

    puts("All JSON filtering regression tests passed.");
  }
  return 0;
}
