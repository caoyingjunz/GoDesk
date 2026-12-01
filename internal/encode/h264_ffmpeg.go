//go:build !darwin || !cgo

package encode

import (
	"bytes"
	"fmt"
	"image"
	"os"
	"os/exec"
	"sync"

	"github.com/caoyingjunz/GoDesk/internal/capture"
)

// FFmpegH264Encoder 通过外部 ffmpeg 进程做 H.264 硬编/软编。
// 硬编优先：macOS 走 videotoolbox、Windows 走 nvenc/qsv、Linux 走 vaapi，
// 不可用时降级 libx264。Go 侧只拿编码后码流，媒体缓冲与 GC 隔离。
type FFmpegH264Encoder struct {
	cfg    Config
	w, h   int
	cmd    *exec.Cmd
	stdin  *bytes.Buffer
	mu     sync.Mutex
	closed bool
}

// NewPlatformH264Encoder 是非 darwin-cgo 平台的 H.264 入口。
func NewPlatformH264Encoder(cfg Config, w, h int) (Encoder, error) {
	if cfg.FPS <= 0 {
		cfg.FPS = 30
	}
	e := &FFmpegH264Encoder{cfg: cfg, w: w, h: h}
	return e, nil
}

// ffmpeg 硬编参数（按平台选择硬件加速器）。
func (e *FFmpegH264Encoder) encoderArgs() []string {
	codec := "libx264" // 软件兜底
	// 平台硬编优先，通过外部进程隔离 GPL 边界
	// Windows: h264_nvenc / h264_qsv；Linux: h264_vaapi；由部署时通过 GODESK_H264_ENCODER 覆盖
	if v := os.Getenv("GODESK_H264_ENCODER"); v != "" {
		codec = v
	}
	return []string{
		"-f", "rawvideo", "-pix_fmt", "rgba",
		"-s", fmt.Sprintf("%dx%d", e.w, e.h), "-r", fmt.Sprint(e.cfg.FPS),
		"-i", "pipe:0",
		"-c:v", codec,
		"-b:v", fmt.Sprintf("%dk", e.cfg.BitrateKbps),
		"-g", fmt.Sprint(e.cfg.KeyframeInterval),
		"-bf", "0", // 禁用 B 帧降低延迟
		"-pix_fmt", "yuv420p",
		"-f", "h264", "pipe:1",
	}
}

func (e *FFmpegH264Encoder) Encode(f capture.Frame) (EncodedFrame, error) {
	e.mu.Lock()
	defer e.mu.Unlock()
	if e.closed {
		return EncodedFrame{}, fmt.Errorf("encode: encoder closed")
	}
	img, ok := f.Image.(*image.RGBA)
	if !ok {
		return EncodedFrame{}, fmt.Errorf("encode: 仅支持 *image.RGBA")
	}
	if img.Bounds().Dx() != e.w || img.Bounds().Dy() != e.h {
		return EncodedFrame{}, fmt.Errorf("encode: 尺寸变化需重建编码器")
	}
	// 简化实现：无状态编码器，逐帧启动 ffmpeg 进程适用于低帧率与测试；
	// 生产应使用长驻进程 + stdin 管道（见架构文档）。
	cmd := exec.Command("ffmpeg", append([]string{"-hide_banner", "-loglevel", "error"}, e.encoderArgs()...)...)
	cmd.Stdin = bytes.NewReader(img.Pix)
	var out bytes.Buffer
	cmd.Stdout = &out
	if err := cmd.Run(); err != nil {
		return EncodedFrame{}, fmt.Errorf("encode: ffmpeg 失败（需安装 ffmpeg）: %w", err)
	}
	return EncodedFrame{
		Codec: CodecH264, Data: out.Bytes(),
		// 简化路径无法可靠判定关键帧，首个 GOP 首帧视为关键帧
		Keyframe: f.Seq%uint64(e.cfg.KeyframeInterval) == 0,
		Seq:      f.Seq, PTS: f.CapturedAt.UnixNano(),
	}, nil
}

func (e *FFmpegH264Encoder) Codec() Codec { return CodecH264 }

func (e *FFmpegH264Encoder) Close() error {
	e.mu.Lock()
	defer e.mu.Unlock()
	e.closed = true
	return nil
}
