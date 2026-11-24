import AppKit
import FusionDomain
import SwiftUI

struct Options {
    var smoke = false
    var renderDirectory: String?
    var hotkey = false
    var reduceMotion: Bool?
    var reduceTransparency: Bool?
    var detached = false
    var bloomDuration: TimeInterval = InkBloom.duration
    /// Seconds to sit idle with the real pointer sampler running, then report its cost.
    var idleProbe: Double?
    var frameProbe = false
    /// Seconds the frame probe waits before its first transition.
    var probeDelay: Double = 0.5
    /// Frame probe control: blocks the main thread this long at every "to-expanded" step, so a
    /// recording holds a stall of known length at a known place.
    var probeStallMs: Double = 0
    /// Adds one check that must fail, to prove a failed check reaches the exit code.
    var negativeControl = false
    /// Frame probe control: draw the body without its content.
    var outlineOnly = false
    /// Experiment: rasterise the ink mask off the main thread. Known to crash; never the default.
    var asyncInk = false

    static func parse(_ arguments: [String]) -> Options {
        var options = Options()
        var index = 1
        while index < arguments.count {
            switch arguments[index] {
            case "--smoke": options.smoke = true
            case "--hotkey": options.hotkey = true
            case "--reduce-motion": options.reduceMotion = true
            case "--reduce-transparency": options.reduceTransparency = true
            case "--detached": options.detached = true
            case "--frame-probe": options.frameProbe = true
            case "--negative-control": options.negativeControl = true
            case "--outline-only": options.outlineOnly = true
            case "--async-ink": options.asyncInk = true
            case "--lang" where index + 1 < arguments.count:
                index += 1 // Read by `T.chinese`.
            case "--idle-probe" where index + 1 < arguments.count:
                index += 1
                if let value = Double(arguments[index]), value >= 1, value <= 120 { options.idleProbe = value }
            case "--probe-stall-ms" where index + 1 < arguments.count:
                index += 1
                if let value = Double(arguments[index]), value >= 0, value <= 500 { options.probeStallMs = value }
            case "--probe-delay" where index + 1 < arguments.count:
                index += 1
                if let value = Double(arguments[index]), value >= 0.5, value <= 120 { options.probeDelay = value }
            case "--render" where index + 1 < arguments.count:
                index += 1
                options.renderDirectory = arguments[index]
            case "--bloom-ms" where index + 1 < arguments.count:
                index += 1
                if let value = Double(arguments[index]), value >= 0, value <= 1000 {
                    options.bloomDuration = value / 1000
                }
            default: break
            }
            index += 1
        }
        return options
    }
}

/// Inline bilingual strings. The product uses Localizable.xcstrings; this PoC ships no resources.
enum T {
    /// `--lang zh|en` pins the language so evidence does not depend on the machine's locale.
    static let chinese: Bool = {
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--lang"), index + 1 < arguments.count {
            return arguments[index + 1].hasPrefix("zh")
        }
        return (Locale.preferredLanguages.first ?? "zh").hasPrefix("zh")
    }()
    static func s(_ zh: String, _ en: String) -> String { chinese ? zh : en }
}

enum Palette {
    static let jade = Color(red: 0x67 / 255, green: 0xD0 / 255, blue: 0xB1 / 255)
    static let text = Color(red: 0xED / 255, green: 0xF6 / 255, blue: 0xF0 / 255)
    static let secondary = Color(red: 0x94 / 255, green: 0xAC / 255, blue: 0xA8 / 255)
    static let warning = Color(red: 1, green: 0xD6 / 255, blue: 0x0A / 255)
    static func obsidian(opaque: Bool) -> Color {
        Color(red: 11 / 255, green: 23 / 255, blue: 20 / 255).opacity(opaque ? 1 : 0.91)
    }
    static func obsidianDeep(opaque: Bool) -> Color {
        Color(red: 14 / 255, green: 30 / 255, blue: 26 / 255).opacity(opaque ? 1 : 0.88)
    }
}

enum Motion {
    /// ADR-012 tokens.
    static func animation(to state: IslandState, growing: Bool) -> Animation {
        guard growing else { return .easeIn(duration: 0.18) }
        switch state {
        case .awake: return .easeOut(duration: 0.15)
        case .expanded, .error: return .spring(duration: 0.28, bounce: 0.12)
        default: return .spring(duration: 0.22, bounce: 0.15)
        }
    }
    static let hoverWake: TimeInterval = 0.15
    static let leaveGrace: TimeInterval = 0.18
    static let completionHold: Duration = .milliseconds(600)
}

