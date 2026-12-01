package relay

import (
	"bytes"
	"io"
	"testing"
)

// pair 是一对内存中的双向管道，模拟中继两端的连接。
type memConn struct {
	in  *bytes.Buffer
	out *bytes.Buffer
}

func (m *memConn) Read(p []byte) (int, error)  { return m.in.Read(p) }
func (m *memConn) Write(p []byte) (int, error) { return m.out.Write(p) }
func (m *memConn) Close() error                { return nil }

func TestSessionPump(t *testing.T) {
	// a 写 -> b 读
	a := &memConn{in: bytes.NewBufferString("a-to-b"), out: &bytes.Buffer{}}
	b := &memConn{in: bytes.NewBufferString("b-to-a"), out: &bytes.Buffer{}}
	s := NewSession("s1", a, b)
	if err := s.Pump(); err != nil && err != io.EOF {
		t.Fatalf("pump: %v", err)
	}
	if got := b.out.String(); got != "a-to-b" {
		t.Errorf("a->b = %q", got)
	}
	if got := a.out.String(); got != "b-to-a" {
		t.Errorf("b->a = %q", got)
	}
	if !s.closed {
		t.Error("session should be closed after pump")
	}
}
