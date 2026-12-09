#import "MCAdminViewController.h"
#import "MCMusicClient.h"
#import "Theme.h"

static NSString *MCAdminString(id value) {
    return [value isKindOfClass:[NSString class]] ? value : @"";
}

static NSString *MCAdminNumber(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value stringValue];
    return [value isKindOfClass:[NSString class]] ? value : @"0";
}

static NSString *MCAdminBytes(id value) {
    return [NSByteCountFormatter stringFromByteCount:[value longLongValue]
                                          countStyle:NSByteCountFormatterCountStyleFile];
}

static NSString *MCAdminUptime(id value) {
    double seconds = [value doubleValue];
    if (seconds < 60) return [NSString stringWithFormat:@"%.0fs", seconds];
    if (seconds < 3600) return [NSString stringWithFormat:@"%.0fm", seconds / 60.0];
    if (seconds < 86400) return [NSString stringWithFormat:@"%.1fh", seconds / 3600.0];
    return [NSString stringWithFormat:@"%.1fd", seconds / 86400.0];
}

static NSString *MCAdminDate(id value) {
    double stamp = [value doubleValue];
    if (stamp <= 0) return @"never";
    static NSDateFormatter *formatter = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formatter = [[NSDateFormatter alloc] init];
        formatter.dateFormat = @"MMM d, HH:mm";
    });
    return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:stamp]];
}

static NSString *MCAdminTruncated(NSString *value, NSUInteger length) {
    if (value.length <= length) return value;
    return [[value substringToIndex:length - 1] stringByAppendingString:@"…"];
}

@interface MCAdminLogViewController : UIViewController
- (instancetype)initWithLog:(NSString *)log title:(NSString *)title;
@end

@implementation MCAdminLogViewController {
    NSString *_log;
    NSString *_logTitle;
}

