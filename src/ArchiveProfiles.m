// ArchiveProfiles.m
//
// See ArchiveProfiles.h. The archive's copies (Reddit's old JSON) are turned into the shapes Reddit's
// app reads: post cards (CellGroup) for the Posts tab and Comment nodes for the Comments tab, copied
// field for field from Reddit's own answers, since one missing field can stop a whole page showing.

#import "ArchiveProfiles.h"
#import "ArchiveRestore.h"
#import "JSONFilter.h"

static NSString *const kRFArchiveCursorPrefix = @"RedditFilterArchive:";
static NSString *const kRFRecoverCursorPrefix = @"RedditFilterRecover:";

NSDictionary *RFArchiveRequestVariables(NSURLRequest *request) {
  if (!request.HTTPBody.length) return nil;
  id body = [NSJSONSerialization JSONObjectWithData:request.HTTPBody options:0 error:NULL];
  id variables = [body isKindOfClass:NSDictionary.class] ? body[@"variables"] : nil;
  return [variables isKindOfClass:NSDictionary.class] ? variables : nil;
}

BOOL RFArchiveProfileIsHidden(NSData *data) {
  if (!data.length) return NO;
  id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
  id feed = [json isKindOfClass:NSDictionary.class] ? json[@"data"] : nil;
  feed = [feed isKindOfClass:NSDictionary.class] ? feed[@"profileFeed"] : nil;
  feed = [feed isKindOfClass:NSDictionary.class] ? feed[@"elements"] : nil;
  NSArray *edges = [feed isKindOfClass:NSDictionary.class] ? feed[@"edges"] : nil;
  if (![edges isKindOfClass:NSArray.class] || edges.count != 1) return NO;
  NSDictionary *node = [edges.firstObject isKindOfClass:NSDictionary.class] ? edges.firstObject[@"node"] : nil;
  return [node isKindOfClass:NSDictionary.class] && [node[@"__typename"] isEqual:@"ProfilesNoContentBannerUnit"] &&
         [node[@"profileNoContentType"] isEqual:@"POST_VISITOR_FILTERED"];
}

BOOL RFArchiveUserCommentsIsEmpty(NSData *data) {
  if (!data.length) return NO;
  id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
  id comments = [json isKindOfClass:NSDictionary.class] ? json[@"data"] : nil;
  comments = [comments isKindOfClass:NSDictionary.class] ? comments[@"redditorInfoByName"] : nil;
  comments = [comments isKindOfClass:NSDictionary.class] ? comments[@"comments"] : nil;
  NSArray *edges = [comments isKindOfClass:NSDictionary.class] ? comments[@"edges"] : nil;
  return [edges isKindOfClass:NSArray.class] && edges.count == 0;
}

#pragma mark - Hidden profiles seen

static NSMutableSet<NSString *> *RFArchiveHiddenProfiles(void) {
  static NSMutableSet *profiles;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ profiles = [NSMutableSet set]; });
  return profiles;
}

// "account username": whether a profile hides its posts can depend on who's looking.
static NSString *RFHiddenProfileKey(NSString *username, NSString *account) {
  if (![username isKindOfClass:NSString.class] || !username.length) return nil;
  return [NSString stringWithFormat:@"%@ %@", [account isKindOfClass:NSString.class] ? account : @"", username.lowercaseString];
}

void RFArchiveNoteProfile(NSString *username, NSString *account, BOOL hidden) {
  NSString *key = RFHiddenProfileKey(username, account);
  if (!key) return;
  @synchronized(RFArchiveHiddenProfiles()) {
    if (hidden) [RFArchiveHiddenProfiles() addObject:key];
    else [RFArchiveHiddenProfiles() removeObject:key];
  }
}

BOOL RFArchiveIsHiddenProfile(NSString *username, NSString *account) {
  NSString *key = RFHiddenProfileKey(username, account);
  if (!key) return NO;
  @synchronized(RFArchiveHiddenProfiles()) {
    return [RFArchiveHiddenProfiles() containsObject:key];
  }
}

#pragma mark - Cursors

NSString *RFArchiveCursor(double before) {
  return before > 0 ? [kRFArchiveCursorPrefix stringByAppendingFormat:@"%.0f", before] : nil;
}

double RFArchiveCursorTime(id cursor) {
  if (![cursor isKindOfClass:NSString.class] || ![cursor hasPrefix:kRFArchiveCursorPrefix]) return 0;
  return [[cursor substringFromIndex:kRFArchiveCursorPrefix.length] doubleValue];
}

NSString *RFArchiveRecoverCursor(double before) {
  return before > 0 ? [kRFRecoverCursorPrefix stringByAppendingFormat:@"%.0f", before] : nil;
}

double RFArchiveRecoverCursorTime(id cursor) {
  if (![cursor isKindOfClass:NSString.class] || ![cursor hasPrefix:kRFRecoverCursorPrefix]) return 0;
  return [[cursor substringFromIndex:kRFRecoverCursorPrefix.length] doubleValue];
}

NSString *RFArchiveRecoverCursorFor(NSArray<NSDictionary *> *items) {
  double oldest = RFArchiveOldestTime(items);
  NSString *cursor = RFArchiveRecoverCursor(oldest);
  if (!cursor) return nil;
  NSCharacterSet *other = [NSCharacterSet alphanumericCharacterSet].invertedSet;
  NSMutableArray *seen = [NSMutableArray array];
  for (NSDictionary *item in items) {
    id identifier = [item isKindOfClass:NSDictionary.class] ? item[@"id"] : nil;
    if ([identifier isKindOfClass:NSString.class] && [identifier length] && [identifier rangeOfCharacterFromSet:other].location == NSNotFound &&
        [item[@"created_utc"] respondsToSelector:@selector(doubleValue)] && [item[@"created_utc"] doubleValue] == oldest)
      [seen addObject:identifier];
  }
  return seen.count ? [cursor stringByAppendingFormat:@":%@", [seen componentsJoinedByString:@","]] : cursor;
}

