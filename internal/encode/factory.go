package encode

import (
	"fmt"

	"github.com/caoyingjunz/GoDesk/internal/capture"
)

// NewEncoder 按 codec 名称构造编码器。
//   - "jpeg": 纯 Go 降级，浏览器 Web GUI 友好；
//   - "h264": 平台硬编（macOS VideoToolbox / 外部 ffmpeg），需首帧尺寸初始化。
func NewEncoder(codec string, cfg Config, w, h int) (Encoder, error) {
	switch codec {
	case "", string(CodecJPEG):
		return NewJPEGEncoder(cfg), nil
	case string(CodecH264):
		return NewPlatformH264Encoder(cfg, w, h)
	default:
		return nil, fmt.Errorf("encode: 未知编码格式 %q", codec)
	}
}

// NewCapture 按采集源名称构造采集器。
//   - "screen": 平台真实屏幕采集；
//   - "mock": 测试图源。
func NewCapture(source string, cfg capture.Config) (capture.Capture, error) {
	switch source {
	case "", "screen":
		return capture.NewPlatformCapture(cfg)
	case "mock":
		return capture.NewMock(cfg), nil
	default:
		return nil, fmt.Errorf("encode: 未知采集源 %q", source)
	}
}
