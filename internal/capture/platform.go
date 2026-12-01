package capture

import (
	"time"
)

// newTicker 统一构造采集定时器，便于平台文件共享。
func newTicker(fps int) *time.Ticker {
	return time.NewTicker(TickerInterval(fps))
}

// now 统一时间源，便于测试替换。
var now = time.Now
