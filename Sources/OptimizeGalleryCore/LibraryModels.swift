import Foundation

public enum DateSource: String, Codable, Hashable, Sendable {
    case exif
    case videoTag
    case fileDate
}

public struct PixelSize: Codable, Equatable, Hashable, Sendable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

public struct GeoCoordinate: Codable, Equatable, Hashable, Sendable {
    public let lat: Double
    public let lon: Double

    public init(lat: Double, lon: Double) {
        self.lat = lat
        self.lon = lon
    }

    public static func centroid(of coordinates: [GeoCoordinate]) -> GeoCoordinate? {
        guard !coordinates.isEmpty else { return nil }
        let sumLat = coordinates.reduce(0.0) { $0 + $1.lat }
        let sumLon = coordinates.reduce(0.0) { $0 + $1.lon }
        let count = Double(coordinates.count)
        return GeoCoordinate(lat: sumLat / count, lon: sumLon / count)
    }
}

public struct GeoCluster: Identifiable, Sendable {
    public let id: String
    public let centroid: GeoCoordinate
    public let items: [MediaLibraryItem]

    public init(id: String, centroid: GeoCoordinate, items: [MediaLibraryItem]) {
        self.id = id
        self.centroid = centroid
        self.items = items
    }
}

public struct SceneLabel: Codable, Equatable, Hashable, Sendable {
    public let text: String
    public let confidence: Float

    public init(text: String, confidence: Float) {
        self.text = text
        self.confidence = confidence
    }
}

public struct MediaLibraryItem: Identifiable, Codable, Equatable, Sendable {
    public static let currentCacheVersion = 4

    public let id: String
    public let url: URL
    public let kind: MediaKind
    public let fileSize: Int64
    public let modifiedAt: Date
    public let pixelSize: PixelSize?
    public let captureDate: Date
    public let dateSource: DateSource
    public let gps: GeoCoordinate?
    public let gpsHorizontalAccuracy: Double?
    public let duration: Double?
    public let codec: String?
    public let sha256: String?
    public let pHash: UInt64?
    public let featurePrintData: Data?
    public let sceneLabels: [SceneLabel]?
    public let textLength: Int?
    public var cacheVersion: Int

    public var featurePrint: [Float]? {
        guard let featurePrintData else { return nil }
        return Self.decodeFeaturePrint(featurePrintData)
    }

    public init(
        id: String,
        url: URL,
        kind: MediaKind,
        fileSize: Int64,
        modifiedAt: Date,
        pixelSize: PixelSize? = nil,
        captureDate: Date,
        dateSource: DateSource,
        gps: GeoCoordinate? = nil,
        gpsHorizontalAccuracy: Double? = nil,
        duration: Double? = nil,
        codec: String? = nil,
        sha256: String? = nil,
        pHash: UInt64? = nil,
        featurePrintData: Data? = nil,
        sceneLabels: [SceneLabel]? = nil,
        textLength: Int? = nil,
        cacheVersion: Int = MediaLibraryItem.currentCacheVersion
    ) {
        self.id = id
        self.url = url
        self.kind = kind
        self.fileSize = fileSize
        self.modifiedAt = modifiedAt
        self.pixelSize = pixelSize
        self.captureDate = captureDate
        self.dateSource = dateSource
        self.gps = gps
        self.gpsHorizontalAccuracy = gpsHorizontalAccuracy
        self.duration = duration
        self.codec = codec
        self.sha256 = sha256
        self.pHash = pHash
        self.featurePrintData = featurePrintData
        self.sceneLabels = sceneLabels
        self.textLength = textLength
        self.cacheVersion = cacheVersion
    }

    public func updatingHashes(sha256: String?, pHash: UInt64?) -> MediaLibraryItem {
        MediaLibraryItem(
            id: id,
            url: url,
            kind: kind,
            fileSize: fileSize,
            modifiedAt: modifiedAt,
            pixelSize: pixelSize,
            captureDate: captureDate,
            dateSource: dateSource,
            gps: gps,
            gpsHorizontalAccuracy: gpsHorizontalAccuracy,
            duration: duration,
            codec: codec,
            sha256: sha256 ?? self.sha256,
            pHash: pHash ?? self.pHash,
            featurePrintData: featurePrintData,
            sceneLabels: sceneLabels,
            textLength: textLength,
            cacheVersion: cacheVersion
        )
    }

    public func updatingAnnotations(_ annotations: AIAnnotations) -> MediaLibraryItem {
        let fpData = annotations.featurePrint.map { Self.encodeFeaturePrint($0) } ?? featurePrintData
        return MediaLibraryItem(
            id: id,
            url: url,
            kind: kind,
            fileSize: fileSize,
            modifiedAt: modifiedAt,
            pixelSize: pixelSize,
            captureDate: captureDate,
            dateSource: dateSource,
            gps: gps,
            gpsHorizontalAccuracy: gpsHorizontalAccuracy,
            duration: duration,
            codec: codec,
            sha256: sha256,
            pHash: pHash,
            featurePrintData: fpData,
            sceneLabels: annotations.sceneLabels ?? sceneLabels,
            textLength: annotations.textLength,
            cacheVersion: cacheVersion
        )
    }

    public static func encodeFeaturePrint(_ floats: [Float]) -> Data {
        var data = Data(capacity: floats.count * MemoryLayout<UInt32>.size)
        for value in floats {
            var le = value.bitPattern.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        return data
    }

    public static func decodeFeaturePrint(_ data: Data) -> [Float]? {
        let stride = MemoryLayout<UInt32>.size
        guard !data.isEmpty, data.count % stride == 0 else { return nil }
        let count = data.count / stride
        var result: [Float] = []
        result.reserveCapacity(count)
        data.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt32.self)
            for idx in 0..<count {
                let pattern = UInt32(littleEndian: bytes[idx])
                result.append(Float(bitPattern: pattern))
            }
        }
        return result
    }
}

public struct LibraryFilter: Equatable, Sendable {
    public var kind: MediaKind?
    public var dateFrom: Date?
    public var dateTo: Date?
    public var onlyWithGPS: Bool
    public var onlyWithDuplicates: Bool
    public var category: MediaCategory?
    public var searchText: String

    public init(
        kind: MediaKind? = nil,
        dateFrom: Date? = nil,
        dateTo: Date? = nil,
        onlyWithGPS: Bool = false,
        onlyWithDuplicates: Bool = false,
        category: MediaCategory? = nil,
        searchText: String = ""
    ) {
        self.kind = kind
        self.dateFrom = dateFrom
        self.dateTo = dateTo
        self.onlyWithGPS = onlyWithGPS
        self.onlyWithDuplicates = onlyWithDuplicates
        self.category = category
        self.searchText = searchText
    }
}

public struct LibraryIndexProgress: Equatable, Sendable {
    public let processed: Int
    public let total: Int
    public let currentFileName: String

    public init(processed: Int, total: Int, currentFileName: String) {
        self.processed = processed
        self.total = total
        self.currentFileName = currentFileName
    }
}

public struct LibraryIndexResult: Sendable {
    public let items: [MediaLibraryItem]
    public let cacheHits: Int
    public let newlyIndexed: Int
    public let cacheFileURL: URL

    public init(items: [MediaLibraryItem], cacheHits: Int, newlyIndexed: Int, cacheFileURL: URL) {
        self.items = items
        self.cacheHits = cacheHits
        self.newlyIndexed = newlyIndexed
        self.cacheFileURL = cacheFileURL
    }
}
