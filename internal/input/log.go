package input

import (
	"log"
	"sync"
)

// LoggingInjector 只记录事件、不真正操作系统桌面。
// 用途：在无图形权限的环境验证链路；也是生产注入器的接口契约示例。
type LoggingInjector struct {
	mu     sync.Mutex
	logger *log.Logger
	w, h   int
}

func NewLoggingInjector(logger *log.Logger, w, h int) *LoggingInjector {
	if logger == nil {
		logger = log.Default()
	}
	return &LoggingInjector{logger: logger, w: w, h: h}
}

func (l *LoggingInjector) InjectMouseMove(x, y float64) error {
	l.logf("mouse move -> (%.3f, %.3f)", x, y)
	return nil
}
func (l *LoggingInjector) InjectMouseButton(b string, down bool) error {
	l.logf("mouse button %s down=%v", b, down)
	return nil
}
func (l *LoggingInjector) InjectMouseScroll(dx, dy float64) error {
	l.logf("mouse scroll (%.2f, %.2f)", dx, dy)
	return nil
}
func (l *LoggingInjector) InjectKey(code string, down bool, text string) error {
	l.logf("key %q down=%v text=%q", code, down, text)
	return nil
}
func (l *LoggingInjector) ScreenSize() (int, int) { return l.w, l.h }
func (l *LoggingInjector) Close() error           { return nil }

func (l *LoggingInjector) logf(format string, args ...any) {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.logger.Printf("input(noop): "+format, args...)
}
