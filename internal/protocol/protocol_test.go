package protocol

import (
	"encoding/json"
	"testing"
)

func TestDecodeType(t *testing.T) {
	tests := []struct {
		name string
		in   string
		want MessageType
		err  bool
	}{
		{"hello", `{"type":"hello","id":"dev-1","role":"agent"}`, MsgHello, false},
		{"offer", `{"type":"offer","sdp":"v=0..."}`, MsgOffer, false},
		{"missing type", `{"id":"dev-1"}`, "", true},
		{"invalid json", `{`, "", true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := DecodeType([]byte(tt.in))
			if (err != nil) != tt.err {
				t.Fatalf("DecodeType() error = %v, wantErr %v", err, tt.err)
			}
			if got != tt.want {
				t.Errorf("DecodeType() = %q, want %q", got, tt.want)
			}
		})
	}
}

func TestHelloRoundTrip(t *testing.T) {
	in := Hello{
		Envelope: Envelope{Type: MsgHello},
		ID:       "dev-abc",
		Role:     RoleAgent,
		Token:    "secret",
	}
	b, err := Encode(in)
	if err != nil {
		t.Fatal(err)
	}
	var out Hello
	if err := json.Unmarshal(b, &out); err != nil {
		t.Fatal(err)
	}
	if out.ID != in.ID || out.Role != in.Role || out.Token != in.Token {
		t.Errorf("round trip mismatch: got %+v, want %+v", out, in)
	}
}

func TestMouseMoveRoundTrip(t *testing.T) {
	in := MouseMove{DataEnvelope: DataEnvelope{Type: DataMouseMove}, X: 0.5, Y: 0.25}
	b, err := Encode(in)
	if err != nil {
		t.Fatal(err)
	}
	var out MouseMove
	if err := json.Unmarshal(b, &out); err != nil {
		t.Fatal(err)
	}
	if out.X != 0.5 || out.Y != 0.25 {
		t.Errorf("round trip mismatch: got %+v", out)
	}
}
