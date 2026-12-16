#import "WeaveDisplayBrightnessBridge.h"
#import <ctype.h>
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>

#if __OBJC_BOOL_IS_BOOL
#define WEAVE_OBJC_BOOL_ENC "B"
#else
#define WEAVE_OBJC_BOOL_ENC "c"
#endif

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
typedef CFTypeRef _Nullable (*WeaveCopyCFObjFn)(id, SEL);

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

/// Compares an Objective-C method type encoding ignoring architecture-dependent frame/stack offset digits.
static BOOL WeaveMethodEncodingMatchesNormalized(const char *actual, const char *expectedNormalized) {
    if (!actual || !expectedNormalized) {
        return NO;
    }
    const char *p = actual;
    const char *q = expectedNormalized;
    while (*p != '\0' || *q != '\0') {
        while (*p != '\0' && isdigit((unsigned char)*p)) {
            p++;
        }
        if (*p != *q) {
            return NO;
        }
        if (*p != '\0') {
            p++;
            q++;
        }
    }
    return YES;
}

static BOOL WeaveVerifyMethodEncoding(Class cls, NSString *selectorName, const char *expectedNormalized) {
    if (!cls || !selectorName || !expectedNormalized) {
        return NO;
    }
    Method m = class_getInstanceMethod(cls, NSSelectorFromString(selectorName));
    if (!m) {
        return NO;
    }
    const char *actual = method_getTypeEncoding(m);
    return WeaveMethodEncodingMatchesNormalized(actual, expectedNormalized);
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
        // Architecture-agnostic ABI signature checks (handles both arm64 "B" and x86_64 "c" BOOL encodings).
        BOOL coreOK = WeaveVerifyMethodEncoding(cls, @"init", "@@:")
            && WeaveVerifyMethodEncoding(cls, @"copyKeyboardBacklightIDs", "@@:")
            && WeaveVerifyMethodEncoding(cls, @"brightnessForKeyboard:", "f@:Q")
            && WeaveVerifyMethodEncoding(cls, @"setBrightness:forKeyboard:", WEAVE_OBJC_BOOL_ENC "@:fQ");
        if (!coreOK) {
            return;
        }
        kbClass = cls;
        supportsNotify = WeaveVerifyMethodEncoding(cls, @"registerNotificationForKeys:keyboardID:block:", "v@:@Q@?")
            && WeaveVerifyMethodEncoding(cls, @"unregisterKeyboardNotificationBlock", "v@:");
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
        id instance = [[cls alloc] init];
        if (!instance) {
            return;
        }
        // `copyKeyboardBacklightIDs` follows the Copy rule (+1); bridge explicitly via CFBridgingRelease under ARC.
        CFTypeRef rawIDs = ((WeaveCopyCFObjFn)objc_msgSend)(instance, NSSelectorFromString(@"copyKeyboardBacklightIDs"));
        id idsObj = rawIDs != NULL ? CFBridgingRelease(rawIDs) : nil;
        NSArray *ids = [idsObj isKindOfClass:[NSArray class]] ? (NSArray *)idsObj : nil;
        if (ids.count > 0 && [ids.firstObject respondsToSelector:@selector(unsignedLongLongValue)]) {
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
@property (nonatomic, assign) uintptr_t registrationID;
@property (nonatomic, assign) CGDirectDisplayID displayID;
@property (nonatomic, copy, nullable) WeaveBrightnessChangeBlock onChange;
@property (nonatomic, assign) BOOL active;
@end

static NSMapTable<NSNumber *, WeaveDisplayBrightnessObserverToken *> *WeaveDisplayObserverRegistry(void) {
    static NSMapTable<NSNumber *, WeaveDisplayBrightnessObserverToken *> *registry = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        registry = [NSMapTable strongToWeakObjectsMapTable];
    });
    return registry;
}

static uintptr_t WeaveNextDisplayRegistrationID(void) {
    static uintptr_t nextID = 0;
    NSMapTable *registry = WeaveDisplayObserverRegistry();
    @synchronized (registry) {
        nextID += 1;
        if (nextID == 0) {
            nextID = 1;
        }
        return nextID;
    }
}

@implementation WeaveDisplayBrightnessObserverToken
- (void)dealloc {
    BOOL wasActive = NO;
    CGDirectDisplayID displayID = kCGNullDirectDisplay;
    uintptr_t regID = 0;
    @synchronized (self) {
        wasActive = _active;
        displayID = _displayID;
        regID = _registrationID;
        _active = NO;
        _onChange = nil;
    }
    if (regID != 0) {
        NSMapTable *registry = WeaveDisplayObserverRegistry();
        @synchronized (registry) {
            [registry removeObjectForKey:@(regID)];
        }
    }
    if (wasActive && regID != 0) {
        const WeaveDSFunctions *fns = WeaveLoadDisplayServices();
        if (fns->unregisterNotify != NULL) {
            fns->unregisterNotify(displayID, (void *)regID);
        }
    }
}
@end

