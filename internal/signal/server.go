// Package signal 实现 GoDesk 的信令服务：设备发现、房间管理与 WebRTC 会话协商转发。
//
// 信令服务不接触任何媒体像素，只转发 SDP 与 ICE 候选，因此是纯 Go、无 cgo、
// 可水平扩展的组件。这一点与方案中"Go 适合控制面、媒体面交给 C/Rust"的判断一致。
package signal

import (
	"encoding/json"
	"log"
	"net"
	"net/http"
	"strings"
	"sync/atomic"
	"time"

	"github.com/caoyingjunz/GoDesk/internal/auth"
	"github.com/caoyingjunz/GoDesk/internal/protocol"
	"github.com/gorilla/websocket"
)

// Server 是信令 HTTP/WebSocket 服务。
type Server struct {
	hub      *Hub
	upgrader websocket.Upgrader
	conns    atomic.Int64
	logger   *log.Logger
	opts     Options
}

// NewServer 构造信令服务。
func NewServer(logger *log.Logger) *Server {
	if logger == nil {
		logger = log.Default()
	}
	return &Server{
		hub:    newHub(),
		logger: logger,
		upgrader: websocket.Upgrader{
			ReadBufferSize:  4096,
			WriteBufferSize: 4096,
			// MVP 阶段允许所有来源；生产必须校验 Origin（见 docs/ARCHITECTURE.md）。
			CheckOrigin: func(r *http.Request) bool { return true },
		},
	}
}

// Handler 返回信令 WebSocket 的 HTTP handler，挂载路径由调用方决定（默认 /signal）。
func (s *Server) Handler() http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		conn, err := s.upgrader.Upgrade(w, r, nil)
		if err != nil {
			s.logger.Printf("signal: upgrade failed: %v", err)
			return
		}
		conn.SetReadLimit(1 << 20) // 1 MiB，SDP 足够，防止异常大包
		s.conns.Add(1)
		defer s.conns.Add(-1)

		c := newClient(conn, s.hub)
		c.remoteIP = remoteIP(r)
		go c.writePump()
		s.readLoop(c)
	}
}

// readLoop 读取并分派一条连接上的所有信令消息。
func (s *Server) readLoop(c *client) {
	defer func() {
		c.hub.unregister(c.room, c)
		c.close()
		close(c.send)
	}()

	for {
		_, data, err := c.conn.ReadMessage()
		if err != nil {
			return
		}
		typ, err := protocol.DecodeType(data)
		if err != nil {
			s.replyError(c, "BAD_MESSAGE", err.Error())
			continue
		}

		switch typ {
		case protocol.MsgHello:
			s.onHello(c, data)
		case protocol.MsgOffer, protocol.MsgAnswer, protocol.MsgCandidate, protocol.MsgBye:
			s.forward(c, typ, data)
		default:
			s.replyError(c, "UNKNOWN_TYPE", string(typ))
		}
	}
}

// onHello 处理注册：校验字段、登记到房间、把在线对端通知给双方。
func (s *Server) onHello(c *client, data []byte) {
	var hello protocol.Hello
	if err := json.Unmarshal(data, &hello); err != nil {
		s.replyError(c, "BAD_HELLO", err.Error())
		return
	}
	id := strings.TrimSpace(hello.ID)
	if id == "" {
		s.replyError(c, "BAD_HELLO", "empty id")
		return
	}
	if hello.Role != protocol.RoleAgent && hello.Role != protocol.RoleController {
		s.replyError(c, "BAD_HELLO", "unknown role")
		return
	}

	// 鉴权：配置了 Signer 时强制校验设备令牌。
	if s.opts.Signer != nil {
		if _, err := s.opts.Signer.VerifyFor(hello.Token, id, hello.Role); err != nil {
			s.logger.Printf("signal: auth rejected %s %s: %v", hello.Role, id, err)
			s.replyError(c, "UNAUTHORIZED", err.Error())
			s.audit(auth.EvtRegisterFail, id, id, string(hello.Role), c.remoteIP, err.Error())
			return
		}
	}

	// 房间名：被控端用自身 ID 建房；控制端在 Hello.Room 里指定要加入的目标设备 ID。
	// 这样连接标识（c.id）与会话房间（c.room）解耦，两端才能进入同一个房间。
	roomName := strings.TrimSpace(hello.Room)
	if roomName == "" {
		roomName = id
	}
	c.id = id
	c.room = roomName
	c.role = hello.Role
	peer, _ := s.hub.register(roomName, c)

	ack := protocol.HelloAck{
		Envelope: protocol.Envelope{Type: protocol.MsgHelloAck, Room: roomName},
		OK:       true,
		Room:     roomName,
	}
	// 下发 ICE 服务器配置（含短期 TURN 凭证），供打洞失败时中继兜底。
	if s.opts.ICEProvider != nil {
		if servers, err := s.opts.ICEProvider(id); err == nil {
			ack.ICEServers = servers
		} else {
			s.logger.Printf("signal: ICE config for %s: %v", id, err)
		}
	}
	if err := c.sendMsg(ack); err != nil {
		return
	}
	s.audit(auth.EvtRegisterOK, roomName, id, string(hello.Role), c.remoteIP, "")

	// 任何一方上线后，把对端在线状态广播给彼此，控制端据此决定是否发起 offer。
	if peer != nil {
		ev := protocol.PeerEvent{
			Envelope: protocol.Envelope{Type: protocol.MsgPeerOnline, Room: roomName, From: peer.id},
			Peer:     peer.id,
			Role:     peer.role,
		}
		if err := c.sendMsg(ev); err != nil {
			return
		}
		back := protocol.PeerEvent{
			Envelope: protocol.Envelope{Type: protocol.MsgPeerOnline, Room: roomName, From: c.id},
			Peer:     c.id,
			Role:     c.role,
		}
		_ = peer.sendMsg(back)
		s.audit(auth.EvtSessionStart, roomName, c.id, string(c.role), c.remoteIP, "peer="+peer.id)
		s.logger.Printf("signal: room %q: %s %s paired with %s %s", roomName, c.role, c.id, peer.role, peer.id)
	} else {
		s.logger.Printf("signal: room %q: %s %s waiting for peer", roomName, c.role, c.id)
	}
}

