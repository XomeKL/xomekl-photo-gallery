import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

public enum FaceBlurError: LocalizedError {
    case imageLoadFailed(String)
    case blurRenderFailed(String)
    case writeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .imageLoadFailed(let name):
            return "Не удалось открыть изображение: \(name)"
        case .blurRenderFailed(let name):
            return "Не удалось применить размытие: \(name)"
        case .writeFailed(let name):
            return "Не удалось сохранить файл: \(name)"
        }
    }
}

public struct FaceBlurResult: Sendable {
    public let outputURL: URL
    public let facesCount: Int
    public let pixelSize: PixelSize

    public init(outputURL: URL, facesCount: Int, pixelSize: PixelSize) {
        self.outputURL = outputURL
        self.facesCount = facesCount
        self.pixelSize = pixelSize
    }
}

public enum FaceBlurrer {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    public static func detectFaceRects(in cgImage: CGImage) -> [CGRect] {
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }

        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        return (request.results ?? []).map { obs in
            let box = obs.boundingBox
            let rect = CGRect(
                x: box.origin.x * width,
                y: box.origin.y * height,
                width: box.size.width * width,
                height: box.size.height * height
            )
            return rect.insetBy(dx: -rect.width * 0.1, dy: -rect.height * 0.1)
                .intersection(CGRect(x: 0, y: 0, width: width, height: height))
        }.filter { !$0.isEmpty }
    }

    public static func blurRegions(
        _ rects: [CGRect],
        in cgImage: CGImage,
        blurRadius: Double = 24.0
    ) -> CGImage? {
        let extent = CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height)
        guard !rects.isEmpty else {
            return cgImage
        }

        let inputImage = CIImage(cgImage: cgImage)
        guard let blurFilter = CIFilter(name: "CIGaussianBlur") else { return nil }
        blurFilter.setValue(inputImage.clampedToExtent(), forKey: kCIInputImageKey)
        blurFilter.setValue(blurRadius, forKey: kCIInputRadiusKey)
        guard let blurred = blurFilter.outputImage?.cropped(to: extent) else {
            return nil
        }

        var maskImage = CIImage(color: CIColor.black).cropped(to: extent)
        for rect in rects {
            let clipped = rect.intersection(extent)
            guard !clipped.isEmpty else { continue }
            let whiteBox = CIImage(color: CIColor.white).cropped(to: clipped)
            maskImage = whiteBox.composited(over: maskImage)
        }

        guard let blendFilter = CIFilter(name: "CIBlendWithMask") else { return nil }
        blendFilter.setValue(blurred, forKey: kCIInputImageKey)
        blendFilter.setValue(inputImage, forKey: kCIInputBackgroundImageKey)
        blendFilter.setValue(maskImage, forKey: kCIInputMaskImageKey)

        guard let outputCI = blendFilter.outputImage?.cropped(to: extent) else {
            return nil
        }
        return ciContext.createCGImage(outputCI, from: extent)
    }

    public static func outputURLAlongside(_ sourceURL: URL) -> URL {
        let dir = sourceURL.deletingLastPathComponent()
        let base = sourceURL.deletingPathExtension().lastPathComponent
        let ext = sourceURL.pathExtension.isEmpty ? "jpg" : sourceURL.pathExtension
        var candidate = dir.appendingPathComponent("\(base)_blurred.\(ext)")
        var suffix = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(base)_blurred_\(suffix).\(ext)")
            suffix += 1
        }
        return candidate
    }

    public static func blurFaces(
        at sourceURL: URL,
        blurRadius: Double = 24.0
    ) throws -> FaceBlurResult {
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
              let rawCGImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw FaceBlurError.imageLoadFailed(sourceURL.lastPathComponent)
        }

        let props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        let orientationRaw = (props[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
        let orientedCGImage = applyOrientationIfNeeded(rawCGImage, orientationRaw: orientationRaw)

        let faces = detectFaceRects(in: orientedCGImage)
        let outputCG: CGImage
        if faces.isEmpty {
            outputCG = orientedCGImage
        } else {
            guard let rendered = blurRegions(faces, in: orientedCGImage, blurRadius: blurRadius) else {
                throw FaceBlurError.blurRenderFailed(sourceURL.lastPathComponent)
            }
            outputCG = rendered
        }

        let outURL = outputURLAlongside(sourceURL)
        let utType = CGImageSourceGetType(source) ?? (UTType.jpeg.identifier as CFString)
        guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, utType, 1, nil) else {
            throw FaceBlurError.writeFailed(outURL.lastPathComponent)
        }

        var outProps = props
        outProps[kCGImagePropertyOrientation] = 1
        if var tiff = outProps[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            outProps[kCGImagePropertyTIFFDictionary] = tiff
        }
        outProps[kCGImageDestinationLossyCompressionQuality] = 0.92
        CGImageDestinationAddImage(dest, outputCG, outProps as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: outURL)
            throw FaceBlurError.writeFailed(outURL.lastPathComponent)
        }

        return FaceBlurResult(
            outputURL: outURL,
            facesCount: faces.count,
            pixelSize: PixelSize(width: outputCG.width, height: outputCG.height)
        )
    }

    private static func applyOrientationIfNeeded(_ cgImage: CGImage, orientationRaw: UInt32) -> CGImage {
        guard orientationRaw != 1,
              let cgOrientation = CGImagePropertyOrientation(rawValue: orientationRaw) else {
            return cgImage
        }
        let orientedCI = CIImage(cgImage: cgImage).oriented(cgOrientation)
        let normalizedExtent = CGRect(origin: .zero, size: orientedCI.extent.size)
        let translated = orientedCI.transformed(
            by: CGAffineTransform(translationX: -orientedCI.extent.origin.x, y: -orientedCI.extent.origin.y)
        )
        return ciContext.createCGImage(translated, from: normalizedExtent) ?? cgImage
    }
}
