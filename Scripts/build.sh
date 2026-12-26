#!/bin/bash
# 构建并打包 MonitorBar.app 到 dist/ 目录
# 用法: Scripts/build.sh [--debug]
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="release"
BIN_DIR=".build/release"
for arg in "$@"; do
  case "$arg" in
    --debug) CONFIG="debug"; BIN_DIR=".build/debug" ;;
  esac
done

APP="dist/MonitorBar.app"
echo "==> swift build -c $CONFIG"
swift build -c "$CONFIG" ${SWIFT_BUILD_FLAGS:-}

echo "==> 组装 $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/MonitorBar" "$APP/Contents/MacOS/MonitorBar"
cp Resources/Info.plist "$APP/Contents/Info.plist"
echo -n APPL > "$APP/Contents/PkgInfo"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# ad-hoc 签名：登录项（SMAppService）需要应用带有签名
if codesign --force --sign - "$APP" 2>/dev/null; then
  echo "==> ad-hoc 签名完成"
fi

echo "==> 完成: $(pwd)/$APP"
