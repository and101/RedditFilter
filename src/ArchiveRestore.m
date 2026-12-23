// ArchiveRestore.m
//
// See ArchiveRestore.h. The archive is Arctic Shift (https://arctic-shift.photon-reddit.com), a free
// service run by one person: it's only asked about posts and comments Reddit sent without their
// text, many at once, and not at all while it says to wait.

#import "ArchiveRestore.h"

static NSString *const kRFArchiveURL = @"https://arctic-shift.photon-reddit.com/api/";
// The archive takes up to 500 IDs per request.
static const NSUInteger kRFArchiveBatch = 500;
// How long a page waits for the archive before it's shown as Reddit sent it.
static const double kRFArchiveDeadline = 4.0;
// A search for a user's posts or comments that has waited this long behind others isn't sent.
static const double kRFArchiveSearchQueueLimit = 8.0;
// How long "the archive doesn't have it" is believed. It can take minutes to hours to save a comment.
static const double kRFArchiveAbsentFor = 120.0;

#pragma mark - Reddit's answer

static BOOL RFArchiveIsPlaceholder(NSString *text) {
  if (![text isKindOfClass:NSString.class]) return YES;
  NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  return !trimmed.length || [trimmed isEqualToString:@"[deleted]"] || [trimmed isEqualToString:@"[removed]"];
}

static BOOL RFArchiveIsPost(NSDictionary *node) {
  return [node[@"__typename"] isEqual:@"SubredditPost"] || [node[@"__typename"] isEqual:@"ProfilePost"] ||
         [node[@"__typename"] isEqual:@"DeletedSubredditPost"];
}

// A post its author deleted comes as a DeletedSubredditPost, with almost none of a post's fields, which
// the app won't show. It can't be filled in, so in a list of posts (the details of a feed's posts) it's
// left out when the archive has it, and the app keeps showing the card it already has.
static BOOL RFArchiveDropDeletedPosts(id node, NSDictionary *archived) {
  BOOL changed = NO;
  if ([node isKindOfClass:NSMutableArray.class]) {
    NSIndexSet *drop = [node indexesOfObjectsPassingTest:^BOOL(id item, NSUInteger index, BOOL *stop) {
      NSString *name = [item isKindOfClass:NSDictionary.class] && [item[@"__typename"] isEqual:@"DeletedSubredditPost"] ? item[@"id"] : nil;
      NSDictionary *copy = [name isKindOfClass:NSString.class] ? archived[name] : nil;
      NSString *title = [copy isKindOfClass:NSDictionary.class] ? copy[@"title"] : nil;
      return [title isKindOfClass:NSString.class] && title.length && ![title isEqualToString:@"[deleted by user]"];
    }];
    if (drop.count) {
      [node removeObjectsAtIndexes:drop];
      changed = YES;
    }
    for (id item in node) changed |= RFArchiveDropDeletedPosts(item, archived);
  } else if ([node isKindOfClass:NSDictionary.class]) {
    for (id value in [node allValues]) changed |= RFArchiveDropDeletedPosts(value, archived);
  }
  return changed;
}

// The post or comment's full name ("t1_abc", "t3_abc"), when it's one RedditFilter looks up: a comment
// Reddit sent without its text, or a post whose title and text it took away. Both are removed (by
// moderators, Reddit or AutoModerator) or deleted.
// The posts in a GraphQL answer whose author Reddit couldn't fill (an error with a path ending in
// authorInfo): that field then comes as null, which would otherwise look like a post its author deleted.
// Found by following each error's path from data, so read before anything in the answer moves.
static NSSet<NSValue *> *RFArchiveAuthorErrorNodes(id json) {
  NSMutableSet *nodes = [NSMutableSet set];
  id errors = [json isKindOfClass:NSDictionary.class] ? json[@"errors"] : nil;
  for (id error in [errors isKindOfClass:NSArray.class] ? errors : @[]) {
    id path = [error isKindOfClass:NSDictionary.class] ? error[@"path"] : nil;
    if (![path isKindOfClass:NSArray.class] || [path count] < 2 || ![[path lastObject] isEqual:@"authorInfo"]) continue;
    id node = json[@"data"];
    for (NSUInteger i = 0; node && i + 1 < [path count]; i++) {
      id step = path[i];
      if ([step isKindOfClass:NSString.class] && [node isKindOfClass:NSDictionary.class]) node = node[step];
      else if ([step isKindOfClass:NSNumber.class] && [node isKindOfClass:NSArray.class] && [step integerValue] >= 0 &&
               [step unsignedIntegerValue] < [node count])
        node = node[[step unsignedIntegerValue]];
      else node = nil;
    }
    if ([node isKindOfClass:NSDictionary.class]) [nodes addObject:[NSValue valueWithNonretainedObject:node]];
  }
  return nodes;
}

