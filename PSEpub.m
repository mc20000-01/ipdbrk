#import "PSEpub.h"

#import <CoreFoundation/CoreFoundation.h>
#import <zlib.h>

static const NSUInteger PSMaxZipEntry = 64 * 1024 * 1024;
static const NSUInteger PSMaxZipEntries = 4096;

static NSError *PSError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"PSEpub" code:code
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"Could not read book"}];
}

static uint16_t PSRead16(const uint8_t *bytes) {
    return (uint16_t)(bytes[0] | ((uint16_t)bytes[1] << 8));
}

static uint32_t PSRead32(const uint8_t *bytes) {
    return (uint32_t)bytes[0] | ((uint32_t)bytes[1] << 8)
        | ((uint32_t)bytes[2] << 16) | ((uint32_t)bytes[3] << 24);
}

static NSString *PSLocalName(NSString *name) {
    NSRange colon = [name rangeOfString:@":" options:NSBackwardsSearch];
    if (colon.location != NSNotFound && colon.location + 1 < name.length) {
        return [[name substringFromIndex:colon.location + 1] lowercaseString];
    }
    return [name lowercaseString];
}

static NSString *PSDecodeEntity(NSString *entity) {
    NSString *name = entity;
    if ([name hasPrefix:@"&"]) name = [name substringFromIndex:1];
    if ([name hasSuffix:@";"]) name = [name substringToIndex:name.length - 1];
    NSString *lower = [name lowercaseString];

    if ([lower isEqualToString:@"amp"]) return @"&";
    if ([lower isEqualToString:@"lt"]) return @"<";
    if ([lower isEqualToString:@"gt"]) return @">";
    if ([lower isEqualToString:@"quot"]) return @"\"";
    if ([lower isEqualToString:@"apos"]) return @"'";
    if ([lower isEqualToString:@"nbsp"]) return @" ";
    if ([lower isEqualToString:@"mdash"]) return @"\u2014";
    if ([lower isEqualToString:@"ndash"]) return @"\u2013";
    if ([lower isEqualToString:@"hellip"]) return @"\u2026";
    if ([lower isEqualToString:@"lsquo"]) return @"\u2018";
    if ([lower isEqualToString:@"rsquo"]) return @"\u2019";
    if ([lower isEqualToString:@"ldquo"]) return @"\u201C";
    if ([lower isEqualToString:@"rdquo"]) return @"\u201D";
    if ([lower isEqualToString:@"copy"]) return @"\u00A9";
    if ([lower isEqualToString:@"reg"]) return @"\u00AE";
    if ([lower isEqualToString:@"trade"]) return @"\u2122";
    if ([lower isEqualToString:@"deg"]) return @"\u00B0";
    if ([lower isEqualToString:@"middot"]) return @"\u00B7";
    if ([lower isEqualToString:@"bull"]) return @"\u2022";

    NSUInteger value = 0;
    if ([lower hasPrefix:@"#x"]) {
        NSScanner *scanner = [NSScanner scannerWithString:[lower substringFromIndex:2]];
        unsigned int hex = 0;
        if (![scanner scanHexInt:&hex] || !scanner.isAtEnd) return nil;
        value = hex;
    } else if ([lower hasPrefix:@"#"]) {
        NSScanner *scanner = [NSScanner scannerWithString:[lower substringFromIndex:1]];
        NSInteger decimal = 0;
        if (![scanner scanInteger:&decimal] || !scanner.isAtEnd || decimal < 0) return nil;
        value = (NSUInteger)decimal;
    } else {
        return nil;
    }
    if (value == 0 || value > 0x10FFFF) return nil;
    if (value <= 0xFFFF) {
        return [NSString stringWithFormat:@"%C", (unichar)value];
    }
    value -= 0x10000;
    unichar high = (unichar)(0xD800 + (value >> 10));
    unichar low = (unichar)(0xDC00 + (value & 0x3FF));
    return [NSString stringWithFormat:@"%C%C", high, low];
}

static NSString *PSDecodeEntities(NSString *string) {
    if ([string rangeOfString:@"&"].location == NSNotFound) return string;
    NSMutableString *out = [NSMutableString stringWithCapacity:string.length];
    NSUInteger length = string.length;
    NSUInteger index = 0;
    while (index < length) {
        unichar c = [string characterAtIndex:index];
        if (c == '&') {
            NSUInteger end = index + 1;
            while (end < length && end - index <= 12) {
                if ([string characterAtIndex:end] == ';') break;
                end++;
            }
            if (end < length && [string characterAtIndex:end] == ';') {
                NSString *entity = [string substringWithRange:NSMakeRange(index, end - index + 1)];
                NSString *decoded = PSDecodeEntity(entity);
                if (decoded) {
                    [out appendString:decoded];
                    index = end + 1;
                    continue;
                }
            }
        }
        [out appendFormat:@"%C", c];
        index++;
    }
    return out;
}

static NSString *PSCollapseSpaces(NSString *string) {
    static NSRegularExpression *spaces = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        spaces = [NSRegularExpression regularExpressionWithPattern:@"[\\t\\f\\v ]+"
                                                           options:0 error:NULL];
    });
    return [spaces stringByReplacingMatchesInString:string options:0
                                              range:NSMakeRange(0, string.length)
                                       withTemplate:@" "];
}

