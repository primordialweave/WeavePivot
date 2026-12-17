import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem

// MARK: - 7. Structured Data Formatter & Converter: JSON / Plist / YAML / CSV (`TBX-P1-07`)

struct ToolboxStructuredDataWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    @State private var isDropTargeted = false

    var body: some View {
        let srcBinding = Binding<String>(
            get: { store.structuredSourceFormat.displayName },
            set: { val in
                if let f = ToolboxStructuredFormat.allCases.first(where: { $0.displayName == val }) {
                    store.structuredSourceFormat = f
                }
            }
        )
        let dstBinding = Binding<String>(
            get: { store.structuredTargetFormat.displayName },
            set: { val in
                if let f = ToolboxStructuredFormat.allCases.first(where: { $0.displayName == val }) {
                    store.structuredTargetFormat = f
                }
            }
        )

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    JadeDropdown(
                        label: "JSON",
                        value: srcBinding,
                        options: ToolboxStructuredFormat.allCases.map(\.displayName),
                        height: 33,
                        radius: 16.5,
                        fontSize: 13.5,
                        fixedWidth: 96
                    )
                    JadeIcon(name: .arrowRight, size: 15, style: .duoJade)
                    JadeDropdown(
                        label: "YAML",
                        value: dstBinding,
                        options: ToolboxStructuredFormat.allCases.map(\.displayName),
                        height: 33,
                        radius: 16.5,
                        fontSize: 13.5,
                        fixedWidth: 96
                    )

                    JadePill(localize("toolbox.data.convert"), icon: .dataConvert, emphasis: .prominent, height: 33, horizontalPadding: 12) {
                        store.runConvertStructuredData()
                    }
                    JadePill(localize("toolbox.data.prettify"), icon: .jsonBraces, emphasis: .soft, height: 33, horizontalPadding: 11) {
                        store.runFormatJSON()
                    }
                    JadePill(localize("toolbox.data.minify"), icon: .minifyCode, emphasis: .soft, height: 33, horizontalPadding: 11) {
                        store.runMinifyJSON()
                    }

                    Toggle(localize("toolbox.data.sortKeys"), isOn: $store.structuredSortedKeys)
                        .toggleStyle(.jadeCheckbox)
                        .font(JadeTypography.caption)

                    Spacer(minLength: 0)

                    JadePill(localize("toolbox.action.pasteClipboard"), icon: .clipboard, emphasis: .soft, height: 32, horizontalPadding: 10) {
                        if let text = bridge.readClipboardText() {
                            store.structuredInput = text
                            if store.structuredSourceFormat == .json {
                                store.runFormatJSON()
                            } else {
                                store.runConvertStructuredData()
                            }
                        }
                    }
                }

                if let err = store.structuredError {
                    JadeActionBanner(tone: .error, message: err)
                }

                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            JadeSectionHeader(localize("toolbox.io.input"), showsRule: false)
                            Spacer()
                            JadePill(localize("toolbox.data.escape"), emphasis: .soft, height: 27, horizontalPadding: 9) {
                                store.structuredOutput = ToolboxStructuredDataService.escapeStringLiteral(store.structuredInput)
                                store.structuredError = nil
                            }
                            JadePill(localize("toolbox.data.unescape"), emphasis: .soft, height: 27, horizontalPadding: 9) {
                                store.structuredError = nil
                                do {
                                    store.structuredOutput = try ToolboxStructuredDataService.unescapeStringLiteral(store.structuredInput)
                                } catch {
                                    store.structuredError = error.localizedDescription
                                }
                            }
                        }
                        JadeTextArea(text: $store.structuredInput, monospaced: true, minHeight: 340)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity)
                    .jadeSurface(.card, radius: 16, selected: isDropTargeted)
                    .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                        ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                            guard let url = urls.first else { return }
                            Task {
                                guard let data = await Task.detached(priority: .userInitiated, operation: {
                                    try? Data(contentsOf: url)
                                }).value else { return }
                                let ext = url.pathExtension.lowercased()
                                if ext == "plist" {
                                    if let converted = try? ToolboxStructuredDataService.convertPlistFileData(data, to: .json) {
                                        store.structuredSourceFormat = .json
                                        store.structuredInput = converted
                                        store.structuredOutput = converted
                                        store.structuredError = nil
                                    }
                                } else if let str = String(data: data, encoding: .utf8) {
                                    switch ext {
                                    case "yaml", "yml": store.structuredSourceFormat = .yaml
                                    case "csv": store.structuredSourceFormat = .csv
                                    default: store.structuredSourceFormat = .json
                                    }
                                    store.structuredInput = str
                                    store.runConvertStructuredData()
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            JadeSectionHeader(localize("toolbox.io.output"), showsRule: false)
                            Spacer()
                            JadePill(localize("capture.action.copy"), icon: .copy, emphasis: .soft, height: 28, horizontalPadding: 10) {
                                bridge.copyText(store.structuredOutput)
                            }
                            .disabled(store.structuredOutput.isEmpty)

                            JadePill(localize("toolbox.action.saveDesk"), icon: .saveToDesk, emphasis: .soft, height: 28, horizontalPadding: 10) {
                                Task {
                                    if await store.publishTextToDesk(store.structuredOutput, title: store.structuredTargetFormat.displayName) != nil {
                                        bridge.showToast(localize("toolbox.toast.savedToDesk"), false)
                                    }
                                }
                            }
                            .disabled(store.structuredOutput.isEmpty)
                        }
                        JadeTextArea(text: .constant(store.structuredOutput), monospaced: true, minHeight: 340)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity)
                    .jadeSurface(.card, radius: 16)
                }
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
    }
}

