#import "MCMusicClient.h"
#import "PSKeychain.h"
#import "Theme.h"
#import <AVFoundation/AVFoundation.h>
#import <math.h>
#import <stdlib.h>

static BOOL MCLogEnabled(void) {
    static BOOL enabled = NO;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        enabled = getenv("PADSTATION_LOG") != NULL;
    });
    return enabled;
}

#define MCLog(fmt, ...) do { if (MCLogEnabled()) NSLog(@"[mcmusic] " fmt, ##__VA_ARGS__); } while (0)

NSString *const MCMusicAuthDidChangeNotification = @"MCMusicAuthDidChangeNotification";
NSString *const MCMusicBaseURLDidChangeNotification = @"MCMusicBaseURLDidChangeNotification";
NSString *const MCMusicProfileDidChangeNotification = @"MCMusicProfileDidChangeNotification";

static NSString *const MCTokenKey = @"mcmusic.device-token";
static NSString *const MCAccountKey = @"mcmusic.account";
static NSString *const MCBaseURLKey = @"mcmusic.base-url";
static NSString *const MCDeviceHashKey = @"mcmusic.device-hash";

static NSError *MCError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"MCMusic" code:code
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"Request failed"}];
}

@implementation MCUser

+ (instancetype)userWithDictionary:(NSDictionary *)dictionary {
    MCUser *user = [[MCUser alloc] init];
    user.userID = [dictionary[@"id"] integerValue];
    user.username = [dictionary[@"username"] isKindOfClass:[NSString class]] ? dictionary[@"username"] : @"";
    user.email = [dictionary[@"email"] isKindOfClass:[NSString class]] ? dictionary[@"email"] : @"";
    user.isAdmin = [dictionary[@"is_admin"] boolValue];
    user.roturLinked = [dictionary[@"rotur_linked"] boolValue] ||
        [dictionary[@"rotur_id"] isKindOfClass:[NSString class]];
    return user;
}

@end

@implementation MCTrack

+ (instancetype)trackWithDictionary:(NSDictionary *)dictionary {
    MCTrack *track = [[MCTrack alloc] init];
    track.trackID = [dictionary[@"id"] integerValue];
    track.title = [dictionary[@"title"] isKindOfClass:[NSString class]] ? dictionary[@"title"] : @"Unknown title";
    track.artist = [dictionary[@"artist"] isKindOfClass:[NSString class]] ? dictionary[@"artist"] : @"Unknown artist";
    track.album = [dictionary[@"album"] isKindOfClass:[NSString class]] ? dictionary[@"album"] : @"";
    track.duration = [dictionary[@"duration"] doubleValue];
    track.liked = [dictionary[@"liked"] boolValue];
    track.explicit = [dictionary[@"explicit"] boolValue];
    return track;
}

- (NSString *)durationText {
    if (self.duration <= 0) {
        return @"";
    }
    return MCTimeString(self.duration);
}

@end

@interface MCMusicClient ()

@property (nonatomic, copy) NSString *token;
@property (nonatomic) BOOL unauthorizedRetryDone;
@property (nonatomic, copy) NSString *account;
@property (nonatomic, strong) MCUser *currentUser;

- (NSMutableURLRequest *)requestForPath:(NSString *)path method:(NSString *)method;
- (void)sendJSONRequest:(NSMutableURLRequest *)request
                   body:(id)body
             completion:(void (^)(id json, NSInteger status, NSError *error))completion;
- (void)adoptSessionToken:(NSString *)token
                    user:(NSDictionary *)userInfo
          fallbackAccount:(NSString *)account;
- (NSString *)queryEscaped:(NSString *)value;

@end

@implementation MCMusicClient {
    NSCache *_coverCache;
    NSMutableDictionary<NSNumber *, NSMutableArray *> *_coverWaiters;
}

@synthesize baseURLString = _baseURLString;

+ (instancetype)shared {
    static MCMusicClient *client = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        client = [[MCMusicClient alloc] init];
    });
    return client;
}

- (instancetype)init {
    if ((self = [super init])) {
        _coverCache = [[NSCache alloc] init];
        _coverCache.countLimit = 200;
        _coverCache.totalCostLimit = 40 * 1024 * 1024;
        _coverWaiters = [NSMutableDictionary dictionary];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSString *base = [defaults stringForKey:MCBaseURLKey];
        if (base.length == 0) {
            base = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"MCMusicURL"];
        }
        if (base.length == 0) {
            base = @"https://mcmusic.sdisk.us";
        }
        _baseURLString = [self cleanedBase:base];
        _token = [PSKeychain stringForKey:MCTokenKey];
        _account = [PSKeychain stringForKey:MCAccountKey];
        if (_token.length) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self refreshProfileWithCompletion:nil];
            });
        }
    }
    return self;
}

