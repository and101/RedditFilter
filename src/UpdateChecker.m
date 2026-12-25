// Update check: once a day, a few seconds after the app opens, asks GitHub for the latest
// RedditFilter release and, if it's newer, shows an alert once for that release. A release is newer
// if its RedditFilter version is, or if it's the same RedditFilter built for a later Reddit. Turned off with
// "Check for updates" in RedditFilter settings; tapping that row checks straight away. Pre-releases
// and drafts are never offered.
#import <UIKit/UIKit.h>
#import "RedditTheme.h"
#import "Preferences.h"
#import "RFVersion.h"
#import "UpdateChecker.h"

#ifndef RF_VERSION
#define RF_VERSION "dev" // the Makefile passes the real version
#endif

static NSString *const kLatestReleaseURL = @"https://api.github.com/repos/and101/RedditFilter/releases/latest";
static NSString *const kReleasesPage = @"https://github.com/and101/RedditFilter/releases";
static NSString *const kLastCheckKey = @"kRedditFilterUpdateLastCheck";   // NSDate of the last successful check
static NSString *const kLastTryKey = @"kRedditFilterUpdateLastTry";       // NSDate of the last attempt
static NSString *const kLatestKey = @"kRedditFilterUpdateLatestTag";      // release tag, "v2026.43.0-1.3.2"
static NSString *const kLatestPageKey = @"kRedditFilterUpdateLatestPage"; // release page URL string
static NSString *const kAlertedKey = @"kRedditFilterUpdateAlertedTag";    // release tag last alerted about
static const NSTimeInterval kCheckInterval = 24 * 60 * 60;
static const NSTimeInterval kRetryInterval = 60 * 60; // after a failed check, e.g. offline
static const NSTimeInterval kDelayAfterLaunch = 4;

static NSString *RFInstalledRedditVersion(void) {
  id version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
  return [version isKindOfClass:NSString.class] ? version : nil;
}

// "1.3.2 for Reddit 2026.43.0"
static NSString *RFDescribe(NSString *tweak, NSString *reddit) {
  return reddit ? [NSString stringWithFormat:@"%@ for Reddit %@", tweak, reddit] : tweak;
}

static NSString *RFAvailableTag(void) {
  NSString *latest = [NSUserDefaults.standardUserDefaults stringForKey:kLatestKey];
  return RFReleaseIsNewer(latest, @RF_VERSION, RFInstalledRedditVersion()) ? latest : nil;
}

NSString *RFAvailableUpdate(void) {
  NSString *tag = RFAvailableTag();
  return tag ? RFDescribe(RFTweakVersionFromTag(tag), RFRedditVersionFromTag(tag)) : nil;
}

NSURL *RFUpdateURL(void) {
  NSString *page = RFAvailableUpdate() ? [NSUserDefaults.standardUserDefaults stringForKey:kLatestPageKey] : nil;
  return [NSURL URLWithString:page ?: kReleasesPage];
}

// How to update: an IPA is signed again, a package comes from where it was installed.
#if RF_SIDELOADED
static NSString *const kRFHowToUpdate = @"Download the new IPA from GitHub and sign it like before.";
#else
static NSString *const kRFHowToUpdate = @"Update it from your package manager, or download it from GitHub.";
#endif

static UIViewController *RFTopViewController(void) {
  UIWindow *window = nil;
  for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
    if (![scene isKindOfClass:UIWindowScene.class] || scene.activationState != UISceneActivationStateForegroundActive)
      continue;
    for (UIWindow *candidate in ((UIWindowScene *)scene).windows)
      if (candidate.isKeyWindow) window = candidate;
  }
  UIViewController *top = window.rootViewController;
  while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) top = top.presentedViewController;
  return top;
}

static BOOL RFChecksEnabled(void) {
  return [NSUserDefaults.standardUserDefaults boolForKey:kRedditFilterCheckUpdates];
}

