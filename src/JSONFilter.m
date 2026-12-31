// JSONFilter.m
//
// Edits Reddit's GraphQL responses before the app sees them. See JSONFilter.h.
//
// Every lookup below is type-checked, so a JSON null (NSNull), a missing key,
// or a renamed key can never crash the app; the worst case is "nothing gets
// filtered" (which the debug menu will then show as a miss).

#import "JSONFilter.h"
#import "DebugMenu.h"
#import "RFStats.h"

static NSString *const kAutoModAccountId = @"t2_6l4z3";

#pragma mark - Type-safe helpers

static NSDictionary *RFDict(id value) { return [value isKindOfClass:NSDictionary.class] ? value : nil; }
static NSMutableDictionary *RFMutableDict(id value) {
  return [value isKindOfClass:NSMutableDictionary.class] ? value : nil;
}
static NSArray *RFArray(id value) { return [value isKindOfClass:NSArray.class] ? value : nil; }
static NSString *RFString(id value) { return [value isKindOfClass:NSString.class] ? value : nil; }
static BOOL RFTrue(id value) { return [value isKindOfClass:NSNumber.class] && [value boolValue]; }

// Like -valueForKeyPath:, but only walks dictionaries and returns nil (instead
// of throwing) when it hits a null or a missing key.
static id RFValueAtPath(id root, NSString *path) {
  id value = root;
  for (NSString *key in [path componentsSeparatedByString:@"."]) {
    value = [RFDict(value) objectForKey:key];
    if (!value) return nil;
  }
  return value;
}

BOOL RFPrefsAnyEnabled(RFPrefs p) {
  return p.promoted || p.recommended || p.nsfw || p.awards || p.scores || p.automod || p.pinnedComments || p.videosForYou || p.extraCards || p.keywords ||
         p.redgifsDirect || p.followingSort || p.classicCommentViewer || p.gamesTab;
}

#pragma mark - Counting what's hidden

// The ID of a post, comment or feed card, or of the node a { node: ... } wrapper holds. A card's
// groupId is its post's ID, so a card and the same post's details count once.
static NSString *RFItemId(id item) {
  NSDictionary *dict = RFDict(item);
  return RFString(dict[@"groupId"]) ?: RFString(dict[@"id"]) ?: RFString(RFDict(dict[@"node"])[@"id"]) ?:
         RFString(RFDict(dict[@"post"])[@"id"]);
}

static void RFCount(RFStat stat, id item) { RFStatsRecord(stat, RFItemId(item)); }

static void RFCountItems(RFStat stat, id items) {
  if (RFArray(items))
    for (id item in items) RFCount(stat, item);
  else if (items && items != NSNull.null)
    RFCount(stat, items);
}

#pragma mark - Filtering single objects

typedef struct {
  RFPrefs prefs;
  NSRegularExpression *keywords; // nil when there are no keywords
} RFContext;

#pragma mark - Keywords

static NSString *RFFolded(NSString *text) {
  NSString *folded = [text stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch
                                               locale:nil];
  return [folded stringByReplacingOccurrencesOfString:@"\u2019" withString:@"'"]; // curly apostrophe
}

static NSRegularExpression *gKeywordRegex;
// Rules in the keyword list that match a post's website or flair rather than its text (see RFPostRule).
static NSArray *gPostRules;
static NSObject *RFKeywordLock(void) {
  static NSObject *lock;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ lock = [NSObject new]; });
  return lock;
}

static NSRegularExpression *RFCurrentKeywords(RFPrefs prefs) {
  if (!prefs.keywords) return nil;
  @synchronized(RFKeywordLock()) {
    return gKeywordRegex;
  }
}

// Whole words: no letter or digit right before or after.
static NSString *RFWholeWordPattern(NSString *inner) {
  return [NSString stringWithFormat:@"(?<![\\p{L}\\p{N}])(?:%@)(?![\\p{L}\\p{N}])", inner];
}

