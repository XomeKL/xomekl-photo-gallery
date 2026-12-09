import Foundation
import ImageIO

public struct PhotoMetadata: Sendable {
    public let captureDate: Date?
    public let pixelSize: PixelSize?
    public let gps: GeoCoordinate?
    public let gpsHorizontalAccuracy: Double?

    public init(
        captureDate: Date? = nil,
        pixelSize: PixelSize? = nil,
        gps: GeoCoordinate? = nil,
        gpsHorizontalAccuracy: Double? = nil
    ) {
        self.captureDate = captureDate
        self.pixelSize = pixelSize
        self.gps = gps
        self.gpsHorizontalAccuracy = gpsHorizontalAccuracy
    }
}

public struct VideoMetadata: Sendable {
    public let captureDate: Date?
    public let durationSeconds: Double?
    public let width: Int?
    public let height: Int?
    public let videoCodecName: String?
    public let isHDR: Bool
    public let colorPrimaries: String?
    public let colorTransfer: String?
    public let colorSpace: String?
    public let hasTextSubtitles: Bool
    public let decodableAudioStreamIndices: [Int]?

    public init(
        captureDate: Date? = nil,
        durationSeconds: Double? = nil,
        width: Int? = nil,
        height: Int? = nil,
        videoCodecName: String? = nil,
        isHDR: Bool = false,
        colorPrimaries: String? = nil,
        colorTransfer: String? = nil,
        colorSpace: String? = nil,
        hasTextSubtitles: Bool = false,
        decodableAudioStreamIndices: [Int]? = nil
    ) {
        self.captureDate = captureDate
        self.durationSeconds = durationSeconds
        self.width = width
        self.height = height
        self.videoCodecName = videoCodecName
        self.isHDR = isHDR
        self.colorPrimaries = colorPrimaries
        self.colorTransfer = colorTransfer
        self.colorSpace = colorSpace
        self.hasTextSubtitles = hasTextSubtitles
        self.decodableAudioStreamIndices = decodableAudioStreamIndices
    }
}

public enum MetadataExtractor {
    private static let textSubtitleCodecs: Set<String> = [
        "subrip", "srt", "ass", "ssa", "mov_text", "webvtt", "text"
    ]

