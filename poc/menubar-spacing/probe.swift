import AppKit
import ApplicationServices
import Foundation

// Isolated PoC probe for MB-P4-03: measures both NSStatusItem button/window
// frames and self-process AXExtrasMenuBar composited positions under current
// NSGlobalDomain NSStatusItemSpacing / NSStatusItemSelectionPadding.
// Does NOT mutate any system defaults, never kills or restarts any process,
// and exits automatically after sampling two temporary NSStatusItems.

@MainActor
final class StatusItemSpacingProbe: NSObject, NSApplicationDelegate {
    private var itemA: NSStatusItem?
    private var itemB: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let bar = NSStatusBar.system
        let a = bar.statusItem(withLength: NSStatusItem.variableLength)
        let b = bar.statusItem(withLength: NSStatusItem.variableLength)
        a.button?.title = "WP1"
        b.button?.title = "WP2"
        self.itemA = a
        self.itemB = b

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.sampleAndExit()
        }
    }

    private func readOwnAXExtrasFrames() -> [[String: Double]] {
        let appEl = AXUIElementCreateApplication(getpid())
        var extrasRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXExtrasMenuBarAttribute as CFString, &extrasRef) == .success,
              let extrasRef else {
            return []
        }
        // swiftlint:disable:next force_cast
        let barEl = extrasRef as! AXUIElement
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(barEl, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return []
        }
        return children.compactMap { child in
            var posRef: CFTypeRef?
            var sizeRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &posRef) == .success,
                  AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &sizeRef) == .success,
                  let posRef, let sizeRef else {
                return nil
            }
            var point = CGPoint.zero
            var size = CGSize.zero
            // swiftlint:disable:next force_cast
            AXValueGetValue(posRef as! AXValue, .cgPoint, &point)
            // swiftlint:disable:next force_cast
            AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
            return ["x": Double(point.x), "y": Double(point.y), "w": Double(size.width), "h": Double(size.height)]
        }
    }

    private func sampleAndExit() {
        let globalDomain = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain) ?? [:]
        let spacing = globalDomain["NSStatusItemSpacing"]
        let selectionPadding = globalDomain["NSStatusItemSelectionPadding"]

        let frameA = itemA?.button?.window?.frame ?? .zero
        let frameB = itemB?.button?.window?.frame ?? .zero
        let btnA = itemA?.button?.frame ?? .zero
        let btnB = itemB?.button?.frame ?? .zero
        let axFrames = readOwnAXExtrasFrames()

        let axGap: Double? = {
            guard axFrames.count >= 2 else { return nil }
            let sorted = axFrames.sorted { ($0["x"] ?? 0) < ($1["x"] ?? 0) }
            let left = sorted[0]
            let right = sorted[1]
            return (right["x"] ?? 0) - ((left["x"] ?? 0) + (left["w"] ?? 0))
        }()

        var payload: [String: Any] = [
            "osVersion": ProcessInfo.processInfo.operatingSystemVersionString,
            "nsStatusItemSpacing": spacing ?? "unset",
            "nsStatusItemSelectionPadding": selectionPadding ?? "unset",
            "itemAWindow": ["x": Double(frameA.minX), "w": Double(frameA.width)],
            "itemBWindow": ["x": Double(frameB.minX), "w": Double(frameB.width)],
            "itemAButtonWidth": Double(btnA.width),
            "itemBButtonWidth": Double(btnB.width),
            "axExtrasFrames": axFrames,
        ]
        if let axGap {
            payload["axGapBetweenItems"] = axGap
        }
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
           let json = String(data: data, encoding: .utf8) {
            print(json)
        }
        if let a = itemA { NSStatusBar.system.removeStatusItem(a) }
        if let b = itemB { NSStatusBar.system.removeStatusItem(b) }
        NSApplication.shared.terminate(nil)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = StatusItemSpacingProbe()
    app.delegate = delegate
    app.run()
}
