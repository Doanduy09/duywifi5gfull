#!/system/bin/sh
# [VERIFIED-GOLDEN: v1.6.0-uninstall-rollback | 2026-12-17 | DO NOT MODIFY UNLESS TARGETED]
case "$0" in
    */*) MODDIR=${0%/*} ;;
    *) MODDIR="." ;;
esac
PIDFILE="/dev/.duywifi5gfull_netmon.pid"
LOCKDIR="/dev/.duywifi5gfull.lock"
ORIG_FILE="$MODDIR/.orig_settings"
ORIG_RPS_FILE="$MODDIR/.orig_rps"
DEFER_ORIG="/dev/.duywifi5gfull_uninst_orig"
OVERLAY_PKG="com.doanduy.wifi.softap.overlay"

# 1. Stop watcher process group completely (zero PPID=1 orphan processes)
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
# Acquire canonical atomic symlink mutex lock (stopping any active service.sh/action.sh holder first); never proceed unlocked
u_tries=0
while ! ln -s "$$" "$LOCKDIR" 2>/dev/null; do
    if [ -L "$LOCKDIR" ]; then
        LHOLDER=$(readlink "$LOCKDIR" 2>/dev/null | tr -dc '0-9')
    elif [ -d "$LOCKDIR" ]; then
        LHOLDER=$(cat "$LOCKDIR/pid" 2>/dev/null | tr -dc '0-9')
    else
        LHOLDER=""
    fi
    if [ -z "$LHOLDER" ] || [ ! -d "/proc/$LHOLDER" ]; then
        rm -rf "$LOCKDIR" 2>/dev/null
        continue
    fi
    if [ -r "/proc/$LHOLDER/cmdline" ] && grep -qE "service\.sh|action\.sh" "/proc/$LHOLDER/cmdline" 2>/dev/null; then
        kill "$LHOLDER" 2>/dev/null
        [ "$u_tries" -ge 2 ] && kill -9 "$LHOLDER" 2>/dev/null
    fi
    u_tries=$((u_tries + 1))
    if [ "$u_tries" -ge 15 ]; then
        exit 1
    fi
    sleep 1
done
trap 'if [ -L "$LOCKDIR" ] && [ "$(readlink "$LOCKDIR" 2>/dev/null)" = "$$" ]; then rm -f "$LOCKDIR" 2>/dev/null; fi' EXIT INT TERM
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
    orig_qd=$(read_kv "$ORIG_FILE" "ORIG_QDISC")
    if [ -n "$orig_qd" ] && command -v tc >/dev/null 2>&1; then
        for _qdev in /sys/class/net/rmnet* /sys/class/net/v4-rmnet* /sys/class/net/ccmni* /sys/class/net/v4-ccmni* \
                     /sys/class/net/wlan* /sys/class/net/swlan* /sys/class/net/ap* /sys/class/net/rndis* /sys/class/net/ncm*; do
            [ -d "$_qdev" ] || continue
            _ifn=${_qdev#/sys/class/net/}
            _qout=$(tc qdisc show dev "$_ifn" 2>/dev/null)
            [ -z "$_qout" ] && continue
            _has_mq=0
            _skip_if=0
            while IFS= read -r _ql; do
                [ -z "$_ql" ] && continue
                set -- $_ql
                [ "$1" = "qdisc" ] || continue
                case "$2" in
                    mq) _has_mq=1 ;;
                    pfifo_fast|fq|fq_codel) ;;
                    *) _skip_if=1; break ;;
                esac
            done <<EOF
$_qout
EOF
            [ "$_skip_if" = "1" ] && continue
            if [ "$_has_mq" = "1" ]; then
                while IFS= read -r _ql; do
                    [ -z "$_ql" ] && continue
                    set -- $_ql
                    [ "$1" = "qdisc" ] && [ "$4" = "parent" ] && [ -n "$5" ] || continue
                    if [ "$2" != "$orig_qd" ]; then
                        case "$5" in
                            :*) ;;
                            *) tc qdisc replace dev "$_ifn" parent "$5" "$orig_qd" >/dev/null 2>&1 ;;
                        esac
                    fi
                done <<EOF
$_qout
EOF
            else
                case "$_qout" in
                    *"qdisc $orig_qd "*) ;;
                    *"qdisc fq "*|*"qdisc fq_codel "*|*"qdisc pfifo_fast "*)
                        tc qdisc replace dev "$_ifn" root "$orig_qd" >/dev/null 2>&1
                        ;;
                esac
            fi
        done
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
