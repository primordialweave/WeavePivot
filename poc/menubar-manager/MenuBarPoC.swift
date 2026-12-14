import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

// MARK: - Helpers

func logLine(_ msg: String) {
    FileHandle.standardOutput.write(Data((msg + "\n").utf8))
}

func formatRect(_ rect: CGRect?) -> String {
    guard let r = rect else { return "nil" }
    return String(format: "(x=%.1f, y=%.1f, w=%.1f, h=%.1f, maxX=%.1f)", r.origin.x, r.origin.y, r.size.width, r.size.height, r.maxX)
}

func axCopyValue(_ element: AXUIElement, _ attr: String) -> CFTypeRef? {
    var value: CFTypeRef?
    let err = AXUIElementCopyAttributeValue(element, attr as CFString, &value)
    return err == .success ? value : nil
}

func axString(_ element: AXUIElement, _ attr: String) -> String? {
    axCopyValue(element, attr) as? String
}

func axChildren(_ element: AXUIElement) -> [AXUIElement] {
    (axCopyValue(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []
}

func axFrame(_ element: AXUIElement) -> CGRect? {
    var posRef: CFTypeRef?
    var sizeRef: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
          AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
          let posVal = posRef, let sizeVal = sizeRef,
          CFGetTypeID(posVal) == AXValueGetTypeID(),
          CFGetTypeID(sizeVal) == AXValueGetTypeID()
    else { return nil }
    var pt = CGPoint.zero
    var sz = CGSize.zero
    AXValueGetValue(posVal as! AXValue, .cgPoint, &pt)
    AXValueGetValue(sizeVal as! AXValue, .cgSize, &sz)
    return CGRect(origin: pt, size: sz)
}

func axPid(_ element: AXUIElement) -> pid_t {
    var pid: pid_t = 0
    AXUIElementGetPid(element, &pid)
    return pid
}

struct AXItemSummary {
    let role: String
    let subrole: String
    let title: String
    let description: String
    let identifier: String
    let ownerPID: pid_t
    let ownerBundle: String
    let frame: CGRect?
}

func inspectMenuBarAgentAX(maxDepth: Int = 5) -> (pid: pid_t?, items: [AXItemSummary], notes: [String]) {
    let apps = NSWorkspace.shared.runningApplications
    let agent = apps.first { $0.bundleIdentifier == "com.apple.MenuBarAgent" || $0.localizedName == "MenuBarAgent" || ($0.executableURL?.lastPathComponent == "MenuBarAgent") }
    guard let agent else {
        return (nil, [], ["MenuBarAgent not found via NSWorkspace; trying pgrep fallback"])
    }
    let pid = agent.processIdentifier
    let appElem = AXUIElementCreateApplication(pid)
    var notes: [String] = []
    var results: [AXItemSummary] = []

    var attrNames: CFArray?
    if AXUIElementCopyAttributeNames(appElem, &attrNames) == .success, let names = attrNames as? [String] {
        notes.append("MenuBarAgent(pid=\(pid)) top attrs: \(names.joined(separator: ", "))")
    } else {
        notes.append("MenuBarAgent(pid=\(pid)) AXUIElementCopyAttributeNames failed (AX trusted=\(AXIsProcessTrusted()))")
    }

    func walk(_ elem: AXUIElement, depth: Int) {
        if depth > maxDepth { return }
        let role = axString(elem, kAXRoleAttribute) ?? ""
        let subrole = axString(elem, kAXSubroleAttribute) ?? ""
        let title = axString(elem, kAXTitleAttribute) ?? ""
        let desc = axString(elem, kAXDescriptionAttribute) ?? ""
        let ident = axString(elem, kAXIdentifierAttribute) ?? ""
        let elemPID = axPid(elem)
        let ownerApp = NSRunningApplication(processIdentifier: elemPID)
        let bundle = ownerApp?.bundleIdentifier ?? ownerApp?.localizedName ?? "pid:\(elemPID)"
        let frame = axFrame(elem)

        if depth > 0 && (role == "AXMenuBarItem" || subrole == "AXMenuExtra" || !ident.isEmpty || elemPID != pid) {
            results.append(AXItemSummary(
                role: role,
                subrole: subrole,
                title: title,
                description: desc,
                identifier: ident,
                ownerPID: elemPID,
                ownerBundle: bundle,
                frame: frame
            ))
        }
        for child in axChildren(elem) {
            walk(child, depth: depth + 1)
        }
    }

    if let extrasBar = axCopyValue(appElem, "AXExtrasMenuBar"), CFGetTypeID(extrasBar) == AXUIElementGetTypeID() {
        notes.append("MenuBarAgent has AXExtrasMenuBar")
        walk(extrasBar as! AXUIElement, depth: 1)
    }
    if let windows = axCopyValue(appElem, kAXWindowsAttribute) as? [AXUIElement] {
        notes.append("MenuBarAgent AXWindows count=\(windows.count)")
        for w in windows {
            walk(w, depth: 1)
        }
    }
    if let children = axCopyValue(appElem, kAXChildrenAttribute) as? [AXUIElement] {
        notes.append("MenuBarAgent AXChildren count=\(children.count)")
        for c in children {
            walk(c, depth: 1)
        }
    }

    return (pid, results, notes)
}

func inspectAppExtrasMenuBars() -> [(bundle: String, pid: pid_t, count: Int, frames: [String])] {
    var out: [(String, pid_t, Int, [String])] = []
    for app in NSWorkspace.shared.runningApplications {
        let pid = app.processIdentifier
        let elem = AXUIElementCreateApplication(pid)
        guard let extrasRef = axCopyValue(elem, "AXExtrasMenuBar"),
              CFGetTypeID(extrasRef) == AXUIElementGetTypeID()
        else { continue }
        let children = axChildren(extrasRef as! AXUIElement)
        if !children.isEmpty {
            let frames = children.map { formatRect(axFrame($0)) }
            out.append((app.bundleIdentifier ?? app.localizedName ?? "pid:\(pid)", pid, children.count, frames))
        }
    }
    return out
}

// MARK: - Probes

@MainActor
final class PoCDelegate: NSObject, NSApplicationDelegate {
    let mode: String
    let extraArgs: [String]
    var retainedItems: [NSStatusItem] = []
    var activeAssertion: NSObject?

    init(mode: String, extraArgs: [String]) {
        self.mode = mode
        self.extraArgs = extraArgs
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        logLine("=== WeavePivot MenuBar Dual-Route PoC ===")
        logLine("Mode: \(mode)")
        logLine("BundleID: \(Bundle.main.bundleIdentifier ?? "<nil>") | Path: \(Bundle.main.bundlePath)")
        if let bid = Bundle.main.bundleIdentifier {
            let resolved = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid)?.path ?? "<not resolved by LS>"
            logLine("LaunchServices resolves \(bid) => \(resolved)")
        }
        logLine("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        logLine("AXIsProcessTrusted: \(AXIsProcessTrusted())")

        switch mode {
        case "--probe-env":
            runProbeEnv()
            NSApp?.terminate(nil)
        case "--test-spacer":
            runSpacerTest()
        case "--test-assessment":
            runAssessmentTest()
        default:
            logLine("Unknown mode. Use --probe-env | --test-spacer | --test-assessment")
            NSApp?.terminate(nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let assertion = activeAssertion {
            WPMBAssessmentBridge.invalidate(assertion)
            activeAssertion = nil
            logLine("[CLEANUP] Invalidated assessment assertion before exit.")
        }
        for item in retainedItems {
            NSStatusBar.system.removeStatusItem(item)
        }
        retainedItems.removeAll()
    }

    // MARK: Mode 1 — Environment, Displays, WindowList, AX, Private ABI

    func runProbeEnv() {
        logLine("\n--- 1. Display & Notch Geometry ---")
        for (idx, screen) in NSScreen.screens.enumerated() {
            let auxL = screen.auxiliaryTopLeftArea
            let auxR = screen.auxiliaryTopRightArea
            let hasNotch = (auxL != nil && auxR != nil)
            let notchW: CGFloat = (auxL != nil && auxR != nil) ? (auxR!.minX - auxL!.maxX) : 0
            logLine("Screen[\(idx)] \(screen.localizedName): frame=\(formatRect(screen.frame)) hasNotch=\(hasNotch) notchW=\(String(format: "%.1f", notchW)) auxLeft=\(formatRect(auxL)) auxRight=\(formatRect(auxR))")
        }

        logLine("\n--- 2. CGWindowList Menu Bar Layer (layer == 24 or 25) ---")
        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] {
            var count = 0
            for win in list {
                let layer = (win[kCGWindowLayer as String] as? Int) ?? 0
                if layer == 24 || layer == 25 {
                    count += 1
                    let owner = (win[kCGWindowOwnerName as String] as? String) ?? "?"
                    let wid = (win[kCGWindowNumber as String] as? Int) ?? 0
                    let name = (win[kCGWindowName as String] as? String) ?? ""
                    let boundsDict = win[kCGWindowBounds as String] as? [String: Any] ?? [:]
                    let x = (boundsDict["X"] as? Double) ?? 0
                    let y = (boundsDict["Y"] as? Double) ?? 0
                    let w = (boundsDict["Width"] as? Double) ?? 0
                    let h = (boundsDict["Height"] as? Double) ?? 0
                    if count <= 20 {
                        logLine(String(format: "  wid=%d layer=%d owner=%@ name='%@' rect=(%.1f, %.1f, %.1f, %.1f)", wid, layer, owner, name, x, y, w, h))
                    }
                }
            }
            logLine("Total menu/status layer windows: \(count)")
        }

        logLine("\n--- 3. Accessibility (MenuBarAgent + App AXExtrasMenuBar) ---")
        let agentInfo = inspectMenuBarAgentAX()
        for n in agentInfo.notes { logLine("  \(n)") }
        logLine("  MenuBarAgent discovered items: \(agentInfo.items.count)")
        for item in agentInfo.items.prefix(25) {
            logLine("    role=\(item.role) subrole=\(item.subrole) owner=\(item.ownerBundle)(pid=\(item.ownerPID)) id='\(item.identifier)' title='\(item.title)' desc='\(item.description)' frame=\(formatRect(item.frame))")
        }
        let appExtras = inspectAppExtrasMenuBars()
        logLine("  Per-App AXExtrasMenuBar apps with items: \(appExtras.count)")
        for entry in appExtras.prefix(20) {
            logLine("    \(entry.bundle)(pid=\(entry.pid)): count=\(entry.count) frames=\(entry.frames.joined(separator: ", "))")
        }

        logLine("\n--- 4. Private API ABI Probe (MenuBarClientCore, Read-Only) ---")
        let probe = WPMBAssessmentBridge.probeAvailability()
        logLine("  frameworkLoaded=\(probe.frameworkLoaded) configClassFound=\(probe.configClassFound) assertionClassFound=\(probe.assertionClassFound) abiMatched=\(probe.abiMatched)")
        logLine("  details: \(probe.details)")
    }

    // MARK: Mode 2 — Route B: Calibrated NSStatusItem Spacer

    func runSpacerTest() {
        logLine("\n--- Route B: Public NSStatusItem Spacer Calibration ---")
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            logLine("No screen found.")
            NSApp?.terminate(nil)
            return
        }
        let screenW = screen.frame.width
        let auxRightW = screen.auxiliaryTopRightArea?.width ?? screenW
        logLine(String(format: "Target screen: %@ width=%.1f auxRightWidth=%.1f", screen.localizedName, screenW, auxRightW))

        // Install anchor on the right, then spacer to its left, then decoy to the left of spacer
        let anchor = NSStatusBar.system.statusItem(withLength: 24)
        anchor.button?.title = "★"
        let spacer = NSStatusBar.system.statusItem(withLength: 24)
        spacer.button?.title = "│"
        let decoy = NSStatusBar.system.statusItem(withLength: 24)
        decoy.button?.title = "◆"
        retainedItems = [anchor, spacer, decoy]

        // Let WindowServer lay out initial frames
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            let baseAnchor = anchor.button?.window?.frame
            let baseSpacer = spacer.button?.window?.frame
            let baseDecoy = decoy.button?.window?.frame
            logLine("Initial frames:")
            logLine("  anchor: \(formatRect(baseAnchor)) visible=\(anchor.button?.window?.isVisible ?? false)")
            logLine("  spacer: \(formatRect(baseSpacer)) visible=\(spacer.button?.window?.isVisible ?? false)")
            logLine("  decoy : \(formatRect(baseDecoy)) visible=\(decoy.button?.window?.isVisible ?? false)")

            let baseSpacerMaxX = baseSpacer?.maxX ?? 0
            let probes: [CGFloat] = [24, 150, 300, 450, 600, 700, 750, 800, 850, 900, 1000, 1500, 5000, 10000]
            self.runSpacerSweep(
                index: 0,
                probes: probes,
                spacer: spacer,
                anchor: anchor,
                decoy: decoy,
                baseSpacerMaxX: baseSpacerMaxX,
                screenW: screenW
            )
        }
    }

    func runSpacerSweep(
        index: Int,
        probes: [CGFloat],
        spacer: NSStatusItem,
        anchor: NSStatusItem,
        decoy: NSStatusItem,
        baseSpacerMaxX: CGFloat,
        screenW: CGFloat
    ) {
        if index >= probes.count {
            // Run binary search between 24 and Int(screenW)
            logLine("\nRunning binary search for exact max honored spacer length...")
            self.runBinarySearch(
                low: 24,
                high: Int(screenW),
                best: 24,
                spacer: spacer,
                decoy: decoy,
                baseSpacerMaxX: baseSpacerMaxX
            )
            return
        }

        let len = probes[index]
        spacer.length = len
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self else { return }
            let sf = spacer.button?.window?.frame
            let df = decoy.button?.window?.frame
            let af = anchor.button?.window?.frame
            let maxXDelta = sf.map { abs($0.maxX - baseSpacerMaxX) } ?? 9999
            let honored = (sf != nil && maxXDelta < 40)
            let decoyHidden = (df == nil || (df!.origin.x < (NSScreen.main?.auxiliaryTopRightArea?.minX ?? 0) - 2) || (df!.maxX > screenW + 10))
            logLine(String(
                format: "  len=%7.1f | spacer=%@ (ΔmaxX=%6.1f => %@) | decoy=%@ (pushed=%@) | anchor.minX=%.1f",
                len,
                formatRect(sf),
                maxXDelta,
                honored ? "LAID_OUT" : "EJECTED ",
                formatRect(df),
                decoyHidden ? "YES" : "NO ",
                af?.minX ?? -1
            ))
            self.runSpacerSweep(
                index: index + 1,
                probes: probes,
                spacer: spacer,
                anchor: anchor,
                decoy: decoy,
                baseSpacerMaxX: baseSpacerMaxX,
                screenW: screenW
            )
        }
    }

    func runBinarySearch(
        low: Int,
        high: Int,
        best: Int,
        spacer: NSStatusItem,
        decoy: NSStatusItem,
        baseSpacerMaxX: CGFloat
    ) {
        if low > high {
            spacer.length = CGFloat(best)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard let self else { return }
                let sf = spacer.button?.window?.frame
                let df = decoy.button?.window?.frame
                logLine("\n[RESULT Route B] Calibrated max honored length = \(best) pt")
                logLine("  spacer frame at \(best)pt: \(formatRect(sf))")
                logLine("  decoy  frame at \(best)pt: \(formatRect(df))")

                // Test dual-spacer relay: add a second spacer of same length to see if MenuBarAgent keeps both
                let spacer2 = NSStatusBar.system.statusItem(withLength: CGFloat(best))
                spacer2.button?.title = "┆"
                self.retainedItems.append(spacer2)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    let s1 = spacer.button?.window?.frame
                    let s2 = spacer2.button?.window?.frame
                    let d2 = decoy.button?.window?.frame
                    logLine("  Dual-spacer test (2 x \(best)pt): spacer1=\(formatRect(s1)) spacer2=\(formatRect(s2)) decoy=\(formatRect(d2))")
                    // Restore cleanly
                    spacer.length = NSStatusItem.variableLength
                    spacer2.length = NSStatusItem.variableLength
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        logLine("  Restored spacer frame: \(formatRect(spacer.button?.window?.frame))")
                        NSApp?.terminate(nil)
                    }
                }
            }
            return
        }

        let mid = (low + high) / 2
        spacer.length = CGFloat(mid)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self else { return }
            let sf = spacer.button?.window?.frame
            let maxXDelta = sf.map { abs($0.maxX - baseSpacerMaxX) } ?? 9999
            let honored = (sf != nil && maxXDelta < 40)
            if honored {
                self.runBinarySearch(low: mid + 1, high: high, best: mid, spacer: spacer, decoy: decoy, baseSpacerMaxX: baseSpacerMaxX)
            } else {
                self.runBinarySearch(low: low, high: mid - 1, best: best, spacer: spacer, decoy: decoy, baseSpacerMaxX: baseSpacerMaxX)
            }
        }
    }

    // MARK: Mode 3 — Route A: MenuBarClientCore Assessment Mode

    func runAssessmentTest() {
        logLine("\n--- Route A: MenuBarClientCore Assessment Mode Test ---")
        let selfItem = NSStatusBar.system.statusItem(withLength: 36)
        selfItem.button?.title = "PoC"
        retainedItems = [selfItem]

        let selfBundle = Bundle.main.bundleIdentifier ?? "com.primordialweave.menubar-poc"
        // Build allowlist: keep Apple items + ourselves ONLY (temporarily hides other third-party icons for 1.5s)
        let allowedBundles: [String] = [selfBundle]
        let thirdParty = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier).filter {
            !$0.hasPrefix("com.apple.") && $0 != selfBundle
        }
        let uniqueThirdParty = Array(Set(thirdParty)).sorted()
        logLine("Allowlist: [\(selfBundle)] | Excluding \(uniqueThirdParty.count) third-party running apps for 1.5s hold")

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            let beforeSelf = selfItem.button?.window?.frame
            let beforeVisible = selfItem.button?.window?.isVisible ?? false
            let beforeAXCount = inspectMenuBarAgentAX().items.count
            logLine("BEFORE activation: selfItem=\(formatRect(beforeSelf)) visible=\(beforeVisible) MenuBarAgentAXItems=\(beforeAXCount)")

            // Allow all system items (0...255) matching CapyBar's SystemItems.allowAll
            // (0=battery, 1=Bluetooth, 2=clock, 3=displays, 4=keyboard, 5=sound, 6=Wi-Fi, 7=mirroring, 8=Control Center)
            let systemItems: [NSNumber] = (0...255).map { NSNumber(value: $0) }
            let inApplications = Bundle.main.bundlePath.hasPrefix("/Applications/")
            logLine("Install path check: inApplications=\(inApplications) bundlePath=\(Bundle.main.bundlePath)")
            let token = WPMBAssessmentBridge.activateAllowingBundleIdentifiers(allowedBundles, systemItems: systemItems) { error in
                DispatchQueue.main.async {
                    if let error {
                        logLine("Activation callback ERROR: domain=\((error as NSError).domain) code=\((error as NSError).code) desc=\(error.localizedDescription)")
                    } else {
                        logLine("Activation callback SUCCESS (error == nil)")
                    }
                }
            }
            self.activeAssertion = token
            logLine("activateAllowingBundleIdentifiers returned token=\(token != nil ? "non-nil" : "nil")")

            // Observe during hold
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                guard let self else { return }
                let duringSelf = selfItem.button?.window?.frame
                let duringVisible = selfItem.button?.window?.isVisible ?? false
                let duringAX = inspectMenuBarAgentAX()
                let selfVisibleInAX = duringAX.items.contains { $0.ownerBundle == selfBundle }
                logLine("DURING hold (+1.0s): selfItem=\(formatRect(duringSelf)) visible=\(duringVisible) MenuBarAgentAXItems=\(duringAX.items.count) selfInAX=\(selfVisibleInAX)")

                // Immediately restore (fail-open verification)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                    guard let self else { return }
                    WPMBAssessmentBridge.invalidate(self.activeAssertion)
                    self.activeAssertion = nil
                    logLine("Called invalidate() at +1.6s")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                        let afterSelf = selfItem.button?.window?.frame
                        let afterVisible = selfItem.button?.window?.isVisible ?? false
                        let afterAXCount = inspectMenuBarAgentAX().items.count
                        logLine("AFTER invalidate (+2.2s): selfItem=\(formatRect(afterSelf)) visible=\(afterVisible) MenuBarAgentAXItems=\(afterAXCount)")
                        NSApp?.terminate(nil)
                    }
                }
            }
        }
    }
}

// MARK: - Entry Point

let args = Array(CommandLine.arguments.dropFirst())
let mode = args.first ?? "--probe-env"
MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = PoCDelegate(mode: mode, extraArgs: Array(args.dropFirst()))
    app.delegate = delegate
    app.run()
}
