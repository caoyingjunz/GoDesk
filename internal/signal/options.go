package signal

import (
	"github.com/caoyingjunz/GoDesk/internal/auth"
	"github.com/caoyingjunz/GoDesk/internal/protocol"
)

// Options 是信令服务的可选增强（鉴权、审计、ICE 下发）。
// 所有字段为空时保持 MVP 行为（不鉴权、不审计、不下发 ICE），保证向后兼容。
type Options struct {
	Signer      *auth.Signer                                        // 非空时校验 Hello.Token
	Audit       *auth.AuditLogger                                   // 非空时记录会话审计
	ICEProvider func(deviceID string) ([]protocol.ICEServer, error) // 非空时随 hello_ack 下发
}

// WithOptions 把增强配置注入 Server（需在服务启动前调用）。
func (s *Server) WithOptions(o Options) *Server {
	s.opts = o
	return s
}