static NSString *RFArchiveMissingName(NSDictionary *node, NSSet<NSValue *> *authorErrors) {
  // A comment its author deleted comes as a DeletedComment, with no text, author or time at all.
  if ([node[@"__typename"] isEqual:@"DeletedComment"]) {
    NSString *name = node[@"id"];
    return [name isKindOfClass:NSString.class] && [name hasPrefix:@"t1_"] && name.length >= 4 ? name : nil;
  }
  BOOL comment = [node[@"__typename"] isEqual:@"Comment"];
  if (!comment && !RFArchiveIsPost(node)) return nil;
  NSString *name = node[@"id"];
  if (![name isKindOfClass:NSString.class] || ![name hasPrefix:comment ? @"t1_" : @"t3_"] || name.length < 4) return nil;
  BOOL removed = [node[@"removedByCategory"] isKindOfClass:NSString.class] || (comment && [node[@"isRemoved"] isEqual:@YES]);
  // A post its author deleted comes as a DeletedSubredditPost, or with its author sent as null (and often
  // "[deleted by user]" for its title). Only a full post says so: a reference to a post (such as the
  // one a comments answer holds, with just its ID) has no author field at all, and is left alone. Its
  // title is replaced too, so a post is looked up even when it has text.
  if (!comment) {
    BOOL deleted = [node[@"__typename"] isEqual:@"DeletedSubredditPost"] ||
                   (node[@"authorInfo"] == NSNull.null && [node[@"title"] isKindOfClass:NSString.class] &&
                    ![authorErrors containsObject:[NSValue valueWithNonretainedObject:node]]);
    return removed || deleted ? name : nil;
  }
  NSDictionary *content = node[@"content"];
  NSString *markdown = [content isKindOfClass:NSDictionary.class] ? content[@"markdown"] : nil;
  if (removed) return RFArchiveIsPlaceholder(markdown) ? name : nil;
  // Without saying so, but with only the placeholder for its text.
  NSString *trimmed = [markdown isKindOfClass:NSString.class]
                          ? [markdown stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
                          : nil;
  return [trimmed isEqualToString:@"[deleted]"] || [trimmed isEqualToString:@"[removed]"] ? name : nil;
}

// Calls block with every post and comment in the answer, mutable when the answer was read that way.
static void RFArchiveEachItem(id node, void (^block)(NSMutableDictionary *item)) {
  if ([node isKindOfClass:NSDictionary.class]) {
    if ([node[@"__typename"] isEqual:@"Comment"] || [node[@"__typename"] isEqual:@"DeletedComment"] || RFArchiveIsPost(node)) block(node);
    for (id value in [node allValues]) RFArchiveEachItem(value, block);
  } else if ([node isKindOfClass:NSArray.class]) {
    for (id value in node) RFArchiveEachItem(value, block);
  }
}

NSArray<NSString *> *RFArchiveMissingNames(NSData *data) {
  if (!data.length) return @[];
  id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
  NSMutableOrderedSet *names = [NSMutableOrderedSet orderedSet];
  NSSet *authorErrors = RFArchiveAuthorErrorNodes(json);
  RFArchiveEachItem(json, ^(NSMutableDictionary *item) {
    NSString *name = RFArchiveMissingName(item, authorErrors);
    if (name) [names addObject:name];
  });
  return names.array;
}

// Who took it down, in words, from Reddit's removedByCategory.
static NSString *RFArchiveReason(NSDictionary *item) {
  NSString *category = item[@"removedByCategory"];
  if (![category isKindOfClass:NSString.class]) return @"Removed";
  if ([category isEqualToString:@"DELETED"] || [category isEqualToString:@"AUTHOR"]) return @"Deleted";
  if ([category isEqualToString:@"MODERATOR"]) return @"Removed by moderators";
  if ([category isEqualToString:@"AUTOMOD_FILTERED"]) return @"Removed by AutoModerator";
  return @"Removed by Reddit";
}

#pragma mark - Markdown to Reddit's rich text

// The app shows a comment from its rich text (Reddit's JSON form of the markdown), not the markdown,
// and the archive only has markdown. So the common parts are turned into rich text here: paragraphs,
// line breaks, headings, quotes, lists, bold and italics, links and u/ and r/ names. Only elements
// seen in Reddit's own answers are used, since one the app doesn't know could stop the whole page
// from showing: anything else (code, strikethrough, spoilers, tables) is kept as plain text.

static const NSInteger kRFBold = 1, kRFItalic = 2;

// Builds a list of inline elements, joining runs of text into one element with formatting ranges
// (in UTF-16 units, as Reddit's are).
@interface RFRichInline : NSObject
@property(nonatomic, strong) NSMutableArray *elements;
@property(nonatomic, strong) NSMutableString *text;
@property(nonatomic, strong) NSMutableArray *ranges;
@end

@implementation RFRichInline
- (instancetype)init {
  if ((self = [super init])) _elements = [NSMutableArray array];
  return self;
}
- (void)addText:(NSString *)text format:(NSInteger)format {
  if (!text.length) return;
  if (!self.text) {
    self.text = [NSMutableString string];
    self.ranges = [NSMutableArray array];
  }
  if (format) [self.ranges addObject:@[ @(format), @(self.text.length), @(text.length) ]];
  [self.text appendString:text];
}
- (void)endText {
  if (!self.text.length) return;
  NSMutableDictionary *element = [@{@"e" : @"text", @"t" : [self.text copy]} mutableCopy];
  if (self.ranges.count) element[@"f"] = [self.ranges copy];
  [self.elements addObject:element];
  self.text = nil;
  self.ranges = nil;
}
- (void)addElement:(NSDictionary *)element {
  [self endText];
  [self.elements addObject:element];
}
- (NSArray *)finish {
  [self endText];
  return self.elements;
}
@end

static BOOL RFIsWordChar(unichar c) {
  return [NSCharacterSet.alphanumericCharacterSet characterIsMember:c] || c == '_' || c == '-';
}

// The end of a bare link starting at start: up to whitespace, without trailing punctuation.
static NSUInteger RFBareLinkEnd(NSString *text, NSUInteger start) {
  NSUInteger end = start;
  while (end < text.length && ![NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:[text characterAtIndex:end]]) end++;
  while (end > start && [@".,;:!?)'\"" rangeOfString:[text substringWithRange:NSMakeRange(end - 1, 1)]].location != NSNotFound) end--;
  return end;
}

static void RFParseInline(NSString *text, NSInteger format, RFRichInline *out);

// Whether text has prefix at i, without copying the rest of the text (this runs for every character).
static BOOL RFHasAt(NSString *text, NSUInteger i, NSString *prefix) {
  return i + prefix.length <= text.length &&
         [text compare:prefix options:NSLiteralSearch range:NSMakeRange(i, prefix.length)] == NSOrderedSame;
}

// Text between a delimiter at i and its closing one, or nil when it isn't closed.
static NSString *RFDelimited(NSString *text, NSUInteger i, NSString *delimiter, NSUInteger *after) {
  if (!RFHasAt(text, i, delimiter)) return nil;
  NSUInteger start = i + delimiter.length;
  if (start >= text.length || [NSCharacterSet.whitespaceCharacterSet characterIsMember:[text characterAtIndex:start]]) return nil;
  NSRange close = [text rangeOfString:delimiter options:0 range:NSMakeRange(start, text.length - start)];
  if (close.location == NSNotFound || close.location == start) return nil;
  *after = NSMaxRange(close);
  return [text substringWithRange:NSMakeRange(start, close.location - start)];
}

static void RFParseInline(NSString *text, NSInteger format, RFRichInline *out) {
  NSMutableString *plain = [NSMutableString string];
  void (^flush)(void) = ^{
    [out addText:plain format:format];
    [plain setString:@""];
  };
  NSUInteger i = 0;
  while (i < text.length) {
    unichar c = [text characterAtIndex:i];
    BOOL wordStart = i == 0 || !RFIsWordChar([text characterAtIndex:i - 1]);
    NSUInteger after = 0;
    NSString *inner = nil;
    if (c == '\\' && i + 1 < text.length) { // an escaped character
      [plain appendFormat:@"%C", [text characterAtIndex:i + 1]];
      i += 2;
      continue;
    }
    if (c == '[') { // [text](link)
      NSRange close = [text rangeOfString:@"](" options:0 range:NSMakeRange(i, text.length - i)];
      NSRange end = close.location == NSNotFound ? close : [text rangeOfString:@")" options:0 range:NSMakeRange(NSMaxRange(close), text.length - NSMaxRange(close))];
      if (end.location != NSNotFound) {
        NSString *label = [text substringWithRange:NSMakeRange(i + 1, close.location - i - 1)];
        NSString *url = [text substringWithRange:NSMakeRange(NSMaxRange(close), end.location - NSMaxRange(close))];
        if (label.length && url.length && [label rangeOfString:@"\n"].location == NSNotFound) {
          flush();
          [out addElement:@{@"e" : @"link", @"t" : label, @"u" : url}];
          i = NSMaxRange(end);
          continue;
        }
      }
    }
    if (wordStart && (RFHasAt(text, i, @"https://") || RFHasAt(text, i, @"http://"))) { // a bare link
      NSUInteger end = RFBareLinkEnd(text, i);
      NSString *url = [text substringWithRange:NSMakeRange(i, end - i)];
      flush();
      [out addElement:@{@"e" : @"link", @"t" : url, @"u" : url}];
      i = end;
      continue;
    }
    if (wordStart && (c == 'r' || c == 'u' || c == '/')) { // r/name, /u/name
      BOOL slash = c == '/';
      NSUInteger at = slash ? i + 1 : i;
      if (at + 2 < text.length && [text characterAtIndex:at + 1] == '/') {
        unichar kind = [text characterAtIndex:at];
        NSUInteger end = at + 2;
        while (end < text.length && RFIsWordChar([text characterAtIndex:end])) end++;
        if ((kind == 'r' || kind == 'u') && end > at + 2) {
          flush();
          [out addElement:@{@"e" : kind == 'r' ? @"r/" : @"u/", @"l" : @(slash),
                            @"t" : [text substringWithRange:NSMakeRange(at + 2, end - at - 2)]}];
          i = end;
          continue;
        }
      }
    }
    // Bold and italics, which can hold more of the same.
    if (((inner = RFDelimited(text, i, @"**", &after))) || ((inner = RFDelimited(text, i, @"__", &after)))) {
      flush();
      RFParseInline(inner, format | kRFBold, out);
      i = after;
      continue;
    }
    if ((c == '*' || (c == '_' && wordStart)) && (inner = RFDelimited(text, i, [NSString stringWithFormat:@"%C", c], &after))) {
      flush();
      RFParseInline(inner, format | kRFItalic, out);
      i = after;
      continue;
    }
    // Kept as plain text, without their markers.
    if ((inner = RFDelimited(text, i, @"~~", &after)) || (c == '`' && (inner = RFDelimited(text, i, @"`", &after)))) {
      [plain appendString:inner];
      i = after;
      continue;
    }
    if (RFHasAt(text, i, @">!")) {
      NSRange close = [text rangeOfString:@"!<" options:0 range:NSMakeRange(i + 2, text.length - i - 2)];
      if (close.location != NSNotFound) {
        [plain appendString:[text substringWithRange:NSMakeRange(i + 2, close.location - i - 2)]];
        i = NSMaxRange(close);
        continue;
      }
    }
    [plain appendFormat:@"%C", c];
    i++;
  }
  flush();
}

// A paragraph's lines: joined by spaces, or by a line break where a line ends in two spaces or "\".
static NSDictionary *RFParagraph(NSArray<NSString *> *lines) {
  RFRichInline *out = [RFRichInline new];
  for (NSUInteger i = 0; i < lines.count; i++) {
    NSString *line = lines[i];
    BOOL hardBreak = [line hasSuffix:@"  "] || [line hasSuffix:@"\\"];
    NSString *trimmed = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if ([trimmed hasSuffix:@"\\"]) trimmed = [trimmed substringToIndex:trimmed.length - 1];
    RFParseInline(trimmed, 0, out);
    if (i + 1 < lines.count) {
      if (hardBreak) [out addElement:@{@"e" : @"br"}];
      else [out addText:@" " format:0];
    }
  }
  return @{@"e" : @"par", @"c" : [out finish]};
}

static NSRegularExpression *RFListItemPattern(void) {
  static NSRegularExpression *pattern;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    pattern = [NSRegularExpression regularExpressionWithPattern:@"^ {0,3}([-*+]|\\d{1,9}[.)])\\s+" options:0 error:NULL];
  });
  return pattern;
}

static NSArray *RFBlocks(NSArray<NSString *> *lines);

