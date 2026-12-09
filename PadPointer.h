#import <Foundation/Foundation.h>

extern NSString *const PadPointerServerDidChangeNotification;
extern NSString *const PadPointerServerURLKey;

// Streams batched pointer events to the PadStation Linux server over
// POST /api/pointer. Events are normalized to 0..1 so the server can map
// them to the desktop regardless of the iPad resolution.
@interface PadPointer : NSObject

@property (nonatomic, readonly) NSString *serverURLString;
@property (nonatomic, readonly, getter=isSending) BOOL sending;
@property (nonatomic, readonly) NSUInteger pendingCount;
@property (nonatomic, readonly) NSString *lastStatus;

// Live pointer backend shown in the Draw tab. -loadInputStateWithCompletion:
// fills these from GET /api/state; strokes also refresh them from the
// /api/pointer response. inputModes is an array of {id, label, ok, reason}.
@property (nonatomic, readonly, copy) NSString *inputMode;
@property (nonatomic, readonly, copy) NSString *inputDevice;
@property (nonatomic, readonly, copy) NSString *inputNode;
@property (nonatomic, readonly, copy) NSString *inputError;
@property (nonatomic, readonly, copy) NSArray<NSDictionary *> *inputModes;

- (void)loadInputStateWithCompletion:(void (^)(BOOL ok, NSError *error))completion;
- (void)selectInputMode:(NSString *)mode completion:(void (^)(BOOL ok, NSError *error))completion;
- (void)testPointerWithCompletion:(void (^)(BOOL ok, NSError *error))completion;

// Pointer mapping. Rotation is 0/90/180/270 degrees; offsets are normalized
// (-0.5..0.5); scales are 0.5..1.5. Values persist across launches.
@property (nonatomic) NSInteger rotation;
@property (nonatomic) double offsetX;
@property (nonatomic) double offsetY;
@property (nonatomic) double scaleX;
@property (nonatomic) double scaleY;
@property (nonatomic) BOOL invertX;
@property (nonatomic) BOOL invertY;

- (void)resetCalibration;
- (CGPoint)transformPoint:(CGPoint)point;

+ (instancetype)shared;

- (void)setServerURLString:(NSString *)value;

- (void)enqueueType:(NSString *)type
                  x:(double)x
                  y:(double)y
              width:(double)width
             height:(double)height
           pressure:(double)pressure
               tool:(NSString *)tool;

- (void)flush;
- (void)cancelPending;

@end
