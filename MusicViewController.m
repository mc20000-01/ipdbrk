#import "MusicViewController.h"
#import "Theme.h"
#import "MCMusicClient.h"
#import "MCBrowseViewController.h"
#import "MCPlayer.h"
#import "NowPlayingViewController.h"

static UIImage *PSPlaceholderArtwork(void) {
    static UIImage *image = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(96, 96), NO, 0);
        UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 96, 96) cornerRadius:12];
        [[[UIColor whiteColor] colorWithAlphaComponent:0.06] setFill];
        [path fill];
        NSDictionary *attributes = @{
            NSFontAttributeName: [UIFont systemFontOfSize:40],
            NSForegroundColorAttributeName: [[UIColor whiteColor] colorWithAlphaComponent:0.25]
        };
        NSString *note = @"\u266B";
        CGSize size = [note sizeWithAttributes:attributes];
        [note drawAtPoint:CGPointMake((96 - size.width) / 2, (96 - size.height) / 2) withAttributes:attributes];
        image = [UIGraphicsGetImageFromCurrentImageContext() imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
        UIGraphicsEndImageContext();
    });
    return image;
}

@interface MCTrackCell : UITableViewCell

@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UILabel *durationLabel;
@property (nonatomic) NSInteger trackID;

- (void)configureWithTrack:(MCTrack *)track current:(BOOL)current;

@end

@implementation MCTrackCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = PSColorCard();
        UIView *selected = [[UIView alloc] init];
        selected.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.06];
        self.selectedBackgroundView = selected;

        _coverView = [[UIImageView alloc] init];
        _coverView.translatesAutoresizingMaskIntoConstraints = NO;
        _coverView.contentMode = UIViewContentModeScaleAspectFill;
        _coverView.clipsToBounds = YES;
        _coverView.layer.cornerRadius = 6.0;
        _coverView.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.06];
        _coverView.image = PSPlaceholderArtwork();
        [self.contentView addSubview:_coverView];

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        _titleLabel.textColor = PSColorText();
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_titleLabel];

        _subtitleLabel = [[UILabel alloc] init];
        _subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _subtitleLabel.font = [UIFont systemFontOfSize:12];
        _subtitleLabel.textColor = PSColorDim();
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_subtitleLabel];

        _durationLabel = [[UILabel alloc] init];
        _durationLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _durationLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
        _durationLabel.textColor = PSColorDim();
        _durationLabel.textAlignment = NSTextAlignmentRight;
        [self.contentView addSubview:_durationLabel];

        [NSLayoutConstraint activateConstraints:@[
            [_coverView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:14],
            [_coverView.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_coverView.widthAnchor constraintEqualToConstant:48],
            [_coverView.heightAnchor constraintEqualToConstant:48],

            [_titleLabel.leadingAnchor constraintEqualToAnchor:_coverView.trailingAnchor constant:12],
            [_titleLabel.trailingAnchor constraintEqualToAnchor:_durationLabel.leadingAnchor constant:-8],
            [_titleLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:12],

            [_subtitleLabel.leadingAnchor constraintEqualToAnchor:_titleLabel.leadingAnchor],
            [_subtitleLabel.trailingAnchor constraintEqualToAnchor:_titleLabel.trailingAnchor],
            [_subtitleLabel.topAnchor constraintEqualToAnchor:_titleLabel.bottomAnchor constant:2],

            [_durationLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-14],
            [_durationLabel.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [_durationLabel.widthAnchor constraintEqualToConstant:48]
        ]];
    }
    return self;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.trackID = 0;
    self.coverView.image = PSPlaceholderArtwork();
    self.titleLabel.textColor = PSColorText();
}

- (void)configureWithTrack:(MCTrack *)track current:(BOOL)current {
    self.trackID = track.trackID;
    self.titleLabel.text = track.title;
    self.titleLabel.textColor = current ? PSColorTint() : PSColorText();
    self.subtitleLabel.text = track.album.length
        ? [NSString stringWithFormat:@"%@ \u2014 %@", track.artist, track.album]
        : track.artist;
    self.durationLabel.text = [track durationText];
    UIImage *cached = [[MCMusicClient shared] cachedCoverForTrackID:track.trackID];
    self.coverView.image = cached ?: PSPlaceholderArtwork();
    if (!cached) {
        __weak MCTrackCell *weakSelf = self;
        [[MCMusicClient shared] fetchCoverForTrackID:track.trackID completion:^(UIImage *image) {
            if (image && weakSelf.trackID == track.trackID) {
                weakSelf.coverView.image = image;
            }
        }];
    }
}

