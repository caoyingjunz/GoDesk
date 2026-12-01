//go:build darwin && cgo

// macOS 真实输入注入基于 CGEvent（需「辅助功能」授权）。
// 参考公开 API：CGEventCreateMouseEvent / CGEventCreateKeyboardEvent / CGEventPost。
package input

/*
#cgo CFLAGS: -fno-objc-arc
#cgo LDFLAGS: -framework ApplicationServices -framework CoreGraphics -framework CoreFoundation
#include <ApplicationServices/ApplicationServices.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdint.h>
#include <stdlib.h>

static CGEventFlags gdEventFlags(int shift, int ctrl, int alt, int cmd) {
	CGEventFlags f = 0;
	if (shift) f |= kCGEventFlagMaskShift;
	if (ctrl)  f |= kCGEventFlagMaskControl;
	if (alt)   f |= kCGEventFlagMaskAlternate;
	if (cmd)   f |= kCGEventFlagMaskCommand;
	return f;
}

static void gdPostMouse(int type, double x, double y, int button, int down) {
	CGPoint p = CGPointMake(x, y);
	CGEventType t;
	if (type == 0) t = kCGEventMouseMoved;
	else if (type == 1) {
		if (button == 0) t = down ? kCGEventLeftMouseDown : kCGEventLeftMouseUp;
		else if (button == 1) t = down ? kCGEventRightMouseDown : kCGEventRightMouseUp;
		else t = down ? kCGEventOtherMouseDown : kCGEventOtherMouseUp;
	} else t = kCGEventScrollWheel;
	CGEventRef e = CGEventCreateMouseEvent(NULL, t, p, (CGMouseButton)button);
	if (e) { CGEventPost(kCGHIDEventTap, e); CFRelease(e); }
}

static void gdPostScroll(double dx, double dy) {
	CGEventRef e = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 2, (int32_t)dy, (int32_t)dx);
	if (e) { CGEventPost(kCGHIDEventTap, e); CFRelease(e); }
}

static void gdPostKeycode(uint16_t code, int down, CGEventFlags flags) {
	CGEventRef e = CGEventCreateKeyboardEvent(NULL, (CGKeyCode)code, down ? true : false);
	if (e) { CGEventSetFlags(e, flags); CGEventPost(kCGHIDEventTap, e); CFRelease(e); }
}

// 注入 Unicode 字符：用一个空 keycode 事件承载 Unicode 字符串。
static void gdPostUnicode(const uint16_t *chars, int count, int down, CGEventFlags flags) {
	CGEventRef e = CGEventCreateKeyboardEvent(NULL, (CGKeyCode)0, down ? true : false);
	if (e) {
		CGEventKeyboardSetUnicodeString(e, (UniCharCount)count, chars);
		CGEventSetFlags(e, flags);
		CGEventPost(kCGHIDEventTap, e);
		CFRelease(e);
	}
}

static int gdScreenW(void) { return (int)CGDisplayPixelsWide(CGMainDisplayID()); }
static int gdScreenH(void) { return (int)CGDisplayPixelsHigh(CGMainDisplayID()); }
*/
import "C"

import (
	"errors"
	"fmt"
	"sync"
	"unicode/utf16"
	"unsafe"
)

// MacInjector 基于 CGEvent 的真实注入器。
type MacInjector struct {
	mu        sync.Mutex
	modifiers map[string]bool
	closed    bool
}

// NewPlatformInjector 创建 macOS 注入器。
func NewPlatformInjector() (Injector, error) {
	return &MacInjector{modifiers: make(map[string]bool)}, nil
}

func (m *MacInjector) InjectMouseMove(x, y float64) error {
	w, h := m.ScreenSize()
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.closed {
		return errors.New("input: injector closed")
	}
	C.gdPostMouse(0, C.double(x*float64(w)), C.double(y*float64(h)), 0, 0)
	return nil
}

func (m *MacInjector) InjectMouseButton(button string, down bool) error {
	b := 0
	switch button {
	case "left":
		b = 0
	case "right":
		b = 1
	case "middle":
		b = 2
	default:
		return fmt.Errorf("input: unknown button %q", button)
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.closed {
		return errors.New("input: injector closed")
	}
	C.gdPostMouse(1, 0, 0, C.int(b), C.int(boolToInt(down)))
	return nil
}

func (m *MacInjector) InjectMouseScroll(dx, dy float64) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.closed {
		return errors.New("input: injector closed")
	}
	C.gdPostScroll(C.double(dx), C.double(dy))
	return nil
}

func (m *MacInjector) InjectKey(code string, down bool, text string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.closed {
		return errors.New("input: injector closed")
	}
	if _, isMod := macKeyCode(code); isMod {
		m.modifiers[code] = down
	}
	flags := C.gdEventFlags(
		C.int(boolToInt(m.modifiers["Shift"])),
		C.int(boolToInt(m.modifiers["Control"])),
		C.int(boolToInt(m.modifiers["Alt"])),
		C.int(boolToInt(m.modifiers["Meta"])),
	)

	keycode, ok := macKeyCode(code)
	if ok {
		C.gdPostKeycode(C.uint16_t(keycode), C.int(boolToInt(down)), flags)
		return nil
	}
	// 非映射键：用 text 或单字符 code 走 Unicode 注入。
	ch := text
	if ch == "" && len(code) == 1 {
		ch = code
	}
	if ch == "" {
		return fmt.Errorf("input: unmapped key %q", code)
	}
	units := utf16.Encode([]rune(ch))
	if len(units) == 0 {
		return nil
	}
	p := (*C.uint16_t)(unsafe.Pointer(&units[0]))
	C.gdPostUnicode(p, C.int(len(units)), C.int(boolToInt(down)), flags)
	return nil
}

func (m *MacInjector) ScreenSize() (int, int) {
	return int(C.gdScreenW()), int(C.gdScreenH())
}

func (m *MacInjector) Close() error {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.closed = true
	return nil
}

func boolToInt(b bool) int {
	if b {
		return 1
	}
	return 0
}
