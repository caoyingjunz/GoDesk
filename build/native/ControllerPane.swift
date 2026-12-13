import AppKit
import WebKit

final class ControllerPane: NSViewController {
    let state: AppState
    private var webView: WKWebView!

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

    private func build() {
        let title = Theme.label("主控台", size: 28, bold: true)
        let subtitle = Theme.label("输入被控端设备 ID，查看并控制远程画面", size: 13, color: Theme.subtext)

        let openBtn = NSButton(title: "在浏览器打开", target: self, action: #selector(openBrowser))
        openBtn.bezelStyle = .rounded
        openBtn.font = NSFont.systemFont(ofSize: 13, weight: .medium)

        let header = hstack([title, spacer(), openBtn])
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: header.topAnchor),
        ])

        let config = WKWebViewConfiguration()
        config.allowsAirPlayForMediaPlayback = false
        webView = WKWebView(frame: .zero, configuration: config)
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

    @objc private func openBrowser() {
        if let url = URL(string: state.consoleURL) {
            NSWorkspace.shared.open(url)
        }
    }
}
