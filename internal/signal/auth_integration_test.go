package signal

import (
	"encoding/json"
	"log"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/caoyingjunz/GoDesk/internal/auth"
	"github.com/caoyingjunz/GoDesk/internal/protocol"
	"github.com/gorilla/websocket"
)

// TestAuthIntegration 验证 signald 接线后：无 token 被拒、合法 token 通过、审计落盘。
func TestAuthIntegration(t *testing.T) {
	signer, err := auth.NewSigner("0123456789abcdef-0123456789abcdef")
	if err != nil {
		t.Fatal(err)
	}
	auditPath := filepath.Join(t.TempDir(), "audit.jsonl")
	audit, err := auth.NewAuditLogger(auditPath, []byte("audit-secret-key-1234567890"))
	if err != nil {
		t.Fatal(err)
	}
	defer audit.Close()

	srv := NewServer(log.New(os.Stderr, "[test] ", 0)).WithOptions(Options{
		Signer: signer, Audit: audit,
	})
	httpSrv := httptest.NewServer(srv.NewMux())
	defer httpSrv.Close()
	url := "ws" + strings.TrimPrefix(httpSrv.URL, "http") + "/signal"

	// 1. 无 token 连接应收到 UNAUTHORIZED
	conn, _, err := websocket.DefaultDialer.Dial(url, nil)
	if err != nil {
		t.Fatal(err)
	}
	conn.WriteJSON(protocol.Hello{
		Envelope: protocol.Envelope{Type: protocol.MsgHello},
		ID:       "dev-1", Role: protocol.RoleAgent,
	})
	conn.SetReadDeadline(time.Now().Add(2 * time.Second))
	_, data, err := conn.ReadMessage()
	if err != nil {
		t.Fatal(err)
	}
	var errMsg protocol.ErrorDetail
	json.Unmarshal(data, &errMsg)
	if errMsg.Code != "UNAUTHORIZED" {
		t.Fatalf("期望 UNAUTHORIZED，实际: %s", string(data))
	}
	conn.Close()

	// 2. 合法 token 应收到 hello_ack ok
	tok, _ := signer.Sign("dev-2", protocol.RoleAgent, time.Hour)
	conn2, _, err := websocket.DefaultDialer.Dial(url, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer conn2.Close()
	conn2.WriteJSON(protocol.Hello{
		Envelope: protocol.Envelope{Type: protocol.MsgHello},
		ID:       "dev-2", Role: protocol.RoleAgent, Token: tok,
	})
	conn2.SetReadDeadline(time.Now().Add(2 * time.Second))
	_, data, err = conn2.ReadMessage()
	if err != nil {
		t.Fatal(err)
	}
	var ack protocol.HelloAck
	json.Unmarshal(data, &ack)
	if !ack.OK {
		t.Fatalf("期望注册成功，实际: %s", string(data))
	}

	// 3. 审计应记录一次失败 + 一次成功
	raw, _ := os.ReadFile(auditPath)
	lines := strings.Split(strings.TrimSpace(string(raw)), "\n")
	if len(lines) < 2 {
		t.Fatalf("期望至少 2 条审计记录，实际 %d", len(lines))
	}
	joined := string(raw)
	if !strings.Contains(joined, string(auth.EvtRegisterFail)) {
		t.Fatal("审计缺少 register.fail")
	}
	if !strings.Contains(joined, string(auth.EvtRegisterOK)) {
		t.Fatal("审计缺少 register.ok")
	}
}
