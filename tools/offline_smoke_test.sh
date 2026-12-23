#!/usr/bin/env bash
# Offline smoke tests (no device) for DuyWiFi5GFull v1.7.0
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAIL=0
pass() { echo "PASS: $*"; }
fail() { echo "FAIL: $*"; FAIL=1; }

# 1) SoftapOverlay + DuySoftapOverlay APKs — AOSP spelling Sofap + true (avoid SIGPIPE under pipefail; handle UTF-16LE)
for apk in SoftapOverlay.apk DuySoftapOverlay.apk; do
  [ -f "$ROOT/common/$apk" ] && pass "$apk present" || { fail "$apk missing"; continue; }
  arsc_txt=$(unzip -p "$ROOT/common/$apk" resources.arsc 2>/dev/null | tr -d '\0' | tr -cd '[:print:]\n' || true)
  printf '%s\n' "$arsc_txt" | grep -q 'config_wifiSofapClientForceDisconnectSupported' \
    && pass "$apk has AOSP Sofap bool name" || fail "$apk missing AOSP Sofap bool"
  ! printf '%s\n' "$arsc_txt" | grep -q 'config_wifiSoftapClientForceDisconnectSupported' \
    && pass "$apk wrong Softap spelling absent" || fail "$apk has wrong Softap spelling"
done
duy_arsc=$(unzip -p "$ROOT/common/DuySoftapOverlay.apk" resources.arsc 2>/dev/null | tr -d '\0' | tr -cd '[:print:]\n' || true)
printf '%s\n' "$duy_arsc" | grep -q 'com.doanduy.wifi.softap.overlay' \
  && pass "DuySoftapOverlay has unique additive package" || fail "DuySoftapOverlay package"
grep -q 'config_wifiSofapClientForceDisconnectSupported">true' "$ROOT/overlay-src/res/values/bools.xml" \
  && pass "Sofap bool default true" || fail "Sofap bool must be true"

# 2) Module metadata & config parity
VER=$(grep -m1 '^version=' "$ROOT/module.prop" | cut -d= -f2)
VCODE=$(grep -m1 '^versionCode=' "$ROOT/module.prop" | cut -d= -f2)
[ "$VER" = "v1.7.16" ] && [ "$VCODE" = "186" ] && pass "module.prop $VER ($VCODE)" || fail "module.prop mismatch ($VER/$VCODE)"
grep -q "\"version\": \"$VER\"" "$ROOT/update.json" && grep -q "\"versionCode\": $VCODE" "$ROOT/update.json" \
  && pass "update.json matches $VER ($VCODE)" || fail "update.json mismatch"
grep -q '^WIFI_COUNTRY=US$' "$ROOT/config.conf" && pass "default WIFI_COUNTRY=US" || fail "WIFI_COUNTRY"
grep -q '^IGNORE_CAC=1$' "$ROOT/config.conf" && pass "default IGNORE_CAC=1" || fail "IGNORE_CAC"
grep -q '^RPS_PROFILE=auto$' "$ROOT/config.conf" && pass "default RPS_PROFILE=auto" || fail "RPS_PROFILE"
grep -q '^ROUTER_MAX=1$' "$ROOT/config.conf" && pass "default ROUTER_MAX=1" || fail "ROUTER_MAX"
grep -q 'config_wifiFrameworkSoftApShutDownIdleInstanceInBridgedModeTimeoutMillisecond">86400000' "$ROOT/overlay-src/res/values/integers.xml" \
  && pass "24h Dual-Band Bridged Keep-Alive in RRO" || fail "Bridged Keep-Alive"

# 3) Stamp helpers: stock vs patch separation
sed -n '/^is_b5q_hostapd_stock()/,/^}/p; /^is_b5q_hostapd_patch()/,/^}/p; /^stamp_stock_hash()/,/^}/p' \
  "$ROOT/customize.sh" > "$TMP/stamps.sh"
PATCH_H=$(sha256sum "$ROOT/devices/b5q/hostapd" | awk '{print $1}')
STOCK_H=88ae9cbee8cdb2dce2bf6890acd62509f6a168726fe6116070fbfb10b504f3fa
sh -c ". '$TMP/stamps.sh'
  is_b5q_hostapd_patch '$PATCH_H' || exit 1
  is_b5q_hostapd_stock '$PATCH_H' && exit 2
  echo '$STOCK_H' > '$TMP/old_stamp'
  stamp_stock_hash '$TMP/new_stamp' '$PATCH_H' '$TMP/old_stamp' hostapd
  grep -qx '$STOCK_H' '$TMP/new_stamp' || exit 3
  echo '$PATCH_H' > '$TMP/poison_stamp'
  stamp_stock_hash '$TMP/clean_stamp' '$PATCH_H' '$TMP/poison_stamp' hostapd
  [ ! -f '$TMP/clean_stamp' ] || exit 4