@end

@interface MusicViewController () <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate, UITextFieldDelegate>

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UIRefreshControl *refreshControl;
@property (nonatomic, strong) UIView *loginContainer;
@property (nonatomic, strong) UIStackView *loginStack;
@property (nonatomic, strong) UITextField *identifierField;
@property (nonatomic, strong) UITextField *passwordField;
@property (nonatomic, strong) UIButton *signInButton;
@property (nonatomic, strong) UIButton *pairButton;
@property (nonatomic, strong) UIButton *roturButton;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *errorLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) NSLayoutConstraint *loginCenterY;
@property (nonatomic, strong) UIBarButtonItem *playerButton;
@property (nonatomic, copy) NSArray<MCTrack *> *tracks;
@property (nonatomic, strong) NSURLSessionDataTask *tracksTask;
@property (nonatomic) NSInteger requestGeneration;
@property (nonatomic) BOOL loading;

@end

@implementation MusicViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Music";
    self.view.backgroundColor = PSColorBackground();
    self.tracks = @[];

    [self buildTableView];
    [self buildLoginView];
    [self buildPlayerButton];

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(handleAuthChange:) name:MCMusicAuthDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(handleBaseChange:) name:MCMusicBaseURLDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(handlePlayerChange:) name:MCPlayerDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(handlePlayerFailure:) name:MCPlayerDidFailNotification object:nil];
    [center addObserver:self selector:@selector(keyboardWillChange:) name:UIKeyboardWillChangeFrameNotification object:nil];

    [self updateForAuthState];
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
    if ([[MCMusicClient shared] isLoggedIn] && self.tracks.count == 0 && !self.loading) {
        [self reloadTracksWithQuery:self.searchBar.text ?: @""];
    }
    [self updateEmptyState];
}

- (void)buildTableView {
    UITableView *table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    table.translatesAutoresizingMaskIntoConstraints = NO;
    table.dataSource = self;
    table.delegate = self;
    table.backgroundColor = PSColorBackground();
    table.separatorColor = PSColorSeparator();
    table.rowHeight = 68.0;
    table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    table.indicatorStyle = UIScrollViewIndicatorStyleWhite;
    table.tableFooterView = [[UIView alloc] init];
    [table registerClass:[MCTrackCell class] forCellReuseIdentifier:@"TrackCell"];
    [self.view addSubview:table];
    [NSLayoutConstraint activateConstraints:@[
        [table.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
    self.tableView = table;

    UISearchBar *search = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 44)];
    search.delegate = self;
    search.placeholder = @"Search title, artist or album";
    search.barStyle = UIBarStyleBlack;
    search.searchBarStyle = UISearchBarStyleMinimal;
    search.tintColor = PSColorTint();
    search.autocapitalizationType = UITextAutocapitalizationTypeNone;
    search.autocorrectionType = UITextAutocorrectionTypeNo;
    search.showsCancelButton = NO;
    table.tableHeaderView = search;
    self.searchBar = search;

    UIRefreshControl *refresh = [[UIRefreshControl alloc] init];
    refresh.tintColor = PSColorDim();
    [refresh addTarget:self action:@selector(refreshPulled) forControlEvents:UIControlEventValueChanged];
    [table addSubview:refresh];
    self.refreshControl = refresh;

    UILabel *empty = [[UILabel alloc] init];
    empty.translatesAutoresizingMaskIntoConstraints = NO;
    empty.textColor = PSColorDim();
    empty.font = [UIFont systemFontOfSize:15];
    empty.textAlignment = NSTextAlignmentCenter;
    empty.hidden = YES;
    [self.view addSubview:empty];
    [NSLayoutConstraint activateConstraints:@[
        [empty.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [empty.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:-20],
        [empty.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.view.leadingAnchor constant:24],
        [empty.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.trailingAnchor constant:-24]
    ]];
    self.emptyLabel = empty;
}

- (UITextField *)fieldWithPlaceholder:(NSString *)placeholder secure:(BOOL)secure {
    UITextField *field = [[UITextField alloc] init];
    field.translatesAutoresizingMaskIntoConstraints = NO;
    field.backgroundColor = PSColorCard();
    field.textColor = PSColorText();
    field.tintColor = PSColorTint();
    field.font = [UIFont systemFontOfSize:16];
    field.layer.cornerRadius = 10.0;
    field.clipsToBounds = YES;
    field.keyboardAppearance = UIKeyboardAppearanceDark;
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.secureTextEntry = secure;
    field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:placeholder
        attributes:@{ NSForegroundColorAttributeName: PSColorDim() }];
    UIView *padding = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 1)];
    field.leftView = padding;
    field.leftViewMode = UITextFieldViewModeAlways;
    [field.heightAnchor constraintEqualToConstant:46].active = YES;
    return field;
}

