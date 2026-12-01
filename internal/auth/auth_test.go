package auth

import (
	"encoding/hex"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/caoyingjunz/GoDesk/internal/protocol"
)

func TestSignVerify(t *testing.T) {
	s, err := NewSigner("0123456789abcdef-0123456789abcdef")
	if err != nil {
		t.Fatal(err)
	}
	tok, err := s.Sign("dev-1", protocol.RoleAgent, time.Hour)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(tok, ".") {
		t.Fatalf("token 缺少分隔符: %q", tok)
	}
	c, err := s.VerifyFor(tok, "dev-1", protocol.RoleAgent)
	if err != nil {
		t.Fatalf("校验失败: %v", err)
	}
	if c.Subject != "dev-1" || c.Role != protocol.RoleAgent {
		t.Fatalf("claims 不符: %+v", c)
	}
	if _, err := s.VerifyFor(tok, "dev-2", protocol.RoleAgent); err != ErrIDMismatch {
		t.Fatalf("期望 ID 不匹配，实际 %v", err)
	}
	if _, err := s.VerifyFor(tok, "dev-1", protocol.RoleController); err != ErrRoleMismatch {
		t.Fatalf("期望角色不匹配，实际 %v", err)
	}
}

func TestTokenTamperAndExpiry(t *testing.T) {
	s, err := NewSigner("0123456789abcdef-0123456789abcdef")
	if err != nil {
		t.Fatal(err)
	}
	tok, _ := s.Sign("dev-1", protocol.RoleAgent, time.Hour)
	parts := strings.Split(tok, ".")
	// 篡改 payload 最后一个字符
	p := []byte(parts[0])
	if p[len(p)-1] == 'A' {
		p[len(p)-1] = 'B'
	} else {
		p[len(p)-1] = 'A'
	}
	bad := string(p) + "." + parts[1]
	if _, err := s.Verify(bad); err != ErrBadSignature {
		t.Fatalf("期望签名错误，实际 %v", err)
	}

	now := time.Unix(1000, 0)
	s.SetClock(func() time.Time { return now })
	short, _ := s.Sign("dev-1", protocol.RoleAgent, 10*time.Second)
	now = now.Add(11 * time.Second)
	if _, err := s.Verify(short); err != ErrExpired {
		t.Fatalf("期望过期，实际 %v", err)
	}
}

func TestRejectShortSecret(t *testing.T) {
	if _, err := NewSigner("short"); err != ErrEmptySecret {
		t.Fatalf("期望拒绝短密钥，实际 %v", err)
	}
}

func TestAuditChain(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "audit.jsonl")
	secret := []byte("audit-secret-key-1234567890")
	l, err := NewAuditLogger(path, secret)
	if err != nil {
		t.Fatal(err)
	}
	events := []AuditEvent{
		{Type: EvtRegisterOK, Room: "dev-1", Device: "dev-1", Role: "agent"},
		{Type: EvtSessionStart, Room: "dev-1", Device: "ctrl-1", Role: "controller", Peer: "dev-1"},
		{Type: EvtSessionEnd, Room: "dev-1", Detail: "bye"},
	}
	for _, e := range events {
		if err := l.Append(e); err != nil {
			t.Fatal(err)
		}
	}
	if err := l.Close(); err != nil {
		t.Fatal(err)
	}

	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	lines := strings.Split(strings.TrimSpace(string(data)), "\n")
	if len(lines) != 3 {
		t.Fatalf("期望 3 条记录，实际 %d", len(lines))
	}
	var prev string
	for i, line := range lines {
		var e AuditEvent
		if err := json.Unmarshal([]byte(line), &e); err != nil {
			t.Fatal(err)
		}
		if e.Seq != uint64(i+1) {
			t.Fatalf("第 %d 条 seq 错误: %d", i+1, e.Seq)
		}
		if e.PrevHash != prev {
			t.Fatalf("第 %d 条哈希链断裂: prev=%q 期望 %q", i+1, e.PrevHash, prev)
		}
		// 重算哈希：清空 Hash 后序列化
		e.Hash = ""
		body, _ := json.Marshal(e)
		want := hmacSum(secret, body)
		// 从原始行取回 hash 并 hex 解码
		var orig map[string]any
		json.Unmarshal([]byte(line), &orig)
		got, err := hex.DecodeString(orig["hash"].(string))
		if err != nil {
			t.Fatal(err)
		}
		if string(got) != string(want) {
			t.Fatalf("第 %d 条哈希不匹配", i+1)
		}
		prev = orig["hash"].(string)
	}
}