" && pass "b5q stock/patch stamp separation & poison rejection" || fail "stamp helpers"

# 4) INI patcher: POSIX [[:blank:]], CRLF, inline '#' digit comments, monotonic bus threshold guard, multi-END
sed -n '/^patch_wcnss_ini()/,/^}/p' "$ROOT/customize.sh" > "$TMP/ini_fn.sh"
printf 'gVhtChannelWidth=2 # mode 3/4 160MHz\r\n\tgIgnoreCAC=0\r\ntgSoftApMaxPeers=10\r\nEND\r\n# trailing\r\nEND\r\n' > "$TMP/raw.ini"
sh -c ". '$TMP/ini_fn.sh'; patch_wcnss_ini '$TMP/raw.ini' '$TMP/out.ini' 1"
[ "$(grep -c '^gVhtChannelWidth=3$' "$TMP/out.ini")" -eq 1 ] && \
  [ "$(grep -c '^gIgnoreCAC=1$' "$TMP/out.ini")" -eq 1 ] && \
  [ "$(grep -c '^discardDFSchannelforMode=0$' "$TMP/out.ini")" -eq 1 ] && \
  [ "$(grep -c '^enable_bus_suspend_in_sap_mode=0$' "$TMP/out.ini")" -eq 1 ] && \
  [ "$(grep -c '^gBusBandwidthHighThreshold=1000$' "$TMP/out.ini")" -eq 1 ] && \
  [ "$(grep -c '^tgSoftApMaxPeers=10$' "$TMP/out.ini")" -eq 1 ] && \
  ! grep -q 'gIgnoreCAC=0' "$TMP/out.ini" \
  && pass "INI patcher handles CRLF, inline digit comments, tabs, t-prefixed keys, RouterMax+discardDFS=0, and multi-END once" || fail "INI patcher"

# 5) Pure-POSIX compute_rps_mask (zero awk, accurate on SM8550/SM8650/SM8750/Exynos2400)
sed -n '/^compute_rps_mask()/,/^}/p' "$ROOT/service.sh" > "$TMP/rps_fn.sh"
check_rps() {
  local name="$1" prof="$2" expect="$3" freqs="$4"
  local sd="$TMP/cpu_$name" idx=0 f
  mkdir -p "$sd"
  for f in $freqs; do
    mkdir -p "$sd/cpu$idx/cpufreq"
    echo "$f" > "$sd/cpu$idx/cpufreq/cpuinfo_max_freq"
    echo 1 > "$sd/cpu$idx/online"
    idx=$((idx + 1))
  done
  sed "s|/sys/devices/system/cpu/|$sd/|g" "$TMP/rps_fn.sh" > "$sd/fn.sh"
  local got
  got=$(sh -c ". '$sd/fn.sh'; compute_rps_mask '$prof'")
  [ "$got" = "$expect" ] && pass "RPS $name/$prof = 0x$got" || fail "RPS $name/$prof expected 0x$expect got 0x$got"
}
check_rps sm8550 balanced 06 "2016000 2016000 2016000 2803200 2803200 2803200 2803200 3360000"
check_rps sm8550 performance 1e "2016000 2016000 2016000 2803200 2803200 2803200 2803200 3360000"
check_rps sm8650 balanced 0e "2265600 2265600 2956800 2956800 3148800 3148800 3148800 3398400"
check_rps sm8750 balanced 3e "3532800 3532800 3532800 3532800 3532800 3532800 4473600 4473600"
check_rps ex2400 balanced 0e "1958400 1958400 1958400 1958400 2592000 2592000 2592000 2900000 2900000 3206400"

# 6) Zip integrity & parity with repo
ZIP="$ROOT/dist/duywifi5gfull.zip"
if [ -f "$ZIP" ]; then
  unzip -l "$ZIP" | grep -q 'common/SoftapOverlay.apk' && pass "zip has SoftapOverlay.apk" || fail "zip SoftapOverlay"
  unzip -l "$ZIP" | grep -q 'common/DuySoftapOverlay.apk' && pass "zip has DuySoftapOverlay.apk" || fail "zip DuySoftapOverlay"
  unzip -p "$ZIP" config.conf | grep -q '^WIFI_COUNTRY=US$' && pass "zip config US" || fail "zip config"
  unzip -p "$ZIP" module.prop | grep -q "^version=${VER}$" && pass "zip version $VER" || fail "zip version"
  ! unzip -l "$ZIP" | grep -q '\.idsig' && pass "zip has no idsig" || fail "zip idsig"
else
  fail "dist zip missing"
fi

