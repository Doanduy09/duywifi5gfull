#!/system/bin/sh
case "$0" in
    */*) MODDIR=${0%/*} ;;
    *) MODDIR="." ;;
esac

DEV=$(getprop ro.product.device)
VER_CODE=$(grep -m1 '^versionCode=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2)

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

get_selinux_ctx() {
    for tok in $(ls -Z "$1" 2>/dev/null); do
        case "$tok" in
            u:object_r:*) echo "$tok"; return 0 ;;
        esac
    done
    return 1
}

apply_ctx() {
    local target="$1" src="$2" fallback="$3" ctx
    ctx=$(get_selinux_ctx "$target")
    [ -z "$ctx" ] && ctx="$fallback"
    chcon "$ctx" "$src" 2>/dev/null
}

is_mounted() {
    grep -q " $1 " /proc/mounts 2>/dev/null
}

file_sha256() {
    for tok in $(sha256sum "$1" 2>/dev/null); do
        echo "$tok"
        return 0
    done
    return 1
}

# 1. Qualcomm WCNSS_qcom_cfg.ini bind mount
if [ -f "$MODDIR/files/WCNSS_qcom_cfg.ini" ] && [ -f "$MODDIR/files/ini_target.txt" ]; then
    INI_TARGET=$(head -n 1 "$MODDIR/files/ini_target.txt")
    if [ -n "$INI_TARGET" ] && [ -f "$INI_TARGET" ]; then
        chmod 0644 "$MODDIR/files/WCNSS_qcom_cfg.ini"
        apply_ctx "$INI_TARGET" "$MODDIR/files/WCNSS_qcom_cfg.ini" "u:object_r:vendor_configs_file:s0"
        is_mounted "$INI_TARGET" || mount -o bind "$MODDIR/files/WCNSS_qcom_cfg.ini" "$INI_TARGET"
    fi
fi

is_b5q_hostapd_stock() {
    case "$1" in
        88ae9cbee8cdb2dce2bf6890acd62509f6a168726fe6116070fbfb10b504f3fa|\
        c99b98af52828d4a1c24d9af06d48774e3d52024e26caf88003851bbe5afe574) return 0 ;;
        *) return 1 ;;
    esac
}
is_b5q_semwifi_stock() {
    case "$1" in
        1ddd9180a94952de30094b62089643eee086841fcc680c91fef0e08c27dae2e2) return 0 ;;
        *) return 1 ;;
    esac
}

# Persistent skip log (module.log is rewritten after boot_completed)
: > "$MODDIR/mount_skip.log" 2>/dev/null

# 2. Boot-time stock SHA256 guard for b5q hostapd (stamp preferred; stock allowlist fallback)
if [ "$DEV" = "b5q" ] && [ -f "$MODDIR/files/hostapd" ] && [ -f /vendor/bin/hw/hostapd ]; then
    STOCK_H=$(file_sha256 /vendor/bin/hw/hostapd)
    EXPECT_H=$(head -n 1 "$MODDIR/files/hostapd.stock_sha256" 2>/dev/null)
    HOSTAPD_OK=0
    if [ -n "$EXPECT_H" ] && is_b5q_hostapd_stock "$EXPECT_H" && [ "$STOCK_H" = "$EXPECT_H" ]; then
        HOSTAPD_OK=1
    elif is_b5q_hostapd_stock "$STOCK_H"; then
        # Stamp missing/poisoned (dirty update wrote patch hash) — recover from live stock
        HOSTAPD_OK=1
        printf '%s\n' "$STOCK_H" > "$MODDIR/files/hostapd.stock_sha256"
    fi
    if [ "$HOSTAPD_OK" = "1" ]; then
        chown 0:2000 "$MODDIR/files/hostapd"
        chmod 0755 "$MODDIR/files/hostapd"
        apply_ctx /vendor/bin/hw/hostapd "$MODDIR/files/hostapd" "u:object_r:hal_wifi_hostapd_default_exec:s0"
        is_mounted /vendor/bin/hw/hostapd || mount -o bind "$MODDIR/files/hostapd" /vendor/bin/hw/hostapd
    else
        echo "hostapd_skip sha=$STOCK_H expect=${EXPECT_H:-none}" >> "$MODDIR/mount_skip.log" 2>/dev/null
    fi
fi

# 3. SoftapOverlay RRO bind mount
CACHE_DIRTY=0
CUR_STAMP=$(cat "$MODDIR/.cache_ver" 2>/dev/null)
[ "$CUR_STAMP" != "$VER_CODE" ] && CACHE_DIRTY=1

if [ -f "$MODDIR/files/SoftapOverlay.apk" ] && [ -f "$MODDIR/files/overlay_target.txt" ]; then
    OVL_TARGET=$(head -n 1 "$MODDIR/files/overlay_target.txt")
    if [ -n "$OVL_TARGET" ] && [ -f "$OVL_TARGET" ]; then
        chmod 0644 "$MODDIR/files/SoftapOverlay.apk"
        apply_ctx "$OVL_TARGET" "$MODDIR/files/SoftapOverlay.apk" "u:object_r:system_file:s0"
        if ! is_mounted "$OVL_TARGET"; then
            if mount -o bind "$MODDIR/files/SoftapOverlay.apk" "$OVL_TARGET" && [ "$CACHE_DIRTY" = "1" ]; then
                rm -f /data/resource-cache/*SoftapOverlay*idmap 2>/dev/null
            fi
        fi
    fi
fi

# 4. Boot-time stock SHA256 guard for b5q semwifi-service.jar
if [ "$DEV" = "b5q" ] && [ -f "$MODDIR/files/semwifi-service.jar" ] && [ -f /system/framework/semwifi-service.jar ]; then
    STOCK_J=$(file_sha256 /system/framework/semwifi-service.jar)
    EXPECT_J=$(head -n 1 "$MODDIR/files/semwifi-service.stock_sha256" 2>/dev/null)
    JAR_OK=0
    if [ -n "$EXPECT_J" ] && is_b5q_semwifi_stock "$EXPECT_J" && [ "$STOCK_J" = "$EXPECT_J" ]; then
        JAR_OK=1
    elif is_b5q_semwifi_stock "$STOCK_J"; then
        JAR_OK=1
        printf '%s\n' "$STOCK_J" > "$MODDIR/files/semwifi-service.stock_sha256"
    fi
    if [ "$JAR_OK" = "1" ]; then
        chmod 0644 "$MODDIR/files/semwifi-service.jar"
        apply_ctx /system/framework/semwifi-service.jar "$MODDIR/files/semwifi-service.jar" "u:object_r:system_file:s0"
        if ! is_mounted /system/framework/semwifi-service.jar; then
            if mount -o bind "$MODDIR/files/semwifi-service.jar" /system/framework/semwifi-service.jar && [ "$CACHE_DIRTY" = "1" ]; then
                rm -f /data/dalvik-cache/*/system@framework@semwifi-service.jar* 2>/dev/null
            fi
        fi
    else
        echo "semwifi_skip sha=$STOCK_J expect=${EXPECT_J:-none}" >> "$MODDIR/mount_skip.log" 2>/dev/null
    fi
fi

for duy_ovl in \
    "$MODDIR/product/overlay/DuySoftapOverlay/DuySoftapOverlay.apk" \
    "$MODDIR/system/product/overlay/DuySoftapOverlay/DuySoftapOverlay.apk"
do
    if [ -f "$duy_ovl" ]; then
        chmod 0644 "$duy_ovl"
        chcon u:object_r:system_file:s0 "$duy_ovl" 2>/dev/null
        if [ "$CACHE_DIRTY" = "1" ]; then
            rm -f /data/resource-cache/*SoftapOverlay*idmap 2>/dev/null
        fi
    fi
done

if [ "$CACHE_DIRTY" = "1" ] && [ -n "$VER_CODE" ]; then
    printf '%s\n' "$VER_CODE" > "$MODDIR/.cache_ver" 2>/dev/null
fi

set_resetprop vendor.wifiap.debug.maxclient 32
set_resetprop vendor.wifiap.defaultmaxclient 32
set_resetprop vendor.wifiap.maxclient 32
