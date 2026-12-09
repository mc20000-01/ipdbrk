#import "PSBook.h"
#import "PSEpub.h"
#import "PadPointer.h"

static NSError *PSBookError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"PSBooks" code:code
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"Book request failed"}];
}

static NSString *PSBookCacheDirectory(void) {
    NSArray<NSString *> *paths = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,
                                                                      NSUserDomainMask, YES);
    NSString *base = paths.firstObject ?: NSTemporaryDirectory();
    return [base stringByAppendingPathComponent:@"PadStation/Books"];
}

static NSString *PSBookCacheKey(NSString *name) {
    NSData *data = [name dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
    NSString *key = [data base64EncodedStringWithOptions:0];
    key = [key stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    key = [key stringByReplacingOccurrencesOfString:@"+" withString:@"-"];
    return key.length ? key : @"book";
}

static NSString *PSBookCachePath(NSString *name, NSString *extension) {
    NSString *key = PSBookCacheKey(name);
    return [PSBookCacheDirectory() stringByAppendingPathComponent:
            [key stringByAppendingPathExtension:extension]];
}

@interface PSBookCache : NSObject

+ (instancetype)shared;
- (NSDictionary *)bookNamed:(NSString *)name;
- (BOOL)hasBookNamed:(NSString *)name;
- (BOOL)saveBook:(NSDictionary *)book source:(NSData *)source name:(NSString *)name;
- (NSArray<NSDictionary *> *)cachedLibrary;
- (BOOL)saveLibrary:(NSArray *)books;

@end

@implementation PSBookCache

+ (instancetype)shared {
    static PSBookCache *cache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [[PSBookCache alloc] init];
    });
    return cache;
}

- (BOOL)ensureDirectory {
    NSString *directory = PSBookCacheDirectory();
    NSFileManager *manager = [NSFileManager defaultManager];
    if ([manager fileExistsAtPath:directory]) return YES;
    NSError *error = nil;
    if (![manager createDirectoryAtPath:directory
            withIntermediateDirectories:YES attributes:nil error:&error]) {
        return NO;
    }
    NSURL *url = [NSURL fileURLWithPath:directory isDirectory:YES];
    [url setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:NULL];
    return YES;
}

- (NSDictionary *)bookNamed:(NSString *)name {
    if (!name.length) return nil;
    @synchronized(self) {
        NSData *data = [NSData dataWithContentsOfFile:PSBookCachePath(name, @"json")];
        if (!data.length) return nil;
        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        if (![json isKindOfClass:[NSDictionary class]]) return nil;
        NSDictionary *book = json;
        if ([book[@"version"] integerValue] != 1) return nil;
        if (![book[@"name"] isEqual:name]) return nil;
        if (![book[@"sections"] isKindOfClass:[NSArray class]]) return nil;
        return book;
    }
}

- (BOOL)hasBookNamed:(NSString *)name {
    return [self bookNamed:name] != nil;
}

- (BOOL)saveBook:(NSDictionary *)book source:(NSData *)source name:(NSString *)name {
    if (!book || !name.length) return NO;
    @synchronized(self) {
        if (![self ensureDirectory]) return NO;
        NSMutableDictionary *payload = [book mutableCopy];
        payload[@"version"] = @1;
        payload[@"name"] = name;
        payload[@"size"] = @(source.length);
        payload[@"cachedAt"] = @([[NSDate date] timeIntervalSince1970]);
        NSData *json = [NSJSONSerialization dataWithJSONObject:payload options:0 error:NULL];
        if (!json.length) return NO;
        BOOL saved = [json writeToFile:PSBookCachePath(name, @"json")
                              options:NSDataWritingAtomic error:NULL];
        if (source.length) {
            [source writeToFile:PSBookCachePath(name, @"src")
                        options:NSDataWritingAtomic error:NULL];
        }
        return saved;
    }
}

- (NSArray<NSDictionary *> *)cachedLibrary {
    @synchronized(self) {
        NSData *data = [NSData dataWithContentsOfFile:
                        [PSBookCacheDirectory() stringByAppendingPathComponent:@"library.json"]];
        if (!data.length) return nil;
        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        if (![json isKindOfClass:[NSDictionary class]]) return nil;
        NSDictionary *library = json;
        if ([library[@"version"] integerValue] != 1) return nil;
        NSArray *books = library[@"books"];
        return [books isKindOfClass:[NSArray class]] ? books : nil;
    }
}