static NSString *PSNormalizeText(NSString *input) {
    if (!input.length) return @"";
    NSMutableString *text = [input mutableCopy];
    [text replaceOccurrencesOfString:@"\r\n" withString:@"\n" options:0 range:NSMakeRange(0, text.length)];
    [text replaceOccurrencesOfString:@"\r" withString:@"\n" options:0 range:NSMakeRange(0, text.length)];
    [text replaceOccurrencesOfString:@"\u00A0" withString:@" " options:0 range:NSMakeRange(0, text.length)];
    [text replaceOccurrencesOfString:@"\u200B" withString:@"" options:0 range:NSMakeRange(0, text.length)];

    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSString *clean = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        clean = PSCollapseSpaces(clean);
        [lines addObject:clean];
    }
    NSString *joined = [lines componentsJoinedByString:@"\n"];

    static NSRegularExpression *lineSpaces = nil;
    static NSRegularExpression *manyNewlines = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        lineSpaces = [NSRegularExpression regularExpressionWithPattern:@" *\\n *"
                                                               options:0 error:NULL];
        manyNewlines = [NSRegularExpression regularExpressionWithPattern:@"\\n{3,}"
                                                                 options:0 error:NULL];
    });
    joined = [lineSpaces stringByReplacingMatchesInString:joined options:0
                                                   range:NSMakeRange(0, joined.length)
                                            withTemplate:@"\n"];
    joined = [manyNewlines stringByReplacingMatchesInString:joined options:0
                                                     range:NSMakeRange(0, joined.length)
                                              withTemplate:@"\n\n"];
    return [joined stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *PSAttributeValue(NSString *tag, NSString *name) {
    NSString *pattern = [NSString stringWithFormat:@"(?i)\\b%@\\s*=\\s*(\"[^\"]*\"|'[^']*'|[^\\s>]+)", name];
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:NULL];
    NSTextCheckingResult *match = [regex firstMatchInString:tag options:0 range:NSMakeRange(0, tag.length)];
    if (!match || match.numberOfRanges < 2) return nil;
    NSString *value = [tag substringWithRange:[match rangeAtIndex:1]];
    if (value.length >= 2) {
        unichar first = [value characterAtIndex:0];
        unichar last = [value characterAtIndex:value.length - 1];
        if ((first == '"' && last == '"') || (first == '\'' && last == '\'')) {
            value = [value substringWithRange:NSMakeRange(1, value.length - 2)];
        }
    }
    return PSDecodeEntities(value);
}

static BOOL PSStringHasPrefixAt(NSString *string, NSUInteger index, NSString *prefix, BOOL insensitive) {
    if (index + prefix.length > string.length) return NO;
    NSString *candidate = [string substringWithRange:NSMakeRange(index, prefix.length)];
    if (insensitive) {
        return [candidate caseInsensitiveCompare:prefix] == NSOrderedSame;
    }
    return [candidate isEqualToString:prefix];
}

static BOOL PSIsBlockTag(NSString *tag) {
    static NSSet *tags = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tags = [NSSet setWithArray:@[
            @"address", @"article", @"aside", @"blockquote", @"br", @"dd", @"details",
            @"div", @"dl", @"dt", @"fieldset", @"figcaption", @"figure", @"footer",
            @"form", @"h1", @"h2", @"h3", @"h4", @"h5", @"h6", @"header", @"hr",
            @"li", @"main", @"nav", @"ol", @"p", @"pre", @"section", @"summary",
            @"table", @"tbody", @"tfoot", @"thead", @"tr", @"ul"
        ]];
    });
    return [tags containsObject:tag];
}

static BOOL PSIsDoubleBreakTag(NSString *tag) {
    static NSSet *tags = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tags = [NSSet setWithArray:@[@"p", @"h1", @"h2", @"h3", @"h4", @"h5", @"h6",
                                     @"blockquote", @"pre", @"hr"]];
    });
    return [tags containsObject:tag];
}

static void PSAppendNewlines(NSMutableString *out, NSUInteger count) {
    if (out.length == 0) return;
    NSUInteger existing = 0;
    for (NSInteger i = (NSInteger)out.length - 1; i >= 0; i--) {
        if ([out characterAtIndex:(NSUInteger)i] == '\n') existing++;
        else break;
    }
    for (NSUInteger i = existing; i < count; i++) {
        [out appendString:@"\n"];
    }
}