// MARK: - 8. Universal Codec & Image <-> Data URI (`TBX-P1-08`)

struct ToolboxCodecWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    @State private var isDropTargeted = false

    var body: some View {
        let codecBinding = Binding<Int>(
            get: { ToolboxCodecKind.allCases.firstIndex(of: store.codecKind) ?? 0 },
            set: { idx in
                if ToolboxCodecKind.allCases.indices.contains(idx) {
                    store.codecKind = ToolboxCodecKind.allCases[idx]
                }
            }
        )

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                JadeSegmentedControl(
                    titles: [localize("toolbox.codec.mode.text"), localize("toolbox.codec.mode.imageDataURI")],
                    selection: $store.codecSelectedTab,
                    style: .gem,
                    height: 35,
                    fontSize: 13.5,
                    maxWidth: 280
                )

                if let err = store.codecError {
                    JadeActionBanner(tone: .error, message: err)
                }

                if store.codecSelectedTab == 0 {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            JadeSegmentedControl(
                                titles: ToolboxCodecKind.allCases.map(\.displayName),
                                selection: codecBinding,
                                style: .celadon,
                                height: 33,
                                fontSize: 13,
                                maxWidth: 470
                            )
                            Spacer(minLength: 0)
                            JadePill(localize("toolbox.codec.encode"), icon: .arrowRight, emphasis: .prominent, height: 33, horizontalPadding: 12) {
                                store.runEncodeCodec()
                            }
                            JadePill(localize("toolbox.codec.decode"), icon: .base64Decode, emphasis: .soft, height: 33, horizontalPadding: 12) {
                                store.runDecodeCodec()
                            }
                            JadePill(localize("toolbox.action.pasteClipboard"), icon: .clipboard, emphasis: .soft, height: 32, horizontalPadding: 10) {
                                if let text = bridge.readClipboardText() {
                                    store.codecInput = text
                                }
                            }
                        }

                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 8) {
                                JadeSectionHeader(localize("toolbox.io.input"), showsRule: false)
                                JadeTextArea(text: $store.codecInput, monospaced: true, minHeight: 280)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity)
                            .jadeSurface(.card, radius: 16)

                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    JadeSectionHeader(localize("toolbox.io.output"), showsRule: false)
                                    Spacer()
                                    JadePill(localize("toolbox.codec.swap"), icon: .swapHorizontal, emphasis: .soft, height: 28, horizontalPadding: 9) {
                                        let nextIn = store.codecOutput
                                        store.codecOutput = store.codecInput
                                        store.codecInput = nextIn
                                    }
                                    JadePill(localize("capture.action.copy"), icon: .copy, emphasis: .soft, height: 28, horizontalPadding: 10) {
                                        bridge.copyText(store.codecOutput)
                                    }
                                    .disabled(store.codecOutput.isEmpty)
                                }
                                JadeTextArea(text: .constant(store.codecOutput), monospaced: true, minHeight: 280)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity)
                            .jadeSurface(.card, radius: 16)
                        }
                    }
                } else {
                    HStack(alignment: .top, spacing: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                JadePill(localize("toolbox.image.choose"), icon: .image, emphasis: .soft, height: 33, horizontalPadding: 11) {
                                    Task { @MainActor in
                                        guard let url = await ToolboxFileDialogHelpers.chooseFiles(types: [.image], allowsMultiple: false).first else {
                                            return
                                        }
                                        guard let data = await Task.detached(priority: .userInitiated, operation: {
                                            try? Data(contentsOf: url)
                                        }).value else { return }
                                        store.codecImageDataURI = ToolboxCodecService.imageDataToDataURI(data, fileExtension: url.pathExtension)
                                        store.decodeCodecDataURI()
                                    }
                                }
                                ToolboxDeskImagePickerButton(
                                    title: localize("toolbox.action.pickFromDesk"),
                                    emptyTitle: localize("toolbox.desk.emptyImages"),
                                    assets: bridge.deskImageAssets()
                                ) { asset in
                                    Task {
                                        if let entry = await store.loadImageEntry(from: asset) {
                                            let ext = URL(fileURLWithPath: entry.name).pathExtension
                                            store.codecImageDataURI = ToolboxCodecService.imageDataToDataURI(entry.data, fileExtension: ext.isEmpty ? "png" : ext)
                                            store.decodeCodecDataURI()
                                        }
                                    }
                                }
                                Spacer()
                                JadePill(localize("toolbox.codec.decodeImage"), icon: .eye, emphasis: .prominent, height: 33, horizontalPadding: 12) {
                                    store.decodeCodecDataURI()
                                }
                            }

                            JadeTextArea(text: $store.codecImageDataURI, monospaced: true, minHeight: 230)

                            HStack(spacing: 8) {
                                JadePill(localize("capture.action.copy"), icon: .copy, emphasis: .soft, height: 31, horizontalPadding: 11) {
                                    bridge.copyText(store.codecImageDataURI)
                                }
                                .disabled(store.codecImageDataURI.isEmpty)

                                JadePill("HTML <img>", icon: .code, emphasis: .soft, height: 31, horizontalPadding: 11) {
                                    bridge.copyText("<img src=\"\(store.codecImageDataURI)\" alt=\"\" />")
                                }
                                .disabled(store.codecImageDataURI.isEmpty)
                                Spacer()
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity)
                        .jadeSurface(.card, radius: 16, selected: isDropTargeted)
                        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                            ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                                guard let first = urls.first else { return }
                                Task {
                                    guard let data = await Task.detached(priority: .userInitiated, operation: {
                                        try? Data(contentsOf: first)
                                    }).value else { return }
                                    store.codecImageDataURI = ToolboxCodecService.imageDataToDataURI(data, fileExtension: first.pathExtension)
                                    store.decodeCodecDataURI()
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                JadeSectionHeader(localize("toolbox.stitch.preview"), showsRule: false)
                                Spacer()
                                if let decoded = store.codecDecodedImage {
                                    Text("\(decoded.pixelWidth)×\(decoded.pixelHeight) · \(ToolboxByteFormatter.format(Int64(decoded.data.count)))")
                                        .font(JadeTypography.micro.monospacedDigit())
                                        .foregroundStyle(JadePalette.muted)
                                }
                            }

                            ZStack {
                                ToolboxDecodedDataImage(
                                    data: store.codecDecodedImage?.data,
                                    cacheKey: store.codecDecodedImage?.data
                                ) { nsImg in
                                    Image(nsImage: nsImg)
                                        .resizable()
                                        .scaledToFit()
                                        .padding(10)
                                } placeholder: {
                                    JadeIcon(name: .image, size: 34, style: .relief, useSemanticMaterial: true)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 230, maxHeight: 280)
                            .jadeSurface(.inset, radius: 14)

                            HStack(spacing: 8) {
                                Spacer()
                                JadePill(localize("capture.action.copy"), icon: .copy, emphasis: .soft, height: 32, horizontalPadding: 11) {
                                    if let decoded = store.codecDecodedImage,
                                       let cg = ToolboxImageStudioService.decodeCGImage(from: decoded.data) {
                                        bridge.copyImage(decoded.data, cg)
                                    }
                                }
                                .disabled(store.codecDecodedImage == nil)

                                JadePill(localize("toolbox.action.saveDesk"), icon: .saveToDesk, emphasis: .prominent, height: 32, horizontalPadding: 12) {
                                    guard let decoded = store.codecDecodedImage else { return }
                                    Task {
                                        if await store.publishBinaryAssetToDesk(
                                            data: decoded.data,
                                            filename: "Decoded.\(decoded.fileExtension)",
                                            fileExtension: decoded.fileExtension,
                                            kind: .image,
                                            fingerprintPrefix: "toolbox-datauri"
                                        ) != nil {
                                            bridge.showToast(localize("toolbox.toast.savedToDesk"), false)
                                        }
                                    }
                                }
                                .disabled(store.codecDecodedImage == nil)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: 360)
                        .jadeSurface(.card, radius: 16)
                    }
                }
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
    }
}

