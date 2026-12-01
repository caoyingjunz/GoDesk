package signal

import (
	"encoding/json"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/caoyingjunz/GoDesk/internal/protocol"
	"github.com/gorilla/websocket"
)

func dial(t *testing.T, url string) *websocket.Conn {
	t.Helper()
	c, _, err := websocket.DefaultDialer.Dial(url, nil)
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	return c
}

func readType(t *testing.T, c *websocket.Conn, want protocol.MessageType) []byte {
	t.Helper()
	_ = c.SetReadDeadline(time.Now().Add(2 * time.Second))
	_, data, err := c.ReadMessage()
	if err != nil {
		t.Fatalf("read %s: %v", want, err)
	}
	got, err := protocol.DecodeType(data)
	if err != nil || got != want {
		t.Fatalf("got type %q (%v), want %q; body=%s", got, err, want, data)
	}
	return data
}

func sendHello(t *testing.T, c *websocket.Conn, id string, role protocol.Role, room string) {
	t.Helper()
	b, _ := protocol.Encode(protocol.Hello{
		Envelope: protocol.Envelope{Type: protocol.MsgHello, Room: room},
		ID:       id,
		Role:     role,
	})
	if err := c.WriteMessage(websocket.TextMessage, b); err != nil {
		t.Fatal(err)
	}
}

func TestRegisterAndPair(t *testing.T) {
	s := NewServer(nil)
	srv := httptest.NewServer(s.NewMux())
	defer srv.Close()
	url := "ws" + strings.TrimPrefix(srv.URL, "http") + "/signal"

	agent := dial(t, url)
	defer agent.Close()
	sendHello(t, agent, "dev-1", protocol.RoleAgent, "")
	readType(t, agent, protocol.MsgHelloAck) // 单独在线，无 peer_online

	ctrl := dial(t, url)
	defer ctrl.Close()
	sendHello(t, ctrl, "dev-1", protocol.RoleController, "dev-1")

	// 控制端应收到 hello_ack + peer_online(agent)
	readType(t, ctrl, protocol.MsgHelloAck)
	evData := readType(t, ctrl, protocol.MsgPeerOnline)
	var ev protocol.PeerEvent
	if err := json.Unmarshal(evData, &ev); err != nil {
		t.Fatal(err)
	}
	if ev.Peer != "dev-1" || ev.Role != protocol.RoleAgent {
		t.Errorf("peer event = %+v, want agent dev-1", ev)
	}

	// 被控端也应收到控制端上线通知
	backData := readType(t, agent, protocol.MsgPeerOnline)
	var back protocol.PeerEvent
	if err := json.Unmarshal(backData, &back); err != nil {
		t.Fatal(err)
	}
	if back.Role != protocol.RoleController {
		t.Errorf("back peer role = %q, want controller", back.Role)
	}
}

func TestForwardOffer(t *testing.T) {
	s := NewServer(nil)
	srv := httptest.NewServer(s.NewMux())
	defer srv.Close()
	url := "ws" + strings.TrimPrefix(srv.URL, "http") + "/signal"

	agent := dial(t, url)
	defer agent.Close()
	sendHello(t, agent, "dev-x", protocol.RoleAgent, "")
	readType(t, agent, protocol.MsgHelloAck)

	ctrl := dial(t, url)
	defer ctrl.Close()
	sendHello(t, ctrl, "dev-x", protocol.RoleController, "dev-x")
	readType(t, ctrl, protocol.MsgHelloAck)
	readType(t, ctrl, protocol.MsgPeerOnline)
	readType(t, agent, protocol.MsgPeerOnline)

	offer, _ := protocol.Encode(protocol.SessionDesc{
		Envelope: protocol.Envelope{Type: protocol.MsgOffer},
		SDP:      "v=0 fake-offer",
	})
	if err := ctrl.WriteMessage(websocket.TextMessage, offer); err != nil {
		t.Fatal(err)
	}

	data := readType(t, agent, protocol.MsgOffer)
	var got protocol.SessionDesc
	if err := json.Unmarshal(data, &got); err != nil {
		t.Fatal(err)
	}
	if got.SDP != "v=0 fake-offer" || got.From != "dev-x" {
		t.Errorf("forwarded offer = %+v", got)
	}
}
