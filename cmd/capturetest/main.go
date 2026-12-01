// Command capturetest 是 macOS ScreenCaptureKit 采集的真机验证工具。
//go:build darwin && cgo

package main

import (
	"context"
	"fmt"
	"image/png"
	"os"
	"time"

	"github.com/caoyingjunz/GoDesk/internal/capture"
)

func main() {
	cfg := capture.DefaultConfig()
	cfg.FPS = 5
	c, err := capture.NewPlatformCapture(cfg)
	if err != nil {
		fmt.Printf("采集器创建失败: %v\n", err)
		os.Exit(1)
	}
	defer c.Close()
	w, h := c.Bounds()
	fmt.Printf("屏幕尺寸: %dx%d\n", w, h)
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	frames, err := c.Start(ctx)
	if err != nil {
		fmt.Printf("启动采集失败: %v\n", err)
		os.Exit(1)
	}
	n := 0
	for f := range frames {
		n++
		if n == 1 {
			// 取一帧首像素验证非全黑，并保存 png
			r, g, b, _ := f.Image.At(w/2, h/2).RGBA()
			fmt.Printf("中心像素: R=%d G=%d B=%d\n", r>>8, g>>8, b>>8)
			out, _ := os.Create("/tmp/godesk-capture.png")
			png.Encode(out, f.Image)
			out.Close()
			fmt.Println("已保存 /tmp/godesk-capture.png")
		}
	}
	fmt.Printf("共采集 %d 帧\n", n)
	if n == 0 {
		fmt.Println("警告: 未收到任何帧（可能是屏幕录制权限未授予）")
	}
}