NSSet<NSString *> *RFArchiveRecoverCursorSeen(id cursor) {
  if (RFArchiveRecoverCursorTime(cursor) <= 0) return [NSSet set];
  NSArray *parts = [[cursor substringFromIndex:kRFRecoverCursorPrefix.length] componentsSeparatedByString:@":"];
  return parts.count > 1 && [parts[1] length] ? [NSSet setWithArray:[parts[1] componentsSeparatedByString:@","]] : [NSSet set];
}

NSArray<NSDictionary *> *RFArchiveUnseen(NSArray<NSDictionary *> *items, NSSet<NSString *> *seen) {
  if (!seen.count) return items;
  NSMutableArray *unseen = [NSMutableArray array];
  for (NSDictionary *item in items)
    if (![item isKindOfClass:NSDictionary.class] || ![item[@"id"] isKindOfClass:NSString.class] || ![seen containsObject:item[@"id"]]) [unseen addObject:item];
  return unseen;
}

double RFArchiveOldestTime(NSArray<NSDictionary *> *items) {
  double oldest = 0;
  for (NSDictionary *item in items) {
    double created = [item isKindOfClass:NSDictionary.class] && [item[@"created_utc"] respondsToSelector:@selector(doubleValue)]
                         ? [item[@"created_utc"] doubleValue]
                         : 0;
    if (created > 0 && (oldest == 0 || created < oldest)) oldest = created;
  }
  return oldest;
}

#pragma mark - Building Reddit's shapes

static NSString *gRFCommunityIcon;

void RFArchiveSetCommunityIcon(NSString *url) {
  @synchronized(RFArchiveHiddenProfiles()) {
    gRFCommunityIcon = [url copy];
  }
}

static NSString *RFCommunityIcon(void) {
  @synchronized(RFArchiveHiddenProfiles()) {
    return gRFCommunityIcon;
  }
}

static NSString *RFString(id value) { return [value isKindOfClass:NSString.class] ? value : nil; }

static NSNumber *RFNumber(id value) { return [value isKindOfClass:NSNumber.class] ? value : @0; }

static NSString *RFUnescape(NSString *text) {
  return [[[text stringByReplacingOccurrencesOfString:@"&lt;" withString:@"<"] stringByReplacingOccurrencesOfString:@"&gt;" withString:@">"]
      stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"];
}

static NSString *RFBase64(NSString *text) {
  return [[text dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
}

// Reddit's time format, "2026-11-29T17:16:45.001000+0000".
static NSString *RFDate(id createdUTC) {
  static NSDateFormatter *formatter;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    formatter = [NSDateFormatter new];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    formatter.dateFormat = @"yyyy-MM-dd'T'HH:mm:ss.SSSSSSZ";
  });
  double seconds = [createdUTC respondsToSelector:@selector(doubleValue)] ? [createdUTC doubleValue] : 0;
  @synchronized(formatter) {
    return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:seconds]];
  }
}

static BOOL RFIsPlaceholder(NSString *text) {
  NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  return !trimmed.length || [trimmed isEqualToString:@"[deleted]"] || [trimmed isEqualToString:@"[removed]"];
}