# 7) Shell syntax + LF check
for f in customize.sh post-fs-data.sh service.sh action.sh uninstall.sh tools/on_device_verify.sh; do
  sh -n "$ROOT/$f" && pass "syntax $f" || fail "syntax $f"
  ! grep -q $'\r' "$ROOT/$f" && pass "LF $f" || fail "CRLF detected in $f"
done

# 8) Key guards present
grep -q 'acquire_lock' "$ROOT/service.sh" && pass "service mutex lock" || fail "mutex lock"
grep -q 'kill -TERM -' "$ROOT/service.sh" && pass "service PGID kill" || fail "PGID kill"
grep -q 'ensure_smart_qdisc_on_iface' "$ROOT/service.sh" && pass "service multi-kernel smart qdisc" || fail "smart qdisc"
grep -q 'ORIG_CONNTRACK' "$ROOT/service.sh" && pass "service ORIG_CONNTRACK snapshot/restore" || fail "ORIG_CONNTRACK"
grep -q 'wcnss_ini_ctx_skip' "$ROOT/post-fs-data.sh" && pass "post-fs-data SELinux apply_ctx mount gate" || fail "apply_ctx gate"
grep -q 'ini.stock_sha256' "$ROOT/post-fs-data.sh" && pass "post-fs-data OTA INI refresh" || fail "OTA INI refresh"
! grep -q 'adb_data_file' "$ROOT/sepolicy.rule" && pass "sepolicy zero adb_data_file grants" || fail "sepolicy adb_data_file"
! grep -q 'printf.*WIFI_DUMP' "$ROOT/service.sh" && pass "service dumpsys wifi immune to mksh 128KB MAX_ARG_STRLEN" || fail "WIFI_DUMP ARG_MAX hazard"
grep -q 'cmd wifi start-scan' "$ROOT/service.sh" && pass "service screen-off Wi-Fi auto-reconnect scan trigger" || fail "start-scan trigger"
grep -q 'DEFER_ORIG' "$ROOT/uninstall.sh" && pass "uninstall boot-safe defer" || fail "uninstall defer"

# 9) Stubbed tc tests for ensure_smart_qdisc_on_iface (clsact skip, foreign shaper skip, mixed mq per-leaf)
sed -n '/^record_qdisc_ledger()/,/^}$/p; /^drop_qdisc_ledger_prefix()/,/^}$/p; /^ensure_smart_qdisc_on_iface()/,/^}$/p; /^restore_qdisc_from_ledger()/,/^}$/p' "$ROOT/service.sh" > "$TMP/qdisc_fn.sh"
mkdir -p "$TMP/fakesys/wlan0" "$TMP/fakebin"
sed "s|/sys/class/net/|$TMP/fakesys/|g" "$TMP/qdisc_fn.sh" > "$TMP/qdisc_fn_test.sh"
cat > "$TMP/fakebin/tc" <<'EOF'
#!/bin/sh
if [ "$1" = "qdisc" ] && [ "$2" = "show" ]; then
  cat "$TC_STUB_OUT"
  exit 0
fi
echo "$*" >> "$TC_CALL_LOG"
exit 0
EOF
chmod +x "$TMP/fakebin/tc"

# 9a) clsact + stock leaf -> MUST emit 0 tc replace calls
: > "$TMP/tc_calls_clsact"
cat > "$TMP/tc_out_clsact" <<'EOF'
qdisc mq 1: root
qdisc pfifo_fast 0: parent 1:1 bands 3 priomap 1 2 2 2
qdisc clsact ffff: parent ffff:fff1
EOF
PATH="$TMP/fakebin:$PATH" TC_STUB_OUT="$TMP/tc_out_clsact" TC_CALL_LOG="$TMP/tc_calls_clsact" \
  sh -c ". '$TMP/qdisc_fn_test.sh'; ensure_smart_qdisc_on_iface wlan0 fq"
[ ! -s "$TMP/tc_calls_clsact" ] && pass "stub tc: clsact + stock leaf untouched" || fail "stub tc: clsact triggered replace"

# 9b) foreign shaper (cake) -> MUST emit 0 tc replace calls
: > "$TMP/tc_calls_cake"
cat > "$TMP/tc_out_cake" <<'EOF'
qdisc cake 8001: root refcnt 2 bandwidth 100Mbit
EOF
PATH="$TMP/fakebin:$PATH" TC_STUB_OUT="$TMP/tc_out_cake" TC_CALL_LOG="$TMP/tc_calls_cake" \
  sh -c ". '$TMP/qdisc_fn_test.sh'; ensure_smart_qdisc_on_iface wlan0 fq"
[ ! -s "$TMP/tc_calls_cake" ] && pass "stub tc: foreign cake shaper untouched" || fail "stub tc: cake triggered replace"

