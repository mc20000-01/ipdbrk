#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>

@class MCTrack;

extern NSString *const MCPlayerDidChangeNotification;
extern NSString *const MCPlayerTimeDidChangeNotification;
extern NSString *const MCPlayerDidFailNotification;

@interface MCPlayer : NSObject

@property (nonatomic, readonly) MCTrack *currentTrack;
@property (nonatomic, readonly) NSArray<MCTrack *> *queue;
@property (nonatomic, readonly, getter=isPlaying) BOOL playing;

+ (instancetype)shared;

- (BOOL)hasTrack;
- (void)playTrack:(MCTrack *)track inQueue:(NSArray<MCTrack *> *)queue;
- (void)togglePlayPause;
- (void)play;
- (void)pause;
- (void)next;
- (void)previous;
- (void)seekToTime:(NSTimeInterval)time;
- (NSTimeInterval)currentTime;
- (NSTimeInterval)duration;

@end
