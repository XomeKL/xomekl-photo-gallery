import Foundation
import OptimizeGalleryCore

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case processing
    case gallery
    case map
    case duplicates
    case beforeAfter
    case faceBlur
    case export

    var id: String { rawValue }

    var title: String {
        switch self {
        case .processing: return "Обработка"
        case .gallery: return "Галерея"
        case .map: return "Карта"
        case .duplicates: return "Дубликаты"
        case .beforeAfter: return "До / после"
        case .faceBlur: return "Размытие лиц"
        case .export: return "Экспорт"
        }
    }

    var systemImage: String {
        switch self {
        case .processing: return "slider.horizontal.3"
        case .gallery: return "photo.on.rectangle.angled"
        case .map: return "map"
        case .duplicates: return "square.on.square.dashed"
        case .beforeAfter: return "rectangle.split.2x1"
        case .faceBlur: return "eye.slash"
        case .export: return "square.and.arrow.up"
        }
    }
}

@MainActor
final class MediaLibraryModel: ObservableObject {
    @Published var selectedSection: AppSection = .processing
    @Published var inputRoot: URL?
    @Published private(set) var items: [MediaLibraryItem] = []
    @Published private(set) var isIndexing: Bool = false
    @Published private(set) var progress: LibraryIndexProgress?
    @Published private(set) var aiProgress: AIProgress?
    @Published private(set) var isAnalyzingAI: Bool = false
    @Published private(set) var lastCacheHits: Int = 0
    @Published private(set) var lastNewlyIndexed: Int = 0
    @Published var error: String?

    private var indexingTask: Task<Void, Never>?
    private var aiTask: Task<Void, Never>?
    private var indexRunID: UInt64 = 0
    private var aiRunID: UInt64 = 0
    private weak var activityCoordinator: ActivityCoordinator?
    private var indexingJobID: UUID?
    private var aiJobID: UUID?
    private var indexingTracker: ActiveProcessTracker?
    private var aiTracker: ActiveProcessTracker?

    func attach(activityCoordinator: ActivityCoordinator) {
        self.activityCoordinator = activityCoordinator
    }

    func index(root: URL) async {
        cancelIndexing()
        cancelAI()
        let currentRunID = indexRunID

        inputRoot = root
        isIndexing = true
        progress = nil
        error = nil

        let tracker = ActiveProcessTracker()
        indexingTracker = tracker
        let jobID = activityCoordinator?.register(kind: .indexing, title: "Индексация галереи") { [weak self] in
            await self?.cancelIndexingAndWait()
        }
        indexingJobID = jobID

        let task = Task { [weak self] in
            defer {
                if let jobID {
                    self?.activityCoordinator?.unregister(jobID)
                    if self?.indexingJobID == jobID {
                        self?.indexingJobID = nil
                        self?.indexingTracker = nil
                    }
                }
            }
            do {
                let result = try await MediaLibraryIndexer.index(root: root, tracker: tracker) { [weak self] step in
                    Task { @MainActor in
                        guard let model = self, model.indexRunID == currentRunID else { return }
                        model.progress = step
                    }
                }
                guard !Task.isCancelled, let model = self, model.indexRunID == currentRunID else { return }
                model.items = result.items
                model.lastCacheHits = result.cacheHits
                model.lastNewlyIndexed = result.newlyIndexed
                model.isIndexing = false
            } catch is CancellationError {
                guard let model = self, model.indexRunID == currentRunID else { return }
                model.isIndexing = false
            } catch {
                guard let model = self, model.indexRunID == currentRunID else { return }
                model.error = error.localizedDescription
                model.isIndexing = false
            }
        }

        indexingTask = task
        await task.value
    }

    func refresh() async {
        guard let inputRoot else { return }
        await index(root: inputRoot)
    }

    func cancelIndexing() {
        indexRunID &+= 1
        indexingTracker?.cancelAll()
        indexingTask?.cancel()
        indexingTask = nil
        isIndexing = false
    }

