import AppKit
import Foundation
import OptimizeGalleryCore
import SwiftUI

private struct PreparedMediaItem {
    let item: MediaItem
    let destURL: URL
    let relativePath: String
    let captureDate: Date
    let videoInfo: VideoMetadata?
}

private struct ProcessedOutputRecord {
    let srcPath: String
    let localURL: URL
    let relativePath: String
    let captureDate: Date
    let fileSize: Int64
}

/// Limits how often background progress callbacks are turned into `@Published`
/// changes. Every publish re-evaluates the whole main-thread SwiftUI tree, so
/// unthrottled callbacks (ffmpeg emits a line every few ms, the copy loop once
/// per MB) keep the UI permanently busy and make the app feel laggy.
private final class ProgressUICoalescer: @unchecked Sendable {
    private let interval: TimeInterval
    private let lock = NSLock()
    private var lastCall = Date.distantPast
    private var pending = false
    private var flushScheduled = false
    private var accumulatedBytes: Int64 = 0

    /// Sum of `addBytes` deltas since the previous applied update.
    var value: Int64 {
        lock.lock()
        defer { lock.unlock() }
        return accumulatedBytes
    }

    init(minInterval: TimeInterval) {
        self.interval = minInterval
    }

    /// Runs `apply` on the main actor now if the minimum interval elapsed,
    /// otherwise once at the end of the current window so no final value is lost.
    func submit(_ apply: @escaping @MainActor () -> Void) {
        let now = Date()
        lock.lock()
        let canRunNow = now.timeIntervalSince(lastCall) >= interval
        if canRunNow {
            lastCall = now
        }
        lock.unlock()

        if canRunNow {
            Task { @MainActor(unsafe) in apply() }
            return
        }

        lock.lock()
        let shouldSchedule = !pending && !flushScheduled
        pending = true
        if shouldSchedule { flushScheduled = true }
        lock.unlock()

        guard shouldSchedule else { return }
        Task { @MainActor(unsafe) [weak self] in
            guard let self else { return }
            let delay = max(0, interval - Date().timeIntervalSince(self.lastCall))
            var finished = true
            if delay > 0 {
                finished = (try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))) != nil
            }
            if self.consumePendingFlush() && finished { apply() }
        }
    }

    private func consumePendingFlush() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let hasPending = pending
        pending = false
        flushScheduled = false
        lastCall = Date()
        return hasPending
    }

    /// Adds a byte delta (callable from any thread) and schedules an update.
    func accumulate(_ delta: Int64, apply: @escaping @MainActor () -> Void) {
        lock.lock()
        accumulatedBytes += delta
        lock.unlock()
        submit(apply)
    }
}

enum ServerFolderStatus: Equatable {
    case empty
    case exists
    case willCreate
    case volumeNotMounted(String)
    case notADirectory
}

struct SkippedFileEntry: Identifiable, Sendable {
    let id = UUID()
    let url: URL
    let fileName: String
    let reason: String
}

@MainActor
final class GalleryOptimizerViewModel: ObservableObject {
    private static let settingsKey = "OptimizeGallery.ProcessingSettings"
    private static let sizeHistoryKey = "OptimizeGallery.SizeHistory.v1"
    private static let legacySettingsKeys = [
        "OptimizeGallery.ProcessingSettings.v3",
        "OptimizeGallery.ProcessingSettings.v2"
    ]

    @Published var inputFolder: URL?
    @Published var outputFolder: URL?
    @Published var settings: ProcessingSettings {
        didSet {
            guard settings != oldValue else { return }
            scheduleSettingsEffects()
        }
    }

    @Published var scanSummaryText: String?
    @Published var isScanning = false
    @Published var serverStatus: ServerFolderStatus = .empty
    @Published var isTestingServerSpeed = false
    @Published var serverSpeedTestResult: String?

    @Published var phase: ProcessingPhase = .idle
    @Published var isProcessing = false
    @Published var totalFiles = 0
    @Published var processedFiles = 0
    static let maxSkippedEntriesDisplay = 500
    @Published var elapsedSeconds: TimeInterval = 0
    @Published var skippedEntries: [SkippedFileEntry] = []
    @Published var skippedOverflowCount: Int = 0
    @Published var currentVideoFraction: Double = 0
    @Published var currentFileName = ""
    @Published var currentFileStatus = ""
    @Published var currentFileKind: MediaKind = .photo
    @Published var bytesBeforeSoFar: Int64 = 0
    @Published var bytesAfterSoFar: Int64 = 0

    // Server upload progress state
    @Published var uploadTotalFiles = 0
    @Published var uploadProcessedFiles = 0
    @Published var uploadTotalBytes: Int64 = 0
    @Published var uploadCopiedBytes: Int64 = 0
    @Published var uploadSpeedBytesPerSec: Double = 0
    @Published var collisionPrompt: FileCollisionPrompt?

    @Published var summary: ProcessingResultSummary?
    @Published var validationError: String?
    @Published var isDropTargeted = false
    @Published var activeHelpTopic: HelpTopic?
    @Published var pendingRecoveryJournal: JobJournal?
    @Published var showRecoveryPrompt = false
    @Published var pendingRecoverySettingsChanged = false

    private let journalStore = JobJournalStore()
    private var elapsedTimer: Timer?

    private func startElapsedTimer(from startTime: Date) {
        elapsedTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isProcessing else { return }
                self.elapsedSeconds = Date().timeIntervalSince(startTime)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        elapsedTimer = timer
    }

    private func stopElapsedTimer() {
        elapsedTimer?.invalidate()
        elapsedTimer = nil
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func appendSkippedEntry(_ entry: SkippedFileEntry) {
        if skippedEntries.count < Self.maxSkippedEntriesDisplay {
            skippedEntries.append(entry)
        } else {
            skippedOverflowCount += 1
        }
    }

    private func setSkippedEntries(from scanItems: [SkippedScanItem]) {
        let mapped = scanItems.prefix(Self.maxSkippedEntriesDisplay).map {
            SkippedFileEntry(url: $0.url, fileName: $0.relativePath, reason: $0.reason)
        }
        skippedEntries = Array(mapped)
        skippedOverflowCount = max(0, scanItems.count - Self.maxSkippedEntriesDisplay)
    }
    private var journalFlushCounter = 0
    private var settingsEffectsTask: Task<Void, Never>?

    private var cachedScan: FolderScanResult?
    private var currentTask: Task<Void, Never>?
    private var activeTracker: ActiveProcessTracker?
    private var collisionContinuation: CheckedContinuation<ServerCollisionResolution, Never>?
    private var scanRunID: UInt64 = 0
    private var cachedSizeHistory: [String: CompressionStats] = [:]
    private weak var activityCoordinator: ActivityCoordinator?
    private var activeJobID: UUID?
    private var activeRunID: UUID?
    private var activeOutputRoot: URL?
    private var activeServerRoot: URL?

    func attach(activityCoordinator: ActivityCoordinator) {
        self.activityCoordinator = activityCoordinator
    }

    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.allowedUnits = [.useKB, .useMB, .useGB]
        f.countStyle = .file
        return f
    }()

    init() {
        let defaults = UserDefaults.standard
        let candidateKeys = [Self.settingsKey] + Self.legacySettingsKeys
        var loaded: ProcessingSettings?
        for key in candidateKeys {
            if let data = defaults.data(forKey: key),
               let decoded = try? JSONDecoder().decode(ProcessingSettings.self, from: data) {
                loaded = decoded
                break
            }
        }
        self.settings = loaded ?? ProcessingSettings()
        if loaded != nil && defaults.data(forKey: Self.settingsKey) == nil {
            saveSettings()
        }
        self.cachedSizeHistory = Self.loadSizeHistoryFromDefaults()
        refreshServerStatus()
    }

