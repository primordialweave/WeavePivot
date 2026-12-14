#import "WeaveDisplayBrightnessBridge.h"
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>

static const char * const kDisplayServicesPath =
    "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices";
static const char * const kCoreBrightnessPath =
    "/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness";

typedef int (*WeaveDSGetBrightnessFn)(CGDirectDisplayID, float *);
typedef int (*WeaveDSSetBrightnessFn)(CGDirectDisplayID, float);
typedef BOOL (*WeaveDSCanChangeFn)(CGDirectDisplayID);
typedef void (*WeaveDSBrightnessCallback)(void *observer, CFDictionaryRef info);
typedef int (*WeaveDSRegisterNotifyFn)(CGDirectDisplayID, void *observer, WeaveDSBrightnessCallback callback);
typedef int (*WeaveDSUnregisterNotifyFn)(CGDirectDisplayID, void *observer);

typedef struct {
    BOOL loaded;
    WeaveDSGetBrightnessFn getBrightness;
    WeaveDSSetBrightnessFn setBrightness;
    WeaveDSCanChangeFn canChange;
    WeaveDSRegisterNotifyFn registerNotify;
    WeaveDSUnregisterNotifyFn unregisterNotify;
} WeaveDSFunctions;

static const WeaveDSFunctions *WeaveLoadDisplayServices(void) {
    static dispatch_once_t onceToken;
    static WeaveDSFunctions fns;
    dispatch_once(&onceToken, ^{
        void *handle = dlopen(kDisplayServicesPath, RTLD_NOW | RTLD_LOCAL);
        if (!handle) {
            return;
        }
        fns.getBrightness = (WeaveDSGetBrightnessFn)dlsym(handle, "DisplayServicesGetBrightness");
        fns.setBrightness = (WeaveDSSetBrightnessFn)dlsym(handle, "DisplayServicesSetBrightness");
        fns.canChange = (WeaveDSCanChangeFn)dlsym(handle, "DisplayServicesCanChangeBrightness");
        fns.registerNotify = (WeaveDSRegisterNotifyFn)dlsym(handle, "DisplayServicesRegisterForBrightnessChangeNotifications");
        fns.unregisterNotify = (WeaveDSUnregisterNotifyFn)dlsym(handle, "DisplayServicesUnregisterForBrightnessChangeNotifications");
        fns.loaded = (fns.getBrightness != NULL && fns.setBrightness != NULL);
    });
    return &fns;
}

static BOOL WeaveVerifyMethodEncoding(Class cls, NSString *selectorName, const char *expectedEncoding) {
    if (!cls || !selectorName || !expectedEncoding) {
        return NO;
    }
    Method m = class_getInstanceMethod(cls, NSSelectorFromString(selectorName));
    if (!m) {
        return NO;
    }
    const char *actual = method_getTypeEncoding(m);
    return actual != NULL && strcmp(actual, expectedEncoding) == 0;
}

static Class _Nullable WeaveLoadVerifiedKeyboardBrightnessClass(BOOL * _Nullable outSupportsNotifications) {
    static dispatch_once_t onceToken;
    static Class kbClass = Nil;
    static BOOL supportsNotify = NO;
    dispatch_once(&onceToken, ^{
        void *handle = dlopen(kCoreBrightnessPath, RTLD_NOW | RTLD_LOCAL);
        if (!handle) {
            return;
        }
        Class cls = NSClassFromString(@"KeyboardBrightnessClient");
        if (!cls) {
            return;
        }
        // Empirically verified ABI encodings on macOS 27.2.1 (26B131) arm64.
        BOOL coreOK = WeaveVerifyMethodEncoding(cls, @"init", "@16@0:8")
            && WeaveVerifyMethodEncoding(cls, @"copyKeyboardBacklightIDs", "@16@0:8")
            && WeaveVerifyMethodEncoding(cls, @"brightnessForKeyboard:", "f24@0:8Q16")
            && WeaveVerifyMethodEncoding(cls, @"setBrightness:forKeyboard:", "B28@0:8f16Q20");
        if (!coreOK) {
            return;
        }
        kbClass = cls;
        supportsNotify = WeaveVerifyMethodEncoding(cls, @"registerNotificationForKeys:keyboardID:block:", "v40@0:8@16Q24@?32")
            && WeaveVerifyMethodEncoding(cls, @"unregisterKeyboardNotificationBlock", "v16@0:8");
    });
    if (outSupportsNotifications) {
        *outSupportsNotifications = supportsNotify;
    }
    return kbClass;
}