- (NSString *)cleanedBase:(NSString *)value {
    NSString *clean = [(value ?: @"") stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (clean.length && [clean rangeOfString:@"://"].location == NSNotFound) {
        clean = [@"https://" stringByAppendingString:clean];
    }
    while ([clean hasSuffix:@"/"]) {
        clean = [clean substringToIndex:clean.length - 1];
    }
    return clean;
}

- (NSString *)baseURLString {
    return _baseURLString;
}

- (NSString *)account {
    return self.currentUser.username.length ? self.currentUser.username : (_account ?: @"");
}

- (BOOL)isLoggedIn {
    return _token.length > 0;
}

- (BOOL)isAdmin {
    return self.currentUser.isAdmin;
}

- (void)refreshProfileWithCompletion:(void (^)(NSError *))completion {
    if (!self.token.length) {
        if (completion) completion(MCError(401, @"Not signed in"));
        return;
    }
    NSMutableURLRequest *request = [self requestForPath:@"/api/me" method:@"GET"];
    [self sendJSONRequest:request body:nil completion:^(id json, NSInteger status, NSError *error) {
        if (error) {
            if (status == 401) {
                // One 401 can be a transient server hiccup; only drop the saved
                // session after a second, deliberate failure.
                if (self.unauthorizedRetryDone) {
                    [self clearSession];
                } else {
                    self.unauthorizedRetryDone = YES;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                                   dispatch_get_main_queue(), ^{
                        [self refreshProfileWithCompletion:completion];
                    });
                    return;
                }
            }
            if (completion) completion(error);
            return;
        }
        self.unauthorizedRetryDone = NO;
        if (![json isKindOfClass:[NSDictionary class]]) {
            if (completion) completion(MCError(500, @"Unexpected profile response"));
            return;
        }
        self.currentUser = [MCUser userWithDictionary:json];
        if (self.currentUser.username.length) {
            self.account = self.currentUser.username;
        }
        [[NSNotificationCenter defaultCenter] postNotificationName:MCMusicProfileDidChangeNotification object:self];
        if (completion) completion(nil);
    }];
}

- (void)setBaseURLString:(NSString *)value {
    NSString *clean = [self cleanedBase:value];
    if (clean.length == 0) {
        return;
    }
    _baseURLString = clean;
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:clean forKey:MCBaseURLKey];
    [defaults synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:MCMusicBaseURLDidChangeNotification object:self];
}

- (NSString *)deviceHash {
    // The server binds device tokens to this hash, so it must survive an app
    // upgrade. NSUserDefaults is wiped when the system app is replaced, which
    // invalidated every token and logged the user out; the Keychain copy keeps
    // the same identity across updates.
    NSString *mine = [PSKeychain stringForKey:MCDeviceHashKey];
    if (mine.length) {
        [[NSUserDefaults standardUserDefaults] setObject:mine forKey:MCDeviceHashKey];
        return mine;
    }
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *hash = [defaults stringForKey:MCDeviceHashKey];
    if (hash.length == 0) {
        NSUUID *vendor = [[UIDevice currentDevice] identifierForVendor];
        hash = vendor.UUIDString ?: [[NSUUID UUID] UUIDString];
    }
    [defaults setObject:hash forKey:MCDeviceHashKey];
    [defaults synchronize];
    [PSKeychain setString:hash forKey:MCDeviceHashKey];
    return hash;
}

- (NSMutableURLRequest *)requestForPath:(NSString *)path method:(NSString *)method {
    NSURL *url = [NSURL URLWithString:[_baseURLString stringByAppendingString:path]];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = method;
    request.timeoutInterval = 20.0;
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    [request setValue:@"PadStation/1.13" forHTTPHeaderField:@"User-Agent"];
    if (self.token.length) {
        [request setValue:[@"Bearer " stringByAppendingString:self.token] forHTTPHeaderField:@"Authorization"];
    }
    return request;
}

- (void)sendJSONRequest:(NSMutableURLRequest *)request
                   body:(id)body
             completion:(void (^)(id json, NSInteger status, NSError *error))completion {
    if (body) {
        NSError *encodeError = nil;
        NSData *data = [NSJSONSerialization dataWithJSONObject:body options:0 error:&encodeError];
        if (encodeError) {
            completion(nil, 0, encodeError);
            return;
        }
        request.HTTPBody = data;
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    [[[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        id json = nil;
        if (data.length) {
            json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        }
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, status, error); });
            return;
        }
        if (status < 200 || status >= 300) {
            NSString *message = nil;
            if ([json isKindOfClass:[NSDictionary class]]) {
                message = json[@"error"];
            }
            if (message.length == 0) {
                message = [NSString stringWithFormat:@"Server returned %ld", (long)status];
            }
            dispatch_async(dispatch_get_main_queue(), ^{ completion(json, status, MCError(status, message)); });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(json, status, nil); });
    }] resume];
}

