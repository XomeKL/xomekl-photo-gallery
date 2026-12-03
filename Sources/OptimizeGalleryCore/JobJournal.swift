import CryptoKit
import Foundation

public enum JobPhase: String, Codable, Sendable, Equatable {
    case processingMedia
    case uploadingToServer
}

public enum JobStatus: String, Codable, Sendable, Equatable {
    case pending
    case done
    case failed
    case skipped
}

public struct JobEntry: Codable, Sendable, Equatable {
    public var srcPath: String
    public var srcSize: Int64
    public var srcModified: Date
    public var destRelativePath: String
    public var destSize: Int64?
    public var captureDate: Date
    public var serverRelativePath: String?
    public var localStatus: JobStatus
    public var uploadStatus: JobStatus
    public var error: String?

    public init(
        srcPath: String,
        srcSize: Int64,
        srcModified: Date,
        destRelativePath: String,
        destSize: Int64? = nil,
        captureDate: Date,
        serverRelativePath: String? = nil,
        localStatus: JobStatus = .pending,
        uploadStatus: JobStatus = .pending,
        error: String? = nil
    ) {
        self.srcPath = srcPath
        self.srcSize = srcSize
        self.srcModified = srcModified
        self.destRelativePath = destRelativePath
        self.destSize = destSize
        self.captureDate = captureDate
        self.serverRelativePath = serverRelativePath
        self.localStatus = localStatus
        self.uploadStatus = uploadStatus
        self.error = error
    }
}

public struct ResumePlan: Sendable, Equatable {
    public let settingsChanged: Bool
    public let prefilledDestRelativePaths: Set<String>
    public let entriesBySrcPath: [String: JobEntry]
    public let confirmedLocalDone: Set<String>
    public let confirmedUploadDone: Set<String>
    public let doneLocalCount: Int
    public let doneUploadCount: Int
    public let totalCount: Int
    public let remainingLocalCount: Int
    public let remainingUploadCount: Int

    public init(
        settingsChanged: Bool,
        prefilledDestRelativePaths: Set<String>,
        entriesBySrcPath: [String: JobEntry],
        confirmedLocalDone: Set<String>,
        confirmedUploadDone: Set<String>,
        doneLocalCount: Int,
        doneUploadCount: Int,
        totalCount: Int,
        remainingLocalCount: Int,
        remainingUploadCount: Int
    ) {
        self.settingsChanged = settingsChanged
        self.prefilledDestRelativePaths = prefilledDestRelativePaths
        self.entriesBySrcPath = entriesBySrcPath
        self.confirmedLocalDone = confirmedLocalDone
        self.confirmedUploadDone = confirmedUploadDone
        self.doneLocalCount = doneLocalCount
        self.doneUploadCount = doneUploadCount
        self.totalCount = totalCount
        self.remainingLocalCount = remainingLocalCount
        self.remainingUploadCount = remainingUploadCount
    }

    public static func buildResumePlan(
        from journal: JobJournal,
        currentItems: [(srcPath: String, srcSize: Int64, srcModified: Date)],
        settings: ProcessingSettings,
        fileManager: FileManager = .default
    ) -> ResumePlan {
        JobJournal.buildResumePlan(
            from: journal,
            currentItems: currentItems,
            settings: settings,
            fileManager: fileManager
        )
    }
}

public struct JobJournal: Codable, Sendable, Equatable {
    public var jobID: UUID
    public var inputRoot: String
    public var outputRoot: String
    public var serverRoot: String?
    public var settingsHash: String
    public var startedAt: Date
    public var updatedAt: Date
    public var interruptedAt: Date?
    public var completedAt: Date?
    public var phase: JobPhase
    public var currentEntryIndex: Int?
    public var entries: [JobEntry]

    public init(
        jobID: UUID = UUID(),
        inputRoot: String,
        outputRoot: String,
        serverRoot: String? = nil,
        settingsHash: String,
        startedAt: Date = Date(),
        updatedAt: Date = Date(),
        interruptedAt: Date? = nil,
        completedAt: Date? = nil,
        phase: JobPhase = .processingMedia,
        currentEntryIndex: Int? = nil,
        entries: [JobEntry] = []
    ) {
        self.jobID = jobID
        self.inputRoot = inputRoot
        self.outputRoot = outputRoot
        self.serverRoot = serverRoot
        self.settingsHash = settingsHash
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.interruptedAt = interruptedAt
        self.completedAt = completedAt
        self.phase = phase
        self.currentEntryIndex = currentEntryIndex
        self.entries = entries
    }

