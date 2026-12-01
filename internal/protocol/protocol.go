// Package protocol 定义 GoDesk 控制面（信令）与数据面的消息格式。
//
// 设计原则：
//   - 控制面与数据面分离：信令只负责发现、房间与会话协商，不承载媒体像素。
//   - 消息自描述：每条消息带 type 字段，接收端按类型分派，便于独立演进。
//   - 与具体传输解耦：消息体是纯结构体，WebSocket / DataChannel 只负责字节搬运。
//
// 本文件为独立实现，仅参考公开架构思想，未复制任何开源项目源码。
package protocol

import "encoding/json"

// MessageType 是信令消息的类型标识。
type MessageType string

const (
	// MsgHello 被控端/控制端上线后向信令服务注册自己的设备 ID。
	MsgHello MessageType = "hello"
	// MsgHelloAck 信令服务确认注册结果。
	MsgHelloAck MessageType = "hello_ack"
	// MsgPeerOnline 信令服务通知：目标设备已在线，可以发起会话。
	MsgPeerOnline MessageType = "peer_online"
	// MsgPeerOffline 信令服务通知：目标设备已下线。
	MsgPeerOffline MessageType = "peer_offline"
	// MsgOffer SDP 提议（由控制端发出）。
	MsgOffer MessageType = "offer"
	// MsgAnswer SDP 应答（由被控端发出）。
	MsgAnswer MessageType = "answer"
	// MsgCandidate ICE 候选地址。
	MsgCandidate MessageType = "candidate"
	// MsgBye 主动结束会话。
	MsgBye MessageType = "bye"
	// MsgError 信令错误。
	MsgError MessageType = "error"
)

// Role 标识连接端在会话中的角色。
type Role string

const (
	// RoleAgent 被控端：采集屏幕、注入输入。
	RoleAgent Role = "agent"
	// RoleController 控制端：观看画面、发出输入。
	RoleController Role = "controller"
)

// Envelope 是所有信封消息的公共头。
// Room 表示会话房间（通常是被控端的设备 ID），From/To 标识收发双方。
type Envelope struct {
	Type MessageType `json:"type"`
	Room string      `json:"room,omitempty"`
	From string      `json:"from,omitempty"`
	To   string      `json:"to,omitempty"`
}

// Hello 上线注册消息。
type Hello struct {
	Envelope
	ID   string `json:"id"`
	Role Role   `json:"role"`
	// Token 预留给鉴权；MVP 阶段为空，生产必须校验（见 docs/ARCHITECTURE.md）。
	Token string `json:"token,omitempty"`
}

// ICEServer 是下发给 WebRTC 客户端的 ICE 服务器配置（STUN/TURN）。
type ICEServer struct {
	URLs       []string `json:"urls"`
	Username   string   `json:"username,omitempty"`
	Credential string   `json:"credential,omitempty"`
}

// HelloAck 注册确认消息。
type HelloAck struct {
	Envelope
	OK     bool   `json:"ok"`
	Reason string `json:"reason,omitempty"`
	Room   string `json:"room,omitempty"`
	Peers  int    `json:"peers,omitempty"`
	// ICE 服务器配置（含短期 TURN 凭证），由 signald 在鉴权通过后下发。
	ICEServers []ICEServer `json:"iceServers,omitempty"`
}

// SessionDesc 承载 SDP 会话描述。
type SessionDesc struct {
	Envelope
	SDP string `json:"sdp"`
}

// Candidate 承载单个 ICE 候选。
type Candidate struct {
	Envelope
	Candidate     string  `json:"candidate"`
	SDPMid        *string `json:"sdpMid,omitempty"`
	SDPMLineIndex *uint16 `json:"sdpMLineIndex,omitempty"`
	UsernameFrag  *string `json:"usernameFragment,omitempty"`
}

// PeerEvent 通知对端上线或下线。
type PeerEvent struct {
	Envelope
	Peer string `json:"peer"`
	Role Role   `json:"role"`
}

// ErrorDetail 信令错误详情。
type ErrorDetail struct {
	Envelope
	Code    string `json:"code"`
	Message string `json:"message"`
}

// Bye 结束会话消息。
type Bye struct {
	Envelope
	Reason string `json:"reason,omitempty"`
}

// Encode 把任意消息编码为 JSON 字节。
func Encode(v any) ([]byte, error) {
	return json.Marshal(v)
}

// DecodeType 只解析出消息类型，用于分派前的快速判断。
func DecodeType(data []byte) (MessageType, error) {
	var h struct {
		Type MessageType `json:"type"`
	}
	if err := json.Unmarshal(data, &h); err != nil {
		return "", err
	}
	if h.Type == "" {
		return "", ErrMissingType
	}
	return h.Type, nil
}
