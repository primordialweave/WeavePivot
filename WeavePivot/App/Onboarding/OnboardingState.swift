import CoreGraphics
import Foundation
import Observation
import WeaveDesignSystem
import WeaveKernelCore
import WeavePluginKit

// MARK: - Onboarding Acts & Pure Geometry

/// The four interactive acts of WeavePivot's "Celadon Unboxing" first-launch experience.
enum OnboardingAct: Int, CaseIterable, Identifiable, Sendable {
    case tuneJade = 0
    case wakeIsland = 1
    case setStage = 2
    case privacyPact = 3

    var id: Int { rawValue }

    var indexNumber: Int { rawValue + 1 }

    var icon: JadeIconName {
        switch self {
        case .tuneJade: .jadeMaterial
        case .wakeIsland: .weaveIsland
        case .setStage: .workspaceProfiles
        case .privacyPact: .shield
        }
    }

    var badgeTitleKey: String {
        switch self {
        case .tuneJade: "onboarding.act1.badge"
        case .wakeIsland: "onboarding.act2.badge"
        case .setStage: "onboarding.act3.badge"
        case .privacyPact: "onboarding.act4.badge"
        }
    }

    var previous: OnboardingAct? {
        OnboardingAct(rawValue: rawValue - 1)
    }

    var next: OnboardingAct? {
        OnboardingAct(rawValue: rawValue + 1)
    }
}

/// Pure, deterministic window-frame math clamping the fixed-size landscape onboarding shell
/// cleanly across standard displays and compact `1024×768` screens.
enum OnboardingGeometry {
    static let idealSize = CGSize(width: 860, height: 590)
    static let minimumSize = CGSize(width: 720, height: 500)
    static let screenMargin: CGFloat = 24

    static func centeredFrame(in visibleFrame: CGRect) -> CGRect {
        let maxW = max(320, visibleFrame.width - screenMargin * 2)
        let maxH = max(320, visibleFrame.height - screenMargin * 2)
        let width = min(idealSize.width, maxW)
        let height = min(idealSize.height, maxH)
        let x = visibleFrame.midX - width * 0.5
        // Slightly above optical center so the user's eye naturally connects to the top Island.
        let y = visibleFrame.midY - height * 0.48
        let clampedX = min(max(visibleFrame.minX + screenMargin, x), max(visibleFrame.minX + screenMargin, visibleFrame.maxX - width - screenMargin))
        let clampedY = min(max(visibleFrame.minY + screenMargin, y), max(visibleFrame.minY + screenMargin, visibleFrame.maxY - height - screenMargin))
        return CGRect(x: clampedX.rounded(), y: clampedY.rounded(), width: width.rounded(), height: height.rounded())
    }
}

/// Curated capability descriptor for Act 3's three-card `WorkspaceProfile` selector.
struct OnboardingProfileCardSpec: Identifiable, Sendable {
    let profile: WorkspaceProfile
    let icon: JadeIconName
    let tagKeys: [String]

    var id: String { profile.rawValue }

    static let featured: [OnboardingProfileCardSpec] = [
        OnboardingProfileCardSpec(
            profile: .allRound,
            icon: .workspaceProfiles,
            tagKeys: ["onboarding.act3.tag.island", "onboarding.act3.tag.desk", "onboarding.act3.tag.clipboard"]
        ),
        OnboardingProfileCardSpec(
            profile: .coding,
            icon: .code,
            tagKeys: ["onboarding.act3.tag.clipboard", "onboarding.act3.tag.flow", "onboarding.act3.tag.toolbox"]
        ),
        OnboardingProfileCardSpec(
            profile: .visualCapture,
            icon: .capture,
            tagKeys: ["onboarding.act3.tag.capture", "onboarding.act3.tag.desk", "onboarding.act3.tag.flow"]
        ),
    ]
}

// MARK: - Observable Onboarding Session State

@MainActor
@Observable
final class OnboardingModel {
    static let curatedMaterials: [JadeMaterial] = [
        .imperialEmerald,
        .celadonJade,
        .muttonFatWhite,
        .blueWater,
        .amberHoney,
        .obsidianInk,
    ]

    static let featuredPermissions: [OSPermissionKind] = [
        .accessibility,
        .screenRecording,
        .pasteboardRead,
    ]

    var currentAct: OnboardingAct = .tuneJade
    var transitionDirection: Int = 1

    // Act 1
    var hasTunedAppearance: Bool = false

    // Act 2
    var hasPhysicalNotch: Bool = false
    var islandAwakened: Bool = false
    var welcomeCardDelivered: Bool = false
    var isDeliveringWelcomeCard: Bool = false

    // Act 3
    var selectedProfile: WorkspaceProfile = .allRound
    var testedWeftShortcut: Bool = false
    var testedCaptureShortcut: Bool = false
    var recordingAction: GlobalShortcutAction?
    var shortcutFeedbackText: String?

    // Act 4
    var permissionSnapshot: LivePermissionSnapshot = LivePermissionSnapshot()
    var launchAtLoginEnabled: Bool = false
    var isCompleting: Bool = false

    var isReplaySession: Bool = false

    func reset(
        hasPhysicalNotch: Bool,
        activeProfile: WorkspaceProfile?,
        launchAtLoginEnabled: Bool,
        isReplay: Bool
    ) {
        currentAct = .tuneJade
        transitionDirection = 1
        hasTunedAppearance = false
        self.hasPhysicalNotch = hasPhysicalNotch
        islandAwakened = false
        welcomeCardDelivered = false
        isDeliveringWelcomeCard = false
        selectedProfile = activeProfile ?? .allRound
        testedWeftShortcut = false
        testedCaptureShortcut = false
        recordingAction = nil
        shortcutFeedbackText = nil
        self.launchAtLoginEnabled = launchAtLoginEnabled
        isCompleting = false
        isReplaySession = isReplay
    }

    @discardableResult
    func goNext() -> Bool {
        guard let next = currentAct.next else { return false }
        transitionDirection = 1
        currentAct = next
        return true
    }

    @discardableResult
    func goPrevious() -> Bool {
        guard let previous = currentAct.previous else { return false }
        transitionDirection = -1
        currentAct = previous
        return true
    }

    func jump(to act: OnboardingAct) {
        guard act != currentAct else { return }
        transitionDirection = act.rawValue > currentAct.rawValue ? 1 : -1
        currentAct = act
    }

    func markIslandAwakened() {
        guard !islandAwakened else { return }
        islandAwakened = true
    }
}
