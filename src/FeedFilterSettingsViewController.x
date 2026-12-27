#import <objc/message.h>
#import <objc/runtime.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "RedditTheme.h"
#import "FeedFilterSettingsViewController.h"
#import "ScreenRestore.h"
#import "KeywordsViewController.h"
#import "DebugMenu.h"
#import "RFBackup.h"
#import "RFBackupPicker.h"
#import "RFDiagnosticDetail.h"
#import "RFScrollDiagnostics.h"
#import "RFStats.h"
#import "Redgifs.h"
#import "RFStatsViewController.h"
#import "UpdateChecker.h"
#import "HomeStartFeed.h"
#import "ArchiveRestore.h"

#ifndef RF_VERSION
#define RF_VERSION "dev" // the Makefile passes the real version
#endif

#pragma mark - The filter rows

typedef struct {
  __unsafe_unretained NSString *key;
  __unsafe_unretained NSString *title;
  __unsafe_unretained NSString *subtitle; // nil for none
  __unsafe_unretained NSString *icons;    // comma-separated, first icon found wins
  BOOL switchOnMeansShow;                 // YES: switch ON saves NO (shows the content, or prefers SD over HD)
  __unsafe_unretained NSString *requires; // only switchable while this setting is on, nil for always
} RFToggleRow;

typedef NS_ENUM(NSInteger, RFToggleTag) {
  RFPromoted, RFRecommended, RFNSFW, RFVideos, RFExtraCards,
  RFAwards, RFScores, RFColoured, RFApollo, RFKeywordComments, RFKeywordReplies,
  RFUpdates, RFDirect, RFSD, RFMobileSD, RFAutoMod, RFDiagnostics,
  RFSwipe, RFLeft, RFRight, RFHaptics, RFTap, RFKeepFeed, RFRestoreScreens, RFRestoreAfterSwipe,
  RFRefreshPill, RFCleanShare, RFBlockTrackers, RFStartFollowing, RFSwipePosts, RFArchiveRestore, RFArchiveProfiles, RFFollowingSort, RFClassicCommentViewer,
  RFGamesTab, RFCommunitiesTab, RFBananaCounter, RFNotificationsPrompt, RFTranslations,
  RFSideMenuGames, RFSideMenuResources, RFSideMenuRedditPro, RFSideMenuRecent, RFRedgifsCount,
  RFPinnedComments, RFArchiveAsk, RFLiquidGlass,
};
static const RFToggleRow kToggleRows[] = {
    {kRedditFilterPromoted, @"Promoted", @"Show ads in feeds and comments", @"rpl3/tag,icon_tag", YES},
    {kRedditFilterRecommended, @"Recommended", @"Show recommendations on post pages", @"rpl3/spam,icon_spam", YES},
    {kRedditFilterNSFW, @"NSFW", @"Show NSFW posts", @"rpl3/nsfw,icon_nsfw_outline,icon_nsfw", YES},
    {kRedditFilterVideosForYou, @"Videos for you", @"Show the video carousel in your feed",
     @"rpl3/video,icon_video,icon_play", YES},
    {kRedditFilterExtraCards, @"Extra cards", @"Show suggestions, promos and surveys",
     @"rpl3/community,rpl3/communities,icon_community", YES},
    {kRedditFilterAwards, @"Awards", @"Show awards on posts and comments",
     @"rpl3/award,icon_gift_fill,icon_award,icon-award-outline", YES},
    {kRedditFilterScores, @"Scores", @"Show votes on posts and comments", @"rpl3/upvote,icon_upvote", YES},
    {kRedditFilterColoredComments, @"Coloured comment threads", @"Give each reply level its own colour",
     @"rpl3/branch,rpl3/comment,icon_comment", NO},
    {kRedditFilterColoredCommentsApollo, @"Apollo style", @"Colour only each comment's own line",
     @"rpl3/branch,rpl3/comment,icon_comment", NO, kRedditFilterColoredComments},
    {kRedditFilterKeywordComments, @"Filter comments too", @"Hide comments with a keyword",
     @"rpl3/comment,icon_comment", NO},
    {kRedditFilterKeywordCommentReplies, @"Hide replies too", @"Also hide the replies below them",
     @"rpl3/reply,icon_reply", NO, kRedditFilterKeywordComments},
    {kRedditFilterCheckUpdates, @"Check for updates",
                                       @"Check daily, or tap to check now",
                                       @"rpl3/download,rpl3/notifications", NO},
    {kRedditFilterRedgifsDirect, @"Play RedGIFs directly", @"Plays with sound, but can use more data",
     @"rpl3/volumeOn,rpl3/play", NO},
    // Saved as "prefer HD", so the switch is the opposite.
    {kRedditFilterRedgifsHD, @"Prefer SD", @"Uses about a tenth of the data of HD",
     @"rpl3/video,icon_video,icon_play", YES, kRedditFilterRedgifsDirect},
    {kRedditFilterRedgifsHDWiFiOnly, @"Prefer SD on mobile data", @"Also in Low Data Mode",
     @"rf/wifi", NO, kRedditFilterRedgifsHD},
    {kRedditFilterAutoCollapseAutoMod, @"AutoMod", @"Always collapse AutoMod comments", @"rpl3/mod,icon_mod", NO},
    {kRedditFilterDiagnostics, @"Diagnostics",
                                            @"Check the filters still work",
                                            @"rpl3/bug,icon_bug", NO},
    {kRedditFilterSwipeToCollapse, @"Swipe to collapse",
     @"Swipe further for the whole thread",
     @"rpl3/swipeLeft,rpl3/comment,icon_comment", NO},
    {kRedditFilterSwipeLeftToCollapse, @"Swipe left",
     @"When off, swiping left changes post",
     @"rpl3/swipeLeft,rpl3/comment,icon_comment", NO, kRedditFilterSwipeToCollapse},
    {kRedditFilterSwipeRightToCollapse, @"Swipe right",
     @"Swiping from the edge still goes back",
     @"rpl3/swipeRight,rpl3/comment,icon_comment", NO, kRedditFilterSwipeToCollapse},
    {kRedditFilterSwipeCollapseHaptics, @"Swipe haptics",
     @"Vibrate when a swipe is ready", @"rpl3/swipeLeft,rpl3/comment,icon_comment", NO},
    {kRedditFilterTapToCollapse, @"Tap to collapse too",
     @"Long press collapses the whole thread", @"rpl3/comment,icon_comment", NO,
     kRedditFilterSwipeToCollapse},
    {kRedditFilterKeepFeedPosition, @"Keep feed position", @"Stay where you were on Home",
     @"rpl3/home,icon_home", NO},
    {kRedditFilterRestoreScreens, @"Reopen screens", @"Communities, posts and more",
     @"rpl3/comment,icon_comment", NO, kRedditFilterKeepFeedPosition},
    {kRedditFilterRestoreAfterSwipe, @"Restore after swiping away", @"Even if you closed Reddit yourself",
     @"rpl3/swipeUp,rpl3/refresh,icon_refresh", NO, kRedditFilterKeepFeedPosition},
    {kRedditFilterRefreshPill, @"Refresh button", @"Show the new posts button on Home",
     @"rpl3/refresh,icon_refresh", YES},
    {kRedditFilterCleanShareLinks, @"Clean share links", @"Share plain links, not ones tied to you",
     @"rpl3/share,icon_share", NO},
    {kRedditFilterBlockTrackers, @"Block trackers", @"Block requests to known trackers",
     @"rpl3/hide,rpl3/lock,icon_hide", NO},
    {kRedditFilterStartOnFollowing, @"Start on Following", @"Open Home on the Following tab",
     @"rpl3/home,icon_home", NO},
    {kRedditFilterSwipePosts, @"Swipe posts", @"Upvote, downvote or save from a feed",
     @"rpl3/swipeLeft,rpl3/upvote,icon_upvote", NO},
    {kRedditFilterArchiveRestore, @"Show removed", @"Recover posts and comments",
     @"rpl3/history,rpl3/hide,icon_hide", NO},
    {kRedditFilterArchiveProfiles, @"Profiles too", @"Show archived profile activity",
     @"rpl3/user,rpl3/hide,icon_hide", NO, kRedditFilterArchiveRestore},
    {kRedditFilterFollowingSort, @"Sort Following", @"Sort by Hot, Top and more",
     @"rpl3/sort,icon_sort", NO},
    {kRedditFilterClassicCommentViewer, @"Keep classic comment viewer", @"Instead of Reddit's vertical feed",
     @"rpl3/swipeUp,rpl3/comment,icon_comment", NO},
    {kRedditFilterGamesTab, @"Games tab", @"Show the Games tab in the tab bar", @"rpl3/gameController,icon_controller", YES},
    {kRedditFilterCommunitiesTab, @"Communities tab", @"Show the Communities tab in the tab bar",
     @"rpl3/communities,rpl3/community,icon_community", YES},
    {kRedditFilterBananaCounter, @"Banana Counter", @"Count posts in the Dynamic Island",
     @"rpl3/banana,rpl3/banana-fill", YES},
    {kRedditFilterNotificationsPrompt, @"Notifications prompt", @"Show Reddit's prompt to turn on notifications",
     @"rpl3/notifications,rpl3/notificationsOff", YES},
    {kRedditFilterTranslations, @"Translations", @"Let Reddit translate posts and comments", @"rpl3/translate", YES},
    {kRedditFilterSideMenuGames, @"Games on Reddit", @"Show it in the side menu", @"rpl3/gameController,icon_controller", YES},
    {kRedditFilterSideMenuResources, @"Resources", @"Show it in the side menu", @"rpl3/openBook", YES},
    {kRedditFilterSideMenuRedditPro, @"Reddit Pro", @"Show it in the side menu", @"rpl3/pieChart", YES},
    {kRedditFilterSideMenuRecent, @"Recently visited", @"Show it in the side menu", @"rpl3/clock", YES},
    {kRedditFilterRedgifsStats, @"Count videos", @"Show how many videos were switched to RedGIFs today", @"rpl3/pieChart", NO,
     kRedditFilterRedgifsDirect},
    {kRedditFilterCollapsePinned, @"Pinned comments", @"Always collapse pinned comments", @"rpl3/pin,icon_pin", NO},
    {kRedditFilterArchiveAsk, @"Only when asked", @"Show a button on posts instead",
     @"rpl3/tap,rpl3/history,icon_hide", NO, kRedditFilterArchiveRestore},
    {kRedditFilterLiquidGlass, @"Liquid Glass", @"Use the iOS 26 design for bars and buttons",
     @"rpl3/effect,rpl3/appearance", YES},
};
static const NSInteger kToggleRowCount = sizeof(kToggleRows) / sizeof(kToggleRows[0]);
static const NSInteger kAboutUpdateRow = 1;
// Set on the settings screen while its update check runs, so a reopened screen starts fresh.
static char kRFCheckingForUpdateKey;
static BOOL RFCheckingForUpdate(id settings) {
  return [objc_getAssociatedObject(settings, &kRFCheckingForUpdateKey) boolValue];
}
static void RFSetCheckingForUpdate(id settings, BOOL checking) {
  objc_setAssociatedObject(settings, &kRFCheckingForUpdateKey, checking ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static const RFToggleRow *RFToggleRowForTag(NSInteger tag) {
  return tag >= 0 && tag < kToggleRowCount ? &kToggleRows[tag] : NULL;
}
static const RFToggleRow *RFToggleRowForKey(NSString *key) {
  for (NSInteger i = 0; i < kToggleRowCount; i++)
    if ([kToggleRows[i].key isEqualToString:key]) return &kToggleRows[i];
  return NULL;
}

// Use our own layout: Reddit's legacy toggle cells no longer match its SwiftUI Settings.
// Modern Settings uses RPL tokens; the old body/meta colours belong to Reddit's legacy UI.
// Resolve through each view's RUI so light/dark and Reddit's selected theme stay in sync.
static void RFApplyThemeToken(UIView *view, SEL setter, SEL themeGetter, NSString *token) {
  UIColor *fallback = RFPaletteColor(view, token);
  if (!fallback) {
    if ([view respondsToSelector:@selector(associatePropertySetter:withThemePropertyGetter:)])
      [view associatePropertySetter:setter withThemePropertyGetter:themeGetter];
    return;
  }
  __weak UIView *weakView = view;
  UIColor *color = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
    NSString *resolvedToken = setter == @selector(setOnTintColor:) && traits.userInterfaceStyle == UIUserInterfaceStyleDark
                                ? @"contentWeak" : token;
    return [(RFPaletteColor(weakView, resolvedToken) ?: fallback) resolvedColorWithTraitCollection:traits];
  }];
  ((void (*)(id, SEL, id))objc_msgSend)(view, setter, color);
}

static void RFApplyTheme(UIView *view, SEL setter, SEL themeGetter) {
  NSString *token = themeGetter == @selector(bodyTextColor) ? @"contentStrong"
                   : themeGetter == @selector(metaTextColor) ? @"contentWeak" : @"background";
  RFApplyThemeToken(view, setter, themeGetter, token);
}