// A post card, with the cells of a text post's card in a profile.
static NSDictionary *RFPostCard(NSDictionary *post, NSString *icon) {
  NSString *identifier = RFString(post[@"id"]);
  NSString *title = RFString(post[@"title"]);
  NSString *subreddit = RFString(post[@"subreddit"]) ?: @"";
  if (!identifier.length || !title.length) return nil;
  NSString *name = [@"t3_" stringByAppendingString:identifier];
  NSString *(^cellId)(NSString *) = ^NSString *(NSString *kind) {
    return RFBase64([NSString stringWithFormat:@"%@-%@", kind, name]);
  };
  NSMutableArray *cells = [NSMutableArray array];
  [cells addObject:@{
    @"__typename" : @"MetadataCell",
    @"authorName" : [@"u/" stringByAppendingString:RFString(post[@"author"]) ?: @"[deleted]"],
    @"color" : @{@"__typename" : @"CustomCellColor", @"rgbaColor" : @"#0079D3FF"},
    @"createdAt" : RFDate(post[@"created_utc"]),
    @"detailsLink" : subreddit,
    @"detailsString" : [@"r/" stringByAppendingString:subreddit],
    @"iconPath" : icon,
    @"iconShape" : @"ROUND",
    @"id" : cellId(@"MetadataCell"),
    @"isBrandAffiliate" : @NO,
    @"isJoinButtonShown" : @NO,
    @"isOverflowButtonHidden" : @NO,
    @"isRecommended" : @NO,
    @"joinSubredditId" : RFString(post[@"subreddit_id"]) ?: (id)NSNull.null,
    @"mediaDomain" : NSNull.null,
    @"mediaPath" : NSNull.null,
    @"statusIndicators" : @[],
  }];
  [cells addObject:@{@"__typename" : @"TitleCell", @"id" : cellId(@"TitleCell"), @"isVisited" : @NO, @"title" : RFUnescape(title)}];
  // The "Recovered" tag, as a post flair under the title.
  NSString *badge = @"[{\"e\":\"text\",\"t\":\"Recovered\"}]";
  [cells addObject:@{
    @"__typename" : @"FlairCell",
    @"flair" : @{
      @"__typename" : @"PostFlair",
      @"richtext" : badge,
      @"template" : @{@"__typename" : @"FlairTemplate", @"backgroundColor" : @"#D93A00", @"textColor" : @"LIGHT", @"type" : @"richtext"},
      @"text" : @"Recovered",
      @"textColor" : @"LIGHT",
      @"type" : @"richtext",
    },
    @"id" : cellId(@"FlairCell"),
  }];
  NSString *text = RFString(post[@"selftext"]);
  if (text && !RFIsPlaceholder(text)) {
    // All of it (the card shows three lines), so RedditFilter's keyword filter checks the whole text.
    NSString *preview = [RFUnescape(text) stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    if (preview.length > 10000) preview = [preview substringToIndex:10000];
    [cells addObject:@{@"__typename" : @"PreviewTextCell", @"id" : cellId(@"PreviewTextCell"), @"isRead" : @NO,
                       @"numberOfLines" : @3, @"text" : preview}];
  }
  [cells addObject:@{
    @"__typename" : @"ActionCell",
    @"commentCount" : RFNumber(post[@"num_comments"]),
    @"id" : cellId(@"ActionCell"),
    @"isCrosspostable" : @NO,
    @"isInteractionDisabled" : @NO,
    @"isModeratable" : @NO,
    @"isScoreHidden" : @NO,
    @"isTranslatable" : @NO,
    @"isTranslated" : @NO,
    @"repostCount" : NSNull.null,
    @"score" : RFNumber(post[@"score"]),
    @"shareCount" : @0,
    @"shareImagePath" : NSNull.null,
    @"translatedLanguage" : NSNull.null,
    @"voteState" : @"NONE",
  }];
  [cells addObject:@{@"__typename" : @"MarginCell", @"color" : @{@"__typename" : @"NativeCellColor", @"name" : @"CANVAS"},
                     @"height" : @8, @"id" : cellId(@"MarginCell")}];
  return @{
    @"__typename" : @"FeedElementEdge",
    @"node" : @{@"__typename" : @"CellGroup", @"adPayload" : NSNull.null, @"aiDisclosure" : NSNull.null, @"cells" : cells,
                @"groupId" : name, @"id" : RFBase64(name), @"recommendationContext" : NSNull.null},
  };
}

static NSDictionary *RFPageInfo(NSString *nextCursor) {
  return @{@"__typename" : @"PageInfo", @"endCursor" : nextCursor ?: (id)NSNull.null, @"hasNextPage" : nextCursor ? @YES : @NO};
}

NSData *RFArchiveProfilePostsAnswer(NSData *redditAnswer, NSArray<NSDictionary *> *posts, BOOL hideNSFW, NSString *nextCursor) {
  NSMutableArray *edges = [NSMutableArray array];
  // Reddit's banner first: it says why the posts come from the archive.
  id reddit = redditAnswer.length ? [NSJSONSerialization JSONObjectWithData:redditAnswer options:0 error:NULL] : nil;
  if ([reddit isKindOfClass:NSDictionary.class]) {
    NSArray *redditEdges = reddit[@"data"][@"profileFeed"][@"elements"][@"edges"];
    if ([redditEdges isKindOfClass:NSArray.class]) [edges addObjectsFromArray:redditEdges];
  }
  NSString *icon = RFCommunityIcon();
  for (NSDictionary *post in icon.length ? posts : @[]) {
    if (![post isKindOfClass:NSDictionary.class]) continue;
    if (hideNSFW && [post[@"over_18"] isEqual:@YES]) continue;
    NSDictionary *card = RFPostCard(post, icon);
    if (card) [edges addObject:card];
  }
  NSDictionary *answer = @{@"data" : @{
    @"profileAvailability" : @{@"__typename" : @"Redditor"},
    @"profileFeed" : @{
      @"__typename" : @"SDProfileFeed",
      @"elements" : @{@"__typename" : @"FeedElementConnection", @"dist" : NSNull.null, @"edges" : edges,
                      @"pageInfo" : RFPageInfo(nextCursor), @"prefetchContext" : NSNull.null},
    },
  }};
  return [NSJSONSerialization dataWithJSONObject:answer options:0 error:NULL];
}

// A comment as Reddit's Comments tab lists one.
static NSDictionary *RFProfileComment(NSDictionary *comment, NSDictionary *postTitles) {
  NSString *identifier = RFString(comment[@"id"]), *body = RFString(comment[@"body"]);
  NSString *linkId = RFString(comment[@"link_id"]), *parentId = RFString(comment[@"parent_id"]);
  if (!identifier.length || !body || RFIsPlaceholder(body) || ![linkId hasPrefix:@"t3_"]) return nil;
  NSString *author = RFString(comment[@"author"]) ?: @"[deleted]";
  NSString *authorId = RFString(comment[@"author_fullname"]) ?: @"";
  NSString *subreddit = RFString(comment[@"subreddit"]) ?: @"";
  NSString *markdown = RFUnescape(body);
  return @{
    @"__typename" : @"CommentEdge",
    @"node" : @{
      @"__typename" : @"Comment",
      @"authorFlair" : NSNull.null, // the Comments tab drops comments with flair it didn't ask for
      @"authorInfo" : @{
        @"__typename" : @"Redditor",
        @"attributes" : @{
          @"__typename" : @"RedditorAttributes",
          @"redditHandleInfo" : @{@"__typename" : @"RedditorHandleInfo", @"displayName" : author,
                                  @"prefixedUsername" : [@"u/" stringByAppendingString:author], @"username" : author},
          @"redditorType" : @"USER",
        },
        @"displayName" : author,
        @"icon" : @{@"__typename" : @"MediaSource", @"url" : @"https://www.redditstatic.com/avatars/defaults/v2/avatar_default_1.png"},
        @"id" : authorId,
        @"isCakeDayNow" : @NO,
        @"profile" : @{@"__typename" : @"Profile", @"isNsfw" : @NO, @"isQuarantined" : @NO},
      },
      @"awardings" : @[],
      @"commentPrivateInfo" : NSNull.null,
      @"commentStats" : NSNull.null,
      @"content" : @{
        @"__typename" : @"Content",
        @"markdown" : markdown,
        @"richtext" : RFArchiveRichText(markdown, nil) ?: (id)NSNull.null,
        @"richtextMedia" : @[],
        @"translationInfo" : @{@"__typename" : @"TranslationInfo", @"isTranslated" : @NO, @"translatedLanguage" : NSNull.null},
      },
      @"createdAt" : RFDate(comment[@"created_utc"]),
      @"distinguishedAs" : NSNull.null,
      @"editedAt" : NSNull.null,
      @"id" : [@"t1_" stringByAppendingString:identifier],
      @"initiallyCollapsedReason" : NSNull.null,
      @"isArchived" : @NO,
      @"isGildable" : @NO,
      @"isInitiallyCollapsed" : @NO,
      @"isLocked" : @NO,
      @"isOP" : @NO,
      @"isOwnComment" : @NO,
      @"isSaved" : @NO,
      @"isScoreHidden" : @NO,
      @"isStickied" : @NO,
      @"isTranslatable" : @NO,
      @"moderationInfo" : NSNull.null,
      @"parent" : @{@"__typename" : [parentId hasPrefix:@"t1_"] ? @"Comment" : @"SubredditPost", @"id" : parentId ?: linkId},
      @"permalink" : RFString(comment[@"permalink"]) ?: @"",
      @"postInfo" : @{
        @"__typename" : @"SubredditPost",
        @"id" : linkId,
        @"isNsfw" : @NO,
        // Marked "Recovered" in the grey line under the title, after the community: the tab shows none of
        // Reddit's own markers (flair makes it drop the comment), and the name stays for opening it.
        @"subreddit" : @{@"__typename" : @"Subreddit", @"id" : RFString(comment[@"subreddit_id"]) ?: @"", @"isQuarantined" : @NO,
                         @"name" : subreddit, @"prefixedName" : [NSString stringWithFormat:@"r/%@ \u00b7 Recovered", subreddit],
                         @"tippingStatus" : NSNull.null},
        @"title" : postTitles[linkId] ? RFUnescape(postTitles[linkId]) : @"",
      },
      @"score" : RFNumber(comment[@"score"]),
      @"voteState" : @"NONE",
    },
  };
}

NSData *RFArchiveUserCommentsAnswer(NSArray<NSDictionary *> *comments, NSDictionary<NSString *, NSString *> *postTitles,
                                    NSString *nextCursor) {
  NSMutableArray *edges = [NSMutableArray array];
  for (NSDictionary *comment in comments) {
    NSDictionary *edge = [comment isKindOfClass:NSDictionary.class] ? RFProfileComment(comment, postTitles) : nil;
    if (edge) [edges addObject:edge];
  }
  NSDictionary *answer = @{@"data" : @{@"redditorInfoByName" : @{
    @"__typename" : @"Redditor",
    @"comments" : @{@"__typename" : @"CommentConnection", @"edges" : edges, @"pageInfo" : RFPageInfo(nextCursor)},
  }}};
  return [NSJSONSerialization dataWithJSONObject:answer options:0 error:NULL];
}

#pragma mark - Deleted posts on profiles

// Reddit's time format back to seconds since 1970, or 0.
static double RFTime(id createdAt) {
  static NSDateFormatter *formatter;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    formatter = [NSDateFormatter new];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.dateFormat = @"yyyy-MM-dd'T'HH:mm:ss.SSSSSSZ";
  });
  if (![createdAt isKindOfClass:NSString.class]) return 0;
  @synchronized(formatter) {
    return [[formatter dateFromString:createdAt] timeIntervalSince1970];
  }
}

