#import "NowPlayingViewController.h"
#import "Theme.h"
#import "MCMusicClient.h"
#import "MCPlayer.h"

@interface NowPlayingViewController ()

@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) UILabel *albumLabel;
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, strong) UILabel *elapsedLabel;
@property (nonatomic, strong) UILabel *remainingLabel;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UIButton *previousButton;
@property (nonatomic, strong) UIButton *nextButton;
@property (nonatomic) BOOL seeking;
@property (nonatomic) NSInteger coverTrackID;

@end

@implementation NowPlayingViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Now Playing";
    self.view.backgroundColor = PSColorBackground();
    self.coverTrackID = 0;

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                          target:self
                                                                                          action:@selector(done)];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 8.0;
    [self.view addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:18],
        [stack.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.view.leadingAnchor constant:24],
        [stack.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.trailingAnchor constant:-24]
    ]];

    self.coverView = [[UIImageView alloc] init];
    self.coverView.translatesAutoresizingMaskIntoConstraints = NO;
    self.coverView.contentMode = UIViewContentModeScaleAspectFill;
    self.coverView.clipsToBounds = YES;
    self.coverView.layer.cornerRadius = 14.0;
    self.coverView.backgroundColor = PSColorCard();
    [stack addArrangedSubview:self.coverView];
    [NSLayoutConstraint activateConstraints:@[
        [self.coverView.widthAnchor constraintEqualToConstant:220],
        [self.coverView.heightAnchor constraintEqualToConstant:220]
    ]];

    self.titleLabel = [[UILabel alloc] init];
    self.titleLabel.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
    self.titleLabel.textColor = PSColorText();
    self.titleLabel.textAlignment = NSTextAlignmentCenter;
    self.titleLabel.numberOfLines = 2;
    [stack addArrangedSubview:self.titleLabel];

    self.artistLabel = [[UILabel alloc] init];
    self.artistLabel.font = [UIFont systemFontOfSize:17];
    self.artistLabel.textColor = PSColorDim();
    self.artistLabel.textAlignment = NSTextAlignmentCenter;
    self.artistLabel.numberOfLines = 1;
    [stack addArrangedSubview:self.artistLabel];

    self.albumLabel = [[UILabel alloc] init];
    self.albumLabel.font = [UIFont systemFontOfSize:13];
    self.albumLabel.textColor = PSColorDim();
    self.albumLabel.textAlignment = NSTextAlignmentCenter;
    self.albumLabel.numberOfLines = 1;
    [stack addArrangedSubview:self.albumLabel];

    self.slider = [[UISlider alloc] init];
    self.slider.translatesAutoresizingMaskIntoConstraints = NO;
    self.slider.minimumValue = 0;
    self.slider.maximumValue = 1;
    self.slider.tintColor = PSColorTint();
    [self.slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
    [self.slider addTarget:self action:@selector(sliderEnded:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [stack addArrangedSubview:self.slider];
    [NSLayoutConstraint activateConstraints:@[
        [self.slider.widthAnchor constraintEqualToConstant:300]
    ]];

    self.elapsedLabel = [[UILabel alloc] init];
    self.elapsedLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.elapsedLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightRegular];
    self.elapsedLabel.textColor = PSColorDim();
    [self.view addSubview:self.elapsedLabel];

    self.remainingLabel = [[UILabel alloc] init];
    self.remainingLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.remainingLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightRegular];
    self.remainingLabel.textColor = PSColorDim();
    self.remainingLabel.textAlignment = NSTextAlignmentRight;
    [self.view addSubview:self.remainingLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.elapsedLabel.leadingAnchor constraintEqualToAnchor:self.slider.leadingAnchor],
        [self.elapsedLabel.topAnchor constraintEqualToAnchor:self.slider.bottomAnchor constant:2],
        [self.remainingLabel.trailingAnchor constraintEqualToAnchor:self.slider.trailingAnchor],
        [self.remainingLabel.topAnchor constraintEqualToAnchor:self.elapsedLabel.topAnchor]
    ]];

    self.previousButton = [self controlButtonWithTitle:@"\u25C0\u25C0" size:22 tint:PSColorText()];
    self.previousButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.previousButton addTarget:self action:@selector(previousTapped) forControlEvents:UIControlEventTouchUpInside];

    self.playButton = [self controlButtonWithTitle:@"\u25B6" size:38 tint:PSColorTint()];
    self.playButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.playButton addTarget:self action:@selector(playTapped) forControlEvents:UIControlEventTouchUpInside];

    self.nextButton = [self controlButtonWithTitle:@"\u25B6\u25B6" size:22 tint:PSColorText()];
    self.nextButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.nextButton addTarget:self action:@selector(nextTapped) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *controls = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.previousButton, self.playButton, self.nextButton
    ]];
    controls.axis = UILayoutConstraintAxisHorizontal;
    controls.alignment = UIStackViewAlignmentCenter;
    controls.distribution = UIStackViewDistributionEqualSpacing;
    controls.translatesAutoresizingMaskIntoConstraints = NO;
    [controls.widthAnchor constraintEqualToConstant:220].active = YES;
    [self.view addSubview:controls];
    [NSLayoutConstraint activateConstraints:@[
        [controls.topAnchor constraintEqualToAnchor:self.elapsedLabel.bottomAnchor constant:12],
        [controls.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [controls.bottomAnchor constraintLessThanOrEqualToAnchor:self.view.bottomAnchor constant:-20]
    ]];

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(playerChanged:) name:MCPlayerDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(playerTimeChanged:) name:MCPlayerTimeDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(playerFailed:) name:MCPlayerDidFailNotification object:nil];

    [self refreshAll];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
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