// A phrase as a pattern: folded, escaped, and any run of spaces matching any whitespace.
static NSString *RFPhrasePattern(NSString *phrase) {
  NSArray *words = [RFFolded(phrase) componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
  NSMutableArray *escaped = [NSMutableArray array];
  for (NSString *word in words)
    if (word.length) [escaped addObject:[NSRegularExpression escapedPatternForString:word]];
  return [escaped componentsJoinedByString:@"\\s+"];
}

// A keyword entry that's a rule rather than words to look for:
//   site:example.com        posts linking to example.com or any of its subdomains
//   flair:Meme              posts whose flair has that word or phrase
//   r/gaming flair:Meme     the same, in r/gaming only (works with site: too)
// Returns nil for an ordinary keyword. Keys: "site" (a domain) or "flair" (a regex), and "subreddit".
NSDictionary *RFPostRule(NSString *entry) {
  NSString *text = [entry stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  NSString *subreddit = nil;
  NSString *lower = text.lowercaseString;
  if ([lower hasPrefix:@"r/"] || [lower hasPrefix:@"/r/"]) {
    NSRange space = [text rangeOfCharacterFromSet:NSCharacterSet.whitespaceCharacterSet];
    if (space.location == NSNotFound) return nil;
    subreddit = [[text substringToIndex:space.location] substringFromIndex:[lower hasPrefix:@"/"] ? 3 : 2].lowercaseString;
    text = [[text substringFromIndex:space.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    lower = text.lowercaseString;
    if (!subreddit.length) return nil;
  }
  NSMutableDictionary *rule = [NSMutableDictionary dictionary];
  if (subreddit) rule[@"subreddit"] = subreddit;
  if ([lower hasPrefix:@"site:"]) {
    NSString *site = [[lower substringFromIndex:5] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    for (NSString *prefix in @[ @"https://", @"http://", @"www." ])
      if ([site hasPrefix:prefix]) site = [site substringFromIndex:prefix.length];
    site = [site componentsSeparatedByString:@"/"].firstObject;
    if (!site.length || [site rangeOfCharacterFromSet:NSCharacterSet.whitespaceCharacterSet].location != NSNotFound) return nil;
    rule[@"site"] = site;
    return rule;
  }
  if ([lower hasPrefix:@"flair:"]) {
    NSString *pattern = RFPhrasePattern([text substringFromIndex:6]);
    NSRegularExpression *regex = pattern.length
        ? [NSRegularExpression regularExpressionWithPattern:RFWholeWordPattern(pattern) options:0 error:NULL]
        : nil;
    if (!regex) return nil;
    rule[@"flair"] = regex;
    return rule;
  }
  return nil;
}

static BOOL RFPostMatchesRule(NSDictionary *post, NSDictionary *rule) {
  NSString *subreddit = rule[@"subreddit"];
  if (subreddit && ![RFString(RFDict(post[@"subreddit"])[@"name"]).lowercaseString isEqualToString:subreddit]) return NO;
  NSString *site = rule[@"site"];
  if (site) {
    NSString *domain = RFString(post[@"domain"]).lowercaseString;
    if ([domain hasPrefix:@"www."]) domain = [domain substringFromIndex:4];
    return [domain isEqualToString:site] || [domain hasSuffix:[@"." stringByAppendingString:site]];
  }
  NSRegularExpression *flair = rule[@"flair"];
  NSString *text = RFString(RFDict(post[@"flair"])[@"text"]);
  if (!flair || !text.length) return NO;
  NSString *folded = RFFolded(text);
  return [flair firstMatchInString:folded options:0 range:NSMakeRange(0, folded.length)] != nil;
}

static NSArray *RFCurrentPostRules(RFPrefs prefs) {
  if (!prefs.keywords) return nil;
  @synchronized(RFKeywordLock()) {
    return gPostRules;
  }
}

static BOOL RFPostMatchesRules(NSDictionary *post, NSArray *rules) {
  for (NSDictionary *rule in rules)
    if (RFPostMatchesRule(post, rule)) return YES;
  return NO;
}

void RFSetFilterKeywords(NSArray<NSString *> *keywords) {
  NSMutableArray *patterns = [NSMutableArray array];
  NSMutableArray *rules = [NSMutableArray array];
  for (id keyword in keywords) {
    NSString *trimmed = [RFString(keyword) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length) continue;
    NSDictionary *rule = RFPostRule(trimmed);
    if (rule) {
      [rules addObject:rule];
      continue;
    }
    NSString *pattern = RFPhrasePattern(trimmed);
    if (pattern.length) [patterns addObject:pattern];
  }
  NSRegularExpression *regex =
      patterns.count ? [NSRegularExpression regularExpressionWithPattern:RFWholeWordPattern([patterns componentsJoinedByString:@"|"])
                                                                options:0
                                                                  error:NULL]
                     : nil;
  @synchronized(RFKeywordLock()) {
    gKeywordRegex = regex;
    gPostRules = rules.count ? rules : nil;
  }
}

// Post text shown in a feed card: titles (also nested in thumbnail and ad cells)
// and the body preview.
static void RFCollectPostText(id object, NSMutableArray<NSString *> *texts) {
  if (RFArray(object)) {
    for (id item in object) RFCollectPostText(item, texts);
    return;
  }
  NSDictionary *dict = RFDict(object);
  if (!dict) return;
  NSString *title = RFString(dict[@"title"]);
  if (title) [texts addObject:title];
  if ([RFString(dict[@"__typename"]) isEqualToString:@"PreviewTextCell"] && RFString(dict[@"text"]))
    [texts addObject:dict[@"text"]];
  for (NSString *key in @[ @"titleCell", @"previewTextCell" ]) RFCollectPostText(dict[key], texts);
}

static BOOL RFTextsMatchKeywords(NSArray<NSString *> *texts, NSRegularExpression *regex) {
  for (NSString *text in texts) {
    NSString *folded = RFFolded(text);
    if ([regex firstMatchInString:folded options:0 range:NSMakeRange(0, folded.length)]) return YES;
  }
  return NO;
}

static BOOL RFMatchesKeywords(NSArray *cells, NSRegularExpression *regex) {
  NSMutableArray<NSString *> *texts = [NSMutableArray array];
  RFCollectPostText(cells, texts);
  return RFTextsMatchKeywords(texts, regex);
}

// Markdown links show their label, not where they go: "[here](https://example.com/cat)" -> "[here]".
static NSString *RFWithoutLinkTargets(NSString *markdown) {
  if (![markdown containsString:@"]("]) return markdown;
  static NSRegularExpression *regex;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    // "](url)" or "](url "title")"
    regex = [NSRegularExpression regularExpressionWithPattern:@"\\]\\([^)\\s]*(?:\\s+\"[^\"]*\")?\\)" options:0 error:NULL];
  });
  return [regex stringByReplacingMatchesInString:markdown
                                         options:0
                                           range:NSMakeRange(0, markdown.length)
                                    withTemplate:@"]"];
}

// The text without the line Show removed puts above it ("Removed by moderators", ArchiveRestore.m), which
// isn't the author's.
static NSString *RFWithoutArchiveLabel(NSString *markdown) {
  static NSRegularExpression *label;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    label = [NSRegularExpression
        regularExpressionWithPattern:@"^\\*(?:Deleted(?: post)?|Removed(?: by (?:moderators|AutoModerator|Reddit))?)"
                                     @"(?: \u00b7 (?:Recovered|Not in the archive))?\\*(?:\n\n|$)"
                             options:0
                               error:NULL];
  });
  if (![markdown hasPrefix:@"*"]) return markdown;
  return [label stringByReplacingMatchesInString:markdown options:0 range:NSMakeRange(0, markdown.length) withTemplate:@""];
}

// The full text of a post or comment: its title (posts only) and its whole body.
static BOOL RFContentMatchesKeywords(NSDictionary *node, NSRegularExpression *regex) {
  NSMutableArray<NSString *> *texts = [NSMutableArray array];
  NSString *title = RFString(node[@"title"]);
  if (title) [texts addObject:title];
  NSDictionary *content = RFDict(node[@"content"]);
  NSString *body = RFString(content[@"markdown"]) ?: RFString(content[@"preview"]);
  if (body) [texts addObject:RFWithoutLinkTargets(RFWithoutArchiveLabel(body))];
  return RFTextsMatchKeywords(texts, regex);
}

// New feed cards keep their NSFW marker in an IndicatorsCell, sometimes nested
// inside a title, thumbnail, or video cell.
static BOOL RFHasNSFWIndicator(id object) {
  NSDictionary *cell = RFDict(object);
  for (id value in @[ cell ?: @{}, RFDict(cell[@"indicatorsCell"]) ?: @{} ])
    for (id indicator in RFArray(RFDict(value)[@"indicators"])) {
      NSString *text = RFString(indicator);
      if (text && [text rangeOfString:@"nsfw" options:NSCaseInsensitiveSearch].location != NSNotFound)
        return YES;
    }
  return NO;
}

// The copy of a deleted post that Show removed pins above its comments (ArchiveRestore.m).
static BOOL RFIsArchivedPostComment(NSDictionary *comment) {
  return [RFString(comment[@"id"]) hasPrefix:@"t1_rf"] &&
         [RFString(RFDict(comment[@"authorFlair"])[@"text"]) isEqualToString:@"Recovered"];
}

// Hides a post's feed card by emptying it: a card without cells takes no space. Its IDs are changed too, so
// they're no longer a post's. The app keeps a list of the feed's posts, and swiping sideways on a post page
// opens the next one on it, so an ad or hidden post that kept its ID would still come up there.
static void RFHideCard(NSMutableDictionary *card) {
  for (NSString *key in @[ @"id", @"groupId" ])
    if (RFString(card[key]) && ![card[key] hasPrefix:kRFHiddenCardPrefix]) // hidden already: leave its IDs
      card[key] = [kRFHiddenCardPrefix stringByAppendingString:card[key]];
  card[@"cells"] = @[];
  if (card[@"adPayload"]) card[@"adPayload"] = NSNull.null; // as on any other post's card
}

// Ads carry an adPayload. A crosspost shows another post's card inside its own, which has one too.
static BOOL RFIsAdCard(NSDictionary *card) {
  if (RFDict(card[@"adPayload"])) return YES;
  for (id cell in RFArray(card[@"cells"]))
    if (RFDict(RFDict(RFDict(cell)[@"innerPost"])[@"adPayload"])) return YES;
  return NO;
}

// Returns YES if it changed anything.
static BOOL RFFilterNode(id object, const RFContext *ctx) {
  NSMutableDictionary *node = RFMutableDict(object);
  NSString *type = RFString(node[@"__typename"]);
  if (!type) return NO;
  RFPrefs p = ctx->prefs;
  BOOL changed = NO;

  BOOL isPost = [type isEqualToString:@"SubredditPost"];
  if (isPost || [type isEqualToString:@"Comment"]) {
    if (p.awards) {
      node[@"awardings"] = @[];
      node[@"isGildable"] = @NO;
      changed = YES;
    }
    if (p.scores) {
      node[@"isScoreHidden"] = @YES;
      changed = YES;
    }
    if (isPost && p.nsfw && RFTrue(node[@"isNsfw"])) {
      RFCount(RFStatNSFW, node);
      node[@"isHidden"] = @YES;
      changed = YES;
    }
    if (!isPost && p.automod &&
        [RFString(RFDict(node[@"authorInfo"])[@"id"]) isEqualToString:kAutoModAccountId]) {
      node[@"isInitiallyCollapsed"] = @YES;
      changed = YES;
    }
    if (!isPost && p.pinnedComments && RFTrue(node[@"isStickied"]) && !RFIsArchivedPostComment(node)) {
      node[@"isInitiallyCollapsed"] = @YES;
      changed = YES;
    }
    return changed;
  }

  if ([type isEqualToString:@"AdPost"]) {
    if (!p.promoted) return NO;
    RFCount(RFStatFeedAds, node);
    node[@"isHidden"] = @YES;
    return YES;
  }

  if (![type isEqualToString:@"CellGroup"]) return NO;

  // Promoted: emptying the cells hides the whole post.
  if (p.promoted && RFIsAdCard(node)) {
    RFCount(RFStatFeedAds, node);
    RFHideCard(node);
    return YES;
  }

  if (ctx->keywords && RFMatchesKeywords(RFArray(node[@"cells"]), ctx->keywords)) {
    RFCount(RFStatKeywordPosts, node);
    RFHideCard(node);
    return YES;
  }

  // Feed posts aren't checked for recommendations. Since 2026.43 the For You feed is
  // almost all recommendations (subscriptions moved to Following), so hiding them
  // emptied the feed and stopped it loading more pages.

  if (p.nsfw) {
    for (id cell in RFArray(node[@"cells"])) {
      if (!RFHasNSFWIndicator(cell)) continue;
      RFCount(RFStatNSFW, node);
      RFHideCard(node);
      return YES;
    }
  }

  if (p.awards || p.scores) {
    for (id item in RFArray(node[@"cells"])) {
      NSMutableDictionary *cell = RFMutableDict(item);
      if (![RFString(cell[@"__typename"]) isEqualToString:@"ActionCell"]) continue;
      if (p.awards) {
        cell[@"isAwardHidden"] = @YES;
        [RFMutableDict(cell[@"goldenUpvoteInfo"]) setObject:@NO forKey:@"isGildable"];
      }
      if (p.scores) cell[@"isScoreHidden"] = @YES;
      changed = YES;
    }
  }
  return changed;
}

// An array of nodes, e.g. postsInfoByIds.
static BOOL RFFilterNodes(NSArray *nodes, const RFContext *ctx) {
  BOOL changed = NO;
  for (id node in nodes) changed |= RFFilterNode(node, ctx);
  return changed;
}

// The "Videos for you" carousel: a PostCarousel feed element of type VIDEO_RECOMMENDATIONS.
static BOOL RFIsVideosForYou(id node) {
  NSDictionary *carousel = RFDict(node);
  return [RFString(carousel[@"__typename"]) isEqualToString:@"PostCarousel"] &&
         [RFString(carousel[@"type"]) isEqualToString:@"VIDEO_RECOMMENDATIONS"];
}

// Feed cards that aren't posts: suggested communities, promos and surveys. They can be the feed
// element itself or a cell of an otherwise empty card. Other carousels of posts count too; Videos
// for you has its own switch.
static BOOL RFIsExtraFeedCardType(NSString *type) {
  static NSSet *types;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    types = [NSSet setWithArray:@[
      @"CarouselCommunityRecommendationsFeedUnit", @"CommunityRecommendationsUnitCell", @"MerchandisingUnitCell",
      @"FeedSurvey"
    ]];
  });
  return type && [types containsObject:type];
}

// Every post card has an ActionCell, the row with the vote buttons.
static BOOL RFCellsIncludePost(NSArray *cells) {
  for (id cell in cells)
    if ([RFString(RFDict(cell)[@"__typename"]) isEqualToString:@"ActionCell"]) return YES;
  return NO;
}

static BOOL RFIsExtraFeedCard(id node) {
  NSDictionary *card = RFDict(node);
  NSString *type = RFString(card[@"__typename"]);
  if (RFIsExtraFeedCardType(type)) return YES;
  if ([type isEqualToString:@"PostCarousel"]) return !RFIsVideosForYou(card);
  NSArray *cells = RFArray(card[@"cells"]);
  if (![type isEqualToString:@"CellGroup"] || RFCellsIncludePost(cells)) return NO;
  for (id cell in cells)
    if (RFIsExtraFeedCardType(RFString(RFDict(cell)[@"__typename"]))) return YES;
  return NO;
}