- (BOOL)saveLibrary:(NSArray *)books {
    @synchronized(self) {
        if (![self ensureDirectory]) return NO;
        NSMutableArray<NSDictionary *> *rows = [NSMutableArray array];
        for (id row in books) {
            if (![row isKindOfClass:[NSDictionary class]]) continue;
            NSString *name = row[@"name"];
            if (![name isKindOfClass:[NSString class]] || !name.length) continue;
            NSMutableDictionary *entry = [NSMutableDictionary dictionary];
            entry[@"name"] = name;
            entry[@"size"] = @([row[@"size"] longLongValue]);
            for (NSString *key in @[@"title", @"author", @"provider"]) {
                if ([row[key] isKindOfClass:[NSString class]]) entry[key] = row[key];
            }
            [rows addObject:entry];
        }
        NSDictionary *payload = @{@"version": @1, @"books": rows,
                                  @"cachedAt": @([[NSDate date] timeIntervalSince1970])};
        NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:NULL];
        return [data writeToFile:[PSBookCacheDirectory() stringByAppendingPathComponent:@"library.json"]
                        options:NSDataWritingAtomic error:NULL];
    }
}

@end

@implementation PSBook

+ (instancetype)bookWithDictionary:(NSDictionary *)dictionary {
    PSBook *book = [[PSBook alloc] init];
    book.name = [dictionary[@"name"] isKindOfClass:[NSString class]] ? dictionary[@"name"] : @"";
    book.title = [dictionary[@"title"] isKindOfClass:[NSString class]] ? dictionary[@"title"] : @"";
    book.author = [dictionary[@"author"] isKindOfClass:[NSString class]] ? dictionary[@"author"] : @"";
    book.provider = [dictionary[@"provider"] isKindOfClass:[NSString class]] ? dictionary[@"provider"] : @"";
    book.size = [dictionary[@"size"] longLongValue];
    book.cached = [dictionary[@"cached"] boolValue];
    return book;
}

- (NSString *)displayTitle {
    // The catalogue title wins; fall back to the file name for books that were
    // dropped into books/ before they were ever edited.
    if (self.title.length) {
        return self.title;
    }
    NSString *title = [self.name stringByDeletingPathExtension];
    title = [title stringByReplacingOccurrencesOfString:@"_" withString:@" "];
    title = [title stringByReplacingOccurrencesOfString:@"-" withString:@" "];
    return title.length ? title : self.name;
}

- (NSString *)format {
    NSString *extension = [self.name pathExtension];
    return extension.length ? [extension uppercaseString] : @"BOOK";
}

@end

@implementation PSBookSection

+ (instancetype)sectionWithDictionary:(NSDictionary *)dictionary {
    PSBookSection *section = [[PSBookSection alloc] init];
    section.title = [dictionary[@"title"] isKindOfClass:[NSString class]] ? dictionary[@"title"] : @"";
    section.text = [dictionary[@"text"] isKindOfClass:[NSString class]] ? dictionary[@"text"] : @"";
    return section;
}

- (NSDictionary *)dictionaryRepresentation {
    return @{@"title": self.title ?: @"", @"text": self.text ?: @""};
}

@end

@interface PSBookClient ()

@property (nonatomic, strong) dispatch_queue_t workQueue;

@end

@implementation PSBookClient

+ (instancetype)shared {
    static PSBookClient *client = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        client = [[PSBookClient alloc] init];
    });
    return client;
}

