# OptimizeGallery

Нативное macOS-приложение (`macOS 14+`) на **Swift 5.9** для локальной оптимизации фото- и медиабиблиотек, инспекции метаданных, поиска дубликатов и экспорта.

## Цель проекта

Предоставить быстрый и полностью локальный инструмент для macOS, который позволяет:
- уменьшать размер изображений с контролем качества и оценкой итогового размера до сохранения;
- просматривать и управлять метаданными (EXIF, IPTC, GPS, цветовые профили, ориентация);
- индексировать локальные папки с медиафайлами, искать дубликаты и похожие изображения;
- выполнять локальный анализ и обработку (включая размытие лиц и сравнение «до / после»);
- экспортировать галереи (HTML-галерея, слайд-шоу).

Вся обработка выполняется локально на устройстве без отправки файлов во внешние сервисы.

## Технологический стек

- **Язык и сборка:** Swift 5.9, Swift Package Manager (`Package.swift`)
- **UI:** SwiftUI, AppKit (`macOS 14+`)
- **Обработка медиа и анализ:** `ImageIO`, `CoreGraphics`, `CoreImage`, `Vision`, `Accelerate`, `CryptoKit`, `UniformTypeIdentifiers`

## Архитектура и структура проекта

Проект разделён на три таргета в `Package.swift`:

- **`OptimizeGalleryCore`** (`Sources/OptimizeGalleryCore/`) — ядро без зависимостей от SwiftUI/AppKit:
  - обработка изображений и оценка размера: `MediaProcessor.swift`, `SizeEstimator.swift`, `ComparisonPreview.swift`;
  - работа с метаданными: `MetadataExtractor.swift`, `Models.swift`;
  - индексация и кэширование: `MediaLibraryIndexer.swift`, `LibraryModels.swift`, `ThumbnailCache.swift`;
  - локальный анализ и приватность: `DuplicateFinder.swift`, `AIAnalyzer.swift`, `FaceBlurrer.swift`;
  - экспорт: `HTMLGalleryExporter.swift`, `SlideshowExporter.swift`;
  - служебные компоненты: `JobJournal.swift`, `AppActivity.swift`, `TempArtifactCleaner.swift`, `HelpTopics.swift`.
- **`OptimizeGallery`** (`Sources/OptimizeGallery/`) — графический интерфейс на SwiftUI и AppKit:
  - точка входа и навигация: `OptimizeGalleryApp.swift`, `RootView.swift`, `ContentView.swift`;
  - экраны и инструменты: `GalleryView.swift`, `DuplicatesView.swift`, `FaceBlurView.swift`, `ExportToolsView.swift`, `ComparisonPreviewView.swift`, `SettingsView.swift`;
  - состояние и сервисы UI: `ViewModel.swift`, `GalleryViewModel.swift`, `DuplicatesViewModel.swift`, `ToolsViewModel.swift`, `MediaLibraryModel.swift`, `TrashService.swift`, `ThemeManager.swift`, `DesignTokens.swift`.
- **`OptimizeGalleryTestRunner`** (`Tests/OptimizeGalleryTests/OptimizeGalleryTests.swift`) — исполняемый таргет для запуска тестов.

Тяжёлое декодирование/кодирование изображений и анализ выполняются вне `@MainActor`, чтобы интерфейс оставался отзывчивым.

## Сборка и запуск

```bash
# Сборка проекта
swift build

# Запуск тестов
swift run OptimizeGalleryTestRunner

# Сборка release-версии и упаковка в OptimizeGallery.app
./build_app.sh
```