    var progressFraction: Double {
        switch phase {
        case .idle:
            return 0
        case .processingMedia:
            guard totalFiles > 0 else { return 0 }
            let completed = Double(processedFiles) + currentVideoFraction
            return min(max(completed / Double(totalFiles), 0), 1)
        case .uploadingToServer:
            if uploadTotalBytes > 0 {
                return min(max(Double(uploadCopiedBytes) / Double(uploadTotalBytes), 0), 1)
            }
            guard uploadTotalFiles > 0 else { return 0 }
            return min(max(Double(uploadProcessedFiles) / Double(uploadTotalFiles), 0), 1)
        }
    }

    var scanInputBytes: Int64? {
        guard let scan = cachedScan, scan.totalBytes > 0 else { return nil }
        let selectedBytes = scan.items.reduce(Int64(0)) { sum, item in
            switch item.kind {
            case .photo: return settings.includePhotos ? sum + item.fileSize : sum
            case .video: return settings.includeVideos ? sum + item.fileSize : sum
            }
        }
        return selectedBytes > 0 ? selectedBytes : scan.totalBytes
    }

    var estimatedOutputBytes: Int64? {
        guard let scan = cachedScan, scan.totalBytes > 0 else { return nil }
        var photoBytes: Int64 = 0
        var videoBytes: Int64 = 0
        for item in scan.items {
            switch item.kind {
            case .photo where settings.includePhotos:
                photoBytes += item.fileSize
            case .video where settings.includeVideos:
                videoBytes += item.fileSize
            default:
                break
            }
        }
        guard photoBytes + videoBytes > 0 else { return nil }
        let history = cachedSizeHistory[settings.preset.rawValue]
        return SizeEstimator.estimateOutputBytes(
            photoBytes: photoBytes,
            videoBytes: videoBytes,
            settings: settings,
            history: history
        )
    }

    var estimatedOutputSummaryText: String? {
        guard let inputBytes = scanInputBytes, let estimated = estimatedOutputBytes else { return nil }
        let sizeStr = Self.byteFormatter.string(fromByteCount: estimated)
        if settings.preset == .noCompression {
            return "Прогноз результата: ~\(sizeStr) (без сжатия)"
        }
        let savedPct = max(0, Int(((1.0 - Double(estimated) / Double(inputBytes)) * 100.0).rounded()))
        return "Прогноз результата: ~\(sizeStr) (экономия ~\(savedPct)%)"
    }

    var canStart: Bool {
        !isProcessing && !isScanning && inputFolder != nil && outputFolder != nil && validationMessage == nil
    }

    var validationMessage: String? {
        if !settings.includePhotos && !settings.includeVideos {
            return "Выберите хотя бы один тип файлов для обработки (Фото или Видео)."
        }
        if let input = inputFolder, let output = outputFolder {
            if input.standardizedFileURL.path == output.standardizedFileURL.path {
                return "Папка назначения не должна совпадать с исходным путём."
            }
            if MediaProcessor.isSameOrSubpath(output, of: input) {
                return "Папка назначения не должна находиться внутри исходной папки."
            }
            if MediaProcessor.isSameOrSubpath(input, of: output) {
                return "Исходный файл или папка не должны находиться внутри папки назначения."
            }
        }
        if settings.uploadToServerEnabled {
            let trimmed = settings.serverPath.trimmingCharacters(in: .whitespacesAndNewlines)
            switch serverStatus {
            case .empty:
                return "Укажите путь к папке на сервере."
            case .volumeNotMounted(let vol):
                return "Сетевой диск не подключён: \(vol)"
            case .notADirectory:
                return "По указанному пути находится файл, а не папка: \(trimmed)"
            case .exists, .willCreate:
                break
            }
            if let output = outputFolder,
               URL(fileURLWithPath: trimmed).standardizedFileURL.path == output.standardizedFileURL.path {
                return "Папка сервера не должна совпадать с локальной папкой назначения."
            }
        }
        return nil
    }

    func refreshServerStatus() {
        let trimmed = settings.serverPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            serverStatus = .empty
            return
        }