void RFApplySettingsTheme(UIView *view, SEL setter, SEL themeGetter) {
  RFApplyTheme(view, setter, themeGetter);
}

// Rounded cards on a page with the settings background, raised enough to still be seen.
void RFApplySettingsCardTheme(UIView *view) {
  RFApplyThemeToken(view, @selector(setBackgroundColor:), @selector(bodyColor), @"backgroundContainer");
}

static NSString *const kRootCellID = @"RFRootCellID"; // the root page's shorter link rows

// The value on a choice row: opens its menu from a tap anywhere on the row, like iOS's pop-up buttons.
@interface RFMenuButton : UIButton
@end
@implementation RFMenuButton
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
  UIView *row = self.superview;
  return row ? CGRectContainsPoint(row.bounds, [self convertPoint:point toView:row]) : [super pointInside:point withEvent:event];
}
@end

@interface RFSettingsCell : UITableViewCell
@property(nonatomic, strong) UILabel *mainLabel;
@property(nonatomic, strong) UILabel *detailLabel;
@property(nonatomic, strong) UIImageView *rowIcon;
@property(nonatomic, strong) UISwitch *accessorySwitch;
@property(nonatomic, strong) UIImageView *disclosure;
@property(nonatomic, strong) RFMenuButton *menuButton;
@property(nonatomic, copy) NSString *iconKey; // the icon this row wants, as cells get reused
@property(nonatomic, strong) UIButton *infoButton;
@property(nonatomic, copy) NSString *infoText; // shown by the ⓘ button, nil for no button
- (void)showDisclosure:(BOOL)show;
- (void)showMenu:(UIMenu *)menu value:(NSString *)value;
- (void)setInfo:(NSString *)text;
@end

@implementation RFSettingsCell {
  // The text ends before the switch, or before the arrow on rows that show one instead.
  NSLayoutConstraint *_labelsBeforeSwitch;
  NSLayoutConstraint *_labelsBeforeDisclosure;
  NSLayoutConstraint *_labelsBeforeMenu;
  // With an ⓘ button, the text ends before it, and it sits before the switch or the menu.
  NSLayoutConstraint *_labelsBeforeInfo;
  NSLayoutConstraint *_infoBeforeSwitch;
  NSLayoutConstraint *_infoBeforeMenu;
  NSInteger _trailingKind; // 0 switch, 1 disclosure arrow, 2 menu
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
  self = [super initWithStyle:style reuseIdentifier:identifier];
  if (!self) return nil;
  self.backgroundColor = UIColor.systemBackgroundColor;
  RFApplyTheme(self, @selector(setBackgroundColor:), @selector(bodyColor));
  _mainLabel = [UILabel new];
  _mainLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
  _mainLabel.adjustsFontForContentSizeCategory = YES;
  _mainLabel.numberOfLines = 0;
  _mainLabel.textColor = UIColor.labelColor;
  RFApplyTheme(_mainLabel, @selector(setTextColor:), @selector(bodyTextColor));
  _detailLabel = [UILabel new];
  _detailLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
  _detailLabel.adjustsFontForContentSizeCategory = YES;
  _detailLabel.numberOfLines = 0;
  _detailLabel.textColor = UIColor.secondaryLabelColor;
  RFApplyTheme(_detailLabel, @selector(setTextColor:), @selector(metaTextColor));
  _rowIcon = [UIImageView new];
  _rowIcon.contentMode = UIViewContentModeCenter;
  _rowIcon.tintColor = UIColor.labelColor;
  RFApplyTheme(_rowIcon, @selector(setTintColor:), @selector(bodyTextColor));
  _accessorySwitch = [UISwitch new];
  RFApplyTheme(_accessorySwitch, @selector(setOnTintColor:), @selector(bodyTextColor));
  _disclosure = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"
      withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold]]];
  _disclosure.contentMode = UIViewContentModeCenter;
  _disclosure.tintColor = UIColor.secondaryLabelColor;
  RFApplyTheme(_disclosure, @selector(setTintColor:), @selector(metaTextColor));
  _disclosure.hidden = YES;
  _menuButton = [RFMenuButton buttonWithType:UIButtonTypeSystem];
  _menuButton.showsMenuAsPrimaryAction = YES;
  _menuButton.hidden = YES;
  _infoButton = [UIButton buttonWithType:UIButtonTypeSystem];
  [_infoButton setImage:[UIImage systemImageNamed:@"info.circle"
                            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightRegular]]
               forState:UIControlStateNormal];
  _infoButton.tintColor = UIColor.secondaryLabelColor;
  RFApplyTheme(_infoButton, @selector(setTintColor:), @selector(metaTextColor));
  _infoButton.hidden = YES;
  [_infoButton addTarget:self action:@selector(rfShowInfo) forControlEvents:UIControlEventTouchUpInside];
  UIStackView *labels = [[UIStackView alloc] initWithArrangedSubviews:@[_mainLabel, _detailLabel]];
  labels.axis = UILayoutConstraintAxisVertical;
  labels.spacing = 0;
  for (UIView *view in @[_rowIcon, labels, _accessorySwitch, _disclosure, _menuButton, _infoButton]) {
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:view];
  }
  _labelsBeforeSwitch = [labels.trailingAnchor constraintEqualToAnchor:_accessorySwitch.leadingAnchor constant:-12];
  _labelsBeforeDisclosure = [labels.trailingAnchor constraintEqualToAnchor:_disclosure.leadingAnchor constant:-12];
  _labelsBeforeMenu = [labels.trailingAnchor constraintEqualToAnchor:_menuButton.leadingAnchor constant:-8];
  _labelsBeforeInfo = [labels.trailingAnchor constraintEqualToAnchor:_infoButton.leadingAnchor constant:-4];
  _infoBeforeSwitch = [_infoButton.trailingAnchor constraintEqualToAnchor:_accessorySwitch.leadingAnchor constant:-6];
  _infoBeforeMenu = [_infoButton.trailingAnchor constraintEqualToAnchor:_menuButton.leadingAnchor constant:-2];
  // Root links leave room for About; text can still grow at larger sizes.
  BOOL root = [identifier isEqualToString:kRootCellID];
  CGFloat padding = root ? 7.0 : 10.0;
  [NSLayoutConstraint activateConstraints:@[
    [_rowIcon.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:20],
    [_rowIcon.widthAnchor constraintEqualToConstant:24],
    [_rowIcon.heightAnchor constraintEqualToConstant:24],
    [_rowIcon.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
    [labels.leadingAnchor constraintEqualToAnchor:_rowIcon.trailingAnchor constant:12],
    _labelsBeforeSwitch,
    [labels.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
    [labels.topAnchor constraintGreaterThanOrEqualToAnchor:self.contentView.topAnchor constant:padding],
    [labels.bottomAnchor constraintLessThanOrEqualToAnchor:self.contentView.bottomAnchor constant:-padding],
    [self.contentView.heightAnchor constraintGreaterThanOrEqualToConstant:root ? 54 : 63],
    [_accessorySwitch.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
    [_accessorySwitch.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
    [_disclosure.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-20],
    [_disclosure.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
    [_menuButton.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
    [_menuButton.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
    [_infoButton.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
    [_infoButton.widthAnchor constraintEqualToConstant:36],
    [_infoButton.heightAnchor constraintEqualToConstant:44],
  ]];
  // The switch and the arrow keep their own size, so the text takes up the rest of the row.
  for (UIView *view in @[_accessorySwitch, _disclosure, _menuButton, _infoButton]) {
    [view setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [view setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
  }
  self.selectionStyle = UITableViewCellSelectionStyleNone;
  return self;
}
// Where the text ends, for the row's kind and whether it has an ⓘ button.
- (void)rfUpdateTrailing {
  BOOL info = self.infoText.length && _trailingKind != 1;
  self.infoButton.hidden = !info;
  // Deactivate first so they never conflict.
  for (NSLayoutConstraint *c in @[_labelsBeforeSwitch, _labelsBeforeDisclosure, _labelsBeforeMenu, _labelsBeforeInfo,
                                  _infoBeforeSwitch, _infoBeforeMenu])
    c.active = NO;
  if (_trailingKind == 1) {
    _labelsBeforeDisclosure.active = YES;
  } else if (info) {
    _labelsBeforeInfo.active = YES;
    (_trailingKind == 2 ? _infoBeforeMenu : _infoBeforeSwitch).active = YES;
  } else {
    (_trailingKind == 2 ? _labelsBeforeMenu : _labelsBeforeSwitch).active = YES;
  }
}
- (void)setInfo:(NSString *)text {
  self.infoText = text;
  self.infoButton.accessibilityLabel = [NSString stringWithFormat:@"About %@", self.mainLabel.text ?: @"this setting"];
  [self rfUpdateTrailing];
}
- (void)rfShowInfo {
  if (!self.infoText.length) return;
  UIResponder *responder = self;
  while (responder && ![responder isKindOfClass:UIViewController.class]) responder = responder.nextResponder;
  UIViewController *controller = (UIViewController *)responder;
  if (!controller) return;
  UIAlertController *alert = [UIAlertController alertControllerWithTitle:self.mainLabel.text
                                                                 message:self.infoText
                                                          preferredStyle:UIAlertControllerStyleAlert];
  [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
  alert.overrideUserInterfaceStyle = RFRedditStyle(controller.view);
  [controller presentViewController:alert animated:YES completion:nil];
}
- (void)showDisclosure:(BOOL)show {
  self.accessorySwitch.hidden = show;
  self.disclosure.hidden = !show;
  self.menuButton.hidden = YES;
  self.menuButton.menu = nil;
  self.accessibilityValue = nil;
  _trailingKind = show ? 1 : 0;
  self.infoText = nil;
  [self rfUpdateTrailing];
  self.selectionStyle = show ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
}
- (void)showMenu:(UIMenu *)menu value:(NSString *)value {
  self.accessorySwitch.hidden = YES;
  self.disclosure.hidden = YES;
  self.menuButton.hidden = NO;
  _trailingKind = 2;
  self.infoText = nil;
  [self rfUpdateTrailing];
  UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
  config.title = value;
  config.image = [UIImage systemImageNamed:@"chevron.up.chevron.down"
                         withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightSemibold]];
  config.imagePlacement = NSDirectionalRectEdgeTrailing;
  config.imagePadding = 4;
  config.contentInsets = NSDirectionalEdgeInsetsMake(6, 4, 6, 4);
  config.baseForegroundColor = self.detailLabel.textColor;
  config.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *attributes) {
    NSMutableDictionary *updated = [attributes mutableCopy];
    updated[NSFontAttributeName] = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    return updated;
  };
  self.menuButton.configuration = config;
  self.menuButton.menu = menu;
  // VoiceOver reads the row as one: its title and the current choice.
  self.accessibilityValue = value;
  self.selectionStyle = UITableViewCellSelectionStyleNone;
}
@end

// Whether the archive is answering: a green dot that pulses, a red one that doesn't, or a grey one before
// anything has been looked up. It keeps itself up to date while it's showing.
@interface RFArchiveStatusCell : RFSettingsCell
@end

@implementation RFArchiveStatusCell {
  UIView *_dot;
  UIView *_halo; // the pulse, behind the dot
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
  self = [super initWithStyle:style reuseIdentifier:identifier];
  if (!self) return nil;
  [self showDisclosure:YES]; // the text runs to the end of the row
  self.disclosure.hidden = YES;
  self.selectionStyle = UITableViewCellSelectionStyleNone;
  self.mainLabel.text = @"Arctic Shift";
  _halo = [UIView new];
  _dot = [UIView new];
  for (UIView *view in @[ _halo, _dot ]) {
    view.layer.cornerRadius = 5;
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.rowIcon addSubview:view];
    [NSLayoutConstraint activateConstraints:@[
      [view.widthAnchor constraintEqualToConstant:10],
      [view.heightAnchor constraintEqualToConstant:10],
      [view.centerXAnchor constraintEqualToAnchor:self.rowIcon.centerXAnchor],
      [view.centerYAnchor constraintEqualToAnchor:self.rowIcon.centerYAnchor],
    ]];
  }
  self.isAccessibilityElement = YES;
  self.accessibilityLabel = self.mainLabel.text;
  self.accessibilityTraits = UIAccessibilityTraitStaticText;
  for (NSNotificationName name in @[ RFArchiveStatusDidChangeNotification, UIAccessibilityReduceMotionStatusDidChangeNotification ])
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(rfUpdate) name:name object:nil];
  [self rfUpdate];
  return self;
}
- (void)didMoveToWindow {
  [super didMoveToWindow];
  if (self.window) [self rfUpdate]; // iOS drops the animation while the row is off screen
}
- (void)rfUpdate {
  RFArchiveStatus status = RFArchiveCurrentStatus();
  BOOL answering = status == RFArchiveStatusAnswering;
  _dot.backgroundColor = answering                               ? UIColor.systemGreenColor
                         : status == RFArchiveStatusNotAnswering ? UIColor.systemRedColor
                                                                 : UIColor.systemGrayColor;
  _halo.backgroundColor = _dot.backgroundColor;
  self.detailLabel.text = answering                               ? @"Answering"
                          : status == RFArchiveStatusNotAnswering ? @"Not answering right now"
                                                                  : @"Nothing looked up yet";
  self.accessibilityValue = self.detailLabel.text;
  [_halo.layer removeAllAnimations];
  _halo.hidden = !answering || UIAccessibilityIsReduceMotionEnabled();
  if (_halo.hidden) return;
  CABasicAnimation *grow = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
  grow.fromValue = @1;
  grow.toValue = @2.4;
  CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
  fade.fromValue = @0.6;
  fade.toValue = @0;
  CAAnimationGroup *pulse = [CAAnimationGroup animation];
  pulse.animations = @[ grow, fade ];
  pulse.duration = 1.6;
  pulse.repeatCount = HUGE_VALF;
  pulse.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
  pulse.removedOnCompletion = NO; // or it stops for good when the app goes to the background
  [_halo.layer addAnimation:pulse forKey:@"pulse"];
}
@end

static UILabel *RFMainLabel(RFSettingsCell *cell) { return cell.mainLabel; }
static UILabel *RFDetailLabel(RFSettingsCell *cell) { return cell.detailLabel; }
static UISwitch *RFSwitch(RFSettingsCell *cell) { return cell.accessorySwitch; }

// Switchable only while the setting it requires is on, and that one is switchable too.
static BOOL RFRowEnabled(const RFToggleRow *row) {
  while (row && row->requires) {
    if (![NSUserDefaults.standardUserDefaults boolForKey:row->requires]) return NO;
    row = RFToggleRowForKey(row->requires);
    if (!row) return NO;
  }
  return YES;
}

static void RFSetToggleCellEnabled(RFSettingsCell *cell, const RFToggleRow *row) {
  BOOL enabled = RFRowEnabled(row);
  cell.contentView.alpha = enabled ? 1.0 : 0.4;
  cell.userInteractionEnabled = enabled;
  RFSwitch(cell).enabled = enabled;
}

// Reddit has no Wi-Fi icon, so draw one on its 20pt grid, with the same line weight and round ends.
static UIImage *RFWiFiIcon(void) {
  UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(20, 20)];
  return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
    CGPoint centre = CGPointMake(10, 15.8);
    for (NSNumber *radius in @[ @4.25, @8, @11.75 ]) {
      UIBezierPath *arc = [UIBezierPath bezierPathWithArcCenter:centre
                                                         radius:radius.doubleValue
                                                     startAngle:-M_PI * 7 / 9
                                                       endAngle:-M_PI * 2 / 9
                                                      clockwise:YES];
      arc.lineWidth = 1.8;
      arc.lineCapStyle = kCGLineCapRound;
      [arc stroke];
    }
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(centre.x - 1.5, centre.y - 1.5, 3, 3)] fill];
  }];
}

// The first of Reddit's icons that's found, else the SF Symbol, drawn in a 20pt square and tinted
// like Reddit's own settings icons. "rf/wifi" is RedditFilter's own.
static UIImage *RFIcon(NSString *iconNames, NSString *fallbackSymbol) {
  UIImage *icon = nil;
  for (NSString *name in [iconNames componentsSeparatedByString:@","])
    if ((icon = [name isEqualToString:@"rf/wifi"] ? RFWiFiIcon() : iconWithName(name))) break;
  if (!icon && fallbackSymbol) icon = [UIImage systemImageNamed:fallbackSymbol];
  if (!icon || icon.size.width <= 0 || icon.size.height <= 0) return nil;
  CGFloat side = 20.0;
  CGFloat scale = MIN(side / icon.size.width, side / icon.size.height);
  CGSize size = CGSizeMake(icon.size.width * scale, icon.size.height * scale);
  UIImage *template = [icon imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
  UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)];
  UIImage *boxed = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
    [template drawInRect:CGRectMake((side - size.width) / 2, (side - size.height) / 2, size.width, size.height)];
  }];
  // Drawing loses the template flag, so set it again: the cell tints it like its other icons.
  return [boxed imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

// Finding an icon the first time can be slow, so it never happens on the main thread: the row
// fills in its icon when it's ready. Its space is reserved, so nothing moves.
static void RFSetIcon(RFSettingsCell *cell, NSString *iconNames, NSString *fallbackSymbol) {
  static NSCache<NSString *, UIImage *> *cache;
  static dispatch_queue_t queue;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    cache = [NSCache new];
    queue = dispatch_queue_create("RedditFilter.icons", dispatch_queue_attr_make_with_qos_class(
                                                            DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
  });
  NSString *key = [NSString stringWithFormat:@"%@|%@", iconNames, fallbackSymbol];
  UIImage *cached = [cache objectForKey:key];
  cell.iconKey = key;
  cell.rowIcon.image = cached;
  if (cached || (!iconNames && !fallbackSymbol)) return;
  __weak RFSettingsCell *weakCell = cell;
  dispatch_async(queue, ^{
    UIImage *icon = [cache objectForKey:key] ?: RFIcon(iconNames, fallbackSymbol);
    if (!icon) return;
    [cache setObject:icon forKey:key];
    dispatch_async(dispatch_get_main_queue(), ^{
      RFSettingsCell *current = weakCell;
      if ([current.iconKey isEqualToString:key]) current.rowIcon.image = icon;
    });
  });
}

static UIFont *RFSectionFont(BOOL header) {
  return header ? [UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]]
                : [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
}

// At least `minimum`, and tall enough for the text at the current text size.
static CGFloat RFSectionHeight(UITableView *tableView, NSString *text, BOOL header, CGFloat minimum) {
  if (!text.length) return minimum;
  CGFloat width = MAX(tableView.bounds.size.width - 40.0, 100.0);
  CGRect bounds = [text boundingRectWithSize:CGSizeMake(width, CGFLOAT_MAX)
                                     options:NSStringDrawingUsesLineFragmentOrigin
                                  attributes:@{NSFontAttributeName : RFSectionFont(header)}
                                     context:nil];
  return MAX(minimum, ceil(bounds.size.height) + (header ? 10.0 : 20.0));
}

// Section header/footer: a themed label inset like Reddit's own settings.
static UIView *RFSectionView(UITableView *tableView, NSString *text, CGFloat height, BOOL header) {
  if (!text) return nil;

  CGFloat padding = 20.0;
  CGFloat width = tableView.bounds.size.width;
  UILabel *label = [UILabel new];
  label.font = RFSectionFont(header);
  label.adjustsFontForContentSizeCategory = YES;
  label.frame = CGRectMake(padding, 0, MAX(width - padding * 2, 0), height);
  label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  label.numberOfLines = 0;
  label.text = text;
  label.textColor = UIColor.secondaryLabelColor;
  RFApplyTheme(label, @selector(setTextColor:), @selector(metaTextColor));
  UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, height)];
  [container addSubview:label];
  return container;
}

