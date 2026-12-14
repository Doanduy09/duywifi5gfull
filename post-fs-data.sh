#!/system/bin/sh
MODDIR=${0%/*}

find_resetprop() {
    for bin in "$(command -v resetprop 2>/dev/null)" /data/adb/ksu/bin/resetprop /data/adb/ap/bin/resetprop /data/adb/magisk/resetprop /system/bin/resetprop; do
        if [ -n "$bin" ] && [ -x "$bin" ]; then
            echo "$bin"
            return 0
        fi
    done
    return 1
}

if [ -f "$MODDIR/files/WCNSS_qcom_cfg.ini" ] && [ -f "$MODDIR/files/ini_target.txt" ]; then
    INI_TARGET=$(head -n 1 "$MODDIR/files/ini_target.txt")
    if [ -n "$INI_TARGET" ] && [ -f "$INI_TARGET" ]; then
        chmod 0644 "$MODDIR/files/WCNSS_qcom_cfg.ini"
        chcon --reference="$INI_TARGET" "$MODDIR/files/WCNSS_qcom_cfg.ini" 2>/dev/null || \
            chcon u:object_r:vendor_configs_file:s0 "$MODDIR/files/WCNSS_qcom_cfg.ini" 2>/dev/null
        grep -q " $INI_TARGET " /proc/mounts 2>/dev/null || mount -o bind "$MODDIR/files/WCNSS_qcom_cfg.ini" "$INI_TARGET"
    fi
fi

if [ -f "$MODDIR/files/hostapd" ] && [ -f /vendor/bin/hw/hostapd ]; then
    chown 0:2000 "$MODDIR/files/hostapd"
    chmod 0755 "$MODDIR/files/hostapd"
    chcon --reference=/vendor/bin/hw/hostapd "$MODDIR/files/hostapd" 2>/dev/null || \
        chcon u:object_r:hal_wifi_hostapd_default_exec:s0 "$MODDIR/files/hostapd" 2>/dev/null
    grep -q " /vendor/bin/hw/hostapd " /proc/mounts 2>/dev/null || mount -o bind "$MODDIR/files/hostapd" /vendor/bin/hw/hostapd
fi

if [ -f "$MODDIR/files/SoftapOverlay.apk" ] && [ -f "$MODDIR/files/overlay_target.txt" ]; then
    OVL_TARGET=$(head -n 1 "$MODDIR/files/overlay_target.txt")
    if [ -n "$OVL_TARGET" ] && [ -f "$OVL_TARGET" ]; then
        chmod 0644 "$MODDIR/files/SoftapOverlay.apk"
        chcon --reference="$OVL_TARGET" "$MODDIR/files/SoftapOverlay.apk" 2>/dev/null || \
            chcon u:object_r:system_file:s0 "$MODDIR/files/SoftapOverlay.apk" 2>/dev/null
        grep -q " $OVL_TARGET " /proc/mounts 2>/dev/null || mount -o bind "$MODDIR/files/SoftapOverlay.apk" "$OVL_TARGET"
    fi
fi

if [ -f "$MODDIR/files/semwifi-service.jar" ] && [ -f /system/framework/semwifi-service.jar ]; then
    chmod 0644 "$MODDIR/files/semwifi-service.jar"
    chcon --reference=/system/framework/semwifi-service.jar "$MODDIR/files/semwifi-service.jar" 2>/dev/null || \
        chcon u:object_r:system_file:s0 "$MODDIR/files/semwifi-service.jar" 2>/dev/null
    grep -q " /system/framework/semwifi-service.jar " /proc/mounts 2>/dev/null || mount -o bind "$MODDIR/files/semwifi-service.jar" /system/framework/semwifi-service.jar
fi

if [ ! -f "$MODDIR/.idmap_refreshed" ]; then
    rm -f /data/resource-cache/*SoftapOverlay*idmap 2>/dev/null
    rm -f /data/dalvik-cache/*/system@framework@semwifi-service.jar* 2>/dev/null
    touch "$MODDIR/.idmap_refreshed"
fi

RP=$(find_resetprop)
if [ -n "$RP" ]; then
    "$RP" -n vendor.wifiap.debug.maxclient 32
    "$RP" -n vendor.wifiap.defaultmaxclient 32
    "$RP" -n vendor.wifiap.maxclient 32
fi
