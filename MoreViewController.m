#import "MoreViewController.h"
#import "Theme.h"
#import "MCMusicClient.h"
#import "MCAdminViewController.h"
#import "PadPointer.h"
#import "PSBluetoothLink.h"
#import "PSBluetoothViewController.h"
#import "PSEpub.h"

@interface MoreViewController ()

@end

@implementation MoreViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"More";
    self.tableView.backgroundColor = PSColorBackground();
    self.tableView.separatorColor = PSColorSeparator();
    self.tableView.indicatorStyle = UIScrollViewIndicatorStyleWhite;
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(profileChanged)
                                                 name:MCMusicProfileDidChangeNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)profileChanged {
    [self.tableView reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    UINavigationBar *bar = self.navigationController.navigationBar;
    bar.barStyle = UIBarStyleBlack;
    bar.translucent = NO;
    bar.barTintColor = PSColorBackground();
    bar.tintColor = PSColorTint();
    bar.titleTextAttributes = @{ NSForegroundColorAttributeName: PSColorText() };
    if ([self.tabBarController.tabBar respondsToSelector:@selector(setUnselectedItemTintColor:)]) {
        self.tabBarController.tabBar.unselectedItemTintColor = PSColorDim();
    }
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 4;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) {
        return @"Account";
    }
    if (section == 1) {
        return @"Servers";
    }
    if (section == 2) {
        return @"About";
    }
    return @"Diagnostics";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) {
        return @"The mcmusic device token is stored in the iOS Keychain. Administrator accounts also get the server console.";
    }
    if (section == 1) {
        return @"mcmusic streams from your self-hosted server. Set the PadStation server to the laptop running padctl; the Draw tab streams pen/touch there. Bluetooth is the fallback link when no network is available (padctl bt on).";
    }
    if (section == 2) {
        return @"PadStation 1.13 native build: UIKit, AVPlayer, SafariServices, on-device EPUB parsing with offline books, a calibrated pen surface that can appear as a real pen/touch/mouse device, Rotur/pairing sign-in, playlist editing, and an mcmusic admin console. No WebView shell.";
    }
    return @"Runs the bundled sample EPUB through the same on-device parser the reader uses. No server or network is involved.";
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    BOOL loggedIn = [[MCMusicClient shared] isLoggedIn];
    if (section == 0) {
        if (!loggedIn) return 2;
        return [[MCMusicClient shared] isAdmin] ? 4 : 3;
    }
    if (section == 1) {
        return 5;
    }
    if (section == 2) {
        return 4;
    }
    return 1;
}

- (NSString *)padStationURL {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *url = [defaults stringForKey:PadPointerServerURLKey];
    if (url.length == 0) {
        url = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"PadStationURL"];
    }
    if (url.length == 0) {
        url = @"http://192.168.1.155:8765/";
    }
    while ([url hasSuffix:@"/"]) {
        url = [url substringToIndex:url.length - 1];
    }
    return url;
}

- (UITableViewCell *)styledCellInTable:(UITableView *)tableView {
    static NSString *identifier = @"MoreCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:identifier];
    }
    cell.backgroundColor = PSColorCard();
    cell.textLabel.textColor = PSColorText();
    cell.detailTextLabel.textColor = PSColorDim();
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UIView *selected = [[UIView alloc] init];
    selected.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.06];
    cell.selectedBackgroundView = selected;
    return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [self styledCellInTable:tableView];
    BOOL loggedIn = [[MCMusicClient shared] isLoggedIn];
    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"mcmusic account";
            if (loggedIn) {
                MCUser *user = [MCMusicClient shared].currentUser;
                NSString *name = user.username.length ? user.username : [[MCMusicClient shared] account];
                cell.detailTextLabel.text = user.isAdmin ? [name stringByAppendingString:@" · admin"] : name;
            } else {
                cell.detailTextLabel.text = @"Not signed in";
            }
        } else if (indexPath.row == 1) {
            cell.textLabel.text = loggedIn ? @"Sign Out" : @"Sign In";
            cell.textLabel.textColor = loggedIn
                ? [UIColor colorWithRed:1.0 green:0.36 blue:0.32 alpha:1.0]
                : PSColorTint();
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        } else if (loggedIn && indexPath.row == 2) {
            cell.textLabel.text = @"Pair a device";
            cell.textLabel.textColor = PSColorTint();
            cell.detailTextLabel.text = @"One-time code";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        } else {
            cell.textLabel.text = @"Server admin";
            cell.textLabel.textColor = PSColorTint();
            cell.detailTextLabel.text = @"Stats, users, invites, requests";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        }
    } else if (indexPath.section == 1) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"mcmusic server";
            cell.detailTextLabel.text = [[MCMusicClient shared] baseURLString];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"Check mcmusic";
            cell.detailTextLabel.text = @"ping";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"PadStation server";
            cell.detailTextLabel.text = [self padStationURL];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        } else if (indexPath.row == 3) {
            cell.textLabel.text = @"Check PadStation";
            cell.detailTextLabel.text = @"ping";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        } else {
            cell.textLabel.text = @"Bluetooth";
            cell.textLabel.textColor = PSColorTint();
            PSBluetoothLink *link = [PSBluetoothLink shared];
            cell.detailTextLabel.text = link.isConnected ? @"Connected" : @"Not connected";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        }
    } else if (indexPath.section == 2) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"Version";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ (%@)",
                [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"],
                [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleVersion"]];
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"Interface";
            cell.detailTextLabel.text = @"Native UIKit";
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"Device";
            UIDevice *device = [UIDevice currentDevice];
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ %@", device.systemName, device.systemVersion];
        } else {
            cell.textLabel.text = @"Audio";
            cell.detailTextLabel.text = @"AVPlayer streaming";
        }
    } else {
        cell.textLabel.text = @"EPUB parser self-test";
        cell.textLabel.textColor = PSColorTint();
        cell.detailTextLabel.text = @"Bundled sample";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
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
    BOOL loggedIn = [[MCMusicClient shared] isLoggedIn];
    if (indexPath.section == 0 && indexPath.row == 1) {
        if (loggedIn) {
            [self confirmSignOut];
        } else {
            self.tabBarController.selectedIndex = 2;
        }
    } else if (indexPath.section == 0 && loggedIn && indexPath.row == 2) {
        [self pairDevice];
    } else if (indexPath.section == 0 && indexPath.row == 3 && loggedIn &&
               [[MCMusicClient shared] isAdmin]) {
        MCAdminViewController *admin = [[MCAdminViewController alloc] init];
        [self.navigationController pushViewController:admin animated:YES];
    } else if (indexPath.section == 3 && indexPath.row == 0) {
        [self runEPUBSelfTest];
    } else if (indexPath.section == 1) {
        if (indexPath.row == 0) {
            [self editBaseURL];
        } else if (indexPath.row == 1) {
            [self checkMCMusic];
        } else if (indexPath.row == 2) {
            [self editPadStationURL];
        } else if (indexPath.row == 3) {
            [self checkPadStation];
        } else if (indexPath.row == 4) {
            PSBluetoothViewController *bluetooth = [[PSBluetoothViewController alloc] init];
            [self.navigationController pushViewController:bluetooth animated:YES];
        }
    }
}

