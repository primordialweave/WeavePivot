#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Snapshot record of one paired/connected Bluetooth audio headset read via the isolated ObjC bridge (`ADR-036`).
@interface WeaveBluetoothHeadsetRecord : NSObject

@property (nonatomic, copy, readonly) NSString *address;
@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, assign, readonly) BOOL isConnected;
@property (nonatomic, assign, readonly) uint16_t vendorID;
@property (nonatomic, assign, readonly) uint16_t productID;
/// Percentage `1...100` when valid, or `-1` when unavailable/disconnected.
@property (nonatomic, assign, readonly) NSInteger batteryLeft;
/// Percentage `1...100` when valid, or `-1` when unavailable/disconnected.
@property (nonatomic, assign, readonly) NSInteger batteryRight;
/// Percentage `1...100` when valid, or `-1` when unavailable/disconnected.
@property (nonatomic, assign, readonly) NSInteger batteryCase;
/// Percentage `1...100` when valid, or `-1` when unavailable/disconnected.
@property (nonatomic, assign, readonly) NSInteger batteryCombined;
/// Percentage `1...100` when valid, or `-1` when unavailable/disconnected.
@property (nonatomic, assign, readonly) NSInteger batterySingle;
@property (nonatomic, assign, readonly) BOOL hasInEarInfo;
@property (nonatomic, assign, readonly) BOOL primaryInEar;
@property (nonatomic, assign, readonly) BOOL secondaryInEar;
@property (nonatomic, assign, readonly) BOOL supportsANC;
/// `0` = unknown, `1` = off/normal, `2` = ANC, `3` = transparency, `4` = adaptive.
@property (nonatomic, assign, readonly) uint8_t listeningMode;

@end

/// Callback invoked when Bluetooth audio device connection state changes (`ADR-036`).
typedef void (^WeaveBluetoothConnectionChangeBlock)(void) NS_SWIFT_SENDABLE;

/// Isolated direct-distribution Objective-C bridge for `IOBluetoothDevice` model IDs,
/// per-bud/case 1% battery readings, in-ear state, and ANC listening mode (`ADR-036`).
/// Zero `dlopen`/`dlsym`/`NSClassFromString` ever appear in Swift production code (`BKD-05`).
@interface WeaveBluetoothHeadsetBridge : NSObject

/// Returns YES if `IOBluetoothDevice` and its verified selectors are available on this macOS version.
+ (BOOL)isRuntimeSupported;

/// Returns currently connected Bluetooth audio headsets with verified model & battery telemetry.
/// Caller should gate behind user consent / `CBManager.authorization == .allowedAlways` to avoid unexpected TCC prompts.
+ (NSArray<WeaveBluetoothHeadsetRecord *> *)connectedHeadsets;

/// Attempts to switch listening mode (`1` = off, `2` = ANC, `3` = transparency, `4` = adaptive) for `address`.
+ (BOOL)setListeningMode:(uint8_t)mode forAddress:(NSString *)address;

/// Starts observing Bluetooth connect notifications (returns an opaque token for `stopObservingConnections:`).
+ (nullable id)startObservingConnectionsWithChange:(WeaveBluetoothConnectionChangeBlock)onChange;

/// Stops observing Bluetooth connect notifications for `token`.
+ (void)stopObservingConnections:(nullable id)token;

@end

NS_ASSUME_NONNULL_END
