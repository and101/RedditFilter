// Run with ./tests/run.sh
//
// Show removed posts and comments (ArchiveRestore.m): finding what Reddit sent without its text, putting
// the archive's copy back, and turning its markdown into Reddit's rich text. Shaped like Reddit's answers.
#import <Foundation/Foundation.h>
#import "ArchiveRestore.h"

static void Check(BOOL condition, NSString *message) {
  if (!condition) {
    NSLog(@"FAIL: %@", message);
    exit(1);
  }
}

static NSData *JSON(id object) { return [NSJSONSerialization dataWithJSONObject:object options:0 error:NULL]; }
static id Parse(NSData *data) { return [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]; }

static NSDictionary *Content(NSString *markdown) {
  return @{@"__typename" : @"Content", @"markdown" : markdown, @"preview" : markdown, @"richtext" : @"{\"document\":[]}"};
}

static NSDictionary *RedditComment(NSString *identifier, id content, id category, BOOL isRemoved, id author) {
  return @{@"__typename" : @"Comment", @"id" : identifier, @"content" : content ?: NSNull.null,
           @"removedByCategory" : category ?: NSNull.null, @"isRemoved" : @(isRemoved), @"authorInfo" : author ?: NSNull.null};
}

static NSArray *RichBlocks(NSString *richtext) {
  return Parse([richtext dataUsingEncoding:NSUTF8StringEncoding])[@"document"];
}

// A post without a tag of its own gets the badge as its (coloured) post flair.
static NSString *restoredPostBadge(NSArray *trees) { return trees[5][@"node"][@"flair"][@"text"]; }