static NSArray *RFBlocks(NSArray<NSString *> *lines) {
  NSMutableArray *blocks = [NSMutableArray array];
  NSMutableArray *paragraph = [NSMutableArray array];
  void (^endParagraph)(void) = ^{
    if (paragraph.count) [blocks addObject:RFParagraph(paragraph)];
    [paragraph removeAllObjects];
  };
  NSUInteger i = 0;
  while (i < lines.count) {
    NSString *line = lines[i];
    NSString *trimmed = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (!trimmed.length) {
      endParagraph();
      i++;
      continue;
    }
    if ([trimmed hasPrefix:@"```"]) { // a fenced code block, kept as plain lines
      endParagraph();
      NSMutableArray *code = [NSMutableArray array];
      for (i++; i < lines.count && ![[lines[i] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] hasPrefix:@"```"]; i++)
        [code addObject:lines[i]];
      i++;
      RFRichInline *out = [RFRichInline new];
      for (NSUInteger j = 0; j < code.count; j++) {
        if (j) [out addElement:@{@"e" : @"br"}];
        [out addText:code[j] format:0];
      }
      if (code.count) [blocks addObject:@{@"e" : @"par", @"c" : [out finish]}];
      continue;
    }
    if ([trimmed hasPrefix:@">"] && ![trimmed hasPrefix:@">!"]) { // a quote: its lines are blocks of their own
      endParagraph();
      NSMutableArray *quoted = [NSMutableArray array];
      for (; i < lines.count; i++) {
        NSString *q = [lines[i] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (![q hasPrefix:@">"] || [q hasPrefix:@">!"]) break;
        q = [q substringFromIndex:1];
        [quoted addObject:[q hasPrefix:@" "] ? [q substringFromIndex:1] : q];
      }
      NSArray *inner = RFBlocks(quoted);
      if (inner.count) [blocks addObject:@{@"e" : @"blockquote", @"c" : inner}];
      continue;
    }
    NSUInteger hashes = 0;
    while (hashes < trimmed.length && hashes < 6 && [trimmed characterAtIndex:hashes] == '#') hashes++;
    if (hashes && !paragraph.count) { // a heading
      NSString *title = [[trimmed substringFromIndex:hashes] stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"# \t"]];
      if (title.length) [blocks addObject:@{@"e" : @"h", @"l" : @(hashes), @"c" : @[ @{@"e" : @"raw", @"t" : title} ]}];
      i++;
      continue;
    }
    NSTextCheckingResult *item = [RFListItemPattern() firstMatchInString:line options:0 range:NSMakeRange(0, line.length)];
    if (item && !paragraph.count) { // a list: each item and the lines that carry on from it
      BOOL ordered = isdigit([line characterAtIndex:[item rangeAtIndex:1].location]);
      NSMutableArray *items = [NSMutableArray array];
      while (i < lines.count) {
        NSString *current = lines[i];
        NSTextCheckingResult *match = [RFListItemPattern() firstMatchInString:current options:0 range:NSMakeRange(0, current.length)];
        if (!match || isdigit([current characterAtIndex:[match rangeAtIndex:1].location]) != ordered) break;
        NSMutableArray *itemLines = [NSMutableArray arrayWithObject:[current substringFromIndex:NSMaxRange(match.range)]];
        for (i++; i < lines.count; i++) {
          NSString *next = lines[i];
          NSString *nextTrimmed = [next stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
          if (!nextTrimmed.length || [RFListItemPattern() firstMatchInString:next options:0 range:NSMakeRange(0, next.length)]) break;
          [itemLines addObject:next];
        }
        [items addObject:@{@"e" : @"li", @"c" : @[ RFParagraph(itemLines) ]}];
        while (i < lines.count && ![[lines[i] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] length] &&
               i + 1 < lines.count && [RFListItemPattern() firstMatchInString:lines[i + 1] options:0 range:NSMakeRange(0, lines[i + 1].length)])
          i++; // a blank line between items keeps the list going
      }
      [blocks addObject:@{@"e" : @"list", @"o" : @(ordered), @"c" : items}];
      continue;
    }
    [paragraph addObject:line];
    i++;
  }
  endParagraph();
  return blocks;
}

// The archive's text as Reddit gives it: markdown with &, < and > written as entities.
static NSString *RFUnescaped(NSString *body) {
  return [[[body stringByReplacingOccurrencesOfString:@"&lt;" withString:@"<"] stringByReplacingOccurrencesOfString:@"&gt;" withString:@">"]
      stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"];
}

// Reddit's rich text (as the JSON string the app reads) for the markdown, after an italic label.
NSString *RFArchiveRichText(NSString *markdown, NSString *label) {
  NSString *normalised = [markdown stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
  NSMutableArray *document = [NSMutableArray array];
  if (label.length) {
    RFRichInline *out = [RFRichInline new];
    [out addText:label format:kRFItalic];
    [document addObject:@{@"e" : @"par", @"c" : [out finish]}];
  }
  [document addObjectsFromArray:RFBlocks([normalised componentsSeparatedByString:@"\n"])];
  NSData *json = [NSJSONSerialization dataWithJSONObject:@{@"document" : document} options:0 error:NULL];
  return json ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : nil;
}

#pragma mark - Restoring

// The author of a comment when nobody has the name, as Reddit sends it for a deleted account: the app shows
// "[deleted]". With null, as removed comments come, it leaves the name blank once the comment isn't removed.
static NSDictionary *RFArchiveUnknownAuthor(void) {
  return @{@"__typename" : @"DeletedRedditor", @"displayName" : @"[deleted]", @"id" : @"t2_0"};
}

static NSDictionary *RFArchiveContent(NSString *body, NSString *label) {
  NSString *markdown = [NSString stringWithFormat:@"*%@*\n\n%@", label, body];
  NSString *preview = [[body stringByReplacingOccurrencesOfString:@"\n" withString:@" "]
      stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
  if (preview.length > 250) preview = [preview substringToIndex:250];
  return @{
    @"__typename" : @"Content",
    @"markdown" : markdown,
    @"preview" : preview,
    @"richtext" : RFArchiveRichText(body, label) ?: (id)NSNull.null,
    @"richtextMedia" : @[],
    @"translationInfo" : @{@"__typename" : @"TranslationInfo", @"isTranslated" : @NO, @"translatedLanguage" : NSNull.null},
  };
}

// A "Recovered" badge as a flair: typename "AuthorFlair" shows it by the author's name (in plain text,
// whatever its colour), "PostFlair" as a coloured tag on a post. Coloured with a flair template of its
// own, as communities' coloured flairs are.
static NSDictionary *RFArchiveBadge(NSString *typename) {
  NSString *text = @"Recovered", *richtext = @"[{\"e\":\"text\",\"t\":\"Recovered\"}]";
  return @{
    @"__typename" : typename,
    @"richtext" : richtext,
    @"text" : text,
    @"textColor" : @"LIGHT",
    @"type" : @"richtext",
    @"template" : @{
      @"__typename" : @"FlairTemplate",
      @"allowableContent" : @"ALL",
      @"backgroundRGBA" : @"#D93A00FF",
      @"id" : NSNull.null,
      @"isEditable" : @NO,
      @"isModOnly" : @NO,
      @"maxEmojis" : @10,
      @"richtext" : richtext,
      @"text" : text,
      @"textColor" : @"LIGHT",
      @"type" : @"richtext",
    },
  };
}

// The comment's author as Reddit describes one, from the archive's copy. nil when the archive
// doesn't have the name either.
static NSDictionary *RFArchiveAuthor(NSDictionary *copy) {
  NSString *name = copy[@"author"], *fullName = copy[@"author_fullname"];
  if (![name isKindOfClass:NSString.class] || ![fullName isKindOfClass:NSString.class] || !name.length ||
      [name isEqualToString:@"[deleted]"] || ![fullName hasPrefix:@"t2_"])
    return nil;
  NSString *prefixed = [@"u/" stringByAppendingString:name];
  return @{
    @"__typename" : @"Redditor",
    @"accountType" : @"USER",
    @"attributes" : @{
      @"__typename" : @"RedditorAttributes",
      @"redditHandleInfo" : @{@"__typename" : @"RedditorHandleInfo", @"displayName" : name, @"prefixedUsername" : prefixed, @"username" : name},
      @"redditorType" : @"USER",
      @"verificationStatus" : @"NONE",
    },
    @"displayName" : name,
    @"icon" : @{@"__typename" : @"MediaSource", @"url" : @"https://www.redditstatic.com/avatars/defaults/v2/avatar_default_1.png"},
    @"id" : fullName,
    @"isBlocked" : @NO,
    @"isCakeDayNow" : @NO,
    @"profile" : @{@"__typename" : @"Profile", @"isNsfw" : @NO, @"isQuarantined" : @NO},
  };
}

// A recovered comment's label. The app hides flair beside "[deleted]", so there the label has to say it's
// recovered instead of the badge.
static NSString *RFArchiveRecoveredLabel(NSString *label, NSDictionary *author) {
  return [author[@"__typename"] isEqual:@"DeletedRedditor"] ? [label stringByAppendingString:@" \u00b7 Recovered"] : label;
}

static BOOL RFArchiveIsRedditHost(NSString *host) {
  return [host isEqualToString:@"reddit.com"] || [host hasSuffix:@".reddit.com"];
}

// What a deleted post linked to, from the archive's copy: nil for a text post (or a link to itself),
// "link" for another site or another Reddit post (with the link, always http or https, in *link), or
// "image", "gallery" or "video" for its own media on Reddit (which Reddit deletes with the post).
static NSString *RFArchiveDeletedMedia(NSDictionary *copy, NSString **link) {
  if (link) *link = nil;
  if ([copy[@"is_self"] isEqual:@YES]) return nil;
  NSString *name = [copy[@"id"] isKindOfClass:NSString.class] ? copy[@"id"] : @"";
  // A crosspost links to the post it shares, which may still be there, whatever its media.
  NSString *parent = [copy[@"crosspost_parent"] isKindOfClass:NSString.class] ? copy[@"crosspost_parent"] : nil;
  if ([parent hasPrefix:@"t3_"] && parent.length > 3 && ![[parent substringFromIndex:3] isEqualToString:name]) {
    if (link) *link = [NSString stringWithFormat:@"https://www.reddit.com/comments/%@/", [parent substringFromIndex:3]];
    return @"link";
  }
  NSString *url = [copy[@"url"] isKindOfClass:NSString.class] ? RFUnescaped(copy[@"url"]) : nil;
  // Reddit keeps links to its own pages without the site.
  if ([url hasPrefix:@"/"] && ![url hasPrefix:@"//"]) url = [@"https://www.reddit.com" stringByAppendingString:url];
  NSURL *parsed = url ? [NSURL URLWithString:url] : nil;
  NSString *scheme = parsed.scheme.lowercaseString, *host = parsed.host.lowercaseString;
  BOOL web = host.length && ([scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"]);
  NSArray *path = [parsed.path componentsSeparatedByString:@"/"];
  // The post ID after a part of the path ("comments", "gallery", "poll"), if there is one.
  NSString *(^idAfter)(NSString *) = ^NSString *(NSString *part) {
    NSUInteger index = [path indexOfObject:part];
    return index != NSNotFound && index + 1 < path.count ? path[index + 1] : nil;
  };
  BOOL reddit = web && RFArchiveIsRedditHost(host);
  NSString *gallery = reddit ? idAfter(@"gallery") : nil;
  if ([copy[@"is_gallery"] isEqual:@YES] || (gallery && [gallery isEqualToString:name])) return @"gallery";
  if ([copy[@"is_video"] isEqual:@YES] || [host isEqualToString:@"v.redd.it"]) return @"video";
  if ([copy[@"is_reddit_media_domain"] isEqual:@YES] || [host isEqualToString:@"i.redd.it"] || [host isEqualToString:@"preview.redd.it"] ||
      [host isEqualToString:@"i.reddituploads.com"])
    return @"image";
  if (!web) return nil;
  // A link to itself (how Reddit fills in a text post's or poll's link) isn't one.
  if (name.length && reddit && ([idAfter(@"comments") isEqualToString:name] || [idAfter(@"poll") isEqualToString:name])) return nil;
  if (name.length && [host isEqualToString:@"redd.it"] && path.count > 1 && [path[1] isEqualToString:name]) return nil;
  if (link) *link = parsed.absoluteString;
  return @"link";
}

// A post its author deleted can't be filled in on its own page (Reddit sends almost nothing of it, not
// even its community's details), so the archive's copy is shown as the first comment instead: pinned,
// locked and badged, by its author, with the title and text. Made from a comment of the same answer
// when there is one, so it has every field the app reads.
static NSDictionary *RFArchiveDeletedPostComment(NSDictionary *post, NSDictionary *copy, NSDictionary *template) {
  NSString *name = [post[@"id"] isKindOfClass:NSString.class] ? post[@"id"] : nil;
  NSString *title = [copy[@"title"] isKindOfClass:NSString.class] ? copy[@"title"] : nil;
  if (![name hasPrefix:@"t3_"] || !title.length || [title isEqualToString:@"[deleted by user]"]) return nil;
  NSMutableString *body = [NSMutableString stringWithFormat:@"**%@**", RFUnescaped(title)];
  NSString *text = [copy[@"selftext"] isKindOfClass:NSString.class] ? copy[@"selftext"] : nil;
  if (!RFArchiveIsPlaceholder(text)) [body appendFormat:@"\n\n%@", RFUnescaped(text)];
  NSString *link = nil;
  NSString *media = RFArchiveDeletedMedia(copy, &link);
  if (link) [body appendFormat:@"\n\n%@", link];
  else if (media) [body appendString:[media isEqualToString:@"gallery"] ? @"\n\nThe images were deleted with the post."
                                     : [media isEqualToString:@"video"] ? @"\n\nThe video was deleted with the post."
                                                                        : @"\n\nThe image was deleted with the post."];
  NSDictionary *author = RFArchiveAuthor(copy) ?: RFArchiveUnknownAuthor();
  NSDictionary *content = RFArchiveContent(body, RFArchiveRecoveredLabel(@"Deleted post", author));
  NSMutableDictionary *comment = [template isKindOfClass:NSDictionary.class] ? [template mutableCopy] : [NSMutableDictionary dictionary];
  [comment addEntriesFromDictionary:@{
    @"__typename" : @"Comment",
    @"annotations" : @{@"__typename" : @"CommentAnnotations", @"references" : @[], @"richtext" : content[@"richtext"]},
    @"authorCommunityBadge" : NSNull.null,
    @"authorFlair" : RFArchiveBadge(@"AuthorFlair"),
    @"authorInfo" : author,
    @"awardings" : @[],
    @"commentPrivateInfo" : NSNull.null,
    @"commentStats" : NSNull.null,
    @"content" : content,
    @"createdAt" : post[@"createdAt"] ?: (id)NSNull.null,
    @"distinguishedAs" : NSNull.null,
    @"editedAt" : NSNull.null,
    @"id" : [@"t1_rf" stringByAppendingString:[name substringFromIndex:3]],
    @"initiallyCollapsedReason" : NSNull.null,
    @"isAdminTakedown" : @NO,
    @"isArchived" : @YES,
    @"isCommercialCommunication" : @NO,
    @"isGildable" : @NO,
    @"isInitiallyCollapsed" : @NO,
    @"isLocked" : @YES,
    @"isOP" : @YES,
    @"isOwnComment" : @NO,
    @"isRemoved" : @NO,
    @"isSaved" : @NO,
    @"isScoreHidden" : @YES, // it isn't a real comment, so it can't be voted on
    @"isStickied" : @YES,
    @"isTranslatable" : @NO,
    @"permalink" : post[@"permalink"] ?: @"",
    @"removedByCategory" : NSNull.null,
    @"score" : [copy[@"score"] isKindOfClass:NSNumber.class] ? copy[@"score"] : @0,
    @"tombstone" : NSNull.null,
    @"voteState" : @"NONE",
  }];
  return @{@"__typename" : @"CommentTree", @"childCount" : @0, @"depth" : @0, @"more" : NSNull.null, @"node" : comment,
           @"parentId" : NSNull.null};
}

// Reddit's time format, "2026-11-29T17:16:45.001000+0000", from seconds since 1970.
static NSString *RFArchiveDate(id createdUTC) {
  static NSDateFormatter *formatter;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    formatter = [NSDateFormatter new];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    formatter.dateFormat = @"yyyy-MM-dd'T'HH:mm:ss.SSSSSSZ";
  });
  double seconds = [createdUTC respondsToSelector:@selector(doubleValue)] ? [createdUTC doubleValue] : 0;
  if (seconds <= 0) return nil;
  @synchronized(formatter) {
    return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:seconds]];
  }
}

// A comment its author deleted (a DeletedComment) as a whole comment again, from the archive's copy:
// made from a live comment of the same answer, so it has every field the app reads, with everything
// that belongs to that comment replaced. nil without a template, or when the archive only has it
// deleted too.
static NSDictionary *RFArchiveDeletedCommentWhole(NSDictionary *deleted, NSDictionary *copy, NSDictionary *template) {
  NSString *name = deleted[@"id"], *body = copy[@"body"];
  if (![template isKindOfClass:NSDictionary.class] || ![name isKindOfClass:NSString.class] || RFArchiveIsPlaceholder(body)) return nil;
  NSDictionary *author = RFArchiveAuthor(copy) ?: RFArchiveUnknownAuthor();
  NSDictionary *content = RFArchiveContent(RFUnescaped(body), RFArchiveRecoveredLabel(RFArchiveReason(deleted), author));
  NSString *permalink = [copy[@"permalink"] isKindOfClass:NSString.class] ? copy[@"permalink"] : nil;
  NSString *createdAt = RFArchiveDate(copy[@"created_utc"]);
  if (!createdAt) return nil;
  NSMutableDictionary *comment = [template mutableCopy];
  [comment addEntriesFromDictionary:@{
    @"__typename" : @"Comment",
    @"annotations" : @{@"__typename" : @"CommentAnnotations", @"references" : @[], @"richtext" : content[@"richtext"]},
    @"authorCommunityBadge" : NSNull.null,
    @"authorFlair" : RFArchiveBadge(@"AuthorFlair"),
    @"authorInfo" : author,
    @"awardings" : @[],
    @"commentPrivateInfo" : NSNull.null,
    @"commentStats" : NSNull.null,
    @"content" : content,
    @"createdAt" : createdAt,
    @"distinguishedAs" : NSNull.null,
    @"editedAt" : NSNull.null,
    @"id" : name,
    @"initiallyCollapsedReason" : NSNull.null,
    @"isAdminTakedown" : @NO,
    // Archived goes with the post (it's too old to reply to), so the live comment's is right.
    @"isArchived" : [template[@"isArchived"] isKindOfClass:NSNumber.class] ? template[@"isArchived"] : @NO,
    @"isCommercialCommunication" : @NO,
    @"isGildable" : @NO,
    @"isInitiallyCollapsed" : @NO,
    @"isLocked" : @([copy[@"locked"] isEqual:@YES]),
    @"isOP" : @([copy[@"is_submitter"] isEqual:@YES]),
    @"isOwnComment" : @NO,
    @"isRemoved" : @NO,
    @"isSaved" : @NO,
    @"isScoreHidden" : @NO,
    @"isStickied" : @NO,
    @"isTranslatable" : @NO,
    @"moderationInfo" : NSNull.null,
    @"permalink" : permalink ?: @"",
    @"removedByCategory" : NSNull.null,
    @"score" : [copy[@"score"] isKindOfClass:NSNumber.class] ? copy[@"score"] : @0,
    @"tombstone" : NSNull.null,
    @"voteState" : @"NONE",
  }];
  return comment;
}

// The first live comment in the answer, to make deleted ones from.
static NSDictionary *RFArchiveCommentTemplate(id json) {
  __block NSDictionary *template = nil;
  RFArchiveEachItem(json, ^(NSMutableDictionary *item) {
    if (!template && [item[@"__typename"] isEqual:@"Comment"] && [item[@"authorInfo"] isKindOfClass:NSDictionary.class] &&
        [item[@"content"] isKindOfClass:NSDictionary.class])
      template = [item copy];
  });
  return template;
}

// Puts that comment first in a deleted post's comments, on the first page of them.
static BOOL RFArchiveAddDeletedPostComment(id json, NSDictionary *archived) {
  NSMutableDictionary *post = [json isKindOfClass:NSDictionary.class] && [json[@"data"] isKindOfClass:NSDictionary.class]
                                  ? json[@"data"][@"postInfoById"]
                                  : nil;
  if (![post isKindOfClass:NSMutableDictionary.class] || ![post[@"__typename"] isEqual:@"DeletedSubredditPost"]) return NO;
  NSMutableDictionary *forest = [post[@"commentForest"] isKindOfClass:NSMutableDictionary.class] ? post[@"commentForest"] : nil;
  NSMutableArray *trees = [forest[@"trees"] isKindOfClass:NSMutableArray.class] ? forest[@"trees"] : nil;
  NSDictionary *copy = [post[@"id"] isKindOfClass:NSString.class] ? archived[post[@"id"]] : nil;
  if (!trees || ![copy isKindOfClass:NSDictionary.class]) return NO;
  NSDictionary *template = nil;
  for (NSDictionary *tree in trees)
    if ([tree isKindOfClass:NSDictionary.class] && [tree[@"node"] isKindOfClass:NSDictionary.class] &&
        [tree[@"node"][@"__typename"] isEqual:@"Comment"]) {
      template = tree[@"node"];
      break;
    }
  NSDictionary *tree = RFArchiveDeletedPostComment(post, copy, template);
  if (!tree) return NO;
  [trees insertObject:tree atIndex:0];
  return YES;
}

#pragma mark - A post its author deleted, as a real post

// The post on a post page's answer, when it's one its author deleted.
static NSDictionary *RFArchiveDeletedPagePost(id json) {
  NSDictionary *post = [json isKindOfClass:NSDictionary.class] && [json[@"data"] isKindOfClass:NSDictionary.class]
                           ? json[@"data"][@"postInfoById"]
                           : nil;
  return [post isKindOfClass:NSDictionary.class] && [post[@"__typename"] isEqual:@"DeletedSubredditPost"] ? post : nil;
}

NSDictionary<NSString *, NSString *> *RFArchiveDeletedPostCommunity(NSData *data) {
  if (!data.length) return nil;
  NSDictionary *post = RFArchiveDeletedPagePost([NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]);
  NSDictionary *community = [post[@"subreddit"] isKindOfClass:NSDictionary.class] ? post[@"subreddit"] : nil;
  NSString *identifier = community[@"id"], *name = community[@"name"];
  if (![identifier isKindOfClass:NSString.class] || ![identifier hasPrefix:@"t5_"] || ![name isKindOfClass:NSString.class] || !name.length)
    return nil;
  NSString *postName = [post[@"id"] isKindOfClass:NSString.class] ? post[@"id"] : @"";
  return @{@"id" : identifier, @"name" : name, @"post" : postName};
}

NSDictionary *RFArchiveLivePostTemplate(NSData *data, NSString *communityId) {
  if (!data.length || !communityId.length) return nil;
  id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
  NSDictionary *post = [json isKindOfClass:NSDictionary.class] && [json[@"data"] isKindOfClass:NSDictionary.class]
                           ? json[@"data"][@"postInfoById"]
                           : nil;
  if (![post isKindOfClass:NSDictionary.class] || ![post[@"__typename"] isEqual:@"SubredditPost"]) return nil;
  NSDictionary *community = post[@"subreddit"];
  // A whole post of that community, as Reddit shows a live one: its community in full, and nothing taken away.
  if (![community isKindOfClass:NSDictionary.class] || ![community[@"id"] isEqual:communityId] || community.count < 8 ||
      ![community[@"name"] isKindOfClass:NSString.class] || ![community[@"name"] length] ||
      ![post[@"authorInfo"] isKindOfClass:NSDictionary.class] || ![post[@"outboundLink"] isKindOfClass:NSDictionary.class] ||
      [post[@"removedByCategory"] isKindOfClass:NSString.class] || [post[@"commentForest"] isKindOfClass:NSDictionary.class])
    return nil;
  return post;
}

static id RFArchiveMutableCopy(id object) {
  if (!object || object == NSNull.null) return object;
  NSData *data = [NSJSONSerialization dataWithJSONObject:@[ object ] options:0 error:NULL];
  NSArray *copy = data ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:NULL] : nil;
  return copy.firstObject;
}

// The author as the live post describes its own, with the archive's name and ID and the default avatar.
static id RFArchivePostAuthor(NSDictionary *copy, NSDictionary *liveAuthor) {
  NSDictionary *plain = RFArchiveAuthor(copy);
  if (!plain) return NSNull.null; // Reddit sends a deleted post's author as null too
  NSMutableDictionary *author = [liveAuthor isKindOfClass:NSDictionary.class] ? RFArchiveMutableCopy(liveAuthor) : nil;
  if (!author) return plain;
  NSString *name = plain[@"displayName"];
  author[@"id"] = plain[@"id"];
  author[@"displayName"] = name;
  author[@"accountType"] = @"USER";
  author[@"isBlocked"] = @NO;
  author[@"isCakeDayNow"] = @NO;
  if (author[@"profileExemptedExperiments"]) author[@"profileExemptedExperiments"] = @[];
  if (author[@"snoovatarIcon"]) author[@"snoovatarIcon"] = NSNull.null;
  if (author[@"icon"]) author[@"icon"] = plain[@"icon"];
  NSMutableDictionary *attributes = [author[@"attributes"] isKindOfClass:NSMutableDictionary.class] ? author[@"attributes"] : nil;
  NSMutableDictionary *handle = [attributes[@"redditHandleInfo"] isKindOfClass:NSMutableDictionary.class] ? attributes[@"redditHandleInfo"] : nil;
  if (handle) [handle addEntriesFromDictionary:plain[@"attributes"][@"redditHandleInfo"]];
  if (attributes[@"redditorType"]) attributes[@"redditorType"] = @"USER";
  if (attributes[@"verificationStatus"]) attributes[@"verificationStatus"] = @"NONE";
  NSMutableDictionary *profile = [author[@"profile"] isKindOfClass:NSMutableDictionary.class] ? author[@"profile"] : nil;
  if (profile[@"isNsfw"]) profile[@"isNsfw"] = @NO;
  NSMutableDictionary *styles = [profile[@"styles"] isKindOfClass:NSMutableDictionary.class] ? profile[@"styles"] : nil;
  if (styles[@"legacyIcon"]) styles[@"legacyIcon"] = plain[@"icon"];
  if (styles[@"legacyPrimaryColor"]) styles[@"legacyPrimaryColor"] = NSNull.null;
  return author;
}

// A post its author deleted, made into a whole post from a live post of the same community (which has
// every field the app needs, and the community in full): what Reddit still says about the post (its
// ID, link, time, comment count), the archive's title, text and author, and everything else plain and
// locked, so nothing of the live post shows. A link to another site is kept as a link post.
static NSDictionary *RFArchiveRealPost(NSDictionary *deleted, NSDictionary *copy, NSDictionary *live) {
  NSString *name = [deleted[@"id"] isKindOfClass:NSString.class] ? deleted[@"id"] : nil;
  NSString *title = [copy[@"title"] isKindOfClass:NSString.class] ? copy[@"title"] : nil;
  NSString *permalink = [deleted[@"permalink"] isKindOfClass:NSString.class] ? deleted[@"permalink"] : nil;
  NSDictionary *community = [live[@"subreddit"] isKindOfClass:NSDictionary.class] ? live[@"subreddit"] : nil;
  NSString *communityName = [community[@"name"] isKindOfClass:NSString.class] ? community[@"name"] : nil;
  if (![name hasPrefix:@"t3_"] || name.length < 4 || !title.length || [title isEqualToString:@"[deleted by user]"] || !communityName.length)
    return nil;
  // Reddit leaves the link out unless the app asks for it: made the way Reddit makes one.
  if (![permalink hasPrefix:@"/"]) permalink = [NSString stringWithFormat:@"/r/%@/comments/%@/", communityName, [name substringFromIndex:3]];
  NSMutableDictionary *post = RFArchiveMutableCopy(live);
  if (![post isKindOfClass:NSMutableDictionary.class]) return nil;

  NSMutableString *body = [NSMutableString string];
  NSString *text = [copy[@"selftext"] isKindOfClass:NSString.class] ? copy[@"selftext"] : nil;
  if (!RFArchiveIsPlaceholder(text)) [body appendString:RFUnescaped(text)];
  // A link to another site makes it a link post again. Reddit deletes its own images and videos with
  // the post, so for those the text just says so.
  NSString *link = nil;
  NSString *media = RFArchiveDeletedMedia(copy, &link);
  NSURL *linkURL = link ? [NSURL URLWithString:link] : nil;
  NSString *linkDomain = [linkURL.host.lowercaseString hasPrefix:@"www."] ? [linkURL.host.lowercaseString substringFromIndex:4] : linkURL.host.lowercaseString;
  if (!linkDomain.length) link = nil;
  NSString *gone = [media isEqualToString:@"gallery"] ? @"The images were deleted with the post."
                   : [media isEqualToString:@"video"] ? @"The video was deleted with the post."
                   : [media isEqualToString:@"image"] ? @"The image was deleted with the post."
                                                      : nil;
  if (gone) [body appendFormat:@"%@%@", body.length ? @"\n\n" : @"", gone];
  NSMutableDictionary *content = [RFArchiveContent(body, @"Deleted") mutableCopy];
  // Only the fields the live post's content has.
  if ([post[@"content"] isKindOfClass:NSDictionary.class])
    for (NSString *key in [content allKeys])
      if (!post[@"content"][key]) [content removeObjectForKey:key];

  NSString *url = link ?: [@"https://www.reddit.com" stringByAppendingString:permalink];
  NSMutableDictionary *outbound = [post[@"outboundLink"] isKindOfClass:NSMutableDictionary.class] ? post[@"outboundLink"] : nil;
  outbound[@"url"] = url;
  NSMutableDictionary *stats = [post[@"postStats"] isKindOfClass:NSMutableDictionary.class] ? post[@"postStats"] : nil;
  for (NSString *key in [stats allKeys])
    if ([stats[key] isKindOfClass:NSNumber.class]) stats[key] = @0;
  NSMutableDictionary *privateStats = [post[@"postStatsPrivate"] isKindOfClass:NSMutableDictionary.class] ? post[@"postStatsPrivate"] : nil;
  for (NSString *key in [privateStats allKeys])
    if (![key isEqualToString:@"__typename"]) privateStats[key] = NSNull.null;
  NSNumber *score = [copy[@"score"] isKindOfClass:NSNumber.class] ? copy[@"score"] : @0;
  NSNumber *ratio = [copy[@"upvote_ratio"] isKindOfClass:NSNumber.class] ? copy[@"upvote_ratio"] : @1;

  // From Reddit's deleted post, as it still describes it.
  for (NSString *key in @[ @"id", @"createdAt", @"editedAt", @"commentCount", @"discussionType", @"suggestedCommentSort" ])
    post[key] = deleted[key] ?: (id)NSNull.null;
  post[@"permalink"] = permalink;
  if (![post[@"commentCount"] isKindOfClass:NSNumber.class]) post[@"commentCount"] = @0;
  if (![post[@"discussionType"] isKindOfClass:NSString.class]) post[@"discussionType"] = @"COMMENT";
  // From the archive.
  post[@"title"] = RFUnescaped(title);
  post[@"content"] = content;
  post[@"authorInfo"] = RFArchivePostAuthor(copy, live[@"authorInfo"]);
  post[@"score"] = score;
  post[@"upvoteRatio"] = ratio;
  post[@"isNsfw"] = @([copy[@"over_18"] isEqual:@YES]);
  post[@"isSpoiler"] = @([copy[@"spoiler"] isEqual:@YES]);
  // Plain, locked and recovered. The archived flag makes the app say votes and comments can't be added.
  [post addEntriesFromDictionary:@{
    @"__typename" : @"SubredditPost",
    @"authorCommunityBadge" : NSNull.null,
    @"authorFlair" : NSNull.null,
    @"authorOnlyInfo" : NSNull.null,
    @"automatedFeedback" : NSNull.null,
    @"awardings" : @[],
    @"crosspostCount" : NSNull.null,
    @"crosspostRoot" : NSNull.null,
    @"crowdControlLevel" : @"OFF",
    @"devvit" : NSNull.null,
    @"distinguishedAs" : NSNull.null,
    @"domain" : link ? linkDomain : [@"self." stringByAppendingString:communityName],
    @"flair" : RFArchiveBadge(@"PostFlair"),
    @"gallery" : NSNull.null,
    @"isActiveComments" : @NO,
    @"isArchived" : @YES,
    @"isAuthorBlocked" : @NO,
    @"isCommercialCommunication" : @NO,
    @"isContestMode" : @NO,
    @"isCreatedFromAdsUi" : @NO,
    @"isCrosspostable" : @NO,
    @"isCrowdControlFilterEnabled" : @NO,
    @"isFollowed" : @NO,
    @"isGildable" : @NO,
    @"isHidden" : @NO,
    @"isLocked" : @YES,
    @"isOriginalContent" : @NO,
    @"isOwnPost" : @NO,
    @"isPollIncluded" : @NO,
    @"isSaved" : @NO,
    @"isScoreHidden" : @NO,
    @"isSelfPost" : @(link == nil),
    @"isStickied" : @NO,
    @"isTextEditable" : @NO,
    @"isThumbnailEnabled" : @NO,
    @"isTranslatable" : @NO,
    @"isTranslated" : @NO,
    @"languageCode" : NSNull.null,
    @"linkedComment" : NSNull.null,
    @"liveCommentsWebsocket" : NSNull.null,
    @"media" : NSNull.null,
    @"moderationInfo" : NSNull.null,
    @"poll" : NSNull.null,
    @"postEventInfo" : NSNull.null,
    @"removedByCategory" : NSNull.null,
    @"thumbnail" : NSNull.null,
    @"tombstone" : NSNull.null,
    @"translatedLanguage" : NSNull.null,
    @"trend" : NSNull.null,
    @"url" : url,
    @"voteState" : @"NONE",
  }];
  return post;
}

NSData *RFArchiveRestored(NSData *data, NSDictionary<NSString *, NSDictionary *> *archived) {
  return RFArchiveRestoredPage(data, archived, YES);
}

NSData *RFArchiveRestoredPage(NSData *data, NSDictionary<NSString *, NSDictionary *> *archived, BOOL firstPage) {
  return RFArchiveRestoredPostPage(data, archived, firstPage, nil, NO);
}

BOOL RFArchiveCanShowWhole(NSData *data, NSDictionary *copy, NSDictionary *livePost) {
  if (!data.length || ![copy isKindOfClass:NSDictionary.class] || ![livePost isKindOfClass:NSDictionary.class]) return NO;
  NSDictionary *deleted = RFArchiveDeletedPagePost([NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]);
  return deleted && RFArchiveRealPost(deleted, copy, livePost) != nil;
}

NSData *RFArchiveRestoredPostPage(NSData *data, NSDictionary<NSString *, NSDictionary *> *archived, BOOL firstPage, NSDictionary *livePost,
                                  BOOL postAnswer) {
  if (!data.length || !archived.count) return nil;
  id json = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:NULL];
  if (!json) return nil;
  NSSet *authorErrors = RFArchiveAuthorErrorNodes(json); // before posts are dropped and the paths move
  __block BOOL changed = RFArchiveDropDeletedPosts(json, archived);
  // A post its author deleted, on its own page: with a live post of its community to copy (only given
  // when it can be made whole, the same for both answers), the post answer gets the whole post, and the
  // comments answer, which holds the post too, is left as Reddit sent it (which keeps the comments
  // locked). Without one, its archived copy is pinned as the first comment.
  NSDictionary *deleted = RFArchiveDeletedPagePost(json);
  NSDictionary *deletedCopy = [deleted[@"id"] isKindOfClass:NSString.class] ? archived[deleted[@"id"]] : nil;
  NSDictionary *realPost = nil;
  if (deleted && livePost && [deletedCopy isKindOfClass:NSDictionary.class]) {
    realPost = postAnswer && !deleted[@"commentForest"] ? RFArchiveRealPost(deleted, deletedCopy, livePost) : nil;
    if (realPost) {
      json[@"data"][@"postInfoById"] = realPost;
      changed = YES;
    }
  } else if (firstPage) {
    changed |= RFArchiveAddDeletedPostComment(json, archived);
  }
  NSDictionary *commentTemplate = RFArchiveCommentTemplate(json);
  RFArchiveEachItem(json, ^(NSMutableDictionary *item) {
    if ([item[@"__typename"] isEqual:@"DeletedSubredditPost"]) return; // nothing to fill in
    if (item == realPost) return; // made whole already (its author can be null, which looks deleted)
    NSString *name = RFArchiveMissingName(item, authorErrors);
    NSDictionary *copy = name ? archived[name] : nil;
    if (![copy isKindOfClass:NSDictionary.class]) return;
    if ([item[@"__typename"] isEqual:@"DeletedComment"]) {
      NSDictionary *whole = RFArchiveDeletedCommentWhole(item, copy, commentTemplate);
      if (!whole || ![item isKindOfClass:NSMutableDictionary.class]) return;
      [item removeAllObjects];
      [item addEntriesFromDictionary:whole];
      changed = YES;
      return;
    }
    NSString *label = RFArchiveReason(item); // the badge says it's recovered
    if ([item[@"__typename"] isEqual:@"Comment"]) {
      NSString *body = copy[@"body"];
      if (RFArchiveIsPlaceholder(body)) return; // the archive only has it removed too
      if (![item[@"authorInfo"] isKindOfClass:NSDictionary.class]) item[@"authorInfo"] = RFArchiveAuthor(copy) ?: RFArchiveUnknownAuthor();
      item[@"content"] = RFArchiveContent(RFUnescaped(body), RFArchiveRecoveredLabel(label, item[@"authorInfo"]));
      item[@"isRemoved"] = @NO;
    } else {
      NSString *title = copy[@"title"], *text = copy[@"selftext"];
      if (![title isKindOfClass:NSString.class] || !title.length || [title hasPrefix:@"[ Removed"] || [title isEqualToString:@"[deleted by user]"]) return;
      item[@"title"] = RFUnescaped(title);
      // A link or image post keeps Reddit's (empty) text: only the label is added.
      item[@"content"] = RFArchiveContent(RFArchiveIsPlaceholder(text) ? @"" : RFUnescaped(text), label);
    }
    // Reddit's app shows it as removed whenever it says who removed it.
    item[@"removedByCategory"] = NSNull.null;
    if (![item[@"authorInfo"] isKindOfClass:NSDictionary.class]) item[@"authorInfo"] = RFArchiveAuthor(copy) ?: (id)NSNull.null;
    // The badge: a post's coloured tag when it has none of its own, otherwise author flair (which the
    // app shows as plain text by the name). Not Reddit's achievement badges: since Reddit 2026.49.0
    // the app shows every one of them as "Top Contributor", whatever its label and icon.
    if (RFArchiveIsPost(item) && ![item[@"flair"] isKindOfClass:NSDictionary.class]) item[@"flair"] = RFArchiveBadge(@"PostFlair");
    else item[@"authorFlair"] = RFArchiveBadge(@"AuthorFlair");
    changed = YES;
  });
  return changed ? [NSJSONSerialization dataWithJSONObject:json options:0 error:NULL] : nil;
}

