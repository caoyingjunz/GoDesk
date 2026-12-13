#!/bin/bash
# 在 macOS 上从源码构建 GoDesk 原生客户端（GoDesk.app）与 DMG。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

# 项目 go.mod 要求 Go 1.25；本机较旧版本由 Go 工具链自动下载。
export GOTOOLCHAIN=auto
# 网络环境无法访问 proxy.golang.org 时可通过环境变量覆盖。
export GOPROXY="${GOPROXY:-https://goproxy.cn,direct}"
SDK="$(xcrun --show-sdk-path)"
export CGO_CFLAGS="-isysroot $SDK"
export CGO_LDFLAGS="-isysroot $SDK"

mkdir -p bin build/dist

echo "==> 编译 Go 组件（cgo 开启：原生采集 + 键鼠注入）"
for component in signald agent controller web token gateway; do
  CGO_ENABLED=1 go build -o "bin/$component" "./cmd/$component"
done

APP="$ROOT/build/dist/GoDesk.app"
echo "==> 构建 App Bundle: $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "==> 生成 App 图标"
swiftc -O build/make_icon.swift -o /tmp/godesk-make-icon
/tmp/godesk-make-icon "$ROOT/build/dist/AppIcon.png" >/dev/null
ICONSET="$ROOT/build/dist/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
ICON_PNG="$ROOT/build/dist/AppIcon.png"
sips -z 16 16 "$ICON_PNG" --out "$ICONSET/icon_16x16.png" >/dev/null
sips -z 32 32 "$ICON_PNG" --out "$ICONSET/icon_16x16@2x.png" >/dev/null
sips -z 32 32 "$ICON_PNG" --out "$ICONSET/icon_32x32.png" >/dev/null
sips -z 64 64 "$ICON_PNG" --out "$ICONSET/icon_32x32@2x.png" >/dev/null
sips -z 128 128 "$ICON_PNG" --out "$ICONSET/icon_128x128.png" >/dev/null
sips -z 256 256 "$ICON_PNG" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
sips -z 256 256 "$ICON_PNG" --out "$ICONSET/icon_256x256.png" >/dev/null
sips -z 512 512 "$ICON_PNG" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
sips -z 512 512 "$ICON_PNG" --out "$ICONSET/icon_512x512.png" >/dev/null
sips -z 1024 1024 "$ICON_PNG" --out "$ICONSET/icon_512x512@2x.png" >/dev/null
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

swiftc -O build/native/*.swift -o "$APP/Contents/MacOS/GoDesk"
cp bin/agent "$APP/Contents/MacOS/godesk-agent"
cp bin/signald "$APP/Contents/MacOS/godesk-signald"
cp bin/web "$APP/Contents/MacOS/godesk-web"
chmod +x "$APP/Contents/MacOS/GoDesk" "$APP/Contents/MacOS/"godesk-*

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>GoDesk</string>
  <key>CFBundleDisplayName</key><string>GoDesk 远程桌面</string>
  <key>CFBundleIdentifier</key><string>io.github.caoyingjunz.godesk</string>
  <key>CFBundleExecutable</key><string>GoDesk</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon.icns</string>
  <key>CFBundleVersion</key><string>1.0</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>12.3</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppTransportSecurity</key>
  <dict>
    <key>NSAllowsArbitraryLoads</key><true/>
    <key>NSAllowsArbitraryLoadsInWebContent</key><true/>
  </dict>
</dict>
</plist>
PLIST

echo "==> ad-hoc 签名（首次启动需右键打开）"
codesign --force --deep --sign - "$APP"

echo "==> 生成 DMG"
hdiutil create -volname GoDesk -srcfolder "$APP" -ov -format UDZO "$ROOT/build/dist/GoDesk.dmg" >/dev/null

echo "完成："
echo "  $APP"
echo "  $ROOT/build/dist/GoDesk.dmg"