- (instancetype)initWithLog:(NSString *)log title:(NSString *)title {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _log = [log copy] ?: @"";
        _logTitle = [title copy] ?: @"Request log";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = _logTitle;
    self.view.backgroundColor = PSColorBackground();
    UITextView *text = [[UITextView alloc] init];
    text.translatesAutoresizingMaskIntoConstraints = NO;
    text.editable = NO;
    text.selectable = YES;
    text.backgroundColor = PSColorBackground();
    text.textColor = PSColorText();
    text.font = [UIFont fontWithName:@"Menlo" size:11] ?: [UIFont systemFontOfSize:11];
    text.textContainerInset = UIEdgeInsetsMake(16, 14, 20, 14);
    text.text = _log.length ? _log : @"No log output yet.";
    [self.view addSubview:text];
    [NSLayoutConstraint activateConstraints:@[
        [text.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [text.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [text.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [text.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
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

@end

@interface MCAdminViewController ()

@property (nonatomic, strong) NSDictionary *stats;
@property (nonatomic, strong) NSDictionary *metrics;
@property (nonatomic, strong) NSDictionary *enrich;
@property (nonatomic, strong) NSDictionary *lyrics;
@property (nonatomic, copy) NSArray<NSDictionary *> *users;
@property (nonatomic, copy) NSArray<NSDictionary *> *invites;
@property (nonatomic, copy) NSArray<NSDictionary *> *requests;
@property (nonatomic, copy) NSArray<NSDictionary *> *devices;
@property (nonatomic, copy) NSArray<NSDictionary *> *rooms;
@property (nonatomic) NSUInteger pendingLoads;
@property (nonatomic, strong) NSError *firstError;
@property (nonatomic) BOOL loadedOnce;
@property (nonatomic) BOOL handledAccessError;

@end

@implementation MCAdminViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Server Admin";
    self.tableView.backgroundColor = PSColorBackground();
    self.tableView.separatorColor = PSColorSeparator();
    self.tableView.indicatorStyle = UIScrollViewIndicatorStyleWhite;
    self.tableView.tableFooterView = [[UIView alloc] init];

    UIRefreshControl *refresh = [[UIRefreshControl alloc] init];
    refresh.tintColor = PSColorDim();
    [refresh addTarget:self action:@selector(loadAll) forControlEvents:UIControlEventValueChanged];
    self.refreshControl = refresh;

    UIBarButtonItem *reload = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                                                                           target:self action:@selector(loadAll)];
    UIBarButtonItem *invite = [[UIBarButtonItem alloc] initWithTitle:@"New Invite"
                                                                style:UIBarButtonItemStylePlain
                                                               target:self
                                                               action:@selector(createInviteTapped)];
    self.navigationItem.rightBarButtonItems = @[reload, invite];

    [self loadAll];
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

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (![[MCMusicClient shared] isAdmin] && !self.handledAccessError) {
        self.handledAccessError = YES;
        [self showAlertWithTitle:@"Admin access required"
                         message:@"This account is not a server administrator."];
        [self.navigationController popViewControllerAnimated:YES];
    }
}

- (void)loadAll {
    if (![[MCMusicClient shared] isLoggedIn]) {
        [self showAlertWithTitle:@"Not signed in" message:@"Sign in to mcmusic first."];
        [self.navigationController popViewControllerAnimated:YES];
        return;
    }
    self.pendingLoads = 9;
    self.firstError = nil;
    self.handledAccessError = NO;
    self.navigationItem.prompt = @"Loading admin data…";

    __weak MCAdminViewController *weakSelf = self;
    [[MCMusicClient shared] fetchAdminStatsWithCompletion:^(NSDictionary *stats, NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (stats) strongSelf.stats = stats;
        [strongSelf finishLoadWithError:error];
    }];
    [[MCMusicClient shared] fetchAdminMetricsWithCompletion:^(NSDictionary *metrics, NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (metrics) strongSelf.metrics = metrics;
        [strongSelf finishLoadWithError:error];
    }];
    [[MCMusicClient shared] fetchAdminUsersWithCompletion:^(NSArray<NSDictionary *> *users, NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (users) strongSelf.users = users;
        [strongSelf finishLoadWithError:error];
    }];
    [[MCMusicClient shared] fetchAdminInviteCodesWithCompletion:^(NSArray<NSDictionary *> *codes, NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (codes) strongSelf.invites = codes;
        [strongSelf finishLoadWithError:error];
    }];
    [[MCMusicClient shared] fetchAdminRequestsWithCompletion:^(NSArray<NSDictionary *> *requests, NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (requests) strongSelf.requests = requests;
        [strongSelf finishLoadWithError:error];
    }];
    [[MCMusicClient shared] fetchAdminDevicesWithCompletion:^(NSArray<NSDictionary *> *devices, NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (devices) strongSelf.devices = devices;
        [strongSelf finishLoadWithError:error];
    }];
    [[MCMusicClient shared] fetchAdminRoomsWithCompletion:^(NSArray<NSDictionary *> *rooms, NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (rooms) strongSelf.rooms = rooms;
        [strongSelf finishLoadWithError:error];
    }];
    [[MCMusicClient shared] fetchAdminEnrichWithCompletion:^(NSDictionary *status, NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (status) strongSelf.enrich = status;
        [strongSelf finishLoadWithError:error];
    }];
    [[MCMusicClient shared] fetchAdminLyricsWithCompletion:^(NSDictionary *status, NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (status) strongSelf.lyrics = status;
        [strongSelf finishLoadWithError:error];
    }];
}

- (void)finishLoadWithError:(NSError *)error {
    if (error && !self.firstError) self.firstError = error;
    if (self.pendingLoads > 0) self.pendingLoads--;
    if (self.pendingLoads > 0) return;

    [self.refreshControl endRefreshing];
    self.navigationItem.prompt = nil;
    [self.tableView reloadData];

    if (self.firstError && (self.firstError.code == 401 || self.firstError.code == 403)) {
        if (!self.handledAccessError) {
            self.handledAccessError = YES;
            [self showAlertWithTitle:@"Admin access required"
                             message:self.firstError.localizedDescription];
            [self.navigationController popViewControllerAnimated:YES];
        }
        return;
    }
    if (self.firstError && !self.loadedOnce) {
        [self showAlertWithTitle:@"Admin data" message:self.firstError.localizedDescription];
    }
    self.loadedOnce = YES;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 8;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case 0: return @"Server";
        case 1: return @"Maintenance";
        case 2: return @"Listening";
        case 3: return @"Users";
        case 4: return @"Invite Codes";
        case 5: return @"Download Requests";
        case 6: return @"Devices";
        case 7: return @"Rooms";
        default: return nil;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 3) return @"Tap an account to promote or demote it. Swipe to delete; the server protects the last admin and operator-protected accounts.";
    if (section == 4) return @"Invite codes are minted by the server. Tap a code to copy it.";
    if (section == 5) return @"Swipe a request to cancel, retry or delete it. Tap to tail its downloader log.";
    return nil;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case 0: return 6;
        case 1: return 4;
        case 2: return 3;
        case 3: return self.users.count;
        case 4: return self.invites.count;
        case 5: return MIN(self.requests.count, (NSUInteger)50);
        case 6: return MIN(self.devices.count, (NSUInteger)30);
        case 7: return self.rooms.count;
        default: return 0;
    }
}

- (UITableViewCell *)cellInTable:(UITableView *)tableView {
    static NSString *identifier = @"AdminCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
    }
    cell.backgroundColor = PSColorCard();
    cell.textLabel.textColor = PSColorText();
    cell.textLabel.font = [UIFont systemFontOfSize:15];
    cell.detailTextLabel.textColor = PSColorDim();
    cell.detailTextLabel.font = [UIFont systemFontOfSize:12];
    cell.detailTextLabel.numberOfLines = 2;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UIView *selected = [[UIView alloc] init];
    selected.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.06];
    cell.selectedBackgroundView = selected;
    return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [self cellInTable:tableView];
    NSDictionary *stats = self.stats ?: @{};

    if (indexPath.section == 0) {
        NSDictionary *requests = [stats[@"requests"] isKindOfClass:[NSDictionary class]] ? stats[@"requests"] : @{};
        NSInteger people = [stats[@"users"] integerValue];
        NSInteger admins = [stats[@"admins"] integerValue];
        NSInteger tracks = [stats[@"tracks"] integerValue];
        NSInteger albums = [stats[@"albums"] integerValue];
        NSInteger playlists = [stats[@"playlists"] integerValue];
        NSInteger plays = [stats[@"plays"] integerValue];
        NSInteger done = [requests[@"done"] integerValue];
        NSInteger failed = [requests[@"failed"] integerValue];
        NSInteger queued = [stats[@"queue"] integerValue];

        if (indexPath.row == 0) {
            cell.textLabel.text = @"Accounts";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld users · %ld admins", (long)people, (long)admins];
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"Library";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld tracks · %ld albums", (long)tracks, (long)albums];
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"Playlists & plays";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld playlists · %ld plays", (long)playlists, (long)plays];
        } else if (indexPath.row == 3) {
            cell.textLabel.text = @"Requests";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld queued · %ld done · %ld failed", (long)queued, (long)done, (long)failed];
        } else if (indexPath.row == 4) {
            cell.textLabel.text = @"Storage";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ music · %@ free",
                                         MCAdminBytes(stats[@"music_bytes"]), MCAdminBytes(stats[@"disk_free"])];
        } else {
            cell.textLabel.text = @"Server";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ uptime · %ld rooms · pid %@",
                                         MCAdminUptime(stats[@"uptime"]),
                                         (long)[stats[@"rooms"] integerValue],
                                         MCAdminNumber(stats[@"pid"])];
        }
    } else if (indexPath.section == 1) {
        cell.textLabel.textColor = PSColorTint();
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        if (indexPath.row == 0) {
            cell.textLabel.text = @"Rescan library";
            cell.detailTextLabel.text = @"Rebuild the track index now";
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"Metadata enrichment";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ / %@ linked · %@ fetched",
                                         MCAdminNumber(self.enrich[@"linked"]),
                                         MCAdminNumber(self.enrich[@"total"]),
                                         MCAdminNumber(self.enrich[@"fetched"])];
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"Lyrics backfill";
            BOOL running = [self.lyrics[@"running"] boolValue];
            cell.detailTextLabel.text = running
                ? [NSString stringWithFormat:@"running · %@ / %@ done",
                   MCAdminNumber(self.lyrics[@"done"]), MCAdminNumber(self.lyrics[@"total"])]
                : [NSString stringWithFormat:@"%@ done · %@ failed",
                   MCAdminNumber(self.lyrics[@"done"]), MCAdminNumber(self.lyrics[@"failed"])];
        } else {
            cell.textLabel.text = @"Refresh admin data";
            cell.detailTextLabel.text = @"Pull all sections again";
        }
    } else if (indexPath.section == 2) {
        NSArray *top = [self.metrics[@"top_tracks"] isKindOfClass:[NSArray class]] ? self.metrics[@"top_tracks"] : @[];
        if (indexPath.row == 0) {
            cell.textLabel.text = @"Listening events";
            cell.detailTextLabel.text = MCAdminNumber(self.metrics[@"events"]);
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"Completion rate";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f%%",
                                         [self.metrics[@"completion_rate"] doubleValue] * 100.0];
        } else {
            cell.textLabel.text = @"Top track";
            NSDictionary *track = top.count ? top.firstObject : nil;
            cell.detailTextLabel.text = track
                ? [NSString stringWithFormat:@"%@ — %@ · %@ events",
                   MCAdminString(track[@"title"]), MCAdminString(track[@"artist"]), MCAdminNumber(track[@"events"])]
                : @"No listening data yet";
        }
    } else if (indexPath.section == 3) {
        NSDictionary *user = self.users[indexPath.row];
        cell.textLabel.text = MCAdminString(user[@"username"]);
        NSString *role = [user[@"is_admin"] boolValue] ? @"admin" : @"listener";
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@ plays · %@ likes · %@ playlists · %@ requests",
                                     role, MCAdminNumber(user[@"plays"]), MCAdminNumber(user[@"likes"]),
                                     MCAdminNumber(user[@"playlists"]), MCAdminNumber(user[@"requests"])];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (indexPath.section == 4) {
        NSDictionary *invite = self.invites[indexPath.row];
        cell.textLabel.text = MCAdminString(invite[@"code"]);
        NSString *state = [invite[@"expired"] boolValue] ? @"expired"
            : ([invite[@"exhausted"] boolValue] ? @"used up"
               : ([invite[@"active"] boolValue] ? @"active" : @"revoked"));
        NSMutableString *detail = [NSMutableString stringWithFormat:@"%@ / %@ uses · %@",
                                   MCAdminNumber(invite[@"uses"]), MCAdminNumber(invite[@"max_uses"]), state];
        NSString *note = MCAdminString(invite[@"note"]);
        NSString *forUser = MCAdminString(invite[@"for_user"]);
        if (note.length) [detail appendFormat:@" · %@", note];
        if (forUser.length) [detail appendFormat:@" · for %@", forUser];
        cell.detailTextLabel.text = detail;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (indexPath.section == 5) {
        NSDictionary *request = self.requests[indexPath.row];
        NSString *status = MCAdminString(request[@"status"]);
        cell.textLabel.text = [NSString stringWithFormat:@"#%@ %@", MCAdminNumber(request[@"id"]), status];
        NSString *url = MCAdminTruncated(MCAdminString(request[@"url"]), 90);
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@%@",
                                     MCAdminString(request[@"username"]), url,
                                     [request[@"running"] boolValue] ? @" · running" : @""];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (indexPath.section == 6) {
        NSDictionary *device = self.devices[indexPath.row];
        cell.textLabel.text = [NSString stringWithFormat:@"%@ · %@",
                               MCAdminString(device[@"username"]), MCAdminString(device[@"name"])];
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · last seen %@",
                                     MCAdminString(device[@"device_hash"]),
                                     MCAdminDate(device[@"last_seen"])];
    } else {
        NSDictionary *room = self.rooms[indexPath.row];
        cell.textLabel.text = [NSString stringWithFormat:@"%@ · %@",
                               MCAdminString(room[@"code"]), MCAdminString(room[@"host"])];
        NSDictionary *track = [room[@"track"] isKindOfClass:[NSDictionary class]] ? room[@"track"] : nil;
        cell.detailTextLabel.text = track
            ? [NSString stringWithFormat:@"%@ — %@%@", MCAdminString(track[@"title"]),
               MCAdminString(track[@"artist"]), [room[@"playing"] boolValue] ? @" · playing" : @" · paused"]
            : @"No track selected";
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    if ([view isKindOfClass:[UITableViewHeaderFooterView class]]) {
        UITableViewHeaderFooterView *header = (UITableViewHeaderFooterView *)view;
        header.textLabel.textColor = PSColorDim();
        header.textLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    }
}

