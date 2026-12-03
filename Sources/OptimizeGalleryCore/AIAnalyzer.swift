import Accelerate
import CoreGraphics
import Foundation
import ImageIO
import Vision

public struct AIAnnotations: Sendable {
    public let featurePrint: [Float]?
    public let sceneLabels: [SceneLabel]?
    public let textLength: Int

    public init(featurePrint: [Float]?, sceneLabels: [SceneLabel]?, textLength: Int) {
        self.featurePrint = featurePrint
        self.sceneLabels = sceneLabels
        self.textLength = textLength
    }
}

public enum MediaCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case people = "Люди"
    case food = "Еда"
    case nature = "Природа"
    case documentsAndScreenshots = "Документы и скриншоты"
    case other = "Прочее"

    public var id: String { rawValue }
}

public struct AIProgress: Equatable, Sendable {
    public let processed: Int
    public let total: Int
    public let currentFileName: String

    public init(processed: Int, total: Int, currentFileName: String) {
        self.processed = processed
        self.total = total
        self.currentFileName = currentFileName
    }
}

public enum AIAnalyzer {
    public static let maxConcurrentRequests = 2
    public static let sceneLabelConfidenceThreshold: Float = 0.3
    public static let documentTextLengthThreshold = 200

    private static let peopleKeywords: Set<String> = [
        "person", "people", "portrait", "face", "human", "crowd", "selfie", "man", "woman", "child"
    ]
    private static let foodKeywords: Set<String> = [
        "food", "meal", "dish", "drink", "dessert", "fruit", "coffee", "restaurant", "breakfast", "dinner"
    ]
    private static let natureKeywords: Set<String> = [
        "nature", "landscape", "mountain", "forest", "tree", "sky", "beach", "ocean", "sea", "river",
        "flower", "plant", "sunset", "lake", "outdoor"
    ]
    private static let documentKeywords: Set<String> = [
        "document", "receipt", "screenshot", "text", "screen", "webpage", "paper", "page", "book", "newspaper"
    ]

    /// Косинусное СХОДСТВО, не расстояние: 1.0 = векторы совпадают, 0 = ортогональны.
    public static func cosineSimilarity(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot: Float = 0
        var normASq: Float = 0
        var normBSq: Float = 0
        let count = vDSP_Length(a.count)
        vDSP_dotpr(a, 1, b, 1, &dot, count)
        vDSP_svesq(a, 1, &normASq, count)
        vDSP_svesq(b, 1, &normBSq, count)
        let denom = sqrt(normASq) * sqrt(normBSq)
        guard denom > 0 else { return 0 }
        return max(-1.0, min(1.0, dot / denom))
    }

    public static func analyze(imageAt url: URL) async -> AIAnnotations {
        guard let cgImage = loadCGImage(at: url) else {
            return AIAnnotations(featurePrint: nil, sceneLabels: nil, textLength: 0)
        }
        return analyze(cgImage: cgImage)
    }

    public static func analyze(
        videoAt url: URL,
        ffmpegPath: String?,
        tracker: ActiveProcessTracker? = nil
    ) async -> AIAnnotations {
        guard let ffmpegPath else {
            return AIAnnotations(featurePrint: nil, sceneLabels: nil, textLength: 0)
        }
        let tempFrame = FileManager.default.temporaryDirectory
            .appendingPathComponent("ai-frame-\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: tempFrame) }

        let extracted = await extractVideoFrame(from: url, to: tempFrame, ffmpegPath: ffmpegPath, tracker: tracker)
        guard extracted else {
            return AIAnnotations(featurePrint: nil, sceneLabels: nil, textLength: 0)
        }
        return await analyze(imageAt: tempFrame)
    }

    public static func analyze(cgImage: CGImage) -> AIAnnotations {
        let featureRequest = VNGenerateImageFeaturePrintRequest()
        let classifyRequest = VNClassifyImageRequest()
        let textRequest = VNRecognizeTextRequest()
        textRequest.recognitionLevel = .accurate
        textRequest.recognitionLanguages = ["ru-RU", "en-US"]
        textRequest.usesLanguageCorrection = false

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([featureRequest, classifyRequest, textRequest])
        } catch {
            // Fallback to individual requests if one request is unsupported in current environment.
            try? handler.perform([featureRequest])
            try? handler.perform([classifyRequest])
            try? handler.perform([textRequest])
        }

        let featurePrint: [Float]? = {
            guard let observation = featureRequest.results?.first as? VNFeaturePrintObservation,
                  observation.elementType == .float else {
                return nil
            }
            let count = observation.elementCount
            let byteCount = count * MemoryLayout<Float>.size
            guard count > 0, observation.data.count >= byteCount else {
                return nil
            }
            var floats = [Float](repeating: 0, count: count)
            _ = floats.withUnsafeMutableBytes { dst in
                observation.data.copyBytes(to: dst, count: byteCount)
            }
            return floats
        }()

        let sceneLabels: [SceneLabel]? = classifyRequest.results?
            .filter { $0.confidence > sceneLabelConfidenceThreshold }
            .sorted { $0.confidence > $1.confidence }
            .prefix(5)
            .map { SceneLabel(text: $0.identifier, confidence: $0.confidence) }

        let textLength: Int = (textRequest.results ?? []).reduce(0) { sum, obs in
            sum + (obs.topCandidates(1).first?.string.count ?? 0)
        }

        return AIAnnotations(
            featurePrint: featurePrint,
            sceneLabels: sceneLabels,
            textLength: textLength
        )
    }

