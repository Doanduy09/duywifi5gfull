#!/system/bin/sh
# [VERIFIED-GOLDEN: v1.6.0-uninstall-rollback | 2026-12-17 | DO NOT MODIFY UNLESS TARGETED]
case "$0" in
    */*) MODDIR=${0%/*} ;;
    *) MODDIR="." ;;
esac
PIDFILE="/dev/.duywifi5gfull_netmon.pid"
LOCKFILE="/dev/.duywifi5gfull.flock"
WATCH_GEN_FILE="/dev/.duywifi5gfull_watch.gen"
ORIG_FILE="$MODDIR/.orig_settings"
ORIG_RPS_FILE="$MODDIR/.orig_rps"
ORIG_QDISC_LEDGER="$MODDIR/.orig_qdisc_ledger"
DEFER_ORIG="/dev/.duywifi5gfull_uninst_orig"
OVERLAY_PKG="com.doanduy.wifi.softap.overlay"

if [ "${DUYWIFI_LOCK_FD0:-0}" != "1" ] && command -v flock >/dev/null 2>&1; then
    SH_BIN_U=$(command -v sh 2>/dev/null)
    [ -z "$SH_BIN_U" ] && SH_BIN_U="/system/bin/sh"
    DUYWIFI_LOCK_FD0=1 exec "$SH_BIN_U" "$0" "$@" <>"$LOCKFILE"
fi

# Isolate Android Binder CLIs from FD 0 ($LOCKFILE): system_server rejects root tmpfs flock FD 0 under SELinux (Failed transaction 2147483646)
for _binder_cli in cmd settings dumpsys pm am svc wm content service; do
    if command -v "$_binder_cli" >/dev/null 2>&1; then
        eval "${_binder_cli}() { command ${_binder_cli} \"\$@\" </dev/null; }"
    fi
done
unset _binder_cli

# 1. Acquire canonical kernel VFS flock on FD 0 FIRST (LOCKFILE is NEVER unlinked anywhere; kernel releases only on process exit)
command -v flock >/dev/null 2>&1 || exit 1
u_tries=0
while ! flock -x -n 0 2>/dev/null; do
    pkill -f "duywifi5gfull/service\.sh" 2>/dev/null
    [ "$u_tries" -ge 2 ] && pkill -9 -f "duywifi5gfull/service\.sh" 2>/dev/null
    u_tries=$((u_tries + 1))
    if [ "$u_tries" -ge 15 ]; then
        exit 1
    fi
    sleep 1
done
trap 'exit 130' INT
trap 'exit 143' TERM

# 2. Invalidate watcher generation token FIRST, then stop watcher process group AFTER holding the exclusive flock
rm -f "$WATCH_GEN_FILE" 2>/dev/null
if [ -f "$PIDFILE" ]; then
    OLD_PID=$(cat "$PIDFILE" 2>/dev/null | tr -dc '0-9')
    if [ -n "$OLD_PID" ] && [ -r "/proc/$OLD_PID/cmdline" ] && grep -q "service.sh" "/proc/$OLD_PID/cmdline" 2>/dev/null; then
        pkill -P "$OLD_PID" 2>/dev/null
        kill -TERM -"$OLD_PID" 2>/dev/null
        kill "$OLD_PID" 2>/dev/null
        if [ -d "/proc/$OLD_PID" ]; then
            sleep 1
            pkill -9 -P "$OLD_PID" 2>/dev/null
            kill -9 -"$OLD_PID" 2>/dev/null
            kill -9 "$OLD_PID" 2>/dev/null
        fi
    fi
    rm -f "$PIDFILE" 2>/dev/null
fi
for _wp in /proc/[0-9]*/cmdline; do
    [ -r "$_wp" ] || continue
    _wcmd=$(tr '\0' ' ' < "$_wp" 2>/dev/null)
    case "$_wcmd" in
        *"duywifi5gfull/service.sh --watch"*|*"service.sh --watch"*)
            OLD_PID=${_wp#/proc/}
            OLD_PID=${OLD_PID%/cmdline}
            [ "$OLD_PID" = "$$" ] && continue
            pkill -P "$OLD_PID" 2>/dev/null
            kill -TERM -"$OLD_PID" 2>/dev/null
            kill "$OLD_PID" 2>/dev/null
            if [ -d "/proc/$OLD_PID" ]; then
                sleep 1
                pkill -9 -P "$OLD_PID" 2>/dev/null
                kill -9 -"$OLD_PID" 2>/dev/null
                kill -9 "$OLD_PID" 2>/dev/null
            fi
            ;;
    esac
done
rm -f /dev/.duywifi5gfull_early_net 2>/dev/null

# 2. Restore kernel TCP sysctls & true vendor RPS directly (works even if service.sh is absent)
read_kv() {
    grep -m1 "^${2}=" "$1" 2>/dev/null | cut -d= -f2- | tr -d '\r\n'
}

if [ -f "$ORIG_FILE" ]; then
    for pair in \
        "ORIG_CC:/proc/sys/net/ipv4/tcp_congestion_control" \
        "ORIG_QDISC:/proc/sys/net/core/default_qdisc" \
        "ORIG_RMEM_MAX:/proc/sys/net/core/rmem_max" \
        "ORIG_WMEM_MAX:/proc/sys/net/core/wmem_max" \
        "ORIG_RMEM:/proc/sys/net/ipv4/tcp_rmem" \
        "ORIG_WMEM:/proc/sys/net/ipv4/tcp_wmem" \
        "ORIG_BACKLOG:/proc/sys/net/core/netdev_max_backlog" \
        "ORIG_NOTSENT:/proc/sys/net/ipv4/tcp_notsent_lowat" \
        "ORIG_TFO:/proc/sys/net/ipv4/tcp_fastopen" \
        "ORIG_WS:/proc/sys/net/ipv4/tcp_window_scaling" \
        "ORIG_MTU:/proc/sys/net/ipv4/tcp_mtu_probing" \
        "ORIG_SSAI:/proc/sys/net/ipv4/tcp_slow_start_after_idle" \
        "ORIG_OPTMEM:/proc/sys/net/core/optmem_max" \
        "ORIG_UDP_R:/proc/sys/net/ipv4/udp_rmem_min" \
        "ORIG_UDP_W:/proc/sys/net/ipv4/udp_wmem_min" \
        "ORIG_BUDGET:/proc/sys/net/core/netdev_budget" \
        "ORIG_TW:/proc/sys/net/ipv4/tcp_tw_reuse" \
        "ORIG_RFS_GLOBAL:/proc/sys/net/core/rps_sock_flow_entries" \
        "ORIG_CONNTRACK:/proc/sys/net/netfilter/nf_conntrack_max"
    do
        v=$(read_kv "$ORIG_FILE" "${pair%%:*}")
        [ -n "$v" ] && [ -w "${pair#*:}" ] && echo "$v" > "${pair#*:}" 2>/dev/null
    done
fi
if [ -f "$ORIG_QDISC_LEDGER" ] && command -v tc >/dev/null 2>&1; then
    if _ledger_data=$(cat "$ORIG_QDISC_LEDGER" 2>/dev/null); then
        _keepf="${ORIG_QDISC_LEDGER}.keep"
        if : > "$_keepf" 2>/dev/null; then
            _any_unres=0
            _keep_err=0
            _unl=$(printf '\nx'); _unl=${_unl%x}
            # Pure in-memory parameter-expansion iteration: zero here-doc temp files (100% immune to broken/RO TMPDIR on mksh)
            _rem="${_ledger_data}${_unl}"
            while [ -n "$_rem" ]; do
                _line="${_rem%%"$_unl"*}"
                _rem="${_rem#*"$_unl"}"
                [ -z "$_line" ] && continue
                case "$_line" in
                    *"|"*"|"*"|"*) ;;
                    *) continue ;;
                esac
                _ldev="${_line%%"|"*}"; _r="${_line#*"|"}"
                _lmode="${_r%%"|"*}"; _r="${_r#*"|"}"
                _lparent="${_r%%"|"*}"; _lold="${_r#*"|"}"
                [ -n "$_ldev" ] && [ -n "$_lold" ] || continue
                _restored=0
                if [ -d "/sys/class/net/$_ldev" ]; then
                    _qout=$(tc qdisc show dev "$_ldev" 2>/dev/null)
                    if [ -n "$_qout" ]; then
                        _skip_if=0
                        _has_mq=0
                        _root_k=""
                        _cur_pk=""
                        _qrem="${_qout}${_unl}"
                        while [ -n "$_qrem" ]; do
                            _ql="${_qrem%%"$_unl"*}"
                            _qrem="${_qrem#*"$_unl"}"
                            [ -z "$_ql" ] && continue
                            set -f; set -- $_ql; set +f
                            [ "$1" = "qdisc" ] || continue
                            case "$2" in
                                mq) _has_mq=1 ;;
                                pfifo_fast|fq|fq_codel)
                                    [ "$4" = "root" ] && _root_k="$2"
                                    [ "$4" = "parent" ] && [ "$5" = "$_lparent" ] && _cur_pk="$2"
                                    ;;
                                *) _skip_if=1; break ;;
                            esac
                        done
                        if [ "$_skip_if" = "0" ]; then
                            if [ "$_lmode" = "root" ] && [ "$_has_mq" = "0" ] && [ -n "$_root_k" ]; then
                                if [ "$_root_k" = "$_lold" ] || tc qdisc replace dev "$_ldev" root "$_lold" >/dev/null 2>&1; then
                                    _restored=1
                                fi
                            elif [ "$_lmode" = "parent" ] && [ "$_has_mq" = "1" ] && [ -n "$_lparent" ] && [ -n "$_cur_pk" ]; then
                                if [ "$_cur_pk" = "$_lold" ] || tc qdisc replace dev "$_ldev" parent "$_lparent" "$_lold" >/dev/null 2>&1; then
                                    _restored=1
                                fi
                            fi
                        fi
                    fi
                fi
                if [ "$_restored" != "1" ]; then
                    _any_unres=1
                    if ! printf '%s|%s|%s|%s\n' "$_ldev" "$_lmode" "$_lparent" "$_lold" >> "$_keepf" 2>/dev/null; then
                        _keep_err=1
                    fi
                fi
            done
            if [ "$_keep_err" = "1" ]; then
                rm -f "$_keepf" 2>/dev/null
            elif [ "$_any_unres" = "1" ]; then
                mv -f "$_keepf" "$ORIG_QDISC_LEDGER" 2>/dev/null
            else
                rm -f "$_keepf" "$ORIG_QDISC_LEDGER" 2>/dev/null
            fi
        fi
    fi
