#!/system/bin/sh
MODDIR=${0%/*}
LOG="$MODDIR/module.log"

find_resetprop() {
    for bin in "$(command -v resetprop 2>/dev/null)" /data/adb/ksu/bin/resetprop /data/adb/ap/bin/resetprop /data/adb/magisk/resetprop /system/bin/resetprop; do
        if [ -n "$bin" ] && [ -x "$bin" ]; then
            echo "$bin"
            return 0
        fi
    done
    return 1
}

until [ "$(getprop sys.boot_completed)" = "1" ]; do
    sleep 2
done
sleep 3

# 1. Unlock Hotspot max clients cleanly
RP=$(find_resetprop)
if [ -n "$RP" ]; then
    "$RP" -n vendor.wifiap.debug.maxclient 32
    "$RP" -n vendor.wifiap.defaultmaxclient 32
    "$RP" -n vendor.wifiap.maxclient 32
fi
settings put secure wifi_ap_chip_maxclient 32

# 2. Disable 5G Power Saving throttling dynamically (Single-SIM vs Dual-SIM safe)
SLOTS=$(getprop ro.multisim.simslotcount)
CUR_PSM=$(settings get global psm_5G_mode 2>/dev/null)
if [ "$SLOTS" = "2" ] || echo "$CUR_PSM" | grep -q ','; then
    settings put global psm_5G_mode 0,0
else
    settings put global psm_5G_mode 0
fi

# 3. Kernel TCP congestion control (bbr3 -> bbr -> cubic) + fq + RAM-scaled buffers + RPS
MEM_KB=$(awk '/MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null)
RPS_MASK=$(awk -F- '{
    max=$2; if (max == "") max=0;
    mask=0; for(i=1;i<=max && i<31;i++) mask += (2^i);
    if (mask == 0) mask = 1;
    printf "%x\n", mask
}' /sys/devices/system/cpu/online 2>/dev/null)
[ -z "$RPS_MASK" ] && RPS_MASK="fe"

apply_net_tuning() {
    local avail_cc cc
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

    if [ -n "$MEM_KB" ] && [ "$MEM_KB" -ge 6291456 ]; then
        echo "2097152 6291456 16777216" > /proc/sys/net/ipv4/tcp_rmem 2>/dev/null
        echo "524288 2097152 8388608" > /proc/sys/net/ipv4/tcp_wmem 2>/dev/null
    else
        echo "1048576 3145728 8388608" > /proc/sys/net/ipv4/tcp_rmem 2>/dev/null
        echo "262144 1048576 4194304" > /proc/sys/net/ipv4/tcp_wmem 2>/dev/null
    fi
    echo "1" > /proc/sys/net/ipv4/tcp_window_scaling 2>/dev/null
    echo "1" > /proc/sys/net/ipv4/tcp_mtu_probing 2>/dev/null
    echo "0" > /proc/sys/net/ipv4/tcp_slow_start_after_idle 2>/dev/null

    for rps in /sys/class/net/rmnet*/queues/rx-*/rps_cpus /sys/class/net/wlan*/queues/rx-*/rps_cpus; do
        [ -w "$rps" ] && echo "$RPS_MASK" > "$rps" 2>/dev/null
    done
}

apply_net_tuning

# 4. Unlock Wi-Fi 160MHz via Country Code US (only reset Wi-Fi if driver wasn't US)
i=0
while [ $i -lt 15 ]; do
    prev_cc=$(cmd wifi get-country-code 2>/dev/null)
    [ -n "$prev_cc" ] && break
    sleep 2
    i=$((i + 1))
done
drv_before=$(dumpsys wifi 2>/dev/null | grep -m1 'mDriverCountryCode:')
wifi_on=$(settings get global wifi_on 2>/dev/null)

case "$drv_before" in
    *US*)
        cmd wifi force-country-code enabled US >/dev/null 2>&1
        ;;
    *)
        if [ "$wifi_on" = "1" ] || [ "$wifi_on" = "2" ]; then
            cmd wifi set-wifi-enabled disabled >/dev/null 2>&1
            sleep 3
            cmd wifi force-country-code enabled US >/dev/null 2>&1
            cmd wifi set-wifi-enabled enabled >/dev/null 2>&1
            j=0
            while [ $j -lt 8 ]; do
                sleep 2
                cmd wifi status 2>/dev/null | grep -q 'Supplicant state: COMPLETED' && break
                j=$((j + 1))
            done
        else
            cmd wifi force-country-code enabled US >/dev/null 2>&1
        fi
        ;;
esac

# Re-apply after Wi-Fi is up (captures wlan* RPS and overrides late boot init/proxy scripts)
apply_net_tuning
(
    sleep 20
    apply_net_tuning
) &

{
    echo "boot=$(date)"
    echo "device=$(getprop ro.product.model) ($(getprop ro.product.device)) slots=$SLOTS mem_kb=$MEM_KB"
    echo "maxclient=debug:$(getprop vendor.wifiap.debug.maxclient)|default:$(getprop vendor.wifiap.defaultmaxclient)|sec:$(settings get secure wifi_ap_chip_maxclient)"
    echo "mounts=$(mount | grep -E 'WCNSS_qcom_cfg|/vendor/bin/hw/hostapd|SoftapOverlay|semwifi-service')"
    echo "tcp=cc:$(cat /proc/sys/net/ipv4/tcp_congestion_control)|qdisc:$(cat /proc/sys/net/core/default_qdisc)|rmem:$(cat /proc/sys/net/ipv4/tcp_rmem)|rps:$RPS_MASK"
    echo "5g=psm:$(settings get global psm_5G_mode)|allowed:$(cmd phone get-allowed-network-types-for-users -s 0 2>/dev/null)"
    echo "wifi_cc=prev:$prev_cc|drv_before:$drv_before|drv_after:$(dumpsys wifi 2>/dev/null | grep -m1 'mDriverCountryCode:')|now:$(cmd wifi get-country-code 2>/dev/null)"
    echo "wifi_info=$(cmd wifi status 2>/dev/null | grep -m1 'WifiInfo:')"
} > "$LOG"
