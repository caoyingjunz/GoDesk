# GoDesk 架构与实现准则

## 1. 定位

对标 ToDesk / TeamViewer 形态的远程桌面工具。本仓库从零搭建一个可运行的 MVP 骨架，
目标是把「连接层骨架」和「端到端数据流」先跑通，再按方案逐步替换媒体面为平台原生实现。

设计输入是《远程桌面工具-可行性与方案设计》（评审版，2026-11-30）。
该文档给出的关键结论直接决定了本项目的技术选型与边界。

## 2. 合规准则（clean-room）

本项目遵守以下准则，写进开发流程而不是口号：

- **参考功能与架构思想，不复制代码表达。** 架构思路、功能需求、协议流程、处理过程不受著作权保护；
  具体源码文本、命名、注释、特殊性怪癖受保护。
- **信息来源分级**：只依据公开规格、RFC、自身写的功能规格实现；不把任何开源项目的源码文件
  或代码片段喂给 AI 要求「翻译 / 用 Go 重写 / 参考改写」。
- **保留证据**：功能规格、设计草稿、提交历史、生成时的 prompt、测试脚本与黑箱对比报告应留存，
  证明实现来源是规格而非源码。
- **依赖许可证红线**：拒绝 GPL 依赖进入闭源分发链；LGPL 走动态链接或隔离进程；
  硬件编码优先走厂商 SDK 绕开 GPL 编码器。
- **AI 分工**：AI 承担后台服务、协议、CLI、CI、文档；会话协议与安全关键代码强制人工双人评审；
  采集 / 注入 / 编解码必须真机验证。

> 一句话：看功能、不看代码；写规格、不写翻译；留证据、不留侥幸。

## 3. 分层架构

```
[被控端 agent]
  capture(采集) → encode(编码) → DataChannel 发送
        ↑                              ↓
  input(注入) ← DataChannel 接收 ← 控制端输入
                    ↕ WebRTC (Pion)
[控制端 controller]
  FrameSink(渲染/统计) ← 收帧     SendInput(发送键鼠)
                    ↕ WebSocket
[信令服务 signald]
  Hub(房间) + SDP/candidate 中转 + 健康检查
```

### 3.1 控制面：信令服务（signal）

- 纯 Go、无 cgo，可水平扩展；不接触任何媒体像素。
- 设备以 `hello` 注册，携带自身 ID 与角色；控制端额外携带 `Room`（目标被控端 ID）进入同一房间。
- 每个房间至多一个 agent + 一个 controller（一对一，多人协作属暂不做范围）。
- SDP / candidate 透传，仅补写路由字段，**不按具体类型重新序列化**，避免丢字段。
- 生产待补：Origin 校验、Token 鉴权、限流与反滥用、一致性哈希分片。

### 3.2 媒体面：采集、编码、传输

Go 不适合做采集与编码内核，因此这里只定义稳定接口，把平台相关实现隔离到边界之外：

- `capture.Capture`：`Start(ctx) <-chan Frame`、`Bounds()`、`Close()`。
  当前 `Mock` 图源用于打通流水线；生产需替换为：
  - Windows：DXGI（`godesktopdup` 类封装）；
  - macOS：ScreenCaptureKit + TCC 授权；
  - Linux X11：XShm；Wayland：portal（注意 greeter/锁屏无 portal，属硬限制）。
- `encode.Encoder`：输入 `capture.Frame`，输出码流。当前 `JPEGEncoder` 为降级实现。
  生产应把编码交给外部 FFmpeg/GStreamer 进程或硬件编码器（NVENC / VideoToolbox / VAAPI），
  Go 只通过共享内存/管道拿已编码码流——这样 GC 压力与媒体缓冲隔离，子进程崩溃可重启。
- 传输用 Pion WebRTC v4，不自研 UDP 协议：ICE/STUN/TURN、NACK/FEC/TWCC、拥塞控制现成。
  MVP 用 DataChannel 传编码帧与输入；生产应改用标准 VideoTrack + H.264。

### 3.3 输入面：input

