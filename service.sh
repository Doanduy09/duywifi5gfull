#!/system/bin/sh
case "$0" in
    */*) MODDIR=${0%/*} ;;
    *) MODDIR="." ;;
esac
LOG="$MODDIR/module.log"
PIDFILE="/dev/.duywifi5gfull_netmon.pid"

read_cfg() {
    local key="$1" def="$2" val=""
    if [ -f "$MODDIR/config.conf" ]; then
        val=$(grep -m1 "^[[:space:]]*${key}=" "$MODDIR/config.conf" 2>/dev/null | cut -d= -f2- | cut -d'#' -f1 | tr -d '\r\n" ')
    fi
    [ -n "$val" ] && echo "$val" || echo "$def"
}

WIFI_COUNTRY=$(read_cfg WIFI_COUNTRY US | tr 'a-z' 'A-Z')
case "$WIFI_COUNTRY" in
    AUTO|[A-Z][A-Z]) ;;
    *) WIFI_COUNTRY="US" ;;
esac
FULL_5G_NO_PSM=$(read_cfg FULL_5G_NO_PSM 1)
NET_TUNING=$(read_cfg NET_TUNING 1)
RPS_TUNE=$(read_cfg RPS_TUNE 1)

# Pure POSIX /proc/meminfo reader (no awk dependency; works in mksh/Toybox/BusyBox)
get_mem_kb() {
    local k v _
    while read -r k v _; do
        case "$k" in
            MemTotal:) echo "$v"; return 0 ;;
        esac
    done < /proc/meminfo 2>/dev/null
    return 1
}

set_sysctl_min() {
    local path="$1" min_val="$2" cur
    [ -w "$path" ] || return 0
    cur=$(cat "$path" 2>/dev/null)
    if [ -z "$cur" ] || [ "$cur" -lt "$min_val" ] 2>/dev/null; then
        echo "$min_val" > "$path" 2>/dev/null
    fi
}

apply_net_tuning() {
    local rps_mask="$1" mem_kb="$2" avail_cc cc rps
    if [ "$NET_TUNING" = "1" ]; then
        avail_cc=$(tr '\n\t' '  ' < /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null)
        for cc in bbr3 bbr; do
            case " $avail_cc " in
                *" $cc "*)
                    if echo "$cc" > /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null; then
                        break
                    fi
                    ;;
            esac
        done
        echo "fq" > /proc/sys/net/core/default_qdisc 2>/dev/null

        if [ -n "$mem_kb" ] && [ "$mem_kb" -ge 6291456 ] 2>/dev/null; then
            set_sysctl_min /proc/sys/net/core/rmem_max 16777216
            set_sysctl_min /proc/sys/net/core/wmem_max 8388608
            echo "4096 131072 16777216" > /proc/sys/net/ipv4/tcp_rmem 2>/dev/null
            echo "4096 65536 8388608" > /proc/sys/net/ipv4/tcp_wmem 2>/dev/null
        else
            set_sysctl_min /proc/sys/net/core/rmem_max 8388608
            set_sysctl_min /proc/sys/net/core/wmem_max 4194304
            echo "4096 131072 8388608" > /proc/sys/net/ipv4/tcp_rmem 2>/dev/null
            echo "4096 65536 4194304" > /proc/sys/net/ipv4/tcp_wmem 2>/dev/null
        fi
        set_sysctl_min /proc/sys/net/core/netdev_max_backlog 5000
        echo "131072" > /proc/sys/net/ipv4/tcp_notsent_lowat 2>/dev/null
        echo "3" > /proc/sys/net/ipv4/tcp_fastopen 2>/dev/null
        echo "1" > /proc/sys/net/ipv4/tcp_window_scaling 2>/dev/null
        echo "1" > /proc/sys/net/ipv4/tcp_mtu_probing 2>/dev/null
        echo "0" > /proc/sys/net/ipv4/tcp_slow_start_after_idle 2>/dev/null
    fi

    if [ "$RPS_TUNE" = "1" ] && [ -n "$rps_mask" ]; then
        for rps in \
            /sys/class/net/rmnet*/queues/rx-*/rps_cpus \
            /sys/class/net/v4-rmnet*/queues/rx-*/rps_cpus \
            /sys/class/net/ccmni*/queues/rx-*/rps_cpus \
            /sys/class/net/v4-ccmni*/queues/rx-*/rps_cpus \
            /sys/class/net/wlan*/queues/rx-*/rps_cpus \
            /sys/class/net/swlan*/queues/rx-*/rps_cpus \
            /sys/class/net/ap*/queues/rx-*/rps_cpus
        do
            [ -w "$rps" ] && echo "$rps_mask" > "$rps" 2>/dev/null
        done
    elif [ "$RPS_TUNE" = "0" ]; then
        for rps in \
            /sys/class/net/rmnet*/queues/rx-*/rps_cpus \
            /sys/class/net/v4-rmnet*/queues/rx-*/rps_cpus \
            /sys/class/net/ccmni*/queues/rx-*/rps_cpus \
            /sys/class/net/v4-ccmni*/queues/rx-*/rps_cpus \
            /sys/class/net/wlan*/queues/rx-*/rps_cpus \
            /sys/class/net/swlan*/queues/rx-*/rps_cpus \
            /sys/class/net/ap*/queues/rx-*/rps_cpus
        do
            [ -w "$rps" ] && echo "00" > "$rps" 2>/dev/null
        done
    fi
}