- (void)buildLoginView {
    UIView *container = [[UIView alloc] init];
    container.translatesAutoresizingMaskIntoConstraints = NO;
    container.backgroundColor = PSColorBackground();
    [self.view addSubview:container];
    [NSLayoutConstraint activateConstraints:@[
        [container.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [container.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [container.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [container.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
    self.loginContainer = container;

    UIStackView *stack = [[UIStackView alloc] init];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 12.0;
    [container addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.centerXAnchor constraintEqualToAnchor:container.centerXAnchor],
        [stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:container.leadingAnchor constant:24],
        [stack.trailingAnchor constraintLessThanOrEqualToAnchor:container.trailingAnchor constant:-24],
        [stack.widthAnchor constraintLessThanOrEqualToConstant:440]
    ]];
    self.loginCenterY = [stack.centerYAnchor constraintEqualToAnchor:container.centerYAnchor];
    self.loginCenterY.active = YES;
    self.loginStack = stack;

    UILabel *title = [[UILabel alloc] init];
    title.text = @"mcmusic";
    title.textColor = PSColorText();
    title.font = [UIFont systemFontOfSize:36 weight:UIFontWeightBold];
    title.textAlignment = NSTextAlignmentCenter;
    [stack addArrangedSubview:title];

    UILabel *subtitle = [[UILabel alloc] init];
    subtitle.text = @"Your music, your server";
    subtitle.textColor = PSColorDim();
    subtitle.font = [UIFont systemFontOfSize:14];
    subtitle.textAlignment = NSTextAlignmentCenter;
    subtitle.numberOfLines = 0;
    [stack addArrangedSubview:subtitle];

    UILabel *status = [[UILabel alloc] init];
    status.text = @"Checking server\u2026";
    status.textColor = PSColorDim();
    status.font = [UIFont systemFontOfSize:12];
    status.textAlignment = NSTextAlignmentCenter;
    status.numberOfLines = 0;
    [stack addArrangedSubview:status];
    self.statusLabel = status;

    self.identifierField = [self fieldWithPlaceholder:@"Username or email" secure:NO];
    self.identifierField.returnKeyType = UIReturnKeyNext;
    self.identifierField.keyboardType = UIKeyboardTypeEmailAddress;
    self.identifierField.delegate = self;
    self.identifierField.text = [[MCMusicClient shared] account];
    [stack addArrangedSubview:self.identifierField];

    self.passwordField = [self fieldWithPlaceholder:@"Password" secure:YES];
    self.passwordField.returnKeyType = UIReturnKeyGo;
    self.passwordField.delegate = self;
    [stack addArrangedSubview:self.passwordField];

    UIButton *signIn = [UIButton buttonWithType:UIButtonTypeSystem];
    signIn.translatesAutoresizingMaskIntoConstraints = NO;
    signIn.backgroundColor = PSColorTint();
    [signIn setTitle:@"Sign In" forState:UIControlStateNormal];
    [signIn setTitleColor:[UIColor colorWithWhite:0.08 alpha:1.0] forState:UIControlStateNormal];
    signIn.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    signIn.layer.cornerRadius = 12.0;
    [signIn.heightAnchor constraintEqualToConstant:48].active = YES;
    [signIn addTarget:self action:@selector(signInTapped) forControlEvents:UIControlEventTouchUpInside];
    [stack addArrangedSubview:signIn];
    self.signInButton = signIn;

    UIButton *pair = [UIButton buttonWithType:UIButtonTypeSystem];
    pair.translatesAutoresizingMaskIntoConstraints = NO;
    pair.backgroundColor = PSColorCard();
    [pair setTitle:@"Pair with a code" forState:UIControlStateNormal];
    [pair setTitleColor:PSColorTint() forState:UIControlStateNormal];
    pair.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    pair.layer.cornerRadius = 12.0;
    [pair.heightAnchor constraintEqualToConstant:44].active = YES;
    [pair addTarget:self action:@selector(pairTapped) forControlEvents:UIControlEventTouchUpInside];
    [stack addArrangedSubview:pair];
    self.pairButton = pair;

    UIButton *rotur = [UIButton buttonWithType:UIButtonTypeSystem];
    [rotur setTitle:@"Sign in with Rotur" forState:UIControlStateNormal];
    [rotur setTitleColor:PSColorTint() forState:UIControlStateNormal];
    rotur.titleLabel.font = [UIFont systemFontOfSize:14];
    [rotur addTarget:self action:@selector(roturTapped) forControlEvents:UIControlEventTouchUpInside];
    [stack addArrangedSubview:rotur];
    self.roturButton = rotur;

    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
    spinner.hidesWhenStopped = YES;
    [stack addArrangedSubview:spinner];
    self.spinner = spinner;

    UILabel *error = [[UILabel alloc] init];
    error.textColor = [UIColor colorWithRed:1.0 green:0.36 blue:0.32 alpha:1.0];
    error.font = [UIFont systemFontOfSize:13];
    error.numberOfLines = 0;
    error.textAlignment = NSTextAlignmentCenter;
    error.hidden = YES;
    [stack addArrangedSubview:error];
    self.errorLabel = error;

    UIButton *settings = [UIButton buttonWithType:UIButtonTypeSystem];
    [settings setTitle:@"Server settings" forState:UIControlStateNormal];
    [settings setTitleColor:PSColorTint() forState:UIControlStateNormal];
    settings.titleLabel.font = [UIFont systemFontOfSize:13];
    [settings addTarget:self action:@selector(openServerSettings) forControlEvents:UIControlEventTouchUpInside];
    [stack addArrangedSubview:settings];

    UILabel *note = [[UILabel alloc] init];
    note.text = @"Your password is sent only to your mcmusic server. Pairing and Rotur tokens stay in the iOS Keychain.";
    note.textColor = PSColorDim();
    note.font = [UIFont systemFontOfSize:11];
    note.textAlignment = NSTextAlignmentCenter;
    note.numberOfLines = 0;
    [stack addArrangedSubview:note];

    [self updateServerStatus];
}

- (void)buildPlayerButton {
    self.playerButton = [[UIBarButtonItem alloc] initWithTitle:@"Player" style:UIBarButtonItemStylePlain target:self action:@selector(showNowPlaying)];
    self.playerButton.enabled = [[MCPlayer shared] hasTrack];
    self.navigationItem.rightBarButtonItem = self.playerButton;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Browse"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(openBrowse)];
}

- (void)openBrowse {
    if (![[MCMusicClient shared] isLoggedIn]) {
        [self presentAlertWithTitle:@"mcmusic" message:@"Sign in to browse albums, artists, playlists and likes."];
        return;
    }
    MCBrowseViewController *browse = [[MCBrowseViewController alloc] init];
    [self.navigationController pushViewController:browse animated:YES];
}

- (void)updateServerStatus {
    NSString *base = [[MCMusicClient shared] baseURLString];
    self.statusLabel.text = [base stringByAppendingString:@" \u00b7 checking\u2026"];
    __weak MusicViewController *weakSelf = self;
    [[MCMusicClient shared] pingWithCompletion:^(BOOL ok, NSDictionary *info) {
        if (!weakSelf) {
            return;
        }
        UIColor *color = ok
            ? [UIColor colorWithRed:0.35 green:0.85 blue:0.45 alpha:1.0]
            : [UIColor colorWithRed:1.0 green:0.36 blue:0.32 alpha:1.0];
        NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:[base stringByAppendingString:@" \u00b7 "]
            attributes:@{ NSForegroundColorAttributeName: PSColorDim() }];
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:(ok ? @"online" : @"unreachable")
            attributes:@{ NSForegroundColorAttributeName: color }]];
        weakSelf.statusLabel.attributedText = text;
    }];
}

- (void)updateForAuthState {
    BOOL loggedIn = [[MCMusicClient shared] isLoggedIn];
    self.loginContainer.hidden = loggedIn;
    self.tableView.hidden = !loggedIn;
    self.playerButton.enabled = [[MCPlayer shared] hasTrack];
    if (loggedIn) {
        if (self.tracks.count == 0 && !self.loading) {
            [self reloadTracksWithQuery:self.searchBar.text ?: @""];
        }
    } else {
        self.tracks = @[];
        [self.tableView reloadData];
        NSString *account = [[MCMusicClient shared] account];
        if (account.length) {
            self.identifierField.text = account;
        }
        [self updateServerStatus];
    }
    [self updateEmptyState];
}

- (void)showLoginError:(NSString *)message {
    self.errorLabel.text = message;
    self.errorLabel.hidden = message.length == 0;
}

- (void)setLoggingIn:(BOOL)loggingIn {
    self.signInButton.enabled = !loggingIn;
    self.pairButton.enabled = !loggingIn;
    self.roturButton.enabled = !loggingIn;
    self.identifierField.enabled = !loggingIn;
    self.passwordField.enabled = !loggingIn;
    if (loggingIn) {
        self.errorLabel.hidden = YES;
        [self.spinner startAnimating];
    } else {
        [self.spinner stopAnimating];
    }
}

- (void)signInTapped {
    NSString *identifier = [self.identifierField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *password = self.passwordField.text ?: @"";
    if (identifier.length == 0 || password.length == 0) {
        [self showLoginError:@"Enter your username and password."];
        return;
    }
    [self.view endEditing:YES];
    [self setLoggingIn:YES];
    __weak MusicViewController *weakSelf = self;
    [[MCMusicClient shared] loginWithIdentifier:identifier password:password completion:^(NSError *error) {
        [weakSelf setLoggingIn:NO];
        if (error) {
            [weakSelf showLoginError:error.localizedDescription];
            return;
        }
        weakSelf.passwordField.text = @"";
        [weakSelf showLoginError:nil];
        [weakSelf updateForAuthState];
        [weakSelf reloadTracksWithQuery:weakSelf.searchBar.text ?: @""];
    }];
}

- (void)pairTapped {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Pair with a code"
        message:@"Enter the 8-character code from a signed-in mcmusic device (More → Pair a device)."
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"ABCD-EFGH";
        field.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.keyboardType = UIKeyboardTypeASCIICapable;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak MusicViewController *weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"Pair" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [weakSelf signInWithPairingCode:alert.textFields.firstObject.text ?: @""];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)signInWithPairingCode:(NSString *)code {
    if (code.length == 0) {
        [self showLoginError:@"Enter the pairing code from your other device."];
        return;
    }
    [self.view endEditing:YES];
    [self setLoggingIn:YES];
    __weak MusicViewController *weakSelf = self;
    [[MCMusicClient shared] loginWithPairingCode:code completion:^(NSError *error) {
        [weakSelf setLoggingIn:NO];
        if (error) {
            [weakSelf showLoginError:error.localizedDescription];
            return;
        }
        [weakSelf showLoginError:nil];
        [weakSelf updateForAuthState];
        [weakSelf reloadTracksWithQuery:weakSelf.searchBar.text ?: @""];
    }];
}

- (void)roturTapped {
    NSURL *url = [[MCMusicClient shared] roturSignInURL];
    if (!url) {
        [self showLoginError:@"Set the mcmusic server URL first."];
        return;
    }
    __weak MusicViewController *weakSelf = self;
    [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:^(BOOL success) {
        if (!success) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf showLoginError:@"Could not open the Rotur sign-in page."];
            });
        }
    }];
}

