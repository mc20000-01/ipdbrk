#import "PSBluetoothViewController.h"
#import "PSBluetoothLink.h"
#import "Theme.h"

@interface PSBluetoothViewController ()

@property (nonatomic, strong) UISwitch *drawSwitch;
@property (nonatomic, strong) UITextField *nameField;

@end

@implementation PSBluetoothViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Bluetooth";
    self.tableView.backgroundColor = PSColorBackground();
    self.tableView.separatorColor = PSColorSeparator();

    self.drawSwitch = [[UISwitch alloc] init];
    self.drawSwitch.onTintColor = PSColorTint();
    self.drawSwitch.on = [PSBluetoothLink shared].sendDrawOverBluetooth;
    [self.drawSwitch addTarget:self action:@selector(drawChanged)
              forControlEvents:UIControlEventValueChanged];

    // The laptop advertises its own name (usually the hostname), so let the user
    // say which one this iPad should pair with.
    self.nameField = [[UITextField alloc] initWithFrame:CGRectMake(0, 0, 210, 32)];
    self.nameField.text = [PSBluetoothLink shared].targetName;
    self.nameField.placeholder = @"PadStation";
    self.nameField.textAlignment = NSTextAlignmentRight;
    self.nameField.textColor = PSColorText();
    self.nameField.tintColor = PSColorTint();
    self.nameField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.nameField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.nameField.returnKeyType = UIReturnKeyDone;
    self.nameField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.nameField.delegate = self;
    [self.nameField addTarget:self action:@selector(nameChanged)
             forControlEvents:UIControlEventEditingDidEndOnExit];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(linkChanged:)
                                                 name:PSBluetoothLinkDidChangeNotification
                                               object:nil];
    PSBluetoothLink *link = [PSBluetoothLink shared];
    [link startScan];
    if (link.needsPermission) {
        UIAlertController *alert = [UIAlertController
            alertControllerWithTitle:@"Bluetooth access is off"
                             message:@"Enable PadStation under Settings > Privacy > Bluetooth, then come back here."
                      preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"Open Settings" style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction *action) {
            NSURL *url = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
            if (url) [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"Later" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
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
    [self.tableView reloadData];
    // Coming back from Settings or another app drops the BLE link; pick it up
    // again instead of leaving the screen stuck on "Not connected".
    PSBluetoothLink *link = [PSBluetoothLink shared];
    if (!link.isConnected && !link.isScanning) {
        [link startScan];
    }
}

- (void)linkChanged:(NSNotification *)notification {
    [self.tableView reloadData];
}

- (void)drawChanged {
    [PSBluetoothLink shared].sendDrawOverBluetooth = self.drawSwitch.on;
}

- (void)nameChanged {
    [PSBluetoothLink shared].targetName = self.nameField.text;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    [self nameChanged];
    return YES;
}

- (void)textFieldDidEndEditing:(UITextField *)textField {
    [self nameChanged];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 5;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case 0: return 3;
        case 1: return 1;
        case 2: return MAX(1, (NSInteger)[PSBluetoothLink shared].found.count);
        case 3: return 2;
        default: return 1;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case 0: return @"Link";
        case 1: return @"Laptop";
        case 2: return @"Found";
        case 3: return @"Setup";
        default: return @"Draw";
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 1) {
        return @"The name the laptop advertises (usually its hostname, e.g. archlinux). "
               @"Leave it as PadStation to connect to the first PadStation laptop in range, "
               @"or enter a name to pick one when several are nearby. A matching laptop "
               @"connects automatically; tap any name above to connect to it instead.";
    }
    if (section == 2) {
        return @"Keep scanning until a laptop matches; every PadStation in range is listed here.";
    }
    if (section == 4) {
        return @"Bluetooth LE is the fallback link: it carries control commands and coarse strokes, "
               @"but Wi-Fi or USB is faster for drawing. The laptop must run the PadStation Bluetooth "
               @"service (padctl bt on) and Bluetooth must be on.";
    }
    return nil;
}

- (UITableViewCell *)cellWithStyle:(UITableViewCellStyle)style {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:style reuseIdentifier:nil];
    cell.backgroundColor = PSColorCard();
    cell.textLabel.textColor = PSColorText();
    cell.detailTextLabel.textColor = PSColorDim();
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    PSBluetoothLink *link = [PSBluetoothLink shared];
    if (indexPath.section == 0) {
        UITableViewCell *cell = [self cellWithStyle:UITableViewCellStyleSubtitle];
        if (indexPath.row == 0) {
            cell.textLabel.text = @"Bluetooth";
            cell.detailTextLabel.text = link.supported
                ? (link.poweredOn ? @"On" : @"Off or not permitted")
                : @"Unsupported on this device";
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"Connection";
            cell.detailTextLabel.text = link.stateText;
            cell.detailTextLabel.numberOfLines = 2;
        } else {
            cell.textLabel.text = @"Last reply";
            NSString *message = link.lastMessage.length ? link.lastMessage : @"—";
            if (message.length > 160) {
                message = [[message substringToIndex:160] stringByAppendingString:@"…"];
            }
            cell.detailTextLabel.text = message;
            cell.detailTextLabel.numberOfLines = 3;
        }
        return cell;
    }
    if (indexPath.section == 1) {
        UITableViewCell *cell = [self cellWithStyle:UITableViewCellStyleDefault];
        cell.textLabel.text = @"Name";
        cell.accessoryView = self.nameField;
        return cell;
    }
    if (indexPath.section == 2) {
        UITableViewCell *cell = [self cellWithStyle:UITableViewCellStyleSubtitle];
        if (link.found.count == 0) {
            cell.textLabel.text = link.isScanning ? @"Scanning…" : @"No laptops found yet";
            cell.detailTextLabel.text = link.isScanning
                ? @"Names appear here as they advertise" : @"Tap Scan to look again";
            return cell;
        }
        NSDictionary *entry = link.found[indexPath.row];
        cell.textLabel.text = entry[@"name"];
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ dBm", entry[@"rssi"]];
        BOOL current = link.isConnected && [entry[@"name"] isEqualToString:link.deviceName];
        cell.detailTextLabel.textColor = current ? PSColorTint() : PSColorDim();
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessoryType = current ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    if (indexPath.section == 3) {
        UITableViewCell *cell = [self cellWithStyle:UITableViewCellStyleDefault];
        cell.textLabel.textColor = PSColorTint();
        if (indexPath.row == 0) {
            NSString *target = link.targetName.length ? link.targetName : @"the laptop";
            cell.textLabel.text = link.isConnected ? @"Reconnect"
                                                   : [NSString stringWithFormat:@"Scan for %@", target];
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else {
            cell.textLabel.text = @"Disconnect";
            cell.textLabel.textColor = link.isConnected ? PSColorTint() : PSColorDim();
            cell.selectionStyle = link.isConnected ? UITableViewCellSelectionStyleDefault
                                                   : UITableViewCellSelectionStyleNone;
        }
        return cell;
    }
    UITableViewCell *cell = [self cellWithStyle:UITableViewCellStyleSubtitle];
    cell.textLabel.text = @"Send Draw over Bluetooth";
    cell.detailTextLabel.text = @"Strokes go over BLE instead of Wi-Fi (slower, no network needed)";
    cell.accessoryView = self.drawSwitch;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    PSBluetoothLink *link = [PSBluetoothLink shared];
    if (indexPath.section == 2) {
        NSArray<NSDictionary *> *found = link.found;
        if (indexPath.row < (NSInteger)found.count) {
            [link connectToIdentifier:found[indexPath.row][@"id"]];
        }
        return;
    }
    if (indexPath.section != 3) {
        return;
    }
    if (indexPath.row == 0) {
        [link disconnect];
        [link startScan];
    } else if (link.isConnected) {
        [link disconnect];
    }
}

@end