static NSString *PSPlainTextFromHTML(NSString *html) {
    if (!html.length) return @"";
    NSMutableString *out = [NSMutableString stringWithCapacity:html.length / 2];
    NSUInteger length = html.length;
    NSUInteger index = 0;

    while (index < length) {
        unichar c = [html characterAtIndex:index];
        if (c == '<') {
            if (PSStringHasPrefixAt(html, index, @"<!--", NO)) {
                NSRange end = [html rangeOfString:@"-->" options:0
                                            range:NSMakeRange(index + 4, length - index - 4)];
                index = end.location == NSNotFound ? length : NSMaxRange(end);
                continue;
            }
            if (PSStringHasPrefixAt(html, index, @"<![CDATA[", NO)) {
                NSRange end = [html rangeOfString:@"]]>" options:0
                                            range:NSMakeRange(index + 9, length - index - 9)];
                NSUInteger contentEnd = end.location == NSNotFound ? length : end.location;
                if (contentEnd > index + 9) {
                    [out appendString:[html substringWithRange:NSMakeRange(index + 9, contentEnd - index - 9)]];
                }
                index = end.location == NSNotFound ? length : NSMaxRange(end);
                continue;
            }
            if (PSStringHasPrefixAt(html, index, @"<!", NO) || PSStringHasPrefixAt(html, index, @"<?", NO)) {
                NSRange end = [html rangeOfString:@">" options:0
                                            range:NSMakeRange(index + 2, length - index - 2)];
                index = end.location == NSNotFound ? length : NSMaxRange(end);
                continue;
            }

            NSUInteger end = index + 1;
            unichar quote = 0;
            while (end < length) {
                unichar t = [html characterAtIndex:end];
                if (quote) {
                    if (t == quote) quote = 0;
                } else if (t == '"' || t == '\'') {
                    quote = t;
                } else if (t == '>') {
                    break;
                }
                end++;
            }
            if (end >= length) {
                [out appendString:@"<"];
                index++;
                continue;
            }

            NSString *tagText = [html substringWithRange:NSMakeRange(index + 1, end - index - 1)];
            NSUInteger cursor = 0;
            while (cursor < tagText.length &&
                   [[NSCharacterSet whitespaceCharacterSet] characterIsMember:[tagText characterAtIndex:cursor]]) {
                cursor++;
            }
            BOOL closing = NO;
            if (cursor < tagText.length && [tagText characterAtIndex:cursor] == '/') {
                closing = YES;
                cursor++;
            }
            NSUInteger nameStart = cursor;
            while (cursor < tagText.length) {
                unichar t = [tagText characterAtIndex:cursor];
                if ((t >= 'a' && t <= 'z') || (t >= 'A' && t <= 'Z') ||
                    (t >= '0' && t <= '9') || t == ':' || t == '_' || t == '-') {
                    cursor++;
                } else {
                    break;
                }
            }
            NSString *tag = nameStart < cursor
                ? [[tagText substringWithRange:NSMakeRange(nameStart, cursor - nameStart)] lowercaseString]
                : @"";
            BOOL selfClosing = [[tagText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
                                hasSuffix:@"/"];

            if (!closing && (([tag isEqualToString:@"script"]) || [tag isEqualToString:@"style"]) && !selfClosing) {
                NSString *closingTag = [NSString stringWithFormat:@"</%@", tag];
                NSRange close = [html rangeOfString:closingTag options:NSCaseInsensitiveSearch
                                              range:NSMakeRange(end + 1, length - end - 1)];
                if (close.location == NSNotFound) {
                    index = length;
                } else {
                    NSRange gt = [html rangeOfString:@">" options:0
                                               range:NSMakeRange(close.location, length - close.location)];
                    index = gt.location == NSNotFound ? length : NSMaxRange(gt);
                }
                continue;
            }

            if ([tag isEqualToString:@"br"] || [tag isEqualToString:@"hr"]) {
                PSAppendNewlines(out, 1);
                if ([tag isEqualToString:@"hr"]) {
                    [out appendString:@"* * *"];
                    PSAppendNewlines(out, 1);
                }
            } else if ([tag isEqualToString:@"img"]) {
                NSString *alt = PSAttributeValue(tagText, @"alt");
                if (alt.length) {
                    [out appendFormat:@"[%@]", alt];
                }
            } else if ([tag isEqualToString:@"li"] && !closing) {
                PSAppendNewlines(out, 1);
                [out appendString:@"\u2022 "];
            } else if (PSIsBlockTag(tag)) {
                if (!closing) {
                    PSAppendNewlines(out, 1);
                } else if (PSIsDoubleBreakTag(tag)) {
                    PSAppendNewlines(out, 2);
                } else {
                    PSAppendNewlines(out, 1);
                }
            } else if (([tag isEqualToString:@"td"] || [tag isEqualToString:@"th"]) && !closing) {
                if (out.length && [out characterAtIndex:out.length - 1] != '\n') {
                    [out appendString:@" "];
                }
            }

            index = end + 1;
            continue;
        }

        if (c == '&') {
            NSUInteger end = index + 1;
            while (end < length && end - index <= 12 &&
                   [html characterAtIndex:end] != ';') {
                end++;
            }
            if (end < length && [html characterAtIndex:end] == ';') {
                NSString *decoded = PSDecodeEntity([html substringWithRange:NSMakeRange(index, end - index + 1)]);
                if (decoded) {
                    [out appendString:decoded];
                    index = end + 1;
                    continue;
                }
            }
            [out appendString:@"&"];
            index++;
            continue;
        }

        [out appendFormat:@"%C", c];
        index++;
    }

    return PSNormalizeText(out);
}

static NSString *PSInnerTextForTag(NSString *html, NSString *tag) {
    NSString *pattern = [NSString stringWithFormat:@"(?is)<%@\\b[^>]*>(.*?)</%@\\s*>", tag, tag];
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:NULL];
    NSTextCheckingResult *match = [regex firstMatchInString:html options:0 range:NSMakeRange(0, html.length)];
    if (!match || match.numberOfRanges < 2) return nil;
    NSString *inner = [html substringWithRange:[match rangeAtIndex:1]];
    NSString *text = PSPlainTextFromHTML(inner);
    if (!text.length) return nil;
    text = [text stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    text = PSCollapseSpaces(text);
    text = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (text.length > 120) {
        text = [[text substringToIndex:117] stringByAppendingString:@"..."];
    }
    return text.length ? text : nil;
}

static NSString *PSTitleFromHTML(NSString *html, NSString *fallback) {
    for (NSString *tag in @[@"h1", @"h2", @"h3", @"h4", @"title"]) {
        NSString *title = PSInnerTextForTag(html, tag);
        if (title.length) return title;
    }
    return fallback;
}

static NSString *PSNormalizePath(NSString *path) {
    if (!path.length) return @"";
    NSString *clean = [path stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
    clean = [clean stringByRemovingPercentEncoding] ?: clean;
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSString *part in [clean componentsSeparatedByString:@"/"]) {
        if (!part.length || [part isEqualToString:@"."]) continue;
        if ([part isEqualToString:@".."]) {
            if (parts.count) [parts removeLastObject];
            continue;
        }
        [parts addObject:part];
    }
    return [parts componentsJoinedByString:@"/"];
}

static NSString *PSResolveHref(NSString *baseDirectory, NSString *href) {
    if (!href.length) return nil;
    NSString *clean = href;
    NSRange fragment = [clean rangeOfString:@"#"];
    if (fragment.location != NSNotFound) clean = [clean substringToIndex:fragment.location];
    NSRange query = [clean rangeOfString:@"?"];
    if (query.location != NSNotFound) clean = [clean substringToIndex:query.location];
    clean = [clean stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (!clean.length) return nil;
    if ([clean rangeOfString:@"://"].location != NSNotFound) return nil;
    if ([clean hasPrefix:@"/"]) clean = [clean substringFromIndex:1];
    NSString *combined = baseDirectory.length ? [baseDirectory stringByAppendingPathComponent:clean] : clean;
    return PSNormalizePath(combined);
}

static NSString *PSDecodeTextData(NSData *data) {
    if (!data.length) return @"";
    const uint8_t *bytes = data.bytes;
    NSUInteger length = data.length;

    if (length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
        return [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(3, length - 3)]
                                      encoding:NSUTF8StringEncoding] ?: @"";
    }
    if (length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
        return [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(2, length - 2)]
                                      encoding:NSUTF16LittleEndianStringEncoding] ?: @"";
    }
    if (length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
        return [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(2, length - 2)]
                                      encoding:NSUTF16BigEndianStringEncoding] ?: @"";
    }

    NSString *head = [[NSString alloc] initWithBytes:bytes length:MIN(length, (NSUInteger)512)
                                            encoding:NSISOLatin1StringEncoding];
    if (head.length) {
        NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:
            @"encoding\\s*=\\s*[\"']([^\"']+)[\"']" options:NSRegularExpressionCaseInsensitive error:NULL];
        NSTextCheckingResult *match = [regex firstMatchInString:head options:0 range:NSMakeRange(0, head.length)];
        if (match && match.numberOfRanges >= 2) {
            NSString *charset = [head substringWithRange:[match rangeAtIndex:1]];
            CFStringEncoding encoding = CFStringConvertIANACharSetNameToEncoding((__bridge CFStringRef)charset);
            if (encoding != kCFStringEncodingInvalidId) {
                NSStringEncoding nsEncoding = CFStringConvertEncodingToNSStringEncoding(encoding);
                NSString *decoded = [[NSString alloc] initWithData:data encoding:nsEncoding];
                if (decoded) return decoded;
            }
        }
    }

    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
        ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding]
        ?: @"";
}

