#import "PSCalibrationViewController.h"
#import "PadPointer.h"
#import "Theme.h"
#import <math.h>

@interface PSCalibrationViewController ()

@property (nonatomic, strong) UILabel *instruction;
@property (nonatomic, strong) UIView *canvas;
@property (nonatomic, strong) NSArray<UILabel *> *targets;
@property (nonatomic, strong) NSMutableArray<NSValue *> *points;
@property (nonatomic) NSInteger step;
@property (nonatomic) BOOL applying;

@end

@implementation PSCalibrationViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Corner Calibration";
    self.view.backgroundColor = PSColorBackground();
    self.points = [NSMutableArray array];
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"Restart" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(restart)];

    self.instruction = [[UILabel alloc] init];
    self.instruction.translatesAutoresizingMaskIntoConstraints = NO;
    self.instruction.numberOfLines = 0;
    self.instruction.textAlignment = NSTextAlignmentCenter;
    self.instruction.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    self.instruction.textColor = PSColorText();
    [self.view addSubview:self.instruction];

    self.canvas = [[UIView alloc] init];
    self.canvas.translatesAutoresizingMaskIntoConstraints = NO;
    self.canvas.backgroundColor = PSColorCard();
    self.canvas.layer.cornerRadius = 10.0;
    self.canvas.layer.borderWidth = 1.0;
    self.canvas.layer.borderColor = PSColorSeparator().CGColor;
    self.canvas.clipsToBounds = YES;
    [self.view addSubview:self.canvas];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self
                                                                          action:@selector(tapped:)];
    [self.canvas addGestureRecognizer:tap];

    NSMutableArray<UILabel *> *targets = [NSMutableArray array];
    for (NSInteger i = 0; i < 4; i++) {
        UILabel *target = [[UILabel alloc] init];
        target.translatesAutoresizingMaskIntoConstraints = NO;
        target.text = [NSString stringWithFormat:@"%ld", (long)(i + 1)];
        target.textAlignment = NSTextAlignmentCenter;
        target.font = [UIFont monospacedDigitSystemFontOfSize:24 weight:UIFontWeightBold];
        target.textColor = PSColorDim();
        target.backgroundColor = PSColorBackground();
        target.layer.cornerRadius = 36.0;
        target.layer.borderWidth = 2.0;
        target.layer.borderColor = PSColorSeparator().CGColor;
        target.layer.masksToBounds = YES;
        [self.canvas addSubview:target];
        [targets addObject:target];
    }
    self.targets = targets;

    [NSLayoutConstraint activateConstraints:@[
        [self.instruction.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:16],
        [self.instruction.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24],
        [self.instruction.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24],

        [self.canvas.topAnchor constraintEqualToAnchor:self.instruction.bottomAnchor constant:16],
        [self.canvas.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20],
        [self.canvas.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-20],
        [self.canvas.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-20],

        [targets[0].widthAnchor constraintEqualToConstant:72],
        [targets[0].heightAnchor constraintEqualToConstant:72],
        [targets[0].centerXAnchor constraintEqualToAnchor:self.canvas.leadingAnchor constant:64],
        [targets[0].centerYAnchor constraintEqualToAnchor:self.canvas.topAnchor constant:64],

        [targets[1].widthAnchor constraintEqualToConstant:72],
        [targets[1].heightAnchor constraintEqualToConstant:72],
        [targets[1].centerXAnchor constraintEqualToAnchor:self.canvas.trailingAnchor constant:-64],
        [targets[1].centerYAnchor constraintEqualToAnchor:self.canvas.topAnchor constant:64],

        [targets[2].widthAnchor constraintEqualToConstant:72],
        [targets[2].heightAnchor constraintEqualToConstant:72],
        [targets[2].centerXAnchor constraintEqualToAnchor:self.canvas.trailingAnchor constant:-64],
        [targets[2].centerYAnchor constraintEqualToAnchor:self.canvas.bottomAnchor constant:-64],

        [targets[3].widthAnchor constraintEqualToConstant:72],
        [targets[3].heightAnchor constraintEqualToConstant:72],
        [targets[3].centerXAnchor constraintEqualToAnchor:self.canvas.leadingAnchor constant:64],
        [targets[3].centerYAnchor constraintEqualToAnchor:self.canvas.bottomAnchor constant:-64]
    ]];

    [self updateForStep];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    UINavigationBar *bar = self.navigationController.navigationBar;
    bar.barStyle = UIBarStyleBlack;
    bar.translucent = NO;
    bar.barTintColor = PSColorBackground();
    bar.tintColor = PSColorTint();
    bar.titleTextAttributes = @{ NSForegroundColorAttributeName: PSColorText() };
}

- (NSArray<NSString *> *)targetNames {
    return @[@"top left", @"top right", @"bottom right", @"bottom left"];
}

