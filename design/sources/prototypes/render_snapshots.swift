import AppKit
import Foundation
import WebKit

struct RenderJob: Decodable {
    let proto_id: String
    let html: String
    let png: String
    let width: Int
    let height: Int
}

let args = CommandLine.arguments
guard args.count >= 3 else {
    fputs("Usage: swift render_snapshots.swift <jobs.json> <designRoot>\n", stderr)
    exit(1)
}

let jobsData = try Data(contentsOf: URL(fileURLWithPath: args[1]))
let jobs = try JSONDecoder().decode([RenderJob].self, from: jobsData)
let designRootURL = URL(fileURLWithPath: args[2], isDirectory: true)

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

final class SnapshotRunner: NSObject, WKNavigationDelegate {
    let jobs: [RenderJob]
    let accessRoot: URL
    var index = 0
    var webView: WKWebView!

    init(jobs: [RenderJob], accessRoot: URL) {
        self.jobs = jobs
        self.accessRoot = accessRoot
        super.init()
    }

    func start() {
        renderNext()
    }

    private func renderNext() {
        guard index < jobs.count else {
            exit(0)
        }
        let job = jobs[index]
        let rect = NSRect(x: 0, y: 0, width: job.width, height: job.height)
        let config = WKWebViewConfiguration()
        webView = WKWebView(frame: rect, configuration: config)
        webView.navigationDelegate = self
        let htmlURL = URL(fileURLWithPath: job.html)
        webView.loadFileURL(htmlURL, allowingReadAccessTo: accessRoot)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let job = jobs[index]
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            let snap = WKSnapshotConfiguration()
            snap.rect = NSRect(x: 0, y: 0, width: job.width, height: job.height)
            snap.snapshotWidth = NSNumber(value: job.width)
            webView.takeSnapshot(with: snap) { image, err in
                guard let image = image,
                      let tiff = image.tiffRepresentation,
                      let rep = NSBitmapImageRep(data: tiff),
                      let pngData = rep.representation(using: .png, properties: [:]) else {
                    fputs("Snapshot failed for \(job.png): \(String(describing: err))\n", stderr)
                    exit(2)
                }
                do {
                    try pngData.write(to: URL(fileURLWithPath: job.png))
                    print("Rendered [\(self.index + 1)/\(self.jobs.count)] \(rep.pixelsWide)x\(rep.pixelsHigh) -> \((job.png as NSString).lastPathComponent)")
                    self.index += 1
                    self.renderNext()
                } catch {
                    fputs("Write failed: \(error)\n", stderr)
                    exit(3)
                }
            }
        }
    }
}

let runner = SnapshotRunner(jobs: jobs, accessRoot: designRootURL)
runner.start()
RunLoop.main.run()