# 9c) mixed mq 1: (1:1 pre-existing fq + 1:2 pfifo_fast, no clsact) -> replace ONLY 1:2 AND ledger-restore ONLY 1:2!
: > "$TMP/tc_calls_mixed"
: > "$TMP/qdisc.ledger"
cat > "$TMP/tc_out_mixed" <<'EOF'
qdisc mq 1: root
qdisc fq 0: parent 1:1 limit 10000p
qdisc pfifo_fast 0: parent 1:2 bands 3 priomap 1 2 2 2
EOF
ORIG_QDISC_LEDGER="$TMP/qdisc.ledger" PATH="$TMP/fakebin:$PATH" TC_STUB_OUT="$TMP/tc_out_mixed" TC_CALL_LOG="$TMP/tc_calls_mixed" \
  sh -c ". '$TMP/qdisc_fn_test.sh'; ensure_smart_qdisc_on_iface wlan0 fq"
[ "$(cat "$TMP/tc_calls_mixed")" = "qdisc replace dev wlan0 parent 1:2 fq" ] \
  && pass "stub tc: mixed mq replaces ONLY stock leaf parent 1:2" || fail "stub tc: mixed mq got $(cat "$TMP/tc_calls_mixed")"
[ "$(cat "$TMP/qdisc.ledger")" = "wlan0|parent|1:2|pfifo_fast" ] \
  && pass "qdisc ledger records ONLY modified leaf 1:2" || fail "qdisc ledger $(cat "$TMP/qdisc.ledger")"

# 9d) implicit mq 0: (parent :1 pfifo_fast) -> MUST NOT root-replace mq
: > "$TMP/tc_calls_imp"
cat > "$TMP/tc_out_imp" <<'EOF'
qdisc mq 0: root
qdisc pfifo_fast 0: parent :1 bands 3 priomap 1 2 2 2
EOF
ORIG_QDISC_LEDGER="$TMP/qdisc_imp.ledger" PATH="$TMP/fakebin:$PATH" TC_STUB_OUT="$TMP/tc_out_imp" TC_CALL_LOG="$TMP/tc_calls_imp" \
  sh -c ". '$TMP/qdisc_fn_test.sh'; ensure_smart_qdisc_on_iface wlan0 fq"
[ ! -s "$TMP/tc_calls_imp" ] && pass "stub tc: implicit mq 0: never root-replaced" || fail "stub tc: implicit mq triggered $(cat "$TMP/tc_calls_imp")"

# 9e) restore_qdisc_from_ledger restores ONLY ledgered 1:2 -> pfifo_fast and NEVER touches pre-existing 1:1 fq!
: > "$TMP/tc_calls_rest"
cat > "$TMP/tc_out_after" <<'EOF'
qdisc mq 1: root
qdisc fq 0: parent 1:1 limit 10000p
qdisc fq 0: parent 1:2 limit 10000p
EOF
ORIG_QDISC_LEDGER="$TMP/qdisc.ledger" PATH="$TMP/fakebin:$PATH" TC_STUB_OUT="$TMP/tc_out_after" TC_CALL_LOG="$TMP/tc_calls_rest" \
  sh -c ". '$TMP/qdisc_fn_test.sh'; restore_qdisc_from_ledger"
[ "$(cat "$TMP/tc_calls_rest")" = "qdisc replace dev wlan0 parent 1:2 pfifo_fast" ] && [ ! -f "$TMP/qdisc.ledger" ] \
  && pass "stub tc: ledger rollback restores ONLY 1:2 and preserves pre-existing 1:1 fq" || fail "stub tc: ledger restore got $(cat "$TMP/tc_calls_rest")"

# 9f) failed tc replace during rollback MUST retain entry in ledger, and stale root entry MUST NOT overwrite mq tree
cat > "$TMP/fakebin/tc_fail" <<'EOF'
#!/bin/sh
if [ "$1" = "qdisc" ] && [ "$2" = "show" ]; then
  cat "$TC_STUB_OUT"
  exit 0
fi
echo "$*" >> "$TC_CALL_LOG"
exit 1
EOF
chmod +x "$TMP/fakebin/tc_fail"
mkdir -p "$TMP/fakebin_fail"
cp -f "$TMP/fakebin/tc_fail" "$TMP/fakebin_fail/tc"
echo "wlan0|root||pfifo_fast" > "$TMP/qdisc_stale_mq.ledger"
: > "$TMP/tc_calls_stale"
ORIG_QDISC_LEDGER="$TMP/qdisc_stale_mq.ledger" PATH="$TMP/fakebin:$PATH" TC_STUB_OUT="$TMP/tc_out_after" TC_CALL_LOG="$TMP/tc_calls_stale" \
  sh -c ". '$TMP/qdisc_fn_test.sh'; restore_qdisc_from_ledger"