    func cancelIndexingAndWait() async {
        let task = indexingTask
        let tracker = indexingTracker
        cancelIndexing()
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
    }

    func cancelAI() {
        aiRunID &+= 1
        aiTracker?.cancelAll()
        aiTask?.cancel()
        aiTask = nil
        isAnalyzingAI = false
    }

    func cancelAIAndWait() async {
        let task = aiTask
        let tracker = aiTracker
        cancelAI()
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
    }

    func filter(
        _ filter: LibraryFilter,
        duplicateItemIDs: Set<String> = []
    ) -> [MediaLibraryItem] {
        MediaLibraryIndexer.filter(items, with: filter, duplicateItemIDs: duplicateItemIDs)
    }

    func applyDuplicateScanResult(_ result: DuplicateSearchResult) {
        guard !result.computedSHA256.isEmpty || !result.computedPHashes.isEmpty else { return }

        var changed = false
        let updated = items.map { item -> MediaLibraryItem in
            let newSHA = result.computedSHA256[item.id]
            let newPHash = result.computedPHashes[item.id]
            let needsSHA = newSHA != nil && newSHA != item.sha256
            let needsPHash = newPHash != nil && newPHash != item.pHash
            guard needsSHA || needsPHash else { return item }
            changed = true
            return item.updatingHashes(sha256: newSHA, pHash: newPHash)
        }

        guard changed else { return }
        items = updated
        persistSnapshot(updated)
    }

    func removeItems(withURLs urls: Set<URL>) {
        guard !urls.isEmpty else { return }
        let standardized = Set(urls.map { $0.standardizedFileURL })
        let remaining = items.filter { !standardized.contains($0.url.standardizedFileURL) }
        guard remaining.count != items.count else { return }
        items = remaining
        persistSnapshot(remaining)
    }

    func analyzeWithAI() async {
        let pending = items.filter { $0.featurePrintData == nil }
        guard !pending.isEmpty else { return }

        cancelAI()
        let currentRunID = aiRunID
        isAnalyzingAI = true
        aiProgress = nil

        let tracker = ActiveProcessTracker()
        aiTracker = tracker
        let jobID = activityCoordinator?.register(kind: .aiAnalysis, title: "AI-анализ галереи") { [weak self] in
            await self?.cancelAIAndWait()
        }
        aiJobID = jobID

        let task = Task { [weak self] in
            defer {
                if let jobID {
                    self?.activityCoordinator?.unregister(jobID)
                    if self?.aiJobID == jobID {
                        self?.aiJobID = nil
                        self?.aiTracker = nil
                    }
                }
            }
            do {
                let annotationsByID = try await AIAnalyzer.analyzeBatch(items: pending, tracker: tracker) { [weak self] step in
                    Task { @MainActor in
                        guard let model = self, model.aiRunID == currentRunID else { return }
                        model.aiProgress = step
                    }
                }
                guard !Task.isCancelled, let model = self, model.aiRunID == currentRunID else { return }

                let updated = model.items.map { item -> MediaLibraryItem in
                    guard let ann = annotationsByID[item.id] else { return item }
                    return item.updatingAnnotations(ann)
                }
                model.items = updated
                model.isAnalyzingAI = false
                model.persistSnapshot(updated)
            } catch is CancellationError {
                guard let model = self, model.aiRunID == currentRunID else { return }
                model.isAnalyzingAI = false
            } catch {
                guard let model = self, model.aiRunID == currentRunID else { return }
                model.error = error.localizedDescription
                model.isAnalyzingAI = false
            }
        }

        aiTask = task
        await task.value
    }

    private func persistSnapshot(_ snapshot: [MediaLibraryItem]) {
        guard let root = inputRoot else { return }
        Task.detached(priority: .utility) {
            try? MediaLibraryIndexer.saveIndex(snapshot, for: root)
        }
    }
}
