//go:build linux && cgo

// Linux 真实注入基于 X11 XTest 扩展（X11 会话；Wayland 下需走 portal，见文档）。
package input

/*
#cgo LDFLAGS: -lXtst -lX11
#include <X11/extensions/XTest.h>
#include <X11/Xlib.h>
#include <stdint.h>

static Display *gdDisp = NULL;
static int gdOpen(void) {
	if (gdDisp) return 0;
	gdDisp = XOpenDisplay(NULL);
	return gdDisp ? 0 : 1;
}
static int gdScreenW(void) { return DisplayWidth(gdDisp, DefaultScreen(gdDisp)); }
static int gdScreenH(void) { return DisplayHeight(gdDisp, DefaultScreen(gdDisp)); }
static void gdMove(int x, int y) { XTestFakeMotionEvent(gdDisp, 0, x, y, 0); XFlush(gdDisp); }
static void gdButton(int button, int down) {
	int b = button == 1 ? 1 : (button == 2 ? 3 : 2); // left/right/middle
	XTestFakeButtonEvent(gdDisp, b, down, 0); XFlush(gdDisp);
}
static void gdScroll(double dx, double dy) {
	int b = dy > 0 ? 5 : 4; // 5=down, 4=up
	int n = (int)(dy > 0 ? dy : -dy);
	if (n < 1) n = 1;
	for (int i = 0; i < n; i++) { XTestFakeButtonEvent(gdDisp, b, 1, 0); XTestFakeButtonEvent(gdDisp, b, 0, 0); }
	XFlush(gdDisp);
}
static void gdKey(unsigned int code, int down) { XTestFakeKeyEvent(gdDisp, code, down, 0); XFlush(gdDisp); }
*/
import "C"

import (
	"errors"
	"fmt"
	"sync"
)

// LinuxInjector 基于 XTest 的真实注入器。
type LinuxInjector struct {
	mu     sync.Mutex
	closed bool
}

// NewPlatformInjector 创建 Linux 注入器。
func NewPlatformInjector() (Injector, error) {
	if C.gdOpen() != 0 {
		return nil, errors.New("input: 无法打开 X11 display（Wayland 会话或缺少 DISPLAY）")
	}
	return &LinuxInjector{}, nil
}

func (l *LinuxInjector) InjectMouseMove(x, y float64) error {
	w, h := l.ScreenSize()
	return l.guard(func() {
		C.gdMove(C.int(x*float64(w)), C.int(y*float64(h)))
	})
}

func (l *LinuxInjector) InjectMouseButton(button string, down bool) error {
	b := 0
	switch button {
	case "left":
		b = 1
	case "right":
		b = 2
	case "middle":
		b = 3
	default:
		return fmt.Errorf("input: unknown button %q", button)
	}
	return l.guard(func() { C.gdButton(C.int(b), C.int(boolToInt(down))) })
}

func (l *LinuxInjector) InjectMouseScroll(dx, dy float64) error {
	return l.guard(func() { C.gdScroll(C.double(dx), C.double(dy)) })
}

func (l *LinuxInjector) InjectKey(code string, down bool, text string) error {
	// X11 keysym 到 keycode 的完整映射需 XKeysymToKeycode；这里用常见键的 XK 常量。
	ks := x11Keysym(code)
	if ks == 0 {
		return fmt.Errorf("input: unmapped key %q", code)
	}
	return l.guard(func() {
		kc := C.XKeysymToKeycode(C.gdDisp, C.KeySym(ks))
		C.gdKey(C.uint(kc), C.int(boolToInt(down)))
	})
}

func (l *LinuxInjector) guard(fn func()) error {
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.closed {
		return errors.New("input: injector closed")
	}
	fn()
	return nil
}

func (l *LinuxInjector) ScreenSize() (int, int) {
	return int(C.gdScreenW()), int(C.gdScreenH())
}

func (l *LinuxInjector) Close() error {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.closed = true
	return nil
}