- (void)tableView:(UITableView *)tableView willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
    if ([view isKindOfClass:[UITableViewHeaderFooterView class]]) {
        UITableViewHeaderFooterView *footer = (UITableViewHeaderFooterView *)view;
        footer.textLabel.textColor = PSColorDim();
        footer.textLabel.font = [UIFont systemFontOfSize:11];
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 1) {
        if (indexPath.row == 0) {
            [self confirmAction:@"Rescan library?" message:@"The server will walk the music folder and update the database."
                    destructive:NO handler:^{ [self scanLibrary]; }];
        } else if (indexPath.row == 1) {
            [self enrichOptions];
        } else if (indexPath.row == 2) {
            [self confirmAction:@"Start lyrics backfill?" message:@"Fetch missing lyrics for up to 500 tracks."
                    destructive:NO handler:^{ [self startLyrics]; }];
        } else {
            [self loadAll];
        }
    } else if (indexPath.section == 3) {
        [self toggleAdminForUser:self.users[indexPath.row]];
    } else if (indexPath.section == 4) {
        NSDictionary *invite = self.invites[indexPath.row];
        NSString *code = MCAdminString(invite[@"code"]);
        [[UIPasteboard generalPasteboard] setString:code];
        [self showAlertWithTitle:@"Invite code copied" message:code];
    } else if (indexPath.section == 5) {
        [self openRequestLog:self.requests[indexPath.row]];
    }
}