read_orig() {
    grep -m1 "^${1}=" "$MODDIR/.orig_settings" 2>/dev/null | cut -d= -f2- | tr -d '\r\n'
}

snapshot_orig_net() {
    local orig="$MODDIR/.orig_settings" cur_cc
    grep -q '^ORIG_CC=' "$orig" 2>/dev/null && return 0
    cur_cc=$(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null)
    if [ "$cur_cc" = "bbr3" ] || [ "$cur_cc" = "bbr" ]; then
        {
            printf 'ORIG_CC=cubic\n'
            printf 'ORIG_QDISC=pfifo_fast\n'
            printf 'ORIG_TFO=1\n'
            printf 'ORIG_MTU=0\n'
            printf 'ORIG_SSAI=1\n'
        } >> "$orig" 2>/dev/null
    else
        {
            printf 'ORIG_CC=%s\n' "${cur_cc:-cubic}"
            printf 'ORIG_QDISC=%s\n' "$(cat /proc/sys/net/core/default_qdisc 2>/dev/null)"
            printf 'ORIG_RMEM_MAX=%s\n' "$(cat /proc/sys/net/core/rmem_max 2>/dev/null)"
            printf 'ORIG_WMEM_MAX=%s\n' "$(cat /proc/sys/net/core/wmem_max 2>/dev/null)"
            printf 'ORIG_RMEM=%s\n' "$(cat /proc/sys/net/ipv4/tcp_rmem 2>/dev/null)"
            printf 'ORIG_WMEM=%s\n' "$(cat /proc/sys/net/ipv4/tcp_wmem 2>/dev/null)"
            printf 'ORIG_BACKLOG=%s\n' "$(cat /proc/sys/net/core/netdev_max_backlog 2>/dev/null)"
            printf 'ORIG_NOTSENT=%s\n' "$(cat /proc/sys/net/ipv4/tcp_notsent_lowat 2>/dev/null)"
            printf 'ORIG_TFO=%s\n' "$(cat /proc/sys/net/ipv4/tcp_fastopen 2>/dev/null)"
            printf 'ORIG_WS=%s\n' "$(cat /proc/sys/net/ipv4/tcp_window_scaling 2>/dev/null)"
            printf 'ORIG_MTU=%s\n' "$(cat /proc/sys/net/ipv4/tcp_mtu_probing 2>/dev/null)"
            printf 'ORIG_SSAI=%s\n' "$(cat /proc/sys/net/ipv4/tcp_slow_start_after_idle 2>/dev/null)"
        } >> "$orig" 2>/dev/null
    fi
}

restore_net_tuning() {
    local v rps
    [ -f "$MODDIR/.orig_settings" ] || return 0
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
        "ORIG_SSAI:/proc/sys/net/ipv4/tcp_slow_start_after_idle"
    do
        v=$(read_orig "${pair%%:*}")
        [ -n "$v" ] && [ -w "${pair#*:}" ] && echo "$v" > "${pair#*:}" 2>/dev/null
    done
    if [ "$1" = "with_rps" ] || [ "$RPS_TUNE" = "0" ]; then
        for rps in \
            /sys/class/net/rmnet*/queues/rx-*/rps_cpus \
            /sys/class/net/v4-rmnet*/queues/rx-*/rps_cpus \
            /sys/class/net/ccmni*/queues/rx-*/rps_cpus \
            /sys/class/net/v4-ccmni*/queues/rx-*/rps_cpus \
            /sys/class/net/wlan*/queues/rx-*/rps_cpus \
            /sys/class/net/swlan*/queues/rx-*/rps_cpus \
            /sys/class/net/ap*/queues/rx-*/rps_cpus
        do
            [ -w "$rps" ] && echo "00" > "$rps" 2>/dev/null
        done
    fi
}