// Some feed cards hold the whole post, title and full text included.
static BOOL RFIsKeywordPostPreview(id node, const RFContext *ctx) {
  NSDictionary *preview = RFDict(node);
  return ctx->keywords && [RFString(preview[@"__typename"]) isEqualToString:@"PostPreviewComponent"] &&
         RFContentMatchesKeywords(RFDict(preview[@"post"]), ctx->keywords);
}

// A short list of posts in one feed card (FeedCollectionComponent, new in 2026.50 and behind an
// experiment). Each post only has the fields the list shows, so there's no text or flair to check.
// Returns YES if it changed anything; `empty` is set when none of its posts are left.
static BOOL RFFilterCollection(NSMutableDictionary *collection, const RFContext *ctx, BOOL *empty) {
  NSArray *items = RFArray(collection[@"items"]);
  if (!items.count || ![RFString(collection[@"__typename"]) isEqualToString:@"FeedCollectionComponent"]) return NO;
  NSArray *rules = RFCurrentPostRules(ctx->prefs);
  NSMutableArray *kept = [NSMutableArray arrayWithCapacity:items.count];
  BOOL changed = NO;
  for (id item in items) {
    NSMutableDictionary *post = RFMutableDict(RFDict(item)[@"post"]);
    if (post && ctx->prefs.nsfw && RFTrue(post[@"isNsfw"])) {
      RFCount(RFStatNSFW, post);
      continue;
    }
    NSMutableDictionary *linked = [post mutableCopy];
    // Rules look at a post's domain, which isn't asked for here. A text post's address is its own page.
    if (rules && !RFTrue(post[@"isSelfPost"])) linked[@"domain"] = [NSURL URLWithString:RFString(post[@"url"]) ?: @""].host;
    if (post && ((ctx->keywords && RFContentMatchesKeywords(post, ctx->keywords)) || RFPostMatchesRules(linked, rules))) {
      RFCount(RFStatKeywordPosts, post);
      continue;
    }
    if (post && ctx->prefs.scores) {
      post[@"isScoreHidden"] = @YES;
      changed = YES;
    }
    [kept addObject:item];
  }
  if (kept.count == items.count) return changed;
  collection[@"items"] = kept;
  *empty = !kept.count;
  return YES;
}

// The fields of a real post card (CellGroup) among the edges, to build an empty one with. Reddit's parser
// drops the whole page if a card lacks a field its query asks for (2026.45 added aiDisclosure), so the
// card copies whatever the page's own cards have.
static NSArray<NSString *> *RFCardFields(NSArray *edges) {
  for (id edge in edges) {
    NSDictionary *node = RFDict(RFDict(edge)[@"node"]);
    if ([RFString(node[@"__typename"]) isEqualToString:@"CellGroup"] && RFArray(node[@"cells"])) return node.allKeys;
  }
  return nil;
}

// Swaps a feed element for an empty post card, the same thing the other filters leave behind for a
// hidden post. Removing the element, or emptying it in place, can stop the feed loading more posts.
// `fields`: a real card's fields (each left null), or nil for the known ones.
static NSDictionary *RFEmptyCard(NSDictionary *element, NSArray<NSString *> *fields) {
  NSString *identifier = [kRFHiddenCardPrefix stringByAppendingString:RFString(element[@"id"]) ?: @"video_in_feed_unit"];
  NSMutableDictionary *card = [NSMutableDictionary dictionary];
  for (NSString *field in fields ?: @[ @"adPayload", @"recommendationContext", @"aiDisclosure" ]) card[field] = NSNull.null;
  [card addEntriesFromDictionary:@{
    @"__typename" : @"CellGroup",
    @"id" : identifier,
    @"groupId" : identifier,
    @"cells" : @[],
  }];
  return card;
}

static BOOL RFFilterUnitPosts(id unit, const RFContext *ctx);

// An array of { node: ... } wrappers: feed edges and comment trees.
static BOOL RFFilterEdges(NSArray *edges, const RFContext *ctx) {
  BOOL changed = NO;
  NSArray<NSString *> *fields = nil;
  BOOL fieldsRead = NO;
  for (id edge in edges) {
    NSMutableDictionary *wrapper = RFMutableDict(edge);
    BOOL videos = wrapper && ctx->prefs.videosForYou && RFIsVideosForYou(wrapper[@"node"]);
    BOOL extra = wrapper && ctx->prefs.extraCards && RFIsExtraFeedCard(wrapper[@"node"]);
    BOOL emptied = NO; // its posts are counted one by one
    if (wrapper && !videos && !extra) changed |= RFFilterCollection(RFMutableDict(wrapper[@"node"]), ctx, &emptied);
    if (videos || extra || emptied || (wrapper && RFIsKeywordPostPreview(wrapper[@"node"], ctx))) {
      if (!emptied) RFCount(videos ? RFStatVideosForYou : extra ? RFStatExtraCards : RFStatKeywordPosts, wrapper[@"node"]);
      if (!fieldsRead) {
        fields = RFCardFields(edges);
        fieldsRead = YES;
      }
      wrapper[@"node"] = RFEmptyCard(wrapper[@"node"], fields);
      changed = YES;
      continue;
    }
    // Promoted cards are swapped for an empty card with a redditfilter- id, not just emptied in place:
    // the pager between posts takes every edge's id (CellGroup ids are base64 of the post's t3_ id), so
    // an ad whose cells are gone still shows up when swiping on. RFEmptyCard's id decodes to no post.
    NSDictionary *edgeNode = RFDict(wrapper[@"node"]);
    NSString *edgeType = RFString(edgeNode[@"__typename"]);
    if (wrapper && !videos && !extra && !emptied && ctx->prefs.promoted && edgeNode &&
        ([edgeType isEqualToString:@"AdPost"] ||
         ([edgeType isEqualToString:@"CellGroup"] && RFDict(edgeNode[@"adPayload"])))) {
      RFCount(RFStatFeedAds, edgeNode);
      if (!fieldsRead) {
        fields = RFCardFields(edges);
        fieldsRead = YES;
      }
      wrapper[@"node"] = RFEmptyCard(edgeNode, fields);
      changed = YES;
      continue;
    }
    changed |= RFFilterNode(RFDict(edge)[@"node"], ctx);
    changed |= RFFilterUnitPosts(RFDict(edge)[@"node"], ctx);
  }
  return changed;
}

// Some units hold a feed of their own, e.g. the related posts at the end of a post page.
static BOOL RFFilterUnitPosts(id unit, const RFContext *ctx) {
  return RFFilterEdges(RFArray(RFDict(RFDict(unit)[@"components"])[@"edges"]), ctx);
}

static NSString *const kRFHiddenCommentText = @"Hidden by keyword filter";

// Keeps the comment's place in the thread so its replies still show, but without its text or author.
static void RFMakePlaceholderComment(NSMutableDictionary *comment) {
  NSString *richtext = [NSString stringWithFormat:@"{\"document\":[{\"c\":[{\"e\":\"text\",\"t\":\"%@\"}],\"e\":\"par\"}]}",
                                                  kRFHiddenCommentText];
  NSMutableDictionary *content = [RFDict(comment[@"content"]) mutableCopy] ?: [NSMutableDictionary dictionary];
  [content addEntriesFromDictionary:@{
    @"markdown" : kRFHiddenCommentText,
    @"preview" : kRFHiddenCommentText,
    @"richtext" : richtext,
    @"richtextMedia" : @[],
  }];
  comment[@"content"] = content;
  comment[@"authorInfo"] = NSNull.null;
  comment[@"authorFlair"] = NSNull.null;
  comment[@"authorCommunityBadge"] = NSNull.null;
}

// Comments come as a flat list in display order, each with its depth. A hidden comment takes its
// replies with it, and the reply counts of the comments above it go down to match. With
// keywordCommentReplies off, it's swapped for a placeholder instead and its replies stay.
static BOOL RFHideKeywordComments(NSMutableDictionary *forest, const RFContext *ctx) {
  NSArray *trees = RFArray(forest[@"trees"]);
  if (!ctx->prefs.keywordComments || !ctx->keywords || !trees) return NO;
  NSMutableArray *kept = [NSMutableArray arrayWithCapacity:trees.count];
  NSMutableArray<NSMutableDictionary *> *parents = [NSMutableArray array]; // kept comments above this one
  NSInteger hiddenDepth = -1; // depth of the hidden comment whose replies are being skipped
  BOOL replaced = NO;
  for (id edge in trees) {
    NSMutableDictionary *tree = RFMutableDict(edge);
    id depthValue = tree[@"depth"];
    if (![depthValue isKindOfClass:NSNumber.class]) { // can't tell where it belongs: keep it
      [kept addObject:edge];
      hiddenDepth = -1;
      continue;
    }
    NSInteger depth = [depthValue integerValue];
    while (parents.count && [parents.lastObject[@"depth"] integerValue] >= depth) [parents removeLastObject];

    BOOL hide = hiddenDepth >= 0 && depth > hiddenDepth;
    if (!hide) {
      hiddenDepth = -1;
      NSDictionary *node = RFDict(tree[@"node"]);
      if ([RFString(node[@"__typename"]) isEqualToString:@"Comment"] &&
          RFContentMatchesKeywords(node, ctx->keywords)) {
        NSMutableDictionary *comment = RFMutableDict(node);
        RFCount(RFStatKeywordComments, node);
        if (!ctx->prefs.keywordCommentReplies && comment) {
          RFMakePlaceholderComment(comment);
          replaced = YES;
          [kept addObject:edge];
          [parents addObject:tree];
          continue;
        }
        hide = YES;
        hiddenDepth = depth;
      }
    }
    if (hide) {
      if (depth > hiddenDepth) RFCount(RFStatKeywordComments, tree[@"node"]); // a reply hidden with it
      for (NSMutableDictionary *parent in parents) {
        id count = parent[@"childCount"];
        if ([count isKindOfClass:NSNumber.class] && [count integerValue] > 0)
          parent[@"childCount"] = @([count integerValue] - 1);
      }
      continue;
    }
    [kept addObject:edge];
    if (tree) [parents addObject:tree];
  }
  if (kept.count == trees.count) return replaced;
  forest[@"trees"] = kept;
  return YES;
}

