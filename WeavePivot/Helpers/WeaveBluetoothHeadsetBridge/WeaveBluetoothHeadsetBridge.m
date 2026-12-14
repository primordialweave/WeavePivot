#import "WeaveBluetoothHeadsetBridge.h"
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>

@interface WeaveBluetoothHeadsetRecord ()
@property (nonatomic, copy, readwrite) NSString *address;
@property (nonatomic, copy, readwrite) NSString *name;
@property (nonatomic, assign, readwrite) BOOL isConnected;
@property (nonatomic, assign, readwrite) uint16_t vendorID;
@property (nonatomic, assign, readwrite) uint16_t productID;
@property (nonatomic, assign, readwrite) NSInteger batteryLeft;
@property (nonatomic, assign, readwrite) NSInteger batteryRight;
@property (nonatomic, assign, readwrite) NSInteger batteryCase;
@property (nonatomic, assign, readwrite) NSInteger batteryCombined;
@property (nonatomic, assign, readwrite) NSInteger batterySingle;
@property (nonatomic, assign, readwrite) BOOL hasInEarInfo;
@property (nonatomic, assign, readwrite) BOOL primaryInEar;
@property (nonatomic, assign, readwrite) BOOL secondaryInEar;
@property (nonatomic, assign, readwrite) BOOL supportsANC;
@property (nonatomic, assign, readwrite) uint8_t listeningMode;
@end

@implementation WeaveBluetoothHeadsetRecord
@end

// MARK: - Runtime ABI Verification Helpers (Fail-Closed, ADR-036)

typedef id _Nullable (*WVMsgSendObj)(id, SEL);
typedef BOOL (*WVMsgSendBool)(id, SEL);
typedef uint8_t (*WVMsgSendUInt8)(id, SEL);
typedef uint16_t (*WVMsgSendUInt16)(id, SEL);
typedef NSInteger (*WVMsgSendInt)(id, SEL);
typedef void (*WVMsgSendSetUInt8)(id, SEL, uint8_t);
typedef id _Nullable (*WVMsgSendRegisterConnect)(id, SEL, id, SEL);
typedef void (*WVMsgSendVoid)(id, SEL);

static Class _Nullable WVBluetoothDeviceClass(void) {
    static Class sClass = Nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_NOW | RTLD_LOCAL);
        if (handle != NULL) {
            sClass = NSClassFromString(@"IOBluetoothDevice");
        }
    });
    return sClass;
}

static BOOL WVInstanceMethodHasEncoding(Class cls, SEL sel, const char *expected) {
    Method m = class_getInstanceMethod(cls, sel);
    if (m == NULL) {
        return NO;
    }
    const char *enc = method_getTypeEncoding(m);
    return enc != NULL && strcmp(enc, expected) == 0;
}

static BOOL WVClassMethodHasEncoding(Class cls, SEL sel, const char *expected) {
    Method m = class_getClassMethod(cls, sel);
    if (m == NULL) {
        return NO;
    }
    const char *enc = method_getTypeEncoding(m);
    return enc != NULL && strcmp(enc, expected) == 0;
}

static BOOL WVReadBool(id obj, SEL sel, BOOL fallback) {
    Class cls = object_getClass(obj);
    if (cls != Nil && WVInstanceMethodHasEncoding(cls, sel, "B16@0:8")) {
        return ((WVMsgSendBool)objc_msgSend)(obj, sel);
    }
    return fallback;
}

static uint8_t WVReadUInt8(id obj, SEL sel, uint8_t fallback) {
    Class cls = object_getClass(obj);
    if (cls != Nil && WVInstanceMethodHasEncoding(cls, sel, "C16@0:8")) {
        return ((WVMsgSendUInt8)objc_msgSend)(obj, sel);
    }
    return fallback;
}

static uint16_t WVReadUInt16(id obj, SEL sel, uint16_t fallback) {
    Class cls = object_getClass(obj);
    if (cls != Nil && WVInstanceMethodHasEncoding(cls, sel, "S16@0:8")) {
        return ((WVMsgSendUInt16)objc_msgSend)(obj, sel);
    }
    return fallback;
}

static NSInteger WVReadBatteryPercentUInt8(id obj, SEL sel) {
    uint8_t raw = WVReadUInt8(obj, sel, 255);
    if (raw >= 1 && raw <= 100) {
        return (NSInteger)raw;
    }
    return -1;
}

static NSInteger WVReadHeadsetBatteryInt(id obj) {
    SEL sel = sel_registerName("headsetBattery");
    Class cls = object_getClass(obj);
    if (cls != Nil && WVInstanceMethodHasEncoding(cls, sel, "q16@0:8")) {
        NSInteger val = ((WVMsgSendInt)objc_msgSend)(obj, sel);
        if (val >= 1 && val <= 100) {
            return val;
        }
    }
    return -1;
}

