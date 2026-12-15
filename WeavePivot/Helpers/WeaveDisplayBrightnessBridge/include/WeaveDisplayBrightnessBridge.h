#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Callback invoked on main/system queue when built-in display brightness or keyboard backlight changes (`ADR-035`).
typedef void (^WeaveBrightnessChangeBlock)(float normalizedValue) NS_SWIFT_SENDABLE;

/// Isolated direct-distribution Objective-C bridge for Apple Silicon display brightness (`DisplayServices`)
/// and keyboard backlight (`CoreBrightness.KeyboardBrightnessClient`) with strict runtime ABI validation (`ADR-035`).
/// Zero private-framework symbols or `dlopen`/`dlsym` ever appear in Swift production code (`BKD-05`).
@interface WeaveDisplayBrightnessBridge : NSObject

/// Returns YES if built-in / main display brightness can be read and modified safely on this macOS version.
+ (BOOL)canControlDisplayBrightness:(CGDirectDisplayID)displayID;

/// Reads normalized display brightness in `[0.0, 1.0]`. Returns `-1.0` if unavailable.
+ (float)displayBrightnessForDisplay:(CGDirectDisplayID)displayID;

/// Sets normalized display brightness clamped to `[0.0, 1.0]`. Returns YES on success.
+ (BOOL)setDisplayBrightness:(float)brightness forDisplay:(CGDirectDisplayID)displayID;

/// Returns YES if a Mac keyboard backlight controller with verified ABI is present on this machine.
+ (BOOL)canControlKeyboardBacklight;

/// Reads normalized keyboard backlight brightness in `[0.0, 1.0]`. Returns `-1.0` if unavailable.
+ (float)keyboardBacklightBrightness;

/// Sets normalized keyboard backlight brightness clamped to `[0.0, 1.0]`. Returns YES on success.
+ (BOOL)setKeyboardBacklightBrightness:(float)brightness;

/// Starts observing live display brightness changes for `displayID` (returns an opaque token to stop later).
+ (nullable id)startObservingDisplayBrightnessForDisplay:(CGDirectDisplayID)displayID
                                                 onChange:(WeaveBrightnessChangeBlock)onChange;

/// Stops observing display brightness changes for the given token.
+ (void)stopObservingDisplayBrightness:(nullable id)token;

/// Starts observing live keyboard backlight changes (returns an opaque token to stop later).
+ (nullable id)startObservingKeyboardBacklightWithChange:(WeaveBrightnessChangeBlock)onChange;

/// Stops observing keyboard backlight changes for the given token.
+ (void)stopObservingKeyboardBacklight:(nullable id)token;

@end

NS_ASSUME_NONNULL_END
