// Run on macOS: ./tests/run.sh
#import <Foundation/Foundation.h>
#import "ProfileFavourites.h"

static void Check(BOOL condition, NSString *message) {
  if (!condition) { NSLog(@"FAIL: %@", message); exit(1); }
}

static NSData *JSON(id object) { return [NSJSONSerialization dataWithJSONObject:object options:0 error:NULL]; }
static id Parsed(NSData *data) { return [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]; }

static NSData *Drawer(NSArray *users) {
  NSMutableArray *edges = [NSMutableArray array];
  for (NSArray *user in users)
    [edges addObject:@{@"node": @{@"__typename": @"Redditor", @"id": @"t2_1", @"name": user[0], @"profile": @{@"id": user[1], @"isFavorite": @NO}}}];
  return JSON(@{@"data": @{@"identity": @{@"followedRedditorsInfo": @{@"edges": edges}}}});
}

static NSURLRequest *Favourite(NSString *subreddit, NSString *state) {
  NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://gql-fed.reddit.com/"]];
  request.HTTPMethod = @"POST";
  request.HTTPBody = JSON(@{@"operationName": @"UpdateSubredditFavoriteState",
                            @"variables": @{@"input": @{@"favoriteState": state, @"subredditId": subreddit}}});
  [request setValue:@"Bearer abc" forHTTPHeaderField:@"Authorization"];
  [request setValue:@"Reddit/Version 2026.48.0" forHTTPHeaderField:@"User-Agent"];
  return request;
}

static NSData *Answer(BOOL ok) {
  return JSON(@{@"data": @{@"updateSubredditFavoriteState": @{@"__typename": @"UpdateSubredditFavoriteStatePayload", @"errors": [NSNull null], @"ok": @(ok)}},
                @"extensions": @{@"traceID": @"x"}});
}

int main(void) {
  @autoreleasepool {
    RFProfileFavouritesForget();
    NSData *refused = Answer(NO);
    Check(RFProfileFavouriteRequest(Favourite(@"t5_3k30p", @"FAVORITED"), refused) == nil,
          @"Leave a profile that isn't in the side menu alone");

    RFProfileFavouritesNoteDrawer(Drawer(@[ @[ @"spez", @"t5_3k30p" ], @[ @"bad name", @"t5_2" ] ]));
    Check([[NSUserDefaults.standardUserDefaults dictionaryForKey:@"RFFollowedProfileNames"][@"t5_3k30p"] isEqual:@"spez"],
          @"Save the names for after a restart");
    NSURLRequest *favourite = RFProfileFavouriteRequest(Favourite(@"t5_3k30p", @"FAVORITED"), refused);
    Check([favourite.URL.absoluteString isEqualToString:@"https://oauth.reddit.com/api/favorite?raw_json=1"], @"Use /api/favorite");
    Check([favourite.HTTPMethod isEqualToString:@"POST"], @"Send it as a POST");
    NSString *body = [[NSString alloc] initWithData:favourite.HTTPBody encoding:NSUTF8StringEncoding];
    Check([body isEqualToString:@"make_favorite=true&sr_name=u_spez&api_type=json"], @"Favourite the profile by name");
    Check([[favourite valueForHTTPHeaderField:@"Authorization"] isEqualToString:@"Bearer abc"], @"Keep the app's sign-in");
    Check([[favourite valueForHTTPHeaderField:@"User-Agent"] isEqualToString:@"Reddit/Version 2026.48.0"], @"Keep the app's user agent");
    NSString *unfavourite = [[NSString alloc] initWithData:RFProfileFavouriteRequest(Favourite(@"t5_3k30p", @"NONE"), refused).HTTPBody
                                                  encoding:NSUTF8StringEncoding];
    Check([unfavourite isEqualToString:@"make_favorite=false&sr_name=u_spez&api_type=json"], @"Take the favourite away");

    Check(RFProfileFavouriteRequest(Favourite(@"t5_3k30p", @"FAVORITED"), Answer(YES)) == nil, @"Leave a favourite that worked alone");
    Check(RFProfileFavouriteRequest(Favourite(@"t5_2r0ij", @"FAVORITED"), refused) == nil, @"Leave communities alone");
    Check(RFProfileFavouriteRequest(Favourite(@"t5_2", @"FAVORITED"), refused) == nil, @"Skip a name that doesn't look like a username");
    Check(RFProfileFavouriteRequest(Favourite(@"t5_3k30p", @"FAVORITED"), [@"not json" dataUsingEncoding:NSUTF8StringEncoding]) == nil,
          @"Skip an answer that isn't JSON");
    NSMutableURLRequest *signedOut = [Favourite(@"t5_3k30p", @"FAVORITED") mutableCopy];
    [signedOut setValue:nil forHTTPHeaderField:@"Authorization"];
    Check(RFProfileFavouriteRequest(signedOut, refused) == nil, @"Skip a request without the app's sign-in");

    Check(RFProfileFavouriteSucceeded([@"{}" dataUsingEncoding:NSUTF8StringEncoding]), @"See {} as done");
    Check(RFProfileFavouriteSucceeded(JSON(@{@"json": @{@"errors": @[]}})), @"See no errors as done");
    Check(!RFProfileFavouriteSucceeded(JSON(@{@"json": @{@"errors": @[ @[ @"SUBREDDIT_NOEXIST", @"that community doesn't exist", @"sr_name" ] ]}})),
          @"See errors as not done");
    Check(!RFProfileFavouriteSucceeded(nil), @"See no answer as not done");
    Check(!RFProfileFavouriteSucceeded(JSON(@{@"error": @403, @"message": @"Forbidden"})), @"See another answer as not done");
    Check(!RFProfileFavouriteSucceeded(JSON(@{@"json": @{}})), @"See an answer without the error list as not done");

    NSDictionary *answer = Parsed(RFProfileFavouriteAnswer(refused));
    Check([answer[@"data"][@"updateSubredditFavoriteState"][@"ok"] isEqual:@YES], @"Tell the app it worked");
    Check([answer[@"data"][@"updateSubredditFavoriteState"][@"__typename"] isEqual:@"UpdateSubredditFavoriteStatePayload"] &&
              [answer[@"extensions"] isEqual:@{@"traceID": @"x"}],
          @"Keep the rest of Reddit's answer");

    RFProfileFavouritesForget();
    Check(RFProfileFavouriteRequest(Favourite(@"t5_3k30p", @"FAVORITED"), refused) == nil, @"Forget the names");
    Check(![NSUserDefaults.standardUserDefaults objectForKey:@"RFFollowedProfileNames"], @"Forget the saved names too");
    NSLog(@"ProfileFavourites tests passed");
  }
  return 0;
}