if [ "$1" = "--restore-net" ]; then
    restore_net_tuning with_rps
    exit 0
fi

# Watcher sub-mode: receives precomputed RPS_MASK & MEM_KB (zero awk dependency in mksh!)
if [ "$1" = "--watch" ]; then
    trap '' HUP
    RPS_MASK="$2"
    MEM_KB="$3"
    WATCH_DELAY="${4:-20}"
    [ -z "$MEM_KB" ] && MEM_KB=$(get_mem_kb)
    [ -z "$RPS_MASK" ] && RPS_MASK="06"
    [ "$WATCH_DELAY" -gt 0 ] 2>/dev/null && sleep "$WATCH_DELAY"
    apply_net_tuning "$RPS_MASK" "$MEM_KB"
    if command -v ip >/dev/null 2>&1; then
        while true; do
            last_ts=0
            last_tag=""
            ip monitor link 2>/dev/null | while IFS= read -r line; do
                case "$line" in
                    Deleted*) continue ;;
                esac
                set -- $line
                iface=${2%:}
                iface=${iface%@*}
                tag=""
                case "$iface" in
                    rmnet*|v4-rmnet*|ccmni*|v4-ccmni*) tag="cell" ;;
                    swlan*|ap[0-9]*|ap_br_*|wlan[1-9]*) tag="swlan" ;;
                    wlan0) tag="wlan" ;;
                    tun*|ppp*) tag="vpn" ;;
                esac
                [ -z "$tag" ] && continue
                case "$line" in
                    *UP*|*LOWER_UP*)
                        now_ts=$(date +%s 2>/dev/null)
                        if [ "$tag" != "$last_tag" ] || { [ -n "$now_ts" ] && [ $((now_ts - last_ts)) -ge 2 ]; }; then
                            last_tag="$tag"
                            [ -n "$now_ts" ] && last_ts=$now_ts
                            sleep 1
                            apply_net_tuning "$RPS_MASK" "$MEM_KB"
                            if [ "$tag" = "wlan" ] && [ "$WIFI_COUNTRY" != "AUTO" ]; then
                                cur_cc=$(cmd wifi get-country-code 2>/dev/null)
                                case "$cur_cc" in
                                    *"= $WIFI_COUNTRY"*) ;;
                                    *) cmd wifi force-country-code enabled "$WIFI_COUNTRY" >/dev/null 2>&1 ;;
                                esac
                            fi
                        fi
                        ;;
                esac
            done
            sleep 5
        done
    fi
    exit 0
fi

set_resetprop() {
    local k="$1" v="$2" bin
    for bin in "$(command -v resetprop 2>/dev/null)" /data/adb/ksu/bin/resetprop /data/adb/ap/bin/resetprop /system/bin/resetprop; do
        if [ -n "$bin" ] && [ -x "$bin" ]; then
            "$bin" -n "$k" "$v"
            return 0
        fi
    done
    if [ -x /data/adb/magisk/magisk ]; then
        /data/adb/magisk/magisk resetprop -n "$k" "$v"
        return 0
    fi
    return 1
}