static BOOL RFClearKeys(NSMutableDictionary *dict, NSArray *keys, RFStat stat) {
  BOOL changed = NO;
  for (NSString *key in keys) {
    if (![dict objectForKey:key]) continue;
    RFCountItems(stat, dict[key]);
    [dict setObject:@[] forKey:key];
    changed = YES;
  }
  return changed;
}

// Older responses use an array; newer ones wrap adPosts in a PdpAds object.
// Keep the wrapper and pagination fields so Apollo can still decode the response.
static BOOL RFClearAdKeys(NSMutableDictionary *dict, NSArray *keys) {
  BOOL changed = NO;
  for (NSString *key in keys) {
    id ads = dict[key];
    if (RFArray(ads)) {
      RFCountItems(RFStatCommentAds, ads);
      dict[key] = @[];
      changed = YES;
    } else if (RFMutableDict(ads) && RFArray(ads[@"adPosts"])) {
      RFCountItems(RFStatCommentAds, ads[@"adPosts"]);
      ads[@"adPosts"] = @[];
      changed = YES;
    }
  }
  return changed;
}

static BOOL RFFilterPostExtras(NSMutableDictionary *root, const RFContext *ctx) {
  BOOL changed = NO;
  NSMutableDictionary *components = RFMutableDict(RFValueAtPath(root, @"detailComponents.components"));
  NSArray *edges = RFArray(components[@"edges"]);
  // Diagnostics: parts RedditFilter doesn't know could be a new kind of ad.
  if (RFDiagnosticsEnabled()) {
    static NSSet *known;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
      known = [NSSet setWithArray:@[
        @"RelatedPostsFeedUnit", @"RelatedAnswersFeedUnit", @"RelatedCommunitiesFeedUnit", @"CommentForestHeaderFeedUnit",
        @"CommentForestEmptyStateFeedUnit", @"CommentTreeFeedUnit", @"NavigationCTAFeedUnit", @"CommentForestPlaceholderFeedElement",
        @"ConversationAdFeedUnit", @"ConversationAdPlaceholderFeedUnit",
        @"InlineContinuationFeedUnit" // 2026.50: the row that loads more
      ]];
    });
    for (id edge in edges) {
      NSString *type = RFString(RFValueAtPath(edge, @"node.__typename"));
      if (type.length) [[RFSchemaDebug shared] recordPostPartType:type known:[known containsObject:type]];
    }
  }
  if ((ctx->prefs.recommended || ctx->prefs.promoted) && edges) {
    NSArray *filtered = [edges filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id edge, NSDictionary *bindings) {
      NSString *type = RFString(RFValueAtPath(edge, @"node.__typename"));
      // Related answers, and the related posts Reddit can show at the end of the comments.
      if (ctx->prefs.recommended &&
          ([type isEqualToString:@"RelatedAnswersFeedUnit"] || [type isEqualToString:@"RelatedPostsFeedUnit"])) {
        RFCount(RFStatRecommended, edge);
        return NO;
      }
      // Since 2026.48 the post page can ask for conversation ads (and a placeholder for one) here too.
      if (ctx->prefs.promoted && ([type isEqualToString:@"ConversationAdFeedUnit"] || [type isEqualToString:@"ConversationAdPlaceholderFeedUnit"])) {
        RFCount(RFStatCommentAds, edge);
        return NO;
      }
      return YES;
    }]];
    if (filtered.count != edges.count) {
      components[@"edges"] = filtered;
      changed = YES;
    }
  }
  // Related posts that are left are full post cards, which can be ads like any others.
  for (id edge in RFArray(components[@"edges"])) changed |= RFFilterUnitPosts(RFDict(edge)[@"node"], ctx);
  NSArray *highlights = RFArray(root[@"highlightedPosts"]);
  if (ctx->prefs.nsfw && highlights) {
    NSArray *filtered = [highlights filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id item, NSDictionary *bindings) {
      if (!RFTrue(RFValueAtPath(item, @"post.isNsfw"))) return YES;
      RFCount(RFStatNSFW, item);
      return NO;
    }]];
    if (filtered.count != highlights.count) {
      root[@"highlightedPosts"] = filtered;
      changed = YES;
    }
  }
  return changed;
}

#pragma mark - Search

// An ad among search results: a SearchAdPost card wrapping an AdPost. Results are edges at
// search.dynamic.components.main.edges, and most are in a SearchListComponent there, as its children
// (Reddit 2026.46). Matched by type rather than path, so it still works if the results move. A result can
// also be shown as a feed card, which has a feed ad's adPayload.
static BOOL RFIsSearchAd(id item) {
  NSDictionary *card = RFDict(item);
  NSDictionary *node = RFDict(card[@"node"]) ?: card;
  return [RFString(node[@"__typename"]) isEqualToString:@"SearchAdPost"] ||
         [RFString(RFDict(node[@"post"])[@"__typename"]) isEqualToString:@"AdPost"] ||
         RFIsAdCard(RFDict(RFDict(node[@"presentation"])[@"cellGroup"]));
}

// Removes search ad cards from every list of results in a search response. Removed rather than emptied:
// search sections are plain lists, so there's no card shape to keep.
static BOOL RFDropSearchAds(id object) {
  BOOL changed = NO;
  if (RFArray(object)) {
    for (id item in object) changed |= RFDropSearchAds(item);
    return changed;
  }
  NSMutableDictionary *dict = RFMutableDict(object);
  if (!dict) return NO;
  for (NSString *key in @[ @"edges", @"children" ]) {
    NSArray *results = RFArray(dict[key]);
    if (!results) continue;
    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:results.count];
    for (id result in results) {
      if (RFIsSearchAd(result)) {
        RFCount(RFStatFeedAds, RFDict(RFDict(result)[@"node"]) ?: result);
        continue;
      }
      [kept addObject:result];
    }
    if (kept.count != results.count) {
      dict[key] = kept;
      changed = YES;
    }
  }
  for (id value in dict.allValues) changed |= RFDropSearchAds(value);
  return changed;
}

#pragma mark - Media viewer

// The full-screen viewer's next posts, at <feed>.elements.edges. It skips the ads RFFilterGeneric marks
// hidden; they're taken out of the list as well, in case it stops doing that.
static BOOL RFDropHiddenMediaAds(NSDictionary *payload) {
  BOOL changed = NO;
  for (id feed in payload.allValues) {
    NSMutableDictionary *elements = RFMutableDict(RFDict(feed)[@"elements"]);
    NSArray *edges = RFArray(elements[@"edges"]);
    if (!edges) continue;
    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:edges.count];
    for (id edge in edges) {
      NSDictionary *node = RFDict(RFDict(edge)[@"node"]);
      if (![RFString(node[@"__typename"]) isEqualToString:@"AdPost"] || !RFTrue(node[@"isHidden"])) [kept addObject:edge];
    }
    if (kept.count == edges.count) continue;
    elements[@"edges"] = kept;
    changed = YES;
  }
  return changed;
}

#pragma mark - Filtering whole responses

// Schema-agnostic fallback for operations without a fast path, or when a fast
// path stops resolving (e.g. Reddit renames homeV3 to homeV4).
static BOOL RFFilterGeneric(NSDictionary *payload, const RFContext *ctx) {
  BOOL changed = NO;
  for (id root in payload.allValues) {
    if (RFArray(root)) {
      changed |= RFFilterNodes(root, ctx);
      continue;
    }
    NSMutableDictionary *dict = RFMutableDict(root);
    if (!dict) continue;

    // Feeds: <root>.<any key>.edges. Every key is checked because dictionary
    // order is random and nearly every object also has a __typename key.
    // A post's Perspectives are one level further in: <root>.<any key>.feed.edges.
    for (id child in dict.allValues) {
      changed |= RFFilterEdges(RFArray(RFDict(child)[@"edges"]), ctx);
      changed |= RFFilterEdges(RFArray(RFDict(RFDict(child)[@"feed"])[@"edges"]), ctx);
    }

    // Comments: <root>.commentForest.trees
    changed |= RFFilterEdges(RFArray(RFValueAtPath(dict, @"commentForest.trees")), ctx);
    changed |= RFHideKeywordComments(RFMutableDict(dict[@"commentForest"]), ctx);

    if (ctx->prefs.promoted)
      changed |= RFClearAdKeys(dict, @[ @"commentsPageAds", @"commentTreeAds", @"pdpCommentsAds" ]);
    if (ctx->prefs.recommended) changed |= RFClearKeys(dict, @[ @"recommendations" ], RFStatRecommended);
    changed |= RFFilterPostExtras(dict, ctx);
  }
  return changed;
}

// Operations whose data lives in one fixed list. If the path stops resolving,
// the generic filter takes over and the debug menu records a miss.
typedef struct {
  __unsafe_unretained NSString *operation;
  __unsafe_unretained NSString *path;
  RFSchemaSig signature;
  BOOL isEdges; // YES: list of { node: ... }, NO: list of nodes
} RFFastPath;

static const RFFastPath kFastPaths[] = {
    {@"HomeFeedSdui", @"data.homeV3.elements.edges", RFSchemaSigEdges, YES},
    {@"PopularFeedSdui", @"data.popularV3.elements.edges", RFSchemaSigEdges, YES},
    {@"FollowingFeed", @"data.homeV3.elements.edges", RFSchemaSigEdges, YES},
    {@"FeedPostDetailsByIds", @"data.postsInfoByIds", RFSchemaSigNodeArray, NO},
};