static NSArray *RFProfileEdges(id json) {
  id elements = [json isKindOfClass:NSDictionary.class] ? json[@"data"] : nil;
  elements = [elements isKindOfClass:NSDictionary.class] ? elements[@"profileFeed"] : nil;
  elements = [elements isKindOfClass:NSDictionary.class] ? elements[@"elements"] : nil;
  NSArray *edges = [elements isKindOfClass:NSDictionary.class] ? elements[@"edges"] : nil;
  return [edges isKindOfClass:NSArray.class] ? edges : nil;
}

// A post card's post ("t3_…") and time, or nil for anything else on the page.
static NSString *RFCardPost(id edge, double *time) {
  NSDictionary *node = [edge isKindOfClass:NSDictionary.class] ? edge[@"node"] : nil;
  if (![node isKindOfClass:NSDictionary.class] || ![node[@"__typename"] isEqual:@"CellGroup"]) return nil;
  NSString *name = RFString(node[@"groupId"]);
  // A post the filters hid is still on the page, so it isn't looked for in the archive.
  if ([name hasPrefix:kRFHiddenCardPrefix]) name = [name substringFromIndex:kRFHiddenCardPrefix.length];
  if (![name hasPrefix:@"t3_"]) return nil;
  if (time) {
    *time = 0;
    for (NSDictionary *cell in [node[@"cells"] isKindOfClass:NSArray.class] ? node[@"cells"] : @[])
      if ([cell isKindOfClass:NSDictionary.class] && [cell[@"__typename"] isEqual:@"MetadataCell"]) *time = RFTime(cell[@"createdAt"]);
  }
  return name;
}

