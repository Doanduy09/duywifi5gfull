#!/usr/bin/env bash
# Offline smoke tests (no device) for DuyWiFi5GFull
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAIL=0
pass() { echo "PASS: $*"; }
fail() { echo "FAIL: $*"; FAIL=1; }

# 1) Softap overlay — AOSP spelling Sofap + true
if strings "$ROOT/common/SoftapOverlay.apk" | grep -q 'config_wifiSofapClientForceDisconnectSupported'; then
  pass "SoftapOverlay has AOSP Sofap bool name"
else
  fail "SoftapOverlay missing AOSP Sofap bool"
fi
if strings "$ROOT/common/SoftapOverlay.apk" | grep -q 'config_wifiSoftapClientForceDisconnectSupported'; then
  fail "SoftapOverlay has wrong Softap spelling (must be Sofap)"
else
  pass "wrong Softap spelling absent"
fi
grep -q 'config_wifiSofapClientForceDisconnectSupported">true' "$ROOT/overlay-src/res/values/bools.xml" \
  && pass "Sofap bool default true" || fail "Sofap bool must be true"

# 2) Module metadata
grep -q '^version=v1.4.2$' "$ROOT/module.prop" && pass "module.prop v1.4.2" || fail "module.prop version"
grep -q '"versionCode": 142' "$ROOT/update.json" && pass "update.json 142" || fail "update.json"
grep -q '^WIFI_COUNTRY=US$' "$ROOT/config.conf" && pass "default WIFI_COUNTRY=US" || fail "WIFI_COUNTRY"
grep -q '^IGNORE_CAC=1$' "$ROOT/config.conf" && pass "default IGNORE_CAC=1" || fail "IGNORE_CAC"

# 3) Stamp helpers: stock vs patch separation (simulate customize logic)
is_b5q_hostapd_stock() {
  case "$1" in
    88ae9cbee8cdb2dce2bf6890acd62509f6a168726fe6116070fbfb10b504f3fa|\
    c99b98af52828d4a1c24d9af06d48774e3d52024e26caf88003851bbe5afe574) return 0 ;;
    *) return 1 ;;
  esac
}
is_b5q_hostapd_patch() {
  case "$1" in
    55e4b60282c86a6898108d42c3b57c99c17188aa786d91c8e37825ae4ac56698|\
    950a97c90328689811a4e23f70a855009920287007789fb0dd67bfb8569c1706) return 0 ;;
    *) return 1 ;;
  esac
}
PATCH_H=$(sha256sum "$ROOT/devices/b5q/hostapd" | awk '{print $1}')
is_b5q_hostapd_patch "$PATCH_H" && pass "shipped hostapd is known patch hash" || fail "hostapd patch hash"
is_b5q_hostapd_stock "$PATCH_H" && fail "patch must not be classified stock" || pass "patch not in stock list"

# Dirty update: current=patch, old stamp=stock → stamp preserved
STOCK=88ae9cbee8cdb2dce2bf6890acd62509f6a168726fe6116070fbfb10b504f3fa
echo "$STOCK" > "$TMP/old_stamp"
CUR=$PATCH_H
if is_b5q_hostapd_stock "$CUR"; then
  echo "$CUR" > "$TMP/new_stamp"
elif is_b5q_hostapd_stock "$(cat "$TMP/old_stamp")"; then
  cat "$TMP/old_stamp" > "$TMP/new_stamp"
else
  rm -f "$TMP/new_stamp"
fi
grep -qx "$STOCK" "$TMP/new_stamp" && pass "dirty-update preserves stock stamp" || fail "dirty stamp"

# Poisoned stamp recovery at boot: live stock + bad expect → remount OK
EXPECT_BAD=$PATCH_H
STOCK_H=$STOCK
HOSTAPD_OK=0
if [ -n "$EXPECT_BAD" ] && is_b5q_hostapd_stock "$EXPECT_BAD" && [ "$STOCK_H" = "$EXPECT_BAD" ]; then
  HOSTAPD_OK=1
elif is_b5q_hostapd_stock "$STOCK_H"; then
  HOSTAPD_OK=1
fi
[ "$HOSTAPD_OK" = "1" ] && pass "poisoned stamp recovers via live stock" || fail "poison recover"

# Real mismatch (OTA ROM) still skips
STOCK_H=deadbeef
HOSTAPD_OK=0
EXPECT_H=$STOCK
if [ -n "$EXPECT_H" ] && is_b5q_hostapd_stock "$EXPECT_H" && [ "$STOCK_H" = "$EXPECT_H" ]; then
  HOSTAPD_OK=1
elif is_b5q_hostapd_stock "$STOCK_H"; then
  HOSTAPD_OK=1
fi
[ "$HOSTAPD_OK" = "0" ] && pass "unknown ROM SHA still skips" || fail "unknown should skip"

# 4) INI IGNORE_CAC injection
cat > "$TMP/ini" <<'EOF'
gVhtChannelWidth=2
gIgnoreCAC=0
END
EOF
sed -i '/^[ \t]*gVhtChannelWidth[ \t]*=/d; /^[ \t]*gIgnoreCAC[ \t]*=/d' "$TMP/ini"
TUNED_KEYS=$'gVhtChannelWidth=3\ngIgnoreCAC=1'
awk -v ins="$TUNED_KEYS" '/^[ \t]*END[ \t]*$/{ gsub(/\\n/, "\n", ins); print ins } { print }' \
  "$TMP/ini" > "$TMP/ini.out"
grep -q '^gIgnoreCAC=1$' "$TMP/ini.out" && pass "INI IgnoreCAC=1" || fail "INI IgnoreCAC"

# 5) Zip integrity
ZIP="$ROOT/dist/duywifi5gfull.zip"
if [ -f "$ZIP" ]; then
  unzip -l "$ZIP" | grep -q 'common/SoftapOverlay.apk' && pass "zip has SoftapOverlay" || fail "zip Softap"
  unzip -p "$ZIP" config.conf | grep -q '^WIFI_COUNTRY=US$' && pass "zip config US" || fail "zip config"
  unzip -p "$ZIP" module.prop | grep -q '^version=v1.4.2$' && pass "zip version 1.4.2" || fail "zip version"
  ! unzip -l "$ZIP" | grep -q '\.idsig' && pass "zip has no idsig" || fail "zip idsig"
else
  fail "dist zip missing"
fi

# 6) Shell syntax
for f in customize.sh post-fs-data.sh service.sh action.sh uninstall.sh; do
  sh -n "$ROOT/$f" && pass "syntax $f" || fail "syntax $f"
done

# 7) customize defines stamp helpers
grep -q 'is_b5q_hostapd_stock' "$ROOT/customize.sh" && pass "customize stock helper" || fail "customize helper"
grep -q 'stamp_stock_hash' "$ROOT/customize.sh" && pass "customize stamp_stock_hash" || fail "stamp fn"
grep -q 'mount_skip.log' "$ROOT/post-fs-data.sh" && pass "mount_skip.log" || fail "mount_skip"

[ "$FAIL" = "0" ] && echo "ALL_SMOKE_OK" || { echo "SMOKE_FAILED"; exit 1; }
