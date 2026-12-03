import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct ThumbnailProgress: Equatable, Sendable {
    public let completed: Int
    public let total: Int
    public let currentURL: URL
    public let succeeded: Bool

    public init(completed: Int, total: Int, currentURL: URL, succeeded: Bool = true) {
        self.completed = completed
        self.total = total
        self.currentURL = currentURL
        self.succeeded = succeeded
    }
}

public actor ThumbnailCache {
    public static let maxPixelSize = 256
    public static let jpegQuality: Double = 0.70
    public static let defaultMaxBytes: Int64 = 500 * 1024 * 1024
    public static let maxConcurrentTasks = 4

    public let cacheDirectory: URL
    public let maxBytes: Int64
    private let ffmpegPath: String?

    public init(
        cacheDirectory: URL? = nil,
        maxBytes: Int64 = ThumbnailCache.defaultMaxBytes,
        ffmpegPath: String? = MediaProcessor.findExecutable(named: "ffmpeg")
    ) {
        if let cacheDirectory {
            self.cacheDirectory = cacheDirectory
        } else {
            let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            self.cacheDirectory = base
                .appendingPathComponent("com.xomekl.optimize-gallery", isDirectory: true)
                .appendingPathComponent("thumbs", isDirectory: true)
                .appendingPathComponent("v3", isDirectory: true)
        }
        self.maxBytes = maxBytes
        self.ffmpegPath = ffmpegPath
    }

    public static func thumbnailURL(for mediaURL: URL, in directory: URL) -> URL {
        let key = MediaLibraryIndexer.sha256Hex(of: mediaURL.standardizedFileURL.path)
        return directory.appendingPathComponent("\(key).jpg")
    }

    public func thumbnailURL(for mediaURL: URL) -> URL {
        Self.thumbnailURL(for: mediaURL, in: cacheDirectory)
    }

    public func thumbnail(for item: MediaLibraryItem, tracker: ActiveProcessTracker? = nil) async -> URL? {
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let dest = thumbnailURL(for: item.url)

        let ok = await Self.ensureThumbnail(for: item, in: cacheDirectory, ffmpegPath: ffmpegPath, tracker: tracker)
        guard ok else { return nil }

        touchFile(at: dest)
        enforceLRULimit()
        return dest
    }

    public func preheat(items: [MediaLibraryItem], tracker: ActiveProcessTracker? = nil) -> AsyncStream<ThumbnailProgress> {
        let cacheDir = cacheDirectory
        let ffmpeg = ffmpegPath
        let limitBytes = maxBytes

        return AsyncStream { continuation in
            let worker = Task {
                try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
                let total = items.count
                var completed = 0
                var index = 0

                await withTaskGroup(of: (URL, Bool)?.self) { group in
                    func enqueueNext() {
                        guard index < items.count else { return }
                        let item = items[index]
                        index += 1
                        group.addTask {
                            guard !Task.isCancelled, tracker?.isCancelled != true else { return nil }
                            let ok = await Self.ensureThumbnail(for: item, in: cacheDir, ffmpegPath: ffmpeg, tracker: tracker)
                            return (item.url, ok)
                        }
                    }

                    let initialCount = min(Self.maxConcurrentTasks, items.count)
                    for _ in 0..<initialCount {
                        enqueueNext()
                    }

                    while let result = await group.next() {
                        if Task.isCancelled { break }
                        completed += 1
                        if let (url, ok) = result {
                            continuation.yield(ThumbnailProgress(
                                completed: completed,
                                total: total,
                                currentURL: url,
                                succeeded: ok
                            ))
                        }
                        enqueueNext()
                    }
                }

                Self.enforceLRULimit(in: cacheDir, maxBytes: limitBytes)
                continuation.finish()
            }

            continuation.onTermination = { _ in
                worker.cancel()
            }
        }
    }

    private static func ensureThumbnail(
        for item: MediaLibraryItem,
        in directory: URL,
        ffmpegPath: String?,
        tracker: ActiveProcessTracker?
    ) async -> Bool {
        let dest = thumbnailURL(for: item.url, in: directory)
        if FileManager.default.fileExists(atPath: dest.path) {
            let thumbMtime = (try? dest.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
            if thumbMtime >= item.modifiedAt {
                return true
            }
            try? FileManager.default.removeItem(at: dest)
        }
        return await generateThumbnail(
            from: item.url,
            kind: item.kind,
            to: dest,
            ffmpegPath: ffmpegPath,
            tracker: tracker
        )
    }

    public func enforceLRULimit() {
        Self.enforceLRULimit(in: cacheDirectory, maxBytes: maxBytes)
    }

    private func touchFile(at url: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    private static func enforceLRULimit(in directory: URL, maxBytes: Int64) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        struct Entry {
            let url: URL
            let size: Int64
            let mtime: Date
        }

        var entries: [Entry] = []
        var totalSize: Int64 = 0

        for url in urls {
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]),
                  values.isRegularFile == true else {
                continue
            }
            let size = Int64(values.fileSize ?? 0)
            let mtime = values.contentModificationDate ?? Date.distantPast
            entries.append(Entry(url: url, size: size, mtime: mtime))
            totalSize += size
        }

        guard totalSize > maxBytes else { return }

        entries.sort { $0.mtime < $1.mtime }
        for entry in entries {
            if totalSize <= maxBytes { break }
            try? fm.removeItem(at: entry.url)
            totalSize -= entry.size
        }
    }

    private static func generateThumbnail(
        from sourceURL: URL,
        kind: MediaKind,
        to destinationURL: URL,
        ffmpegPath: String?,
        tracker: ActiveProcessTracker?
    ) async -> Bool {
        switch kind {
        case .photo:
            return generatePhotoThumbnail(from: sourceURL, to: destinationURL)
        case .video:
            guard let ffmpegPath else { return false }
            return await generateVideoThumbnail(from: sourceURL, to: destinationURL, ffmpegPath: ffmpegPath, tracker: tracker)
        }
    }

    private static func generatePhotoThumbnail(from sourceURL: URL, to destinationURL: URL) -> Bool {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, sourceOptions as CFDictionary) else {
            return false
        }

        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            return false
        }

        let tmpURL = destinationURL.deletingLastPathComponent()
            .appendingPathComponent(".\(destinationURL.lastPathComponent).\(UUID().uuidString).tmp")
        guard let dest = CGImageDestinationCreateWithURL(tmpURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            return false
        }

        let encodeProps: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: jpegQuality
        ]
        CGImageDestinationAddImage(dest, cgImage, encodeProps as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: tmpURL)
            return false
        }

        do {
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try? FileManager.default.removeItem(at: tmpURL)
            } else {
                try FileManager.default.moveItem(at: tmpURL, to: destinationURL)
            }
            return true
        } catch {
            try? FileManager.default.removeItem(at: tmpURL)
            return false
        }
    }

    private static func generateVideoThumbnail(
        from sourceURL: URL,
        to destinationURL: URL,
        ffmpegPath: String,
        tracker: ActiveProcessTracker?
    ) async -> Bool {
        let tmpURL = destinationURL.deletingLastPathComponent()
            .appendingPathComponent(".\(destinationURL.lastPathComponent).\(UUID().uuidString).tmp.jpg")

        if await runFFmpegThumbnail(from: sourceURL, to: tmpURL, seekSeconds: "1", ffmpegPath: ffmpegPath, tracker: tracker) {
            return moveTempThumbnail(tmpURL, to: destinationURL)
        }
        if await runFFmpegThumbnail(from: sourceURL, to: tmpURL, seekSeconds: "0", ffmpegPath: ffmpegPath, tracker: tracker) {
            return moveTempThumbnail(tmpURL, to: destinationURL)
        }
        try? FileManager.default.removeItem(at: tmpURL)
        return false
    }

    private static func moveTempThumbnail(_ tmpURL: URL, to destinationURL: URL) -> Bool {
        do {
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try? FileManager.default.removeItem(at: tmpURL)
            } else {
                try FileManager.default.moveItem(at: tmpURL, to: destinationURL)
            }
            return true
        } catch {
            try? FileManager.default.removeItem(at: tmpURL)
            return false
        }
    }

    private static func runFFmpegThumbnail(
        from sourceURL: URL,
        to tmpURL: URL,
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
            "-vf", "scale=\(maxPixelSize):-2",
            "-q:v", "6",
            tmpURL.path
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
                    return false
                }
                try await Task.sleep(nanoseconds: 25_000_000)
            }
            return process.terminationStatus == 0 && FileManager.default.fileExists(atPath: tmpURL.path)
        } catch {
            return false
        }
    }
}
