package signal

import (
	"sync"
	"time"

	"github.com/gorilla/websocket"
)

// ClientConn 是信令服务客户端连接的薄封装，串行化写操作。
type ClientConn struct {
	conn *websocket.Conn
	mu   sync.Mutex
}

// Dial 连接到信令服务。
func Dial(url string) (*ClientConn, error) {
	c, _, err := websocket.DefaultDialer.Dial(url, nil)
	if err != nil {
		return nil, err
	}
	return &ClientConn{conn: c}, nil
}

// Send 发送一条 JSON 消息。
func (c *ClientConn) Send(v any) error {
	b, err := marshal(v)
	if err != nil {
		return err
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	c.conn.SetWriteDeadline(time.Now().Add(10 * time.Second))
	return c.conn.WriteMessage(websocket.TextMessage, b)
}

// Read 读取下一条消息原始字节。
func (c *ClientConn) Read() ([]byte, error) {
	_, data, err := c.conn.ReadMessage()
	return data, err
}

// Close 关闭连接。
func (c *ClientConn) Close() error { return c.conn.Close() }
