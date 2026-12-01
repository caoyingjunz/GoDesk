// Package capture 定义屏幕采集抽象。
//
// 采集是方案中"Go 的弱项"：Windows DXGI、macOS ScreenCaptureKit、Linux X11、
// Wayland portal 四套机制各不相同，且 Wayland 访问控制无法绕过。
// 因此这里只定义稳定接口，把平台相关实现隔离到独立文件（构建标签）或外部进程，
// 让上层（会话/编码/传输）不感知平台差异。
package capture

import (
	"context"
	"errors"
	"image"
	"time"
)

// Frame 是一帧原始画面。
// 使用 image.Image 作为通用载体，避免在此层绑定具体像素格式；
// 编码器负责转换为目标格式（如 YUV420p）。
type Frame struct {
	Image      image.Image
	CapturedAt time.Time
	// Seq 单调递增帧号，便于丢帧统计与排序。
	Seq uint64
}

// Capture 是屏幕采集器接口。
// Start 启动采集并把帧投递到返回的通道；实现方负责在 ctx 取消或 Close 时停止并关闭通道。
type Capture interface {
	Start(ctx context.Context) (<-chan Frame, error)
	// Bounds 返回虚拟屏幕的整体像素尺寸（多屏为包围盒）。
	Bounds() (width, height int)
	Close() error
}

var (
	// ErrUnsupported 表示当前平台/环境未实现采集。
	ErrUnsupported = errors.New("capture: unsupported on this platform")
)

// Config 采集配置。
type Config struct {
	// FPS 目标帧率。方案基线：1080p/30fps 约 5 Mbps。
	FPS int
	// Display 指定显示器索引；-1 表示全部（虚拟屏）。
	Display int
}

// DefaultConfig 返回合理默认值。
func DefaultConfig() Config {
	return Config{FPS: 30, Display: -1}
}

// TickerInterval 把帧率换算为采样间隔。
func TickerInterval(fps int) time.Duration {
	if fps <= 0 {
		fps = 30
	}
	return time.Second / time.Duration(fps)
}
