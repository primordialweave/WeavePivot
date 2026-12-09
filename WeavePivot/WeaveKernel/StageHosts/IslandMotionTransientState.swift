import CoreGraphics
import Observation

/// Isolated high-frequency transient animation slice for Weave Island 2.0 (`ADR-024`).
/// Observed exclusively by the outer shell & specular rim layer so 120 Hz gesture stretches,
/// cursor specular tracking, and swallow impulses NEVER trigger body diffs inside Shelf/Search/Hub views.
@MainActor
@Observable
final class IslandMotionTransientState {
    /// Interactive vertical rubber-band stretch offset (`+` pull down, `-` upward push compression).
    var pullDeltaY: CGFloat = 0
    /// Volume-conserving horizontal waist pinch (`-` during pull) or gentle bloom (`+` during upward squash).
    var pullWidthDelta: CGFloat = 0
    /// Interactive horizontal two-finger compartment scrub offset (`pt`) while swiping in `.expanded` (`MOTION_STANDARD V2.0`).
    var swipeScrubOffset: CGFloat = 0
    /// Liquid Swallow vertical impulse (`+3.5 pt` pre-arrival receptive dip -> `-3.0 pt` impact squash -> `0`).
    var swallowHeightDelta: CGFloat = 0
    /// Normalized `0...1` cursor X along the open island body for interactive jade specular rim tracking (`nil` when idle/dormant).
    var cursorSpecularX: CGFloat? = nil
    /// Monotonic token triggering native 120 Hz SwiftUI `Animatable` Jade Ripple (zero polling timers).
    var rippleToken: UInt64 = 0

    func resetInteractiveTransients() {
        pullDeltaY = 0
        pullWidthDelta = 0
        swipeScrubOffset = 0
        cursorSpecularX = nil
    }
}
