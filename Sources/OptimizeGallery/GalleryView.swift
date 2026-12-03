import AppKit
import MapKit
import OptimizeGalleryCore
import SwiftUI

struct GalleryView: View {
    @ObservedObject var libraryModel: MediaLibraryModel
    @ObservedObject var galleryVM: GalleryViewModel
    @ObservedObject var duplicatesVM: DuplicatesViewModel
    let processingInputFolder: URL?
    let onSendToProcessing: ([MediaLibraryItem]) -> Void
    let onOpenBeforeAfter: (URL) -> Void

    private static let gridColumns = [
        GridItem(.adaptive(minimum: 140, maximum: 190), spacing: 10)
    ]

    private var duplicateItemIDs: Set<String> {
        Set(duplicatesVM.duplicateGroups.flatMap { $0.items.map(\.id) })
    }

    private var filteredItems: [MediaLibraryItem] {
        galleryVM.filteredItems(from: libraryModel.items, duplicateItemIDs: duplicateItemIDs)
    }

    var body: some View {
        let currentFiltered = filteredItems
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            headerSection
            sourceControlsSection(filteredCount: currentFiltered.count)
            if !libraryModel.items.isEmpty {
                filterBarSection
                selectionBarSection(filtered: currentFiltered)
            }
            contentSection(filtered: currentFiltered)
        }
        .padding(DesignTokens.Space.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DesignTokens.windowBackground)
        .onChange(of: libraryModel.items.count) { _, _ in
            galleryVM.pruneSelection(validIDs: Set(libraryModel.items.map(\.id)))
        }
        .popover(item: $galleryVM.activeHelpTopic) { topic in
            VStack(alignment: .leading, spacing: 8) {
                Text(topic.title)
                    .font(.headline)
                Text(topic.bodyText)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(width: 380)
        }
        .sheet(item: $galleryVM.selectedCluster) { cluster in
            ClusterPreviewSheet(
                cluster: cluster,
                thumbnails: galleryVM.thumbnails,
                onAppearItem: { galleryVM.loadThumbnailIfNeeded(for: $0) }
            )
        }
    }