fi

for rps in \
    /sys/class/net/rmnet*/queues/rx-*/rps_cpus \
    /sys/class/net/v4-rmnet*/queues/rx-*/rps_cpus \
    /sys/class/net/ccmni*/queues/rx-*/rps_cpus \
    /sys/class/net/v4-ccmni*/queues/rx-*/rps_cpus \
    /sys/class/net/wlan*/queues/rx-*/rps_cpus \
    /sys/class/net/swlan*/queues/rx-*/rps_cpus \
    /sys/class/net/ap*/queues/rx-*/rps_cpus \
    /sys/class/net/rndis*/queues/rx-*/rps_cpus \
    /sys/class/net/ncm*/queues/rx-*/rps_cpus
do
    [ -w "$rps" ] || continue
    key=${rps#/sys/class/net/}
    key=${key%/rps_cpus}
    orig_v=""
    orig_fc=""
    if [ -f "$ORIG_RPS_FILE" ]; then
        orig_v=$(read_kv "$ORIG_RPS_FILE" "$key")
        [ -z "$orig_v" ] && orig_v=$(read_kv "$ORIG_RPS_FILE" "${key%/queues/*}")
        orig_fc=$(read_kv "$ORIG_RPS_FILE" "${key}:fc")
    fi
    [ -z "$orig_v" ] && orig_v="00"
    echo "$orig_v" > "$rps" 2>/dev/null
    fc="${rps%rps_cpus}rps_flow_cnt"
    [ -w "$fc" ] && echo "${orig_fc:-0}" > "$fc" 2>/dev/null
done

# 3. Restore Android Settings & Wi-Fi Country Code (boot-stage safe: defers if running pre-boot!)
restore_android_settings() {
    local ofile="$1" opsm ochip oapps
    if [ -f "$ofile" ]; then
        opsm=$(grep -m1 '^ORIG_PSM=' "$ofile" 2>/dev/null | cut -d= -f2- | tr -d '\r\n ')
        ochip=$(grep -m1 '^ORIG_CHIP=' "$ofile" 2>/dev/null | cut -d= -f2- | tr -d '\r\n ')
        oapps=$(grep -m1 '^ORIG_APPS=' "$ofile" 2>/dev/null | cut -d= -f2- | tr -d '\r\n ')
        if [ "$opsm" = "__NULL__" ]; then
            settings delete global psm_5G_mode >/dev/null 2>&1
        elif [ -n "$opsm" ]; then
            settings put global psm_5G_mode "$opsm" >/dev/null 2>&1
        fi
        if [ "$ochip" = "__NULL__" ]; then
            settings delete secure wifi_ap_chip_maxclient >/dev/null 2>&1
        elif [ -n "$ochip" ]; then
            settings put secure wifi_ap_chip_maxclient "$ochip" >/dev/null 2>&1
        fi
        [ -n "$oapps" ] && settings put secure wifi_ap_powersave_mode "$oapps" >/dev/null 2>&1
    fi
    cmd wifi force-country-code disabled >/dev/null 2>&1
    cmd overlay disable --user 0 "$OVERLAY_PKG" >/dev/null 2>&1
    rm -f /dev/.duywifi5gfull_cc_forced 2>/dev/null
}

if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] && settings get global device_provisioned >/dev/null 2>&1; then
    restore_android_settings "$ORIG_FILE"
