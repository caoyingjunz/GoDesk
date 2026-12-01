package turn

import (
	"net"
	"strings"
	"testing"
	"time"

	"github.com/caoyingjunz/GoDesk/internal/protocol"
)

func TestIssueAndAuthCredential(t *testing.T) {
	cfg := DefaultConfig()
	cfg.Addr = "127.0.0.1:0"
	cfg.Secret = []byte("0123456789abcdef-0123456789abcdef")
	s, err := New(cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()

	user, pass, err := s.IssueCredential("dev-1")
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(user, "1") || !strings.HasSuffix(user, ":dev-1") {
		t.Fatalf("用户名格式异常: %q", user)
	}
	if pass == "" {
		t.Fatal("密码为空")
	}
	// 重算密码应一致
	if got := s.credentialFor(user); got != pass {
		t.Fatal("凭证派生不一致")
	}
	// 撤销后不可再认证
	s.RevokeCredential(user)
	s.mu.RLock()
	_, ok := s.allowed[user]
	s.mu.RUnlock()
	if ok {
		t.Fatal("撤销后仍在白名单")
	}
}

func TestICEConfig(t *testing.T) {
	cfg := DefaultConfig()
	cfg.Addr = "127.0.0.1:0"
	cfg.Secret = []byte("0123456789abcdef-0123456789abcdef")
	cfg.PublicIP = "1.2.3.4"
	s, err := New(cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	servers, err := s.ICEConfig("dev-1")
	if err != nil {
		t.Fatal(err)
	}
	if len(servers) != 2 {
		t.Fatalf("期望 STUN + TURN 两项，实际 %d", len(servers))
	}
	if servers[0].URLs[0] == "" || !strings.Contains(servers[0].URLs[0], "stun:") {
		t.Fatalf("STUN 配置异常: %+v", servers[0])
	}
	if len(servers[1].URLs) != 2 || servers[1].Username == "" || servers[1].Credential == "" {
		t.Fatalf("TURN 配置异常: %+v", servers[1])
	}
	// 验证类型可用于 protocol
	var _ []protocol.ICEServer = servers
}

func TestRejectShortSecret(t *testing.T) {
	cfg := DefaultConfig()
	cfg.Secret = []byte("short")
	if _, err := New(cfg); err == nil {
		t.Fatal("期望拒绝短密钥")
	}
}

func TestUDPListenerActive(t *testing.T) {
	cfg := DefaultConfig()
	cfg.Addr = "127.0.0.1:0"
	cfg.Secret = []byte("0123456789abcdef-0123456789abcdef")
	s, err := New(cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	addr := s.Addr().(*net.UDPAddr)
	if addr.Port == 0 {
		t.Fatal("UDP 端口未分配")
	}
	// 短暂等待确保服务进入接收循环
	time.Sleep(20 * time.Millisecond)
}
