import AppKit
import OptimizeGalleryCore
import SwiftUI

struct ComparisonPreviewView: View {
    @ObservedObject var vm: ComparisonPreviewViewModel
    @ObservedObject var libraryModel: MediaLibraryModel
    let onOpenHelp: (HelpTopic) -> Void

    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.allowedUnits = [.useKB, .useMB]
        f.countStyle = .file
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
                HStack(spacing: DesignTokens.Space.sm) {
                    Button("Выбрать фото…") {
                        choosePhoto()
                    }

                    if let firstPhoto = libraryModel.items.first(where: { $0.kind == .photo }),
                       vm.sourceURL == nil {
                        Button("Взять из «Галереи»") {
                            vm.loadImage(at: firstPhoto.url)
                        }
                    }

                    if let url = vm.sourceURL {
                        Text(url.lastPathComponent)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Picker("Формат", selection: $vm.format) {
                        ForEach(PhotoOutputFormat.allCases) { fmt in
                            Text(fmt.rawValue).tag(fmt)
                        }
                    }
                    .frame(width: 150)

                    Button {
                        onOpenHelp(.comparisonPreview)
                    } label: {
                        Image(systemName: "questionmark.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Справка по превью до и после")
                }

                HStack(spacing: DesignTokens.Space.sm) {
                    Text("Качество: \(Int(vm.quality))%")
                        .monospacedDigit()
                        .frame(width: 110, alignment: .leading)
                    Slider(value: $vm.quality, in: 60...95, step: 1)
                        .disabled(vm.sourceURL == nil)

                    if vm.compressedBytes > 0 {
                        Text("Превью: \(Self.byteFormatter.string(fromByteCount: Int64(vm.compressedBytes)))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(DesignTokens.Space.sm)
            .background(DesignTokens.subtleSurface, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.md))

            if let error = vm.error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            if let original = vm.originalImage, let compressed = vm.compressedImage {
                SplitComparisonCanvas(
                    original: original,
                    compressed: compressed,
                    splitFraction: $vm.splitFraction,
                    quality: Int(vm.quality)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "rectangle.split.2x1")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary)
                    Text("Выберите фотографию для сравнения")
                        .font(.headline)
                    Text("Сжатие выполняется в памяти без записи на диск.")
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
            vm.loadImage(at: url)
        }
    }
}

private struct SplitComparisonCanvas: View {
    let original: NSImage
    let compressed: NSImage
    @Binding var splitFraction: Double
    let quality: Int

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let height = max(1, geo.size.height)
            let splitX = width * min(0.95, max(0.05, splitFraction))

            ZStack(alignment: .topLeading) {
                Image(nsImage: compressed)
                    .resizable()
                    .scaledToFit()
                    .frame(width: width, height: height)

                Image(nsImage: original)
                    .resizable()
                    .scaledToFit()
                    .frame(width: width, height: height)
                    .mask(alignment: .leading) {
                        Rectangle()
                            .frame(width: splitX, height: height)
                    }

                // Divider line + drag handle
                Rectangle()
                    .fill(Color.white.opacity(0.9))
                    .frame(width: 2, height: height)
                    .shadow(radius: 2)
                    .position(x: splitX, y: height / 2)

                Circle()
                    .fill(Color.white)
                    .frame(width: 24, height: 24)
                    .overlay {
                        Image(systemName: "arrow.left.and.right")
                            .font(.caption2.bold())
                            .foregroundStyle(.black)
                    }
                    .shadow(radius: 3)
                    .position(x: splitX, y: height / 2)

                HStack {
                    Text("Оригинал")
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())
                    Spacer()
                    Text("Сжатие \(quality)%")
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                .padding(10)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let next = value.location.x / width
                        splitFraction = min(0.95, max(0.05, next))
                    }
            )
        }
    }
}

#Preview {
    ComparisonPreviewView(
        vm: ComparisonPreviewViewModel(),
        libraryModel: MediaLibraryModel(),
        onOpenHelp: { _ in }
    )
    .padding()
    .frame(width: 760, height: 540)
}
