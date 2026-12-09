#import "PSBluetoothLink.h"
#import <CoreBluetooth/CoreBluetooth.h>
#import <UIKit/UIKit.h>
#import <math.h>

#define PSBTLog(fmt, ...) NSLog(@"[btlink] " fmt, ##__VA_ARGS__)

NSString *const PSBluetoothLinkDidChangeNotification = @"PSBluetoothLinkDidChangeNotification";

static NSString *const PSServiceUUID = @"6F1D0001-6A9C-4A0E-9D1A-6C0B4D2E8F01";
static NSString *const PSControlUUID = @"6F1D0002-6A9C-4A0E-9D1A-6C0B4D2E8F01";
static NSString *const PSPointerUUID = @"6F1D0003-6A9C-4A0E-9D1A-6C0B4D2E8F01";
static NSString *const PSBluetoothDrawKey = @"PadStationBluetoothDraw";
static NSString *const PSBluetoothTargetKey = @"PadStationBluetoothTargetName";
static NSString *const PSDefaultTargetName = @"PadStation";

// One event is 8 bytes: type, tool, pressure, flags, x (u16 LE), y (u16 LE).
static const NSUInteger PSEventSize = 8;
static const NSUInteger PSMaxWrite = 180;

@interface PSBluetoothLink () <CBCentralManagerDelegate, CBPeripheralDelegate>

@property (nonatomic, strong) CBCentralManager *central;
@property (nonatomic, strong) CBPeripheral *peripheral;
@property (nonatomic, strong) CBCharacteristic *control;
@property (nonatomic, strong) CBCharacteristic *pointer;
@property (nonatomic, readwrite) BOOL poweredOn;
@property (nonatomic, readwrite) BOOL scanning;
@property (nonatomic, readwrite) BOOL connected;
@property (nonatomic, copy, readwrite) NSString *deviceName;
@property (nonatomic, copy, readwrite) NSString *asyncState;
@property (nonatomic, copy, readwrite) NSString *lastMessage;
@property (nonatomic, copy, readwrite) NSArray<NSDictionary *> *found;
@property (nonatomic, strong) NSMutableDictionary<NSString *, CBPeripheral *> *seenPeripherals;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *seenEntries;
@property (nonatomic) BOOL wantedScan;
@property (nonatomic, strong) NSDate *connectedAt;
// Bumped whenever a retry loop must stop (connected, scan stopped, name changed).
@property (nonatomic) NSUInteger rescanGeneration;
// Bumped for every connect attempt so an old timeout can never cancel a newer one
// (CoreBluetooth reuses the same CBPeripheral object for the same laptop).
@property (nonatomic) NSUInteger connectAttempt;

@end

@implementation PSBluetoothLink

+ (instancetype)shared {
    static PSBluetoothLink *link = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        link = [[PSBluetoothLink alloc] init];
    });
    return link;
}

- (instancetype)init {
    if ((self = [super init])) {
        _deviceName = @"";
        _found = @[];
        _seenPeripherals = [NSMutableDictionary dictionary];
        _seenEntries = [NSMutableDictionary dictionary];
        _asyncState = @"Bluetooth has not been used yet";
        _sendDrawOverBluetooth = [[NSUserDefaults standardUserDefaults] boolForKey:PSBluetoothDrawKey];
        // Empty means "any PadStation": the advertised name is the laptop's
        // hostname, so a literal default would never match a fresh install.
        NSString *savedTarget = [[NSUserDefaults standardUserDefaults] stringForKey:PSBluetoothTargetKey];
        _targetName = savedTarget.length ? [savedTarget copy] : @"";
        // Backgrounding the app suspends CoreBluetooth and iOS drops the link;
        // reconnect on return when Bluetooth is the chosen draw transport.
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(appBecameActive)
                                                     name:UIApplicationDidBecomeActiveNotification
                                                   object:nil];
    }
    return self;
}

- (CBCentralManager *)central {
    if (!_central) {
        _central = [[CBCentralManager alloc] initWithDelegate:self queue:dispatch_get_main_queue()];
    }
    return _central;
}

- (BOOL)supported {
    [self central];
    return self.central.state != CBManagerStateUnsupported;
}

