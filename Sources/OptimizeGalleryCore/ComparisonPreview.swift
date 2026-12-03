import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct CompressionPreviewResult: Sendable {
    public let compressedData: Data
    public let originalFileBytes: Int64
    public let compressedBytes: Int
    public let pixelSize: PixelSize

    public init(
        compressedData: Data,
        originalFileBytes: Int64,
        compressedBytes: Int,
        pixelSize: PixelSize
    ) {
        self.compressedData = compressedData
        self.originalFileBytes = originalFileBytes
        self.compressedBytes = compressedBytes
        self.pixelSize = pixelSize
    }
}

public enum ComparisonPreview {
    public static func loadDisplayCGImage(at url: URL, maxDimension: Int = 1200) -> CGImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, maxDimension)
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
    }

    public static func renderCompressedData(
        from cgImage: CGImage,
        quality: Double,
        format: PhotoOutputFormat = .jpeg
    ) -> Data? {
        let clampedQuality = min(0.95, max(0.60, quality / 100.0))
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutableData, format.utTypeIdentifier, 1, nil) else {
            return nil
        }
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: clampedQuality
        ]
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            return nil
        }
        return mutableData as Data
    }

    public static func generatePreview(
        for url: URL,
        maxDimension: Int = 1200,
        quality: Double,
        format: PhotoOutputFormat = .jpeg
    ) -> CompressionPreviewResult? {
        guard let cgImage = loadDisplayCGImage(at: url, maxDimension: maxDimension),
              let data = renderCompressedData(from: cgImage, quality: quality, format: format) else {
            return nil
        }
        let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        return CompressionPreviewResult(
            compressedData: data,
            originalFileBytes: fileSize,
            compressedBytes: data.count,
            pixelSize: PixelSize(width: cgImage.width, height: cgImage.height)
        )
    }
}
