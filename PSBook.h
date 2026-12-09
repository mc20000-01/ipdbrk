#import <Foundation/Foundation.h>

@interface PSBook : NSObject

@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *author;
@property (nonatomic, copy) NSString *provider;
@property (nonatomic) long long size;
@property (nonatomic) BOOL cached;

@property (nonatomic, readonly) NSString *displayTitle;
@property (nonatomic, readonly) NSString *format;

+ (instancetype)bookWithDictionary:(NSDictionary *)dictionary;

@end

@interface PSBookSection : NSObject

@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *text;

+ (instancetype)sectionWithDictionary:(NSDictionary *)dictionary;
- (NSDictionary *)dictionaryRepresentation;

@end

@interface PSBookClient : NSObject

+ (instancetype)shared;

- (BOOL)hasCachedBookNamed:(NSString *)name;

- (NSURLSessionDataTask *)fetchLibraryWithCompletion:(void (^)(NSArray<PSBook *> *books,
                                                              BOOL offline,
                                                              NSError *error))completion;
- (NSURLSessionDataTask *)fetchBookNamed:(NSString *)name
                            expectedSize:(long long)size
                              completion:(void (^)(NSString *title,
                                                   NSArray<PSBookSection *> *sections,
                                                   BOOL offline,
                                                   NSError *error))completion;

// Shared catalogue editing (title / author / provider) and online search.
- (NSURLSessionDataTask *)updateBookNamed:(NSString *)name
                                    title:(NSString *)title
                                   author:(NSString *)author
                                 provider:(NSString *)provider
                               completion:(void (^)(PSBook *book, NSError *error))completion;
- (NSURLSessionDataTask *)searchProvider:(NSString *)provider
                                   query:(NSString *)query
                              completion:(void (^)(NSArray<NSDictionary *> *results,
                                                   NSError *error))completion;
- (NSURLSessionDataTask *)downloadProviderResult:(NSDictionary *)result
                                     completion:(void (^)(PSBook *book, NSError *error))completion;

@end