- (void)adoptSessionToken:(NSString *)token
                    user:(NSDictionary *)userInfo
          fallbackAccount:(NSString *)account {
    self.token = token;
    self.currentUser = [userInfo isKindOfClass:[NSDictionary class]] ? [MCUser userWithDictionary:userInfo] : nil;
    self.account = self.currentUser.username.length ? self.currentUser.username : (account ?: @"");
    [PSKeychain setString:token forKey:MCTokenKey];
    [PSKeychain setString:self.account forKey:MCAccountKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:MCMusicAuthDidChangeNotification object:self];
    [[NSNotificationCenter defaultCenter] postNotificationName:MCMusicProfileDidChangeNotification object:self];
}

- (void)loginWithIdentifier:(NSString *)identifier
                    password:(NSString *)password
                  completion:(void (^)(NSError *error))completion {
    NSMutableURLRequest *request = [self requestForPath:@"/api/auth/app/login" method:@"POST"];
    NSDictionary *body = @{
        @"username": identifier ?: @"",
        @"password": password ?: @"",
        @"device": @"PadStation",
        @"device_hash": [self deviceHash]
    };
    MCLog(@"login attempt base=%@ user=%@", _baseURLString, identifier);
    [self sendJSONRequest:request body:body completion:^(id json, NSInteger status, NSError *error) {
        MCLog(@"login result status=%ld error=%@", (long)status, error.localizedDescription);
        if (error || ![json isKindOfClass:[NSDictionary class]]) {
            if (completion) completion(error ?: MCError(500, @"Unexpected server response"));
            return;
        }
        NSString *token = json[@"token"];
        if (token.length == 0) {
            if (completion) completion(MCError(500, @"Server did not return a device token"));
            return;
        }
        NSDictionary *userInfo = [json[@"user"] isKindOfClass:[NSDictionary class]] ? json[@"user"] : nil;
        [self adoptSessionToken:token user:userInfo fallbackAccount:[identifier copy]];
        if (completion) completion(nil);
    }];
}

- (void)loginWithPairingCode:(NSString *)code
                  completion:(void (^)(NSError *error))completion {
    NSString *normalized = [[code ?: @"" stringByReplacingOccurrencesOfString:@"-" withString:@""]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (normalized.length == 0) {
        if (completion) completion(MCError(400, @"Enter the pairing code shown on your other device."));
        return;
    }
    NSMutableURLRequest *request = [self requestForPath:@"/api/devices/claim" method:@"POST"];
    NSDictionary *body = @{
        @"code": normalized,
        @"name": @"PadStation iPad",
        @"device_hash": [self deviceHash]
    };
    [self sendJSONRequest:request body:body completion:^(id json, NSInteger status, NSError *error) {
        if (error || ![json isKindOfClass:[NSDictionary class]]) {
            if (completion) completion(error ?: MCError(500, @"Unexpected pairing response"));
            return;
        }
        NSString *token = json[@"token"];
        if (token.length == 0) {
            if (completion) completion(MCError(500, @"The server did not return a device token"));
            return;
        }
        NSDictionary *userInfo = [json[@"user"] isKindOfClass:[NSDictionary class]] ? json[@"user"] : nil;
        [self adoptSessionToken:token user:userInfo fallbackAccount:nil];
        if (completion) completion(nil);
    }];
}

- (NSURL *)roturSignInURL {
    NSString *hash = [self queryEscaped:[self deviceHash]];
    NSString *url = [NSString stringWithFormat:@"%@/api/auth/rotur/authorize?app=1&device_hash=%@",
                     _baseURLString, hash];
    return [NSURL URLWithString:url];
}

- (void)acceptAuthToken:(NSString *)token
                account:(NSString *)account
             completion:(void (^)(NSError *error))completion {
    if (token.length == 0) {
        if (completion) completion(MCError(400, @"The sign-in link did not contain a device token."));
        return;
    }
    NSDictionary *userInfo = account.length ? @{@"username": account} : nil;
    [self adoptSessionToken:token user:userInfo fallbackAccount:account];
    [self refreshProfileWithCompletion:^(NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)createPairingCodeWithCompletion:(void (^)(NSDictionary *, NSError *))completion {
    NSMutableURLRequest *request = [self requestForPath:@"/api/devices/code" method:@"POST"];
    [self sendJSONRequest:request body:@{} completion:^(id json, NSInteger status, NSError *error) {
        if (error || ![json isKindOfClass:[NSDictionary class]]) {
            if (completion) completion(nil, error ?: MCError(500, @"Unexpected pairing response"));
            return;
        }
        if (completion) completion(json, nil);
    }];
}

- (void)logoutWithCompletion:(void (^)(void))completion {
    NSMutableURLRequest *request = [self requestForPath:@"/api/auth/app/logout" method:@"POST"];
    // Signing out locally must not hang on a slow or unreachable server.
    request.timeoutInterval = 5.0;
    [[[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        [self clearSession];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) {
                completion();
            }
        });
    }] resume];
}

