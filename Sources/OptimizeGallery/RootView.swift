import AppKit
import OptimizeGalleryCore
import SwiftUI

struct RootView: View {
    @ObservedObject var optimizerVM: GalleryOptimizerViewModel
    @ObservedObject var libraryModel: MediaLibraryModel
    @ObservedObject var galleryVM: GalleryViewModel
    @ObservedObject var duplicatesVM: DuplicatesViewModel
    @ObservedObject var trashService: TrashService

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
                trashService: trashService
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

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "wrench.and.screwdriver")
                    .font(.system(size: 26))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Инструменты: Дубликаты")
                        .font(.title2.bold())
                    Text("Поиск точных и визуальных дубликатов, безопасное удаление в корзину")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            DuplicatesView(
                libraryModel: libraryModel,
                vm: duplicatesVM,
                trashService: trashService
            )
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(NSColor.windowBackgroundColor))
    }
}
