#!/system/bin/sh
SKIPUNZIP=0

ui_print "=========================================="
ui_print "   DuyWiFi5GFull - Universal Samsung"
ui_print "=========================================="

mkdir -p "$MODPATH/files"

DEV=$(getprop ro.product.device)
MODEL=$(getprop ro.product.model)
HW=$(getprop ro.hardware)
SDK=$(getprop ro.build.version.sdk)
ui_print "- Device: $MODEL ($DEV) | HW: $HW | SDK: $SDK"

# 1. Dynamic Qualcomm WCNSS_qcom_cfg.ini tuning (clones target device's own INI!)
INI_SRC=""
for cand in \
    /vendor/etc/wifi/qca6490/WCNSS_qcom_cfg.ini \
    /vendor/etc/wifi/*/WCNSS_qcom_cfg.ini \
    /vendor/etc/wifi/WCNSS_qcom_cfg.ini \
    /vendor/firmware/wlan/qca_cld/WCNSS_qcom_cfg.ini \
    /vendor/firmware/wlan/qca_cld/*/WCNSS_qcom_cfg.ini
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
    printf '%s\n' "$INI_SRC" > "$MODPATH/files/ini_target.txt"

    # Never downgrade newer Wi-Fi 7 / high-peer stock caps if ROM INI already exceeds target
    CUR_W=$(awk -F= '/^gVhtChannelWidth=/{print $2; exit}' "$MODPATH/files/WCNSS_qcom_cfg.ini" 2>/dev/null)
    TARGET_W=3
    [ -n "$CUR_W" ] && [ "$CUR_W" -gt 3 ] 2>/dev/null && TARGET_W="$CUR_W"

    CUR_P=$(awk -F= '/^gSoftApMaxPeers=/{print $2; exit}' "$MODPATH/files/WCNSS_qcom_cfg.ini" 2>/dev/null)
    TARGET_P=16
    [ -n "$CUR_P" ] && [ "$CUR_P" -gt 16 ] 2>/dev/null && TARGET_P="$CUR_P"

    # Strip existing keys cleanly (first-match-wins in qcacld) and insert before END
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
        sed -i "/^${k}=/d" "$MODPATH/files/WCNSS_qcom_cfg.ini"
    done

    TUNED_KEYS="gVhtChannelWidth=${TARGET_W}\ngStaPrefer80MHzOver160MHz=0\ngEnableDFSMasterCap=1\ngEnableSAPManadatoryChanList=0\ngindoor_channel_support=1\ng_mark_sap_indoor_as_disable=0\ngSapAllowAllChannel=1\ngIgnoreCAC=1\ng_sta_sap_scc_on_dfs_chan=2\ngSoftApMaxPeers=${TARGET_P}"
    if grep -q '^END$' "$MODPATH/files/WCNSS_qcom_cfg.ini"; then
        awk -v ins="$TUNED_KEYS" '/^END$/{ gsub(/\\n/, "\n", ins); print ins } { print }' \
            "$MODPATH/files/WCNSS_qcom_cfg.ini" > "$MODPATH/files/WCNSS_qcom_cfg.ini.tmp" && \
            mv "$MODPATH/files/WCNSS_qcom_cfg.ini.tmp" "$MODPATH/files/WCNSS_qcom_cfg.ini"
    else
        printf '\n%b\n' "$TUNED_KEYS" >> "$MODPATH/files/WCNSS_qcom_cfg.ini"
    fi
    ui_print "- Cloned & tuned WCNSS_qcom_cfg.ini (width=${TARGET_W}, MaxPeers=${TARGET_P}, DFS+SCC)"
else
    ui_print "- Non-Qualcomm or no WCNSS_qcom_cfg.ini detected; skipping INI step"
fi

# 2. Safe SoftapOverlay RRO (only stage if target overlay + WifiResources exist)
OVL_TARGET=""
for ovl in \
    /product/overlay/SoftapOverlay/SoftapOverlay.apk \
    /vendor/overlay/SoftapOverlay/SoftapOverlay.apk
do
    if [ -f "$ovl" ]; then
        OVL_TARGET="$ovl"
        break
    fi
done

if [ -n "$OVL_TARGET" ] && [ -f "$MODPATH/common/SoftapOverlay.apk" ]; then
    cp -f "$MODPATH/common/SoftapOverlay.apk" "$MODPATH/files/SoftapOverlay.apk"
    printf '%s\n' "$OVL_TARGET" > "$MODPATH/files/overlay_target.txt"
    ui_print "- Staged SoftapOverlay (32+ clients) for $OVL_TARGET"
else
    ui_print "- Target SoftapOverlay.apk not found on ROM; relying on props/config"
fi

# 3. Verified device-specific binary patches (SHA256-guarded so incompatible models NEVER break!)
if [ -d "$MODPATH/devices/$DEV" ]; then
    if [ -f "$MODPATH/devices/$DEV/hostapd" ] && [ -f /vendor/bin/hw/hostapd ]; then
        CUR_H=$(sha256sum /vendor/bin/hw/hostapd 2>/dev/null | awk '{print $1}')
        if [ "$DEV" = "b5q" ] && { [ "$CUR_H" = "88ae9cbee8cdb2dce2bf6890acd62509f6a168726fe6116070fbfb10b504f3fa" ] || [ "$CUR_H" = "950a97c90328689811a4e23f70a855009920287007789fb0dd67bfb8569c1706" ]; }; then
            cp -f "$MODPATH/devices/$DEV/hostapd" "$MODPATH/files/hostapd"
            ui_print "- Verified & staged 160MHz Hotspot hostapd patch for $DEV"
        else
            ui_print "! Hostapd checksum mismatch ($CUR_H); skipping binary patch for safety"
        fi
    fi

    if [ -f "$MODPATH/devices/$DEV/semwifi-service.jar" ] && [ -f /system/framework/semwifi-service.jar ]; then
        CUR_J=$(sha256sum /system/framework/semwifi-service.jar 2>/dev/null | awk '{print $1}')
        if [ "$DEV" = "b5q" ] && { [ "$CUR_J" = "1ddd9180a94952de30094b62089643eee086841fcc680c91fef0e08c27dae2e2" ] || [ "$CUR_J" = "b680cf8afb85f87ccd6089d96f5d654d28a0d81e4a95ffa53770a9e1554396b5" ]; }; then
            cp -f "$MODPATH/devices/$DEV/semwifi-service.jar" "$MODPATH/files/semwifi-service.jar"
            ui_print "- Verified & staged 32-client semwifi-service.jar patch for $DEV"
        else
            ui_print "! semwifi-service.jar checksum mismatch ($CUR_J); skipping JAR patch for safety"
        fi
    fi
fi

# Preserve existing user config.conf on module upgrade
OLD_CFG="/data/adb/modules/duywifi5gfull/config.conf"
if [ -f "$OLD_CFG" ]; then
    cp -f "$OLD_CFG" "$MODPATH/config.conf"
    ui_print "- Preserved existing user config.conf"
fi

# Clean staging folders not needed at runtime
rm -rf "$MODPATH/common" "$MODPATH/devices" "$MODPATH/overlay-src" "$MODPATH/tools" 2>/dev/null

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
[ -f "$MODPATH/files/hostapd" ] && set_perm "$MODPATH/files/hostapd" 0 2000 0755

ui_print "- Installation complete. Reboot to apply!"