NSData *RFArchiveLabelled(NSData *data, NSSet<NSString *> *names) {
  if (!data.length || !names.count) return nil;
  id json = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:NULL];
  if (!json) return nil;
  NSSet *authorErrors = RFArchiveAuthorErrorNodes(json);
  __block BOOL changed = NO;
  RFArchiveEachItem(json, ^(NSMutableDictionary *item) {
    if (![item[@"__typename"] isEqual:@"Comment"]) return;
    NSString *name = RFArchiveMissingName(item, authorErrors);
    if (!name || ![names containsObject:name]) return;
    NSString *label = [RFArchiveReason(item) stringByAppendingString:@" \u00b7 Not in the archive"];
    NSMutableDictionary *content = [RFArchiveContent(@"", label) mutableCopy];
    content[@"markdown"] = [NSString stringWithFormat:@"*%@*", label];
    content[@"preview"] = label;
    item[@"content"] = content;
    if (![item[@"authorInfo"] isKindOfClass:NSDictionary.class]) item[@"authorInfo"] = RFArchiveUnknownAuthor();
    // As for a restored one: otherwise the app shows its own notice instead.
    item[@"isRemoved"] = @NO;
    item[@"removedByCategory"] = NSNull.null;
    changed = YES;
  });
  return changed ? [NSJSONSerialization dataWithJSONObject:json options:0 error:NULL] : nil;
}

