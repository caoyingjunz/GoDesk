import Foundation
import AppKit
import ApplicationServices

final class AppState: NSObject {
    var deviceID: String
    var signalURL: String
    var fps: Int
    var codec: String
    var capture: String
    var token: String
    var isAgentRunning = false
    var logs: [String] = []

    var onLog: ((String) -> Void)?
    var onAgentState: ((Bool) -> Void)?

    private var process: Process?
    private var outputPipe: Pipe?

    let consoleURL = "http://36.212.5.48:9000/"

    override init() {
        let d = UserDefaults.standard
        self.deviceID = d.string(forKey: "deviceID") ?? "mac-desk"
        self.signalURL = d.string(forKey: "signalURL") ?? "ws://36.212.5.48:9000/signal"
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
        d.set(fps, forKey: "fps")
        d.set(codec, forKey: "codec")
        d.set(capture, forKey: "capture")
        d.set(token, forKey: "token")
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
                self?.onAgentState?(false)
                self?.appendLog("被控端已停止（退出码 \(proc.terminationStatus)）")
            }
        }
        do {
            try p.run()
            process = p
            outputPipe = pipe
            isAgentRunning = true
            onAgentState?(true)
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
        onAgentState?(false)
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
