#import "WeaveMenuBarAssessmentBridge.h"
#import <dlfcn.h>
#import <objc/runtime.h>
#import <string.h>

static NSString * const kWeaveMenuBarBridgeErrorDomain = @"com.primordialweave.weavepivot.menubar.assessment";
static const char * const kMenuBarClientCorePath =
    "/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore";

@protocol WeaveMBAssessmentModeConfiguration <NSObject>
- (nullable instancetype)initWithAllowedSystemItems:(NSArray<NSNumber *> *)systemItems
                            allowedBundleIdentifiers:(NSArray<NSString *> *)bundleIdentifiers;
@end

@protocol WeaveMBAssessmentModeAssertion <NSObject>
- (void)activateWithConfiguration:(id<WeaveMBAssessmentModeConfiguration>)configuration
                completionHandler:(void (^)(NSError * _Nullable error))handler;
- (void)invalidate;
@end

static BOOL WeaveVerifyExactMethodEncoding(Class cls, NSString *selectorName, const char *expectedEncoding) {
    if (!cls || !selectorName || !expectedEncoding) {
        return NO;
    }
    Method method = class_getInstanceMethod(cls, NSSelectorFromString(selectorName));
    if (!method) {
        return NO;
    }
    const char *actual = method_getTypeEncoding(method);
    if (!actual) {
        return NO;
    }
    return strcmp(actual, expectedEncoding) == 0;
}

static BOOL WeaveLoadFrameworkAndVerifyABI(Class _Nullable * _Nullable outConfigClass,
                                           Class _Nullable * _Nullable outAssertionClass,
                                           NSString * _Nonnull * _Nullable outDetail) {
    static dispatch_once_t onceToken;
    static void *handle = NULL;
    static BOOL frameworkLoaded = NO;
    static BOOL abiOK = NO;
    static Class configClass = Nil;
    static Class assertionClass = Nil;
    static NSString *cachedDetail = @"uninitialized";

    dispatch_once(&onceToken, ^{
        handle = dlopen(kMenuBarClientCorePath, RTLD_NOW | RTLD_LOCAL);
        if (!handle) {
            cachedDetail = @"MenuBarClientCore unavailable on this macOS version";
            return;
        }
        frameworkLoaded = YES;

        configClass = NSClassFromString(@"MBAssessmentModeConfiguration");
        assertionClass = NSClassFromString(@"MBAssessmentModeAssertion");
        if (!configClass || !assertionClass) {
            cachedDetail = @"Expected MenuBarClientCore classes not present";
            return;
        }

        // Exact ObjC ABI encodings empirically verified on macOS 27.2.1 (26B131) in poc/menubar-manager.
        BOOL ok = YES;
        ok = ok && WeaveVerifyExactMethodEncoding(configClass, @"initWithAllowedSystemItems:allowedBundleIdentifiers:", "@32@0:8@16@24");
        ok = ok && WeaveVerifyExactMethodEncoding(assertionClass, @"init", "@16@0:8");
        ok = ok && WeaveVerifyExactMethodEncoding(assertionClass, @"activateWithConfiguration:completionHandler:", "v32@0:8@16@?24");
        ok = ok && WeaveVerifyExactMethodEncoding(assertionClass, @"invalidate", "v16@0:8");

        if (!ok) {
            cachedDetail = @"MenuBarClientCore ABI signature mismatch (fail-closed)";
            return;
        }

        abiOK = YES;
        cachedDetail = @"MenuBarClientCore ABI verified";
    });

    if (outConfigClass) {
        *outConfigClass = abiOK ? configClass : Nil;
    }
    if (outAssertionClass) {
        *outAssertionClass = abiOK ? assertionClass : Nil;
    }
    if (outDetail) {
        *outDetail = cachedDetail ?: @"unknown";
    }
    return frameworkLoaded && abiOK;
}

@implementation WeaveMenuBarAssessmentProbeStatus

- (instancetype)initWithFrameworkLoaded:(BOOL)frameworkLoaded
                          abiCompatible:(BOOL)abiCompatible
                                 detail:(NSString *)detail {
    self = [super init];
    if (self) {
        _frameworkLoaded = frameworkLoaded;
        _abiCompatible = abiCompatible;
        _detail = [detail copy];
    }
    return self;
}

