//go:build windows

// Windows 真实注入基于 user32.SendInput（纯 Go syscall，无 cgo）。
// INPUT 是联合体结构：type(4)+pad(4)+union(32)，x64 下共 40 字节。
package input

import (
	"errors"
	"fmt"
	"sync"
	"syscall"
	"unsafe"
)

var (
	user32           = syscall.NewLazyDLL("user32.dll")
	procSendInput    = user32.NewProc("SendInput")
	procGetSystemMet = user32.NewProc("GetSystemMetrics")
)

const (
	inputMouse            = 0
	inputKeybd            = 1
	keyeventFKeyUp        = 0x0002
	keyeventFUnicode      = 0x0004
	mouseeventFMove       = 0x0001
	mouseeventFAbsolute   = 0x8000
	mouseeventFLeftDown   = 0x0002
	mouseeventFLeftUp     = 0x0004
	mouseeventFRightDown  = 0x0008
	mouseeventFRightUp    = 0x0010
	mouseeventFMiddleDown = 0x0020
	mouseeventFMiddleUp   = 0x0040
	mouseeventFWheel      = 0x0800
	smCxScreen            = 0
	smCyScreen            = 1
)

// winInput 精确对应 Windows INPUT 联合体布局（x64: 40 字节）。
type winInput struct {
	Type uint32
	pad  uint32
	Data [32]byte // MOUSEINPUT / KEYBDINPUT / HARDWAREINPUT 共用此存储
}

type winMouseInput struct {
	X         int32
	Y         int32
	MouseData uint32
	Flags     uint32
	Time      uint32
	pad       uint32
	Extra     uintptr
}

type winKeybdInput struct {
	WVk   uint16
	WScan uint16
	Flags uint32
	Time  uint32
	pad   uint32
	Extra uintptr
}

// WinInjector 基于 SendInput 的真实注入器。
type WinInjector struct {
	mu     sync.Mutex
	closed bool
}

// NewPlatformInjector 创建 Windows 注入器。
func NewPlatformInjector() (Injector, error) {
	return &WinInjector{}, nil
}

func (w *WinInjector) send(inputs ...winInput) error {
	w.mu.Lock()
	defer w.mu.Unlock()
	if w.closed {
		return errors.New("input: injector closed")
	}
	if len(inputs) == 0 {
		return nil
	}
	ret, _, err := procSendInput.Call(
		uintptr(len(inputs)),
		uintptr(unsafe.Pointer(&inputs[0])),
		unsafe.Sizeof(winInput{}),
	)
	if ret == 0 {
		return fmt.Errorf("input: SendInput failed: %v", err)
	}
	return nil
}

func mouseInput(m winMouseInput) winInput {
	i := winInput{Type: inputMouse}
	*(*winMouseInput)(unsafe.Pointer(&i.Data[0])) = m
	return i
}

func keybdInput(k winKeybdInput) winInput {
	i := winInput{Type: inputKeybd}
	*(*winKeybdInput)(unsafe.Pointer(&i.Data[0])) = k
	return i
}

func (w *WinInjector) InjectMouseMove(x, y float64) error {
	// 归一化坐标 -> 屏幕绝对坐标 0..65535
	return w.send(mouseInput(winMouseInput{
		X: int32(x * 65535), Y: int32(y * 65535),
		Flags: mouseeventFMove | mouseeventFAbsolute,
	}))
}

func (w *WinInjector) InjectMouseButton(button string, down bool) error {
	var flags uint32
	switch button {
	case "left":
		flags = map[bool]uint32{true: mouseeventFLeftDown, false: mouseeventFLeftUp}[down]
	case "right":
		flags = map[bool]uint32{true: mouseeventFRightDown, false: mouseeventFRightUp}[down]
	case "middle":
		flags = map[bool]uint32{true: mouseeventFMiddleDown, false: mouseeventFMiddleUp}[down]
	default:
		return fmt.Errorf("input: unknown button %q", button)
	}
	return w.send(mouseInput(winMouseInput{Flags: flags}))
}

func (w *WinInjector) InjectMouseScroll(dx, dy float64) error {
	return w.send(mouseInput(winMouseInput{
		Flags:     mouseeventFWheel,
		MouseData: uint32(int32(dy) * 120), // Windows 一格 = 120
	}))
}

func (w *WinInjector) InjectKey(code string, down bool, text string) error {
	if vk, ok := winVKCode(code); ok {
		var flags uint32
		if !down {
			flags = keyeventFKeyUp
		}
		return w.send(keybdInput(winKeybdInput{WVk: uint16(vk), Flags: flags}))
	}
	ch := text
	if ch == "" && len(code) == 1 {
		ch = code
	}
	if ch == "" {
		return fmt.Errorf("input: unmapped key %q", code)
	}
	for _, r := range ch {
		flags := uint32(keyeventFUnicode)
		if !down {
			flags |= keyeventFKeyUp
		}
		return w.send(keybdInput(winKeybdInput{WVk: uint16(r), Flags: flags}))
	}
	return nil
}

func (w *WinInjector) ScreenSize() (int, int) {
	sw, _, _ := procGetSystemMet.Call(smCxScreen)
	sh, _, _ := procGetSystemMet.Call(smCyScreen)
	return int(sw), int(sh)
}

func (w *WinInjector) Close() error {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.closed = true
	return nil
}