static NSString *WVReadString(id obj, SEL sel) {
    Class cls = object_getClass(obj);
    if (cls != Nil && WVInstanceMethodHasEncoding(cls, sel, "@16@0:8")) {
        id value = ((WVMsgSendObj)objc_msgSend)(obj, sel);
        if ([value isKindOfClass:[NSString class]]) {
            return (NSString *)value;
        }
    }
    return @"";
}

// MARK: - Connection Observer Token

@interface WVBluetoothConnectionObserver : NSObject
@property (nonatomic, strong, nullable) id connectNotification;
@property (nonatomic, copy, nullable) WeaveBluetoothConnectionChangeBlock onChange;
@end

@implementation WVBluetoothConnectionObserver

- (void)handleDeviceConnected:(id)notification device:(id)device {
    (void)notification;
    (void)device;
    WeaveBluetoothConnectionChangeBlock cb = self.onChange;
    if (cb != nil) {
        dispatch_async(dispatch_get_main_queue(), ^{
            cb();
        });
    }
}

- (void)invalidate {
    id notif = self.connectNotification;
    self.connectNotification = nil;
    self.onChange = nil;
    if (notif != nil) {
        SEL unregisterSel = sel_registerName("unregister");
        Class cls = object_getClass(notif);
        if (cls != Nil && WVInstanceMethodHasEncoding(cls, unregisterSel, "v16@0:8")) {
            ((WVMsgSendVoid)objc_msgSend)(notif, unregisterSel);
        }
    }
}

- (void)dealloc {
    [self invalidate];
}

@end

// MARK: - WeaveBluetoothHeadsetBridge

@implementation WeaveBluetoothHeadsetBridge

+ (BOOL)isRuntimeSupported {
    Class cls = WVBluetoothDeviceClass();
    if (cls == Nil) {
        return NO;
    }
    return WVClassMethodHasEncoding(cls, sel_registerName("pairedDevices"), "@16@0:8")
        && WVInstanceMethodHasEncoding(cls, sel_registerName("isConnected"), "B16@0:8")
        && WVInstanceMethodHasEncoding(cls, sel_registerName("vendorID"), "S16@0:8")
        && WVInstanceMethodHasEncoding(cls, sel_registerName("productID"), "S16@0:8");
}

+ (NSArray<WeaveBluetoothHeadsetRecord *> *)connectedHeadsets {
    Class cls = WVBluetoothDeviceClass();
    if (cls == Nil || ![self isRuntimeSupported]) {
        return @[];
    }
    id rawList = ((WVMsgSendObj)objc_msgSend)(cls, sel_registerName("pairedDevices"));
    if (![rawList isKindOfClass:[NSArray class]]) {
        return @[];
    }
    NSArray *devices = (NSArray *)rawList;
    NSMutableArray<WeaveBluetoothHeadsetRecord *> *results = [NSMutableArray array];

    SEL selConnected = sel_registerName("isConnected");
    SEL selAddress = sel_registerName("addressString");
    SEL selName = sel_registerName("name");
    SEL selVendor = sel_registerName("vendorID");
    SEL selProduct = sel_registerName("productID");
    SEL selPnPVendor = sel_registerName("PnPVendorID");
    SEL selPnPProduct = sel_registerName("PnPProductID");
    SEL selLeft = sel_registerName("batteryPercentLeft");
    SEL selRight = sel_registerName("batteryPercentRight");
    SEL selCase = sel_registerName("batteryPercentCase");
    SEL selCombined = sel_registerName("batteryPercentCombined");
    SEL selSingle = sel_registerName("batteryPercentSingle");
    SEL selInEarSupported = sel_registerName("isInEarDetectionSupported");
    SEL selPrimaryInEar = sel_registerName("primaryInEar");
    SEL selSecondaryInEar = sel_registerName("secondaryInEar");
    SEL selANC = sel_registerName("isANCSupported");
    SEL selListeningMode = sel_registerName("listeningMode");
    SEL selHeadset = sel_registerName("isHeadsetDevice");
    SEL selAppleAudio = sel_registerName("isAdvancedAppleAudioDevice");
    SEL selMultiBattery = sel_registerName("isMultiBatteryDevice");

    for (id dev in devices) {
        if (!WVReadBool(dev, selConnected, NO)) {
            continue;
        }
        uint16_t vendor = WVReadUInt16(dev, selVendor, 0);
        if (vendor == 0) {
            vendor = WVReadUInt16(dev, selPnPVendor, 0);
        }
        uint16_t product = WVReadUInt16(dev, selProduct, 0);
        if (product == 0) {
            product = WVReadUInt16(dev, selPnPProduct, 0);
        }
        NSInteger left = WVReadBatteryPercentUInt8(dev, selLeft);
        NSInteger right = WVReadBatteryPercentUInt8(dev, selRight);
        NSInteger box = WVReadBatteryPercentUInt8(dev, selCase);
        NSInteger combined = WVReadBatteryPercentUInt8(dev, selCombined);
        NSInteger single = WVReadBatteryPercentUInt8(dev, selSingle);
        if (single < 0) {
            single = WVReadHeadsetBatteryInt(dev);
        }
        BOOL isAppleAudio = WVReadBool(dev, selAppleAudio, NO);
        BOOL isHeadset = WVReadBool(dev, selHeadset, NO);
        BOOL isMultiBattery = WVReadBool(dev, selMultiBattery, NO);
        BOOL hasAudioSignature = isAppleAudio || isHeadset || isMultiBattery
            || left > 0 || right > 0 || box > 0
            || (vendor == 0x004C && (product & 0xFF00) == 0x2000);
        if (!hasAudioSignature) {
            continue;
        }

        WeaveBluetoothHeadsetRecord *rec = [[WeaveBluetoothHeadsetRecord alloc] init];
        rec.address = WVReadString(dev, selAddress);
        rec.name = WVReadString(dev, selName);
        rec.isConnected = YES;
        rec.vendorID = vendor;
        rec.productID = product;
        rec.batteryLeft = left;
        rec.batteryRight = right;
        rec.batteryCase = box;
        rec.batteryCombined = combined;
        rec.batterySingle = single;
        BOOL hasInEar = WVReadBool(dev, selInEarSupported, NO);
        rec.hasInEarInfo = hasInEar;
        rec.primaryInEar = hasInEar ? WVReadBool(dev, selPrimaryInEar, NO) : NO;
        rec.secondaryInEar = hasInEar ? WVReadBool(dev, selSecondaryInEar, NO) : NO;
        rec.supportsANC = WVReadBool(dev, selANC, NO);
        rec.listeningMode = rec.supportsANC ? WVReadUInt8(dev, selListeningMode, 0) : 0;
        [results addObject:rec];
    }
    return results;
}

