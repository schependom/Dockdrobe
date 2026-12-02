import AppKit
import DockCore
import SwiftUI

@main
struct DockSwitchApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("DockSwitch", id: "main") {
            ContentView(store: delegate.store, wallpaper: delegate.wallpaper)
                .frame(minWidth: 860, minHeight: 600)
        }
        .defaultSize(width: 1180, height: 820)
        .defaultLaunchBehavior(.suppressed)  // The delegate opens it, except at login.
        .restorationBehavior(.disabled)
        .commands {
            // The switch button and menu bar icon should outlive the window. Quit is in the menu bar panel.
            CommandGroup(replacing: .appTermination) {
                Button("Close Window") { NSApp.keyWindow?.performClose(nil) }.keyboardShortcut("q")
            }
        }

        MenuBarExtra {
            MenuBarPanel(store: delegate.store, loginItem: delegate.loginItem, edit: delegate.showMainWindow)
        } label: {
            MenuBarLabel(delegate: delegate)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Always present, so it can hand the delegate a way to open the window.
private struct MenuBarLabel: View {
    let delegate: AppDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(nsImage: StatusIcon.image)
            .onAppear {
                delegate.openMainWindow = {
                    // In the Dock while the editor is open; see windowWillClose.
                    NSApp.setActivationPolicy(.regular)
                    openWindow(id: "main")
                    NSApp.activate()
                }
            }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store: DockStore = {
        // `-DockDomain some.other.domain -DataFolder /path` runs the app without touching the real Dock.
        let defaults = UserDefaults.standard
        let folder = defaults.string(forKey: "DataFolder").map { URL(filePath: $0, directoryHint: .isDirectory) }
            ?? URL.applicationSupportDirectory.appending(path: "DockSwitch", directoryHint: .isDirectory)
        let domain = defaults.string(forKey: "DockDomain") ?? DockPreferences.systemDomain
        return DockStore(folder: folder, preferences: DockPreferences(domain: domain))
    }()

    private(set) lazy var wallpaper = Wallpaper(folder: store.folder)
    let loginItem = LoginItem()
    private var shouldOpenWindow = false
    var openMainWindow: (() -> Void)? {
        didSet { if shouldOpenWindow { shouldOpenWindow = false; openMainWindow?() } }
    }
    private var switcher: SwitcherController?
    private var terminationSignal: (any DispatchSourceSignal)?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Two copies would overwrite each other's saved Docks. A scratch run has its own folder.
        guard UserDefaults.standard.string(forKey: "DataFolder") == nil,
              let identifier = Bundle.main.bundleIdentifier else { return }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
            .filter { $0 != .current && !$0.isTerminated }
        guard let other = others.first else { return }
        other.activate()
        exit(0)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await store.followDock() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowWillClose), name: NSWindow.willCloseNotification, object: nil)
        loginItem.enableOnFirstRun()
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.eventID == AEEventID(kAEOpenApplication)
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !atLogin { showMainWindow() }
        switcher = SwitcherController(store: store)

        // Quit normally, saving first, when the installer asks the app to stop.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { [store] in
            MainActor.assumeIsolated {
                store.flush()
                NSApp.terminate(nil)
            }
        }
        source.resume()
        terminationSignal = source
    }

    /// Leaves the Dock and the app switcher once the editor is closed.
    @objc private func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, !(window is NSPanel), window.canBecomeMain else { return }
        NSApp.setActivationPolicy(.accessory)
    }

    func showMainWindow() {
        if let openMainWindow { openMainWindow() } else { shouldOpenWindow = true }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showMainWindow()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) { store.syncFromDock() }
    func applicationWillTerminate(_ notification: Notification) { store.flush() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
