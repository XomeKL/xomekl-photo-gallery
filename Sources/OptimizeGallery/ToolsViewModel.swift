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

    func selectImage(at url: URL) {
        sourceURL = url
        lastResult = nil
        error = nil
        Task { [weak self] in
            let cg = await Task.detached(priority: .userInitiated) {
                ComparisonPreview.loadDisplayCGImage(at: url, maxDimension: 900)
            }.value
            guard let vm = self, vm.sourceURL == url else { return }
            vm.previewImage = cg.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        }
    }

    func runBlur() async {
        guard let sourceURL else { return }
        isProcessing = true
        error = nil
        let radius = blurRadius

        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try FaceBlurrer.blurFaces(at: sourceURL, blurRadius: radius)
            }.value
            let blurredCG = await Task.detached(priority: .userInitiated) {
                ComparisonPreview.loadDisplayCGImage(at: result.outputURL, maxDimension: 900)
            }.value
            self.lastResult = result
            if let blurredCG {
                self.previewImage = NSImage(cgImage: blurredCG, size: NSSize(width: blurredCG.width, height: blurredCG.height))
            }
            self.isProcessing = false
        } catch {
            self.error = error.localizedDescription
            self.isProcessing = false
        }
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

    private var slideshowTask: Task<Void, Never>?

    func exportHTML(items: [MediaLibraryItem], to directory: URL) async {
        guard !items.isEmpty else { return }
        isExportingHTML = true
        error = nil
        do {
            let result = try await HTMLGalleryExporter.export(items: items, to: directory)
            lastHTMLResult = result
            isExportingHTML = false
        } catch {
            self.error = error.localizedDescription
            isExportingHTML = false
        }
    }

    func exportSlideshow(items: [MediaLibraryItem], to fileURL: URL) async {
        let photos = items.filter { $0.kind == .photo }
        guard !photos.isEmpty else {
            error = SlideshowExportError.noPhotosProvided.localizedDescription
            return
        }
        slideshowTask?.cancel()
        isExportingSlideshow = true
        error = nil
        let duration = secondsPerPhoto

        let task = Task { [weak self] in
            do {
                let result = try await SlideshowExporter.export(
                    items: photos,
                    to: fileURL,
                    secondsPerPhoto: duration
                )
                guard !Task.isCancelled, let vm = self else { return }
                vm.lastSlideshowResult = result
                vm.isExportingSlideshow = false
            } catch is CancellationError {
                self?.isExportingSlideshow = false
            } catch {
                self?.error = error.localizedDescription
                self?.isExportingSlideshow = false
            }
        }
        slideshowTask = task
        await task.value
    }

    func cancelSlideshow() {
        slideshowTask?.cancel()
        slideshowTask = nil
        isExportingSlideshow = false
    }
}
