import AppKit
import OptimizeGalleryCore
import SwiftUI

@MainActor
private final class MainWindowDelegateProxy: NSObject, NSWindowDelegate {
    weak var originalDelegate: (any NSWindowDelegate)?

    init(originalDelegate: (any NSWindowDelegate)?) {
        self.originalDelegate = originalDelegate
        super.init()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if let original = originalDelegate,
           original.responds(to: #selector(NSWindowDelegate.windowShouldClose(_:))),
           original.windowShouldClose?(sender) == false {
            return false
        }
        NSApp.terminate(nil)
        return false
    }

    override func responds(to aSelector: Selector!) -> Bool {
        if super.responds(to: aSelector) { return true }
        return originalDelegate?.responds(to: aSelector) ?? false
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if super.responds(to: aSelector) { return self }
        return originalDelegate
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let activityCoordinator = ActivityCoordinator()
    private var isTerminating = false
    private var windowProxies: [ObjectIdentifier: MainWindowDelegateProxy] = [:]
    private var windowObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = icon
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        installWindowProxies()
        windowObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let window = notification.object as? NSWindow else { return }
            Task { @MainActor in
                self?.attachCloseProxyIfNeeded(to: window)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isTerminating {
            return .terminateLater
        }

        switch TerminatePolicy.decide(activeJobs: activityCoordinator.activeJobs) {
        case .immediate:
            return .terminateNow
        case .ask(let activeCount):
            isTerminating = true
            Task { @MainActor [weak self] in
                await self?.confirmAndCancelTermination(activeCount: activeCount)
            }
            return .terminateLater
        }
    }

    private func installWindowProxies() {
        for window in NSApp.windows {
            attachCloseProxyIfNeeded(to: window)
        }
    }

    private func attachCloseProxyIfNeeded(to window: NSWindow) {
        guard !(window is NSPanel),
              window.styleMask.contains(.closable),
              !(window.delegate is MainWindowDelegateProxy) else {
            return
        }
        let proxy = MainWindowDelegateProxy(originalDelegate: window.delegate)
        windowProxies[ObjectIdentifier(window)] = proxy
        window.delegate = proxy
    }

    private func confirmAndCancelTermination(activeCount: Int) async {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Завершить работу?"
        alert.informativeText = activeCount == 1
            ? "Сейчас выполняется активная задача. Отменить её и выйти из приложения?"
            : "Сейчас выполняется активных задач: \(activeCount). Отменить их и выйти из приложения?"
        alert.addButton(withTitle: "Отменить работу и выйти")
        alert.addButton(withTitle: "Не выходить")

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else {
            isTerminating = false
            NSApp.reply(toApplicationShouldTerminate: false)
            return
        }

        let spinnerWindow = makeStoppingPanel()
        spinnerWindow.center()
        spinnerWindow.orderFront(nil)

        await cancelAllWithSoftTimeout(seconds: 10)

        spinnerWindow.close()
        NSApp.reply(toApplicationShouldTerminate: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let rawID = UserDefaults.standard.string(forKey: "og.lastActiveRunID"),
           let runID = UUID(uuidString: rawID) {
            let paths = UserDefaults.standard.stringArray(forKey: "og.lastCleanupPaths") ?? [FileManager.default.temporaryDirectory.path]
            let dirs = paths.map { URL(fileURLWithPath: $0, isDirectory: true) }
            TempArtifactCleaner.clean(runID: runID, in: dirs)
        }
        UserDefaults.standard.removeObject(forKey: "og.lastActiveRunID")
        UserDefaults.standard.removeObject(forKey: "og.lastCleanupPaths")
    }

    private func cancelAllWithSoftTimeout(seconds: UInt64) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { @MainActor in
                await self.activityCoordinator.cancelAllAndWait()
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            }
            await group.next()
            group.cancelAll()
        }
    }

    private func makeStoppingPanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 84),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        panel.title = "Optimize Gallery"
        panel.isReleasedWhenClosed = false
        panel.level = .modalPanel

        let contentView = NSView(frame: panel.contentRect(forFrameRect: panel.frame))
        let spinner = NSProgressIndicator(frame: NSRect(x: 20, y: 26, width: 32, height: 32))
        spinner.style = .spinning
        spinner.controlSize = .regular
        spinner.startAnimation(nil)

        let label = NSTextField(labelWithString: "Остановка…")
        label.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        label.frame = NSRect(x: 64, y: 32, width: 156, height: 20)

        contentView.addSubview(spinner)
        contentView.addSubview(label)
        panel.contentView = contentView
        return panel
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
    @StateObject private var themeManager = ThemeManager()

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
                exportToolsVM: exportToolsVM,
                themeManager: themeManager,
                activityCoordinator: appDelegate.activityCoordinator
            )
        }
        .defaultSize(width: 1040, height: 740)
        .windowResizability(.contentMinSize)

        Settings {
            SettingsView(themeManager: themeManager)
        }
    }
}
