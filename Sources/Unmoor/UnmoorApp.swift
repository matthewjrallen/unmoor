import AppKit
import SwiftUI
import ServiceManagement

@main @MainActor enum UnmoorApp {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor private final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let preferences = Preferences()
    private lazy var model = AppModel(preferences: preferences)
    private let updater = Updater()
    private let popover = NSPopover()
    private var status: NSStatusItem?
    private var settings: NSWindow?
    private var report: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        updater.start(model: model)
        model.openScan = { [weak self] result in self?.showScan(result) }
        model.openOutcomes = { [weak self] outcomes in self?.showOutcomes(outcomes) }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status?.button?.image = NSImage(systemSymbolName: "eject.fill", accessibilityDescription: "Unmoor")
        status?.button?.image?.isTemplate = true
        status?.button?.toolTip = "Unmoor"
        status?.button?.target = self
        status?.button?.action = #selector(togglePopover)
        status?.button?.setAccessibilityLabel("Unmoor")
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: MenuView(
            model: model, updater: updater, settings: { [weak self] in self?.showSettings() },
            close: { [weak self] in self?.popover.close() }
        ))
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model.busy ? .terminateCancel : .terminateNow
    }

    @objc private func togglePopover() {
        if popover.isShown { popover.performClose(nil); return }
        guard let button = status?.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) { status?.button?.highlight(false) }
    func popoverDidShow(_ notification: Notification) { status?.button?.highlight(true) }

    private func makeWindow<Content: View>(_ title: String, content: Content, size: NSSize, resizable: Bool) -> NSWindow {
        var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
        if resizable { style.insert(.resizable) }
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: style,
                              backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: content)
        window.setContentSize(size)
        window.center()
        return window
    }

    private func showSettings() {
        popover.close()
        if settings == nil {
            settings = makeWindow("Unmoor Settings", content: SettingsView(model: model, preferences: preferences, updater: updater),
                                  size: NSSize(width: 570, height: 565), resizable: false)
        }
        preferences.loginStatus = SMAppService.mainApp.status
        settings?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func showScan(_ result: ScanResult) {
        popover.close()
        report?.close()
        report = makeWindow("Unmoor Scan Results", content: ScanResultsView(model: model, result: result, close: { [weak self] in
            self?.report?.close()
        }), size: NSSize(width: 650, height: 545), resizable: true)
        report?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func showOutcomes(_ outcomes: [Outcome]) {
        popover.close()
        report?.close()
        report = makeWindow("Unmoor Operation Results", content: OutcomeView(outcomes: outcomes),
                            size: NSSize(width: 620, height: 410), resizable: true)
        report?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}