static void WeaveDisplayBrightnessTrampoline(void *observer, CFDictionaryRef info) {
    (void)info;
    uintptr_t regID = (uintptr_t)observer;
    if (regID == 0) {
        return;
    }
    WeaveDisplayBrightnessObserverToken *token = nil;
    NSMapTable *registry = WeaveDisplayObserverRegistry();
    @synchronized (registry) {
        token = [registry objectForKey:@(regID)];
    }
    if (!token) {
        return;
    }
    CGDirectDisplayID displayID = kCGNullDirectDisplay;
    WeaveBrightnessChangeBlock cb = nil;
    @synchronized (token) {
        if (!token.active) {
            return;
        }
        displayID = token.displayID;
        cb = token.onChange;
    }
    if (!cb) {
        return;
    }
    float value = [WeaveDisplayBrightnessBridge displayBrightnessForDisplay:displayID];
    if (value >= 0.0f) {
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
    id clientToUnregister = nil;
    @synchronized (self) {
        if (_active) {
            _active = NO;
            clientToUnregister = _client;
            _client = nil;
            _onChange = nil;
        }
    }
    if (clientToUnregister) {
        ((void (*)(id, SEL))objc_msgSend)(clientToUnregister, NSSelectorFromString(@"unregisterKeyboardNotificationBlock"));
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
    uintptr_t regID = WeaveNextDisplayRegistrationID();
    WeaveDisplayBrightnessObserverToken *token = [[WeaveDisplayBrightnessObserverToken alloc] init];
    token.registrationID = regID;
    token.displayID = displayID;
    token.onChange = onChange;
    token.active = YES;

    NSMapTable *registry = WeaveDisplayObserverRegistry();
    @synchronized (registry) {
        [registry setObject:token forKey:@(regID)];
    }

    int rc = fns->registerNotify(displayID, (void *)regID, WeaveDisplayBrightnessTrampoline);
    if (rc != 0) {
        @synchronized (token) {
            token.active = NO;
            token.onChange = nil;
        }
        @synchronized (registry) {
            [registry removeObjectForKey:@(regID)];
        }
        return nil;
    }
    return token;
}

+ (void)stopObservingDisplayBrightness:(nullable id)token {
    if (![token isKindOfClass:[WeaveDisplayBrightnessObserverToken class]]) {
        return;
    }
    WeaveDisplayBrightnessObserverToken *obs = (WeaveDisplayBrightnessObserverToken *)token;
    CGDirectDisplayID displayID = kCGNullDirectDisplay;
    uintptr_t regID = 0;
    @synchronized (obs) {
        if (!obs.active) {
            return;
        }
        obs.active = NO;
        obs.onChange = nil;
        displayID = obs.displayID;
        regID = obs.registrationID;
    }
    if (regID != 0) {
        NSMapTable *registry = WeaveDisplayObserverRegistry();
        @synchronized (registry) {
            [registry removeObjectForKey:@(regID)];
        }
        const WeaveDSFunctions *fns = WeaveLoadDisplayServices();
        if (fns->unregisterNotify != NULL) {
            fns->unregisterNotify(displayID, (void *)regID);
        }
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
    id client = [[cls alloc] init];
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
        (void)value;
        WeaveKeyboardBacklightObserverToken *strongToken = weakToken;
        if (!strongToken) {
            return;
        }
        WeaveBrightnessChangeBlock cb = nil;
        @synchronized (strongToken) {
            if (!strongToken.active) {
                return;
            }
            cb = strongToken.onChange;
        }
        if (!cb) {
            return;
        }
        // Always read the canonical `[0.0, 1.0]` slider brightness via `brightnessForKeyboard:`.
        // `KeyboardBacklightLevel` notifications carry raw hardware nits (`0...~16.0`), which would
        // erroneously clamp to `100%` if interpreted directly as a `[0.0, 1.0]` fraction.
        float level = [WeaveDisplayBrightnessBridge keyboardBacklightBrightness];
        if (level >= 0.0f) {
            cb(fminf(1.0f, fmaxf(0.0f, level)));
        }
    };

    // Observe only user-level `KeyboardBacklightBrightness` (NOT hardware `KeyboardBacklightLevel`,
    // which fires continuously during macOS 30s idle fade-out and ambient-light sensor adjustments).
    NSArray<NSString *> *keys = @[@"KeyboardBacklightBrightness"];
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
    id clientToUnregister = nil;
    @synchronized (obs) {
        if (!obs.active) {
            return;
        }
        obs.active = NO;
        clientToUnregister = obs.client;
        obs.client = nil;
        obs.onChange = nil;
    }
    if (clientToUnregister) {
        ((void (*)(id, SEL))objc_msgSend)(clientToUnregister, NSSelectorFromString(@"unregisterKeyboardNotificationBlock"));
    }
}

@end
