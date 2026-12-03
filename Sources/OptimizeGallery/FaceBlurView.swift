import AppKit
import OptimizeGalleryCore
import SwiftUI

struct FaceBlurView: View {
    @ObservedObject var vm: FaceBlurViewModel
    @ObservedObject var libraryModel: MediaLibraryModel
    let onOpenHelp: (HelpTopic) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Button("Выбрать фото…") {
                            choosePhoto()
                        }
                        .disabled(vm.isProcessing)

                        if let firstPhoto = libraryModel.items.first(where: { $0.kind == .photo }),
                           vm.sourceURL == nil {
                            Button("Взять из «Галереи»") {
                                vm.selectImage(at: firstPhoto.url)
                            }
                            .disabled(vm.isProcessing)
                        }

                        if let url = vm.sourceURL {
                            Text(url.lastPathComponent)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button("Размыть лица") {
                            Task { await vm.runBlur() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(vm.sourceURL == nil || vm.isProcessing)

                        Button {
                            onOpenHelp(.faceBlur)
                        } label: {
                            Image(systemName: "questionmark.circle")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Справка по размытию лиц")
                    }

                    HStack(spacing: 12) {
                        Text("Радиус размытия: \(Int(vm.blurRadius))")
                            .frame(width: 160, alignment: .leading)
                        Slider(value: $vm.blurRadius, in: 10...50, step: 2)
                            .disabled(vm.isProcessing)
                    }
                }
                .padding(6)
            }

            if let error = vm.error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if let result = vm.lastResult {
                HStack(spacing: 10) {
                    Text("Найдено лиц: \(result.facesCount) • сохранено: \(result.outputURL.lastPathComponent) (\(result.pixelSize.width)×\(result.pixelSize.height))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Показать в Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([result.outputURL])
                    }
                    Button("Открыть") {
                        NSWorkspace.shared.open(result.outputURL)
                    }
                }
            }

            if let preview = vm.previewImage {
                Image(nsImage: preview)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "eye.slash")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary)
                    Text("Выберите фото для размытия лиц")
                        .font(.headline)
                    Text("Исходный файл остаётся нетронутым — рядом создаётся копия с суффиксом _blurred.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func choosePhoto() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        panel.prompt = "Выбрать"
        if panel.runModal() == .OK, let url = panel.url {
            vm.selectImage(at: url)
        }
    }
}