- (BOOL)needsPermission {
    [self central];
    return self.central.state == CBManagerStateUnauthorized;
}

- (NSString *)stateText {
    if (self.connected) {
        return self.deviceName.length ? [NSString stringWithFormat:@"Connected to %@", self.deviceName]
                                      : @"Connected";
    }
    if (self.scanning) {
        return @"Looking for the laptop…";
    }
    switch (self.central.state) {
        case CBManagerStatePoweredOn: return @"Ready (not connected)";
        case CBManagerStatePoweredOff: return @"Bluetooth is off";
        case CBManagerStateUnauthorized: return @"Bluetooth permission denied";
        case CBManagerStateUnsupported: return @"This device has no Bluetooth LE";
        case CBManagerStateResetting: return @"Bluetooth is resetting";
        default: return @"Waiting for Bluetooth…";
    }
}

- (void)setSendDrawOverBluetooth:(BOOL)value {
    _sendDrawOverBluetooth = value;
    [[NSUserDefaults standardUserDefaults] setBool:value forKey:PSBluetoothDrawKey];
    [self announce];
}

- (void)setTargetName:(NSString *)value {
    NSString *name = [(value ?: @"") stringByTrimmingCharactersInSet:
                       [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([name isEqualToString:_targetName]) {
        return;  // Editing that did not change the name must not restart the scan.
    }
    _targetName = [name copy];
    [[NSUserDefaults standardUserDefaults] setObject:name forKey:PSBluetoothTargetKey];
    PSBTLog(@"target name now '%@'", name);
    // A new name only takes effect on the next discovery attempt.
    if (!self.connected) {
        BOOL resume = self.wantedScan;
        [self disconnect];
        if (resume) {
            [self startScan];
        }
    }
    [self announce];
}

- (BOOL)linkStableFor:(NSTimeInterval)seconds {
    if (!self.connected || !self.connectedAt) {
        return NO;
    }
    return -[self.connectedAt timeIntervalSinceNow] >= seconds;
}

- (void)appBecameActive {
    // Creating the central is what makes iOS ask for Bluetooth access, so do it
    // on launch instead of waiting for the Bluetooth screen (Settings > Privacy
    // > Bluetooth then lists PadStation).
    [self central];
    PSBTLog(@"active: drawOverBT=%d connected=%d scanning=%d supportsBT=%d",
            self.sendDrawOverBluetooth, self.connected, self.scanning, self.supported);
    if (self.sendDrawOverBluetooth && !self.connected && !self.scanning) {
        [self startScan];
    }
}

- (void)announce {
    [[NSNotificationCenter defaultCenter] postNotificationName:PSBluetoothLinkDidChangeNotification
                                                        object:self];
}

- (void)startScan {
    self.wantedScan = YES;
    if (self.central.state != CBManagerStatePoweredOn) {
        PSBTLog(@"scan deferred, central state %ld", (long)self.central.state);
        self.asyncState = @"Turn Bluetooth on to connect";
        [self announce];
        return;
    }
    if (self.scanning) {
        return;
    }
    // Restarting the scan while a connection attempt is in flight makes iOS
    // abort that attempt ("disconnected: clean" right after connecting), so
    // leave the pending connect alone until it succeeds, fails or times out.
    if (self.connected || self.peripheral) {
        return;
    }
    self.scanning = YES;
    self.asyncState = @"Scanning for laptops…";
    [self beginRetryLoop];
    [self central];
    PSBTLog(@"scanning for %@", PSServiceUUID);
    [self.central scanForPeripheralsWithServices:@[ [CBUUID UUIDWithString:PSServiceUUID] ]
                                         options:@{ CBCentralManagerScanOptionAllowDuplicatesKey: @NO }];
    [self announce];
}

- (void)stopScan {
    self.wantedScan = NO;
    self.rescanGeneration += 1;
    if (self.scanning) {
        [self.central stopScan];
    }
    self.scanning = NO;
    [self announce];
}

// CoreBluetooth keeps a foreground scan running, but a failed connect (iPad out
// of range) or a stopped scan would otherwise never be retried. Re-arm every few
// seconds until the link is back, and stop as soon as it is.
- (void)beginRetryLoop {
    self.rescanGeneration += 1;
    [self retryScanWithGeneration:self.rescanGeneration];
}

- (void)retryScanWithGeneration:(NSUInteger)generation {
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        PSBluetoothLink *link = weakSelf;
        if (!link || link.rescanGeneration != generation) {
            return;
        }
        if (!link.wantedScan || link.connected) {
            return;
        }
        if (!link.scanning) {
            [link startScan];
        }
        [link retryScanWithGeneration:generation];
    });
}