// MARK: - 9. 100% Offline JWT Inspector & Local HMAC Verifier (`TBX-P1-09`)

struct ToolboxJWTWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        JadeTagPill(title: localize("toolbox.jwt.offlineBadge"), icon: .shield, material: .imperialEmerald)
                        Spacer()
                        JadePill(localize("toolbox.action.pasteClipboard"), icon: .clipboard, emphasis: .soft, height: 31, horizontalPadding: 10) {
                            if let text = bridge.readClipboardText() {
                                store.jwtInput = text
                                store.decodeJWT()
                            }
                        }
                        JadePill(localize("toolbox.action.clear"), icon: .trash, emphasis: .destructiveSoft, height: 31, horizontalPadding: 10) {
                            store.jwtInput = ""
                            store.jwtSecret = ""
                            store.decodeJWT()
                        }
                    }

                    JadeTextArea(text: $store.jwtInput, monospaced: true, minHeight: 88)
                        .onChange(of: store.jwtInput) { _, _ in store.decodeJWT() }

                    HStack(spacing: 10) {
                        Text(localize("toolbox.jwt.secretLabel"))
                            .font(JadeTypography.captionMedium)
                            .foregroundStyle(JadePalette.secondaryInk)
                        JadeTextField(
                            placeholder: localize("toolbox.jwt.secretPlaceholder"),
                            text: $store.jwtSecret,
                            icon: .permissionKey,
                            monospaced: true,
                            height: 33
                        )
                        .frame(maxWidth: 460)
                        .onChange(of: store.jwtSecret) { _, _ in store.decodeJWT() }
                        Spacer(minLength: 0)
                    }
                }
                .padding(16)
                .jadeSurface(.card, radius: 18)

                if let err = store.jwtError {
                    JadeActionBanner(tone: .error, message: err)
                }

                if let decoded = store.jwtDecoded {
                    // Status Summary Bar
                    HStack(spacing: 10) {
                        JadeTagPill(title: decoded.algorithm, icon: .hashChecksum, material: .amberHoney)
                        JadeTagPill(title: decoded.tokenType, icon: .code, material: .lavenderViolet)
                        expiryBadge(decoded.expiryStatus)
                        signatureBadge(decoded.signatureStatus)
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .jadeSurface(.card, radius: 15)

                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                JadeSectionHeader(localize("toolbox.jwt.header"), showsRule: false)
                                Spacer()
                                JadeIconButton(icon: .copy, title: localize("capture.action.copy"), size: .small, standAlone: false) {
                                    bridge.copyText(decoded.headerJSON)
                                }
                            }
                            JadeTextArea(text: .constant(decoded.headerJSON), monospaced: true, minHeight: 160)
                        }
                        .padding(14)
                        .frame(maxWidth: 320)
                        .jadeSurface(.card, radius: 16)

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                JadeSectionHeader(localize("toolbox.jwt.payload"), showsRule: false)
                                Spacer()
                                JadeIconButton(icon: .copy, title: localize("capture.action.copy"), size: .small, standAlone: false) {
                                    bridge.copyText(decoded.payloadJSON)
                                }
                            }
                            JadeTextArea(text: .constant(decoded.payloadJSON), monospaced: true, minHeight: 160)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity)
                        .jadeSurface(.card, radius: 16)
                    }

                    if !decoded.claims.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            JadeSectionHeader(localize("toolbox.jwt.claimsTitle"), showsRule: true)
                            ForEach(decoded.claims) { claim in
                                HStack(spacing: 10) {
                                    Text(claim.key)
                                        .font(JadeTypography.code)
                                        .foregroundStyle(JadePalette.secondaryInk)
                                        .frame(width: 96, alignment: .leading)
                                    Text(claim.value)
                                        .font(JadeTypography.code)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    if let dateStr = claim.formattedDate {
                                        Text(dateStr)
                                            .font(JadeTypography.micro.monospacedDigit())
                                            .foregroundStyle(JadePalette.muted)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .jadeSurface(.inset, radius: 9)
                            }
                        }
                        .padding(16)
                        .jadeSurface(.card, radius: 18)
                    }
                }
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
    }

    @ViewBuilder
    private func expiryBadge(_ status: ToolboxJWTExpiryStatus) -> some View {
        switch status {
        case .valid(let remaining):
            StatusBadge(kind: .succeeded, text: "\(localize("toolbox.jwt.valid")) · \(ToolboxJWTService.formatDuration(remaining))")
        case .expired(let elapsed):
            StatusBadge(kind: .error, text: "\(localize("toolbox.jwt.expired")) · \(ToolboxJWTService.formatDuration(elapsed))")
        case .notYetValid(let startsIn):
            JadeTagPill(title: "\(localize("toolbox.jwt.notYetValid")) · \(ToolboxJWTService.formatDuration(startsIn))", icon: .clock, material: .amberHoney)
        case .noExpiry:
            JadeTagPill(title: localize("toolbox.jwt.noExpiry"), icon: .clock)
        }
    }

    @ViewBuilder
    private func signatureBadge(_ status: ToolboxJWTSignatureStatus) -> some View {
        switch status {
        case .notChecked:
            EmptyView()
        case .valid:
            StatusBadge(kind: .succeeded, text: localize("toolbox.jwt.sigValid"))
        case .invalid:
            StatusBadge(kind: .error, text: localize("toolbox.jwt.sigInvalid"))
        case .unsupportedAlgorithm(let alg):
            JadeTagPill(title: "\(alg) · \(localize("toolbox.jwt.sigHMACOnly"))", icon: .info, material: .blueWater)
        }
    }
}