- (instancetype)init {
    if ((self = [super init])) {
        _workQueue = dispatch_queue_create("com.padstation.books", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (BOOL)hasCachedBookNamed:(NSString *)name {
    return [[PSBookCache shared] hasBookNamed:name];
}

- (NSMutableURLRequest *)requestForPath:(NSString *)path {
    NSString *base = [PadPointer shared].serverURLString;
    if (base.length == 0) {
        return nil;
    }
    NSURL *url = [NSURL URLWithString:[base stringByAppendingString:path]];
    if (!url) {
        return nil;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.timeoutInterval = 20.0;
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    [request setValue:@"PadStation/1.13" forHTTPHeaderField:@"User-Agent"];
    return request;
}

- (NSError *)errorForStatus:(NSInteger)status json:(id)json fallback:(NSString *)fallback {
    NSString *message = nil;
    if ([json isKindOfClass:[NSDictionary class]]) {
        message = json[@"error"];
    }
    if (message.length == 0) {
        message = [NSString stringWithFormat:@"%@ (HTTP %ld)", fallback, (long)status];
    }
    return PSBookError(status, message);
}

- (NSString *)pathEncodedName:(NSString *)name {
    NSMutableCharacterSet *allowed = [[NSCharacterSet URLPathAllowedCharacterSet] mutableCopy];
    [allowed removeCharactersInString:@"/?#"];
    return [name stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: @"";
}

- (NSArray<PSBook *> *)booksFromJSON:(id)json {
    NSArray *rows = [json isKindOfClass:[NSDictionary class]] ? json[@"books"] : nil;
    NSMutableArray<PSBook *> *books = [NSMutableArray array];
    if ([rows isKindOfClass:[NSArray class]]) {
        for (NSDictionary *row in rows) {
            if (![row isKindOfClass:[NSDictionary class]]) continue;
            PSBook *book = [PSBook bookWithDictionary:row];
            if (book.name.length) [books addObject:book];
        }
    }
    return books;
}

- (NSArray<PSBook *> *)markCachedBooks:(NSArray<PSBook *> *)books {
    for (PSBook *book in books) {
        book.cached = [[PSBookCache shared] hasBookNamed:book.name];
    }
    return books;
}

- (NSArray<PSBook *> *)booksFromCachedLibrary:(NSArray<NSDictionary *> *)rows {
    NSMutableArray<PSBook *> *books = [NSMutableArray array];
    for (NSDictionary *row in rows) {
        if (![row isKindOfClass:[NSDictionary class]]) continue;
        PSBook *book = [PSBook bookWithDictionary:row];
        if (book.name.length) [books addObject:book];
    }
    return [self markCachedBooks:books];
}

- (NSArray<PSBookSection *> *)sectionsFromDictionary:(NSDictionary *)dictionary {
    NSArray *rows = dictionary[@"sections"];
    if (![rows isKindOfClass:[NSArray class]]) return nil;
    NSMutableArray<PSBookSection *> *sections = [NSMutableArray array];
    for (NSDictionary *row in rows) {
        if ([row isKindOfClass:[NSDictionary class]]) {
            [sections addObject:[PSBookSection sectionWithDictionary:row]];
        }
    }
    return sections;
}

- (void)completeWithCachedLibrary:(NSError *)error
                       completion:(void (^)(NSArray<PSBook *> *, BOOL, NSError *))completion {
    NSArray<NSDictionary *> *rows = [[PSBookCache shared] cachedLibrary];
    if (rows != nil) {
        NSArray<PSBook *> *books = [self booksFromCachedLibrary:rows];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(books, YES, nil);
        });
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (completion) {
            completion(nil, NO, error ?: PSBookError(0, @"Could not list books"));
        }
    });
}

- (NSURLSessionDataTask *)fetchLibraryWithCompletion:(void (^)(NSArray<PSBook *> *,
                                                              BOOL,
                                                              NSError *))completion {
    NSMutableURLRequest *request = [self requestForPath:@"/books/"];
    if (!request) {
        [self completeWithCachedLibrary:PSBookError(0, @"Set the PadStation server in More first.")
                             completion:completion];
        return nil;
    }
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        if (error) {
            [self completeWithCachedLibrary:error completion:completion];
            return;
        }
        if (status < 200 || status >= 300) {
            NSError *failure = [self errorForStatus:status json:json fallback:@"Could not list books"];
            [self completeWithCachedLibrary:failure completion:completion];
            return;
        }
        NSArray<PSBook *> *books = [self booksFromJSON:json];
        if (![json isKindOfClass:[NSDictionary class]] ||
            ![json[@"books"] isKindOfClass:[NSArray class]]) {
            [self completeWithCachedLibrary:PSBookError(422, @"The PadStation server returned an invalid book list")
                                 completion:completion];
            return;
        }
        NSMutableArray<NSDictionary *> *rows = [NSMutableArray array];
        for (PSBook *book in books) {
            NSMutableDictionary *row = [NSMutableDictionary dictionary];
            row[@"name"] = book.name;
            row[@"size"] = @(book.size);
            if (book.title.length) row[@"title"] = book.title;
            if (book.author.length) row[@"author"] = book.author;
            if (book.provider.length) row[@"provider"] = book.provider;
            [rows addObject:row];
        }
        [[PSBookCache shared] saveLibrary:rows];
        [self markCachedBooks:books];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(books, NO, nil);
        });
    }];
    [task resume];
    return task;
}

