package encode

import (
	"bytes"
	"image/jpeg"
	"time"

	"github.com/caoyingjunz/GoDesk/internal/capture"
)

// JPEGEncoder 是纯 Go 的降级编码器，用于 MVP 打通流水线与无硬编环境。
// 生产环境应替换为外部 FFmpeg/GStreamer 进程或硬件编码器（见 docs/ARCHITECTURE.md）。
type JPEGEncoder struct {
	quality int
	cfg     Config
}

// NewJPEGEncoder 构造 JPEG 编码器。
func NewJPEGEncoder(cfg Config) *JPEGEncoder {
	q := 80
	return &JPEGEncoder{quality: q, cfg: cfg}
}

func (e *JPEGEncoder) Codec() Codec { return CodecJPEG }

func (e *JPEGEncoder) Encode(f capture.Frame) (EncodedFrame, error) {
	var buf bytes.Buffer
	if err := jpeg.Encode(&buf, f.Image, &jpeg.Options{Quality: e.quality}); err != nil {
		return EncodedFrame{}, err
	}
	key := e.cfg.KeyframeInterval > 0 && f.Seq%uint64(e.cfg.KeyframeInterval) == 0
	return EncodedFrame{
		Codec:    CodecJPEG,
		Data:     buf.Bytes(),
		Keyframe: key,
		Seq:      f.Seq,
		PTS:      time.Now().UnixNano(),
	}, nil
}

func (e *JPEGEncoder) Close() error { return nil }
