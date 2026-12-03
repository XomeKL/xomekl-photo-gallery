import Accelerate
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO

public enum DuplicateThresholds {
    public static let sizeDeltaRatioLimit: Double = 0.25
    public static let pHashDuplicateMax: Int = 8
    public static let pHashSimilarMin: Int = 9
    public static let pHashSimilarMax: Int = 12
    public static let featurePrintSameSceneMax: Float = 0.45
    public static let featurePrintSimilarMax: Float = 0.65
}

public enum DuplicateMatchKind: String, Codable, Sendable {
    case exactSHA256
    case perceptualHash
    case semanticFeaturePrint
}

public struct DuplicateGroup: Identifiable, Sendable {
    public let id: String
    public let items: [MediaLibraryItem]
    public let recommendedKeepID: String
    public let matchKind: DuplicateMatchKind
    public let isSimilarOnly: Bool

    public init(
        id: String,
        items: [MediaLibraryItem],
        recommendedKeepID: String,
        matchKind: DuplicateMatchKind,
        isSimilarOnly: Bool
    ) {
        self.id = id
        self.items = items
        self.recommendedKeepID = recommendedKeepID
        self.matchKind = matchKind
        self.isSimilarOnly = isSimilarOnly
    }
}

public struct DuplicateScanProgress: Equatable, Sendable {
    public let stage: String
    public let processed: Int
    public let total: Int

    public init(stage: String, processed: Int, total: Int) {
        self.stage = stage
        self.processed = processed
        self.total = total
    }
}

public struct DuplicateSearchResult: Sendable {
    public let duplicateGroups: [DuplicateGroup]
    public let similarGroups: [DuplicateGroup]
    public let computedSHA256: [String: String]
    public let computedPHashes: [String: UInt64]

    public init(
        duplicateGroups: [DuplicateGroup],
        similarGroups: [DuplicateGroup],
        computedSHA256: [String: String],
        computedPHashes: [String: UInt64]
    ) {
        self.duplicateGroups = duplicateGroups
        self.similarGroups = similarGroups
        self.computedSHA256 = computedSHA256
        self.computedPHashes = computedPHashes
    }
}

public enum DuplicateFinder {
    private static let shaChunkSize = 1_048_576 // 1 MB
    private static let dctInputSize = 32
    private static let dctLowFreqSize = 8

    private static let dctCosineTable: [[Double]] = {
        let n = Double(dctInputSize)
        var table = Array(repeating: Array(repeating: 0.0, count: dctInputSize), count: dctLowFreqSize)
        for u in 0..<dctLowFreqSize {
            for x in 0..<dctInputSize {
                table[u][x] = cos(((2.0 * Double(x) + 1.0) * Double(u) * .pi) / (2.0 * n))
            }
        }
        return table
    }()

