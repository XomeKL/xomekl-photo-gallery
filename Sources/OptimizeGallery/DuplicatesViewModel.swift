import AppKit
import Foundation
import OptimizeGalleryCore

@MainActor
final class DuplicatesViewModel: ObservableObject {
    @Published private(set) var duplicateGroups: [DuplicateGroup] = []
    @Published private(set) var similarGroups: [DuplicateGroup] = []
    @Published var keepSelection: [String: String] = [:]
    @Published private(set) var isScanning: Bool = false
    @Published private(set) var progress: DuplicateScanProgress?
    @Published var error: String?
    @Published var statusMessage: String?
    @Published var showTrashConfirmation: Bool = false
    @Published var activeHelpTopic: HelpTopic?
    @Published private(set) var thumbnails: [String: NSImage] = [:]

    private let thumbnailCache = ThumbnailCache()
    private var scanTask: Task<Void, Never>?
    private var runID: UInt64 = 0
    private var loadingThumbnailIDs = Set<String>()
    private weak var activityCoordinator: ActivityCoordinator?
    private var scanJobID: UUID?

    func attach(activityCoordinator: ActivityCoordinator) {
        self.activityCoordinator = activityCoordinator
    }

    var hasResults: Bool {
        !duplicateGroups.isEmpty || !similarGroups.isEmpty
    }

    var urlsToTrash: [URL] {
        var urls: [URL] = []
        for group in duplicateGroups {
            let keepID = keepSelection[group.id] ?? group.recommendedKeepID
            for item in group.items where item.id != keepID {
                urls.append(item.url)
            }
        }
        return urls
    }

    var bytesToFree: Int64 {
        var total: Int64 = 0
        for group in duplicateGroups {
            let keepID = keepSelection[group.id] ?? group.recommendedKeepID
            for item in group.items where item.id != keepID {
                total += item.fileSize
            }
        }
        return total
    }

    func scan(using libraryModel: MediaLibraryModel) async {
        scanTask?.cancel()
        runID &+= 1
        let currentRunID = runID

        isScanning = true
        progress = nil
        error = nil
        statusMessage = nil

        let itemsSnapshot = libraryModel.items
        let jobID = activityCoordinator?.register(kind: .duplicateScan, title: "Поиск дубликатов") { [weak self] in
            await self?.cancelScanAndWait()
        }
        scanJobID = jobID

        let task = Task { [weak self] in
            defer {
                if let jobID {
                    self?.activityCoordinator?.unregister(jobID)
                    if self?.scanJobID == jobID {
                        self?.scanJobID = nil
                    }
                }
            }
            do {
                let result = try await DuplicateFinder.findDuplicates(in: itemsSnapshot) { [weak self] step in
                    Task { @MainActor in
                        guard let vm = self, vm.runID == currentRunID else { return }
                        vm.progress = step
                    }
                }
                guard !Task.isCancelled, let vm = self, vm.runID == currentRunID else { return }

                libraryModel.applyDuplicateScanResult(result)

                vm.duplicateGroups = result.duplicateGroups
                vm.similarGroups = result.similarGroups
                var defaults: [String: String] = [:]
                for group in result.duplicateGroups {
                    defaults[group.id] = group.recommendedKeepID
                }
                vm.keepSelection = defaults
                vm.isScanning = false

                if result.duplicateGroups.isEmpty && result.similarGroups.isEmpty {
                    vm.statusMessage = "Дубликаты и похожие кадры не найдены."
                } else {
                    vm.statusMessage = "Найдено групп дубликатов: \(result.duplicateGroups.count), похожих: \(result.similarGroups.count)."
                }
            } catch is CancellationError {
                guard let vm = self, vm.runID == currentRunID else { return }
                vm.isScanning = false
            } catch {
                guard let vm = self, vm.runID == currentRunID else { return }
                vm.error = error.localizedDescription
                vm.isScanning = false
            }
        }

        scanTask = task
        await task.value
    }

    func cancelScan() {
        runID &+= 1
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
    }

    func cancelScanAndWait() async {
        let task = scanTask
        cancelScan()
        await task?.value
    }

    func selectKeep(itemID: String, in groupID: String) {
        keepSelection[groupID] = itemID
    }

    func selectBestInAllGroups() {
        for group in duplicateGroups {
            keepSelection[group.id] = group.recommendedKeepID
        }
    }

    func trashSelectedDuplicates(using trashService: TrashService, libraryModel: MediaLibraryModel) async {
        let targets = urlsToTrash
        guard !targets.isEmpty else { return }

        error = nil
        let trashed = await trashService.trash(targets)
        if let trashError = trashService.lastError {
            error = trashError
            return
        }

        let trashedSet = Set(trashed.map { $0.originalURL.standardizedFileURL })
        libraryModel.removeItems(withURLs: trashedSet)

        duplicateGroups = duplicateGroups.compactMap { group in
            let remaining = group.items.filter { !trashedSet.contains($0.url.standardizedFileURL) }
            guard remaining.count >= 2 else { return nil }
            let keep = DuplicateFinder.preferredKeepItem(in: remaining)?.id ?? remaining[0].id
            return DuplicateGroup(
                id: group.id,
                items: remaining,
                recommendedKeepID: keep,
                matchKind: group.matchKind,
                isSimilarOnly: false
            )
        }
        for group in duplicateGroups where keepSelection[group.id] == nil {
            keepSelection[group.id] = group.recommendedKeepID
        }
        statusMessage = "Перемещено в корзину: \(trashed.count) ф."
    }

    func undoLastTrash(using trashService: TrashService, libraryModel: MediaLibraryModel) async {
        error = nil
        do {
            let restored = try await trashService.restoreLastBatch()
            await libraryModel.refresh()
            await scan(using: libraryModel)
            statusMessage = "Восстановлено из корзины: \(restored.count) ф."
        } catch {
            self.error = error.localizedDescription
        }
    }

    func loadThumbnailIfNeeded(for item: MediaLibraryItem) {
        guard thumbnails[item.id] == nil, !loadingThumbnailIDs.contains(item.id) else { return }
        loadingThumbnailIDs.insert(item.id)

        let cache = thumbnailCache
        Task.detached(priority: .utility) {
            let thumbURL = await cache.thumbnail(for: item)
            let cg = thumbURL.flatMap { ComparisonPreview.loadDisplayCGImage(at: $0, maxDimension: ThumbnailCache.maxPixelSize) }
            await MainActor.run { [weak self] in
                guard let vm = self else { return }
                vm.loadingThumbnailIDs.remove(item.id)
                if let cg {
                    vm.thumbnails[item.id] = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                }
            }
        }
    }
}