- (void)openServerSettings {
    self.tabBarController.selectedIndex = 3;
}

- (void)refreshPulled {
    [self reloadTracksWithQuery:self.searchBar.text ?: @""];
}

- (void)reloadTracksWithQuery:(NSString *)query {
    if (![[MCMusicClient shared] isLoggedIn]) {
        [self updateForAuthState];
        return;
    }
    [self.tracksTask cancel];
    self.requestGeneration += 1;
    NSInteger generation = self.requestGeneration;
    self.loading = YES;
    __weak MusicViewController *weakSelf = self;
    self.tracksTask = [[MCMusicClient shared] fetchTracksWithQuery:query completion:^(NSArray<MCTrack *> *tracks, NSError *error) {
        MusicViewController *strongSelf = weakSelf;
        if (!strongSelf || generation != strongSelf.requestGeneration) {
            return;
        }
        strongSelf.loading = NO;
        [strongSelf.refreshControl endRefreshing];
        if (error) {
            if (error.code == 401) {
                [strongSelf showLoginError:@"Session expired. Sign in again."];
                [[MCMusicClient shared] clearSession];
            } else {
                [strongSelf presentAlertWithTitle:@"mcmusic" message:error.localizedDescription];
            }
            return;
        }
        strongSelf.tracks = tracks ?: @[];
        [strongSelf.tableView reloadData];
        [strongSelf updateEmptyState];
    }];
}