// Waits while a screen is opening or closing, then gives up until the app next opens. The release only
// counts as alerted once the alert is on screen.
static void RFShowUpdateAlert(NSString *tag, NSInteger attemptsLeft) {
  UIViewController *top = RFTopViewController();
  BOOL busy = !top || top.isBeingPresented || top.isBeingDismissed || top.transitionCoordinator ||
              [top isKindOfClass:UIAlertController.class];
  if (busy) {
    if (attemptsLeft > 0)
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (RFChecksEnabled()) RFShowUpdateAlert(tag, attemptsLeft - 1);
      });
    return;
  }
  UIAlertController *alert = [UIAlertController
      alertControllerWithTitle:[NSString stringWithFormat:@"RedditFilter %@ is available",
                                                          RFDescribe(RFTweakVersionFromTag(tag),
                                                                     RFRedditVersionFromTag(tag))]
                       message:[NSString stringWithFormat:@"You have %@. %@ You can turn these alerts off "
                                                          @"in RedditFilter settings.",
                                                          RFDescribe(@RF_VERSION, RFInstalledRedditVersion()), kRFHowToUpdate]
                preferredStyle:UIAlertControllerStyleAlert];
  [alert addAction:[UIAlertAction actionWithTitle:@"Not now" style:UIAlertActionStyleCancel handler:nil]];
  [alert addAction:[UIAlertAction actionWithTitle:@"View"
                                            style:UIAlertActionStyleDefault
                                          handler:^(UIAlertAction *action) {
                                            [UIApplication.sharedApplication openURL:RFUpdateURL()
                                                                             options:@{}
                                                                   completionHandler:nil];
                                          }]];
  alert.overrideUserInterfaceStyle = RFRedditStyle(top.view);
  [top presentViewController:alert
                    animated:YES
                  completion:^{
                    if (alert.presentingViewController)
                      [NSUserDefaults.standardUserDefaults setObject:tag forKey:kAlertedKey];
                  }];
}

// Alerts once per release, including one found by an earlier check that couldn't show it.
// Checks the setting again too: it may have been turned off while a check was running.
static void RFAlertIfNeeded(void) {
  NSString *tag = RFAvailableTag();
  if (RFChecksEnabled() && tag && ![tag isEqualToString:[NSUserDefaults.standardUserDefaults stringForKey:kAlertedKey]])
    RFShowUpdateAlert(tag, 5);
}

static BOOL RFRecently(NSString *key, NSTimeInterval interval) {
  NSDate *date = [NSUserDefaults.standardUserDefaults objectForKey:key];
  return [date isKindOfClass:NSDate.class] && -date.timeIntervalSinceNow < interval;
}

void RFFetchLatestRelease(void (^completion)(RFUpdateStatus status)) {
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  [defaults setObject:[NSDate date] forKey:kLastTryKey];
  NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:kLatestReleaseURL]];
  request.timeoutInterval = 15;
  [request setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
  NSURLSession *session = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration];
  [[session dataTaskWithRequest:request
              completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
                NSDictionary *release = data && status == 200 ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
                NSString *tag = [release isKindOfClass:NSDictionary.class] ? release[@"tag_name"] : nil;
                if (![tag isKindOfClass:NSString.class] || !RFTweakVersionFromTag(tag)) tag = nil;
                NSString *page = [release isKindOfClass:NSDictionary.class] ? release[@"html_url"] : nil;
                dispatch_async(dispatch_get_main_queue(), ^{
                  if (tag) {
                    [defaults setObject:[NSDate date] forKey:kLastCheckKey];
                    [defaults setObject:tag forKey:kLatestKey];
                    // A page from an older release mustn't be opened for this one.
                    if ([page isKindOfClass:NSString.class] && [page hasPrefix:@"https://github.com/"])
                      [defaults setObject:page forKey:kLatestPageKey];
                    else
                      [defaults removeObjectForKey:kLatestPageKey];
                  }
                  if (completion)
                    completion(!tag ? RFUpdateStatusFailed
                                    : RFAvailableTag() ? RFUpdateStatusAvailable : RFUpdateStatusUpToDate);
                });
              }] resume];
  [session finishTasksAndInvalidate];
}