- (NSArray<UITableViewRowAction *> *)tableView:(UITableView *)tableView
                  editActionsForRowAtIndexPath:(NSIndexPath *)indexPath {
    __weak MCAdminViewController *weakSelf = self;
    if (indexPath.section == 3) {
        NSDictionary *user = self.users[indexPath.row];
        if ([MCMusicClient shared].currentUser.userID == [user[@"id"] integerValue]) {
            return @[];
        }
        UITableViewRowAction *delete = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleDestructive
                                                                          title:@"Delete"
                                                                        handler:^(UITableViewRowAction *action, NSIndexPath *path) {
            [weakSelf confirmAction:@"Delete account?" message:@"This removes the account and its content."
                        destructive:YES handler:^{ [weakSelf deleteUser:user]; }];
        }];
        return @[delete];
    }
    if (indexPath.section == 4) {
        NSDictionary *invite = self.invites[indexPath.row];
        if (![invite[@"active"] boolValue]) return @[];
        UITableViewRowAction *revoke = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleDestructive
                                                                          title:@"Revoke"
                                                                        handler:^(UITableViewRowAction *action, NSIndexPath *path) {
            [weakSelf confirmAction:@"Revoke invite?" message:MCAdminString(invite[@"code"])
                        destructive:YES handler:^{ [weakSelf revokeInvite:invite]; }];
        }];
        return @[revoke];
    }
    if (indexPath.section == 5) {
        NSDictionary *request = self.requests[indexPath.row];
        NSString *status = MCAdminString(request[@"status"]);
        BOOL running = [request[@"running"] boolValue];
        NSMutableArray *actions = [NSMutableArray array];
        if (!running) {
            [actions addObject:[UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleDestructive
                                                                  title:@"Delete"
                                                                handler:^(UITableViewRowAction *action, NSIndexPath *path) {
                [weakSelf confirmAction:@"Delete request?" message:@"Remove this request and its log."
                            destructive:YES handler:^{ [weakSelf deleteRequest:request]; }];
            }]];
        }
        if (!running && ![status isEqualToString:@"running"]) {
            [actions addObject:[UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal
                                                                  title:@"Retry"
                                                                handler:^(UITableViewRowAction *action, NSIndexPath *path) {
                [weakSelf retryRequest:request];
            }]];
        }
        if (running || [status isEqualToString:@"approved"] || [status isEqualToString:@"pending"]) {
            [actions addObject:[UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleDestructive
                                                                  title:@"Cancel"
                                                                handler:^(UITableViewRowAction *action, NSIndexPath *path) {
                [weakSelf confirmAction:@"Cancel request?" message:@"Stop this download."
                            destructive:YES handler:^{ [weakSelf cancelRequest:request]; }];
            }]];
        }
        return actions;
    }
    if (indexPath.section == 7) {
        NSDictionary *room = self.rooms[indexPath.row];
        UITableViewRowAction *close = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleDestructive
                                                                         title:@"Close"
                                                                       handler:^(UITableViewRowAction *action, NSIndexPath *path) {
            [weakSelf confirmAction:@"Close listen-along room?" message:MCAdminString(room[@"code"])
                        destructive:YES handler:^{ [weakSelf closeRoom:room]; }];
        }];
        return @[close];
    }
    return @[];
}

