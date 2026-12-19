#!/system/bin/sh
# [VERIFIED-GOLDEN: v1.6.0-action-telemetry | 2026-12-17 | DO NOT MODIFY UNLESS TARGETED]
case "$0" in
    */*) MODDIR=${0%/*} ;;
    *) MODDIR="." ;;
esac

echo "=========================================="
echo "   DuyWiFi5GFull - Live Apply & Status"
echo "=========================================="

if ! sh "$MODDIR/service.sh" --apply; then
    echo "WARN     : service.sh --apply exited non-zero (check lock/module.log)"
fi

VER=$(grep -m1 '^version=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2)
DEV=$(getprop ro.product.model)
CODE=$(getprop ro.product.device)
echo "Device   : $DEV ($CODE) | Module: $VER"

MNTS=$(mount | grep -E 'WCNSS_qcom_cfg|/vendor/bin/hw/hostapd|SoftapOverlay|semwifi-service' | wc -l)
if [ -f "$MODDIR/system/product/overlay/DuySoftapOverlay/DuySoftapOverlay.apk" ]; then
    if cmd overlay list --user 0 2>/dev/null | grep -q '\[x\][[:space:]]*com\.doanduy\.wifi\.softap\.overlay'; then
        MNTS=$((MNTS + 1))
    fi
fi
echo "Mounts   : $MNTS active"
if [ -f "$MODDIR/files/hostapd" ]; then
    if mount | grep -q ' /vendor/bin/hw/hostapd '; then
        echo "hostapd  : bind-mounted OK"
    else
        echo "hostapd  : staged but NOT mounted (see mount_skip.log / ROM OTA SHA)"
        [ -f "$MODDIR/mount_skip.log" ] && grep hostapd_skip "$MODDIR/mount_skip.log" 2>/dev/null
    fi
fi
if [ -f "$MODDIR/files/semwifi-service.jar" ]; then
    if mount | grep -q 'semwifi-service.jar'; then
        echo "semwifi  : bind-mounted OK"
    else
        echo "semwifi  : staged but NOT mounted (see mount_skip.log / ROM OTA SHA)"
        [ -f "$MODDIR/mount_skip.log" ] && grep semwifi_skip "$MODDIR/mount_skip.log" 2>/dev/null
    fi
fi
if [ -f "$MODDIR/system/product/overlay/DuySoftapOverlay/DuySoftapOverlay.apk" ]; then
    OVL_ST=$(cmd overlay list --user 0 2>/dev/null | grep -m1 'com.doanduy.wifi.softap.overlay')
    echo "RRO      : ${OVL_ST:-staged (additive priority=999)}"
fi
if [ -f "$MODDIR/files/WCNSS_qcom_cfg.ini" ]; then
    INI_CAC=$(grep -m1 '^gIgnoreCAC=' "$MODDIR/files/WCNSS_qcom_cfg.ini" 2>/dev/null | cut -d= -f2)
    INI_BS=$(grep -m1 '^enable_bus_suspend_in_sap_mode=' "$MODDIR/files/WCNSS_qcom_cfg.ini" 2>/dev/null | cut -d= -f2)
    echo "WCNSS INI: IgnoreCAC=${INI_CAC:-?} sap_bus_suspend=${INI_BS:-?} (synced)"
fi

CFG_CC=$(grep -m1 '^[[:space:]]*WIFI_COUNTRY=' "$MODDIR/config.conf" 2>/dev/null | cut -d= -f2- | cut -d'#' -f1 | tr -d '\r\n\t"'\'' ')
RPS_PROF=$(grep -m1 '^[[:space:]]*RPS_PROFILE=' "$MODDIR/config.conf" 2>/dev/null | cut -d= -f2- | cut -d'#' -f1 | tr -d '\r\n\t"'\'' ')
RMAX=$(grep -m1 '^[[:space:]]*ROUTER_MAX=' "$MODDIR/config.conf" 2>/dev/null | cut -d= -f2- | cut -d'#' -f1 | tr -d '\r\n\t"'\'' ')
echo "RouterMax: ${RMAX:-1} | 5G_Indoor=$(getprop vendor.wifiap.5gindoor) | RFS=$(cat /proc/sys/net/core/rps_sock_flow_entries 2>/dev/null) | Budget=$(cat /proc/sys/net/core/netdev_budget 2>/dev/null)"
echo "Country  : cfg=${CFG_CC:-?} live=$(cmd wifi get-country-code 2>/dev/null)"
echo "DriverCC : $(dumpsys wifi 2>/dev/null | grep -m1 'mDriverCountryCode:')"

PIDF="/dev/.duywifi5gfull_netmon.pid"
WPID=$(cat "$PIDF" 2>/dev/null | tr -dc '0-9')
if [ -n "$WPID" ] && [ -d "/proc/$WPID" ]; then
    echo "Watcher  : Running (PID $WPID)"
else
    echo "Watcher  : Stopped"
fi

LIVE_QD=""
if command -v tc >/dev/null 2>&1; then
    for qif in rmnet_data0 rmnet_data1 ccmni0 wlan0; do
        if [ -d "/sys/class/net/$qif" ]; then
            qraw=$(tc qdisc show dev "$qif" 2>/dev/null)
            qroot=$(printf '%s\n' "$qraw" | head -n 1 | awk '{print $2}')
            if [ "$qroot" = "mq" ]; then
                if printf '%s\n' "$qraw" | grep -q 'qdisc fq '; then
                    qroot="mq+fq"
                elif printf '%s\n' "$qraw" | grep -q 'qdisc fq_codel '; then
                    qroot="mq+fq_codel"
                elif printf '%s\n' "$qraw" | grep -q 'qdisc pfifo_fast '; then
                    qroot="mq+pfifo_fast"
                fi
            fi
            [ -n "$qroot" ] && LIVE_QD=" ($qif:$qroot)" && break
        fi
    done
    if [ -d /sys/class/net/rmnet_ipa0 ]; then
        ipaq=$(tc qdisc show dev rmnet_ipa0 2>/dev/null | head -n 1 | awk '{print $2}')
        [ -n "$ipaq" ] && LIVE_QD="${LIVE_QD} [ipa:$ipaq]"
    fi
fi
echo "TCP      : $(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null) / $(cat /proc/sys/net/core/default_qdisc 2>/dev/null)${LIVE_QD}"
echo "tcp_rmem : $(cat /proc/sys/net/ipv4/tcp_rmem 2>/dev/null)"

CELL_RPS=""
for cr in /sys/class/net/rmnet_data*/queues/rx-0/rps_cpus /sys/class/net/ccmni*/queues/rx-0/rps_cpus; do
    [ -r "$cr" ] || continue
    CELL_RPS=$(cat "$cr" 2>/dev/null)
    [ -n "$CELL_RPS" ] && break