NSDictionary *RFArchiveProfilePageSpan(NSData *data) {
  NSArray *edges = data.length ? RFProfileEdges([NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]) : nil;
  NSMutableSet *posts = [NSMutableSet set];
  double oldest = 0, newest = 0;
  for (id edge in edges) {
    double time = 0;
    NSString *name = RFCardPost(edge, &time);
    if (!name) continue;
    [posts addObject:name];
    if (time > 0 && (oldest == 0 || time < oldest)) oldest = time;
    if (time > newest) newest = time;
  }
  if (!posts.count || oldest == 0) return nil;
  id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
  id pageInfo = [json isKindOfClass:NSDictionary.class] ? json[@"data"] : nil;
  pageInfo = [pageInfo isKindOfClass:NSDictionary.class] ? pageInfo[@"profileFeed"] : nil;
  pageInfo = [pageInfo isKindOfClass:NSDictionary.class] ? pageInfo[@"elements"] : nil;
  pageInfo = [pageInfo isKindOfClass:NSDictionary.class] ? pageInfo[@"pageInfo"] : nil;
  // Without it where the page ends isn't known, so nothing could be put in the right place.
  if (![pageInfo isKindOfClass:NSDictionary.class] || ![pageInfo[@"hasNextPage"] isKindOfClass:NSNumber.class]) return nil;
  BOOL more = [pageInfo[@"hasNextPage"] boolValue];
  return @{@"posts" : posts, @"oldest" : @(oldest), @"newest" : @(newest), @"hasNextPage" : @(more)};
}

NSArray<NSString *> *RFArchiveMissingProfilePosts(NSArray<NSDictionary *> *archived, NSSet<NSString *> *shown, double oldest, double newest) {
  NSMutableOrderedSet *missing = [NSMutableOrderedSet orderedSet];
  for (NSDictionary *post in archived) {
    if (![post isKindOfClass:NSDictionary.class]) continue;
    NSString *identifier = RFString(post[@"id"]);
    double created = [post[@"created_utc"] respondsToSelector:@selector(doubleValue)] ? [post[@"created_utc"] doubleValue] : 0;
    if (!identifier.length || created < oldest || (newest > 0 && created > newest)) continue;
    NSString *name = [@"t3_" stringByAppendingString:identifier];
    if (![shown containsObject:name]) [missing addObject:name];
  }
  return missing.array;
}

// Whether the archive saw the post removed or deleted after it saved it.
static BOOL RFArchiveSawRemoved(NSDictionary *post) {
  NSDictionary *meta = [post isKindOfClass:NSDictionary.class] && [post[@"_meta"] isKindOfClass:NSDictionary.class] ? post[@"_meta"] : nil;
  return [meta[@"was_deleted_later"] isEqual:@YES] || [RFString(meta[@"removal_type"]) length] > 0;
}

// The items of a list in a GraphQL answer that came with an error: a field Reddit couldn't fill
// comes as null, so a missing author on one of them doesn't mean it was deleted.
static NSIndexSet *RFArchiveErroredItems(id json, NSString *list) {
  NSMutableIndexSet *errored = [NSMutableIndexSet indexSet];
  id errors = [json isKindOfClass:NSDictionary.class] ? json[@"errors"] : nil;
  for (id error in [errors isKindOfClass:NSArray.class] ? errors : @[]) {
    id path = [error isKindOfClass:NSDictionary.class] ? error[@"path"] : nil;
    if (![path isKindOfClass:NSArray.class] || [path count] < 2 || ![path[0] isEqual:list]) continue;
    if ([path[1] isKindOfClass:NSNumber.class] && [path[1] integerValue] >= 0) [errored addIndex:[path[1] unsignedIntegerValue]];
  }
  return errored;
}

NSSet<NSString *> *RFArchiveGonePosts(NSData *details, NSArray<NSString *> *candidates, NSArray<NSDictionary *> *archived) {
  id json = details.length ? [NSJSONSerialization JSONObjectWithData:details options:0 error:NULL] : nil;
  id posts = [json isKindOfClass:NSDictionary.class] ? json[@"data"] : nil;
  posts = [posts isKindOfClass:NSDictionary.class] ? posts[@"postsInfoByIds"] : nil;
  if (![posts isKindOfClass:NSArray.class]) return [NSSet set]; // no answer: nothing is known to be gone
  NSSet *wanted = [NSSet setWithArray:candidates];
  NSMutableSet *gone = [NSMutableSet set], *answered = [NSMutableSet set];
  NSIndexSet *errored = RFArchiveErroredItems(json, @"postsInfoByIds");
  for (NSUInteger i = 0; i < [posts count]; i++) {
    id post = posts[i];
    NSString *name = [post isKindOfClass:NSDictionary.class] ? RFString(post[@"id"]) : nil;
    if (![wanted containsObject:name]) continue;
    [answered addObject:name];
    // Removed, or deleted: on its author's own profile, a post without an author is one they deleted.
    // Anything else was left out for another reason (a filter, or its author hiding it). So is a post
    // missing from the answer, which can be one Reddit won't show here, such as an NSFW one.
    if ([post[@"removedByCategory"] isKindOfClass:NSString.class] || [post[@"__typename"] isEqual:@"DeletedSubredditPost"] ||
        (post[@"authorInfo"] == NSNull.null && ![errored containsIndex:i]))
      [gone addObject:name];
  }
  // Reddit leaves some removed posts out of its answer altogether: those count when the archive saw
  // them removed or deleted too.
  for (NSDictionary *post in archived) {
    NSString *identifier = [post isKindOfClass:NSDictionary.class] ? RFString(post[@"id"]) : nil;
    NSString *name = identifier ? [@"t3_" stringByAppendingString:identifier] : nil;
    if (name && [wanted containsObject:name] && ![answered containsObject:name] && RFArchiveSawRemoved(post)) [gone addObject:name];
  }
  return gone;
}