- (void)disconnect {
    [self stopScan];
    self.connectAttempt += 1;
    if (self.peripheral) {
        [self.central cancelPeripheralConnection:self.peripheral];
    }
    self.connected = NO;
    self.connectedAt = nil;
    self.control = nil;
    self.pointer = nil;
    self.asyncState = @"Disconnected";
    [self announce];
}

#pragma mark - CBCentralManagerDelegate

- (void)centralManagerDidUpdateState:(CBCentralManager *)central {
    PSBTLog(@"central state %ld", (long)central.state);
    self.poweredOn = (central.state == CBManagerStatePoweredOn);
    if (!self.poweredOn) {
        self.connected = NO;
        self.scanning = NO;
        self.control = nil;
        self.pointer = nil;
        // Bluetooth went away: forget the pending connect, or startScan would
        // refuse to run after it comes back.
        self.connectAttempt += 1;
        self.peripheral = nil;
    } else if (self.wantedScan && !self.scanning && !self.connected) {
        [self startScan];
    }
    [self announce];
}

- (void)centralManager:(CBCentralManager *)central
 didDiscoverPeripheral:(CBPeripheral *)peripheral
     advertisementData:(NSDictionary<NSString *, id> *)advertisementData
                  RSSI:(NSNumber *)RSSI {
    NSString *name = peripheral.name ?: advertisementData[CBAdvertisementDataLocalNameKey];
    PSBTLog(@"found %@ rssi=%@ name=%@ uuids=%@", peripheral.identifier, RSSI, name,
            advertisementData[CBAdvertisementDataServiceUUIDsKey]);
    // Keep every laptop in a list so the Bluetooth screen can show the names as
    // they show up (a scan is not just one device any more).
    NSString *key = peripheral.identifier.UUIDString;
    NSString *display = name.length ? name : @"(no name)";
    self.seenPeripherals[key] = peripheral;
    self.seenEntries[key] = @{ @"id": key, @"name": display,
                               @"rssi": RSSI ?: @(-127) };
    [self publishFound];
    if (self.connected || self.peripheral) {
        return;
    }
    // The scan is already filtered to our service UUID. The advertised name is
    // usually the laptop's hostname, so an explicit target name (or a blank one)
    // decides which PadStation peripheral to take. A match connects straight
    // away, so two devices scanning find each other without a tap.
    NSString *target = self.targetName;
    BOOL matches = target.length
        ? (name.length && [name rangeOfString:target options:NSCaseInsensitiveSearch].location != NSNotFound)
        : YES;
    if (!matches) {
        PSBTLog(@"waiting: '%@' does not match '%@'", name, target);
        return;
    }
    // A match connects straight away; startConnectingTo keeps wantedScan set so a
    // later drop scans again.
    [self startConnectingTo:peripheral
                       name:name.length ? name : (target.length ? target : PSDefaultTargetName)];
}

- (void)publishFound {
    NSArray *sorted = [self.seenEntries.allValues
        sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [b[@"rssi"] compare:a[@"rssi"]];
        }];
    self.found = sorted;
    [self announce];
}

- (void)connectToIdentifier:(NSString *)identifier {
    CBPeripheral *peripheral = self.seenPeripherals[identifier ?: @""];
    if (!peripheral) {
        PSBTLog(@"no peripheral for %@", identifier);
        return;
    }
    NSDictionary *entry = self.seenEntries[identifier] ?: @{};
    NSString *name = entry[@"name"];
    // Tapping a laptop is a request to stay connected: re-arm the retry loop even
    // when the user had pressed Disconnect before.
    self.wantedScan = YES;
    [self startConnectingTo:peripheral name:name.length ? name : PSDefaultTargetName];
}

