// Package relay 实现 TURN 之外的应用层中继兜底。
//
// 方案原则：中继只转发字节、不转码、不解密（端到端密钥由会话协商产生，
// 服务端不落明文密钥）。当 P2P 打洞失败时，两端通过中继建立会话。
// 本文件提供转发核心的数据结构与路由逻辑，网络传输层保持可替换。
package relay

import (
	"io"
	"sync"
)

// Session 表示一条中继会话，两端各持一个字节流端点。
// 中继不解析载荷内容——这与方案"只转发不转码"一致。
type Session struct {
	mu     sync.Mutex
	id     string
	a, b   io.ReadWriteCloser
	closed bool
}

func NewSession(id string, a, b io.ReadWriteCloser) *Session {
	return &Session{id: id, a: a, b: b}
}

// Pump 在两端之间双向拷贝字节，任一端结束即整体关闭。
// 通过 sync.Once 保证两个方向都退出时只关闭一次资源。
func (s *Session) Pump() error {
	var once sync.Once
	closeAll := func() {
		once.Do(func() {
			s.mu.Lock()
			s.closed = true
			s.mu.Unlock()
			s.a.Close()
			s.b.Close()
		})
	}
	errCh := make(chan error, 2)
	go func() { _, err := io.Copy(s.b, s.a); errCh <- err; closeAll() }()
	go func() { _, err := io.Copy(s.a, s.b); errCh <- err; closeAll() }()
	// 等待两个方向都结束
	e1 := <-errCh
	e2 := <-errCh
	if e1 != nil && e1 != io.EOF {
		return e1
	}
	if e2 != nil && e2 != io.EOF {
		return e2
	}
	return nil
}

func (s *Session) ID() string { return s.id }
