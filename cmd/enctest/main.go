//go:build darwin && cgo

// Command enctest 验证 VideoToolbox H.264 硬编链路。
package main

import (
	"fmt"
	"image"
	"image/color"
	"os"
	"time"

	"github.com/caoyingjunz/GoDesk/internal/capture"
	"github.com/caoyingjunz/GoDesk/internal/encode"
)

func main() {
	cfg := encode.DefaultConfig()
	cfg.Codec = encode.CodecH264
	cfg.FPS = 15
	cfg.BitrateKbps = 2000
	cfg.KeyframeInterval = 15
	e, err := encode.NewPlatformH264Encoder(cfg, 640, 480)
	if err != nil {
		fmt.Printf("编码器创建失败: %v\n", err)
		os.Exit(1)
	}
	defer e.Close()

	// 编码若干帧（渐变彩色测试图），检查输出码流
	var totalBytes int
	keyframes := 0
	for i := 0; i < 20; i++ {
		img := image.NewRGBA(image.Rect(0, 0, 640, 480))
		for y := 0; y < 480; y++ {
			for x := 0; x < 640; x++ {
				img.Set(x, y, color.RGBA{R: uint8(x / 2), G: uint8(y / 2), B: uint8(i * 10), A: 255})
			}
		}
		f := capture.Frame{Image: img, CapturedAt: time.Now(), Seq: uint64(i)}
		out, err := e.Encode(f)
		if err != nil {
			fmt.Printf("第 %d 帧编码失败: %v\n", i, err)
			continue
		}
		totalBytes += len(out.Data)
		if out.Keyframe {
			keyframes++
		}
		if i == 0 {
			// 检查 Annex-B start code 与 NALU 类型
			hasSC := len(out.Data) >= 4 && out.Data[0] == 0 && out.Data[1] == 0 && out.Data[2] == 0 && out.Data[3] == 1
			naluType := byte(0)
			if len(out.Data) > 4 {
				naluType = out.Data[4] & 0x1F
			}
			fmt.Printf("首帧: %d 字节, Annex-B start code=%v, 首个 NALU type=%d (7=SPS), keyframe=%v\n",
				len(out.Data), hasSC, naluType, out.Keyframe)
			os.WriteFile("/tmp/godesk-test.h264", out.Data, 0644)
		}
	}
	fmt.Printf("共编码 20 帧, 输出 %d 字节, 关键帧 %d 个, codec=%s\n", totalBytes, keyframes, e.Codec())
	fmt.Println("已保存首帧码流到 /tmp/godesk-test.h264")
}