#pragma mark - The archive

static NSURLSession *RFArchiveSession(void) {
  static NSURLSession *session;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.timeoutIntervalForRequest = kRFArchiveDeadline;
    config.HTTPAdditionalHeaders = @{@"User-Agent" : @"RedditFilter"};
    session = [NSURLSession sessionWithConfiguration:config];
  });
  return session;
}

// {full name: the archive's copy, or the time it said it doesn't have it}.
static NSCache *RFArchiveCache(void) {
  static NSCache *cache;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    cache = [NSCache new];
    cache.countLimit = 5000;
  });
  return cache;
}

// What's remembered about a name: the copy, the time when the archive recently didn't have it, or nil.
static id RFArchiveRemembered(NSString *name) {
  id cached = [name isKindOfClass:NSString.class] ? [RFArchiveCache() objectForKey:name] : nil;
  if ([cached isKindOfClass:NSDate.class] && fabs([cached timeIntervalSinceNow]) > kRFArchiveAbsentFor) return nil;
  return cached;
}

NSDictionary<NSString *, NSDictionary *> *RFArchiveCachedCopies(NSArray<NSString *> *names) {
  NSMutableDictionary *copies = [NSMutableDictionary dictionary];
  for (NSString *name in names) {
    id cached = RFArchiveRemembered(name);
    if ([cached isKindOfClass:NSDictionary.class]) copies[name] = cached;
  }
  return copies;
}

