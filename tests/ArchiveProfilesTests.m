// Run with ./tests/run.sh
//
// Hidden profiles (ArchiveProfiles.m): telling a hidden profile from its answers, and turning the
// archive's posts and comments into Reddit's post cards and comments, shaped like Reddit's answers.
#import <Foundation/Foundation.h>
#import "ArchiveProfiles.h"

static void Check(BOOL condition, NSString *message) {
  if (!condition) {
    NSLog(@"FAIL: %@", message);
    exit(1);
  }
}

static NSData *JSON(id object) { return [NSJSONSerialization dataWithJSONObject:object options:0 error:NULL]; }
static id Parse(NSData *data) { return [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]; }

static NSDictionary *ProfileAnswer(NSArray *nodes) {
  NSMutableArray *edges = [NSMutableArray array];
  for (NSDictionary *node in nodes) [edges addObject:@{@"__typename" : @"FeedElementEdge", @"node" : node}];
  return @{@"data" : @{@"profileFeed" : @{@"elements" : @{@"edges" : edges, @"pageInfo" : @{@"hasNextPage" : @NO, @"endCursor" : @""}}}}};
}

static NSArray *RFProfileEdgesForTest(NSData *data) { return Parse(data)[@"data"][@"profileFeed"][@"elements"][@"edges"]; }

