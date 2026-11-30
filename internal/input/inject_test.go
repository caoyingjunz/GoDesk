package input

import (
	"testing"

	"github.com/caoyingjunz/GoDesk/internal/protocol"
)

func TestNormalizeKey(t *testing.T) {
	tests := map[string]string{
		"ctrl":    "Control",
		"CTRL":    "Control",
		"esc":     "Escape",
		"up":      "ArrowUp",
		"a":       "a",
		"A":       "A",
		"f12":     "f12",
		"unknown": "unknown",
	}
	for in, want := range tests {
		if got := NormalizeKey(in); got != want {
			t.Errorf("NormalizeKey(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestDispatch(t *testing.T) {
	inj := NewLoggingInjector(nil, 1920, 1080)
	defer inj.Close()

	if err := Dispatch(inj, protocol.DataMouseMove,
		[]byte(`{"type":"mouse_move","x":0.5,"y":0.5}`)); err != nil {
		t.Fatal(err)
	}
	if err := Dispatch(inj, protocol.DataKey,
		[]byte(`{"type":"key","code":"ctrl","down":true}`)); err != nil {
		t.Fatal(err)
	}
	// 未知类型应被忽略而非报错
	if err := Dispatch(inj, protocol.DataPing, []byte(`{"type":"ping"}`)); err != nil {
		t.Fatalf("unknown type should be ignored: %v", err)
	}
}
