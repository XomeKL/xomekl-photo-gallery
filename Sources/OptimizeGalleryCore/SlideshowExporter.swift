import Foundation

public enum SlideshowExportError: LocalizedError {
    case ffmpegNotFound
    case noPhotosProvided
    case exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .ffmpegNotFound:
            return "Не найден ffmpeg для сборки слайдшоу."
        case .noPhotosProvided:
            return "Выберите хотя бы одну фотографию для слайдшоу."
        case .exportFailed(let msg):
            return "Ошибка экспорта слайдшоу: \(msg)"
        }
    }
}

public struct SlideshowResult: Sendable {
    public let outputURL: URL
    public let photoCount: Int
    public let expectedDurationSeconds: Double

    public init(outputURL: URL, photoCount: Int, expectedDurationSeconds: Double) {
        self.outputURL = outputURL
        self.photoCount = photoCount
        self.expectedDurationSeconds = expectedDurationSeconds
    }
}

private final class SlideshowStderrCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        // Keep bounded tail (64 KB) for error diagnostics without unbounded growth.
        data.append(chunk)
        if data.count > 65_536 {
            data = data.suffix(65_536)
        }
        lock.unlock()
    }

    func text() -> String {
        lock.lock()
        let copy = data
        lock.unlock()
        return String(data: copy, encoding: .utf8) ?? ""
    }
}

public enum SlideshowExporter {
    public static let minimumSecondsPerPhoto: Double = 2.0
    public static let fadeDuration: Double = 0.5

    public static func clampedSecondsPerPhoto(_ seconds: Double) -> Double {
        max(minimumSecondsPerPhoto, seconds)
    }

    public static func expectedTotalDuration(photoCount: Int, secondsPerPhoto: Double) -> Double {
        guard photoCount > 0 else { return 0 }
        return Double(photoCount) * clampedSecondsPerPhoto(secondsPerPhoto)
    }

    public static func export(
        items: [MediaLibraryItem],
        to outputURL: URL,
        secondsPerPhoto: Double = 3.0,
        resolution: PixelSize = PixelSize(width: 1280, height: 720),
        ffmpegPath: String? = MediaProcessor.findExecutable(named: "ffmpeg"),
        tracker: ActiveProcessTracker? = nil
    ) async throws -> SlideshowResult {
        guard let ffmpegPath else {
            throw SlideshowExportError.ffmpegNotFound
        }

        let photos = items.filter { $0.kind == .photo }
        guard !photos.isEmpty else {
            throw SlideshowExportError.noPhotosProvided
        }

        let step = clampedSecondsPerPhoto(secondsPerPhoto)
        let fade = photos.count > 1 ? fadeDuration : 0.0
        let totalDuration = expectedTotalDuration(photoCount: photos.count, secondsPerPhoto: step)

        var args: [String] = ["-y"]
        for (idx, photo) in photos.enumerated() {
            let clipLength = (idx < photos.count - 1) ? (step + fade) : step
            args += [
                "-loop", "1",
                "-t", String(format: "%.3f", clipLength),
                "-i", photo.url.path
            ]
        }

        let w = resolution.width
        let h = resolution.height
        var filterParts: [String] = []

        for idx in photos.indices {
            let scalePad = "[\(idx):v]scale=\(w):\(h):force_original_aspect_ratio=decrease," +
                "pad=\(w):\(h):(ow-iw)/2:(oh-ih)/2:black,setsar=1,fps=30,format=yuv420p[v\(idx)]"
            filterParts.append(scalePad)
        }

        if photos.count == 1 {
            filterParts.append("[v0]copy[outv]")
        } else {
            var currentLabel = "[v0]"
            for idx in 1..<photos.count {
                let offset = Double(idx) * step
                let nextLabel = (idx == photos.count - 1) ? "[outv]" : "[xf\(idx)]"
                let xfade = "\(currentLabel)[v\(idx)]xfade=transition=fade:duration=\(String(format: "%.3f", fade)):offset=\(String(format: "%.3f", offset))\(nextLabel)"
                filterParts.append(xfade)
                currentLabel = nextLabel
            }
        }

        args += [
            "-filter_complex", filterParts.joined(separator: ";"),
            "-map", "[outv]",
            "-c:v", "libx264",
            "-preset", "medium",
            "-crf", "22",
            "-pix_fmt", "yuv420p",
            "-movflags", "+faststart",
            outputURL.path
        ]

        let parent = outputURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: ffmpegPath)
        process.arguments = args
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        let stderrPipe = Pipe()
        process.standardError = stderrPipe

        let stderrCollector = SlideshowStderrCollector()
        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if !chunk.isEmpty {
                stderrCollector.append(chunk)
            }
        }

        defer {
            stderrPipe.fileHandleForReading.readabilityHandler = nil
        }

        if tracker?.isCancelled == true || Task.isCancelled {
            throw CancellationError()
        }

        try process.run()
        tracker?.register(process)
        defer { tracker?.unregister(process) }

        while process.isRunning {
            if Task.isCancelled || tracker?.isCancelled == true {
                process.terminate()
                process.waitUntilExit()
                try? FileManager.default.removeItem(at: outputURL)
                throw CancellationError()
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }

        if let remaining = try? stderrPipe.fileHandleForReading.readToEnd(), !remaining.isEmpty {
            stderrCollector.append(remaining)
        }

        guard process.terminationStatus == 0 else {
            try? FileManager.default.removeItem(at: outputURL)
            let errText = stderrCollector.text()
            throw SlideshowExportError.exportFailed(errText.isEmpty ? "exit \(process.terminationStatus)" : errText)
        }

        return SlideshowResult(
            outputURL: outputURL,
            photoCount: photos.count,
            expectedDurationSeconds: totalDuration
        )
    }
}
