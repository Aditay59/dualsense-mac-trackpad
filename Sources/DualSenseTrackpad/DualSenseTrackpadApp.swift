import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep app strictly as a clean menu bar utility (no dock icon)
        NSApp.setActivationPolicy(.accessory)
    }
}

@main
struct DualSenseTrackpadApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var settings: AppSettings
    @StateObject private var permissions: PermissionsManager
    @StateObject private var manager: DualSenseManager

    init() {
        let s = AppSettings()
        let p = PermissionsManager()
        let m = DualSenseManager(settings: s)
        _settings = StateObject(wrappedValue: s)
        _permissions = StateObject(wrappedValue: p)
        _manager = StateObject(wrappedValue: m)
        m.start()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(manager: manager, settings: settings, permissions: permissions)
        } label: {
            Image(systemName: menuBarIconName)
        }
        .menuBarExtraStyle(.window)

        Window("DualSense Trackpad Settings", id: "settings") {
            SettingsView(manager: manager, settings: settings, permissions: permissions)
        }
        .windowResizability(.contentSize)
    }

    private var menuBarIconName: String {
        if !manager.isConnected { return "gamecontroller" }
        return settings.isEnabled ? "rectangle.and.hand.point.up.left.fill" : "pause.circle"
    }
}