#pragma mark - ZIP

@interface PSZipEntry : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic) uint16_t flags;
@property (nonatomic) uint16_t method;
@property (nonatomic) uint32_t compressedSize;
@property (nonatomic) uint32_t uncompressedSize;
@property (nonatomic) uint32_t localOffset;
@end
@implementation PSZipEntry
@end

static NSData *PSInflateData(NSData *input, NSUInteger expected, NSError **error) {
    if (!input.length) return [NSData data];
    if (expected > PSMaxZipEntry) {
        if (error) *error = PSError(422, @"ZIP entry is too large");
        return nil;
    }

    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    int status = inflateInit2(&stream, -MAX_WBITS);
    if (status != Z_OK) {
        if (error) *error = PSError(422, @"Could not start EPUB decompression");
        return nil;
    }

    NSUInteger capacity = expected ? expected : MAX((NSUInteger)65536, input.length * 3);
    capacity = MAX((NSUInteger)1024, MIN(capacity, PSMaxZipEntry));
    NSMutableData *output = [NSMutableData dataWithLength:capacity];
    stream.next_in = (Bytef *)input.bytes;
    stream.avail_in = (uInt)input.length;
    stream.next_out = (Bytef *)output.mutableBytes;
    stream.avail_out = (uInt)output.length;

    NSData *result = nil;
    for (;;) {
        if (stream.avail_out == 0) {
            if (output.length >= PSMaxZipEntry) break;
            NSUInteger oldLength = output.length;
            NSUInteger grow = MIN((NSUInteger)65536, PSMaxZipEntry - oldLength);
            [output increaseLengthBy:grow];
            stream.next_out = (Bytef *)output.mutableBytes + oldLength;
            stream.avail_out = (uInt)grow;
        }
        status = inflate(&stream, Z_NO_FLUSH);
        if (status == Z_STREAM_END) {
            if (expected && stream.total_out != expected) break;
            output.length = (NSUInteger)stream.total_out;
            result = output;
            break;
        }
        if (status != Z_OK) break;
        if (stream.avail_in == 0 && stream.avail_out > 0) break;
    }

    inflateEnd(&stream);
    if (!result && error) *error = PSError(422, @"Could not decompress EPUB content");
    return result;
}

@interface PSZipArchive : NSObject
@property (nonatomic, readonly) NSArray<NSString *> *names;
- (instancetype)initWithData:(NSData *)data error:(NSError **)error;
- (NSData *)dataForName:(NSString *)name error:(NSError **)error;
@end

@implementation PSZipArchive {
    NSData *_data;
    NSMutableDictionary<NSString *, PSZipEntry *> *_entries;
}

- (instancetype)initWithData:(NSData *)data error:(NSError **)error {
    if ((self = [super init])) {
        _data = data;
        _entries = [NSMutableDictionary dictionary];
        if (![self readCentralDirectory:error]) {
            return nil;
        }
    }
    return self;
}

- (NSArray<NSString *> *)names {
    return _entries.allKeys;
}

- (BOOL)readCentralDirectory:(NSError **)error {
    NSUInteger length = _data.length;
    if (length < 22) {
        if (error) *error = PSError(422, @"This file is not a valid EPUB ZIP");
        return NO;
    }
    const uint8_t *bytes = _data.bytes;
    NSUInteger lowest = length > (22 + 65535) ? length - 22 - 65535 : 0;
    NSInteger eocd = -1;
    for (NSUInteger i = length - 22; ; i--) {
        if (PSRead32(bytes + i) == 0x06054B50) {
            eocd = (NSInteger)i;
            break;
        }
        if (i == lowest) break;
    }
    if (eocd < 0) {
        if (error) *error = PSError(422, @"Could not find the EPUB ZIP directory");
        return NO;
    }

    uint16_t disk = PSRead16(bytes + eocd + 4);
    uint16_t directoryDisk = PSRead16(bytes + eocd + 6);
    uint16_t entryCount = PSRead16(bytes + eocd + 10);
    uint32_t directorySize = PSRead32(bytes + eocd + 12);
    uint32_t directoryOffset = PSRead32(bytes + eocd + 16);
    if (disk != 0 || directoryDisk != 0 || entryCount == 0xFFFF ||
        directorySize == 0xFFFFFFFF || directoryOffset == 0xFFFFFFFF) {
        if (error) *error = PSError(422, @"ZIP64 or split EPUB archives are not supported");
        return NO;
    }
    if (entryCount > PSMaxZipEntries ||
        directoryOffset > length || directorySize > length - directoryOffset) {
        if (error) *error = PSError(422, @"Invalid EPUB ZIP directory");
        return NO;
    }

    NSUInteger cursor = directoryOffset;
    for (NSUInteger i = 0; i < entryCount; i++) {
        if (cursor + 46 > length || PSRead32(bytes + cursor) != 0x02014B50) {
            if (error) *error = PSError(422, @"Corrupt EPUB ZIP directory");
            return NO;
        }
        uint16_t flags = PSRead16(bytes + cursor + 8);
        uint16_t method = PSRead16(bytes + cursor + 10);
        uint32_t compressed = PSRead32(bytes + cursor + 20);
        uint32_t uncompressed = PSRead32(bytes + cursor + 24);
        uint16_t nameLength = PSRead16(bytes + cursor + 28);
        uint16_t extraLength = PSRead16(bytes + cursor + 30);
        uint16_t commentLength = PSRead16(bytes + cursor + 32);
        uint32_t localOffset = PSRead32(bytes + cursor + 42);
        NSUInteger entryEnd = cursor + 46 + nameLength + extraLength + commentLength;
        if (entryEnd > length) {
            if (error) *error = PSError(422, @"Corrupt EPUB ZIP entry");
            return NO;
        }

        NSString *rawName = [[NSString alloc] initWithBytes:bytes + cursor + 46
                                                     length:nameLength
                                                   encoding:NSUTF8StringEncoding];
        if (!rawName) {
            rawName = [[NSString alloc] initWithBytes:bytes + cursor + 46
                                               length:nameLength
                                             encoding:NSISOLatin1StringEncoding];
        }
        NSString *name = PSNormalizePath(rawName ?: @"");
        if (name.length && ![name hasSuffix:@"/"] &&
            ![name.pathComponents containsObject:@".."] &&
            compressed <= PSMaxZipEntry && uncompressed <= PSMaxZipEntry) {
            PSZipEntry *entry = [[PSZipEntry alloc] init];
            entry.name = name;
            entry.flags = flags;
            entry.method = method;
            entry.compressedSize = compressed;
            entry.uncompressedSize = uncompressed;
            entry.localOffset = localOffset;
            _entries[name] = entry;
        }
        cursor = entryEnd;
    }
    return YES;
}