done
WL_RPS=$(cat /sys/class/net/wlan0/queues/rx-0/rps_cpus 2>/dev/null)
SW_RPS=$(cat /sys/class/net/swlan0/queues/rx-0/rps_cpus 2>/dev/null)
APBR_RPS=$(cat /sys/class/net/ap_br_*/queues/rx-0/rps_cpus /sys/class/net/ap0/queues/rx-0/rps_cpus 2>/dev/null | head -n 1)
USB_RPS=$(cat /sys/class/net/rndis*/queues/rx-0/rps_cpus /sys/class/net/ncm*/queues/rx-0/rps_cpus 2>/dev/null | head -n 1)
W2_RPS=$(cat /sys/class/net/wlan2/queues/rx-0/rps_cpus 2>/dev/null)
echo "RPS      : prof=${RPS_PROF:-auto} cell=${CELL_RPS:-off} wlan0=${WL_RPS:-off} swlan0=${SW_RPS:-off} ap=${APBR_RPS:-off} usb=${USB_RPS:-off} wlan2=${W2_RPS:-off}"
echo "5G PSM   : $(settings get global psm_5G_mode 2>/dev/null)"
AP_INFO=$(dumpsys wifi 2>/dev/null | grep -m1 'mCurrentSoftApInfoMap {' | sed 's/.*mCurrentSoftApInfoMap //')
echo "Hotspot  : maxclient=$(getprop vendor.wifiap.maxclient) / chip=$(settings get secure wifi_ap_chip_maxclient 2>/dev/null)"
[ -n "$AP_INFO" ] && [ "$AP_INFO" != "{}" ] && echo "SoftAP   : $AP_INFO"
WIFI_LINE=$(cmd wifi status 2>/dev/null | grep -m1 'WifiInfo:')
if [ -n "$WIFI_LINE" ]; then
    echo "Wi-Fi STA: $(echo "$WIFI_LINE" | sed 's/.*WifiInfo: //; s/, BSSID:.*Link speed: /, Link: /; s/, Tx Link speed:.*Frequency: /, Freq: /; s/, Net ID:.*//')"
else
    echo "Wi-Fi STA: Disabled / Disconnected"
fi
echo "=========================================="
# [/VERIFIED-GOLDEN]