static id _Nullable WeaveSharedKeyboardBrightnessClient(uint64_t * _Nullable outKeyboardID) {
    static dispatch_once_t onceToken;
    static id sharedClient = nil;
    static uint64_t primaryKeyboardID = 0;
    dispatch_once(&onceToken, ^{
        Class cls = WeaveLoadVerifiedKeyboardBrightnessClass(NULL);
        if (!cls) {
            return;
        }
        id instance = ((id (*)(id, SEL))objc_msgSend)((id)cls, @selector(alloc));
        instance = ((id (*)(id, SEL))objc_msgSend)(instance, @selector(init));
        if (!instance) {
            return;
        }
        NSArray *ids = ((NSArray *(*)(id, SEL))objc_msgSend)(instance, NSSelectorFromString(@"copyKeyboardBacklightIDs"));
        if ([ids isKindOfClass:[NSArray class]] && ids.count > 0 && [ids.firstObject respondsToSelector:@selector(unsignedLongLongValue)]) {
            primaryKeyboardID = [ids.firstObject unsignedLongLongValue];
        } else {
            primaryKeyboardID = 0;
        }
        sharedClient = instance;
    });
    if (outKeyboardID) {
        *outKeyboardID = primaryKeyboardID;
    }
    return sharedClient;
}

@interface WeaveDisplayBrightnessObserverToken : NSObject
@property (nonatomic, assign) CGDirectDisplayID displayID;
@property (nonatomic, copy) WeaveBrightnessChangeBlock onChange;
@property (nonatomic, assign) BOOL active;
@end

@implementation WeaveDisplayBrightnessObserverToken
- (void)dealloc {
    if (self.active) {
        [WeaveDisplayBrightnessBridge stopObservingDisplayBrightness:self];
    }
}
@end

static void WeaveDisplayBrightnessTrampoline(void *observer, CFDictionaryRef info) {
    (void)info;
    if (!observer) {
        return;
    }
    WeaveDisplayBrightnessObserverToken *token = (__bridge WeaveDisplayBrightnessObserverToken *)observer;
    if (!token.active) {
        return;
    }
    float value = [WeaveDisplayBrightnessBridge displayBrightnessForDisplay:token.displayID];
    if (value >= 0.0f && token.onChange) {
        WeaveBrightnessChangeBlock cb = token.onChange;
        cb(value);
    }
}

@interface WeaveKeyboardBacklightObserverToken : NSObject
@property (nonatomic, strong, nullable) id client;
@property (nonatomic, assign) uint64_t keyboardID;
@property (nonatomic, copy, nullable) WeaveBrightnessChangeBlock onChange;
@property (nonatomic, assign) BOOL active;
@end

@implementation WeaveKeyboardBacklightObserverToken
- (void)dealloc {
    if (self.active) {
        [WeaveDisplayBrightnessBridge stopObservingKeyboardBacklight:self];
    }
}
@end

@implementation WeaveDisplayBrightnessBridge

+ (BOOL)canControlDisplayBrightness:(CGDirectDisplayID)displayID {
    const WeaveDSFunctions *fns = WeaveLoadDisplayServices();
    if (!fns->loaded || displayID == kCGNullDirectDisplay) {
        return NO;
    }
    if (fns->canChange != NULL) {
        return fns->canChange(displayID);
    }
    float probe = -1.0f;
    return fns->getBrightness(displayID, &probe) == 0;
}

+ (float)displayBrightnessForDisplay:(CGDirectDisplayID)displayID {
    const WeaveDSFunctions *fns = WeaveLoadDisplayServices();
    if (!fns->loaded || displayID == kCGNullDirectDisplay) {
        return -1.0f;
    }
    float value = -1.0f;
    if (fns->getBrightness(displayID, &value) != 0) {
        return -1.0f;
    }
    if (value < 0.0f) { return 0.0f; }
    if (value > 1.0f) { return 1.0f; }
    return value;
}

+ (BOOL)setDisplayBrightness:(float)brightness forDisplay:(CGDirectDisplayID)displayID {
    const WeaveDSFunctions *fns = WeaveLoadDisplayServices();
    if (!fns->loaded || displayID == kCGNullDirectDisplay) {
        return NO;
    }
    if (fns->canChange != NULL && !fns->canChange(displayID)) {
        return NO;
    }
    float clamped = fminf(1.0f, fmaxf(0.0f, brightness));
    return fns->setBrightness(displayID, clamped) == 0;
}

+ (BOOL)canControlKeyboardBacklight {
    uint64_t kbID = 0;
    id client = WeaveSharedKeyboardBrightnessClient(&kbID);
    return client != nil && kbID != 0;
}

+ (float)keyboardBacklightBrightness {
    uint64_t kbID = 0;
    id client = WeaveSharedKeyboardBrightnessClient(&kbID);
    if (!client || kbID == 0) {
        return -1.0f;
    }
    float val = ((float (*)(id, SEL, uint64_t))objc_msgSend)(client, NSSelectorFromString(@"brightnessForKeyboard:"), kbID);
    if (val < 0.0f) {
        return -1.0f;
    }
    return fminf(1.0f, fmaxf(0.0f, val));
}

