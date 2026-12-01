package encode

import (
	"testing"

	"github.com/caoyingjunz/GoDesk/internal/capture"
)

func TestJPEGEncoder(t *testing.T) {
	m := capture.NewMock(capture.DefaultConfig())
	frames, err := m.Start(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer m.Close()

	enc := NewJPEGEncoder(DefaultConfig())
	var got capture.Frame
	select {
	case got = <-frames:
	case <-t.Context().Done():
		t.Fatal("no frame produced")
	}
	out, err := enc.Encode(got)
	if err != nil {
		t.Fatal(err)
	}
	if out.Codec != CodecJPEG || len(out.Data) == 0 {
		t.Errorf("bad encoded frame: codec=%s len=%d", out.Codec, len(out.Data))
	}
	// JPEG 魔数 FF D8
	if out.Data[0] != 0xff || out.Data[1] != 0xd8 {
		t.Errorf("not a jpeg stream: % x", out.Data[:2])
	}
}