- (void)updateEmptyState {
    BOOL empty = self.tracks.count == 0 && !self.tableView.hidden;
    self.emptyLabel.hidden = !empty;
    if (empty) {
        self.emptyLabel.text = self.searchBar.text.length ? @"No matching tracks" : @"Your library is empty";
    }
}

- (void)presentAlertWithTitle:(NSString *)title message:(NSString *)message {
    if (self.presentedViewController) {
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showNowPlaying {
    if (![[MCPlayer shared] hasTrack] || self.presentedViewController) {
        return;
    }
    NowPlayingViewController *player = [[NowPlayingViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:player];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    nav.navigationBar.barStyle = UIBarStyleBlack;
    nav.navigationBar.translucent = NO;
    nav.navigationBar.barTintColor = PSColorBackground();
    nav.navigationBar.tintColor = PSColorTint();
    nav.navigationBar.titleTextAttributes = @{ NSForegroundColorAttributeName: PSColorText() };
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)handleAuthChange:(NSNotification *)notification {
    [self showLoginError:nil];
    [self updateForAuthState];
}

- (void)handleBaseChange:(NSNotification *)notification {
    [self updateServerStatus];
    if ([[MCMusicClient shared] isLoggedIn]) {
        [self reloadTracksWithQuery:self.searchBar.text ?: @""];
    }
}

- (void)handlePlayerChange:(NSNotification *)notification {
    self.playerButton.enabled = [[MCPlayer shared] hasTrack];
    NSArray *visible = self.tableView.indexPathsForVisibleRows;
    if (visible.count) {
        [self.tableView reloadRowsAtIndexPaths:visible withRowAnimation:UITableViewRowAnimationNone];
    }
}

- (void)handlePlayerFailure:(NSNotification *)notification {
    if (self.presentedViewController) {
        return;
    }
    NSError *error = notification.userInfo[@"error"];
    [self presentAlertWithTitle:@"Playback error" message:error.localizedDescription ?: @"Could not play this track."];
}

- (void)keyboardWillChange:(NSNotification *)notification {
    if (self.loginContainer.hidden) {
        return;
    }
    CGRect end = [notification.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGRect keyboard = [self.view convertRect:end fromView:nil];
    CGFloat overlap = MAX(0, CGRectGetMaxY(self.view.bounds) - CGRectGetMinY(keyboard));
    self.loginCenterY.constant = -overlap / 2.0;
    NSTimeInterval duration = [notification.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    [UIView animateWithDuration:duration animations:^{
        [self.view layoutIfNeeded];
    }];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.tracks.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    MCTrackCell *cell = [tableView dequeueReusableCellWithIdentifier:@"TrackCell" forIndexPath:indexPath];
    MCTrack *track = self.tracks[indexPath.row];
    MCTrack *current = [[MCPlayer shared] currentTrack];
    [cell configureWithTrack:track current:(current && current.trackID == track.trackID)];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    MCTrack *track = self.tracks[indexPath.row];
    [[MCPlayer shared] playTrack:track inQueue:self.tracks];
    [self showNowPlaying];
}

- (void)searchBarTextDidBeginEditing:(UISearchBar *)searchBar {
    searchBar.showsCancelButton = YES;
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(performSearch) object:nil];
    [self performSelector:@selector(performSearch) withObject:nil afterDelay:0.35];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    searchBar.showsCancelButton = NO;
    [searchBar resignFirstResponder];
    [self performSearch];
}

- (void)searchBarCancelButtonClicked:(UISearchBar *)searchBar {
    searchBar.text = @"";
    searchBar.showsCancelButton = NO;
    [searchBar resignFirstResponder];
    [self reloadTracksWithQuery:@""];
}

- (void)performSearch {
    [self reloadTracksWithQuery:self.searchBar.text ?: @""];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    if (textField == self.identifierField) {
        [self.passwordField becomeFirstResponder];
    } else {
        [self signInTapped];
    }
    return YES;
}

@end