int main(void) {
  @autoreleasepool {
    NSDictionary *someone = @{@"__typename" : @"Redditor", @"id" : @"t2_live", @"displayName" : @"live"};
    NSDictionary *post = @{
      @"__typename" : @"SubredditPost", @"id" : @"t3_post1", @"title" : @"[ Removed by moderator ]",
      @"content" : @{@"__typename" : @"Content", @"markdown" : @""}, @"removedByCategory" : @"MODERATOR",
      @"authorInfo" : someone
    };
    NSDictionary *answer = @{@"data" : @{@"postInfoById" : @{
      @"__typename" : @"SubredditPost", @"id" : @"t3_live", @"title" : @"Fine", @"removedByCategory" : NSNull.null, @"authorInfo" : someone,
      @"commentForest" : @{@"trees" : @[
        @{@"node" : RedditComment(@"t1_removed", nil, @"MODERATOR", YES, nil)},
        @{@"node" : RedditComment(@"t1_deleted", Content(@"[deleted]"), @"DELETED", NO, nil)},
        @{@"node" : RedditComment(@"t1_quiet", Content(@"[removed]"), nil, NO, nil)},
        @{@"node" : RedditComment(@"t1_fine", Content(@"Hello"), nil, NO, someone)},
        @{@"node" : RedditComment(@"t1_removed", nil, @"MODERATOR", YES, nil)}, // the same comment again
        @{@"node" : post},
      ]}
    }}};
    NSData *data = JSON(answer);

    // Finding them
    NSArray *missing = RFArchiveMissingNames(data);
    Check([missing isEqual:(@[ @"t1_removed", @"t1_deleted", @"t1_quiet", @"t3_post1" ])],
          [NSString stringWithFormat:@"Find removed, deleted and placeholder comments and removed posts once each: %@", missing]);
    Check(RFArchiveMissingNames(JSON(@{@"data" : @{@"x" : RedditComment(@"t1_a", Content(@"Hi"), nil, NO, someone)}})).count == 0,
          @"Leave comments with their text alone");
    Check(RFArchiveMissingNames(JSON(@{@"data" : @{@"x" : RedditComment(@"t1_a", Content(@"Still here"), @"MODERATOR", YES, someone)}})).count == 0,
          @"Leave removed comments Reddit still sent the text of alone");
    Check(RFArchiveMissingNames(nil).count == 0 && RFArchiveMissingNames([@"not json" dataUsingEncoding:NSUTF8StringEncoding]).count == 0,
          @"Find nothing in an empty or broken answer");

    // Putting them back
    NSDictionary *archived = @{
      @"t1_removed" : @{@"id" : @"removed", @"body" : @"Original &amp; **bold**", @"author" : @"writer", @"author_fullname" : @"t2_writer"},
      @"t1_deleted" : @{@"id" : @"deleted", @"body" : @"[deleted]", @"author" : @"[deleted]"},
      @"t1_quiet" : @{@"id" : @"quiet", @"body" : @"Quiet one", @"author" : @"[deleted]"},
      @"t3_post1" : @{@"id" : @"post1", @"title" : @"Real title", @"selftext" : @"Real text", @"author" : @"poster", @"author_fullname" : @"t2_poster"},
    };
    NSData *restoredData = RFArchiveRestored(data, archived);
    Check(restoredData != nil, @"Change the answer when the archive has copies");
    NSArray *trees = Parse(restoredData)[@"data"][@"postInfoById"][@"commentForest"][@"trees"];
    NSDictionary *removed = trees[0][@"node"];
    Check([removed[@"content"][@"markdown"] isEqualToString:@"*Removed by moderators*\n\nOriginal & **bold**"],
          [NSString stringWithFormat:@"Put the text back, unescaped, after a label: %@", removed[@"content"][@"markdown"]]);
    Check([removed[@"isRemoved"] isEqual:@NO] && removed[@"removedByCategory"] == NSNull.null,
          @"Stop the app showing a restored comment as removed");
    Check([removed[@"authorInfo"][@"id"] isEqual:@"t2_writer"] &&
              [removed[@"authorInfo"][@"attributes"][@"redditHandleInfo"][@"username"] isEqual:@"writer"],
          @"Give a restored comment its author from the archive");
    Check([removed[@"authorFlair"][@"text"] isEqual:@"Recovered"] && [restoredPostBadge(trees) isEqual:@"Recovered"],
          @"Mark restored comments and posts with a Recovered badge");
    Check(trees[3][@"node"][@"authorFlair"] == nil, @"Leave other comments' flair alone");
    NSArray *blocks = RichBlocks(removed[@"content"][@"richtext"]);
    Check(blocks.count == 2 && [blocks[0][@"c"][0][@"f"] isEqual:(@[ @[ @2, @0, @21 ] ])], @"Make the label an italic paragraph");
    Check([blocks[1][@"c"][0] isEqual:(@{@"e" : @"text", @"t" : @"Original & bold", @"f" : @[ @[ @1, @11, @4 ] ]})],
          [NSString stringWithFormat:@"Give the text its formatting: %@", blocks[1]]);
    Check(trees[4][@"node"][@"content"] != NSNull.null, @"Restore every copy of a comment that appears twice");
    NSDictionary *deleted = trees[1][@"node"];
    Check([deleted[@"content"][@"markdown"] isEqualToString:@"[deleted]"] && [deleted[@"removedByCategory"] isEqual:@"DELETED"],
          @"Leave a comment the archive only has deleted too as Reddit sent it");
    NSDictionary *unknownAuthor = @{@"__typename" : @"DeletedRedditor", @"displayName" : @"[deleted]", @"id" : @"t2_0"};
    NSDictionary *quiet = trees[2][@"node"];
    Check([quiet[@"content"][@"markdown"] hasSuffix:@" \u00b7 Recovered*\n\nQuiet one"] && [quiet[@"authorInfo"] isEqual:unknownAuthor],
          @"Restore a placeholder comment, as [deleted] when the archive doesn't have its author");
    NSDictionary *fine = trees[3][@"node"];
    Check([fine[@"content"][@"markdown"] isEqualToString:@"Hello"] && [fine[@"authorInfo"] isEqual:someone], @"Leave other comments alone");
    NSDictionary *restoredPost = trees[5][@"node"];
    Check([restoredPost[@"title"] isEqualToString:@"Real title"] && [restoredPost[@"content"][@"markdown"] hasSuffix:@"Real text"] &&
              restoredPost[@"removedByCategory"] == NSNull.null,
          @"Give a removed post its title and text back");
    Check([restoredPost[@"authorInfo"] isEqual:someone], @"Keep the author Reddit still sent for a post");
    NSMutableDictionary *flaired = [post mutableCopy];
    flaired[@"flair"] = @{@"__typename" : @"PostFlair", @"text" : @"Meta"};
    NSDictionary *flairedPost = Parse(RFArchiveRestored(JSON(@{@"data" : @{@"postInfoById" : flaired}}), archived))[@"data"][@"postInfoById"];
    Check([flairedPost[@"flair"][@"text"] isEqual:@"Meta"] && [flairedPost[@"authorFlair"][@"text"] isEqual:@"Recovered"],
          @"Keep a post's own tag, with the badge by its author instead");
    Check(RFArchiveRestored(data, @{}) == nil && RFArchiveRestored(data, @{@"t1_deleted" : archived[@"t1_deleted"]}) == nil,
          @"Leave the answer alone when the archive has nothing to add");

    // "Not in the archive": only the removed comments named, never a deleted one or a post.
    NSDictionary *gone = @{@"__typename" : @"DeletedComment", @"id" : @"t1_gone", @"removedByCategory" : @"DELETED"};
    NSData *mixed = JSON(@{@"data" : @{@"trees" : @[ @{@"node" : RedditComment(@"t1_removed", nil, @"MODERATOR", YES, nil)},
                                                     @{@"node" : RedditComment(@"t1_other", nil, @"MODERATOR", YES, nil)},
                                                     @{@"node" : RedditComment(@"t1_fine", Content(@"Hello"), nil, NO, someone)}, @{@"node" : gone}, @{@"node" : post} ]}});
    NSArray *labelled = [Parse(RFArchiveLabelled(mixed, [NSSet setWithArray:@[ @"t1_removed", @"t1_fine", @"t1_gone", @"t3_post1" ]]))[@"data"][@"trees"] valueForKey:@"node"];
    Check([labelled[0][@"content"][@"markdown"] isEqualToString:@"*Removed by moderators \u00b7 Not in the archive*"] &&
              [labelled[0][@"isRemoved"] isEqual:@NO] && labelled[0][@"removedByCategory"] == NSNull.null && labelled[0][@"authorFlair"] == nil,
          [NSString stringWithFormat:@"Say so on a removed comment, without the badge: %@", labelled[0]]);
    Check(RichBlocks(labelled[0][@"content"][@"richtext"]).count == 1, @"Make the label the whole text");
    Check([labelled[0][@"authorInfo"] isEqual:unknownAuthor], @"Say [deleted] for the author Reddit didn't send, not a blank name");
    NSData *known = JSON(@{@"data" : @{@"x" : RedditComment(@"t1_known", nil, @"MODERATOR", YES, someone)}});
    Check([Parse(RFArchiveLabelled(known, [NSSet setWithObject:@"t1_known"]))[@"data"][@"x"][@"authorInfo"] isEqual:someone],
          @"Keep the author Reddit did send");
    Check([labelled[1][@"removedByCategory"] isEqual:@"MODERATOR"] && [labelled[2][@"content"][@"markdown"] isEqual:@"Hello"] &&
              [labelled[3] isEqual:gone] && [labelled[4] isEqual:post],
          @"Leave everything else as Reddit sent it");
    Check(RFArchiveLabelled(mixed, [NSSet set]) == nil && RFArchiveLabelled(mixed, [NSSet setWithObject:@"t1_fine"]) == nil,
          @"Change nothing when there's nothing to label");
    Check(RFArchiveWithoutCopy(@[ @"t1_never", (id)NSNull.null ]).count == 0 && RFArchiveCachedCopies(@[ @"t1_never" ]).count == 0,
          @"A comment the archive was never asked about isn't known to be missing from it");

    // A post its author deleted: no author (and "[deleted by user]"), restored from the archive. In a list of
    // posts, the DeletedSubredditPost Reddit sends for one is left out, so the app keeps its card.
    NSDictionary *authorless = @{@"__typename" : @"SubredditPost", @"id" : @"t3_gone", @"title" : @"[deleted by user]",
                                 @"content" : @{@"markdown" : @""}, @"authorInfo" : NSNull.null, @"removedByCategory" : NSNull.null};
    NSDictionary *deletedStub = @{@"__typename" : @"DeletedSubredditPost", @"id" : @"t3_stub", @"title" : @"[deleted by user]"};
    NSDictionary *unknownStub = @{@"__typename" : @"DeletedSubredditPost", @"id" : @"t3_unknown", @"title" : @"[deleted by user]"};
    NSData *details = JSON(@{@"data" : @{@"postsInfoByIds" : @[ authorless, deletedStub, unknownStub, @{@"__typename" : @"SubredditPost", @"id" : @"t3_ok", @"title" : @"Fine", @"authorInfo" : someone} ]}});
    Check([RFArchiveMissingNames(details) isEqual:(@[ @"t3_gone", @"t3_stub", @"t3_unknown" ])], @"Find posts their authors deleted");
    NSData *reference = JSON(@{@"data" : @{@"postInfoById" : @{@"__typename" : @"SubredditPost", @"id" : @"t3_live", @"commentForest" : @{@"trees" : @[]}}}});
    Check(RFArchiveMissingNames(reference).count == 0, @"Leave a reference to a post (no author field at all) alone");
    NSDictionary *unfilled = @{@"__typename" : @"SubredditPost", @"id" : @"t3_live", @"title" : @"Still here",
                               @"content" : @{@"markdown" : @"Text"}, @"authorInfo" : NSNull.null, @"removedByCategory" : NSNull.null};
    NSData *partial = JSON(@{@"data" : @{@"postsInfoByIds" : @[ unfilled, deletedStub, authorless ]},
                             @"errors" : @[ @{@"message" : @"x", @"path" : @[ @"postsInfoByIds", @0, @"authorInfo" ]} ]});
    Check([RFArchiveMissingNames(partial) isEqual:(@[ @"t3_stub", @"t3_gone" ])],
          @"A post whose author Reddit couldn't fill isn't one its author deleted (the others still are)");
    __block BOOL answered = NO;
    RFArchiveFetch(@[ @"t3", @"x", (id)NSNull.null, @"t5_abc" ], ^(NSDictionary *found) {
      answered = found.count == 0;
    });
    Check(answered, @"Look up nothing for names that aren't posts or comments (and answer straight away)");
    NSDictionary *deletedCopies = @{
      @"t3_gone" : @{@"id" : @"gone", @"title" : @"Real title", @"selftext" : @"Text", @"author" : @"poster", @"author_fullname" : @"t2_p"},
      @"t3_stub" : @{@"id" : @"stub", @"title" : @"Stub title", @"selftext" : @""},
    };
    NSArray *restoredDetails = Parse(RFArchiveRestored(details, deletedCopies))[@"data"][@"postsInfoByIds"];
    Check([[restoredDetails valueForKey:@"id"] isEqual:(@[ @"t3_gone", @"t3_unknown", @"t3_ok" ])],
          [NSString stringWithFormat:@"Leave out deleted stubs the archive has, and keep the rest: %@", [restoredDetails valueForKey:@"id"]]);
    Check([restoredDetails[0][@"title"] isEqual:@"Real title"] && [restoredDetails[0][@"authorInfo"][@"id"] isEqual:@"t2_p"],
          @"Give a post its author deleted its title and author back");

    // A post its author deleted, on its own page: its archived copy becomes a pinned first comment.
    NSDictionary *liveComment = RedditComment(@"t1_live", Content(@"A reply"), nil, NO, someone);
    NSData *deletedPage = JSON(@{@"data" : @{@"postInfoById" : @{
      @"__typename" : @"DeletedSubredditPost", @"id" : @"t3_del", @"title" : @"[deleted by user]",
      @"createdAt" : @"2025-09-23T13:23:31.765000+0000", @"permalink" : @"/r/x/comments/del/deleted_by_user/",
      @"commentForest" : @{@"trees" : @[ @{@"__typename" : @"CommentTree", @"depth" : @0, @"node" : liveComment} ]}}}});
    Check([RFArchiveMissingNames(deletedPage) containsObject:@"t3_del"], @"Find the deleted post on its own page");
    NSDictionary *deletedCopy = @{@"t3_del" : @{@"id" : @"del", @"title" : @"Thermostat", @"selftext" : @"Motor &amp; fan", @"is_self" : @NO,
                                                @"url" : @"https://i.redd.it/x.jpeg", @"author" : @"poster", @"author_fullname" : @"t2_p", @"score" : @3}};
    NSArray *pageTrees = Parse(RFArchiveRestoredPage(deletedPage, deletedCopy, YES))[@"data"][@"postInfoById"][@"commentForest"][@"trees"];
    NSDictionary *pinned = pageTrees[0][@"node"];
    Check(pageTrees.count == 2 && [pinned[@"id"] isEqual:@"t1_rfdel"] && [pinned[@"isStickied"] isEqual:@YES] && [pinned[@"isLocked"] isEqual:@YES] &&
              [pinned[@"authorInfo"][@"id"] isEqual:@"t2_p"] && [pinned[@"isScoreHidden"] isEqual:@YES] && [pinned[@"isOP"] isEqual:@YES],
          @"Pin the deleted post's archived copy first, by its author, locked");
    Check([pinned[@"content"][@"markdown"] isEqualToString:@"*Deleted post*\n\n**Thermostat**\n\nMotor & fan\n\nThe image was deleted with the post."],
          [NSString stringWithFormat:@"Give it the title, text and link: %@", pinned[@"content"][@"markdown"]]);
    Check([pinned[@"permalink"] isEqual:@"/r/x/comments/del/deleted_by_user/"] && pinned[@"tombstone"] == NSNull.null &&
              [pinned[@"awardings"] isEqual:@[]] && pinned[@"isRemoved"] != nil,
          @"Fill it like a real comment, from one in the same answer");
    Check(RFArchiveRestoredPage(deletedPage, deletedCopy, NO) == nil, @"Pin it only on the first page of comments");
    Check(RFArchiveRestoredPage(deletedPage, @{@"t3_del" : @{@"id" : @"del", @"title" : @"[deleted by user]"}}, YES) == nil,
          @"Pin nothing when the archive only has it deleted too");

    // With a live post of its community, the deleted post itself is made whole on its own page instead.
    NSDictionary *community = @{@"__typename" : @"Subreddit", @"id" : @"t5_x", @"name" : @"x", @"prefixedName" : @"r/x", @"type" : @"PUBLIC",
                                @"isQuarantined" : @NO, @"tippingStatus" : NSNull.null, @"activeCount" : @0, @"allowedPostTypes" : @[ @"TEXT" ]};
    NSDictionary *livePost = @{
      @"__typename" : @"SubredditPost", @"id" : @"t3_liveone", @"title" : @"Live title", @"permalink" : @"/r/x/comments/liveone/live_title/",
      @"url" : @"https://www.reddit.com/r/x/comments/liveone/live_title/", @"createdAt" : @"2026-12-01T21:50:44.925000+0000",
      @"commentCount" : @2, @"score" : @41, @"upvoteRatio" : @0.9, @"voteState" : @"UP", @"isSaved" : @YES, @"isHidden" : @NO,
      @"isOwnPost" : @YES, @"isTextEditable" : @YES, @"isLocked" : @NO, @"isArchived" : @NO, @"isSelfPost" : @NO, @"removedByCategory" : NSNull.null,
      @"liveCommentsWebsocket" : @"wss://k8s-lb.wss.redditmedia.com/link/liveone?m=secret", @"languageCode" : @"en", @"domain" : @"i.redd.it",
      @"media" : @{@"__typename" : @"Media", @"still" : @{@"url" : @"https://i.redd.it/liveone.jpeg"}},
      @"flair" : @{@"__typename" : @"PostFlair", @"text" : @"Live flair"}, @"authorFlair" : @{@"__typename" : @"AuthorFlair", @"text" : @"Live author flair"},
      @"authorOnlyInfo" : @{@"__typename" : @"PostAuthorOnlyInfo", @"x" : @1},
      @"linkedComment" : @{@"__typename" : @"Comment", @"id" : @"t1_liveonelinked"},
      @"postStats" : @{@"__typename" : @"PostStatsPublic", @"shareAllTotal" : @12},
      @"postStatsPrivate" : @{@"__typename" : @"PostStats", @"viewCountTotals" : @{@"total" : @99}},
      @"outboundLink" : @{@"__typename" : @"OutboundLink", @"expiresAt" : @"2026-12-02T02:58:53.278273+0000",
                          @"url" : @"https://www.reddit.com/r/x/comments/liveone/live_title/"},
      @"content" : @{@"__typename" : @"Content", @"markdown" : @"Live text", @"preview" : @"Live text", @"richtext" : @"{}", @"richtextMedia" : @[],
                     @"translationInfo" : NSNull.null},
      @"authorInfo" : @{@"__typename" : @"Redditor", @"accountType" : @"USER", @"id" : @"t2_liveauthor", @"displayName" : @"liveauthor",
                        @"attributes" : @{@"__typename" : @"RedditorAttributes", @"redditorType" : @"USER", @"verificationStatus" : @"NONE",
                                          @"redditHandleInfo" : @{@"__typename" : @"RedditorHandleInfo", @"displayName" : @"liveauthor",
                                                                  @"prefixedUsername" : @"u/liveauthor", @"username" : @"liveauthor"}},
                        @"isBlocked" : @NO, @"isCakeDayNow" : @YES, @"profileExemptedExperiments" : @[ @"liveauthor_exp" ],
                        @"profile" : @{@"__typename" : @"Profile", @"isNsfw" : @NO,
                                       @"styles" : @{@"__typename" : @"ProfileStyles", @"legacyIcon" : @{@"__typename" : @"MediaSource", @"url" : @"https://i.redd.it/liveauthor.png"},
                                                     @"legacyPrimaryColor" : @"#123456"}},
                        @"snoovatarIcon" : @{@"__typename" : @"MediaSource", @"url" : @"https://i.redd.it/liveauthor-full.png"}},
      @"subreddit" : community,
    };
    NSData *liveAnswer = JSON(@{@"data" : @{@"postInfoById" : livePost}});
    Check([RFArchiveLivePostTemplate(liveAnswer, @"t5_x") isEqual:livePost], @"Take a whole live post of the community as the model");
    Check(RFArchiveLivePostTemplate(liveAnswer, @"t5_other") == nil, @"Not one of another community");
    NSMutableDictionary *removedLive = [livePost mutableCopy];
    removedLive[@"removedByCategory"] = @"MODERATOR";
    Check(RFArchiveLivePostTemplate(JSON(@{@"data" : @{@"postInfoById" : removedLive}}), @"t5_x") == nil, @"Not a removed one");
    NSMutableDictionary *thinLive = [livePost mutableCopy];
    thinLive[@"subreddit"] = @{@"__typename" : @"Subreddit", @"id" : @"t5_x", @"name" : @"x"};
    Check(RFArchiveLivePostTemplate(JSON(@{@"data" : @{@"postInfoById" : thinLive}}), @"t5_x") == nil, @"Not one without its community in full");

    NSData *deletedPost = JSON(@{@"data" : @{@"postInfoById" : @{
      @"__typename" : @"DeletedSubredditPost", @"id" : @"t3_del", @"title" : @"[deleted by user]", @"commentCount" : @18,
      @"createdAt" : @"2025-09-23T13:23:31.765000+0000", @"permalink" : @"/r/x/comments/del/deleted_by_user/", @"discussionType" : @"COMMENT",
      @"editedAt" : NSNull.null, @"suggestedCommentSort" : NSNull.null, @"isSelfPost" : @YES, @"url" : NSNull.null,
      @"subreddit" : @{@"__typename" : @"Subreddit", @"id" : @"t5_x", @"modPermissions" : NSNull.null, @"name" : @"x"}}}});
    Check([RFArchiveDeletedPostCommunity(deletedPost) isEqual:(@{@"id" : @"t5_x", @"name" : @"x", @"post" : @"t3_del"})], @"Find the deleted post's community");
    Check(RFArchiveDeletedPostCommunity(liveAnswer) == nil && RFArchiveDeletedPostCommunity(data) == nil, @"Only for a deleted post");
    NSData *wholeData = RFArchiveRestoredPostPage(deletedPost, deletedCopy, YES, livePost, YES);
    NSDictionary *whole = Parse(wholeData)[@"data"][@"postInfoById"];
    Check([whole[@"__typename"] isEqual:@"SubredditPost"] && [whole[@"id"] isEqual:@"t3_del"] && [whole[@"title"] isEqual:@"Thermostat"] &&
              [whole[@"permalink"] isEqual:@"/r/x/comments/del/deleted_by_user/"] && [whole[@"commentCount"] isEqual:@18] &&
              [whole[@"createdAt"] isEqual:@"2025-09-23T13:23:31.765000+0000"] && [whole[@"score"] isEqual:@3],
          @"Make the deleted post whole, with what Reddit still says and the archive's title");
    Check([whole[@"content"][@"markdown"] isEqualToString:@"*Deleted*\n\nMotor & fan\n\nThe image was deleted with the post."] &&
              whole[@"content"][@"richtextMedia"] && whole[@"content"][@"translationInfo"],
          [NSString stringWithFormat:@"Give it the archive's text and link: %@", whole[@"content"][@"markdown"]]);
    Check([whole[@"authorInfo"][@"id"] isEqual:@"t2_p"] && [whole[@"authorInfo"][@"attributes"][@"redditHandleInfo"][@"username"] isEqual:@"poster"] &&
              whole[@"authorInfo"][@"snoovatarIcon"] == NSNull.null && [whole[@"authorInfo"][@"isCakeDayNow"] isEqual:@NO],
          @"By its archived author, shaped like the live post's author");
    Check([whole[@"isLocked"] isEqual:@YES] && [whole[@"isArchived"] isEqual:@YES] && [whole[@"voteState"] isEqual:@"NONE"] &&
              [whole[@"isSaved"] isEqual:@NO] && [whole[@"isOwnPost"] isEqual:@NO] && [whole[@"isTextEditable"] isEqual:@NO] &&
              [whole[@"isSelfPost"] isEqual:@YES] && whole[@"media"] == NSNull.null && whole[@"liveCommentsWebsocket"] == NSNull.null,
          @"Locked, plain and a text post");
    Check([whole[@"outboundLink"][@"url"] isEqual:@"https://www.reddit.com/r/x/comments/del/deleted_by_user/"] &&
              [whole[@"url"] isEqual:whole[@"outboundLink"][@"url"]] && [whole[@"subreddit"] isEqual:community],
          @"Link to itself, in the live post's community");
    Check([whole[@"flair"][@"text"] isEqual:@"Recovered"], @"Badge it");
    NSMutableDictionary *linkless = [NSJSONSerialization JSONObjectWithData:deletedPost options:NSJSONReadingMutableContainers error:NULL];
    [linkless[@"data"][@"postInfoById"] removeObjectForKey:@"permalink"];
    NSDictionary *linklessWhole = Parse(RFArchiveRestoredPostPage(JSON(linkless), deletedCopy, YES, livePost, YES))[@"data"][@"postInfoById"];
    Check([linklessWhole[@"permalink"] isEqual:@"/r/x/comments/del/"] && [linklessWhole[@"url"] isEqual:@"https://www.reddit.com/r/x/comments/del/"],
          @"Make its link when Reddit leaves it out");
    NSString *wholeText = [[NSString alloc] initWithData:wholeData encoding:NSUTF8StringEncoding];
    for (NSString *leak in @[ @"liveone", @"Live title", @"Live text", @"liveauthor", @"Live flair", @"Live author flair", @"secret" ])
      Check(![wholeText containsString:leak], [NSString stringWithFormat:@"Show nothing of the live post: %@", leak]);
    // The comments answer holds the post without its link.
    NSMutableDictionary *pageJSON = [NSJSONSerialization JSONObjectWithData:deletedPage options:NSJSONReadingMutableContainers error:NULL];
    [pageJSON[@"data"][@"postInfoById"] removeObjectForKey:@"permalink"];
    Check(RFArchiveRestoredPostPage(JSON(pageJSON), deletedCopy, YES, livePost, NO) == nil, @"Pin nothing in a comments answer without the post's link either");
    NSArray *lockedTrees = Parse(deletedPage)[@"data"][@"postInfoById"][@"commentForest"][@"trees"];
    Check(RFArchiveRestoredPostPage(deletedPage, deletedCopy, YES, livePost, NO) == nil && lockedTrees.count == 1,
          @"Leave its comments answer as it is, without the pinned comment");
    Check(Parse(RFArchiveRestoredPostPage(deletedPage, deletedCopy, YES, nil, NO))[@"data"][@"postInfoById"][@"commentForest"][@"trees"] != nil &&
              [Parse(RFArchiveRestoredPostPage(deletedPage, deletedCopy, YES, nil, NO))[@"data"][@"postInfoById"][@"commentForest"][@"trees"] count] == 2,
          @"Pin it as before without a live post");
    Check(RFArchiveRestoredPostPage(deletedPost, @{@"t3_del" : @{@"id" : @"del", @"title" : @"[deleted by user]"}}, YES, livePost, YES) == nil,
          @"Leave it deleted when the archive only has it deleted too");

    // Review fixes: one decision for both answers, the post answer only, a whole template, and a link
    // post whose archived copy has no author ID keeps its link.
    Check(RFArchiveCanShowWhole(deletedPost, deletedCopy[@"t3_del"], livePost), @"Say a deleted post can be made whole");
    Check(RFArchiveCanShowWhole(JSON(pageJSON), deletedCopy[@"t3_del"], livePost), @"Say the same from its comments answer, without the link");
    Check(!RFArchiveCanShowWhole(deletedPost, @{@"id" : @"del", @"title" : @"[deleted by user]"}, livePost) &&
              !RFArchiveCanShowWhole(deletedPost, deletedCopy[@"t3_del"], nil) && !RFArchiveCanShowWhole(liveAnswer, deletedCopy[@"t3_del"], livePost),
          @"Say no without a usable copy, a live post or a deleted post");
    NSMutableDictionary *namelessLive = [livePost mutableCopy];
    NSMutableDictionary *namelessCommunity = [community mutableCopy];
    namelessCommunity[@"name"] = NSNull.null;
    namelessLive[@"subreddit"] = namelessCommunity;
    Check(RFArchiveLivePostTemplate(JSON(@{@"data" : @{@"postInfoById" : namelessLive}}), @"t5_x") == nil, @"Not one whose community has no name");
    NSMutableDictionary *forestless = [NSJSONSerialization JSONObjectWithData:deletedPage options:NSJSONReadingMutableContainers error:NULL];
    [forestless[@"data"][@"postInfoById"] removeObjectForKey:@"commentForest"];
    Check(RFArchiveRestoredPostPage(JSON(forestless), deletedCopy, YES, livePost, NO) == nil, @"Never make a comments answer's post whole");
    NSDictionary *authorlessLink = @{@"t3_del" : @{@"id" : @"del", @"title" : @"Link only", @"selftext" : @"", @"is_self" : @NO,
                                               @"url" : @"https://example.com/a", @"author" : @"[deleted]"}};
    NSDictionary *authorlessWhole = Parse(RFArchiveRestoredPostPage(deletedPost, authorlessLink, YES, livePost, YES))[@"data"][@"postInfoById"];
    Check(authorlessWhole[@"authorInfo"] == NSNull.null && [authorlessWhole[@"url"] isEqual:@"https://example.com/a"] &&
              [authorlessWhole[@"isSelfPost"] isEqual:@NO] && [authorlessWhole[@"title"] isEqual:@"Link only"],
          [NSString stringWithFormat:@"Keep a link post's link when the archive has no author: %@", authorlessWhole[@"url"]]);

    // What a deleted post linked to: another site makes it a link post; Reddit's own media is gone.
    NSDictionary *(^wholeWith)(NSDictionary *) = ^NSDictionary *(NSDictionary *extra) {
      NSMutableDictionary *copy = [@{@"id" : @"del", @"title" : @"T", @"selftext" : @"Words", @"is_self" : @NO, @"author" : @"poster",
                                     @"author_fullname" : @"t2_p"} mutableCopy];
      [copy addEntriesFromDictionary:extra];
      return Parse(RFArchiveRestoredPostPage(deletedPost, @{@"t3_del" : copy}, YES, livePost, YES))[@"data"][@"postInfoById"];
    };
    NSDictionary *linkPost = wholeWith(@{@"url" : @"https://www.example.com/story?a=1&amp;b=2"});
    Check([linkPost[@"isSelfPost"] isEqual:@NO] && [linkPost[@"url"] isEqual:@"https://www.example.com/story?a=1&b=2"] &&
              [linkPost[@"domain"] isEqual:@"example.com"] && [linkPost[@"outboundLink"][@"url"] isEqual:linkPost[@"url"]] &&
              linkPost[@"media"] == NSNull.null && linkPost[@"thumbnail"] == NSNull.null && [linkPost[@"isThumbnailEnabled"] isEqual:@NO] &&
              [linkPost[@"content"][@"markdown"] isEqualToString:@"*Deleted*\n\nWords"],
          [NSString stringWithFormat:@"Make a deleted link post a link post again: %@ %@", linkPost[@"url"], linkPost[@"domain"]]);
    for (NSArray *media in @[ @[ @{@"url" : @"https://i.redd.it/a.png"}, @"The image was deleted with the post." ],
                              @[ @{@"url" : @"https://v.redd.it/abc", @"is_video" : @YES}, @"The video was deleted with the post." ],
                              @[ @{@"url" : @"https://www.reddit.com/gallery/del", @"is_gallery" : @YES}, @"The images were deleted with the post." ] ]) {
      NSDictionary *gone = wholeWith(media[0]);
      Check([gone[@"isSelfPost"] isEqual:@YES] && [gone[@"url"] isEqual:@"https://www.reddit.com/r/x/comments/del/deleted_by_user/"] &&
                [gone[@"content"][@"markdown"] isEqualToString:[@"*Deleted*\n\nWords\n\n" stringByAppendingString:media[1]]],
            [NSString stringWithFormat:@"Say Reddit's own media was deleted: %@", gone[@"content"][@"markdown"]]);
    }
    // Review fixes: only web links, crossposts and other posts' galleries kept as links, relative Reddit
    // links made whole, exact matches for the post's own link.
    NSDictionary *(^urlOf)(NSDictionary *) = ^NSDictionary *(NSDictionary *extra) {
      NSDictionary *post = wholeWith(extra);
      return @{@"self" : post[@"isSelfPost"] ?: @"?", @"url" : post[@"url"] ?: @"?", @"text" : post[@"content"][@"markdown"] ?: @"?"};
    };
    NSString *ownURL = @"https://www.reddit.com/r/x/comments/del/deleted_by_user/";
    for (NSString *bad in @[ @"http-custom://example.com/story", @"javascript:alert(1)", @"myapp://open", @"//example.com/a" ])
      Check([urlOf(@{@"url" : bad})[@"url"] isEqual:ownURL] && [urlOf(@{@"url" : bad})[@"self"] isEqual:@YES],
            [NSString stringWithFormat:@"Never make a link of anything but a web address: %@", bad]);
    Check([urlOf(@{@"url" : @"HTTPS://Example.com/story"})[@"self"] isEqual:@NO], @"Take a web address in capitals");
    Check([urlOf(@{@"url" : @"https://www.reddit.com/gallery/other", @"crosspost_parent" : @"t3_other"})[@"url"]
              isEqual:@"https://www.reddit.com/comments/other/"],
          @"Link a crosspost to the post it shares, not say its media was deleted");
    Check([urlOf(@{@"url" : @"https://www.reddit.com/gallery/other"})[@"url"] isEqual:@"https://www.reddit.com/gallery/other"],
          @"Keep a link to another post's gallery");
    Check([urlOf(@{@"url" : @"https://www.reddit.com/gallery/del"})[@"text"] hasSuffix:@"The images were deleted with the post."],
          @"Say its own gallery was deleted");
    Check([urlOf(@{@"url" : @"/r/x/comments/other/title/"})[@"url"] isEqual:@"https://www.reddit.com/r/x/comments/other/title/"],
          @"Make a relative Reddit link whole");
    Check([urlOf(@{@"url" : @"https://www.reddit.com/r/x/comments/del123/title/"})[@"self"] isEqual:@NO],
          @"Keep a link to a post whose ID only starts with this one's");
    Check([urlOf(@{@"url" : @"https://notreddit.com/gallery/item"})[@"self"] isEqual:@NO], @"Not take another site's gallery for Reddit's");
    for (NSString *own in @[ @"https://www.reddit.com/poll/del", @"https://redd.it/del", @"/r/x/comments/del/t/" ])
      Check([urlOf(@{@"url" : own})[@"self"] isEqual:@YES] && [urlOf(@{@"url" : own})[@"text"] isEqualToString:@"*Deleted*\n\nWords"],
            [NSString stringWithFormat:@"Not link a post to itself: %@", own]);
    NSDictionary *crossCopy = @{@"t3_del" : @{@"id" : @"del", @"title" : @"Shared", @"selftext" : @"", @"is_self" : @NO,
                                              @"url" : @"/r/y/comments/other/t/", @"crosspost_parent" : @"t3_other", @"author" : @"poster",
                                              @"author_fullname" : @"t2_p"}};
    NSDictionary *crossPin = Parse(RFArchiveRestoredPage(deletedPage, crossCopy, YES))[@"data"][@"postInfoById"][@"commentForest"][@"trees"][0][@"node"];
    Check([crossPin[@"content"][@"markdown"] hasSuffix:@"\n\nhttps://www.reddit.com/comments/other/"],
          [NSString stringWithFormat:@"Give the pinned comment the same link: %@", crossPin[@"content"][@"markdown"]]);

    NSDictionary *selfLink = wholeWith(@{@"url" : @"https://www.reddit.com/r/x/comments/del/t/", @"is_self" : @YES});
    Check([selfLink[@"isSelfPost"] isEqual:@YES] && [selfLink[@"content"][@"markdown"] isEqualToString:@"*Deleted*\n\nWords"], @"Keep a text post a text post");

    // Never Reddit's achievement badge, which the app shows as "Top Contributor" whatever its label.
    for (NSNumber *index in @[ @0, @5 ]) {
      NSDictionary *node = trees[index.integerValue][@"node"];
      Check(node[@"authorCommunityBadge"] == nil, @"Leave restored comments' and posts' achievement badges alone");
    }

    // Markdown to rich text
    NSArray *rich = RichBlocks(RFArchiveRichText(@"See [docs](https://e.com), r/pics and /u/name\n\n> quoted\n\n- one\n- two\n\n1. first\n\n# Head\nline one  \nline two", nil));
    Check([rich[0][@"c"] isEqual:(@[ @{@"e" : @"text", @"t" : @"See "}, @{@"e" : @"link", @"t" : @"docs", @"u" : @"https://e.com"},
                                     @{@"e" : @"text", @"t" : @", "}, @{@"e" : @"r/", @"l" : @NO, @"t" : @"pics"},
                                     @{@"e" : @"text", @"t" : @" and "}, @{@"e" : @"u/", @"l" : @YES, @"t" : @"name"} ])],
          [NSString stringWithFormat:@"Turn links and names into their elements: %@", rich[0]]);
    Check([rich[1][@"e"] isEqual:@"blockquote"] && [rich[1][@"c"][0][@"c"][0][@"t"] isEqual:@"quoted"], @"Make quotes");
    Check([rich[2][@"e"] isEqual:@"list"] && [rich[2][@"o"] isEqual:@NO] && [rich[2][@"c"] count] == 2, @"Make bulleted lists");
    Check([rich[3][@"e"] isEqual:@"list"] && [rich[3][@"o"] isEqual:@YES], @"Keep numbered lists separate from bulleted ones");
    Check([rich[4] isEqual:(@{@"e" : @"h", @"l" : @1, @"c" : @[ @{@"e" : @"raw", @"t" : @"Head"} ]})], @"Make headings");
    Check([[rich[5][@"c"] valueForKey:@"e"] isEqual:(@[ @"text", @"br", @"text" ])], @"Keep line breaks after two spaces");
    NSArray *plain = RichBlocks(RFArchiveRichText(@"~~gone~~ `code` >!secret!< snake_case_word a\\*b", nil));
    Check([plain[0][@"c"] isEqual:(@[ @{@"e" : @"text", @"t" : @"gone code secret snake_case_word a*b"} ])],
          [NSString stringWithFormat:@"Keep what rich text can't show safely as plain text: %@", plain[0]]);
    Check([RichBlocks(RFArchiveRichText(@"Hello **world**", nil))[0][@"c"][0] isEqual:(@{@"e" : @"text", @"t" : @"Hello world", @"f" : @[ @[ @1, @6, @5 ] ]})],
          @"Bold only what's between the markers");

    // A comment its author deleted comes as a DeletedComment, with no text, author or time
    NSDictionary *writer = @{@"__typename" : @"Redditor", @"id" : @"t2_live", @"displayName" : @"live"};
    NSMutableDictionary *live = [RedditComment(@"t1_live", Content(@"Live one"), nil, NO, writer) mutableCopy];
    [live addEntriesFromDictionary:@{@"createdAt" : @"2026-12-01T18:15:48.217000+0000", @"score" : @7, @"voteState" : @"UP", @"isSaved" : @YES,
                                     @"isOwnComment" : @YES, @"permalink" : @"/r/x/comments/p/t/live/", @"isGildable" : @YES,
                                     @"isLocked" : @YES, @"isTranslatable" : @YES, @"isArchived" : @YES,
                                     @"annotations" : @{@"__typename" : @"CommentAnnotations", @"references" : @[], @"richtext" : @"{}"}}];
    NSDictionary *deletedNode = @{@"__typename" : @"DeletedComment", @"id" : @"t1_gone", @"initiallyCollapsedReason" : @"DELETED",
                                  @"isAdminTakedown" : @NO, @"isInitiallyCollapsed" : @YES, @"isRemoved" : @NO, @"moderationInfo" : NSNull.null,
                                  @"removedByCategory" : @"DELETED"};
    NSData *thread = JSON(@{@"data" : @{@"postInfoById" : @{@"__typename" : @"SubredditPost", @"id" : @"t3_p", @"commentForest" : @{@"trees" : @[
      @{@"__typename" : @"CommentTree", @"depth" : @0, @"parentId" : NSNull.null, @"node" : live},
      @{@"__typename" : @"CommentTree", @"depth" : @1, @"parentId" : @"t1_live", @"node" : deletedNode},
    ]}}}});
    Check([RFArchiveMissingNames(thread) isEqual:(@[ @"t1_gone" ])], @"Find comments their authors deleted");
    NSDictionary *goneCopy = @{@"t1_gone" : @{@"id" : @"gone", @"body" : @"Said &amp; done", @"author" : @"writer", @"author_fullname" : @"t2_writer",
                                              @"created_utc" : @1796035285, @"score" : @3, @"is_submitter" : @YES,
                                              @"permalink" : @"/r/x/comments/p/t/gone/"}};
    NSArray *threadTrees = Parse(RFArchiveRestored(thread, goneCopy))[@"data"][@"postInfoById"][@"commentForest"][@"trees"];
    NSDictionary *madeWhole = threadTrees[1][@"node"];
    Check([madeWhole[@"__typename"] isEqual:@"Comment"] && [madeWhole[@"id"] isEqual:@"t1_gone"] &&
              [madeWhole[@"content"][@"markdown"] isEqualToString:@"*Deleted*\n\nSaid & done"] && [madeWhole[@"authorInfo"][@"id"] isEqual:@"t2_writer"],
          [NSString stringWithFormat:@"Make a deleted comment whole from the archive: %@", madeWhole]);
    Check([madeWhole[@"createdAt"] isEqual:@"2026-11-30T10:41:25.000000+0000"] && [madeWhole[@"score"] isEqual:@3] && [madeWhole[@"isOP"] isEqual:@YES] &&
              [madeWhole[@"permalink"] isEqual:@"/r/x/comments/p/t/gone/"],
          [NSString stringWithFormat:@"Give it the archive's time, score, OP mark and link: %@", madeWhole]);
    Check([madeWhole[@"voteState"] isEqual:@"NONE"] && [madeWhole[@"isSaved"] isEqual:@NO] && [madeWhole[@"isOwnComment"] isEqual:@NO] &&
              [madeWhole[@"isGildable"] isEqual:@NO] && [madeWhole[@"isInitiallyCollapsed"] isEqual:@NO] && madeWhole[@"removedByCategory"] == NSNull.null &&
              ![madeWhole[@"annotations"][@"richtext"] isEqual:@"{}"],
          @"Take nothing of the live comment it's made from that belongs to that comment");
    Check([madeWhole[@"isLocked"] isEqual:@NO] && [madeWhole[@"isTranslatable"] isEqual:@NO] && [madeWhole[@"isArchived"] isEqual:@YES],
          [NSString stringWithFormat:@"Take its lock from the archive and the post's archived state from the live comment: %@", madeWhole]);
    Check(madeWhole[@"authorCommunityBadge"] == NSNull.null && [madeWhole[@"authorFlair"][@"text"] isEqual:@"Recovered"],
          @"Mark it recovered with flair, without the live comment's achievement badge");
    Check([threadTrees[0][@"node"] isEqual:live] && [threadTrees[1][@"depth"] isEqual:@1] && [threadTrees[1][@"parentId"] isEqual:@"t1_live"],
          @"Leave the live comment and the thread's shape alone");
    Check(RFArchiveRestored(thread, @{@"t1_gone" : @{@"id" : @"gone", @"body" : @"[deleted]", @"created_utc" : @1796035285}}) == nil,
          @"Leave it deleted when the archive only has it deleted too");
    NSData *onlyDeleted = JSON(@{@"data" : @{@"postInfoById" : @{@"__typename" : @"SubredditPost", @"id" : @"t3_p", @"commentForest" : @{@"trees" : @[
      @{@"__typename" : @"CommentTree", @"depth" : @0, @"node" : deletedNode} ]}}}});
    Check(RFArchiveRestored(onlyDeleted, goneCopy) == nil, @"Leave it deleted without a live comment to make it from");

    // The archive's status, from how the last request went.
    NSError *(^urlError)(NSInteger) = ^(NSInteger code) { return [NSError errorWithDomain:NSURLErrorDomain code:code userInfo:nil]; };
    const RFArchiveStatus unknown = RFArchiveStatusUnknown, up = RFArchiveStatusAnswering, down = RFArchiveStatusNotAnswering;
    Check(RFArchiveCurrentStatus() == unknown, @"Unknown before anything has been looked up");
    Check(RFArchiveStatusAfter(down, 200, nil, YES) == up, @"Answering again after an answer");
    Check(RFArchiveStatusAfter(up, 500, nil, NO) == down && RFArchiveStatusAfter(up, 530, nil, NO) == down, @"Not answering when its server fails");
    Check(RFArchiveStatusAfter(up, 200, nil, NO) == down, @"Not answering when the answer can't be read");
    Check(RFArchiveStatusAfter(unknown, 429, nil, NO) == up && RFArchiveStatusAfter(unknown, 422, nil, NO) == up, @"Being told to slow down is an answer");
    Check(RFArchiveStatusAfter(up, 0, urlError(NSURLErrorTimedOut), NO) == down && RFArchiveStatusAfter(up, 0, urlError(NSURLErrorCannotConnectToHost), NO) == down,
          @"Not answering when it takes too long or can't be reached");
    Check(RFArchiveStatusAfter(up, 0, urlError(NSURLErrorNotConnectedToInternet), NO) == up &&
              RFArchiveStatusAfter(unknown, 0, urlError(NSURLErrorNotConnectedToInternet), NO) == unknown,
          @"No connection on this device says nothing about the archive");

    NSLog(@"ArchiveRestore tests passed");
  }
  return 0;
}
