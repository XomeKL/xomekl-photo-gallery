import AppKit
import Foundation
import OptimizeGalleryCore

enum ToolSection: String, CaseIterable, Identifiable {
    case duplicates = "Дубликаты"
    case beforeAfter = "До / после"
    case faceBlur = "Размытие лиц"
    case export = "Экспорт"

    var id: String { rawValue }
}

@MainActor
final class ToolsHubViewModel: ObservableObject {
    @Published var selectedTool: ToolSection = .duplicates
    @Published var activeHelpTopic: HelpTopic?
}

@MainActor
final class ComparisonPreviewViewModel: ObservableObject {
    @Published var sourceURL: URL?
    @Published var quality: Double = 85 {
        didSet { scheduleRecompress() }
    }
    @Published var format: PhotoOutputFormat = .jpeg {
        didSet { scheduleRecompress() }
    }
    @Published var splitFraction: Double = 0.5
    @Published private(set) var originalImage: NSImage?
    @Published private(set) var compressedImage: NSImage?
    @Published private(set) var originalFileBytes: Int64 = 0
    @Published private(set) var compressedBytes: Int = 0
    @Published private(set) var pixelSize: PixelSize?
    @Published private(set) var isRendering: Bool = false
    @Published var error: String?

    private var cachedCGImage: CGImage?
    private var debounceTask: Task<Void, Never>?
    private var renderRunID: UInt64 = 0

    func loadImage(at url: URL) {
        debounceTask?.cancel()
        debounceTask = nil
        sourceURL = url
        error = nil
        renderRunID &+= 1
        let currentRunID = renderRunID
        isRendering = true

        Task { [weak self] in
            let loaded = await Task.detached(priority: .userInitiated) { () -> (CGImage?, Int64) in
                let cg = ComparisonPreview.loadDisplayCGImage(at: url, maxDimension: 1200)
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
                return (cg, size)
            }.value

            guard let vm = self, vm.renderRunID == currentRunID else { return }
            guard let cg = loaded.0 else {
                vm.cachedCGImage = nil
                vm.originalImage = nil
                vm.compressedImage = nil
                vm.originalFileBytes = 0
                vm.compressedBytes = 0
                vm.pixelSize = nil
                vm.error = "Не удалось загрузить изображение."
                vm.isRendering = false
                return
            }

            vm.cachedCGImage = cg
            vm.originalFileBytes = loaded.1
            vm.pixelSize = PixelSize(width: cg.width, height: cg.height)
            vm.originalImage = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            vm.renderNow()
        }
    }

    private func scheduleRecompress() {
        guard cachedCGImage != nil else { return }
        debounceTask?.cancel()
        renderRunID &+= 1
        let currentRunID = renderRunID

        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled, let vm = self, vm.renderRunID == currentRunID else { return }
            vm.renderNow()
        }
    }

    private func renderNow() {
        guard let cg = cachedCGImage else { return }
        let q = quality
        let fmt = format
        let currentRunID = renderRunID
        isRendering = true

        Task { [weak self] in
            let data = await Task.detached(priority: .userInitiated) {
                ComparisonPreview.renderCompressedData(from: cg, quality: q, format: fmt)
            }.value

            guard let vm = self, vm.renderRunID == currentRunID else { return }
            vm.isRendering = false
            if let data, let img = NSImage(data: data) {
                vm.compressedImage = img
                vm.compressedBytes = data.count
            } else {
                vm.error = "Не удалось сжать превью в выбранном формате."
            }
        }
    }
}

@MainActor
final class FaceBlurViewModel: ObservableObject {
    @Published var sourceURL: URL?
    @Published var blurRadius: Double = 24.0
    @Published private(set) var isProcessing: Bool = false
    @Published private(set) var lastResult: FaceBlurResult?
    @Published private(set) var previewImage: NSImage?
    @Published var error: String?

    private var runID: UInt64 = 0
    private var blurTask: Task<Void, Never>?
    private weak var activityCoordinator: ActivityCoordinator?
    private var blurJobID: UUID?

    func attach(activityCoordinator: ActivityCoordinator) {
        self.activityCoordinator = activityCoordinator
    }

    func selectImage(at url: URL) {
        cancelBlur()
        sourceURL = url
        lastResult = nil
        error = nil
        let currentRunID = runID

        Task { [weak self] in
            let cg = await Task.detached(priority: .userInitiated) {
                ComparisonPreview.loadDisplayCGImage(at: url, maxDimension: 900)
            }.value
            guard let vm = self, vm.runID == currentRunID, vm.sourceURL == url else { return }
            vm.previewImage = cg.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        }
    }

    func runBlur() async {
        guard let sourceURL, !isProcessing else { return }
        cancelBlur()
        let currentRunID = runID
        isProcessing = true
        error = nil
        let radius = blurRadius
        let jobID = activityCoordinator?.register(kind: .faceBlur, title: "Размытие лиц") { [weak self] in
            await self?.cancelBlurAndWait()
        }
        blurJobID = jobID

        let task = Task { [weak self] in
            defer {
                if let jobID {
                    self?.activityCoordinator?.unregister(jobID)
                    if self?.blurJobID == jobID {
                        self?.blurJobID = nil
                    }
                }
            }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try FaceBlurrer.blurFaces(at: sourceURL, blurRadius: radius)
                }.value
                try Task.checkCancellation()
                let blurredCG = await Task.detached(priority: .userInitiated) {
                    ComparisonPreview.loadDisplayCGImage(at: result.outputURL, maxDimension: 900)
                }.value
                guard !Task.isCancelled, let vm = self, vm.runID == currentRunID, vm.sourceURL == sourceURL else { return }
                vm.lastResult = result
                if let blurredCG {
                    vm.previewImage = NSImage(cgImage: blurredCG, size: NSSize(width: blurredCG.width, height: blurredCG.height))
                }
                vm.isProcessing = false
            } catch is CancellationError {
                guard let vm = self, vm.runID == currentRunID else { return }
                vm.isProcessing = false
            } catch {
                guard let vm = self, vm.runID == currentRunID else { return }
                vm.error = error.localizedDescription
                vm.isProcessing = false
            }
        }

        blurTask = task
        await task.value
    }

    func cancelBlur() {
        runID &+= 1
        blurTask?.cancel()
        blurTask = nil
        isProcessing = false
    }

    func cancelBlurAndWait() async {
        let task = blurTask
        cancelBlur()
        await task?.value
    }
}