#pragma mark - Sections

typedef NS_ENUM(NSInteger, RFSection) {
  RFSectionStats,
  RFSectionFilters,
  RFSectionCollapse,
  RFSectionSwipe,
  RFSectionRedgifs,
  RFSectionBackup,
  RFSectionAbout,
  RFSectionDebug,
  RFSectionAppearance, RFSectionRootFilters, RFSectionDisplay, RFSectionMore, RFSectionFeed,
  RFSectionExperimental, RFSectionRestoreOptions, RFSectionPrivacy, RFSectionHome, RFSectionPostSwipe,
  RFSectionSwipeHaptics, RFSectionFilterChecks, RFSectionAppChecks, RFSectionResetChecks, RFSectionArchive,
  RFSectionExperimentalPages, RFSectionMediaSwipe, RFSectionSideMenu, RFSectionRedgifsToday,
  RFSectionContributors,
};

// The IPA includes the Safari extension unless it was built without it.
static BOOL RFHasSafariExtension(void) {
  static BOOL hasExtension;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    NSURL *url = [NSBundle.mainBundle.builtInPlugInsURL URLByAppendingPathComponent:@"RedditFilterSafari.appex"];
    hasExtension = url && [NSFileManager.defaultManager fileExistsAtPath:url.path];
  });
  return hasExtension;
}