/// Synthetic content only. Nothing here is read from the pasteboard, the screen or disk.
enum SampleData {
    static let captureCommand = 100
    static let deskCommand = 101
    static let mistCommand = 102
    static let failureCommand = 103

    static let items: [SearchItem] = [
        SearchItem(id: 1, group: .clipboard, title: "func placement(for state: IslandState)", kindLabel: T.s("代码", "Code"), timeLabel: T.s("2 分钟前", "2 min ago")),
        SearchItem(id: 2, group: .clipboard, title: T.s("青玉主色 #67D0B1", "Jade primary #67D0B1"), kindLabel: T.s("文本", "Text"), timeLabel: T.s("5 分钟前", "5 min ago")),
        SearchItem(id: 3, group: .clipboard, title: "https://example.com/weave/notes", kindLabel: T.s("链接", "Link"), timeLabel: T.s("12 分钟前", "12 min ago")),
        SearchItem(id: 4, group: .clipboard, title: T.s("截图命名：Capture_日期_序号", "Capture naming: Capture_date_index"), kindLabel: T.s("文本", "Text"), timeLabel: T.s("1 小时前", "1 h ago")),
        SearchItem(id: 5, group: .clipboard, title: "let jade = Color(hex: 0x67D0B1)", kindLabel: T.s("代码", "Code"), timeLabel: T.s("昨天", "Yesterday")),
        SearchItem(id: 20, group: .desk, title: T.s("截图_架构评审.png", "Capture_architecture.png"), body: "capture architecture review", kindLabel: T.s("图片", "Image"), timeLabel: "1920×1080"),
        SearchItem(id: 21, group: .desk, title: T.s("视觉资产规范_V2.pdf", "Asset_guidelines_V2.pdf"), kindLabel: T.s("文件引用", "File reference"), timeLabel: "8.3 MB"),
        SearchItem(id: 22, group: .desk, title: T.s("青玉釉面参考.png", "Jade glaze reference.png"), kindLabel: T.s("图片", "Image"), timeLabel: "2400×1600"),
        SearchItem(id: captureCommand, group: .command, title: T.s("区域截图（模拟）", "Capture region (simulated)"), body: "capture screenshot jietu", kindLabel: T.s("命令", "Command")),
        SearchItem(id: deskCommand, group: .command, title: T.s("打开织台（模拟）", "Open Desk (simulated)"), body: "desk zhitai", kindLabel: T.s("命令", "Command")),
        SearchItem(id: mistCommand, group: .command, title: T.s("切换雾隐", "Toggle mist shield"), body: "mist privacy wuyin", kindLabel: T.s("命令", "Command")),
        SearchItem(id: failureCommand, group: .command, title: T.s("模拟权限失败", "Simulate permission failure"), body: "error fail", kindLabel: T.s("命令", "Command"))
    ]
}

/// Probe-only record of what the ink mask really drew in the live window. Off unless a check turns it on.
final class InkTrace: @unchecked Sendable {
    static let shared = InkTrace()
    private let lock = NSLock()
    private var enabled = false
    private var blurs: [Double] = []
    private var widths: [Double] = []

    func start() { lock.withLock { enabled = true; blurs = []; widths = [] } }
    func stop() -> (blurs: [Double], widths: [Double]) {
        lock.withLock { enabled = false; return (blurs, widths) }
    }
    /// One call per canvas draw, with the blur radius it used.
    func drew(blur: CGFloat) { lock.withLock { if enabled { blurs.append(Double(blur)) } } }
    /// One call per evaluation of the mask, with the outline width it was given.
    func evaluated(width: CGFloat) { lock.withLock { if enabled { widths.append(Double(width)) } } }
}

/// User plus system CPU seconds consumed by this process so far.
func cpuSeconds() -> Double {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1e6
        + Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1e6
}

/// High-water resident size. `ru_maxrss` is in bytes on macOS.
func peakResidentMegabytes() -> Double {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    return Double(usage.ru_maxrss) / 1_048_576
}

func uptime() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

func emit(_ fields: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]),
          let line = String(data: data, encoding: .utf8) else { return }
    print(line)
    fflush(stdout)
}
