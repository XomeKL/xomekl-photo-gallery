import AppKit
import OptimizeGalleryCore
import SwiftUI

struct RootView: View {
    @ObservedObject var optimizerVM: GalleryOptimizerViewModel
    @ObservedObject var libraryModel: MediaLibraryModel
    @ObservedObject var galleryVM: GalleryViewModel
    @ObservedObject var duplicatesVM: DuplicatesViewModel
    @ObservedObject var trashService: TrashService
    @ObservedObject var toolsHubVM: ToolsHubViewModel
    @ObservedObject var comparisonVM: ComparisonPreviewViewModel
    @ObservedObject var faceBlurVM: FaceBlurViewModel
    @ObservedObject var exportToolsVM: ExportToolsViewModel
    @ObservedObject var themeManager: ThemeManager
    let activityCoordinator: ActivityCoordinator
    @State private var didCheckRecovery = false

    var body: some View {
        NavigationSplitView {
            List(selection: sidebarSelection) {
                Section("Обработка") {
                    sidebarRow(.processing)
                }

                Section("Библиотека") {
                    sidebarRow(.gallery, badge: libraryModel.items.isEmpty ? nil : "\(libraryModel.items.count)")
                    sidebarRow(.map)
                }

                Section("Инструменты") {
                    sidebarRow(.duplicates, badge: duplicatesVM.duplicateGroups.isEmpty ? nil : "\(duplicatesVM.duplicateGroups.count)")
                    sidebarRow(.beforeAfter)
                    sidebarRow(.faceBlur)
                    sidebarRow(.export)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 250)
        } detail: {
            detailContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(LiquidGlassBackdrop(theme: themeManager.currentTheme))
                .toolbar {
                    ToolbarItem(placement: .automatic) {
                        SettingsLink {
                            Label("Настройки", systemImage: "gearshape")
                        }
                        .help("Настройки (⌘,)")
                    }
                }
        }
        .tint(themeManager.currentTheme.accentColor)
        .environment(\.themeAccent, themeManager.currentTheme.accentColor)
        .preferredColorScheme(themeManager.currentTheme.preferredColorScheme)
        .frame(minWidth: 860, minHeight: 580)
        .popover(item: $toolsHubVM.activeHelpTopic) { topic in
            VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
                Text(topic.title)
                    .font(.headline)
                Text(topic.bodyText)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(DesignTokens.Space.md)
            .frame(width: 380)
        }
        .onAppear {
            optimizerVM.attach(activityCoordinator: activityCoordinator)
            libraryModel.attach(activityCoordinator: activityCoordinator)
            duplicatesVM.attach(activityCoordinator: activityCoordinator)
            faceBlurVM.attach(activityCoordinator: activityCoordinator)
            exportToolsVM.attach(activityCoordinator: activityCoordinator)
            if !didCheckRecovery {
                didCheckRecovery = true
                optimizerVM.checkRecoverableJournal()
            }
        }
        .alert(
            "Незавершённая обработка",
            isPresented: $optimizerVM.showRecoveryPrompt,
            presenting: optimizerVM.pendingRecoveryJournal
        ) { _ in
            Button("Продолжить") {
                optimizerVM.continuePendingJob()
            }
            Button("Начать заново", role: .destructive) {
                optimizerVM.restartPendingJob()
            }
            Button("Напомнить позже", role: .cancel) {
                optimizerVM.remindLaterPendingJob()
            }
        } message: { journal in
            Text(recoveryAlertMessage(for: journal))
        }
    }

    private func recoveryAlertMessage(for journal: JobJournal) -> String {
        let folderName = URL(fileURLWithPath: journal.inputRoot).lastPathComponent
        let totalCount = journal.entries.count
        let localDone = journal.entries.filter { $0.localStatus == .done }.count
        let uploadDone = journal.entries.filter { $0.uploadStatus == .done }.count
        var lines = [
            "Папка: \(folderName)",
            "Обработано локально: \(localDone) из \(totalCount)"
        ]
        if journal.serverRoot != nil {
            lines.append("Загружено на сервер: \(uploadDone) из \(totalCount)")
        }
        if optimizerVM.pendingRecoverySettingsChanged {
            lines.append("Внимание: текущие настройки отличаются от сохранённых в задаче.")
        }
        return lines.joined(separator: "\n")
    }

    private var sidebarSelection: Binding<AppSection?> {
        Binding(
            get: { libraryModel.selectedSection },
            set: { newValue in
                guard let newValue else { return }
                libraryModel.selectedSection = newValue
                if newValue == .gallery {
                    galleryVM.viewMode = .grid
                } else if newValue == .map {
                    galleryVM.viewMode = .map
                }
            }
        )
    }

    private func sidebarRow(_ section: AppSection, badge: String? = nil) -> some View {
        HStack {
            Label(section.title, systemImage: section.systemImage)
            if let badge {
                Spacer()
                Text(badge)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(DesignTokens.softAccentFill, in: Capsule())
            }
        }
        .tag(section)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch libraryModel.selectedSection {
        case .processing:
            ContentView(vm: optimizerVM)

        case .gallery, .map:
            GalleryView(
                libraryModel: libraryModel,
                galleryVM: galleryVM,
                duplicatesVM: duplicatesVM,
                processingInputFolder: optimizerVM.inputFolder,
                onSendToProcessing: { selectedItems in
                    optimizerVM.setSelectedLibraryItems(selectedItems, rootFolder: libraryModel.inputRoot)
                    libraryModel.selectedSection = .processing
                },
                onOpenBeforeAfter: { photoURL in
                    comparisonVM.loadImage(at: photoURL)
                    libraryModel.selectedSection = .beforeAfter
                }
            )

        case .duplicates:
            toolContainer(
                title: "Дубликаты",
                subtitle: "Поиск точных и визуальных дубликатов, безопасное удаление в корзину",
                systemImage: "square.on.square.dashed"
            ) {
                DuplicatesView(
                    libraryModel: libraryModel,
                    vm: duplicatesVM,
                    trashService: trashService
                )
            }

        case .beforeAfter:
            toolContainer(
                title: "До / после",
                subtitle: "Визуальное сравнение качества сжатия в памяти без записи на диск",
                systemImage: "rectangle.split.2x1"
            ) {
                ComparisonPreviewView(
                    vm: comparisonVM,
                    libraryModel: libraryModel,
                    onOpenHelp: { toolsHubVM.activeHelpTopic = $0 }
                )
            }

        case .faceBlur:
            toolContainer(
                title: "Размытие лиц",
                subtitle: "Локальное распознавание лиц и сохранение копии с суффиксом _blurred",
                systemImage: "eye.slash"
            ) {
                FaceBlurView(
                    vm: faceBlurVM,
                    libraryModel: libraryModel,
                    onOpenHelp: { toolsHubVM.activeHelpTopic = $0 }
                )
            }

        case .export:
            toolContainer(
                title: "Экспорт",
                subtitle: "Автономная HTML-галерея и слайдшоу MP4",
                systemImage: "square.and.arrow.up"
            ) {
                ExportToolsView(
                    vm: exportToolsVM,
                    libraryModel: libraryModel,
                    onOpenHelp: { toolsHubVM.activeHelpTopic = $0 }
                )
            }
        }
    }

    private func toolContainer<Content: View>(
        title: String,
        subtitle: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
            HStack(spacing: DesignTokens.Space.sm) {
                Image(systemName: systemImage)
                    .font(.system(size: 24))
                    .foregroundStyle(DesignTokens.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.title2.bold())
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            content()
        }
        .padding(DesignTokens.Space.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

#Preview {
    RootView(
        optimizerVM: GalleryOptimizerViewModel(),
        libraryModel: MediaLibraryModel(),
        galleryVM: GalleryViewModel(),
        duplicatesVM: DuplicatesViewModel(),
        trashService: TrashService(),
        toolsHubVM: ToolsHubViewModel(),
        comparisonVM: ComparisonPreviewViewModel(),
        faceBlurVM: FaceBlurViewModel(),
        exportToolsVM: ExportToolsViewModel(),
        themeManager: ThemeManager(),
        activityCoordinator: ActivityCoordinator()
    )
    .frame(width: 960, height: 680)
}
