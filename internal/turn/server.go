// Package turn 在打洞失败时提供 TURN 中继兜底。
//
// 基于 pion/turn v4，同时监听 UDP 与 TCP；凭证采用 HMAC 动态生成
// （用户名 = "sessionID:deviceID"，密码按周期轮换），避免静态凭证长期有效。
// 服务端只转发字节、不接触媒体明文。
package turn

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"fmt"
	"net"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/caoyingjunz/GoDesk/internal/protocol"
	pionturn "github.com/pion/turn/v4"
)

// Config TURN 服务配置。
type Config struct {
	Addr       string        // 监听地址，如 0.0.0.0:3478
	Realm      string        // 认证域
	Secret     []byte        // 动态凭证 HMAC 密钥
	Credential time.Duration // 凭证有效期，默认 1 小时
	PublicIP   string        // 对外公布的 IP，用于生成 relay 地址
}

func DefaultConfig() Config {
	return Config{
		Addr: ":3478", Realm: "godesk", Credential: time.Hour,
	}
}

// Server 封装 TURN 服务。
type Server struct {
	cfg     Config
	server  *pionturn.Server
	udpConn net.PacketConn
	tcpList net.Listener
	mu      sync.RWMutex
	allowed map[string]bool // 已签发的用户名白名单
	closed  bool
}

// New 创建并启动 TURN 服务。
func New(cfg Config) (*Server, error) {
	if len(cfg.Secret) < 16 {
		return nil, errors.New("turn: secret too short")
	}
	if cfg.Realm == "" {
		cfg.Realm = "godesk"
	}
	if cfg.Credential <= 0 {
		cfg.Credential = time.Hour
	}

	s := &Server{cfg: cfg, allowed: make(map[string]bool)}

	// UDP 监听
	udp, err := net.ListenPacket("udp", cfg.Addr)
	if err != nil {
		return nil, fmt.Errorf("turn: listen udp: %w", err)
	}
	s.udpConn = udp

	// relay 地址生成器：NAT 场景下 UDP 公布公网 IP，否则用本机监听 IP；端口由系统分配。
	relayIP := relayAddressFor(cfg.Addr)
	var udpGenerator pionturn.RelayAddressGenerator = &pionturn.RelayAddressGeneratorNone{Address: relayIP}
	if cfg.PublicIP != "" {
		udpGenerator = &pionturn.RelayAddressGeneratorStatic{
			RelayAddress: net.ParseIP(cfg.PublicIP),
			Address:      relayIP,
		}
	}

	// 同端口 TCP 监听（尽力而为；端口被占用时降级为 UDP-only）
	var listeners []pionturn.ListenerConfig
	if tcp, err := net.Listen("tcp", cfg.Addr); err == nil {
		s.tcpList = tcp
		listeners = append(listeners, pionturn.ListenerConfig{
			Listener:              tcp,
			RelayAddressGenerator: &pionturn.RelayAddressGeneratorNone{Address: relayIP},
		})
	}

	authHandler := func(username, realm string, srcAddr net.Addr) ([]byte, bool) {
		s.mu.RLock()
		ok := s.allowed[username]
		s.mu.RUnlock()
		if !ok || realm != cfg.Realm {
			return nil, false
		}
		// 校验用户名中的过期时间：username = "<expUnix>:<deviceID>"
		parts := strings.SplitN(username, ":", 2)
		if len(parts) != 2 {
			return nil, false
		}
		exp, err := strconv.ParseInt(parts[0], 10, 64)
		if err != nil || time.Now().Unix() >= exp {
			return nil, false
		}
		password := s.credentialFor(username)
		return pionturn.GenerateAuthKey(username, cfg.Realm, password), true
	}

	srv, err := pionturn.NewServer(pionturn.ServerConfig{
		Realm:             cfg.Realm,
		AuthHandler:       authHandler,
		PacketConnConfigs: []pionturn.PacketConnConfig{{PacketConn: udp, RelayAddressGenerator: udpGenerator}},
		ListenerConfigs:   listeners,
	})
	if err != nil {
		udp.Close()
		if s.tcpList != nil {
			s.tcpList.Close()
		}
		return nil, fmt.Errorf("turn: new server: %w", err)
	}
	s.server = srv
	return s, nil
}

// credentialFor 用 HMAC 从用户名派生密码，服务端无需存储密码明文。
func (s *Server) credentialFor(username string) string {
	mac := hmac.New(sha256.New, s.cfg.Secret)
	mac.Write([]byte(username))
	return base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
}

// IssueCredential 为设备签发一份 TURN 凭证，返回用户名与密码。
// 调用方（signald）把它随 hello_ack 下发给客户端。
func (s *Server) IssueCredential(deviceID string) (username, password string, err error) {
	if deviceID == "" {
		return "", "", errors.New("turn: empty device id")
	}
	exp := time.Now().Add(s.cfg.Credential).Unix()
	username = fmt.Sprintf("%d:%s", exp, deviceID)
	password = s.credentialFor(username)
	s.mu.Lock()
	s.allowed[username] = true
	s.mu.Unlock()
	return username, password, nil
}

// RevokeCredential 撤销凭证（设备下线时调用）。
func (s *Server) RevokeCredential(username string) {
	s.mu.Lock()
	delete(s.allowed, username)
	s.mu.Unlock()
}

// ICEConfig 生成下发给 WebRTC 客户端的 ICE 服务器配置。
func (s *Server) ICEConfig(deviceID string) ([]protocol.ICEServer, error) {
	user, pass, err := s.IssueCredential(deviceID)
	if err != nil {
		return nil, err
	}
	host := s.cfg.PublicIP
	if host == "" {
		h, _, err := net.SplitHostPort(s.cfg.Addr)
		if err == nil && (h == "" || h == "0.0.0.0" || h == "::") {
			host = publicIP()
		} else {
			host = h
		}
	}
	addr := net.JoinHostPort(host, portOf(s.cfg.Addr))
	return []protocol.ICEServer{
		{URLs: []string{"stun:" + addr}},
		{URLs: []string{"turn:" + addr + "?transport=udp", "turn:" + addr + "?transport=tcp"}, Username: user, Credential: pass},
	}, nil
}

// Close 停止服务。
func (s *Server) Close() error {
	s.mu.Lock()
	s.closed = true
	s.mu.Unlock()
	if s.server != nil {
		return s.server.Close()
	}
	return nil
}

// Addr 返回实际 UDP 监听地址。
func (s *Server) Addr() net.Addr { return s.udpConn.LocalAddr() }

func portOf(addr string) string {
	_, p, err := net.SplitHostPort(addr)
	if err != nil {
		return "3478"
	}
	return p
}

// relayAddressFor 从监听地址推导 relay 绑定 IP。
func relayAddressFor(addr string) string {
	h, _, err := net.SplitHostPort(addr)
	if err != nil {
		return "0.0.0.0"
	}
	if h == "" || h == "::" {
		return "0.0.0.0"
	}
	return h
}

// publicIP 尽力获取本机出口 IP（本地回环时退化为 127.0.0.1）。
func publicIP() string {
	conn, err := net.DialTimeout("udp", "8.8.8.8:80", time.Second)
	if err != nil {
		return "127.0.0.1"
	}
	defer conn.Close()
	h, _, err := net.SplitHostPort(conn.LocalAddr().String())
	if err != nil {
		return "127.0.0.1"
	}
	return h
}
