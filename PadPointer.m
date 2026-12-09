#import "PadPointer.h"
#import "PSBluetoothLink.h"

NSString *const PadPointerServerDidChangeNotification = @"PadPointerServerDidChangeNotification";
NSString *const PadPointerServerURLKey = @"PadStationURL";

static const NSUInteger PPMaxBatch = 64;

static NSString *const PPRotationKey = @"PadPointerRotation";
static NSString *const PPOffsetXKey = @"PadPointerOffsetX";
static NSString *const PPOffsetYKey = @"PadPointerOffsetY";
static NSString *const PPScaleXKey = @"PadPointerScaleX";
static NSString *const PPScaleYKey = @"PadPointerScaleY";
static NSString *const PPInvertXKey = @"PadPointerInvertX";
static NSString *const PPInvertYKey = @"PadPointerInvertY";

@interface PadPointer ()

@property (nonatomic, copy, readwrite) NSString *serverURLString;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *pending;
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, readwrite, getter=isSending) BOOL sending;
@property (nonatomic, copy, readwrite) NSString *lastStatus;
@property (nonatomic, copy, readwrite) NSString *inputMode;
@property (nonatomic, copy, readwrite) NSString *inputDevice;
@property (nonatomic, copy, readwrite) NSString *inputNode;
@property (nonatomic, copy, readwrite) NSString *inputError;
@property (nonatomic, copy, readwrite) NSArray<NSDictionary *> *inputModes;
@property (nonatomic) BOOL flushScheduled;

@end

@implementation PadPointer

+ (instancetype)shared {
    static PadPointer *pointer = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        pointer = [[PadPointer alloc] init];
    });
    return pointer;
}

- (instancetype)init {
    if ((self = [super init])) {
        _pending = [NSMutableArray array];
        _lastStatus = @"idle";
        _inputMode = @"";
        _inputDevice = @"";
        _inputNode = @"";
        _inputError = @"";
        _inputModes = @[];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSString *base = [defaults stringForKey:PadPointerServerURLKey];
        if (base.length == 0) {
            base = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"PadStationURL"];
        }
        _serverURLString = [self cleanedURL:base];

        NSInteger rotation = [defaults integerForKey:PPRotationKey];
        _rotation = (rotation == 90 || rotation == 180 || rotation == 270) ? rotation : 0;
        _offsetX = MAX(-0.5, MIN(0.5, [defaults doubleForKey:PPOffsetXKey]));
        _offsetY = MAX(-0.5, MIN(0.5, [defaults doubleForKey:PPOffsetYKey]));
        _scaleX = [defaults objectForKey:PPScaleXKey] ? MAX(0.5, MIN(1.5, [defaults doubleForKey:PPScaleXKey])) : 1.0;
        _scaleY = [defaults objectForKey:PPScaleYKey] ? MAX(0.5, MIN(1.5, [defaults doubleForKey:PPScaleYKey])) : 1.0;
        _invertX = [defaults boolForKey:PPInvertXKey];
        _invertY = [defaults boolForKey:PPInvertYKey];

        NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        config.timeoutIntervalForRequest = 5.0;
        config.timeoutIntervalForResource = 10.0;
        _session = [NSURLSession sessionWithConfiguration:config];
    }
    return self;
}