NSSet<NSString *> *RFArchiveWithoutCopy(NSArray<NSString *> *names) {
  NSMutableSet *without = [NSMutableSet set];
  for (NSString *name in names) {
    id cached = RFArchiveRemembered(name);
    if ([cached isKindOfClass:NSDate.class] ||
        ([cached isKindOfClass:NSDictionary.class] && [name hasPrefix:@"t1_"] && RFArchiveIsPlaceholder(cached[@"body"])))
      [without addObject:name];
  }
  return without;
}

static NSDate *gRFArchiveWaitUntil; // the archive said to wait (or failed): don't ask before this

static void (*_Atomic gRFArchiveObserver)(RFArchiveEvent, NSUInteger);

void RFArchiveSetObserver(void (*observer)(RFArchiveEvent event, NSUInteger count)) { gRFArchiveObserver = observer; }

void RFArchiveNote(RFArchiveEvent event, NSUInteger count) {
  void (*observer)(RFArchiveEvent, NSUInteger) = gRFArchiveObserver;
  if (observer && count) observer(event, count);
}

static BOOL RFArchiveWaiting(void) {
  @synchronized(RFArchiveCache()) {
    return gRFArchiveWaitUntil && gRFArchiveWaitUntil.timeIntervalSinceNow > 0;
  }
}

