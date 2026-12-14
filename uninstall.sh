#!/system/bin/sh
case "$0" in
    */*) MODDIR=${0%/*} ;;
    *) MODDIR="." ;;
esac
PIDFILE="/dev/.duywifi5gfull_netmon.pid"
ORIG_FILE="$MODDIR/.orig_settings"

if [ -f "$PIDFILE" ]; then
    OLD_PID=$(cat "$PIDFILE" 2>/dev/null)
    if [ -n "$OLD_PID" ] && [ -r "/proc/$OLD_PID/cmdline" ] && grep -q "service.sh" "/proc/$OLD_PID/cmdline" 2>/dev/null; then
        pkill -P "$OLD_PID" 2>/dev/null
        kill "$OLD_PID" 2>/dev/null
    fi
    rm -f "$PIDFILE" 2>/dev/null
fi

if [ -f "$ORIG_FILE" ]; then
    opsm=$(grep -m1 '^ORIG_PSM=' "$ORIG_FILE" 2>/dev/null | cut -d= -f2- | tr -d '\r\n ')
    ochip=$(grep -m1 '^ORIG_CHIP=' "$ORIG_FILE" 2>/dev/null | cut -d= -f2- | tr -d '\r\n ')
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
fi

cmd wifi force-country-code disabled >/dev/null 2>&1
rm -f /dev/.duywifi5gfull_cc_forced 2>/dev/null
[ -x "$MODDIR/service.sh" ] && sh "$MODDIR/service.sh" --restore-net >/dev/null 2>&1
rm -f /data/resource-cache/*SoftapOverlay*idmap /data/dalvik-cache/*/system@framework@semwifi-service.jar* 2>/dev/null
