package auth

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sync"
	"time"
)

// AuditEventType 审计事件类型。
type AuditEventType string

const (
	EvtRegisterOK   AuditEventType = "register.ok"
	EvtRegisterFail AuditEventType = "register.fail"
	EvtSessionStart AuditEventType = "session.start"
	EvtSessionEnd   AuditEventType = "session.end"
	EvtControlInput AuditEventType = "control.input"
	EvtPeerOffline  AuditEventType = "peer.offline"
)

// AuditEvent 一条会话审计记录。
// 远控属强监管场景，审计日志要求留存 ≥6 个月、防篡改；此处实现追加写 + HMAC 哈希链，
// 下游可对接集中日志与加密存储。
type AuditEvent struct {
	Seq      uint64         `json:"seq"`
	Time     time.Time      `json:"time"`
	Type     AuditEventType `json:"type"`
	Room     string         `json:"room,omitempty"`
	Device   string         `json:"device,omitempty"`
	Peer     string         `json:"peer,omitempty"`
	Role     string         `json:"role,omitempty"`
	RemoteIP string         `json:"remote_ip,omitempty"`
	Detail   string         `json:"detail,omitempty"`
	PrevHash string         `json:"prev,omitempty"`
	Hash     string         `json:"hash"`
}

// AuditLogger 以 JSONL 追加写审计日志，并用 HMAC-SHA256 把每条记录串成哈希链，
// 任何中间修改都会导致后续哈希校验失败。
type AuditLogger struct {
	mu       sync.Mutex
	file     *os.File
	secret   []byte
	seq      uint64
	prevHash string
}

// NewAuditLogger 打开（或创建）审计日志文件。目录不存在时自动创建。
func NewAuditLogger(path string, secret []byte) (*AuditLogger, error) {
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return nil, err
	}
	f, err := os.OpenFile(path, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o600)
	if err != nil {
		return nil, err
	}
	return &AuditLogger{file: f, secret: secret}, nil
}

// Append 追加一条事件。线程安全。
func (l *AuditLogger) Append(e AuditEvent) error {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.seq++
	e.Seq = l.seq
	if e.Time.IsZero() {
		e.Time = time.Now().UTC()
	}
	e.PrevHash = l.prevHash
	// 计算哈希时排除 Hash 字段本身。
	e.Hash = ""
	body, err := json.Marshal(e)
	if err != nil {
		return err
	}
	mac := hmacSum(l.secret, body)
	e.Hash = fmt.Sprintf("%x", mac)
	line, err := json.Marshal(e)
	if err != nil {
		return err
	}
	if _, err := l.file.Write(append(line, '\n')); err != nil {
		return err
	}
	l.prevHash = e.Hash
	return nil
}

// Close 关闭日志文件。
func (l *AuditLogger) Close() error {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.file.Close()
}

// hmacSum 单独封装便于测试替换。
var hmacSum = func(secret, data []byte) []byte {
	mac := hmac.New(sha256.New, secret)
	mac.Write(data)
	return mac.Sum(nil)
}