@end

@interface WeaveMenuBarAssessmentToken ()
@property (nonatomic, strong, nullable) id<WeaveMBAssessmentModeAssertion> assertion;
@property (nonatomic, assign) BOOL invalidated;
@end

@implementation WeaveMenuBarAssessmentToken

- (instancetype)initWithAssertion:(id<WeaveMBAssessmentModeAssertion>)assertion {
    self = [super init];
    if (self) {
        _assertion = assertion;
        _invalidated = NO;
    }
    return self;
}

- (BOOL)isValid {
    @synchronized (self) {
        return !self.invalidated && self.assertion != nil;
    }
}

- (void)invalidate {
    id<WeaveMBAssessmentModeAssertion> target = nil;
    @synchronized (self) {
        if (self.invalidated) {
            return;
        }
        self.invalidated = YES;
        target = self.assertion;
        self.assertion = nil;
    }
    if (target != nil && [target respondsToSelector:@selector(invalidate)]) {
        [target invalidate];
    }
}

- (void)dealloc {
    [self invalidate];
}

@end

@implementation WeaveMenuBarAssessmentBridge

+ (WeaveMenuBarAssessmentProbeStatus *)probeAvailability {
    Class configClass = Nil;
    Class assertionClass = Nil;
    NSString *detail = @"";
    BOOL ok = WeaveLoadFrameworkAndVerifyABI(&configClass, &assertionClass, &detail);
    BOOL loaded = ok || (dlopen(kMenuBarClientCorePath, RTLD_NOLOAD | RTLD_LOCAL) != NULL);
    return [[WeaveMenuBarAssessmentProbeStatus alloc] initWithFrameworkLoaded:loaded
                                                                abiCompatible:ok
                                                                       detail:detail];
}

+ (nullable WeaveMenuBarAssessmentToken *)activateAllowingBundleIdentifiers:(NSArray<NSString *> *)bundleIdentifiers
                                                                systemItems:(NSArray<NSNumber *> *)systemItems
                                                                 completion:(WeaveMenuBarAssessmentCompletion)completion {
    Class configClass = Nil;
    Class assertionClass = Nil;
    NSString *detail = @"";
    if (!WeaveLoadFrameworkAndVerifyABI(&configClass, &assertionClass, &detail)) {
        NSError *err = [NSError errorWithDomain:kWeaveMenuBarBridgeErrorDomain
                                           code:1
                                       userInfo:@{NSLocalizedDescriptionKey: detail}];
        if (completion) {
            completion(err);
        }
        return nil;
    }

    id<WeaveMBAssessmentModeConfiguration> config =
        [(id<WeaveMBAssessmentModeConfiguration>)[configClass alloc]
            initWithAllowedSystemItems:[systemItems copy]
              allowedBundleIdentifiers:[bundleIdentifiers copy]];
    if (!config) {
        NSError *err = [NSError errorWithDomain:kWeaveMenuBarBridgeErrorDomain
                                           code:2
                                       userInfo:@{NSLocalizedDescriptionKey: @"Failed to initialize MBAssessmentModeConfiguration"}];
        if (completion) {
            completion(err);
        }
        return nil;
    }

    id<WeaveMBAssessmentModeAssertion> assertion =
        (id<WeaveMBAssessmentModeAssertion>)[[assertionClass alloc] init];
    if (!assertion) {
        NSError *err = [NSError errorWithDomain:kWeaveMenuBarBridgeErrorDomain
                                           code:3
                                       userInfo:@{NSLocalizedDescriptionKey: @"Failed to initialize MBAssessmentModeAssertion"}];
        if (completion) {
            completion(err);
        }
        return nil;
    }

    WeaveMenuBarAssessmentToken *token = [[WeaveMenuBarAssessmentToken alloc] initWithAssertion:assertion];
    void (^handler)(NSError * _Nullable) = [completion copy];
    [assertion activateWithConfiguration:config completionHandler:^(NSError * _Nullable error) {
        if (handler) {
            handler(error);
        }
    }];
    return token;
}

@end