- (void)startConnectingTo:(CBPeripheral *)peripheral name:(NSString *)name {
    if (self.connected) {
        return;
    }
    // One pending connect at a time: drop the previous attempt (a different row
    // may have been tapped while it was still connecting).
    if (self.peripheral && self.peripheral != peripheral) {
        [self.central cancelPeripheralConnection:self.peripheral];
    }
    // Keep wantedScan: a manual connect should still rescan after a drop.
    [self.central stopScan];
    self.scanning = NO;
    self.peripheral = peripheral;
    if (name.length) {
        self.deviceName = name;
    }
    self.rescanGeneration += 1;  // stop the retry loop rescanning under the connect
    self.asyncState = [NSString stringWithFormat:@"Connecting to %@…", self.deviceName];
    [self.central connectPeripheral:peripheral options:nil];
    [self announce];
    // A connect to a sleeping iPad can hang forever; give up and look again.
    // Only this attempt's token may cancel, otherwise an old timeout would abort
    // a fresh connection to the same peripheral.
    NSUInteger attempt = ++self.connectAttempt;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        PSBluetoothLink *link = weakSelf;
        if (!link || link.connectAttempt != attempt || link.connected) {
            return;
        }
        PSBTLog(@"connect timed out for %@", name);
        [link.central cancelPeripheralConnection:peripheral];
        link.peripheral = nil;
        link.asyncState = @"Connect timed out";
        if (link.wantedScan) {
            [link startScan];
        }
        [link announce];
    });
}

- (void)centralManager:(CBCentralManager *)central didConnectPeripheral:(CBPeripheral *)peripheral {
    PSBTLog(@"connected to %@", peripheral.name ?: peripheral.identifier.UUIDString);
    self.rescanGeneration += 1;
    self.connectAttempt += 1;
    self.connected = YES;
    self.connectedAt = [NSDate date];
    self.scanning = NO;
    self.asyncState = @"Connected, discovering services…";
    peripheral.delegate = self;
    [peripheral discoverServices:@[ [CBUUID UUIDWithString:PSServiceUUID] ]];
    [self announce];
}

- (void)centralManager:(CBCentralManager *)central
didFailToConnectPeripheral:(CBPeripheral *)peripheral
                 error:(NSError *)error {
    PSBTLog(@"connect failed: %@", error.localizedDescription ?: @"no error");
    self.connectAttempt += 1;
    self.peripheral = nil;
    self.connected = NO;
    self.connectedAt = nil;
    self.asyncState = error.localizedDescription ?: @"Could not connect";
    [self announce];
    // The scan was stopped before connecting, so a failed attempt (iPad asleep
    // or out of range) has to start a fresh one.
    if (self.wantedScan) {
        [self startScan];
    }
}

- (void)centralManager:(CBCentralManager *)central
didDisconnectPeripheral:(CBPeripheral *)peripheral
                 error:(NSError *)error {
    PSBTLog(@"disconnected: %@", error.localizedDescription ?: @"clean");
    self.connectAttempt += 1;
    self.peripheral = nil;
    self.connected = NO;
    self.connectedAt = nil;
    self.control = nil;
    self.pointer = nil;
    self.asyncState = error.localizedDescription ?: @"Disconnected";
    [self announce];
    if (self.wantedScan) {
        [self startScan];
    }
}

#pragma mark - CBPeripheralDelegate

- (void)peripheral:(CBPeripheral *)peripheral didDiscoverServices:(NSError *)error {
    if (error) {
        self.asyncState = error.localizedDescription;
        [self announce];
        return;
    }
    for (CBService *service in peripheral.services) {
        if ([service.UUID isEqual:[CBUUID UUIDWithString:PSServiceUUID]]) {
            [peripheral discoverCharacteristics:@[ [CBUUID UUIDWithString:PSControlUUID],
                                                   [CBUUID UUIDWithString:PSPointerUUID] ]
                                     forService:service];
        }
    }
}

