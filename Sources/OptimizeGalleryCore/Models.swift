import Foundation
import UniformTypeIdentifiers

public enum CompressionPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case compact = "Компактный"
    case balanced = "Сбалансированный"
    case highQuality = "Высокое качество"
    case noCompression = "Без сжатия"
    case custom = "Свои настройки"

    public var id: String { rawValue }

    public static var selectableCases: [CompressionPreset] {
        [.compact, .balanced, .highQuality, .noCompression, .custom]
    }

    public var subtitle: String {
        switch self {
        case .compact:
            return "Минимум веса для мессенджеров (фото до 1920px, качество 75%, видео 720p)"
        case .balanced:
            return "Оптимально по весу и качеству (фото до 2560px, качество 85%, видео 1080p)"
        case .highQuality:
            return "Бережное сжатие для архива (фото до 3840px, качество 92%, видео до 4K)"
        case .noCompression:
            return "Файлы не сжимаются — только копирование и переименование"
        case .custom:
            return "Пользовательские параметры фото и видео"
        }
    }
}

public enum PhotoOutputFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case jpeg = "JPEG (.jpg)"
    case heic = "HEIC (.heic)"
    case avif = "AVIF (.avif)"

    public var id: String { rawValue }

    public var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .heic: return "heic"
        case .avif: return "avif"
        }
    }

    public var utTypeIdentifier: CFString {
        switch self {
        case .jpeg: return UTType.jpeg.identifier as CFString
        case .heic: return UTType.heic.identifier as CFString
        case .avif: return "public.avif" as CFString
        }
    }
}

public enum PhotoMaxDimension: Int, CaseIterable, Identifiable, Codable, Sendable {
    case p1920 = 1920
    case p2560 = 2560
    case p3840 = 3840
    case original = 0

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .p1920: return "1920 px"
        case .p2560: return "2560 px"
        case .p3840: return "3840 px (4K)"
        case .original: return "Оригинал"
        }
    }
}

public enum VideoOutputFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case mp4H264 = "MP4 (H.264)"
    case mp4HEVC = "MP4 (H.265)"

    public var id: String { rawValue }
}

public enum VideoMaxResolution: Int, CaseIterable, Identifiable, Codable, Sendable {
    case p720 = 720
    case p1080 = 1080
    case p1440 = 1440
    case p2160 = 2160
    case original = 0

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .p720: return "720p (HD)"
        case .p1080: return "1080p (Full HD)"
        case .p1440: return "1440p (2K)"
        case .p2160: return "2160p (4K)"
        case .original: return "Оригинал"
        }
    }
}

public enum VideoQualityLevel: String, CaseIterable, Identifiable, Codable, Sendable {
    case compact = "Компактное"
    case medium = "Среднее"
    case high = "Высокое"

    public var id: String { rawValue }

    public var crfH264: Int {
        switch self {
        case .compact: return 28
        case .medium: return 23
        case .high: return 19
        }
    }

    public var crfHEVC: Int {
        switch self {
        case .compact: return 30
        case .medium: return 25
        case .high: return 21
        }
    }

    /// VideoToolbox quality scale (1..100, higher is better quality)
    public var videoToolboxQuality: Int {
        switch self {
        case .compact: return 45
        case .medium: return 62
        case .high: return 78
        }
    }
}

public enum NamingPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case original = "Исходное имя"
    case dateMinute = "YYYYMMDD_HHMM"
    case dateSecond = "YYYYMMDD_HHMMSS"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .original:
            return "Сохранить исходное имя файла"
        case .dateMinute:
            return "Например: 20261203_1425 (дубли: _0, _1…)"
        case .dateSecond:
            return "Например: 20261203_142538 (дубли: _0, _1…)"
        }
    }
}

public enum FolderStructureMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case flatten = "В одну папку"
    case byYear = "По годам"
    case byYearMonth = "По годам и месяцам"
    case preserve = "Исходные подпапки"

    public var id: String { rawValue }

    public var exampleText: String {
        switch self {
        case .flatten:
            return "Все файлы складываются в корень папки назначения"
        case .byYear:
            return "Например: 2026/20261203_1425.jpg"
        case .byYearMonth:
            return "Например: 2026/2026-12/20261203_1425.jpg"
        case .preserve:
            return "Сохраняется структура подпапок из исходной папки"
        }
    }
}

public enum ServerCollisionResolution: Sendable {
    case skip(applyToAll: Bool)
    case rename(applyToAll: Bool)
    case overwrite(applyToAll: Bool)
    case cancel
}

public enum ServerCollisionAllPolicy: Sendable {
    case skipAll
    case renameAll
    case overwriteAll
}

