import CryptoKit
import Foundation

public enum MediaLibraryIndexer {
    private static let checkpointInterval = 200

    public static func defaultCacheDirectory() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base
            .appendingPathComponent("com.xomekl.optimize-gallery", isDirectory: true)
            .appendingPathComponent("library", isDirectory: true)
    }

    public static func sha256Hex(of string: String) -> String {
        let digest = SHA256.hash(data: Data(string.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func itemID(for url: URL) -> String {
        sha256Hex(of: url.standardizedFileURL.path)
    }

    public static func indexFileURL(for rootURL: URL, cacheDirectory: URL? = nil) -> URL {
        let dir = cacheDirectory ?? defaultCacheDirectory()
        let rootHash = sha256Hex(of: rootURL.standardizedFileURL.path)
        return dir.appendingPathComponent("index-v\(MediaLibraryItem.currentCacheVersion)-\(rootHash).json")
    }

    public static func loadCachedIndex(for rootURL: URL, cacheDirectory: URL? = nil) -> [MediaLibraryItem] {
        let fileURL = indexFileURL(for: rootURL, cacheDirectory: cacheDirectory)
        guard let data = try? Data(contentsOf: fileURL) else {
            return []
        }
        let decoder = JSONDecoder()
        guard let decoded = try? decoder.decode([MediaLibraryItem].self, from: data) else {
            return []
        }
        return decoded.filter { $0.cacheVersion == MediaLibraryItem.currentCacheVersion }
    }

    public static func saveIndex(_ items: [MediaLibraryItem], for rootURL: URL, cacheDirectory: URL? = nil) throws {
        let fileURL = indexFileURL(for: rootURL, cacheDirectory: cacheDirectory)
        let dirURL = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        let data = try encoder.encode(items)

        let tmpURL = dirURL.appendingPathComponent(".\(fileURL.lastPathComponent).\(UUID().uuidString).tmp")
        do {
            try data.write(to: tmpURL, options: .atomic)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: tmpURL)
            } else {
                try FileManager.default.moveItem(at: tmpURL, to: fileURL)
            }
        } catch {
            try? FileManager.default.removeItem(at: tmpURL)
            throw error
        }
    }

    public static func index(
        root rootURL: URL,
        cacheDirectory: URL? = nil,
        tracker: ActiveProcessTracker? = nil,
        onProgress: (@Sendable (LibraryIndexProgress) -> Void)? = nil
    ) async throws -> LibraryIndexResult {
        try Task.checkCancellation()
        if tracker?.isCancelled == true {
            throw CancellationError()
        }

        let cacheURL = indexFileURL(for: rootURL, cacheDirectory: cacheDirectory)
        let existingItems = loadCachedIndex(for: rootURL, cacheDirectory: cacheDirectory)
        var cachedByID: [String: MediaLibraryItem] = [:]
        cachedByID.reserveCapacity(existingItems.count)
        for item in existingItems {
            cachedByID[item.id] = item
        }

        let scan = MediaProcessor.scanInput(at: rootURL)
        let total = scan.items.count
        let ffprobePath = MediaProcessor.findExecutable(named: "ffprobe")

        var result: [MediaLibraryItem] = []
        result.reserveCapacity(total)

        var cacheHits = 0
        var newlyIndexed = 0

        for (idx, media) in scan.items.enumerated() {
            try Task.checkCancellation()
            if tracker?.isCancelled == true {
                throw CancellationError()
            }

            let id = itemID(for: media.url)
            let mtime = fileModificationDate(at: media.url)

            if let cached = cachedByID[id],
               cached.cacheVersion == MediaLibraryItem.currentCacheVersion,
               cached.fileSize == media.fileSize,
               abs(cached.modifiedAt.timeIntervalSince(mtime)) < 0.001 {
                result.append(cached)
                cacheHits += 1
            } else {
                let built = await buildLibraryItem(
                    id: id,
                    media: media,
                    modifiedAt: mtime,
                    ffprobePath: ffprobePath,
                    tracker: tracker
                )
                result.append(built)
                newlyIndexed += 1

                if newlyIndexed % checkpointInterval == 0 {
                    let processedIDs = Set(result.map(\.id))
                    let remainingCached = existingItems.filter { !processedIDs.contains($0.id) }
                    try? saveIndex(result + remainingCached, for: rootURL, cacheDirectory: cacheDirectory)
                }
            }

            onProgress?(LibraryIndexProgress(
                processed: idx + 1,
                total: total,
                currentFileName: media.url.lastPathComponent
            ))
        }

        result.sort { $0.captureDate > $1.captureDate }
        try saveIndex(result, for: rootURL, cacheDirectory: cacheDirectory)

        return LibraryIndexResult(
            items: result,
            cacheHits: cacheHits,
            newlyIndexed: newlyIndexed,
            cacheFileURL: cacheURL
        )
    }

    public static func filter(
        _ items: [MediaLibraryItem],
        with filter: LibraryFilter,
        duplicateItemIDs: Set<String> = []
    ) -> [MediaLibraryItem] {
        let query = filter.searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return items.filter { item in
            if let kind = filter.kind, item.kind != kind {
                return false
            }
            if let dateFrom = filter.dateFrom, item.captureDate < dateFrom {
                return false
            }
            if let dateTo = filter.dateTo, item.captureDate > dateTo {
                return false
            }
            if filter.onlyWithGPS, !hasReliableGPS(item) {
                return false
            }
            if filter.onlyWithDuplicates, !duplicateItemIDs.contains(item.id) {
                return false
            }
            if let category = filter.category, AIAnalyzer.category(for: item) != category {
                return false
            }
            if !query.isEmpty {
                let fileNameMatches = item.url.lastPathComponent.lowercased().contains(query)
                let labelMatches = item.sceneLabels?.contains { $0.text.lowercased().contains(query) } ?? false
                if !fileNameMatches && !labelMatches {
                    return false
                }
            }
            return true
        }
    }

    public static func hasReliableGPS(_ item: MediaLibraryItem) -> Bool {
        guard item.gps != nil else { return false }
        if let accuracy = item.gpsHorizontalAccuracy, accuracy >= 100.0 {
            return false
        }
        return true
    }

    public static func clusterByLocation(
        _ items: [MediaLibraryItem],
        gridDegrees: Double = 0.05
    ) -> [GeoCluster] {
        let step = max(0.0001, gridDegrees)
        var buckets: [String: [MediaLibraryItem]] = [:]

        for item in items where hasReliableGPS(item) {
            guard let gps = item.gps else { continue }
            let latKey = Int(floor(gps.lat / step))
            let lonKey = Int(floor(gps.lon / step))
            buckets["\(latKey):\(lonKey)", default: []].append(item)
        }

        var clusters: [GeoCluster] = []
        clusters.reserveCapacity(buckets.count)
        for (key, groupItems) in buckets {
            let coords = groupItems.compactMap(\.gps)
            guard let centroid = GeoCoordinate.centroid(of: coords) else { continue }
            clusters.append(GeoCluster(id: key, centroid: centroid, items: groupItems))
        }
        return clusters.sorted { $0.items.count > $1.items.count }
    }

    private static func fileModificationDate(at url: URL) -> Date {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
        return values?.contentModificationDate ?? Date.distantPast
    }

    private static func buildLibraryItem(
        id: String,
        media: MediaItem,
        modifiedAt: Date,
        ffprobePath: String?,
        tracker: ActiveProcessTracker?
    ) async -> MediaLibraryItem {
        switch media.kind {
        case .photo:
            let meta = MetadataExtractor.extractPhotoMetadata(from: media.url)
            let captureDate = meta.captureDate ?? fallbackDate(for: media.url, modifiedAt: modifiedAt)
            let source: DateSource = meta.captureDate != nil ? .exif : .fileDate
            return MediaLibraryItem(
                id: id,
                url: media.url,
                kind: .photo,
                fileSize: media.fileSize,
                modifiedAt: modifiedAt,
                pixelSize: meta.pixelSize,
                captureDate: captureDate,
                dateSource: source,
                gps: meta.gps,
                gpsHorizontalAccuracy: meta.gpsHorizontalAccuracy
            )
        case .video:
            let info = await MetadataExtractor.captureDateAndVideoInfo(for: media, ffprobePath: ffprobePath, tracker: tracker)
            let pixelSize: PixelSize?
            if let w = info.videoInfo?.width, let h = info.videoInfo?.height, w > 0, h > 0 {
                pixelSize = PixelSize(width: w, height: h)
            } else {
                pixelSize = nil
            }
            let source: DateSource = info.usedFileDateFallback ? .fileDate : .videoTag
            return MediaLibraryItem(
                id: id,
                url: media.url,
                kind: .video,
                fileSize: media.fileSize,
                modifiedAt: modifiedAt,
                pixelSize: pixelSize,
                captureDate: info.date,
                dateSource: source,
                gps: nil,
                duration: info.videoInfo?.durationSeconds,
                codec: info.videoInfo?.videoCodecName
            )
        }
    }

    private static func fallbackDate(for url: URL, modifiedAt: Date) -> Date {
        let values = try? url.resourceValues(forKeys: [.creationDateKey])
        return values?.creationDate ?? modifiedAt
    }
}
