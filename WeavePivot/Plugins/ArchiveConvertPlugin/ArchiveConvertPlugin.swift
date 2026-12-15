import CoreGraphics
import CryptoKit
import Foundation
import Observation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine


/// Decoupled host navigation & localization hooks injected by `App/` so `ArchiveConvertPlugin`
/// never imports AppKit shell views or sibling plugins (`BKD-03`, `ADR-016`).
public struct ArchiveConvertPluginHostActions: Sendable {
    public var openToolboxHub: @MainActor (ToolboxToolID?) -> Void
    public var localize: @Sendable (String) -> String

    public init(
        openToolboxHub: @escaping @MainActor (ToolboxToolID?) -> Void = { _ in },
        localize: @escaping @Sendable (String) -> String = { $0 }
    ) {
        self.openToolboxHub = openToolboxHub
        self.localize = localize
    }
}

/// Built-in Offline Toolbox Plugin (`ARCH-01`, `TBX-P1-00..12`, `TBX-P2-01..06`, `TBX-P3-01..02`, `ADR-016`, `ADR-022`).
/// Upgraded to full microkernel contracts: 6 composable executable Flow steps, 7 instant Weft asset transforms,
/// Desk right-click & batch actions, 20-tool federated search with Pinyin matching, Desk context suggestions,
/// declarative Settings + live `PluginSettingsObserving`, `weavepivot://` deep links, and redacted diagnostics.
public final class ArchiveConvertPlugin: @unchecked Sendable,
    WeavePlugin,
    HubSidebarContributing,
    FlowStepExecuting,
    QuickCommandExecuting,
    DeskContextExecuting,
    AssetTransformContributing,
    WorkspaceSearchContributing,
    ContextSuggestionContributing,
    SettingsContributing,
    PluginSettingsObserving,
    DeepLinkContributing,
    DiagnosticContributing
{
    public static let pluginID = BuiltInPluginID.archiveConvert

    public let manifest: PluginManifest
    public let sidebarItem = HubSidebarDescriptor(
        id: "toolbox",
        titleKey: "toolbox.sidebar.title",
        iconName: "toolbox",
        order: 25
    )
    public let flowSteps: [FlowStepDescriptor] = [
        FlowStepDescriptor(
            id: "toolbox.jsonFormat",
            titleKey: "plugin.toolbox.flow.jsonFormat",
            inputTypeIdentifiers: ["public.utf8-plain-text"],
            outputTypeIdentifiers: ["public.utf8-plain-text"],
            iconName: "jsonBraces",
            parameters: [
                PluginSettingField(
                    id: "compact",
                    titleKey: "plugin.toolbox.param.compact",
                    control: .toggle(defaultValue: false)
                ),
                PluginSettingField(
                    id: "sortedKeys",
                    titleKey: "plugin.toolbox.param.sortedKeys",
                    control: .toggle(defaultValue: true)
                )
            ],
            category: .devData,
            supportsPerItemConcurrency: true,
            keywords: "json format minify pretty geshihua 格式化"
        ),
        FlowStepDescriptor(
            id: "toolbox.structuredConvert",
            titleKey: "plugin.toolbox.flow.structuredConvert",
            inputTypeIdentifiers: ["public.utf8-plain-text"],
            outputTypeIdentifiers: ["public.utf8-plain-text"],
            iconName: "dataConvert",
            parameters: [
                PluginSettingField(
                    id: "sourceFormat",
                    titleKey: "plugin.toolbox.param.sourceFormat",
                    control: .dropdown(
                        options: [
                            PluginSettingOption(id: "json", titleKey: "toolbox.format.json"),
                            PluginSettingOption(id: "yaml", titleKey: "toolbox.format.yaml"),
                            PluginSettingOption(id: "plistXML", titleKey: "toolbox.format.plist"),
                            PluginSettingOption(id: "csv", titleKey: "toolbox.format.csv")
                        ],
                        defaultOptionID: "json"
                    )
                ),
                PluginSettingField(
                    id: "targetFormat",
                    titleKey: "plugin.toolbox.param.targetFormat",
                    control: .dropdown(
                        options: [
                            PluginSettingOption(id: "yaml", titleKey: "toolbox.format.yaml"),
                            PluginSettingOption(id: "json", titleKey: "toolbox.format.json"),
                            PluginSettingOption(id: "plistXML", titleKey: "toolbox.format.plist"),
                            PluginSettingOption(id: "csv", titleKey: "toolbox.format.csv")
                        ],
                        defaultOptionID: "yaml"
                    )
                )
            ],
            category: .devData,
            supportsPerItemConcurrency: true,
            keywords: "json yaml plist csv convert zhuanhuan 结构化 互转"
        ),
        FlowStepDescriptor(
            id: "toolbox.base64Codec",
            titleKey: "plugin.toolbox.flow.base64Codec",
            inputTypeIdentifiers: ["public.utf8-plain-text"],
            outputTypeIdentifiers: ["public.utf8-plain-text"],
            iconName: "base64",
            parameters: [
                PluginSettingField(
                    id: "mode",
                    titleKey: "plugin.toolbox.param.codecMode",
                    control: .segmented(
                        options: [
                            PluginSettingOption(id: "encode", titleKey: "plugin.toolbox.param.encode"),
                            PluginSettingOption(id: "decode", titleKey: "plugin.toolbox.param.decode")
                        ],
                        defaultOptionID: "encode"
                    )
                )
            ],
            category: .devData,
            supportsPerItemConcurrency: true,
            keywords: "base64 encode decode bianma jiema 编解码"
        ),
        FlowStepDescriptor(
            id: "toolbox.regexReplace",
            titleKey: "plugin.toolbox.flow.regexReplace",
            inputTypeIdentifiers: ["public.utf8-plain-text"],
            outputTypeIdentifiers: ["public.utf8-plain-text"],
            iconName: "regexSparkles",
            parameters: [
                PluginSettingField(
                    id: "pattern",
                    titleKey: "plugin.toolbox.param.regexPattern",
                    control: .text(placeholderKey: "plugin.toolbox.param.regexPattern", defaultValue: "", monospaced: true)
                ),
                PluginSettingField(
                    id: "replacement",
                    titleKey: "plugin.toolbox.param.regexReplacement",
                    control: .text(placeholderKey: "plugin.toolbox.param.regexReplacement", defaultValue: "", monospaced: true)
                )
            ],
            category: .devData,
            supportsPerItemConcurrency: true,
            keywords: "regex replace pattern zhengze tihuan 正则 替换"
        ),
        FlowStepDescriptor(
            id: "toolbox.textRedact",
            titleKey: "plugin.toolbox.flow.textRedact",
            inputTypeIdentifiers: ["public.utf8-plain-text"],
            outputTypeIdentifiers: ["public.utf8-plain-text"],
            iconName: "textRedact",
            parameters: [
                PluginSettingField(
                    id: "style",
                    titleKey: "plugin.toolbox.param.redactStyle",
                    control: .segmented(
                        options: [
                            PluginSettingOption(id: ToolboxRedactStyle.taggedPlaceholder.rawValue, titleKey: ToolboxRedactStyle.taggedPlaceholder.localizationKey),
                            PluginSettingOption(id: ToolboxRedactStyle.maskedKeepEnds.rawValue, titleKey: ToolboxRedactStyle.maskedKeepEnds.localizationKey),
                            PluginSettingOption(id: ToolboxRedactStyle.solidBlocks.rawValue, titleKey: ToolboxRedactStyle.solidBlocks.localizationKey)
                        ],
                        defaultOptionID: ToolboxRedactStyle.taggedPlaceholder.rawValue
                    )
                )
            ],
            category: .devData,
            supportsPerItemConcurrency: true,
            keywords: "redact privacy log mask secret tuomin xigao 脱敏 洗稿"
        ),
        FlowStepDescriptor(
            id: "toolbox.sha256Hash",
            titleKey: "plugin.toolbox.flow.sha256Hash",
            inputTypeIdentifiers: ["public.item"],
            outputTypeIdentifiers: ["public.utf8-plain-text"],
            iconName: "hashChecksum",
            category: .devData,
            supportsPerItemConcurrency: true,
            keywords: "sha256 hash checksum digest jiaoyan 哈希 校验和"
        ),
        FlowStepDescriptor(
            id: "toolbox.exifScrub",
            titleKey: "plugin.toolbox.flow.exifScrub",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "exifScrub",
            category: .imageMedia,
            supportsPerItemConcurrency: true,
            keywords: "exif gps metadata scrub clean xibai 洗白 元数据"
        ),
        FlowStepDescriptor(
            id: "toolbox.aiCutout",
            titleKey: "plugin.toolbox.flow.aiCutout",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "subjectCutout",
            parameters: [
                PluginSettingField(
                    id: "background",
                    titleKey: "plugin.toolbox.param.cutoutBg",
                    control: .dropdown(
                        options: [
                            PluginSettingOption(id: "transparent", titleKey: "toolbox.cutout.bg.transparent"),
                            PluginSettingOption(id: "white", titleKey: "toolbox.cutout.bg.white"),
                            PluginSettingOption(id: "xuan", titleKey: "toolbox.cutout.bg.xuan"),
                            PluginSettingOption(id: "celadon", titleKey: "toolbox.cutout.bg.celadon"),
                            PluginSettingOption(id: "obsidian", titleKey: "toolbox.cutout.bg.obsidian")
                        ],
                        defaultOptionID: "transparent"
                    )
                )
            ],
            category: .imageMedia,
            supportsPerItemConcurrency: true,
            keywords: "ai cutout foreground background remove koutu 抠图 去背景"
        ),
        FlowStepDescriptor(
            id: "toolbox.imageTargetCompress",
            titleKey: "plugin.toolbox.flow.imageTargetCompress",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "compressImage",
            parameters: [
                PluginSettingField(
                    id: "format",
                    titleKey: "toolbox.image.format",
                    control: .segmented(
                        options: [
                            PluginSettingOption(id: "jpeg", titleKey: "capture.format.jpeg"),
                            PluginSettingOption(id: "heic", titleKey: "capture.format.heic"),
                            PluginSettingOption(id: "png", titleKey: "capture.format.png")
                        ],
                        defaultOptionID: "jpeg"
                    )
                ),
                PluginSettingField(
                    id: "targetKB",
                    titleKey: "plugin.toolbox.param.targetKB",
                    control: .slider(min: 100, max: 2048, step: 100, unit: " KB", defaultValue: 500)
                )
            ],
            category: .imageMedia,
            supportsPerItemConcurrency: true,
            keywords: "compress image target size kb yasuo 压缩 体积上限"
        ),
        FlowStepDescriptor(
            id: "toolbox.pdfMerge",
            titleKey: "plugin.toolbox.flow.pdfMerge",
            inputTypeIdentifiers: ["com.adobe.pdf"],
            outputTypeIdentifiers: ["com.adobe.pdf"],
            iconName: "document",
            parameters: [
                PluginSettingField(
                    id: "documentName",
                    titleKey: "plugin.toolbox.param.documentName",
                    control: .text(placeholderKey: "WeavePivot-Merged", defaultValue: "WeavePivot-Merged", monospaced: false)
                )
            ],
            category: .document,
            supportsPerItemConcurrency: false,
            keywords: "pdf merge combine hebing 合并PDF"
        ),
        FlowStepDescriptor(
            id: "toolbox.pdfRenderImages",
            titleKey: "plugin.toolbox.flow.pdfRenderImages",
            inputTypeIdentifiers: ["com.adobe.pdf"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "pdfToImage",
            parameters: [
                PluginSettingField(
                    id: "format",
                    titleKey: "toolbox.image.format",
                    control: .segmented(
                        options: [
                            PluginSettingOption(id: "png", titleKey: "capture.format.png"),
                            PluginSettingOption(id: "jpeg", titleKey: "capture.format.jpeg")
                        ],
                        defaultOptionID: "png"
                    )
                ),
                PluginSettingField(
                    id: "dpi",
                    titleKey: "plugin.toolbox.param.renderDPI",
                    control: .slider(min: 72, max: 288, step: 36, unit: " DPI", defaultValue: 144)
                )
            ],
            category: .document,
            supportsPerItemConcurrency: false,
            keywords: "pdf render image png jpeg zhuan 渲染 转图片"
        ),
        FlowStepDescriptor(
            id: "toolbox.videoToGIF",
            titleKey: "plugin.toolbox.flow.videoToGIF",
            inputTypeIdentifiers: ["public.movie"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "videoToGif",
            parameters: [
                PluginSettingField(
                    id: "fps",
                    titleKey: "plugin.toolbox.param.gifFPS",
                    control: .slider(min: 6, max: 20, step: 2, unit: " fps", defaultValue: 10)
                ),
                PluginSettingField(
                    id: "maxWidth",
                    titleKey: "plugin.toolbox.param.gifMaxWidth",
                    control: .slider(min: 320, max: 960, step: 80, unit: " px", defaultValue: 480)
                )
            ],
            category: .imageMedia,
            supportsPerItemConcurrency: false,
            keywords: "video mp4 mov gif convert shipin 动图 转GIF"
        ),
        FlowStepDescriptor(
            id: "archive.imageConvert",
            titleKey: "toolbox.image.convert",
            inputTypeIdentifiers: ["public.image"],
            outputTypeIdentifiers: ["public.image"],
            iconName: "convert",
            parameters: [
                PluginSettingField(
                    id: "format",
                    titleKey: "toolbox.image.convert",
                    control: .segmented(
                        options: [
                            PluginSettingOption(id: "png", titleKey: "capture.format.png"),
                            PluginSettingOption(id: "jpeg", titleKey: "capture.format.jpeg"),
                            PluginSettingOption(id: "heic", titleKey: "capture.format.heic")
                        ],
                        defaultOptionID: "jpeg"
                    )
                )
            ],
            category: .imageMedia,
            supportsPerItemConcurrency: true,
            keywords: "image convert png jpeg heic"
        )
    ]
    public let quickCommands: [QuickCommandDescriptor] = [
        QuickCommandDescriptor(
            id: "toolbox.open",
            titleKey: "toolbox.sidebar.title",
            iconSystemName: "toolbox"
        ),
        QuickCommandDescriptor(
            id: "toolbox.open.structuredData",
            titleKey: ToolboxToolID.structuredData.titleKey,
            iconSystemName: "jsonBraces"
        ),
        QuickCommandDescriptor(
            id: "toolbox.open.exifScrubber",
            titleKey: ToolboxToolID.exifScrubber.titleKey,
            iconSystemName: "exifScrub"
        ),
        QuickCommandDescriptor(
            id: "toolbox.open.jwtInspector",
            titleKey: ToolboxToolID.jwtInspector.titleKey,
            iconSystemName: "jwtToken"
        )
    ]
    public let deskContextActions: [DeskContextActionDescriptor] = [
        DeskContextActionDescriptor(
            id: "toolbox.desk.inspectZip",
            titleKey: "plugin.toolbox.context.inspectZip",
            supportedTypeIdentifiers: ["public.zip-archive"],
            iconSystemName: "unarchive"
        ),
        DeskContextActionDescriptor(
            id: "toolbox.desk.scrubExif",
            titleKey: "plugin.toolbox.context.scrubExif",
            supportedTypeIdentifiers: ["public.image"],
            iconSystemName: "exifScrub"
        ),
        DeskContextActionDescriptor(
            id: "toolbox.desk.openInStructured",
            titleKey: "plugin.toolbox.context.openInStructured",
            supportedTypeIdentifiers: ["public.utf8-plain-text"],
            iconSystemName: "jsonBraces"
        ),
        DeskContextActionDescriptor(
            id: "toolbox.desk.computeHash",
            titleKey: "plugin.toolbox.context.computeHash",
            supportedTypeIdentifiers: ["public.item"],
            iconSystemName: "hashChecksum"
        )
    ]
    public let assetTransforms: [PluginAssetTransformDescriptor] = [
        PluginAssetTransformDescriptor(
            id: "toolbox.transform.formatJSON",
            pluginID: ArchiveConvertPlugin.pluginID,
            titleKey: "plugin.toolbox.transform.formatJSON",
            iconName: "jsonBraces",
            supportedKinds: [.text]
        ),
        PluginAssetTransformDescriptor(
            id: "toolbox.transform.minifyJSON",
            pluginID: ArchiveConvertPlugin.pluginID,
            titleKey: "plugin.toolbox.transform.minifyJSON",
            iconName: "minifyCode",
            supportedKinds: [.text]
        ),
        PluginAssetTransformDescriptor(
            id: "toolbox.transform.redactSensitive",
            pluginID: ArchiveConvertPlugin.pluginID,
            titleKey: "plugin.toolbox.transform.redactSensitive",
            iconName: "textRedact",
            supportedKinds: [.text]
        ),
        PluginAssetTransformDescriptor(
            id: "toolbox.transform.base64Encode",
            pluginID: ArchiveConvertPlugin.pluginID,
            titleKey: "plugin.toolbox.transform.base64Encode",
            iconName: "base64",
            supportedKinds: [.text]
        ),
        PluginAssetTransformDescriptor(
            id: "toolbox.transform.base64Decode",
            pluginID: ArchiveConvertPlugin.pluginID,
            titleKey: "plugin.toolbox.transform.base64Decode",
            iconName: "base64Decode",
            supportedKinds: [.text]
        ),
        PluginAssetTransformDescriptor(
            id: "toolbox.transform.sha256",
            pluginID: ArchiveConvertPlugin.pluginID,
            titleKey: "plugin.toolbox.transform.sha256",
            iconName: "hashChecksum",
            supportedKinds: [.text]
        ),
        PluginAssetTransformDescriptor(
            id: "toolbox.transform.scrubEXIF",
            pluginID: ArchiveConvertPlugin.pluginID,
            titleKey: "plugin.toolbox.transform.scrubEXIF",
            iconName: "exifScrub",
            supportedKinds: [.image]
        )
    ]
    public let settingsDescriptor = PluginSettingsDescriptor(
        pluginID: ArchiveConvertPlugin.pluginID,
        titleKey: "toolbox.sidebar.title",
        iconName: "toolbox",
        order: 25,
        presentation: .declarative(
            PluginSettingsSchema(
                schemaVersion: 2,
                sections: [
                    PluginSettingSection(
                        id: "toolbox.preferences",
                        titleKey: "plugin.toolbox.settings.section",
                        fields: [
                            PluginSettingField(
                                id: "toolboxPackExcludeMacJunk",
                                titleKey: "plugin.toolbox.settings.excludeMacJunk",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: "toolboxOCRLanguagePreset",
                                titleKey: "plugin.toolbox.settings.ocrLanguage",
                                control: .dropdown(
                                    options: [
                                        PluginSettingOption(id: ToolboxOCRLanguagePreset.zhEn.rawValue, titleKey: ToolboxOCRLanguagePreset.zhEn.localizationKey),
                                        PluginSettingOption(id: ToolboxOCRLanguagePreset.zhHantEn.rawValue, titleKey: ToolboxOCRLanguagePreset.zhHantEn.localizationKey),
                                        PluginSettingOption(id: ToolboxOCRLanguagePreset.enOnly.rawValue, titleKey: ToolboxOCRLanguagePreset.enOnly.localizationKey),
                                        PluginSettingOption(id: ToolboxOCRLanguagePreset.jaEn.rawValue, titleKey: ToolboxOCRLanguagePreset.jaEn.localizationKey)
                                    ],
                                    defaultOptionID: ToolboxOCRLanguagePreset.zhEn.rawValue
                                )
                            ),
                            PluginSettingField(
                                id: "toolboxRedactStyle",
                                titleKey: "plugin.toolbox.settings.redactStyle",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: ToolboxRedactStyle.taggedPlaceholder.rawValue, titleKey: ToolboxRedactStyle.taggedPlaceholder.localizationKey),
                                        PluginSettingOption(id: ToolboxRedactStyle.maskedKeepEnds.rawValue, titleKey: ToolboxRedactStyle.maskedKeepEnds.localizationKey),
                                        PluginSettingOption(id: ToolboxRedactStyle.solidBlocks.rawValue, titleKey: ToolboxRedactStyle.solidBlocks.localizationKey)
                                    ],
                                    defaultOptionID: ToolboxRedactStyle.taggedPlaceholder.rawValue
                                )
                            ),
                            PluginSettingField(
                                id: "toolboxDefaultImageQuality",
                                titleKey: "plugin.toolbox.settings.imageQuality",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: "0.72", titleKey: "settings.capture.quality.compact"),
                                        PluginSettingOption(id: "0.88", titleKey: "settings.capture.quality.balanced"),
                                        PluginSettingOption(id: "0.96", titleKey: "settings.capture.quality.high")
                                    ],
                                    defaultOptionID: "0.88"
                                )
                            )
                        ]
                    )
                ]
            )
        )
    )
    public let supportedDeepLinkActions = ["open"]
    public let mistSafeDeepLinkActions: Set<String> = ["open"]

    public let store: ArchiveConvertStore
    public var hostActions: ArchiveConvertPluginHostActions
    var activeContext: PluginContext?
    let stateLock = NSLock()
    var cachedRedactStyle: ToolboxRedactStyle = .taggedPlaceholder
    var cachedDefaultImageQuality: Double = 0.88
    var cachedSuggestions: [String: ToolboxClipboardSuggestion] = [:]

    public init(
        store: ArchiveConvertStore,
        hostActions: ArchiveConvertPluginHostActions = ArchiveConvertPluginHostActions()
    ) {
        self.store = store
        self.hostActions = hostActions
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "toolbox.sidebar.title",
            summaryKey: "plugin.summary.toolbox",
            iconName: "toolbox",
            category: .utilities,
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .builtInCore,
            requiredCapabilities: [.assetStoreReadWrite, .externalFileBookmark],
            activationEvents: [.onCommand("toolbox.open"), .onAssetType("public.zip-archive")],
            canDisable: true
        )
    }

    public func activate(context: PluginContext) async throws {
        guard context.hasCapability(.assetStoreReadWrite),
              context.hasCapability(.externalFileBookmark) else {
            return
        }
        stateLock.withLock { activeContext = context }
        await applyStoredSettings(from: context.services?.settings)
        await MainActor.run {
            store.observeTasks()
        }
    }

    public func deactivate() async {
        stateLock.withLock { activeContext = nil }
        await MainActor.run {
            store.stopObservingTasks()
        }
    }

    public var isActivated: Bool {
        stateLock.withLock { activeContext != nil }
    }

}