统一事件结构（归一化鼠标、按键 code、滚轮、剪贴板），由控制端发送、被控端注入。
平台注入点：Windows `SendInput`（安全桌面需服务态辅助进程）、macOS `CGEvent`（需辅助功能授权）、
Linux `uinput` + udev、Wayland portal。当前 `LoggingInjector` 只记录不注入。

### 3.4 中继：relay

方案中 TURN 是打洞失败时的兜底。`relay.Session.Pump` 提供双向字节转发原语，只转发不转码。
中继流量是主要持续成本（单节点 5000 并发约需 10 Gbps），生产需就近多区域部署。

## 4. 两个关键时序处理

实现中已处理 WebRTC 接入最常见的两个时序坑，改动相关代码时务必保留：

1. **DataChannel 回调驱动**：控制端创建 DataChannel，被控端只能通过 `OnDataChannel` 回调拿到，
   不能同步等待；采集与注入循环在回调里启动。
2. **ICE candidate 先缓存后 flush**：candidate 可能早于 SDP answer 到达，
   此时 `AddICECandidate` 会报 `InvalidStateError`。两端都把早到候选缓存在 `pending`，
   待 `SetRemoteDescription` 成功后统一 flush。

## 5. 安全与合规

已实现：

- HMAC-SHA256 设备令牌鉴权（`auth.Signer`），信令握手校验设备 ID 与角色，防重放 nonce。
- 会话审计日志（`auth.AuditLogger`），JSONL 追加写 + HMAC 哈希链防篡改，记录注册成功/失败、会话开始/结束、IP、房间。
- 内嵌 TURN 使用短期动态凭证（用户名内嵌过期时间），凭证可撤销，服务端不存密码明文。
- WebRTC 传输层 DTLS/SRTP 由 Pion 提供。

待产品化（方案要求，尚未实现）：

- 端到端应用密钥每次会话独立生成，服务端不落明文。
- 被控端醒目授权提示 + 一键终止，禁止静默驻留与免确认连接。
- 剪贴板 / 文件传输 / 屏幕录制分项开关；日志集中加密存储。
- 实名认证、异常频次 / 跨地域风控、黑产 IP 拦截、配合公安调证通道。
- 国内强监管：ICP 备案/许可证、等保三级、通保三级、个保法 PIA、日志留存 ≥6 个月、数据境内闭环。
- 政务金融场景预留国密 SM2/SM3/SM4 双栈、信创适配。

> 远控是电诈与非法控制的高频工具，已有开发者因提供「未经授权即可远控他人设备」的软件被判刑。
> 授权、实名、风控、可终止是产品红线，不是可选项。

## 6. 演进路线（对齐方案第 7 节）

- **P0 ✅**：连接层骨架 + 端到端数据流打通。
- **P1 ✅**：真实平台采集（macOS ScreenCaptureKit / ffmpeg 兜底）、H.264 硬编（macOS VideoToolbox）、真实输入注入（CGEvent / SendInput / XTest）、Web GUI 控制端、Token 鉴权。
- **P2 ✅**：内嵌 TURN 中继、弱网拥塞控制（GCC-like 码率控制器）、会话审计。
- **P2 待办**：标准 WebRTC VideoTrack（当前用 DataChannel 传编码帧）、剪贴板与文件传输、拥塞决策驱动编码器动态调码率。
- **P3 待办**：Windows DXGI / Linux VAAPI 硬编真机核验、Wayland portal 适配、无人值守服务化、等保/实名/风控合规、私有化部署版本。

平台原生实现均以 build tag 隔离（见 `internal/capture/*_bridge.m`、`internal/encode/*_bridge.m`），缺失 cgo 或系统 SDK 时自动降级到外部 ffmpeg 进程路径，控制面保持纯 Go。

## 7. 参考资料

设计输入与公开资料清单见方案文档「参考资料」一节（产品对比、WebRTC 信令、Wayland portal、
Pion WebRTC、许可证 FAQ、判例等）。实现时不引用其中任何项目的源码。