+ (BOOL)setKeyboardBacklightBrightness:(float)brightness {
    uint64_t kbID = 0;
    id client = WeaveSharedKeyboardBrightnessClient(&kbID);
    if (!client || kbID == 0) {
        return NO;
    }
    float clamped = fminf(1.0f, fmaxf(0.0f, brightness));
    return ((BOOL (*)(id, SEL, float, uint64_t))objc_msgSend)(client, NSSelectorFromString(@"setBrightness:forKeyboard:"), clamped, kbID);
}

+ (nullable id)startObservingDisplayBrightnessForDisplay:(CGDirectDisplayID)displayID
                                                 onChange:(WeaveBrightnessChangeBlock)onChange {
    const WeaveDSFunctions *fns = WeaveLoadDisplayServices();
    if (!fns->loaded || fns->registerNotify == NULL || fns->unregisterNotify == NULL || displayID == kCGNullDirectDisplay) {
        return nil;
    }
    WeaveDisplayBrightnessObserverToken *token = [[WeaveDisplayBrightnessObserverToken alloc] init];
    token.displayID = displayID;
    token.onChange = onChange;
    token.active = YES;
    int rc = fns->registerNotify(displayID, (__bridge void *)token, WeaveDisplayBrightnessTrampoline);
    if (rc != 0) {
        token.active = NO;
        return nil;
    }
    return token;
}

+ (void)stopObservingDisplayBrightness:(nullable id)token {
    if (![token isKindOfClass:[WeaveDisplayBrightnessObserverToken class]]) {
        return;
    }
    WeaveDisplayBrightnessObserverToken *obs = (WeaveDisplayBrightnessObserverToken *)token;
    if (!obs.active) {
        return;
    }
    obs.active = NO;
    const WeaveDSFunctions *fns = WeaveLoadDisplayServices();
    if (fns->unregisterNotify != NULL) {
        fns->unregisterNotify(obs.displayID, (__bridge void *)obs);
    }
}

+ (nullable id)startObservingKeyboardBacklightWithChange:(WeaveBrightnessChangeBlock)onChange {
    BOOL supportsNotify = NO;
    Class cls = WeaveLoadVerifiedKeyboardBrightnessClass(&supportsNotify);
    if (!cls || !supportsNotify) {
        return nil;
    }
    uint64_t kbID = 0;
    if (!WeaveSharedKeyboardBrightnessClient(&kbID) || kbID == 0) {
        return nil;
    }
    id client = ((id (*)(id, SEL))objc_msgSend)((id)cls, @selector(alloc));
    client = ((id (*)(id, SEL))objc_msgSend)(client, @selector(init));
    if (!client) {
        return nil;
    }
    WeaveKeyboardBacklightObserverToken *token = [[WeaveKeyboardBacklightObserverToken alloc] init];
    token.client = client;
    token.keyboardID = kbID;
    token.onChange = onChange;
    token.active = YES;

    __weak WeaveKeyboardBacklightObserverToken *weakToken = token;
    void (^block)(id, id) = ^(id key, id value) {
        (void)key;
        WeaveKeyboardBacklightObserverToken *strongToken = weakToken;
        if (!strongToken || !strongToken.active || !strongToken.onChange) {
            return;
        }
        float level = -1.0f;
        if ([value respondsToSelector:@selector(floatValue)]) {
            level = [value floatValue];
        } else {
            level = [WeaveDisplayBrightnessBridge keyboardBacklightBrightness];
        }
        if (level >= 0.0f) {
            strongToken.onChange(fminf(1.0f, fmaxf(0.0f, level)));
        }
    };

    NSArray<NSString *> *keys = @[@"KeyboardBacklightLevel", @"KeyboardBacklightBrightness"];
    ((void (*)(id, SEL, id, uint64_t, id))objc_msgSend)(
        client,
        NSSelectorFromString(@"registerNotificationForKeys:keyboardID:block:"),
        keys,
        kbID,
        block
    );
    return token;
}

+ (void)stopObservingKeyboardBacklight:(nullable id)token {
    if (![token isKindOfClass:[WeaveKeyboardBacklightObserverToken class]]) {
        return;
    }
    WeaveKeyboardBacklightObserverToken *obs = (WeaveKeyboardBacklightObserverToken *)token;
    if (!obs.active) {
        return;
    }
    obs.active = NO;
    if (obs.client) {
        ((void (*)(id, SEL))objc_msgSend)(obs.client, NSSelectorFromString(@"unregisterKeyboardNotificationBlock"));
        obs.client = nil;
    }
    obs.onChange = nil;
}

@end
