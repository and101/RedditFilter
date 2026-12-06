// ProfileFavourites.m

#import "ProfileFavourites.h"

static NSObject *gLock;
static NSMutableDictionary<NSString *, NSString *> *gNames; // profile ID (t5_...) -> username
// Saved, as the app can show the side menu from its own cache without asking Reddit again.
static NSString *const kRFProfileNamesKey = @"RFFollowedProfileNames";

__attribute__((constructor)) static void RFProfileFavouritesInit(void) {
  gLock = [NSObject new];
  gNames = [NSMutableDictionary dictionary];
  NSDictionary *saved = [NSUserDefaults.standardUserDefaults dictionaryForKey:kRFProfileNamesKey];
  for (id key in saved)
    if ([key isKindOfClass:NSString.class] && [saved[key] isKindOfClass:NSString.class]) gNames[key] = saved[key];
}

static NSDictionary *RFDictionary(id value) {
  return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static NSString *RFText(id value) {
  return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

static NSDictionary *RFParsed(NSData *data) {
  return data.length ? RFDictionary([NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]) : nil;
}

static NSDictionary *RFFavouritePayload(NSDictionary *json) {
  return RFDictionary(RFDictionary(json[@"data"])[@"updateSubredditFavoriteState"]);
}

void RFProfileFavouritesNoteDrawer(NSData *response) {
  NSDictionary *identity = RFDictionary(RFDictionary(RFParsed(response)[@"data"])[@"identity"]);
  id edges = RFDictionary(identity[@"followedRedditorsInfo"])[@"edges"];
  if (![edges isKindOfClass:NSArray.class]) return;
  NSMutableDictionary *found = [NSMutableDictionary dictionary];
  for (id edge in edges) {
    NSDictionary *node = RFDictionary(RFDictionary(edge)[@"node"]);
    NSString *name = RFText(node[@"name"]), *profile = RFText(RFDictionary(node[@"profile"])[@"id"]);
    if (name && [profile hasPrefix:@"t5_"]) found[profile] = name;
  }
  @synchronized(gLock) {
    BOOL changed = NO;
    for (NSString *profile in found) changed |= ![gNames[profile] isEqualToString:found[profile]];
    if (!changed) return;
    [gNames addEntriesFromDictionary:found];
    // Saved inside the lock, so an older list can't be saved over a newer one.
    [NSUserDefaults.standardUserDefaults setObject:[gNames copy] forKey:kRFProfileNamesKey];
  }
}

NSURLRequest *RFProfileFavouriteRequest(NSURLRequest *request, NSData *response) {
  NSDictionary *payload = RFFavouritePayload(RFParsed(response));
  if (!payload || ![payload[@"ok"] isEqual:@NO]) return nil;
  NSDictionary *input = RFDictionary(RFDictionary(RFParsed(request.HTTPBody)[@"variables"])[@"input"]);
  NSString *profile = RFText(input[@"subredditId"]), *state = RFText(input[@"favoriteState"]);
  if (!profile || !state) return nil;
  NSString *name;
  @synchronized(gLock) {
    name = gNames[profile];
  }
  // Usernames are letters, digits, - and _, so they go in the form as they are.
  NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
      @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"];
  if (!name || [name rangeOfCharacterFromSet:allowed.invertedSet].location != NSNotFound) return nil;
  NSString *authorization = [request valueForHTTPHeaderField:@"Authorization"];
  if (!authorization.length) return nil;

  NSMutableURLRequest *favourite =
      [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://oauth.reddit.com/api/favorite?raw_json=1"]];
  favourite.HTTPMethod = @"POST";
  NSString *body = [NSString stringWithFormat:@"make_favorite=%@&sr_name=u_%@&api_type=json",
                                              [state isEqualToString:@"FAVORITED"] ? @"true" : @"false", name];
  favourite.HTTPBody = [body dataUsingEncoding:NSUTF8StringEncoding];
  [favourite setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
  [favourite setValue:authorization forHTTPHeaderField:@"Authorization"];
  NSString *agent = [request valueForHTTPHeaderField:@"User-Agent"];
  if (agent.length) [favourite setValue:agent forHTTPHeaderField:@"User-Agent"];
  return favourite;
}

BOOL RFProfileFavouriteSucceeded(NSData *response) {
  NSDictionary *json = RFParsed(response);
  if (!json) return NO;
  if (!json.count) return YES;
  id errors = RFDictionary(json[@"json"])[@"errors"];
  return [errors isKindOfClass:NSArray.class] && ![errors count];
}

NSData *RFProfileFavouriteAnswer(NSData *response) {
  NSMutableDictionary *json = [RFParsed(response) mutableCopy];
  NSMutableDictionary *data = [RFDictionary(json[@"data"]) mutableCopy];
  NSMutableDictionary *payload = [RFFavouritePayload(json) mutableCopy];
  if (!payload) return response;
  payload[@"ok"] = @YES;
  data[@"updateSubredditFavoriteState"] = payload;
  json[@"data"] = data;
  return [NSJSONSerialization dataWithJSONObject:json options:0 error:NULL] ?: response;
}

void RFProfileFavouritesForget(void) {
  @synchronized(gLock) {
    [gNames removeAllObjects];
  }
  [NSUserDefaults.standardUserDefaults removeObjectForKey:kRFProfileNamesKey];
}
