#import "AssessmentBridge.h"

#import <dlfcn.h>
#import <objc/runtime.h>
#import <string.h>

static const char *const kMenuBarClientCorePath =
    "/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore";

@protocol WPMBAssessmentModeConfiguration <NSObject>
- (nullable instancetype)initWithAllowedSystemItems:(NSArray<NSNumber *> *)systemItems
                            allowedBundleIdentifiers:(NSArray<NSString *> *)bundleIdentifiers;
@end

@protocol WPMBAssessmentModeAssertion <NSObject>
- (void)activateWithConfiguration:(id<WPMBAssessmentModeConfiguration>)configuration
                completionHandler:(void (^)(NSError *_Nullable error))handler;
- (void)invalidate;
@end

@implementation WPMBProbeResult
@end

static NSString *MethodEncoding(Class cls, NSString *selector) {
    Method m = class_getInstanceMethod(cls, NSSelectorFromString(selector));
    if (m == NULL) { return @"<missing>"; }
    const char *enc = method_getTypeEncoding(m);
    return enc ? [NSString stringWithUTF8String:enc] : @"<null>";
}

static BOOL CheckMethod(Class cls, NSString *selector, const char *expected, NSMutableArray<NSString *> *notes) {
    NSString *actual = MethodEncoding(cls, selector);
    BOOL ok = [actual isEqualToString:[NSString stringWithUTF8String:expected]];
    [notes addObject:[NSString stringWithFormat:@"%@ => actual=%@ expected=%s (%@)",
                      selector, actual, expected, ok ? @"OK" : @"MISMATCH"]];
    return ok;
}

@implementation WPMBAssessmentBridge

+ (WPMBProbeResult *)probeAvailability {
    WPMBProbeResult *res = [[WPMBProbeResult alloc] init];
    NSMutableArray<NSString *> *notes = [NSMutableArray array];

    void *handle = dlopen(kMenuBarClientCorePath, RTLD_NOW | RTLD_LOCAL);
    res.frameworkLoaded = (handle != NULL);
    if (!res.frameworkLoaded) {
        const char *err = dlerror();
        res.details = [NSString stringWithFormat:@"dlopen failed: %s", err ? err : "unknown"];
        return res;
    }

    Class config = NSClassFromString(@"MBAssessmentModeConfiguration");
    Class assertion = NSClassFromString(@"MBAssessmentModeAssertion");
    res.configClassFound = (config != Nil);
    res.assertionClassFound = (assertion != Nil);

    if (config != Nil && assertion != Nil) {
        BOOL m1 = CheckMethod(config, @"initWithAllowedSystemItems:allowedBundleIdentifiers:", "@32@0:8@16@24", notes);
        BOOL m2 = CheckMethod(assertion, @"init", "@16@0:8", notes);
        BOOL m3 = CheckMethod(assertion, @"activateWithConfiguration:completionHandler:", "v32@0:8@16@?24", notes);
        BOOL m4 = CheckMethod(assertion, @"invalidate", "v16@0:8", notes);
        res.abiMatched = (m1 && m2 && m3 && m4);
    }

    res.details = [notes componentsJoinedByString:@"; "];
    return res;
}

+ (nullable NSObject *)activateAllowingBundleIdentifiers:(NSArray<NSString *> *)bundleIdentifiers
                                             systemItems:(NSArray<NSNumber *> *)systemItems
                                              completion:(void (^)(NSError *_Nullable))completion {
    WPMBProbeResult *probe = [self probeAvailability];
    if (!probe.abiMatched) {
        if (completion) {
            NSError *err = [NSError errorWithDomain:@"WPMBAssessmentBridge"
                                               code:1
                                           userInfo:@{NSLocalizedDescriptionKey: probe.details ?: @"ABI mismatch"}];
            completion(err);
        }
        return nil;
    }

    id<WPMBAssessmentModeConfiguration> config =
        [(id<WPMBAssessmentModeConfiguration>)[NSClassFromString(@"MBAssessmentModeConfiguration") alloc]
            initWithAllowedSystemItems:[systemItems copy]
              allowedBundleIdentifiers:[bundleIdentifiers copy]];
    if (config == nil) { return nil; }

    NSObject<WPMBAssessmentModeAssertion> *assertion =
        (NSObject<WPMBAssessmentModeAssertion> *)[[NSClassFromString(@"MBAssessmentModeAssertion") alloc] init];
    if (assertion == nil) { return nil; }

    [assertion activateWithConfiguration:config completionHandler:[completion copy]];
    return assertion;
}

+ (void)invalidate:(nullable NSObject *)assertion {
    if (assertion == nil || ![assertion respondsToSelector:@selector(invalidate)]) { return; }
    [(id<WPMBAssessmentModeAssertion>)assertion invalidate];
}

@end