// MARK: - 10. Offline Log & Text Privacy Redactor (`雾隐洗稿`, `TBX-P1-10`)

struct ToolboxTextRedactorWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    @State private var redactResult: ToolboxTextRedactionResult?

    private struct RedactTaskKey: Equatable {
        let input: String
        let categories: Set<ToolboxRedactCategory>
        let style: ToolboxRedactStyle
        let customPatterns: [String]
    }

    var body: some View {
        let styleBinding = Binding<Int>(
            get: { ToolboxRedactStyle.allCases.firstIndex(of: store.redactStyle) ?? 0 },
            set: { idx in
                if ToolboxRedactStyle.allCases.indices.contains(idx) {
                    store.redactStyle = ToolboxRedactStyle.allCases[idx]
                }
            }
        )
        let customPatterns = bridge.customSensitivePatterns()
        let taskKey = RedactTaskKey(
            input: store.redactInput,
            categories: store.redactCategories,
            style: store.redactStyle,
            customPatterns: customPatterns
        )
        let sanitizedText = redactResult?.sanitizedText ?? ""
        let totalRedacted = redactResult?.totalRedacted ?? 0
        let countsByCategory = redactResult?.countsByCategory ?? [:]

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        JadeSegmentedControl(
                            titles: ToolboxRedactStyle.allCases.map { localize($0.localizationKey) },
                            selection: styleBinding,
                            style: .gem,
                            height: 33,
                            fontSize: 13,
                            maxWidth: 320
                        )
                        Spacer()
                        if totalRedacted > 0 {
                            StatusBadge(kind: .succeeded, text: "\(totalRedacted) \(localize("toolbox.redact.hitsUnit"))")
                        }
                        JadePill(localize("toolbox.action.pasteClipboard"), icon: .clipboard, emphasis: .soft, height: 32, horizontalPadding: 10) {
                            if let text = bridge.readClipboardText() {
                                store.redactInput = text
                            }
                        }
                    }

                    HStack(spacing: 12) {
                        ForEach(ToolboxRedactCategory.allCases) { cat in
                            let count = countsByCategory[cat] ?? 0
                            let title = count > 0 ? "\(localize(cat.localizationKey)) (\(count))" : localize(cat.localizationKey)
                            Toggle(title, isOn: Binding(
                                get: { store.redactCategories.contains(cat) },
                                set: { enabled in
                                    if enabled { store.redactCategories.insert(cat) }
                                    else { store.redactCategories.remove(cat) }
                                }
                            ))
                            .toggleStyle(.jadeCheckbox)
                            .font(JadeTypography.caption)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .padding(14)
                .jadeSurface(.card, radius: 16)

                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        JadeSectionHeader(localize("toolbox.redact.rawInput"), showsRule: false)
                        JadeTextArea(text: $store.redactInput, monospaced: true, minHeight: 310)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity)
                    .jadeSurface(.card, radius: 16)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            JadeSectionHeader(localize("toolbox.redact.cleanOutput"), showsRule: false)
                            Spacer()
                            JadePill(localize("capture.action.copy"), icon: .copy, emphasis: .prominent, height: 29, horizontalPadding: 11) {
                                bridge.copyText(sanitizedText)
                            }
                            .disabled(sanitizedText.isEmpty)

                            JadePill(localize("toolbox.action.saveDesk"), icon: .saveToDesk, emphasis: .soft, height: 29, horizontalPadding: 10) {
                                Task {
                                    if await store.publishTextToDesk(sanitizedText, title: localize("toolbox.tool.redact.title")) != nil {
                                        bridge.showToast(localize("toolbox.toast.savedToDesk"), false)
                                    }
                                }
                            }
                            .disabled(sanitizedText.isEmpty)
                        }
                        JadeTextArea(text: .constant(sanitizedText), monospaced: true, minHeight: 310)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity)
                    .jadeSurface(.card, radius: 16)
                }
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
        .task(id: taskKey) {
            if taskKey.input.isEmpty {
                redactResult = nil
                return
            }
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            let computed = await Task.detached(priority: .userInitiated) {
                ToolboxTextRedactorService.redact(
                    taskKey.input,
                    categories: taskKey.categories,
                    style: taskKey.style,
                    customPatterns: taskKey.customPatterns
                )
            }.value
            guard !Task.isCancelled else { return }
            redactResult = computed
        }
    }
}