- (void)clearSession {
    self.token = nil;
    self.account = nil;
    self.currentUser = nil;
    [PSKeychain removeKey:MCTokenKey];
    [PSKeychain removeKey:MCAccountKey];
    [_coverCache removeAllObjects];
    [[NSNotificationCenter defaultCenter] postNotificationName:MCMusicAuthDidChangeNotification object:self];
    [[NSNotificationCenter defaultCenter] postNotificationName:MCMusicProfileDidChangeNotification object:self];
}

- (NSURLSessionDataTask *)fetchTracksWithQuery:(NSString *)query
                                    completion:(void (^)(NSArray<MCTrack *> *, NSError *))completion {
    NSString *path = @"/api/tracks?limit=2000";
    if (query.length) {
        // URLQueryAllowedCharacterSet still permits parameter separators, so
        // strip them or a query containing "&" would corrupt the request.
        NSMutableCharacterSet *allowed = [[NSCharacterSet URLQueryAllowedCharacterSet] mutableCopy];
        [allowed removeCharactersInString:@"&+=?#"];
        NSString *escaped = [query stringByAddingPercentEncodingWithAllowedCharacters:allowed];
        path = [path stringByAppendingFormat:@"&q=%@", escaped ?: @""];
    }
    NSMutableURLRequest *request = [self requestForPath:path method:@"GET"];
    MCLog(@"tracks request base=%@ query=%@", _baseURLString, query);
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        MCLog(@"tracks result status=%ld error=%@", (long)status, error.localizedDescription);
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, error); });
            return;
        }
        if (status == 401) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, MCError(401, @"Session expired. Please sign in again."));
            });
            return;
        }
        if (status < 200 || status >= 300) {
            NSString *message = [json isKindOfClass:[NSDictionary class]] ? json[@"error"] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, MCError(status, message ?: @"Could not load tracks"));
            });
            return;
        }
        NSArray *rows = [json isKindOfClass:[NSDictionary class]] ? json[@"tracks"] : nil;
        NSMutableArray *tracks = [NSMutableArray array];
        if ([rows isKindOfClass:[NSArray class]]) {
            for (NSDictionary *row in rows) {
                if ([row isKindOfClass:[NSDictionary class]]) {
                    [tracks addObject:[MCTrack trackWithDictionary:row]];
                }
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(tracks, nil); });
    }];
    [task resume];
    return task;
}

- (NSArray<MCTrack *> *)tracksFromJSON:(id)json {
    NSArray *rows = [json isKindOfClass:[NSDictionary class]] ? json[@"tracks"] : nil;
    NSMutableArray<MCTrack *> *tracks = [NSMutableArray array];
    if ([rows isKindOfClass:[NSArray class]]) {
        for (NSDictionary *row in rows) {
            if ([row isKindOfClass:[NSDictionary class]]) {
                [tracks addObject:[MCTrack trackWithDictionary:row]];
            }
        }
    }
    return tracks;
}

- (NSURLSessionDataTask *)fetchTracksAtPath:(NSString *)path
                                  completion:(void (^)(NSArray<MCTrack *> *, NSError *))completion {
    NSMutableURLRequest *request = [self requestForPath:path method:@"GET"];
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, error); });
            return;
        }
        if (status < 200 || status >= 300) {
            NSString *message = [json isKindOfClass:[NSDictionary class]] ? json[@"error"] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, MCError(status, message ?: @"Could not load tracks"));
            });
            return;
        }
        NSArray<MCTrack *> *tracks = [self tracksFromJSON:json];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(tracks, nil); });
    }];
    [task resume];
    return task;
}

- (NSURLSessionDataTask *)fetchArrayAtPath:(NSString *)path
                                       key:(NSString *)key
                                completion:(void (^)(NSArray<NSDictionary *> *, NSError *))completion {
    NSMutableURLRequest *request = [self requestForPath:path method:@"GET"];
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, error); });
            return;
        }
        if (status < 200 || status >= 300) {
            NSString *message = [json isKindOfClass:[NSDictionary class]] ? json[@"error"] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, MCError(status, message ?: @"Could not load library"));
            });
            return;
        }
        NSArray *rows = [json isKindOfClass:[NSDictionary class]] ? json[key] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            completion([rows isKindOfClass:[NSArray class]] ? rows : @[], nil);
        });
    }];
    [task resume];
    return task;
}

