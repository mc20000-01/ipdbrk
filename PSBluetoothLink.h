#import <Foundation/Foundation.h>

extern NSString *const PSBluetoothLinkDidChangeNotification;

// Bluetooth LE link to the laptop's PadStation GATT service.
//
// control  — JSON commands and replies (state, mode, library, search)
// pointer  — binary stroke batches, the fallback when no Wi-Fi/USB is available
//
// The laptop stays authoritative: strokes sent here go through the same
// /api/pointer path as Wi-Fi strokes.
@interface PSBluetoothLink : NSObject

+ (instancetype)shared;

@property (nonatomic, readonly) BOOL supported;
// YES when iOS has not granted PadStation access to Bluetooth; the app cannot
// scan until it is enabled in Settings > Privacy > Bluetooth.
@property (nonatomic, readonly) BOOL needsPermission;
@property (nonatomic, readonly, getter=isPoweredOn) BOOL poweredOn;
@property (nonatomic, readonly, getter=isScanning) BOOL scanning;
@property (nonatomic, readonly, getter=isConnected) BOOL connected;
@property (nonatomic, readonly, copy) NSString *deviceName;
@property (nonatomic, readonly, copy) NSString *stateText;
@property (nonatomic, readonly, copy) NSString *lastMessage;

// Persisted: PadPointer sends strokes over BLE instead of HTTP when this is on
// and the link is connected.
@property (nonatomic) BOOL sendDrawOverBluetooth;

// Name the laptop advertises over BLE (usually its hostname). When it is set,
// only peripherals advertising a matching name are connected, so several
// PadStation laptops nearby do not steal each other's link. Empty (the
// default) accepts the first peripheral that exposes the PadStation service.
@property (nonatomic, copy) NSString *targetName;

// YES only when the link has stayed up for at least `seconds`. Short-lived
// links (a controller that drops connections) must not swallow strokes.
- (BOOL)linkStableFor:(NSTimeInterval)seconds;

// Laptops the current scan has seen, strongest signal first. Each entry has
// "id" (peripheral identifier), "name" and "rssi" keys.
@property (nonatomic, readonly, copy) NSArray<NSDictionary *> *found;

- (void)startScan;
- (void)stopScan;
- (void)disconnect;

// Connect to one laptop from the scan list.
- (void)connectToIdentifier:(NSString *)identifier;

// Returns the number of events handed to CoreBluetooth (0 when not connected).
- (NSUInteger)sendEvents:(NSArray<NSDictionary *> *)events;
- (void)sendCommand:(NSDictionary *)command;

@end