- (void)peripheral:(CBPeripheral *)peripheral
didDiscoverCharacteristicsForService:(CBService *)service
             error:(NSError *)error {
    if (error) {
        self.asyncState = error.localizedDescription;
        [self announce];
        return;
    }
    for (CBCharacteristic *characteristic in service.characteristics) {
        if ([characteristic.UUID isEqual:[CBUUID UUIDWithString:PSControlUUID]]) {
            self.control = characteristic;
            [peripheral setNotifyValue:YES forCharacteristic:characteristic];
            [peripheral readValueForCharacteristic:characteristic];
        } else if ([characteristic.UUID isEqual:[CBUUID UUIDWithString:PSPointerUUID]]) {
            self.pointer = characteristic;
        }
    }
    if (self.control && self.pointer) {
        self.asyncState = @"Ready";
        [self sendCommand:@{ @"cmd": @"ping" }];
    } else {
        self.asyncState = @"PadStation service is incomplete";
    }
    [self announce];
}

- (void)peripheral:(CBPeripheral *)peripheral
didUpdateValueForCharacteristic:(CBCharacteristic *)characteristic
             error:(NSError *)error {
    if (error || !characteristic.value) {
        return;
    }
    id json = [NSJSONSerialization JSONObjectWithData:characteristic.value options:0 error:NULL];
    if ([json isKindOfClass:[NSDictionary class]]) {
        self.lastMessage = [[NSString alloc] initWithData:characteristic.value encoding:NSUTF8StringEncoding];
        self.asyncState = @"Replied";
        [self announce];
    }
}

#pragma mark - Sending

- (NSUInteger)sendEvents:(NSArray<NSDictionary *> *)events {
    if (!self.connected || !self.pointer || events.count == 0) {
        return 0;
    }
    NSUInteger sent = 0;
    NSUInteger capacity = PSMaxWrite / PSEventSize;
    for (NSUInteger start = 0; start < events.count; start += capacity) {
        NSUInteger count = MIN(capacity, events.count - start);
        NSMutableData *payload = [NSMutableData dataWithCapacity:1 + count * PSEventSize];
        uint8_t header = (uint8_t)count;
        [payload appendBytes:&header length:1];
        for (NSUInteger i = 0; i < count; i++) {
            NSDictionary *event = events[start + i];
            uint8_t type = 1;
            NSString *kind = event[@"type"];
            if ([kind isEqualToString:@"down"]) type = 0;
            else if ([kind isEqualToString:@"up"]) type = 2;
            else if ([kind isEqualToString:@"tap"]) type = 3;
            uint8_t tool = 0;
            NSString *toolName = event[@"tool"];
            if ([toolName isEqualToString:@"pen"]) tool = 1;
            else if ([toolName isEqualToString:@"eraser"]) tool = 2;
            double pressure = [event[@"pressure"] doubleValue];
            uint8_t pressureByte = (uint8_t)lrint(MAX(0.0, MIN(1.0, pressure)) * 255.0);
            double x = MAX(0.0, MIN(1.0, [event[@"x"] doubleValue]));
            double y = MAX(0.0, MIN(1.0, [event[@"y"] doubleValue]));
            uint16_t rawX = (uint16_t)lrint(x * 32767.0);
            uint16_t rawY = (uint16_t)lrint(y * 32767.0);
            uint8_t record[8] = { type, tool, pressureByte, 0,
                                  (uint8_t)(rawX & 0xFF), (uint8_t)(rawX >> 8),
                                  (uint8_t)(rawY & 0xFF), (uint8_t)(rawY >> 8) };
            [payload appendBytes:record length:PSEventSize];
        }
        CBCharacteristicWriteType writeType =
            (self.pointer.properties & CBCharacteristicPropertyWriteWithoutResponse)
                ? CBCharacteristicWriteWithoutResponse : CBCharacteristicWriteWithResponse;
        [self.peripheral writeValue:payload forCharacteristic:self.pointer type:writeType];
        sent += count;
    }
    return sent;
}

- (void)sendCommand:(NSDictionary *)command {
    if (!self.connected || !self.control) {
        self.asyncState = @"Not connected";
        [self announce];
        return;
    }
    NSData *payload = [NSJSONSerialization dataWithJSONObject:command ?: @{} options:0 error:NULL];
    if (!payload.length) {
        return;
    }
    CBCharacteristicWriteType type =
        (self.control.properties & CBCharacteristicPropertyWriteWithoutResponse)
            ? CBCharacteristicWriteWithoutResponse : CBCharacteristicWriteWithResponse;
    [self.peripheral writeValue:payload forCharacteristic:self.control type:type];
}

@end