- (NSString *)cleanedURL:(NSString *)value {
    NSString *clean = [(value ?: @"") stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (clean.length == 0) {
        return @"";
    }
    if ([clean rangeOfString:@"://"].location == NSNotFound) {
        clean = [@"http://" stringByAppendingString:clean];
    }
    while ([clean hasSuffix:@"/"]) {
        clean = [clean substringToIndex:clean.length - 1];
    }
    return clean;
}

- (NSUInteger)pendingCount {
    return self.pending.count;
}

- (void)setRotation:(NSInteger)rotation {
    _rotation = (rotation == 90 || rotation == 180 || rotation == 270) ? rotation : 0;
    [[NSUserDefaults standardUserDefaults] setInteger:_rotation forKey:PPRotationKey];
}

- (void)setOffsetX:(double)offsetX {
    _offsetX = MAX(-0.5, MIN(0.5, offsetX));
    [[NSUserDefaults standardUserDefaults] setDouble:_offsetX forKey:PPOffsetXKey];
}

- (void)setOffsetY:(double)offsetY {
    _offsetY = MAX(-0.5, MIN(0.5, offsetY));
    [[NSUserDefaults standardUserDefaults] setDouble:_offsetY forKey:PPOffsetYKey];
}

- (void)setScaleX:(double)scaleX {
    _scaleX = MAX(0.5, MIN(1.5, scaleX));
    [[NSUserDefaults standardUserDefaults] setDouble:_scaleX forKey:PPScaleXKey];
}

- (void)setScaleY:(double)scaleY {
    _scaleY = MAX(0.5, MIN(1.5, scaleY));
    [[NSUserDefaults standardUserDefaults] setDouble:_scaleY forKey:PPScaleYKey];
}

- (void)setInvertX:(BOOL)invertX {
    _invertX = invertX;
    [[NSUserDefaults standardUserDefaults] setBool:_invertX forKey:PPInvertXKey];
}

- (void)setInvertY:(BOOL)invertY {
    _invertY = invertY;
    [[NSUserDefaults standardUserDefaults] setBool:_invertY forKey:PPInvertYKey];
}

- (void)resetCalibration {
    self.offsetX = 0.0;
    self.offsetY = 0.0;
    self.scaleX = 1.0;
    self.scaleY = 1.0;
    self.invertX = NO;
    self.invertY = NO;
}

- (CGPoint)transformPoint:(CGPoint)point {
    double x = MAX(0.0, MIN(1.0, point.x));
    double y = MAX(0.0, MIN(1.0, point.y));
    if (self.invertX) {
        x = 1.0 - x;
    }
    if (self.invertY) {
        y = 1.0 - y;
    }
    // Calibrate in iPad screen axes first, then rotate for the desktop.
    double calibratedX = 0.5 + (x - 0.5) * self.scaleX + self.offsetX;
    double calibratedY = 0.5 + (y - 0.5) * self.scaleY + self.offsetY;
    double rotatedX = calibratedX;
    double rotatedY = calibratedY;
    switch (self.rotation) {
        case 90:
            rotatedX = calibratedY;
            rotatedY = 1.0 - calibratedX;
            break;
        case 180:
            rotatedX = 1.0 - calibratedX;
            rotatedY = 1.0 - calibratedY;
            break;
        case 270:
            rotatedX = 1.0 - calibratedY;
            rotatedY = calibratedX;
            break;
        default:
            break;
    }
    return CGPointMake(MAX(0.0, MIN(1.0, rotatedX)), MAX(0.0, MIN(1.0, rotatedY)));
}

- (void)setServerURLString:(NSString *)value {
    if (![NSThread isMainThread]) {
        NSString *copy = [value copy];
        dispatch_async(dispatch_get_main_queue(), ^{ [self setServerURLString:copy]; });
        return;
    }
    NSString *clean = [self cleanedURL:value];
    if (clean.length == 0) {
        return;
    }
    self.serverURLString = clean;
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:clean forKey:PadPointerServerURLKey];
    [defaults synchronize];
    self.lastStatus = @"server set";
    [[NSNotificationCenter defaultCenter] postNotificationName:PadPointerServerDidChangeNotification object:self];
}

- (void)enqueueType:(NSString *)type
                  x:(double)x
                  y:(double)y
              width:(double)width
             height:(double)height
           pressure:(double)pressure
               tool:(NSString *)tool {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self enqueueType:type x:x y:y width:width height:height pressure:pressure tool:tool];
        });
        return;
    }
    if (type.length == 0 || width <= 0 || height <= 0) {
        return;
    }
    CGPoint transformed = [self transformPoint:CGPointMake(x, y)];
    x = transformed.x;
    y = transformed.y;
    NSDictionary *event = @{
        @"type": type,
        @"x": @(MAX(0.0, MIN(1.0, x))),
        @"y": @(MAX(0.0, MIN(1.0, y))),
        @"w": @(width),
        @"h": @(height),
        @"pressure": @(MAX(0.0, MIN(1.0, pressure))),
        @"tool": (tool.length ? tool : @"finger")
    };
    [self.pending addObject:event];
    // Coalesce bursts into ~30 ms batches instead of one request per touch.
    if (!self.flushScheduled) {
        self.flushScheduled = YES;
        __weak PadPointer *weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.03 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            PadPointer *strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }
            strongSelf.flushScheduled = NO;
            [strongSelf flush];
        });
    }
}

- (void)applyPointerStatus:(NSDictionary *)json {
    if (![json isKindOfClass:[NSDictionary class]]) {
        return;
    }
    NSString *backend = json[@"pointer"];
    if ([backend isKindOfClass:[NSString class]] && backend.length) {
        if ([backend hasPrefix:@"uinput-"]) {
            self.inputMode = [backend substringFromIndex:7];
        } else if ([backend isEqualToString:@"x11-xtest"]) {
            self.inputMode = @"xtest";
        } else if ([backend isEqualToString:@"log-only"]) {
            self.inputMode = @"log";
        } else {
            self.inputMode = backend;
        }
    }
    id device = json[@"device"];
    if ([device isKindOfClass:[NSString class]]) {
        self.inputDevice = device;
    }
    id node = json[@"node"];
    if ([node isKindOfClass:[NSString class]]) {
        self.inputNode = node;
    }
    id error = json[@"pointer_error"];
    if ([error isKindOfClass:[NSString class]]) {
        self.inputError = error;
    }
    id modes = json[@"pointer_modes"];
    if ([modes isKindOfClass:[NSArray class]]) {
        self.inputModes = modes;
    }
}