- (NSData *)dataForName:(NSString *)name error:(NSError **)error {
    if (!name.length) {
        if (error) *error = PSError(422, @"Missing EPUB entry name");
        return nil;
    }
    PSZipEntry *entry = _entries[name];
    if (!entry) {
        entry = _entries[PSNormalizePath(name)];
    }
    if (!entry) {
        if (error) *error = PSError(404, [NSString stringWithFormat:@"EPUB entry not found: %@", name]);
        return nil;
    }
    if (entry.flags & 1) {
        if (error) *error = PSError(422, @"DRM-protected EPUB content is not supported");
        return nil;
    }

    NSUInteger length = _data.length;
    const uint8_t *bytes = _data.bytes;
    NSUInteger local = entry.localOffset;
    if (local + 30 > length || PSRead32(bytes + local) != 0x04034B50) {
        if (error) *error = PSError(422, @"Corrupt EPUB ZIP header");
        return nil;
    }
    uint16_t nameLength = PSRead16(bytes + local + 26);
    uint16_t extraLength = PSRead16(bytes + local + 28);
    NSUInteger dataOffset = local + 30 + nameLength + extraLength;
    if (dataOffset > length || entry.compressedSize > length - dataOffset) {
        if (error) *error = PSError(422, @"Corrupt EPUB ZIP data");
        return nil;
    }
    NSData *compressed = [_data subdataWithRange:NSMakeRange(dataOffset, entry.compressedSize)];

    if (entry.method == 0) {
        if (entry.uncompressedSize && compressed.length != entry.uncompressedSize) {
            if (error) *error = PSError(422, @"Corrupt stored EPUB entry");
            return nil;
        }
        return compressed;
    }
    if (entry.method == 8) {
        return PSInflateData(compressed, entry.uncompressedSize, error);
    }
    if (error) *error = PSError(422, @"Unsupported EPUB compression method");
    return nil;
}

@end

#pragma mark - OPF / container

@interface PSContainerParser : NSObject <NSXMLParserDelegate>
@property (nonatomic, copy) NSString *rootfile;
@end

@implementation PSContainerParser
- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)elementName
  namespaceURI:(NSString *)namespaceURI qualifiedName:(NSString *)qName
    attributes:(NSDictionary<NSString *, NSString *> *)attributes {
    if ([[PSLocalName(elementName) lowercaseString] isEqualToString:@"rootfile"] && !self.rootfile.length) {
        NSString *path = attributes[@"full-path"] ?: attributes[@"fullpath"];
        if (path.length) self.rootfile = path;
    }
}
@end

@interface PSOpfParser : NSObject <NSXMLParserDelegate>
@property (nonatomic, copy) NSString *title;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *manifest;
@property (nonatomic, strong) NSMutableArray<NSString *> *manifestOrder;
@property (nonatomic, strong) NSMutableArray<NSString *> *spine;
@property (nonatomic, strong) NSMutableString *titleBuffer;
@property (nonatomic) BOOL inTitle;
@end

@implementation PSOpfParser
- (instancetype)init {
    if ((self = [super init])) {
        _manifest = [NSMutableDictionary dictionary];
        _manifestOrder = [NSMutableArray array];
        _spine = [NSMutableArray array];
    }
    return self;
}

- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)elementName
  namespaceURI:(NSString *)namespaceURI qualifiedName:(NSString *)qName
    attributes:(NSDictionary<NSString *, NSString *> *)attributes {
    NSString *local = PSLocalName(elementName);
    if ([local isEqualToString:@"item"]) {
        NSString *ident = attributes[@"id"];
        NSString *href = attributes[@"href"];
        if (ident.length && href.length) {
            NSMutableDictionary *item = [NSMutableDictionary dictionary];
            item[@"id"] = ident;
            item[@"href"] = href;
            item[@"media-type"] = attributes[@"media-type"] ?: @"";
            item[@"properties"] = attributes[@"properties"] ?: @"";
            self.manifest[ident] = item;
            [self.manifestOrder addObject:ident];
        }
    } else if ([local isEqualToString:@"itemref"]) {
        NSString *idref = attributes[@"idref"];
        NSString *linear = attributes[@"linear"];
        if (idref.length && !(linear && [linear caseInsensitiveCompare:@"no"] == NSOrderedSame)) {
            [self.spine addObject:idref];
        }
    } else if ([local isEqualToString:@"title"] && !self.title.length && !self.inTitle) {
        self.inTitle = YES;
        self.titleBuffer = [NSMutableString string];
    }
}

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string {
    if (self.inTitle) [self.titleBuffer appendString:string];
}

- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)elementName
  namespaceURI:(NSString *)namespaceURI qualifiedName:(NSString *)qName {
    if ([PSLocalName(elementName) isEqualToString:@"title"] && self.inTitle) {
        NSString *title = [self.titleBuffer stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (title.length) self.title = PSDecodeEntities(title);
        self.inTitle = NO;
    }
}
@end

static NSArray<NSString *> *PSParseTagAttributes(NSString *xml, NSString *tagName) {
    NSString *pattern = [NSString stringWithFormat:@"(?is)<(?:\\w+:)?%@\\b([^>]*)>", tagName];
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:NULL];
    NSArray<NSTextCheckingResult *> *matches = [regex matchesInString:xml options:0 range:NSMakeRange(0, xml.length)];
    NSMutableArray *result = [NSMutableArray array];
    for (NSTextCheckingResult *match in matches) {
        if (match.numberOfRanges >= 2) {
            [result addObject:[xml substringWithRange:[match rangeAtIndex:1]]];
        }
    }
    return result;
}

