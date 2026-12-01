// Package encode 定义视频编码抽象。
//
// 方案结论：编码算法本身不是壁垒，有现成方案；硬编（NVENC/VideoToolbox/VAAPI）
// 是必须项。Go 不重新编码像素，而是把编码交给外部进程或 cgo 薄封装，
// 本包只约定"输入帧、输出码流"的接口边界。
package encode

import (
	"github.com/caoyingjunz/GoDesk/internal/capture"
)

// Codec 标识码流格式。
type Codec string

const (
	// CodecH264 是最通用的格式，控制端可硬解。
	CodecH264 Codec = "h264"
	// CodecJPEG 用于测试与降级：CPU 开销低、实现简单，但压缩效率差。
	CodecJPEG Codec = "jpeg"
)

// EncodedFrame 是一帧已编码码流。
type EncodedFrame struct {
	Codec    Codec
	Data     []byte
	Keyframe bool
	Seq      uint64
	// PTS 采集时间戳（Unix 纳秒），供控制端做抖动缓冲。
	PTS int64
}

// Encoder 把采集帧转换为码流。实现必须非线程安全地串行调用 Encode。
type Encoder interface {
	Encode(f capture.Frame) (EncodedFrame, error)
	// Codec 返回该编码器输出的格式。
	Codec() Codec
	Close() error
}

// Config 编码参数基线。方案：1080p/30fps 中等动态约 5 Mbps，禁用 B 帧降延迟。
type Config struct {
	Codec       Codec
	BitrateKbps int
	FPS         int
	// KeyframeInterval 关键帧间隔（帧数），越小抗丢包越好、码率越高。
	KeyframeInterval int
	// DisableBFrames 禁用 B 帧以降低编码延迟（方案明确要求）。
	DisableBFrames bool
}

func DefaultConfig() Config {
	return Config{
		Codec:            CodecJPEG,
		BitrateKbps:      5000,
		FPS:              30,
		KeyframeInterval: 60,
		DisableBFrames:   true,
	}
}