typedef NS_ENUM(NSInteger, RFPage) {
  RFPageRoot, RFPagePosts, RFPageAppearance, RFPageCollapse, RFPageRedgifs,
  RFPageBackup, RFPageDiagnostics, RFPageAbout, RFPageExperimental, RFPagePrivacy,
  RFPageFeedPosition, RFPageArchive, // under Experimental features
};
static char kRFPageKey, kRFSnapshotKey;
static RFPage RFCurrentPage(id settings) {
  return [objc_getAssociatedObject(settings, &kRFPageKey) integerValue];
}
static NSString *RFPageTitle(RFPage page) {
  return @[@"RedditFilter", @"Posts and ads", @"Appearance", @"Swipe gestures", @"RedGIFs",
           @"Backup", @"Diagnostics", @"About", @"Experimental features", @"Privacy", @"Feed position", @"Archive"][page];
}
static NSArray *RFDebugSnapshot(id settings) {
  return objc_getAssociatedObject(settings, &kRFSnapshotKey) ?: @[];
}
static void RFRefreshSnapshot(id settings) {
  objc_setAssociatedObject(settings, &kRFSnapshotKey,
      RFCurrentPage(settings) == RFPageDiagnostics && RFDiagnosticsEnabled() ? [[RFSchemaDebug shared] snapshot] : nil,
      OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
// Start on Following only means something where Home has the For You and Following tabs. Checked at most
// once a second: the table asks for its sections often.
static BOOL RFShowsHomeSection(void) {
  static BOOL shows;
  static CFAbsoluteTime checkedAt;
  CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
  if (now - checkedAt > 1) {
    shows = RFHomeHasFeedTabs();
    checkedAt = now;
  }
  return shows;
}
// Today's RedGIFs counts show under the RedGIFs switches while "Play RedGIFs directly" and "Count videos" are on.
static BOOL RFShowsRedgifsToday(void) {
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  return [defaults boolForKey:kRedditFilterRedgifsDirect] && [defaults boolForKey:kRedditFilterRedgifsStats];
}
// RedGIFs didn't answer this many times today: worth pointing out, rather than one slow lookup.
static const NSInteger kRFRedgifsFailureNote = 3;
static NSArray<NSNumber *> *RFSections(id settings) {
  switch (RFCurrentPage(settings)) {
    case RFPagePosts: return RFShowsHomeSection() ? @[@(RFSectionFilters), @(RFSectionHome)] : @[@(RFSectionFilters)];
    case RFPageExperimental: return @[@(RFSectionExperimentalPages)];
    case RFPageFeedPosition: return @[@(RFSectionFeed), @(RFSectionRestoreOptions)];
    case RFPageArchive: return @[@(RFSectionArchive)];
    case RFPageAppearance: return @[@(RFSectionAppearance), @(RFSectionSideMenu)];
    case RFPageCollapse:
      return @[@(RFSectionSwipe), @(RFSectionCollapse), @(RFSectionPostSwipe), @(RFSectionMediaSwipe),
               @(RFSectionSwipeHaptics)];
    case RFPageRedgifs: return RFShowsRedgifsToday() ? @[@(RFSectionRedgifs), @(RFSectionRedgifsToday)] : @[@(RFSectionRedgifs)];
    case RFPageBackup: return @[@(RFSectionBackup)];
    case RFPageDiagnostics:
      return RFDiagnosticsEnabled()
                 ? @[@(RFSectionDebug), @(RFSectionFilterChecks), @(RFSectionAppChecks), @(RFSectionResetChecks)]
                 : @[@(RFSectionDebug)];
    case RFPageAbout: return @[@(RFSectionAbout), @(RFSectionContributors)];
    case RFPagePrivacy: return @[@(RFSectionPrivacy)];
    case RFPageRoot:
      return @[@(RFSectionStats), @(RFSectionRootFilters), @(RFSectionDisplay), @(RFSectionExperimental), @(RFSectionMore)];
  }
  return @[];
}
// Toggle tags are indexes into the single table, independent of section positions.
static NSArray<NSNumber *> *RFTags(RFSection section) {
  switch (section) {
    case RFSectionFilters: return @[@(RFPromoted), @(RFRecommended), @(RFNSFW), @(RFVideos), @(RFExtraCards)];
    case RFSectionAppearance: { // then Article links
      NSArray *tags = @[@(RFAwards), @(RFScores), @(RFColoured), @(RFApollo), @(RFRefreshPill), @(RFGamesTab),
                        @(RFCommunitiesTab), @(RFBananaCounter), @(RFNotificationsPrompt), @(RFTranslations)];
      if (@available(iOS 26.0, *)) return [tags arrayByAddingObject:@(RFLiquidGlass)];
      return tags;
    }
    case RFSectionSwipe: return @[@(RFSwipe), @(RFLeft), @(RFRight), @(RFTap)];
    case RFSectionCollapse: return @[@(RFAutoMod), @(RFPinnedComments)];
    case RFSectionFeed: return @[@(RFKeepFeed), @(RFRestoreScreens)];
    case RFSectionRestoreOptions: return @[@(RFRestoreAfterSwipe)]; // then the Restore for row
    case RFSectionRedgifs: return @[@(RFDirect), @(RFSD), @(RFMobileSD), @(RFRedgifsCount)];
    case RFSectionPrivacy: return @[@(RFCleanShare), @(RFBlockTrackers)];
    case RFSectionHome: return @[@(RFStartFollowing), @(RFFollowingSort)];
    case RFSectionArchive: return @[@(RFArchiveRestore), @(RFArchiveAsk), @(RFArchiveProfiles)];
    case RFSectionPostSwipe: return @[@(RFSwipePosts)];
    case RFSectionSwipeHaptics: return @[@(RFHaptics)];
    case RFSectionMediaSwipe: return @[@(RFClassicCommentViewer)];
    case RFSectionSideMenu: return @[@(RFSideMenuRecent), @(RFSideMenuGames), @(RFSideMenuResources), @(RFSideMenuRedditPro)];
    default: return @[];
  }
}
static RFPage RFDestination(id settings, NSIndexPath *path) {
  // Experimental features is a short list of its own pages.
  if (RFCurrentPage(settings) == RFPageExperimental)
    return path.row == 0 ? RFPageFeedPosition : path.row == 1 ? RFPageArchive : RFPageRoot;
  if (RFCurrentPage(settings) != RFPageRoot) return RFPageRoot;
  RFSection section = [RFSections(settings)[path.section] integerValue];
  if (section == RFSectionRootFilters && path.row == 0) return RFPagePosts;
  if (section == RFSectionRootFilters && path.row == 2) return RFPagePrivacy;
  if (section == RFSectionDisplay) return [@[@(RFPageAppearance), @(RFPageCollapse), @(RFPageRedgifs)][path.row] integerValue];
  if (section == RFSectionExperimental) return RFPageExperimental;
  if (section == RFSectionMore) {
    NSInteger row = path.row - (RFHasSafariExtension() ? 1 : 0);
    if (row >= 0) return [@[@(RFPageBackup), @(RFPageDiagnostics), @(RFPageAbout)][row] integerValue];
  }
  return RFPageRoot;
}

static RFSection RFSectionAt(id settings, NSInteger section) {
  NSArray<NSNumber *> *sections = RFSections(settings);
  return section >= 0 && section < (NSInteger)sections.count ? sections[section].integerValue : RFSectionAbout;
}

static NSString *RFHeaderText(id settings, NSInteger section) {
  switch (RFSectionAt(settings, section)) {
    case RFSectionRootFilters: return @"FILTERS";
    case RFSectionDisplay: return @"DISPLAY";
    case RFSectionExperimental: return @"EXPERIMENTAL";
    case RFSectionMore: return @"MORE";
    case RFSectionSwipe: return @"COMMENTS";
    case RFSectionPostSwipe: return @"POSTS";
    case RFSectionMediaSwipe: return @"PICTURES AND VIDEOS";
    case RFSectionSideMenu: return @"SIDE MENU";
    case RFSectionRedgifsToday: return @"TODAY";
    case RFSectionFilterChecks: return @"FILTER CHECKS";
    case RFSectionAppChecks: return @"APP CHECKS";
    case RFSectionContributors: return @"CONTRIBUTORS";
    default: return nil;
  }
  return nil;
}

// A Diagnostics row: a plain UIKit cell (it has to keep working when Reddit's own classes change), with a
// check's status at its end and an arrow to its details, or an action in blue.
static UITableViewCell *RFDiagnosticCell(UITableView *tableView, NSString *title, NSString *detail, UIColor *detailColor,
                                         BOOL action) {
  UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"RFDiagnosticCell"]
                              ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                                        reuseIdentifier:@"RFDiagnosticCell"];
  UIListContentConfiguration *content =
      action ? UIListContentConfiguration.subtitleCellConfiguration : UIListContentConfiguration.valueCellConfiguration;
  content.text = title;
  content.textProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
  content.textProperties.color = action ? UIColor.systemBlueColor : UIColor.labelColor;
  content.secondaryText = detail;
  content.secondaryTextProperties.font =
      [UIFont preferredFontForTextStyle:action ? UIFontTextStyleFootnote : UIFontTextStyleSubheadline];
  content.secondaryTextProperties.color = detailColor ?: UIColor.secondaryLabelColor;
  content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(11, 20, 11, action ? 20 : 8);
  content.axesPreservingSuperviewLayoutMargins = UIAxisNeither;
  cell.contentConfiguration = content;
  // Otherwise a row over the home indicator or under the bar grows by the safe area, off centre.
  cell.contentView.insetsLayoutMarginsFromSafeArea = NO;
  cell.accessoryType = action ? UITableViewCellAccessoryNone : UITableViewCellAccessoryDisclosureIndicator;
  cell.accessibilityLabel = title;
  cell.accessibilityValue = detail ? RFDebugSpokenStatus(detail) : nil;
  cell.accessibilityTraits = UIAccessibilityTraitButton;
  cell.backgroundColor = UIColor.systemBackgroundColor;
  RFApplyTheme(cell, @selector(setBackgroundColor:), @selector(bodyColor));
  return cell;
}

// A row with a count at its end, which does nothing when tapped (the RedGIFs page's TODAY section).
static UITableViewCell *RFCountCell(UITableView *tableView, NSString *title, NSInteger count, UIColor *countColor) {
  UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"RFCountCell"]
                              ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                                        reuseIdentifier:@"RFCountCell"];
  UIListContentConfiguration *content = UIListContentConfiguration.valueCellConfiguration;
  content.text = title;
  content.textProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
  content.textProperties.color = UIColor.labelColor;
  content.secondaryText = [NSNumberFormatter localizedStringFromNumber:@(count) numberStyle:NSNumberFormatterDecimalStyle];
  content.secondaryTextProperties.font = [UIFont monospacedDigitSystemFontOfSize:[UIFont preferredFontForTextStyle:UIFontTextStyleBody].pointSize
                                                                         weight:countColor ? UIFontWeightSemibold : UIFontWeightRegular];
  content.secondaryTextProperties.color = countColor ?: UIColor.labelColor;
  content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(11, 20, 11, 20);
  content.axesPreservingSuperviewLayoutMargins = UIAxisNeither;
  cell.contentConfiguration = content;
  cell.contentView.insetsLayoutMarginsFromSafeArea = NO;
  cell.selectionStyle = UITableViewCellSelectionStyleNone;
  cell.accessoryType = UITableViewCellAccessoryNone;
  cell.accessibilityLabel = title;
  cell.accessibilityValue = content.secondaryText;
  cell.accessibilityTraits = UIAccessibilityTraitStaticText;
  cell.backgroundColor = UIColor.systemBackgroundColor;
  RFApplyTheme(cell, @selector(setBackgroundColor:), @selector(bodyColor));
  return cell;
}

// The checks listed in a section: the snapshot's, then Last closed (no record) at the end of App checks.
static NSArray<NSDictionary *> *RFSectionChecks(id settings, RFSection section) {
  return RFDebugChecks(RFDebugSnapshot(settings), section == RFSectionAppChecks);
}

// Notes under a section. What each switch does is behind its ⓘ button instead.
static NSString *RFFooterText(id settings, NSInteger section) {
  switch (RFSectionAt(settings, section)) {
    case RFSectionFilters: return @"Turn off what you want to hide.";
    case RFSectionSideMenu: return @"Sections of the menu behind the sidebar button on Home. Restart Reddit after changing them.";
    case RFSectionRedgifsToday:
      return RFRedgifsToday().failed >= kRFRedgifsFailureNote
                 ? @"RedGIFs didn't answer in time, so Reddit's silent copy played. RedGIFs may be down or blocked on "
                   @"this network."
                 : @"Videos with sound show a sound button instead of the GIF label.";
    case RFSectionExperimentalPages: return @"These are new, so they're off by default. They can stop working when Reddit changes.";
    case RFSectionBackup: return @"Backups hold no account details.";
    case RFSectionResetChecks:
      return @"Use Reddit for a minute, then share the report. Nothing leaves your device unless you copy or share "
             @"it. Results are cleared when Reddit closes or you turn off \"Diagnostics\".";
    case RFSectionContributors: return @"Based on original work by level3tjg and NicholasBly.";
    default: return nil;
  }
}

// The switch tag of the row at this position, or -1 for rows without a switch.
static NSInteger RFToggleTagAt(id settings, NSIndexPath *indexPath) {
  RFSection section = RFSectionAt(settings, indexPath.section);
  if (section == RFSectionAbout) return indexPath.row == kAboutUpdateRow ? RFUpdates : -1;
  if (section == RFSectionDebug) return indexPath.row == 0 ? RFDiagnostics : -1;
  NSArray *tags = RFTags(section);
  return indexPath.row < (NSInteger)tags.count ? [tags[indexPath.row] integerValue] : -1;
}

#pragma mark - About section

typedef struct {
  __unsafe_unretained NSString *title;
  __unsafe_unretained NSString *subtitle; // nil = show the version
  __unsafe_unretained NSString *link;     // opened when the row is tapped
  __unsafe_unretained NSString *icons;    // Reddit icons, as in RFToggleRow
  __unsafe_unretained NSString *symbol;   // SF Symbol if none of them is found
} RFAboutRow;

static const RFAboutRow kAboutRows[] = {
    {@"RedditFilter", nil, @"https://github.com/and101/RedditFilter/releases", @"rpl3/filter",
     @"line.3.horizontal.decrease.circle"},
    {@"and101", @"Developer", @"https://github.com/and101", @"rpl3/user,rpl3/profile", @"person.crop.circle"},
};
static const NSInteger kAboutRowCount = sizeof(kAboutRows) / sizeof(kAboutRows[0]);

// People whose work is in RedditFilter, in alphabetical order. Keep in step with Credits in the README.
// Each name is a GitHub username, and its row opens that profile.
static NSString *const kContributors[] = {@"dukevin", @"kaiffeetasse", @"Vinceundco"};
static const NSInteger kContributorCount = sizeof(kContributors) / sizeof(kContributors[0]);

static NSInteger RFAboutLinkIndex(NSInteger row) {
  return row < kAboutUpdateRow ? row : row == kAboutUpdateRow ? -1 : row - 1;
}

static NSString *RFVersionText(void) {
  NSString *text = [@"Version " @RF_VERSION stringByAppendingString:REDDITFILTER_DEBUG ? @" (debug build)" : @""];
  NSString *update = RFAvailableUpdate();
  return update ? [text stringByAppendingFormat:@" \u00b7 Update available: %@", update] : text;
}

static NSString *const kLinkCellID = @"RFLinkCellID";
static NSString *const kArchiveStatusCellID = @"RFArchiveStatusCellID";

// Article links: one choice, saved as the two switches it stands for. Safari hides the panel too, so an
// article that still opens in Reddit's viewer (Safari couldn't take it) is full page as well.
typedef NS_ENUM(NSInteger, RFArticleChoice) { RFArticleReddit, RFArticleFullPage, RFArticleSafari };
static NSString *RFArticleChoiceName(RFArticleChoice choice) {
  return @[ @"Reddit's viewer", @"Reddit's viewer, full page", @"Safari" ][choice];
}
static RFArticleChoice RFCurrentArticleChoice(void) {
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  if ([defaults boolForKey:kRedditFilterSafariLinks]) return RFArticleSafari;
  return [defaults boolForKey:kRedditFilterHideLinkPanel] ? RFArticleFullPage : RFArticleReddit;
}
static void RFSetArticleChoice(RFArticleChoice choice) {
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  [defaults setBool:choice == RFArticleSafari forKey:kRedditFilterSafariLinks];
  [defaults setBool:choice != RFArticleReddit forKey:kRedditFilterHideLinkPanel];
  RFReloadPreferences();
}

// The Restore for choices (hours, 0 = no limit) and their names.
static NSArray<NSNumber *> *RFRestoreTimes(void) { return @[ @12, @24, @0 ]; }
static NSString *RFRestoreTimeName(NSInteger hours) {
  return hours > 0 ? [NSString stringWithFormat:@"%ld hours", (long)hours] : @"No limit";
}

