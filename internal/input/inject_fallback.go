//go:build (!darwin && !windows && !linux) || (darwin && !cgo) || (linux && !cgo)

package input

// unsupportedInjector 在不支持真实注入的平台/构建模式下返回 ErrUnsupported，
// 保证上层代码始终能拿到一个 Injector 实例（便于编译与降级）。
type unsupportedInjector struct{}

// NewPlatformInjector 在无平台原生实现的构建下返回不可用注入器。
func NewPlatformInjector() (Injector, error) {
	return &unsupportedInjector{}, nil
}

func (u *unsupportedInjector) InjectMouseMove(x, y float64) error          { return ErrUnsupported }
func (u *unsupportedInjector) InjectMouseButton(b string, down bool) error { return ErrUnsupported }
func (u *unsupportedInjector) InjectMouseScroll(dx, dy float64) error      { return ErrUnsupported }
func (u *unsupportedInjector) InjectKey(code string, down bool, text string) error {
	return ErrUnsupported
}
func (u *unsupportedInjector) ScreenSize() (int, int) { return 0, 0 }
func (u *unsupportedInjector) Close() error           { return nil }
