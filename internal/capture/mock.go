package capture

import (
	"context"
	"errors"
	"image"
	"image/color"
	"time"
)

// Mock 是一个纯 Go 的采集器，生成带移动标记的测试画面。
// 用途：在无真实屏幕的环境（CI、无头机器）里验证采集→编码→传输整条流水线。
// 它不是生产采集实现——生产必须替换为平台实现（见 docs/ARCHITECTURE.md）。
type Mock struct {
	cfg     Config
	w, h    int
	started bool
}

// NewMock 构造测试采集器。
func NewMock(cfg Config) *Mock {
	if cfg.FPS <= 0 {
		cfg.FPS = DefaultConfig().FPS
	}
	return &Mock{cfg: cfg, w: 1280, h: 720}
}

func (m *Mock) Bounds() (int, int) { return m.w, m.h }

func (m *Mock) Start(ctx context.Context) (<-chan Frame, error) {
	if m.started {
		return nil, errors.New("capture: mock already started")
	}
	m.started = true
	out := make(chan Frame, 2)
	go func() {
		defer close(out)
		ticker := time.NewTicker(TickerInterval(m.cfg.FPS))
		defer ticker.Stop()
		var seq uint64
		for {
			select {
			case <-ctx.Done():
				return
			case <-ticker.C:
				seq++
				out <- Frame{
					Image:      m.render(seq),
					CapturedAt: time.Now(),
					Seq:        seq,
				}
			}
		}
	}()
	return out, nil
}

// render 画一个随时间平移的方块，用作运动检测与延迟观测的参照物。
func (m *Mock) render(seq uint64) image.Image {
	img := image.NewRGBA(image.Rect(0, 0, m.w, m.h))
	bg := color.RGBA{R: 18, G: 20, B: 28, A: 255}
	for y := 0; y < m.h; y++ {
		for x := 0; x < m.w; x++ {
			img.SetRGBA(x, y, bg)
		}
	}
	side := 120
	period := uint64(m.w - side)
	offset := int((seq * 7) % period)
	for y := 40; y < 40+side; y++ {
		for x := offset; x < offset+side; x++ {
			img.SetRGBA(x, y, color.RGBA{R: 64, G: 160, B: 255, A: 255})
		}
	}
	return img
}

func (m *Mock) Close() error { return nil }