- (NSString *)queryEscaped:(NSString *)value {
    NSMutableCharacterSet *allowed = [[NSCharacterSet URLQueryAllowedCharacterSet] mutableCopy];
    [allowed removeCharactersInString:@"&+=?#"];
    return [value stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: @"";
}

- (NSURLSessionDataTask *)fetchAlbumsWithCompletion:(void (^)(NSArray<NSDictionary *> *, NSError *))completion {
    return [self fetchArrayAtPath:@"/api/albums?limit=200&min_tracks=1" key:@"albums" completion:completion];
}

- (NSURLSessionDataTask *)fetchArtistsWithCompletion:(void (^)(NSArray<NSDictionary *> *, NSError *))completion {
    return [self fetchArrayAtPath:@"/api/artists" key:@"artists" completion:completion];
}

- (NSURLSessionDataTask *)fetchPlaylistsWithCompletion:(void (^)(NSArray<NSDictionary *> *, NSError *))completion {
    return [self fetchArrayAtPath:@"/api/playlists" key:@"playlists" completion:completion];
}

- (NSURLSessionDataTask *)fetchAlbumNamed:(NSString *)name
                               completion:(void (^)(NSArray<MCTrack *> *, NSError *))completion {
    NSString *path = [NSString stringWithFormat:@"/api/album?name=%@", [self queryEscaped:name ?: @""]];
    return [self fetchTracksAtPath:path completion:completion];
}

- (NSURLSessionDataTask *)fetchArtistNamed:(NSString *)name
                                completion:(void (^)(NSArray<MCTrack *> *, NSError *))completion {
    NSString *path = [NSString stringWithFormat:@"/api/artist?name=%@", [self queryEscaped:name ?: @""]];
    return [self fetchTracksAtPath:path completion:completion];
}

- (NSURLSessionDataTask *)fetchPlaylistID:(NSInteger)playlistID
                               completion:(void (^)(NSArray<MCTrack *> *, NSError *))completion {
    NSString *path = [NSString stringWithFormat:@"/api/playlists/%ld", (long)playlistID];
    return [self fetchTracksAtPath:path completion:completion];
}

- (void)createPlaylistNamed:(NSString *)name
                 completion:(void (^)(NSDictionary *playlist, NSError *error))completion {
    NSString *clean = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (clean.length == 0) {
        if (completion) completion(nil, MCError(400, @"Enter a playlist name."));
        return;
    }
    NSMutableURLRequest *request = [self requestForPath:@"/api/playlists" method:@"POST"];
    [self sendJSONRequest:request body:@{@"name": clean} completion:^(id json, NSInteger status, NSError *error) {
        if (error || ![json isKindOfClass:[NSDictionary class]]) {
            if (completion) completion(nil, error ?: MCError(500, @"Unexpected playlist response"));
            return;
        }
        if (completion) completion(json, nil);
    }];
}

- (void)renamePlaylistID:(NSInteger)playlistID
                    name:(NSString *)name
              completion:(void (^)(NSError *error))completion {
    NSString *clean = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (clean.length == 0) {
        if (completion) completion(MCError(400, @"Enter a playlist name."));
        return;
    }
    NSString *path = [NSString stringWithFormat:@"/api/playlists/%ld", (long)playlistID];
    NSMutableURLRequest *request = [self requestForPath:path method:@"PATCH"];
    [self sendJSONRequest:request body:@{@"name": clean} completion:^(id json, NSInteger status, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)deletePlaylistID:(NSInteger)playlistID
              completion:(void (^)(NSError *error))completion {
    NSString *path = [NSString stringWithFormat:@"/api/playlists/%ld", (long)playlistID];
    NSMutableURLRequest *request = [self requestForPath:path method:@"DELETE"];
    [self sendJSONRequest:request body:nil completion:^(id json, NSInteger status, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)addTrackID:(NSInteger)trackID
      toPlaylistID:(NSInteger)playlistID
        completion:(void (^)(NSError *error))completion {
    NSString *path = [NSString stringWithFormat:@"/api/playlists/%ld/tracks", (long)playlistID];
    NSMutableURLRequest *request = [self requestForPath:path method:@"POST"];
    [self sendJSONRequest:request body:@{@"track_id": @(trackID)} completion:^(id json, NSInteger status, NSError *error) {
        if (completion) completion(error);
    }];
}

- (NSURLSessionDataTask *)fetchLikedTracksWithCompletion:(void (^)(NSArray<MCTrack *> *, NSError *))completion {
    return [self fetchTracksAtPath:@"/api/likes" completion:completion];
}

- (void)toggleLikeForTrackID:(NSInteger)trackID
                  completion:(void (^)(BOOL, NSError *))completion {
    NSString *path = [NSString stringWithFormat:@"/api/like/%ld", (long)trackID];
    NSMutableURLRequest *request = [self requestForPath:path method:@"POST"];
    [self sendJSONRequest:request body:@{} completion:^(id json, NSInteger status, NSError *error) {
        if (completion) {
            completion([json isKindOfClass:[NSDictionary class]] && [json[@"liked"] boolValue], error);
        }
    }];
}

- (NSURLSessionDataTask *)fetchCoverForTrackID:(NSInteger)trackID
                                    completion:(void (^)(UIImage *image))completion {
    UIImage *cached = [_coverCache objectForKey:@(trackID)];
    if (cached) {
        if (completion) {
            completion(cached);
        }
        return nil;
    }
    NSNumber *key = @(trackID);
    // Coalesce duplicate requests: a cell, the player and Now Playing often ask
    // for the same cover at the same time.
    NSMutableArray *waiters = _coverWaiters[key];
    if (waiters) {
        if (completion) {
            [waiters addObject:[completion copy]];
        }
        return nil;
    }
    waiters = [NSMutableArray array];
    if (completion) {
        [waiters addObject:[completion copy]];
    }
    _coverWaiters[key] = waiters;
    NSMutableURLRequest *request = [self requestForPath:[NSString stringWithFormat:@"/api/tracks/%ld/cover", (long)trackID] method:@"GET"];
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        UIImage *image = (status == 200 && data.length) ? [UIImage imageWithData:data] : nil;
        if (image) {
            [_coverCache setObject:image forKey:key cost:data.length];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            NSArray *callbacks = [_coverWaiters[key] copy];
            [_coverWaiters removeObjectForKey:key];
            for (void (^callback)(UIImage *) in callbacks) {
                callback(image);
            }
        });
    }];
    [task resume];
    return task;
}

- (UIImage *)cachedCoverForTrackID:(NSInteger)trackID {
    return [_coverCache objectForKey:@(trackID)];
}

- (NSURLSessionDownloadTask *)downloadTrackID:(NSInteger)trackID
                                   completion:(void (^)(NSURL *, NSError *))completion {
    NSMutableURLRequest *request = [self requestForPath:[NSString stringWithFormat:@"/api/tracks/%ld/stream", (long)trackID] method:@"GET"];
    NSURLSessionDownloadTask *task = [[NSURLSession sharedSession] downloadTaskWithRequest:request completionHandler:^(NSURL *location, NSURLResponse *response, NSError *error) {
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        if (error || status != 200 || !location) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, error ?: MCError(status, @"Download failed"));
            });
            return;
        }
        NSString *extension = @"mp3";
        NSString *mime = response.MIMEType ?: @"";
        if ([mime containsString:@"m4a"] || [mime containsString:@"mp4"]) {
            extension = @"m4a";
        } else if ([mime containsString:@"flac"]) {
            extension = @"flac";
        } else if ([mime containsString:@"ogg"]) {
            extension = @"ogg";
        } else if ([mime containsString:@"wav"]) {
            extension = @"wav";
        }
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
                          [NSString stringWithFormat:@"mcmusic-%ld.%@", (long)trackID, extension]];
        NSFileManager *manager = [NSFileManager defaultManager];
        [manager removeItemAtPath:path error:NULL];
        NSError *moveError = nil;
        [manager moveItemAtURL:location toURL:[NSURL fileURLWithPath:path] error:&moveError];
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(moveError ? nil : [NSURL fileURLWithPath:path], moveError);
        });
    }];
    [task resume];
    return task;
}

