#import "DrawViewController.h"
#import "Theme.h"
#import "PadPointer.h"
#import "PSBluetoothLink.h"
#import "PSDrawSettingsViewController.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static NSString *const PSSendInkKey = @"PadStationSendInk";
static NSString *const PSPenSizeKey = @"PadStationPenSize";

#pragma mark - Canvas

// A local ink surface. Every touch is optionally mirrored to the Linux
// pointer through PadPointer; the ink itself never leaves the iPad.
@interface PSDrawCanvas : UIView

@property (nonatomic, strong) CALayer *inkLayer;
@property (nonatomic, strong) UIBezierPath *currentPath;
@property (nonatomic, strong) CAShapeLayer *currentLayer;
@property (nonatomic) CGFloat strokeWidth;
@property (nonatomic) BOOL inkEnabled;
@property (nonatomic) BOOL sendEnabled;
@property (nonatomic) CGPoint lastPoint;
@property (nonatomic, copy) void (^onStrokeBegan)(void);

- (void)clearInk;

@end

@implementation PSDrawCanvas

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = PSColorBackground();
        self.multipleTouchEnabled = NO;
        self.exclusiveTouch = YES;
        self.clipsToBounds = YES;
        _strokeWidth = 2.0;
        _inkEnabled = YES;
        _sendEnabled = YES;
        _inkLayer = [CALayer layer];
        _inkLayer.frame = self.bounds;
        [self.layer addSublayer:_inkLayer];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.inkLayer.frame = self.bounds;
}

- (void)clearInk {
    for (CALayer *layer in [self.inkLayer.sublayers copy]) {
        [layer removeFromSuperlayer];
    }
    self.currentPath = nil;
    self.currentLayer = nil;
}

- (CGPoint)pointForTouch:(UITouch *)touch {
    if ([touch respondsToSelector:@selector(preciseLocationInView:)]) {
        return [touch preciseLocationInView:self];
    }
    return [touch locationInView:self];
}

- (double)pressureForTouch:(UITouch *)touch {
    CGFloat maximum = touch.maximumPossibleForce;
    if (maximum > 0) {
        return MAX(0.0, MIN(1.0, touch.force / maximum));
    }
    // Capacitive styluses and the iPad 4 report as direct touches with no
    // force data, so use full pressure.
    return 1.0;
}

- (NSString *)toolForTouch:(UITouch *)touch {
    return (touch.type == UITouchTypeStylus) ? @"pen" : @"finger";
}

- (void)sendType:(NSString *)type touch:(UITouch *)touch point:(CGPoint)point {
    if (!self.sendEnabled || self.bounds.size.width <= 0 || self.bounds.size.height <= 0) {
        return;
    }
    [[PadPointer shared] enqueueType:type
                                   x:(point.x / self.bounds.size.width)
                                   y:(point.y / self.bounds.size.height)
                               width:self.bounds.size.width
                              height:self.bounds.size.height
                            pressure:[self pressureForTouch:touch]
                                tool:[self toolForTouch:touch]];
}

- (void)beginStrokeAtPoint:(CGPoint)point touch:(UITouch *)touch {
    self.lastPoint = point;
    self.currentPath = [UIBezierPath bezierPath];
    self.currentPath.lineCapStyle = kCGLineCapRound;
    self.currentPath.lineJoinStyle = kCGLineJoinRound;
    [self.currentPath moveToPoint:point];
    self.currentLayer = nil;
    if (self.inkEnabled) {
        CAShapeLayer *layer = [CAShapeLayer layer];
        layer.strokeColor = PSColorText().CGColor;
        layer.fillColor = [UIColor clearColor].CGColor;
        layer.lineWidth = MAX(1.0, self.strokeWidth);
        layer.lineCap = kCALineCapRound;
        layer.lineJoin = kCALineJoinRound;
        layer.path = self.currentPath.CGPath;
        [self.inkLayer addSublayer:layer];
        self.currentLayer = layer;
    }
    if (self.onStrokeBegan) {
        self.onStrokeBegan();
    }
    [self sendType:@"down" touch:touch point:point];
}