    public static func analyzeBatch(
        items: [MediaLibraryItem],
        ffmpegPath: String? = MediaProcessor.findExecutable(named: "ffmpeg"),
        tracker: ActiveProcessTracker? = nil,
        onProgress: (@Sendable (AIProgress) -> Void)? = nil
    ) async throws -> [String: AIAnnotations] {
        try Task.checkCancellation()
        if tracker?.isCancelled == true {
            throw CancellationError()
        }
        guard !items.isEmpty else { return [:] }

        var results: [String: AIAnnotations] = [:]
        results.reserveCapacity(items.count)

        var completed = 0
        var nextIndex = 0
        let total = items.count

        await withTaskGroup(of: (String, String, AIAnnotations)?.self) { group in
            func enqueueNext() {
                guard nextIndex < items.count else { return }
                let item = items[nextIndex]
                nextIndex += 1
                group.addTask {
                    guard !Task.isCancelled, tracker?.isCancelled != true else { return nil }
                    let annotations: AIAnnotations
                    switch item.kind {
                    case .photo:
                        annotations = await analyze(imageAt: item.url)
                    case .video:
                        annotations = await analyze(videoAt: item.url, ffmpegPath: ffmpegPath, tracker: tracker)
                    }
                    return (item.id, item.url.lastPathComponent, annotations)
                }
            }

            for _ in 0..<min(maxConcurrentRequests, items.count) {
                enqueueNext()
            }

            while let entry = await group.next() {
                if Task.isCancelled || tracker?.isCancelled == true { break }
                completed += 1
                if let (id, name, annotations) = entry {
                    results[id] = annotations
                    onProgress?(AIProgress(processed: completed, total: total, currentFileName: name))
                }
                enqueueNext()
            }
        }

        try Task.checkCancellation()
        return results
    }

    public static func category(for item: MediaLibraryItem) -> MediaCategory {
        if (item.textLength ?? 0) > documentTextLengthThreshold {
            return .documentsAndScreenshots
        }

        let labels = (item.sceneLabels ?? []).map { $0.text.lowercased() }
        if labels.contains(where: { label in documentKeywords.contains(where: { label.contains($0) }) }) {
            return .documentsAndScreenshots
        }
        if labels.contains(where: { label in peopleKeywords.contains(where: { label.contains($0) }) }) {
            return .people
        }
        if labels.contains(where: { label in foodKeywords.contains(where: { label.contains($0) }) }) {
            return .food
        }
        if labels.contains(where: { label in natureKeywords.contains(where: { label.contains($0) }) }) {
            return .nature
        }
        return .other
    }

    /// Computes Laplacian variance sharpness score on a 128x128 grayscale downsample.
    public static func laplacianSharpness(_ cgImage: CGImage) -> Double {
        let size = 128
        var pixels = [UInt8](repeating: 0, count: size * size)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return 0
        }

        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        var floatPixels = [Float](repeating: 0, count: size * size)
        vDSP_vfltu8(pixels, 1, &floatPixels, 1, vDSP_Length(size * size))

        var laplacian: [Float] = []
        laplacian.reserveCapacity((size - 2) * (size - 2))