static NSString *Base64(NSString *text) { return [[text dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0]; }

int main(void) {
  @autoreleasepool {
    NSDictionary *banner = @{@"__typename" : @"ProfilesNoContentBannerUnit", @"profileNoContentType" : @"POST_VISITOR_FILTERED", @"userName" : @"someone"};
    NSData *hidden = JSON(ProfileAnswer(@[ banner ]));

    // Telling hidden profiles apart
    Check(RFArchiveProfileIsHidden(hidden), @"Find a hidden profile from its banner");
    NSMutableDictionary *noPosts = [banner mutableCopy];
    noPosts[@"profileNoContentType"] = @"POST_EMPTY";
    Check(!RFArchiveProfileIsHidden(JSON(ProfileAnswer(@[ noPosts ]))), @"Leave a profile with no posts alone");
    Check(!RFArchiveProfileIsHidden(JSON(ProfileAnswer(@[ banner, @{@"__typename" : @"CellGroup"} ]))), @"Leave a profile with posts alone");
    Check(!RFArchiveProfileIsHidden(nil) && !RFArchiveProfileIsHidden([@"x" dataUsingEncoding:NSUTF8StringEncoding]), @"Leave broken answers alone");
    NSData *noComments = JSON(@{@"data" : @{@"redditorInfoByName" : @{@"comments" : @{@"edges" : @[]}}}});
    Check(RFArchiveUserCommentsIsEmpty(noComments), @"See an empty Comments answer");
    Check(!RFArchiveUserCommentsIsEmpty(JSON(@{@"data" : @{@"redditorInfoByName" : @{@"comments" : @{@"edges" : @[ @{} ]}}}})),
          @"See a Comments answer with comments");
    RFArchiveNoteProfile(@"Someone", @"t2_me", YES);
    Check(RFArchiveIsHiddenProfile(@"someone", @"t2_me") && !RFArchiveIsHiddenProfile(@"other", @"t2_me"),
          @"Remember hidden profiles, ignoring case");
    Check(!RFArchiveIsHiddenProfile(@"someone", @"t2_other"), @"Remember hidden profiles per account");
    RFArchiveNoteProfile(@"someone", @"t2_me", NO);
    Check(!RFArchiveIsHiddenProfile(@"someone", @"t2_me"), @"Forget a hidden profile once it's public");

    // Cursors
    Check(RFArchiveCursorTime(RFArchiveCursor(1700000000)) == 1700000000, @"Read back the archive's own cursor");
    Check(RFArchiveRecoverCursorTime(RFArchiveRecoverCursor(1700000000)) == 1700000000 && RFArchiveRecoverCursor(0) == nil,
          @"Read back the cursor for the pages after a profile's last one");
    Check(RFArchiveCursorTime(RFArchiveRecoverCursor(1700000000)) == 0 && RFArchiveRecoverCursorTime(RFArchiveCursor(1700000000)) == 0 &&
              RFArchiveRecoverCursorTime(@"dDNfMnhiaHFj") == 0 && RFArchiveRecoverCursorTime(nil) == 0,
          @"Never take one kind of cursor for the other, or Reddit's for either");
    NSArray *tied = @[ @{@"id" : @"a", @"created_utc" : @1700000500}, @{@"id" : @"b", @"created_utc" : @1700000000},
                       @{@"id" : @"c", @"created_utc" : @1700000000.0}, @{@"id" : @"x,y", @"created_utc" : @1700000000} ];
    NSString *tiedCursor = RFArchiveRecoverCursorFor(tied);
    Check([tiedCursor isEqual:@"RedditFilterRecover:1700000000:b,c"] && RFArchiveRecoverCursorTime(tiedCursor) == 1700000000 &&
              [RFArchiveRecoverCursorSeen(tiedCursor) isEqual:([NSSet setWithArray:@[ @"b", @"c" ]])],
          [NSString stringWithFormat:@"Name the items from the second the cursor starts at: %@", tiedCursor]);
    Check([RFArchiveRecoverCursorSeen(RFArchiveRecoverCursor(1700000000)) count] == 0 && [RFArchiveRecoverCursorSeen(@"dDNfMnhiaHFj") count] == 0 &&
              RFArchiveRecoverCursorFor(@[]) == nil,
          @"Name none without any");
    Check([[RFArchiveUnseen(tied, RFArchiveRecoverCursorSeen(tiedCursor)) valueForKey:@"id"] isEqual:(@[ @"a", @"x,y" ])] &&
              RFArchiveUnseen(tied, [NSSet set]) == tied,
          @"Leave out the items seen already");
    Check(RFArchiveCursorTime(@"dDNfMnhiaHFj") == 0 && RFArchiveCursorTime(nil) == 0 && RFArchiveCursor(0) == nil,
          @"Tell Reddit's cursors from the archive's");
    Check(RFArchiveOldestTime(@[ @{@"created_utc" : @300}, @{@"created_utc" : @100}, @{} ]) == 100, @"Find the oldest item");

    // Post cards
    NSArray *posts = @[
      @{@"id" : @"abc", @"title" : @"Fish &amp; chips", @"selftext" : @"Some\ntext", @"subreddit" : @"food", @"subreddit_id" : @"t5_f",
        @"author" : @"someone", @"created_utc" : @1700000000, @"score" : @12, @"num_comments" : @3},
      @{@"id" : @"lnk", @"title" : @"A link", @"selftext" : @"", @"subreddit" : @"pics", @"created_utc" : @1690000000},
      @{@"id" : @"adult", @"title" : @"NSFW", @"over_18" : @YES, @"subreddit" : @"x", @"created_utc" : @1680000000},
    ];
    Check([Parse(RFArchiveProfilePostsAnswer(hidden, posts, NO, nil))[@"data"][@"profileFeed"][@"elements"][@"edges"] count] == 1,
          @"Make no cards without a community icon (the app would show none)");
    RFArchiveSetCommunityIcon(@"data:image/png;base64,AAAA");
    NSDictionary *answer = Parse(RFArchiveProfilePostsAnswer(hidden, posts, YES, RFArchiveCursor(1680000000)));
    NSDictionary *elements = answer[@"data"][@"profileFeed"][@"elements"];
    NSArray *edges = elements[@"edges"];
    Check(edges.count == 3 && [edges[0][@"node"] isEqual:banner], @"Keep Reddit's banner first, and leave NSFW posts out when hidden");
    Check([elements[@"pageInfo"][@"hasNextPage"] isEqual:@YES] && [elements[@"pageInfo"][@"endCursor"] isEqual:@"RedditFilterArchive:1680000000"] &&
              elements[@"prefetchContext"] == NSNull.null,
          @"Say there's a next page, with the archive's cursor");
    Check(strcmp([elements[@"pageInfo"][@"hasNextPage"] objCType], @YES.objCType) == 0, @"Send hasNextPage as true, not 1");
    NSDictionary *card = edges[1][@"node"];
    Check([card[@"__typename"] isEqual:@"CellGroup"] && [card[@"groupId"] isEqual:@"t3_abc"] && [card[@"id"] isEqual:Base64(@"t3_abc")],
          @"Make a post card for the post");
    NSArray *kinds = [card[@"cells"] valueForKey:@"__typename"];
    Check([kinds isEqual:(@[ @"MetadataCell", @"TitleCell", @"FlairCell", @"PreviewTextCell", @"ActionCell", @"MarginCell" ])],
          [NSString stringWithFormat:@"Give a text post a text post's cells, with the tag: %@", kinds]);
    Check([card[@"cells"][2][@"flair"][@"text"] isEqual:@"Recovered"] && [card[@"cells"][2][@"id"] isEqual:Base64(@"FlairCell-t3_abc")],
          @"Tag archived posts \"Recovered\"");
    NSDictionary *metadata = card[@"cells"][0];
    Check([metadata[@"id"] isEqual:Base64(@"MetadataCell-t3_abc")] && [metadata[@"detailsString"] isEqual:@"r/food"] &&
              [metadata[@"authorName"] isEqual:@"u/someone"] && [metadata[@"iconPath"] isEqual:@"data:image/png;base64,AAAA"] &&
              [metadata[@"createdAt"] isEqual:@"2023-11-14T22:13:20.000000+0000"],
          [NSString stringWithFormat:@"Fill the card's top line as Reddit does: %@", metadata]);
    Check([card[@"cells"][1][@"title"] isEqual:@"Fish & chips"] && [card[@"cells"][3][@"text"] isEqual:@"Some text"] &&
              [card[@"cells"][4][@"score"] isEqual:@12] && [card[@"cells"][4][@"commentCount"] isEqual:@3],
          @"Fill the title, preview, score and comment count");
    Check([[edges[2][@"node"][@"cells"] valueForKey:@"__typename"] isEqual:(@[ @"MetadataCell", @"TitleCell", @"FlairCell", @"ActionCell", @"MarginCell" ])],
          @"Give a post without text no preview");
    NSDictionary *later = Parse(RFArchiveProfilePostsAnswer(nil, posts, NO, nil))[@"data"][@"profileFeed"][@"elements"];
    Check([later[@"edges"] count] == 3 && [later[@"pageInfo"][@"hasNextPage"] isEqual:@NO] && later[@"pageInfo"][@"endCursor"] == NSNull.null,
          @"Make a later page without a banner, and end the list");

    // Comments
    NSArray *comments = @[
      @{@"id" : @"c1", @"body" : @"Hello **there**", @"link_id" : @"t3_abc", @"parent_id" : @"t1_p", @"subreddit" : @"food",
        @"subreddit_id" : @"t5_f", @"author" : @"someone", @"author_fullname" : @"t2_s", @"permalink" : @"/r/food/comments/abc/x/c1/",
        @"created_utc" : @1700000000, @"score" : @4},
      @{@"id" : @"c2", @"body" : @"[deleted]", @"link_id" : @"t3_abc"},
      @{@"id" : @"c3", @"body" : @"Top level", @"link_id" : @"t3_zzz", @"parent_id" : @"t3_zzz", @"subreddit" : @"pics"},
    ];
    NSDictionary *commentsAnswer = Parse(RFArchiveUserCommentsAnswer(comments, @{@"t3_abc" : @"Fish &amp; chips"}, nil));
    NSArray *commentEdges = commentsAnswer[@"data"][@"redditorInfoByName"][@"comments"][@"edges"];
    Check(commentEdges.count == 2, @"List the comments, without ones the archive only has deleted");
    NSDictionary *comment = commentEdges[0][@"node"];
    Check([comment[@"id"] isEqual:@"t1_c1"] && [comment[@"content"][@"markdown"] isEqual:@"Hello **there**"] &&
              [comment[@"postInfo"][@"title"] isEqual:@"Fish & chips"] && [comment[@"postInfo"][@"subreddit"][@"prefixedName"] isEqual:@"r/food \u00b7 Recovered"] &&
              [comment[@"postInfo"][@"subreddit"][@"name"] isEqual:@"food"] &&
              [comment[@"parent"] isEqual:(@{@"__typename" : @"Comment", @"id" : @"t1_p"})] && [comment[@"score"] isEqual:@4],
          [NSString stringWithFormat:@"Fill a comment as Reddit's Comments tab does: %@", comment]);
    Check([comment[@"content"][@"richtext"] containsString:@"\"f\":[[1,6,5]]"] && ![comment[@"content"][@"richtext"] containsString:@"Recovered"],
          [NSString stringWithFormat:@"Give the comment rich text, with nothing added: %@", comment[@"content"][@"richtext"]]);
    Check(comment[@"authorFlair"] == NSNull.null, @"Give comments no flair (the Comments tab drops comments with it)");
    Check([commentEdges[1][@"node"][@"parent"][@"__typename"] isEqual:@"SubredditPost"] &&
              [commentEdges[1][@"node"][@"postInfo"][@"title"] isEqual:@""],
          @"Point a top-level comment at its post, with an empty title when it isn't known");
    Check([commentsAnswer[@"data"][@"redditorInfoByName"][@"comments"][@"pageInfo"][@"hasNextPage"] isEqual:@NO], @"End the comments list");

    // Deleted posts on a public profile
    NSDictionary *(^liveCard)(NSString *, NSString *) = ^NSDictionary *(NSString *name, NSString *createdAt) {
      return @{@"__typename" : @"CellGroup", @"groupId" : name,
               @"cells" : @[ @{@"__typename" : @"MetadataCell", @"createdAt" : createdAt} ]};
    };
    NSData *page = JSON(ProfileAnswer(@[ liveCard(@"t3_new", @"2023-11-20T00:00:00.000000+0000"),
                                         @{@"__typename" : @"SomethingElse"},
                                         liveCard(@"t3_old", @"2023-11-10T00:00:00.000000+0000") ]));
    NSDictionary *span = RFArchiveProfilePageSpan(page);
    Check([span[@"posts"] isEqual:([NSSet setWithArray:@[ @"t3_new", @"t3_old" ]])] && [span[@"oldest"] isEqual:@1699574400] &&
              [span[@"newest"] isEqual:@1700438400],
          [NSString stringWithFormat:@"Read a page's posts and the time they span: %@", span]);
    Check(RFArchiveProfilePageSpan(hidden) == nil, @"See no span on a page without posts");
    NSData *filteredPage = JSON(ProfileAnswer(@[ liveCard(@"t3_new", @"2023-11-20T00:00:00.000000+0000"),
                                                 @{@"__typename" : @"CellGroup", @"groupId" : @"redditfilter-t3_mid", @"cells" : @[]} ]));
    Check([RFArchiveProfilePageSpan(filteredPage)[@"posts"] isEqual:([NSSet setWithArray:@[ @"t3_new", @"t3_mid" ]])],
          @"Count a post the filters hid as on the page");
    NSArray *archived = @[
      @{@"id" : @"newer", @"title" : @"Newer than the page", @"created_utc" : @1700500000, @"subreddit" : @"a"},
      @{@"id" : @"new", @"title" : @"On the page", @"created_utc" : @1700438400},
      @{@"id" : @"between", @"title" : @"Between", @"created_utc" : @1700000000, @"subreddit" : @"a",
        @"_meta" : @{@"removal_type" : @"moderator"}},
      @{@"id" : @"older", @"title" : @"Older than the page", @"created_utc" : @1600000000},
    ];
    Check([RFArchiveMissingProfilePosts(archived, span[@"posts"], 1699574400, 0) isEqual:(@[ @"t3_newer", @"t3_between" ])],
          @"On the first page, look for missing posts up to now");
    Check([RFArchiveMissingProfilePosts(archived, span[@"posts"], 1699574400, 1700438400) isEqual:(@[ @"t3_between" ])],
          @"On a later page, only within the page's span");
    NSArray *candidates = @[ @"t3_removed", @"t3_deleted", @"t3_live", @"t3_between", @"t3_nsfw" ];
    NSData *details = JSON(@{@"data" : @{@"postsInfoByIds" : @[
      @{@"id" : @"t3_removed", @"removedByCategory" : @"MODERATOR", @"authorInfo" : @{}},
      @{@"id" : @"t3_deleted", @"authorInfo" : NSNull.null},
      @{@"id" : @"t3_live", @"authorInfo" : @{}},
      @{@"id" : @"t3_unasked", @"removedByCategory" : @"MODERATOR"},
    ]}});
    NSSet *gone = RFArchiveGonePosts(details, candidates, archived);
    Check([gone isEqual:([NSSet setWithArray:@[ @"t3_removed", @"t3_deleted", @"t3_between" ]])],
          [NSString stringWithFormat:@"Count removed, deleted and archive-marked posts as gone, not live or unknown ones: %@", gone]);
    Check(RFArchiveGonePosts(nil, candidates, archived).count == 0, @"Count nothing as gone without an answer");
    NSData *noAuthorField = JSON(@{@"data" : @{@"postsInfoByIds" : @[
      @{@"id" : @"t3_live"}, @{@"__typename" : @"DeletedSubredditPost", @"id" : @"t3_stub"} ]}});
    Check([RFArchiveGonePosts(noAuthorField, @[ @"t3_live", @"t3_stub" ], @[]) isEqual:[NSSet setWithObject:@"t3_stub"]],
          @"A post without an author field (not asked for) isn't gone, but a deleted one is");
    NSData *cards = RFArchiveProfilePostsAnswer(nil, @[ archived[0], archived[2] ], NO, nil);
    NSData *withRecovered = RFArchiveProfileWithRecovered(page, cards);
    NSArray *order = [RFProfileEdgesForTest(withRecovered) valueForKeyPath:@"node.groupId"];
    Check([order isEqual:(@[ @"t3_newer", @"t3_new", NSNull.null, @"t3_between", @"t3_old" ])],
          [NSString stringWithFormat:@"Put recovered posts back in date order: %@", order]);

    Check(RFArchiveProfileWithRecovered(page, nil) == nil && RFArchiveProfileWithRecovered(page, RFArchiveProfilePostsAnswer(nil, @[], NO, nil)) == nil,
          @"Leave the page alone with no recovered cards");
    Check([span[@"hasNextPage"] isEqual:@NO], @"See there's no next page");
    NSDictionary *noPageInfo = @{@"data" : @{@"profileFeed" : @{@"elements" : @{@"edges" : @[
      @{@"__typename" : @"FeedElementEdge", @"node" : liveCard(@"t3_new", @"2023-11-20T00:00:00.000000+0000")} ]}}}};
    Check(RFArchiveProfilePageSpan(JSON(noPageInfo)) == nil, @"See no span when it isn't known whether more comes after a Posts page");
    NSMutableDictionary *more = [ProfileAnswer(@[ liveCard(@"t3_new", @"2023-11-20T00:00:00.000000+0000") ]) mutableCopy];
    NSMutableDictionary *moreData = [more[@"data"] mutableCopy], *feed = [moreData[@"profileFeed"] mutableCopy], *moreElements = [feed[@"elements"] mutableCopy];
    moreElements[@"pageInfo"] = @{@"hasNextPage" : @YES, @"endCursor" : @"next1"};
    feed[@"elements"] = moreElements; moreData[@"profileFeed"] = feed; more[@"data"] = moreData;
    Check([RFArchiveProfilePageSpan(JSON(more))[@"hasNextPage"] isEqual:@YES] && [RFArchiveNextCursor(JSON(more)) isEqual:@"next1"],
          @"Read the next page's cursor");

    // Archive answers that aren't what's expected don't crash
    NSArray *odd = @[ NSNull.null, @"text", @{@"id" : NSNull.null}, @{@"id" : @"ok", @"created_utc" : @"1700000000"} ];
    Check([RFArchiveMissingProfilePosts(odd, [NSSet set], 0, 0) isEqual:(@[ @"t3_ok" ])], @"Skip archive items that aren't posts");
    Check(RFArchiveOldestTime(odd) == 1700000000, @"Read times from strings too, and skip the rest");
    Check([Parse(RFArchiveProfilePostsAnswer(nil, odd, NO, nil))[@"data"][@"profileFeed"][@"elements"][@"edges"] count] == 0,
          @"Make no cards from items without a title");
    Check([Parse(RFArchiveUserCommentsAnswer(odd, @{}, nil))[@"data"][@"redditorInfoByName"][@"comments"][@"edges"] count] == 0,
          @"Make no comments from items that aren't comments");
    Check(RFArchiveGonePosts(JSON(@{@"data" : @{@"postsInfoByIds" : @[ NSNull.null, @"x" ]}}), @[ @"t3_a" ], odd).count == 0,
          @"Skip details that aren't posts");

    // Page boundaries
    RFArchiveNotePageBoundary(@"posts", @"Someone", @"t2_me", @"cursor2", 1700000000);
    Check(RFArchivePageBoundary(@"posts", @"someone", @"t2_me", @"cursor2") == 1700000000, @"Remember where a page ended, for the next one");
    Check(RFArchivePageBoundary(@"posts", @"someone", @"t2_me", @"cursor3") == 0 && RFArchivePageBoundary(@"posts", @"someone", @"t2_other", @"cursor2") == 0 &&
              RFArchivePageBoundary(@"posts", @"someone", @"t2_me", nil) == 0,
          @"Know no boundary for another page or account");
    Check([RFArchiveMissingProfilePosts(archived, span[@"posts"], 0, 1700438400) containsObject:@"t3_older"],
          @"On the last page, look for missing posts older than the page too");
    Check(RFArchivePageBoundary(@"comments", @"someone", @"t2_me", @"cursor2") == 0, @"Keep the Posts and Comments tabs' boundaries apart");

    // Deleted and removed comments on profiles
    NSDictionary *(^commentNode)(NSString *, NSString *) = ^NSDictionary *(NSString *name, NSString *createdAt) {
      return @{@"node" : @{@"__typename" : @"Comment", @"id" : name, @"createdAt" : createdAt}};
    };
    NSDictionary *(^commentsPageAnswer)(NSArray *, NSDictionary *) = ^NSDictionary *(NSArray *edges, NSDictionary *pageInfo) {
      return @{@"data" : @{@"redditorInfoByName" : @{@"__typename" : @"Redditor", @"comments" : @{@"edges" : edges, @"pageInfo" : pageInfo}}}};
    };
    NSData *commentsPage = JSON(commentsPageAnswer(@[ commentNode(@"t1_new", @"2023-11-20T00:00:00.000000+0000"),
                                                  commentNode(@"t1_old", @"2023-11-10T00:00:00.000000+0000") ],
                                               @{@"hasNextPage" : @YES, @"endCursor" : @"c2"}));
    NSDictionary *commentSpan = RFArchiveCommentsPageSpan(commentsPage);
    Check([commentSpan[@"comments"] isEqual:([NSSet setWithArray:@[ @"t1_new", @"t1_old" ]])] && [commentSpan[@"oldest"] isEqual:@1699574400] &&
              [commentSpan[@"newest"] isEqual:@1700438400] && [commentSpan[@"hasNextPage"] isEqual:@YES] &&
              [commentSpan[@"endCursor"] isEqual:@"c2"],
          [NSString stringWithFormat:@"Read a Comments page's comments, the time they span and its cursor: %@", commentSpan]);
    NSDictionary *emptySpan = RFArchiveCommentsPageSpan(JSON(commentsPageAnswer(@[], @{@"hasNextPage" : @NO, @"endCursor" : NSNull.null})));
    Check([emptySpan[@"comments"] count] == 0 && [emptySpan[@"oldest"] isEqual:@0] && [emptySpan[@"hasNextPage"] isEqual:@NO] &&
              !emptySpan[@"endCursor"],
          @"Treat an empty last page as missing everything");
    Check(RFArchiveCommentsPageSpan(JSON(@{@"data" : @{@"redditorInfoByName" : @{@"__typename" : @"UnavailableRedditor"}}})) == nil &&
              RFArchiveCommentsPageSpan(JSON(commentsPageAnswer(@[], @{@"hasNextPage" : @YES}))) == nil &&
              RFArchiveCommentsPageSpan(nil) == nil,
          @"See no span for a profile Reddit can't show, or an empty page with more after it");
    Check(RFArchiveCommentsPageSpan(JSON(commentsPageAnswer(@[ commentNode(@"t1_new", @"2023-11-20T00:00:00.000000+0000") ], (id)NSNull.null))) == nil &&
              RFArchiveCommentsPageSpan(JSON(commentsPageAnswer(@[ commentNode(@"t1_new", @"2023-11-20T00:00:00.000000+0000") ], @{}))) == nil,
          @"See no span when it isn't known whether more comes after the page");
    NSDictionary *withCursor = Parse(RFArchiveWithNextCursor(JSON(commentsPageAnswer(@[ commentNode(@"t1_new", @"2023-11-20T00:00:00.000000+0000") ],
                                                                                   @{@"hasNextPage" : @NO, @"endCursor" : NSNull.null})),
                                                        RFArchiveRecoverCursor(1690000000)))[@"data"][@"redditorInfoByName"][@"comments"];
    Check([withCursor[@"pageInfo"][@"hasNextPage"] isEqual:@YES] && [withCursor[@"pageInfo"][@"endCursor"] isEqual:@"RedditFilterRecover:1690000000"] &&
              [withCursor[@"edges"] count] == 1,
          [NSString stringWithFormat:@"Give a Comments page a next page: %@", withCursor]);
    NSDictionary *postsWithCursor = Parse(RFArchiveWithNextCursor(JSON(ProfileAnswer(@[])), @"next2"))[@"data"][@"profileFeed"][@"elements"];
    Check([postsWithCursor[@"pageInfo"][@"hasNextPage"] isEqual:@YES] && [postsWithCursor[@"pageInfo"][@"endCursor"] isEqual:@"next2"],
          @"Give a Posts page a next page");
    Check(RFArchiveWithNextCursor(JSON(@{@"data" : @{}}), @"x") == nil && RFArchiveWithNextCursor(nil, @"x") == nil &&
              RFArchiveWithNextCursor(JSON(ProfileAnswer(@[])), nil) == nil,
          @"Give nothing a next page without a list or a cursor");

    // Past the last page: Reddit's own items older than where the archive's search ended wait for the
    // pages after it, so the whole list stays newest first with each item once.
    NSData *lastPage = JSON(commentsPageAnswer(@[ commentNode(@"t1_live1", @"2023-11-20T00:00:00.000000+0000"),
                                                  commentNode(@"t1_live2", @"2023-11-10T00:00:00.000000+0000") ],
                                               @{@"hasNextPage" : @NO, @"endCursor" : NSNull.null}));
    NSDictionary *cut = RFArchiveCutPage(lastPage, 1700000000); // 2023-11-14
    NSArray *keptIds = [Parse(cut[@"page"])[@"data"][@"redditorInfoByName"][@"comments"][@"edges"] valueForKeyPath:@"node.id"];
    Check([keptIds isEqual:(@[ @"t1_live1" ])] && [[cut[@"held"] valueForKeyPath:@"node.id"] isEqual:(@[ @"t1_live2" ])],
          [NSString stringWithFormat:@"Hold back the last page's items older than the search: %@", keptIds]);
    Check(RFArchiveCutPage(lastPage, 0)[@"page"] == lastPage && [RFArchiveCutPage(lastPage, 1600000000)[@"held"] count] == 0 &&
              RFArchiveCutPage(nil, 1) == nil,
          @"Hold nothing back when nothing is older");
    RFArchiveHoldEdges(@"comments", @"Someone", @"acct", @"RedditFilterRecover:1700000000", cut[@"held"]);
    Check([[RFArchiveHeldEdges(@"comments", @"someone", @"acct", @"RedditFilterRecover:1700000000") valueForKeyPath:@"node.id"] isEqual:(@[ @"t1_live2" ])] &&
              [RFArchiveHeldEdges(@"comments", @"someone", @"acct", @"RedditFilterRecover:1700000000") count] == 1,
          @"Keep held items for the page after, and give them again when it's asked for again");
    Check([RFArchiveHeldEdges(@"posts", @"someone", @"acct", @"RedditFilterRecover:1700000000") count] == 0 &&
              [RFArchiveHeldEdges(@"comments", @"someone", @"other", @"RedditFilterRecover:1700000000") count] == 0,
          @"Keep held items to their tab and account");
    NSArray *held = RFArchiveHeldEdges(@"comments", @"someone", @"acct", @"RedditFilterRecover:1700000000");
    // The first page after it reaches 2023-11-12 (next cursor there): live2 (11-10) isn't due yet.
    NSDictionary *notYet = RFArchiveDueEdges(held, 1699747200);
    Check([notYet[@"due"] count] == 0 && [notYet[@"rest"] count] == 1, @"Keep a held item for a later page");
    // The last one reaches back past it.
    NSDictionary *due = RFArchiveDueEdges(held, 0);
    NSData *recoveredPage = JSON(commentsPageAnswer(@[ commentNode(@"t1_gone1", @"2023-11-11T00:00:00.000000+0000"),
                                                       commentNode(@"t1_gone2", @"2023-11-01T00:00:00.000000+0000") ],
                                                    @{@"hasNextPage" : @NO, @"endCursor" : NSNull.null}));
    NSArray *joined = [Parse(RFArchiveWithEdges(recoveredPage, due[@"due"]))[@"data"][@"redditorInfoByName"][@"comments"][@"edges"]
        valueForKeyPath:@"node.id"];
    Check([due[@"due"] count] == 1 && [joined isEqual:(@[ @"t1_gone1", @"t1_live2", @"t1_gone2" ])],
          [NSString stringWithFormat:@"Put held items back by date on the page they're due on: %@", joined]);
    NSData *emptyLast = RFArchiveUserCommentsAnswer(@[], @{}, nil);
    Check([[Parse(RFArchiveWithEdges(emptyLast, held))[@"data"][@"redditorInfoByName"][@"comments"][@"edges"] valueForKeyPath:@"node.id"]
              isEqual:(@[ @"t1_live2" ])] &&
              RFArchiveWithEdges(emptyLast, @[]) == nil,
          @"End the list with whatever is still held");
    NSData *postsLast = JSON(ProfileAnswer(@[ liveCard(@"t3_a", @"2023-11-20T00:00:00.000000+0000"), liveCard(@"t3_b", @"2023-11-10T00:00:00.000000+0000") ]));
    NSDictionary *postsCut = RFArchiveCutPage(postsLast, 1700000000);
    Check([[RFProfileEdgesForTest(postsCut[@"page"]) valueForKeyPath:@"node.groupId"] isEqual:(@[ @"t3_a" ])] && [postsCut[@"held"] count] == 1 &&
              [[RFProfileEdgesForTest(RFArchiveWithEdges(RFArchiveProfilePostsAnswer(nil, @[], NO, nil), postsCut[@"held"])) valueForKeyPath:@"node.groupId"]
                  isEqual:(@[ @"t3_b" ])],
          @"Hold back and hand out post cards the same way");
    RFArchiveNoteResume(@"comments", @"someone", @"acct", @"RedditFilterRecover:1700000000", 1699000000, @"c9");
    NSDictionary *resume = RFArchiveResume(@"comments", @"Someone", @"acct", @"RedditFilterRecover:1700000000");
    Check([resume[@"floor"] isEqual:@1699000000] && [resume[@"cursor"] isEqual:@"c9"] &&
              [RFArchiveHeldEdges(@"comments", @"someone", @"acct", @"RedditFilterRecover:1700000000") count] == 1,
          [NSString stringWithFormat:@"Keep where a page's span starts and Reddit's next cursor, apart from held items: %@", resume]);
    RFArchiveNoteResume(@"comments", @"someone", @"acct", @"RedditFilterRecover:1600000000", 0, @"c9");
    Check(RFArchiveResume(@"comments", @"someone", @"acct", @"RedditFilterRecover:1600000000") == nil &&
              RFArchiveResume(@"posts", @"someone", @"acct", @"RedditFilterRecover:1700000000") == nil,
          @"Keep nothing without a span, or for another tab");
    NSArray *archivedComments = @[
      @{@"id" : @"newer", @"body" : @"Newer than the page", @"created_utc" : @1700500000, @"link_id" : @"t3_p1", @"author" : @"someone"},
      @{@"id" : @"new", @"body" : @"On the page", @"created_utc" : @1700438400, @"link_id" : @"t3_p1"},
      @{@"id" : @"between", @"body" : @"Between", @"created_utc" : @1700000000, @"link_id" : @"t3_p2", @"author" : @"someone",
        @"_meta" : @{@"was_deleted_later" : @YES}},
      @{@"id" : @"older", @"body" : @"Older than the page", @"created_utc" : @1600000000, @"link_id" : @"t3_p2"},
    ];
    Check([RFArchiveMissingProfileComments(archivedComments, commentSpan[@"comments"], 1699574400, 0) isEqual:(@[ @"t1_newer", @"t1_between" ])],
          @"On the first page, look for missing comments up to now");
    Check([RFArchiveMissingProfileComments(archivedComments, commentSpan[@"comments"], 1699574400, 1700438400) isEqual:(@[ @"t1_between" ])],
          @"On a later page, only within the page's span");
    Check([RFArchiveMissingProfileComments(odd, [NSSet set], 0, 0) isEqual:(@[ @"t1_ok" ])], @"Skip archive items that aren't comments");

    NSMutableURLRequest *signedIn = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://gql-fed.reddit.com/"]];
    signedIn.HTTPMethod = @"POST";
    [signedIn setValue:@"Bearer token" forHTTPHeaderField:@"Authorization"];
    [signedIn setValue:@"UserComments" forHTTPHeaderField:@"X-APOLLO-OPERATION-NAME"];
    [signedIn setValue:@"cf4b" forHTTPHeaderField:@"X-APOLLO-OPERATION-ID"];
    NSURLRequest *lookup = RFArchiveCommentsByIdsRequest(signedIn, @[ @"t1_a", @"t1_b" ]);
    NSDictionary *lookupBody = Parse(lookup.HTTPBody);
    Check([lookupBody[@"operationName"] isEqual:@"LiveCommentsByIds"] && [lookupBody[@"variables"] isEqual:(@{@"ids" : @[ @"t1_a", @"t1_b" ]})] &&
              [lookupBody[@"extensions"][@"persistedQuery"][@"sha256Hash"] length] == 64,
          [NSString stringWithFormat:@"Ask for comments by id: %@", lookupBody]);
    Check([[lookup valueForHTTPHeaderField:@"Authorization"] isEqual:@"Bearer token"] &&
              [[lookup valueForHTTPHeaderField:@"X-APOLLO-OPERATION-NAME"] isEqual:@"LiveCommentsByIds"] &&
              ![[lookup valueForHTTPHeaderField:@"X-APOLLO-OPERATION-ID"] isEqual:@"cf4b"] &&
              [[lookup valueForHTTPHeaderField:@"Content-Length"] integerValue] == (NSInteger)lookup.HTTPBody.length,
          @"Sign the lookup in as the app's request, with its own Apollo labels");
    Check(RFArchiveCommentsByIdsRequest(signedIn, @[]) == nil && RFArchiveCommentsByIdsRequest(nil, @[ @"t1_a" ]) == nil,
          @"Ask nothing without ids or a signed-in request");
    NSMutableArray *many = [NSMutableArray array];
    for (int i = 0; i < 150; i++) [many addObject:[NSString stringWithFormat:@"t1_%d", i]];
    Check([Parse(RFArchiveCommentsByIdsRequest(signedIn, many).HTTPBody)[@"variables"][@"ids"] count] == 100, @"Ask for at most 100 comments");

    NSArray *commentCandidates = @[ @"t1_removed", @"t1_deleted", @"t1_flagged", @"t1_live", @"t1_between", @"t1_partial", @"t1_unknown" ];
    NSData *commentDetails = JSON(@{@"data" : @{@"commentsByIds" : @[
      @{@"id" : @"t1_removed", @"removedByCategory" : @"MODERATOR", @"isRemoved" : @YES, @"authorInfo" : NSNull.null},
      @{@"id" : @"t1_deleted", @"removedByCategory" : @"DELETED", @"authorInfo" : NSNull.null},
      @{@"id" : @"t1_flagged", @"isRemoved" : @YES, @"authorInfo" : @{}},
      @{@"id" : @"t1_live", @"removedByCategory" : NSNull.null, @"isRemoved" : @NO, @"authorInfo" : @{}},
      @{@"id" : @"t1_partial"},
      NSNull.null,
      @{@"id" : @"t1_unasked", @"removedByCategory" : @"MODERATOR"},
    ]}});
    NSSet *goneComments = RFArchiveGoneComments(commentDetails, commentCandidates, archivedComments);
    Check([goneComments isEqual:([NSSet setWithArray:@[ @"t1_removed", @"t1_deleted", @"t1_flagged", @"t1_between" ]])],
          [NSString stringWithFormat:@"Count removed, deleted and archive-marked comments as gone, not live, partial or unknown ones: %@", goneComments]);
    Check(RFArchiveGoneComments(nil, commentCandidates, archivedComments).count == 0 &&
              RFArchiveGoneComments(JSON(@{@"errors" : @[ @{@"message" : @"persisted query not found"} ], @"data" : NSNull.null}),
                                    commentCandidates, archivedComments).count == 0,
          @"Count nothing as gone without an answer, or when Reddit no longer knows the request");
    NSData *partialAnswer = JSON(@{@"data" : @{@"commentsByIds" : @[
                                     @{@"id" : @"t1_live", @"removedByCategory" : NSNull.null, @"isRemoved" : @NO, @"authorInfo" : NSNull.null},
                                     @{@"id" : @"t1_deleted", @"removedByCategory" : @"DELETED", @"authorInfo" : NSNull.null} ]},
                                   @"errors" : @[ @{@"message" : @"failed", @"path" : @[ @"commentsByIds", @0, @"authorInfo" ]},
                                                  @{@"message" : @"failed", @"path" : @[ @"commentsByIds", @1, @"authorInfo" ]} ]});
    Check([RFArchiveGoneComments(partialAnswer, commentCandidates, archivedComments) isEqual:([NSSet setWithArray:@[ @"t1_deleted", @"t1_between" ]])],
          @"Don't count a comment as gone when its author couldn't be fetched");
    // The last page owns the moment it ended at: a later page starts just before it.
    Check([RFArchiveMissingProfileComments(archivedComments, [NSSet set], 0, nextafter(1700000000, 0)) isEqual:(@[ @"t1_older" ])] &&
              [RFArchiveMissingProfileComments(archivedComments, [NSSet set], 1700000000, 1700438400) containsObject:@"t1_between"],
          @"Put a comment from the moment two pages meet on only one of them");

    NSData *recoveredComments = RFArchiveUserCommentsAnswer(@[ archivedComments[0], archivedComments[2] ], @{@"t3_p2" : @"A post"}, nil);
    NSData *commentsWithRecovered = RFArchiveCommentsWithRecovered(commentsPage, recoveredComments);
    NSDictionary *mergedConnection = Parse(commentsWithRecovered)[@"data"][@"redditorInfoByName"][@"comments"];
    NSArray *commentOrder = [mergedConnection[@"edges"] valueForKeyPath:@"node.id"];
    Check([commentOrder isEqual:(@[ @"t1_newer", @"t1_new", @"t1_between", @"t1_old" ])],
          [NSString stringWithFormat:@"Put recovered comments back in date order: %@", commentOrder]);
    Check([mergedConnection[@"pageInfo"][@"endCursor"] isEqual:@"c2"], @"Keep Reddit's cursor for the next page");
    Check([mergedConnection[@"edges"][2][@"node"][@"postInfo"][@"title"] isEqual:@"A post"], @"Show the post a recovered comment is on");
    Check(RFArchiveCommentsWithRecovered(commentsPage, nil) == nil &&
              RFArchiveCommentsWithRecovered(commentsPage, RFArchiveUserCommentsAnswer(@[], @{}, nil)) == nil,
          @"Leave the page alone with no recovered comments");
    Check(RFArchiveCommentsWithRecovered(commentsWithRecovered, recoveredComments) == nil, @"Don't add a comment that's already there");
    NSData *emptyWithRecovered = RFArchiveCommentsWithRecovered(JSON(commentsPageAnswer(@[], @{@"hasNextPage" : @NO})), recoveredComments);
    Check([[Parse(emptyWithRecovered)[@"data"][@"redditorInfoByName"][@"comments"][@"edges"] valueForKeyPath:@"node.id"]
              isEqual:(@[ @"t1_newer", @"t1_between" ])],
          @"Fill an empty page");

    NSLog(@"ArchiveProfiles tests passed");
  }
  return 0;
}