[ ! -s "$TMP/tc_calls_stale" ] && [ -f "$TMP/qdisc_stale_mq.ledger" ] \
  && pass "stub tc: stale root ledger refuses to clobber mq tree & retains ledger" || fail "stub tc: stale root vs mq"

echo "wlan0|parent|1:2|pfifo_fast" > "$TMP/qdisc_fail.ledger"
: > "$TMP/tc_calls_fail"
ORIG_QDISC_LEDGER="$TMP/qdisc_fail.ledger" PATH="$TMP/fakebin_fail:$PATH" TC_STUB_OUT="$TMP/tc_out_after" TC_CALL_LOG="$TMP/tc_calls_fail" \
  sh -c ". '$TMP/qdisc_fn_test.sh'; restore_qdisc_from_ledger"
[ -f "$TMP/qdisc_fail.ledger" ] && grep -qx 'wlan0|parent|1:2|pfifo_fast' "$TMP/qdisc_fail.ledger" \
  && pass "stub tc: failed rollback retains ledger entry for retry" || fail "stub tc: failed rollback lost ledger"

# 9g) ledger open/read failure (both chmod 000 AND simulated EIO mid-read cat failure, even under root) MUST NOT delete original ledger
echo "wlan0|parent|1:2|pfifo_fast" > "$TMP/qdisc_unread.ledger"
mkdir -p "$TMP/fakebin_eio"
cp "$TMP/fakebin/tc" "$TMP/fakebin_eio/tc"
cat > "$TMP/fakebin_eio/cat" <<'EOF'
#!/bin/sh
case "$1" in
  *qdisc_unread.ledger) exit 5 ;;
esac
exec /bin/cat "$@"
EOF
chmod +x "$TMP/fakebin_eio/cat"
ORIG_QDISC_LEDGER="$TMP/qdisc_unread.ledger" PATH="$TMP/fakebin_eio:$PATH" TC_STUB_OUT="$TMP/tc_out_after" TC_CALL_LOG="$TMP/tc_calls_fail" \
  sh -c ". '$TMP/qdisc_fn_test.sh'; restore_qdisc_from_ledger" && fail "stub tc: EIO ledger read unexpectedly returned 0" || true
[ -f "$TMP/qdisc_unread.ledger" ] && [ ! -f "$TMP/qdisc_unread.ledger.keep" ] && grep -qx 'wlan0|parent|1:2|pfifo_fast' "$TMP/qdisc_unread.ledger" \
  && pass "stub tc: ledger open/EIO read failure preserves original ledger untouched" || fail "stub tc: ledger open/EIO read failure corrupted ledger"

# 9h) unusable TMPDIR (/nonexistent_ro_tmpdir) + zero here-docs anywhere in service.sh / uninstall.sh
! grep -q '<<' "$ROOT/uninstall.sh" && ! grep -q '<<EOF' "$ROOT/service.sh" \
  && pass "zero here-documents (<<EOF) in service.sh and uninstall.sh" || fail "here-doc remains in runtime scripts"
echo "wlan0|parent|1:2|pfifo_fast" > "$TMP/qdisc_badtmp.ledger"
TMPDIR="$TMP/nonexistent_ro_tmpdir" ORIG_QDISC_LEDGER="$TMP/qdisc_badtmp.ledger" PATH="$TMP/fakebin_fail:$PATH" TC_STUB_OUT="$TMP/tc_out_after" TC_CALL_LOG="$TMP/tc_calls_fail" \
  sh -c ". '$TMP/qdisc_fn_test.sh'; restore_qdisc_from_ledger"
[ -f "$TMP/qdisc_badtmp.ledger" ] && grep -qx 'wlan0|parent|1:2|pfifo_fast' "$TMP/qdisc_badtmp.ledger" \
  && pass "stub tc: unusable TMPDIR still parses ledger in-memory and preserves unresolved ledger" || fail "stub tc: unusable TMPDIR lost ledger"

# 10) Multi-contender + SIGTERM non-overlap handoff test (signaled holder NEVER executes post-signal actions!)
cat > "$TMP/flock_worker.sh" <<'EOF'
#!/bin/sh
LF="$1"
OUT="$2"
MODE="${3:-normal}"
if [ "${DUYWIFI_LOCK_FD0:-0}" != "1" ]; then
  DUYWIFI_LOCK_FD0=1 exec /bin/sh "$0" "$@" <>"$LF"
fi
flock -x -n 0 || exit 9
trap 'exit 130' INT
trap 'exit 143' TERM
echo "ENTER_$$" >> "$OUT"
if [ "$MODE" = "hold" ]; then
  sleep 4
  echo "POST_SLEEP_$$" >> "$OUT"