public enum ServerCollisionMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case ask = "Спрашивать"
    case skipAll = "Пропускать"
    case renameAll = "Переименовать"
    case overwriteAll = "Перезаписывать"

    public var id: String { rawValue }
}

public struct FileCollisionPrompt: Identifiable, Sendable {
    public let id = UUID()
    public let fileName: String
    public let existingURL: URL
    public let existingSize: Int64
    public let newSize: Int64?
    public let isServer: Bool

    public init(fileName: String, existingURL: URL, existingSize: Int64, newSize: Int64?, isServer: Bool) {
        self.fileName = fileName
        self.existingURL = existingURL
        self.existingSize = existingSize
        self.newSize = newSize
        self.isServer = isServer
    }
}

public struct ProcessingSettings: Codable, Equatable, Sendable {
    public var preset: CompressionPreset = .balanced
    public var includePhotos: Bool = true
    public var includeVideos: Bool = true
    public var photoFormat: PhotoOutputFormat = .jpeg
    public var photoMaxDimension: PhotoMaxDimension = .p2560
    public var photoQuality: Double = 85 // 60...95
    public var videoFormat: VideoOutputFormat = .mp4H264
    public var videoMaxResolution: VideoMaxResolution = .p1080
    public var videoQuality: VideoQualityLevel = .medium
    public var useHardwareAcceleration: Bool = true
    public var preserveHDR: Bool = true
    public var namingPreset: NamingPreset = .dateMinute
    public var folderStructure: FolderStructureMode = .flatten
    public var separateNoExifDateFolder: Bool = false
    public var preserveMetadata: Bool = true
    public var stripGPSOnly: Bool = false
    public var avoidBloatingSameFormat: Bool = true
    public var uploadToServerEnabled: Bool = false
    public var serverPath: String = "/Volumes/Files/Photo"
    public var serverCollisionMode: ServerCollisionMode = .ask
    public var serverUploadConcurrency: Int = 2

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = ProcessingSettings()
        preset = try c.decodeIfPresent(CompressionPreset.self, forKey: .preset) ?? defaults.preset
        includePhotos = try c.decodeIfPresent(Bool.self, forKey: .includePhotos) ?? defaults.includePhotos
        includeVideos = try c.decodeIfPresent(Bool.self, forKey: .includeVideos) ?? defaults.includeVideos
        photoFormat = try c.decodeIfPresent(PhotoOutputFormat.self, forKey: .photoFormat) ?? defaults.photoFormat
        photoMaxDimension = try c.decodeIfPresent(PhotoMaxDimension.self, forKey: .photoMaxDimension) ?? defaults.photoMaxDimension
        photoQuality = try c.decodeIfPresent(Double.self, forKey: .photoQuality) ?? defaults.photoQuality
        videoFormat = try c.decodeIfPresent(VideoOutputFormat.self, forKey: .videoFormat) ?? defaults.videoFormat
        videoMaxResolution = try c.decodeIfPresent(VideoMaxResolution.self, forKey: .videoMaxResolution) ?? defaults.videoMaxResolution
        videoQuality = try c.decodeIfPresent(VideoQualityLevel.self, forKey: .videoQuality) ?? defaults.videoQuality
        useHardwareAcceleration = try c.decodeIfPresent(Bool.self, forKey: .useHardwareAcceleration) ?? defaults.useHardwareAcceleration
        preserveHDR = try c.decodeIfPresent(Bool.self, forKey: .preserveHDR) ?? defaults.preserveHDR
        namingPreset = try c.decodeIfPresent(NamingPreset.self, forKey: .namingPreset) ?? defaults.namingPreset
        folderStructure = try c.decodeIfPresent(FolderStructureMode.self, forKey: .folderStructure) ?? defaults.folderStructure
        separateNoExifDateFolder = try c.decodeIfPresent(Bool.self, forKey: .separateNoExifDateFolder) ?? defaults.separateNoExifDateFolder
        preserveMetadata = try c.decodeIfPresent(Bool.self, forKey: .preserveMetadata) ?? defaults.preserveMetadata
        stripGPSOnly = try c.decodeIfPresent(Bool.self, forKey: .stripGPSOnly) ?? defaults.stripGPSOnly
        avoidBloatingSameFormat = try c.decodeIfPresent(Bool.self, forKey: .avoidBloatingSameFormat) ?? defaults.avoidBloatingSameFormat
        uploadToServerEnabled = try c.decodeIfPresent(Bool.self, forKey: .uploadToServerEnabled) ?? defaults.uploadToServerEnabled
        serverPath = try c.decodeIfPresent(String.self, forKey: .serverPath) ?? defaults.serverPath
        serverCollisionMode = try c.decodeIfPresent(ServerCollisionMode.self, forKey: .serverCollisionMode) ?? defaults.serverCollisionMode
        let decodedConcurrency = try c.decodeIfPresent(Int.self, forKey: .serverUploadConcurrency) ?? defaults.serverUploadConcurrency
        serverUploadConcurrency = min(4, max(1, decodedConcurrency))
    }

    public mutating func applyPreset(_ newPreset: CompressionPreset) {
        preset = newPreset
        switch newPreset {
        case .compact:
            photoFormat = .jpeg
            photoMaxDimension = .p1920
            photoQuality = 75
            videoFormat = .mp4H264
            videoMaxResolution = .p720
            videoQuality = .compact
        case .balanced:
            photoFormat = .jpeg
            photoMaxDimension = .p2560
            photoQuality = 85
            videoFormat = .mp4H264
            videoMaxResolution = .p1080
            videoQuality = .medium
        case .highQuality:
            photoFormat = .jpeg
            photoMaxDimension = .p3840
            photoQuality = 92
            videoFormat = .mp4H264
            videoMaxResolution = .p2160
            videoQuality = .high
        case .noCompression, .custom:
            break
        }
    }
}

