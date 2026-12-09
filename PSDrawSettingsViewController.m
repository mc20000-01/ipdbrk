#import "PSDrawSettingsViewController.h"
#import "PadPointer.h"
#import "PSCalibrationViewController.h"
#import "Theme.h"

@interface PSDrawSettingsViewController ()

@property (nonatomic, strong) UISegmentedControl *rotationControl;
@property (nonatomic, strong) UISwitch *invertXSwitch;
@property (nonatomic, strong) UISwitch *invertYSwitch;
@property (nonatomic, strong) UISlider *offsetXSlider;
@property (nonatomic, strong) UISlider *offsetYSlider;
@property (nonatomic, strong) UISlider *scaleXSlider;
@property (nonatomic, strong) UISlider *scaleYSlider;
@property (nonatomic, strong) UILabel *offsetXValue;
@property (nonatomic, strong) UILabel *offsetYValue;
@property (nonatomic, strong) UILabel *scaleXValue;
@property (nonatomic, strong) UILabel *scaleYValue;

@end

@implementation PSDrawSettingsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Draw Setup";
    self.view.backgroundColor = PSColorBackground();
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                          target:self
                                                                                          action:@selector(done)];

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = YES;
    [self.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 12.0;
    [scroll addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [stack.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:20],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor constant:-20],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-20],
        [stack.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-40]
    ]];

    UILabel *intro = [[UILabel alloc] init];
    intro.text = @"Use these controls if the pointer does not match the iPad surface. Invert flips the iPad axes first, then offset and scale are applied in iPad coordinates, and rotation is applied last.";
    intro.numberOfLines = 0;
    intro.font = [UIFont systemFontOfSize:13];
    intro.textColor = PSColorDim();
    [stack addArrangedSubview:intro];

    [stack addArrangedSubview:[self sectionLabel:@"ROTATION"]];
    self.rotationControl = [[UISegmentedControl alloc] initWithItems:@[@"0°", @"90°", @"180°", @"270°"]];
    self.rotationControl.tintColor = PSColorTint();
    self.rotationControl.selectedSegmentIndex = [PadPointer shared].rotation / 90;
    [self.rotationControl addTarget:self action:@selector(rotationChanged) forControlEvents:UIControlEventValueChanged];
    [self.rotationControl.heightAnchor constraintEqualToConstant:34].active = YES;
    [stack addArrangedSubview:self.rotationControl];

    self.invertXSwitch = [[UISwitch alloc] init];
    self.invertXSwitch.onTintColor = PSColorTint();
    [self.invertXSwitch addTarget:self action:@selector(invertChanged) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:[self rowWithTitle:@"Invert horizontal" control:self.invertXSwitch]];

    self.invertYSwitch = [[UISwitch alloc] init];
    self.invertYSwitch.onTintColor = PSColorTint();
    [self.invertYSwitch addTarget:self action:@selector(invertChanged) forControlEvents:UIControlEventValueChanged];
    [stack addArrangedSubview:[self rowWithTitle:@"Invert vertical" control:self.invertYSwitch]];

    [stack addArrangedSubview:[self sectionLabel:@"OFFSET"]];

    UILabel *offsetXLabel = nil;
    UISlider *offsetXSlider = nil;
    UIStackView *offsetXRow = [self sliderRowWithTitle:@"Horizontal offset"
                                                   min:-0.5 max:0.5
                                                 value:[PadPointer shared].offsetX
                                                action:@selector(offsetChanged)
                                            valueLabel:&offsetXLabel
                                                slider:&offsetXSlider];
    self.offsetXValue = offsetXLabel;
    self.offsetXSlider = offsetXSlider;
    [stack addArrangedSubview:offsetXRow];

    UILabel *offsetYLabel = nil;
    UISlider *offsetYSlider = nil;
    UIStackView *offsetYRow = [self sliderRowWithTitle:@"Vertical offset"
                                                   min:-0.5 max:0.5
                                                 value:[PadPointer shared].offsetY
                                                action:@selector(offsetChanged)
                                            valueLabel:&offsetYLabel
                                                slider:&offsetYSlider];
    self.offsetYValue = offsetYLabel;
    self.offsetYSlider = offsetYSlider;
    [stack addArrangedSubview:offsetYRow];

    [stack addArrangedSubview:[self sectionLabel:@"SCALE"]];

    UILabel *scaleXLabel = nil;
    UISlider *scaleXSlider = nil;
    UIStackView *scaleXRow = [self sliderRowWithTitle:@"Horizontal scale"
                                                  min:0.5 max:1.5
                                                value:[PadPointer shared].scaleX
                                               action:@selector(scaleChanged)
                                           valueLabel:&scaleXLabel
                                               slider:&scaleXSlider];
    self.scaleXValue = scaleXLabel;
    self.scaleXSlider = scaleXSlider;
    [stack addArrangedSubview:scaleXRow];

    UILabel *scaleYLabel = nil;
    UISlider *scaleYSlider = nil;
    UIStackView *scaleYRow = [self sliderRowWithTitle:@"Vertical scale"
                                                  min:0.5 max:1.5
                                                value:[PadPointer shared].scaleY
                                               action:@selector(scaleChanged)
                                           valueLabel:&scaleYLabel
                                               slider:&scaleYSlider];
    self.scaleYValue = scaleYLabel;
    self.scaleYSlider = scaleYSlider;
    [stack addArrangedSubview:scaleYRow];

    UIButton *calibrate = [UIButton buttonWithType:UIButtonTypeSystem];
    [calibrate setTitle:@"Corner calibration wizard" forState:UIControlStateNormal];
    [calibrate setTitleColor:PSColorTint() forState:UIControlStateNormal];
    calibrate.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    calibrate.backgroundColor = [PSColorTint() colorWithAlphaComponent:0.14];
    calibrate.layer.cornerRadius = 8.0;
    [calibrate addTarget:self action:@selector(runCalibration) forControlEvents:UIControlEventTouchUpInside];
    [calibrate.heightAnchor constraintEqualToConstant:44].active = YES;
    [stack addArrangedSubview:calibrate];

    UIButton *reset = [UIButton buttonWithType:UIButtonTypeSystem];
    [reset setTitle:@"Reset calibration" forState:UIControlStateNormal];
    [reset setTitleColor:[UIColor colorWithRed:1.0 green:0.42 blue:0.38 alpha:1.0]
               forState:UIControlStateNormal];
    reset.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [reset addTarget:self action:@selector(resetTapped) forControlEvents:UIControlEventTouchUpInside];
    [reset.heightAnchor constraintEqualToConstant:42].active = YES;
    [stack addArrangedSubview:reset];

    [self refreshControls];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    UINavigationBar *bar = self.navigationController.navigationBar;
    bar.barStyle = UIBarStyleBlack;
    bar.translucent = NO;
    bar.barTintColor = PSColorBackground();
    bar.tintColor = PSColorTint();
    bar.titleTextAttributes = @{ NSForegroundColorAttributeName: PSColorText() };
    [self refreshControls];
}