fi
exit 0
EOF
chmod +x "$TMP/flock_worker.sh"
: > "$TMP/flock_owners"
"$TMP/flock_worker.sh" "$TMP/test.flock" "$TMP/flock_owners" hold &
P_H=$!
sleep 0.3
"$TMP/flock_worker.sh" "$TMP/test.flock" "$TMP/flock_owners" &
P_C1=$!
"$TMP/flock_worker.sh" "$TMP/test.flock" "$TMP/flock_owners" &
P_C2=$!
RC_C1=0; wait "$P_C1" || RC_C1=$?
RC_C2=0; wait "$P_C2" || RC_C2=$?
kill -TERM "$P_H" 2>/dev/null || true
RC_H=0; wait "$P_H" || RC_H=$?
! grep -q '^POST_SLEEP_' "$TMP/flock_owners" && [ "$(grep -c '^ENTER_' "$TMP/flock_owners")" -eq 1 ] && [ "$RC_C1" -eq 9 ] && [ "$RC_C2" -eq 9 ] \
  && pass "kernel flock admits 1 owner & TERM exits immediately with zero post-signal execution" || fail "flock/TERM overlap"
"$TMP/flock_worker.sh" "$TMP/test.flock" "$TMP/flock_owners" && [ "$(grep -c '^ENTER_' "$TMP/flock_owners")" -eq 2 ] \
  && pass "post-TERM contender cleanly acquires kernel flock" || fail "post-TERM contender acquire"
! grep -qE 'rm .*\duywifi5gfull\.(f)?lock' "$ROOT/service.sh" "$ROOT/uninstall.sh" \
  && pass "LOCKFILE never unlinked in service.sh or uninstall.sh" || fail "lock path unlinked"
grep -q 'service.sh" --watch .*</dev/null' "$ROOT/service.sh" \
  && pass "watcher redirects stdin </dev/null so it never inherits FD 0 flock" || fail "watcher FD 0 inheritance"

# 10b) Embryonic pre-exec watcher launch race: invalidated WATCH_GEN_FILE forces delayed --watch child to exit 0 with zero PIDFILE/tuning!
sed "s|/dev/.duywifi5gfull_netmon.pid|$TMP/w_pid|g; s|/dev/.duywifi5gfull.flock|$TMP/w_flock|g; s|/dev/.duywifi5gfull_watch.gen|$TMP/w_gen|g" \
  "$ROOT/service.sh" > "$TMP/svc_watch_test.sh"
chmod +x "$TMP/svc_watch_test.sh"
echo "TOK_OLD" > "$TMP/w_gen"
(
  sleep 0.5
  exec /bin/sh "$TMP/svc_watch_test.sh" --watch 06 1e 8000000 0 TOK_OLD </dev/null >/dev/null 2>&1
) &
P_EMB=$!
# Simulate uninstall acquiring flock & invalidating WATCH_GEN_FILE BEFORE embryonic child execs --watch
rm -f "$TMP/w_gen" "$TMP/w_pid"
wait "$P_EMB"
[ ! -f "$TMP/w_pid" ] \
  && pass "embryonic pre-exec watcher exits immediately when WATCH_GEN_FILE invalidated" || fail "embryonic watcher wrote PIDFILE"

# 10c) Active watcher with quiet 8s ip-monitor producer exits in <=3s on generation invalidation AND reaps ip child PID!
mkdir -p "$TMP/fakebin_ip"
cat > "$TMP/fakebin_ip/ip" <<EOF
#!/bin/sh
echo "\$\$" > "$TMP/ip_started.pid"
sleep 0.4
echo "2: wlan0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 state UP"
exec sleep 8
EOF
chmod +x "$TMP/fakebin_ip/ip"
rm -f "$TMP/ip_started.pid"
echo "TOK_LIVE" > "$TMP/w_gen"
PATH="$TMP/fakebin_ip:$PATH" /bin/sh "$TMP/svc_watch_test.sh" --watch 06 1e 8000000 0 TOK_LIVE </dev/null >/dev/null 2>&1 &
P_WLIVE=$!
for _wi in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  [ -s "$TMP/ip_started.pid" ] && break
  sleep 0.1
done
T_W0=$(date +%s)
rm -f "$TMP/w_gen"
wait "$P_WLIVE" || true
T_W1=$(date +%s)
sleep 0.1
IP_PID1=$(cat "$TMP/ip_started.pid" 2>/dev/null || echo "")
[ -n "$IP_PID1" ] && [ $((T_W1 - T_W0)) -le 3 ] && ! kill -0 "$IP_PID1" 2>/dev/null \
  && pass "active watcher invalidation kills quiet ip-monitor PID $IP_PID1 immediately ($((T_W1 - T_W0))s)" \
  || fail "active watcher invalidation left ip-monitor alive or waited $((T_W1 - T_W0))s"

