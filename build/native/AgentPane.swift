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

final class AgentPane: NSViewController, NSTextFieldDelegate {
    let state: AppState

    private var allowSwitch: NSSwitch!
    private var statusDot: NSView!
    private var statusLabel: NSTextField!
    private var toastLabel: NSTextField!
    private var idLabel: NSTextField!
    private var codeLabel: NSTextField!
    private var eyeButton: NSButton!
    private var targetField: NSTextField!
    private var connectButton: NSButton!
    private var logCard: NSView!
    private var logToggle: NSButton!
    private var accIcon: NSTextField!
    private var logTextView: NSTextView!
    private var refreshTimer: Timer?
    private var toastTimer: Timer?
    private var codeVisible = true
    private var lastRunning = false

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

    deinit {
        refreshTimer?.invalidate()
        toastTimer?.invalidate()
    }

    private func divider() -> NSView {
        let line = NSView()
        line.wantsLayer = true
        line.layer?.backgroundColor = Theme.separator.cgColor
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return line
    }

    private func imageButton(_ symbol: String, _ action: Selector) -> NSButton {
        let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage(),
                         target: self, action: action)
        b.bezelStyle = .rounded
        b.isBordered = false
        b.contentTintColor = Theme.subtext
        b.widthAnchor.constraint(equalToConstant: 26).isActive = true
        b.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return b
    }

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

        // 本设备卡片
        let deviceCard = Theme.surfaceCard()
        deviceCard.translatesAutoresizingMaskIntoConstraints = false

        let cardTitle = Theme.label("本设备", size: 14, bold: true)
        allowSwitch = NSSwitch()
        allowSwitch.target = self
        allowSwitch.action = #selector(toggleAgent)
        allowSwitch.state = state.isAgentRunning ? .on : .off
        allowSwitch.widthAnchor.constraint(equalToConstant: 42).isActive = true
        let allowLabel = Theme.label("允许他人远程协助", size: 12, color: Theme.subtext)
        let headRow = hstack([cardTitle, spacer(), allowLabel, allowSwitch], spacing: 8)
        headRow.alignment = .centerY

        let idTitle = Theme.label("本设备 ID", size: 11, color: Theme.subtext)
        idLabel = Theme.label(state.formattedDeviceID, size: 26, bold: true, color: Theme.strongPlaceholder, mono: true)
        let idStack = vstack([idTitle, idLabel], spacing: 6)
        idStack.alignment = .leading
        idStack.widthAnchor.constraint(equalToConstant: 210).isActive = true

        let methodLabel = Theme.label("验证方式：", size: 11, color: Theme.subtext)
        let methodPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        methodPopup.addItems(withTitles: ["仅使用临时验证码"])
        methodPopup.font = NSFont.systemFont(ofSize: 11)
        methodPopup.contentTintColor = Theme.subtext
        methodPopup.isBordered = false
        methodPopup.widthAnchor.constraint(equalToConstant: 132).isActive = true
        let methodRow = hstack([methodLabel, methodPopup], spacing: 2)

        codeLabel = Theme.label(state.verificationCode, size: 26, bold: true, color: Theme.strongPlaceholder, mono: true)
        eyeButton = imageButton("eye", #selector(toggleCodeVisibility))
        let refreshButton = imageButton("arrow.clockwise", #selector(refreshCode))
        let copyButton = NSButton(title: "复制并分享", target: self, action: #selector(copyShare))
        copyButton.bezelStyle = .rounded
        copyButton.isBordered = false
        copyButton.font = NSFont.systemFont(ofSize: 11)
        copyButton.contentTintColor = Theme.subtext
        copyButton.attributedTitle = NSAttributedString(string: "复制并分享", attributes: [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: Theme.subtext,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
        ])
        let codeRow = hstack([codeLabel, eyeButton, refreshButton, spacer(), copyButton], spacing: 7)
        codeRow.alignment = .centerY
        let codeHint = Theme.label("每次远控结束刷新", size: 10, color: Theme.subtext)
        let codeStack = vstack([methodRow, codeRow, codeHint], spacing: 4)
        codeStack.alignment = .leading
        codeStack.widthAnchor.constraint(greaterThanOrEqualToConstant: 300).isActive = true

        let infoRow = hstack([idStack, codeStack], spacing: 16)
        infoRow.alignment = .top

        let deviceStack = vstack([headRow, divider(), infoRow], spacing: 18)
        deviceStack.alignment = .leading
        deviceCard.addSubview(deviceStack)
        NSLayoutConstraint.activate([
            deviceStack.topAnchor.constraint(equalTo: deviceCard.topAnchor, constant: 22),
            deviceStack.leadingAnchor.constraint(equalTo: deviceCard.leadingAnchor, constant: 20),
            deviceStack.trailingAnchor.constraint(equalTo: deviceCard.trailingAnchor, constant: -20),
            deviceStack.bottomAnchor.constraint(equalTo: deviceCard.bottomAnchor, constant: -22),
            headRow.leadingAnchor.constraint(equalTo: deviceStack.leadingAnchor),
            headRow.trailingAnchor.constraint(equalTo: deviceStack.trailingAnchor),
            infoRow.leadingAnchor.constraint(equalTo: deviceStack.leadingAnchor),
            infoRow.trailingAnchor.constraint(equalTo: deviceStack.trailingAnchor),
            codeStack.trailingAnchor.constraint(equalTo: deviceStack.trailingAnchor),
        ])

        // 远控伙伴设备卡片
        let partnerCard = Theme.surfaceCard()
        partnerCard.translatesAutoresizingMaskIntoConstraints = false
        let partnerTitle = Theme.label("远控伙伴设备", size: 14, bold: true)
        let partnerHint = Theme.label("通过其他设备的【设备 ID】及【设备验证码】启动远程控制", size: 11, color: Theme.subtext)
        let partnerHead = vstack([partnerTitle, partnerHint], spacing: 5)
        partnerHead.alignment = .leading

        let targetLabel = Theme.label("伙伴的设备 ID", size: 11, color: Theme.subtext)
        targetField = NSTextField(string: "")
        targetField.placeholderString = "请输入设备 ID"
        targetField.font = NSFont.systemFont(ofSize: 13)
        targetField.textColor = Theme.text
        targetField.bezelStyle = .roundedBezel
        targetField.widthAnchor.constraint(equalToConstant: 168).isActive = true
        targetField.heightAnchor.constraint(equalToConstant: 28).isActive = true
        targetField.delegate = self

        connectButton = NSButton(title: "连接", target: self, action: #selector(connectPartner))
        connectButton.bezelStyle = .rounded
        connectButton.isBordered = false
        connectButton.wantsLayer = true
        connectButton.layer?.backgroundColor = Theme.disabledButton.cgColor
        connectButton.layer?.cornerRadius = 6
        connectButton.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        connectButton.contentTintColor = Theme.subtext
        connectButton.widthAnchor.constraint(equalToConstant: 80).isActive = true
        connectButton.heightAnchor.constraint(equalToConstant: 28).isActive = true
        connectButton.isEnabled = false
        let formGap = NSView()
        formGap.widthAnchor.constraint(equalToConstant: 46).isActive = true
        let formRow = hstack([targetField, formGap, connectButton], spacing: 12)

        let partnerStack = vstack([partnerHead, divider(), targetLabel, formRow], spacing: 16)
        partnerStack.alignment = .leading
        partnerCard.addSubview(partnerStack)
        NSLayoutConstraint.activate([
            partnerStack.topAnchor.constraint(equalTo: partnerCard.topAnchor, constant: 20),
            partnerStack.leadingAnchor.constraint(equalTo: partnerCard.leadingAnchor, constant: 20),
            partnerStack.trailingAnchor.constraint(equalTo: partnerCard.trailingAnchor, constant: -20),
            partnerStack.bottomAnchor.constraint(equalTo: partnerCard.bottomAnchor, constant: -20),
            partnerHead.leadingAnchor.constraint(equalTo: partnerStack.leadingAnchor),
            partnerHead.trailingAnchor.constraint(equalTo: partnerStack.trailingAnchor),
            formRow.leadingAnchor.constraint(equalTo: partnerStack.leadingAnchor),
        ])

        // 底部：运行状态 + 可折叠的权限/日志
        statusDot = NSView()
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 5
        statusDot.layer?.backgroundColor = Theme.orange.cgColor
        NSLayoutConstraint.activate([
            statusDot.widthAnchor.constraint(equalToConstant: 10),
            statusDot.heightAnchor.constraint(equalToConstant: 10),
        ])
        statusLabel = Theme.label("未运行", size: 11, color: Theme.subtext)
        toastLabel = Theme.label("", size: 11, color: Theme.accent)
        logToggle = NSButton(title: "运行日志与权限 ▾", target: self, action: #selector(toggleLog))
        logToggle.bezelStyle = .rounded
        logToggle.isBordered = false
        logToggle.font = NSFont.systemFont(ofSize: 11)
        logToggle.contentTintColor = Theme.subtext
        let footRow = hstack([statusDot, statusLabel, toastLabel, spacer(), logToggle], spacing: 6)
        footRow.alignment = .centerY

        logCard = Theme.cardView()
        logCard.isHidden = true
        logCard.translatesAutoresizingMaskIntoConstraints = false
        accIcon = Theme.label("●", size: 12, color: Theme.orange)
        let accText = Theme.label("辅助功能 · 用于接收键鼠操作", size: 11, color: Theme.subtext)
        let accBtn = Theme.button("去设置", target: self, action: #selector(openAcc))
        let accRow = hstack([accIcon, accText, spacer(), accBtn])
        let scIcon = Theme.label("●", size: 12, color: Theme.orange)
        let scText = Theme.label("屏幕录制 · 用于采集本机画面", size: 11, color: Theme.subtext)
        let scBtn = Theme.button("去设置", target: self, action: #selector(openScreen))
        let scRow = hstack([scIcon, scText, spacer(), scBtn])

        let logScroll = NSScrollView()
        logScroll.hasVerticalScroller = true
        logScroll.drawsBackground = false
        logScroll.translatesAutoresizingMaskIntoConstraints = false
        logTextView = NSTextView()
        logTextView.isEditable = false
        logTextView.isSelectable = true
        logTextView.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
        logTextView.textColor = Theme.subtext
        logTextView.backgroundColor = NSColor.white.withAlphaComponent(0.8)
        logTextView.autoresizingMask = [.width]
        logScroll.documentView = logTextView
        let logStack = vstack([accRow, scRow, logScroll], spacing: 8)
        logStack.alignment = .leading
        logCard.addSubview(logStack)
        NSLayoutConstraint.activate([
            logStack.topAnchor.constraint(equalTo: logCard.topAnchor, constant: 14),
            logStack.leadingAnchor.constraint(equalTo: logCard.leadingAnchor, constant: 18),
            logStack.trailingAnchor.constraint(equalTo: logCard.trailingAnchor, constant: -18),
            logStack.bottomAnchor.constraint(equalTo: logCard.bottomAnchor, constant: -14),
            accRow.leadingAnchor.constraint(equalTo: logStack.leadingAnchor),
            accRow.trailingAnchor.constraint(equalTo: logStack.trailingAnchor),
            scRow.leadingAnchor.constraint(equalTo: logStack.leadingAnchor),
            scRow.trailingAnchor.constraint(equalTo: logStack.trailingAnchor),
            logScroll.widthAnchor.constraint(equalTo: logStack.widthAnchor),
            logScroll.heightAnchor.constraint(equalToConstant: 110),
        ])

        let mainStack = vstack([deviceCard, partnerCard, footRow, logCard], spacing: 14)
        mainStack.alignment = .leading
        let content = NSView()
        content.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = content
        content.addSubview(mainStack)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: scroll.topAnchor),
            content.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            content.heightAnchor.constraint(greaterThanOrEqualTo: scroll.heightAnchor),
            mainStack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            mainStack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 40),
            mainStack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -40),
            mainStack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -20),
            deviceCard.leadingAnchor.constraint(equalTo: mainStack.leadingAnchor),
            deviceCard.trailingAnchor.constraint(equalTo: mainStack.trailingAnchor),
            partnerCard.leadingAnchor.constraint(equalTo: mainStack.leadingAnchor),
            partnerCard.trailingAnchor.constraint(equalTo: mainStack.trailingAnchor),
            logCard.leadingAnchor.constraint(equalTo: mainStack.leadingAnchor),
            logCard.trailingAnchor.constraint(equalTo: mainStack.trailingAnchor),
            footRow.trailingAnchor.constraint(equalTo: mainStack.trailingAnchor),
        ])
    }

    // MARK: - 交互

    @objc private func toggleAgent() { state.toggleAgent() }

    @objc private func toggleCodeVisibility() {
        codeVisible.toggle()
        eyeButton.image = NSImage(systemSymbolName: codeVisible ? "eye" : "eye.slash",
                                 accessibilityDescription: nil)
        updateCodeLabel()
    }

    @objc private func refreshCode() {
        state.refreshVerificationCode()
        updateCodeLabel()
        showToast("验证码已刷新")
    }

    @objc private func copyShare() {
        state.copyShareText()
        showToast("设备 ID 与验证码已复制")
    }

    func controlTextDidChange(_ obj: Notification) {
        let text = targetField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        connectButton.isEnabled = !text.isEmpty
        connectButton.layer?.backgroundColor = (connectButton.isEnabled ? Theme.accent : Theme.disabledButton).cgColor
        connectButton.contentTintColor = connectButton.isEnabled ? .white : Theme.subtext
    }

    @objc private func connectPartner() {
        let id = targetField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return }
        NotificationCenter.default.post(name: .godeskConnectTarget, object: id)
        showToast("正在打开主控台…")
    }

    @objc private func toggleLog() {
        logCard.isHidden.toggle()
        logToggle.title = logCard.isHidden ? "运行日志与权限 ▾" : "运行日志与权限 ▴"
    }

    @objc private func openAcc() { state.openAccessibilitySettings() }
    @objc private func openScreen() { state.openScreenCaptureSettings() }

    // MARK: - 状态同步

    private func updateCodeLabel() {
        codeLabel.stringValue = codeVisible ? state.verificationCode : String(repeating: "•", count: 8)
    }

    private func updateStatus(_ running: Bool) {
        lastRunning = running
        allowSwitch?.state = running ? .on : .off
        statusDot?.layer?.backgroundColor = (running ? Theme.green : Theme.orange).cgColor
        statusLabel?.stringValue = running ? "正在运行 · 可被连接" : "未运行"
        updateCodeLabel()
    }

    private func refreshPermissions() {
        let ok = state.accessibilityTrusted()
        accIcon?.stringValue = ok ? "✓" : "●"
        accIcon?.textColor = ok ? Theme.green : Theme.orange
    }

    private func appendLog(_ line: String) {
        let attr = NSAttributedString(string: line + "\n", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: Theme.subtext
        ])
        logTextView?.textStorage?.append(attr)
        logTextView?.scrollToEndOfDocument(nil)
    }

    private func showToast(_ text: String) {
        toastLabel.stringValue = text
        toastTimer?.invalidate()
        toastTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in
            self?.toastLabel.stringValue = ""
        }
    }
}
