// Package config 集中管理各组件的运行参数。
package config

import "time"

// Signal 信令服务配置。
type Signal struct {
	Addr            string
	ReadTimeout     time.Duration
	ShutdownTimeout time.Duration
	// AuthSecret 非空时启用设备令牌鉴权（至少 16 字节）。
	AuthSecret string
	// AuditFile 非空时启用会话审计日志（JSONL + HMAC 哈希链）。
	AuditFile string
	// TurnAddr 非空时启动内嵌 TURN 服务并向客户端下发 ICE 配置。
	TurnAddr string
	// TurnSecret 为 TURN 动态凭证 HMAC 密钥。
	TurnSecret string
	// TurnPublicIP 为 TURN 对外公布的 IP。
	TurnPublicIP string
}

func DefaultSignal() Signal {
	return Signal{
		Addr:            ":9000",
		ReadTimeout:     15 * time.Second,
		ShutdownTimeout: 5 * time.Second,
	}
}

// Agent 被控端配置。
type Agent struct {
	SignalURL string // 信令服务 WebSocket 地址，如 ws://host:9000/signal
	ID        string // 设备 ID
	FPS       int
	Codec     string // jpeg（浏览器 Web GUI 友好）/ h264（硬编，需原生客户端）
	// Capture 采集源：mock（测试图）/ screen（真实屏幕，macOS ScreenCaptureKit 等）
	Capture string
	// Token 设备鉴权令牌；signald 启用鉴权时必填。
	Token string
}

func DefaultAgent() Agent {
	return Agent{SignalURL: "ws://127.0.0.1:9000/signal", FPS: 30, Codec: "jpeg", Capture: "screen"}
}

// Controller 控制端配置。
type Controller struct {
	SignalURL string
	ID        string // 控制端 ID（启用鉴权时固定）
	TargetID  string // 要连接的被控端设备 ID
	Token     string // 设备鉴权令牌
	// ICE 服务器配置（JSON 数组，来自 signald 下发或静态配置）。
	ICEServers string
}

func DefaultController() Controller {
	return Controller{SignalURL: "ws://127.0.0.1:9000/signal"}
}