static BOOL RFFilterPostInfo(NSMutableDictionary *json, NSDictionary *payload, const RFContext *ctx) {
  id raw = payload[@"postInfoById"];
  if (raw == [NSNull null]) return NO; // deleted/removed post: nothing to do
  NSMutableDictionary *post = RFMutableDict(raw);
  id forest = post[@"commentForest"];
  NSArray *trees = RFArray(RFDict(forest)[@"trees"]);
  // A post with zero comments has no commentForest at all; that still counts as a hit.
  BOOL resolved = trees || (post && (!forest || forest == [NSNull null]));
  RF_RECORD_SCHEMA(@"PostInfoById", @"data.postInfoById.commentForest.trees", resolved, json, RFSchemaSigTrees);

  BOOL changed = resolved ? RFFilterEdges(trees, ctx) : RFFilterGeneric(payload, ctx);
  if (resolved) changed |= RFHideKeywordComments(RFMutableDict(forest), ctx);
  changed |= RFFilterNode(post, ctx);
  if (ctx->prefs.promoted)
    changed |= RFClearAdKeys(post, @[ @"commentsPageAds", @"commentTreeAds", @"pdpCommentsAds" ]);
  changed |= RFFilterPostExtras(post, ctx);
  return changed;
}

static BOOL RFFilterCommentAds(NSMutableDictionary *json, NSDictionary *payload, const RFContext *ctx) {
  NSMutableDictionary *container = nil;
  for (id value in payload.allValues) {
    NSMutableDictionary *dict = RFMutableDict(value);
    if ([dict objectForKey:@"pdpCommentsAds"]) {
      container = dict;
      break;
    }
  }
  RF_RECORD_SCHEMA(@"PdpCommentsAds", @"data.*.pdpCommentsAds", container != nil, json, RFSchemaSigCommentsAds);
  if (!ctx->prefs.promoted) return NO;
  if (!container) return RFFilterGeneric(payload, ctx);
  return RFClearAdKeys(container, @[ @"pdpCommentsAds" ]);
}

#pragma mark - Experiments

// Experiments that make the app load ads in a way the filter can't see. ios_home_feed_defer_query
// loads the first Home page with HomeFeedWithDefer, a streamed response the app requests without a
// completion handler, so it never reaches the network hook. Without the experiment, Home uses
// HomeFeedSdui like every other page.
static NSSet<NSString *> *RFAdLeakExperiments(void) {
  static NSSet *set;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ set = [NSSet setWithObject:@"ios_home_feed_defer_query"]; });
  return set;
}

// The full-screen media viewer as a vertical feed, where swiping up shows the next post. Without it the
// viewer is the earlier one: swipe up for the comments, sideways for the next post. Only this experiment:
// the other ios_fbp_reimagine_* ones (scrims, post info, galleries) are separate features.
static NSString *const kRFVerticalViewerExperiment = @"ios_fbp_reimagine_m1";

static BOOL RFDropsExperiment(NSString *name, RFPrefs prefs) {
  if (prefs.promoted && [RFAdLeakExperiments() containsObject:name]) return YES;
  return prefs.classicCommentViewer && [name isEqualToString:kRFVerticalViewerExperiment];
}

// Following sort: Reddit's own Best/New menu on the Following tab, which it only shows to accounts in
// this experiment. Given to the account here, as the server would.
static NSString *const kRFFollowingSortExperiment = @"ios_for_you_following_sort_dropdown";
static NSString *const kRFFollowingSortVariant = @"enabled";
static NSString *const kRFAddedVariantId = @"0"; // marks a variant RedditFilter added, not the server
// The server's own variant RedditFilter switched to "enabled" ({"id", "name"}), so turning the switch off
// can put it back in the app's cache before the server's next answer does.
static NSString *const kRFSwitchedSortVariantKey = @"RFSwitchedFollowingSortVariant";

// Edits a list of variants for the settings: drops the ad-leaking and vertical viewer experiments (the
// app then treats them as not assigned) and, with Following sort on, puts the account in the sort menu's
// experiment. With it off, takes out the variant added here, and puts back the server's own if it was
// switched.
static BOOL RFAdjustExperiments(NSMutableDictionary *container, NSString *key, RFPrefs prefs) {
  NSArray *variants = RFArray(container[key]);
  if (!variants) return NO;
  NSMutableArray *kept = [NSMutableArray arrayWithCapacity:variants.count + 1];
  BOOL changed = NO, hasSort = NO;
  for (__strong id item in variants) {
    NSString *name = RFString(RFDict(item)[@"experimentName"]) ?: @"";
    if (RFDropsExperiment(name, prefs)) {
      changed = YES;
      continue;
    }
    if (!prefs.followingSort && [name isEqualToString:kRFFollowingSortExperiment]) {
      NSString *identifier = RFString(RFDict(item)[@"id"]);
      if ([identifier isEqualToString:kRFAddedVariantId]) {
        changed = YES;
        continue;
      }
      NSDictionary *switched = RFDict([NSUserDefaults.standardUserDefaults dictionaryForKey:kRFSwitchedSortVariantKey]);
      if (identifier && [RFString(switched[@"id"]) isEqualToString:identifier] && RFString(switched[@"name"]) &&
          [RFString(RFDict(item)[@"name"]) isEqualToString:kRFFollowingSortVariant]) {
        NSMutableDictionary *variant = [RFDict(item) mutableCopy];
        variant[@"name"] = switched[@"name"];
        item = variant;
        [NSUserDefaults.standardUserDefaults removeObjectForKey:kRFSwitchedSortVariantKey];
        changed = YES;
      }
    }
    if (prefs.followingSort && [name isEqualToString:kRFFollowingSortExperiment]) {
      hasSort = YES;
      NSString *original = RFString(RFDict(item)[@"name"]), *identifier = RFString(RFDict(item)[@"id"]);
      if (![original isEqualToString:kRFFollowingSortVariant]) {
        if (original && identifier && ![identifier isEqualToString:kRFAddedVariantId])
          [NSUserDefaults.standardUserDefaults setObject:@{@"id" : identifier, @"name" : original} forKey:kRFSwitchedSortVariantKey];
        NSMutableDictionary *variant = [RFDict(item) mutableCopy];
        variant[@"name"] = kRFFollowingSortVariant;
        item = variant;
        changed = YES;
      }
    }
    [kept addObject:item];
  }
  if (prefs.followingSort && !hasSort) {
    NSMutableDictionary *variant = [@{@"experimentName": kRFFollowingSortExperiment, @"id": kRFAddedVariantId,
                                      @"name": kRFFollowingSortVariant, @"version": @"1"} mutableCopy];
    // In an answer (unlike the cache), the fields the query asks for must all be there for the app to read it.
    NSDictionary *sibling = RFDict(variants.firstObject);
    if (sibling[@"__typename"])
      for (NSString *field in sibling)
        if (!variant[field])
          variant[field] = [field isEqualToString:@"__typename"] ? sibling[field]
                           : RFArray(sibling[field])             ? @[]
                                                                 : NSNull.null;
    [kept addObject:variant];
    changed = YES;
  }
  if (!changed) return NO;
  container[key] = kept;
  return YES;
}

// The requests for the account's experiments. The app picks between them: 2026.50 uses the
// "AndProperties" ones, earlier versions (and some accounts) the others.
static NSSet<NSString *> *RFExperimentOperations(void) {
  static NSSet *set;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    set = [NSSet setWithObjects:@"GetAllExperimentVariants", @"GetAllExperimentVariantsAndProperties",
                                @"GetFirstLaunchExperimentVariants", @"GetFirstLaunchExperimentVariantsAndProperties", nil];
  });
  return set;
}

// The list is {"experimentVariants": […]} in the plain answer and
// {"experimentsAndProperties": {"experimentVariants": […]}} in the other. The first-launch answers may
// name their field differently, so the list is found by what's in it.
static BOOL RFAdjustExperimentsAnswer(NSMutableDictionary *payload, RFPrefs prefs) {
  BOOL changed = NO;
  for (NSString *key in payload.allKeys) {
    if ([key isEqualToString:@"experimentVariants"] || RFString(RFDict(RFArray(payload[key]).firstObject)[@"experimentName"]))
      changed |= RFAdjustExperiments(payload, key, prefs);
    else
      changed |= RFAdjustExperiments(RFMutableDict(payload[key]), @"experimentVariants", prefs);
  }
  return changed;
}

NSURLRequest *RFFeedRequestInSort(NSURLRequest *request, NSString *sort, NSString *time) {
  if (!request.HTTPBody.length || !sort.length) return nil;
  NSMutableDictionary *body = RFMutableDict([NSJSONSerialization JSONObjectWithData:request.HTTPBody
                                                                            options:NSJSONReadingMutableContainers
                                                                              error:NULL]);
  NSMutableDictionary *variables = RFMutableDict(body[@"variables"]);
  if (!variables) return nil;
  variables[@"sort"] = sort;
  if (time.length) variables[@"time"] = time;
  else [variables removeObjectForKey:@"time"];
  NSData *data = [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];
  if (!data) return nil;
  NSMutableURLRequest *changed = [request mutableCopy];
  changed.HTTPBody = data;
  return changed;
}

NSData *RFCachedExperimentsForPrefs(NSData *data, RFPrefs prefs) {
  if (!data.length) return nil;
  NSMutableDictionary *json = RFMutableDict([NSJSONSerialization JSONObjectWithData:data
                                                                            options:NSJSONReadingMutableContainers
                                                                              error:NULL]);
  if (!RFAdjustExperiments(json, @"variants", prefs)) return nil;
  return [NSJSONSerialization dataWithJSONObject:json options:0 error:NULL];
}