NSData *RFArchiveProfileWithRecovered(NSData *data, NSData *cards) {
  if (!data.length || !cards.length) return nil;
  NSMutableDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:NULL];
  NSMutableArray *edges = (NSMutableArray *)RFProfileEdges(json);
  NSArray *recovered = RFProfileEdges([NSJSONSerialization JSONObjectWithData:cards options:0 error:NULL]);
  if (![edges isKindOfClass:NSMutableArray.class] || !recovered.count) return nil;
  BOOL changed = NO;
  // Each goes before the first post on the page that's older, so the page stays newest first.
  for (id card in recovered) {
    double created = 0;
    if (!RFCardPost(card, &created)) continue;
    NSUInteger at = edges.count;
    for (NSUInteger i = 0; i < edges.count; i++) {
      double time = 0;
      if (RFCardPost(edges[i], &time) && time > 0 && time < created) {
        at = i;
        break;
      }
    }
    [edges insertObject:card atIndex:at];
    changed = YES;
  }
  return changed ? [NSJSONSerialization dataWithJSONObject:json options:0 error:NULL] : nil;
}

#pragma mark - Page boundaries

static NSMutableDictionary<NSString *, NSNumber *> *RFPageBoundaries(void) {
  static NSMutableDictionary *boundaries;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ boundaries = [NSMutableDictionary dictionary]; });
  return boundaries;
}

void RFArchiveNotePageBoundary(NSString *kind, NSString *username, NSString *account, NSString *nextCursor, double oldest) {
  NSString *key = RFHiddenProfileKey(username, account);
  if (!key || ![nextCursor isKindOfClass:NSString.class] || !nextCursor.length || oldest <= 0) return;
  @synchronized(RFPageBoundaries()) {
    if (RFPageBoundaries().count > 200) [RFPageBoundaries() removeAllObjects];
    RFPageBoundaries()[[key stringByAppendingFormat:@" %@ %@", kind ?: @"", nextCursor]] = @(oldest);
  }
}

double RFArchivePageBoundary(NSString *kind, NSString *username, NSString *account, NSString *cursor) {
  NSString *key = RFHiddenProfileKey(username, account);
  if (!key || ![cursor isKindOfClass:NSString.class] || !cursor.length) return 0;
  @synchronized(RFPageBoundaries()) {
    return [RFPageBoundaries()[[key stringByAppendingFormat:@" %@ %@", kind ?: @"", cursor]] doubleValue];
  }
}

NSString *RFArchiveNextCursor(NSData *data) {
  id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
  id info = [json isKindOfClass:NSDictionary.class] ? json[@"data"] : nil;
  info = [info isKindOfClass:NSDictionary.class] ? info[@"profileFeed"] : nil;
  info = [info isKindOfClass:NSDictionary.class] ? info[@"elements"] : nil;
  info = [info isKindOfClass:NSDictionary.class] ? info[@"pageInfo"] : nil;
  return [info isKindOfClass:NSDictionary.class] ? RFString(info[@"endCursor"]) : nil;
}

#pragma mark - Deleted comments on profiles

// The Comments answer's connection ({edges, pageInfo}), or nil.
static NSDictionary *RFCommentsConnection(id json) {
  id comments = [json isKindOfClass:NSDictionary.class] ? json[@"data"] : nil;
  comments = [comments isKindOfClass:NSDictionary.class] ? comments[@"redditorInfoByName"] : nil;
  comments = [comments isKindOfClass:NSDictionary.class] ? comments[@"comments"] : nil;
  return [comments isKindOfClass:NSDictionary.class] && [comments[@"edges"] isKindOfClass:NSArray.class] ? comments : nil;
}

NSData *RFArchiveWithNextCursor(NSData *data, NSString *cursor) {
  if (!data.length || !cursor.length) return nil;
  NSMutableDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:NULL];
  id connection = RFCommentsConnection(json);
  if (!connection) {
    connection = [json isKindOfClass:NSDictionary.class] ? json[@"data"] : nil;
    connection = [connection isKindOfClass:NSDictionary.class] ? connection[@"profileFeed"] : nil;
    connection = [connection isKindOfClass:NSDictionary.class] ? connection[@"elements"] : nil;
  }
  if (![connection isKindOfClass:NSMutableDictionary.class]) return nil;
  connection[@"pageInfo"] = RFPageInfo(cursor);
  return [NSJSONSerialization dataWithJSONObject:json options:0 error:NULL];
}

// A comment's id ("t1_…") and time, or nil.
static NSString *RFEdgeComment(id edge, double *time) {
  NSDictionary *node = [edge isKindOfClass:NSDictionary.class] ? edge[@"node"] : nil;
  NSString *name = [node isKindOfClass:NSDictionary.class] ? RFString(node[@"id"]) : nil;
  if (![name hasPrefix:@"t1_"]) return nil;
  if (time) *time = RFTime(node[@"createdAt"]);
  return name;
}

NSDictionary *RFArchiveCommentsPageSpan(NSData *data) {
  NSDictionary *connection = data.length ? RFCommentsConnection([NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]) : nil;
  if (!connection) return nil;
  NSMutableSet *comments = [NSMutableSet set];
  double oldest = 0, newest = 0;
  for (id edge in connection[@"edges"]) {
    double time = 0;
    NSString *name = RFEdgeComment(edge, &time);
    if (!name) continue;
    [comments addObject:name];
    if (time > 0 && (oldest == 0 || time < oldest)) oldest = time;
    if (time > newest) newest = time;
  }
  NSDictionary *pageInfo = [connection[@"pageInfo"] isKindOfClass:NSDictionary.class] ? connection[@"pageInfo"] : nil;
  // Without it where the page ends isn't known, so nothing could be put in the right place.
  if (![pageInfo[@"hasNextPage"] isKindOfClass:NSNumber.class]) return nil;
  BOOL more = [pageInfo[@"hasNextPage"] boolValue];
  // Comments without times can't be placed; an empty page can only be the end.
  if (comments.count ? oldest == 0 : more) return nil;
  NSMutableDictionary *span = [@{@"comments" : comments, @"oldest" : @(oldest), @"newest" : @(newest), @"hasNextPage" : @(more)} mutableCopy];
  if (RFString(pageInfo[@"endCursor"]).length) span[@"endCursor"] = pageInfo[@"endCursor"];
  return span;
}

