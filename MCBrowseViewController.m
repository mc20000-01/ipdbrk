#import "MCBrowseViewController.h"
#import "MCMusicClient.h"
#import "MCPlayer.h"
#import "NowPlayingViewController.h"
#import "Theme.h"

static NSString *MCBrowseString(id value) {
    return [value isKindOfClass:[NSString class]] ? value : @"";
}

static NSString *MCBrowseNumber(id value) {
    return [value isKindOfClass:[NSNumber class]] ? [value stringValue] : @"0";
}

@interface MCBrowseTrackCell : UITableViewCell
- (void)configureWithTrack:(MCTrack *)track;
@end

@implementation MCBrowseTrackCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = PSColorCard();
        self.textLabel.textColor = PSColorText();
        self.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        self.detailTextLabel.textColor = PSColorDim();
        self.detailTextLabel.font = [UIFont systemFontOfSize:12];
        UIView *selected = [[UIView alloc] init];
        selected.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.06];
        self.selectedBackgroundView = selected;
    }
    return self;
}

- (void)configureWithTrack:(MCTrack *)track {
    NSString *title = track.title;
    if (track.liked) title = [title stringByAppendingString:@"  \u2665"];
    if (track.explicit) title = [@"E  " stringByAppendingString:title];
    self.textLabel.text = title;
    self.detailTextLabel.text = track.album.length
        ? [NSString stringWithFormat:@"%@ \u2014 %@%@", track.artist, track.album,
           track.duration > 0 ? [NSString stringWithFormat:@" \u00b7 %@", [track durationText]] : @""]
        : [NSString stringWithFormat:@"%@%@", track.artist,
           track.duration > 0 ? [NSString stringWithFormat:@" \u00b7 %@", [track durationText]] : @""];
}

@end

typedef void (^MCBrowseLoader)(void (^completion)(NSArray<MCTrack *> *tracks, NSError *error));

@interface MCTrackListViewController : UITableViewController

@property (nonatomic, copy) NSString *listTitle;
@property (nonatomic, copy) MCBrowseLoader loader;
@property (nonatomic, copy) NSArray<MCTrack *> *tracks;
@property (nonatomic, strong) NSURLSessionDataTask *task;

- (instancetype)initWithTitle:(NSString *)title loader:(MCBrowseLoader)loader;

@end

@implementation MCTrackListViewController