static void RFArchiveWait(NSHTTPURLResponse *response) {
  double seconds = [[response valueForHTTPHeaderField:@"X-RateLimit-Reset"] doubleValue];
  if (seconds <= 0 || seconds > 600) seconds = 60;
  @synchronized(RFArchiveCache()) {
    gRFArchiveWaitUntil = [NSDate dateWithTimeIntervalSinceNow:seconds];
  }
}

// Asks the archive for one kind ("comments" or "posts") of full names, all with the same prefix.
// Only a rate limit or a failing server makes it wait: not its 422 ("Timeout. Maybe slow down a bit"),
// which it gives when it's busy.
static BOOL RFArchiveShouldWait(NSHTTPURLResponse *http) {
  return http.statusCode == 429 || http.statusCode >= 500;
}

NSNotificationName const RFArchiveStatusDidChangeNotification = @"RFArchiveStatusDidChange";
static RFArchiveStatus gRFArchiveStatus;

RFArchiveStatus RFArchiveCurrentStatus(void) {
  @synchronized(RFArchiveCache()) {
    return gRFArchiveStatus;
  }
}

RFArchiveStatus RFArchiveStatusAfter(RFArchiveStatus previous, NSInteger httpStatus, NSError *error, BOOL answered) {
  if (answered) return RFArchiveStatusAnswering;
  if (error) {
    // Only the errors that are about the archive, not this device's connection.
    BOOL archive = [error.domain isEqualToString:NSURLErrorDomain] &&
                   (error.code == NSURLErrorTimedOut || error.code == NSURLErrorCannotConnectToHost || error.code == NSURLErrorBadServerResponse);
    return archive ? RFArchiveStatusNotAnswering : previous;
  }
  return httpStatus == 422 || httpStatus == 429 ? RFArchiveStatusAnswering : RFArchiveStatusNotAnswering;
}

// How a request to the archive went, for its status in the settings and for Diagnostics.
static void RFArchiveNoteAnswer(NSHTTPURLResponse *http, NSError *error, BOOL answered) {
  BOOL changed;
  @synchronized(RFArchiveCache()) {
    RFArchiveStatus status = RFArchiveStatusAfter(gRFArchiveStatus, http.statusCode, error, answered);
    changed = status != gRFArchiveStatus;
    gRFArchiveStatus = status;
  }
  if (changed)
    dispatch_async(dispatch_get_main_queue(), ^{
      [NSNotificationCenter.defaultCenter postNotificationName:RFArchiveStatusDidChangeNotification object:nil];
    });
  RFArchiveNote(answered                                                 ? RFArchiveEventAnswered
                : RFArchiveShouldWait(http)                              ? RFArchiveEventLimited
                : http.statusCode == 422 || error.code == NSURLErrorTimedOut ? RFArchiveEventBusy
                                                                         : RFArchiveEventFailed,
                1);
}

