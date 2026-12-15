// Run on macOS: ./tests/run.sh
// With RF_REDDIT_APP set to Reddit's .app (tests/check-ipa.sh does this), its real strings are checked too.
#import <Foundation/Foundation.h>
#import "NotificationsPrompt.h"

static void Check(BOOL condition, NSString *message) {
  if (!condition) {
    NSLog(@"FAIL: %@", message);
    exit(1);
  }
}

static void Write(NSString *app, NSString *path, id json) {
  NSString *file = [app stringByAppendingPathComponent:path];
  [NSFileManager.defaultManager createDirectoryAtPath:file.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
  NSData *data = [NSJSONSerialization dataWithJSONObject:json options:0 error:nil];
  Check([[data compressedDataUsingAlgorithm:NSDataCompressionAlgorithmLZFSE error:nil] writeToFile:file atomically:YES], @"Write a fixture");
}

static void TestFixtures(void) {
  NSString *app = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
  NSString *main = @"RedditAppAssetsBundle.bundle/RedditAppAssetsBundle_lzfse_";
  NSString *prompting = @"Notifications_AssetsBundle.bundle/AssetsBundle_lzfse_";
  Write(app, [main stringByAppendingString:@"en.keys.json.lzfse"], @{
    @"other" : @[ @"prompt.title.text" ],
    @"notifications" : @[ @"prompt.title.regularStyle.text", @"prompt.body.regularStyle.text", @"prompt.allowButton.title",
                          @"prompt.denyButton.title", @"prompt.notificationsOff.alert.title", @"prompt.notificationsOff.alert.message" ],
  });
  Write(app, [main stringByAppendingString:@"en.values.json.lzfse"], @{
    @"other" : @[ @"Something else" ],
    @"notifications" : @[ @"Please turn on notifications", @"Get notified of the best content", @"OK", @"Not now",
                          @"Notifications are off", @"Turn on notifications in Settings" ],
  });
  Write(app, [main stringByAppendingString:@"de-DE.values.json.lzfse"], @{
    @"notifications" : @[ @"Bitte schalte die Benachrichtigungen ein", @"Beste Inhalte", @"OK", @"Nicht jetzt", @"Aus", @"Einschalten" ],
  });
  // Doesn't line up with the keys, so none of it can be trusted.
  Write(app, [main stringByAppendingString:@"fr-FR.values.json.lzfse"], @{ @"notifications" : @[ @"OK", @"Merci" ] });
  Write(app, [prompting stringByAppendingString:@"en.keys.json.lzfse"], @{
    @"prompting" : @[ @"reprompt.generic.title", @"reprompt.postFollow.title", @"reprompt.postFollow.text1", @"reEnablement.acceptChat.text" ],
  });
  Write(app, [prompting stringByAppendingString:@"en.values.json.lzfse"], @{
    @"prompting" : @[ @"Allow Reddit Notifications?", @"Follow the conversation", @"Get updates when people reply ", @"Get updated" ],
  });

  RFNotificationsPromptTexts *texts = [[RFNotificationsPromptTexts alloc] initWithAppPath:app];
  NSArray *buttons = @[ @"OK", @"Not now" ];
  Check([texts notNowIndexForTitle:@"Please turn on notifications" message:@"Get notified of the best content" buttons:buttons] == 1, @"Find Not now");
  Check([texts notNowIndexForTitle:@"Please turn on notifications" message:nil buttons:@[ @"Not now", @"OK" ]] == 0, @"Match a prompt with only a title");
  Check([texts notNowIndexForTitle:@"Allow Reddit Notifications?" message:@"New wording" buttons:buttons] == 1, @"Match a re-prompt by its title");
  Check([texts notNowIndexForTitle:@"Follow the conversation" message:@"Get updates when people reply" buttons:buttons] == 1, @"Ignore spaces at the end");
  Check([texts notNowIndexForTitle:nil message:@"Get updated" buttons:buttons] == 1, @"Match by message alone");
  Check([texts notNowIndexForTitle:@"Bitte schalte die Benachrichtigungen ein" message:@"Beste Inhalte" buttons:@[ @"OK", @"Nicht jetzt" ]] == 1, @"Match other languages");

  Check([texts notNowIndexForTitle:@"Follow the conversation" message:@"Join in" buttons:buttons] == NSNotFound, @"Leave alerts that share a vague title");
  Check([texts notNowIndexForTitle:@"Notifications are off" message:@"Turn on notifications in Settings" buttons:buttons] == NSNotFound, @"Leave the alert about iOS settings");
  Check([texts notNowIndexForTitle:@"Something else" message:nil buttons:buttons] == NSNotFound, @"Only use the notifications strings");
  Check([texts notNowIndexForTitle:@"Merci" message:nil buttons:@[ @"OK", @"Not now" ]] == NSNotFound, @"Skip strings that don't line up with their keys");
  Check([texts notNowIndexForTitle:@"Please turn on notifications" message:nil buttons:@[ @"OK", @"Later" ]] == NSNotFound, @"Never guess which button is Not now");
  Check([texts notNowIndexForTitle:@"Please turn on notifications" message:nil buttons:@[ @"Not now" ]] == NSNotFound, @"Leave an alert with one button");
  Check([texts notNowIndexForTitle:nil message:nil buttons:buttons] == NSNotFound, @"Ignore an alert with no words");

  texts = [[RFNotificationsPromptTexts alloc] initWithAppPath:[app stringByAppendingPathComponent:@"missing"]];
  Check([texts notNowIndexForTitle:@"Please turn on notifications" message:nil buttons:buttons] == NSNotFound, @"Show everything without Reddit's strings");
  [NSFileManager.defaultManager removeItemAtPath:app error:nil];
}

static void TestRealApp(NSString *app) {
  NSDate *start = NSDate.date;
  RFNotificationsPromptTexts *texts = [[RFNotificationsPromptTexts alloc] initWithAppPath:app];
  NSLog(@"Read Reddit's notifications prompts in %.0f ms", -start.timeIntervalSinceNow * 1000);
  NSArray *buttons = @[ @"OK", @"Not now" ];
  Check([texts notNowIndexForTitle:@"Please turn on notifications" message:nil buttons:buttons] == 1, @"Reddit's launch prompt is recognised");
  Check([texts notNowIndexForTitle:@"Allow Reddit Notifications?" message:nil buttons:buttons] == 1, @"Reddit's re-prompt is recognised");
  Check([texts notNowIndexForTitle:nil message:@"Get updates when people respond or vote on your comments" buttons:buttons] == 1, @"Reddit's comment prompt is recognised");
  Check([texts notNowIndexForTitle:@"Bitte schalte die Benachrichtigungen ein" message:nil buttons:@[ @"OK", @"Nicht jetzt" ]] == 1, @"Reddit's German prompt is recognised");
}

int main(void) {
  @autoreleasepool {
    Check(!RFHidesNotificationsPrompt(), @"Show Reddit's prompts by default");
    RFSetHideNotificationsPrompt(YES);
    Check(RFHidesNotificationsPrompt(), @"Hide them when asked");
    Check(RFIsNotificationsPromptClass(@"_TtC45Notifications_NotificationsPrompting_Internal31RequestPermissionViewController"), @"Know the full-screen prompt");
    Check(RFIsNotificationsPromptClass(@"Notifications_NotificationsPrompting_Internal.RequestPermissionViewController"), @"Know its other spelling");
    Check(!RFIsNotificationsPromptClass(@"UIAlertController") && !RFIsNotificationsPromptClass(nil), @"Leave other screens alone");
    TestFixtures();
    NSString *app = NSProcessInfo.processInfo.environment[@"RF_REDDIT_APP"];
    if (app.length) TestRealApp(app);
    NSLog(@"NotificationsPromptTests passed");
  }
  return 0;
}
