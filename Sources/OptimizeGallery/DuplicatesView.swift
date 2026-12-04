import AppKit
import OptimizeGalleryCore
import SwiftUI

struct DuplicatesView: View {
    @ObservedObject var libraryModel: MediaLibraryModel
    @ObservedObject var vm: DuplicatesViewModel
    @ObservedObject var trashService: TrashService

    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.allowedUnits = [.useKB, .useMB, .useGB]
        f.countStyle = .file
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            toolbarSection
            statusBannerSection
            resultsSection
        }
        .alert("Переместить дубликаты в корзину?", isPresented: $vm.showTrashConfirmation) {
            Button("Отмена", role: .cancel) {}
            Button("В корзину (\(vm.urlsToTrash.count))", role: .destructive) {
                Task {
                    await vm.trashSelectedDuplicates(using: trashService, libraryModel: libraryModel)
                }
            }
        } message: {
            let formattedSize = Self.byteFormatter.string(fromByteCount: vm.bytesToFree)
            Text("Будет перемещено в системную корзину: \(vm.urlsToTrash.count) ф. (\(formattedSize)). Вы сможете вернуть их кнопкой «Вернуть (⌘Z)» до закрытия программы.")
        }
        .popover(item: $vm.activeHelpTopic) { topic in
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
    }

    private var toolbarSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                HStack(spacing: 10) {
                    if vm.isScanning {
                        Button("Отмена") {
                            vm.cancelScan()
                        }
                    } else {
                        Button("Найти дубликаты") {
                            Task { await vm.scan(using: libraryModel) }
                        }
                        .liquidGlassButtonStyle(prominent: true)
                        .disabled(libraryModel.items.count < 2 || libraryModel.isIndexing)
                    }

                    Button("Выбрать лучшие") {
                        vm.selectBestInAllGroups()
                    }
                    .disabled(vm.duplicateGroups.isEmpty || vm.isScanning)

                    Button("В корзину (\(vm.urlsToTrash.count))") {
                        vm.showTrashConfirmation = true
                    }
                    .disabled(vm.urlsToTrash.isEmpty || vm.isScanning)

                    Button("Вернуть (⌘Z)") {
                        Task { await vm.undoLastTrash(using: trashService, libraryModel: libraryModel) }
                    }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!trashService.canUndo || vm.isScanning)

                    Spacer()

                    Button {
                        vm.activeHelpTopic = .duplicates
                    } label: {
                        Image(systemName: "questionmark.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Справка по поиску дубликатов")
                    .accessibilityLabel("Справка по поиску дубликатов")
                }

                if vm.isScanning, let progress = vm.progress {
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(
                            value: Double(progress.processed),
                            total: Double(max(progress.total, 1))
                        )
                        Text("\(progress.stage) \(progress.processed)/\(progress.total)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(DesignTokens.Space.sm)
            .background(DesignTokens.subtleSurface, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
    }

    @ViewBuilder
    private var statusBannerSection: some View {
        if let error = vm.error {
            Text(error)
                .font(.caption)
                .foregroundStyle(.red)
        } else if let status = vm.statusMessage {
            let freeText = vm.urlsToTrash.isEmpty
                ? ""
                : " • к освобождению: \(Self.byteFormatter.string(fromByteCount: vm.bytesToFree))"
            Text("\(status)\(freeText)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var resultsSection: some View {
        if libraryModel.items.isEmpty {
            emptyStateView(
                icon: "folder.badge.questionmark",
                title: "Библиотека не проиндексирована",
                subtitle: "Перейдите во вкладку «Галерея» и выберите папку для индексации."
            )
        } else if !vm.hasResults && !vm.isScanning {
            emptyStateView(
                icon: "square.on.square.dashed",
                title: "Поиск дубликатов",
                subtitle: "Нажмите «Найти дубликаты», чтобы проверить \(libraryModel.items.count) файлов по SHA-256 и перцептивному хешу."
            )
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if !vm.duplicateGroups.isEmpty {
                        Text("Дубликаты (\(vm.duplicateGroups.count))")
                            .font(.headline)

                        ForEach(vm.duplicateGroups) { group in
                            DuplicateGroupCard(
                                group: group,
                                selectedKeepID: vm.keepSelection[group.id] ?? group.recommendedKeepID,
                                thumbnails: vm.thumbnails,
                                onSelectKeep: { itemID in
                                    vm.selectKeep(itemID: itemID, in: group.id)
                                },
                                onAppearItem: { item in
                                    vm.loadThumbnailIfNeeded(for: item)
                                }
                            )
                        }
                    }

                    if !vm.similarGroups.isEmpty {
                        Text("Похожие кадры (\(vm.similarGroups.count)) — только просмотр")
                            .font(.headline)
                            .padding(.top, 6)

                        ForEach(vm.similarGroups) { group in
                            DuplicateGroupCard(
                                group: group,
                                selectedKeepID: nil,
                                thumbnails: vm.thumbnails,
                                onSelectKeep: nil,
                                onAppearItem: { item in
                                    vm.loadThumbnailIfNeeded(for: item)
                                }
                            )
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func emptyStateView(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 34))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DuplicateGroupCard: View {
    let group: DuplicateGroup
    let selectedKeepID: String?
    let thumbnails: [String: NSImage]
    let onSelectKeep: ((String) -> Void)?
    let onAppearItem: (MediaLibraryItem) -> Void

    private static let columns = [
        GridItem(.adaptive(minimum: 180, maximum: 240), spacing: 10)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
            HStack {
                Text(groupTitle)
                    .font(.subheadline.bold())
                Spacer()
                Text("\(group.items.count) ф.")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: Self.columns, spacing: DesignTokens.Space.sm) {
                ForEach(group.items) { item in
                    DuplicateItemCard(
                        item: item,
                        thumbnail: thumbnails[item.id],
                        isRecommended: item.id == group.recommendedKeepID,
                        isKept: selectedKeepID == item.id,
                        selectable: onSelectKeep != nil,
                        onSelect: { onSelectKeep?(item.id) }
                    )
                    .onAppear {
                        onAppearItem(item)
                    }
                }
            }

            Divider()
                .padding(.top, DesignTokens.Space.xs)
        }
    }

    private var groupTitle: String {
        if group.isSimilarOnly {
            return "Похожая серия"
        }
        switch group.matchKind {
        case .exactSHA256:
            return "Точные дубликаты (SHA-256)"
        case .perceptualHash:
            return "Визуальные дубликаты (pHash)"
        case .semanticFeaturePrint:
            return "Похожая сцена (AI)"
        }
    }
}

private struct DuplicateItemCard: View {
    let item: MediaLibraryItem
    let thumbnail: NSImage?
    let isRecommended: Bool
    let isKept: Bool
    let selectable: Bool
    let onSelect: () -> Void

    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.allowedUnits = [.useKB, .useMB, .useGB]
        f.countStyle = .file
        return f
    }()

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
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
                .frame(height: 120)
                .frame(maxWidth: .infinity)
                .clipped()
                .cornerRadius(DesignTokens.Radius.sm)
                .saturation((!selectable || isKept) ? 1.0 : 0.25)
                .opacity((!selectable || isKept) ? 1.0 : 0.7)

                if isRecommended {
                    Text("Лучшее")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(6)
                }
            }

            Text(item.url.lastPathComponent)
                .font(.caption.bold())
                .lineLimit(1)
                .truncationMode(.middle)

            VStack(alignment: .leading, spacing: 1) {
                Text(Self.byteFormatter.string(fromByteCount: item.fileSize))
                if let size = item.pixelSize {
                    Text("\(size.width)×\(size.height)")
                }
                Text(Self.dateFormatter.string(from: item.captureDate))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)

            HStack {
                if selectable {
                    Button {
                        onSelect()
                    } label: {
                        Label(
                            isKept ? "Оставить" : "В корзину",
                            systemImage: isKept ? "checkmark.circle.fill" : "circle"
                        )
                        .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(isKept ? DesignTokens.accent : Color.secondary)
                }

                Spacer()

                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.borderless)
                .help("Показать в Finder")
                .accessibilityLabel("Показать \(item.url.lastPathComponent) в Finder")
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                .stroke(
                    isKept ? DesignTokens.accent : DesignTokens.hairline,
                    lineWidth: isKept ? 2 : 1
                )
        )
    }
}

#Preview {
    DuplicatesView(
        libraryModel: MediaLibraryModel(),
        vm: DuplicatesViewModel(),
        trashService: TrashService()
    )
    .padding()
    .frame(width: 760, height: 540)
}
