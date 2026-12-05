import Foundation

public struct CompressionStats: Codable, Equatable, Sendable {
    public var sampleCount: Int
    public var totalBytesBefore: Int64
    public var totalBytesAfter: Int64

    public init(sampleCount: Int = 0, totalBytesBefore: Int64 = 0, totalBytesAfter: Int64 = 0) {
        self.sampleCount = sampleCount
        self.totalBytesBefore = totalBytesBefore
        self.totalBytesAfter = totalBytesAfter
    }

    public var averageRatio: Double? {
        guard sampleCount > 0, totalBytesBefore > 0 else { return nil }
        return Double(totalBytesAfter) / Double(totalBytesBefore)
    }
}

public enum SizeEstimator {
    public static let minRatio: Double = 0.05
    public static let maxRatio: Double = 1.0

    public static func clampRatio(_ ratio: Double) -> Double {
        guard ratio.isFinite else { return 0.5 }
        return min(maxRatio, max(minRatio, ratio))
    }

    private static func photoRatio(for settings: ProcessingSettings) -> Double {
        let photoNorm = (settings.photoQuality - 60.0) / 35.0
        let photoBase = 0.22 + photoNorm * 0.45
        let formatFactor: Double = switch settings.photoFormat {
        case .jpeg: 1.0
        case .heic: 0.65
        case .avif: 0.55
        }
        let dimFactor: Double = switch settings.photoMaxDimension {
        case .original: 1.15
        case .p3840: 1.0
        case .p2560: 0.85
        case .p1920: 0.70
        }
        return clampRatio(photoBase * formatFactor * dimFactor)
    }

    private static func videoRatio(for settings: ProcessingSettings) -> Double {
        let videoBase: Double = switch settings.videoQuality {
        case .compact: 0.25
        case .medium: 0.40
        case .high: 0.62
        }
        let videoResFactor: Double = switch settings.videoMaxResolution {
        case .original: 1.15
        case .p2160: 1.0
        case .p1440: 0.90
        case .p1080: 0.80
        case .p720: 0.60
        }
        let videoCodecFactor: Double = switch settings.videoFormat {
        case .mp4H264: 1.0
        case .mp4HEVC: 0.70
        }
        return clampRatio(videoBase * videoResFactor * videoCodecFactor)
    }

    public static func defaultRatio(for settings: ProcessingSettings) -> Double {
        switch settings.preset {
        case .compact:
            return 0.28
        case .balanced:
            return 0.42
        case .highQuality:
            return 0.62
        case .noCompression:
            return 1.0
        case .custom:
            return clampRatio((photoRatio(for: settings) + videoRatio(for: settings)) / 2.0)
        }
    }

    public static func estimateOutputBytes(
        inputBytes: Int64,
        settings: ProcessingSettings,
        history: CompressionStats? = nil
    ) -> Int64 {
        guard inputBytes > 0 else { return 0 }
        if settings.preset == .noCompression {
            return inputBytes
        }

        // For .custom, always recalculate dynamically from current sliders/settings
        // instead of freezing on a historical average from an earlier custom run.
        let rawRatio = (settings.preset == .custom ? nil : history?.averageRatio) ?? defaultRatio(for: settings)
        let ratio = clampRatio(rawRatio)
        return max(0, Int64((Double(inputBytes) * ratio).rounded()))
    }

    public static func estimateOutputBytes(
        photoBytes: Int64,
        videoBytes: Int64,
        settings: ProcessingSettings,
        history: CompressionStats? = nil
    ) -> Int64 {
        let total = photoBytes + videoBytes
        guard total > 0 else { return 0 }
        if settings.preset == .noCompression {
            return total
        }
        if settings.preset != .custom, let avg = history?.averageRatio {
            return max(0, Int64((Double(total) * clampRatio(avg)).rounded()))
        }

        let estPhoto = Double(photoBytes) * photoRatio(for: settings)
        let estVideo = Double(videoBytes) * videoRatio(for: settings)
        return max(0, Int64((estPhoto + estVideo).rounded()))
    }

    public static func recordingRun(
        stats: CompressionStats,
        bytesBefore: Int64,
        bytesAfter: Int64
    ) -> CompressionStats {
        guard bytesBefore > 0, bytesAfter >= 0 else { return stats }
        return CompressionStats(
            sampleCount: stats.sampleCount + 1,
            totalBytesBefore: stats.totalBytesBefore + bytesBefore,
            totalBytesAfter: stats.totalBytesAfter + bytesAfter
        )
    }
}