static PSOpfParser *PSParseOPFFallback(NSData *data) {
    NSString *xml = PSDecodeTextData(data);
    if (!xml.length) return nil;
    PSOpfParser *parser = [[PSOpfParser alloc] init];

    NSRegularExpression *titleRegex = [NSRegularExpression regularExpressionWithPattern:
        @"(?is)<(?:\\w+:)?title\\b[^>]*>(.*?)</(?:\\w+:)?title\\s*>" options:0 error:NULL];
    NSTextCheckingResult *titleMatch = [titleRegex firstMatchInString:xml options:0 range:NSMakeRange(0, xml.length)];
    if (titleMatch && titleMatch.numberOfRanges >= 2) {
        NSString *title = PSPlainTextFromHTML([xml substringWithRange:[titleMatch rangeAtIndex:1]]);
        if (title.length) parser.title = title;
    }

    for (NSString *attrs in PSParseTagAttributes(xml, @"item")) {
        NSString *ident = PSAttributeValue(attrs, @"id");
        NSString *href = PSAttributeValue(attrs, @"href");
        if (!ident.length || !href.length) continue;
        NSMutableDictionary *item = [NSMutableDictionary dictionary];
        item[@"id"] = ident;
        item[@"href"] = href;
        item[@"media-type"] = PSAttributeValue(attrs, @"media-type") ?: @"";
        item[@"properties"] = PSAttributeValue(attrs, @"properties") ?: @"";
        parser.manifest[ident] = item;
        [parser.manifestOrder addObject:ident];
    }
    for (NSString *attrs in PSParseTagAttributes(xml, @"itemref")) {
        NSString *idref = PSAttributeValue(attrs, @"idref");
        NSString *linear = PSAttributeValue(attrs, @"linear");
        if (idref.length && !(linear && [linear caseInsensitiveCompare:@"no"] == NSOrderedSame)) {
            [parser.spine addObject:idref];
        }
    }
    return parser;
}

static PSOpfParser *PSParseOPF(NSData *data) {
    PSOpfParser *fallback = PSParseOPFFallback(data);
    PSOpfParser *parser = [[PSOpfParser alloc] init];
    NSXMLParser *xml = [[NSXMLParser alloc] initWithData:data];
    xml.delegate = parser;
    xml.shouldResolveExternalEntities = NO;
    BOOL ok = [xml parse];
    if (!ok || parser.manifest.count == 0) {
        return fallback;
    }
    if (!parser.title.length && fallback.title.length) parser.title = fallback.title;
    if (parser.spine.count == 0 && fallback.spine.count) parser.spine = fallback.spine;
    return parser;
}

static NSString *PSParseContainer(NSData *data) {
    NSString *xml = PSDecodeTextData(data);
    if (!xml.length) return nil;
    PSContainerParser *parser = [[PSContainerParser alloc] init];
    NSXMLParser *xmlParser = [[NSXMLParser alloc] initWithData:data];
    xmlParser.delegate = parser;
    xmlParser.shouldResolveExternalEntities = NO;
    [xmlParser parse];
    if (parser.rootfile.length) return PSNormalizePath(parser.rootfile);

    NSArray<NSString *> *tags = PSParseTagAttributes(xml, @"rootfile");
    for (NSString *attrs in tags) {
        NSString *path = PSAttributeValue(attrs, @"full-path") ?: PSAttributeValue(attrs, @"fullpath");
        if (path.length) return PSNormalizePath(path);
    }
    return nil;
}

@interface PSNCXParser : NSObject <NSXMLParserDelegate>
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *titles;
@property (nonatomic, strong) NSMutableString *buffer;
@property (nonatomic, copy) NSString *label;
@property (nonatomic, copy) NSString *src;
@property (nonatomic, copy) NSString *baseDirectory;
@property (nonatomic) BOOL inLabel;
@property (nonatomic) BOOL inText;
@end

