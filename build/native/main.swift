import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    let state = AppState()
    private var window: NSWindow!
    private var segmented: NSSegmentedControl!
    private var panes: [NSViewController] = []
    private var statusItem: NSStatusItem!
    private var statusMenu: NSMenu!

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenuBar()
        buildWindow()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false // 菜单栏常驻
    }

    private func buildMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = statusItem.button {
            btn.image = NSImage(systemSymbolName: "desktopcomputer", accessibilityDescription: "GoDesk")
            btn.image?.isTemplate = true
            btn.toolTip = "GoDesk 远程桌面"
        }
        statusMenu = NSMenu()
        let status = NSMenuItem(title: "GoDesk 远程桌面", action: nil, keyEquivalent: "")
        status.isEnabled = false
        statusMenu.addItem(status)
        statusMenu.addItem(NSMenuItem.separator())
        statusMenu.addItem(withTitle: "打开主窗口", action: #selector(showWindow), keyEquivalent: "")
        let toggle = NSMenuItem(title: "启动被控", action: #selector(toggleAgent), keyEquivalent: "")
        toggle.tag = 100
        statusMenu.addItem(toggle)
        statusMenu.addItem(withTitle: "复制设备 ID", action: #selector(copyID), keyEquivalent: "")
        statusMenu.addItem(NSMenuItem.separator())
        statusMenu.addItem(withTitle: "退出", action: #selector(quit), keyEquivalent: "q")
        statusMenu.items.forEach { $0.target = self }
        statusItem.menu = statusMenu
        state.onAgentState = { [weak self] running in
            self?.syncStatusMenu()
        }
    }

    @objc private func syncStatusMenu() {
        if let item = statusMenu.item(withTag: 100) {
            item.title = state.isAgentRunning ? "停止被控" : "启动被控"
        }
        if let btn = statusItem.button {
            let name = state.isAgentRunning ? "desktopcomputer" : "desktopcomputer"
            btn.image = NSImage(systemSymbolName: name, accessibilityDescription: "GoDesk")
            btn.image?.isTemplate = true
            btn.contentTintColor = state.isAgentRunning ? Theme.green : .controlTextColor
        }
    }

    private func buildWindow() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "GoDesk 远程桌面"
        window.minSize = NSSize(width: 860, height: 560)
        window.center()
        window.isMovableByWindowBackground = true

        // 顶部标题栏区
        let brandIcon = NSImageView()
        if let img = NSImage(systemSymbolName: "desktopcomputer", accessibilityDescription: nil) {
            brandIcon.image = img
            brandIcon.contentTintColor = Theme.accent
        }
        brandIcon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            brandIcon.widthAnchor.constraint(equalToConstant: 22),
            brandIcon.heightAnchor.constraint(equalToConstant: 22),
        ])
        let brandTitle = Theme.label("GoDesk", size: 15, bold: true)
        let brand = hstack([brandIcon, brandTitle, spacer()])

        var paneArg = ProcessInfo.processInfo.environment["GODESK_PANE"] ?? ""
        if paneArg.isEmpty, let f = try? String(contentsOfFile: "/tmp/godesk_pane", encoding: .utf8) {
            paneArg = f.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if paneArg.isEmpty { paneArg = "agent" }
        let initialIdx = paneArg == "controller" ? 1 : (paneArg == "settings" ? 2 : 0)
        segmented = NSSegmentedControl(labels: ["被控端", "主控台", "设置"], trackingMode: .selectOne, target: self, action: #selector(segmentChanged))
        segmented.selectedSegment = initialIdx
        segmented.segmentStyle = .rounded
        segmented.widthAnchor.constraint(equalToConstant: 240).isActive = true

        let toolbar = hstack([brand, segmented])
        toolbar.alignment = .centerY

        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = Theme.bg.cgColor
        container.translatesAutoresizingMaskIntoConstraints = false

        panes = [
            AgentPane(state: state),
            ControllerPane(state: state),
            SettingsPane(state: state),
        ]

        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = Theme.panel.cgColor
        let mainStack = vstack([toolbar, container], spacing: 0)
        mainStack.alignment = .leading
        root.addSubview(mainStack)
        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: root.topAnchor, constant: 8),
            mainStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            mainStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            mainStack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -8),
            toolbar.trailingAnchor.constraint(equalTo: mainStack.trailingAnchor),
            container.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            container.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: 8),
            container.bottomAnchor.constraint(equalTo: mainStack.bottomAnchor),
        ])

        for (i, pane) in panes.enumerated() {
            pane.view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(pane.view)
            NSLayoutConstraint.activate([
                pane.view.topAnchor.constraint(equalTo: container.topAnchor),
                pane.view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                pane.view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                pane.view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
            pane.view.isHidden = (i != initialIdx)
        }

        window.contentView = root
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func segmentChanged() {
        let idx = segmented.selectedSegment
        for (i, pane) in panes.enumerated() {
            pane.view.isHidden = (i != idx)
        }
    }

    @objc private func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleAgent() { state.toggleAgent() }
    @objc private func copyID() { state.copyDeviceID() }
    @objc private func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