    private var headerSection: some View {
        HStack(spacing: DesignTokens.Space.sm) {
            Image(systemName: galleryVM.viewMode == .map ? "map" : "photo.on.rectangle.angled")
                .font(.system(size: 24))
                .foregroundStyle(DesignTokens.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(galleryVM.viewMode == .map ? "Карта съёмки" : "Галерея")
                    .font(.title2.bold())
                Text("Фильтры, AI-категории, карта съёмки и отбор в обработку")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()

            Button {
                galleryVM.activeHelpTopic = .gallery
            } label: {
                Image(systemName: "questionmark.circle")
            }
            .buttonStyle(.borderless)
            .help("Справка по галерее и карте")
            .accessibilityLabel("Справка по галерее и карте")
        }
    }

    private func sourceControlsSection(filteredCount: Int) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                HStack(spacing: 10) {
                    Text("Папка:")
                        .foregroundStyle(.secondary)
                    Text(libraryModel.inputRoot?.path ?? "Не выбрана")
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let processingInputFolder,
                       processingInputFolder != libraryModel.inputRoot {
                        Button("Из «Обработки»") {
                            Task { await libraryModel.index(root: processingInputFolder) }
                        }
                        .disabled(libraryModel.isIndexing)
                    }

                    Button("Выбрать…") {
                        chooseFolder()
                    }
                    .disabled(libraryModel.isIndexing)

                    if libraryModel.isIndexing {
                        Button("Отмена") {
                            libraryModel.cancelIndexing()
                        }
                    } else {
                        Button("Обновить") {
                            Task { await libraryModel.refresh() }
                        }
                        .disabled(libraryModel.inputRoot == nil)

                        Button("AI-анализ") {
                            Task { await libraryModel.analyzeWithAI() }
                        }
                        .disabled(libraryModel.items.isEmpty || libraryModel.isAnalyzingAI)
                    }
                }

                if libraryModel.isIndexing, let progress = libraryModel.progress {
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: Double(progress.processed), total: Double(max(progress.total, 1)))
                        Text("Индексация \(progress.processed)/\(progress.total): \(progress.currentFileName)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if libraryModel.isAnalyzingAI, let aiProgress = libraryModel.aiProgress {
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: Double(aiProgress.processed), total: Double(max(aiProgress.total, 1)))
                        Text("AI-анализ \(aiProgress.processed)/\(aiProgress.total): \(aiProgress.currentFileName)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if !libraryModel.items.isEmpty {
                    let photoCount = libraryModel.items.filter { $0.kind == .photo }.count
                    let videoCount = libraryModel.items.count - photoCount
                    let gpsCount = libraryModel.items.filter { MediaLibraryIndexer.hasReliableGPS($0) }.count
                    Text("Всего: \(libraryModel.items.count) (фото: \(photoCount), видео: \(videoCount), GPS: \(gpsCount)) • показано: \(filteredCount)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let error = libraryModel.error {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .padding(DesignTokens.Space.sm)
            .background(DesignTokens.subtleSurface, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
    }

    private var filterBarSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                HStack(spacing: 10) {
                    TextField("Поиск по имени или AI-метке…", text: $galleryVM.searchText)
                        .textFieldStyle(.roundedBorder)

                    Picker("Тип", selection: $galleryVM.kindFilter) {
                        Text("Все типы").tag(MediaKind?.none)
                        Text("Фото").tag(MediaKind?.some(.photo))
                        Text("Видео").tag(MediaKind?.some(.video))
                    }
                    .frame(width: 130)

                    Picker("Категория", selection: $galleryVM.categoryFilter) {
                        Text("Все категории").tag(MediaCategory?.none)
                        ForEach(MediaCategory.allCases) { category in
                            Text(category.rawValue).tag(MediaCategory?.some(category))
                        }
                    }
                    .frame(width: 190)
                }

                HStack(spacing: 14) {
                    Toggle("Есть GPS", isOn: $galleryVM.onlyWithGPS)
                    Toggle("Есть дубли", isOn: $galleryVM.onlyWithDuplicates)
                        .disabled(duplicateItemIDs.isEmpty)
                    Toggle("Период дат", isOn: $galleryVM.useDateRange)

                    if galleryVM.useDateRange {
                        DatePicker("С", selection: $galleryVM.dateFrom, displayedComponents: .date)
                            .labelsHidden()
                        Text("—")
                            .foregroundStyle(.secondary)
                        DatePicker("По", selection: $galleryVM.dateTo, displayedComponents: .date)
                            .labelsHidden()
                    }

                    Spacer()

                    Button("Сбросить") {
                        galleryVM.resetFilters()
                    }
                    .buttonStyle(.borderless)
                }
                .font(.caption)
            }
            .padding(.bottom, DesignTokens.Space.xs)
    }

    private func selectionBarSection(filtered: [MediaLibraryItem]) -> some View {
        HStack(spacing: 10) {
            Button("Выбрать все (\(filtered.count))") {
                galleryVM.selectAll(filtered)
            }
            .disabled(filtered.isEmpty)

            Button("Снять") {
                galleryVM.deselectAll()
            }
            .disabled(galleryVM.selectedIDs.isEmpty)

            Spacer()

            let selectedCount = galleryVM.selectedIDs.count
            Button("Отправить в обработку (\(selectedCount))") {
                let selectedItems = libraryModel.items.filter { galleryVM.selectedIDs.contains($0.id) }
                onSendToProcessing(selectedItems)
            }
            .buttonStyle(.borderedProminent)
            .disabled(selectedCount == 0)
        }
    }

    @ViewBuilder
    private func contentSection(filtered: [MediaLibraryItem]) -> some View {
        if libraryModel.items.isEmpty && !libraryModel.isIndexing {
            VStack(spacing: 8) {
                Spacer()
                Image(systemName: "folder.badge.questionmark")
                    .font(.system(size: 36))
                    .foregroundStyle(.secondary)
                Text("Выберите папку для построения индекса")
                    .font(.headline)
                Text("После индексации станут доступны сетка миниатюр, фильтры и карта.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            switch galleryVM.viewMode {
            case .grid:
                gridView(filtered: filtered)
            case .map:
                mapView(filtered: filtered)
            }
        }
    }

    private func gridView(filtered: [MediaLibraryItem]) -> some View {
        ScrollView {
            LazyVGrid(columns: Self.gridColumns, spacing: 10) {
                ForEach(filtered) { item in
                    GalleryTileHostView(
                        item: item,
                        galleryVM: galleryVM,
                        onOpenBeforeAfter: onOpenBeforeAfter
                    )
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func mapView(filtered: [MediaLibraryItem]) -> some View {
        let clusters = galleryVM.geoClusters(from: filtered)
        return ZStack(alignment: .topLeading) {
            if clusters.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "map")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary)
                    Text("Нет снимков с надёжными GPS-координатами")
                        .font(.headline)
                    Text("Точки с погрешностью ≥ 100 м скрываются автоматически.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Map(position: $galleryVM.mapPosition) {
                    ForEach(clusters) { cluster in
                        Annotation(
                            "\(cluster.items.count)",
                            coordinate: CLLocationCoordinate2D(
                                latitude: cluster.centroid.lat,
                                longitude: cluster.centroid.lon
                            )
                        ) {
                            Button {
                                galleryVM.selectedCluster = cluster
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(DesignTokens.accent)
                                        .frame(width: 30, height: 30)
                                    Text("\(cluster.items.count)")
                                        .font(.caption.bold())
                                        .foregroundStyle(.white)
                                }
                                .shadow(radius: 2)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Выбрать"
        if panel.runModal() == .OK, let url = panel.url {
            Task { await libraryModel.index(root: url) }
        }
    }
}

/// Subscribes to the gallery view model for a single tile. Keeping the
/// `@ObservedObject` boundary here means a new thumbnail or a selection toggle
/// only re-renders the affected tile(s) instead of invalidating every tile in
/// the lazy grid.
private struct GalleryTileHostView: View {
    let item: MediaLibraryItem
    @ObservedObject var galleryVM: GalleryViewModel
    let onOpenBeforeAfter: (URL) -> Void

    var body: some View {
        GalleryTileView(
            item: item,
            thumbnail: galleryVM.thumbnails[item.id],
            isSelected: galleryVM.selectedIDs.contains(item.id),
            onToggleSelect: {
                galleryVM.toggleSelection(for: item.id)
            },
            onOpenBeforeAfter: item.kind == .photo ? {
                onOpenBeforeAfter(item.url)
            } : nil
        )
        .onAppear {
            galleryVM.loadThumbnailIfNeeded(for: item)
        }
    }
}

private struct GalleryTileView: View {
    let item: MediaLibraryItem
    let thumbnail: NSImage?
    let isSelected: Bool
    let onToggleSelect: () -> Void
    let onOpenBeforeAfter: (() -> Void)?

    @State private var isHovered = false

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .none
        return f
    }()

    var body: some View {
        Button {
            onToggleSelect()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                ZStack(alignment: .topLeading) {
                    Group {
                        if let thumbnail {
                            Image(nsImage: thumbnail)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Rectangle()
                                .fill(Color.secondary.opacity(0.12))
                                .overlay {
                                    Image(systemName: item.kind == .photo ? "photo" : "film")
                                        .foregroundStyle(.secondary)
                                }
                        }
                    }
                    .frame(height: 115)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .cornerRadius(DesignTokens.Radius.sm)

                    HStack {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isSelected ? DesignTokens.accent : Color.white)
                            .shadow(radius: 2)

                        Spacer()

                        if isHovered, let onOpenBeforeAfter {
                            Button(action: onOpenBeforeAfter) {
                                Image(systemName: "rectangle.split.2x1")
                                    .font(.caption.bold())
                                    .foregroundStyle(.white)
                                    .padding(5)
                                    .background(.black.opacity(0.65), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .help("Сравнить «До / после»")
                            .accessibilityLabel("Сравнить до и после для \(item.url.lastPathComponent)")
                        }
                    }
                    .padding(6)
                }

                Text(item.url.lastPathComponent)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.primary)

                HStack(spacing: 4) {
                    Text(Self.dateFormatter.string(from: item.captureDate))
                    if MediaLibraryIndexer.hasReliableGPS(item) {
                        Image(systemName: "location.fill")
                            .foregroundStyle(DesignTokens.accent)
                    }
                    Spacer()
                    if let duration = item.duration {
                        Text(Self.formatDuration(duration))
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                    .fill(isSelected ? DesignTokens.softAccentFill : DesignTokens.subtleSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                    .stroke(
                        isSelected ? DesignTokens.accent : DesignTokens.hairline,
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .accessibilityLabel(item.url.lastPathComponent)
        .accessibilityValue(isSelected ? "Выбран" : "Не выбран")
    }

    private static func formatDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private struct ClusterPreviewSheet: View {
    let cluster: GeoCluster
    let thumbnails: [String: NSImage]
    let onAppearItem: (MediaLibraryItem) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Снимки в точке (\(cluster.items.count))")
                    .font(.headline)
                Spacer()
                Button("Закрыть") {
                    dismiss()
                }
            }

            List(cluster.items) { item in
                HStack(spacing: 10) {
                    if let img = thumbnails[item.id] {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 56, height: 42)
                            .clipped()
                            .cornerRadius(4)
                    } else {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.secondary.opacity(0.15))
                            .frame(width: 56, height: 42)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.url.lastPathComponent)
                            .lineLimit(1)
                        if let gps = item.gps {
                            Text(String(format: "%.4f, %.4f", gps.lat, gps.lon))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    Button("Открыть") {
                        NSWorkspace.shared.open(item.url)
                    }
                    Button("Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([item.url])
                    }
                }
                .onAppear {
                    onAppearItem(item)
                }
            }
            .listStyle(.inset)
        }
        .padding(16)
        .frame(width: 480, height: 380)
    }
}

#Preview {
    GalleryView(
        libraryModel: MediaLibraryModel(),
        galleryVM: GalleryViewModel(),
        duplicatesVM: DuplicatesViewModel(),
        processingInputFolder: nil,
        onSendToProcessing: { _ in },
        onOpenBeforeAfter: { _ in }
    )
    .frame(width: 780, height: 580)
}