- (void)continueStrokeToPoint:(CGPoint)point touch:(UITouch *)touch {
    if (!self.currentPath) {
        return;
    }
    self.lastPoint = point;
    [self.currentPath addLineToPoint:point];
    if (self.currentLayer) {
        self.currentLayer.path = self.currentPath.CGPath;
    }
    [self sendType:@"move" touch:touch point:point];
}

- (void)endStrokeAtPoint:(CGPoint)point touch:(UITouch *)touch {
    if (!self.currentPath) {
        return;
    }
    [self.currentPath addLineToPoint:point];
    if (self.currentLayer) {
        self.currentLayer.path = self.currentPath.CGPath;
    }
    [self sendType:@"up" touch:touch point:point];
    self.currentPath = nil;
    self.currentLayer = nil;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.currentPath) {
        return; // ignore a second finger / palm while a stroke is active
    }
    UITouch *touch = touches.anyObject;
    if (!touch) {
        return;
    }
    [self beginStrokeAtPoint:[self pointForTouch:touch] touch:touch];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!self.currentPath) {
        return;
    }
    UITouch *touch = touches.anyObject;
    if (!touch) {
        return;
    }
    NSArray<UITouch *> *samples = nil;
    if ([event respondsToSelector:@selector(coalescedTouchesForTouch:)]) {
        samples = [event coalescedTouchesForTouch:touch];
    }
    if (samples.count == 0) {
        samples = @[touch];
    }
    for (UITouch *sample in samples) {
        [self continueStrokeToPoint:[self pointForTouch:sample] touch:sample];
    }
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!self.currentPath) {
        return;
    }
    UITouch *touch = touches.anyObject;
    if (!touch) {
        touch = event.allTouches.anyObject;
    }
    if (!touch) {
        self.currentPath = nil;
        self.currentLayer = nil;
        return;
    }
    NSArray<UITouch *> *samples = nil;
    if ([event respondsToSelector:@selector(coalescedTouchesForTouch:)]) {
        samples = [event coalescedTouchesForTouch:touch];
    }
    for (UITouch *sample in samples) {
        [self continueStrokeToPoint:[self pointForTouch:sample] touch:sample];
    }
    [self endStrokeAtPoint:[self pointForTouch:touch] touch:touch];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!self.currentPath) {
        return;
    }
    UITouch *touch = touches.anyObject ?: event.allTouches.anyObject;
    // Release where the stroke really ended, not at the origin.
    [self sendType:@"up" touch:touch point:self.lastPoint];
    self.currentPath = nil;
    self.currentLayer = nil;
}

@end

#pragma mark - View controller

@interface DrawViewController ()

@property (nonatomic, strong) PSDrawCanvas *canvas;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, strong) UILabel *sizeValueLabel;
@property (nonatomic, strong) UISlider *sizeSlider;
@property (nonatomic, strong) UISwitch *sendSwitch;
@property (nonatomic, strong) NSTimer *statusTimer;

@end

@implementation DrawViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Draw";
    self.view.backgroundColor = PSColorBackground();

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    CGFloat size = [defaults objectForKey:PSPenSizeKey] ? [defaults doubleForKey:PSPenSizeKey] : 2.0;
    BOOL send = [defaults objectForKey:PSSendInkKey] ? [defaults boolForKey:PSSendInkKey] : YES;

    [self buildToolbarWithSize:size send:send];
    [self buildCanvas];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(serverChanged:)
                                                 name:PadPointerServerDidChangeNotification
                                               object:nil];
}

