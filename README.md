# GoDesk

一个用 Go 实现的远程桌面工具实验项目。当前为 **MVP 骨架**：已打通「信令发现 → WebRTC P2P 建连 → 屏幕采集编码 → 画面传输 → 输入事件回传」的完整链路，可在无 GUI 环境下验证「连得上、看得清、跟手」的基础通路。

> 本项目按 clean-room 准则独立实现：参考公开架构思想与功能规格，不复制任何开源远控项目的源码。详见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)。

## 当前能力

- **信令服务**：设备 ID 注册、房间管理（一对一）、SDP offer/answer 与 ICE candidate 转发、健康检查。
- **被控端（agent）**：屏幕采集（当前为测试图源）、JPEG 编码、通过 WebRTC DataChannel 推流、接收键鼠输入（当前为日志注入）。
- **控制端（controller）**：发起会话、接收画面帧与 RTT、屏幕尺寸同步、输入事件发送接口。
- **中继骨架**：只转发不转码的中继会话原语。
- 纯 Go、无 cgo，`go build` 可出静态二进制。

## 快速开始

```bash
# 编译
go build -o bin/signald ./cmd/signald
go build -o bin/agent    ./cmd/agent
go build -o bin/controller ./cmd/controller

# 1. 启动信令服务
./bin/signald -addr 127.0.0.1:9000

# 2. 启动被控端（设备 ID 为 my-pc）
./bin/agent -signal ws://127.0.0.1:9000/signal -id my-pc -fps 30

# 3. 启动控制端，连接 my-pc
./bin/controller -signal ws://127.0.0.1:9000/signal -target my-pc
```

控制端日志出现 `frames=N bytes=M` 即表示画面链路打通；`rtt=Xms` 表示往返时延测量生效。

健康检查：

```bash
curl http://127.0.0.1:9000/healthz
# {"status":"ok","connections":2}
```

## 目录结构

```
cmd/
  signald/       信令服务入口
  agent/         被控端入口（采集、编码、注入）
  controller/    控制端入口（收流、渲染、输入）
internal/
  protocol/      信令与数据面消息定义
  signal/        信令服务：Hub、连接、candidate 中转
  capture/       屏幕采集接口与测试图源
  encode/        视频编码接口与 JPEG 实现
  input/         输入注入接口、按键映射、日志实现
  relay/         中继会话原语
  config/        各组件运行参数
docs/
  ARCHITECTURE.md   架构、合规准则与演进路线
```

## 测试

```bash
go test ./...
```

包含协议编解码、信令注册/配对/转发、编码、输入分派、中继转发的单元测试。

## 状态与边界

这是实验性 MVP，以下能力**尚未实现**（见架构文档）：真实平台屏幕采集（DXGI / ScreenCaptureKit / X11 / Wayland）、H.264 硬编、真实键鼠注入、GUI、TURN/ICE 中继、鉴权与会话审计、弱网拥塞控制。**不要用于生产或无人值守场景。**

## 许可证

MIT，见 [LICENSE](LICENSE)。
