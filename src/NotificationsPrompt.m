#import "NotificationsPrompt.h"

static BOOL gHideNotificationsPrompt;

void RFSetHideNotificationsPrompt(BOOL hide) {
  gHideNotificationsPrompt = hide;
}

BOOL RFHidesNotificationsPrompt(void) {
  return gHideNotificationsPrompt;
}

BOOL RFIsNotificationsPromptClass(NSString *className) {
  return [className isEqualToString:@"_TtC45Notifications_NotificationsPrompting_Internal31RequestPermissionViewController"] ||
         [className isEqualToString:@"Notifications_NotificationsPrompting_Internal.RequestPermissionViewController"];
}

static NSString *RFTrimmed(NSString *text) {
  return [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

// {group: [string, ...]}, LZFSE-compressed JSON. nil if it can't be read.
static NSDictionary *RFReadStrings(NSString *path) {
  NSData *data = [[NSData dataWithContentsOfFile:path] decompressedDataUsingAlgorithm:NSDataCompressionAlgorithmLZFSE error:nil];
  id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
  return [json isKindOfClass:NSDictionary.class] ? json : nil;
}

@implementation RFNotificationsPromptTexts {
  NSMutableSet<NSString *> *_titles; // only those no other alert would use
  NSMutableSet<NSString *> *_messages;
  NSMutableSet<NSString *> *_notNow;
}

- (instancetype)initWithAppPath:(NSString *)appPath {
  if ((self = [super init])) {
    _titles = [NSMutableSet set];
    _messages = [NSMutableSet set];
    _notNow = [NSMutableSet set];
    [self addGroup:@"notifications" ofBundle:[appPath stringByAppendingPathComponent:@"RedditAppAssetsBundle.bundle"]];
    [self addGroup:@"prompting" ofBundle:[appPath stringByAppendingPathComponent:@"Notifications_AssetsBundle.bundle"]];
  }
  return self;
}

// One file has the keys, and one per language has the strings in the same order.
- (void)addGroup:(NSString *)group ofBundle:(NSString *)bundle {
  NSArray<NSString *> *files = [NSFileManager.defaultManager contentsOfDirectoryAtPath:bundle error:nil];
  NSArray *keys = nil;
  for (NSString *file in files)
    if ([file hasSuffix:@".keys.json.lzfse"]) keys = RFReadStrings([bundle stringByAppendingPathComponent:file])[group];
  if (![keys isKindOfClass:NSArray.class]) return;
  for (NSString *file in files) {
    if (![file hasSuffix:@".values.json.lzfse"]) continue;
    @autoreleasepool {
      NSArray *values = RFReadStrings([bundle stringByAppendingPathComponent:file])[group];
      if (![values isKindOfClass:NSArray.class] || values.count != keys.count) continue;
      [keys enumerateObjectsUsingBlock:^(id key, NSUInteger index, BOOL *stop) {
        id text = values[index];
        if ([key isKindOfClass:NSString.class] && [text isKindOfClass:NSString.class]) [self addText:RFTrimmed(text) forKey:key];
      }];
    }
  }
}

- (void)addText:(NSString *)text forKey:(NSString *)key {
  if (!text.length) return;
  if ([key hasPrefix:@"prompt.denyButton."]) {
    [_notNow addObject:text];
  } else if ([key hasPrefix:@"prompt.title."] || [key isEqualToString:@"reprompt.generic.title"]) {
    [_titles addObject:text];
  } else if ([key isEqualToString:@"prompt.body.regularStyle.text"] ||
             (([key hasPrefix:@"reprompt."] || [key hasPrefix:@"reEnablement."]) &&
              ([key hasSuffix:@".text"] || [key hasSuffix:@".text1"]))) {
    // The titles that go with these, such as "Follow the conversation", say nothing about notifications.
    [_messages addObject:text];
  }
}

- (NSUInteger)notNowIndexForTitle:(NSString *)title message:(NSString *)message buttons:(NSArray<NSString *> *)buttons {
  if (buttons.count < 2) return NSNotFound;
  if (!(title && [_titles containsObject:RFTrimmed(title)]) && !(message && [_messages containsObject:RFTrimmed(message)]))
    return NSNotFound;
  return [buttons indexOfObjectPassingTest:^BOOL(NSString *button, NSUInteger index, BOOL *stop) {
    return [self->_notNow containsObject:RFTrimmed(button)];
  }];
}
@end