- (void)runCalibration {
    PSCalibrationViewController *wizard = [[PSCalibrationViewController alloc] init];
    [self.navigationController pushViewController:wizard animated:YES];
}

- (UILabel *)sectionLabel:(NSString *)text {
    UILabel *label = [[UILabel alloc] init];
    label.text = text;
    label.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    label.textColor = PSColorDim();
    return label;
}

- (UIStackView *)rowWithTitle:(NSString *)title control:(UIView *)control {
    UILabel *label = [[UILabel alloc] init];
    label.text = title;
    label.font = [UIFont systemFontOfSize:15];
    label.textColor = PSColorText();
    [label setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[label, control]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 12.0;
    return row;
}

- (UIStackView *)sliderRowWithTitle:(NSString *)title
                                min:(CGFloat)min
                                max:(CGFloat)max
                              value:(CGFloat)value
                             action:(SEL)action
                         valueLabel:(UILabel **)outLabel
                             slider:(UISlider **)outSlider {
    UILabel *name = [[UILabel alloc] init];
    name.text = title;
    name.font = [UIFont systemFontOfSize:15];
    name.textColor = PSColorText();

    UILabel *number = [[UILabel alloc] init];
    number.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
    number.textColor = PSColorDim();
    number.textAlignment = NSTextAlignmentRight;
    [number setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *header = [[UIStackView alloc] initWithArrangedSubviews:@[name, number]];
    header.axis = UILayoutConstraintAxisHorizontal;
    header.alignment = UIStackViewAlignmentCenter;
    header.spacing = 12.0;

    UISlider *slider = [[UISlider alloc] init];
    slider.minimumValue = min;
    slider.maximumValue = max;
    slider.value = MAX(min, MIN(max, value));
    slider.continuous = YES;
    slider.tintColor = PSColorTint();
    [slider addTarget:self action:action forControlEvents:UIControlEventValueChanged];

    if (outLabel) {
        *outLabel = number;
    }
    if (outSlider) {
        *outSlider = slider;
    }

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[header, slider]];
    row.axis = UILayoutConstraintAxisVertical;
    row.alignment = UIStackViewAlignmentFill;
    row.spacing = 4.0;
    return row;
}

- (NSString *)offsetText:(double)value {
    return [NSString stringWithFormat:@"%+.0f%%", value * 100.0];
}

- (NSString *)scaleText:(double)value {
    return [NSString stringWithFormat:@"%.0f%%", value * 100.0];
}

- (void)refreshControls {
    PadPointer *pointer = [PadPointer shared];
    self.rotationControl.selectedSegmentIndex = pointer.rotation / 90;
    self.invertXSwitch.on = pointer.invertX;
    self.invertYSwitch.on = pointer.invertY;
    self.offsetXSlider.value = pointer.offsetX;
    self.offsetYSlider.value = pointer.offsetY;
    self.scaleXSlider.value = pointer.scaleX;
    self.scaleYSlider.value = pointer.scaleY;
    self.offsetXValue.text = [self offsetText:pointer.offsetX];
    self.offsetYValue.text = [self offsetText:pointer.offsetY];
    self.scaleXValue.text = [self scaleText:pointer.scaleX];
    self.scaleYValue.text = [self scaleText:pointer.scaleY];
}

- (void)rotationChanged {
    [PadPointer shared].rotation = self.rotationControl.selectedSegmentIndex * 90;
}

- (void)invertChanged {
    [PadPointer shared].invertX = self.invertXSwitch.on;
    [PadPointer shared].invertY = self.invertYSwitch.on;
}

- (void)offsetChanged {
    [PadPointer shared].offsetX = self.offsetXSlider.value;
    [PadPointer shared].offsetY = self.offsetYSlider.value;
    self.offsetXValue.text = [self offsetText:[PadPointer shared].offsetX];
    self.offsetYValue.text = [self offsetText:[PadPointer shared].offsetY];
}

- (void)scaleChanged {
    [PadPointer shared].scaleX = self.scaleXSlider.value;
    [PadPointer shared].scaleY = self.scaleYSlider.value;
    self.scaleXValue.text = [self scaleText:[PadPointer shared].scaleX];
    self.scaleYValue.text = [self scaleText:[PadPointer shared].scaleY];
}

- (void)resetTapped {
    [[PadPointer shared] resetCalibration];
    [self refreshControls];
}

- (void)done {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
