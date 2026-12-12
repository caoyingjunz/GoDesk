package main

import (
	"context"
	"encoding/json"
	"log"
	"sync"

	"github.com/caoyingjunz/GoDesk/internal/capture"
	"github.com/caoyingjunz/GoDesk/internal/config"
	"github.com/caoyingjunz/GoDesk/internal/encode"
	"github.com/caoyingjunz/GoDesk/internal/input"
	"github.com/caoyingjunz/GoDesk/internal/protocol"
	"github.com/pion/webrtc/v4"
)

// session 持有一条 WebRTC 会话的所有资源。被控端同一时刻只服务一个控制端（MVP 一对一）。
//
// 两个关键时序点（WebRTC 常见坑）：
//  1. DataChannel 由控制端创建，被控端通过 OnDataChannel 回调被动拿到，不能同步等待。
//  2. ICE candidate 可能早于 SDP answer 到达，必须先缓存，等 remote description 就绪再 Add。
type session struct {
	cfg    config.Agent
	logger *log.Logger
	ctx    context.Context

	mu sync.Mutex
	pc *webrtc.PeerConnection

	// 信令下发的 ICE 服务器（含短期 TURN 凭证），用于打洞失败时中继兜底。
	iceServers []webrtc.ICEServer

	// 早到的候选，等待 remote description 就绪后 flush。
	pending []webrtc.ICECandidateInit

	cancelFrames context.CancelFunc
	injector     input.Injector
}

func newSession(cfg config.Agent, logger *log.Logger, ctx context.Context) *session {
	return &session{cfg: cfg, logger: logger, ctx: ctx}
}

// setICEServers 保存信令下发的 ICE 配置，供后续建连使用。
func (s *session) setICEServers(servers []webrtc.ICEServer) {
	s.mu.Lock()
	s.iceServers = servers
	s.mu.Unlock()
}

// onCandidate 由 main 注入，把候选通过信令发回控制端。
var candidateHandler func(protocol.Candidate)

// acceptOffer 用远端 offer 建连，返回本地 answer SDP。
// 数据通道通过回调异步启动，不在本函数内等待。
func (s *session) acceptOffer(sdp string) (string, error) {
	s.mu.Lock()
	if s.pc != nil {
		_ = s.pc.Close()
	}
	s.stopFramesLocked()
	s.pending = nil
	iceServers := append([]webrtc.ICEServer(nil), s.iceServers...)
	s.mu.Unlock()

	pc, err := webrtc.NewPeerConnection(webrtc.Configuration{ICEServers: iceServers})
	if err != nil {
		return "", err
	}

	// 控制端创建的数据通道在这里拿到；ready 后启动采集与注入循环。
	pc.OnDataChannel(func(dc *webrtc.DataChannel) {
		s.logger.Printf("data channel %q opened", dc.Label())
		go s.pumpFrames(dc)
		s.pumpInput(dc)
	})

	pc.OnICECandidate(func(c *webrtc.ICECandidate) {
		if c == nil {
			return
		}
		s.sendCandidate(c)
	})

	if err := pc.SetRemoteDescription(webrtc.SessionDescription{
		Type: webrtc.SDPTypeOffer, SDP: sdp,
	}); err != nil {
		return "", err
	}

	// remote description 就绪，flush 早到的候选。
	s.mu.Lock()
	s.pc = pc
	pending := s.pending
	s.pending = nil
	s.mu.Unlock()
	for _, c := range pending {
		if err := pc.AddICECandidate(c); err != nil {
			s.logger.Printf("flush candidate: %v", err)
		}
	}

	answer, err := pc.CreateAnswer(nil)
	if err != nil {
		return "", err
	}
	if err := pc.SetLocalDescription(answer); err != nil {
		return "", err
	}
	return pc.LocalDescription().SDP, nil
}

func (s *session) sendCandidate(c *webrtc.ICECandidate) {
	if candidateHandler == nil {
		return
	}
	j := c.ToJSON()
	candidateHandler(protocol.Candidate{
		Envelope:      protocol.Envelope{Type: protocol.MsgCandidate},
		Candidate:     j.Candidate,
		SDPMid:        j.SDPMid,
		SDPMLineIndex: j.SDPMLineIndex,
		UsernameFrag:  j.UsernameFragment,
	})
}