- (AVURLAsset *)assetForTrackID:(NSInteger)trackID {
    NSURL *url = [NSURL URLWithString:[_baseURLString stringByAppendingFormat:@"/api/tracks/%ld/stream", (long)trackID]];
    NSMutableDictionary *headers = [NSMutableDictionary dictionary];
    if (self.token.length) {
        headers[@"Authorization"] = [@"Bearer " stringByAppendingString:self.token];
    }
    NSDictionary *options = @{
        @"AVURLAssetHTTPHeaderFieldsKey": headers,
        AVURLAssetPreferPreciseDurationAndTimingKey: @YES
    };
    return [AVURLAsset URLAssetWithURL:url options:options];
}

- (void)pingWithCompletion:(void (^)(BOOL, NSDictionary *))completion {
    NSMutableURLRequest *request = [self requestForPath:@"/api/ping" method:@"GET"];
    MCLog(@"ping request base=%@", _baseURLString);
    [[[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        MCLog(@"ping result status=%ld error=%@", (long)status, error.localizedDescription);
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(!error && status == 200, [json isKindOfClass:[NSDictionary class]] ? json : nil);
        });
    }] resume];
}

- (void)pingURLString:(NSString *)urlString completion:(void (^)(BOOL, NSInteger))completion {
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        completion(NO, 0);
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.timeoutInterval = 8.0;
    MCLog(@"url ping %@", urlString);
    [[[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        MCLog(@"url ping result status=%ld error=%@", (long)status, error.localizedDescription);
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(!error && status >= 200 && status < 500, status);
        });
    }] resume];
}

#pragma mark - Admin

- (void)adminGETPath:(NSString *)path completion:(void (^)(id json, NSError *error))completion {
    NSMutableURLRequest *request = [self requestForPath:path method:@"GET"];
    [self sendJSONRequest:request body:nil completion:^(id json, NSInteger status, NSError *error) {
        if (completion) completion(error ? nil : json, error);
    }];
}

- (void)adminSendPath:(NSString *)path
                method:(NSString *)method
                  body:(id)body
            completion:(void (^)(id json, NSError *error))completion {
    NSMutableURLRequest *request = [self requestForPath:path method:method];
    [self sendJSONRequest:request body:body completion:^(id json, NSInteger status, NSError *error) {
        if (completion) completion(error ? nil : json, error);
    }];
}

