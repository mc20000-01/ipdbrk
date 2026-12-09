#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@class AVURLAsset;

extern NSString *const MCMusicAuthDidChangeNotification;
extern NSString *const MCMusicBaseURLDidChangeNotification;
extern NSString *const MCMusicProfileDidChangeNotification;

@interface MCUser : NSObject

@property (nonatomic) NSInteger userID;
@property (nonatomic, copy) NSString *username;
@property (nonatomic, copy) NSString *email;
@property (nonatomic) BOOL isAdmin;
@property (nonatomic) BOOL roturLinked;

+ (instancetype)userWithDictionary:(NSDictionary *)dictionary;

@end

@interface MCTrack : NSObject

@property (nonatomic) NSInteger trackID;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, copy) NSString *album;
@property (nonatomic) double duration;
@property (nonatomic) BOOL liked;
@property (nonatomic) BOOL explicit;

+ (instancetype)trackWithDictionary:(NSDictionary *)dictionary;
- (NSString *)durationText;

@end

@interface MCMusicClient : NSObject

@property (nonatomic, readonly) NSString *baseURLString;
@property (nonatomic, readonly) NSString *account;
@property (nonatomic, readonly) MCUser *currentUser;
@property (nonatomic, readonly, getter=isLoggedIn) BOOL loggedIn;
@property (nonatomic, readonly) BOOL isAdmin;

+ (instancetype)shared;

- (void)setBaseURLString:(NSString *)value;
- (void)loginWithIdentifier:(NSString *)identifier
                    password:(NSString *)password
                  completion:(void (^)(NSError *error))completion;
- (void)loginWithPairingCode:(NSString *)code
                  completion:(void (^)(NSError *error))completion;
- (NSURL *)roturSignInURL;
- (void)acceptAuthToken:(NSString *)token
                account:(NSString *)account
             completion:(void (^)(NSError *error))completion;
- (void)createPairingCodeWithCompletion:(void (^)(NSDictionary *result, NSError *error))completion;
- (void)logoutWithCompletion:(void (^)(void))completion;
- (void)clearSession;

- (NSURLSessionDataTask *)fetchTracksWithQuery:(NSString *)query
                                    completion:(void (^)(NSArray<MCTrack *> *tracks, NSError *error))completion;
- (NSURLSessionDataTask *)fetchAlbumsWithCompletion:(void (^)(NSArray<NSDictionary *> *albums, NSError *error))completion;
- (NSURLSessionDataTask *)fetchArtistsWithCompletion:(void (^)(NSArray<NSDictionary *> *artists, NSError *error))completion;
- (NSURLSessionDataTask *)fetchPlaylistsWithCompletion:(void (^)(NSArray<NSDictionary *> *playlists, NSError *error))completion;
- (NSURLSessionDataTask *)fetchAlbumNamed:(NSString *)name
                               completion:(void (^)(NSArray<MCTrack *> *tracks, NSError *error))completion;
- (NSURLSessionDataTask *)fetchArtistNamed:(NSString *)name
                                completion:(void (^)(NSArray<MCTrack *> *tracks, NSError *error))completion;
- (NSURLSessionDataTask *)fetchPlaylistID:(NSInteger)playlistID
                               completion:(void (^)(NSArray<MCTrack *> *tracks, NSError *error))completion;
- (void)createPlaylistNamed:(NSString *)name
                 completion:(void (^)(NSDictionary *playlist, NSError *error))completion;
- (void)renamePlaylistID:(NSInteger)playlistID
                    name:(NSString *)name
              completion:(void (^)(NSError *error))completion;
- (void)deletePlaylistID:(NSInteger)playlistID
              completion:(void (^)(NSError *error))completion;
- (void)addTrackID:(NSInteger)trackID
      toPlaylistID:(NSInteger)playlistID
        completion:(void (^)(NSError *error))completion;
- (NSURLSessionDataTask *)fetchLikedTracksWithCompletion:(void (^)(NSArray<MCTrack *> *tracks, NSError *error))completion;
- (void)toggleLikeForTrackID:(NSInteger)trackID
                  completion:(void (^)(BOOL liked, NSError *error))completion;
- (NSURLSessionDataTask *)fetchCoverForTrackID:(NSInteger)trackID
                                    completion:(void (^)(UIImage *image))completion;
- (UIImage *)cachedCoverForTrackID:(NSInteger)trackID;
- (NSURLSessionDownloadTask *)downloadTrackID:(NSInteger)trackID
                                   completion:(void (^)(NSURL *fileURL, NSError *error))completion;

- (AVURLAsset *)assetForTrackID:(NSInteger)trackID;

- (void)pingWithCompletion:(void (^)(BOOL ok, NSDictionary *info))completion;
- (void)pingURLString:(NSString *)urlString
           completion:(void (^)(BOOL ok, NSInteger status))completion;

- (void)setTokenForTesting:(NSString *)token account:(NSString *)account;
- (void)refreshProfileWithCompletion:(void (^)(NSError *error))completion;

// Admin API. Every completion runs on the main queue.
- (void)fetchAdminStatsWithCompletion:(void (^)(NSDictionary *stats, NSError *error))completion;
- (void)fetchAdminMetricsWithCompletion:(void (^)(NSDictionary *metrics, NSError *error))completion;
- (void)fetchAdminUsersWithCompletion:(void (^)(NSArray<NSDictionary *> *users, NSError *error))completion;
- (void)setAdmin:(BOOL)isAdmin forUserID:(NSInteger)userID completion:(void (^)(NSError *error))completion;
- (void)deleteUserID:(NSInteger)userID completion:(void (^)(NSError *error))completion;
- (void)fetchAdminInviteCodesWithCompletion:(void (^)(NSArray<NSDictionary *> *codes, NSError *error))completion;
- (void)createInviteCodeWithUses:(NSInteger)uses
                           hours:(double)hours
                            note:(NSString *)note
                         forUser:(NSString *)forUser
                      completion:(void (^)(NSDictionary *created, NSError *error))completion;
- (void)revokeInviteCodeID:(NSInteger)codeID completion:(void (^)(NSError *error))completion;
- (void)fetchAdminRequestsWithCompletion:(void (^)(NSArray<NSDictionary *> *requests, NSError *error))completion;
- (void)fetchAdminRequestLogID:(NSInteger)requestID completion:(void (^)(NSString *log, NSError *error))completion;
- (void)cancelAdminRequestID:(NSInteger)requestID completion:(void (^)(NSError *error))completion;
- (void)retryAdminRequestID:(NSInteger)requestID completion:(void (^)(NSError *error))completion;
- (void)deleteAdminRequestID:(NSInteger)requestID completion:(void (^)(NSError *error))completion;
- (void)scanLibraryWithCompletion:(void (^)(NSDictionary *result, NSError *error))completion;
- (void)fetchAdminEnrichWithCompletion:(void (^)(NSDictionary *status, NSError *error))completion;
- (void)startEnrichForce:(BOOL)force completion:(void (^)(NSError *error))completion;
- (void)fetchAdminLyricsWithCompletion:(void (^)(NSDictionary *status, NSError *error))completion;
- (void)startLyricsWithCompletion:(void (^)(NSError *error))completion;
- (void)fetchAdminDevicesWithCompletion:(void (^)(NSArray<NSDictionary *> *devices, NSError *error))completion;
- (void)fetchAdminRoomsWithCompletion:(void (^)(NSArray<NSDictionary *> *rooms, NSError *error))completion;
- (void)closeAdminRoomCode:(NSString *)code completion:(void (^)(NSError *error))completion;

@end
