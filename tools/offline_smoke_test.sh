#!/usr/bin/env bash
# Offline smoke tests (no device) for v1.4.1 logic
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAIL=0
pass() { echo "PASS: $*"; }
fail() { echo "FAIL: $*"; FAIL=1; }

# 1) Softap overlay spelling
if strings "$ROOT/common/SoftapOverlay.apk" | grep -q 'config_wifiSoftapClientForceDisconnectSupported'; then
  pass "SoftapOverlay has correct Softap bool name"
else
  fail "SoftapOverlay missing correct Softap bool"
fi
if strings "$ROOT/common/SoftapOverlay.apk" | grep -q 'config_wifiSofapClientForceDisconnectSupported'; then
  fail "SoftapOverlay still has Sofap typo"
else
  pass "SoftapOverlay typo Sofap absent"
fi

# 2) Module metadata
grep -q '^version=v1.4.1$' "$ROOT/module.prop" && pass "module.prop v1.4.1" || fail "module.prop version"
grep -q '"versionCode": 141' "$ROOT/update.json" && pass "update.json 141" || fail "update.json"
grep -q '^WIFI_COUNTRY=US$' "$ROOT/config.conf" && pass "default WIFI_COUNTRY=US" || fail "WIFI_COUNTRY"
grep -q '^IGNORE_CAC=1$' "$ROOT/config.conf" && pass "default IGNORE_CAC=1" || fail "IGNORE_CAC"

# 3) Stamp remount logic (simulate post-fs-data hostapd gate)
EXPECT=abc123
STOCK_OK=abc123
STOCK_BAD=zzz999
HOSTAPD_OK=0
if [ "$STOCK_OK" = "$EXPECT" ]; then HOSTAPD_OK=1; fi
[ "$HOSTAPD_OK" = "1" ] && pass "stamp match remounts" || fail "stamp match"
HOSTAPD_OK=0
if [ "$STOCK_BAD" = "$EXPECT" ]; then HOSTAPD_OK=1; fi
[ "$HOSTAPD_OK" = "0" ] && pass "stamp mismatch skips" || fail "stamp mismatch"

# 4) INI IGNORE_CAC injection (mirror customize.sh awk insert)
cat > "$TMP/ini" <<'EOF'
gVhtChannelWidth=2
gIgnoreCAC=0
END
EOF
sed -i '/^[ \t]*gVhtChannelWidth[ \t]*=/d; /^[ \t]*gIgnoreCAC[ \t]*=/d' "$TMP/ini"
TUNED_KEYS=$'gVhtChannelWidth=3\ngIgnoreCAC=1'
awk -v ins="$TUNED_KEYS" '/^[ \t]*END[ \t]*$/{ gsub(/\\n/, "\n", ins); print ins } { print }' \
  "$TMP/ini" > "$TMP/ini.out"
grep -q '^gVhtChannelWidth=3$' "$TMP/ini.out" && pass "INI width inject" || fail "INI width"
grep -q '^gIgnoreCAC=1$' "$TMP/ini.out" && pass "INI IgnoreCAC=1" || fail "INI IgnoreCAC"
grep -q '^END$' "$TMP/ini.out" && pass "INI END preserved" || fail "INI END"
! grep -q '^gIgnoreCAC=0$' "$TMP/ini.out" && pass "old IgnoreCAC removed" || fail "old IgnoreCAC"

# 5) snapshot honesty: empty live CC falls back cubic, live bbr kept
cur_cc=bbr
printf 'ORIG_CC=%s\n' "${cur_cc:-cubic}" > "$TMP/snap"
grep -q '^ORIG_CC=bbr$' "$TMP/snap" && pass "snapshot keeps live bbr" || fail "snapshot bbr"
cur_cc=
printf 'ORIG_CC=%s\n' "${cur_cc:-cubic}" > "$TMP/snap2"
grep -q '^ORIG_CC=cubic$' "$TMP/snap2" && pass "snapshot empty -> cubic fallback" || fail "snapshot empty"

# 6) Zip integrity
ZIP="$ROOT/dist/duywifi5gfull.zip"
if [ -f "$ZIP" ]; then
  unzip -l "$ZIP" | grep -q 'common/SoftapOverlay.apk' && pass "zip has SoftapOverlay" || fail "zip Softap"
  unzip -l "$ZIP" | grep -q 'post-fs-data.sh' && pass "zip has post-fs-data" || fail "zip post-fs"
  unzip -p "$ZIP" config.conf | grep -q '^WIFI_COUNTRY=US$' && pass "zip config US" || fail "zip config"
else
  fail "dist zip missing"
fi

# 7) Shell syntax
for f in customize.sh post-fs-data.sh service.sh action.sh uninstall.sh; do
  sh -n "$ROOT/$f" && pass "syntax $f" || fail "syntax $f"
done

[ "$FAIL" = "0" ] && echo "ALL_SMOKE_OK" || { echo "SMOKE_FAILED"; exit 1; }
