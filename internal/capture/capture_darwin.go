//go:build darwin && cgo

// macOS 采集基于 ScreenCaptureKit（Apple 官方推荐，替代已废弃的 CGDisplayCreateImage）。
// ObjC 桥接见 sck_bridge.m，需要「屏幕录制」TCC 权限；未授权时 Start 返回明确错误。
package capture

/*
#cgo CFLAGS: -fno-objc-arc
#cgo LDFLAGS: -framework Foundation -framework ScreenCaptureKit -framework CoreGraphics -framework CoreVideo -framework CoreMedia
#include "sck_bridge.h"
*/
import "C"

import (
	"context"
	"errors"
	"fmt"
	"image"
	"sync"
	"unsafe"
)

var (
	ErrPermissionDenied = errors.New("capture: 屏幕录制权限未授予（系统设置 → 隐私与安全性 → 屏幕录制）")
	ErrNoImage          = errors.New("capture: 本帧无图像")
)

// ScreenCapture 基于 ScreenCaptureKit 的真实屏幕采集器。
type ScreenCapture struct {
	cfg    Config
	once   sync.Once
	closed chan struct{}
	w, h   int
	buf    []byte
}

// NewScreenCapture 创建 macOS 采集器。display<0 或越界时回退到主屏。
func NewScreenCapture(cfg Config) (*ScreenCapture, error) {
	if cfg.FPS <= 0 {
		cfg = DefaultConfig()
	}
	rc := C.gd_sck_init(C.int(cfg.Display))
	if rc != 0 {
		if rc == 3 {
			return nil, ErrPermissionDenied
		}
		return nil, fmt.Errorf("capture: ScreenCaptureKit 初始化失败: code=%d", int(rc))
	}
	var w, h C.int
	if C.gd_sck_bounds(&w, &h) != 0 {
		return nil, errors.New("capture: 无法获取屏幕尺寸")
	}
	c := &ScreenCapture{
		cfg: cfg, closed: make(chan struct{}),
		w: int(w), h: int(h),
		buf: make([]byte, int(w)*int(h)*4),
	}
	return c, nil
}

// Start 按 cfg.FPS 持续采集并投递帧。
func (c *ScreenCapture) Start(ctx context.Context) (<-chan Frame, error) {
	out := make(chan Frame, 2)
	ticker := newTicker(c.cfg.FPS)
	go func() {
		defer close(out)
		defer ticker.Stop()
		var seq uint64
		for {
			select {
			case <-ctx.Done():
				return
			case <-c.closed:
				return
			case <-ticker.C:
				frame, err := c.grab(seq)
				seq++
				if err != nil {
					continue // 单帧失败跳过（如瞬态权限变化）
				}
				select {
				case out <- frame:
				case <-ctx.Done():
					return
				case <-c.closed:
					return
				}
			}
		}
	}()
	return out, nil
}

func (c *ScreenCapture) grab(seq uint64) (Frame, error) {
	var w, h C.int
	rc := C.gd_sck_grab(
		(*C.uint8_t)(unsafe.Pointer(&c.buf[0])),
		C.size_t(len(c.buf)), &w, &h,
	)
	if rc == 3 {
		return Frame{}, ErrPermissionDenied
	}
	if rc != 0 {
		return Frame{}, ErrNoImage
	}
	wi, hi := int(w), int(h)
	rgba := image.NewRGBA(image.Rectangle{Max: image.Point{X: wi, Y: hi}})
	// 桥接层直接输出 Go image.RGBA 顺序（R,G,B,A），无需翻转。
	for y := 0; y < hi; y++ {
		src := y * wi * 4
		copy(rgba.Pix[y*rgba.Stride:(y+1)*rgba.Stride], c.buf[src:src+wi*4])
	}
	return Frame{Image: rgba, CapturedAt: now(), Seq: seq}, nil
}

// Bounds 返回屏幕尺寸。
func (c *ScreenCapture) Bounds() (int, int) { return c.w, c.h }

// Close 停止采集并释放 SCK 会话。
func (c *ScreenCapture) Close() error {
	c.once.Do(func() {
		close(c.closed)
		C.gd_sck_close()
	})
	return nil
}

// NewPlatformCapture 是各平台统一入口。
func NewPlatformCapture(cfg Config) (Capture, error) { return NewScreenCapture(cfg) }