- (instancetype)initWithTitle:(NSString *)title loader:(MCBrowseLoader)loader {
    if ((self = [super initWithStyle:UITableViewStylePlain])) {
        _listTitle = [title copy];
        _loader = [loader copy];
        _tracks = @[];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.listTitle;
    self.tableView.backgroundColor = PSColorBackground();
    self.tableView.separatorColor = PSColorSeparator();
    self.tableView.rowHeight = 62.0;
    self.tableView.indicatorStyle = UIScrollViewIndicatorStyleWhite;
    self.tableView.tableFooterView = [[UIView alloc] init];
    UIRefreshControl *refresh = [[UIRefreshControl alloc] init];
    refresh.tintColor = PSColorDim();
    [refresh addTarget:self action:@selector(loadTracks) forControlEvents:UIControlEventValueChanged];
    self.refreshControl = refresh;
    [self loadTracks];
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

- (void)loadTracks {
    [self.task cancel];
    self.navigationItem.prompt = @"Loading tracks…";
    if (!self.loader) {
        self.navigationItem.prompt = nil;
        return;
    }
    __weak MCTrackListViewController *weakSelf = self;
    self.loader(^(NSArray<MCTrack *> *tracks, NSError *error) {
        MCTrackListViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf.refreshControl endRefreshing];
        strongSelf.navigationItem.prompt = nil;
        if (error) {
            [strongSelf showError:error];
            return;
        }
        strongSelf.tracks = tracks ?: @[];
        [strongSelf.tableView reloadData];
        if (strongSelf.tracks.count == 0) {
            [strongSelf showError:[NSError errorWithDomain:@"MCMusic" code:0
                                                 userInfo:@{NSLocalizedDescriptionKey: @"No tracks in this list."}]];
        }
    });
}

- (void)showError:(NSError *)error {
    if (self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"mcmusic"
                                                                   message:error.localizedDescription
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.tracks.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"BrowseListTrack";
    MCBrowseTrackCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[MCBrowseTrackCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
    }
    [cell configureWithTrack:self.tracks[indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [[MCPlayer shared] playTrack:self.tracks[indexPath.row] inQueue:self.tracks];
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

- (void)addTrackToPlaylist:(MCTrack *)track {
    self.navigationItem.prompt = @"Loading playlists…";
    __weak MCTrackListViewController *weakSelf = self;
    [[MCMusicClient shared] fetchPlaylistsWithCompletion:^(NSArray<NSDictionary *> *rows, NSError *error) {
        MCTrackListViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.navigationItem.prompt = nil;
        if (error) {
            [strongSelf showError:error];
            return;
        }
        NSMutableArray<NSDictionary *> *editable = [NSMutableArray array];
        for (NSDictionary *row in rows) {
            if (![row isKindOfClass:[NSDictionary class]]) continue;
            if ([row[@"pinned"] boolValue]) continue;
            [editable addObject:row];
        }
        if (editable.count == 0) {
            [strongSelf showError:[NSError errorWithDomain:@"MCMusic" code:0
                userInfo:@{NSLocalizedDescriptionKey: @"Create a playlist first in Browse → Playlists."}]];
            return;
        }
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:
            [NSString stringWithFormat:@"Add \"%@\" to…", track.title]
            message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        for (NSDictionary *row in editable) {
            NSString *name = MCBrowseString(row[@"name"]);
            NSInteger playlistID = [row[@"id"] integerValue];
            if (name.length == 0 || playlistID == 0) continue;
            [sheet addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                [[MCMusicClient shared] addTrackID:track.trackID toPlaylistID:playlistID completion:^(NSError *addError) {
                    if (addError) {
                        [strongSelf showError:addError];
                        return;
                    }
                    strongSelf.navigationItem.prompt = [NSString stringWithFormat:@"Added to %@", name];
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        if (strongSelf.navigationItem.prompt.length) strongSelf.navigationItem.prompt = nil;
                    });
                }];
            }]];
        }
        [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        sheet.popoverPresentationController.sourceView = strongSelf.view;
        sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(strongSelf.view.bounds),
                                                                     CGRectGetMidY(strongSelf.view.bounds), 1, 1);
        sheet.popoverPresentationController.permittedArrowDirections = 0;
        [strongSelf presentViewController:sheet animated:YES completion:nil];
    }];
}

- (NSArray<UITableViewRowAction *> *)tableView:(UITableView *)tableView
                  editActionsForRowAtIndexPath:(NSIndexPath *)indexPath {
    MCTrack *track = self.tracks[indexPath.row];
    __weak MCTrackListViewController *weakSelf = self;
    UITableViewRowAction *like = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal
                                                                    title:(track.liked ? @"Unlike" : @"Like")
                                                                  handler:^(UITableViewRowAction *action, NSIndexPath *path) {
        [[MCMusicClient shared] toggleLikeForTrackID:track.trackID completion:^(BOOL liked, NSError *error) {
            MCTrackListViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            if (error) {
                [strongSelf showError:error];
                return;
            }
            track.liked = liked;
            [strongSelf.tableView reloadRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationNone];
        }];
    }];
    UITableViewRowAction *add = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal
                                                                   title:@"Add"
                                                                 handler:^(UITableViewRowAction *action, NSIndexPath *path) {
        [weakSelf addTrackToPlaylist:track];
    }];
    add.backgroundColor = PSColorTint();
    return @[like, add];
}

@end

@interface MCBrowseViewController () <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UISegmentedControl *segments;
@property (nonatomic, copy) NSArray<NSDictionary *> *items;
@property (nonatomic, copy) NSArray<MCTrack *> *likedTracks;
@property (nonatomic, strong) NSURLSessionDataTask *task;
@property (nonatomic, strong) UIRefreshControl *refreshControl;
@property (nonatomic, strong) UIBarButtonItem *createButton;
@property (nonatomic) NSInteger mode;

@end