// A choice row: the title on the left, the current value with a pop-up menu of the choices on the right.
static UITableViewCell *RFChoiceCell(UITableView *tableView, NSString *title, NSString *icons, NSString *symbol,
                                     NSArray<NSString *> *names, NSInteger current, void (^choose)(NSInteger)) {
  RFSettingsCell *cell = [tableView dequeueReusableCellWithIdentifier:kLinkCellID];
  cell.accessibilityLabel = title;
  RFMainLabel(cell).text = title;
  RFDetailLabel(cell).text = nil;
  RFSetIcon(cell, icons, symbol);
  NSMutableArray<UIAction *> *actions = [NSMutableArray array];
  __weak UITableView *weakTable = tableView;
  [names enumerateObjectsUsingBlock:^(NSString *name, NSUInteger index, BOOL *stop) {
    UIAction *action = [UIAction actionWithTitle:name image:nil identifier:nil handler:^(UIAction *chosen) {
      choose((NSInteger)index);
      [weakTable reloadData];
    }];
    action.state = (NSInteger)index == current ? UIMenuElementStateOn : UIMenuElementStateOff;
    [actions addObject:action];
  }];
  UIMenu *menu = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsSingleSelection children:actions];
  [cell showMenu:menu value:(current >= 0 && current < (NSInteger)names.count) ? names[current] : @""];
  return cell;
}

static UITableViewCell *RFArticleLinksCell(UITableView *tableView) {
  NSArray *names = @[ RFArticleChoiceName(RFArticleReddit), RFArticleChoiceName(RFArticleFullPage),
                      RFArticleChoiceName(RFArticleSafari) ];
  RFSettingsCell *cell = (RFSettingsCell *)RFChoiceCell(tableView, @"Article links", @"rpl3/link,icon_link", @"link", names,
                                                        RFCurrentArticleChoice(),
                                                        ^(NSInteger index) { RFSetArticleChoice((RFArticleChoice)index); });
  [cell setInfo:@"\"Safari\" opens articles in an in-app sheet that uses your Safari content blockers."];
  return cell;
}

static UITableViewCell *RFRestoreForCell(UITableView *tableView) {
  NSArray<NSNumber *> *times = RFRestoreTimes();
  NSInteger current = [times indexOfObject:@([NSUserDefaults.standardUserDefaults integerForKey:kRedditFilterRestoreHours])];
  NSMutableArray *names = [NSMutableArray array];
  for (NSNumber *hours in times) [names addObject:RFRestoreTimeName(hours.integerValue)];
  RFSettingsCell *cell = (RFSettingsCell *)RFChoiceCell(
      tableView, @"Restore for", @"rpl3/clock,rpl3/history,icon_clock", @"clock", names, current == NSNotFound ? -1 : current,
      ^(NSInteger index) {
        [NSUserDefaults.standardUserDefaults setInteger:times[index].integerValue forKey:kRedditFilterRestoreHours];
        RFReloadPreferences();
      });
  [cell setInfo:@"How long your place is kept after you leave Reddit."];
  return cell;
}

// A row that opens something when tapped. It's the same cell as the switch rows, with the switch
// swapped for a disclosure arrow, so the icons and text line up with them.
static UITableViewCell *RFLinkCell(UITableView *tableView, NSString *title, NSString *subtitle, NSString *icons,
                                   NSString *symbol) {
  RFSettingsCell *cell = [tableView dequeueReusableCellWithIdentifier:RFCurrentPage((id)tableView.dataSource) == RFPageRoot ? kRootCellID : kLinkCellID];
  cell.accessibilityLabel = title;
  RFMainLabel(cell).text = title;
  RFDetailLabel(cell).text = subtitle;
  RFSetIcon(cell, icons, symbol);
  [cell showDisclosure:YES];
  return cell;
}

static UITableViewCell *RFAboutCell(UITableView *tableView, NSInteger index) {
  if (index < 0 || index >= kAboutRowCount) return RFLinkCell(tableView, nil, nil, nil, nil);
  const RFAboutRow *row = &kAboutRows[index];
  return RFLinkCell(tableView, row->title, row->subtitle ?: RFVersionText(), row->icons, row->symbol);
}

static UITableViewCell *RFContributorCell(UITableView *tableView, NSInteger index) {
  return RFLinkCell(tableView, kContributors[index], nil, @"rpl3/user,rpl3/profile", @"person.crop.circle");
}

static UITableViewCell *RFKeywordsCell(UITableView *tableView) {
  NSUInteger count = RFSavedKeywords().count;
  NSString *subtitle = count == 0   ? @"Hide posts by word, website or flair"
                       : count == 1 ? @"1 keyword"
                                    : [NSString stringWithFormat:@"%lu keywords", (unsigned long)count];
  return RFLinkCell(tableView, @"Keywords", subtitle, @"rpl3/search", @"text.magnifyingglass");
}

static UITableViewCell *RFStatsCell(UITableView *tableView) {
  NSDictionary *stats = RFStatsSnapshot();
  NSNumber *total = @(RFStatsHiddenTotal(stats[kRFStatsCounts]));
  NSNumber *today = stats[kRFStatsDays][RFStatsDayKey([NSDate date])] ?: @0;
  NSString *title = total.unsignedLongLongValue == 0
                        ? @"Nothing hidden yet"
                        : [NSString stringWithFormat:@"%@ hidden", RFStatsFormattedCount(total.unsignedLongLongValue)];
  NSString *subtitle = [NSString stringWithFormat:@"%@ \u00b7 %@ today", RFStatsSinceText(stats[kRFStatsSince]),
                                                  RFStatsFormattedCount(today.unsignedLongLongValue)];
  UITableViewCell *cell = RFLinkCell(tableView, title, subtitle, nil, @"chart.bar"); // Reddit has no such icon
  cell.accessibilityHint = @"Shows what each filter has hidden";
  return cell;
}

// Opens the Swipe gestures page, and says which swipes are on.
static UITableViewCell *RFSwipeCell(UITableView *tableView) {
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  BOOL comments = [defaults boolForKey:kRedditFilterSwipeToCollapse], posts = [defaults boolForKey:kRedditFilterSwipePosts];
  NSMutableArray<NSString *> *on = [NSMutableArray array];
  if (posts) [on addObject:@"Posts"];
  if (comments) [on addObject:on.count ? @"comments" : @"Comments"];
  if ([defaults boolForKey:kRedditFilterClassicCommentViewer]) [on addObject:on.count ? @"media" : @"Media"];
  NSString *subtitle = on.count == 3   ? @"Posts, comments and media"
                       : on.count == 2 ? [on componentsJoinedByString:@" and "]
                       : on.count == 1 ? on[0]
                                       : @"Off"; // AutoMod on this page can still be on
  return RFLinkCell(tableView, @"Swipe gestures", subtitle, @"rpl3/swipeLeft,rpl3/comment,icon_comment", nil);
}

static UITableViewCell *RFSafariCell(UITableView *tableView) {
  return RFLinkCell(tableView, @"Open Reddit links here", @"Set up the Safari extension",
                    @"rpl3/link,icon_link", @"safari");
}

