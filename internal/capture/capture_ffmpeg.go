//go:build !darwin || !cgo

package capture

import (
	"bufio"
	"context"
	"fmt"
	"image"
	"io"
	"os"
	"os/exec"
	"runtime"
	"strconv"
	"strings"
	"sync"
)

// FFmpegCapture 通过外部 ffmpeg 进程采集屏幕，输出 rawvideo rgb24 到 stdout。
// 这是架构文档推荐的隔离方式：Go 不碰平台采集 SDK，由独立进程负责，崩溃可重启、无 GC 压力。
//
// 各平台输入源：
//   - Windows: gdigrab (desktop)
//   - macOS:   avfoundation (屏幕索引:0)
//   - Linux:   x11grab (X11) / pipewire (Wayland，需设置 WAYLAND_DISPLAY)
type FFmpegCapture struct {
	cfg       Config
	cmd       *exec.Cmd
	stdout    io.ReadCloser
	reader    *bufio.Reader
	width     int
	height    int
	frameSize int
	mu        sync.Mutex
	cancel    context.CancelFunc
	done      chan struct{}
	closeOnce sync.Once
}

// NewFFmpegCapture 创建基于 ffmpeg 进程的采集器。
func NewFFmpegCapture(cfg Config) (*FFmpegCapture, error) {
	if cfg.FPS <= 0 {
		cfg = DefaultConfig()
	}
	ffmpeg, err := exec.LookPath("ffmpeg")
	if err != nil {
		return nil, fmt.Errorf("capture: 未找到 ffmpeg（跨平台采集依赖外部进程）: %w", err)
	}
	// 先探测屏幕分辨率
	w, h, err := probeBounds(ffmpeg)
	if err != nil {
		return nil, err
	}
	args := ffmpegArgs(ffmpeg, cfg, w, h)
	return &FFmpegCapture{
		cfg: cfg, width: w, height: h, frameSize: w * h * 3,
		cmd: exec.Command(ffmpeg, args...), done: make(chan struct{}),
	}, nil
}

// ffmpegArgs 构造采集命令。
func ffmpegArgs(ffmpeg string, cfg Config, w, h int) []string {
	input := []string{}
	switch runtime.GOOS {
	case "windows":
		input = []string{"-f", "gdigrab", "-draw_mouse", "0", "-i", "desktop"}
	case "darwin":
		dev := "0"
		input = []string{"-f", "avfoundation", "-i", dev + ":none"}
	default:
		if os.Getenv("WAYLAND_DISPLAY") != "" {
			input = []string{"-f", "pipewire", "-i", "default"}
		} else {
			display := os.Getenv("DISPLAY")
			if display == "" {
				display = ":0"
			}
			input = []string{"-f", "x11grab", "-draw_mouse", "0", "-i", display}
		}
	}
	args := append([]string{"-hide_banner", "-loglevel", "error"}, input...)
	args = append(args,
		"-framerate", strconv.Itoa(cfg.FPS),
		"-vf", fmt.Sprintf("scale=%d:%d", w, h),
		"-pix_fmt", "rgb24",
		"-f", "rawvideo", "pipe:1",
	)
	return args
}

// probeBounds 用 ffprobe 或 ffmpeg 探测主屏分辨率。
func probeBounds(ffmpeg string) (int, int, error) {
	probe := strings.Replace(ffmpeg, "ffmpeg", "ffprobe", 1)
	if _, err := os.Stat(probe); err == nil {
		return probeWithFFprobe(probe)
	}
	// 无 ffprobe：用平台原生方式回退（macOS 由 cgo 路径覆盖，这里给通用默认值）。
	return 1920, 1080, nil
}

func probeWithFFprobe(probe string) (int, int, error) {
	var input string
	switch runtime.GOOS {
	case "windows":
		input = "desktop"
	case "darwin":
		input = "0"
	default:
		input = "0"
	}
	out, err := exec.Command(probe, "-v", "error",
		"-f", "gdigrab", "-i", input,
		"-show_entries", "stream=width,height",
		"-of", "csv=p=0:s=x").Output()
	if err != nil {
		return 1920, 1080, nil // 探测失败给默认值，实际采集会按真实尺寸截断
	}
	line := strings.TrimSpace(string(out))
	line = strings.Split(line, "\n")[0]
	parts := strings.Split(line, "x")
	if len(parts) == 2 {
		w, e1 := strconv.Atoi(strings.TrimSpace(parts[0]))
		h, e2 := strconv.Atoi(strings.TrimSpace(parts[1]))
		if e1 == nil && e2 == nil && w > 0 && h > 0 {
			return w, h, nil
		}
	}
	return 1920, 1080, nil
}

// Start 启动 ffmpeg 进程并持续读取帧。
func (c *FFmpegCapture) Start(ctx context.Context) (<-chan Frame, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	ctx, cancel := context.WithCancel(ctx)
	c.cancel = cancel
	c.cmd = exec.CommandContext(ctx, c.cmd.Args[0], c.cmd.Args[1:]...)
	stdout, err := c.cmd.StdoutPipe()
	if err != nil {
		return nil, err
	}
	c.cmd.Stderr = os.Stderr
	if err := c.cmd.Start(); err != nil {
		return nil, err
	}
	c.stdout = stdout
	c.reader = bufio.NewReaderSize(stdout, c.frameSize*2)

	out := make(chan Frame, 2)
	go func() {
		defer close(out)
		defer close(c.done)
		var seq uint64
		for {
			buf := make([]byte, c.frameSize)
			if _, err := io.ReadFull(c.reader, buf); err != nil {
				return
			}
			rgba := image.NewRGBA(image.Rectangle{Max: image.Point{X: c.width, Y: c.height}})
			// rgb24 -> rgba
			for i, j := 0, 0; i < len(buf); i, j = i+3, j+4 {
				rgba.Pix[j] = buf[i]
				rgba.Pix[j+1] = buf[i+1]
				rgba.Pix[j+2] = buf[i+2]
				rgba.Pix[j+3] = 255
			}
			select {
			case out <- Frame{Image: rgba, CapturedAt: now(), Seq: seq}:
			case <-ctx.Done():
				return
			}
			seq++
		}
	}()
	return out, nil
}

// Bounds 返回屏幕尺寸。
func (c *FFmpegCapture) Bounds() (int, int) { return c.width, c.height }

// Close 终止 ffmpeg 进程。
func (c *FFmpegCapture) Close() error {
	var err error
	c.closeOnce.Do(func() {
		if c.cancel != nil {
			c.cancel()
		}
		if c.stdout != nil {
			c.stdout.Close()
		}
		if c.cmd != nil && c.cmd.Process != nil {
			_ = c.cmd.Process.Kill()
			_, err = c.cmd.Process.Wait()
		}
	})
	return err
}

// NewPlatformCapture 是非 darwin-cgo 平台的统一入口。
func NewPlatformCapture(cfg Config) (Capture, error) { return NewFFmpegCapture(cfg) }