    public static func streamingSHA256(for url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            if Task.isCancelled {
                throw CancellationError()
            }
            let data = try handle.read(upToCount: shaChunkSize) ?? Data()
            if data.isEmpty { break }
            hasher.update(data: data)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func pHash(_ cgImage: CGImage) -> UInt64 {
        let size = dctInputSize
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

        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        var rowDCT = Array(repeating: Array(repeating: 0.0, count: dctLowFreqSize), count: size)
        for y in 0..<size {
            let rowOffset = y * size
            for u in 0..<dctLowFreqSize {
                var sum = 0.0
                let cosRow = dctCosineTable[u]
                for x in 0..<size {
                    sum += Double(pixels[rowOffset + x]) * cosRow[x]
                }
                rowDCT[y][u] = sum
            }
        }

        var acValues: [Double] = []
        acValues.reserveCapacity(63)
        for v in 0..<dctLowFreqSize {
            let cosCol = dctCosineTable[v]
            for u in 0..<dctLowFreqSize {
                if u == 0 && v == 0 { continue } // skip DC
                var sum = 0.0
                for y in 0..<size {
                    sum += rowDCT[y][u] * cosCol[y]
                }
                acValues.append(sum)
            }
        }

        let sorted = acValues.sorted()
        let median = sorted[sorted.count / 2]

        var hash: UInt64 = 0
        for (bitIndex, value) in acValues.enumerated() {
            if value > median {
                hash |= (UInt64(1) << UInt64(bitIndex))
            }
        }
        return hash
    }

    public static func computePHash(for url: URL) -> UInt64? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 64
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            return nil
        }
        return pHash(cgImage)
    }

    public static func hammingDistance(_ a: UInt64, _ b: UInt64) -> Int {
        (a ^ b).nonzeroBitCount
    }

    public static func l2Distance(_ a: [Float], _ b: [Float]) -> Float? {
        guard a.count == b.count, !a.isEmpty else { return nil }
        var sqDist: Float = 0
        vDSP_distancesq(a, 1, b, 1, &sqDist, vDSP_Length(a.count))
        return sqrt(sqDist)
    }

    public static func passesSizePrefilter(_ sizeA: Int64, _ sizeB: Int64) -> Bool {
        let maxSize = max(sizeA, sizeB)
        guard maxSize > 0 else { return true }
        let delta = abs(sizeA - sizeB)
        return Double(delta) / Double(maxSize) < DuplicateThresholds.sizeDeltaRatioLimit
    }

    public static func isLivePhotoCompanionPair(_ a: MediaLibraryItem, _ b: MediaLibraryItem) -> Bool {
        guard a.kind != b.kind else { return false }
        let dirA = a.url.deletingLastPathComponent().standardizedFileURL.path
        let dirB = b.url.deletingLastPathComponent().standardizedFileURL.path
        guard dirA == dirB else { return false }

        let baseA = a.url.deletingPathExtension().lastPathComponent.lowercased()
        let baseB = b.url.deletingPathExtension().lastPathComponent.lowercased()
        guard baseA == baseB else { return false }

        let photoItem = a.kind == .photo ? a : b
        let videoItem = a.kind == .video ? a : b
        let photoExt = photoItem.url.pathExtension.lowercased()
        let videoExt = videoItem.url.pathExtension.lowercased()
        return ["heic", "heif", "jpg", "jpeg"].contains(photoExt) && videoExt == "mov"
    }

    public static func preferredKeepItem(in items: [MediaLibraryItem]) -> MediaLibraryItem? {
        items.max { lhs, rhs in
            let resL = (lhs.pixelSize?.width ?? 0) * (lhs.pixelSize?.height ?? 0)
            let resR = (rhs.pixelSize?.width ?? 0) * (rhs.pixelSize?.height ?? 0)
            if resL != resR { return resL < resR }
            if lhs.fileSize != rhs.fileSize { return lhs.fileSize < rhs.fileSize }
            if lhs.modifiedAt != rhs.modifiedAt { return lhs.modifiedAt < rhs.modifiedAt }
            return lhs.id > rhs.id
        }
    }

    public static func findDuplicates(
        in items: [MediaLibraryItem],
        onProgress: (@Sendable (DuplicateScanProgress) -> Void)? = nil
    ) async throws -> DuplicateSearchResult {
        try Task.checkCancellation()
        guard items.count >= 2 else {
            return DuplicateSearchResult(duplicateGroups: [], similarGroups: [], computedSHA256: [:], computedPHashes: [:])
        }

        let n = items.count
        var shaByID: [String: String] = [:]
        var pHashByID: [String: UInt64] = [:]
        var featurePrintsByID: [String: [Float]] = [:]

        for item in items {
            if let sha = item.sha256 { shaByID[item.id] = sha }
            if let ph = item.pHash { pHashByID[item.id] = ph }
            if let fp = item.featurePrint { featurePrintsByID[item.id] = fp }
        }

        // 1. Exact SHA-256 only for same-kind items sharing the same fileSize.
        var byKindAndSize: [String: [Int]] = [:]
        for (idx, item) in items.enumerated() {
            let key = "\(item.kind.rawValue):\(item.fileSize)"
            byKindAndSize[key, default: []].append(idx)
        }

        let shaCandidateIndices = byKindAndSize.values
            .filter { $0.count >= 2 }
            .flatMap { $0 }

        for (step, idx) in shaCandidateIndices.enumerated() {
            try Task.checkCancellation()
            let item = items[idx]
            if shaByID[item.id] == nil {
                if let sha = try? streamingSHA256(for: item.url) {
                    shaByID[item.id] = sha
                }
            }
            onProgress?(DuplicateScanProgress(
                stage: "Хеширование",
                processed: step + 1,
                total: shaCandidateIndices.count
            ))
        }

        // 2. Perceptual hash for photos that have at least one size-compatible neighbor.
        let photoIndices = items.indices.filter { items[$0].kind == .photo }
        let sortedPhotoIndices = photoIndices.sorted { items[$0].fileSize < items[$1].fileSize }

        var photoCandidatePairs: [(Int, Int)] = []
        var photosNeedingPHash = Set<Int>()

        for posA in 0..<sortedPhotoIndices.count {
            let idxA = sortedPhotoIndices[posA]
            let sizeA = items[idxA].fileSize
            for posB in (posA + 1)..<sortedPhotoIndices.count {
                let idxB = sortedPhotoIndices[posB]
                let sizeB = items[idxB].fileSize
                if !passesSizePrefilter(sizeA, sizeB) {
                    break
                }
                photoCandidatePairs.append((idxA, idxB))
                photosNeedingPHash.insert(idxA)
                photosNeedingPHash.insert(idxB)
            }
        }

        let pHashTargets = photosNeedingPHash.sorted()
        for (step, idx) in pHashTargets.enumerated() {
            try Task.checkCancellation()
            let item = items[idx]
            if pHashByID[item.id] == nil {
                if let hash = computePHash(for: item.url) {
                    pHashByID[item.id] = hash
                }
            }
            onProgress?(DuplicateScanProgress(
                stage: "Анализ изображений",
                processed: step + 1,
                total: pHashTargets.count
            ))
        }

        // 3. Union-Find for duplicate groups vs similar groups.
        var dupUF = DisjointSet(count: n)
        var simUF = DisjointSet(count: n)
        var dupMatchKindForRoot: [Int: DuplicateMatchKind] = [:]
        var simMatchKindForRoot: [Int: DuplicateMatchKind] = [:]

        var indicesBySHA: [String: [Int]] = [:]
        for idx in shaCandidateIndices {
            let item = items[idx]
            if let sha = shaByID[item.id] {
                indicesBySHA["\(item.kind.rawValue):\(sha)", default: []].append(idx)
            }
        }
        for group in indicesBySHA.values where group.count >= 2 {
            let first = group[0]
            for other in group.dropFirst() {
                dupUF.union(first, other)
                dupMatchKindForRoot[dupUF.find(first)] = .exactSHA256
            }
        }

        for (idxA, idxB) in photoCandidatePairs {
            try Task.checkCancellation()
            let itemA = items[idxA]
            let itemB = items[idxB]

            if dupUF.find(idxA) == dupUF.find(idxB) { continue }

            if let phA = pHashByID[itemA.id], let phB = pHashByID[itemB.id] {
                let dist = hammingDistance(phA, phB)
                if dist <= DuplicateThresholds.pHashDuplicateMax {
                    dupUF.union(idxA, idxB)
                    let root = dupUF.find(idxA)
                    if dupMatchKindForRoot[root] == nil {
                        dupMatchKindForRoot[root] = .perceptualHash
                    }
                    continue
                } else if dist >= DuplicateThresholds.pHashSimilarMin && dist <= DuplicateThresholds.pHashSimilarMax {
                    simUF.union(idxA, idxB)
                    let root = simUF.find(idxA)
                    if simMatchKindForRoot[root] == nil {
                        simMatchKindForRoot[root] = .perceptualHash
                    }
                    continue
                }
            }

            if let fpA = featurePrintsByID[itemA.id],
               let fpB = featurePrintsByID[itemB.id],
               let dist = l2Distance(fpA, fpB) {
                if dist <= DuplicateThresholds.featurePrintSameSceneMax {
                    dupUF.union(idxA, idxB)
                    let root = dupUF.find(idxA)
                    if dupMatchKindForRoot[root] == nil {
                        dupMatchKindForRoot[root] = .semanticFeaturePrint
                    }
                } else if dist <= DuplicateThresholds.featurePrintSimilarMax {
                    simUF.union(idxA, idxB)
                    let root = simUF.find(idxA)
                    if simMatchKindForRoot[root] == nil {
                        simMatchKindForRoot[root] = .semanticFeaturePrint
                    }
                }
            }
        }

        let duplicateGroups = buildGroups(
            from: dupUF,
            items: items,
            matchKinds: dupMatchKindForRoot,
            defaultKind: .perceptualHash,
            isSimilarOnly: false
        )

        let duplicatedItemIDs = Set(duplicateGroups.flatMap { $0.items.map(\.id) })
        let rawSimilarGroups = buildGroups(
            from: simUF,
            items: items,
            matchKinds: simMatchKindForRoot,
            defaultKind: .perceptualHash,
            isSimilarOnly: true
        )
        let similarGroups = rawSimilarGroups.filter { group in
            !group.items.allSatisfy { duplicatedItemIDs.contains($0.id) }
        }

        return DuplicateSearchResult(
            duplicateGroups: duplicateGroups,
            similarGroups: similarGroups,
            computedSHA256: shaByID,
            computedPHashes: pHashByID
        )
    }

    private static func buildGroups(
        from uf: DisjointSet,
        items: [MediaLibraryItem],
        matchKinds: [Int: DuplicateMatchKind],
        defaultKind: DuplicateMatchKind,
        isSimilarOnly: Bool
    ) -> [DuplicateGroup] {
        var mutableUF = uf
        var buckets: [Int: [MediaLibraryItem]] = [:]
        for idx in items.indices {
            let root = mutableUF.find(idx)
            buckets[root, default: []].append(items[idx])
        }

        var groups: [DuplicateGroup] = []
        for (root, groupItems) in buckets where groupItems.count >= 2 {
            guard let keep = preferredKeepItem(in: groupItems) else { continue }
            let sortedItems = groupItems.sorted { lhs, rhs in
                if lhs.id == keep.id { return true }
                if rhs.id == keep.id { return false }
                return lhs.url.lastPathComponent < rhs.url.lastPathComponent
            }
            let kind = matchKinds[root] ?? defaultKind
            let prefix = isSimilarOnly ? "sim:" : "dup:"
            groups.append(DuplicateGroup(
                id: prefix + keep.id,
                items: sortedItems,
                recommendedKeepID: keep.id,
                matchKind: kind,
                isSimilarOnly: isSimilarOnly
            ))
        }

        return groups.sorted { lhs, rhs in
            lhs.items.count > rhs.items.count
        }
    }
}

private struct DisjointSet {
    private var parent: [Int]

    init(count: Int) {
        parent = Array(0..<count)
    }

    mutating func find(_ x: Int) -> Int {
        var cur = x
        while parent[cur] != cur {
            parent[cur] = parent[parent[cur]]
            cur = parent[cur]
        }
        return cur
    }

    mutating func union(_ a: Int, _ b: Int) {
        let ra = find(a)
        let rb = find(b)
        if ra != rb {
            parent[rb] = ra
        }
    }
}
