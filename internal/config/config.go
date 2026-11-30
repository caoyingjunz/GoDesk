// Package config 集中管理各组件的运行参数。
package config

import "time"

// Signal 信令服务配置。
type Signal struct {
	Addr            string
	ReadTimeout     time.Duration
	ShutdownTimeout time.Duration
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
	Codec     string
}

func DefaultAgent() Agent {
	return Agent{SignalURL: "ws://127.0.0.1:9000/signal", FPS: 30, Codec: "jpeg"}
}

// Controller 控制端配置。
type Controller struct {
	SignalURL string
	TargetID  string // 要连接的被控端设备 ID
}

func DefaultController() Controller {
	return Controller{SignalURL: "ws://127.0.0.1:9000/signal"}
}
