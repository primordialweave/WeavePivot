import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ImageOutputFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case png
    case jpeg
    case heic
    case tiff

    public var id: String { rawValue }

    public var utType: UTType {
        switch self {
        case .png: .png
        case .jpeg: .jpeg
        case .heic: .heic
        case .tiff: .tiff
        }
    }

    public var fileExtension: String { rawValue }

    public var displayName: String {
        switch self {
        case .png: "PNG"
        case .jpeg: "JPEG"
        case .heic: "HEIC"
        case .tiff: "TIFF"
        }
    }

    public var supportsLossyQuality: Bool {
        self == .jpeg || self == .heic
    }
}

public struct ImageConversionOptions: Sendable, Equatable {
    public var format: ImageOutputFormat
    public var compressionQuality: Double
    public var maxPixelDimension: Int?
    public var stripMetadata: Bool

    public init(
        format: ImageOutputFormat = .png,
        compressionQuality: Double = 0.85,
        maxPixelDimension: Int? = nil,
        stripMetadata: Bool = false
    ) {
        self.format = format
        self.compressionQuality = min(1.0, max(0.1, compressionQuality))
        self.maxPixelDimension = maxPixelDimension
        self.stripMetadata = stripMetadata
    }
}

public struct ConvertedImageOutput: Sendable {
    public let data: Data
    public let format: ImageOutputFormat
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let suggestedFilename: String
}

public enum ImageConversionError: Error, Equatable, Sendable {
    case invalidSourceImage
    case unsupportedDestinationFormat(String)
    case encodingFailed
}

/// Non-destructive ImageIO image batch converter (`ARCH-01`, `FLOW-01`).
/// Accepts any CGImageSource-decodable image (including PNG, JPEG, HEIC, TIFF, WebP) and writes PNG/JPEG/HEIC/TIFF.
public struct ImageConversionService: Sendable {
    public init() {}

    public func convert(
        imageData: Data,
        sourceName: String,
        options: ImageConversionOptions
    ) throws -> ConvertedImageOutput {
        try Task.checkCancellation()

        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ImageConversionError.invalidSourceImage
        }

        let targetCGImage: CGImage
        if let maxDim = options.maxPixelDimension, maxDim > 0,
           max(cgImage.width, cgImage.height) > maxDim {
            targetCGImage = try Self.downscale(cgImage, maxDimension: maxDim)
        } else {
            targetCGImage = cgImage
        }

        try Task.checkCancellation()

        let destinationData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            destinationData,
            options.format.utType.identifier as CFString,
            1,
            nil
        ) else {
            throw ImageConversionError.unsupportedDestinationFormat(options.format.displayName)
        }

        var properties: [CFString: Any] = [:]
        if options.format.supportsLossyQuality {
            properties[kCGImageDestinationLossyCompressionQuality] = options.compressionQuality
        }
        if !options.stripMetadata,
           let sourceProps = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            for (k, v) in sourceProps where k != kCGImagePropertyPixelWidth && k != kCGImagePropertyPixelHeight {
                properties[k] = v
            }
        }

        CGImageDestinationAddImage(destination, targetCGImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ImageConversionError.encodingFailed
        }

        let base = URL(fileURLWithPath: sourceName).deletingPathExtension().lastPathComponent
        let cleanBase = base.isEmpty ? "Converted" : base

        return ConvertedImageOutput(
            data: destinationData as Data,
            format: options.format,
            pixelWidth: targetCGImage.width,
            pixelHeight: targetCGImage.height,
            suggestedFilename: "\(cleanBase).\(options.format.fileExtension)"
        )
    }

    private static func downscale(_ image: CGImage, maxDimension: Int) throws -> CGImage {
        let srcW = max(1, image.width)
        let srcH = max(1, image.height)
        let scale = Double(maxDimension) / Double(max(srcW, srcH))
        let dstW = max(1, Int((Double(srcW) * scale).rounded()))
        let dstH = max(1, Int((Double(srcH) * scale).rounded()))
        let colorSpace = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        guard let ctx = CGContext(
            data: nil,
            width: dstW,
            height: dstH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw ImageConversionError.encodingFailed
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
        guard let scaled = ctx.makeImage() else {
            throw ImageConversionError.encodingFailed
        }
        return scaled
    }
}