- (void)fetchAdminStatsWithCompletion:(void (^)(NSDictionary *, NSError *))completion {
    [self adminGETPath:@"/api/admin/stats" completion:^(id json, NSError *error) {
        if (completion) completion([json isKindOfClass:[NSDictionary class]] ? json : nil,
                                   error ?: ([json isKindOfClass:[NSDictionary class]] ? nil : MCError(500, @"Unexpected stats response")));
    }];
}

- (void)fetchAdminMetricsWithCompletion:(void (^)(NSDictionary *, NSError *))completion {
    [self adminGETPath:@"/api/admin/metrics" completion:^(id json, NSError *error) {
        if (completion) completion([json isKindOfClass:[NSDictionary class]] ? json : nil,
                                   error ?: ([json isKindOfClass:[NSDictionary class]] ? nil : MCError(500, @"Unexpected metrics response")));
    }];
}

- (void)fetchAdminUsersWithCompletion:(void (^)(NSArray<NSDictionary *> *, NSError *))completion {
    [self adminGETPath:@"/api/admin/users" completion:^(id json, NSError *error) {
        NSArray *rows = [json isKindOfClass:[NSDictionary class]] ? json[@"users"] : nil;
        if (completion) completion([rows isKindOfClass:[NSArray class]] ? rows : nil,
                                   error ?: ([rows isKindOfClass:[NSArray class]] ? nil : MCError(500, @"Unexpected users response")));
    }];
}