static void RFArchiveLookUp(NSString *kind, NSArray<NSString *> *names, void (^done)(NSDictionary<NSString *, NSDictionary *> *found)) {
  NSString *prefix = [kind isEqualToString:@"posts"] ? @"t3_" : @"t1_";
  NSMutableArray *bare = [NSMutableArray array];
  for (NSString *name in names) [bare addObject:[name substringFromIndex:3]];
  NSURLComponents *components = [NSURLComponents componentsWithString:[kRFArchiveURL stringByAppendingFormat:@"%@/ids", kind]];
  components.queryItems = @[ [NSURLQueryItem queryItemWithName:@"ids" value:[bare componentsJoinedByString:@","]] ];
  [[RFArchiveSession() dataTaskWithURL:components.URL
                     completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                       NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)response : nil;
                       if (error || http.statusCode != 200) {
                         // Rate limited or failing: leave it alone for a while. A timeout (ours, or
                         // its "slow down" 422) is simply tried again next time.
                         if (RFArchiveShouldWait(http)) RFArchiveWait(http);
                         RFArchiveNoteAnswer(http, error, NO);
                         return done(nil);
                       }
                       id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
                       NSArray *items = [json isKindOfClass:NSDictionary.class] ? json[@"data"] : nil;
                       RFArchiveNoteAnswer(http, error, [items isKindOfClass:NSArray.class]);
                       if (![items isKindOfClass:NSArray.class]) return done(nil);
                       NSMutableDictionary *found = [NSMutableDictionary dictionary];
                       for (NSDictionary *item in items) {
                         NSString *identifier = [item isKindOfClass:NSDictionary.class] ? item[@"id"] : nil;
                         if ([identifier isKindOfClass:NSString.class] && identifier.length)
                           found[[prefix stringByAppendingString:identifier]] = item;
                       }
                       // Remember what it didn't have too, so it isn't asked again straight away.
                       NSDate *now = [NSDate date];
                       for (NSString *name in names) [RFArchiveCache() setObject:found[name] ?: (id)now forKey:name];
                       done(found);
                     }] resume];
}

void RFArchiveFetch(NSArray<NSString *> *names, void (^completion)(NSDictionary<NSString *, NSDictionary *> *found)) {
  NSMutableDictionary *found = [NSMutableDictionary dictionary];
  NSMutableArray *comments = [NSMutableArray array], *posts = [NSMutableArray array];
  for (NSString *name in names) {
    if (![name isKindOfClass:NSString.class] || name.length < 4 || !([name hasPrefix:@"t1_"] || [name hasPrefix:@"t3_"])) continue;
    id cached = RFArchiveRemembered(name);
    if ([cached isKindOfClass:NSDictionary.class]) found[name] = cached;
    else if (!cached) [[name hasPrefix:@"t3_"] ? posts : comments addObject:name];
  }
  if (!comments.count && !posts.count) return completion(found);
  if (RFArchiveWaiting()) {
    RFArchiveNote(RFArchiveEventSkipped, 1);
    return completion(found);
  }

  __block BOOL finished = NO;
  void (^finish)(void) = ^{
    NSDictionary *result;
    @synchronized(found) {
      if (finished) return;
      finished = YES;
      result = [found copy];
    }
    completion(result);
  };
  dispatch_group_t group = dispatch_group_create();
  for (NSString *kind in @[ @"comments", @"posts" ]) {
    NSArray *wanted = [kind isEqualToString:@"posts"] ? posts : comments;
    for (NSUInteger start = 0; start < wanted.count; start += kRFArchiveBatch) {
      NSArray *batch = [wanted subarrayWithRange:NSMakeRange(start, MIN(kRFArchiveBatch, wanted.count - start))];
      dispatch_group_enter(group);
      RFArchiveLookUp(kind, batch, ^(NSDictionary *more) {
        @synchronized(found) {
          if (more) [found addEntriesFromDictionary:more];
        }
        dispatch_group_leave(group);
      });
    }
  }
  dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
  dispatch_group_notify(group, queue, finish);
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRFArchiveDeadline * NSEC_PER_SEC)), queue, finish);
}

#pragma mark - A user's posts and comments

// One page of the user's archived posts or comments, newest first. The archive asks for searches to
// come one at a time, so they wait for each other here.
static void RFArchiveSearchOnce(NSURL *url, void (^done)(NSArray *items, NSInteger status)) {
  [[RFArchiveSession() dataTaskWithURL:url
                     completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                       NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)response : nil;
                       id json = !error && http.statusCode == 200 && data.length
                                     ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]
                                     : nil;
                       NSArray *items = [json isKindOfClass:NSDictionary.class] && [json[@"data"] isKindOfClass:NSArray.class] ? json[@"data"] : nil;
                       if (RFArchiveShouldWait(http)) RFArchiveWait(http);
                       RFArchiveNoteAnswer(http, error, items != nil);
                       done(items, error ? 0 : http.statusCode);
                     }] resume];
}

// Sends a search (kind "posts" or "comments") after the ones before it.
static void RFArchiveSearch(NSString *kind, NSArray<NSURLQueryItem *> *query, void (^completion)(NSArray<NSDictionary *> *items));

void RFArchiveFetchUserPage(NSString *kind, NSString *username, double after, double before, NSUInteger limit,
                            void (^completion)(NSArray<NSDictionary *> *items)) {
  if (!username.length) return completion(nil);
  if (RFArchiveWaiting()) {
    RFArchiveNote(RFArchiveEventSkipped, 1);
    return completion(nil);
  }
  NSMutableArray *query = [@[
    [NSURLQueryItem queryItemWithName:@"author" value:username],
    [NSURLQueryItem queryItemWithName:@"limit" value:[NSString stringWithFormat:@"%lu", (unsigned long)limit]],
    [NSURLQueryItem queryItemWithName:@"sort" value:@"desc"],
  ] mutableCopy];
  if (before > 0) [query addObject:[NSURLQueryItem queryItemWithName:@"before" value:[NSString stringWithFormat:@"%.0f", before]]];
  if (after > 0) [query addObject:[NSURLQueryItem queryItemWithName:@"after" value:[NSString stringWithFormat:@"%.0f", after]]];
  NSString *prefix = [kind isEqualToString:@"posts"] ? @"t3_" : @"t1_";
  RFArchiveSearch(kind, query, ^(NSArray<NSDictionary *> *items) {
    // Whole copies, so RFArchiveCachedCopies has them when the app asks about the ones put back.
    for (NSDictionary *item in items)
      if ([item isKindOfClass:NSDictionary.class] && [item[@"id"] isKindOfClass:NSString.class] && [item[@"id"] length])
        [RFArchiveCache() setObject:item forKey:[prefix stringByAppendingString:item[@"id"]]];
    completion(items);
  });
}

void RFArchiveFetchCommunityPosts(NSString *community, void (^completion)(NSArray<NSString *> *names)) {
  if (!community.length) return completion(nil);
  if (RFArchiveWaiting()) {
    RFArchiveNote(RFArchiveEventSkipped, 1);
    return completion(nil);
  }
  NSArray *query = @[
    [NSURLQueryItem queryItemWithName:@"subreddit" value:community],
    [NSURLQueryItem queryItemWithName:@"limit" value:@"10"],
    [NSURLQueryItem queryItemWithName:@"sort" value:@"desc"],
    [NSURLQueryItem queryItemWithName:@"fields" value:@"id,author"],
  ];
  RFArchiveSearch(@"posts", query, ^(NSArray<NSDictionary *> *items) {
    if (!items) return completion(nil);
    NSMutableArray *names = [NSMutableArray array];
    for (NSDictionary *item in items) {
      if (![item isKindOfClass:NSDictionary.class] || ![item[@"id"] isKindOfClass:NSString.class] || ![item[@"id"] length]) continue;
      NSString *author = [item[@"author"] isKindOfClass:NSString.class] ? item[@"author"] : nil;
      if (!author.length || [author isEqualToString:@"[deleted]"]) continue;
      [names addObject:[@"t3_" stringByAppendingString:item[@"id"]]];
    }
    completion(names);
  });
}

static void RFArchiveSearch(NSString *kind, NSArray<NSURLQueryItem *> *query, void (^completion)(NSArray<NSDictionary *> *items)) {
  static dispatch_queue_t searches;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ searches = dispatch_queue_create("RedditFilter.ArchiveSearches", DISPATCH_QUEUE_SERIAL); });
  NSURLComponents *components = [NSURLComponents componentsWithString:[kRFArchiveURL stringByAppendingFormat:@"%@/search", kind]];
  components.queryItems = query;
  NSURL *url = components.URL;
  if (!url) return completion(nil);
  NSDate *queued = [NSDate date];
  dispatch_async(searches, ^{
    // Waited too long behind other searches (the page has been shown without it by now), or the archive
    // has said to wait since: not sent.
    if (-queued.timeIntervalSinceNow > kRFArchiveSearchQueueLimit || RFArchiveWaiting()) {
      RFArchiveNote(RFArchiveEventSkipped, 1);
      return completion(nil);
    }
    dispatch_semaphore_t finished = dispatch_semaphore_create(0);
    NSObject *lock = [NSObject new];
    __block NSArray *result = nil;
    __block BOOL done = NO;
    void (^settle)(NSArray *) = ^(NSArray *items) {
      @synchronized(lock) {
        if (done) return;
        done = YES;
        result = items;
      }
      dispatch_semaphore_signal(finished);
    };
    RFArchiveSearchOnce(url, ^(NSArray *items, NSInteger status) {
      if (items || status != 422) return settle(items);
      // Busy: once more, a moment later, unless it has said to wait since.
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        if (RFArchiveWaiting()) return settle(nil);
        RFArchiveSearchOnce(url, ^(NSArray *retried, NSInteger retriedStatus) {
          settle(retried);
        });
      });
    });
    // Each request gives up after kRFArchiveDeadline, so this is only a backstop. Whatever comes later
    // is dropped, so the next search can't be handed this one's answer.
    if (dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(12 * NSEC_PER_SEC)))) settle(nil);
    NSArray *items;
    @synchronized(lock) {
      items = result;
    }
    completion(items);
  });
}
