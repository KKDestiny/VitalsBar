#!/bin/bash
# 构建并打包 MonitorBar.app 到 dist/ 目录
# Apple Silicon 上会自动交叉编译 x86_64 并合成 Universal（arm64 + x86_64）二进制
# 用法: Scripts/build.sh [--debug]
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="release"
for arg in "$@"; do
  case "$arg" in
    --debug) CONFIG="debug" ;;
  esac
done

APP="dist/MonitorBar.app"
HOST_ARCH=$(uname -m)

echo "==> swift build -c $CONFIG ($HOST_ARCH)"
swift build -c "$CONFIG"
# .build/<config> 是指向最后一次构建目标的符号链接，这里直接按架构目录取
HOST_BIN=".build/${HOST_ARCH}-apple-macosx/$CONFIG/MonitorBar"

if [ "$HOST_ARCH" = "arm64" ]; then
  echo "==> swift build -c $CONFIG (x86_64 交叉编译)"
  swift build -c "$CONFIG" --triple x86_64-apple-macosx13.0
  X86_BIN=".build/x86_64-apple-macosx/$CONFIG/MonitorBar"
fi

echo "==> 组装 $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [ "$HOST_ARCH" = "arm64" ]; then
  lipo -create "$HOST_BIN" "$X86_BIN" -output "$APP/Contents/MacOS/MonitorBar"
else
  cp "$HOST_BIN" "$APP/Contents/MacOS/MonitorBar"
fi
cp Resources/Info.plist "$APP/Contents/Info.plist"
echo -n APPL > "$APP/Contents/PkgInfo"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# ad-hoc 签名并启用 Hardened Runtime：登录项（SMAppService）需要应用带有签名
if codesign --force --options runtime --sign - "$APP" 2>/dev/null; then
  echo "==> ad-hoc 签名完成（Hardened Runtime）"
fi

echo "==> 架构: $(lipo -archs "$APP/Contents/MacOS/MonitorBar")"
echo "==> 完成: $(pwd)/$APP"