// MARK: - 11. QR & Barcode Generator / Offline Decoder (`TBX-P1-11`)

struct ToolboxQRBarcodeWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    @State private var modeIndex = 0
    @State private var inputTemplateIndex = 0
    @State private var isDropTargeted = false
    @State private var generatedCG: CGImage?
    @State private var generatedImage: NSImage?

    private struct BarcodeTaskKey: Equatable {
        let payload: String
        let symbology: ToolboxBarcodeSymbology
        let correctionLevel: ToolboxQRCorrectionLevel
        let foregroundHex: UInt32
    }

    private let colorSwatches: [(nameKey: String, hex: UInt32)] = [
        ("toolbox.qr.swatch.ink", 0x102924),
        ("toolbox.qr.swatch.emerald", 0x1E6B56),
        ("toolbox.qr.swatch.blue", 0x1F5678),
        ("toolbox.qr.swatch.cinnabar", 0x9B352D)
    ]

    private var effectivePayload: String {
        if inputTemplateIndex == 1 {
            guard !store.qrWiFiSSID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
            return ToolboxBarcodeService.buildWiFiPayload(
                ssid: store.qrWiFiSSID,
                password: store.qrWiFiPassword,
                security: store.qrWiFiSecurity,
                hidden: store.qrWiFiHidden
            )
        }
        return store.qrPayload
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                JadeSegmentedControl(
                    titles: [localize("toolbox.qr.mode.generate"), localize("toolbox.qr.mode.decode")],
                    selection: $modeIndex,
                    style: .gem,
                    height: 35,
                    fontSize: 13.5,
                    maxWidth: 240
                )

                if modeIndex == 0 {
                    generateSection
                } else {
                    decodeSection
                }
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
    }

    private var generateSection: some View {
        let symBinding = Binding<Int>(
            get: { ToolboxBarcodeSymbology.allCases.firstIndex(of: store.qrSymbology) ?? 0 },
            set: { idx in
                if ToolboxBarcodeSymbology.allCases.indices.contains(idx) {
                    store.qrSymbology = ToolboxBarcodeSymbology.allCases[idx]
                }
            }
        )
        let ecBinding = Binding<Int>(
            get: { ToolboxQRCorrectionLevel.allCases.firstIndex(of: store.qrCorrectionLevel) ?? 1 },
            set: { idx in
                if ToolboxQRCorrectionLevel.allCases.indices.contains(idx) {
                    store.qrCorrectionLevel = ToolboxQRCorrectionLevel.allCases[idx]
                }
            }
        )
        let barcodeTaskKey = BarcodeTaskKey(
            payload: effectivePayload,
            symbology: store.qrSymbology,
            correctionLevel: store.qrCorrectionLevel,
            foregroundHex: store.qrForegroundHex
        )

        return HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    JadeSegmentedControl(
                        titles: [localize("toolbox.qr.template.text"), "Wi-Fi"],
                        selection: $inputTemplateIndex,
                        style: .celadon,
                        height: 32,
                        fontSize: 13,
                        maxWidth: 190
                    )
                    JadeSegmentedControl(
                        titles: ToolboxBarcodeSymbology.allCases.map(\.displayName),
                        selection: symBinding,
                        style: .gem,
                        height: 32,
                        fontSize: 13,
                        maxWidth: 200
                    )
                    Spacer()
                }

                if inputTemplateIndex == 0 {
                    HStack {
                        Spacer()
                        JadePill(localize("toolbox.action.pasteClipboard"), icon: .clipboard, emphasis: .soft, height: 29, horizontalPadding: 10) {
                            if let text = bridge.readClipboardText() { store.qrPayload = text }
                        }
                    }
                    JadeTextArea(text: $store.qrPayload, monospaced: true, minHeight: 150)
                } else {
                    VStack(spacing: 10) {
                        JadeTextField(placeholder: "Wi-Fi SSID", text: $store.qrWiFiSSID, height: 34)
                        JadeTextField(placeholder: localize("toolbox.qr.wifiPassword"), text: $store.qrWiFiPassword, height: 34)
                        HStack(spacing: 10) {
                            JadeDropdown(
                                label: "WPA",
                                value: $store.qrWiFiSecurity,
                                options: ["WPA", "WEP", "nopass"],
                                height: 33,
                                radius: 16.5,
                                fontSize: 13,
                                fixedWidth: 110
                            )
                            Toggle(localize("toolbox.qr.wifiHidden"), isOn: $store.qrWiFiHidden)
                                .toggleStyle(.jadeCheckbox)
                                .font(JadeTypography.caption)
                            Spacer()
                        }
                    }
                }

                if store.qrSymbology == .qrCode {
                    HStack(spacing: 12) {
                        Text(localize("toolbox.qr.correction"))
                            .font(JadeTypography.captionMedium)
                            .foregroundStyle(JadePalette.secondaryInk)
                        JadeSegmentedControl(
                            titles: ToolboxQRCorrectionLevel.allCases.map(\.rawValue),
                            selection: ecBinding,
                            style: .celadon,
                            height: 30,
                            fontSize: 12.5,
                            maxWidth: 180
                        )
                        Spacer()
                    }
                }

                HStack(spacing: 8) {
                    ForEach(colorSwatches, id: \.hex) { swatch in
                        let selected = store.qrForegroundHex == swatch.hex
                        JadeColorSwatchButton(
                            color: Color(
                                red: Double((swatch.hex >> 16) & 0xFF) / 255.0,
                                green: Double((swatch.hex >> 8) & 0xFF) / 255.0,
                                blue: Double(swatch.hex & 0xFF) / 255.0
                            ),
                            selected: selected,
                            size: 24,
                            accessibilityLabel: localize(swatch.nameKey)
                        ) {
                            store.qrForegroundHex = swatch.hex
                        }
                    }
                    Spacer()
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .jadeSurface(.card, radius: 18)

            VStack(spacing: 12) {
                ZStack {
                    if let nsImg = generatedImage {
                        Image(nsImage: nsImg)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .padding(16)
                    } else {
                        JadeIcon(name: .qrCode, size: 42, style: .relief, useSemanticMaterial: true)
                    }
                }
                .frame(width: 270, height: 270)
                .jadeSurface(.inset, radius: 16)

                HStack(spacing: 8) {
                    JadePill(localize("capture.action.copy"), icon: .copy, emphasis: .soft, height: 33, horizontalPadding: 11) {
                        if let cg = generatedCG, let png = CaptureFlowImageService.encodePNG(cg) {
                            bridge.copyImage(png, cg)
                        }
                    }
                    .disabled(generatedCG == nil)

                    JadePill(localize("toolbox.action.pinScreen"), icon: .pinOnScreen, emphasis: .soft, height: 33, horizontalPadding: 11) {
                        if let cg = generatedCG { bridge.pinImage(cg) }
                    }
                    .disabled(generatedCG == nil)
                }

                HStack(spacing: 8) {
                    JadePill(localize("toolbox.action.saveDesk"), icon: .saveToDesk, emphasis: .soft, height: 33, horizontalPadding: 11) {
                        guard let cg = generatedCG, let png = CaptureFlowImageService.encodePNG(cg) else { return }
                        Task {
                            if await store.publishBinaryAssetToDesk(
                                data: png,
                                filename: "WeavePivot-QR.png",
                                fileExtension: "png",
                                kind: .image,
                                fingerprintPrefix: "toolbox-qr"
                            ) != nil {
                                bridge.showToast(localize("toolbox.toast.savedToDesk"), false)
                            }
                        }
                    }
                    .disabled(generatedCG == nil)

                    JadePill(localize("toolbox.action.exportFile"), icon: .export, emphasis: .prominent, height: 33, horizontalPadding: 12) {
                        guard let cg = generatedCG, let png = CaptureFlowImageService.encodePNG(cg) else { return }
                        Task { @MainActor in
                            switch await ToolboxFileDialogHelpers.saveData(png, defaultFilename: "WeavePivot-QR.png", allowedType: .png) {
                            case .saved:
                                bridge.showToast(localize("toolbox.toast.exported"), false)
                            case .cancelled:
                                break
                            case .failed(let message):
                                bridge.showToast(message, true)
                            }
                        }
                    }
                    .disabled(generatedCG == nil)
                }
            }
            .padding(16)
            .jadeSurface(.card, radius: 18)
        }
        .task(id: barcodeTaskKey) {
            if barcodeTaskKey.payload.isEmpty {
                generatedCG = nil
                generatedImage = nil
                return
            }
            let cg = await Task.detached(priority: .userInitiated) {
                ToolboxBarcodeService.generate(
                    payload: barcodeTaskKey.payload,
                    symbology: barcodeTaskKey.symbology,
                    correctionLevel: barcodeTaskKey.correctionLevel,
                    foregroundHex: barcodeTaskKey.foregroundHex,
                    backgroundHex: 0xFFFFFF,
                    pixelSize: 512
                )
            }.value
            guard !Task.isCancelled else { return }
            generatedCG = cg
            generatedImage = cg.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        }
    }

    private var decodeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                JadePill(localize("toolbox.image.choose"), icon: .image, emphasis: .soft, height: 34, horizontalPadding: 12) {
                    Task { @MainActor in
                        guard let url = await ToolboxFileDialogHelpers.chooseFiles(types: [.image], allowsMultiple: false).first else {
                            return
                        }
                        guard let data = await Task.detached(priority: .userInitiated, operation: {
                            try? Data(contentsOf: url)
                        }).value else { return }
                        await store.decodeBarcodes(from: data)
                    }
                }
                ToolboxDeskImagePickerButton(
                    title: localize("toolbox.action.pickFromDesk"),
                    emptyTitle: localize("toolbox.desk.emptyImages"),
                    assets: bridge.deskImageAssets()
                ) { asset in
                    Task {
                        if let entry = await store.loadImageEntry(from: asset) {
                            await store.decodeBarcodes(from: entry.data)
                        }
                    }
                }
                if store.isDecodingBarcode { JadeSpinner(size: 16) }
                Spacer()
            }

            if store.qrDecodedResults.isEmpty {
                ToolboxDropWell(
                    title: localize("toolbox.qr.decodeDropHint"),
                    icon: .qrCode,
                    isTargeted: isDropTargeted,
                    minHeight: 150
                )
            } else {
                ForEach(store.qrDecodedResults) { code in
                    HStack(spacing: 10) {
                        JadeTagPill(title: code.symbology.replacingOccurrences(of: "VNBarcodeSymbology", with: ""), icon: .qrCode)
                        Text(code.payload)
                            .font(JadeTypography.code)
                            .lineLimit(2)
                            .truncationMode(.middle)
                        Spacer()
                        if case .webURL(let url) = code.actionKind {
                            JadePill(localize("context.action.openURL"), icon: .openExternal, emphasis: .soft, height: 30, horizontalPadding: 10) {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        JadePill(localize("capture.action.copy"), icon: .copy, emphasis: .prominent, height: 30, horizontalPadding: 10) {
                            bridge.copyText(code.payload)
                        }
                    }
                    .padding(12)
                    .jadeSurface(.inset, radius: 12)
                }
            }
        }
        .padding(16)
        .jadeSurface(.card, radius: 18, selected: isDropTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            ToolboxFileDialogHelpers.handleDroppedFileURLs(providers) { urls in
                guard let first = urls.first else { return }
                Task {
                    guard let data = await Task.detached(priority: .userInitiated, operation: {
                        try? Data(contentsOf: first)
                    }).value else { return }
                    await store.decodeBarcodes(from: data)
                }
            }
        }
    }
}