        for y in 1..<(size - 1) {
            let row = y * size
            for x in 1..<(size - 1) {
                let idx = row + x
                let val = floatPixels[idx - size]
                    + floatPixels[idx - 1]
                    - 4.0 * floatPixels[idx]
                    + floatPixels[idx + 1]
                    + floatPixels[idx + size]
                laplacian.append(val)
            }
        }

        guard !laplacian.isEmpty else { return 0 }
        var mean: Float = 0
        var meanSq: Float = 0
        let count = vDSP_Length(laplacian.count)
        vDSP_meanv(laplacian, 1, &mean, count)
        vDSP_measqv(laplacian, 1, &meanSq, count)
        let variance = Double(max(0, meanSq - mean * mean))
        return variance
    }

    public static func eyesOpenScore(in cgImage: CGImage) -> Double {
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return 1.0
        }

        guard let faces = request.results, !faces.isEmpty else {
            return 1.0
        }

        var ratios: [Double] = []
        for face in faces {
            guard let landmarks = face.landmarks else { continue }
            for eye in [landmarks.leftEye, landmarks.rightEye].compactMap({ $0 }) {
                let pts = eye.normalizedPoints
                guard pts.count >= 4 else { continue }
                let xs = pts.map { Double($0.x) }
                let ys = pts.map { Double($0.y) }
                let width = (xs.max() ?? 0) - (xs.min() ?? 0)
                let height = (ys.max() ?? 0) - (ys.min() ?? 0)
                if width > 0 {
                    ratios.append(height / width)
                }
            }
        }

        guard !ratios.isEmpty else { return 1.0 }
        let avgRatio = ratios.reduce(0, +) / Double(ratios.count)
        return min(1.0, avgRatio / 0.22)
    }

    public static func pickBestOfSeries(
        _ items: [MediaLibraryItem],
        sharpnessScores: [String: Double],
        eyesScores: [String: Double] = [:]
    ) -> MediaLibraryItem? {
        items.max { lhs, rhs in
            let eyesL = eyesScores[lhs.id] ?? 1.0
            let eyesR = eyesScores[rhs.id] ?? 1.0
            let openL = eyesL >= 0.65
            let openR = eyesR >= 0.65
            if openL != openR { return !openL && openR }

            let sharpL = sharpnessScores[lhs.id] ?? 0
            let sharpR = sharpnessScores[rhs.id] ?? 0
            if abs(sharpL - sharpR) > 1e-6 { return sharpL < sharpR }

            let resL = (lhs.pixelSize?.width ?? 0) * (lhs.pixelSize?.height ?? 0)
            let resR = (rhs.pixelSize?.width ?? 0) * (rhs.pixelSize?.height ?? 0)
            if resL != resR { return resL < resR }

            return lhs.fileSize < rhs.fileSize
        }
    }

    private static func loadCGImage(at url: URL) -> CGImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
    }

    private static func extractVideoFrame(
        from sourceURL: URL,
        to destURL: URL,
        ffmpegPath: String,
        tracker: ActiveProcessTracker?
    ) async -> Bool {
        if await runFFmpegFrameExtract(from: sourceURL, to: destURL, seekSeconds: "1", ffmpegPath: ffmpegPath, tracker: tracker) {
            return true
        }
        return await runFFmpegFrameExtract(from: sourceURL, to: destURL, seekSeconds: "0", ffmpegPath: ffmpegPath, tracker: tracker)
    }

    private static func runFFmpegFrameExtract(
        from sourceURL: URL,
        to destURL: URL,
        seekSeconds: String,
        ffmpegPath: String,
        tracker: ActiveProcessTracker?
    ) async -> Bool {
        if Task.isCancelled || tracker?.isCancelled == true {
            return false
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ffmpegPath)
        process.arguments = [
            "-y",
            "-ss", seekSeconds,
            "-i", sourceURL.path,
            "-frames:v", "1",
            "-q:v", "4",
            destURL.path
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            tracker?.register(process)
            defer { tracker?.unregister(process) }

            while process.isRunning {
                if Task.isCancelled || tracker?.isCancelled == true {
                    process.terminate()
                    process.waitUntilExit()
                    return false
                }
                try await Task.sleep(nanoseconds: 25_000_000)
            }
            return process.terminationStatus == 0 && FileManager.default.fileExists(atPath: destURL.path)
        } catch {
            return false
        }
    }
}