else
    # Early-boot uninstall (Magisk/KernelSU pre-boot): copy snapshot to tmpfs and finish once Android boots
    [ -f "$ORIG_FILE" ] && cp -f "$ORIG_FILE" "$DEFER_ORIG" 2>/dev/null
    SH_BIN=$(command -v sh 2>/dev/null)
    [ -z "$SH_BIN" ] && SH_BIN="/system/bin/sh"
    DEFER_CMD='
        t=0
        while [ $t -lt 60 ]; do
            if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ] && settings get global device_provisioned >/dev/null 2>&1; then
                break
            fi
            sleep 2
            t=$((t + 1))
        done
        if [ -f "'"$DEFER_ORIG"'" ]; then
            opsm=$(grep -m1 "^ORIG_PSM=" "'"$DEFER_ORIG"'" 2>/dev/null | cut -d= -f2- | tr -d "\r\n ")
            ochip=$(grep -m1 "^ORIG_CHIP=" "'"$DEFER_ORIG"'" 2>/dev/null | cut -d= -f2- | tr -d "\r\n ")
            oapps=$(grep -m1 "^ORIG_APPS=" "'"$DEFER_ORIG"'" 2>/dev/null | cut -d= -f2- | tr -d "\r\n ")
            if [ "$opsm" = "__NULL__" ]; then
                settings delete global psm_5G_mode >/dev/null 2>&1
            elif [ -n "$opsm" ]; then
                settings put global psm_5G_mode "$opsm" >/dev/null 2>&1
            fi
            if [ "$ochip" = "__NULL__" ]; then
                settings delete secure wifi_ap_chip_maxclient >/dev/null 2>&1
            elif [ -n "$ochip" ]; then
                settings put secure wifi_ap_chip_maxclient "$ochip" >/dev/null 2>&1
            fi
            [ -n "$oapps" ] && settings put secure wifi_ap_powersave_mode "$oapps" >/dev/null 2>&1
            rm -f "'"$DEFER_ORIG"'" 2>/dev/null
        fi
        cmd wifi force-country-code disabled >/dev/null 2>&1
        cmd overlay disable --user 0 "'"$OVERLAY_PKG"'" >/dev/null 2>&1
        rm -f /dev/.duywifi5gfull_cc_forced 2>/dev/null
    '
    if command -v setsid >/dev/null 2>&1; then
        setsid "$SH_BIN" -c "$DEFER_CMD" </dev/null >/dev/null 2>&1 &
    else
        "$SH_BIN" -c "$DEFER_CMD" </dev/null >/dev/null 2>&1 &
    fi
fi

# 4. Clean overlay/dalvik caches cleanly
rm -f /data/resource-cache/*SoftapOverlay*idmap \
      /data/resource-cache/*DuySoftapOverlay*idmap \
      /data/dalvik-cache/*/system@framework@semwifi-service.jar* 2>/dev/null
# [/VERIFIED-GOLDEN]