// addCandidate 缓存或立即添加候选，取决于 remote description 是否已就绪。
func (s *session) addCandidate(c protocol.Candidate) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	init := webrtc.ICECandidateInit{
		Candidate:        c.Candidate,
		SDPMid:           c.SDPMid,
		SDPMLineIndex:    c.SDPMLineIndex,
		UsernameFragment: c.UsernameFrag,
	}
	if s.pc == nil || s.pc.RemoteDescription() == nil {
		s.pending = append(s.pending, init)
		return nil
	}
	return s.pc.AddICECandidate(init)
}

// pumpFrames 采集→编码→DataChannel 发送循环。
func (s *session) pumpFrames(dc *webrtc.DataChannel) {
	ctx, cancel := context.WithCancel(s.ctx)
	s.mu.Lock()
	s.cancelFrames = cancel
	s.mu.Unlock()
	defer cancel()

	capCfg := capture.Config{FPS: s.cfg.FPS, Display: -1}
	cap, err := encode.NewCapture(s.cfg.Capture, capCfg)
	if err != nil {
		s.logger.Printf("create capture (%s): %v", s.cfg.Capture, err)
		return
	}
	defer cap.Close()
	w, h := cap.Bounds()
	encCfg := encode.DefaultConfig()
	encCfg.FPS = s.cfg.FPS
	encCfg.Codec = encode.Codec(s.cfg.Codec)
	enc, err := encode.NewEncoder(s.cfg.Codec, encCfg, w, h)
	if err != nil {
		s.logger.Printf("create encoder (%s): %v", s.cfg.Codec, err)
		return
	}
	defer enc.Close()
	s.logger.Printf("capture=%s encoder=%s size=%dx%d", s.cfg.Capture, enc.Codec(), w, h)

	frames, err := cap.Start(ctx)
	if err != nil {
		s.logger.Printf("start capture: %v", err)
		return
	}
	if w, h := cap.Bounds(); w > 0 && h > 0 {
		b, _ := json.Marshal(protocol.ScreenSize{
			DataEnvelope: protocol.DataEnvelope{Type: protocol.DataScreenSize},
			Width:        w, Height: h,
		})
		_ = dc.Send(b)
	}

	for {
		select {
		case <-ctx.Done():
			return
		case f, ok := <-frames:
			if !ok {
				return
			}
			ef, err := enc.Encode(f)
			if err != nil {
				s.logger.Printf("encode: %v", err)
				continue
			}
			if err := dc.Send(ef.Data); err != nil {
				s.logger.Printf("send frame: %v", err)
				return
			}
		}
	}
}

// pumpInput 接收控制端输入事件并注入本机。
func (s *session) pumpInput(dc *webrtc.DataChannel) {
	inj, err := input.NewPlatformInjector()
	if err != nil {
		s.logger.Printf("真实注入器不可用，降级为日志注入: %v", err)
		inj = input.NewLoggingInjector(s.logger, 1920, 1080)
	}
	s.mu.Lock()
	s.injector = inj
	s.mu.Unlock()

	dc.OnMessage(func(msg webrtc.DataChannelMessage) {
		var env protocol.DataEnvelope
		if err := json.Unmarshal(msg.Data, &env); err != nil {
			return
		}
		if err := input.Dispatch(inj, env.Type, msg.Data); err != nil {
			s.logger.Printf("inject %s: %v", env.Type, err)
		}
	})
}

func (s *session) stopFramesLocked() {
	if s.cancelFrames != nil {
		s.cancelFrames()
		s.cancelFrames = nil
	}
}

func (s *session) reset() {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.pc != nil {
		_ = s.pc.Close()
		s.pc = nil
	}
	s.stopFramesLocked()
	if s.injector != nil {
		_ = s.injector.Close()
		s.injector = nil
	}
}

func (s *session) close() { s.reset() }
