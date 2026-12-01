package signal

import (
	"sync"

	"github.com/caoyingjunz/GoDesk/internal/protocol"
)

// room 是一个会话房间，以被控端设备 ID 为键。
// 设计上每个房间至多一个 agent 与一个 controller——MVP 只做一对一，
// 多人协作属于方案里明确"暂不做"的范畴。
type room struct {
	id         string
	agent      *client
	controller *client
}

// Hub 维护设备 ID 到房间的映射，负责在两端之间转发信令。
// 所有状态变更都在 mu 保护下进行；对端指针复制后到锁外发送，避免持锁写网络。
type Hub struct {
	mu    sync.RWMutex
	rooms map[string]*room
}

func newHub() *Hub {
	return &Hub{rooms: make(map[string]*room)}
}

// register 把已通过 hello 校验的连接登记进房间。
// 返回同房间的对端（若已在线）。同一角色重复上线会顶替旧连接。
func (h *Hub) register(id string, c *client) (*client, error) {
	h.mu.Lock()
	defer h.mu.Unlock()

	r := h.rooms[id]
	if r == nil {
		r = &room{id: id}
		h.rooms[id] = r
	}

	var peer *client
	switch c.role {
	case protocol.RoleAgent:
		if r.agent != nil && r.agent != c {
			r.agent.close()
		}
		r.agent = c
		peer = r.controller
	case protocol.RoleController:
		if r.controller != nil && r.controller != c {
			r.controller.close()
		}
		r.controller = c
		peer = r.agent
	}

	return peer, nil
}

// unregister 移除连接；房间空了则一并删除。返回仍留在房间里的对端。
func (h *Hub) unregister(id string, c *client) *client {
	h.mu.Lock()
	defer h.mu.Unlock()

	r := h.rooms[id]
	if r == nil {
		return nil
	}
	if r.agent == c {
		r.agent = nil
	}
	if r.controller == c {
		r.controller = nil
	}
	var peer *client
	if r.agent != nil && r.controller != nil {
		// 理论上不会同时两端残留（一对一），保守返回空。
		peer = nil
	} else if r.agent != nil {
		peer = r.agent
	} else if r.controller != nil {
		peer = r.controller
	}
	if r.agent == nil && r.controller == nil {
		delete(h.rooms, id)
	}
	return peer
}

// peerOf 返回房间内与 c 相对的一端。
func (h *Hub) peerOf(id string, c *client) *client {
	h.mu.RLock()
	defer h.mu.RUnlock()
	r := h.rooms[id]
	if r == nil {
		return nil
	}
	if r.agent == c {
		return r.controller
	}
	if r.controller == c {
		return r.agent
	}
	return nil
}