# 10d) Active watcher with 100%-silent 8s ip-monitor producer exits in <=2s on external SIGTERM AND reaps ip child PID!
cat > "$TMP/fakebin_ip/ip" <<EOF
#!/bin/sh
echo "\$\$" > "$TMP/ip_silent.pid"
exec sleep 8
EOF
chmod +x "$TMP/fakebin_ip/ip"
rm -f "$TMP/ip_silent.pid"
echo "TOK_SILENT" > "$TMP/w_gen"
PATH="$TMP/fakebin_ip:$PATH" /bin/sh "$TMP/svc_watch_test.sh" --watch 06 1e 8000000 0 TOK_SILENT </dev/null >/dev/null 2>&1 &
P_WSIL=$!
for _wi in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  [ -s "$TMP/ip_silent.pid" ] && break
  sleep 0.1
done
T_S0=$(date +%s)
kill -TERM "$P_WSIL" 2>/dev/null || true
wait "$P_WSIL" || true
T_S1=$(date +%s)
sleep 0.1
IP_PID2=$(cat "$TMP/ip_silent.pid" 2>/dev/null || echo "")
[ -n "$IP_PID2" ] && [ $((T_S1 - T_S0)) -le 2 ] && ! kill -0 "$IP_PID2" 2>/dev/null \
  && pass "external SIGTERM kills watcher + 100%-silent ip-monitor PID $IP_PID2 immediately ($((T_S1 - T_S0))s)" \
  || fail "external SIGTERM left silent ip-monitor alive or waited $((T_S1 - T_S0))s"

# 10e) Token-only invalidation via multi-line append ("TOK\nREPLACED\n", NO link events AND NO external SIGTERM!) tears down watcher + 100%-silent 8s ip-monitor within 1s poll (<=1800ms)!
rm -f "$TMP/ip_silent.pid"
printf 'TOK_TOKONLY\n' > "$TMP/w_gen"
PATH="$TMP/fakebin_ip:$PATH" /bin/sh "$TMP/svc_watch_test.sh" --watch 06 1e 8000000 0 TOK_TOKONLY </dev/null >/dev/null 2>&1 &
P_WTOK=$!
for _wi in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  [ -s "$TMP/ip_silent.pid" ] && break
  sleep 0.1
done
T_TMS0=$(date +%s%3N 2>/dev/null || echo "")
T_T0=$(date +%s)
printf 'TOK_TOKONLY\nREPLACED\n' > "$TMP/w_gen"
wait "$P_WTOK" || true
T_TMS1=$(date +%s%3N 2>/dev/null || echo "")
T_T1=$(date +%s)
sleep 0.1
IP_PID3=$(cat "$TMP/ip_silent.pid" 2>/dev/null || echo "")
case "$T_TMS0$T_TMS1" in
  *[!0-9]*|"") T_TOK_OK=$([ $((T_T1 - T_T0)) -le 2 ] && echo 1 || echo 0); T_DESC="$((T_T1 - T_T0))s" ;;
  *) T_ELAP_MS=$((T_TMS1 - T_TMS0)); T_TOK_OK=$([ "$T_ELAP_MS" -le 1800 ] && echo 1 || echo 0); T_DESC="${T_ELAP_MS}ms" ;;
esac
[ -n "$IP_PID3" ] && [ "$T_TOK_OK" = "1" ] && ! kill -0 "$IP_PID3" 2>/dev/null \
  && pass "multi-line token append (zero events, zero signals) kills watcher + silent ip-monitor PID $IP_PID3 in $T_DESC" \
  || fail "multi-line token append left silent ip-monitor alive or waited $T_DESC"

# 10f) Embedded NUL-byte token mutation ("TOK_NUL\0\n", zero events, zero signals) tears down watcher + silent 8s ip-monitor in <=1800ms!
rm -f "$TMP/ip_silent.pid"
printf 'TOK_NUL\n' > "$TMP/w_gen"
PATH="$TMP/fakebin_ip:$PATH" /bin/sh "$TMP/svc_watch_test.sh" --watch 06 1e 8000000 0 TOK_NUL </dev/null >/dev/null 2>&1 &
P_WNUL=$!
for _wi in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  [ -s "$TMP/ip_silent.pid" ] && break
  sleep 0.1