    private static func makeFormatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = format
        return f
    }

    public static func formatDate(_ date: Date, preset: NamingPreset) -> String {
        switch preset {
        case .original:
            return ""
        case .dateMinute:
            return makeFormatter("yyyyMMdd_HHmm").string(from: date)
        case .dateSecond:
            return makeFormatter("yyyyMMdd_HHmmss").string(from: date)
        }
    }

    public static func subfolderPath(
        for date: Date,
        originalSubfolder: String,
        mode: FolderStructureMode
    ) -> String {
        switch mode {
        case .flatten:
            return ""
        case .byYear:
            return makeFormatter("yyyy").string(from: date)
        case .byYearMonth:
            return makeFormatter("yyyy/yyyy-MM").string(from: date)
        case .preserve:
            return originalSubfolder
        }
    }

    public static func captureDateAndVideoInfo(
        for item: MediaItem,
        ffprobePath: String?,
        tracker: ActiveProcessTracker? = nil
    ) async -> (date: Date, videoInfo: VideoMetadata?, usedFileDateFallback: Bool) {
        switch item.kind {
        case .photo:
            if let exifDate = extractPhotoExifDate(from: item.url) {
                return (exifDate, nil, false)
            }
            return (fallbackFileDate(for: item.url), nil, true)
        case .video:
            if let ffprobePath {
                let meta = await extractVideoMetadata(from: item.url, ffprobePath: ffprobePath, tracker: tracker)
                if let videoDate = meta.captureDate {
                    return (videoDate, meta, false)
                }
                return (fallbackFileDate(for: item.url), meta, true)
            }
            return (fallbackFileDate(for: item.url), nil, true)
        }
    }

    public static func extractPhotoMetadata(from url: URL) -> PhotoMetadata {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else {
            return PhotoMetadata()
        }

        let exifParser = makeFormatter("yyyy:MM:dd HH:mm:ss")
        var captureDate: Date?

        if let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            if let str = exif[kCGImagePropertyExifDateTimeOriginal] as? String,
               let date = exifParser.date(from: str) {
                captureDate = date
            } else if let str = exif[kCGImagePropertyExifDateTimeDigitized] as? String,
                      let date = exifParser.date(from: str) {
                captureDate = date
            }
        }

        if captureDate == nil,
           let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any],
           let str = tiff[kCGImagePropertyTIFFDateTime] as? String,
           let date = exifParser.date(from: str) {
            captureDate = date
        }

        var pixelSize: PixelSize?
        if let rawWidth = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
           let rawHeight = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
           rawWidth > 0, rawHeight > 0 {
            let orientation = (props[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
            if (5...8).contains(orientation) {
                pixelSize = PixelSize(width: rawHeight, height: rawWidth)
            } else {
                pixelSize = PixelSize(width: rawWidth, height: rawHeight)
            }
        }

        var gps: GeoCoordinate?
        var gpsAccuracy: Double?
        if let gpsDict = props[kCGImagePropertyGPSDictionary] as? [CFString: Any],
           var lat = (gpsDict[kCGImagePropertyGPSLatitude] as? NSNumber)?.doubleValue,
           var lon = (gpsDict[kCGImagePropertyGPSLongitude] as? NSNumber)?.doubleValue {
            if let latRef = gpsDict[kCGImagePropertyGPSLatitudeRef] as? String,
               latRef.uppercased() == "S" {
                lat = -abs(lat)
            }
            if let lonRef = gpsDict[kCGImagePropertyGPSLongitudeRef] as? String,
               lonRef.uppercased() == "W" {
                lon = -abs(lon)
            }
            gps = GeoCoordinate(lat: lat, lon: lon)
            gpsAccuracy = (gpsDict[kCGImagePropertyGPSHPositioningError] as? NSNumber)?.doubleValue
        }

        return PhotoMetadata(
            captureDate: captureDate,
            pixelSize: pixelSize,
            gps: gps,
            gpsHorizontalAccuracy: gpsAccuracy
        )
    }

    private static func extractPhotoExifDate(from url: URL) -> Date? {
        extractPhotoMetadata(from: url).captureDate
    }

    private static func extractVideoMetadata(
        from url: URL,
        ffprobePath: String,
        tracker: ActiveProcessTracker?
    ) async -> VideoMetadata {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ffprobePath)
        process.arguments = [
            "-v", "quiet",
            "-analyzeduration", "5000000",
            "-probesize", "5000000",
            "-print_format", "json",
            "-show_entries", "format=duration:format_tags=creation_time,com.apple.quicktime.creationdate:stream=codec_type,codec_name,width,height,color_primaries,color_transfer,color_space:stream_tags=creation_time",
            url.path
        ]

        let pipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        let outputData: Data
        do {
            let collector = ProbeDataCollector()
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if !chunk.isEmpty {
                    collector.append(chunk)
                }
            }

            let status: Int32 = try await withCheckedThrowingContinuation { continuation in
                process.terminationHandler = { proc in
                    pipe.fileHandleForReading.readabilityHandler = nil
                    let tail = pipe.fileHandleForReading.readDataToEndOfFile()
                    if !tail.isEmpty {
                        collector.append(tail)
                    }
                    continuation.resume(returning: proc.terminationStatus)
                }
                do {
                    try process.run()
                    tracker?.register(process)
                } catch {
                    pipe.fileHandleForReading.readabilityHandler = nil
                    continuation.resume(throwing: error)
                }
            }

            tracker?.unregister(process)

            guard status == 0 else {
                return VideoMetadata()
            }
            outputData = collector.dataCopy()
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            return VideoMetadata()
        }

        guard let json = try? JSONSerialization.jsonObject(with: outputData) as? [String: Any] else {
            return VideoMetadata()
        }

        var duration: Double?
        var foundDate: Date?
        var width: Int?
        var height: Int?
        var videoCodecName: String?
        var isHDR = false
        var colorPrimaries: String?
        var colorTransfer: String?
        var colorSpace: String?
        var hasTextSubtitles = false
        var audioOrdinal = 0
        var decodableAudioIndices: [Int] = []
        var hasUnsupportedAudio = false
        let unsupportedAudioCodecs: Set<String> = ["apple_apac", "apac", "unknown", ""]

        if let format = json["format"] as? [String: Any] {
            if let durStr = format["duration"] as? String, let dur = Double(durStr), dur > 0 {
                duration = dur
            }
            if let tags = format["tags"] as? [String: Any] {
                if let quicktimeDate = tags["com.apple.quicktime.creationdate"] as? String,
                   let parsed = parseISO8601(quicktimeDate) {
                    foundDate = parsed
                } else if let creationTime = tags["creation_time"] as? String,
                          let parsed = parseISO8601(creationTime) {
                    foundDate = parsed
                }
            }
        }

        if let streams = json["streams"] as? [[String: Any]] {
            for stream in streams {
                let codecType = (stream["codec_type"] as? String)?.lowercased()
                if codecType == "video" && width == nil {
                    width = stream["width"] as? Int
                    height = stream["height"] as? Int
                    videoCodecName = (stream["codec_name"] as? String)?.lowercased()
                    colorPrimaries = (stream["color_primaries"] as? String)?.lowercased()
                    colorTransfer = (stream["color_transfer"] as? String)?.lowercased()
                    colorSpace = (stream["color_space"] as? String)?.lowercased()
                    if let transfer = colorTransfer,
                       transfer == "smpte2084" || transfer == "arib-std-b67" {
                        isHDR = true
                    }
                } else if codecType == "audio" {
                    let codecName = (stream["codec_name"] as? String)?.lowercased() ?? ""
                    if unsupportedAudioCodecs.contains(codecName) {
                        hasUnsupportedAudio = true
                    } else {
                        decodableAudioIndices.append(audioOrdinal)
                    }
                    audioOrdinal += 1
                } else if codecType == "subtitle" {
                    if let codecName = (stream["codec_name"] as? String)?.lowercased(),
                       textSubtitleCodecs.contains(codecName) {
                        hasTextSubtitles = true
                    }
                }

                if foundDate == nil,
                   let tags = stream["tags"] as? [String: Any],
                   let creationTime = tags["creation_time"] as? String,
                   let parsed = parseISO8601(creationTime) {
                    foundDate = parsed
                }
            }
        }

        return VideoMetadata(
            captureDate: foundDate,
            durationSeconds: duration,
            width: width,
            height: height,
            videoCodecName: videoCodecName,
            isHDR: isHDR,
            colorPrimaries: colorPrimaries,
            colorTransfer: colorTransfer,
            colorSpace: colorSpace,
            hasTextSubtitles: hasTextSubtitles,
            decodableAudioStreamIndices: hasUnsupportedAudio ? decodableAudioIndices : nil
        )
    }

    private static func parseISO8601(_ string: String) -> Date? {
        let primary = string.split(separator: ";").first.map(String.init)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? string
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoFrac.date(from: primary) { return d }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: primary) { return d }

        return makeFormatter("yyyy-MM-dd HH:mm:ss").date(from: primary)
    }

    private static func fallbackFileDate(for url: URL) -> Date {
        let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        return values?.creationDate ?? values?.contentModificationDate ?? Date()
    }
}