NSArray<NSString *> *RFArchiveMissingProfileComments(NSArray<NSDictionary *> *archived, NSSet<NSString *> *shown, double oldest,
                                                     double newest) {
  NSMutableOrderedSet *missing = [NSMutableOrderedSet orderedSet];
  for (NSDictionary *comment in archived) {
    if (![comment isKindOfClass:NSDictionary.class]) continue;
    NSString *identifier = RFString(comment[@"id"]);
    double created = [comment[@"created_utc"] respondsToSelector:@selector(doubleValue)] ? [comment[@"created_utc"] doubleValue] : 0;
    if (!identifier.length || created < oldest || (newest > 0 && created > newest)) continue;
    NSString *name = [@"t1_" stringByAppendingString:identifier];
    if (![shown containsObject:name]) [missing addObject:name];
  }
  return missing.array;
}

// LiveCommentsByIds, as Reddit 2026.50 knows it (tests/reddit-contract.txt checks a new build still has it).
static NSString *const kRFCommentsByIdsOperation = @"LiveCommentsByIds";
static NSString *const kRFCommentsByIdsHash = @"ecd96abad506de4d8e7d2e7173ae27eb128874e39fb6d4b31a07c043fc570dbf";

NSURLRequest *RFArchiveCommentsByIdsRequest(NSURLRequest *signedIn, NSArray<NSString *> *ids) {
  if (!signedIn || !ids.count) return nil;
  if (ids.count > 100) ids = [ids subarrayWithRange:NSMakeRange(0, 100)];
  NSDictionary *body = @{
    @"operationName" : kRFCommentsByIdsOperation,
    @"variables" : @{@"ids" : ids},
    @"extensions" : @{@"persistedQuery" : @{@"version" : @1, @"sha256Hash" : kRFCommentsByIdsHash}},
  };
  NSData *data = [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];
  if (!data) return nil;
  NSMutableURLRequest *request = [signedIn mutableCopy];
  request.HTTPMethod = @"POST";
  request.HTTPBody = data;
  // The login headers stay; the Apollo labels are this operation's.
  NSMutableDictionary *headers = [request.allHTTPHeaderFields mutableCopy] ?: [NSMutableDictionary dictionary];
  for (NSString *name in request.allHTTPHeaderFields)
    if ([name.uppercaseString hasPrefix:@"X-APOLLO-"]) [headers removeObjectForKey:name];
  headers[@"X-APOLLO-OPERATION-NAME"] = kRFCommentsByIdsOperation;
  headers[@"X-APOLLO-OPERATION-ID"] = kRFCommentsByIdsHash;
  headers[@"Content-Length"] = [NSString stringWithFormat:@"%lu", (unsigned long)data.length];
  request.allHTTPHeaderFields = headers;
  return request;
}

NSSet<NSString *> *RFArchiveGoneComments(NSData *answer, NSArray<NSString *> *candidates, NSArray<NSDictionary *> *archived) {
  id json = answer.length ? [NSJSONSerialization JSONObjectWithData:answer options:0 error:NULL] : nil;
  id comments = [json isKindOfClass:NSDictionary.class] ? json[@"data"] : nil;
  comments = [comments isKindOfClass:NSDictionary.class] ? comments[@"commentsByIds"] : nil;
  // No answer (Reddit says "persisted query not found" with data null when it no longer knows the
  // request): nothing is known to be gone.
  if (![comments isKindOfClass:NSArray.class]) return [NSSet set];
  NSSet *wanted = [NSSet setWithArray:candidates];
  NSMutableSet *gone = [NSMutableSet set], *answered = [NSMutableSet set];
  NSIndexSet *errored = RFArchiveErroredItems(json, @"commentsByIds");
  for (NSUInteger i = 0; i < [comments count]; i++) {
    id comment = comments[i];
    NSString *name = [comment isKindOfClass:NSDictionary.class] ? RFString(comment[@"id"]) : nil;
    if (![wanted containsObject:name]) continue;
    [answered addObject:name];
    // Anything else on the page's span was left out for another reason (such as a community Reddit
    // doesn't show here), so it isn't brought back.
    if ([comment[@"removedByCategory"] isKindOfClass:NSString.class] || [comment[@"isRemoved"] isEqual:@YES] ||
        (comment[@"authorInfo"] == NSNull.null && ![errored containsIndex:i]))
      [gone addObject:name];
  }
  for (NSDictionary *comment in archived) {
    NSString *identifier = [comment isKindOfClass:NSDictionary.class] ? RFString(comment[@"id"]) : nil;
    NSString *name = identifier ? [@"t1_" stringByAppendingString:identifier] : nil;
    if (name && [wanted containsObject:name] && ![answered containsObject:name] && RFArchiveSawRemoved(comment)) [gone addObject:name];
  }
  return gone;
}

NSData *RFArchiveCommentsWithRecovered(NSData *data, NSData *recovered) {
  if (!data.length || !recovered.length) return nil;
  NSMutableDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:NULL];
  NSMutableArray *edges = RFCommentsConnection(json)[@"edges"];
  NSArray *added = RFCommentsConnection([NSJSONSerialization JSONObjectWithData:recovered options:0 error:NULL])[@"edges"];
  if (![edges isKindOfClass:NSMutableArray.class] || !added.count) return nil;
  BOOL changed = NO;
  // Each goes before the first comment on the page that's older, so the page stays newest first.
  for (id edge in added) {
    double created = 0;
    NSString *name = RFEdgeComment(edge, &created);
    if (!name) continue;
    NSUInteger at = edges.count;
    BOOL already = NO;
    for (NSUInteger i = 0; i < edges.count; i++) {
      double time = 0;
      NSString *other = RFEdgeComment(edges[i], &time);
      if ([other isEqualToString:name]) {
        already = YES;
        break;
      }
      if (other && time > 0 && time < created && at == edges.count) at = i;
    }
    if (already) continue;
    [edges insertObject:edge atIndex:at];
    changed = YES;
  }
  return changed ? [NSJSONSerialization dataWithJSONObject:json options:0 error:NULL] : nil;
}

