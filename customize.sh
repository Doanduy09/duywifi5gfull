#!/system/bin/sh
SKIPUNZIP=0

ui_print "=========================================="
ui_print "   DuyWiFi5GFull - Samsung Optimizer"
ui_print "=========================================="

mkdir -p "$MODPATH/files"

DEV=$(getprop ro.product.device)
MODEL=$(getprop ro.product.model)
HW=$(getprop ro.hardware)
SDK=$(getprop ro.build.version.sdk)
ui_print "- Device: $MODEL ($DEV) | HW: $HW | SDK: $SDK"

# Optional knobs used while cloning WCNSS INI (prefer previous install values)
read_install_cfg() {
    local key="$1" def="$2" val=""
    if [ -f "/data/adb/modules/duywifi5gfull/config.conf" ]; then
        val=$(grep -m1 "^[[:space:]]*${key}=" "/data/adb/modules/duywifi5gfull/config.conf" 2>/dev/null | cut -d= -f2- | cut -d'#' -f1 | tr -d '\r\n" ')
    fi
    if [ -z "$val" ] && [ -f "$MODPATH/config.conf" ]; then
        val=$(grep -m1 "^[[:space:]]*${key}=" "$MODPATH/config.conf" 2>/dev/null | cut -d= -f2- | cut -d'#' -f1 | tr -d '\r\n" ')
    fi
    [ -n "$val" ] && echo "$val" || echo "$def"
}
IGNORE_CAC=$(read_install_cfg IGNORE_CAC 1)

