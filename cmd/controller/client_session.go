package main

import (
	"context"
	"encoding/json"
	"log"
	"sync"
	"time"

	"github.com/caoyingjunz/GoDesk/internal/protocol"
	"github.com/caoyingjunz/GoDesk/internal/signal"
	"github.com/pion/webrtc/v4"
)

// FrameSink 是渲染抽象。GUI 层实现它即可替换默认的日志统计实现。
type FrameSink interface {
	OnFrame(data []byte)
	OnScreenSize(w, h int)
	Close()
}

// logSink 只统计帧数与字节数，用于无 GUI 环境验证链路。
type logSink struct {
	logger *log.Logger
	mu     sync.Mutex
	frames int
	bytes  int64
	last   time.Time
}

func (s *logSink) OnFrame(data []byte) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.frames++
	s.bytes += int64(len(data))
	now := time.Now()
	if s.last.IsZero() || now.Sub(s.last) > 2*time.Second {
		s.logger.Printf("frames=%d bytes=%d", s.frames, s.bytes)
		s.last = now
	}
}
func (s *logSink) OnScreenSize(w, h int) { s.logger.Printf("screen size %dx%d", w, h) }
func (s *logSink) Close()                {}

// clientSession 管理控制端的一条 WebRTC 会话。
type clientSession struct {
	target string
	logger *log.Logger
	sc     *signal.ClientConn
	sink   FrameSink

	mu      sync.Mutex
	pc      *webrtc.PeerConnection
	dc      *webrtc.DataChannel
	pending []webrtc.ICECandidateInit // 早于 answer 到达的候选
}

func newClientSession(target string, logger *log.Logger, sc *signal.ClientConn) *clientSession {
	return &clientSession{
		target: target,
		logger: logger,
		sc:     sc,
		sink:   &logSink{logger: logger},
	}
}

func (s *clientSession) connected() bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.pc != nil
}

// offer 创建 PeerConnection 与数据通道，发出 SDP offer。
func (s *clientSession) offer(ctx context.Context) error {
	s.mu.Lock()
	if s.pc != nil {
		_ = s.pc.Close()
	}
	pc, err := webrtc.NewPeerConnection(webrtc.Configuration{})
	if err != nil {
		s.mu.Unlock()
		return err
	}
	s.pc = pc
	s.pending = nil
	s.mu.Unlock()

	pc.OnICECandidate(func(c *webrtc.ICECandidate) {
		if c == nil {
			return
		}
		j := c.ToJSON()
		_ = s.sc.Send(protocol.Candidate{
			Envelope:      protocol.Envelope{Type: protocol.MsgCandidate, To: s.target},
			Candidate:     j.Candidate,
			SDPMid:        j.SDPMid,
			SDPMLineIndex: j.SDPMLineIndex,
			UsernameFrag:  j.UsernameFragment,
		})
	})

	dc, err := pc.CreateDataChannel("goDesk", nil)
	if err != nil {
		return err
	}
	dc.OnOpen(func() {
		s.mu.Lock()
		s.dc = dc
		s.mu.Unlock()
		s.logger.Printf("data channel open")
		// 通道打开后发一个 ping 测 RTT
		b, _ := json.Marshal(protocol.Ping{
			DataEnvelope: protocol.DataEnvelope{Type: protocol.DataPing},
			Time:         time.Now().UnixMilli(),
		})
		_ = dc.Send(b)
	})
	dc.OnMessage(func(msg webrtc.DataChannelMessage) {
		s.handleData(msg.Data)
	})

	offer, err := pc.CreateOffer(nil)
	if err != nil {
		return err
	}
	if err := pc.SetLocalDescription(offer); err != nil {
		return err
	}
	// 等 ICE 收集完成后再发 offer（避免丢候选）。简化处理：短暂等待。
	waitICEGathering(pc)

	s.mu.Lock()
	sdp := pc.LocalDescription().SDP
	s.mu.Unlock()
	if err := s.sc.Send(protocol.SessionDesc{
		Envelope: protocol.Envelope{Type: protocol.MsgOffer, To: s.target},
		SDP:      sdp,
	}); err != nil {
		return err
	}
	s.logger.Printf("sent offer to agent %q", s.target)
	return nil
}

func (s *clientSession) acceptAnswer(sdp string) error {
	s.mu.Lock()
	pc := s.pc
	s.mu.Unlock()
	if pc == nil {
		return protocol.ErrNotRegistered
	}
	if err := pc.SetRemoteDescription(webrtc.SessionDescription{
		Type: webrtc.SDPTypeAnswer, SDP: sdp,
	}); err != nil {
		return err
	}
	// answer 就绪，flush 早到的候选。
	s.mu.Lock()
	pending := s.pending
	s.pending = nil
	s.mu.Unlock()
	for _, c := range pending {
		if err := pc.AddICECandidate(c); err != nil {
			s.logger.Printf("flush candidate: %v", err)
		}
	}
	return nil
}

func (s *clientSession) addCandidate(c protocol.Candidate) error {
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

// handleData 区分控制消息（screen_size/pong）与媒体帧。
// 媒体帧是裸 JPEG 字节（首两字节 FF D8），不是 JSON。
func (s *clientSession) handleData(data []byte) {
	if len(data) >= 2 && data[0] == 0xff && data[1] == 0xd8 {
		s.sink.OnFrame(data)
		return
	}
	var env protocol.DataEnvelope
	if err := json.Unmarshal(data, &env); err != nil {
		return
	}
	switch env.Type {
	case protocol.DataScreenSize:
		var sz protocol.ScreenSize
		_ = json.Unmarshal(data, &sz)
		s.sink.OnScreenSize(sz.Width, sz.Height)
	case protocol.DataPong:
		var p protocol.Ping
		_ = json.Unmarshal(data, &p)
		s.logger.Printf("rtt=%dms", time.Now().UnixMilli()-p.Time)
	}
}

// SendInput 提供给 GUI 层调用：向被控端发送输入事件。
func (s *clientSession) SendInput(v any) error {
	s.mu.Lock()
	dc := s.dc
	s.mu.Unlock()
	if dc == nil {
		return protocol.ErrPeerNotFound
	}
	b, err := json.Marshal(v)
	if err != nil {
		return err
	}
	return dc.Send(b)
}

func (s *clientSession) reset() {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.pc != nil {
		_ = s.pc.Close()
		s.pc = nil
	}
	s.dc = nil
}

func waitICEGathering(pc *webrtc.PeerConnection) {
	if pc.ICEGatheringState() == webrtc.ICEGatheringStateComplete {
		return
	}
	done := make(chan struct{})
	pc.OnICEGatheringStateChange(func(state webrtc.ICEGatheringState) {
		if state == webrtc.ICEGatheringStateComplete {
			select {
			case <-done:
			default:
				close(done)
			}
		}
	})
	select {
	case <-done:
	case <-time.After(2 * time.Second):
	}
}
