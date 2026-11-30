package protocol

// 本文件定义数据面（DataChannel）上传输的消息。
// 数据面与信令面共用 JSON 自描述格式，但语义完全独立：
// 信令面负责"怎么连"，数据面负责"连上之后传什么"。

// DataType 是数据面消息类型。
type DataType string

const (
	// DataMouseMove 鼠标移动（绝对坐标，归一化到 0..1）。
	DataMouseMove DataType = "mouse_move"
	// DataMouseButton 鼠标按键按下/抬起。
	DataMouseButton DataType = "mouse_button"
	// DataMouseScroll 鼠标滚轮。
	DataMouseScroll DataType = "mouse_scroll"
	// DataKey 键盘按键按下/抬起。
	DataKey DataType = "key"
	// DataClipboard 剪贴板文本同步。
	DataClipboard DataType = "clipboard"
	// DataScreenSize 被控端屏幕尺寸通知，控制端据此还原鼠标坐标。
	DataScreenSize DataType = "screen_size"
	// DataPing / DataPong 保活与往返时延测量。
	DataPing DataType = "ping"
	DataPong DataType = "pong"
)

// DataEnvelope 是数据面消息的公共头。
type DataEnvelope struct {
	Type DataType `json:"type"`
}

// MouseMove 归一化鼠标位置。
type MouseMove struct {
	DataEnvelope
	X float64 `json:"x"`
	Y float64 `json:"y"`
}

// MouseButton 鼠标按键事件。Button 取值 left/right/middle。
type MouseButton struct {
	DataEnvelope
	Button string `json:"button"`
	Down   bool   `json:"down"`
}

// MouseScroll 滚轮事件，DeltaX/DeltaY 为滚动量。
type MouseScroll struct {
	DataEnvelope
	DeltaX float64 `json:"delta_x"`
	DeltaY float64 `json:"delta_y"`
}

// Key 键盘事件。Code 为与平台无关的按键标识（见 input 包的映射表），
// Text 为可打印字符（用于输入法/组合键场景）。
type Key struct {
	DataEnvelope
	Code string `json:"code"`
	Down bool   `json:"down"`
	Text string `json:"text,omitempty"`
}

// Clipboard 剪贴板文本。
type Clipboard struct {
	DataEnvelope
	Text string `json:"text"`
}

// ScreenSize 屏幕像素尺寸。
type ScreenSize struct {
	DataEnvelope
	Width  int `json:"width"`
	Height int `json:"height"`
}

// Ping 携带客户端时间戳（Unix 毫秒）用于 RTT 计算。
type Ping struct {
	DataEnvelope
	Time int64 `json:"time"`
}
