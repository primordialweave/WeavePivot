#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Result of probing `MenuBarClientCore.framework` availability and Objective-C ABI compatibility.
/// See ADR-033: strictly isolated direct-distribution adapter; never invoked unless explicitly opted in.
@interface WeaveMenuBarAssessmentProbeStatus : NSObject

@property (nonatomic, readonly) BOOL frameworkLoaded;
@property (nonatomic, readonly) BOOL abiCompatible;
@property (nonatomic, copy, readonly) NSString *detail;

- (instancetype)initWithFrameworkLoaded:(BOOL)frameworkLoaded
                          abiCompatible:(BOOL)abiCompatible
                                 detail:(NSString *)detail NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@end

/// Opaque handle retaining an active `MBAssessmentModeAssertion`.
/// Guarantees fail-open cleanup on explicit `-invalidate` or `-dealloc`.
@interface WeaveMenuBarAssessmentToken : NSObject

@property (nonatomic, readonly, getter=isValid) BOOL valid;

- (void)invalidate;

@end

/// Completion block invoked by `MenuBarClientCore` on its private XPC reply queue
/// (or synchronously on the caller's thread when preflight fails).
typedef void (^WeaveMenuBarAssessmentCompletion)(NSError * _Nullable error) NS_SWIFT_SENDABLE;

/// Isolated Objective-C adapter for `MenuBarClientCore.framework` (`ADR-033`).
/// All dynamic framework loading and runtime ABI validation remain strictly confined to this translation unit.
@interface WeaveMenuBarAssessmentBridge : NSObject

/// Probes whether `MenuBarClientCore.framework` can be loaded and all expected Objective-C selectors
/// match verified type encodings on the current macOS build.
+ (WeaveMenuBarAssessmentProbeStatus *)probeAvailability;

/// Activates an assessment-mode assertion allowing only `bundleIdentifiers` and `systemItems` (`0...255`).
/// Returns `nil` and invokes `completion` with an error if the framework or ABI check fails.
/// `completion` may be called on an arbitrary background XPC queue (`MenuBarClientCore.VisibilityRestrictionAssertion`).
+ (nullable WeaveMenuBarAssessmentToken *)activateAllowingBundleIdentifiers:(NSArray<NSString *> *)bundleIdentifiers
                                                                systemItems:(NSArray<NSNumber *> *)systemItems
                                                                 completion:(WeaveMenuBarAssessmentCompletion)completion;

@end

NS_ASSUME_NONNULL_END