public final class OutputNameAllocator {
    private var usedPaths: Set<String> = []

    public init() {}

    /// Pre-registers an already allocated URL so subsequent batch allocations avoid colliding with it.
    public func reserve(url: URL) {
        usedPaths.insert(url.path)
        usedPaths.insert(url.standardizedFileURL.path)
    }

    /// Pre-registers an already allocated relative path under `outputRoot` (e.g. when resuming a job).
    public func reserve(in outputRoot: URL, relativePath: String) {
        guard !relativePath.isEmpty else { return }
        let parts = relativePath.split(separator: "/").map(String.init)
        var url = outputRoot
        for (idx, part) in parts.enumerated() {
            let isDir = idx < parts.count - 1
            url = url.appendingPathComponent(part, isDirectory: isDir)
        }
        reserve(url: url)
    }

    /// Allocates a unique URL within the current batch (`usedPaths` only) and reports whether it already exists on disk.
    public func allocateBatchURL(
        in outputRoot: URL,
        relativeSubfolder: String,
        baseName: String,
        fileExtension: String
    ) throws -> (url: URL, existsOnDisk: Bool) {
        let targetDir: URL
        if relativeSubfolder.isEmpty {
            targetDir = outputRoot
        } else {
            targetDir = outputRoot.appendingPathComponent(relativeSubfolder, isDirectory: true)
        }

        try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)

        let extSuffix = fileExtension.isEmpty ? "" : ".\(fileExtension)"
        var candidate = targetDir.appendingPathComponent("\(baseName)\(extSuffix)")

        if !usedPaths.contains(candidate.path) {
            usedPaths.insert(candidate.path)
            return (candidate, FileManager.default.fileExists(atPath: candidate.path))
        }

        var index = 0
        while true {
            candidate = targetDir.appendingPathComponent("\(baseName)_\(index)\(extSuffix)")
            if !usedPaths.contains(candidate.path) {
                usedPaths.insert(candidate.path)
                return (candidate, FileManager.default.fileExists(atPath: candidate.path))
            }
            index += 1
        }
    }

    /// Finds the next `_0`, `_1`, ... URL that is free both in `usedPaths` and on disk.
    public func reserveUniqueOnDiskURL(for candidateURL: URL) -> URL {
        let dir = candidateURL.deletingLastPathComponent()
        let baseName = candidateURL.deletingPathExtension().lastPathComponent
        let ext = candidateURL.pathExtension
        let extSuffix = ext.isEmpty ? "" : ".\(ext)"

        var index = 0
        while true {
            let next = dir.appendingPathComponent("\(baseName)_\(index)\(extSuffix)")
            if !isOccupied(next) {
                usedPaths.insert(next.path)
                return next
            }
            index += 1
        }
    }

    public func allocateURL(
        in outputRoot: URL,
        relativeSubfolder: String,
        baseName: String,
        fileExtension: String
    ) throws -> URL {
        let (batchURL, existsOnDisk) = try allocateBatchURL(
            in: outputRoot,
            relativeSubfolder: relativeSubfolder,
            baseName: baseName,
            fileExtension: fileExtension
        )
        if !existsOnDisk {
            return batchURL
        }
        return reserveUniqueOnDiskURL(for: batchURL)
    }

    private func isOccupied(_ url: URL) -> Bool {
        usedPaths.contains(url.path) || FileManager.default.fileExists(atPath: url.path)
    }
}

private final class ProbeDataCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }

    func dataCopy() -> Data {
        lock.lock()
        let copy = data
        lock.unlock()
        return copy
    }
}
