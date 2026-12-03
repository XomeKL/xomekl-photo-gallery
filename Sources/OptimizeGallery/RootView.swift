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

    var body: some View {
        TabView(selection: $libraryModel.selectedTab) {
            ProcessingTab(vm: optimizerVM)
                .tabItem {
                    Label("Обработка", systemImage: "slider.horizontal.3")
                }
                .tag(AppTab.processing)

            GalleryView(
                libraryModel: libraryModel,
                galleryVM: galleryVM,
                duplicatesVM: duplicatesVM,
                processingInputFolder: optimizerVM.inputFolder,
                onSendToProcessing: { selectedItems in
                    optimizerVM.setSelectedLibraryItems(selectedItems, rootFolder: libraryModel.inputRoot)
                    libraryModel.selectedTab = .processing
                }
            )
            .tabItem {
                Label("Галерея", systemImage: "photo.on.rectangle.angled")
            }
            .tag(AppTab.gallery)

            ToolsTab(
                libraryModel: libraryModel,
                duplicatesVM: duplicatesVM,
                trashService: trashService,
                toolsHubVM: toolsHubVM,
                comparisonVM: comparisonVM,
                faceBlurVM: faceBlurVM,
                exportToolsVM: exportToolsVM
            )
            .tabItem {
                Label("Инструменты", systemImage: "wrench.and.screwdriver")
            }
            .tag(AppTab.tools)
        }
        .frame(minWidth: 760, minHeight: 560)
    }
}

struct ProcessingTab: View {
    @ObservedObject var vm: GalleryOptimizerViewModel

    var body: some View {
        ContentView(vm: vm)
    }
}

struct ToolsTab: View {
    @ObservedObject var libraryModel: MediaLibraryModel
    @ObservedObject var duplicatesVM: DuplicatesViewModel
    @ObservedObject var trashService: TrashService
    @ObservedObject var toolsHubVM: ToolsHubViewModel
    @ObservedObject var comparisonVM: ComparisonPreviewViewModel
    @ObservedObject var faceBlurVM: FaceBlurViewModel
    @ObservedObject var exportToolsVM: ExportToolsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "wrench.and.screwdriver")
                    .font(.system(size: 26))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Инструменты")
                        .font(.title2.bold())
                    Text("Дедупликация, визуальное сравнение, приватность и экспорт")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                Picker("Инструмент", selection: $toolsHubVM.selectedTool) {
                    ForEach(ToolSection.allCases) { section in
                        Text(section.rawValue).tag(section)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 360, idealWidth: 420)
            }

            switch toolsHubVM.selectedTool {
            case .duplicates:
                DuplicatesView(
                    libraryModel: libraryModel,
                    vm: duplicatesVM,
                    trashService: trashService
                )
            case .beforeAfter:
                ComparisonPreviewView(
                    vm: comparisonVM,
                    libraryModel: libraryModel,
                    onOpenHelp: { toolsHubVM.activeHelpTopic = $0 }
                )
            case .faceBlur:
                FaceBlurView(
                    vm: faceBlurVM,
                    libraryModel: libraryModel,
                    onOpenHelp: { toolsHubVM.activeHelpTopic = $0 }
                )
            case .export:
                ExportToolsView(
                    vm: exportToolsVM,
                    libraryModel: libraryModel,
                    onOpenHelp: { toolsHubVM.activeHelpTopic = $0 }
                )
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(NSColor.windowBackgroundColor))
        .popover(item: $toolsHubVM.activeHelpTopic) { topic in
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
}
