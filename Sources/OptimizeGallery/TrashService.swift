import AppKit
import Foundation

struct TrashedFile: Sendable, Equatable {
    let originalURL: URL
    let trashedURL: URL
}

enum TrashServiceError: LocalizedError {
    case recycleFailed(String)

    var errorDescription: String? {
        switch self {
        case .recycleFailed(let message):
            return "Не удалось переместить файлы в корзину: \(message)"
        }
    }
}

@MainActor
final class TrashService: ObservableObject {
    @Published private(set) var lastBatch: [TrashedFile] = []
    @Published private(set) var lastError: String?

    var canUndo: Bool {
        !lastBatch.isEmpty
    }

    func trash(_ urls: [URL]) async -> [TrashedFile] {
        lastError = nil
        guard !urls.isEmpty else { return [] }

        do {
            let recycled = try await Self.recycleOnBackground(urls: urls)
            if !recycled.isEmpty {
                lastBatch = recycled
            }
            return recycled
        } catch {
            lastError = error.localizedDescription
            return []
        }
    }

    func restoreLastBatch() async throws -> [URL] {
        lastError = nil
        let batch = lastBatch
        guard !batch.isEmpty else { return [] }

        let outcome = await Task.detached(priority: .userInitiated) {
            Self.restoreFiles(batch)
        }.value

        lastBatch = outcome.remaining
        if let err = outcome.error {
            lastError = err.localizedDescription
            throw err
        }
        return outcome.restored
    }

    private nonisolated static func recycleOnBackground(urls: [URL]) async throws -> [TrashedFile] {
        try await withCheckedThrowingContinuation { continuation in
            NSWorkspace.shared.recycle(urls) { newURLs, error in
                if let error {
                    continuation.resume(throwing: TrashServiceError.recycleFailed(error.localizedDescription))
                    return
                }
                var result: [TrashedFile] = []
                result.reserveCapacity(newURLs.count)
                for origURL in urls {
                    if let trashedURL = newURLs[origURL] {
                        result.append(TrashedFile(originalURL: origURL, trashedURL: trashedURL))
                    }
                }
                continuation.resume(returning: result)
            }
        }
    }

    private nonisolated static func restoreFiles(_ batch: [TrashedFile]) -> (restored: [URL], remaining: [TrashedFile], error: Error?) {
        let fm = FileManager.default
        var restored: [URL] = []
        restored.reserveCapacity(batch.count)

        for (idx, entry) in batch.enumerated() {
            do {
                let parentDir = entry.originalURL.deletingLastPathComponent()
                if !fm.fileExists(atPath: parentDir.path) {
                    try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
                }
                try fm.moveItem(at: entry.trashedURL, to: entry.originalURL)
                restored.append(entry.originalURL)
            } catch {
                let remaining = Array(batch.dropFirst(idx))
                return (restored, remaining, error)
            }
        }
        return (restored, [], nil)
    }
}
