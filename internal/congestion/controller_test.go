package congestion

import (
	"testing"
	"time"
)

func TestLossBackoff(t *testing.T) {
	c, err := New(DefaultConfig())
	if err != nil {
		t.Fatal(err)
	}
	start := c.Current().BitrateKbps
	got := c.Update(Stats{LossRatio: 0.1, RTT: 30 * time.Millisecond, Samples: 50, At: time.Unix(1, 0)})
	if got.Reason != "loss" {
		t.Fatalf("期望 loss 决策，实际 %s", got.Reason)
	}
	if got.BitrateKbps >= start {
		t.Fatalf("丢包后码率未下降: %d -> %d", start, got.BitrateKbps)
	}
	// 连续丢包会持续退避到下限
	for i := 0; i < 40; i++ {
		got = c.Update(Stats{LossRatio: 0.3, At: time.Unix(int64(2+i), 0)})
	}
	if got.BitrateKbps != c.cfg.MinKbps {
		t.Fatalf("期望收敛到下限 %d，实际 %d", c.cfg.MinKbps, got.BitrateKbps)
	}
}

func TestDelayBackoffAndRecovery(t *testing.T) {
	c, _ := New(DefaultConfig())
	base := time.Unix(100, 0)
	c.Update(Stats{Samples: 20, OWDDelta: 20000, RTT: 50 * time.Millisecond, At: base})
	afterDelay := c.Current().BitrateKbps
	if afterDelay >= c.cfg.StartKbps {
		t.Fatalf("时延上升未降码率: %d", afterDelay)
	}
	// 恢复期：先 hold 再 probe
	d := c.Update(Stats{Samples: 20, At: base.Add(time.Second)})
	if d.Reason != "hold" {
		t.Fatalf("期望 hold，实际 %s", d.Reason)
	}
	d = c.Update(Stats{Samples: 20, At: base.Add(2 * time.Second)})
	if d.Reason != "probe" {
		t.Fatalf("期望 probe，实际 %s", d.Reason)
	}
	if d.BitrateKbps <= afterDelay {
		t.Fatalf("平稳期应缓慢爬升: %d -> %d", afterDelay, d.BitrateKbps)
	}
}

func TestHighRTTLimits(t *testing.T) {
	c, _ := New(DefaultConfig())
	d := c.Update(Stats{LossRatio: 0, RTT: 600 * time.Millisecond, Samples: 20, At: time.Unix(1, 0)})
	if d.BitrateKbps >= c.cfg.StartKbps {
		t.Fatalf("高 RTT 应降码率，实际 %d", d.BitrateKbps)
	}
}

func TestClampAndFPS(t *testing.T) {
	c, _ := New(DefaultConfig())
	for i := 0; i < 200; i++ {
		c.Update(Stats{LossRatio: 0, Samples: 20, At: time.Unix(int64(i), 0)})
	}
	d := c.Current()
	if d.BitrateKbps > c.cfg.MaxKbps {
		t.Fatalf("码率超过上限: %d", d.BitrateKbps)
	}
	if d.FPS > c.cfg.MaxFPS || d.FPS < c.cfg.MinFPS {
		t.Fatalf("帧率越界: %d", d.FPS)
	}
}

func TestTooFewSamplesIgnored(t *testing.T) {
	c, _ := New(DefaultConfig())
	d := c.Update(Stats{Samples: 3, OWDDelta: 100000, At: time.Unix(1, 0)})
	if d.Reason == "delay" {
		t.Fatalf("样本过少不应判定时延拥塞: %s", d.Reason)
	}
}

func TestInvalidConfig(t *testing.T) {
	if _, err := New(Config{MinKbps: 0, MaxKbps: 100, StartKbps: 50}); err == nil {
		t.Fatal("期望拒绝非法配置")
	}
}
