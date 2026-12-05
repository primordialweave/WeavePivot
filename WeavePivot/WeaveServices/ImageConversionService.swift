import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

public extension ImageOutputFormat {
    var utType: UTType {
        switch self {
        case .png: .png
        case .jpeg: .jpeg
        case .heic: .heic
        case .tiff: .tiff
        }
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

        let orientedCGImage = Self.applyOrientationIfNeeded(
            cgImage,
            source: source,
            bakeOrientation: options.stripMetadata
        )

        let targetCGImage: CGImage
        if let maxDim = options.maxPixelDimension, maxDim > 0,
           max(orientedCGImage.width, orientedCGImage.height) > maxDim {
            targetCGImage = try Self.downscale(orientedCGImage, maxDimension: maxDim, format: options.format)
        } else if options.format == .jpeg, Self.hasAlphaChannel(orientedCGImage) {
            targetCGImage = try Self.compositeOntoOpaqueWhite(orientedCGImage)
        } else {
            targetCGImage = orientedCGImage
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
                if k == kCGImagePropertyExifDictionary, var exif = v as? [CFString: Any] {
                    exif.removeValue(forKey: kCGImagePropertyExifPixelXDimension)
                    exif.removeValue(forKey: kCGImagePropertyExifPixelYDimension)
                    properties[k] = exif
                } else {
                    properties[k] = v
                }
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

    /// Returns a standard 8-bit integer `CGContext`-compatible RGB color space, falling back to sRGB
    /// for grayscale/CMYK as well as extended-range or HDR transfer spaces (`extendedSRGB`, PQ, HLG).
    static func safe8BitRGBColorSpace(for image: CGImage) -> CGColorSpace {
        let fallback = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let cs = image.colorSpace,
              cs.model == .rgb,
              !isExtendedOrNon8BitColorSpace(cs) else {
            return fallback
        }
        return cs
    }

    private static func isExtendedOrNon8BitColorSpace(_ cs: CGColorSpace) -> Bool {
        if CGColorSpaceUsesITUR_2100TF(cs) || CGColorSpaceUsesExtendedRange(cs) {
            return true
        }
        if let name = cs.name as String?,
           name.localizedCaseInsensitiveContains("Extended") || name.localizedCaseInsensitiveContains("Linear") {
            return true
        }
        return false
    }

    private static func make8BitContext(
        width: Int,
        height: Int,
        image: CGImage,
        opaqueWhiteBackground: Bool = false
    ) -> CGContext? {
        let alphaInfo: CGImageAlphaInfo = opaqueWhiteBackground
            ? .noneSkipLast
            : .premultipliedLast
        let preferred = safe8BitRGBColorSpace(for: image)
        let fallback = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: preferred,
            bitmapInfo: alphaInfo.rawValue
        ) ?? CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: fallback,
            bitmapInfo: alphaInfo.rawValue
        )
        if let ctx, opaqueWhiteBackground {
            ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        return ctx
    }

    static func applyOrientationIfNeeded(
        _ image: CGImage,
        source: CGImageSource,
        bakeOrientation: Bool
    ) -> CGImage {
        guard bakeOrientation,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let rawOrientation = props[kCGImagePropertyOrientation] as? UInt32,
              let orientation = CGImagePropertyOrientation(rawValue: rawOrientation),
              orientation != .up else {
            return image
        }

        let srcW = CGFloat(image.width)
        let srcH = CGFloat(image.height)
        guard srcW > 0, srcH > 0 else { return image }

        let swapsAxes: Bool = switch orientation {
        case .left, .leftMirrored, .right, .rightMirrored: true
        default: false
        }
        let dstW = Int(swapsAxes ? srcH : srcW)
        let dstH = Int(swapsAxes ? srcW : srcH)

        var transform = CGAffineTransform.identity
        switch orientation {
        case .up:
            break
        case .upMirrored:
            transform = transform.translatedBy(x: srcW, y: 0).scaledBy(x: -1, y: 1)
        case .down:
            transform = transform.translatedBy(x: srcW, y: srcH).rotated(by: .pi)
        case .downMirrored:
            transform = transform.translatedBy(x: 0, y: srcH).scaledBy(x: 1, y: -1)
        case .leftMirrored:
            transform = transform.translatedBy(x: srcH, y: srcW).rotated(by: .pi / 2).scaledBy(x: -1, y: 1)
        case .right:
            transform = transform.translatedBy(x: 0, y: srcW).rotated(by: -.pi / 2)
        case .rightMirrored:
            transform = transform.rotated(by: -.pi / 2).scaledBy(x: -1, y: 1)
        case .left:
            transform = transform.translatedBy(x: srcH, y: 0).rotated(by: .pi / 2)
        }

        guard let ctx = make8BitContext(width: dstW, height: dstH, image: image) else {
            return image
        }
        ctx.interpolationQuality = .high
        ctx.concatenate(transform)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: srcW, height: srcH))
        return ctx.makeImage() ?? image
    }

    private static func hasAlphaChannel(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast, .alphaOnly:
            return true
        case .none, .noneSkipFirst, .noneSkipLast:
            return false
        @unknown default:
            return true
        }
    }

    private static func compositeOntoOpaqueWhite(_ image: CGImage) throws -> CGImage {
        let width = max(1, image.width)
        let height = max(1, image.height)
        guard let ctx = make8BitContext(
            width: width,
            height: height,
            image: image,
            opaqueWhiteBackground: true
        ) else {
            throw ImageConversionError.encodingFailed
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let flattened = ctx.makeImage() else {
            throw ImageConversionError.encodingFailed
        }
        return flattened
    }

    private static func downscale(
        _ image: CGImage,
        maxDimension: Int,
        format: ImageOutputFormat
    ) throws -> CGImage {
        let srcW = max(1, image.width)
        let srcH = max(1, image.height)
        let scale = Double(maxDimension) / Double(max(srcW, srcH))
        let dstW = max(1, Int((Double(srcW) * scale).rounded()))
        let dstH = max(1, Int((Double(srcH) * scale).rounded()))

        guard let ctx = make8BitContext(
            width: dstW,
            height: dstH,
            image: image,
            opaqueWhiteBackground: format == .jpeg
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
