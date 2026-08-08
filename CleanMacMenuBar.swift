import Cocoa

final class MenuBarController: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var appRoot: String = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        appRoot = Bundle.main.resourcePath ?? FileManager.default.currentDirectoryPath
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.title = "🧹"
            button.toolTip = "CleanMac"
        }
        rebuildMenu()
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        let title = NSMenuItem(title: "CleanMac", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Open Cleanup TUI", action: #selector(openTUI), keyEquivalent: "o"))
        menu.addItem(NSMenuItem(title: "View Last Report", action: #selector(viewReport), keyEquivalent: "v"))
        menu.addItem(NSMenuItem(title: "Run Safe Cleanup Now", action: #selector(runCleanup), keyEquivalent: "r"))
        menu.addItem(.separator())
        let auto = NSMenuItem(title: "Auto-start + weekly cleanup enabled", action: nil, keyEquivalent: "")
        auto.state = .on
        auto.isEnabled = false
        menu.addItem(auto)
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    @objc private func openTUI() {
        let tui = "\(appRoot)/cleanmac_tui.py"
        let escaped = tui.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let command = "python3 \"\(escaped)\""
        let appleScriptCommand = command.replacingOccurrences(of: "\"", with: "\\\"")
        let script = "tell application \"Terminal\" to do script \"\(appleScriptCommand)\""
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        try? process.run()
    }

    @objc private func runCleanup() {
        let script = "\(appRoot)/cleanmac-weekly.sh"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script, "--force"]
        try? process.run()
        let notification = NSUserNotification()
        notification.title = "CleanMac"
        notification.informativeText = "Safe cleanup started in the background."
        NSUserNotificationCenter.default.deliver(notification)
    }

    @objc private func viewReport() {
        let report = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/CleanMac/reports/last-report.md")
        if FileManager.default.fileExists(atPath: report.path) {
            NSWorkspace.shared.open(report)
        } else {
            openTUI()
        }
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }
}

let application = NSApplication.shared
let delegate = MenuBarController()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