- (void)confirmAction:(NSString *)title message:(NSString *)message
          destructive:(BOOL)destructive handler:(void (^)(void))handler {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:(destructive ? @"Confirm" : @"Continue")
                                              style:(destructive ? UIAlertActionStyleDestructive : UIAlertActionStyleDefault)
                                            handler:^(UIAlertAction *action) {
        if (handler) handler();
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showAlertWithTitle:(NSString *)title message:(NSString *)message {
    if (self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showError:(NSError *)error {
    [self showAlertWithTitle:@"Admin action failed" message:error.localizedDescription];
}

- (void)scanLibrary {
    self.navigationItem.prompt = @"Scanning library…";
    __weak MCAdminViewController *weakSelf = self;
    [[MCMusicClient shared] scanLibraryWithCompletion:^(NSDictionary *result, NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.navigationItem.prompt = nil;
        if (error) {
            [strongSelf showError:error];
            return;
        }
        [strongSelf showAlertWithTitle:@"Library scanned"
                               message:[NSString stringWithFormat:@"%@ tracks · %@ albums",
                                        MCAdminNumber(result[@"tracks"]), MCAdminNumber(result[@"albums"])]];
        [strongSelf loadAll];
    }];
}

- (void)enrichOptions {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Metadata enrichment"
                                                                   message:@"Queue missing YouTube metadata, or clear the checked flags and requeue everything."
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak MCAdminViewController *weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"Start missing" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [weakSelf startEnrichForce:NO];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Force requeue all" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [weakSelf startEnrichForce:YES];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect = self.view.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)startEnrichForce:(BOOL)force {
    self.navigationItem.prompt = @"Starting enrichment…";
    __weak MCAdminViewController *weakSelf = self;
    [[MCMusicClient shared] startEnrichForce:force completion:^(NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.navigationItem.prompt = nil;
        if (error) {
            [strongSelf showError:error];
        } else {
            [strongSelf showAlertWithTitle:@"Enrichment queued" message:@"The server will enrich tracks in the background."];
            [strongSelf loadAll];
        }
    }];
}

- (void)startLyrics {
    self.navigationItem.prompt = @"Starting lyrics backfill…";
    __weak MCAdminViewController *weakSelf = self;
    [[MCMusicClient shared] startLyricsWithCompletion:^(NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.navigationItem.prompt = nil;
        if (error) {
            [strongSelf showError:error];
        } else {
            [strongSelf showAlertWithTitle:@"Lyrics backfill started" message:@"Missing lyrics are being fetched in the background."];
            [strongSelf loadAll];
        }
    }];
}

- (void)toggleAdminForUser:(NSDictionary *)user {
    NSInteger userID = [user[@"id"] integerValue];
    BOOL isAdmin = [user[@"is_admin"] boolValue];
    NSString *name = MCAdminString(user[@"username"]);
    [self confirmAction:(isAdmin ? @"Remove admin role?" : @"Make administrator?")
                message:[NSString stringWithFormat:@"Account: %@", name]
            destructive:isAdmin handler:^{
        self.navigationItem.prompt = @"Updating account…";
        __weak MCAdminViewController *weakSelf = self;
        [[MCMusicClient shared] setAdmin:!isAdmin forUserID:userID completion:^(NSError *error) {
            MCAdminViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            strongSelf.navigationItem.prompt = nil;
            if (error) {
                [strongSelf showError:error];
            } else {
                [strongSelf loadAll];
            }
        }];
    }];
}

- (void)deleteUser:(NSDictionary *)user {
    self.navigationItem.prompt = @"Deleting account…";
    __weak MCAdminViewController *weakSelf = self;
    [[MCMusicClient shared] deleteUserID:[user[@"id"] integerValue] completion:^(NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.navigationItem.prompt = nil;
        if (error) [strongSelf showError:error];
        else [strongSelf loadAll];
    }];
}

- (void)createInviteTapped {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"New invite code"
                                                                   message:@"Uses, optional expiry in hours, note and optional username."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"Uses (1-100)";
        field.text = @"1";
        field.keyboardType = UIKeyboardTypeNumberPad;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"Expires in hours (0 = never)";
        field.text = @"0";
        field.keyboardType = UIKeyboardTypeDecimalPad;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"Note (optional)";
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"For username (optional)";
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak MCAdminViewController *weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"Create" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSInteger uses = MAX(1, MIN(100, [alert.textFields[0].text integerValue]));
        double hours = MAX(0.0, MIN(24.0 * 365.0, [alert.textFields[1].text doubleValue]));
        NSString *note = alert.textFields[2].text ?: @"";
        NSString *forUser = alert.textFields[3].text ?: @"";
        [weakSelf createInviteWithUses:uses hours:hours note:note forUser:forUser];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)createInviteWithUses:(NSInteger)uses hours:(double)hours note:(NSString *)note forUser:(NSString *)forUser {
    self.navigationItem.prompt = @"Creating invite…";
    __weak MCAdminViewController *weakSelf = self;
    [[MCMusicClient shared] createInviteCodeWithUses:uses hours:hours note:note forUser:forUser
                                          completion:^(NSDictionary *created, NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.navigationItem.prompt = nil;
        if (error) {
            [strongSelf showError:error];
            return;
        }
        NSString *code = MCAdminString(created[@"code"]);
        [[UIPasteboard generalPasteboard] setString:code];
        [strongSelf showAlertWithTitle:@"Invite code created" message:code];
        [strongSelf loadAll];
    }];
}

- (void)revokeInvite:(NSDictionary *)invite {
    self.navigationItem.prompt = @"Revoking invite…";
    __weak MCAdminViewController *weakSelf = self;
    [[MCMusicClient shared] revokeInviteCodeID:[invite[@"id"] integerValue] completion:^(NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.navigationItem.prompt = nil;
        if (error) [strongSelf showError:error];
        else [strongSelf loadAll];
    }];
}

- (void)openRequestLog:(NSDictionary *)request {
    NSInteger requestID = [request[@"id"] integerValue];
    self.navigationItem.prompt = @"Loading log…";
    __weak MCAdminViewController *weakSelf = self;
    [[MCMusicClient shared] fetchAdminRequestLogID:requestID completion:^(NSString *log, NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.navigationItem.prompt = nil;
        if (error) {
            [strongSelf showError:error];
            return;
        }
        MCAdminLogViewController *viewer = [[MCAdminLogViewController alloc] initWithLog:log
                                                                                  title:[NSString stringWithFormat:@"Request #%ld", (long)requestID]];
        [strongSelf.navigationController pushViewController:viewer animated:YES];
    }];
}

- (void)cancelRequest:(NSDictionary *)request {
    self.navigationItem.prompt = @"Cancelling request…";
    __weak MCAdminViewController *weakSelf = self;
    [[MCMusicClient shared] cancelAdminRequestID:[request[@"id"] integerValue] completion:^(NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.navigationItem.prompt = nil;
        if (error) [strongSelf showError:error];
        else [strongSelf loadAll];
    }];
}

- (void)retryRequest:(NSDictionary *)request {
    self.navigationItem.prompt = @"Requeueing request…";
    __weak MCAdminViewController *weakSelf = self;
    [[MCMusicClient shared] retryAdminRequestID:[request[@"id"] integerValue] completion:^(NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.navigationItem.prompt = nil;
        if (error) [strongSelf showError:error];
        else [strongSelf loadAll];
    }];
}

- (void)deleteRequest:(NSDictionary *)request {
    self.navigationItem.prompt = @"Deleting request…";
    __weak MCAdminViewController *weakSelf = self;
    [[MCMusicClient shared] deleteAdminRequestID:[request[@"id"] integerValue] completion:^(NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.navigationItem.prompt = nil;
        if (error) [strongSelf showError:error];
        else [strongSelf loadAll];
    }];
}

- (void)closeRoom:(NSDictionary *)room {
    self.navigationItem.prompt = @"Closing room…";
    __weak MCAdminViewController *weakSelf = self;
    [[MCMusicClient shared] closeAdminRoomCode:MCAdminString(room[@"code"]) completion:^(NSError *error) {
        MCAdminViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.navigationItem.prompt = nil;
        if (error) [strongSelf showError:error];
        else [strongSelf loadAll];
    }];
}

@end