- (UIButton *)controlButtonWithTitle:(NSString *)title size:(CGFloat)size tint:(UIColor *)tint {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:tint forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:size weight:UIFontWeightSemibold];
    button.showsTouchWhenHighlighted = YES;
    return button;
}

- (void)refreshAll {
    MCTrack *track = [[MCPlayer shared] currentTrack];
    self.titleLabel.text = track.title ?: @"Nothing playing";
    self.artistLabel.text = track.artist ?: @"";
    self.albumLabel.text = track.album ?: @"";
    if (track) {
        [self loadCoverForTrack:track];
    }
    [self updateTime];
    [self updatePlayButton];
}

- (void)loadCoverForTrack:(MCTrack *)track {
    if (self.coverTrackID == track.trackID) {
        return;
    }
    self.coverTrackID = track.trackID;
    UIImage *cached = [[MCMusicClient shared] cachedCoverForTrackID:track.trackID];
    self.coverView.image = cached;
    if (!cached) {
        __weak NowPlayingViewController *weakSelf = self;
        [[MCMusicClient shared] fetchCoverForTrackID:track.trackID completion:^(UIImage *image) {
            if (image && weakSelf.coverTrackID == track.trackID) {
                weakSelf.coverView.image = image;
            }
        }];
    }
}

- (void)updatePlayButton {
    NSString *title = [[MCPlayer shared] isPlaying] ? @"\u275A\u275A" : @"\u25B6";
    [self.playButton setTitle:title forState:UIControlStateNormal];
}

- (void)updateTime {
    if (self.seeking) {
        return;
    }
    NSTimeInterval duration = [[MCPlayer shared] duration];
    NSTimeInterval current = [[MCPlayer shared] currentTime];
    self.slider.maximumValue = MAX(duration, 1);
    self.slider.value = MIN(MAX(current, 0), self.slider.maximumValue);
    self.slider.enabled = duration > 0;
    self.elapsedLabel.text = MCTimeString(current);
    self.remainingLabel.text = [@"-" stringByAppendingString:MCTimeString(MAX(0, duration - current))];
}

- (void)sliderChanged:(UISlider *)slider {
    self.seeking = YES;
    NSTimeInterval duration = [[MCPlayer shared] duration];
    self.elapsedLabel.text = MCTimeString(slider.value);
    self.remainingLabel.text = [@"-" stringByAppendingString:MCTimeString(MAX(0, duration - slider.value))];
}

- (void)sliderEnded:(UISlider *)slider {
    [[MCPlayer shared] seekToTime:slider.value];
    self.seeking = NO;
    [self updateTime];
}

- (void)playTapped {
    [[MCPlayer shared] togglePlayPause];
    [self updatePlayButton];
}

- (void)previousTapped {
    [[MCPlayer shared] previous];
    [self refreshAll];
}

- (void)nextTapped {
    [[MCPlayer shared] next];
    [self refreshAll];
}

- (void)playerChanged:(NSNotification *)notification {
    [self refreshAll];
}

- (void)playerTimeChanged:(NSNotification *)notification {
    [self updateTime];
    [self updatePlayButton];
}

- (void)playerFailed:(NSNotification *)notification {
    NSError *error = notification.userInfo[@"error"];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Playback error"
                                                                   message:error.localizedDescription ?: @"Could not play this track."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)done {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