// MARK: - 12. Color Workbench: 6 Formats + Eyedropper + WCAG/APCA + OKLCH Shades (`TBX-P1-12`)

struct ToolboxColorWorkbenchView: View {
    @Bindable var store: ArchiveConvertStore
    let bridge: ToolboxHostBridge
    let localize: (String) -> String

    private func swiftUIColor(_ rgba: WeaveRGBA) -> Color {
        Color(
            red: Double(rgba.red) / 255.0,
            green: Double(rgba.green) / 255.0,
            blue: Double(rgba.blue) / 255.0,
            opacity: rgba.alpha
        )
    }

    var body: some View {
        let formats = ToolboxColorWorkbenchService.allFormattedValues(for: store.colorRGBA)
        let contrast = ToolboxColorWorkbenchService.contrast(foreground: store.colorRGBA, background: store.colorContrastBG)
        let shades = ToolboxColorWorkbenchService.generateShades(for: store.colorRGBA)

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Primary Color Picker + 6-Format Readout Card
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 12) {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(swiftUIColor(store.colorRGBA))
                            .frame(height: 112)
                            .overlay {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(JadePalette.divider.opacity(0.24), lineWidth: 1)
                            }

                        HStack(spacing: 8) {
                            JadeTextField(
                                placeholder: "#4FB08E / oklch(...)",
                                text: Binding(
                                    get: { store.colorInput },
                                    set: { store.applyColorInput($0) }
                                ),
                                monospaced: true,
                                height: 34
                            )
                            JadePill(localize("toolbox.color.eyedropper"), icon: .eyedropper, emphasis: .prominent, height: 34, horizontalPadding: 12) {
                                pickScreenColor()
                            }
                        }

                        // Quick Nine-Jade Material Swatches
                        HStack(spacing: 7) {
                            ForEach(JadeMaterial.accentChoices, id: \.self) { mat in
                                let hex = hexFromColor(mat.spec.body)
                                JadeColorSwatchButton(
                                    color: mat.spec.body,
                                    selected: false,
                                    size: 22,
                                    accessibilityLabel: hex,
                                    tooltip: hex
                                ) {
                                    store.applyColorInput(hex)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: 340)
                    .jadeSurface(.card, radius: 18)

                    VStack(alignment: .leading, spacing: 8) {
                        JadeSectionHeader(localize("toolbox.color.formats"), showsRule: false)
                        ForEach(formats, id: \.option.id) { row in
                            HStack(spacing: 10) {
                                Text(row.option.shortLabel)
                                    .font(JadeTypography.captionMedium)
                                    .foregroundStyle(JadePalette.secondaryInk)
                                    .frame(width: 62, alignment: .leading)
                                Text(row.value)
                                    .font(JadeTypography.code)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                JadeIconButton(icon: .copy, title: localize("capture.action.copy"), size: .small, standAlone: false) {
                                    bridge.copyText(row.value)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .jadeSurface(.inset, radius: 10)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .jadeSurface(.card, radius: 18)
                }

                // Bottom Row: WCAG/APCA Contrast Meter + OKLCH 9-Step Shade Ramp
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            JadeSectionHeader(localize("toolbox.color.contrast"), showsRule: false)
                            Spacer()
                            JadePill(localize("toolbox.color.swap"), icon: .swapHorizontal, emphasis: .soft, height: 28, horizontalPadding: 10) {
                                let oldFG = store.colorRGBA
                                let oldBG = store.colorContrastBG
                                store.applyColorInput(AssetContextDetector.hexColorString(for: oldBG))
                                store.applyContrastBackgroundInput(AssetContextDetector.hexColorString(for: oldFG))
                            }
                        }

                        HStack(spacing: 8) {
                            Text(localize("toolbox.color.bgLabel"))
                                .font(JadeTypography.captionMedium)
                                .foregroundStyle(JadePalette.secondaryInk)
                            JadeTextField(
                                placeholder: "#FFFFFF",
                                text: Binding(
                                    get: { store.colorContrastBGInput },
                                    set: { store.applyContrastBackgroundInput($0) }
                                ),
                                monospaced: true,
                                height: 32
                            )
                            .frame(maxWidth: 160)
                            Spacer()
                            StatusBadge(
                                kind: contrast.passesAA ? .succeeded : .error,
                                text: "WCAG \(contrast.wcagFormatted) · \(contrast.wcagGrade)"
                            )
                            JadeTagPill(
                                title: "APCA \(contrast.apcaFormatted)",
                                material: contrast.passesAPCABody ? .imperialEmerald : .amberHoney
                            )
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(localize("toolbox.color.sampleHeading"))
                                .font(JadeTypography.panelTitle)
                            Text(localize("toolbox.color.sampleBody"))
                                .font(JadeTypography.body)
                        }
                        .foregroundStyle(swiftUIColor(store.colorRGBA))
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(swiftUIColor(store.colorContrastBG), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(JadePalette.divider.opacity(0.24), lineWidth: 1)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .jadeSurface(.card, radius: 18)

                    VStack(alignment: .leading, spacing: 10) {
                        JadeSectionHeader(localize("toolbox.color.shades"), showsRule: false)
                        VStack(spacing: 5) {
                            ForEach(shades) { shade in
                                JadeSelectableRow(
                                    shade.hex,
                                    selected: false,
                                    height: 30,
                                    radius: 8,
                                    fontSize: 12.5,
                                    horizontalPadding: 8,
                                    spacing: 10,
                                    action: { bridge.copyText(shade.hex) },
                                    leading: {
                                        HStack(spacing: 8) {
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .fill(swiftUIColor(shade.rgba))
                                                .frame(width: 34, height: 20)
                                                .overlay {
                                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                        .strokeBorder(JadePalette.divider.opacity(0.25), lineWidth: 0.6)
                                                }
                                            Text("\(shade.step)")
                                                .font(JadeTypography.micro.monospacedDigit())
                                                .foregroundStyle(JadePalette.muted)
                                                .frame(width: 30, alignment: .leading)
                                        }
                                    },
                                    trailing: {
                                        JadeIcon(name: .copy, size: 12, style: .duoJade)
                                    }
                                )
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: 270)
                    .jadeSurface(.card, radius: 18)
                }
            }
            .padding(18)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled(false)
        .clipped()
    }

    private func pickScreenColor() {
        let sampler = NSColorSampler()
        sampler.show { selected in
            guard let srgb = selected?.usingColorSpace(.sRGB) else { return }
            let r = UInt32(min(255, max(0, Int((srgb.redComponent * 255.0).rounded()))))
            let g = UInt32(min(255, max(0, Int((srgb.greenComponent * 255.0).rounded()))))
            let b = UInt32(min(255, max(0, Int((srgb.blueComponent * 255.0).rounded()))))
            let hex = String(format: "#%02X%02X%02X", r, g, b)
            Task { @MainActor in
                store.applyColorInput(hex)
            }
        }
    }

    private func hexFromColor(_ color: Color) -> String {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(color)
        let r = Int((min(1, max(0, ns.redComponent)) * 255).rounded())
        let g = Int((min(1, max(0, ns.greenComponent)) * 255).rounded())
        let b = Int((min(1, max(0, ns.blueComponent)) * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