// How to turn on the extension. The app can't turn it on or check whether it's on.
static void RFShowSafariSetup(UIViewController *controller) {
  UIAlertController *alert = [UIAlertController
      alertControllerWithTitle:@"Open Reddit links here"
                       message:@"Reddit links you open in Safari can open in this app instead.\n\n"
                               @"1. Open Settings > Apps > Safari > Extensions.\n"
                               @"2. Tap RedditFilter and turn on \"Allow Extension\".\n"
                               @"3. Under Permissions, set the Reddit websites to \"Allow\".\n\n"
                               @"Safari asks before opening each link. Cancel once to stay on the page, "
                               @"or twice to stay on the web until you close that tab."
                preferredStyle:UIAlertControllerStyleAlert];
  [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
  alert.overrideUserInterfaceStyle = RFRedditStyle(controller.view);
  [controller presentViewController:alert animated:YES completion:nil];
}

// Swiping needs a side, so turning off the only one on moves it to the other.
static void RFKeepOneSwipeSide(UITableView *tableView, NSString *changedKey, BOOL on) {
  NSString *other = [changedKey isEqualToString:kRedditFilterSwipeLeftToCollapse]    ? kRedditFilterSwipeRightToCollapse
                    : [changedKey isEqualToString:kRedditFilterSwipeRightToCollapse] ? kRedditFilterSwipeLeftToCollapse
                                                                                     : nil;
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  if (!other || on || [defaults boolForKey:other]) return;
  [defaults setBool:YES forKey:other];
  for (UITableViewCell *cell in tableView.visibleCells)
    if ([cell.accessibilityLabel isEqualToString:RFToggleRowForKey(other)->title])
      [RFSwitch((RFSettingsCell *)cell) setOn:YES animated:YES];
}

// What the ⓘ button next to a switch explains, or nil when its subtitle says it all.
static NSString *RFInfoText(NSInteger tag) {
  switch (tag) {
    case RFGamesTab:
      return @"Reddit adds a Games tab to the tab bar for some accounts. Turn this off to hide it. Restart Reddit "
             @"after changing it.";
    case RFCommunitiesTab:
      return @"Reddit adds a Communities tab to the tab bar for some accounts. Turn this off to hide it. Your "
             @"communities are still in the menu at the top left of Home. Restart Reddit after changing it.";
    case RFBananaCounter:
      return @"Reddit's \"Banana Counter\" shows how many posts you've viewed on the Lock Screen and in the "
             @"Dynamic Island. Turn this off to stop it. This also turns it off in Reddit's own settings, and one "
             @"already showing goes the next time you leave Reddit.";
    case RFNotificationsPrompt:
      return @"Reddit asks you to turn on notifications when you open it, and after things like commenting. Turn this "
             @"off to stop it asking. You can still turn notifications on in Reddit's settings.";
    case RFTranslations:
      return @"Reddit can show posts and comments machine-translated into your app language. Turn this off to "
             @"always see them as they were written. Posts already loaded stay as they are until you refresh.";
    case RFLiquidGlass:
      return @"\"Liquid Glass\" is the see-through design Apple added in iOS 26. Turn this off for the flat bars and "
             @"buttons Reddit has on iOS 18. Pop-up menus stay as they are. Restart Reddit after changing it.";
    case RFStartFollowing:
      return @"Reddit opens Home on the tab you last used. This opens it on Following every time.";
    case RFFollowingSort:
      return @"Adds a sort menu to the Following tab: Best, New, Hot, or Top and Controversial over a time range. "
             @"Restart Reddit after changing it.";
    case RFSwipe:
      return @"Swipe a comment to collapse it, or swipe further to collapse the whole thread. Swiping a collapsed "
             @"comment or the post itself still changes post or goes back. With this off, a tap collapses comments "
             @"as usual. A tap always reopens a collapsed comment.\n\nTurn on \"Swipe left\" and \"Swipe right\" "
             @"to collapse either way.";
    case RFSwipePosts:
      return @"In feeds, swipe a post left to upvote or further left to downvote. Swipe right to save. Repeat the "
             @"same swipe to undo it. Profiles keep Reddit's own swipes.";
    case RFHaptics: return @"For swipes on both posts and comments.";
    case RFClassicCommentViewer: {
      NSString *info = @"In full screen, the classic viewer opens the comments when you swipe up, and the next post "
                       @"when you swipe sideways. Reddit is testing a vertical feed instead, where swiping up shows "
                       @"the next post. If Reddit moves your account to it, this keeps the classic viewer.";
      if (![NSUserDefaults.standardUserDefaults boolForKey:kRedditFilterClassicCommentViewer] && RFAccountsHaveClassicViewer())
        info = [info stringByAppendingString:@"\n\nYour account has the classic viewer now, so you won't see a "
                                             @"change unless Reddit moves you."];
      return [info stringByAppendingString:@"\n\nClose and reopen Reddit after changing this."];
    }
    case RFKeepFeed:
      return @"Reddit jumps back to the top of Home after 10 minutes away. This keeps your place in your Home "
             @"feeds, even after Reddit closes. Pull down to refresh.";
    case RFRestoreScreens:
      return @"Reopens the communities, posts and other screens you had open. Popular and Latest in the side menu "
             @"keep their place only when they're reopened. Reopened posts start at the top, with a button back to "
             @"where you were.";
    case RFDirect:
      return @"Plays RedGIFs' own videos with sound, connecting your device to RedGIFs directly. If RedGIFs can't "
             @"be reached, Reddit's silent version plays.";
    case RFRedgifsCount:
      return @"Counts today's RedGIFs videos: how many were swapped to RedGIFs' own file, how many have no sound "
             @"there, and how many RedGIFs didn't answer in time for. Videos count as pages load, so ones you "
             @"scroll past count too. The counts stay on your device and are cleared when you turn this off.";
    case RFSD:
      return @"HD plays when a video has no SD version, and videos already loaded keep their quality if your "
             @"network changes.";
    case RFDiagnostics:
      return @"If posts or ads come back, turn this on, use Reddit for a minute, then share the report.";
    case RFArchiveRestore:
      return @"Sends Arctic Shift, a public archive of Reddit, the IDs of removed or deleted posts and comments as "
             @"they load, and the community of a deleted post. It shows the text if the archive saved it. Removed "
             @"comments it doesn't have say \"Not in the archive\".";
    case RFArchiveAsk:
      return @"Posts with something removed get a \"Show removed\" button. Nothing about a post is sent to Arctic "
             @"Shift until you tap it, and it only counts for that post until you leave it. Comments opened from "
             @"the full-screen viewer don't have the button, so open the post itself there.";
    case RFArchiveProfiles:
      return @"Shows archived posts and comments on hidden profiles and restores deleted ones on other profiles. "
             @"It sends Arctic Shift the usernames of the profiles you open, and the IDs of the posts their comments "
             @"are on.";
    case RFCleanShare:
      return @"Reddit's share links (…/s/…) are tied to your account, so Reddit can link everyone who opens one "
             @"back to you. This shares the plain link instead.";
    case RFBlockTrackers:
      return @"Stops known analytics, crash report and ad trackers. Reddit's own usage data is still sent. Logging "
             @"in and feeds aren't affected.";
    default: return nil;
  }
}

static void RFConfigureToggleCell(RFSettingsCell *cell, NSInteger tag, id target) {
  const RFToggleRow *row = RFToggleRowForTag(tag);
  cell.accessibilityLabel = row->title;
  RFMainLabel(cell).text = row->title;
  RFDetailLabel(cell).text = row->subtitle;
  RFSetIcon(cell, row->icons, tag == RFDiagnostics ? @"ladybug" : tag == RFTranslations ? @"character.bubble" : nil);
  RFSetToggleCellEnabled(cell, row);
  BOOL updateRow = tag == RFUpdates;
  if (updateRow && RFCheckingForUpdate(target)) RFDetailLabel(cell).text = @"Checking\u2026";
  cell.selectionStyle = updateRow ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
  cell.accessibilityHint = updateRow ? @"Checks for an update now" : nil;

  UISwitch *toggle = RFSwitch(cell);
  BOOL saved = [NSUserDefaults.standardUserDefaults boolForKey:row->key];
  toggle.on = row->switchOnMeansShow ? !saved : saved;
  toggle.tag = tag;
  toggle.accessibilityLabel = row->title;
  toggle.accessibilityHint = row->subtitle;
  [cell setInfo:RFInfoText(tag)];
  // Only remove our own action (cells get reused), never Reddit's.
  [toggle removeTarget:target action:NULL forControlEvents:UIControlEventAllEvents];
  [toggle addTarget:target action:@selector(rfToggleChanged:) forControlEvents:UIControlEventValueChanged];

}

UITableViewCell *RFKeywordSettingsCell(UITableView *table, NSInteger index, id target) {
  RFSettingsCell *cell = [table dequeueReusableCellWithIdentifier:@"RFKeywordToggle"];
  if (!cell) cell = [[RFSettingsCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"RFKeywordToggle"];
  RFConfigureToggleCell(cell, index == 0 ? RFKeywordComments : RFKeywordReplies, target);
  return cell;
}
void RFKeywordSettingsChanged(UISwitch *sender, UITableView *table) {
  const RFToggleRow *row = RFToggleRowForTag(sender.tag);
  if (!row || (sender.tag != RFKeywordComments && sender.tag != RFKeywordReplies)) return;
  [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:row->key];
  RFReloadPreferences();
  for (UITableViewCell *cell in table.visibleCells)
    if ([cell isKindOfClass:RFSettingsCell.class])
      RFSetToggleCellEnabled((RFSettingsCell *)cell, RFToggleRowForTag(RFSwitch((RFSettingsCell *)cell).tag));
}

// Declarations for the Debug section's helpers so the call sites below are typed.
// (The implementations are added to the class at runtime by Logos below.)
@interface FeedFilterSettingsViewController (RFSchemaDebug)
- (void)rfResetChecks;
- (void)rfShareReportFrom:(UIView *)source;
@end

// Declarations for the Backup section's helpers so the call sites below are typed.
// (The implementations are added to the class at runtime by Logos below.)
@interface FeedFilterSettingsViewController (RFBackupUI)
- (void)rfExportSettings;
- (void)rfImportSettings;
- (void)rfImportBackupAtURL:(NSURL *)url;
@end

// Keeps the picker's delegate alive for as long as the picker is on screen.
static char kRFBackupPickerKey;

static void RFShowRestartAlert(UIViewController *controller, NSString *message) {
  UIAlertController *alert =
      [UIAlertController alertControllerWithTitle:@"Restart Reddit"
                                          message:message
                                   preferredStyle:UIAlertControllerStyleAlert];
  [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
  alert.overrideUserInterfaceStyle = RFRedditStyle(controller.view);
  [controller presentViewController:alert animated:YES completion:nil];
}

// The picker may still be on screen, or being dismissed, when its delegate callback runs, and
// UIKit drops a presentation made then. Wait until nothing is being presented or animated.
static void RFPresentWhenFree(UIViewController *controller, UIViewController *alert, NSInteger tries) {
  BOOL busy = controller.presentedViewController != nil || controller.transitionCoordinator != nil;
  if (busy && tries > 0) {
    __weak UIViewController *weakController = controller;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
      if (weakController) RFPresentWhenFree(weakController, alert, tries - 1);
    });
    return;
  }
  alert.overrideUserInterfaceStyle = RFRedditStyle(controller.view);
  [controller presentViewController:alert animated:YES completion:nil];
}

static void RFShowBackupAlert(UIViewController *controller, NSString *title, NSString *message) {
  UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                 message:message
                                                          preferredStyle:UIAlertControllerStyleAlert];
  [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
  RFPresentWhenFree(controller, alert, 30);
}

// "a", "a and b", "a, b and c".
static NSString *RFBackupList(NSArray<NSString *> *items) {
  if (items.count < 2) return items.firstObject ?: @"";
  NSString *start = [[items subarrayWithRange:NSMakeRange(0, items.count - 1)] componentsJoinedByString:@", "];
  return [NSString stringWithFormat:@"%@ and %@", start, items.lastObject];
}

static NSString *RFBackupReplacedList(RFBackupSummary *summary);

static NSString *RFBackupSummaryMessage(RFBackupSummary *summary) {
  NSString *date = summary.exportedAt ? [NSDateFormatter localizedStringFromDate:summary.exportedAt
                                                                      dateStyle:NSDateFormatterMediumStyle
                                                                      timeStyle:NSDateFormatterShortStyle]
                                      : @"an unknown date";
  NSString *settings = [NSString stringWithFormat:@"%lu setting%@", (unsigned long)summary.settingCount,
                                                  summary.settingCount == 1 ? @"" : @"s"];
  NSString *keywords = [NSString stringWithFormat:@"%lu keyword%@", (unsigned long)summary.keywordCount,
                                                  summary.keywordCount == 1 ? @"" : @"s"];
  NSString *hidden = [NSString stringWithFormat:@"%@ hidden item%@", RFStatsFormattedCount(summary.totalHidden),
                                                summary.totalHidden == 1 ? @"" : @"s"];
  // Only what the file has: anything it leaves out stays as it is.
  NSMutableArray *held = [NSMutableArray array];
  if (summary.settingCount) [held addObject:settings];
  if (summary.hasKeywords) [held addObject:keywords];
  if (summary.hasStats) [held addObject:hidden];
  NSMutableString *message = [NSMutableString stringWithFormat:@"Backup from %@.", date];
  if (held.count) [message appendFormat:@"\n\n%@.", RFBackupList(held)];
  // The settings in it change and the rest stay as they are; keywords and stats are replaced whole.
  NSMutableArray *whole = [NSMutableArray array];
  if (summary.hasKeywords) [whole addObject:@"keywords"];
  if (summary.hasStats) [whole addObject:@"stats"];
  if (summary.settingCount) [message appendString:@"\n\nOnly the settings in it change."];
  if (whole.count) [message appendFormat:@"%@It replaces your current %@.", summary.settingCount ? @" " : @"\n\n", RFBackupList(whole)];
  // Switches that contact another service, on after this backup when they're off now ("Profiles too" only
  // counts with "Show removed").
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  BOOL (^before)(NSString *) = ^BOOL(NSString *key) { return [defaults boolForKey:key]; };
  BOOL (^after)(NSString *) = ^BOOL(NSString *key) {
    return summary.settings[key] ? summary.settings[key].boolValue : [defaults boolForKey:key];
  };
  NSMutableArray *turnedOn = [NSMutableArray array];
  if (after(kRedditFilterArchiveRestore) && !before(kRedditFilterArchiveRestore))
    [turnedOn addObject:@"\"Show removed\" (sends Arctic Shift the IDs of removed posts and comments)"];
  if (after(kRedditFilterArchiveRestore) && after(kRedditFilterArchiveProfiles) &&
      !(before(kRedditFilterArchiveRestore) && before(kRedditFilterArchiveProfiles)))
    [turnedOn addObject:@"\"Profiles too\" (sends Arctic Shift the usernames of profiles you open)"];
  if (after(kRedditFilterRedgifsDirect) && !before(kRedditFilterRedgifsDirect))
    [turnedOn addObject:@"\"Play RedGIFs directly\" (sends RedGIFs the IDs of videos as they load)"];
  if (after(kRedditFilterCheckUpdates) && !before(kRedditFilterCheckUpdates))
    [turnedOn addObject:@"\"Check for updates\" (asks GitHub for the latest release)"];
  if (turnedOn.count)
    [message appendFormat:@"\n\nIt turns on %@.", RFBackupList(turnedOn)];
  return message;
}

// What a backup replaces, for after it's imported: "settings, keywords and stats".
static NSString *RFBackupReplacedList(RFBackupSummary *summary) {
  NSMutableArray *replaced = [NSMutableArray array];
  if (summary.settingCount) [replaced addObject:@"settings"];
  if (summary.hasKeywords) [replaced addObject:@"keywords"];
  if (summary.hasStats) [replaced addObject:@"stats"];
  return RFBackupList(replaced);
}

// The table's top inset that matches the current Settings header: 20 pt below the navigation bar.
// -1 when there's no bar to line up with.
static CGFloat RFSettingsTopInset(UIViewController *settings) {
  UINavigationController *navigation = settings.navigationController;
  UINavigationBar *bar = navigation.navigationBar;
  if (!settings.isViewLoaded || !bar || bar.hidden) return -1;
  // Going back to this page, its view isn't in the sheet yet: it'd be measured from the top of the screen.
  UIView *view = [settings.view isDescendantOfView:navigation.view] ? settings.view : navigation.view;
  return CGRectGetMaxY([bar convertRect:bar.bounds toView:view]) + 20.0;
}

// BaseTableViewController sizes the table to the whole window on every layout, not to this sheet. Where they
// differ in width (the iPhone Duo's closed screen, landscape), putting it back afterwards changes the width
// twice a layout, and each change drops the measured row heights: scrolling back up then fights the estimates.
// So this one table only takes its sheet's size: it becomes a subclass of its own class.
static Class gTableClass;
static void RFTableSetFrame(UITableView *self, SEL _cmd, CGRect frame) {
  UIView *page = self.superview;
  if ([page.nextResponder isKindOfClass:objc_getClass("FeedFilterSettingsViewController")]) frame = page.bounds;
  struct objc_super superclass = {self, class_getSuperclass(gTableClass)};
  ((void (*)(struct objc_super *, SEL, CGRect))objc_msgSendSuper)(&superclass, _cmd, frame);
}

static void RFKeepTableInSheet(UITableView *table) {
  Class original = object_getClass(table);
  if (!gTableClass) {
    gTableClass = objc_allocateClassPair(original, "RFSettingsTableView", 0);
    if (!gTableClass) return;
    Method setFrame = class_getInstanceMethod(original, @selector(setFrame:));
    class_addMethod(gTableClass, @selector(setFrame:), (IMP)RFTableSetFrame, method_getTypeEncoding(setFrame));
    objc_registerClassPair(gTableClass);
  }
  if (class_getSuperclass(gTableClass) == original) object_setClass(table, gTableClass);
}

%subclass FeedFilterSettingsViewController : BaseTableViewController

- (void)viewDidLoad {
  %orig;
  self.title = RFPageTitle(RFCurrentPage(self));
  if (RFCurrentPage(self) == RFPageRedgifs)
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(rfRedgifsTodayChanged)
                                               name:RFRedgifsTodayDidChangeNotification
                                             object:nil];
  Class toggleCellClass = RFSettingsCell.class;
  RFKeepTableInSheet(self.tableView);
  [self.tableView registerClass:toggleCellClass forCellReuseIdentifier:kToggleCellID];
  [self.tableView registerClass:toggleCellClass forCellReuseIdentifier:kLinkCellID];
  [self.tableView registerClass:toggleCellClass forCellReuseIdentifier:kRootCellID];
  [self.tableView registerClass:RFArchiveStatusCell.class forCellReuseIdentifier:kArchiveStatusCellID];
  self.tableView.estimatedRowHeight = 63.0;
  self.tableView.rowHeight = UITableViewAutomaticDimension;
  self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
  self.tableView.sectionHeaderTopPadding = 0;
  // Header and footer heights follow the text size, so recalculate them when it changes.
  if (@available(iOS 17.0, *))
    [self registerForTraitChanges:@[ UITraitPreferredContentSizeCategory.class ]
                      withHandler:^(UIViewController *controller, UITraitCollection *previous) {
                        [((UITableViewController *)controller).tableView reloadData];
                      }];
  self.tableView.backgroundColor = UIColor.systemBackgroundColor;
  RFApplyTheme(self.tableView, @selector(setBackgroundColor:), @selector(bodyColor));
  // Grouped tables otherwise add a separate empty area above the first header.
  self.tableView.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, 0.01)];
}