int RFCachedVerticalViewer(NSData *data) {
  if (!data.length) return -1;
  NSArray *variants = RFArray(RFDict([NSJSONSerialization JSONObjectWithData:data options:0 error:NULL])[@"variants"]);
  if (!variants) return -1;
  for (id item in variants)
    if ([RFString(RFDict(item)[@"experimentName"]) isEqualToString:kRFVerticalViewerExperiment]) return 1;
  return 0;
}

// Games tab: Reddit adds it to the tab bar for accounts the server calls eligible
// ({"identity": {"isGamesTabEligible": true}}), so the switch answers that it isn't.
static BOOL RFHideGamesTab(NSDictionary *payload) {
  NSMutableDictionary *identity = RFMutableDict(payload[@"identity"]);
  if (!RFTrue(identity[@"isGamesTabEligible"])) return NO;
  identity[@"isGamesTabEligible"] = @NO;
  return YES;
}

static BOOL RFFilterResponse(NSMutableDictionary *json, NSDictionary *payload, NSString *op, const RFContext *ctx) {
  if ([RFExperimentOperations() containsObject:op]) return RFAdjustExperimentsAnswer(RFMutableDict(payload), ctx->prefs);
  if ([op isEqualToString:@"GamesTabEligibility"]) return ctx->prefs.gamesTab && RFHideGamesTab(payload);
  for (size_t i = 0; i < sizeof(kFastPaths) / sizeof(kFastPaths[0]); i++) {
    const RFFastPath *fast = &kFastPaths[i];
    if (![op isEqualToString:fast->operation]) continue;
    NSArray *list = RFArray(RFValueAtPath(json, fast->path));
    RF_RECORD_SCHEMA(fast->operation, fast->path, list != nil, json, fast->signature);
    if (!list) return RFFilterGeneric(payload, ctx);
    return fast->isEdges ? RFFilterEdges(list, ctx) : RFFilterNodes(list, ctx);
  }
  if ([op isEqualToString:@"PostInfoById"] || [op isEqualToString:@"PostInfoByIdComments"])
    return RFFilterPostInfo(json, payload, ctx);
  if ([op isEqualToString:@"PdpCommentsAds"]) return RFFilterCommentAds(json, payload, ctx);
  if ([op isEqualToString:@"RecommendedMedia"] || [op isEqualToString:@"OptimizedRecommendedMedia"]) {
    BOOL changed = RFFilterGeneric(payload, ctx);
    return (ctx->prefs.promoted && RFDropHiddenMediaAds(payload)) || changed;
  }
  // Search results (SearchDynamic, and any other search operation).
  if ([op hasPrefix:@"Search"]) {
    BOOL changed = ctx->prefs.promoted && RFDropSearchAds(payload);
    return RFFilterGeneric(payload, ctx) || changed;
  }
  return RFFilterGeneric(payload, ctx); // e.g. ProfileFeedSdui, HomeFeedSduiBg
}

// Telemetry and config calls that never contain posts: skip them before parsing.
static NSSet<NSString *> *RFIgnoredOperations(void) {
  static NSSet *set;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    set = [[NSSet alloc] initWithObjects:
        @"GetAccount", @"FetchIdentityPreferences", @"DynamicConfigsByNames",
        @"AdsOffRedditLocation", @"UserLocation",
        @"CookiePreferences", @"FetchSubscribedSubreddits", @"AdsOffRedditPreferences",
        @"Age", @"RecommendedPrompts", @"EnrollInGamification", @"BadgeCounts",
        @"GetEligibleUXExperiences", @"GetUserAdEligibility", @"GoldBalances",
        @"PaymentSubscriptions", @"FeaturedDevvitGame", @"ModQueueNewItemCount",
        @"LastModeratedSubredditName", @"AwardProductOffers", @"BlockedRedditors",
        @"GamesPreferences", @"GetRedditUsersByIds", @"SubredditsForNames",
        @"SubredditsForIds", @"ExposeExperimentBatch", @"GetProfilePostFlairTemplates",
        @"GetRedditorByNameApollo", @"GetActiveSubreddits", @"GetMyShowcaseCarousel",
        @"UserPublicTrophies", @"PostDraftsCount", @"BrandToolsStatus",
        @"NotificationInbox", @"TrendingSearchesQuery", nil];
  });
  return set;
}

static NSMutableDictionary *RFFeedElements(NSDictionary *json);

// Diagnostics: notes the feed cards that aren't posts or ads, so a card that wasn't hidden can be
// named in a bug report.
static void RFRecordFeedCards(NSDictionary *json, NSString *operation) {
  // Only the three Home tabs: the Games tab, profiles and communities have cards of their own.
  if (![@[ @"HomeFeedSdui", @"FollowingFeed", @"PopularFeedSdui" ] containsObject:operation ?: @""]) return;
  for (id edge in RFArray(RFFeedElements(json)[@"edges"])) {
    NSDictionary *node = RFDict(RFDict(edge)[@"node"]);
    NSString *type = RFString(node[@"__typename"]);
    if (!type || [type isEqualToString:@"AdPost"] || [type isEqualToString:@"PostPreviewComponent"]) continue;
    if (RFIsVideosForYou(node)) continue; // has its own switch
    if ([type isEqualToString:@"PostCarousel"]) {
      NSString *name = [NSString stringWithFormat:@"PostCarousel %@", RFString(node[@"type"]) ?: @"(no type)"];
      [[RFSchemaDebug shared] recordFeedCardType:name known:YES operation:operation];
      continue;
    }
    if (![type isEqualToString:@"CellGroup"]) {
      [[RFSchemaDebug shared] recordFeedCardType:type known:RFIsExtraFeedCardType(type) operation:operation];
      continue;
    }
    if (RFDict(node[@"adPayload"])) continue;
    NSArray *cells = RFArray(node[@"cells"]);
    if (RFCellsIncludePost(cells)) continue;
    for (id cell in cells) {
      NSString *cellType = RFString(RFDict(cell)[@"__typename"]);
      if ([cellType isEqualToString:@"MarginCell"]) continue;
      [[RFSchemaDebug shared] recordFeedCardType:cellType known:RFIsExtraFeedCardType(cellType) operation:operation];
    }
  }
}

NSData *RFFilteredResponseData(NSData *data, NSString *operationName, RFPrefs prefs) {
  if (!data.length || [RFIgnoredOperations() containsObject:operationName]) return nil;

  NSMutableDictionary *json = RFMutableDict([NSJSONSerialization JSONObjectWithData:data
                                                                            options:NSJSONReadingMutableContainers
                                                                              error:NULL]);
  NSDictionary *payload = RFDict(json[@"data"]);
  if (!payload) return nil; // not GraphQL, or an error response like {"data": null}

  if (RFDiagnosticsEnabled()) RFRecordFeedCards(json, operationName);

  RFContext ctx = {prefs, RFCurrentKeywords(prefs)};
  if (!RFFilterResponse(json, payload, operationName, &ctx)) return nil; // unchanged: skip re-encoding
  return [NSJSONSerialization dataWithJSONObject:json options:0 error:NULL];
}

#pragma mark - Topping up short first pages

static const NSUInteger kRFMinimumVisiblePosts = 10;

static NSMutableDictionary *RFFeedElements(NSDictionary *json) {
  for (id root in RFDict(json[@"data"]).allValues) {
    NSMutableDictionary *elements = RFMutableDict(RFDict(root)[@"elements"]);
    if (RFArray(elements[@"edges"])) return elements;
  }
  return nil;
}

static BOOL RFIsHiddenFeedElement(NSDictionary *node) {
  if (RFTrue(node[@"isHidden"])) return YES;
  NSArray *cells = RFArray(node[@"cells"]);
  return [RFString(node[@"__typename"]) isEqualToString:@"CellGroup"] && cells && cells.count == 0;
}

NSURLRequest *RFFeedTopUpRequest(NSURLRequest *request, NSData *filteredData) {
  if (![RFOperationName(request) isEqualToString:@"HomeFeedSdui"] || !request.HTTPBody.length || !filteredData.length)
    return nil;
  NSMutableDictionary *body = RFMutableDict([NSJSONSerialization JSONObjectWithData:request.HTTPBody
                                                                            options:NSJSONReadingMutableContainers
                                                                              error:NULL]);
  NSMutableDictionary *variables = RFMutableDict(body[@"variables"]);
  if (!variables || RFString(variables[@"after"])) return nil; // only the first page

  NSDictionary *json = RFDict([NSJSONSerialization JSONObjectWithData:filteredData
                                                             options:NSJSONReadingMutableContainers
                                                               error:NULL]);
  NSDictionary *elements = RFFeedElements(json);
  NSDictionary *pageInfo = RFDict(elements[@"pageInfo"]);
  NSString *cursor = RFString(pageInfo[@"endCursor"]);
  if (!RFTrue(pageInfo[@"hasNextPage"]) || !cursor.length) return nil;

  NSUInteger visible = 0;
  for (id edge in RFArray(elements[@"edges"]))
    if (!RFIsHiddenFeedElement(RFDict(RFDict(edge)[@"node"]))) visible++;
  if (visible >= kRFMinimumVisiblePosts) return nil;

  variables[@"after"] = cursor;
  NSData *newBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];
  if (!newBody) return nil;
  NSMutableURLRequest *next = [request mutableCopy];
  next.HTTPBody = newBody;
  [next setValue:[NSString stringWithFormat:@"%lu", (unsigned long)newBody.length] forHTTPHeaderField:@"Content-Length"];
  return next;
}

