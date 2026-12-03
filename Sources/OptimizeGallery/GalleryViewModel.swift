import AppKit
import Foundation
import MapKit
import OptimizeGalleryCore
import SwiftUI

enum GalleryDisplayMode: String, CaseIterable, Identifiable {
    case grid = "Сетка"
    case map = "Карта"

    var id: String { rawValue }
}

@MainActor
final class GalleryViewModel: ObservableObject {
    @Published var viewMode: GalleryDisplayMode = .grid
    @Published var kindFilter: MediaKind? = nil
    @Published var categoryFilter: MediaCategory? = nil
    @Published var onlyWithGPS: Bool = false
    @Published var onlyWithDuplicates: Bool = false
    @Published var useDateRange: Bool = false
    @Published var dateFrom: Date = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date()
    @Published var dateTo: Date = Date()
    @Published var searchText: String = ""

    @Published var selectedIDs: Set<String> = []
    @Published var selectedCluster: GeoCluster?
    @Published var inspectedItem: MediaLibraryItem?
    @Published var activeHelpTopic: HelpTopic?
    @Published var mapPosition: MapCameraPosition = .automatic
    @Published private(set) var thumbnails: [String: NSImage] = [:]

    private let thumbnailCache = ThumbnailCache()
    private var loadingIDs = Set<String>()
    private var thumbnailBuffer: [String: NSImage] = [:]
    private var thumbnailFlushTask: Task<Void, Never>?

    var currentFilter: LibraryFilter {
        LibraryFilter(
            kind: kindFilter,
            dateFrom: useDateRange ? dateFrom : nil,
            dateTo: useDateRange ? dateTo : nil,
            onlyWithGPS: onlyWithGPS,
            onlyWithDuplicates: onlyWithDuplicates,
            category: categoryFilter,
            searchText: searchText
        )
    }

    func filteredItems(
        from items: [MediaLibraryItem],
        duplicateItemIDs: Set<String>
    ) -> [MediaLibraryItem] {
        MediaLibraryIndexer.filter(items, with: currentFilter, duplicateItemIDs: duplicateItemIDs)
    }

    func geoClusters(from items: [MediaLibraryItem]) -> [GeoCluster] {
        MediaLibraryIndexer.clusterByLocation(items)
    }

    func toggleSelection(for id: String) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    func selectAll(_ items: [MediaLibraryItem]) {
        selectedIDs = Set(items.map(\.id))
    }

    func deselectAll() {
        selectedIDs.removeAll()
    }

    func resetFilters() {
        kindFilter = nil
        categoryFilter = nil
        onlyWithGPS = false
        onlyWithDuplicates = false
        useDateRange = false
        searchText = ""
    }

    func loadThumbnailIfNeeded(for item: MediaLibraryItem) {
        guard thumbnails[item.id] == nil, thumbnailBuffer[item.id] == nil, !loadingIDs.contains(item.id) else { return }
        loadingIDs.insert(item.id)

        let cache = thumbnailCache
        Task.detached(priority: .utility) {
            let url = await cache.thumbnail(for: item)
            let cg = url.flatMap { ComparisonPreview.loadDisplayCGImage(at: $0, maxDimension: ThumbnailCache.maxPixelSize) }
            await MainActor.run { [weak self] in
                guard let vm = self else { return }
                vm.loadingIDs.remove(item.id)
                if let cg {
                    vm.stageThumbnail(
                        NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)),
                        for: item.id
                    )
                }
            }
        }
    }

    /// Publishes thumbnails in small batches. One `@Published` write per decoded
    /// thumbnail would invalidate every grid tile (each scroll-in triggered a full
    /// grid body re-evaluation), which shows up as stuttering while scrolling.
    private func stageThumbnail(_ image: NSImage, for id: String) {
        thumbnailBuffer[id] = image
        guard thumbnailFlushTask == nil else { return }
        thumbnailFlushTask = Task { @MainActor [weak self] in
            let finished = (try? await Task.sleep(nanoseconds: 100_000_000)) != nil
            guard let self else { return }
            self.thumbnailFlushTask = nil
            guard finished, !self.thumbnailBuffer.isEmpty else { return }
            let batch = self.thumbnailBuffer
            self.thumbnailBuffer.removeAll(keepingCapacity: true)
            var merged = self.thumbnails
            merged.merge(batch) { _, new in new }
            self.thumbnails = merged
        }
    }

    func pruneSelection(validIDs: Set<String>) {
        selectedIDs = selectedIDs.intersection(validIDs)
    }
}
