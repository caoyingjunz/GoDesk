import AppKit
import WebKit

final class ControllerPane: NSViewController, WKNavigationDelegate {
    let state: AppState
    private var webView: WKWebView!
    private var pendingTarget: String?
    private var targetApplied = false

    init(state: AppState) {
        self.state = state
        super.init(nibName: nil, bundle: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(acceptTarget(_:)),
                                               name: .godeskConnectTarget, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func loadView() {
        view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = Theme.bg.cgColor
        build()
    }

    private func build() {
        let subtitle = Theme.label("输入被控端设备 ID，查看并控制远程画面", size: 13, color: Theme.subtext)

        let openBtn = NSButton(title: "在浏览器打开", target: self, action: #selector(openBrowser))
        openBtn.bezelStyle = .rounded
        openBtn.font = NSFont.systemFont(ofSize: 13, weight: .medium)

        let header = hstack([spacer(), openBtn])

        let config = WKWebViewConfiguration()
        config.allowsAirPlayForMediaPlayback = false
        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.translatesAutoresizingMaskIntoConstraints = false
        if let url = URL(string: state.consoleURL) {
            webView.load(URLRequest(url: url))
        }

        let mainStack = vstack([header, subtitle, webView], spacing: 14)
        mainStack.alignment = .leading
        view.addSubview(mainStack)
        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: view.topAnchor, constant: 24),
            mainStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            mainStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            mainStack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -24),
            header.trailingAnchor.constraint(equalTo: mainStack.trailingAnchor),
            webView.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            webView.heightAnchor.constraint(greaterThanOrEqualToConstant: 300),
        ])
    }

    // 从「远控伙伴设备」传入设备 ID 后，填入控制台并触发连接。
    @objc private func acceptTarget(_ note: Notification) {
        pendingTarget = note.object as? String
        targetApplied = false
        applyPendingTarget()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        applyPendingTarget()
    }

    private func applyPendingTarget() {
        guard let id = pendingTarget, !targetApplied else { return }
        let escaped = id.replacingOccurrences(of: "\\", with: "\\\\")
                       .replacingOccurrences(of: "'", with: "\\'")
        let js = "var t=document.getElementById('target'); if(t){t.value='\(escaped)';" +
                 " var b=document.getElementById('connectBtn'); if(b){b.click();} true;} else {false;}"
        webView.evaluateJavaScript(js) { [weak self] result, _ in
            if let ok = result as? Bool, ok { self?.targetApplied = true }
        }
    }

    @objc private func openBrowser() {
        if let url = URL(string: state.consoleURL) {
            NSWorkspace.shared.open(url)
        }
    }
}