#pragma mark - Past the last page

// A post card's or comment's time, or 0 for anything else (or one without a time).
static double RFItemEdgeTime(id edge) {
  double time = 0;
  if (RFCardPost(edge, &time) || RFEdgeComment(edge, &time)) return time;
  return 0;
}

// The posts or comments list of an answer read with mutable containers, or nil.
static NSMutableArray *RFMutableItemEdges(id json) {
  id edges = RFCommentsConnection(json)[@"edges"] ?: RFProfileEdges(json);
  return [edges isKindOfClass:NSMutableArray.class] ? edges : nil;
}

NSDictionary *RFArchiveCutPage(NSData *data, double before) {
  if (!data.length) return nil;
  NSMutableDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:NULL];
  NSMutableArray *edges = RFMutableItemEdges(json);
  NSIndexSet *older = before > 0 ? [edges indexesOfObjectsPassingTest:^BOOL(id edge, NSUInteger i, BOOL *stop) {
    double time = RFItemEdgeTime(edge);
    return time > 0 && time < before;
  }] : nil;
  if (!older.count) return @{@"page" : data, @"held" : @[]};
  NSArray *held = [edges objectsAtIndexes:older];
  [edges removeObjectsAtIndexes:older];
  NSData *page = [NSJSONSerialization dataWithJSONObject:json options:0 error:NULL];
  return page ? @{@"page" : page, @"held" : held} : @{@"page" : data, @"held" : @[]};
}

static NSMutableDictionary<NSString *, NSArray *> *RFHeldEdges(void) {
  static NSMutableDictionary *held;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ held = [NSMutableDictionary dictionary]; });
  return held;
}

static NSMutableArray<NSString *> *RFHeldOrder(void) {
  static NSMutableArray *order;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ order = [NSMutableArray array]; });
  return order;
}

static NSString *RFHeldKey(NSString *kind, NSString *username, NSString *account, NSString *cursor) {
  NSString *key = RFHiddenProfileKey(username, account);
  return key && [cursor isKindOfClass:NSString.class] && cursor.length ? [key stringByAppendingFormat:@" %@ %@", kind ?: @"", cursor] : nil;
}

void RFArchiveHoldEdges(NSString *kind, NSString *username, NSString *account, NSString *cursor, NSArray *edges) {
  NSString *key = RFHeldKey(kind, username, account, cursor);
  if (!key || !edges.count) return;
  @synchronized(RFHeldEdges()) {
    if (!RFHeldEdges()[key]) [RFHeldOrder() addObject:key];
    RFHeldEdges()[key] = [edges copy];
    // A few lists' worth: the oldest go first.
    while (RFHeldOrder().count > 20) {
      [RFHeldEdges() removeObjectForKey:RFHeldOrder().firstObject];
      [RFHeldOrder() removeObjectAtIndex:0];
    }
  }
}

NSArray *RFArchiveHeldEdges(NSString *kind, NSString *username, NSString *account, NSString *cursor) {
  NSString *key = RFHeldKey(kind, username, account, cursor);
  if (!key) return @[];
  @synchronized(RFHeldEdges()) {
    return RFHeldEdges()[key] ?: @[];
  }
}

NSDictionary *RFArchiveDueEdges(NSArray *held, double before) {
  NSMutableArray *due = [NSMutableArray array], *rest = [NSMutableArray array];
  for (id edge in held) {
    double time = RFItemEdgeTime(edge);
    [(before <= 0 || time <= 0 || time >= before ? due : rest) addObject:edge];
  }
  return @{@"due" : due, @"rest" : rest};
}

NSData *RFArchiveWithEdges(NSData *page, NSArray *edges) {
  if (!page.length || !edges.count) return nil;
  NSMutableDictionary *json = [NSJSONSerialization JSONObjectWithData:page options:NSJSONReadingMutableContainers error:NULL];
  NSMutableArray *list = RFMutableItemEdges(json);
  if (!list) return nil;
  // Each goes before the first item that's older, so the page stays newest first.
  for (id edge in edges) {
    double created = RFItemEdgeTime(edge);
    NSUInteger at = list.count;
    for (NSUInteger i = 0; created > 0 && i < list.count; i++) {
      double time = RFItemEdgeTime(list[i]);
      if (time > 0 && time < created) {
        at = i;
        break;
      }
    }
    [list insertObject:edge atIndex:at];
  }
  return [NSJSONSerialization dataWithJSONObject:json options:0 error:NULL];
}

void RFArchiveNoteResume(NSString *kind, NSString *username, NSString *account, NSString *cursor, double floor, NSString *redditCursor) {
  if (floor <= 0 || ![redditCursor isKindOfClass:NSString.class] || !redditCursor.length) return;
  RFArchiveHoldEdges(kind, username, [NSString stringWithFormat:@"%@ resume", account ?: @""], cursor, @[ @{@"floor" : @(floor), @"cursor" : redditCursor} ]);
}

NSDictionary *RFArchiveResume(NSString *kind, NSString *username, NSString *account, NSString *cursor) {
  return RFArchiveHeldEdges(kind, username, [NSString stringWithFormat:@"%@ resume", account ?: @""], cursor).firstObject;
}