compute_rps_mask() {
    local c d idx onf f min_f="" max_f="" mask=0 cnt=0 all_f=""
    if command -v awk >/dev/null 2>&1; then
        {
            for c in /sys/devices/system/cpu/cpu[0-9]*/cpufreq/cpuinfo_max_freq; do
                [ -r "$c" ] || continue
                d=${c%/cpufreq/cpuinfo_max_freq}
                idx=${d##*/cpu}
                onf="/sys/devices/system/cpu/cpu${idx}/online"
                [ -r "$onf" ] && [ "$(cat "$onf" 2>/dev/null)" = "0" ] && continue
                printf '%s %s\n' "$idx" "$(cat "$c" 2>/dev/null)"
            done
        } | awk '
            $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ {
                id = $1 + 0; f = $2 + 0;
                freq[id] = f;
                if (min_f == 0 || f < min_f) min_f = f;
                if (f > max_f) max_f = f;
            }
            END {
                mask = 0; cnt = 0;
                for (id in freq) {
                    if (id > 0 && id < 31 && freq[id] == min_f) {
                        mask += int(2^id);
                        cnt++;
                    }
                }
                if (cnt < 2 && min_f < max_f) {
                    for (id in freq) {
                        if (id > 0 && id < 31 && freq[id] > min_f && freq[id] < max_f) {
                            mask += int(2^id);
                            cnt++;
                        }
                    }
                }
                if (mask == 0) {
                    for (id in freq) {
                        if (id > 0 && id < 31) mask += int(2^id);
                    }
                }
                if (mask == 0) mask = 6;
                printf "%02x\n", mask;
            }'
    else
        # Pure POSIX fallback if awk is absent (picks cpu1+cpu2 = 06)
        echo "06"
    fi
}

if [ "$1" != "--apply" ]; then
    until [ "$(getprop sys.boot_completed)" = "1" ]; do
        sleep 2
    done
    sleep 3
fi

# Snapshot pre-module settings once for clean uninstall / config rollback
ORIG_FILE="$MODDIR/.orig_settings"
if [ ! -f "$ORIG_FILE" ]; then
    opsm=$(settings get global psm_5G_mode 2>/dev/null)
    ochip=$(settings get secure wifi_ap_chip_maxclient 2>/dev/null)
    [ -z "$opsm" ] || [ "$opsm" = "null" ] && opsm="__NULL__"
    [ -z "$ochip" ] || [ "$ochip" = "null" ] && ochip="__NULL__"
    {
        printf 'ORIG_PSM=%s\n' "$opsm"
        printf 'ORIG_CHIP=%s\n' "$ochip"
    } > "$ORIG_FILE" 2>/dev/null
fi
snapshot_orig_net

# 1. Unlock Hotspot max clients cleanly
set_resetprop vendor.wifiap.debug.maxclient 32
set_resetprop vendor.wifiap.defaultmaxclient 32
set_resetprop vendor.wifiap.maxclient 32
settings put secure wifi_ap_chip_maxclient 32 >/dev/null 2>&1

# 2. Disable 5G Power Saving throttling dynamically (or restore stock if FULL_5G_NO_PSM=0)
SLOTS=$(getprop ro.multisim.simslotcount)
[ -z "$SLOTS" ] && case "$(getprop persist.radio.multisim.config)" in dsds|dsda) SLOTS=2 ;; *) SLOTS=1 ;; esac
CUR_PSM=$(settings get global psm_5G_mode 2>/dev/null)
if [ "$FULL_5G_NO_PSM" = "1" ]; then
    if [ "$SLOTS" = "2" ] || echo "$CUR_PSM" | grep -q ','; then
        settings put global psm_5G_mode 0,0 >/dev/null 2>&1
    else
        settings put global psm_5G_mode 0 >/dev/null 2>&1
    fi
elif [ -f "$ORIG_FILE" ]; then
    opsm=$(grep -m1 '^ORIG_PSM=' "$ORIG_FILE" 2>/dev/null | cut -d= -f2- | tr -d '\r\n ')
    if [ "$opsm" = "__NULL__" ]; then
        settings delete global psm_5G_mode >/dev/null 2>&1
    elif [ -n "$opsm" ]; then
        settings put global psm_5G_mode "$opsm" >/dev/null 2>&1
    fi
fi

# 3. Apply initial TCP & LITTLE-core RPS tuning (or restore stock if toggled off)
MEM_KB=$(get_mem_kb)
RPS_MASK=$(compute_rps_mask)
[ -z "$RPS_MASK" ] && RPS_MASK="06"
[ "$NET_TUNING" = "0" ] && restore_net_tuning
apply_net_tuning "$RPS_MASK" "$MEM_KB"

# Kill any stale watcher BEFORE changing Wi-Fi / Country Code so old config never fights back
if [ -f "$PIDFILE" ]; then
    OLD_PID=$(cat "$PIDFILE" 2>/dev/null)
    if [ -n "$OLD_PID" ] && [ -r "/proc/$OLD_PID/cmdline" ] && grep -q "service.sh" "/proc/$OLD_PID/cmdline" 2>/dev/null; then
        kill "$OLD_PID" 2>/dev/null
        pkill -P "$OLD_PID" 2>/dev/null
    fi
    rm -f "$PIDFILE" 2>/dev/null
fi
rm -f "$MODDIR/.netmon.pid" 2>/dev/null

# 4. Unlock Wi-Fi 160MHz via Country Code (or clear forced override if WIFI_COUNTRY=AUTO)
CC_MARKER="/dev/.duywifi5gfull_cc_forced"
wifi_on=$(settings get global wifi_on 2>/dev/null)
ap_mode=$(settings get global airplane_mode_on 2>/dev/null)
prev_cc=""
drv_before=""
if [ "$WIFI_COUNTRY" = "AUTO" ]; then
    if [ -f "$CC_MARKER" ]; then
        cmd wifi force-country-code disabled >/dev/null 2>&1
        rm -f "$CC_MARKER" 2>/dev/null
    fi
