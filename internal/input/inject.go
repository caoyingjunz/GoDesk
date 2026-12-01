// Package input 定义输入事件注入抽象与平台无关的按键映射。
//
// 方案指出注入的目标是：Windows SendInput、macOS CGEvent（需辅助功能授权）、
// Linux uinput、Wayland portal。各平台差异大，因此这里定义稳定的事件结构
// 与 Injector 接口，把平台实现隔离到独立文件。
package input

import (
	"errors"

	"github.com/caoyingjunz/GoDesk/internal/protocol"
)

// Injector 把标准化输入事件注入到本机桌面。
type Injector interface {
	InjectMouseMove(x, y float64) error
	InjectMouseButton(button string, down bool) error
	InjectMouseScroll(dx, dy float64) error
	InjectKey(code string, down bool, text string) error
	// ScreenSize 返回本机屏幕尺寸，供控制端换算归一化坐标。
	ScreenSize() (int, int)
	Close() error
}

var ErrUnsupported = errors.New("input: unsupported on this platform")

// 平台无关按键标识。控制端发送 code，被控端查表映射为平台扫描码/键码。
// 这里只列常用键，覆盖 MVP 的键鼠控制需求。
var keyAliases = map[string]string{
	"ctrl": "Control", "control": "Control", "alt": "Alt", "shift": "Shift",
	"enter": "Enter", "return": "Enter", "esc": "Escape", "escape": "Escape",
	"tab": "Tab", "space": " ", "backspace": "Backspace", "delete": "Delete",
	"up": "ArrowUp", "down": "ArrowDown", "left": "ArrowLeft", "right": "ArrowRight",
	"home": "Home", "end": "End", "pageup": "PageUp", "pagedown": "PageDown",
	"win": "Meta", "meta": "Meta", "cmd": "Meta", "super": "Meta",
}

// NormalizeKey 把别名规范化为标准 code；单字符原样返回，未知键返回小写形式。
func NormalizeKey(code string) string {
	if code == "" {
		return ""
	}
	if len(code) == 1 {
		return code
	}
	lower := make([]byte, len(code))
	for i := 0; i < len(code); i++ {
		c := code[i]
		if c >= 'A' && c <= 'Z' {
			c += 'a' - 'A'
		}
		lower[i] = c
	}
	key := string(lower)
	if v, ok := keyAliases[key]; ok {
		return v
	}
	return key
}

// Dispatch 把一个数据面事件分派给注入器。便于数据通道回调统一处理。
func Dispatch(inj Injector, d protocol.DataType, payload []byte) error {
	switch d {
	case protocol.DataMouseMove:
		var m protocol.MouseMove
		if err := decode(payload, &m); err != nil {
			return err
		}
		return inj.InjectMouseMove(m.X, m.Y)
	case protocol.DataMouseButton:
		var m protocol.MouseButton
		if err := decode(payload, &m); err != nil {
			return err
		}
		return inj.InjectMouseButton(m.Button, m.Down)
	case protocol.DataMouseScroll:
		var m protocol.MouseScroll
		if err := decode(payload, &m); err != nil {
			return err
		}
		return inj.InjectMouseScroll(m.DeltaX, m.DeltaY)
	case protocol.DataKey:
		var k protocol.Key
		if err := decode(payload, &k); err != nil {
			return err
		}
		return inj.InjectKey(NormalizeKey(k.Code), k.Down, k.Text)
	default:
		return nil
	}
}
