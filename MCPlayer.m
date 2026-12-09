#import "MCPlayer.h"
#import "MCMusicClient.h"
#import <MediaPlayer/MediaPlayer.h>
#import <math.h>

NSString *const MCPlayerDidChangeNotification = @"MCPlayerDidChangeNotification";
NSString *const MCPlayerTimeDidChangeNotification = @"MCPlayerTimeDidChangeNotification";
NSString *const MCPlayerDidFailNotification = @"MCPlayerDidFailNotification";

static void *MCItemStatusContext = &MCItemStatusContext;

@interface MCPlayer ()

@property (nonatomic, strong) AVPlayer *player;
@property (nonatomic, strong) MCTrack *currentTrack;
@property (nonatomic, copy) NSArray<MCTrack *> *queue;
@property (nonatomic) NSInteger index;
@property (nonatomic, strong) id timeObserver;
@property (nonatomic, strong) AVPlayerItem *observedItem;
@property (nonatomic, strong) MPMediaItemArtwork *artwork;
@property (nonatomic) BOOL fallbackAttempted;
@property (nonatomic) BOOL audioSessionActive;

@end

@implementation MCPlayer

+ (instancetype)shared {
    static MCPlayer *player = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        player = [[MCPlayer alloc] init];
    });
    return player;
}

- (instancetype)init {
    if ((self = [super init])) {
        _player = [[AVPlayer alloc] init];
        _player.actionAtItemEnd = AVPlayerActionAtItemEndPause;
        [self configureAudioSession];
        [self configureRemoteCommands];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(itemDidFinish:)
                                                     name:AVPlayerItemDidPlayToEndTimeNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(interruptionChanged:)
                                                     name:AVAudioSessionInterruptionNotification
                                                   object:nil];
        __weak MCPlayer *weakSelf = self;
        _timeObserver = [_player addPeriodicTimeObserverForInterval:CMTimeMakeWithSeconds(0.5, 600)
                                                              queue:dispatch_get_main_queue()
                                                         usingBlock:^(CMTime time) {
            [[NSNotificationCenter defaultCenter] postNotificationName:MCPlayerTimeDidChangeNotification object:weakSelf];
            [weakSelf updateNowPlayingInfo];
        }];
    }
    return self;
}

- (void)dealloc {
    if (_timeObserver) {
        [_player removeTimeObserver:_timeObserver];
    }
    if (_observedItem) {
        [_observedItem removeObserver:self forKeyPath:@"status" context:MCItemStatusContext];
    }
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)configureAudioSession {
    AVAudioSession *session = [AVAudioSession sharedInstance];
    [session setCategory:AVAudioSessionCategoryPlayback
             withOptions:AVAudioSessionCategoryOptionAllowBluetooth
                   error:NULL];
}

- (void)activateAudioSession {
    if (self.audioSessionActive) {
        return;
    }
    self.audioSessionActive = [[AVAudioSession sharedInstance] setActive:YES error:NULL];
}