// BaseTableViewController sets the table's insets from this on every layout, with legacy top spacing.
// Ask for the current Settings header inset instead, so its layout and ours agree.
- (UIEdgeInsets)preferredContentInset {
  UIEdgeInsets inset = %orig;
  CGFloat top = RFSettingsTopInset(self);
  if (top >= 0) inset.top = top;
  return inset;
}

- (void)viewDidLayoutSubviews {
  %orig;
  // In case BaseTableViewController stops using preferredContentInset. On the iPhone Duo's closed
  // screen it lays out on almost every frame while scrolling, so this must never move the list then.
  UITableView *table = self.tableView;
  // In case the table isn't the one kept to this sheet's size (RFKeepTableInSheet): rows would stick out
  // past the left side of a sheet that doesn't start at the window's edge.
  if (table.superview == self.view && !CGRectEqualToRect(table.frame, self.view.bounds)) table.frame = self.view.bounds;
  CGFloat top = RFSettingsTopInset(self);
  if (top < 0) return;
  UIEdgeInsets inset = table.contentInset;
  if (fabs(inset.top - top) < 0.5) return;
  // At the top for either inset: right where the old one starts (the page has just loaded), or at or above
  // where ours starts. Not anywhere between, which is where the list is while it's being scrolled.
  CGFloat systemTop = table.adjustedContentInset.top - inset.top;
  CGFloat offset = table.contentOffset.y, oldStart = -table.adjustedContentInset.top;
  BOOL atTop = fabs(offset - oldStart) < 0.5 || offset <= -(top + systemTop) + 0.5;
  CGFloat from = inset.top;
  inset.top = top;
  table.contentInset = inset;
  if (atTop) table.contentOffset = CGPointMake(0, -table.adjustedContentInset.top);
  RFScrollDiagnosticsInsetChanged(self, from, top, atTop);
}

- (void)viewDidAppear:(BOOL)animated {
  %orig;
  RFScrollDiagnosticsAttach(self);
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
  %orig;
  RFScrollDiagnosticsNote(self, [NSString stringWithFormat:@"view resizing to %.0fx%.0f", size.width, size.height]);
}

- (void)viewWillAppear:(BOOL)animated {
  %orig;
  // Refresh the keyword count after coming back from the Keywords screen
  // (and the stats and schema paths, which add up while the app runs).
  RFRefreshSnapshot(self);
  [self.tableView reloadData];
}

#pragma mark - Backup

%new
- (void)rfExportSettings {
  NSData *data = RFBackupExport(NSUserDefaults.standardUserDefaults);
  if (!data) {
    RFShowBackupAlert(self, @"Couldn't export settings", @"The backup file couldn't be created.");
    return;
  }

  NSDateFormatter *formatter = [NSDateFormatter new];
  formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
  formatter.dateFormat = @"yyyy-MM-dd";
  NSString *name =
      [NSString stringWithFormat:@"RedditFilter-Settings-%@.json", [formatter stringFromDate:[NSDate date]]];
  NSURL *url = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:name];
  NSError *error = nil;
  if (![data writeToURL:url options:NSDataWritingAtomic error:&error]) {
    RFShowBackupAlert(self, @"Couldn't export settings", error.localizedDescription);
    return;
  }

  UIDocumentPickerViewController *picker =
      [[UIDocumentPickerViewController alloc] initForExportingURLs:@[ url ] asCopy:YES];
  RFBackupPicker *delegate = [[RFBackupPicker alloc] initWithCompletion:^(__unused NSURL *picked) {
    // The picker has taken its copy, so the temporary file isn't needed any more.
    [NSFileManager.defaultManager removeItemAtURL:url error:NULL];
  }];
  objc_setAssociatedObject(picker, &kRFBackupPickerKey, delegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  picker.delegate = delegate;
  picker.overrideUserInterfaceStyle = RFRedditStyle(self.view);
  [self presentViewController:picker animated:YES completion:nil];
}

%new
- (void)rfImportSettings {
  UIDocumentPickerViewController *picker =
      [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[ UTTypeJSON ] asCopy:YES];
  __weak typeof(self) weakSelf = self;
  RFBackupPicker *delegate = [[RFBackupPicker alloc] initWithCompletion:^(NSURL *url) {
    if (url) [weakSelf rfImportBackupAtURL:url];
  }];
  objc_setAssociatedObject(picker, &kRFBackupPickerKey, delegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  picker.delegate = delegate;
  picker.overrideUserInterfaceStyle = RFRedditStyle(self.view);
  [self presentViewController:picker animated:YES completion:nil];
}

%new
- (void)rfImportBackupAtURL:(NSURL *)url {
  NSError *error = nil;
  NSData *data = [NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:&error];
  if (!data) {
    RFShowBackupAlert(self, @"Couldn't import that backup",
                      error.localizedDescription ?: @"The file couldn't be read.");
    return;
  }

  RFBackupSummary *summary = RFBackupParse(data, &error);
  if (!summary) {
    RFShowBackupAlert(self, @"Couldn't import that backup",
                      error.localizedDescription ?: @"This file isn't a RedditFilter backup.");
    return;
  }
  if (!summary.settingCount && !summary.hasKeywords && !summary.hasStats) {
    RFShowBackupAlert(self, @"Nothing to import", @"This backup has no settings, keywords or stats for this version.");
    return;
  }

  UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Import backup?"
                                                                 message:RFBackupSummaryMessage(summary)
                                                          preferredStyle:UIAlertControllerStyleAlert];
  [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
  __weak typeof(self) weakSelf = self;
  [alert addAction:[UIAlertAction actionWithTitle:@"Import"
                                            style:UIAlertActionStyleDestructive
                                          handler:^(UIAlertAction *action) {
                                            NSError *applyError = nil;
                                            // These only take effect after a restart, as when changed by hand.
                                            NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
                                            BOOL sortBefore = [defaults boolForKey:kRedditFilterFollowingSort],
                                                 viewerBefore = [defaults boolForKey:kRedditFilterClassicCommentViewer],
                                                 glassBefore = [defaults boolForKey:kRedditFilterLiquidGlass];
                                            if (!RFBackupApply(summary, NSUserDefaults.standardUserDefaults,
                                                               &applyError)) {
                                              RFShowBackupAlert(weakSelf, @"Couldn't import that backup",
                                                                applyError.localizedDescription ?: @"Nothing was changed.");
                                              return;
                                            }
                                            RFReloadPreferences();
                                            [weakSelf.tableView reloadData];
                                            // Same treatment as turning Promoted on by hand.
                                            BOOL restart = RFCleanCachedExperiments();
                                            restart |= sortBefore != [defaults boolForKey:kRedditFilterFollowingSort] ||
                                                       viewerBefore != [defaults boolForKey:kRedditFilterClassicCommentViewer];
                                            if (@available(iOS 26.0, *))
                                              restart |= glassBefore != [defaults boolForKey:kRedditFilterLiquidGlass];
                                            UIAlertController *done = [UIAlertController
                                                alertControllerWithTitle:@"Backup imported"
                                                                 message:[NSString stringWithFormat:@"Your %@ have been updated.",
                                                                                                    RFBackupReplacedList(summary)]
                                                          preferredStyle:UIAlertControllerStyleAlert];
                                            [done addAction:[UIAlertAction
                                                                actionWithTitle:@"OK"
                                                                          style:UIAlertActionStyleDefault
                                                                        handler:^(UIAlertAction *doneAction) {
                                                                          if (restart) RFShowRestartAlert(weakSelf, @"Fully close and reopen Reddit to finish applying your settings.");
                                                                        }]];
                                            RFPresentWhenFree(weakSelf, done, 30);
                                          }]];
  RFPresentWhenFree(self, alert, 30);
}

%new
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
  return RFSections(self).count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
  RFSection kind = RFSectionAt(self, section);
  if (kind == RFSectionRestoreOptions || kind == RFSectionAppearance) return RFTags(kind).count + 1;
  if (kind == RFSectionArchive) // then the archive's status
    return RFTags(kind).count + [NSUserDefaults.standardUserDefaults boolForKey:kRedditFilterArchiveRestore];
  if (kind == RFSectionExperimental) return 1;
  if (kind == RFSectionExperimentalPages) return 2;
  if (RFTags(kind).count) return RFTags(kind).count;
  switch (kind) {
    case RFSectionStats: return 1;
    case RFSectionRedgifsToday: return 3;
    case RFSectionRootFilters: return 3;
    case RFSectionDisplay: return 3;
    case RFSectionMore: return 3 + RFHasSafariExtension();
    case RFSectionBackup: return 2;
    case RFSectionDebug: return RFDiagnosticsEnabled() ? 2 : 1; // the switch, then Share report
    case RFSectionFilterChecks: return RFSectionChecks(self, kind).count;
    case RFSectionAppChecks: return RFSectionChecks(self, kind).count + 1;
    case RFSectionResetChecks: return 1;
    case RFSectionAbout: return kAboutRowCount + 1;
    case RFSectionContributors: return kContributorCount;
    default: return 0;
  }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
  RFSection section = RFSectionAt(self, indexPath.section);
  NSInteger tag = RFToggleTagAt(self, indexPath);
  if (section == RFSectionAbout && tag < 0) return RFAboutCell(tableView, RFAboutLinkIndex(indexPath.row));
  if (section == RFSectionContributors) return RFContributorCell(tableView, indexPath.row);
  RFPage destination = RFDestination(self, indexPath);
  if (destination != RFPageRoot) {
    NSString *subtitle = nil, *icon = nil, *symbol = nil;
    switch (destination) {
      case RFPagePosts: {
        NSInteger hidden = 0;
        NSArray<NSNumber *> *tags = RFTags(RFSectionFilters);
        for (NSNumber *tag in tags)
          hidden += [NSUserDefaults.standardUserDefaults boolForKey:kToggleRows[tag.integerValue].key];
        subtitle = [NSString stringWithFormat:@"Hiding %ld of %lu", (long)hidden, (unsigned long)tags.count];
        icon = @"rpl3/filter"; symbol = @"line.3.horizontal.decrease.circle";
        break;
      }
      case RFPageAppearance: subtitle = @"Awards, scores, colours and more"; icon = @"rpl3/award"; symbol = @"paintpalette"; break;
      case RFPageCollapse: return RFSwipeCell(tableView);
      case RFPageRedgifs: subtitle = [NSUserDefaults.standardUserDefaults boolForKey:kRedditFilterRedgifsDirect] ? @"Direct play on" : @"Direct play off"; icon = @"rpl3/play"; symbol = @"play.rectangle"; break;
      case RFPageBackup: subtitle = @"Export or import your settings"; icon = @"rpl3/download"; symbol = @"arrow.up.arrow.down"; break;
      case RFPageDiagnostics: subtitle = RFDiagnosticsEnabled() ? @"On" : @"Off"; icon = @"rpl3/bug"; symbol = @"ladybug"; break;
      case RFPageAbout: subtitle = RFVersionText(); icon = @"rpl3/info"; symbol = @"info.circle"; break;
      case RFPagePrivacy:
      {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        BOOL clean = [defaults boolForKey:kRedditFilterCleanShareLinks], block = [defaults boolForKey:kRedditFilterBlockTrackers];
        subtitle = clean && block ? @"Both on"
                   : clean        ? @"Cleaning share links"
                   : block        ? @"Blocking trackers"
                                  : @"Off";
      }
        icon = @"rpl3/lock,icon_lock"; symbol = @"hand.raised";
        break;
      case RFPageExperimental: {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        BOOL keep = [defaults boolForKey:kRedditFilterKeepFeedPosition], archive = [defaults boolForKey:kRedditFilterArchiveRestore];
        subtitle = keep && archive ? @"Feed position and archive" : keep ? @"Feed position" : archive ? @"Archive" : @"Off";
        icon = @"rpl3/lab,rpl3/beaker,rpl3/science"; symbol = @"flask";
        break;
      }
      case RFPageFeedPosition: {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        subtitle = ![defaults boolForKey:kRedditFilterKeepFeedPosition]         ? @"Off"
                   : [defaults boolForKey:kRedditFilterRestoreScreens] ? @"Feed position and screens"
                                                                       : @"Feed position";
        icon = @"rpl3/history,rpl3/clock"; symbol = @"clock.arrow.circlepath";
        break;
      }
      case RFPageArchive: {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        subtitle = ![defaults boolForKey:kRedditFilterArchiveRestore]         ? @"Off"
                   : [defaults boolForKey:kRedditFilterArchiveProfiles] ? @"Removed items and profiles"
                                                                        : @"Removed items";
        icon = @"rpl3/archive"; symbol = @"archivebox";
        break;
      }
      default: break;
    }
    return RFLinkCell(tableView, RFPageTitle(destination), subtitle, icon, symbol);
  }
  if (section == RFSectionRootFilters) return RFKeywordsCell(tableView);
  if (section == RFSectionMore) return RFSafariCell(tableView);
  if (section == RFSectionStats) return RFStatsCell(tableView);
  if (section == RFSectionBackup) {
    return indexPath.row == 0
               ? RFLinkCell(tableView, @"Export settings", @"Save your settings, keywords and stats",
                            @"rpl3/upload,rpl3/share", @"square.and.arrow.up")
               : RFLinkCell(tableView, @"Import settings", @"Restore them from a backup file",
                            @"rpl3/download", @"square.and.arrow.down");
  }
  if (section == RFSectionAppearance && tag < 0)
    return RFArticleLinksCell(tableView);
  if (section == RFSectionArchive && tag < 0)
    return [tableView dequeueReusableCellWithIdentifier:kArchiveStatusCellID forIndexPath:indexPath];
  if (section == RFSectionRestoreOptions && tag < 0) {
    UITableViewCell *cell = RFRestoreForCell(tableView);
    BOOL enabled = [NSUserDefaults.standardUserDefaults boolForKey:kRedditFilterKeepFeedPosition];
    cell.contentView.alpha = enabled ? 1.0 : 0.4;
    cell.userInteractionEnabled = enabled;
    return cell;
  }
  if (section == RFSectionDebug && tag < 0)
    return RFDiagnosticCell(tableView, @"Share report", @"Without usernames or post text", nil, YES);
  if (section == RFSectionResetChecks) return RFDiagnosticCell(tableView, @"Reset results", nil, nil, YES);
  if (section == RFSectionRedgifsToday) {
    RFRedgifsCounts today = RFRedgifsToday();
    NSArray<NSString *> *titles = @[ @"Swapped to RedGIFs", @"No sound on RedGIFs", @"RedGIFs didn't answer" ];
    NSInteger counts[] = {today.played, today.silent, today.failed};
    BOOL note = indexPath.row == 2 && today.failed >= kRFRedgifsFailureNote;
    return RFCountCell(tableView, titles[indexPath.row], counts[indexPath.row], note ? UIColor.systemOrangeColor : nil);
  }
  if (section == RFSectionFilterChecks || section == RFSectionAppChecks) {
    NSArray<NSDictionary *> *checks = RFSectionChecks(self, section);
    if (indexPath.row >= (NSInteger)checks.count) // how Reddit was last closed, for Keep feed position
      return RFDiagnosticCell(tableView, @"Last closed", RFLastCloseStatus(), nil, NO);
    RFDebugLevel level;
    NSString *status = RFDebugStatus(checks[indexPath.row], &level);
    return RFDiagnosticCell(tableView, RFDebugTitle(checks[indexPath.row]), status, RFDebugLevelColor(level), NO);
  }
  RFSettingsCell *cell = [tableView dequeueReusableCellWithIdentifier:kToggleCellID
                                                                   forIndexPath:indexPath];
  const RFToggleRow *row = RFToggleRowForTag(tag);
  if (!row) return cell;

  RFConfigureToggleCell(cell, tag, self);

  return cell;
}