@implementation MCBrowseViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Browse";
    self.view.backgroundColor = PSColorBackground();
    self.items = @[];
    self.likedTracks = @[];

    UITableView *table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    table.translatesAutoresizingMaskIntoConstraints = NO;
    table.dataSource = self;
    table.delegate = self;
    table.backgroundColor = PSColorBackground();
    table.separatorColor = PSColorSeparator();
    table.rowHeight = 62.0;
    table.indicatorStyle = UIScrollViewIndicatorStyleWhite;
    table.tableFooterView = [[UIView alloc] init];
    [self.view addSubview:table];
    [NSLayoutConstraint activateConstraints:@[
        [table.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
    self.tableView = table;

    UIRefreshControl *refresh = [[UIRefreshControl alloc] init];
    refresh.tintColor = PSColorDim();
    [refresh addTarget:self action:@selector(loadCurrent) forControlEvents:UIControlEventValueChanged];
    self.refreshControl = refresh;
    [table addSubview:refresh];

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 48)];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    UISegmentedControl *segments = [[UISegmentedControl alloc] initWithItems:@[@"Albums", @"Artists", @"Playlists", @"Likes"]];
    segments.frame = CGRectMake(12, 7, header.bounds.size.width - 24, 34);
    segments.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    segments.tintColor = PSColorTint();
    segments.selectedSegmentIndex = 0;
    [segments addTarget:self action:@selector(segmentChanged) forControlEvents:UIControlEventValueChanged];
    [header addSubview:segments];
    table.tableHeaderView = header;
    self.segments = segments;

    self.createButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd
                                                                      target:self
                                                                      action:@selector(createPlaylistTapped)];
    [self updateCreateButton];
    [self loadCurrent];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    UINavigationBar *bar = self.navigationController.navigationBar;
    bar.barStyle = UIBarStyleBlack;
    bar.translucent = NO;
    bar.barTintColor = PSColorBackground();
    bar.tintColor = PSColorTint();
    bar.titleTextAttributes = @{ NSForegroundColorAttributeName: PSColorText() };
    if (![[MCMusicClient shared] isLoggedIn]) {
        [self.navigationController popViewControllerAnimated:YES];
    }
    [self updateCreateButton];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIView *header = self.tableView.tableHeaderView;
    if (header && fabs(header.frame.size.width - self.tableView.bounds.size.width) > 1.0) {
        CGRect frame = header.frame;
        frame.size.width = self.tableView.bounds.size.width;
        header.frame = frame;
        self.segments.frame = CGRectMake(12, 7, frame.size.width - 24, 34);
        self.tableView.tableHeaderView = header;
    }
}

- (void)segmentChanged {
    self.mode = self.segments.selectedSegmentIndex;
    [self updateCreateButton];
    [self loadCurrent];
}

- (void)updateCreateButton {
    self.navigationItem.rightBarButtonItem = (self.mode == 2) ? self.createButton : nil;
}

- (void)createPlaylistTapped {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"New playlist"
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"Playlist name";
        field.autocapitalizationType = UITextAutocapitalizationTypeSentences;
        field.autocorrectionType = UITextAutocorrectionTypeDefault;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak MCBrowseViewController *weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"Create" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *name = alert.textFields.firstObject.text ?: @"";
        [weakSelf createPlaylistNamed:name];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)createPlaylistNamed:(NSString *)name {
    self.navigationItem.prompt = @"Creating playlist…";
    __weak MCBrowseViewController *weakSelf = self;
    [[MCMusicClient shared] createPlaylistNamed:name completion:^(NSDictionary *playlist, NSError *error) {
        MCBrowseViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.navigationItem.prompt = nil;
        if (error) {
            [strongSelf showError:error];
            return;
        }
        strongSelf.mode = 2;
        strongSelf.segments.selectedSegmentIndex = 2;
        [strongSelf updateCreateButton];
        [strongSelf loadCurrent];
    }];
}

