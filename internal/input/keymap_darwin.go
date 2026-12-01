//go:build darwin && cgo

package input

// macOS 虚拟键码（来自公开 IOKit hidsystem/ev_keymap.h）。
// 键码与键盘布局无关，因此可稳定用于远控注入。
var macKeyCodes = map[string]uint16{
	"a": 0, "b": 11, "c": 8, "d": 2, "e": 14, "f": 3, "g": 5, "h": 4,
	"i": 34, "j": 38, "k": 40, "l": 37, "m": 46, "n": 45, "o": 31, "p": 35,
	"q": 12, "r": 15, "s": 1, "t": 17, "u": 32, "v": 9, "w": 13, "x": 7,
	"y": 16, "z": 6,
	"0": 29, "1": 18, "2": 19, "3": 20, "4": 21, "5": 23,
	"6": 22, "7": 26, "8": 28, "9": 25,
	"Enter": 36, "Return": 36, "Escape": 53, "Tab": 48, "Space": 49,
	"Backspace": 51, "Delete": 51, "ForwardDelete": 119,
	"Home": 115, "End": 119, "PageUp": 116, "PageDown": 121,
	"ArrowLeft": 123, "ArrowRight": 124, "ArrowUp": 126, "ArrowDown": 125,
	"Control": 59, "Shift": 56, "Alt": 58, "Option": 58, "Meta": 55, "Command": 55,
	"F1": 122, "F2": 120, "F3": 99, "F4": 118, "F5": 96, "F6": 97,
	"F7": 98, "F8": 100, "F9": 101, "F10": 109, "F11": 103, "F12": 111,
	"-": 27, "=": 24, "[": 33, "]": 30, "\\": 42, ";": 41, "'": 39,
	",": 43, ".": 47, "/": 44, "`": 10,
}

func macKeyCode(code string) (uint16, bool) {
	// 精确匹配优先，再做小写匹配（字母/数字）。
	if v, ok := macKeyCodes[code]; ok {
		return v, true
	}
	if v, ok := macKeyCodes[lowerASCII(code)]; ok {
		return v, true
	}
	return 0, false
}

func lowerASCII(s string) string {
	b := []byte(s)
	for i := range b {
		if b[i] >= 'A' && b[i] <= 'Z' {
			b[i] += 'a' - 'A'
		}
	}
	return string(b)
}
