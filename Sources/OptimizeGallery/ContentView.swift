import OptimizeGalleryCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var vm: GalleryOptimizerViewModel

    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.allowedUnits = [.useKB, .useMB, .useGB]
        f.countStyle = .file
        return f
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
                headerSection
                foldersSection
                presetsSection
                namingAndStructureSection
                mediaSettingsSection
                serverUploadSection
                actionAndProgressSection
                summarySection
            }
            .padding(DesignTokens.Space.lg)
        }
        .frame(minWidth: 600, maxWidth: .infinity, minHeight: 480, maxHeight: .infinity)
        .sheet(item: $vm.collisionPrompt) { prompt in
            collisionSheet(prompt: prompt)
                .onDisappear {
                    if vm.collisionPrompt != nil {
                        vm.resolveServerCollision(.cancel)
                    }
                }
        }
    }

    private var headerSection: some View {
        HStack(spacing: DesignTokens.Space.sm) {
            Image(systemName: "photo.stack.fill")
                .font(.system(size: 26))
                .foregroundStyle(DesignTokens.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Optimize Gallery")
                    .font(.title2.bold())
                Text("Сжатие фото и видео, сортировка по дате и отправка на сервер")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.bottom, DesignTokens.Space.xxs)
    }

    private var foldersSection: some View {
        CleanSection(title: "Папки", systemImage: "folder") {
            VStack(spacing: DesignTokens.Space.sm) {
                folderRow(
                    title: "Источник",
                    url: vm.inputFolder,
                    placeholder: "Выберите или перетащите папку или файл…",
                    action: vm.chooseInputFolder
                )
                .onDrop(of: [.fileURL], isTargeted: $vm.isDropTargeted) { providers in
                    handleFolderDrop(providers: providers)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                        .stroke(vm.isDropTargeted ? DesignTokens.accent : Color.clear, lineWidth: 2)
                )

                folderRow(
                    title: "Папка назначения",
                    url: vm.outputFolder,
                    placeholder: "Выберите папку для сохранения результата…",
                    action: vm.chooseOutputFolder
                )

                if vm.isScanning {
                    HStack(spacing: DesignTokens.Space.xs) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Сканирование папки…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                } else if let scanText = vm.scanSummaryText {
                    HStack(spacing: DesignTokens.Space.xs) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(.secondary)
                        Text(scanText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }

                if let inputBytes = vm.scanInputBytes, let estBytes = vm.estimatedOutputBytes {
                    let savedPct = inputBytes > 0 ? max(0, Int(((1.0 - Double(estBytes) / Double(inputBytes)) * 100.0).rounded())) : 0
                    HStack(spacing: DesignTokens.Space.xs) {
                        Image(systemName: "chart.line.downtrend.xyaxis")
                            .foregroundStyle(DesignTokens.accent)
                        Text("Прогноз:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("≈ \(formatBytes(inputBytes)) → ≈ \(formatBytes(estBytes))")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .contentTransition(.numericText())
                            .animation(.snappy(duration: 0.25), value: estBytes)
                        if vm.settings.preset != .noCompression {
                            Text("(−\(savedPct)%)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(DesignTokens.accent)
                                .contentTransition(.numericText())
                                .animation(.snappy(duration: 0.25), value: savedPct)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, DesignTokens.Space.xs)
                    .padding(.vertical, DesignTokens.Space.xxs)
                    .background(DesignTokens.softAccentFill, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
                }

                if let msg = vm.validationMessage ?? vm.validationError {
                    HStack(spacing: DesignTokens.Space.xs) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Spacer()
                    }
                }
            }
        }
    }

    private func folderRow(title: String, url: URL?, placeholder: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .frame(width: 130, alignment: .leading)
                .font(.subheadline.weight(.medium))

            Text(url?.path ?? placeholder)
                .font(.subheadline)
                .foregroundStyle(url == nil ? .tertiary : .primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(NSColor.controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6))

            Button("Выбрать…", action: action)
                .disabled(vm.isProcessing)
        }
    }

    private var presetsSection: some View {
        CleanSection(title: "Пресет сжатия", systemImage: "slider.horizontal.3", onHelp: { vm.activeHelpTopic = .presets }) {
            VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
                HStack(spacing: DesignTokens.Space.xs) {
                    ForEach(CompressionPreset.selectableCases) { preset in
                        let isSelected = vm.settings.preset == preset
                        Button {
                            vm.selectPreset(preset)
                        } label: {
                            Text(preset.rawValue)
                                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(isSelected ? DesignTokens.accent : DesignTokens.subtleSurface)
                                .foregroundStyle(isSelected ? Color.white : Color.primary)
                                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
                        }
                        .buttonStyle(.plain)
                        .disabled(vm.isProcessing)
                    }
                }

                HStack(spacing: 6) {
                    if vm.settings.preset == .custom {
                        Text("Свои настройки:")
                            .font(.caption.bold())
                            .foregroundStyle(DesignTokens.accent)
                    }
                    Text(vm.settings.preset.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: DesignTokens.Space.md) {
                    Text("Обрабатывать:")
                        .font(.subheadline.weight(.medium))
                    Toggle("Фото", isOn: $vm.settings.includePhotos)
                        .disabled(vm.isProcessing)
                    Toggle("Видео", isOn: $vm.settings.includeVideos)
                        .disabled(vm.isProcessing)
                    Spacer()
                }
                .font(.subheadline)
            }
        }
    }

    private var namingAndStructureSection: some View {
        CleanSection(title: "Имена, папки и метаданные", systemImage: "textformat") {
            VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
                HStack(spacing: DesignTokens.Space.xs) {
                    HStack(spacing: 4) {
                        Text("Шаблон имени")
                            .font(.subheadline.weight(.medium))
                        helpButton(for: .naming)
                    }
                    .frame(width: 145, alignment: .leading)

                    Picker("", selection: $vm.settings.namingPreset) {
                        ForEach(NamingPreset.allCases) { preset in
                            Text(preset.rawValue).tag(preset)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .disabled(vm.isProcessing)
                }

                Text(vm.settings.namingPreset.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: DesignTokens.Space.xs) {
                    HStack(spacing: 4) {
                        Text("Раскладка")
                            .font(.subheadline.weight(.medium))
                        helpButton(for: .folderStructure)
                    }
                    .frame(width: 145, alignment: .leading)

                    Picker("", selection: $vm.settings.folderStructure) {
                        ForEach(FolderStructureMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .disabled(vm.isProcessing)
                }

                Text(vm.settings.folderStructure.exampleText)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Файлы без даты съёмки в отдельную папку (_no_date)", isOn: $vm.settings.separateNoExifDateFolder)
                    .disabled(vm.isProcessing)
                    .font(.subheadline)

                HStack(spacing: DesignTokens.Space.md) {
                    Toggle("Сохранять метаданные (EXIF, GPS)", isOn: $vm.settings.preserveMetadata)
                        .disabled(vm.isProcessing || vm.settings.preset == .noCompression)
                    Toggle("Не сохранять, если стало тяжелее (при том же формате)", isOn: $vm.settings.avoidBloatingSameFormat)
                        .disabled(vm.isProcessing || vm.settings.preset == .noCompression)
                    helpButton(for: .metadataAndBloat)
                }
                .font(.subheadline)

                Toggle("Удалять только GPS (оставлять EXIF)", isOn: $vm.settings.stripGPSOnly)
                    .disabled(vm.isProcessing || vm.settings.preset == .noCompression || !vm.settings.preserveMetadata)
                    .font(.subheadline)
            }
        }
    }

    private var mediaSettingsSection: some View {
        let isNoComp = vm.isProcessing || vm.settings.preset == .noCompression
        let photoDisabled = isNoComp || !vm.settings.includePhotos
        let videoDisabled = isNoComp || !vm.settings.includeVideos

        return VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            HStack(alignment: .top, spacing: DesignTokens.Space.lg) {
                VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
                    Label("Фото", systemImage: "photo")
                        .font(.headline)
                    VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
                        HStack {
                            HStack(spacing: 4) {
                                Text("Формат")
                                helpButton(for: .photoFormat)
                            }
                            Spacer()
                            Picker("", selection: Binding(
                                get: { vm.settings.photoFormat },
                                set: {
                                    vm.settings.photoFormat = $0
                                    vm.markCustomIfNeeded()
                                }
                            )) {
                                ForEach(PhotoOutputFormat.allCases) { fmt in
                                    Text(fmt.rawValue).tag(fmt)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 155)
                        }

                        HStack {
                            HStack(spacing: 4) {
                                Text("Макс. сторона")
                                helpButton(for: .photoDimensionAndQuality)
                            }
                            Spacer()
                            Picker("", selection: Binding(
                                get: { vm.settings.photoMaxDimension },
                                set: {
                                    vm.settings.photoMaxDimension = $0
                                    vm.markCustomIfNeeded()
                                }
                            )) {
                                ForEach(PhotoMaxDimension.allCases) { dim in
                                    Text(dim.title).tag(dim)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 155)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Качество")
                                Spacer()
                                Text("\(Int(vm.settings.photoQuality))%")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            Slider(
                                value: Binding(
                                    get: { vm.settings.photoQuality },
                                    set: {
                                        vm.settings.photoQuality = $0
                                        vm.markCustomIfNeeded()
                                    }
                                ),
                                in: 60...95,
                                step: 1
                            )
                        }
                    }
                    .font(.subheadline)
                    .padding(DesignTokens.Space.sm)
                    .background(DesignTokens.subtleSurface, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
                }
                .disabled(photoDisabled)
                .opacity((vm.settings.preset == .noCompression || !vm.settings.includePhotos) ? 0.5 : 1.0)

                VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
                    Label("Видео", systemImage: "film")
                        .font(.headline)
                    VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
                        HStack {
                            HStack(spacing: 4) {
                                Text("Формат")
                                helpButton(for: .videoFormat)
                            }
                            Spacer()
                            Picker("", selection: Binding(
                                get: { vm.settings.videoFormat },
                                set: {
                                    vm.settings.videoFormat = $0
                                    vm.markCustomIfNeeded()
                                }
                            )) {
                                ForEach(VideoOutputFormat.allCases) { fmt in
                                    Text(fmt.rawValue).tag(fmt)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 155)
                        }

                        HStack {
                            Text("Макс. размер")
                            Spacer()
                            Picker("", selection: Binding(
                                get: { vm.settings.videoMaxResolution },
                                set: {
                                    vm.settings.videoMaxResolution = $0
                                    vm.markCustomIfNeeded()
                                }
                            )) {
                                ForEach(VideoMaxResolution.allCases) { res in
                                    Text(res.title).tag(res)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 155)
                        }

                        HStack {
                            Text("Качество")
                            Spacer()
                            Picker("", selection: Binding(
                                get: { vm.settings.videoQuality },
                                set: {
                                    vm.settings.videoQuality = $0
                                    vm.markCustomIfNeeded()
                                }
                            )) {
                                ForEach(VideoQualityLevel.allCases) { lvl in
                                    Text(lvl.rawValue).tag(lvl)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 155)
                        }

                        HStack(spacing: 4) {
                            Toggle("Аппаратное ускорение Mac", isOn: $vm.settings.useHardwareAcceleration)
                                .font(.caption)
                            helpButton(for: .videoHardwareAccel)
                        }

                        Toggle("Сохранять HDR (10-bit)", isOn: $vm.settings.preserveHDR)
                            .font(.caption)
                            .help("Вкл — HDR-видео остаётся в 10-bit HDR (HEVC) с исходными цветами. Выкл — конвертируется в 8-bit SDR.")
                    }
                    .font(.subheadline)
                    .padding(DesignTokens.Space.sm)
                    .background(DesignTokens.subtleSurface, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
                }
                .disabled(videoDisabled)
                .opacity((vm.settings.preset == .noCompression || !vm.settings.includeVideos) ? 0.5 : 1.0)
            }
            Divider()
                .padding(.top, DesignTokens.Space.xs)
        }
    }

    private var serverUploadSection: some View {
        CleanSection(title: "Отправка на сервер", systemImage: "externaldrive.connected.to.line.below", onHelp: { vm.activeHelpTopic = .serverUpload }) {
            VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
                HStack {
                    Toggle("После завершения копировать на сервер", isOn: $vm.settings.uploadToServerEnabled)
                        .font(.subheadline.weight(.medium))
                        .disabled(vm.isProcessing)

                    Spacer()

                    if vm.settings.uploadToServerEnabled {
                        HStack(spacing: 6) {
                            switch vm.serverStatus {
                            case .exists:
                                Circle().fill(Color.green).frame(width: 8, height: 8)
                                Text("Подключён")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.green)
                            case .willCreate:
                                Circle().fill(DesignTokens.accent).frame(width: 8, height: 8)
                                Text("Будет создана")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(DesignTokens.accent)
                                Button("Создать") {
                                    vm.createServerFolderNow()
                                }
                                .font(.caption)
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .disabled(vm.isProcessing)
                            case .volumeNotMounted:
                                Circle().fill(Color.orange).frame(width: 8, height: 8)
                                Text("Диск не подключён")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.orange)
                            case .empty:
                                Circle().fill(Color.orange).frame(width: 8, height: 8)
                                Text("Путь не указан")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.orange)
                            case .notADirectory:
                                Circle().fill(Color.orange).frame(width: 8, height: 8)
                                Text("По пути находится файл")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.orange)
                            }
                            Button {
                                vm.refreshServerStatus()
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderless)
                            .help("Проверить доступность папки сервера")
                            .accessibilityLabel("Проверить доступность папки сервера")
                        }
                    }
                }

                if vm.settings.uploadToServerEnabled {
                    HStack(spacing: DesignTokens.Space.sm) {
                        Text("Путь сервера")
                            .font(.subheadline)
                            .frame(width: 105, alignment: .leading)

                        TextField("/Volumes/Files/Photo", text: $vm.settings.serverPath)
                            .textFieldStyle(.roundedBorder)
                            .font(.subheadline.monospaced())
                            .disabled(vm.isProcessing)

                        Button("Выбрать…") {
                            vm.chooseServerFolder()
                        }
                        .disabled(vm.isProcessing)
                    }

                    if case .volumeNotMounted(let vol) = vm.serverStatus {
                        Text("Сетевой диск не подключён: \(vol)")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    HStack(spacing: DesignTokens.Space.sm) {
                        Text("При совпадении")
                            .font(.subheadline)
                            .frame(width: 105, alignment: .leading)

                        Picker("", selection: $vm.settings.serverCollisionMode) {
                            ForEach(ServerCollisionMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .disabled(vm.isProcessing)
                    }

                    HStack {
                        Text("Потоков отправки")
                            .font(.subheadline)
                            .frame(width: 105, alignment: .leading)

                        Picker("", selection: $vm.settings.serverUploadConcurrency) {
                            Text("1").tag(1)
                            Text("2").tag(2)
                            Text("3").tag(3)
                            Text("4").tag(4)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .disabled(vm.isProcessing)
                    }

                    HStack(spacing: DesignTokens.Space.sm) {
                        Button {
                            vm.testServerSpeed()
                        } label: {
                            if vm.isTestingServerSpeed {
                                HStack(spacing: 6) {
                                    ProgressView()
                                        .controlSize(.small)
                                    Text("Замер…")
                                }
                            } else {
                                Label("Проверить скорость", systemImage: "speedometer")
                            }
                        }
                        .disabled(vm.isProcessing || vm.isTestingServerSpeed)

                        if let speedResult = vm.serverSpeedTestResult {
                            Text(speedResult)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text("Локальные файлы в папке назначения сохранятся.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var actionAndProgressSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
            HStack {
                if vm.isProcessing {
                    Button(role: .destructive) {
                        vm.cancelProcessing()
                    } label: {
                        Label("Остановить", systemImage: "stop.fill")
                            .frame(minWidth: 130)
                    }
                    .controlSize(.large)
                } else {
                    Button {
                        vm.startProcessing()
                    } label: {
                        Label(
                            vm.settings.preset == .noCompression ? "Запустить копирование" : "Запустить обработку",
                            systemImage: "play.fill"
                        )
                        .frame(minWidth: 180)
                    }
                    .liquidGlassButtonStyle(prominent: true)
                    .controlSize(.large)
                    .disabled(!vm.canStart)
                }

                Spacer()

                if vm.isProcessing {
                    progressCounterView
                }
            }

            if vm.isProcessing {
                ProgressView(value: (vm.totalFiles > 0 || vm.phase == .uploadingToServer) ? vm.progressFraction : nil)
                    .progressViewStyle(.linear)

                HStack(spacing: DesignTokens.Space.xs) {
                    Image(systemName: vm.phase == .uploadingToServer ? "arrow.up.doc" : (vm.currentFileKind == .video ? "film" : "photo"))
                        .foregroundStyle(DesignTokens.accent)
                    Text(vm.currentFileStatus)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(vm.currentFileName)
                        .font(.caption.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    if vm.phase == .processingMedia && vm.bytesBeforeSoFar > 0 {
                        Text("\(formatBytes(vm.bytesBeforeSoFar)) → \(formatBytes(vm.bytesAfterSoFar))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else if vm.phase == .uploadingToServer && vm.uploadTotalBytes > 0 {
                        let speedMB = vm.uploadSpeedBytesPerSec / (1024 * 1024)
                        Text("\(formatBytes(vm.uploadCopiedBytes)) / \(formatBytes(vm.uploadTotalBytes)) • \(String(format: "%.1f МБ/с", speedMB))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !vm.skippedEntries.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Пропущено / с ошибками: \(vm.skippedEntries.count + vm.skippedOverflowCount)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(vm.skippedEntries) { entry in
                                HStack(spacing: DesignTokens.Space.xs) {
                                    Button(entry.fileName) {
                                        vm.revealInFinder(entry.url)
                                    }
                                    .buttonStyle(.link)
                                    .font(.caption.monospaced())
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .help("Показать в Finder")
                                    Spacer()
                                    Text(entry.reason)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            if vm.skippedOverflowCount > 0 {
                                Text("…и ещё \(vm.skippedOverflowCount) файлов (показаны первые \(GalleryOptimizerViewModel.maxSkippedEntriesDisplay))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 2)
                            }
                        }
                    }
                    .frame(maxHeight: 140)
                }
            }
        }
        .padding(DesignTokens.Space.md)
        .background(DesignTokens.subtleSurface, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.lg))
    }

    @ViewBuilder
    private var progressCounterView: some View {
        let percent = Int((vm.progressFraction * 100).rounded())
        switch vm.phase {
        case .idle:
            EmptyView()
        case .processingMedia:
            if vm.totalFiles > 0 {
                let stagePrefix = vm.settings.uploadToServerEnabled ? "Этап 1/2 • " : ""
                Text("\(stagePrefix)\(vm.processedFiles) из \(vm.totalFiles) (\(percent)%) • \(formatDuration(vm.elapsedSeconds))")
                    .font(.subheadline.monospacedDigit().weight(.medium))
            }
        case .uploadingToServer:
            Text("Этап 2/2 (Сервер) • \(vm.uploadProcessedFiles) из \(vm.uploadTotalFiles) (\(percent)%) • \(formatDuration(vm.elapsedSeconds))")
                .font(.subheadline.monospacedDigit().weight(.medium))
        }
    }

    @ViewBuilder
    private var summarySection: some View {
        if let summary = vm.summary {
            VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
                    HStack {
                        Image(systemName: summary.wasCancelled ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(summary.wasCancelled ? .orange : .green)
                            .font(.title3)

                        Text(summary.wasCancelled ? "Обработка остановлена" : "Готово!")
                            .font(.headline)

                        Spacer()

                        if summary.uploadAttempted {
                            Button {
                                vm.openServerInFinder()
                            } label: {
                                Label("Открыть сервер", systemImage: "externaldrive")
                            }
                        }

                        Button {
                            vm.openOutputInFinder()
                        } label: {
                            Label("Открыть папку", systemImage: "folder")
                        }

                        Button {
                            vm.resetForNewRun()
                        } label: {
                            Label("Сбросить", systemImage: "arrow.counterclockwise")
                        }
                    }

                    HStack(spacing: 24) {
                        statItem(title: "Обработано", value: "\(summary.succeededFiles) / \(summary.totalFiles)")
                        statItem(title: "Было", value: formatBytes(summary.bytesBefore))
                        statItem(title: "Стало", value: formatBytes(summary.bytesAfter))
                        statItem(
                            title: summary.isSizeIncreased ? "Прирост" : "Экономия",
                            value: String(
                                format: "%@%.1f%% (%@)",
                                summary.isSizeIncreased ? "+" : "",
                                summary.absDeltaPercent,
                                formatBytes(summary.absDeltaBytes)
                            )
                        )
                        statItem(title: "Время", value: formatDuration(summary.elapsedSeconds))
                    }

                    if summary.keptOriginalFiles > 0 {
                        Text("Оставлено без пережатия (защита от раздувания): \(summary.keptOriginalFiles)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if summary.dateFallbackFiles > 0 {
                        Text("Без тега даты съёмки (имя взято по дате файла на диске): \(summary.dateFallbackFiles)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if summary.hdrApproximatedFiles > 0 {
                        Text("HDR-видео приведены к SDR приближённо (без тональной компрессии): \(summary.hdrApproximatedFiles)")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    if summary.uploadAttempted {
                        Divider()
                        HStack(spacing: 20) {
                            statItem(title: "На сервер скопировано", value: "\(summary.uploadedFiles) шт. (\(formatBytes(summary.uploadedBytes)))")
                            if summary.skippedUploadFiles > 0 {
                                statItem(title: "Пропущено на сервере", value: "\(summary.skippedUploadFiles)")
                            }
                            if summary.failedUploadFiles > 0 {
                                statItem(title: "Ошибок отправки", value: "\(summary.failedUploadFiles)")
                            }
                        }
                    }

                    if summary.skippedLocalFiles > 0 {
                        Text("Пропущено (уже были в папке назначения): \(summary.skippedLocalFiles)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if summary.skippedOtherFiles > 0 {
                        Text("Пропущено прочих файлов (не фото/видео): \(summary.skippedOtherFiles)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if !summary.errors.isEmpty {
                        Divider()
                        Text("Ошибки (\(summary.errors.count)):")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.red)
                        ScrollView {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(summary.errors, id: \.self) { err in
                                    Text("• \(err)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 90)
                    }
                }
                .padding(DesignTokens.Space.md)
                .background(DesignTokens.subtleSurface, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.lg))
        }
    }

    private func collisionSheet(prompt: FileCollisionPrompt) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: prompt.isServer ? "externaldrive.badge.exclamationmark" : "folder.badge.questionmark")
                    .font(.title2)
                    .foregroundStyle(prompt.isServer ? .blue : .orange)
                VStack(alignment: .leading, spacing: 3) {
                    Text(prompt.isServer ? "ЭТАП 2: СЕРВЕР" : "ЭТАП 1: ЛОКАЛЬНАЯ ПАПКА")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background((prompt.isServer ? Color.blue : Color.orange).opacity(0.15))
                        .foregroundStyle(prompt.isServer ? .blue : .orange)
                        .clipShape(Capsule())
                    Text(prompt.isServer ? "Файл уже существует на сервере" : "Файл уже существует в локальной папке назначения")
                        .font(.headline)
                    Text(prompt.fileName)
                        .font(.subheadline.monospaced())
                        .lineLimit(2)
                }
            }

            HStack(spacing: 20) {
                VStack(alignment: .leading) {
                    Text(prompt.isServer ? "На сервере" : "Существующий файл")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(formatBytes(prompt.existingSize))
                        .font(.subheadline.weight(.semibold))
                }
                if let newSize = prompt.newSize {
                    VStack(alignment: .leading) {
                        Text("Новый файл")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(formatBytes(newSize))
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Только для этого файла:")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button("Пропустить") {
                        vm.resolveServerCollision(.skip(applyToAll: false))
                    }
                    Button("Переименовать (_0…)") {
                        vm.resolveServerCollision(.rename(applyToAll: false))
                    }
                    Button("Перезаписать") {
                        vm.resolveServerCollision(.overwrite(applyToAll: false))
                    }
                    .liquidGlassButtonStyle(prominent: true)
                }

                Text("Для всех последующих совпадений:")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                HStack(spacing: 8) {
                    Button("Пропустить все") {
                        vm.resolveServerCollision(.skip(applyToAll: true))
                    }
                    Button("Переименовать все") {
                        vm.resolveServerCollision(.rename(applyToAll: true))
                    }
                    Button("Перезаписать все") {
                        vm.resolveServerCollision(.overwrite(applyToAll: true))
                    }
                }
            }

            Divider()

            HStack {
                Spacer()
                Button(prompt.isServer ? "Отменить отправку на сервер" : "Отменить обработку", role: .cancel) {
                    vm.resolveServerCollision(.cancel)
                }
            }
        }
        .padding(20)
        .frame(width: 470)
    }

    private func helpButton(for topic: HelpTopic) -> some View {
        HelpButton(topic: topic, activeTopic: $vm.activeHelpTopic)
    }

    private func statItem(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
        }
    }

    private func formatBytes(_ bytes: Int64) -> String {
        Self.byteFormatter.string(fromByteCount: bytes)
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let mins = total / 60
        let secs = total % 60
        if mins > 0 {
            return "\(mins) мин \(secs) с"
        }
        return "\(secs) с"
    }

    private func handleFolderDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil)
            else { return }
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return }
            let ext = url.pathExtension.lowercased()
            let isSupportedFile = MediaProcessor.photoExtensions.contains(ext) || MediaProcessor.videoExtensions.contains(ext)
            if isDir.boolValue || isSupportedFile {
                Task { @MainActor in
                    vm.setInputFolder(url)
                }
            }
        }
        return true
    }
}

/// Small leaf view for a help question mark. Keeping it separate from
/// `ContentView` means the popover presentation binding does not tie every help
/// button's popover to the whole settings screen.
private struct HelpButton: View {
    let topic: HelpTopic
    @Binding var activeTopic: HelpTopic?

    var body: some View {
        Button {
            activeTopic = (activeTopic == topic) ? nil : topic
        } label: {
            Image(systemName: "questionmark.circle")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help(topic.title)
        .popover(isPresented: isPresented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text(topic.title)
                    .font(.headline)
                Text(topic.bodyText)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(width: 360, alignment: .leading)
        }
    }

    private var isPresented: Binding<Bool> {
        Binding(
            get: { activeTopic == topic },
            set: { isOpen in
                if !isOpen && activeTopic == topic {
                    activeTopic = nil
                }
            }
        )
    }
}

#Preview {
    ContentView(vm: GalleryOptimizerViewModel())
        .frame(width: 780, height: 740)
}
