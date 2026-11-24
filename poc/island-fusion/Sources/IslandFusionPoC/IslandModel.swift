import FusionDomain
import Observation
import SwiftUI

@MainActor
@Observable
final class IslandModel {
    var context = IslandContext()
    var layout: IslandLayout
    var queryText = ""
    var hits: [SearchHit] = []
    var selection = 0
    var mist = false
    var bloomTrigger = 0
    var focusToken = 0
    var resultText = ""
    var reduceMotion = false
    var reduceTransparency = false
    var bloomDuration = InkBloom.duration
    /// Offscreen rendering pins the bloom instead of animating it.
    var fixedBloom: CGFloat?
    /// Offscreen outline studies draw the body alone.
    var contentHidden = false
    /// Experiment: rasterise the ink mask off the main thread. Known to crash; never the default.
    var asyncInk = false

    init(layout: IslandLayout) { self.layout = layout }
}

@MainActor
struct IslandActions {
    var tap: @MainActor () -> Void = {}
    var query: @MainActor (String) -> Void = { _ in }
    var choose: @MainActor (Int) -> Void = { _ in }
    var capture: @MainActor () -> Void = {}
    var collect: @MainActor () -> Void = {}
    var dismissError: @MainActor () -> Void = {}
}