# 1. Dynamic Qualcomm WCNSS_qcom_cfg.ini tuning (clones target device's own INI!)
INI_SRC=""
for cand in \
    /vendor/etc/wifi/qca6490/WCNSS_qcom_cfg.ini \
    /vendor/etc/wifi/kiwi_v2/WCNSS_qcom_cfg.ini \
    /vendor/etc/wifi/*/WCNSS_qcom_cfg.ini \
    /vendor/etc/wifi/WCNSS_qcom_cfg.ini \
    /vendor/firmware/wlan/qca_cld/kiwi_v2/WCNSS_qcom_cfg.ini \
    /vendor/firmware/wlan/qca_cld/WCNSS_qcom_cfg.ini \
    /vendor/firmware/wlan/qca_cld/*/WCNSS_qcom_cfg.ini \
    /odm/etc/wifi/WCNSS_qcom_cfg.ini \
    /odm/etc/wifi/*/WCNSS_qcom_cfg.ini
do
    if [ -f "$cand" ]; then
        INI_SRC=$(readlink -f "$cand" 2>/dev/null || echo "$cand")
        [ -f "$INI_SRC" ] && break
        INI_SRC=""
    fi
done

if [ -n "$INI_SRC" ]; then
    ui_print "- Found Qualcomm Wi-Fi INI: $INI_SRC"
    cp -f "$INI_SRC" "$MODPATH/files/WCNSS_qcom_cfg.ini"
    sed -i 's/\r$//' "$MODPATH/files/WCNSS_qcom_cfg.ini"
    printf '%s\n' "$INI_SRC" > "$MODPATH/files/ini_target.txt"

    # Never downgrade newer Wi-Fi 7 / high-peer stock caps if ROM INI already exceeds target
    CUR_W=$(awk -F= '/^[ \t]*gVhtChannelWidth[ \t]*=/{gsub(/[^0-9]/,"",$2); print $2; exit}' "$MODPATH/files/WCNSS_qcom_cfg.ini" 2>/dev/null)
    TARGET_W=3
    [ -n "$CUR_W" ] && [ "$CUR_W" -gt 3 ] 2>/dev/null && TARGET_W="$CUR_W"

    CUR_P=$(awk -F= '/^[ \t]*gSoftApMaxPeers[ \t]*=/{gsub(/[^0-9]/,"",$2); print $2; exit}' "$MODPATH/files/WCNSS_qcom_cfg.ini" 2>/dev/null)
    TARGET_P=16
    [ -n "$CUR_P" ] && [ "$CUR_P" -gt 16 ] 2>/dev/null && TARGET_P="$CUR_P"

    # Strip existing keys cleanly (handles whitespace around '=') and insert before END
    for k in \
        gVhtChannelWidth \
        gStaPrefer80MHzOver160MHz \
        gEnableDFSMasterCap \
        gEnableSAPManadatoryChanList \
        gindoor_channel_support \
        g_mark_sap_indoor_as_disable \
        gSapAllowAllChannel \
        gIgnoreCAC \
        g_sta_sap_scc_on_dfs_chan \
        gSoftApMaxPeers
    do
        sed -i "/^[ \t]*${k}[ \t]*=/d" "$MODPATH/files/WCNSS_qcom_cfg.ini"
    done

    IGNORE_CAC_VAL=1
    [ "$IGNORE_CAC" = "0" ] && IGNORE_CAC_VAL=0
    TUNED_KEYS="gVhtChannelWidth=${TARGET_W}\ngStaPrefer80MHzOver160MHz=0\ngEnableDFSMasterCap=1\ngEnableSAPManadatoryChanList=0\ngindoor_channel_support=1\ng_mark_sap_indoor_as_disable=0\ngSapAllowAllChannel=1\ngIgnoreCAC=${IGNORE_CAC_VAL}\ng_sta_sap_scc_on_dfs_chan=2\ngSoftApMaxPeers=${TARGET_P}"
    if grep -q '^[[:space:]]*END[[:space:]]*$' "$MODPATH/files/WCNSS_qcom_cfg.ini"; then
        awk -v ins="$TUNED_KEYS" '/^[ \t]*END[ \t]*$/{ gsub(/\\n/, "\n", ins); print ins } { print }' \
            "$MODPATH/files/WCNSS_qcom_cfg.ini" > "$MODPATH/files/WCNSS_qcom_cfg.ini.tmp" && \
            mv "$MODPATH/files/WCNSS_qcom_cfg.ini.tmp" "$MODPATH/files/WCNSS_qcom_cfg.ini"
    else
        printf '\n%b\n' "$TUNED_KEYS" >> "$MODPATH/files/WCNSS_qcom_cfg.ini"
    fi
    ui_print "- Cloned & tuned WCNSS_qcom_cfg.ini (width=${TARGET_W}, MaxPeers=${TARGET_P}, IgnoreCAC=${IGNORE_CAC_VAL}, DFS+SCC)"
else
    if [ -f /vendor/etc/wifi/wifi.cfg ] || [ -f /vendor/firmware/wifi.cfg ]; then
        ui_print "- MediaTek Wi-Fi detected (using safe overlay, props, RPS & TCP tuning)"
    elif ls /vendor/etc/wifi/nvram_net* /vendor/firmware/scsc/* /vendor/etc/wifi/*hcf >/dev/null 2>&1; then
        ui_print "- Exynos/Broadcom Wi-Fi detected (preserving RF blobs; applying overlay, props, RPS & TCP)"
    else
        ui_print "- Non-Qualcomm Wi-Fi detected; skipping WCNSS INI step"
    fi
fi

# 2. Universal SoftapOverlay RRO (pm path lookup -> path scan -> native /system/product/overlay fallback)
OVL_TARGET=""
if command -v pm >/dev/null 2>&1; then
    OVL_PM=$(pm path com.samsung.android.wifi.softap.resources 2>/dev/null | head -n 1 | sed 's/^package://')
    [ -n "$OVL_PM" ] && [ -f "$OVL_PM" ] && OVL_TARGET="$OVL_PM"
fi
if [ -z "$OVL_TARGET" ]; then
    for ovl in \
        /product/overlay/SoftapOverlay/SoftapOverlay.apk \
        /system/product/overlay/SoftapOverlay/SoftapOverlay.apk \
        /vendor/overlay/SoftapOverlay/SoftapOverlay.apk \
        /odm/overlay/SoftapOverlay/SoftapOverlay.apk \
        /system_ext/overlay/SoftapOverlay/SoftapOverlay.apk
    do
        if [ -f "$ovl" ]; then
            OVL_TARGET="$ovl"
            break
        fi
    done
fi

WIFI_RES_OK=0
if command -v pm >/dev/null 2>&1; then
    pm list packages 2>/dev/null | grep -q 'com\.android\.wifi\.resources' && WIFI_RES_OK=1
fi
[ "$WIFI_RES_OK" = "0" ] && [ -d /apex/com.android.wifi ] && WIFI_RES_OK=1

if [ "$WIFI_RES_OK" = "1" ] && [ -f "$MODPATH/common/SoftapOverlay.apk" ]; then
    if [ -n "$OVL_TARGET" ]; then
        cp -f "$MODPATH/common/SoftapOverlay.apk" "$MODPATH/files/SoftapOverlay.apk"
        printf '%s\n' "$OVL_TARGET" > "$MODPATH/files/overlay_target.txt"
        ui_print "- Staged SoftapOverlay (32+ UI/HAL clients) for $OVL_TARGET"
    else
        # Magisk maps module product/ -> /product and system/product/ -> /system/product
        mkdir -p "$MODPATH/product/overlay/DuySoftapOverlay" "$MODPATH/system/product/overlay/DuySoftapOverlay"
        cp -f "$MODPATH/common/SoftapOverlay.apk" "$MODPATH/product/overlay/DuySoftapOverlay/DuySoftapOverlay.apk"
        cp -f "$MODPATH/common/SoftapOverlay.apk" "$MODPATH/system/product/overlay/DuySoftapOverlay/DuySoftapOverlay.apk"
        ui_print "- Staged universal RRO fallback: /product/overlay/DuySoftapOverlay"
    fi
else
    ui_print "- Target WifiResources not detected; relying on props/config"
fi

# 3. Verified device-specific binary patches (SHA256-guarded)
# Stock hashes = real ROM binaries. Patch hashes = our shipped files (seen during dirty update
# while old bind-mounts are still live). Never stamp a patch hash as "stock".
is_b5q_hostapd_stock() {
    case "$1" in
        88ae9cbee8cdb2dce2bf6890acd62509f6a168726fe6116070fbfb10b504f3fa|\
        c99b98af52828d4a1c24d9af06d48774e3d52024e26caf88003851bbe5afe574) return 0 ;;
        *) return 1 ;;
    esac
}
is_b5q_hostapd_patch() {
    case "$1" in
        55e4b60282c86a6898108d42c3b57c99c17188aa786d91c8e37825ae4ac56698|\
        950a97c90328689811a4e23f70a855009920287007789fb0dd67bfb8569c1706) return 0 ;;
        *) return 1 ;;
    esac
}
is_b5q_semwifi_stock() {
    case "$1" in
        1ddd9180a94952de30094b62089643eee086841fcc680c91fef0e08c27dae2e2) return 0 ;;
        *) return 1 ;;
    esac
}
is_b5q_semwifi_patch() {
    case "$1" in
        b680cf8afb85f87ccd6089d96f5d654d28a0d81e4a95ffa53770a9e1554396b5) return 0 ;;
        *) return 1 ;;
    esac
}
stamp_stock_hash() {
    # $1=dest stamp file, $2=current hash, $3=old stamp path, $4=kind (hostapd|semwifi)
    local dest="$1" cur="$2" old="$3" kind="$4" prev=""
    if [ "$kind" = "hostapd" ] && is_b5q_hostapd_stock "$cur"; then
        printf '%s\n' "$cur" > "$dest"
        return 0
    fi
    if [ "$kind" = "semwifi" ] && is_b5q_semwifi_stock "$cur"; then
        printf '%s\n' "$cur" > "$dest"
        return 0
    fi
    # Dirty update: live path is our patch — reuse previous real stock stamp if valid
    prev=$(head -n 1 "$old" 2>/dev/null)
    if [ "$kind" = "hostapd" ] && is_b5q_hostapd_stock "$prev"; then
        printf '%s\n' "$prev" > "$dest"
        return 0
    fi
    if [ "$kind" = "semwifi" ] && is_b5q_semwifi_stock "$prev"; then
        printf '%s\n' "$prev" > "$dest"
        return 0
    fi
    # No trustworthy stock stamp: omit file so post-fs-data falls back to stock allowlist
    rm -f "$dest" 2>/dev/null
    return 0
}

OLD_MOD="/data/adb/modules/duywifi5gfull"
if [ -d "$MODPATH/devices/$DEV" ]; then
    if [ -f "$MODPATH/devices/$DEV/hostapd" ] && [ -f /vendor/bin/hw/hostapd ]; then
        CUR_H=$(sha256sum /vendor/bin/hw/hostapd 2>/dev/null | awk '{print $1}')
        if [ "$DEV" = "b5q" ] && { is_b5q_hostapd_stock "$CUR_H" || is_b5q_hostapd_patch "$CUR_H"; }; then
            cp -f "$MODPATH/devices/$DEV/hostapd" "$MODPATH/files/hostapd"
            stamp_stock_hash "$MODPATH/files/hostapd.stock_sha256" "$CUR_H" \
                "$OLD_MOD/files/hostapd.stock_sha256" hostapd
            ui_print "- Verified & staged 160MHz Hotspot hostapd patch for $DEV"
        else
            ui_print "! Hostapd checksum mismatch ($CUR_H); skipping binary patch for safety"
        fi
    fi

    if [ -f "$MODPATH/devices/$DEV/semwifi-service.jar" ] && [ -f /system/framework/semwifi-service.jar ]; then
        CUR_J=$(sha256sum /system/framework/semwifi-service.jar 2>/dev/null | awk '{print $1}')
        if [ "$DEV" = "b5q" ] && { is_b5q_semwifi_stock "$CUR_J" || is_b5q_semwifi_patch "$CUR_J"; }; then
            cp -f "$MODPATH/devices/$DEV/semwifi-service.jar" "$MODPATH/files/semwifi-service.jar"
            stamp_stock_hash "$MODPATH/files/semwifi-service.stock_sha256" "$CUR_J" \
                "$OLD_MOD/files/semwifi-service.stock_sha256" semwifi
            ui_print "- Verified & staged 32-client semwifi-service.jar patch for $DEV"
        else
            ui_print "! semwifi-service.jar checksum mismatch ($CUR_J); skipping JAR patch for safety"
        fi
    fi
fi

# Merge existing user settings into new config.conf template (keeps new options & comments)
if [ -f "$OLD_MOD/config.conf" ]; then
    for cfg_k in WIFI_COUNTRY FULL_5G_NO_PSM NET_TUNING RPS_TUNE IGNORE_CAC; do
        cfg_v=$(grep -m1 "^[[:space:]]*${cfg_k}=" "$OLD_MOD/config.conf" 2>/dev/null | cut -d= -f2- | cut -d'#' -f1 | tr -d '\r\n" ')
        if [ -n "$cfg_v" ]; then
            sed -i "s|^[ \t]*${cfg_k}=.*|${cfg_k}=${cfg_v}|" "$MODPATH/config.conf"
        fi
    done
    ui_print "- Merged existing user settings into config.conf"
fi
[ -f "$OLD_MOD/.orig_settings" ] && cp -f "$OLD_MOD/.orig_settings" "$MODPATH/.orig_settings"

# Clean staging folders not needed at runtime
rm -rf "$MODPATH/common" "$MODPATH/devices" "$MODPATH/overlay-src" "$MODPATH/tools" 2>/dev/null

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
[ -f "$MODPATH/action.sh" ] && set_perm "$MODPATH/action.sh" 0 0 0755
[ -f "$MODPATH/uninstall.sh" ] && set_perm "$MODPATH/uninstall.sh" 0 0 0755
[ -f "$MODPATH/files/hostapd" ] && set_perm "$MODPATH/files/hostapd" 0 2000 0755

ui_print "- Installation complete. Reboot to apply!"