NSData *RFMergedFeedPages(NSData *firstPage, NSData *nextPage) {
  if (!firstPage.length || !nextPage.length) return nil;
  NSMutableDictionary *first = RFMutableDict([NSJSONSerialization JSONObjectWithData:firstPage
                                                                             options:NSJSONReadingMutableContainers
                                                                               error:NULL]);
  NSDictionary *next = RFDict([NSJSONSerialization JSONObjectWithData:nextPage
                                                             options:NSJSONReadingMutableContainers
                                                               error:NULL]);
  NSMutableDictionary *firstElements = RFFeedElements(first);
  NSDictionary *nextElements = RFFeedElements(next);
  NSMutableArray *edges = RFArray(firstElements[@"edges"]) ? [firstElements[@"edges"] mutableCopy] : nil;
  NSArray *moreEdges = RFArray(nextElements[@"edges"]);
  NSDictionary *pageInfo = RFDict(nextElements[@"pageInfo"]);
  if (!edges || !moreEdges || !pageInfo) return nil;
  [edges addObjectsFromArray:moreEdges];
  firstElements[@"edges"] = edges;
  firstElements[@"pageInfo"] = pageInfo;
  return [NSJSONSerialization dataWithJSONObject:first options:0 error:NULL];
}

#pragma mark - Checking the full text of feed posts

static NSString *const kRFPostDetailsRequestKey = @"kRedditFilterPostDetailsRequest";

// The app's request for full posts, minus the post IDs, as seen in Reddit 2026.46. Replaced by the
// app's own request as soon as it makes one.
static NSDictionary *RFDefaultPostDetailsRequest(void) {
  NSMutableDictionary *variables = [NSMutableDictionary dictionary];
  for (NSString *flag in @[
         @"includeAuthorProfileExemptedExperiments", @"includeCommunityPermissions", @"includeCurrentUserAwards",
         @"includeDeletedPostInfo", @"includeDeletedPostSharePermalink", @"includeDownloadCount",
         @"includeFeatureVariants", @"includeIsTextEditable", @"includeLinkedCommentInfo", @"includePlaybackMp4s",
         @"includeRepostCount", @"includeSubredditChannelsState"
       ])
    variables[flag] = @YES;
  for (NSString *flag in @[
         @"includeCommentPostUnits", @"includeFeedTrend", @"includeLinkTitle", @"includeMediaAuth",
         @"includePostAIDisclosure", @"includePostAIInfoSheetContent", @"includeProfileFlair",
         @"includePublisherAttribution", @"includeSubredditBackgroundColor"
       ])
    variables[flag] = @NO;
  variables[@"featureVariantNames"] = @[ @"mod_guide_subreddit_rollout" ];
  return @{
    @"body" : @{
      @"extensions" : @{
        @"persistedQuery" :
            @{@"sha256Hash" : @"1132d4d8ebafddf39954cdadcde486c98b5745658af005708ca5bb9a662726e1", @"version" : @1}
      },
      @"operationName" : @"FeedPostDetailsByIds",
      @"variables" : variables,
    },
    @"headers" : @{@"X-APOLLO-OPERATION-NAME" : @"FeedPostDetailsByIds"},
  };
}

// { body: <request body without ids>, headers: <Apollo headers>, appBuild: <Reddit build it came from> }
static NSDictionary *gPostDetailsRequest;

// The installed Reddit build. A saved request from another build may no longer be accepted.
static NSString *RFAppBuild(void) {
  NSDictionary *info = NSBundle.mainBundle.infoDictionary;
  return [NSString stringWithFormat:@"%@ (%@)", info[@"CFBundleShortVersionString"], info[@"CFBundleVersion"]];
}

static NSDictionary *RFPostDetailsTemplate(void) {
  @synchronized(kRFPostDetailsRequestKey) {
    if (!gPostDetailsRequest) {
      NSData *data = [NSUserDefaults.standardUserDefaults dataForKey:kRFPostDetailsRequestKey];
      NSDictionary *saved = data ? RFDict([NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]) : nil;
      BOOL current = [RFString(saved[@"appBuild"]) isEqualToString:RFAppBuild()];
      gPostDetailsRequest = current && RFDict(saved[@"body"]) ? saved : RFDefaultPostDetailsRequest();
    }
    return gPostDetailsRequest;
  }
}

void RFRememberPostDetailsRequest(NSURLRequest *request) {
  if (!request.HTTPBody.length) return;
  NSMutableDictionary *body = RFMutableDict([NSJSONSerialization JSONObjectWithData:request.HTTPBody
                                                                            options:NSJSONReadingMutableContainers
                                                                              error:NULL]);
  NSMutableDictionary *variables = RFMutableDict(body[@"variables"]);
  if (!variables || !RFArray(variables[@"ids"])) return;
  [variables removeObjectForKey:@"ids"];
  // Only the Apollo labels: the login headers are taken fresh from each feed request.
  NSMutableDictionary *headers = [NSMutableDictionary dictionary];
  [request.allHTTPHeaderFields enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSString *value, BOOL *stop) {
    if ([name.uppercaseString hasPrefix:@"X-APOLLO-"]) headers[name] = value;
  }];
  NSDictionary *template = @{@"body" : body, @"headers" : headers, @"appBuild" : RFAppBuild()};
  @synchronized(kRFPostDetailsRequestKey) {
    if ([gPostDetailsRequest isEqual:template]) return;
    gPostDetailsRequest = template;
  }
  // Saved as JSON: the body can hold nulls, which defaults can't store.
  NSData *data = [NSJSONSerialization dataWithJSONObject:template options:0 error:NULL];
  if (data) [NSUserDefaults.standardUserDefaults setObject:data forKey:kRFPostDetailsRequestKey];
}

// Feed card IDs are base64 of the post ID, sometimes with "-<uuid>" after it.
static NSString *RFCardPostId(NSDictionary *card) {
  NSString *identifier = RFString(card[@"id"]);
  if (!identifier) return nil;
  NSData *decoded = [[NSData alloc] initWithBase64EncodedString:identifier options:0];
  NSString *text = decoded ? [[NSString alloc] initWithData:decoded encoding:NSUTF8StringEncoding] : identifier;
  NSString *postId = [text componentsSeparatedByString:@"-"].firstObject;
  return [postId hasPrefix:@"t3_"] ? postId : nil;
}

// Visible post cards on a feed page, by post ID.
static NSDictionary<NSString *, NSArray<NSMutableDictionary *> *> *RFVisibleFeedPosts(NSDictionary *json) {
  NSMutableDictionary *posts = [NSMutableDictionary dictionary];
  for (id edge in RFArray(RFFeedElements(json)[@"edges"])) {
    NSMutableDictionary *card = RFMutableDict(RFDict(edge)[@"node"]);
    if (![RFString(card[@"__typename"]) isEqualToString:@"CellGroup"] || RFIsHiddenFeedElement(card) ||
        RFDict(card[@"adPayload"]))
      continue;
    NSString *postId = RFCardPostId(card);
    if (!postId) continue;
    posts[postId] = [(posts[postId] ?: @[]) arrayByAddingObject:card];
  }
  return posts;
}

NSURLRequest *RFPostDetailsRequest(NSURLRequest *feedRequest, NSData *feedData, RFPrefs prefs) {
  NSString *operation = RFOperationName(feedRequest);
  if (!(RFCurrentKeywords(prefs) || RFCurrentPostRules(prefs)) || !feedData.length ||
      !([operation hasSuffix:@"FeedSdui"] || [operation isEqualToString:@"FollowingFeed"]))
    return nil;
  NSDictionary *json = RFDict([NSJSONSerialization JSONObjectWithData:feedData
                                                             options:NSJSONReadingMutableContainers
                                                               error:NULL]);
  return RFPostDetailsRequestForIds(feedRequest, RFVisibleFeedPosts(json).allKeys);
}

NSURLRequest *RFPostDetailsRequestForIds(NSURLRequest *feedRequest, NSArray<NSString *> *ids) {
  if (!ids.count || !feedRequest) return nil;
  NSDictionary *template = RFPostDetailsTemplate();
  NSMutableDictionary *body = [RFDict(template[@"body"]) mutableCopy];
  NSMutableDictionary *variables = [RFDict(body[@"variables"]) mutableCopy] ?: [NSMutableDictionary dictionary];
  variables[@"ids"] = ids;
  body[@"variables"] = variables;
  NSData *newBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];
  if (!newBody) return nil;

  NSMutableURLRequest *request = [feedRequest mutableCopy];
  request.HTTPBody = newBody;
  NSMutableDictionary *headers = [request.allHTTPHeaderFields mutableCopy];
  for (NSString *name in request.allHTTPHeaderFields)
    if ([name.uppercaseString hasPrefix:@"X-APOLLO-"]) [headers removeObjectForKey:name];
  [headers addEntriesFromDictionary:RFDict(template[@"headers"])];
  headers[@"Content-Length"] = [NSString stringWithFormat:@"%lu", (unsigned long)newBody.length];
  request.allHTTPHeaderFields = headers;
  return request;
}

NSData *RFFeedHidingFullTextMatches(NSData *feedData, NSData *detailsData, RFPrefs prefs) {
  NSRegularExpression *keywords = RFCurrentKeywords(prefs);
  NSArray *rules = RFCurrentPostRules(prefs);
  if (!(keywords || rules) || !feedData.length || !detailsData.length) return nil;
  NSDictionary *details = RFDict([NSJSONSerialization JSONObjectWithData:detailsData options:0 error:NULL]);
  NSArray *posts = RFArray(RFValueAtPath(details, @"data.postsInfoByIds"));
  if (!posts) return nil;
  NSMutableDictionary *json = RFMutableDict([NSJSONSerialization JSONObjectWithData:feedData
                                                                            options:NSJSONReadingMutableContainers
                                                                              error:NULL]);
  NSDictionary *cards = RFVisibleFeedPosts(json);
  BOOL changed = NO;
  for (id item in posts) {
    NSDictionary *post = RFDict(item);
    NSArray *matching = cards[RFString(post[@"id"]) ?: @""];
    if (!matching) continue;
    if (!(keywords && RFContentMatchesKeywords(post, keywords)) && !RFPostMatchesRules(post, rules)) continue;
    RFCount(RFStatKeywordPosts, post);
    for (NSMutableDictionary *card in matching) RFHideCard(card);
    changed = YES;
  }
  return changed ? [NSJSONSerialization dataWithJSONObject:json options:0 error:NULL] : nil;
}

