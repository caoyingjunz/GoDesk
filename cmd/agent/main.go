// Command agent 是被控端：采集屏幕、编码后经 WebRTC 发送，并接收控制端的输入事件注入。
//
// MVP 数据面用 DataChannel 传输编码帧与输入事件（而非标准 VideoTrack），
// 这样无需绑定具体编码器到 WebRTC codec，便于先打通"连得上、看得清、跟手"。
// 生产演进方向见 docs/ARCHITECTURE.md。
package main

import (
	"context"
	"encoding/json"
	"flag"
	"log"
	"os"
	ossignal "os/signal"
	"syscall"
	"time"

	"github.com/caoyingjunz/GoDesk/internal/config"
	"github.com/caoyingjunz/GoDesk/internal/protocol"
	"github.com/caoyingjunz/GoDesk/internal/signal"
	"github.com/pion/webrtc/v4"
)

func main() {
	cfg := config.DefaultAgent()
	flag.StringVar(&cfg.SignalURL, "signal", cfg.SignalURL, "信令服务地址")
	flag.StringVar(&cfg.ID, "id", cfg.ID, "设备 ID（留空则自动生成）")
	flag.IntVar(&cfg.FPS, "fps", cfg.FPS, "采集帧率")
	flag.StringVar(&cfg.Codec, "codec", cfg.Codec, "编码格式：jpeg（Web GUI 友好）/ h264（硬编）")
	flag.StringVar(&cfg.Capture, "capture", cfg.Capture, "采集源：screen（真实屏幕）/ mock（测试图）")
	flag.StringVar(&cfg.Token, "token", cfg.Token, "设备鉴权令牌")
	flag.Parse()
	if cfg.ID == "" {
		cfg.ID = "agent-" + time.Now().Format("150405")
	}

	logger := log.New(os.Stdout, "[agent] ", log.LstdFlags|log.Lshortfile)
	ctx, cancel := ossignal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer cancel()

	if err := run(ctx, cfg, logger); err != nil {
		logger.Fatalf("agent stopped: %v", err)
	}
}

func run(ctx context.Context, cfg config.Agent, logger *log.Logger) error {
	sc, err := signal.Dial(cfg.SignalURL)
	if err != nil {
		return err
	}
	defer sc.Close()

	// 上线注册
	if err := sc.Send(protocol.Hello{
		Envelope: protocol.Envelope{Type: protocol.MsgHello},
		ID:       cfg.ID,
		Role:     protocol.RoleAgent,
		Token:    cfg.Token,
	}); err != nil {
		return err
	}
	logger.Printf("registered as agent id=%s", cfg.ID)

	// WebRTC 侧在收到 offer 时才创建 PeerConnection；这里准备可重入的会话槽。
	sess := newSession(cfg, logger, ctx)
	defer sess.close()

	// ICE 候选经由信令回传控制端。candidateHandler 在 session 内被回调。
	candidateHandler = func(c protocol.Candidate) {
		c.Envelope.From = cfg.ID
		if err := sc.Send(c); err != nil {
			logger.Printf("send candidate: %v", err)
		}
	}

	for {
		data, err := sc.Read()
		if err != nil {
			return err
		}
		typ, err := protocol.DecodeType(data)
		if err != nil {
			logger.Printf("bad message: %v", err)
			continue
		}
		switch typ {
		case protocol.MsgHelloAck:
			var ack protocol.HelloAck
			_ = json.Unmarshal(data, &ack)
			if !ack.OK {
				return errHelloRejected(ack.Reason)
			}
			if len(ack.ICEServers) > 0 {
				servers := make([]webrtc.ICEServer, 0, len(ack.ICEServers))
				for _, s := range ack.ICEServers {
					servers = append(servers, webrtc.ICEServer{
						URLs:       s.URLs,
						Username:   s.Username,
						Credential: s.Credential,
					})
				}
				sess.setICEServers(servers)
				logger.Printf("received %d ICE server configs (TURN relay enabled)", len(servers))
			}
		case protocol.MsgPeerOnline:
			var ev protocol.PeerEvent
			_ = json.Unmarshal(data, &ev)
			logger.Printf("controller %q online", ev.Peer)
		case protocol.MsgOffer:
			var offer protocol.SessionDesc
			if err := json.Unmarshal(data, &offer); err != nil {
				logger.Printf("bad offer: %v", err)
				continue
			}
			answer, err := sess.acceptOffer(offer.SDP)
			if err != nil {
				logger.Printf("accept offer: %v", err)
				continue
			}
			// 数据通道通过回调异步启动采集与注入，这里只回送 answer。
			if err := sc.Send(protocol.SessionDesc{
				Envelope: protocol.Envelope{Type: protocol.MsgAnswer},
				SDP:      answer,
			}); err != nil {
				return err
			}
			logger.Printf("sent answer to controller")
		case protocol.MsgCandidate:
			var cand protocol.Candidate
			if err := json.Unmarshal(data, &cand); err != nil {
				continue
			}
			if err := sess.addCandidate(cand); err != nil {
				logger.Printf("add candidate: %v", err)
			}
		case protocol.MsgPeerOffline, protocol.MsgBye:
			logger.Printf("peer left, resetting session")
			sess.reset()
		case protocol.MsgError:
			var e protocol.ErrorDetail
			_ = json.Unmarshal(data, &e)
			logger.Printf("signal error: %s %s", e.Code, e.Message)
		}
	}
}

type errHelloRejected string

func (e errHelloRejected) Error() string { return "register rejected: " + string(e) }