%new
- (void)rfRedgifsTodayChanged {
  if (RFShowsRedgifsToday()) [self.tableView reloadData];
}

%new
- (void)rfToggleChanged:(UISwitch *)sender {
  const RFToggleRow *row = RFToggleRowForTag(sender.tag);
  if (!row) return;
  BOOL filterOn = row->switchOnMeansShow ? !sender.on : sender.on;
  [NSUserDefaults.standardUserDefaults setBool:filterOn forKey:row->key];
  RFKeepOneSwipeSide(self.tableView, row->key, filterOn);
  RFReloadPreferences();

  // Some accounts are in a Reddit experiment that loads Home ads where the filter can't see them.
  // It's removed at launch, but the running app has already read it.
  if (filterOn && [row->key isEqualToString:kRedditFilterPromoted] && RFCleanCachedExperiments())
    RFShowRestartAlert(self, @"Fully close and reopen Reddit to finish blocking Home feed ads.");
  // The sort menu comes from an experiment too, which Reddit reads at launch.
  if ([row->key isEqualToString:kRedditFilterFollowingSort]) {
    RFCleanCachedExperiments();
    RFShowRestartAlert(self, @"Fully close and reopen Reddit to finish applying your settings.");
  }
  // The viewer is chosen by an experiment the running app has already read, so either way it takes a restart.
  if ([row->key isEqualToString:kRedditFilterClassicCommentViewer]) {
    RFCleanCachedExperiments();
    RFShowRestartAlert(self, filterOn ? @"Fully close and reopen Reddit to switch to the classic comment viewer."
                                      : @"Reddit's own viewer comes back once Reddit has fetched its settings again, "
                                        @"usually after closing and reopening it.");
    [self.tableView reloadData]; // the note below depends on the switch
    return;
  }

  // iOS picks the design once, at launch.
  if ([row->key isEqualToString:kRedditFilterLiquidGlass])
    RFShowRestartAlert(self, @"Fully close and reopen Reddit to change the design.");

  // Show or hide today's RedGIFs counts, and forget them when counting is turned off.
  if ([row->key isEqualToString:kRedditFilterRedgifsStats] || [row->key isEqualToString:kRedditFilterRedgifsDirect]) {
    if ([row->key isEqualToString:kRedditFilterRedgifsStats] && !filterOn) RFRedgifsClearToday();
    [self.tableView reloadData];
    return;
  }

  // Show or hide the archive's status.
  if (sender.tag == RFArchiveRestore) {
    [self.tableView reloadData];
    return;
  }

  // Show or hide the checks below the Diagnostics switch.
  // (A plain reload: an animated section reload lays the new footer out too wide.)
  if (sender.tag == RFDiagnostics) {
    RFScrollDiagnosticsAttach(self); // this page is already showing
    RFRefreshSnapshot(self);
    [self.tableView reloadData];
    return;
  }

  // Refresh every dependent row, as a chain (Prefer SD, then on mobile data) can change further down.
  for (NSIndexPath *indexPath in self.tableView.indexPathsForVisibleRows) {
    const RFToggleRow *other = RFToggleRowForTag(RFToggleTagAt(self, indexPath));
    if (other && other->requires)
      RFSetToggleCellEnabled((RFSettingsCell *)[self.tableView cellForRowAtIndexPath:indexPath], other);
    // The Restore for row follows Keep feed position too.
    if (RFSectionAt(self, indexPath.section) == RFSectionRestoreOptions && RFToggleTagAt(self, indexPath) < 0) {
      UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:indexPath];
      BOOL enabled = [NSUserDefaults.standardUserDefaults boolForKey:kRedditFilterKeepFeedPosition];
      cell.contentView.alpha = enabled ? 1.0 : 0.4;
      cell.userInteractionEnabled = enabled;
    }
  }
}

%new
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
  [tableView deselectRowAtIndexPath:indexPath animated:YES];
  RFPage destination = RFDestination(self, indexPath);
  if (destination != RFPageRoot) {
    UIViewController *page = [(FeedFilterSettingsViewController *)[self.class alloc] initWithStyle:UITableViewStyleGrouped];
    objc_setAssociatedObject(page, &kRFPageKey, @(destination), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self.navigationController pushViewController:page animated:YES];
    return;
  }
  if (RFSectionAt(self, indexPath.section) == RFSectionRootFilters) {
    [self.navigationController pushViewController:[RFKeywordsViewController new] animated:YES];
    return;
  }
  if (RFSectionAt(self, indexPath.section) == RFSectionMore) {
    RFShowSafariSetup(self);
    return;
  }
  if (RFSectionAt(self, indexPath.section) == RFSectionStats) {
    [self.navigationController pushViewController:[RFStatsViewController new] animated:YES];
    return;
  }
  RFSection section = RFSectionAt(self, indexPath.section);
  if (section == RFSectionDebug) {
    if (RFToggleTagAt(self, indexPath) < 0) [self rfShareReportFrom:[tableView cellForRowAtIndexPath:indexPath]];
    return;
  }
  if (section == RFSectionResetChecks) {
    [self rfResetChecks];
    return;
  }
  if (section == RFSectionFilterChecks || section == RFSectionAppChecks) {
    NSArray<NSDictionary *> *checks = RFSectionChecks(self, section);
    NSString *operation = indexPath.row < (NSInteger)checks.count ? checks[indexPath.row][kRFDebugOp] : nil;
    [self.navigationController pushViewController:[[RFDiagnosticDetail alloc] initWithOperation:operation] animated:YES];
    return;
  }
  if (RFSectionAt(self, indexPath.section) == RFSectionBackup) {
    if (indexPath.row == 0) [self rfExportSettings];
    else if (indexPath.row == 1) [self rfImportSettings];
    return;
  }
  if (section == RFSectionContributors) {
    NSString *profile = [@"https://github.com/" stringByAppendingString:kContributors[indexPath.row]];
    [UIApplication.sharedApplication openURL:[NSURL URLWithString:profile] options:@{} completionHandler:nil];
    return;
  }
  if (RFSectionAt(self, indexPath.section) != RFSectionAbout) return;
  if (indexPath.row == kAboutUpdateRow) {
    if (RFCheckingForUpdate(self)) return;
    RFSetCheckingForUpdate(self, YES);
    NSInteger section = indexPath.section;
    [tableView reloadRowsAtIndexPaths:@[ indexPath ] withRowAnimation:UITableViewRowAnimationNone];
    __weak UITableView *weakTable = tableView;
    __weak id weakSelf = self;
    __weak UINavigationController *weakNavigation = self.navigationController;
    Class settingsClass = self.class;
    RFCheckForUpdateNow(self, ^{
      if (weakSelf) RFSetCheckingForUpdate(weakSelf, NO);
      // The RedditFilter row shows an update when there is one.
      UITableView *table = weakTable;
      if (table && section < table.numberOfSections) [table reloadSections:[NSIndexSet indexSetWithIndex:section]
                                                           withRowAnimation:UITableViewRowAnimationNone];
      // They may have gone back to the main page, whose About row shows it too.
      UIViewController *top = weakNavigation.topViewController;
      if (top != weakSelf && [top isKindOfClass:settingsClass]) [((UITableViewController *)top).tableView reloadData];
    });
    return;
  }
  NSInteger link = RFAboutLinkIndex(indexPath.row);
  if (link < 0 || link >= kAboutRowCount) return;
  // The RedditFilter row opens the new version's page when there's an update.
  NSURL *url = link == 0 ? RFUpdateURL() : [NSURL URLWithString:kAboutRows[link].link];
  if (url) [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
}

%new
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
  return RFSectionView(tableView, RFHeaderText(self, section), [self tableView:tableView heightForHeaderInSection:section], YES);
}

%new
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
  NSString *text = RFHeaderText(self, section);
  return RFSectionHeight(tableView, text, YES, text ? (RFCurrentPage(self) == RFPageRoot ? 22.0 : 26.0) : 8.0);
}

%new
- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section {
  return RFSectionView(tableView, RFFooterText(self, section), [self tableView:tableView heightForFooterInSection:section], NO);
}

%new
- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
  NSString *text = RFFooterText(self, section);
  CGFloat minimum = !text ? (RFCurrentPage(self) == RFPageRoot ? 4.0 : 8.0) : 48.0;
  return RFSectionHeight(tableView, text, NO, minimum);
}

#pragma mark - Diagnostics

%new
- (void)rfShareReportFrom:(UIView *)source {
  NSString *reddit = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"unknown";
  NSString *report = [NSString stringWithFormat:@"RedditFilter %s, Reddit %@, iOS %@\n\n%@\nLast closed:\n%@", RF_VERSION,
                                                reddit, UIDevice.currentDevice.systemVersion,
                                                [[RFSchemaDebug shared] reportText], RFLastCloseDescription(YES)];
  UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[ report ]
                                                                      applicationActivities:nil];
  share.popoverPresentationController.sourceView = source ?: self.view; // needed on iPad
  share.popoverPresentationController.sourceRect = (source ?: self.view).bounds;
  share.overrideUserInterfaceStyle = RFRedditStyle(self.view);
  [self presentViewController:share animated:YES completion:nil];
}

%new
- (void)rfResetChecks {
  [[RFSchemaDebug shared] reset];
  RFRefreshSnapshot(self);
  [self.tableView reloadData];
}
%end