// forward 把 SDP/候选/结束消息透传给房间内的对端，并补齐 from/to 字段。
func (s *Server) forward(c *client, typ protocol.MessageType, data []byte) {
	if c.id == "" {
		s.replyError(c, "NOT_REGISTERED", protocol.ErrNotRegistered.Error())
		return
	}
	peer := s.hub.peerOf(c.room, c)
	if peer == nil {
		// 对端尚未在线：丢弃会话消息。控制端应在收到 peer_online 后再发 offer。
		s.logger.Printf("signal: drop %s from %s: peer not online", typ, c.id)
		return
	}

	// 透传原始载荷，仅补写路由字段，避免按具体类型重新 marshal 时丢失 SDP/candidate 等字段。
	var env map[string]any
	if err := json.Unmarshal(data, &env); err != nil {
		s.replyError(c, "BAD_MESSAGE", err.Error())
		return
	}
	env["type"] = string(typ)
	env["room"] = c.room
	env["from"] = c.id
	env["to"] = peer.id
	out, err := json.Marshal(env)
	if err != nil {
		s.logger.Printf("signal: marshal %s failed: %v", typ, err)
		return
	}
	// out 已是编码后的 JSON 字节，直接投递，避免二次 marshal 变成 base64 字符串。
	peer.send <- out
}

// replyError 向单个连接返回结构化错误。
func (s *Server) replyError(c *client, code, msg string) {
	e := protocol.ErrorDetail{
		Envelope: protocol.Envelope{Type: protocol.MsgError},
		Code:     code,
		Message:  msg,
	}
	select {
	case c.send <- mustJSON(e):
	default:
	}
}

func mustJSON(v any) []byte {
	b, _ := json.Marshal(v)
	return b
}

// Connections 返回当前在线连接数，供健康检查使用。
func (s *Server) Connections() int64 { return s.conns.Load() }

// NewMux 组装信令服务的路由（/signal 与 /healthz）。
func (s *Server) NewMux() *http.ServeMux {
	mux := http.NewServeMux()
	mux.HandleFunc("/signal", s.Handler())
	mux.HandleFunc("/healthz", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte(`{"status":"ok","connections":` + itoa(s.Connections()) + `}`))
	})
	return mux
}

func itoa(n int64) string {
	if n == 0 {
		return "0"
	}
	var buf [20]byte
	i := len(buf)
	for n > 0 {
		i--
		buf[i] = byte('0' + n%10)
		n /= 10
	}
	return string(buf[i:])
}

// audit 记录一条审计事件（未配置 AuditLogger 时为空操作）。
func (s *Server) audit(typ auth.AuditEventType, room, device, role, ip, detail string) {
	if s.opts.Audit == nil {
		return
	}
	_ = s.opts.Audit.Append(auth.AuditEvent{
		Type: typ, Room: room, Device: device, Role: role, RemoteIP: ip, Detail: detail,
	})
}

// remoteIP 从 HTTP 请求提取对端 IP（忽略端口）。
func remoteIP(r *http.Request) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return r.RemoteAddr
	}
	return host
}

// ShutdownDeadline 给出优雅关闭时等待连接收尾的最长时间。
const ShutdownDeadline = 5 * time.Second