else
    if [ "$wifi_on" = "1" ] || cmd wifi status 2>/dev/null | grep -q 'Wifi is enabled'; then
        i=0
        while [ $i -lt 8 ]; do
            prev_cc=$(cmd wifi get-country-code 2>/dev/null)
            case "$prev_cc" in
                *"= "*) break ;;
            esac
            sleep 1
            i=$((i + 1))
        done
        drv_before=$(dumpsys wifi 2>/dev/null | grep -m1 'mDriverCountryCode:')
        case "$drv_before" in
            *": $WIFI_COUNTRY"*)
                cmd wifi force-country-code enabled "$WIFI_COUNTRY" >/dev/null 2>&1
                touch "$CC_MARKER" 2>/dev/null
                ;;
            *)
                if [ "$wifi_on" = "1" ]; then
                    cmd wifi set-wifi-enabled disabled >/dev/null 2>&1
                    sleep 3
                    cmd wifi force-country-code enabled "$WIFI_COUNTRY" >/dev/null 2>&1
                    touch "$CC_MARKER" 2>/dev/null
                    cmd wifi set-wifi-enabled enabled >/dev/null 2>&1
                    j=0
                    while [ $j -lt 8 ]; do
                        sleep 2
                        cmd wifi status 2>/dev/null | grep -q 'Supplicant state: COMPLETED' && break
                        j=$((j + 1))
                    done
                else
                    cmd wifi force-country-code enabled "$WIFI_COUNTRY" >/dev/null 2>&1
                    touch "$CC_MARKER" 2>/dev/null
                fi
                ;;
        esac
    elif [ "$ap_mode" != "1" ]; then
        cmd wifi force-country-code enabled "$WIFI_COUNTRY" >/dev/null 2>&1
        touch "$CC_MARKER" 2>/dev/null
    fi
fi

# 5. Re-apply now, then launch detached watcher using RAM PID & cmdline guard
apply_net_tuning "$RPS_MASK" "$MEM_KB"

WATCH_DELAY=20
[ "$1" = "--apply" ] && WATCH_DELAY=0
SH_BIN=$(command -v sh 2>/dev/null)
[ -z "$SH_BIN" ] && SH_BIN="/system/bin/sh"
if command -v setsid >/dev/null 2>&1; then
    setsid "$SH_BIN" "$MODDIR/service.sh" --watch "$RPS_MASK" "$MEM_KB" "$WATCH_DELAY" </dev/null >/dev/null 2>&1 &
else
    "$SH_BIN" "$MODDIR/service.sh" --watch "$RPS_MASK" "$MEM_KB" "$WATCH_DELAY" </dev/null >/dev/null 2>&1 &
fi
echo "$!" > "$PIDFILE"

ALLOWED_S0=$(cmd phone get-allowed-network-types-for-users -s 0 2>/dev/null)
ALLOWED_S1=""
[ "$SLOTS" = "2" ] && ALLOWED_S1=$(cmd phone get-allowed-network-types-for-users -s 1 2>/dev/null)

{
    echo "boot=$(date)"
    echo "device=$(getprop ro.product.model) ($(getprop ro.product.device)) slots=$SLOTS mem_kb=$MEM_KB cfg_cc=$WIFI_COUNTRY psm_cfg=$FULL_5G_NO_PSM"
    echo "maxclient=debug:$(getprop vendor.wifiap.debug.maxclient)|default:$(getprop vendor.wifiap.defaultmaxclient)|sec:$(settings get secure wifi_ap_chip_maxclient)"
    echo "mounts=$(mount | grep -E 'WCNSS_qcom_cfg|/vendor/bin/hw/hostapd|SoftapOverlay|semwifi-service')"
    echo "tcp=cc:$(cat /proc/sys/net/ipv4/tcp_congestion_control)|qdisc:$(cat /proc/sys/net/core/default_qdisc)|rmem:$(cat /proc/sys/net/ipv4/tcp_rmem)|wmem:$(cat /proc/sys/net/ipv4/tcp_wmem)|rmem_max:$(cat /proc/sys/net/core/rmem_max)|rps:$RPS_MASK"
    echo "5g=psm:$(settings get global psm_5G_mode)|s0:$ALLOWED_S0|s1:$ALLOWED_S1"
    echo "wifi_cc=prev:$prev_cc|drv_before:$drv_before|drv_after:$(dumpsys wifi 2>/dev/null | grep -m1 'mDriverCountryCode:')|now:$(cmd wifi get-country-code 2>/dev/null)"
    echo "wifi_info=$(cmd wifi status 2>/dev/null | grep -m1 'WifiInfo:')"
} > "$LOG"
