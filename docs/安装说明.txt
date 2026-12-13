GoDesk Agent — macOS 被控端安装说明
=====================================

一、安装
1. 打开 GoDesk-Agent.dmg，把「GoDesk Agent.app」拖到「应用程序」文件夹。
2. 首次运行：在“访达 → 应用程序”里右键「GoDesk Agent」→ 打开（绕过 Gatekeeper 未签名提示）。
   若被系统拦截：系统设置 → 隐私与安全性 → 仍要打开。

二、授权（关键，否则无法采集画面/接收键鼠）
首次启动后系统会弹权限请求，或手动到：
  系统设置 → 隐私与安全性
  - 屏幕录制：勾选「GoDesk Agent」
  - 辅助功能：勾选「GoDesk Agent」
  - 键盘输入监控 / 输入监控（如有）：勾选「GoDesk Agent」
授权后需退出并重新打开 App。

三、连接验证
1. 运行「GoDesk Agent」（菜单栏无图标属正常，它常驻后台）。
2. 在任意浏览器打开： http://36.212.5.48:9000/
3. 在「目标设备 ID」填入： mac-desk
4. 点「连接」。若出现本机画面，说明全链路（信令 → WebRTC → 采集 → 传输）打通。
5. 可在画面区域点击/输入，验证键鼠回传。

四、修改配置（可选）
App 内配置路径：
  GoDesk Agent.app/Contents/Resources/config
可改 DEVICE_ID（设备 ID）、FPS、CODEC（jpeg/h264）、CAPTURE（screen/mock）。
改完需重启 App。

五、日志
  ~/Library/Logs/GoDesk-Agent.log
若连不上，先看这里的输出。

六、卸载
直接删除「应用程序」里的 GoDesk Agent.app 即可。

附：节点信息
  公网 IP：36.212.5.48
  控制台：http://36.212.5.48:9000/
  信令 WebSocket：ws://36.212.5.48:9000/signal
  健康检查：http://36.212.5.48:9000/healthz
