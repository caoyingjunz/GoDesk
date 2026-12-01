package signal

import (
	"sync"
	"time"

	"github.com/caoyingjunz/GoDesk/internal/protocol"
	"github.com/gorilla/websocket"
)

// client 代表一条 WebSocket 信令连接。
// send 用带缓冲通道串行化写出，避免多个 goroutine 同时写同一连接。
type client struct {
	conn *websocket.Conn
	hub  *Hub

	id       string // 连接自身的唯一标识
	room     string // 所在会话房间（通常是被控端设备 ID）
	role     protocol.Role
	remoteIP string // 对端 IP（审计用）

	send    chan []byte
	done    chan struct{}
	once    sync.Once
	writeMu sync.Mutex
}

func newClient(conn *websocket.Conn, hub *Hub) *client {
	return &client{
		conn: conn,
		hub:  hub,
		send: make(chan []byte, 32),
		done: make(chan struct{}),
	}
}

// sendMsg 把消息编码后投递到写队列。非阻塞语义由调用方决定（此处为阻塞投递）。
func (c *client) sendMsg(v any) error {
	b, err := protocol.Encode(v)
	if err != nil {
		return err
	}
	c.send <- b
	return nil
}

// writePump 从 send 队列取消息写到 socket，并周期性发送 ping 保活。
func (c *client) writePump() {
	ticker := time.NewTicker(30 * time.Second)
	defer ticker.Stop()
	defer c.conn.Close()

	for {
		select {
		case msg, ok := <-c.send:
			if !ok {
				c.writeMu.Lock()
				_ = c.conn.WriteMessage(websocket.CloseMessage, nil)
				c.writeMu.Unlock()
				return
			}
			c.writeMu.Lock()
			c.conn.SetWriteDeadline(time.Now().Add(10 * time.Second))
			err := c.conn.WriteMessage(websocket.TextMessage, msg)
			c.writeMu.Unlock()
			if err != nil {
				return
			}
		case <-ticker.C:
			c.writeMu.Lock()
			err := c.conn.WriteMessage(websocket.PingMessage, nil)
			c.writeMu.Unlock()
			if err != nil {
				return
			}
		case <-c.done:
			return
		}
	}
}

// close 幂等关闭连接，触发 writePump 退出。
func (c *client) close() {
	c.once.Do(func() {
		close(c.done)
		c.conn.Close()
	})
}
