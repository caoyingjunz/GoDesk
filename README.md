# GoDesk

一个用 Go 实现的远程桌面工具。已打通「信令发现 → WebRTC P2P 建连 → 真实屏幕采集 → 硬编/软编 → 画面传输 → 真实键鼠注入回传」的完整链路，并提供 Web 图形控制端、设备鉴权、会话审计、TURN 中继与弱网码率自适应。

平台原生能力：macOS 用 ScreenCaptureKit 采集 + VideoToolbox H.264 硬编 + CGEvent 注入；Windows 用 GDI/DXGI 采集路径 + SendInput 注入；Linux 用 X11 采集 + XTest 注入。未启用 cgo 或缺少系统 SDK 时自动降级为外部 ffmpeg 进程路径。

> 本项目按 clean-room 准则独立实现：参考公开架构思想与功能规格，不复制任何开源远控项目的源码。详见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)。

## 当前能力

- **信令服务**：设备注册、房间管理（一对一）、SDP/ICE 转发、健康检查；可选启用 HMAC 设备令牌鉴权、会话审计（JSONL + HMAC 哈希链防篡改）、内嵌 TURN 服务并向客户端下发短期凭证。
- **被控端（agent）**：真实屏幕采集（macOS ScreenCaptureKit）、H.264 硬编（macOS VideoToolbox，输出 Annex-B）/JPEG、WebRTC DataChannel 推流、真实键鼠注入（macOS CGEvent / Windows SendInput / Linux XTest）。
- **控制端**：Go CLI 与 Web 控制台两种形态，接收画面帧与 RTT、屏幕尺寸同步、键鼠事件发送。
- **Web GUI**：`cmd/web` 内置 HTTP 服务，浏览器用原生 WebRTC 连接，实时显示画面并转发键鼠输入。
- **弱网拥塞控制**：基于丢包率/RTT/时延梯度的自适应码率控制器（GCC-like），驱动码率与帧率降级。
- **中继**：内嵌 TURN（UDP+TCP）作打洞失败兜底，另有只转发不转码的中继原语。
- 控制面纯 Go 无 cgo；平台原生采集/编码/注入通过 build tag 隔离，缺失时自动降级。

## 快速开始

```bash
# 编译
go build -o bin/signald ./cmd/signald
go build -o bin/agent    ./cmd/agent
go build -o bin/controller ./cmd/controller

# 1. 启动信令服务
./bin/signald -addr 127.0.0.1:9000

# 2. 启动被控端（真实屏幕采集 + JPEG，便于 Web 控制台渲染）
#    macOS 需「屏幕录制」权限；真实键鼠注入需「辅助功能」权限
CGO_ENABLED=1 go build -o bin/agent ./cmd/agent
./bin/agent -signal ws://127.0.0.1:9000/signal -id my-pc -fps 30 -capture screen -codec jpeg

# 3a. 启动 Web 控制台，浏览器打开 http://127.0.0.1:8080
go build -o bin/web ./cmd/web
./bin/web -addr :8080 -signal ws://127.0.0.1:9000/signal

# 3b. 或用 Go CLI 控制端
./bin/controller -signal ws://127.0.0.1:9000/signal -target my-pc
```

控制端日志出现 `frames=N bytes=M` 即表示画面链路打通；`rtt=Xms` 表示往返时延测量生效。
被控端用 `-codec h264` 走平台硬编（macOS VideoToolbox，输出 Annex-B），需原生客户端解码。

macOS 上启用 cgo 需显式指定 SDK（本环境 Go 1.25 + 新 SDK 的要求）：
```bash
export CGO_CFLAGS="-isysroot $(xcrun --show-sdk-path)"
export CGO_LDFLAGS="-isysroot $(xcrun --show-sdk-path)"
```

启用鉴权/审计/TURN（可选）：
```bash
./bin/signald -addr 127.0.0.1:9000 \
  -auth-secret '0123456789abcdef-0123456789abcdef' \
  -audit-file ./audit.jsonl \
  -turn-addr 0.0.0.0:3478 -turn-public-ip <公网IP>

# 签发设备令牌（token 中 sub 必须与 agent/controller 的 -id 一致）
go run ./cmd/token -secret '0123456789abcdef-0123456789abcdef' -id my-pc -role agent -ttl 24h
./bin/agent ... -token <签发的令牌>
```

健康检查：

```bash
curl http://127.0.0.1:9000/healthz
# {"status":"ok","connections":2}
```

## 目录结构

```
cmd/
  signald/       信令服务入口（鉴权/审计/TURN 可选启用）
  agent/         被控端入口（采集、编码、注入）
  controller/    Go CLI 控制端
  web/           Web 图形控制端（内置 HTTP 服务）
  token/         设备令牌签发工具
  capturetest/   macOS ScreenCaptureKit 采集真机验证
  enctest/       macOS VideoToolbox 硬编真机验证
  inputtest/     macOS CGEvent 注入真机验证
internal/
  protocol/      信令与数据面消息定义
  signal/        信令服务：Hub、连接、candidate 中转、鉴权/审计/ICE 下发
  auth/          HMAC 设备令牌、会话审计（哈希链）
  capture/       屏幕采集：ScreenCaptureKit(sck_bridge.m) / ffmpeg 兜底 / 测试图源
  encode/        编码：VideoToolbox(vt_bridge.m) H.264 / ffmpeg 兜底 / JPEG
  input/         注入：CGEvent / SendInput / XTest / 日志降级
  congestion/    弱网自适应码率控制器
  turn/          内嵌 TURN 服务（pion/turn）
  relay/         中继会话原语
  config/        各组件运行参数
docs/
  ARCHITECTURE.md   架构、合规准则与演进路线
```

## 测试

```bash
go test ./...
```

包含协议编解码、信令注册/配对/转发、令牌签发/校验、审计哈希链、拥塞控制、编码、输入分派、TURN 凭证、鉴权端到端等单元测试。平台原生能力（采集/硬编/注入）另提供 `cmd/*test` 真机验证工具。

## 状态与边界

核心能力已实现并在本机（macOS）端到端验证：真实采集、H.264 硬编、真实注入、Web GUI、TURN 中继、鉴权与审计、弱网拥塞控制。仍需注意：

- Wayland 屏幕采集受 portal 限制（锁屏/greeter 无 portal）；Windows DXGI / Linux VAAPI 硬编路径需真机核验。
- 弱网控制器目前产出码率/帧率决策，驱动编码器的动态调节接口待进一步完善。
- 实名认证、风控、日志集中加密留存、等保/国密等合规能力属产品化范畴，见架构文档。
- **授权、可终止、可审计是远控红线**：不要用于未经授权的场景或无人值守生产环境。

## 许可证

MIT，见 [LICENSE](LICENSE)。