- (void)renamePlaylistRow:(NSDictionary *)row atPath:(NSIndexPath *)path {
    NSInteger playlistID = [row[@"id"] integerValue];
    NSString *current = MCBrowseString(row[@"name"]);
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Rename playlist"
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = current;
        field.placeholder = @"Playlist name";
        field.autocapitalizationType = UITextAutocapitalizationTypeSentences;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak MCBrowseViewController *weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *name = alert.textFields.firstObject.text ?: @"";
        [[MCMusicClient shared] renamePlaylistID:playlistID name:name completion:^(NSError *error) {
            MCBrowseViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            if (error) {
                [strongSelf showError:error];
                return;
            }
            [strongSelf loadCurrent];
        }];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)deletePlaylistRow:(NSDictionary *)row atPath:(NSIndexPath *)path {
    NSInteger playlistID = [row[@"id"] integerValue];
    NSString *name = MCBrowseString(row[@"name"]);
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:
        [NSString stringWithFormat:@"Delete \"%@\"?", name]
        message:@"This removes the playlist; the tracks stay in the library."
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak MCBrowseViewController *weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [[MCMusicClient shared] deletePlaylistID:playlistID completion:^(NSError *error) {
            MCBrowseViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            if (error) {
                [strongSelf showError:error];
                return;
            }
            [strongSelf loadCurrent];
        }];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)addLikedTrackToPlaylist:(MCTrack *)track {
    self.navigationItem.prompt = @"Loading playlists…";
    __weak MCBrowseViewController *weakSelf = self;
    [[MCMusicClient shared] fetchPlaylistsWithCompletion:^(NSArray<NSDictionary *> *rows, NSError *error) {
        MCBrowseViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.navigationItem.prompt = nil;
        if (error) {
            [strongSelf showError:error];
            return;
        }
        NSMutableArray<NSDictionary *> *editable = [NSMutableArray array];
        for (NSDictionary *row in rows) {
            if (![row isKindOfClass:[NSDictionary class]]) continue;
            if ([row[@"pinned"] boolValue]) continue;
            [editable addObject:row];
        }
        if (editable.count == 0) {
            [strongSelf showError:[NSError errorWithDomain:@"MCMusic" code:0
                userInfo:@{NSLocalizedDescriptionKey: @"Create a playlist first with the + button."}]];
            return;
        }
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:
            [NSString stringWithFormat:@"Add \"%@\" to…", track.title]
            message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        for (NSDictionary *row in editable) {
            NSString *name = MCBrowseString(row[@"name"]);
            NSInteger playlistID = [row[@"id"] integerValue];
            if (name.length == 0 || playlistID == 0) continue;
            [sheet addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                [[MCMusicClient shared] addTrackID:track.trackID toPlaylistID:playlistID completion:^(NSError *addError) {
                    if (addError) {
                        [strongSelf showError:addError];
                        return;
                    }
                    strongSelf.navigationItem.prompt = [NSString stringWithFormat:@"Added to %@", name];
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        if (strongSelf.navigationItem.prompt.length) strongSelf.navigationItem.prompt = nil;
                    });
                }];
            }]];
        }
        [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        sheet.popoverPresentationController.sourceView = strongSelf.view;
        sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(strongSelf.view.bounds),
                                                                     CGRectGetMidY(strongSelf.view.bounds), 1, 1);
        sheet.popoverPresentationController.permittedArrowDirections = 0;
        [strongSelf presentViewController:sheet animated:YES completion:nil];
    }];
}

- (void)loadCurrent {
    [self.task cancel];
    self.navigationItem.prompt = @"Loading browse…";
    __weak MCBrowseViewController *weakSelf = self;
    MCMusicClient *client = [MCMusicClient shared];
    if (self.mode == 3) {
        self.task = [client fetchLikedTracksWithCompletion:^(NSArray<MCTrack *> *tracks, NSError *error) {
            MCBrowseViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            [strongSelf finishWithTracks:tracks error:error];
        }];
    } else if (self.mode == 2) {
        self.task = [client fetchPlaylistsWithCompletion:^(NSArray<NSDictionary *> *rows, NSError *error) {
            MCBrowseViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            [strongSelf finishWithItems:rows error:error];
        }];
    } else if (self.mode == 1) {
        self.task = [client fetchArtistsWithCompletion:^(NSArray<NSDictionary *> *rows, NSError *error) {
            MCBrowseViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            [strongSelf finishWithItems:rows error:error];
        }];
    } else {
        self.task = [client fetchAlbumsWithCompletion:^(NSArray<NSDictionary *> *rows, NSError *error) {
            MCBrowseViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            [strongSelf finishWithItems:rows error:error];
        }];
    }
}

- (void)finishWithItems:(NSArray<NSDictionary *> *)items error:(NSError *)error {
    [self.refreshControl endRefreshing];
    self.navigationItem.prompt = nil;
    if (error) {
        [self showError:error];
        return;
    }
    self.items = items ?: @[];
    [self.tableView reloadData];
}

- (void)finishWithTracks:(NSArray<MCTrack *> *)tracks error:(NSError *)error {
    [self.refreshControl endRefreshing];
    self.navigationItem.prompt = nil;
    if (error) {
        [self showError:error];
        return;
    }
    self.likedTracks = tracks ?: @[];
    [self.tableView reloadData];
}

