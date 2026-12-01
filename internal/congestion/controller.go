// Package congestion 实现弱网自适应码率控制（GCC-like）。
//
// 不依赖 WebRTC 内建 TWCC 的具体实现，而是基于控制端回传的到达统计
// （丢包率、单向时延梯度、RTT）做码率决策，再把目标码率下发给采集/编码层：
//
//   - 时延趋势上升（排队）→ 降码率；
//   - 丢包率超过阈值 → 乘性降码率；
//   - 网络平稳 → 加性/乘性缓慢升码率，避免振荡。
//
// 纯函数式状态机，便于单测与回放。
package congestion

import (
	"errors"
	"math"
	"sync"
	"time"
)

// Stats 控制端周期性回传的网络统计。
type Stats struct {
	LossRatio float64       // 0..1 丢包率
	RTT       time.Duration // 往返时延
	// OWDDelta 为相邻到达间隔的变化量（微秒），正值表示时延增长（排队）。
	OWDDelta float64
	// Samples 本次统计覆盖的样本数，样本太少时忽略时延趋势。
	Samples int
	At      time.Time
}

// Decision 控制器输出。
type Decision struct {
	BitrateKbps int
	FPS         int
	Reason      string
}

// Config 控制器参数。
type Config struct {
	MinKbps       int
	MaxKbps       int
	StartKbps     int
	MinFPS        int
	MaxFPS        int
	LossThreshold float64
	// OWDThreshold 微秒；超过视为排队。
	OWDThreshold float64
	// Decay/Increase 系数。
	LossBackoff  float64
	DelayBackoff float64
	Increase     float64
	// Hold 为状态切换最小间隔，避免频繁抖动。
	Hold time.Duration
}

// DefaultConfig 返回基线配置（1080p 30fps 约 5 Mbps）。
func DefaultConfig() Config {
	return Config{
		MinKbps: 300, MaxKbps: 12000, StartKbps: 5000,
		MinFPS: 8, MaxFPS: 30,
		LossThreshold: 0.02, OWDThreshold: 8000,
		LossBackoff: 0.85, DelayBackoff: 0.92, Increase: 1.05,
		Hold: 300 * time.Millisecond,
	}
}

// Controller 是有状态的码率控制器，线程安全。
type Controller struct {
	mu     sync.Mutex
	cfg    Config
	kbps   int
	fps    int
	lastAt time.Time
	state  string
}

// New 创建控制器。
func New(cfg Config) (*Controller, error) {
	if cfg.MinKbps <= 0 || cfg.MaxKbps <= cfg.MinKbps || cfg.StartKbps <= 0 {
		return nil, errors.New("congestion: invalid bitrate bounds")
	}
	c := &Controller{cfg: cfg, kbps: cfg.StartKbps, fps: cfg.MaxFPS, state: "normal"}
	if c.kbps < cfg.MinKbps {
		c.kbps = cfg.MinKbps
	}
	if c.kbps > cfg.MaxKbps {
		c.kbps = cfg.MaxKbps
	}
	return c, nil
}

// Update 依据统计更新目标码率，返回最新决策。
func (c *Controller) Update(s Stats) Decision {
	c.mu.Lock()
	defer c.mu.Unlock()
	now := s.At
	if now.IsZero() {
		now = time.Now()
	}
	reason := "normal"
	newKbps := c.kbps

	// 丢包优先：超过阈值直接乘性退避。
	if s.LossRatio > c.cfg.LossThreshold {
		newKbps = int(float64(newKbps) * c.cfg.LossBackoff)
		reason = "loss"
		c.state = "loss"
	} else if s.Samples >= 10 && s.OWDDelta > c.cfg.OWDThreshold {
		// 时延梯度持续为正，判定排队。
		newKbps = int(float64(newKbps) * c.cfg.DelayBackoff)
		reason = "delay"
		c.state = "delay"
	} else if now.Sub(c.lastAt) >= c.cfg.Hold && c.state == "normal" {
		// 平稳期缓慢爬升。
		newKbps = int(float64(newKbps) * c.cfg.Increase)
		reason = "probe"
	} else if c.state != "normal" {
		// 从降速状态恢复：保持码率一小段时间再探测。
		reason = "hold"
		c.state = "normal"
	}

	// 高 RTT 时进一步限制上限（>400ms 视为严重拥塞）。
	if s.RTT > 400*time.Millisecond && reason != "loss" {
		newKbps = int(float64(newKbps) * 0.95)
		if reason == "normal" || reason == "probe" {
			reason = "rtt"
		}
	}

	newKbps = clamp(newKbps, c.cfg.MinKbps, c.cfg.MaxKbps)
	c.kbps = newKbps
	c.fps = fpsForBitrate(newKbps, c.cfg)

	// 无论是否升速，都刷新时间戳，Hold 从最近一次决策起算。
	c.lastAt = now
	return Decision{BitrateKbps: c.kbps, FPS: c.fps, Reason: reason}
}

// Current 返回当前决策（不推进状态）。
func (c *Controller) Current() Decision {
	c.mu.Lock()
	defer c.mu.Unlock()
	return Decision{BitrateKbps: c.kbps, FPS: c.fps, Reason: c.state}
}

// Reset 重置到初始状态。
func (c *Controller) Reset() {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.kbps = c.cfg.StartKbps
	c.fps = c.cfg.MaxFPS
	c.state = "normal"
	c.lastAt = time.Time{}
}

func clamp(v, lo, hi int) int {
	if v < lo {
		return lo
	}
	if v > hi {
		return hi
	}
	return v
}

// fpsForBitrate 在低码率下自动降帧，保证单帧质量与流畅度的平衡。
func fpsForBitrate(kbps int, cfg Config) int {
	ratio := float64(kbps-cfg.MinKbps) / float64(max(1, cfg.MaxKbps-cfg.MinKbps))
	ratio = math.Max(0, math.Min(1, ratio))
	fps := cfg.MinFPS + int(math.Round(ratio*float64(cfg.MaxFPS-cfg.MinFPS)))
	return clamp(fps, cfg.MinFPS, cfg.MaxFPS)
}

func max(a, b int) int {
	if a > b {
		return a
	}
	return b
}
