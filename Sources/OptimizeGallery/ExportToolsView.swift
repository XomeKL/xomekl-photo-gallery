import AppKit
import OptimizeGalleryCore
import SwiftUI
import UniformTypeIdentifiers

struct ExportToolsView: View {
    @ObservedObject var vm: ExportToolsViewModel
    @ObservedObject var libraryModel: MediaLibraryModel
    let onOpenHelp: (HelpTopic) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if libraryModel.items.isEmpty {
                HStack(spacing: DesignTokens.Space.sm) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                    Text("Сначала проиндексируйте папку во вкладке «Галерея».")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        onOpenHelp(.exportTools)
                    } label: {
                        Image(systemName: "questionmark.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Справка по экспорту")
                }
                .padding(DesignTokens.Space.sm)
                .background(DesignTokens.subtleSurface, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
            } else {
                htmlCard
                slideshowCard
            }

            if let error = vm.error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Spacer()
        }
    }

    private var htmlCard: some View {
        CleanSection(title: "HTML-галерея", systemImage: "globe", onHelp: { onOpenHelp(.exportTools) }) {
            VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
                Text("Создаёт автономный index.html и папку thumbs/ для \(libraryModel.items.count) файлов (без интернета).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                HStack(spacing: DesignTokens.Space.sm) {
                    Button(vm.isExportingHTML ? "Экспорт…" : "Экспортировать HTML-галерею…") {
                        chooseHTMLDirectory()
                    }
                    .liquidGlassButtonStyle(prominent: true)
                    .disabled(vm.isExportingHTML)

                    if let result = vm.lastHTMLResult {
                        Button("Открыть index.html") {
                            NSWorkspace.shared.open(result.indexURL)
                        }
                        Button("Показать в Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([result.indexURL])
                        }
                    }
                }
            }
        }
    }

    private var slideshowCard: some View {
        let photoCount = libraryModel.items.filter { $0.kind == .photo }.count

        return CleanSection(title: "Слайдшоу (MP4)", systemImage: "film.stack", showDivider: false) {
            VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
                Text("Собирает видео из \(photoCount) фото с плавным переходом (xfade).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                HStack(spacing: DesignTokens.Space.sm) {
                    Text("Длительность фото: \(String(format: "%.1f", vm.secondsPerPhoto)) с")
                        .monospacedDigit()
                        .frame(width: 190, alignment: .leading)
                    Slider(value: $vm.secondsPerPhoto, in: 2.0...6.0, step: 0.5)
                        .disabled(vm.isExportingSlideshow)
                }

                HStack(spacing: DesignTokens.Space.sm) {
                    if vm.isExportingSlideshow {
                        Button("Отмена") {
                            vm.cancelSlideshow()
                        }
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button("Создать слайдшоу…") {
                            chooseSlideshowOutput()
                        }
                        .liquidGlassButtonStyle(prominent: true)
                        .disabled(photoCount == 0)
                    }

                    if let result = vm.lastSlideshowResult {
                        Button("Открыть видео") {
                            NSWorkspace.shared.open(result.outputURL)
                        }
                        Button("Показать в Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([result.outputURL])
                        }
                    }
                }
            }
        }
    }

    private func chooseHTMLDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Экспортировать"
        if panel.runModal() == .OK, let url = panel.url {
            Task { await vm.exportHTML(items: libraryModel.items, to: url) }
        }
    }

    private func chooseSlideshowOutput() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = "slideshow.mp4"
        panel.prompt = "Сохранить"
        if panel.runModal() == .OK, let url = panel.url {
            Task { await vm.exportSlideshow(items: libraryModel.items, to: url) }
        }
    }
}

#Preview {
    ExportToolsView(
        vm: ExportToolsViewModel(),
        libraryModel: MediaLibraryModel(),
        onOpenHelp: { _ in }
    )
    .padding()
    .frame(width: 760, height: 480)
}