- (void)pairDevice {
    self.navigationItem.prompt = @"Creating a pairing code…";
    __weak MoreViewController *weakSelf = self;
    [[MCMusicClient shared] createPairingCodeWithCompletion:^(NSDictionary *result, NSError *error) {
        MoreViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.navigationItem.prompt = nil;
        if (error) {
            [strongSelf showAlertWithTitle:@"Pair a device" message:error.localizedDescription];
            return;
        }
        NSString *code = result[@"code"] ?: @"";
        if (code.length == 0) {
            [strongSelf showAlertWithTitle:@"Pair a device" message:@"The server did not return a pairing code."];
            return;
        }
        NSString *hint = result[@"hint"] ?: @"Enter this code in PadStation on the other device. It works once, for five minutes.";
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Pair a device"
                                                                       message:[NSString stringWithFormat:@"%@\n\n%@", code, hint]
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"Copy" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [UIPasteboard generalPasteboard].string = code;
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [strongSelf presentViewController:alert animated:YES completion:nil];
    }];
}

- (void)runEPUBSelfTest {
    self.navigationItem.prompt = @"Running EPUB self-test…";
    __weak MoreViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSError *error = nil;
        NSDictionary *result = PSRunEPUBSelfTest(&error);
        dispatch_async(dispatch_get_main_queue(), ^{
            MoreViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            strongSelf.navigationItem.prompt = nil;
            if (!result) {
                [strongSelf showAlertWithTitle:@"EPUB self-test failed"
                                      message:error.localizedDescription ?: @"The bundled sample did not parse."];
                return;
            }
            [strongSelf showAlertWithTitle:@"EPUB self-test passed"
                message:[NSString stringWithFormat:@"%@\n\n%lu chapters · %lu characters · %.1f ms\nBundled: %@",
                    result[@"title"] ?: @"PadStation Self-Test",
                    (unsigned long)[result[@"chapters"] unsignedIntegerValue],
                    (unsigned long)[result[@"characters"] unsignedIntegerValue],
                    [result[@"milliseconds"] doubleValue],
                    result[@"asset"] ?: @"PadStationSelfTest.epub"]];
        });
    });
}

- (void)confirmSignOut {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Sign out of mcmusic?"
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak MoreViewController *weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"Sign Out" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [[MCMusicClient shared] logoutWithCompletion:^{
            weakSelf.tabBarController.selectedIndex = 2;
        }];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)editPadStationURL {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"PadStation server"
                                                                   message:@"Base URL of the laptop running padctl"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = [self padStationURL];
        field.keyboardType = UIKeyboardTypeURL;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *value = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (value.length) {
            [[PadPointer shared] setServerURLString:value];
            [self.tableView reloadData];
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)editBaseURL {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"mcmusic server"
                                                                   message:@"Base URL of your server"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = [[MCMusicClient shared] baseURLString];
        field.keyboardType = UIKeyboardTypeURL;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *value = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (value.length) {
            [[MCMusicClient shared] setBaseURLString:value];
            [self.tableView reloadData];
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showAlertWithTitle:(NSString *)title message:(NSString *)message {
    if (self.presentedViewController) {
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)checkMCMusic {
    __weak MoreViewController *weakSelf = self;
    [[MCMusicClient shared] pingWithCompletion:^(BOOL ok, NSDictionary *info) {
        NSString *message = ok
            ? [NSString stringWithFormat:@"online (API %@)", info[@"api"] ?: @"?"]
            : @"unreachable";
        [weakSelf showAlertWithTitle:@"mcmusic" message:message];
    }];
}

- (void)checkPadStation {
    __weak MoreViewController *weakSelf = self;
    [[MCMusicClient shared] pingURLString:[self padStationURL] completion:^(BOOL ok, NSInteger status) {
        NSString *message = ok
            ? [NSString stringWithFormat:@"online (HTTP %ld)", (long)status]
            : @"unreachable";
        [weakSelf showAlertWithTitle:@"PadStation server" message:message];
    }];
}

@end