- (void)completeWithCachedBook:(NSDictionary *)cached
                          name:(NSString *)name
                         error:(NSError *)error
                    completion:(void (^)(NSString *, NSArray<PSBookSection *> *, BOOL, NSError *))completion {
    if (cached) {
        NSArray<PSBookSection *> *sections = [self sectionsFromDictionary:cached];
        if (sections.count) {
            NSString *title = [cached[@"title"] isKindOfClass:[NSString class]] ? cached[@"title"] : name;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(title, sections, YES, nil);
            });
            return;
        }
    }
    NSError *failure = error ?: PSBookError(0, @"Could not load this book");
    dispatch_async(dispatch_get_main_queue(), ^{
        if (completion) completion(nil, nil, NO, failure);
    });
}

- (NSMutableURLRequest *)jsonRequestForPath:(NSString *)path payload:(NSDictionary *)payload {
    NSMutableURLRequest *request = [self requestForPath:path];
    if (!request) {
        return nil;
    }
    request.HTTPMethod = @"POST";
    request.timeoutInterval = 120.0;
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    request.HTTPBody = [NSJSONSerialization dataWithJSONObject:payload ?: @{} options:0 error:NULL];
    return request;
}

- (void)deliverBook:(PSBook *)book error:(NSError *)error
         completion:(void (^)(PSBook *book, NSError *error))completion {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (completion) completion(book, error);
    });
}

- (NSURLSessionDataTask *)updateBookNamed:(NSString *)name
                                    title:(NSString *)title
                                   author:(NSString *)author
                                 provider:(NSString *)provider
                               completion:(void (^)(PSBook *book, NSError *error))completion {
    NSDictionary *payload = @{ @"name": name ?: @"", @"title": title ?: @"",
                               @"author": author ?: @"", @"provider": provider ?: @"" };
    NSMutableURLRequest *request = [self jsonRequestForPath:@"/api/library/update" payload:payload];
    if (!request) {
        [self deliverBook:nil error:PSBookError(0, @"Set the PadStation server in More first.")
               completion:completion];
        return nil;
    }
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        if (error) {
            [self deliverBook:nil error:error completion:completion];
            return;
        }
        if (status < 200 || status >= 300) {
            [self deliverBook:nil error:[self errorForStatus:status json:json fallback:@"Could not update the book"]
                   completion:completion];
            return;
        }
        NSDictionary *row = [json isKindOfClass:[NSDictionary class]] ? json[@"book"] : nil;
        PSBook *book = [row isKindOfClass:[NSDictionary class]] ? [PSBook bookWithDictionary:row] : nil;
        [self deliverBook:book error:nil completion:completion];
    }];
    [task resume];
    return task;
}

- (NSURLSessionDataTask *)searchProvider:(NSString *)provider
                                   query:(NSString *)query
                              completion:(void (^)(NSArray<NSDictionary *> *results,
                                                   NSError *error))completion {
    NSString *escaped = [query stringByAddingPercentEncodingWithAllowedCharacters:
                         [NSCharacterSet URLQueryAllowedCharacterSet]] ?: @"";
    NSMutableURLRequest *request = [self requestForPath:
        [NSString stringWithFormat:@"/api/library/search?provider=%@&q=%@", provider ?: @"gutenberg", escaped]];
    if (!request) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(@[], PSBookError(0, @"Set the PadStation server in More first."));
        });
        return nil;
    }
    request.timeoutInterval = 30.0;
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        NSError *failure = nil;
        NSArray *results = nil;
        if (error) {
            failure = error;
        } else if (status < 200 || status >= 300) {
            failure = [self errorForStatus:status json:json fallback:@"Search failed"];
        } else if ([json isKindOfClass:[NSDictionary class]] && [json[@"results"] isKindOfClass:[NSArray class]]) {
            results = json[@"results"];
        } else {
            failure = PSBookError(422, @"The PadStation server returned an invalid search result");
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(results ?: @[], failure);
        });
    }];
    [task resume];
    return task;
}