- (void)dealloc {
    [self.statusTimer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (UIButton *)toolbarButtonWithIcon:(NSString *)icon title:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImage *image = PSLucideImage(icon, 18);
    if (image) {
        [button setImage:image forState:UIControlStateNormal];
        button.titleEdgeInsets = UIEdgeInsetsMake(0, 6, 0, -6);
    }
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:PSColorTint() forState:UIControlStateNormal];
    button.tintColor = PSColorTint();
    button.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)buildToolbarWithSize:(CGFloat)size send:(BOOL)send {
    UIStackView *row = [[UIStackView alloc] init];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 12.0;
    [self.view addSubview:row];

    [row addArrangedSubview:[self toolbarButtonWithIcon:@"LucideEraser"
                                                   title:@"Clear ink"
                                                  action:@selector(clearTapped)]];
    [row addArrangedSubview:[self toolbarButtonWithIcon:@"LucideMousePointer2"
                                                   title:@"Input"
                                                  action:@selector(openInputPicker)]];
    [row addArrangedSubview:[self toolbarButtonWithIcon:@"LucideSettings2"
                                                   title:@"Setup"
                                                  action:@selector(openSettings)]];

    UILabel *sizeLabel = [[UILabel alloc] init];
    sizeLabel.text = @"Pen";
    sizeLabel.font = [UIFont systemFontOfSize:13];
    sizeLabel.textColor = PSColorDim();
    [row addArrangedSubview:sizeLabel];

    self.sizeSlider = [[UISlider alloc] init];
    self.sizeSlider.translatesAutoresizingMaskIntoConstraints = NO;
    self.sizeSlider.minimumValue = 1;
    self.sizeSlider.maximumValue = 12;
    self.sizeSlider.value = MAX(1, MIN(12, size));
    self.sizeSlider.tintColor = PSColorTint();
    [self.sizeSlider addTarget:self action:@selector(sizeChanged) forControlEvents:UIControlEventValueChanged];
    [self.sizeSlider.widthAnchor constraintEqualToConstant:170].active = YES;
    [row addArrangedSubview:self.sizeSlider];

    self.sizeValueLabel = [[UILabel alloc] init];
    self.sizeValueLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
    self.sizeValueLabel.textColor = PSColorDim();
    [self.sizeValueLabel.widthAnchor constraintEqualToConstant:22].active = YES;
    [row addArrangedSubview:self.sizeValueLabel];

    UILabel *sendLabel = [[UILabel alloc] init];
    sendLabel.text = @"Send to PC";
    sendLabel.font = [UIFont systemFontOfSize:13];
    sendLabel.textColor = PSColorDim();
    [row addArrangedSubview:sendLabel];

    self.sendSwitch = [[UISwitch alloc] init];
    self.sendSwitch.onTintColor = PSColorTint();
    self.sendSwitch.on = send;
    [self.sendSwitch addTarget:self action:@selector(sendChanged) forControlEvents:UIControlEventValueChanged];
    [row addArrangedSubview:self.sendSwitch];

    [NSLayoutConstraint activateConstraints:@[
        [row.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:10],
        [row.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [row.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.trailingAnchor constant:-16]
    ]];

    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusLabel.font = [UIFont systemFontOfSize:11];
    self.statusLabel.textColor = PSColorDim();
    self.statusLabel.numberOfLines = 2;
    self.statusLabel.lineBreakMode = NSLineBreakByWordWrapping;
    [self.view addSubview:self.statusLabel];
    [NSLayoutConstraint activateConstraints:@[
        [self.statusLabel.topAnchor constraintEqualToAnchor:row.bottomAnchor constant:4],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
        [self.statusLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.trailingAnchor constant:-16]
    ]];

    [self updateSizeLabel];
}

- (void)buildCanvas {
    self.canvas = [[PSDrawCanvas alloc] initWithFrame:CGRectZero];
    self.canvas.translatesAutoresizingMaskIntoConstraints = NO;
    self.canvas.strokeWidth = self.sizeSlider.value;
    self.canvas.sendEnabled = self.sendSwitch.on;
    __weak DrawViewController *weakSelf = self;
    self.canvas.onStrokeBegan = ^{
        weakSelf.hintLabel.hidden = YES;
    };
    [self.view addSubview:self.canvas];

    self.hintLabel = [[UILabel alloc] init];
    self.hintLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.hintLabel.text = @"Draw here\nStrokes are sent to the Linux pointer";
    self.hintLabel.numberOfLines = 0;
    self.hintLabel.textAlignment = NSTextAlignmentCenter;
    self.hintLabel.font = [UIFont systemFontOfSize:15];
    self.hintLabel.textColor = PSColorDim();
    self.hintLabel.userInteractionEnabled = NO;
    [self.canvas addSubview:self.hintLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.canvas.topAnchor constraintEqualToAnchor:self.statusLabel.bottomAnchor constant:8],
        [self.canvas.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [self.canvas.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        [self.canvas.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-12],

        [self.hintLabel.centerXAnchor constraintEqualToAnchor:self.canvas.centerXAnchor],
        [self.hintLabel.centerYAnchor constraintEqualToAnchor:self.canvas.centerYAnchor],
        [self.hintLabel.widthAnchor constraintLessThanOrEqualToConstant:360]
    ]];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self updateStatus];
    [[PadPointer shared] loadInputStateWithCompletion:^(BOOL ok, NSError *error) {
        // The status label picks the new values up on its next tick.
    }];
    // If Bluetooth is the chosen draw transport, reconnect as soon as Draw is
    // visible rather than making the user open More first.
    PSBluetoothLink *bluetooth = [PSBluetoothLink shared];
    if (bluetooth.sendDrawOverBluetooth && !bluetooth.isConnected && !bluetooth.isScanning) {
        [bluetooth startScan];
    }
    [self.statusTimer invalidate];
    __weak DrawViewController *weakSelf = self;
    self.statusTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
        [weakSelf updateStatus];
    }];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.statusTimer invalidate];
    self.statusTimer = nil;
}

