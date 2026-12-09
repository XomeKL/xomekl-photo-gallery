import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum MediaProcessorError: LocalizedError {
    case ffmpegNotFound
    case imageLoadFailed(String)
    case imageEncodeFailed(String)
    case videoEncodeFailed(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .ffmpegNotFound:
            return "Не найден ffmpeg. Установите его (например: brew install ffmpeg)."
        case .imageLoadFailed(let name):
            return "Не удалось прочитать изображение: \(name)"
        case .imageEncodeFailed(let name):
            return "Не удалось сохранить изображение: \(name)"
        case .videoEncodeFailed(let msg):
            return "Ошибка обработки видео: \(msg)"
        case .cancelled:
            return "Обработка отменена пользователем"
        }
    }
}

public final class ActiveProcessTracker: @unchecked Sendable {
    private struct TrackedProcess {
        let id: UUID
        let process: Process
        let pid: Int32
    }

    private let lock = NSLock()
    private var processes: [UUID: TrackedProcess] = [:]
    private var idsByProcess: [ObjectIdentifier: UUID] = [:]
    private var cancelled = false

    public init() {}

    public var isCancelled: Bool {
        lock.lock()
        let val = cancelled
        lock.unlock()
        return val
    }

    public var activeCount: Int {
        lock.lock()
        let count = processes.count
        lock.unlock()
        return count
    }

    @discardableResult
    public func register(_ process: Process) -> UUID {
        let id = UUID()
        let pid = process.processIdentifier
        lock.lock()
        let shouldTerminate = cancelled
        if !shouldTerminate {
            processes[id] = TrackedProcess(id: id, process: process, pid: pid)
            idsByProcess[ObjectIdentifier(process)] = id
        }
        lock.unlock()

        if shouldTerminate && process.isRunning {
            process.terminate()
        }
        return id
    }

    public func unregister(_ id: UUID) {
        lock.lock()
        if let entry = processes.removeValue(forKey: id) {
            idsByProcess.removeValue(forKey: ObjectIdentifier(entry.process))
        }
        lock.unlock()
    }

    public func unregister(_ process: Process) {
        lock.lock()
        if let id = idsByProcess.removeValue(forKey: ObjectIdentifier(process)) {
            processes.removeValue(forKey: id)
        }
        lock.unlock()
    }

    public func cancelAll() {
        lock.lock()
        cancelled = true
        let running = Array(processes.values)
        lock.unlock()

        for entry in running where entry.process.isRunning {
            entry.process.terminate()
        }
    }

    public func forceKillAll() {
        lock.lock()
        let running = Array(processes.values)
        lock.unlock()

        for entry in running where entry.process.isRunning && entry.pid > 0 {
            Darwin.kill(entry.pid, SIGKILL)
        }
    }

    public func waitForAllToExit(timeout: TimeInterval) async -> Bool {
        if activeCount == 0 {
            return true
        }
        let deadline = Date().addingTimeInterval(max(0, timeout))
        while Date() < deadline {
            if activeCount == 0 {
                return true
            }
            try? await Task.sleep(nanoseconds: 25_000_000)
        }
        if activeCount == 0 {
            return true
        }
        forceKillAll()
        return activeCount == 0
    }
}

