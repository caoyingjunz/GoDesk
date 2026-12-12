// GoDesk-Agent 启动器：读取包内 config，exec 真正的 agent 二进制。
// 作为 .app 的 CFBundleExecutable，让 macOS 把屏幕录制/辅助功能权限归属到 App 本身。
package main

import (
	"bufio"
	"os"
	"path/filepath"
	"strings"
	"syscall"
)

func main() {
	exe, err := os.Executable()
	if err != nil {
		os.Exit(1)
	}
	macOSDir := filepath.Dir(exe)
	bundle := filepath.Dir(macOSDir)
	resDir := filepath.Join(bundle, "Resources")
	agent := filepath.Join(macOSDir, "godesk-agent")

	cfg := map[string]string{
		"SIGNAL_URL": "ws://36.212.5.48:9000/signal",
		"DEVICE_ID":  "mac-desk",
		"FPS":        "30",
		"CODEC":      "jpeg",
		"CAPTURE":    "screen",
		"TOKEN":      "",
	}

	// 读取包内配置覆盖默认值（KEY=VALUE 格式）。
	if f, err := os.Open(filepath.Join(resDir, "config")); err == nil {
		sc := bufio.NewScanner(f)
		for sc.Scan() {
			line := strings.TrimSpace(sc.Text())
			if line == "" || strings.HasPrefix(line, "#") {
				continue
			}
			parts := strings.SplitN(line, "=", 2)
			if len(parts) == 2 {
				cfg[strings.TrimSpace(parts[0])] = strings.TrimSpace(parts[1])
			}
		}
		f.Close()
	}

	// 日志写到 ~/Library/Logs/GoDesk-Agent.log，便于排查。
	if home, err := os.UserHomeDir(); err == nil {
		logDir := filepath.Join(home, "Library", "Logs")
		_ = os.MkdirAll(logDir, 0755)
		if lf, err := os.OpenFile(filepath.Join(logDir, "GoDesk-Agent.log"), os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0644); err == nil {
			_ = syscall.Dup2(int(lf.Fd()), 1)
			_ = syscall.Dup2(int(lf.Fd()), 2)
		}
	}

	args := []string{"godesk-agent",
		"-signal", cfg["SIGNAL_URL"],
		"-id", cfg["DEVICE_ID"],
		"-fps", cfg["FPS"],
		"-codec", cfg["CODEC"],
		"-capture", cfg["CAPTURE"],
	}
	if cfg["TOKEN"] != "" {
		args = append(args, "-token", cfg["TOKEN"])
	}

	// exec 保持 PID 与负责进程链，TCC 权限归属到 .app。
	_ = syscall.Exec(agent, args, os.Environ())
}