public enum MediaKind: String, Codable, Hashable, Sendable {
    case photo
    case video
}

public struct MediaItem: Sendable {
    public let url: URL
    public let relativeSubfolder: String
    public let kind: MediaKind
    public let fileSize: Int64

    public init(url: URL, relativeSubfolder: String, kind: MediaKind, fileSize: Int64) {
        self.url = url
        self.relativeSubfolder = relativeSubfolder
        self.kind = kind
        self.fileSize = fileSize
    }
}

public struct SkippedScanItem: Sendable, Equatable {
    public let url: URL
    public let relativePath: String
    public let reason: String

    public init(url: URL, relativePath: String, reason: String) {
        self.url = url
        self.relativePath = relativePath
        self.reason = reason
    }
}

public struct FolderScanResult: Sendable {
    public let items: [MediaItem]
    public let photoCount: Int
    public let videoCount: Int
    public let skippedOtherCount: Int
    public let skippedOtherItems: [SkippedScanItem]
    public let totalBytes: Int64

    public init(
        items: [MediaItem],
        photoCount: Int,
        videoCount: Int,
        skippedOtherCount: Int,
        skippedOtherItems: [SkippedScanItem] = [],
        totalBytes: Int64
    ) {
        self.items = items
        self.photoCount = photoCount
        self.videoCount = videoCount
        self.skippedOtherCount = skippedOtherCount
        self.skippedOtherItems = skippedOtherItems
        self.totalBytes = totalBytes
    }
}

public enum ProcessingPhase: Equatable, Sendable {
    case idle
    case processingMedia
    case uploadingToServer
}

public struct ProcessingItemOutcome: Sendable {
    public let outputSize: Int64
    public let keptOriginal: Bool
    public let hdrApproximated: Bool

    public init(outputSize: Int64, keptOriginal: Bool, hdrApproximated: Bool = false) {
        self.outputSize = outputSize
        self.keptOriginal = keptOriginal
        self.hdrApproximated = hdrApproximated
    }
}

public struct ProcessingResultSummary: Sendable {
    public var totalFiles: Int = 0
    public var succeededFiles: Int = 0
    public var failedFiles: Int = 0
    public var skippedLocalFiles: Int = 0
    public var keptOriginalFiles: Int = 0
    public var hdrApproximatedFiles: Int = 0
    public var dateFallbackFiles: Int = 0
    public var skippedOtherFiles: Int = 0
    public var bytesBefore: Int64 = 0
    public var bytesAfter: Int64 = 0
    public var uploadedFiles: Int = 0
    public var skippedUploadFiles: Int = 0
    public var failedUploadFiles: Int = 0
    public var uploadedBytes: Int64 = 0
    public var uploadAttempted: Bool = false
    public var elapsedSeconds: TimeInterval = 0
    public var wasCancelled: Bool = false
    public var errors: [String] = []

    public init(
        totalFiles: Int = 0,
        failedFiles: Int = 0,
        skippedOtherFiles: Int = 0,
        errors: [String] = []
    ) {
        self.totalFiles = totalFiles
        self.failedFiles = failedFiles
        self.skippedOtherFiles = skippedOtherFiles
        self.errors = errors
    }

    public var signedSavedBytes: Int64 {
        bytesBefore - bytesAfter
    }

    public var isSizeIncreased: Bool {
        bytesAfter > bytesBefore
    }

    public var absDeltaBytes: Int64 {
        abs(bytesBefore - bytesAfter)
    }

    public var absDeltaPercent: Double {
        guard bytesBefore > 0 else { return 0 }
        return abs(Double(bytesBefore - bytesAfter)) / Double(bytesBefore) * 100.0
    }
}