- (void)setAdmin:(BOOL)isAdmin forUserID:(NSInteger)userID completion:(void (^)(NSError *))completion {
    NSString *path = [NSString stringWithFormat:@"/api/admin/users/%ld/admin", (long)userID];
    [self adminSendPath:path method:@"POST" body:@{@"is_admin": @(isAdmin)} completion:^(id json, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)deleteUserID:(NSInteger)userID completion:(void (^)(NSError *))completion {
    NSString *path = [NSString stringWithFormat:@"/api/admin/users/%ld", (long)userID];
    [self adminSendPath:path method:@"DELETE" body:nil completion:^(id json, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)fetchAdminInviteCodesWithCompletion:(void (^)(NSArray<NSDictionary *> *, NSError *))completion {
    [self adminGETPath:@"/api/admin/invite-codes" completion:^(id json, NSError *error) {
        NSArray *rows = [json isKindOfClass:[NSDictionary class]] ? json[@"codes"] : nil;
        if (completion) completion([rows isKindOfClass:[NSArray class]] ? rows : nil,
                                   error ?: ([rows isKindOfClass:[NSArray class]] ? nil : MCError(500, @"Unexpected invite response")));
    }];
}

- (void)createInviteCodeWithUses:(NSInteger)uses
                           hours:(double)hours
                            note:(NSString *)note
                         forUser:(NSString *)forUser
                      completion:(void (^)(NSDictionary *, NSError *))completion {
    NSDictionary *body = @{
        @"uses": @(MAX(1, MIN(100, uses))),
        @"hours": @(MAX(0.0, MIN(24.0 * 365.0, hours))),
        @"note": note ?: @"",
        @"for_user": forUser ?: @""
    };
    [self adminSendPath:@"/api/admin/invite-codes" method:@"POST" body:body completion:^(id json, NSError *error) {
        if (completion) completion([json isKindOfClass:[NSDictionary class]] ? json : nil,
                                   error ?: ([json isKindOfClass:[NSDictionary class]] ? nil : MCError(500, @"Unexpected invite response")));
    }];
}

- (void)revokeInviteCodeID:(NSInteger)codeID completion:(void (^)(NSError *))completion {
    NSString *path = [NSString stringWithFormat:@"/api/admin/invite-codes/%ld", (long)codeID];
    [self adminSendPath:path method:@"DELETE" body:nil completion:^(id json, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)fetchAdminRequestsWithCompletion:(void (^)(NSArray<NSDictionary *> *, NSError *))completion {
    [self adminGETPath:@"/api/admin/requests?limit=200" completion:^(id json, NSError *error) {
        NSArray *rows = [json isKindOfClass:[NSDictionary class]] ? json[@"requests"] : nil;
        if (completion) completion([rows isKindOfClass:[NSArray class]] ? rows : nil,
                                   error ?: ([rows isKindOfClass:[NSArray class]] ? nil : MCError(500, @"Unexpected request list")));
    }];
}

- (void)fetchAdminRequestLogID:(NSInteger)requestID completion:(void (^)(NSString *, NSError *))completion {
    NSString *path = [NSString stringWithFormat:@"/api/admin/requests/%ld/log?tail=20000", (long)requestID];
    [self adminGETPath:path completion:^(id json, NSError *error) {
        NSString *log = [json isKindOfClass:[NSDictionary class]] ? json[@"log"] : nil;
        if (completion) completion([log isKindOfClass:[NSString class]] ? log : nil,
                                   error ?: ([log isKindOfClass:[NSString class]] ? nil : MCError(500, @"Unexpected log response")));
    }];
}

- (void)cancelAdminRequestID:(NSInteger)requestID completion:(void (^)(NSError *))completion {
    NSString *path = [NSString stringWithFormat:@"/api/admin/requests/%ld/cancel", (long)requestID];
    [self adminSendPath:path method:@"POST" body:nil completion:^(id json, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)retryAdminRequestID:(NSInteger)requestID completion:(void (^)(NSError *))completion {
    NSString *path = [NSString stringWithFormat:@"/api/admin/requests/%ld/retry", (long)requestID];
    [self adminSendPath:path method:@"POST" body:nil completion:^(id json, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)deleteAdminRequestID:(NSInteger)requestID completion:(void (^)(NSError *))completion {
    NSString *path = [NSString stringWithFormat:@"/api/admin/requests/%ld", (long)requestID];
    [self adminSendPath:path method:@"DELETE" body:nil completion:^(id json, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)scanLibraryWithCompletion:(void (^)(NSDictionary *, NSError *))completion {
    [self adminSendPath:@"/api/admin/scan" method:@"POST" body:nil completion:^(id json, NSError *error) {
        if (completion) completion([json isKindOfClass:[NSDictionary class]] ? json : nil,
                                   error ?: ([json isKindOfClass:[NSDictionary class]] ? nil : MCError(500, @"Unexpected scan response")));
    }];
}

- (void)fetchAdminEnrichWithCompletion:(void (^)(NSDictionary *, NSError *))completion {
    [self adminGETPath:@"/api/admin/enrich" completion:^(id json, NSError *error) {
        if (completion) completion([json isKindOfClass:[NSDictionary class]] ? json : nil,
                                   error ?: ([json isKindOfClass:[NSDictionary class]] ? nil : MCError(500, @"Unexpected enrich response")));
    }];
}

- (void)startEnrichForce:(BOOL)force completion:(void (^)(NSError *))completion {
    [self adminSendPath:@"/api/admin/enrich" method:@"POST" body:@{@"force": @(force)} completion:^(id json, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)fetchAdminLyricsWithCompletion:(void (^)(NSDictionary *, NSError *))completion {
    [self adminGETPath:@"/api/admin/lyrics" completion:^(id json, NSError *error) {
        if (completion) completion([json isKindOfClass:[NSDictionary class]] ? json : nil,
                                   error ?: ([json isKindOfClass:[NSDictionary class]] ? nil : MCError(500, @"Unexpected lyrics response")));
    }];
}

- (void)startLyricsWithCompletion:(void (^)(NSError *))completion {
    [self adminSendPath:@"/api/admin/lyrics" method:@"POST" body:nil completion:^(id json, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)fetchAdminDevicesWithCompletion:(void (^)(NSArray<NSDictionary *> *, NSError *))completion {
    [self adminGETPath:@"/api/admin/devices" completion:^(id json, NSError *error) {
        NSArray *rows = [json isKindOfClass:[NSDictionary class]] ? json[@"devices"] : nil;
        if (completion) completion([rows isKindOfClass:[NSArray class]] ? rows : nil,
                                   error ?: ([rows isKindOfClass:[NSArray class]] ? nil : MCError(500, @"Unexpected device list")));
    }];
}

- (void)fetchAdminRoomsWithCompletion:(void (^)(NSArray<NSDictionary *> *, NSError *))completion {
    [self adminGETPath:@"/api/admin/rooms" completion:^(id json, NSError *error) {
        NSArray *rows = [json isKindOfClass:[NSDictionary class]] ? json[@"rooms"] : nil;
        if (completion) completion([rows isKindOfClass:[NSArray class]] ? rows : nil,
                                   error ?: ([rows isKindOfClass:[NSArray class]] ? nil : MCError(500, @"Unexpected room list")));
    }];
}

- (void)closeAdminRoomCode:(NSString *)code completion:(void (^)(NSError *))completion {
    NSMutableCharacterSet *allowed = [[NSCharacterSet URLPathAllowedCharacterSet] mutableCopy];
    [allowed removeCharactersInString:@"/?#"];
    NSString *escaped = [code stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: @"";
    NSString *path = [NSString stringWithFormat:@"/api/admin/rooms/%@", escaped];
    [self adminSendPath:path method:@"DELETE" body:nil completion:^(id json, NSError *error) {
        if (completion) completion(error);
    }];
}

- (void)setTokenForTesting:(NSString *)token account:(NSString *)account {
    if (token.length == 0) {
        return;
    }
    self.token = token;
    self.account = account.length ? account : @"env";
    [PSKeychain setString:self.token forKey:MCTokenKey];
    [PSKeychain setString:self.account forKey:MCAccountKey];
    [self refreshProfileWithCompletion:nil];
}

@end