@MainActor
final class ExportToolsViewModel: ObservableObject {
    @Published var secondsPerPhoto: Double = 3.0
    @Published private(set) var isExportingHTML: Bool = false
    @Published private(set) var isExportingSlideshow: Bool = false
    @Published private(set) var lastHTMLResult: HTMLGalleryExportResult?
    @Published private(set) var lastSlideshowResult: SlideshowResult?
    @Published var error: String?

    private var htmlTask: Task<Void, Never>?
    private var slideshowTask: Task<Void, Never>?
    private var htmlRunID: UInt64 = 0
    private var slideshowRunID: UInt64 = 0
    private weak var activityCoordinator: ActivityCoordinator?
    private var htmlJobID: UUID?
    private var slideshowJobID: UUID?
    private var slideshowTracker: ActiveProcessTracker?

    func attach(activityCoordinator: ActivityCoordinator) {
        self.activityCoordinator = activityCoordinator
    }

    func exportHTML(items: [MediaLibraryItem], to directory: URL) async {
        guard !items.isEmpty, !isExportingHTML else { return }
        htmlTask?.cancel()
        htmlRunID &+= 1
        let currentRunID = htmlRunID
        isExportingHTML = true
        error = nil
        let jobID = activityCoordinator?.register(kind: .htmlExport, title: "Экспорт HTML-галереи") { [weak self] in
            await self?.cancelHTMLAndWait()
        }
        htmlJobID = jobID

        let task = Task { [weak self] in
            defer {
                if let jobID {
                    self?.activityCoordinator?.unregister(jobID)
                    if self?.htmlJobID == jobID {
                        self?.htmlJobID = nil
                    }
                }
            }
            do {
                let result = try await HTMLGalleryExporter.export(items: items, to: directory)
                guard !Task.isCancelled, let vm = self, vm.htmlRunID == currentRunID else { return }
                vm.lastHTMLResult = result
                vm.isExportingHTML = false
            } catch is CancellationError {
                guard let vm = self, vm.htmlRunID == currentRunID else { return }
                vm.isExportingHTML = false
            } catch {
                guard let vm = self, vm.htmlRunID == currentRunID else { return }
                vm.error = error.localizedDescription
                vm.isExportingHTML = false
            }
        }
        htmlTask = task
        await task.value
    }

    func cancelHTML() {
        htmlRunID &+= 1
        htmlTask?.cancel()
        htmlTask = nil
        isExportingHTML = false
    }

    func cancelHTMLAndWait() async {
        let task = htmlTask
        cancelHTML()
        await task?.value
    }

    func exportSlideshow(items: [MediaLibraryItem], to fileURL: URL) async {
        let photos = items.filter { $0.kind == .photo }
        guard !photos.isEmpty else {
            error = SlideshowExportError.noPhotosProvided.localizedDescription
            return
        }
        slideshowTask?.cancel()
        slideshowRunID &+= 1
        let currentRunID = slideshowRunID
        isExportingSlideshow = true
        error = nil
        let duration = secondsPerPhoto
        let tracker = ActiveProcessTracker()
        slideshowTracker = tracker
        let jobID = activityCoordinator?.register(kind: .slideshowExport, title: "Экспорт слайд-шоу") { [weak self] in
            await self?.cancelSlideshowAndWait()
        }
        slideshowJobID = jobID

        let task = Task { [weak self] in
            defer {
                if let jobID {
                    self?.activityCoordinator?.unregister(jobID)
                    if self?.slideshowJobID == jobID {
                        self?.slideshowJobID = nil
                        self?.slideshowTracker = nil
                    }
                }
            }
            do {
                let result = try await SlideshowExporter.export(
                    items: photos,
                    to: fileURL,
                    secondsPerPhoto: duration,
                    tracker: tracker
                )
                guard !Task.isCancelled, let vm = self, vm.slideshowRunID == currentRunID else { return }
                vm.lastSlideshowResult = result
                vm.isExportingSlideshow = false
            } catch is CancellationError {
                guard let vm = self, vm.slideshowRunID == currentRunID else { return }
                vm.isExportingSlideshow = false
            } catch {
                guard let vm = self, vm.slideshowRunID == currentRunID else { return }
                vm.error = error.localizedDescription
                vm.isExportingSlideshow = false
            }
        }
        slideshowTask = task
        await task.value
    }

    func cancelSlideshow() {
        slideshowRunID &+= 1
        slideshowTracker?.cancelAll()
        slideshowTask?.cancel()
        slideshowTask = nil
        isExportingSlideshow = false
    }

    func cancelSlideshowAndWait() async {
        let task = slideshowTask
        let tracker = slideshowTracker
        cancelSlideshow()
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
}