static void RFCheckForUpdate(void) {
  if (!RFChecksEnabled() || !RFVersionIsNewer(@RF_VERSION, @"0")) return;
  if (RFRecently(kLastCheckKey, kCheckInterval) || RFRecently(kLastTryKey, kRetryInterval)) {
    RFAlertIfNeeded();
    return;
  }
  RFFetchLatestRelease(^(RFUpdateStatus status) {
    RFAlertIfNeeded();
  });
}

void RFCheckForUpdateNow(UIViewController *presenter, void (^finished)(void)) {
  __weak UIViewController *weakPresenter = presenter;
  RFFetchLatestRelease(^(RFUpdateStatus status) {
    NSString *latest = [NSUserDefaults.standardUserDefaults stringForKey:kLatestKey];
    NSString *installed = RFDescribe(@RF_VERSION, RFInstalledRedditVersion());
    NSString *tag = RFAvailableTag();
    NSString *title, *message;
    switch (status) {
      case RFUpdateStatusAvailable:
        title = [NSString stringWithFormat:@"RedditFilter %@ is available",
                                           RFDescribe(RFTweakVersionFromTag(tag), RFRedditVersionFromTag(tag))];
        message = [NSString stringWithFormat:@"You have %@. %@", installed, kRFHowToUpdate];
        break;
      case RFUpdateStatusUpToDate:
        title = @"You're up to date";
        message = [NSString stringWithFormat:@"You have RedditFilter %@. The latest release is %@.", installed,
                                             RFDescribe(RFTweakVersionFromTag(latest), RFRedditVersionFromTag(latest))];
        break;
      case RFUpdateStatusFailed:
        title = @"Couldn't check for updates";
        message = @"Check your connection or try again later.";
        break;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    if (status == RFUpdateStatusAvailable) {
      [alert addAction:[UIAlertAction actionWithTitle:@"Not now" style:UIAlertActionStyleCancel handler:nil]];
      [alert addAction:[UIAlertAction actionWithTitle:@"View"
                                                style:UIAlertActionStyleDefault
                                              handler:^(UIAlertAction *action) {
                                                [UIApplication.sharedApplication openURL:RFUpdateURL()
                                                                                 options:@{}
                                                                       completionHandler:nil];
                                              }]];
    } else {
      [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    }
    UIViewController *target = weakPresenter.view.window ? weakPresenter : RFTopViewController();
    while (target.presentedViewController && !target.presentedViewController.isBeingDismissed)
      target = target.presentedViewController;
    alert.overrideUserInterfaceStyle = RFRedditStyle(target.view);
    [target presentViewController:alert
                         animated:YES
                       completion:^{
                         // Seen here, so the daily check doesn't tell them again.
                         // (Only when this alert is the one that says so: a failed check says nothing about it.)
                         if (status == RFUpdateStatusAvailable && tag && alert.presentingViewController)
                           [NSUserDefaults.standardUserDefaults setObject:tag forKey:kAlertedKey];
                       }];
    if (finished) finished();
  });
}

__attribute__((constructor)) static void RFUpdateCheckerInit(void) {
  [NSUserDefaults.standardUserDefaults registerDefaults:@{kRedditFilterCheckUpdates : @YES}];
  [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
                                                  object:nil
                                                   queue:NSOperationQueue.mainQueue
                                              usingBlock:^(NSNotification *note) {
                                                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                                                             (int64_t)(kDelayAfterLaunch * NSEC_PER_SEC)),
                                                               dispatch_get_main_queue(), ^{
                                                                 RFCheckForUpdate();
                                                               });
                                              }];
}
