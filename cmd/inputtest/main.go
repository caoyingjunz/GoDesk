//go:build darwin && cgo

// Command inputtest 验证 CGEvent 注入链路（需辅助功能授权才会真正生效）。
package main

import (
	"fmt"
	"os"
	"time"

	"github.com/caoyingjunz/GoDesk/internal/input"
	"github.com/caoyingjunz/GoDesk/internal/protocol"
)

func main() {
	inj, err := input.NewPlatformInjector()
	if err != nil {
		fmt.Printf("创建注入器失败: %v\n", err)
		os.Exit(1)
	}
	defer inj.Close()
	w, h := inj.ScreenSize()
	fmt.Printf("屏幕尺寸: %dx%d\n", w, h)

	// 归一化移动鼠标到中心偏右，测试注入链路不报错
	if err := inj.InjectMouseMove(0.6, 0.5); err != nil {
		fmt.Printf("鼠标移动失败: %v\n", err)
		os.Exit(1)
	}
	time.Sleep(200 * time.Millisecond)
	if err := inj.InjectMouseButton("left", true); err != nil {
		fmt.Printf("按键按下失败: %v\n", err)
	}
	if err := inj.InjectMouseButton("left", false); err != nil {
		fmt.Printf("按键抬起失败: %v\n", err)
	}
	if err := inj.InjectKey("a", true, ""); err != nil {
		fmt.Printf("键盘按下失败: %v\n", err)
	}
	if err := inj.InjectKey("a", false, ""); err != nil {
		fmt.Printf("键盘抬起失败: %v\n", err)
	}

	// 通过 Dispatch 验证协议分派链路
	payload, _ := protocol.Encode(protocol.MouseMove{DataEnvelope: protocol.DataEnvelope{Type: protocol.DataMouseMove}, X: 0.5, Y: 0.5})
	if err := input.Dispatch(inj, protocol.DataMouseMove, payload); err != nil {
		fmt.Printf("Dispatch 失败: %v\n", err)
		os.Exit(1)
	}
	fmt.Println("注入链路验证通过（若未授权辅助功能，事件会被系统静默忽略）")
}
