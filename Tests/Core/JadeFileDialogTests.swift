import Foundation
import UniformTypeIdentifiers
import XCTest
@testable import WeaveDesignSystem

final class JadeFileDialogTests: XCTestCase {
    func testSaveNamesStayWithinChosenFolderAndPreserveContentType() {
        let policy = JadeFileDialogFileSystem.self
        XCTAssertNil(policy.saveName("../Example", types: [.png]))
        XCTAssertNil(policy.saveName("..", types: []))
        XCTAssertNil(policy.saveName("bad\nname", types: []))
        XCTAssertEqual(policy.saveName("织枢", types: [.png]), "织枢.png")
        XCTAssertEqual(policy.saveName("WeavePivot.PNG", types: [.png]), "WeavePivot.PNG")
        XCTAssertEqual(policy.saveName("WeavePivot.weaveflow", types: []), "WeavePivot.weaveflow")
        XCTAssertTrue(policy.isCompatible(.png, with: [.image]))
        XCTAssertFalse(policy.isCompatible(.pdf, with: [.image]))
    }

    func testSaveDestinationsRequireConfirmationForFilesAndRejectSymlinks() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("weave-file-dialog-\(UUID())", isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }

        let file = root.appendingPathComponent("existing.png")
        let missing = root.appendingPathComponent("missing.png")
        let link = root.appendingPathComponent("alias.png")
        try Data([0xA5]).write(to: file)
        try files.createSymbolicLink(at: link, withDestinationURL: file)

        let policy = JadeFileDialogFileSystem.self
        XCTAssertEqual(policy.destination(at: missing), .newFile)
        XCTAssertEqual(policy.destination(at: file), .existingFile)
        XCTAssertEqual(policy.destination(at: root), .unavailable)
        XCTAssertEqual(policy.destination(at: link), .unavailable)
        XCTAssertEqual(policy.openEntry(at: link, treatsPackagesAsFolders: false)?.url.path, link.path)

        let alias = root.appendingPathComponent("Finder alias")
        let bookmark = try file.bookmarkData(options: .suitableForBookmarkFile)
        try URL.writeBookmarkData(bookmark, to: alias)
        XCTAssertEqual(
            policy.openEntry(at: alias, treatsPackagesAsFolders: false)?.url.standardizedFileURL.path,
            file.standardizedFileURL.path
        )
    }

    func testFolderListingNavigatesOneLevelAndRespectsPackageMode() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("weave-file-dialog-\(UUID())", isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }
        let package = root.appendingPathComponent("Fixture.rtfd", isDirectory: true)
        let nestedFolder = root.appendingPathComponent("Example", isDirectory: true)
        try files.createDirectory(at: package, withIntermediateDirectories: false)
        try files.createDirectory(at: nestedFolder, withIntermediateDirectories: false)
        try Data().write(to: nestedFolder.appendingPathComponent("nested.png"))

        let policy = JadeFileDialogFileSystem.self
        let filesOnly = try policy.entries(at: root, treatsPackagesAsFolders: false)
        XCTAssertEqual(filesOnly.map(\.name), ["Example", "Fixture.rtfd"])
        XCTAssertFalse(try XCTUnwrap(filesOnly.first(where: { $0.name == "Fixture.rtfd" })).isFolder)
        let folderPackages = try policy.entries(at: root, treatsPackagesAsFolders: true)
        XCTAssertTrue(folderPackages.allSatisfy(\.isFolder))
    }
}