- (void)showError:(NSError *)error {
    if (self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"mcmusic"
                                                                   message:error.localizedDescription
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.mode == 3 ? self.likedTracks.count : self.items.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"BrowseCell";
    if (self.mode == 3) {
        MCBrowseTrackCell *cell = [tableView dequeueReusableCellWithIdentifier:@"BrowseTrack"];
        if (!cell) {
            cell = [[MCBrowseTrackCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"BrowseTrack"];
        }
        [cell configureWithTrack:self.likedTracks[indexPath.row]];
        return cell;
    }
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
        cell.backgroundColor = PSColorCard();
        cell.textLabel.textColor = PSColorText();
        cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        cell.detailTextLabel.textColor = PSColorDim();
        cell.detailTextLabel.font = [UIFont systemFontOfSize:12];
        UIView *selected = [[UIView alloc] init];
        selected.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.06];
        cell.selectedBackgroundView = selected;
    }
    NSDictionary *row = self.items[indexPath.row];
    if (self.mode == 0) {
        cell.textLabel.text = MCBrowseString(row[@"album"]);
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ \u00b7 %@ tracks",
                                     MCBrowseString(row[@"artist"]), MCBrowseNumber(row[@"n"])];
    } else if (self.mode == 1) {
        cell.textLabel.text = MCBrowseString(row[@"artist"]);
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ tracks \u00b7 %@ albums",
                                     MCBrowseNumber(row[@"n"]), MCBrowseNumber(row[@"albums"])];
    } else {
        NSString *name = MCBrowseString(row[@"name"]);
        if ([row[@"pinned"] boolValue]) name = [name stringByAppendingString:@"  \u00b7 automatic"];
        cell.textLabel.text = name;
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ tracks", MCBrowseNumber(row[@"n"])];
    }
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.mode == 3) {
        [[MCPlayer shared] playTrack:self.likedTracks[indexPath.row] inQueue:self.likedTracks];
        [self showNowPlaying];
        return;
    }
    NSDictionary *row = self.items[indexPath.row];
    MCMusicClient *client = [MCMusicClient shared];
    if (self.mode == 0) {
        NSString *album = MCBrowseString(row[@"album"]);
        MCTrackListViewController *list = [[MCTrackListViewController alloc] initWithTitle:album
            loader:^(void (^completion)(NSArray<MCTrack *> *, NSError *)) {
                [client fetchAlbumNamed:album completion:completion];
            }];
        [self.navigationController pushViewController:list animated:YES];
    } else if (self.mode == 1) {
        NSString *artist = MCBrowseString(row[@"artist"]);
        MCTrackListViewController *list = [[MCTrackListViewController alloc] initWithTitle:artist
            loader:^(void (^completion)(NSArray<MCTrack *> *, NSError *)) {
                [client fetchArtistNamed:artist completion:completion];
            }];
        [self.navigationController pushViewController:list animated:YES];
    } else {
        NSInteger playlistID = [row[@"id"] integerValue];
        NSString *name = MCBrowseString(row[@"name"]);
        MCTrackListViewController *list = [[MCTrackListViewController alloc] initWithTitle:name
            loader:^(void (^completion)(NSArray<MCTrack *> *, NSError *)) {
                [client fetchPlaylistID:playlistID completion:completion];
            }];
        [self.navigationController pushViewController:list animated:YES];
    }
}

- (void)showNowPlaying {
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

- (NSArray<UITableViewRowAction *> *)tableView:(UITableView *)tableView
                  editActionsForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.mode == 2) {
        NSDictionary *row = self.items[indexPath.row];
        if ([row[@"pinned"] boolValue]) return @[];
        __weak MCBrowseViewController *weakSelf = self;
        UITableViewRowAction *rename = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal
                                                                          title:@"Rename"
                                                                        handler:^(UITableViewRowAction *action, NSIndexPath *path) {
            [weakSelf renamePlaylistRow:row atPath:path];
        }];
        UITableViewRowAction *remove = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleDestructive
                                                                           title:@"Delete"
                                                                         handler:^(UITableViewRowAction *action, NSIndexPath *path) {
            [weakSelf deletePlaylistRow:row atPath:path];
        }];
        return @[remove, rename];
    }
    if (self.mode != 3) return @[];
    MCTrack *track = self.likedTracks[indexPath.row];
    __weak MCBrowseViewController *weakSelf = self;
    UITableViewRowAction *unlike = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal
                                                                      title:@"Unlike"
                                                                    handler:^(UITableViewRowAction *action, NSIndexPath *path) {
        [[MCMusicClient shared] toggleLikeForTrackID:track.trackID completion:^(BOOL liked, NSError *error) {
            MCBrowseViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            if (error) {
                [strongSelf showError:error];
                return;
            }
            [strongSelf loadCurrent];
        }];
    }];
    UITableViewRowAction *add = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal
                                                                   title:@"Add"
                                                                 handler:^(UITableViewRowAction *action, NSIndexPath *path) {
        [weakSelf addLikedTrackToPlaylist:track];
    }];
    add.backgroundColor = PSColorTint();
    return @[unlike, add];
}

@end
