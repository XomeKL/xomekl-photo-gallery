import Foundation

/// Cleans up temporary `.ogpart` and run-scoped temp artifacts left behind by a specific run.
public enum TempArtifactCleaner {
    public static func isArtifact(named fileName: String, forRunID runID: UUID) -> Bool {
        let token = runID.uuidString
        return fileName.contains(".ogpart.\(token).") || fileName.contains(".\(token).")
    }

    @discardableResult
    public static func clean(runID: UUID, in directories: [URL]) -> Int {
        let fm = FileManager.default
        var removed = 0

        for dir in directories {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else {
                continue
            }

            // Do not skip hidden files: `.ogpart` temp files start with a leading dot.
            guard let enumerator = fm.enumerator(
                at: dir,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsPackageDescendants]
            ) else {
                continue
            }

            var toRemove: [URL] = []
            for case let fileURL as URL in enumerator {
                let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey])
                guard values?.isRegularFile == true else { continue }
                if isArtifact(named: fileURL.lastPathComponent, forRunID: runID) {
                    toRemove.append(fileURL)
                }
            }

            for fileURL in toRemove {
                do {
                    try fm.removeItem(at: fileURL)
                    removed += 1
                } catch {
                    // Best-effort cleanup; ignore files that are already gone or locked.
                }
            }
        }

        return removed
    }
}
