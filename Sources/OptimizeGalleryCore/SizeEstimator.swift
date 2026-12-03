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
            let normalized = (settings.photoQuality - 60.0) / 35.0
            let estimated = 0.22 + normalized * 0.45
            return clampRatio(estimated)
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

        let rawRatio = history?.averageRatio ?? defaultRatio(for: settings)
        let ratio = clampRatio(rawRatio)
        return max(0, Int64((Double(inputBytes) * ratio).rounded()))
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