- (void)inputRequestWithMethod:(NSString *)method
                          path:(NSString *)path
                          body:(NSDictionary *)body
                    completion:(void (^)(BOOL ok, NSError *error))completion {
    void (^done)(BOOL, NSError *) = completion ?: ^(BOOL ok, NSError *error) {};
    if (self.serverURLString.length == 0) {
        done(NO, [NSError errorWithDomain:@"PadStation" code:1
                                userInfo:@{ NSLocalizedDescriptionKey: @"No PadStation server URL" }]);
        return;
    }
    NSURL *url = [NSURL URLWithString:[self.serverURLString stringByAppendingString:path]];
    if (!url) {
        done(NO, [NSError errorWithDomain:@"PadStation" code:2
                                userInfo:@{ NSLocalizedDescriptionKey: @"Bad PadStation server URL" }]);
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = method;
    request.timeoutInterval = 5.0;
    if (body) {
        request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    [request setValue:@"PadStation/1.13" forHTTPHeaderField:@"User-Agent"];

    __weak PadPointer *weakSelf = self;
    [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        NSDictionary *json = nil;
        if (data.length) {
            id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
            if ([parsed isKindOfClass:[NSDictionary class]]) {
                json = parsed;
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            PadPointer *strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }
            if (json) {
                [strongSelf applyPointerStatus:json];
            }
            if (error) {
                done(NO, error);
                return;
            }
            if (status < 200 || status >= 300) {
                NSString *message = [json[@"error"] isKindOfClass:[NSString class]]
                    ? json[@"error"]
                    : [NSString stringWithFormat:@"Server returned %ld", (long)status];
                done(NO, [NSError errorWithDomain:@"PadStation" code:status
                                        userInfo:@{ NSLocalizedDescriptionKey: message }]);
                return;
            }
            done(YES, nil);
        });
    }] resume];
}

- (void)loadInputStateWithCompletion:(void (^)(BOOL ok, NSError *error))completion {
    [self inputRequestWithMethod:@"GET" path:@"/api/state" body:nil completion:completion];
}

- (void)selectInputMode:(NSString *)mode completion:(void (^)(BOOL ok, NSError *error))completion {
    [self inputRequestWithMethod:@"POST" path:@"/api/pointer/mode"
                            body:@{ @"mode": mode ?: @"" } completion:completion];
}

- (void)testPointerWithCompletion:(void (^)(BOOL ok, NSError *error))completion {
    [self inputRequestWithMethod:@"POST" path:@"/api/pointer/test" body:@{}
                      completion:^(BOOL ok, NSError *error) {
        if (ok) {
            self.lastStatus = @"pointer test sent";
        }
        if (completion) {
            completion(ok, error);
        }
    }];
}

- (void)flush {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self flush]; });
        return;
    }
    self.flushScheduled = NO;
    if (self.sending || self.pending.count == 0) {
        return;
    }
    if (self.serverURLString.length == 0) {
        self.lastStatus = @"no server URL";
        [self.pending removeAllObjects];
        return;
    }
    NSUInteger count = MIN(self.pending.count, PPMaxBatch);
    NSArray<NSDictionary *> *batch = [self.pending subarrayWithRange:NSMakeRange(0, count)];
    [self.pending removeObjectsInRange:NSMakeRange(0, count)];

    // Bluetooth LE fallback: same events, packed into 8-byte records. If the
    // link is not actually up we fall through to HTTP instead of dropping ink.
    PSBluetoothLink *bluetooth = [PSBluetoothLink shared];
    // Require a link that has been up for a moment: a controller that drops
    // every connection would otherwise eat strokes that Wi-Fi would deliver.
    if (bluetooth.sendDrawOverBluetooth && [bluetooth linkStableFor:3.0]) {
        NSUInteger sent = [bluetooth sendEvents:batch];
        if (sent > 0) {
            self.lastStatus = [NSString stringWithFormat:@"sent %lu · bluetooth", (unsigned long)sent];
            if (self.pending.count) {
                [self flush];
            }
            return;
        }
    }

    NSURL *url = [NSURL URLWithString:[self.serverURLString stringByAppendingString:@"/api/pointer"]];
    if (!url) {
        self.lastStatus = @"bad server URL";
        return;
    }
    NSData *body = [NSJSONSerialization dataWithJSONObject:@{ @"events": batch } options:0 error:NULL];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = @"POST";
    request.timeoutInterval = 5.0;
    request.HTTPBody = body;
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [request setValue:@"PadStation/1.13" forHTTPHeaderField:@"User-Agent"];

    self.sending = YES;
    __weak PadPointer *weakSelf = self;
    [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        dispatch_async(dispatch_get_main_queue(), ^{
            PadPointer *strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }
            strongSelf.sending = NO;
            if (error) {
                strongSelf.lastStatus = (error.code == NSURLErrorTimedOut) ? @"timeout" : @"offline";
            } else if (status >= 200 && status < 300) {
                strongSelf.lastStatus = [NSString stringWithFormat:@"sent %lu", (unsigned long)batch.count];
                if (data.length) {
                    id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
                    if ([parsed isKindOfClass:[NSDictionary class]]) {
                        [strongSelf applyPointerStatus:parsed];
                    }
                }
            } else {
                strongSelf.lastStatus = [NSString stringWithFormat:@"server %ld", (long)status];
            }
            if (strongSelf.pending.count) {
                [strongSelf flush];
            }
        });
    }] resume];
}

- (void)cancelPending {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self cancelPending]; });
        return;
    }
    [self.pending removeAllObjects];
    self.lastStatus = @"cleared";
}

@end
