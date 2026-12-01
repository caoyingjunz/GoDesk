//go:build darwin && cgo

// macOS H.264 硬编基于 VideoToolbox（Apple 官方硬件编码器，纯系统框架）。
// 输入 RGBA 帧，输出 Annex-B H.264 码流（含 SPS/PPS），可被浏览器/WebRTC 直接解码。
package encode

/*
#cgo CFLAGS: -fno-objc-arc
#cgo LDFLAGS: -framework Foundation -framework CoreMedia -framework CoreVideo -framework VideoToolbox -framework CoreFoundation
#include "vt_bridge.h"
*/
import "C"

import (
	"errors"
	"fmt"
	"image"
	"unsafe"

	"github.com/caoyingjunz/GoDesk/internal/capture"
)

// VTEncoder 基于 VideoToolbox 的 H.264 硬编器。
type VTEncoder struct {
	enc    C.gdH264Encoder
	cfg    Config
	w, h   int
	closed bool
}

// NewH264Encoder 创建 H.264 硬编器，w/h 为首帧尺寸。
func NewH264Encoder(cfg Config, w, h int) (*VTEncoder, error) {
	if cfg.FPS <= 0 {
		cfg.FPS = 30
	}
	if cfg.BitrateKbps <= 0 {
		cfg.BitrateKbps = 5000
	}
	if cfg.KeyframeInterval <= 0 {
		cfg.KeyframeInterval = cfg.FPS * 2
	}
	e := &VTEncoder{cfg: cfg, w: w, h: h}
	rc := C.gd_vt_create(&e.enc, C.int(w), C.int(h), C.int(cfg.FPS),
		C.int(cfg.BitrateKbps), C.int(cfg.KeyframeInterval))
	if rc != 0 {
		return nil, fmt.Errorf("encode: VideoToolbox 初始化失败: OSStatus=%d", int(rc))
	}
	return e, nil
}

// Encode 把采集帧编码为 H.264 Annex-B 码流。
func (e *VTEncoder) Encode(f capture.Frame) (EncodedFrame, error) {
	if e.closed {
		return EncodedFrame{}, errors.New("encode: encoder closed")
	}
	img, ok := f.Image.(*image.RGBA)
	if !ok {
		return EncodedFrame{}, fmt.Errorf("encode: 仅支持 *image.RGBA，实际 %T", f.Image)
	}
	iw, ih := img.Bounds().Dx(), img.Bounds().Dy()
	// 尺寸变化时重建会话（分辨率切换）。
	if iw != e.w || ih != e.h {
		C.gd_vt_close(&e.enc)
		e.w, e.h = iw, ih
		rc := C.gd_vt_create(&e.enc, C.int(iw), C.int(ih), C.int(e.cfg.FPS),
			C.int(e.cfg.BitrateKbps), C.int(e.cfg.KeyframeInterval))
		if rc != 0 {
			return EncodedFrame{}, fmt.Errorf("encode: 会话重建失败: OSStatus=%d", int(rc))
		}
	}

	// 去掉 stride padding，拷贝为紧凑 RGBA。
	buf := make([]byte, iw*ih*4)
	for y := 0; y < ih; y++ {
		copy(buf[y*iw*4:(y+1)*iw*4], img.Pix[y*img.Stride:y*img.Stride+iw*4])
	}
	var pkt C.gdH264Packet
	rc := C.gd_vt_encode(e.enc, (*C.uint8_t)(unsafe.Pointer(&buf[0])), &pkt)
	if rc != 0 {
		return EncodedFrame{}, fmt.Errorf("encode: VideoToolbox 编码失败: OSStatus=%d", int(rc))
	}
	defer C.gd_vt_packet_free(&pkt)
	if pkt.len <= 0 {
		return EncodedFrame{}, errors.New("encode: 编码器未输出数据（首帧可能仍在缓冲）")
	}
	data := C.GoBytes(unsafe.Pointer(pkt.data), pkt.len)
	return EncodedFrame{
		Codec:    CodecH264,
		Data:     data,
		Keyframe: pkt.keyframe != 0,
		Seq:      f.Seq,
		PTS:      f.CapturedAt.UnixNano(),
	}, nil
}

func (e *VTEncoder) Codec() Codec { return CodecH264 }

func (e *VTEncoder) Close() error {
	if !e.closed {
		C.gd_vt_close(&e.enc)
		e.closed = true
	}
	return nil
}

// NewPlatformH264Encoder 是平台统一入口。
func NewPlatformH264Encoder(cfg Config, w, h int) (Encoder, error) {
	return NewH264Encoder(cfg, w, h)
}
