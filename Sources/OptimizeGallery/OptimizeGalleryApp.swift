import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = icon
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct OptimizeGalleryApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var optimizerVM = GalleryOptimizerViewModel()
    @StateObject private var libraryModel = MediaLibraryModel()
    @StateObject private var galleryVM = GalleryViewModel()
    @StateObject private var duplicatesVM = DuplicatesViewModel()
    @StateObject private var trashService = TrashService()
    @StateObject private var toolsHubVM = ToolsHubViewModel()
    @StateObject private var comparisonVM = ComparisonPreviewViewModel()
    @StateObject private var faceBlurVM = FaceBlurViewModel()
    @StateObject private var exportToolsVM = ExportToolsViewModel()

    var body: some Scene {
        WindowGroup("Optimize Gallery") {
            RootView(
                optimizerVM: optimizerVM,
                libraryModel: libraryModel,
                galleryVM: galleryVM,
                duplicatesVM: duplicatesVM,
                trashService: trashService,
                toolsHubVM: toolsHubVM,
                comparisonVM: comparisonVM,
                faceBlurVM: faceBlurVM,
                exportToolsVM: exportToolsVM
            )
        }
        .defaultSize(width: 1040, height: 740)
        .windowResizability(.contentMinSize)
    }
}