public final class MediaProcessor {
    public static let photoExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "webp", "tiff", "tif", "bmp"
    ]

    public static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "mkv", "avi", "webm", "3gp"
    ]

    public static func isSameOrSubpath(_ child: URL, of parent: URL) -> Bool {
        let childComps = child.standardizedFileURL.pathComponents
        let parentComps = parent.standardizedFileURL.pathComponents
        guard childComps.count >= parentComps.count else { return false }
        return Array(childComps.prefix(parentComps.count)) == parentComps
    }

    public static func findExecutable(named name: String) -> String? {
        var bundledCandidates: [String] = []
        if let resourceURL = Bundle.main.resourceURL {
            bundledCandidates.append(resourceURL.appendingPathComponent(name).path)
        }
        if let executableDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            bundledCandidates.append(executableDir.appendingPathComponent(name).path)
        }
        for path in bundledCandidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }

        let candidates = [
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/usr/bin/\(name)"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        if let envPath = ProcessInfo.processInfo.environment["PATH"] {
            for dir in envPath.split(separator: ":") {
                let candidate = "\(dir)/\(name)"
                if FileManager.default.isExecutableFile(atPath: candidate) {
                    return candidate
                }
            }
        }
        return nil
    }

    public static func scanInput(at url: URL, excluding excludedURL: URL? = nil) -> FolderScanResult {
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        guard exists else {
            return FolderScanResult(items: [], photoCount: 0, videoCount: 0, skippedOtherCount: 0, totalBytes: 0)
        }

        if !isDir.boolValue {
            let ext = url.pathExtension.lowercased()
            let size = fileSize(at: url)
            if photoExtensions.contains(ext) {
                let item = MediaItem(url: url, relativeSubfolder: "", kind: .photo, fileSize: size)
                return FolderScanResult(items: [item], photoCount: 1, videoCount: 0, skippedOtherCount: 0, totalBytes: size)
            } else if videoExtensions.contains(ext) {
                let item = MediaItem(url: url, relativeSubfolder: "", kind: .video, fileSize: size)
                return FolderScanResult(items: [item], photoCount: 0, videoCount: 1, skippedOtherCount: 0, totalBytes: size)
            } else {
                let reason = ext.isEmpty ? "Без расширения (не фото/видео)" : "Формат .\(ext) не поддерживается"
                let skipped = SkippedScanItem(url: url, relativePath: url.lastPathComponent, reason: reason)
                return FolderScanResult(
                    items: [],
                    photoCount: 0,
                    videoCount: 0,
                    skippedOtherCount: 1,
                    skippedOtherItems: [skipped],
                    totalBytes: 0
                )
            }
        }

        return scanFolder(in: url, excluding: excludedURL)
    }

    public static func scanFolder(in rootURL: URL, excluding excludedURL: URL? = nil) -> FolderScanResult {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return FolderScanResult(items: [], photoCount: 0, videoCount: 0, skippedOtherCount: 0, totalBytes: 0)
        }

        let rootComps = rootURL.standardizedFileURL.pathComponents
        var items: [MediaItem] = []
        var photoCount = 0
        var videoCount = 0
        var skippedOtherCount = 0
        var skippedOtherItems: [SkippedScanItem] = []
        var totalBytes: Int64 = 0

        for case let fileURL as URL in enumerator {
            if let excludedURL, isSameOrSubpath(fileURL, of: excludedURL) {
                let values = try? fileURL.resourceValues(forKeys: [.isDirectoryKey])
                if values?.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }

            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true
            else {
                continue
            }

            let parentComps = fileURL.deletingLastPathComponent().standardizedFileURL.pathComponents
            var relSubfolder = ""
            if parentComps.count > rootComps.count && Array(parentComps.prefix(rootComps.count)) == rootComps {
                relSubfolder = parentComps.dropFirst(rootComps.count).joined(separator: "/")
            }

            let ext = fileURL.pathExtension.lowercased()
            let kind: MediaKind
            if photoExtensions.contains(ext) {
                kind = .photo
                photoCount += 1
            } else if videoExtensions.contains(ext) {
                kind = .video
                videoCount += 1
            } else {
                skippedOtherCount += 1
                let relPath = relSubfolder.isEmpty ? fileURL.lastPathComponent : "\(relSubfolder)/\(fileURL.lastPathComponent)"
                let reason = ext.isEmpty ? "Без расширения (не фото/видео)" : "Формат .\(ext) не поддерживается"
                skippedOtherItems.append(SkippedScanItem(url: fileURL, relativePath: relPath, reason: reason))
                continue
            }

            let size = Int64(values.fileSize ?? 0)
            totalBytes += size
            items.append(MediaItem(url: fileURL, relativeSubfolder: relSubfolder, kind: kind, fileSize: size))
        }

        items.sort { $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending }
        skippedOtherItems.sort { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
        return FolderScanResult(
            items: items,
            photoCount: photoCount,
            videoCount: videoCount,
            skippedOtherCount: skippedOtherCount,
            skippedOtherItems: skippedOtherItems,
            totalBytes: totalBytes
        )
    }

    public static func allocateBatchDestination(
        for item: MediaItem,
        captureDate: Date,
        usedFileDateFallback: Bool = false,
        outputRoot: URL,
        settings: ProcessingSettings,
        allocator: OutputNameAllocator
    ) throws -> (url: URL, existsOnDisk: Bool) {
        let baseName: String
        switch settings.namingPreset {
        case .original:
            baseName = item.url.deletingPathExtension().lastPathComponent
        case .dateMinute, .dateSecond:
            baseName = MetadataExtractor.formatDate(captureDate, preset: settings.namingPreset)
        }

        let relSubfolder: String
        if usedFileDateFallback && settings.separateNoExifDateFolder {
            relSubfolder = "_no_date"
        } else {
            relSubfolder = MetadataExtractor.subfolderPath(
                for: captureDate,
                originalSubfolder: item.relativeSubfolder,
                mode: settings.folderStructure
            )
        }
        let destExt: String
        if settings.preset == .noCompression {
            destExt = item.url.pathExtension.lowercased()
        } else {
            switch item.kind {
            case .photo:
                destExt = settings.photoFormat.fileExtension
            case .video:
                destExt = "mp4"
            }
        }

        return try allocator.allocateBatchURL(
            in: outputRoot,
            relativeSubfolder: relSubfolder,
            baseName: baseName,
            fileExtension: destExt
        )
    }

    public static func allocateDestination(
        for item: MediaItem,
        captureDate: Date,
        usedFileDateFallback: Bool = false,
        outputRoot: URL,
        settings: ProcessingSettings,
        allocator: OutputNameAllocator
    ) throws -> URL {
        let (batchURL, existsOnDisk) = try allocateBatchDestination(
            for: item,
            captureDate: captureDate,
            usedFileDateFallback: usedFileDateFallback,
            outputRoot: outputRoot,
            settings: settings,
            allocator: allocator
        )
        if !existsOnDisk {
            return batchURL
        }
        return allocator.reserveUniqueOnDiskURL(for: batchURL)
    }

    public static func processPreparedItem(
        _ item: MediaItem,
        destURL: URL,
        captureDate: Date,
        videoInfo: VideoMetadata?,
        settings: ProcessingSettings,
        ffmpegPath: String?,
        tracker: ActiveProcessTracker,
        runID: UUID? = nil,
        onVideoProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> ProcessingItemOutcome {
        if tracker.isCancelled {
            throw MediaProcessorError.cancelled
        }

        if settings.preset == .noCompression {
            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.copyItem(at: item.url, to: destURL)
            applyFileDates(captureDate, to: destURL)
            return ProcessingItemOutcome(outputSize: fileSize(at: destURL), keptOriginal: true)
        }

        switch item.kind {
        case .photo:
            let outcome = try processPhoto(
                item: item,
                destURL: destURL,
                settings: settings,
                runID: runID
            )
            applyFileDates(captureDate, to: destURL)
            return outcome

        case .video:
            guard let ffmpegPath else {
                throw MediaProcessorError.ffmpegNotFound
            }
            let outcome = try await processVideo(
                item: item,
                destURL: destURL,
                captureDate: captureDate,
                videoInfo: videoInfo,
                settings: settings,
                ffmpegPath: ffmpegPath,
                tracker: tracker,
                runID: runID,
                onProgress: onVideoProgress
            )
            applyFileDates(captureDate, to: destURL)
            return outcome
        }
    }

    private static func processPhoto(
        item: MediaItem,
        destURL: URL,
        settings: ProcessingSettings,
        runID: UUID? = nil
    ) throws -> ProcessingItemOutcome {
        guard let source = CGImageSourceCreateWithURL(item.url as CFURL, nil) else {
            throw MediaProcessorError.imageLoadFailed(item.url.lastPathComponent)
        }

        let props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        let width = props[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = props[kCGImagePropertyPixelHeight] as? Int ?? 0
        let maxOriginalSide = max(width, height)

        let targetMax = settings.photoMaxDimension.rawValue
        let shouldResize = targetMax > 0 && maxOriginalSide > targetMax
        let pixelLimit = shouldResize ? targetMax : max(maxOriginalSide, 1)

        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixelLimit
        ]

        guard var cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            throw MediaProcessorError.imageLoadFailed(item.url.lastPathComponent)
        }

        if settings.photoFormat == .jpeg {
            cgImage = flattenAlphaOnWhite(cgImage)
        }

        let tempFileName = runID.map { "\(UUID().uuidString).\($0.uuidString).\(settings.photoFormat.fileExtension)" }
            ?? "\(UUID().uuidString).\(settings.photoFormat.fileExtension)"
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(tempFileName)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        guard let destination = CGImageDestinationCreateWithURL(
            tempURL as CFURL,
            settings.photoFormat.utTypeIdentifier,
            1,
            nil
        ) else {
            throw MediaProcessorError.imageEncodeFailed(item.url.lastPathComponent)
        }

        var destProps: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: settings.photoQuality / 100.0
        ]

        if settings.preserveMetadata {
            if var exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] {
                exif.removeValue(forKey: kCGImagePropertyOrientation)
                destProps[kCGImagePropertyExifDictionary] = exif
            }
            if !settings.stripGPSOnly, let gps = props[kCGImagePropertyGPSDictionary] {
                destProps[kCGImagePropertyGPSDictionary] = gps
            }
            if var tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                tiff[kCGImagePropertyTIFFOrientation] = 1
                destProps[kCGImagePropertyTIFFDictionary] = tiff
            }
            if let profileName = props[kCGImagePropertyProfileName] {
                destProps[kCGImagePropertyProfileName] = profileName
            }
            destProps[kCGImagePropertyOrientation] = 1
        }

        CGImageDestinationAddImage(destination, cgImage, destProps as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw MediaProcessorError.imageEncodeFailed(item.url.lastPathComponent)
        }

        let encodedSize = fileSize(at: tempURL)
        let inputExt = item.url.pathExtension.lowercased()
        let sameFormat = (inputExt == settings.photoFormat.fileExtension) ||
            (inputExt == "jpeg" && settings.photoFormat == .jpeg)

        if settings.preserveMetadata && !settings.stripGPSOnly && settings.avoidBloatingSameFormat && sameFormat && !shouldResize && encodedSize >= item.fileSize {
            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.copyItem(at: item.url, to: destURL)
            return ProcessingItemOutcome(outputSize: item.fileSize, keptOriginal: true)
        } else {
            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.moveItem(at: tempURL, to: destURL)
            return ProcessingItemOutcome(outputSize: encodedSize, keptOriginal: false)
        }
    }

    private static func flattenAlphaOnWhite(_ image: CGImage) -> CGImage {
        let alpha = image.alphaInfo
        let hasAlpha = (alpha == .first || alpha == .last || alpha == .premultipliedFirst || alpha == .premultipliedLast)
        guard hasAlpha else { return image }

        let width = image.width
        let height = image.height
        let colorSpace: CGColorSpace
        if let cs = image.colorSpace, cs.model == .rgb {
            colorSpace = cs
        } else {
            colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        }

        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return image
        }

        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage() ?? image
    }

    private static func processVideo(
        item: MediaItem,
        destURL: URL,
        captureDate: Date,
        videoInfo: VideoMetadata?,
        settings: ProcessingSettings,
        ffmpegPath: String,
        tracker: ActiveProcessTracker,
        runID: UUID? = nil,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> ProcessingItemOutcome {
        let tempFileName = runID.map { "\(UUID().uuidString).\($0.uuidString).mp4" }
            ?? "\(UUID().uuidString).mp4"
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(tempFileName)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let maxRes = settings.videoMaxResolution.rawValue
        let hasDimensions = (videoInfo?.width != nil && videoInfo?.height != nil)
        let actualShortSide = min(videoInfo?.width ?? 0, videoInfo?.height ?? 0)
        let didResize = (maxRes > 0) && hasDimensions && (actualShortSide > maxRes)
        let isHDR = (videoInfo?.isHDR == true)
        let keepHDR = isHDR && settings.preserveHDR
        let convertHDRToSDR = isHDR && !settings.preserveHDR
        let preferHardware = settings.useHardwareAcceleration && didResize && !isHDR
        var hdrApproximated = false

        do {
            try await encodeVideoAttempt(
                item: item,
                tempURL: tempURL,
                captureDate: captureDate,
                videoInfo: videoInfo,
                settings: settings,
                useHardware: preferHardware,
                keepHDR10Bit: keepHDR,
                applyHDRFilter: convertHDRToSDR,
                ffmpegPath: ffmpegPath,
                tracker: tracker,
                onProgress: onProgress
            )
        } catch let error as MediaProcessorError {
            if case .cancelled = error {
                throw error
            }
            if preferHardware || convertHDRToSDR {
                if convertHDRToSDR {
                    hdrApproximated = true
                }
                try? FileManager.default.removeItem(at: tempURL)
                try await encodeVideoAttempt(
                    item: item,
                    tempURL: tempURL,
                    captureDate: captureDate,
                    videoInfo: videoInfo,
                    settings: settings,
                    useHardware: false,
                    keepHDR10Bit: keepHDR,
                    applyHDRFilter: false,
                    ffmpegPath: ffmpegPath,
                    tracker: tracker,
                    onProgress: onProgress
                )
            } else {
                throw error
            }
        }

        let encodedSize = fileSize(at: tempURL)
        let isMP4 = item.url.pathExtension.lowercased() == "mp4"

        if settings.preserveMetadata && !settings.stripGPSOnly && settings.avoidBloatingSameFormat && isMP4 && hasDimensions && !didResize && encodedSize >= item.fileSize {
            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.copyItem(at: item.url, to: destURL)
            return ProcessingItemOutcome(outputSize: item.fileSize, keptOriginal: true, hdrApproximated: false)
        } else {
            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.moveItem(at: tempURL, to: destURL)
            return ProcessingItemOutcome(outputSize: encodedSize, keptOriginal: false, hdrApproximated: hdrApproximated)
        }
    }

    private static func encodeVideoAttempt(
        item: MediaItem,
        tempURL: URL,
        captureDate: Date,
        videoInfo: VideoMetadata?,
        settings: ProcessingSettings,
        useHardware: Bool,
        keepHDR10Bit: Bool,
        applyHDRFilter: Bool,
        ffmpegPath: String,
        tracker: ActiveProcessTracker,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws {
        var args: [String] = [
            "-nostdin",
            "-y",
            "-nostats",
            "-loglevel", "error",
            "-progress", "pipe:1",
            "-i", item.url.path,
            "-map", "0:v:0"
        ]

        if let audioIndices = videoInfo?.decodableAudioStreamIndices {
            for idx in audioIndices {
                args += ["-map", "0:a:\(idx)"]
            }
        } else {
            args += ["-map", "0:a?"]
        }

        if videoInfo?.hasTextSubtitles == true {
            args += ["-map", "0:s?", "-c:s", "mov_text"]
        } else {
            args += ["-sn"]
        }

        var vfFilters: [String] = []
        let maxRes = settings.videoMaxResolution.rawValue
        if maxRes > 0 {
            vfFilters.append("scale='if(gte(iw,ih),-2,min(iw,\(maxRes)))':'if(gte(iw,ih),min(ih,\(maxRes)),-2)'")
        }
        if applyHDRFilter {
            vfFilters.append("format=gbrpf32le,colorspace=all=bt709:iall=bt2020:trc=linear,tonemap=tonemap=mobius:desat=0,colorspace=all=bt709:trc=bt709,format=yuv420p")
        }
        if !vfFilters.isEmpty {
            args += ["-vf", vfFilters.joined(separator: ",")]
        }

        let isHDR = (videoInfo?.isHDR == true)
        if keepHDR10Bit {
            let baseCrf = settings.videoQuality.crfHEVC
            let crf = max(16, baseCrf - 2)
            let prim = videoInfo?.colorPrimaries ?? "bt2020"
            let trc = videoInfo?.colorTransfer ?? "smpte2084"
            let cs = videoInfo?.colorSpace ?? "bt2020nc"
            args += [
                "-c:v", "libx265",
                "-preset", "fast",
                "-crf", "\(crf)",
                "-pix_fmt", "yuv420p10le",
                "-tag:v", "hvc1",
                "-x265-params", "colorprim=\(prim):transfer=\(trc):colormatrix=\(cs)",
                "-color_primaries", prim,
                "-color_trc", trc,
                "-colorspace", cs
            ]
        } else if useHardware {
            let q = settings.videoQuality.videoToolboxQuality
            switch settings.videoFormat {
            case .mp4H264:
                args += ["-c:v", "h264_videotoolbox", "-q:v", "\(q)", "-pix_fmt", "yuv420p"]
            case .mp4HEVC:
                args += ["-c:v", "hevc_videotoolbox", "-q:v", "\(q)", "-pix_fmt", "yuv420p", "-tag:v", "hvc1"]
            }
        } else {
            switch settings.videoFormat {
            case .mp4H264:
                let baseCrf = settings.videoQuality.crfH264
                let crf = isHDR ? max(16, baseCrf - 3) : baseCrf
                args += ["-c:v", "libx264", "-preset", "fast", "-crf", "\(crf)", "-pix_fmt", "yuv420p"]
            case .mp4HEVC:
                let baseCrf = settings.videoQuality.crfHEVC
                let crf = isHDR ? max(16, baseCrf - 3) : baseCrf
                args += ["-c:v", "libx265", "-preset", "fast", "-crf", "\(crf)", "-pix_fmt", "yuv420p", "-tag:v", "hvc1"]
            }
        }

        if applyHDRFilter {
            args += ["-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709"]
        }

        args += [
            "-c:a", "aac",
            "-b:a", "128k",
            "-map_metadata", settings.preserveMetadata ? "0" : "-1"
        ]

        if settings.preserveMetadata {
            let isoFormatter = ISO8601DateFormatter()
            isoFormatter.formatOptions = [.withInternetDateTime]
            isoFormatter.timeZone = TimeZone(secondsFromGMT: 0)
            let creationStr = isoFormatter.string(from: captureDate)
            args += ["-metadata", "creation_time=\(creationStr)"]
            if settings.stripGPSOnly {
                args += [
                    "-metadata", "location=",
                    "-metadata", "location-eng=",
                    "-metadata", "com.apple.quicktime.location.ISO6709="
                ]
            }
        }

        args += [
            "-movflags", "+faststart",
            tempURL.path
        ]

        let process = Process()
        process.executableURL = URL(fileURLWithPath: ffmpegPath)
        process.arguments = args

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let stderrCollector = DataCollector()
        let totalDurationUs = (videoInfo?.durationSeconds ?? 0) * 1_000_000.0

        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty, totalDurationUs > 0, let onProgress else { return }
            if let text = String(data: chunk, encoding: .utf8) {
                for line in text.split(separator: "\n") {
                    if line.hasPrefix("out_time_us="),
                       let us = Double(line.dropFirst("out_time_us=".count)) {
                        let fraction = min(max(us / totalDurationUs, 0), 0.99)
                        onProgress(fraction)
                    } else if line == "progress=end" {
                        onProgress(1.0)
                    }
                }
            }
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if !chunk.isEmpty {
                stderrCollector.append(chunk)
            }
        }

        let exitCode: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { proc in
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                let remainingErr = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                if !remainingErr.isEmpty {
                    stderrCollector.append(remainingErr)
                }
                continuation.resume(returning: proc.terminationStatus)
            }
            do {
                try process.run()
                tracker.register(process)
            } catch {
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(throwing: error)
            }
        }

        tracker.unregister(process)

        if tracker.isCancelled {
            throw MediaProcessorError.cancelled
        }

        if exitCode != 0 {
            let errText = stderrCollector.utf8String()
            let lastLine = errText.split(separator: "\n").last.map(String.init) ?? "код \(exitCode)"
            throw MediaProcessorError.videoEncodeFailed("\(item.url.lastPathComponent): \(lastLine)")
        }
    }

    public static func uniqueRenamedURL(for targetURL: URL) -> URL {
        let dir = targetURL.deletingLastPathComponent()
        let baseName = targetURL.deletingPathExtension().lastPathComponent
        let ext = targetURL.pathExtension
        let extSuffix = ext.isEmpty ? "" : ".\(ext)"

        var index = 0
        while true {
            let candidate = dir.appendingPathComponent("\(baseName)_\(index)\(extSuffix)")
            if !FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            index += 1
        }
    }

    public static func copyFileWithProgress(
        from sourceURL: URL,
        to destURL: URL,
        captureDate: Date,
        overwriteExisting: Bool,
        tracker: ActiveProcessTracker,
        runID: UUID? = nil,
        onBytesDelta: @Sendable (Int64) -> Void
    ) async throws {
        let fm = FileManager.default
        let destDir = destURL.deletingLastPathComponent()
        try fm.createDirectory(at: destDir, withIntermediateDirectories: true)

        let tempFileName: String
        if let runID {
            tempFileName = ".\(destURL.lastPathComponent).ogpart.\(runID.uuidString).\(UUID().uuidString)"
        } else {
            tempFileName = ".\(destURL.lastPathComponent).ogpart.\(UUID().uuidString)"
        }
        let tempURL = destDir.appendingPathComponent(tempFileName)
        defer { try? fm.removeItem(at: tempURL) }

        let inputHandle = try FileHandle(forReadingFrom: sourceURL)
        defer { try? inputHandle.close() }

        fm.createFile(atPath: tempURL.path, contents: nil)
        let outputHandle = try FileHandle(forWritingTo: tempURL)
        defer { try? outputHandle.close() }

        let chunkSize = 1024 * 1024 // 1 MB
        while true {
            if tracker.isCancelled || Task.isCancelled {
                throw MediaProcessorError.cancelled
            }
            let data = try inputHandle.read(upToCount: chunkSize) ?? Data()
            if data.isEmpty {
                break
            }
            try outputHandle.write(contentsOf: data)
            onBytesDelta(Int64(data.count))
        }

        try outputHandle.synchronize()
        try outputHandle.close()
        try inputHandle.close()

        if overwriteExisting && fm.fileExists(atPath: destURL.path) {
            try fm.removeItem(at: destURL)
        }
        try fm.moveItem(at: tempURL, to: destURL)
        applyFileDates(captureDate, to: destURL)
    }

    private static func applyFileDates(_ date: Date, to url: URL) {
        try? FileManager.default.setAttributes([
            .creationDate: date,
            .modificationDate: date
        ], ofItemAtPath: url.path)
    }

    private static func fileSize(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }
}

private final class DataCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    func utf8String() -> String {
        lock.lock()
        let copy = data
        lock.unlock()
        return String(data: copy, encoding: .utf8) ?? ""
    }
}