@implementation PSNCXParser
- (instancetype)init {
    if ((self = [super init])) {
        _titles = [NSMutableDictionary dictionary];
    }
    return self;
}
- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)elementName
  namespaceURI:(NSString *)namespaceURI qualifiedName:(NSString *)qName
    attributes:(NSDictionary<NSString *, NSString *> *)attributes {
    NSString *local = PSLocalName(elementName);
    if ([local isEqualToString:@"navlabel"]) {
        self.inLabel = YES;
    } else if ([local isEqualToString:@"text"] && self.inLabel) {
        self.inText = YES;
        self.buffer = [NSMutableString string];
    } else if ([local isEqualToString:@"content"]) {
        self.src = attributes[@"src"];
    }
}
- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string {
    if (self.inText) [self.buffer appendString:string];
}
- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)elementName
  namespaceURI:(NSString *)namespaceURI qualifiedName:(NSString *)qName {
    NSString *local = PSLocalName(elementName);
    if ([local isEqualToString:@"text"] && self.inText) {
        NSString *label = [self.buffer stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (label.length) self.label = PSDecodeEntities(label);
        self.inText = NO;
    } else if ([local isEqualToString:@"navlabel"]) {
        self.inLabel = NO;
    } else if ([local isEqualToString:@"content"] && self.label.length && self.src.length) {
        NSString *path = PSResolveHref(self.baseDirectory, self.src);
        if (path.length) self.titles[path] = self.label;
        self.label = nil;
        self.src = nil;
    }
}
@end

static void PSCollectNavTitles(NSString *html, NSString *baseDirectory,
                               NSMutableDictionary<NSString *, NSString *> *titles) {
    if (!html.length) return;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:
        @"(?is)<a\\b[^>]*href\\s*=\\s*[\"']([^\"']+)[\"'][^>]*>(.*?)</a\\s*>" options:0 error:NULL];
    NSArray<NSTextCheckingResult *> *matches = [regex matchesInString:html options:0 range:NSMakeRange(0, html.length)];
    for (NSTextCheckingResult *match in matches) {
        if (match.numberOfRanges < 3) continue;
        NSString *href = [html substringWithRange:[match rangeAtIndex:1]];
        NSString *label = PSPlainTextFromHTML([html substringWithRange:[match rangeAtIndex:2]]);
        label = [label stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
        label = [label stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        NSString *path = PSResolveHref(baseDirectory, href);
        if (path.length && label.length) titles[path] = label;
    }
}

#pragma mark - EPUB

static NSDictionary *PSParseEPUB(NSData *data, NSString *name, NSError **error) {
    PSZipArchive *zip = [[PSZipArchive alloc] initWithData:data error:error];
    if (!zip) return nil;

    NSError *entryError = nil;
    NSData *containerData = [zip dataForName:@"META-INF/container.xml" error:&entryError];
    if (!containerData) {
        if (error) *error = PSError(422, @"Not an EPUB: META-INF/container.xml is missing");
        return nil;
    }
    NSString *opfPath = PSParseContainer(containerData);
    if (!opfPath.length) {
        if (error) *error = PSError(422, @"EPUB container does not name an OPF package");
        return nil;
    }

    NSData *opfData = [zip dataForName:opfPath error:&entryError];
    if (!opfData && [opfPath containsString:@"/"]) {
        opfData = [zip dataForName:[opfPath lastPathComponent] error:&entryError];
        if (opfData) opfPath = [opfPath lastPathComponent];
    }
    if (!opfData) {
        if (error) *error = PSError(422, @"EPUB package document is missing");
        return nil;
    }

    PSOpfParser *opf = PSParseOPF(opfData);
    if (!opf || opf.manifest.count == 0) {
        if (error) *error = PSError(422, @"EPUB package document could not be parsed");
        return nil;
    }

    NSString *opfDirectory = [opfPath stringByDeletingLastPathComponent];
    NSMutableDictionary<NSString *, NSString *> *chapterTitles = [NSMutableDictionary dictionary];

    for (NSString *ident in opf.manifestOrder) {
        NSDictionary *item = opf.manifest[ident];
        NSString *href = item[@"href"];
        if (!href.length) continue;
        NSString *mediaType = [item[@"media-type"] lowercaseString];
        NSString *properties = [item[@"properties"] lowercaseString];
        NSString *path = PSResolveHref(opfDirectory, href);
        if (!path.length) continue;

        if ([mediaType rangeOfString:@"dtbncx"].location != NSNotFound ||
            [[href pathExtension] caseInsensitiveCompare:@"ncx"] == NSOrderedSame) {
            NSData *ncxData = [zip dataForName:path error:NULL];
            if (ncxData) {
                PSNCXParser *ncx = [[PSNCXParser alloc] init];
                ncx.baseDirectory = [path stringByDeletingLastPathComponent];
                NSXMLParser *xml = [[NSXMLParser alloc] initWithData:ncxData];
                xml.delegate = ncx;
                xml.shouldResolveExternalEntities = NO;
                [xml parse];
                [chapterTitles addEntriesFromDictionary:ncx.titles];
            }
        }
        if ([properties rangeOfString:@"nav"].location != NSNotFound ||
            ([mediaType rangeOfString:@"xhtml"].location != NSNotFound &&
             [[href lowercaseString] rangeOfString:@"nav"].location != NSNotFound)) {
            NSData *navData = [zip dataForName:path error:NULL];
            if (navData) {
                PSCollectNavTitles(PSDecodeTextData(navData),
                                   [path stringByDeletingLastPathComponent], chapterTitles);
            }
        }
    }

    NSMutableArray<NSString *> *spine = [opf.spine mutableCopy];
    if (spine.count == 0) {
        for (NSString *ident in opf.manifestOrder) {
            NSDictionary *item = opf.manifest[ident];
            NSString *mediaType = [item[@"media-type"] lowercaseString];
            NSString *href = item[@"href"];
            if ([mediaType rangeOfString:@"xhtml"].location != NSNotFound ||
                [mediaType rangeOfString:@"html"].location != NSNotFound ||
                [[href pathExtension] caseInsensitiveCompare:@"xhtml"] == NSOrderedSame ||
                [[href pathExtension] caseInsensitiveCompare:@"html"] == NSOrderedSame ||
                [[href pathExtension] caseInsensitiveCompare:@"htm"] == NSOrderedSame) {
                [spine addObject:ident];
            }
        }
    }

    NSMutableArray<NSDictionary *> *sections = [NSMutableArray array];
    NSMutableSet<NSString *> *seenPaths = [NSMutableSet set];
    for (NSString *idref in spine) {
        NSDictionary *item = opf.manifest[idref];
        if (!item) continue;
        NSString *href = item[@"href"];
        if (!href.length) continue;
        NSString *path = PSResolveHref(opfDirectory, href);
        if (!path.length || [seenPaths containsObject:path]) continue;
        [seenPaths addObject:path];

        NSString *mediaType = [item[@"media-type"] lowercaseString];
        NSString *extension = [[path pathExtension] lowercaseString];
        BOOL isHTML = [mediaType rangeOfString:@"xhtml"].location != NSNotFound ||
                      [mediaType rangeOfString:@"html"].location != NSNotFound ||
                      [extension isEqualToString:@"xhtml"] || [extension isEqualToString:@"html"] ||
                      [extension isEqualToString:@"htm"];
        if (!isHTML) continue;

        NSData *itemData = [zip dataForName:path error:NULL];
        if (!itemData) continue;
        NSString *html = PSDecodeTextData(itemData);
        if (!html.length) continue;
        NSString *text = PSPlainTextFromHTML(html);
        if (!text.length) continue;

        NSString *fallback = [path.lastPathComponent stringByDeletingPathExtension];
        if (!fallback.length) fallback = [NSString stringWithFormat:@"Section %lu", (unsigned long)(sections.count + 1)];
        NSString *title = chapterTitles[path] ?: PSTitleFromHTML(html, fallback);
        if (!title.length) title = fallback;
        [sections addObject:@{@"title": title, @"text": text}];
    }

    if (sections.count == 0) {
        NSArray<NSString *> *names = [zip.names sortedArrayUsingSelector:@selector(caseInsensitiveCompare:)];
        for (NSString *path in names) {
            NSString *extension = [[path pathExtension] lowercaseString];
            if (!([extension isEqualToString:@"xhtml"] || [extension isEqualToString:@"html"] ||
                  [extension isEqualToString:@"htm"])) continue;
            NSData *itemData = [zip dataForName:path error:NULL];
            if (!itemData) continue;
            NSString *html = PSDecodeTextData(itemData);
            NSString *text = PSPlainTextFromHTML(html);
            if (!text.length) continue;
            NSString *fallback = [path.lastPathComponent stringByDeletingPathExtension] ?: @"Section";
            NSString *title = chapterTitles[path] ?: PSTitleFromHTML(html, fallback);
            [sections addObject:@{@"title": title ?: fallback, @"text": text}];
        }
    }

    if (sections.count == 0) {
        if (error) *error = PSError(422, @"No readable text was found in this EPUB");
        return nil;
    }

    NSString *bookTitle = opf.title.length ? opf.title : [name stringByDeletingPathExtension];
    return @{@"title": bookTitle ?: name, @"format": @"epub", @"sections": sections};
}

#pragma mark - Text / HTML

static NSDictionary *PSParseText(NSData *data, NSString *name) {
    NSString *text = PSNormalizeText(PSDecodeTextData(data));
    if (!text.length) return nil;
    NSString *title = [[name stringByDeletingPathExtension] stringByReplacingOccurrencesOfString:@"_" withString:@" "];
    return @{@"title": title.length ? title : name, @"format": @"text",
             @"sections": @[@{@"title": title.length ? title : name, @"text": text}]};
}

static NSDictionary *PSParseHTML(NSData *data, NSString *name) {
    NSString *html = PSDecodeTextData(data);
    NSString *text = PSPlainTextFromHTML(html);
    if (!text.length) return nil;
    NSString *fallback = [name stringByDeletingPathExtension];
    NSString *title = PSTitleFromHTML(html, fallback);
    return @{@"title": title ?: name, @"format": @"html",
             @"sections": @[@{@"title": title ?: fallback, @"text": text}]};
}

@implementation PSBookParser

+ (NSDictionary *)parseData:(NSData *)data name:(NSString *)name error:(NSError **)error {
    if (!data.length) {
        if (error) *error = PSError(422, @"The downloaded book is empty");
        return nil;
    }
    NSString *extension = [[name pathExtension] lowercaseString];
    const uint8_t *bytes = data.bytes;
    BOOL looksLikeZip = data.length >= 4 && bytes[0] == 'P' && bytes[1] == 'K' &&
                        (bytes[2] == 3 || bytes[2] == 5 || bytes[2] == 7);

    NSDictionary *book = nil;
    if ([extension isEqualToString:@"epub"] || looksLikeZip) {
        book = PSParseEPUB(data, name, error);
    } else if ([extension isEqualToString:@"txt"] || [extension isEqualToString:@"text"] ||
               [extension isEqualToString:@"md"]) {
        book = PSParseText(data, name);
        if (!book && error) *error = PSError(422, @"No readable text was found in this file");
    } else if ([extension isEqualToString:@"html"] || [extension isEqualToString:@"htm"] ||
               [extension isEqualToString:@"xhtml"]) {
        book = PSParseHTML(data, name);
        if (!book && error) *error = PSError(422, @"No readable text was found in this file");
    } else {
        if (error) *error = PSError(415, @"Unsupported book format");
    }
    return book;
}

@end

NSDictionary *PSRunEPUBSelfTest(NSError **error) {
    NSString *path = [[NSBundle mainBundle] pathForResource:@"PadStationSelfTest" ofType:@"epub"];
    if (path.length == 0) {
        if (error) *error = PSError(404, @"Bundled PadStationSelfTest.epub is missing");
        return nil;
    }
    NSError *readError = nil;
    NSData *data = [NSData dataWithContentsOfFile:path options:0 error:&readError];
    if (!data.length) {
        if (error) *error = readError ?: PSError(500, @"Could not read the bundled test EPUB");
        return nil;
    }

    NSDate *started = [NSDate date];
    NSError *parseError = nil;
    NSDictionary *book = [PSBookParser parseData:data name:path.lastPathComponent error:&parseError];
    if (!book) {
        if (error) *error = parseError ?: PSError(500, @"The bundled test EPUB did not parse");
        return nil;
    }

    NSArray *sections = book[@"sections"];
    NSMutableString *text = [NSMutableString string];
    for (NSDictionary *section in sections) {
        if (![section isKindOfClass:[NSDictionary class]]) continue;
        NSString *body = section[@"text"];
        if ([body isKindOfClass:[NSString class]]) [text appendString:body];
    }
    NSString *title = [book[@"title"] isKindOfClass:[NSString class]] ? book[@"title"] : @"";
    NSString *firstTitle = sections.count > 0 ? sections[0][@"title"] : @"";
    NSString *secondTitle = sections.count > 1 ? sections[1][@"title"] : @"";
    BOOL titleOK = [title rangeOfString:@"PadStation Self-Test" options:NSCaseInsensitiveSearch].location != NSNotFound;
    BOOL chaptersOK = sections.count == 2 &&
        [firstTitle isEqualToString:@"Chapter One"] && [secondTitle isEqualToString:@"Chapter Two"];
    BOOL textOK = [text rangeOfString:@"PSEPUB-SELF-TEST-OK"].location != NSNotFound &&
        [text rangeOfString:@"ZIP inflate"].location != NSNotFound;
    if (!titleOK || !chaptersOK || !textOK) {
        if (error) {
            *error = PSError(500, [NSString stringWithFormat:
                @"Unexpected EPUB self-test result (title %@, chapters %@, text %@)",
                titleOK ? @"ok" : @"bad", chaptersOK ? @"ok" : @"bad", textOK ? @"ok" : @"bad"]);
        }
        return nil;
    }

    NSTimeInterval elapsed = -[started timeIntervalSinceNow] * 1000.0;
    return @{
        @"title": title,
        @"chapters": @(sections.count),
        @"characters": @(text.length),
        @"milliseconds": @(elapsed),
        @"asset": path.lastPathComponent,
        @"sentinel": @"PSEPUB-SELF-TEST-OK"
    };
}
