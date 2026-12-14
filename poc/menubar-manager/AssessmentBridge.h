#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface WPMBProbeResult : NSObject
@property (nonatomic, assign) BOOL frameworkLoaded;
@property (nonatomic, assign) BOOL configClassFound;
@property (nonatomic, assign) BOOL assertionClassFound;
@property (nonatomic, assign) BOOL abiMatched;
@property (nonatomic, copy) NSString *details;
@end

@interface WPMBAssessmentBridge : NSObject

+ (WPMBProbeResult *)probeAvailability;

/// Activates an assessment-mode assertion allowing only the specified bundle IDs and system item codes.
/// Returns the retained assertion token (must be passed to `invalidate:`) or nil if unavailable.
+ (nullable NSObject *)activateAllowingBundleIdentifiers:(NSArray<NSString *> *)bundleIdentifiers
                                             systemItems:(NSArray<NSNumber *> *)systemItems
                                              completion:(void (^)(NSError *_Nullable error))completion;

+ (void)invalidate:(nullable NSObject *)assertion;

@end

NS_ASSUME_NONNULL_END