        let fm = FileManager.default
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: trimmed, isDirectory: &isDir) {
            serverStatus = isDir.boolValue ? .exists : .notADirectory
            return
        }

        let url = URL(fileURLWithPath: trimmed).standardizedFileURL
        let comps = url.pathComponents
        if comps.count >= 3 && comps[0] == "/" && comps[1] == "Volumes" {
            let volumeRoot = "/Volumes/\(comps[2])"
            var volIsDir: ObjCBool = false
            if fm.fileExists(atPath: volumeRoot, isDirectory: &volIsDir) && volIsDir.boolValue {
                serverStatus = .willCreate
            } else {
                serverStatus = .volumeNotMounted(volumeRoot)
            }
        } else {
            serverStatus = .willCreate
        }
    }

    func createServerFolderNow() {
        let trimmed = settings.serverPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try FileManager.default.createDirectory(atPath: trimmed, withIntermediateDirectories: true)
            refreshServerStatus()
        } catch {
            validationError = "Не удалось создать папку на сервере: \(error.localizedDescription)"
        }
    }

    func chooseInputFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Выбрать"
        panel.message = "Выберите папку или отдельный файл (фото/видео)"
        if panel.runModal() == .OK, let url = panel.url {
            setInputFolder(url)
        }
    }

    func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Выбрать"
        panel.message = "Выберите папку для сохранения результата"
        if panel.runModal() == .OK, let url = panel.url {
            outputFolder = url
            summary = nil
        }
    }

    func chooseServerFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Выбрать"
        panel.message = "Выберите папку на сервере или внешнем диске"
        let current = URL(fileURLWithPath: settings.serverPath)
        if FileManager.default.fileExists(atPath: current.path) {
            panel.directoryURL = current
        }
        if panel.runModal() == .OK, let url = panel.url {
            settings.serverPath = url.path
            refreshServerStatus()
        }
    }

    func setInputFolder(_ url: URL) {
        inputFolder = url
        summary = nil
        validationError = nil
        cachedScan = nil
        scanSummaryText = nil
        skippedEntries = []
        skippedOverflowCount = 0

        if outputFolder == nil {
            let parent = url.deletingLastPathComponent()
            var isDir: ObjCBool = false
            let isDirectory = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
            let baseName = isDirectory ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
            outputFolder = parent.appendingPathComponent("\(baseName)_optimized", isDirectory: true)
        }

        isScanning = true
        scanRunID &+= 1
        let currentScanID = scanRunID
        let excludedOut = outputFolder
        Task {
            let scan = await Task.detached(priority: .userInitiated) {
                MediaProcessor.scanInput(at: url, excluding: excludedOut)
            }.value
            guard self.inputFolder == url, self.scanRunID == currentScanID else { return }
            self.cachedScan = scan
            self.isScanning = false
            self.setSkippedEntries(from: scan.skippedOtherItems)

            let sizeStr = Self.byteFormatter.string(fromByteCount: scan.totalBytes)
            if scan.items.isEmpty {
                self.scanSummaryText = "Поддерживаемые фото и видео не найдены"
            } else if scan.skippedOtherCount > 0 {
                self.scanSummaryText = "Найдено: \(scan.photoCount) фото, \(scan.videoCount) видео (\(sizeStr)), прочих файлов: \(scan.skippedOtherCount)"
            } else {
                self.scanSummaryText = "Найдено: \(scan.photoCount) фото, \(scan.videoCount) видео (\(sizeStr))"
            }
        }
    }

    func setSelectedLibraryItems(_ selected: [MediaLibraryItem], rootFolder: URL?) {
        guard !isProcessing, !selected.isEmpty else { return }
        scanRunID &+= 1
        let rootURL = rootFolder ?? selected[0].url.deletingLastPathComponent()
        inputFolder = rootURL
        summary = nil
        validationError = nil
        skippedEntries = []
        skippedOverflowCount = 0

        if outputFolder == nil {
            let parent = rootURL.deletingLastPathComponent()
            outputFolder = parent.appendingPathComponent("\(rootURL.lastPathComponent)_optimized", isDirectory: true)
        }

        let rootComps = rootURL.standardizedFileURL.pathComponents
        var mediaItems: [MediaItem] = []
        var photoCount = 0
        var videoCount = 0
        var totalBytes: Int64 = 0

        for entry in selected {
            let comps = entry.url.deletingLastPathComponent().standardizedFileURL.pathComponents
            let relSubfolder: String
            if comps.count > rootComps.count, Array(comps.prefix(rootComps.count)) == rootComps {
                relSubfolder = comps.dropFirst(rootComps.count).joined(separator: "/")
            } else {
                relSubfolder = ""
            }
            mediaItems.append(MediaItem(
                url: entry.url,
                relativeSubfolder: relSubfolder,
                kind: entry.kind,
                fileSize: entry.fileSize
            ))
            switch entry.kind {
            case .photo: photoCount += 1
            case .video: videoCount += 1
            }
            totalBytes += entry.fileSize
        }

        let scan = FolderScanResult(
            items: mediaItems,
            photoCount: photoCount,
            videoCount: videoCount,
            skippedOtherCount: 0,
            totalBytes: totalBytes
        )
        cachedScan = scan
        isScanning = false
        let sizeStr = Self.byteFormatter.string(fromByteCount: totalBytes)
        scanSummaryText = "Выбрано из галереи: \(photoCount) фото, \(videoCount) видео (\(sizeStr))"
    }

    func selectPreset(_ preset: CompressionPreset) {
        settings.applyPreset(preset)
    }

    func testServerSpeed() {
        guard !isProcessing, !isTestingServerSpeed else { return }
        let trimmed = settings.serverPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            serverSpeedTestResult = "Укажите путь к серверу"
            return
        }
        let serverRoot = URL(fileURLWithPath: trimmed, isDirectory: true)
        isTestingServerSpeed = true
        serverSpeedTestResult = "Замер (32 МБ)…"

        Task {
            let outcome: (text: String, recommended: Int?) = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let fm = FileManager.default
                    do {
                        try fm.createDirectory(at: serverRoot, withIntermediateDirectories: true)
                    } catch {
                        continuation.resume(returning: ("Нет доступа: \(error.localizedDescription)", nil))
                        return
                    }

                    let totalBytes = 32 * 1024 * 1024 // 32 MB equal volume for 1 vs 2 streams
                    let halfBytes = totalBytes / 2     // 16 MB per stream in 2-stream test
                    let chunkBytes = 4 * 1024 * 1024
                    let chunk = Data(repeating: 0x5A, count: chunkBytes)
                    let warmupChunk = Data(repeating: 0x5A, count: 2 * 1024 * 1024)

                    let warmupURL = serverRoot.appendingPathComponent(".og_speed_warm_\(UUID().uuidString).tmp")
                    let tmp1 = serverRoot.appendingPathComponent(".og_speed_1_\(UUID().uuidString).tmp")
                    let tmp2a = serverRoot.appendingPathComponent(".og_speed_2a_\(UUID().uuidString).tmp")
                    let tmp2b = serverRoot.appendingPathComponent(".og_speed_2b_\(UUID().uuidString).tmp")
                    defer {
                        try? fm.removeItem(at: warmupURL)
                        try? fm.removeItem(at: tmp1)
                        try? fm.removeItem(at: tmp2a)
                        try? fm.removeItem(at: tmp2b)
                    }

                    func writeAndFsync(url: URL, totalSize: Int, block: Data) throws {
                        let fd = Darwin.open(url.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
                        guard fd >= 0 else {
                            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                        }
                        defer { Darwin.close(fd) }

                        var remaining = totalSize
                        try block.withUnsafeBytes { rawBuf in
                            guard let basePtr = rawBuf.baseAddress else { return }
                            while remaining > 0 {
                                let toWrite = min(remaining, block.count)
                                var offset = 0
                                while offset < toWrite {
                                    let written = Darwin.write(fd, basePtr.advanced(by: offset), toWrite - offset)
                                    if written < 0 {
                                        if errno == EINTR { continue }
                                        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                                    }
                                    offset += written
                                }
                                remaining -= toWrite
                            }
                        }
                        if Darwin.fsync(fd) != 0 {
                            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                        }
                    }

                    do {
                        // Warmup write to absorb initial SMB session handshake
                        try writeAndFsync(url: warmupURL, totalSize: warmupChunk.count, block: warmupChunk)

                        // 1 stream: 32 MB
                        let t1Start = CFAbsoluteTimeGetCurrent()
                        try writeAndFsync(url: tmp1, totalSize: totalBytes, block: chunk)
                        let t1 = max(0.0001, CFAbsoluteTimeGetCurrent() - t1Start)

                        // 2 parallel OS threads: 16 MB + 16 MB = 32 MB total
                        let t2Start = CFAbsoluteTimeGetCurrent()
                        let group = DispatchGroup()
                        let lock = NSLock()
                        var firstError: Error?

                        for url in [tmp2a, tmp2b] {
                            group.enter()
                            DispatchQueue.global(qos: .userInitiated).async {
                                defer { group.leave() }
                                do {
                                    try writeAndFsync(url: url, totalSize: halfBytes, block: chunk)
                                } catch {
                                    lock.lock()
                                    if firstError == nil { firstError = error }
                                    lock.unlock()
                                }
                            }
                        }
                        group.wait()
                        if let firstError { throw firstError }

                        let t2 = max(0.0001, CFAbsoluteTimeGetCurrent() - t2Start)

                        if t1 < 0.05 || t2 < 0.05 {
                            continuation.resume(returning: ("Быстрый диск/кэш (<50 мс) → выбрано 3 пот.", 3))
                            return
                        }

                        let mbps1 = Double(totalBytes) / (1024 * 1024) / t1
                        let mbps2 = Double(totalBytes) / (1024 * 1024) / t2

                        let recommended = mbps2 > mbps1 * 1.10 ? (mbps2 > 150 ? 3 : 2) : 1
                        let text = String(
                            format: "1 пот.: %.1f МБ/с • 2 пот.: %.1f МБ/с → выбрано %d",
                            mbps1, mbps2, recommended
                        )
                        continuation.resume(returning: (text, recommended))
                    } catch {
                        continuation.resume(returning: ("Ошибка теста: \(error.localizedDescription)", nil))
                    }
                }
            }

            self.serverSpeedTestResult = outcome.text
            if let recommended = outcome.recommended {
                self.settings.serverUploadConcurrency = recommended
            }
            self.isTestingServerSpeed = false
        }
    }

    func resetForNewRun() {
        guard !isProcessing else { return }
        inputFolder = nil
        outputFolder = nil
        cachedScan = nil
        scanSummaryText = nil
        summary = nil
        skippedEntries = []
        skippedOverflowCount = 0
        validationError = nil
        totalFiles = 0
        processedFiles = 0
        elapsedSeconds = 0
        bytesBeforeSoFar = 0
        bytesAfterSoFar = 0
        currentFileName = ""
        currentFileStatus = ""
    }

    func markCustomIfNeeded() {
        if settings.preset != .noCompression {
            settings.preset = .custom
        }
    }

    func resolveServerCollision(_ resolution: ServerCollisionResolution) {
        collisionPrompt = nil
        let cont = collisionContinuation
        collisionContinuation = nil
        cont?.resume(returning: resolution)
    }

    private func askUserForCollision(
        fileName: String,
        existingURL: URL,
        newSize: Int64?,
        isServer: Bool
    ) async -> ServerCollisionResolution {
        let existingSize = (try? existingURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        return await withCheckedContinuation { continuation in
            self.collisionContinuation = continuation
            self.collisionPrompt = FileCollisionPrompt(
                fileName: fileName,
                existingURL: existingURL,
                existingSize: existingSize,
                newSize: newSize,
                isServer: isServer
            )
        }
    }

    func checkRecoverableJournal() {
        guard !isProcessing, pendingRecoveryJournal == nil else { return }
        guard let journal = journalStore.loadLatestRecoverable() else { return }
        pendingRecoveryJournal = journal
        pendingRecoverySettingsChanged = (journal.settingsHash != JobJournal.computeSettingsHash(settings))
        showRecoveryPrompt = true
    }

    func continuePendingJob() {
        guard let journal = pendingRecoveryJournal else { return }
        showRecoveryPrompt = false
        pendingRecoveryJournal = nil
        pendingRecoverySettingsChanged = false

        inputFolder = URL(fileURLWithPath: journal.inputRoot, isDirectory: true)
        outputFolder = URL(fileURLWithPath: journal.outputRoot, isDirectory: true)
        if let srv = journal.serverRoot, !srv.isEmpty {
            settings.uploadToServerEnabled = true
            settings.serverPath = srv
        }
        cachedScan = nil
        startProcessing(resuming: journal)
    }

    func restartPendingJob() {
        let journal = pendingRecoveryJournal
        showRecoveryPrompt = false
        pendingRecoveryJournal = nil
        pendingRecoverySettingsChanged = false
        if let journal {
            journalStore.delete(jobID: journal.jobID)
        }
        if let journal, inputFolder == nil {
            inputFolder = URL(fileURLWithPath: journal.inputRoot, isDirectory: true)
            outputFolder = URL(fileURLWithPath: journal.outputRoot, isDirectory: true)
        }
        startProcessing()
    }

    func remindLaterPendingJob() {
        showRecoveryPrompt = false
    }

    private func flushJournal(_ journal: inout JobJournal, force: Bool) {
        journal.updatedAt = Date()
        journalFlushCounter += 1
        if force || journalFlushCounter >= 10 {
            journalFlushCounter = 0
            try? journalStore.save(journal)
        }
    }

    func startProcessing(resuming resumeJournal: JobJournal? = nil) {
        guard !isProcessing else { return }
        refreshServerStatus()
        guard let inputURL = inputFolder, let outputURL = outputFolder, validationMessage == nil else {
            return
        }

        summary = nil
        validationError = nil
        isProcessing = true
        phase = .processingMedia
        totalFiles = 0
        processedFiles = 0
        elapsedSeconds = 0
        skippedEntries = []
        skippedOverflowCount = 0
        currentVideoFraction = 0
        uploadTotalFiles = 0
        uploadProcessedFiles = 0
        uploadTotalBytes = 0
        uploadCopiedBytes = 0
        uploadSpeedBytesPerSec = 0
        bytesBeforeSoFar = 0
        bytesAfterSoFar = 0
        currentFileName = "Подготовка списка файлов..."
        currentFileStatus = "Чтение метаданных"

        let capturedSettings = settings
        let existingScan = cachedScan
        let tracker = ActiveProcessTracker()
        activeTracker = tracker
        let startTime = Date()
        startElapsedTimer(from: startTime)
        let runID = UUID()
        activeRunID = runID
        activeOutputRoot = outputURL
        let trimmedServerPath = capturedSettings.serverPath.trimmingCharacters(in: .whitespacesAndNewlines)
        activeServerRoot = (capturedSettings.uploadToServerEnabled && !trimmedServerPath.isEmpty)
            ? URL(fileURLWithPath: trimmedServerPath, isDirectory: true)
            : nil
        let cleanupPaths = ([outputURL.path, activeServerRoot?.path, FileManager.default.temporaryDirectory.path] as [String?]).compactMap { $0 }
        UserDefaults.standard.set(runID.uuidString, forKey: "og.lastActiveRunID")
        UserDefaults.standard.set(cleanupPaths, forKey: "og.lastCleanupPaths")
        let jobID = activityCoordinator?.register(kind: .processing, title: "Обработка медиа") { [weak self] in
            await self?.cancelProcessingAndWait()
        }
        activeJobID = jobID

        currentTask = Task {
            defer {
                self.isProcessing = false
                self.stopElapsedTimer()
                if let jobID {
                    self.activityCoordinator?.unregister(jobID)
                    if self.activeJobID == jobID {
                        self.activeJobID = nil
                    }
                }
                if self.activeRunID == runID {
                    self.activeRunID = nil
                    self.activeOutputRoot = nil
                    self.activeServerRoot = nil
                    UserDefaults.standard.removeObject(forKey: "og.lastActiveRunID")
                    UserDefaults.standard.removeObject(forKey: "og.lastCleanupPaths")
                }
            }
            let scan: FolderScanResult
            if let existingScan {
                scan = existingScan
            } else {
                scan = await Task.detached(priority: .userInitiated) {
                    MediaProcessor.scanInput(at: inputURL, excluding: outputURL)
                }.value
            }

            self.setSkippedEntries(from: scan.skippedOtherItems)

            let selectedItems = scan.items.filter { item in
                switch item.kind {
                case .photo: return capturedSettings.includePhotos
                case .video: return capturedSettings.includeVideos
                }
            }

            if selectedItems.isEmpty {
                self.isProcessing = false
                self.stopElapsedTimer()
                self.phase = .idle
                self.currentFileName = ""
                self.currentFileStatus = ""
                self.validationError = scan.items.isEmpty
                    ? "В выбранном источнике не найдено поддерживаемых фото или видео."
                    : "Нет файлов для обработки с учётом выбранных фильтров (Фото / Видео)."
                return
            }

            do {
                try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
            } catch {
                self.isProcessing = false
                self.stopElapsedTimer()
                self.phase = .idle
                self.validationError = "Не удалось создать папку назначения: \(error.localizedDescription)"
                return
            }

            if let capValues = try? outputURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]),
               let availableBytes = capValues.volumeAvailableCapacityForImportantUsage ?? capValues.volumeAvailableCapacity.map(Int64.init) {
                let selectedBytes = selectedItems.reduce(Int64(0)) { $0 + $1.fileSize }
                let minRequired: Int64 = capturedSettings.preset == .noCompression
                    ? selectedBytes
                    : min(selectedBytes, max(512 * 1024 * 1024, selectedBytes / 4))
                if availableBytes < max(256 * 1024 * 1024, minRequired) {
                    let availStr = Self.byteFormatter.string(fromByteCount: availableBytes)
                    let reqStr = Self.byteFormatter.string(fromByteCount: minRequired)
                    self.phase = .idle
                    self.currentFileName = ""
                    self.currentFileStatus = ""
                    self.validationError = "Недостаточно свободного места на диске (доступно \(availStr), требуется ~\(reqStr))."
                    return
                }
            }

            self.totalFiles = selectedItems.count
            let ffprobePath = MediaProcessor.findExecutable(named: "ffprobe")
            let ffmpegPath = MediaProcessor.findExecutable(named: "ffmpeg")
            let allocator = OutputNameAllocator()
            let outputRootPath = outputURL.standardizedFileURL.path

            let resumePlan: ResumePlan?
            if let resumeJournal {
                let currentItems: [(srcPath: String, srcSize: Int64, srcModified: Date)] = selectedItems.map { item in
                    let mtime = (try? item.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
                    return (srcPath: item.url.standardizedFileURL.path, srcSize: item.fileSize, srcModified: mtime)
                }
                let plan = JobJournal.buildResumePlan(
                    from: resumeJournal,
                    currentItems: currentItems,
                    settings: capturedSettings
                )
                for relPath in plan.prefilledDestRelativePaths {
                    allocator.reserve(in: outputURL, relativePath: relPath)
                }
                resumePlan = plan
            } else {
                resumePlan = nil
            }

            var preparedItems: [PreparedMediaItem] = []
            preparedItems.reserveCapacity(selectedItems.count)

            var prepErrors: [String] = []
            var prepFailedCount = 0
            var skippedLocalCount = 0
            var dateFallbackCount = 0
            var prepCancelled = false
            var localAllPolicy: ServerCollisionAllPolicy?

            for item in selectedItems {
                if tracker.isCancelled || Task.isCancelled {
                    prepCancelled = true
                    break
                }

                let srcPath = item.url.standardizedFileURL.path
                if let resumePlan,
                   let existingEntry = resumePlan.entriesBySrcPath[srcPath],
                   resumePlan.confirmedLocalDone.contains(srcPath) {
                    let destURL = outputURL.appendingPathComponent(existingEntry.destRelativePath)
                    preparedItems.append(
                        PreparedMediaItem(
                            item: item,
                            destURL: destURL,
                            relativePath: existingEntry.destRelativePath,
                            captureDate: existingEntry.captureDate,
                            videoInfo: nil
                        )
                    )
                    continue
                }

                let meta = await MetadataExtractor.captureDateAndVideoInfo(
                    for: item,
                    ffprobePath: ffprobePath,
                    tracker: tracker
                )
                if meta.usedFileDateFallback {
                    dateFallbackCount += 1
                }

                do {
                    var finalDestURL: URL
                    if let resumePlan, let existingEntry = resumePlan.entriesBySrcPath[srcPath] {
                        finalDestURL = outputURL.appendingPathComponent(existingEntry.destRelativePath)
                        try FileManager.default.createDirectory(
                            at: finalDestURL.deletingLastPathComponent(),
                            withIntermediateDirectories: true
                        )
                    } else {
                        let (batchURL, existsOnDisk) = try MediaProcessor.allocateBatchDestination(
                            for: item,
                            captureDate: meta.date,
                            usedFileDateFallback: meta.usedFileDateFallback,
                            outputRoot: outputURL,
                            settings: capturedSettings,
                            allocator: allocator
                        )

                        finalDestURL = batchURL
                        if existsOnDisk {
                            let batchPath = batchURL.standardizedFileURL.path
                            var relDisplay = batchURL.lastPathComponent
                            if batchPath.hasPrefix(outputRootPath + "/") {
                                relDisplay = String(batchPath.dropFirst(outputRootPath.count + 1))
                            }

                            let decision: ServerCollisionResolution
                            if let policy = localAllPolicy {
                                switch policy {
                                case .skipAll: decision = .skip(applyToAll: true)
                                case .renameAll: decision = .rename(applyToAll: true)
                                case .overwriteAll: decision = .overwrite(applyToAll: true)
                                }
                            } else {
                                self.currentFileName = relDisplay
                                self.currentFileStatus = "Ожидание ответа…"
                                decision = await self.askUserForCollision(
                                    fileName: relDisplay,
                                    existingURL: batchURL,
                                    newSize: nil,
                                    isServer: false
                                )
                            }

                            switch decision {
                            case .skip(let applyToAll):
                                if applyToAll { localAllPolicy = .skipAll }
                                skippedLocalCount += 1
                                let srcDisplay = item.relativeSubfolder.isEmpty ? item.url.lastPathComponent : "\(item.relativeSubfolder)/\(item.url.lastPathComponent)"
                                self.appendSkippedEntry(SkippedFileEntry(url: item.url, fileName: srcDisplay, reason: "Уже есть в папке назначения (\(relDisplay))"))
                                continue
                            case .rename(let applyToAll):
                                if applyToAll { localAllPolicy = .renameAll }
                                finalDestURL = allocator.reserveUniqueOnDiskURL(for: batchURL)
                            case .overwrite(let applyToAll):
                                if applyToAll { localAllPolicy = .overwriteAll }
                            case .cancel:
                                prepCancelled = true
                            }
                        }
                    }

                    if prepCancelled { break }

                    let destPath = finalDestURL.standardizedFileURL.path
                    var relPath = finalDestURL.lastPathComponent
                    if destPath.hasPrefix(outputRootPath + "/") {
                        relPath = String(destPath.dropFirst(outputRootPath.count + 1))
                    }
                    preparedItems.append(
                        PreparedMediaItem(
                            item: item,
                            destURL: finalDestURL,
                            relativePath: relPath,
                            captureDate: meta.date,
                            videoInfo: meta.videoInfo
                        )
                    )
                } catch {
                    prepFailedCount += 1
                    prepErrors.append("\(item.url.lastPathComponent): \(error.localizedDescription)")
                    let srcDisplay = item.relativeSubfolder.isEmpty ? item.url.lastPathComponent : "\(item.relativeSubfolder)/\(item.url.lastPathComponent)"
                    self.appendSkippedEntry(SkippedFileEntry(url: item.url, fileName: srcDisplay, reason: "Ошибка: \(error.localizedDescription)"))
                }
            }

            self.totalFiles = preparedItems.count

            var journalEntries: [JobEntry] = []
            journalEntries.reserveCapacity(preparedItems.count)
            var entryIndexBySrcPath: [String: Int] = [:]
            entryIndexBySrcPath.reserveCapacity(preparedItems.count)

            for (idx, prepared) in preparedItems.enumerated() {
                let srcPath = prepared.item.url.standardizedFileURL.path
                let mtime = (try? prepared.item.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
                entryIndexBySrcPath[srcPath] = idx

                if let resumePlan,
                   let existing = resumePlan.entriesBySrcPath[srcPath],
                   resumePlan.confirmedLocalDone.contains(srcPath) {
                    let uploadConfirmed = resumePlan.confirmedUploadDone.contains(srcPath)
                    journalEntries.append(
                        JobEntry(
                            srcPath: srcPath,
                            srcSize: prepared.item.fileSize,
                            srcModified: mtime,
                            destRelativePath: prepared.relativePath,
                            destSize: existing.destSize,
                            captureDate: prepared.captureDate,
                            serverRelativePath: uploadConfirmed ? existing.serverRelativePath : nil,
                            localStatus: .done,
                            uploadStatus: uploadConfirmed ? .done : .pending,
                            error: nil
                        )
                    )
                } else {
                    journalEntries.append(
                        JobEntry(
                            srcPath: srcPath,
                            srcSize: prepared.item.fileSize,
                            srcModified: mtime,
                            destRelativePath: prepared.relativePath,
                            destSize: nil,
                            captureDate: prepared.captureDate,
                            serverRelativePath: nil,
                            localStatus: .pending,
                            uploadStatus: .pending,
                            error: nil
                        )
                    )
                }
            }

            var journal = JobJournal(
                jobID: resumeJournal?.jobID ?? runID,
                inputRoot: inputURL.standardizedFileURL.path,
                outputRoot: outputRootPath,
                serverRoot: self.activeServerRoot?.standardizedFileURL.path,
                settingsHash: JobJournal.computeSettingsHash(capturedSettings),
                startedAt: resumeJournal?.startedAt ?? startTime,
                updatedAt: Date(),
                interruptedAt: nil,
                completedAt: nil,
                phase: .processingMedia,
                currentEntryIndex: nil,
                entries: journalEntries
            )
            self.journalFlushCounter = 0
            self.flushJournal(&journal, force: true)

            var result = ProcessingResultSummary(
                totalFiles: selectedItems.count,
                failedFiles: prepFailedCount,
                skippedOtherFiles: scan.skippedOtherCount,
                errors: prepErrors
            )
            result.skippedLocalFiles = skippedLocalCount
            result.dateFallbackFiles = dateFallbackCount
            if prepCancelled {
                result.wasCancelled = true
            }

            var outputRecords: [ProcessedOutputRecord] = []
            outputRecords.reserveCapacity(preparedItems.count)

            let videoProgressUI = ProgressUICoalescer(minInterval: 0.08)

            var remainingPrepared: [PreparedMediaItem] = []
            remainingPrepared.reserveCapacity(preparedItems.count)

            if !result.wasCancelled {
                for prepared in preparedItems {
                    let srcPath = prepared.item.url.standardizedFileURL.path
                    if let resumePlan,
                       resumePlan.confirmedLocalDone.contains(srcPath),
                       let existingEntry = resumePlan.entriesBySrcPath[srcPath] {
                        let outSize = existingEntry.destSize ?? 0
                        result.succeededFiles += 1
                        result.bytesBefore += prepared.item.fileSize
                        result.bytesAfter += outSize
                        self.bytesBeforeSoFar = result.bytesBefore
                        self.bytesAfterSoFar = result.bytesAfter
                        self.processedFiles += 1
                        outputRecords.append(
                            ProcessedOutputRecord(
                                srcPath: srcPath,
                                localURL: prepared.destURL,
                                relativePath: prepared.relativePath,
                                captureDate: prepared.captureDate,
                                fileSize: outSize
                            )
                        )
                    } else {
                        remainingPrepared.append(prepared)
                    }
                }
            }

            let photos = result.wasCancelled ? [] : remainingPrepared.filter { $0.item.kind == .photo }
            let videos = result.wasCancelled ? [] : remainingPrepared.filter { $0.item.kind == .video }

            // Phase 1a: Photos concurrently
            let maxPhotoConcurrency = min(4, max(2, ProcessInfo.processInfo.activeProcessorCount / 2))
            await withTaskGroup(of: (PreparedMediaItem, Result<ProcessingItemOutcome, Error>).self) { group in
                var iterator = photos.makeIterator()

                func enqueueNext() {
                    guard let next = iterator.next() else { return }
                    group.addTask {
                        do {
                            let outcome = try await MediaProcessor.processPreparedItem(
                                next.item,
                                destURL: next.destURL,
                                captureDate: next.captureDate,
                                videoInfo: next.videoInfo,
                                settings: capturedSettings,
                                ffmpegPath: ffmpegPath,
                                tracker: tracker,
                                runID: runID
                            )
                            return (next, .success(outcome))
                        } catch {
                            return (next, .failure(error))
                        }
                    }
                }

                for _ in 0..<maxPhotoConcurrency {
                    enqueueNext()
                }

                if let first = photos.first {
                    self.currentFileName = first.item.url.lastPathComponent
                    self.currentFileKind = .photo
                    self.currentFileStatus = capturedSettings.preset == .noCompression ? "Копирование фото" : "Обработка фото"
                }

                for await (prepared, outcome) in group {
                    if tracker.isCancelled {
                        result.wasCancelled = true
                        group.cancelAll()
                        break
                    }

                    self.currentFileName = prepared.item.url.lastPathComponent
                    self.currentFileKind = .photo
                    self.currentFileStatus = capturedSettings.preset == .noCompression ? "Копирование фото" : "Обработка фото"
                    self.processedFiles += 1

                    switch outcome {
                    case .success(let itemOutcome):
                        result.succeededFiles += 1
                        if itemOutcome.keptOriginal && capturedSettings.preset != .noCompression {
                            result.keptOriginalFiles += 1
                        }
                        result.bytesBefore += prepared.item.fileSize
                        result.bytesAfter += itemOutcome.outputSize
                        self.bytesBeforeSoFar = result.bytesBefore
                        self.bytesAfterSoFar = result.bytesAfter
                        let srcPath = prepared.item.url.standardizedFileURL.path
                        if let idx = entryIndexBySrcPath[srcPath] {
                            journal.currentEntryIndex = idx
                            journal.entries[idx].localStatus = .done
                            journal.entries[idx].destSize = itemOutcome.outputSize
                            journal.entries[idx].error = nil
                            self.flushJournal(&journal, force: false)
                        }
                        outputRecords.append(
                            ProcessedOutputRecord(
                                srcPath: srcPath,
                                localURL: prepared.destURL,
                                relativePath: prepared.relativePath,
                                captureDate: prepared.captureDate,
                                fileSize: itemOutcome.outputSize
                            )
                        )
                    case .failure(let error):
                        if case MediaProcessorError.cancelled = error {
                            result.wasCancelled = true
                        } else {
                            result.failedFiles += 1
                            result.errors.append("\(prepared.item.url.lastPathComponent): \(error.localizedDescription)")
                            let srcDisplay = prepared.item.relativeSubfolder.isEmpty ? prepared.item.url.lastPathComponent : "\(prepared.item.relativeSubfolder)/\(prepared.item.url.lastPathComponent)"
                            self.appendSkippedEntry(SkippedFileEntry(url: prepared.item.url, fileName: srcDisplay, reason: "Ошибка: \(error.localizedDescription)"))
                            let srcPath = prepared.item.url.standardizedFileURL.path
                            if let idx = entryIndexBySrcPath[srcPath] {
                                journal.entries[idx].localStatus = .failed
                                journal.entries[idx].error = error.localizedDescription
                                self.flushJournal(&journal, force: true)
                            }
                        }
                    }

                    enqueueNext()
                }
            }

            // Phase 1b: Videos sequentially with live progress
            for prepared in videos {
                if tracker.isCancelled || Task.isCancelled {
                    result.wasCancelled = true
                    break
                }

                self.currentVideoFraction = 0
                self.currentFileName = prepared.item.url.lastPathComponent
                self.currentFileKind = .video
                self.currentFileStatus = capturedSettings.preset == .noCompression ? "Копирование видео" : "Сжатие видео"
                let videoSrcPath = prepared.item.url.standardizedFileURL.path
                if let idx = entryIndexBySrcPath[videoSrcPath] {
                    journal.currentEntryIndex = idx
                }

                do {
                    let itemOutcome = try await MediaProcessor.processPreparedItem(
                        prepared.item,
                        destURL: prepared.destURL,
                        captureDate: prepared.captureDate,
                        videoInfo: prepared.videoInfo,
                        settings: capturedSettings,
                        ffmpegPath: ffmpegPath,
                        tracker: tracker,
                        runID: runID,
                        onVideoProgress: { fraction in
                            videoProgressUI.submit { [weak self] in
                                guard let self, self.isProcessing, self.phase == .processingMedia else { return }
                                self.currentVideoFraction = fraction
                                let pct = Int((fraction * 100).rounded())
                                self.currentFileStatus = "Сжатие видео (\(pct)%)"
                            }
                        }
                    )
                    result.succeededFiles += 1
                    if itemOutcome.keptOriginal && capturedSettings.preset != .noCompression {
                        result.keptOriginalFiles += 1
                    }
                    if itemOutcome.hdrApproximated {
                        result.hdrApproximatedFiles += 1
                    }
                    result.bytesBefore += prepared.item.fileSize
                    result.bytesAfter += itemOutcome.outputSize
                    self.bytesBeforeSoFar = result.bytesBefore
                    self.bytesAfterSoFar = result.bytesAfter
                    outputRecords.append(
                        ProcessedOutputRecord(
                            srcPath: videoSrcPath,
                            localURL: prepared.destURL,
                            relativePath: prepared.relativePath,
                            captureDate: prepared.captureDate,
                            fileSize: itemOutcome.outputSize
                        )
                    )
                    if let idx = entryIndexBySrcPath[videoSrcPath] {
                        journal.entries[idx].localStatus = .done
                        journal.entries[idx].destSize = itemOutcome.outputSize
                        journal.entries[idx].error = nil
                        self.flushJournal(&journal, force: false)
                    }
                } catch {
                    if case MediaProcessorError.cancelled = error {
                        result.wasCancelled = true
                        break
                    } else {
                        result.failedFiles += 1
                        result.errors.append("\(prepared.item.url.lastPathComponent): \(error.localizedDescription)")
                        let srcDisplay = prepared.item.relativeSubfolder.isEmpty ? prepared.item.url.lastPathComponent : "\(prepared.item.relativeSubfolder)/\(prepared.item.url.lastPathComponent)"
                        self.appendSkippedEntry(SkippedFileEntry(url: prepared.item.url, fileName: srcDisplay, reason: "Ошибка: \(error.localizedDescription)"))
                        if let idx = entryIndexBySrcPath[videoSrcPath] {
                            journal.entries[idx].localStatus = .failed
                            journal.entries[idx].error = error.localizedDescription
                            self.flushJournal(&journal, force: true)
                        }
                    }
                }

                self.currentVideoFraction = 0
                self.processedFiles += 1
            }

            // Phase 2: Copy processed files to server if enabled
            if capturedSettings.uploadToServerEnabled && !result.wasCancelled && !outputRecords.isEmpty {
                result.uploadAttempted = true
                let trimmedServer = capturedSettings.serverPath.trimmingCharacters(in: .whitespacesAndNewlines)
                let serverRoot = URL(fileURLWithPath: trimmedServer, isDirectory: true)
                do {
                    try FileManager.default.createDirectory(at: serverRoot, withIntermediateDirectories: true)
                } catch {
                    result.failedUploadFiles = outputRecords.count
                    result.errors.append("Сервер: не удалось создать папку \(trimmedServer) (\(error.localizedDescription))")
                    journal.interruptedAt = Date()
                    self.flushJournal(&journal, force: true)
                    self.isProcessing = false
                    self.stopElapsedTimer()
                    self.phase = .idle
                    self.currentFileName = ""
                    self.currentFileStatus = ""
                    self.summary = result
                    self.activeTracker = nil
                    self.currentTask = nil
                    return
                }

                journal.phase = .uploadingToServer
                journal.currentEntryIndex = nil
                self.flushJournal(&journal, force: true)

                self.phase = .uploadingToServer
                self.uploadTotalFiles = outputRecords.count
                self.uploadProcessedFiles = 0
                self.uploadTotalBytes = outputRecords.reduce(0) { $0 + $1.fileSize }
                self.uploadCopiedBytes = 0
                self.uploadSpeedBytesPerSec = 0

                let serverRootPath = serverRoot.standardizedFileURL.path
                let uploadStartTime = Date()
                let uploadProgressUI = ProgressUICoalescer(minInterval: 0.1)
                var allPolicy: ServerCollisionAllPolicy?
                switch capturedSettings.serverCollisionMode {
                case .ask:
                    allPolicy = nil
                case .skipAll:
                    allPolicy = .skipAll
                case .renameAll:
                    allPolicy = .renameAll
                case .overwriteAll:
                    allPolicy = .overwriteAll
                }

                var uploadQueue: [(record: ProcessedOutputRecord, targetURL: URL, shouldOverwrite: Bool)] = []
                uploadQueue.reserveCapacity(outputRecords.count)

                for record in outputRecords {
                    if tracker.isCancelled || Task.isCancelled {
                        result.wasCancelled = true
                        break
                    }

                    if let resumePlan, resumePlan.confirmedUploadDone.contains(record.srcPath) {
                        result.uploadedFiles += 1
                        result.uploadedBytes += record.fileSize
                        self.uploadTotalBytes = max(0, self.uploadTotalBytes - record.fileSize)
                        self.uploadProcessedFiles += 1
                        continue
                    }

                    var targetURL = serverRoot.appendingPathComponent(record.relativePath)
                    var shouldOverwrite = false

                    if FileManager.default.fileExists(atPath: targetURL.path) {
                        let decision: ServerCollisionResolution
                        if let policy = allPolicy {
                            switch policy {
                            case .skipAll: decision = .skip(applyToAll: true)
                            case .renameAll: decision = .rename(applyToAll: true)
                            case .overwriteAll: decision = .overwrite(applyToAll: true)
                            }
                        } else {
                            self.currentFileName = record.relativePath
                            self.currentFileStatus = "Ожидание ответа…"
                            decision = await self.askUserForCollision(
                                fileName: record.relativePath,
                                existingURL: targetURL,
                                newSize: record.fileSize,
                                isServer: true
                            )
                        }

                        switch decision {
                        case .skip(let applyToAll):
                            if applyToAll { allPolicy = .skipAll }
                            result.skippedUploadFiles += 1
                            self.appendSkippedEntry(SkippedFileEntry(url: record.localURL, fileName: record.relativePath, reason: "Уже есть на сервере"))
                            self.uploadTotalBytes = max(0, self.uploadTotalBytes - record.fileSize)
                            self.uploadProcessedFiles += 1
                            if let idx = entryIndexBySrcPath[record.srcPath] {
                                journal.entries[idx].uploadStatus = .skipped
                                self.flushJournal(&journal, force: false)
                            }
                            continue
                        case .rename(let applyToAll):
                            if applyToAll { allPolicy = .renameAll }
                            targetURL = MediaProcessor.uniqueRenamedURL(for: targetURL)
                        case .overwrite(let applyToAll):
                            if applyToAll { allPolicy = .overwriteAll }
                            shouldOverwrite = true
                        case .cancel:
                            result.wasCancelled = true
                            break
                        }
                    }

                    if result.wasCancelled { break }
                    uploadQueue.append((record: record, targetURL: targetURL, shouldOverwrite: shouldOverwrite))
                }

                if !result.wasCancelled && !uploadQueue.isEmpty {
                    let maxUploadConcurrency = min(4, max(1, capturedSettings.serverUploadConcurrency))
                    await withTaskGroup(of: (ProcessedOutputRecord, URL, Result<Void, Error>).self) { group in
                        var nextIndex = 0
                        @MainActor func enqueueNext() {
                            guard nextIndex < uploadQueue.count, !tracker.isCancelled, !Task.isCancelled else { return }
                            let item = uploadQueue[nextIndex]
                            nextIndex += 1
                            self.currentFileName = item.targetURL.lastPathComponent
                            self.currentFileStatus = maxUploadConcurrency > 1
                                ? "Копирование на сервер (\(maxUploadConcurrency) пот.)"
                                : "Копирование на сервер"
                            group.addTask {
                                do {
                                    try await MediaProcessor.copyFileWithProgress(
                                        from: item.record.localURL,
                                        to: item.targetURL,
                                        captureDate: item.record.captureDate,
                                        overwriteExisting: item.shouldOverwrite,
                                        tracker: tracker,
                                        runID: runID,
                                        onBytesDelta: { delta in
                                            // Runs once per copied MB on a background thread. Accumulate
                                            // without touching @Published state, then publish the sum at
                                            // a UI-friendly rate instead of re-rendering the view per chunk.
                                            uploadProgressUI.accumulate(delta) { [weak self] in
                                                guard let self, self.isProcessing, self.phase == .uploadingToServer else { return }
                                                self.uploadCopiedBytes = uploadProgressUI.value
                                                let elapsed = max(0.2, Date().timeIntervalSince(uploadStartTime))
                                                self.uploadSpeedBytesPerSec = Double(self.uploadCopiedBytes) / elapsed
                                            }
                                        }
                                    )
                                    return (item.record, item.targetURL, .success(()))
                                } catch {
                                    return (item.record, item.targetURL, .failure(error))
                                }
                            }
                        }

                        for _ in 0..<min(maxUploadConcurrency, uploadQueue.count) {
                            enqueueNext()
                        }

                        for await (record, targetURL, uploadResult) in group {
                            switch uploadResult {
                            case .success:
                                result.uploadedFiles += 1
                                result.uploadedBytes += record.fileSize
                                if let idx = entryIndexBySrcPath[record.srcPath] {
                                    let targetStdPath = targetURL.standardizedFileURL.path
                                    let serverRel: String
                                    if targetStdPath.hasPrefix(serverRootPath + "/") {
                                        serverRel = String(targetStdPath.dropFirst(serverRootPath.count + 1))
                                    } else {
                                        serverRel = record.relativePath
                                    }
                                    journal.entries[idx].serverRelativePath = serverRel
                                    journal.entries[idx].uploadStatus = .done
                                    journal.entries[idx].error = nil
                                    self.flushJournal(&journal, force: false)
                                }
                            case .failure(let error):
                                if case MediaProcessorError.cancelled = error {
                                    result.wasCancelled = true
                                } else {
                                    result.failedUploadFiles += 1
                                    result.errors.append("Сервер (\(record.relativePath)): \(error.localizedDescription)")
                                    self.appendSkippedEntry(SkippedFileEntry(url: record.localURL, fileName: record.relativePath, reason: "Ошибка отправки на сервер: \(error.localizedDescription)"))
                                    if let idx = entryIndexBySrcPath[record.srcPath] {
                                        journal.entries[idx].uploadStatus = .failed
                                        journal.entries[idx].error = error.localizedDescription
                                        self.flushJournal(&journal, force: true)
                                    }
                                }
                            }

                            self.uploadProcessedFiles += 1
                            enqueueNext()
                        }
                    }
                }
            }

            if result.wasCancelled {
                journal.interruptedAt = Date()
                self.flushJournal(&journal, force: true)
            } else {
                journal.completedAt = Date()
                journal.currentEntryIndex = nil
                self.flushJournal(&journal, force: true)
                self.journalStore.pruneKeepingLatest(5)
            }

            result.elapsedSeconds = Date().timeIntervalSince(startTime)

            self.isProcessing = false
            self.stopElapsedTimer()
            self.phase = .idle
            self.currentVideoFraction = 0
            self.currentFileName = ""
            self.currentFileStatus = ""
            self.summary = result
            self.activeTracker = nil
            self.currentTask = nil

            if !result.wasCancelled && result.bytesBefore > 0 && result.bytesAfter > 0 {
                self.recordSizeHistory(
                    preset: capturedSettings.preset,
                    bytesBefore: result.bytesBefore,
                    bytesAfter: result.bytesAfter
                )
            }

            if !result.wasCancelled {
                NSSound(named: "Glass")?.play()
            }
        }
    }

    private static func loadSizeHistoryFromDefaults() -> [String: CompressionStats] {
        guard let data = UserDefaults.standard.data(forKey: Self.sizeHistoryKey),
              let decoded = try? JSONDecoder().decode([String: CompressionStats].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func recordSizeHistory(preset: CompressionPreset, bytesBefore: Int64, bytesAfter: Int64) {
        let current = cachedSizeHistory[preset.rawValue] ?? CompressionStats()
        cachedSizeHistory[preset.rawValue] = SizeEstimator.recordingRun(
            stats: current,
            bytesBefore: bytesBefore,
            bytesAfter: bytesAfter
        )
        if let encoded = try? JSONEncoder().encode(cachedSizeHistory) {
            UserDefaults.standard.set(encoded, forKey: Self.sizeHistoryKey)
        }
    }

    func cancelProcessing() {
        if collisionContinuation != nil {
            resolveServerCollision(.cancel)
        }
        activeTracker?.cancelAll()
        currentTask?.cancel()
    }

    func cancelProcessingAndWait() async {
        let task = currentTask
        let tracker = activeTracker
        let runID = activeRunID
        let outRoot = activeOutputRoot
        let srvRoot = activeServerRoot

        cancelProcessing()

        await withTaskGroup(of: Void.self) { group in
            if let tracker {
                group.addTask {
                    _ = await tracker.waitForAllToExit(timeout: 5)
                }
            }
            if let task {
                group.addTask {
                    await task.value
                }
            }
        }

        if let runID {
            let dirs = [outRoot, srvRoot, FileManager.default.temporaryDirectory].compactMap { $0 }
            await Task.detached(priority: .utility) {
                _ = TempArtifactCleaner.clean(runID: runID, in: dirs)
            }.value
        }
    }

    func openOutputInFinder() {
        guard let outputFolder else { return }
        NSWorkspace.shared.activateFileViewerSelecting([outputFolder])
    }

    func openServerInFinder() {
        let url = URL(fileURLWithPath: settings.serverPath, isDirectory: true)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    private func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.settingsKey)
        }
    }

    /// Coalesces the work triggered by changing settings. Typing a path or dragging
    /// a slider would otherwise encode JSON to UserDefaults and run synchronous
    /// `FileManager` probes (possibly on a network volume) for every single tick.
    private func scheduleSettingsEffects() {
        settingsEffectsTask?.cancel()
        settingsEffectsTask = Task { @MainActor [weak self] in
            let finished = (try? await Task.sleep(nanoseconds: 350_000_000)) != nil
            guard let self else { return }
            self.settingsEffectsTask = nil
            guard finished else { return }
            self.saveSettings()
            self.refreshServerStatus()
        }
    }
}
