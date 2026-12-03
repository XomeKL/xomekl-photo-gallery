# OptimizeGallery — Agent Instructions

## Overview
**OptimizeGallery** is a native macOS (`macOS 14+`) desktop application written in **Swift 5.9** (`Package.swift`) using **SwiftUI**, **AppKit**, **ImageIO**, and **CoreGraphics** for local photo/media optimization and metadata inspection.

## Project Structure
- `Package.swift` — Swift Package Manager manifest (`OptimizeGalleryCore`, `OptimizeGallery`, `OptimizeGalleryTestRunner`).
- `Sources/OptimizeGalleryCore/` — Core domain models, `MediaProcessor`, `MetadataExtractor`, and `HelpTopics` (no SwiftUI/AppKit UI dependencies).
- `Sources/OptimizeGallery/` — macOS SwiftUI + AppKit UI (`OptimizeGalleryApp`, `ContentView`, `ViewModel`).
- `Tests/OptimizeGalleryTests/` — Standalone executable test runner (`@main struct OptimizeGalleryTestRunner`).
- `build_app.sh` — Builds the release binary and bundles `OptimizeGallery.app`.
- `.agents/skills/` — Installed project skills (`swift-dev`, `swiftui-expert-skill`, `swift-concurrency`, `swiftui-design-skill`, `ui-ux-pro-max`).

## Build & Test Commands
- **Build:** `swift build`
- **Run tests:** `swift run OptimizeGalleryTestRunner` (note: tests use an executable runner target rather than `XCTest` / `swift test`)
- **Build `.app` bundle:** `./build_app.sh`

## Engineering Guidelines
1. **Keep core logic decoupled from UI:** Place image processing, metadata extraction, indexing, local Vision/CoreImage analysis, and data models in `OptimizeGalleryCore` (`Foundation`, `ImageIO`, `CoreGraphics`, `CoreImage`, `Vision`, `Accelerate`, `CryptoKit`, `UniformTypeIdentifiers` only). Keep `SwiftUI` and `AppKit` in `OptimizeGallery`.
2. **ImageIO & Metadata safety:** Be careful with `CGImageSource` / `CGImageDestination` properties, color profiles, orientation tags, and EXIF/IPTC/GPS preservation or stripping rules. Always verify changes with `OptimizeGalleryTestRunner`.
3. **Concurrency & UI performance:** Keep heavy image decoding/encoding off `@MainActor`. Avoid expensive work inside SwiftUI `body`.
4. **Skills:** Activate the relevant project skills in `.agents/skills/` when working on SwiftUI views (`swiftui-expert-skill`), UI/UX visual design & layout polish (`swiftui-design-skill`, `ui-ux-pro-max`), macOS app/SPM packaging (`swift-dev`), or async/concurrent pipelines (`swift-concurrency`).
5. **Artifacts & Git:** Do not commit `.build/`, `OptimizeGallery.app/`, or `.DS_Store` (see `.gitignore`).
