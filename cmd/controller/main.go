// Command controller 是控制端：发起会话、接收被控端画面、发出键鼠输入。
//
// MVP 渲染层使用 FrameSink 抽象，默认实现把帧数/RTT 打到日志；
// GUI（Flutter/Qt/Wails）通过实现同一接口接入，见 docs/ARCHITECTURE.md。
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
)

func main() {
	cfg := config.DefaultController()
	flag.StringVar(&cfg.SignalURL, "signal", cfg.SignalURL, "信令服务地址")
	flag.StringVar(&cfg.TargetID, "target", cfg.TargetID, "被控端设备 ID（留空则等待首个上线设备）")
	flag.StringVar(&cfg.ID, "id", cfg.ID, "控制端 ID（留空则自动生成；启用鉴权时需固定以便签发 token）")
	flag.StringVar(&cfg.Token, "token", cfg.Token, "设备鉴权令牌")
	flag.Parse()

	logger := log.New(os.Stdout, "[controller] ", log.LstdFlags|log.Lshortfile)
	ctx, cancel := ossignal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer cancel()

	if err := run(ctx, cfg, logger); err != nil {
		logger.Fatalf("controller stopped: %v", err)
	}
}

func run(ctx context.Context, cfg config.Controller, logger *log.Logger) error {
	sc, err := signal.Dial(cfg.SignalURL)
	if err != nil {
		return err
	}
	defer sc.Close()

	id := cfg.ID
	if id == "" {
		id = "ctrl-" + time.Now().Format("150405")
	}
	if err := sc.Send(protocol.Hello{
		Envelope: protocol.Envelope{Type: protocol.MsgHello, Room: cfg.TargetID},
		ID:       id,
		Role:     protocol.RoleController,
		Token:    cfg.Token,
	}); err != nil {
		return err
	}
	logger.Printf("registered as controller id=%s", id)

	cs := newClientSession(cfg.TargetID, logger, sc)

	for {
		data, err := sc.Read()
		if err != nil {
			return err
		}
		typ, err := protocol.DecodeType(data)
		if err != nil {
			continue
		}
		switch typ {
		case protocol.MsgHelloAck:
			var ack protocol.HelloAck
			_ = json.Unmarshal(data, &ack)
			if !ack.OK {
				return errRejected(ack.Reason)
			}
		case protocol.MsgPeerOnline:
			var ev protocol.PeerEvent
			_ = json.Unmarshal(data, &ev)
			if ev.Role != protocol.RoleAgent {
				continue
			}
			logger.Printf("agent %q online", ev.Peer)
			if cs.target == "" {
				cs.target = ev.Peer
			}
			if cs.target == ev.Peer && !cs.connected() {
				if err := cs.offer(ctx); err != nil {
					logger.Printf("offer: %v", err)
				}
			}
		case protocol.MsgAnswer:
			var ans protocol.SessionDesc
			if err := json.Unmarshal(data, &ans); err != nil {
				continue
			}
			if err := cs.acceptAnswer(ans.SDP); err != nil {
				logger.Printf("accept answer: %v", err)
			}
		case protocol.MsgCandidate:
			var cand protocol.Candidate
			if err := json.Unmarshal(data, &cand); err != nil {
				continue
			}
			if err := cs.addCandidate(cand); err != nil {
				logger.Printf("add candidate: %v", err)
			}
		case protocol.MsgPeerOffline, protocol.MsgBye:
			logger.Printf("peer left, resetting session")
			cs.reset()
		case protocol.MsgError:
			var e protocol.ErrorDetail
			_ = json.Unmarshal(data, &e)
			logger.Printf("signal error: %s %s", e.Code, e.Message)
		}
	}
}

type errRejected string

func (e errRejected) Error() string { return "register rejected: " + string(e) }