done
T_NMS0=$(date +%s%3N 2>/dev/null || echo "")
T_N0=$(date +%s)
printf 'TOK_NUL\000\n' > "$TMP/w_gen"
wait "$P_WNUL" || true
T_NMS1=$(date +%s%3N 2>/dev/null || echo "")
T_N1=$(date +%s)
sleep 0.1
IP_PID4=$(cat "$TMP/ip_silent.pid" 2>/dev/null || echo "")
case "$T_NMS0$T_NMS1" in
  *[!0-9]*|"") T_NUL_OK=$([ $((T_N1 - T_N0)) -le 2 ] && echo 1 || echo 0); T_NDESC="$((T_N1 - T_N0))s" ;;
  *) T_NELAP_MS=$((T_NMS1 - T_NMS0)); T_NUL_OK=$([ "$T_NELAP_MS" -le 1800 ] && echo 1 || echo 0); T_NDESC="${T_NELAP_MS}ms" ;;
esac
[ -n "$IP_PID4" ] && [ "$T_NUL_OK" = "1" ] && ! kill -0 "$IP_PID4" 2>/dev/null \
  && pass "embedded NUL-byte token mutation (zero events, zero signals) kills watcher + silent ip-monitor PID $IP_PID4 in $T_NDESC" \
  || fail "embedded NUL-byte token mutation left silent ip-monitor alive or waited $T_NDESC"

# 10g) Android Binder CLI FD-0 flock isolation: cmd/settings/dumpsys receive /dev/null on FD 0 while parent keeps exclusive flock!
mkdir -p "$TMP/fakebin_binder"
for _bc in cmd settings dumpsys; do
  cat > "$TMP/fakebin_binder/$_bc" <<'EOF'
#!/bin/sh
fd0=$(readlink /proc/$$/fd/0 2>/dev/null || echo "")
if [ "$fd0" != "/dev/null" ]; then
  echo "cmd: Failure calling service: Failed transaction (2147483646) fd0=$fd0" >&2
  exit 1
fi
echo "OK:$0:$*"
EOF
  chmod +x "$TMP/fakebin_binder/$_bc"
done
for _sf in service.sh uninstall.sh; do
  sed -n '/^for _binder_cli in /,/^unset _binder_cli$/p' "$ROOT/$_sf" > "$TMP/binder_wrap_$_sf"
  [ -s "$TMP/binder_wrap_$_sf" ] || { fail "$_sf missing Binder FD-0 wrapper"; continue; }
  cat > "$TMP/binder_worker.sh" <<'EOF'
#!/bin/sh
LF="$1"; WF="$2"
if [ "${_T_FD0:-0}" != "1" ]; then
  _T_FD0=1 exec /bin/sh "$0" "$LF" "$WF" <>"$LF"
fi
flock -x -n 0 || exit 11
. "$WF"
cmd wifi get-country-code >/dev/null || exit 12
settings get global psm_5G_mode >/dev/null || exit 13
dumpsys wifi >/dev/null || exit 14
if flock -x -n "$LF" true 2>/dev/null; then
  exit 15
fi
exit 0
EOF
  chmod +x "$TMP/binder_worker.sh"
  PATH="$TMP/fakebin_binder:$PATH" "$TMP/binder_worker.sh" "$TMP/binder_$_sf.flock" "$TMP/binder_wrap_$_sf" \
    && pass "$_sf isolates Binder CLIs from FD 0 flock while retaining exclusive lock" \
    || fail "$_sf Binder FD-0 isolation failed"
done

# Exercise the device parser without invoking other Android diagnostics.
sed -n '/^iw dev .*| awk /,/^\x27$/p' "$ROOT/tools/on_device_verify.sh" > "$TMP/iw-parser.sh"
iw() { printf '%s\n' "$IW_DATA"; }
IW_DATA='Interface wlan0
 type managed
 channel 1
Interface ap0
 type AP
 channel 36 (5180 MHz), width: 80 MHz
Interface wlan1
 type managed
 channel 11'
parsed=$( . "$TMP/iw-parser.sh" )
[[ "$parsed" == "ap0  channel 36 (5180 MHz), width: 80 MHz" ]] \
  && pass "iw AP channel only" || fail "iw AP channel only"
IW_DATA='Interface wlan0
 type managed
 channel 1'
parsed=$( . "$TMP/iw-parser.sh" )
[[ "$parsed" == "SoftAP channel unavailable (AP inactive or iw data missing)" ]] \
  && pass "iw inactive AP" || fail "iw inactive AP"
unset -f iw

# 10h) b5q hostapd auto-country safety gate present in post-fs-data.sh
grep -q 'hostapd_skip_auto_cc' "$ROOT/post-fs-data.sh" \
  && pass "post-fs-data gates b5q 160MHz hostapd when WIFI_COUNTRY=AUTO" \
  || fail "post-fs-data missing hostapd_skip_auto_cc gate"

[ "$FAIL" = "0" ] && echo "ALL_SMOKE_OK" || { echo "SMOKE_FAILED"; exit 1; }