    public static func computeSettingsHash(_ settings: ProcessingSettings) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(settings)) ?? Data()
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func buildResumePlan(
        from journal: JobJournal,
        currentItems: [(srcPath: String, srcSize: Int64, srcModified: Date)],
        settings: ProcessingSettings,
        fileManager: FileManager = .default
    ) -> ResumePlan {
        let currentHash = computeSettingsHash(settings)
        let settingsChanged = currentHash != journal.settingsHash

        let prefilledDestRelativePaths = Set(journal.entries.map(\.destRelativePath))
        var entriesBySrcPath: [String: JobEntry] = [:]
        entriesBySrcPath.reserveCapacity(journal.entries.count)
        for entry in journal.entries {
            entriesBySrcPath[entry.srcPath] = entry
        }

        let outputRootURL = URL(fileURLWithPath: journal.outputRoot, isDirectory: true)
        let serverRootURL: URL? = journal.serverRoot.flatMap { path in
            path.isEmpty ? nil : URL(fileURLWithPath: path, isDirectory: true)
        }

        var confirmedLocalDone = Set<String>()
        var confirmedUploadDone = Set<String>()

        for item in currentItems {
            guard let entry = entriesBySrcPath[item.srcPath] else { continue }
            guard entry.srcSize == item.srcSize,
                  abs(item.srcModified.timeIntervalSince(entry.srcModified)) < 1.0,
                  entry.localStatus == .done,
                  let expectedSize = entry.destSize else {
                continue
            }

            let localDestURL = outputRootURL.appendingPathComponent(entry.destRelativePath)
            guard let actualLocalSize = fileSize(at: localDestURL, fileManager: fileManager),
                  actualLocalSize == expectedSize else {
                continue
            }

            confirmedLocalDone.insert(item.srcPath)

            if entry.uploadStatus == .done,
               let serverRel = entry.serverRelativePath,
               let serverRootURL {
                let serverDestURL = serverRootURL.appendingPathComponent(serverRel)
                if let actualServerSize = fileSize(at: serverDestURL, fileManager: fileManager),
                   actualServerSize == expectedSize {
                    confirmedUploadDone.insert(item.srcPath)
                }
            }
        }

        let totalCount = currentItems.count
        let doneLocalCount = confirmedLocalDone.count
        let doneUploadCount = confirmedUploadDone.count

        return ResumePlan(
            settingsChanged: settingsChanged,
            prefilledDestRelativePaths: prefilledDestRelativePaths,
            entriesBySrcPath: entriesBySrcPath,
            confirmedLocalDone: confirmedLocalDone,
            confirmedUploadDone: confirmedUploadDone,
            doneLocalCount: doneLocalCount,
            doneUploadCount: doneUploadCount,
            totalCount: totalCount,
            remainingLocalCount: max(0, totalCount - doneLocalCount),
            remainingUploadCount: max(0, totalCount - doneUploadCount)
        )
    }

    private static func fileSize(at url: URL, fileManager: FileManager) -> Int64? {
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        guard let attrs = try? fileManager.attributesOfItem(atPath: url.path),
              let sizeNumber = attrs[.size] as? NSNumber else {
            return nil
        }
        return sizeNumber.int64Value
    }
}

public final class JobJournalStore: Sendable {
    public let directory: URL

    public init(directory: URL = JobJournalStore.defaultDirectory()) {
        self.directory = directory
    }

    public static func defaultDirectory(fileManager: FileManager = .default) -> URL {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        return appSupport
            .appendingPathComponent("com.xomekl.optimize-gallery", isDirectory: true)
            .appendingPathComponent("jobs", isDirectory: true)
    }

    public func fileURL(for jobID: UUID) -> URL {
        directory.appendingPathComponent("\(jobID.uuidString).json")
    }

    public func save(_ journal: JobJournal) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(journal)

        let destURL = fileURL(for: journal.jobID)
        let tmpURL = directory.appendingPathComponent(".\(journal.jobID.uuidString).\(UUID().uuidString).tmp")
        defer { try? fm.removeItem(at: tmpURL) }

        fm.createFile(atPath: tmpURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: tmpURL)
        do {
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }

        if fm.fileExists(atPath: destURL.path) {
            _ = try fm.replaceItemAt(destURL, withItemAt: tmpURL)
        } else {
            try fm.moveItem(at: tmpURL, to: destURL)
        }
    }

    public func load(jobID: UUID) throws -> JobJournal? {
        let url = fileURL(for: jobID)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(JobJournal.self, from: data)
    }

    public func listJournals() -> [JobJournal] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let decoder = JSONDecoder()
        var journals: [JobJournal] = []
        for url in urls where url.pathExtension.lowercased() == "json" {
            if let data = try? Data(contentsOf: url),
               let journal = try? decoder.decode(JobJournal.self, from: data) {
                journals.append(journal)
            }
        }

        return journals.sorted { $0.updatedAt > $1.updatedAt }
    }

    public func loadLatestRecoverable(maxAge: TimeInterval = 24 * 3600, now: Date = Date()) -> JobJournal? {
        let fm = FileManager.default
        return listJournals().first { journal in
            guard journal.completedAt == nil else { return false }
            guard now.timeIntervalSince(journal.updatedAt) <= maxAge else { return false }
            return fm.fileExists(atPath: journal.inputRoot) && fm.fileExists(atPath: journal.outputRoot)
        }
    }

    public func pruneKeepingLatest(_ maxCount: Int = 5) {
        let journals = listJournals()
        let keep = max(0, maxCount)
        guard journals.count > keep else { return }
        for old in journals.dropFirst(keep) {
            delete(jobID: old.jobID)
        }
    }

    public func delete(jobID: UUID) {
        try? FileManager.default.removeItem(at: fileURL(for: jobID))
    }
}
