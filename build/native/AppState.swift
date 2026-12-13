import Foundation
import AppKit
import ApplicationServices

final class AppState: NSObject {
    var deviceID: String
    var signalURL: String
    var consoleURL: String
    var fps: Int
    var codec: String
    var capture: String
    var token: String
    var isAgentRunning = false
    var logs: [String] = []
    // 临时设备验证码：每次远控结束或手动刷新后更新。
    private(set) var verificationCode: String

    // 界面展示用的分组设备 ID，例如 265 607 314。
    var formattedDeviceID: String {
        let raw = deviceID.trimmingCharacters(in: .whitespaces)
        guard raw.count == 9, raw.allSatisfy({ $0.isNumber }) else { return raw }
        let a = raw.index(raw.startIndex, offsetBy: 3)
        let b = raw.index(a, offsetBy: 3)
        return "\(raw[..<a]) \(raw[a..<b]) \(raw[b...])"
    }

    private static func makeVerificationCode() -> String {
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return String((0..<8).map { _ in chars.randomElement()! })
    }

    var onLog: ((String) -> Void)?
    var onAgentState: ((Bool) -> Void)?
    // 供菜单栏等独立组件监听，不与 pane 的回调互相覆盖。
    var onAgentStateExtra: ((Bool) -> Void)?

    private func notifyAgentState(_ running: Bool) {
        if !running { refreshVerificationCode() }
        onAgentState?(running)
        onAgentStateExtra?(running)
    }

    func refreshVerificationCode() {
        verificationCode = Self.makeVerificationCode()
    }

    private var process: Process?
    private var outputPipe: Pipe?
    private var services: [Process] = []

    override init() {
        let d = UserDefaults.standard
        let savedID = d.string(forKey: "deviceID") ?? ""
        if savedID.isEmpty || savedID == "mac-desk" {
            // 旧版默认 ID 迁移为九位设备号，与远程协助界面保持一致；之后固定使用保存值。
            let generated = String(100_000_000 + abs(UUID().uuidString.hashValue) % 900_000_000)
            self.deviceID = generated
            d.set(generated, forKey: "deviceID")
        } else {
            self.deviceID = savedID
        }
        self.verificationCode = Self.makeVerificationCode()
        // 默认使用本机信令与控制台，避免未经确认就把屏幕交给第三方服务器。
        self.signalURL = d.string(forKey: "signalURL") ?? "ws://127.0.0.1:9000/signal"
        self.consoleURL = d.string(forKey: "consoleURL") ?? "http://127.0.0.1:8080/"
        let f = d.integer(forKey: "fps")
        self.fps = f == 0 ? 30 : f
        self.codec = d.string(forKey: "codec") ?? "jpeg"
        self.capture = d.string(forKey: "capture") ?? "screen"
        self.token = d.string(forKey: "token") ?? ""
    }

    func saveSettings() {
        let d = UserDefaults.standard
        d.set(deviceID, forKey: "deviceID")
        d.set(signalURL, forKey: "signalURL")
        d.set(consoleURL, forKey: "consoleURL")
        d.set(fps, forKey: "fps")
        d.set(codec, forKey: "codec")
        d.set(capture, forKey: "capture")
        d.set(token, forKey: "token")
    }

    // 本机信令/控制台随 App 启动；端口被占用时子进程会自行退出，不影响已有服务。
    func startLocalServices() {
        guard signalURL.contains("127.0.0.1") || signalURL.contains("localhost") else { return }
        spawnService("godesk-signald", ["-addr", "127.0.0.1:9000"])
        spawnService("godesk-web", ["-addr", "127.0.0.1:8080", "-signal", signalURL])
    }

    func stopLocalServices() {
        for p in services { p.terminate() }
        services.removeAll()
    }

    private func spawnService(_ name: String, _ args: [String]) {
        guard let exe = Bundle.main.url(forAuxiliaryExecutable: name) else {
            appendLog("错误：找不到本地组件 \(name)")
            return
        }
        let p = Process()
        p.executableURL = exe
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            DispatchQueue.main.async { self?.appendLog("[\(name)] \(text)") }
        }
        do {
            try p.run()
            services.append(p)
        } catch {
            appendLog("启动 \(name) 失败：\(error.localizedDescription)")
        }
    }

    func startAgent() {
        guard process == nil else { return }
        guard let exe = Bundle.main.url(forAuxiliaryExecutable: "godesk-agent") else {
            appendLog("错误：找不到被控端组件 godesk-agent")
            return
        }
        let p = Process()
        p.executableURL = exe
        var args = ["-signal", signalURL, "-id", deviceID, "-fps", "\(fps)", "-codec", codec, "-capture", capture]
        if !token.trimmingCharacters(in: .whitespaces).isEmpty {
            args += ["-token", token]
        }
        p.arguments = args

        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            DispatchQueue.main.async { self?.appendLog(text) }
        }
        p.terminationHandler = { [weak self] proc in
            DispatchQueue.main.async {
                self?.isAgentRunning = false
                self?.process = nil
                self?.outputPipe = nil
                self?.notifyAgentState(false)
                self?.appendLog("被控端已停止（退出码 \(proc.terminationStatus)）")
            }
        }
        do {
            try p.run()
            process = p
            outputPipe = pipe
            isAgentRunning = true
            notifyAgentState(true)
            appendLog("被控端已启动  设备ID=\(deviceID)  采集=\(capture)  编码=\(codec)")
        } catch {
            appendLog("启动失败：\(error.localizedDescription)")
        }
    }

    func stopAgent() {
        guard let p = process else { return }
        p.terminate()
        process = nil
        outputPipe?.fileHandleForReading.readabilityHandler = nil
        outputPipe = nil
        isAgentRunning = false
        notifyAgentState(false)
        appendLog("已发送停止指令")
    }

    func toggleAgent() {
        if isAgentRunning { stopAgent() } else { startAgent() }
    }

    func accessibilityTrusted() -> Bool {
        return AXIsProcessTrusted()
    }

    func copyDeviceID() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(deviceID, forType: .string)
    }

    func copyShareText() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("设备 ID：\(deviceID)\n设备验证码：\(verificationCode)", forType: .string)
    }

    func appendLog(_ text: String) {
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            logs.append(trimmed)
            onLog?(trimmed)
        }
        if logs.count > 300 { logs.removeFirst(logs.count - 300) }
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func openScreenCaptureSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