- (void)updateForStep {
    if (self.step >= 4) {
        self.instruction.text = @"Checking calibration…";
        return;
    }
    self.instruction.text = [NSString stringWithFormat:
        @"Tap target %ld of 4: %@.\nAim for the centre of the highlighted circle.",
        (long)(self.step + 1), [self targetNames][self.step]];
    for (NSInteger i = 0; i < self.targets.count; i++) {
        UILabel *target = self.targets[i];
        if (i < self.step) {
            target.textColor = [UIColor colorWithRed:0.40 green:0.80 blue:0.55 alpha:1.0];
            target.layer.borderColor = [UIColor colorWithRed:0.40 green:0.80 blue:0.55 alpha:1.0].CGColor;
            target.backgroundColor = [[UIColor colorWithRed:0.40 green:0.80 blue:0.55 alpha:1.0]
                                      colorWithAlphaComponent:0.12];
        } else if (i == self.step) {
            target.textColor = PSColorTint();
            target.layer.borderColor = PSColorTint().CGColor;
            target.backgroundColor = [PSColorTint() colorWithAlphaComponent:0.16];
        } else {
            target.textColor = PSColorDim();
            target.layer.borderColor = PSColorSeparator().CGColor;
            target.backgroundColor = PSColorBackground();
        }
    }
}

- (void)tapped:(UITapGestureRecognizer *)gesture {
    if (self.applying || self.step >= 4) return;
    CGPoint point = [gesture locationInView:self.canvas];
    if (self.canvas.bounds.size.width <= 0 || self.canvas.bounds.size.height <= 0) return;

    UILabel *target = self.targets[self.step];
    CGPoint center = CGPointMake(CGRectGetMidX(target.frame), CGRectGetMidY(target.frame));
    CGFloat dx = point.x - center.x;
    CGFloat dy = point.y - center.y;
    if (sqrt(dx * dx + dy * dy) > 100.0) {
        self.instruction.text = [NSString stringWithFormat:
            @"That tap missed target %ld. Tap the highlighted %@ circle.",
            (long)(self.step + 1), [self targetNames][self.step]];
        return;
    }

    CGFloat x = MAX(0.0, MIN(1.0, point.x / self.canvas.bounds.size.width));
    CGFloat y = MAX(0.0, MIN(1.0, point.y / self.canvas.bounds.size.height));
    [self.points addObject:[NSValue valueWithCGPoint:CGPointMake(x, y)]];
    self.step++;
    [self updateForStep];
    if (self.step == 4) {
        [self applyCalibration];
    }
}

- (BOOL)fitAxisFrom:(double)from to:(double)to
              scale:(double *)outScale
             offset:(double *)outOffset
             invert:(BOOL *)outInvert {
    double delta = to - from;
    if (fabs(delta) < 0.20) return NO;
    double a = 1.0 / delta;
    double b = -a * from;
    BOOL invert = a < 0.0;
    double scale = MAX(0.5, MIN(1.5, fabs(a)));
    double desiredOffset = invert ? (a + b) : b;
    double offset = desiredOffset - 0.5 + 0.5 * scale;

    *outScale = scale;
    *outOffset = MAX(-0.5, MIN(0.5, offset));
    *outInvert = invert;
    return YES;
}

- (void)applyCalibration {
    self.applying = YES;
    CGPoint tl = [self.points[0] CGPointValue];
    CGPoint tr = [self.points[1] CGPointValue];
    CGPoint br = [self.points[2] CGPointValue];
    CGPoint bl = [self.points[3] CGPointValue];

    double x0 = (tl.x + bl.x) / 2.0;
    double x1 = (tr.x + br.x) / 2.0;
    double y0 = (tl.y + tr.y) / 2.0;
    double y1 = (bl.y + br.y) / 2.0;

    double scaleX = 1.0, scaleY = 1.0, offsetX = 0.0, offsetY = 0.0;
    BOOL invertX = NO, invertY = NO;
    if (![self fitAxisFrom:x0 to:x1 scale:&scaleX offset:&offsetX invert:&invertX] ||
        ![self fitAxisFrom:y0 to:y1 scale:&scaleY offset:&offsetY invert:&invertY]) {
        self.applying = NO;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Calibration failed"
                                                                       message:@"The four taps need to be spread across the screen. Tap Restart and try again."
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction *action) { [self restart]; }]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }

    PadPointer *pointer = [PadPointer shared];
    pointer.invertX = invertX;
    pointer.invertY = invertY;
    pointer.scaleX = scaleX;
    pointer.scaleY = scaleY;
    pointer.offsetX = offsetX;
    pointer.offsetY = offsetY;

    NSString *message = [NSString stringWithFormat:
        @"Scale %.0f%% × %.0f%%, offset %+.0f%% / %+.0f%%. Rotation stays at %ld°.",
        scaleX * 100.0, scaleY * 100.0, offsetX * 100.0, offsetY * 100.0,
        (long)pointer.rotation];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Calibration applied"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Done" style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        [self.navigationController popViewControllerAnimated:YES];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)restart {
    self.applying = NO;
    self.step = 0;
    [self.points removeAllObjects];
    for (NSInteger i = 0; i < self.targets.count; i++) {
        self.targets[i].text = [NSString stringWithFormat:@"%ld", (long)(i + 1)];
    }
    [self updateForStep];
}

@end
