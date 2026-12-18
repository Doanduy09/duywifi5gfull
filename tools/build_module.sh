#!/usr/bin/env bash
# Linux build for DuyWiFi5GFull (SoftapOverlay + DuySoftapOverlay + Magisk/KernelSU zip)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
COMMON="$ROOT/common"
DIST="$ROOT/dist"
OVL_SRC="$ROOT/overlay-src"
KS="$ROOT/tools/release-debug.keystore"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Discover Android SDK build-tools & Java tools from ANDROID_HOME / ANDROID_SDK_ROOT
norm_sdk_path() {
  local p="$1"
  [ -n "$p" ] || return 0
  if command -v cygpath >/dev/null 2>&1; then
    cygpath -u "$p" 2>/dev/null && return 0
  fi
  p="${p//\\//}"
  case "$p" in
    [A-Za-z]:/*)
      local drv
      drv="$(printf '%s' "${p%%:*}" | tr 'A-Z' 'a-z')"
      if [ -d "/$drv" ]; then
        p="/${drv}${p#*:}"
      fi
      ;;
  esac
  printf '%s\n' "$p"
}
if [ -n "${JAVA_HOME:-}" ]; then
  jh="$(norm_sdk_path "$JAVA_HOME")"
  [ -d "$jh/bin" ] && export PATH="$jh/bin:$PATH"
fi
ANDROID_BT_DIR=""
for raw_cand in \
  "${ANDROID_HOME:-}" \
  "${ANDROID_SDK_ROOT:-}" \
  "/usr/local/lib/android/sdk" \
  "$HOME/Android/Sdk" \
  "$HOME/AppData/Local/Android/Sdk" \
  "/usr/lib/android-sdk"
do
  sdk_cand="$(norm_sdk_path "$raw_cand")"
  if [ -n "$sdk_cand" ] && [ -d "$sdk_cand/build-tools" ]; then
    bt_dir="$(find "$sdk_cand/build-tools" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort -V | tail -n 1 || true)"
    if [ -n "$bt_dir" ] && [ -d "$bt_dir" ]; then
      ANDROID_BT_DIR="$bt_dir"
      export PATH="$bt_dir:$PATH"
      break
    fi
  fi
done
if ! command -v apksigner >/dev/null 2>&1; then
  if [ -n "$ANDROID_BT_DIR" ] && [ -f "$ANDROID_BT_DIR/lib/apksigner.jar" ]; then
    apksigner() { java -jar "$ANDROID_BT_DIR/lib/apksigner.jar" "$@"; }
  elif command -v apksigner.bat >/dev/null 2>&1; then
    apksigner() { apksigner.bat "$@"; }
  fi
fi

find_android_jar() {
  local c sdk_cand
  if [ -n "${ANDROID_JAR:-}" ] && [ -f "$ANDROID_JAR" ]; then
    echo "$ANDROID_JAR"
    return 0
  fi
  for raw_cand in \
    "${ANDROID_HOME:-}" \
    "${ANDROID_SDK_ROOT:-}" \
    "/usr/local/lib/android/sdk" \
    "$HOME/Android/Sdk" \
    "$HOME/AppData/Local/Android/Sdk" \
    "/usr/lib/android-sdk"
  do
    sdk_cand="$(norm_sdk_path "$raw_cand")"
    if [ -n "$sdk_cand" ] && [ -d "$sdk_cand/platforms" ]; then
      for c in \
        "$sdk_cand/platforms/android-35/android.jar" \
        "$sdk_cand/platforms/android-36/android.jar" \
        "$sdk_cand/platforms/android-34/android.jar"
      do
        [ -f "$c" ] && { echo "$c"; return 0; }
      done
      c="$(find "$sdk_cand/platforms" -maxdepth 2 -name android.jar 2>/dev/null | sort -V | tail -n 1 || true)"
      [ -n "$c" ] && [ -f "$c" ] && { echo "$c"; return 0; }
    fi
  done
  for c in \
    /tmp/android-plat/extracted/android-35/android.jar \
    /tmp/android-plat/extracted/android-34/android.jar \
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
  echo "No android.jar found. Set ANDROID_JAR=... (API 35)" >&2
  exit 1
}

mkdir -p "$COMMON" "$DIST"
if [ ! -f "$KS" ]; then
  keytool -genkey -keystore "$KS" -storepass android -alias androiddebugkey \
    -keypass android -keyalg RSA -keysize 2048 -validity 10000 \
    -dname 'CN=DuyWiFi5GFull,O=Doanduy09,C=VN'
fi

FLAT="$TMP/res.zip"
aapt2 compile --dir "$OVL_SRC/res" -o "$FLAT"

build_apk() {
  local manifest="$1" out_name="$2"
  local unaligned="$TMP/unaligned_${out_name}"
  local aligned="$TMP/aligned_${out_name}"
  local out_apk="$COMMON/$out_name"
  aapt2 link -o "$unaligned" -I "$ANDROID_JAR" \
    --manifest "$manifest" \
    --min-sdk-version 31 --target-sdk-version 35 "$FLAT"
  zipalign -f -p 4 "$unaligned" "$aligned"
  apksigner sign --ks "$KS" --ks-pass pass:android --key-pass pass:android \
    --out "$out_apk" "$aligned"
  apksigner verify "$out_apk"
  rm -f "${out_apk}.idsig"
  echo "Built: $out_apk ($(wc -c < "$out_apk") bytes)"
}

build_apk "$OVL_SRC/AndroidManifest.xml" "SoftapOverlay.apk"
build_apk "$OVL_SRC/AndroidManifest-additive.xml" "DuySoftapOverlay.apk"

# Enforce LF on module text files
python3 - <<PY
from pathlib import Path
root = Path("$ROOT")
files = [
  "module.prop","sepolicy.rule","config.conf","customize.sh","post-fs-data.sh",
  "service.sh","action.sh","uninstall.sh","update.json",
  "overlay-src/AndroidManifest.xml","overlay-src/AndroidManifest-additive.xml",
  "overlay-src/res/values/bools.xml","overlay-src/res/values/integers.xml",
  "tools/build_module.sh","tools/offline_smoke_test.sh","tools/on_device_verify.sh",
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

echo "Built: $OUT_ZIP ($(wc -c < "$OUT_ZIP") bytes)"