#pragma mark - RedGIFs

// "https://www.redgifs.com/watch/<id>" (or /ifr/<id>) -> "<id>"
static NSString *RFRedgifsId(NSString *link) {
  NSURL *url = link ? [NSURL URLWithString:link] : nil;
  NSString *host = url.host.lowercaseString;
  if (![host isEqualToString:@"redgifs.com"] && ![host hasSuffix:@".redgifs.com"]) return nil;
  NSArray *parts = url.pathComponents;
  NSUInteger index = [parts indexOfObjectPassingTest:^BOOL(NSString *part, NSUInteger i, BOOL *stop) {
    return [part isEqualToString:@"watch"] || [part isEqualToString:@"ifr"];
  }];
  if (index == NSNotFound || index + 1 >= parts.count) return nil;
  NSString *identifier = [parts[index + 1] lowercaseString];
  NSCharacterSet *invalid = [NSCharacterSet.alphanumericCharacterSet invertedSet];
  return identifier.length && [identifier rangeOfCharacterFromSet:invalid].location == NSNotFound ? identifier : nil;
}

typedef void (^RFVideoSwap)(NSString *videoURL);

// Points every MP4 in a post's packagedMedia (muxedMp4s by quality, playbackMp4s by size) at videoURL.
static void RFSwapPackagedMedia(NSMutableDictionary *packaged, NSString *videoURL) {
  NSMutableDictionary *muxed = RFMutableDict(packaged[@"muxedMp4s"]);
  for (NSString *quality in muxed.allKeys) [RFMutableDict(muxed[quality]) setObject:videoURL forKey:@"url"];
  for (id permutation in RFArray(RFDict(packaged[@"playbackMp4s"])[@"permutations"]))
    [RFMutableDict(RFDict(permutation)[@"source"]) setObject:videoURL forKey:@"url"];
}

// Calls block for every video in the response that Reddit plays from its copy of a RedGIFs video,
// with a way to point it at another file. Posts keep it in media.streaming; feed cards in card view
// keep it in a LegacyVideoCell, with the RedGIFs link in the card's MetadataCell.
static void RFForEachRedgifsVideo(id object, void (^block)(NSString *identifier, RFVideoSwap swap)) {
  if (RFArray(object)) {
    for (id item in object) RFForEachRedgifsVideo(item, block);
    return;
  }
  NSDictionary *dict = RFDict(object);
  if (!dict) return;

  NSMutableDictionary *media = RFMutableDict(dict[@"media"]);
  NSMutableDictionary *streaming = RFMutableDict(media[@"streaming"]);
  if (streaming) {
    NSString *identifier = RFRedgifsId(RFString(dict[@"url"])) ?: RFRedgifsId(RFString(RFDict(media[@"video"])[@"url"]));
    if (identifier)
      block(identifier, ^(NSString *videoURL) {
        // The player takes a plain MP4 here as well as a playlist. It stays marked as a GIF so it
        // keeps looping; the player still offers sound because the file has an audio track.
        streaming[@"hlsUrl"] = videoURL;
        if ([streaming objectForKey:@"hasAudio"]) streaming[@"hasAudio"] = @YES;
        // Reddit 2026.49 plays its packaged MP4s instead when the post has them, so those point at it too.
        RFSwapPackagedMedia(RFMutableDict(media[@"packagedMedia"]), videoURL);
        // Saving the video saves the version with sound too.
        [RFMutableDict(media[@"download"]) setObject:videoURL forKey:@"url"];
      });
  }

  if ([RFString(dict[@"__typename"]) isEqualToString:@"CellGroup"]) {
    NSString *identifier = nil;
    NSMutableDictionary *videoCell = nil;
    for (id item in RFArray(dict[@"cells"])) {
      NSMutableDictionary *cell = RFMutableDict(item);
      NSString *type = RFString(cell[@"__typename"]);
      if ([type isEqualToString:@"MetadataCell"]) identifier = RFRedgifsId(RFString(cell[@"mediaPath"]));
      if ([type isEqualToString:@"LegacyVideoCell"] && RFMutableDict(cell[@"media"])) videoCell = cell;
    }
    if (identifier && videoCell)
      block(identifier, ^(NSString *videoURL) {
        videoCell[@"media"][@"path"] = videoURL;
      });
  }

  for (id value in dict.allValues)
    if (RFArray(value) || RFDict(value)) RFForEachRedgifsVideo(value, block);
}

static BOOL RFMightHaveRedgifs(NSData *data) {
  static NSData *needle;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ needle = [@"redgifs.com" dataUsingEncoding:NSUTF8StringEncoding]; });
  return data.length && [data rangeOfData:needle options:0 range:NSMakeRange(0, data.length)].location != NSNotFound;
}

NSArray<NSString *> *RFRedgifsIds(NSData *data) {
  if (!RFMightHaveRedgifs(data)) return nil;
  id json = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:NULL];
  NSMutableOrderedSet *ids = [NSMutableOrderedSet orderedSet];
  RFForEachRedgifsVideo(RFDict(json)[@"data"], ^(NSString *identifier, RFVideoSwap swap) {
    [ids addObject:identifier];
  });
  return ids.count ? ids.array : nil;
}

NSData *RFRedgifsResponse(NSData *data, NSDictionary<NSString *, NSString *> *videoURLs) {
  if (!videoURLs.count || !RFMightHaveRedgifs(data)) return nil;
  NSMutableDictionary *json = RFMutableDict([NSJSONSerialization JSONObjectWithData:data
                                                                            options:NSJSONReadingMutableContainers
                                                                              error:NULL]);
  __block BOOL changed = NO;
  RFForEachRedgifsVideo(json[@"data"], ^(NSString *identifier, RFVideoSwap swap) {
    NSString *videoURL = RFString(videoURLs[identifier]);
    if (!videoURL) return;
    swap(videoURL);
    changed = YES;
  });
  return changed ? [NSJSONSerialization dataWithJSONObject:json options:0 error:NULL] : nil;
}

#pragma mark - Share links

NSString *RFCleanShareURL(NSString *url) {
  NSURLComponents *components = url ? [NSURLComponents componentsWithString:url] : nil;
  if (!components.scheme.length || !components.host.length) return nil;
  static NSSet *tracking;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    tracking = [NSSet setWithObjects:@"share_id", @"ref", @"ref_source", @"ref_campaign", @"rdt", @"sh", nil];
  });
  NSMutableArray *kept = [NSMutableArray array];
  for (NSURLQueryItem *item in components.queryItems) {
    NSString *name = item.name.lowercaseString;
    if ([name hasPrefix:@"utm_"] || [tracking containsObject:name]) continue;
    [kept addObject:item];
  }
  components.queryItems = kept.count ? kept : nil;
  return components.string;
}

NSData *RFLocalShareURLResponse(NSURLRequest *request) {
  NSData *body = request.HTTPBody;
  NSDictionary *json = body.length ? RFDict([NSJSONSerialization JSONObjectWithData:body options:0 error:NULL]) : nil;
  NSString *url = RFCleanShareURL(RFString(RFValueAtPath(json, @"variables.input.url")));
  if (!url) return nil;
  NSDictionary *answer = @{
    @"data" : @{@"createShareUrl" : @{@"__typename" : @"CreateShareUrlPayload", @"shareUrl" : url}}
  };
  return [NSJSONSerialization dataWithJSONObject:answer options:0 error:NULL];
}

#pragma mark - Trackers

BOOL RFIsTrackerURL(NSURL *url) {
  NSString *host = url.host.lowercaseString;
  if (!host.length) return NO;
  // Reddit's own event logging (gql-fed.reddit.com/v2p) is left alone: its batches carry the "seen" events
  // (PostViewPost / consume) that Home uses to stop showing posts you've already scrolled past.
  static NSArray *domains;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    domains = @[
      @"appsflyersdk.com", @"appsflyer.com",                                            // AppsFlyer
      @"app-analytics-services.com", @"app-analytics-services-att.com",                 // Google Analytics for Firebase
      @"app-measurement.com",                                                           // its older address
      @"firebaselogging.googleapis.com", @"firebaselogging-pa.googleapis.com",          // Firebase event upload
      @"crashlytics.com", @"crashlyticsreports-pa.googleapis.com",                      // Crashlytics
      @"app-ads-services.com", @"googleadservices.com",                                 // Google ad conversion
      @"graph.facebook.com",                                                            // Facebook app events
    ];
  });
  for (NSString *domain in domains)
    if ([host isEqualToString:domain] || [host hasSuffix:[@"." stringByAppendingString:domain]]) return YES;
  return NO;
}

#pragma mark - Operation name

NSString *RFOperationName(NSURLRequest *request) {
  // Apollo (Reddit's GraphQL client) labels every request with this header.
  NSString *name = [request valueForHTTPHeaderField:@"X-APOLLO-OPERATION-NAME"];
  if (name.length) return name;

  NSData *body = request.HTTPBody;
  if (body.length) {
    static NSRegularExpression *regex;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
      regex = [[NSRegularExpression alloc] initWithPattern:@"\"operationName\"\\s*:\\s*\"([^\"]+)\""
                                                   options:0
                                                     error:NULL];
    });
    NSString *text = [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding];
    NSTextCheckingResult *match = text ? [regex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)] : nil;
    if (match.numberOfRanges > 1) return [text substringWithRange:[match rangeAtIndex:1]];
  }

  for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:request.URL resolvingAgainstBaseURL:NO].queryItems)
    if ([item.name isEqualToString:@"operationName"] && item.value.length) return item.value;

  return @"Unknown";
}