- (void)updateSizeLabel {
    self.sizeValueLabel.text = [NSString stringWithFormat:@"%d", (int)lroundf(self.sizeSlider.value)];
}

- (void)updateStatus {
    NSString *base = [PadPointer shared].serverURLString;
    NSString *host = base.length ? ([[NSURL URLWithString:base] host] ?: base) : @"no server URL";
    NSString *status = [PadPointer shared].lastStatus ?: @"idle";
    NSUInteger pending = [PadPointer shared].pendingCount;
    NSInteger rotation = [PadPointer shared].rotation;
    NSString *mode = [PadPointer shared].inputMode;
    NSString *device = [PadPointer shared].inputDevice;
    NSString *input = mode.length ? mode : @"input ?";
    if (device.length) {
        input = [NSString stringWithFormat:@"%@ (%@)", input, device];
    }
    NSMutableString *line = [NSMutableString stringWithFormat:@"%@ · %@ · rot %ld° · %@ · %lu queued",
                             host, input, (long)rotation, status, (unsigned long)pending];
    NSString *inputError = [PadPointer shared].inputError;
    if (inputError.length) {
        [line appendFormat:@"\n%@", inputError];
    }
    self.statusLabel.text = line;
    BOOL bad = ([status isEqualToString:@"offline"] ||
                [status isEqualToString:@"timeout"] ||
                [status hasPrefix:@"server "] ||
                [status isEqualToString:@"no server URL"] ||
                [mode isEqualToString:@"log"]);
    self.statusLabel.textColor = bad ? [UIColor colorWithRed:1.0 green:0.45 blue:0.40 alpha:1.0] : PSColorDim();
}

- (void)clearTapped {
    [self.canvas clearInk];
}

