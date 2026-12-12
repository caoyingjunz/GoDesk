import AppKit

// 便捷纵向/横向堆叠
func vstack(_ views: [NSView], spacing: CGFloat = 12) -> NSStackView {
    let s = NSStackView(views: views)
    s.orientation = .vertical
    s.alignment = .leading
    s.spacing = spacing
    s.translatesAutoresizingMaskIntoConstraints = false
    return s
}
func hstack(_ views: [NSView], spacing: CGFloat = 10) -> NSStackView {
    let s = NSStackView(views: views)
    s.orientation = .horizontal
    s.alignment = .centerY
    s.spacing = spacing
    s.translatesAutoresizingMaskIntoConstraints = false
    return s
}
func spacer() -> NSView {
    let v = NSView()
    v.setContentHuggingPriority(.defaultLow, for: .horizontal)
    v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return v
}

final class AgentPane: NSViewController {
    let state: AppState
    private var statusDot: NSView!
    private var statusLabel: NSTextField!
    private var toggleButton: NSButton!
    private var idLabel: NSTextField!
    private var accIcon: NSTextField!
    private var logTextView: NSTextView!
    private var refreshTimer: Timer?

    init(state: AppState) {
        self.state = state
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = Theme.bg.cgColor
        build()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        state.onLog = { [weak self] line in self?.appendLog(line) }
        state.onAgentState = { [weak self] running in self?.updateStatus(running) }
        updateStatus(state.isAgentRunning)
        refreshPermissions()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.refreshPermissions()
        }
    }

    deinit { refreshTimer?.invalidate() }

    private func build() {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        let title = Theme.label("被控端", size: 28, bold: true)
        let subtitle = Theme.label("让别人通过设备 ID 连接并控制这台 Mac", size: 13, color: Theme.subtext)

        // 状态卡片
        let statusCard = Theme.cardView()
        statusDot = NSView()
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 6
        statusDot.layer?.backgroundColor = Theme.orange.cgColor
        NSLayoutConstraint.activate([
            statusDot.widthAnchor.constraint(equalToConstant: 12),
            statusDot.heightAnchor.constraint(equalToConstant: 12),
        ])
        statusLabel = Theme.label("未运行", size: 15, bold: true)
        toggleButton = Theme.button("启动被控", target: self, action: #selector(toggleAgent))
        toggleButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 104).isActive = true
        let statusRow = hstack([statusDot, statusLabel, spacer(), toggleButton])
        statusRow.alignment = .centerY

        idLabel = Theme.label(state.deviceID, size: 30, bold: true, mono: true)
        let copyBtn = Theme.button("复制", target: self, action: #selector(copyID))
        let idRow = hstack([idLabel, spacer(), copyBtn])
        idRow.alignment = .centerY
        let idTitle = Theme.label("本机设备 ID", size: 11, color: Theme.subtext)
        let idHint = Theme.label("在控制端输入这个 ID 即可连接到本机", size: 11, color: Theme.subtext)
        let statusStack = vstack([statusRow, idTitle, idRow, idHint], spacing: 8)
        statusStack.alignment = .leading
        statusCard.addSubview(statusStack)
        NSLayoutConstraint.activate([
            statusStack.topAnchor.constraint(equalTo: statusCard.topAnchor, constant: 18),
            statusStack.leadingAnchor.constraint(equalTo: statusCard.leadingAnchor, constant: 18),
            statusStack.trailingAnchor.constraint(equalTo: statusCard.trailingAnchor, constant: -18),
            statusStack.bottomAnchor.constraint(equalTo: statusCard.bottomAnchor, constant: -18),
        ])

        // 权限卡片
        let permCard = Theme.cardView()
        let permTitle = Theme.label("系统权限", size: 14, bold: true)
        accIcon = Theme.label("●", size: 13, color: Theme.orange)
        let accLabel = Theme.label("辅助功能 · 用于接收键鼠操作", size: 12, color: Theme.subtext)
        let accBtn = Theme.button("去设置", target: self, action: #selector(openAcc))
        let accRow = hstack([accIcon, accLabel, spacer(), accBtn])
        let scIcon = Theme.label("●", size: 13, color: Theme.orange)
        let scLabel = Theme.label("屏幕录制 · 用于采集本机画面", size: 12, color: Theme.subtext)
        let scBtn = Theme.button("去设置", target: self, action: #selector(openScreen))
        let scRow = hstack([scIcon, scLabel, spacer(), scBtn])
        let permHint = Theme.label("首次运行请在系统设置中授权，然后重新启动被控端。", size: 11, color: Theme.subtext)
        let permStack = vstack([permTitle, accRow, scRow, permHint], spacing: 10)
        permStack.alignment = .leading
        permCard.addSubview(permStack)
        NSLayoutConstraint.activate([
            permStack.topAnchor.constraint(equalTo: permCard.topAnchor, constant: 16),
            permStack.leadingAnchor.constraint(equalTo: permCard.leadingAnchor, constant: 18),
            permStack.trailingAnchor.constraint(equalTo: permCard.trailingAnchor, constant: -18),
            permStack.bottomAnchor.constraint(equalTo: permCard.bottomAnchor, constant: -16),
            accRow.leadingAnchor.constraint(equalTo: permStack.leadingAnchor),
            accRow.trailingAnchor.constraint(equalTo: permStack.trailingAnchor),
            scRow.leadingAnchor.constraint(equalTo: permStack.leadingAnchor),
            scRow.trailingAnchor.constraint(equalTo: permStack.trailingAnchor),
        ])

        // 日志卡片
        let logCard = Theme.cardView()
        let logTitle = Theme.label("运行日志", size: 14, bold: true)
        let clearBtn = Theme.button("清空", target: self, action: #selector(clearLog))
        let logHead = hstack([logTitle, spacer(), clearBtn])
        let logScroll = NSScrollView()
        logScroll.hasVerticalScroller = true
        logScroll.drawsBackground = false
        logScroll.translatesAutoresizingMaskIntoConstraints = false
        logTextView = NSTextView()
        logTextView.isEditable = false
        logTextView.isSelectable = true
        logTextView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        logTextView.textColor = Theme.subtext
        logTextView.backgroundColor = NSColor.black.withAlphaComponent(0.5)
        logTextView.autoresizingMask = [.width]
        logScroll.documentView = logTextView
        let logStack = vstack([logHead, logScroll], spacing: 10)
        logStack.alignment = .leading
        logCard.addSubview(logStack)
        NSLayoutConstraint.activate([
            logStack.topAnchor.constraint(equalTo: logCard.topAnchor, constant: 16),
            logStack.leadingAnchor.constraint(equalTo: logCard.leadingAnchor, constant: 18),
            logStack.trailingAnchor.constraint(equalTo: logCard.trailingAnchor, constant: -18),
            logStack.bottomAnchor.constraint(equalTo: logCard.bottomAnchor, constant: -16),
            logHead.trailingAnchor.constraint(equalTo: logStack.trailingAnchor),
            logScroll.widthAnchor.constraint(equalTo: logStack.widthAnchor),
            logScroll.heightAnchor.constraint(equalToConstant: 170),
        ])

        let mainStack = vstack([title, subtitle, statusCard, permCard, logCard], spacing: 16)
        mainStack.alignment = .leading
        scroll.documentView = mainStack
        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 24),
            mainStack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: 24),
            mainStack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: -24),
            mainStack.bottomAnchor.constraint(lessThanOrEqualTo: scroll.bottomAnchor, constant: -24),
            statusCard.leadingAnchor.constraint(equalTo: mainStack.leadingAnchor),
            statusCard.trailingAnchor.constraint(equalTo: mainStack.trailingAnchor),
            permCard.leadingAnchor.constraint(equalTo: mainStack.leadingAnchor),
            permCard.trailingAnchor.constraint(equalTo: mainStack.trailingAnchor),
            logCard.leadingAnchor.constraint(equalTo: mainStack.leadingAnchor),
            logCard.trailingAnchor.constraint(equalTo: mainStack.trailingAnchor),
        ])
    }

    @objc private func toggleAgent() { state.toggleAgent() }
    @objc private func copyID() { state.copyDeviceID() }
    @objc private func openAcc() { state.openAccessibilitySettings() }
    @objc private func openScreen() { state.openScreenCaptureSettings() }
    @objc private func clearLog() { logTextView.string = "" }

    private func updateStatus(_ running: Bool) {
        statusDot.layer?.backgroundColor = (running ? Theme.green : Theme.orange).cgColor
        statusLabel.stringValue = running ? "正在运行 · 可被连接" : "未运行"
        statusLabel.textColor = running ? Theme.green : Theme.text
        toggleButton.title = running ? "停止被控" : "启动被控"
        toggleButton.bezelColor = running ? Theme.red : Theme.accent
    }

    private func refreshPermissions() {
        let ok = state.accessibilityTrusted()
        accIcon.stringValue = ok ? "✓" : "●"
        accIcon.textColor = ok ? Theme.green : Theme.orange
    }

    private func appendLog(_ line: String) {
        let attr = NSAttributedString(string: line + "\n", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: Theme.subtext
        ])
        logTextView.textStorage?.append(attr)
        logTextView.scrollToEndOfDocument(nil)
    }
}
