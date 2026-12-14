#!/usr/bin/env bash
# Linux build for DuyWiFi5GFull (SoftapOverlay + Magisk/KernelSU zip)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
COMMON="$ROOT/common"
DIST="$ROOT/dist"
OVL_SRC="$ROOT/overlay-src"
KS="$ROOT/tools/release-debug.keystore"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

find_android_jar() {
  local c
  for c in \
    "${ANDROID_JAR:-}" \
    /tmp/android-plat/extracted/android-34/android.jar \
    "$HOME/Android/Sdk/platforms/android-35/android.jar" \
    "$HOME/Android/Sdk/platforms/android-34/android.jar" \
    /usr/lib/android-sdk/platforms/android-*/android.jar
  do
    [ -n "$c" ] && [ -f "$c" ] && { echo "$c"; return 0; }
  done
  return 1
}

need() { command -v "$1" >/dev/null 2>&1 || { echo "Missing tool: $1" >&2; exit 1; }; }
need aapt2
need zipalign
need apksigner
need zip
need python3

ANDROID_JAR="$(find_android_jar)" || {
  echo "No android.jar found. Set ANDROID_JAR=... (API 34+)" >&2
  exit 1
}

mkdir -p "$COMMON" "$DIST"
FLAT="$TMP/res.zip"
UNALIGNED="$TMP/unaligned.apk"
ALIGNED="$TMP/aligned.apk"
OUT_APK="$COMMON/SoftapOverlay.apk"

aapt2 compile --dir "$OVL_SRC/res" -o "$FLAT"
aapt2 link -o "$UNALIGNED" -I "$ANDROID_JAR" \
  --manifest "$OVL_SRC/AndroidManifest.xml" \
  --min-sdk-version 31 --target-sdk-version 34 "$FLAT"
zipalign -f -p 4 "$UNALIGNED" "$ALIGNED"

if [ ! -f "$KS" ]; then
  keytool -genkey -keystore "$KS" -storepass android -alias androiddebugkey \
    -keypass android -keyalg RSA -keysize 2048 -validity 10000 \
    -dname 'CN=DuyWiFi5GFull,O=Doanduy09,C=VN'
fi
apksigner sign --ks "$KS" --ks-pass pass:android --key-pass pass:android \
  --out "$OUT_APK" "$ALIGNED"
apksigner verify "$OUT_APK"

# Enforce LF on module text files
python3 - <<PY
from pathlib import Path
root = Path("$ROOT")
files = [
  "module.prop","sepolicy.rule","config.conf","customize.sh","post-fs-data.sh",
  "service.sh","action.sh","uninstall.sh","update.json",
  "META-INF/com/google/android/update-binary","META-INF/com/google/android/updater-script",
]
for rel in files:
  p = root / rel
  if p.is_file():
    data = p.read_bytes().replace(b"\r\n", b"\n").replace(b"\r", b"\n")
    p.write_bytes(data)
PY

OUT_ZIP="$DIST/duywifi5gfull.zip"
rm -f "$OUT_ZIP"
(
  cd "$ROOT"
  zip -9 -r "$OUT_ZIP" \
    module.prop sepolicy.rule config.conf \
    customize.sh post-fs-data.sh service.sh action.sh uninstall.sh \
    META-INF common devices \
    -x '*.DS_Store' -x '*/__MACOSX/*' -x '*.idsig' -x '**/*.idsig'
)
rm -f "$COMMON"/*.idsig

echo "Built: $OUT_APK ($(wc -c < "$OUT_APK") bytes)"
echo "Built: $OUT_ZIP ($(wc -c < "$OUT_ZIP") bytes)"
