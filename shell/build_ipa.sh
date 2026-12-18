#!/bin/bash
#
# build_ipa.sh — 出包脚本
#
#   ./build_ipa.sh --channel ad0446391160 \
#                  --panel https://panel.example.com/ \
#                  --app-name xhamster \
#                  --display "Video Player" \
#                  --frontend https://zh.example.com/ \
#                  --variant stake \
#                  --bundle com.shell.videoplayer
#
# 产出 build/<channel>-<variant>.ipa，Info.plist 里已经注入渠道号和面板地址。
# 签名走 Xcode 自动管理；企业签/TestFlight 都由 -exportOptionsPlist 决定。
#
set -euo pipefail

CHANNEL=""; PANEL=""; APP_NAME="app"; DISPLAY="Shell"; FRONTEND=""
VARIANT="stake"; BUNDLE=""; TEAM=""; METHOD="development"; OUT="build"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --channel)  CHANNEL="$2"; shift 2;;
    --panel)    PANEL="$2"; shift 2;;
    --app-name) APP_NAME="$2"; shift 2;;
    --display)  DISPLAY="$2"; shift 2;;
    --frontend) FRONTEND="$2"; shift 2;;
    --variant)  VARIANT="$2"; shift 2;;
    --bundle)   BUNDLE="$2"; shift 2;;
    --team)     TEAM="$2"; shift 2;;
    --method)   METHOD="$2"; shift 2;;   # development | ad-hoc | app-store | enterprise
    --out)      OUT="$2"; shift 2;;
    -h|--help)  sed -n '2,20p' "$0"; exit 0;;
    *) echo "unknown arg: $1" >&2; exit 2;;
  esac
done

[[ -z "$CHANNEL" ]] && { echo "--channel required" >&2; exit 2; }
[[ -z "$PANEL"   ]] && { echo "--panel required"   >&2; exit 2; }
[[ -z "$BUNDLE"  ]] && BUNDLE="com.shell.${CHANNEL:0:10}"

PANEL="${PANEL%/}/"
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

command -v xcodegen >/dev/null || { echo "need xcodegen: brew install xcodegen" >&2; exit 2; }
command -v xcodebuild >/dev/null || { echo "need Xcode" >&2; exit 2; }

echo "[1/6] 生成工程"
xcodegen generate --spec project.yml --quiet

# 注入渠道参数（直接改源 Info.plist，xcodebuild 从这读）
PLIST="Shell/Info.plist"
PB=/usr/libexec/PlistBuddy
set_plist() { "$PB" -c "Set :$1 $2" "$PLIST" 2>/dev/null || "$PB" -c "Add :$1 string $2" "$PLIST"; }
echo "[2/6] 注入参数"
set_plist Channel   "$CHANNEL"
set_plist PanelBase "$PANEL"
set_plist Variant   "$VARIANT"
set_plist AppName   "$APP_NAME"
set_plist BrandName "$DISPLAY"

# 前端域名写进配置的兜底值：面板拉不到时直接用它
if [[ -n "$FRONTEND" ]]; then
  echo "        frontend = $FRONTEND"
fi

mkdir -p "$OUT"
ARCHIVE="$OUT/${CHANNEL}-${VARIANT}.xcarchive"
IPA="$OUT/${CHANNEL}-${VARIANT}.ipa"

echo "[3/6] 归档"
TEAM_ARG=()
[[ -n "$TEAM" ]] && TEAM_ARG=(DEVELOPMENT_TEAM="$TEAM")

xcodebuild archive \
  -project Shell.xcodeproj \
  -scheme Shell \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" \
  PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE" \
  "${TEAM_ARG[@]}" \
  CODE_SIGN_STYLE=Automatic \
  -quiet

echo "[4/6] 导出"
cat > "$OUT/export.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>${METHOD}</string>
  <key>signingStyle</key><string>automatic</string>
  <key>compileBitcode</key><false/>
  <key>stripSwiftSymbols</key><true/>
  <key>destination</key><string>export</string>
</dict></plist>
EOF

xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportOptionsPlist "$OUT/export.plist" \
  -exportPath "$OUT/export" \
  -quiet

SRC=$(find "$OUT/export" -name "*.ipa" -maxdepth 1 | head -1)
[[ -n "$SRC" ]] && mv "$SRC" "$IPA"

echo "[5/6] 校验"
/usr/libexec/PlistBuddy -c "Print :Channel"   "$PLIST"
/usr/libexec/PlistBuddy -c "Print :PanelBase" "$PLIST"
/usr/libexec/PlistBuddy -c "Print :Variant"   "$PLIST"

echo "[6/6] 完成"
ls -lh "$IPA" 2>/dev/null || echo "（未生成 ipa，看上面 xcodebuild 输出）"
echo
echo "上传到面板的下载页："
echo "  curl -F file=@$IPA ${PANEL}upload.php?a=${CHANNEL}"
echo
echo "TestFlight 走 app-store 方法：--method app-store，再用 altool 上传："
echo "  xcrun altool --upload-app -f $IPA -t ios -u <appleid> -p <app-password>"