- (NSURLSessionDataTask *)downloadProviderResult:(NSDictionary *)result
                                     completion:(void (^)(PSBook *book, NSError *error))completion {
    NSDictionary *payload = @{ @"provider": result[@"provider"] ?: @"gutenberg",
                               @"id": result[@"id"] ?: @"",
                               @"title": result[@"title"] ?: @"",
                               @"author": result[@"author"] ?: @"" };
    NSMutableURLRequest *request = [self jsonRequestForPath:@"/api/library/download" payload:payload];
    if (!request) {
        [self deliverBook:nil error:PSBookError(0, @"Set the PadStation server in More first.")
               completion:completion];
        return nil;
    }
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        if (error) {
            [self deliverBook:nil error:error completion:completion];
            return;
        }
        if (status < 200 || status >= 300) {
            [self deliverBook:nil error:[self errorForStatus:status json:json fallback:@"Download failed"]
                   completion:completion];
            return;
        }
        NSDictionary *row = [json isKindOfClass:[NSDictionary class]] ? json[@"book"] : nil;
        PSBook *book = [row isKindOfClass:[NSDictionary class]] ? [PSBook bookWithDictionary:row] : nil;
        [self deliverBook:book error:nil completion:completion];
    }];
    [task resume];
    return task;
}

- (NSURLSessionDataTask *)fetchBookNamed:(NSString *)name
                            expectedSize:(long long)size
                              completion:(void (^)(NSString *,
                                                   NSArray<PSBookSection *> *,
                                                   BOOL,
                                                   NSError *))completion {
    NSDictionary *cached = [[PSBookCache shared] bookNamed:name];
    NSArray<PSBookSection *> *cachedSections = cached ? [self sectionsFromDictionary:cached] : nil;
    if (cachedSections.count) {
        long long cachedSize = [cached[@"size"] longLongValue];
        if (size <= 0 || cachedSize == size) {
            NSString *title = [cached[@"title"] isKindOfClass:[NSString class]] ? cached[@"title"] : name;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(title, cachedSections, NO, nil);
            });
            return nil;
        }
    }

    NSString *path = [NSString stringWithFormat:@"/books/%@", [self pathEncodedName:name]];
    NSMutableURLRequest *request = [self requestForPath:path];
    if (!request) {
        [self completeWithCachedBook:cached name:name
                               error:PSBookError(0, @"Set the PadStation server in More first, or open this book once while the laptop is reachable.")
                          completion:completion];
        return nil;
    }
    request.timeoutInterval = 30.0;
    [request setValue:@"*/*" forHTTPHeaderField:@"Accept"];

    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        if (error) {
            [self completeWithCachedBook:cached name:name error:error completion:completion];
            return;
        }
        if (status < 200 || status >= 300) {
            id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
            NSError *failure = [self errorForStatus:status json:json fallback:@"Could not download book"];
            [self completeWithCachedBook:cached name:name error:failure completion:completion];
            return;
        }
        if (!data.length) {
            [self completeWithCachedBook:cached name:name
                                   error:PSBookError(422, @"The PadStation server returned an empty book")
                              completion:completion];
            return;
        }

        dispatch_async(self.workQueue, ^{
            NSError *parseError = nil;
            NSDictionary *parsed = [PSBookParser parseData:data name:name error:&parseError];
            NSArray<PSBookSection *> *sections = parsed ? [self sectionsFromDictionary:parsed] : nil;
            if (!parsed || sections.count == 0) {
                [self completeWithCachedBook:cached name:name
                                       error:parseError ?: PSBookError(422, @"No readable text was found in this book")
                                  completion:completion];
                return;
            }
            [[PSBookCache shared] saveBook:parsed source:data name:name];
            NSString *title = [parsed[@"title"] isKindOfClass:[NSString class]] ? parsed[@"title"] : name;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(title, sections, NO, nil);
            });
        });
    }];
    [task resume];
    return task;
}

@end