- (void)openSettings {
    PSDrawSettingsViewController *settings = [[PSDrawSettingsViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:settings];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    nav.navigationBar.barStyle = UIBarStyleBlack;
    nav.navigationBar.translucent = NO;
    nav.navigationBar.barTintColor = PSColorBackground();
    nav.navigationBar.tintColor = PSColorTint();
    nav.navigationBar.titleTextAttributes = @{ NSForegroundColorAttributeName: PSColorText() };
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)openInputPicker {
    __weak DrawViewController *weakSelf = self;
    [[PadPointer shared] loadInputStateWithCompletion:^(BOOL ok, NSError *error) {
        [weakSelf presentInputPickerWithError:error];
    }];
}

- (void)presentInputPickerWithError:(NSError *)error {
    PadPointer *pointer = [PadPointer shared];
    NSMutableArray<NSDictionary *> *modes = [pointer.inputModes mutableCopy];
    if (modes.count == 0) {
        // Server too old or unreachable: offer the known modes anyway.
        NSArray *fallback = @[
            @{ @"id": @"pen", @"label": @"Virtual pen tablet" },
            @{ @"id": @"touch", @"label": @"Virtual touchscreen" },
            @{ @"id": @"mouse", @"label": @"Virtual mouse" },
            @{ @"id": @"xtest", @"label": @"X11 only (XTEST)" },
            @{ @"id": @"log", @"label": @"Test only (no injection)" },
        ];
        modes = [fallback mutableCopy];
    }
    NSString *detail = error.localizedDescription.length ? error.localizedDescription
                                                         : @"Pick the device the desktop should see, then test it.";
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Pointer input"
                                                                  message:detail
                                                           preferredStyle:UIAlertControllerStyleActionSheet];
    __weak DrawViewController *weakSelf = self;
    for (NSDictionary *entry in modes) {
        NSString *mode = entry[@"id"];
        if (![mode isKindOfClass:[NSString class]] || mode.length == 0) {
            continue;
        }
        NSString *label = [entry[@"label"] isKindOfClass:[NSString class]] ? entry[@"label"] : mode;
        NSString *title = label;
        if ([entry[@"ok"] isKindOfClass:[NSNumber class]] && ![entry[@"ok"] boolValue]) {
            title = [title stringByAppendingString:@" (unavailable)"];
        }
        if ([mode isEqualToString:pointer.inputMode]) {
            title = [title stringByAppendingString:@" ✓"];
        }
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault
                                               handler:^(UIAlertAction *action) {
            [weakSelf chooseInputMode:mode];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Test the pointer" style:UIAlertActionStyleDefault
                                           handler:^(UIAlertAction *action) {
        [weakSelf testPointer];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds),
                                                               CGRectGetMaxY(self.view.bounds) - 40,
                                                               1, 1);
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)chooseInputMode:(NSString *)mode {
    __weak DrawViewController *weakSelf = self;
    [[PadPointer shared] selectInputMode:mode completion:^(BOOL ok, NSError *error) {
        if (!ok) {
            [weakSelf showAlertWithTitle:@"Input not switched" message:error.localizedDescription];
        }
        [weakSelf updateStatus];
    }];
}

- (void)testPointer {
    __weak DrawViewController *weakSelf = self;
    [[PadPointer shared] testPointerWithCompletion:^(BOOL ok, NSError *error) {
        if (!ok) {
            [weakSelf showAlertWithTitle:@"Pointer test failed" message:error.localizedDescription];
        }
        [weakSelf updateStatus];
    }];
}

- (void)showAlertWithTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message ?: @""
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)sizeChanged {
    self.canvas.strokeWidth = self.sizeSlider.value;
    [self updateSizeLabel];
    [[NSUserDefaults standardUserDefaults] setDouble:self.sizeSlider.value forKey:PSPenSizeKey];
}

- (void)sendChanged {
    self.canvas.sendEnabled = self.sendSwitch.on;
    [[NSUserDefaults standardUserDefaults] setBool:self.sendSwitch.on forKey:PSSendInkKey];
    if (!self.sendSwitch.on) {
        [[PadPointer shared] cancelPending];
    }
    [self updateStatus];
}

- (void)serverChanged:(NSNotification *)notification {
    [self updateStatus];
}

@end