- (void)configureRemoteCommands {
    MPRemoteCommandCenter *center = [MPRemoteCommandCenter sharedCommandCenter];
    __weak MCPlayer *weakSelf = self;
    [center.playCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        [weakSelf play];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
    [center.pauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        [weakSelf pause];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
    [center.togglePlayPauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        [weakSelf togglePlayPause];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
    [center.nextTrackCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        [weakSelf next];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
    [center.previousTrackCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        [weakSelf previous];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
    center.changePlaybackPositionCommand.enabled = YES;
    [center.changePlaybackPositionCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        MPChangePlaybackPositionCommandEvent *change = (MPChangePlaybackPositionCommandEvent *)event;
        [weakSelf seekToTime:change.positionTime];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
}

- (BOOL)hasTrack {
    return self.currentTrack != nil;
}

- (void)playTrack:(MCTrack *)track inQueue:(NSArray<MCTrack *> *)queue {
    if (!track) {
        return;
    }
    NSArray *effectiveQueue = queue.count ? queue : @[track];
    NSInteger index = [effectiveQueue indexOfObject:track];
    if (index == NSNotFound) {
        effectiveQueue = @[track];
        index = 0;
    }
    self.queue = effectiveQueue;
    self.index = index;
    self.currentTrack = track;
    self.fallbackAttempted = NO;
    self.artwork = nil;
    [self replaceWithAsset:[[MCMusicClient shared] assetForTrackID:track.trackID] autoPlay:YES];
    [self fetchArtworkForTrack:track];
    [[NSNotificationCenter defaultCenter] postNotificationName:MCPlayerDidChangeNotification object:self];
}

- (void)replaceWithAsset:(AVURLAsset *)asset autoPlay:(BOOL)autoPlay {
    AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:asset];
    if (self.observedItem) {
        [self.observedItem removeObserver:self forKeyPath:@"status" context:MCItemStatusContext];
    }
    self.observedItem = item;
    [item addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:MCItemStatusContext];
    [self.player replaceCurrentItemWithPlayerItem:item];
    if (autoPlay) {
        [self activateAudioSession];
        [self.player play];
    }
    [self updateNowPlayingInfo];
    [[NSNotificationCenter defaultCenter] postNotificationName:MCPlayerDidChangeNotification object:self];
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary *)change
                       context:(void *)context {
    if (context != MCItemStatusContext) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }
    AVPlayerItem *item = (AVPlayerItem *)object;
    if (item != self.observedItem) {
        return;
    }
    if (item.status == AVPlayerItemStatusReadyToPlay) {
        [self updateNowPlayingInfo];
        [[NSNotificationCenter defaultCenter] postNotificationName:MCPlayerDidChangeNotification object:self];
    } else if (item.status == AVPlayerItemStatusFailed) {
        if (!self.fallbackAttempted && self.currentTrack) {
            self.fallbackAttempted = YES;
            MCTrack *track = self.currentTrack;
            [[MCMusicClient shared] downloadTrackID:track.trackID completion:^(NSURL *fileURL, NSError *error) {
                if (self.currentTrack != track) {
                    return;
                }
                if (fileURL) {
                    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:fileURL options:nil];
                    [self replaceWithAsset:asset autoPlay:YES];
                } else if (error) {
                    [[NSNotificationCenter defaultCenter] postNotificationName:MCPlayerDidFailNotification
                                                                        object:self
                                                                      userInfo:@{@"error": error}];
                }
            }];
        } else {
            NSError *error = item.error ?: [NSError errorWithDomain:@"MCPlayer"
                                                               code:1
                                                           userInfo:@{NSLocalizedDescriptionKey: @"Playback failed"}];
            [[NSNotificationCenter defaultCenter] postNotificationName:MCPlayerDidFailNotification
                                                                object:self
                                                              userInfo:@{@"error": error}];
        }
    }
}

- (BOOL)isPlaying {
    return self.player.rate > 0.0;
}

- (void)play {
    if (!self.currentTrack) {
        return;
    }
    [self activateAudioSession];
    [self.player play];
    [self updateNowPlayingInfo];
    [[NSNotificationCenter defaultCenter] postNotificationName:MCPlayerDidChangeNotification object:self];
}

- (void)pause {
    [self.player pause];
    [self updateNowPlayingInfo];
    [[NSNotificationCenter defaultCenter] postNotificationName:MCPlayerDidChangeNotification object:self];
}

- (void)togglePlayPause {
    if (self.isPlaying) {
        [self pause];
    } else {
        [self play];
    }
}

- (void)next {
    if (!self.queue.count) {
        return;
    }
    NSInteger next = self.index + 1;
    if (next >= (NSInteger)self.queue.count) {
        next = 0;
    }
    [self playTrack:self.queue[next] inQueue:self.queue];
}

- (void)previous {
    if (!self.queue.count) {
        return;
    }
    if ([self currentTime] > 3.0) {
        [self seekToTime:0];
        return;
    }
    NSInteger previous = self.index - 1;
    if (previous < 0) {
        previous = (NSInteger)self.queue.count - 1;
    }
    [self playTrack:self.queue[previous] inQueue:self.queue];
}

- (void)seekToTime:(NSTimeInterval)time {
    CMTime target = CMTimeMakeWithSeconds(MAX(0, time), 600);
    [self.player seekToTime:target toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
    [self updateNowPlayingInfo];
}

- (NSTimeInterval)currentTime {
    double seconds = CMTimeGetSeconds(self.player.currentTime);
    return isfinite(seconds) ? seconds : 0;
}

- (NSTimeInterval)duration {
    double seconds = CMTimeGetSeconds(self.player.currentItem.duration);
    if (isfinite(seconds) && seconds > 0) {
        return seconds;
    }
    return self.currentTrack.duration;
}

- (void)itemDidFinish:(NSNotification *)notification {
    if (notification.object == self.player.currentItem) {
        [self next];
    }
}

- (void)interruptionChanged:(NSNotification *)notification {
    NSInteger type = [notification.userInfo[AVAudioSessionInterruptionTypeKey] integerValue];
    if (type == AVAudioSessionInterruptionTypeBegan) {
        self.audioSessionActive = NO;
        [self.player pause];
        [[NSNotificationCenter defaultCenter] postNotificationName:MCPlayerDidChangeNotification object:self];
    } else if (type == AVAudioSessionInterruptionTypeEnded) {
        NSInteger options = [notification.userInfo[AVAudioSessionInterruptionOptionKey] integerValue];
        if (options & AVAudioSessionInterruptionOptionShouldResume) {
            [self play];
        }
    }
}

- (void)fetchArtworkForTrack:(MCTrack *)track {
    UIImage *cached = [[MCMusicClient shared] cachedCoverForTrackID:track.trackID];
    if (cached) {
        self.artwork = [[MPMediaItemArtwork alloc] initWithBoundsSize:cached.size requestHandler:^UIImage *(CGSize size) {
            return cached;
        }];
        [self updateNowPlayingInfo];
        return;
    }
    [[MCMusicClient shared] fetchCoverForTrackID:track.trackID completion:^(UIImage *image) {
        if (!image || self.currentTrack != track) {
            return;
        }
        self.artwork = [[MPMediaItemArtwork alloc] initWithBoundsSize:image.size requestHandler:^UIImage *(CGSize size) {
            return image;
        }];
        [self updateNowPlayingInfo];
        [[NSNotificationCenter defaultCenter] postNotificationName:MCPlayerDidChangeNotification object:self];
    }];
}

- (void)updateNowPlayingInfo {
    if (!self.currentTrack) {
        [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = nil;
        return;
    }
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    info[MPMediaItemPropertyTitle] = self.currentTrack.title;
    info[MPMediaItemPropertyArtist] = self.currentTrack.artist;
    if (self.currentTrack.album.length) {
        info[MPMediaItemPropertyAlbumTitle] = self.currentTrack.album;
    }
    info[MPMediaItemPropertyPlaybackDuration] = @([self duration]);
    info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = @([self currentTime]);
    info[MPNowPlayingInfoPropertyPlaybackRate] = @(self.isPlaying ? 1.0 : 0.0);
    if (self.artwork) {
        info[MPMediaItemPropertyArtwork] = self.artwork;
    }
    [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = info;
}

@end
