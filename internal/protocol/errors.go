package protocol

import "errors"

var (
	// ErrMissingType 表示消息缺少 type 字段。
	ErrMissingType = errors.New("protocol: missing message type")
	// ErrUnknownType 表示收到无法识别的消息类型。
	ErrUnknownType = errors.New("protocol: unknown message type")
	// ErrNotRegistered 表示连接尚未完成注册就发起了会话操作。
	ErrNotRegistered = errors.New("protocol: connection not registered")
	// ErrPeerNotFound 表示目标设备当前不在线。
	ErrPeerNotFound = errors.New("protocol: peer not found")
	// ErrRoomFull 表示会话房间已满（每个房间至多一个被控端 + 一个控制端）。
	ErrRoomFull = errors.New("protocol: room is full")
)