+ (BOOL)setListeningMode:(uint8_t)mode forAddress:(NSString *)address {
    if (address.length == 0 || mode < 1 || mode > 4) {
        return NO;
    }
    Class cls = WVBluetoothDeviceClass();
    if (cls == Nil || ![self isRuntimeSupported]) {
        return NO;
    }
    id rawList = ((WVMsgSendObj)objc_msgSend)(cls, sel_registerName("pairedDevices"));
    if (![rawList isKindOfClass:[NSArray class]]) {
        return NO;
    }
    NSString *needle = [[address stringByReplacingOccurrencesOfString:@"-" withString:@":"] lowercaseString];
    SEL selConnected = sel_registerName("isConnected");
    SEL selAddress = sel_registerName("addressString");
    SEL selSetMode = sel_registerName("setListeningMode:");
    for (id dev in (NSArray *)rawList) {
        if (!WVReadBool(dev, selConnected, NO)) {
            continue;
        }
        NSString *addr = [[WVReadString(dev, selAddress) stringByReplacingOccurrencesOfString:@"-" withString:@":"] lowercaseString];
        if (![addr isEqualToString:needle]) {
            continue;
        }
        Class devClass = object_getClass(dev);
        if (devClass != Nil && WVInstanceMethodHasEncoding(devClass, selSetMode, "v20@0:8C16")) {
            ((WVMsgSendSetUInt8)objc_msgSend)(dev, selSetMode, mode);
            return YES;
        }
    }
    return NO;
}

+ (nullable id)startObservingConnectionsWithChange:(WeaveBluetoothConnectionChangeBlock)onChange {
    Class cls = WVBluetoothDeviceClass();
    if (cls == Nil) {
        return nil;
    }
    SEL registerSel = sel_registerName("registerForConnectNotifications:selector:");
    if (!WVClassMethodHasEncoding(cls, registerSel, "@32@0:8@16:24")) {
        return nil;
    }
    WVBluetoothConnectionObserver *observer = [[WVBluetoothConnectionObserver alloc] init];
    observer.onChange = onChange;
    id notif = ((WVMsgSendRegisterConnect)objc_msgSend)(
        cls,
        registerSel,
        observer,
        @selector(handleDeviceConnected:device:)
    );
    if (notif == nil) {
        return nil;
    }
    observer.connectNotification = notif;
    return observer;
}

+ (void)stopObservingConnections:(nullable id)token {
    if ([token isKindOfClass:[WVBluetoothConnectionObserver class]]) {
        [(WVBluetoothConnectionObserver *)token invalidate];
    }
}

@end
