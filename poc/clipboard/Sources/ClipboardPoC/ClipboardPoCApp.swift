import AppKit
import ClipboardDomain
import ClipboardPlatform
import ClipboardStorage
import Darwin

@main
enum ClipboardPoCApp {
    @MainActor static func main() async {
        if CommandLine.arguments.count == 3, SyntheticCacheRestart.phases.contains(CommandLine.arguments[1]) {
            let ok = await SyntheticCacheRestart.run(phase: CommandLine.arguments[1],
                                                     root: URL(fileURLWithPath: CommandLine.arguments[2]))
            exit(ok ? 0 : 1)
        }
        guard CommandLine.arguments.count == 2, CommandLine.arguments[1] == "--self-test" else {
            // Only the isolated synthetic experiment is executable in this slice.
            // No general board is obtained even on malformed/unknown arguments.
            print("Usage: ClipboardPoC --self-test")
            exit(2)
        }
        let passed = await ClipboardExperiment.run()
        exit(passed ? 0 : 1)
    }
}
