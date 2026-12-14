import Foundation
import UniformTypeIdentifiers
import XCTest
@testable import WeaveDesignSystem

final class JadeFileDialogTests: XCTestCase {
    func testOpenConfigurationMapsSelectionFlagsAndOptions() {
        let filesOnly = JadeFileDialogConfiguration.open(
            selection: .files,
            types: [.json],
            allowsMultiple: false,
            canCreateFolders: false,
            treatsPackagesAsFolders: false,
            prompt: "Choose JSON",
            message: "Pick a file"
        )
        XCTAssertFalse(filesOnly.isSavePanel)
        XCTAssertTrue(filesOnly.canChooseFiles)
        XCTAssertFalse(filesOnly.canChooseDirectories)
        XCTAssertFalse(filesOnly.allowsMultipleSelection)
        XCTAssertFalse(filesOnly.canCreateDirectories)
        XCTAssertFalse(filesOnly.treatsFilePackagesAsDirectories)
        XCTAssertEqual(filesOnly.allowedContentTypes, [.json])
        XCTAssertEqual(filesOnly.prompt, "Choose JSON")
        XCTAssertEqual(filesOnly.message, "Pick a file")
        XCTAssertNil(filesOnly.suggestedName)

        let foldersOnly = JadeFileDialogConfiguration.open(
            selection: .folders,
            canCreateFolders: true,
            treatsPackagesAsFolders: true
        )
        XCTAssertFalse(foldersOnly.isSavePanel)
        XCTAssertFalse(foldersOnly.canChooseFiles)
        XCTAssertTrue(foldersOnly.canChooseDirectories)
        XCTAssertTrue(foldersOnly.canCreateDirectories)
        XCTAssertTrue(foldersOnly.treatsFilePackagesAsDirectories)

        let filesAndFolders = JadeFileDialogConfiguration.open(
            selection: .filesAndFolders,
            allowsMultiple: true
        )
        XCTAssertTrue(filesAndFolders.canChooseFiles)
        XCTAssertTrue(filesAndFolders.canChooseDirectories)
        XCTAssertTrue(filesAndFolders.allowsMultipleSelection)
    }

    func testSaveConfigurationSetsSaveModeAndSuggestedName() {
        let saveConfig = JadeFileDialogConfiguration.save(
            suggestedName: "WeavePivot.png",
            types: [.png]
        )
        XCTAssertTrue(saveConfig.isSavePanel)
        XCTAssertFalse(saveConfig.canChooseFiles)
        XCTAssertFalse(saveConfig.canChooseDirectories)
        XCTAssertFalse(saveConfig.allowsMultipleSelection)
        XCTAssertTrue(saveConfig.canCreateDirectories)
        XCTAssertFalse(saveConfig.treatsFilePackagesAsDirectories)
        XCTAssertEqual(saveConfig.allowedContentTypes, [.png])
        XCTAssertEqual(saveConfig.suggestedName, "WeavePivot.png")
    }
}
