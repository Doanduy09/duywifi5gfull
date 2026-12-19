#!/system/bin/sh
# [VERIFIED-GOLDEN: v1.6.0-customize-install | 2026-12-17 | DO NOT MODIFY UNLESS TARGETED]
SKIPUNZIP=0

ui_print "=========================================="
ui_print "   DuyWiFi5GFull - Universal Optimizer"
ui_print "=========================================="

mkdir -p "$MODPATH/files"

DEV=$(getprop ro.product.device)
MODEL=$(getprop ro.product.model)
HW=$(getprop ro.hardware)
SDK=$(getprop ro.build.version.sdk)
OLD_MOD="/data/adb/modules/duywifi5gfull"
ui_print "- Device: $MODEL ($DEV) | HW: $HW | SDK: $SDK"

file_sha256() {
    for tok in $(sha256sum "$1" 2>/dev/null); do
        echo "$tok"
        return 0
    done
    return 1
}

read_install_cfg() {
    local key="$1" def="$2" val=""
    if [ -f "$OLD_MOD/config.conf" ]; then
        val=$(grep -m1 "^[[:space:]]*${key}=" "$OLD_MOD/config.conf" 2>/dev/null \
            | cut -d= -f2- | cut -d'#' -f1 | tr -d '\r\n\t"'\'' ')
    fi
    if [ -z "$val" ] && [ -f "$MODPATH/config.conf" ]; then
        val=$(grep -m1 "^[[:space:]]*${key}=" "$MODPATH/config.conf" 2>/dev/null \
            | cut -d= -f2- | cut -d'#' -f1 | tr -d '\r\n\t"'\'' ')
    fi
    [ -n "$val" ] && echo "$val" || echo "$def"
}

patch_wcnss_ini() {
    local src="$1" dst="$2" ignore_cac="${3:-0}" router_max="${4:-1}"
    local cur_w target_w cur_p target_p cur_med tune_bus=1 cac_val=0 rmax_val=1 k
    cp -f "$src" "$dst" || return 1
    sed -i 's/\r$//' "$dst"

    # Strip inline '#' comments before extracting numeric values; never downgrade higher stock caps
    cur_w=$(awk -F= '/^[[:blank:]]*gVhtChannelWidth[[:blank:]]*=/{sub(/#.*/,"",$2); gsub(/[^0-9]/,"",$2); print $2; exit}' "$dst" 2>/dev/null)
    target_w=3
    [ -n "$cur_w" ] && [ "$cur_w" -gt 3 ] 2>/dev/null && target_w="$cur_w"

    cur_p=$(awk -F= '/^[[:blank:]]*gSoftApMaxPeers[[:blank:]]*=/{sub(/#.*/,"",$2); gsub(/[^0-9]/,"",$2); print $2; exit}' "$dst" 2>/dev/null)
    target_p=16
    [ -n "$cur_p" ] && [ "$cur_p" -gt 16 ] 2>/dev/null && target_p="$cur_p"

    cur_med=$(awk -F= '/^[[:blank:]]*gBusBandwidthMediumThreshold[[:blank:]]*=/{sub(/#.*/,"",$2); gsub(/[^0-9]/,"",$2); print $2; exit}' "$dst" 2>/dev/null)
    [ -n "$cur_med" ] && [ "$cur_med" -ge 1000 ] 2>/dev/null && tune_bus=0

    [ "$ignore_cac" = "1" ] && cac_val=1
    [ "$router_max" = "0" ] && rmax_val=0

    # Strip existing keys cleanly using POSIX [[:blank:]] (Toybox/BusyBox BRE safe!)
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
        discardDFSchannelforMode \
        gSoftApMaxPeers
    do
        sed -i "/^[[:blank:]]*${k}[[:blank:]]*=/d" "$dst"
    done
    if [ "$rmax_val" = "1" ]; then
        for k in \
            enable_bus_suspend_in_sap_mode \
            gRuntimePMDelay
        do
            sed -i "/^[[:blank:]]*${k}[[:blank:]]*=/d" "$dst"
        done
        if [ "$tune_bus" = "1" ]; then
            for k in \
                gBusBandwidthHighThreshold \
                gBusBandwidthMidHighThreshold \
                gBusBandwidthVeryHighThreshold
            do
                sed -i "/^[[:blank:]]*${k}[[:blank:]]*=/d" "$dst"
            done
        fi
    fi

    # Insert tuned keys ONCE before the first standalone END marker (or append at EOF if absent)
    if ! awk -v tw="$target_w" -v tp="$target_p" -v ic="$cac_val" -v rm="$rmax_val" -v tb="$tune_bus" '
        BEGIN { done_ins = 0 }
        function emit_keys() {
            print "gVhtChannelWidth=" tw
            print "gStaPrefer80MHzOver160MHz=0"
            print "gEnableDFSMasterCap=1"
            print "gEnableSAPManadatoryChanList=0"
            print "gindoor_channel_support=1"
            print "g_mark_sap_indoor_as_disable=0"
            print "gSapAllowAllChannel=1"
            print "gIgnoreCAC=" ic
            print "g_sta_sap_scc_on_dfs_chan=2"
            print "discardDFSchannelforMode=0"
            print "gSoftApMaxPeers=" tp
            if (rm == 1) {
                print "enable_bus_suspend_in_sap_mode=0"
                print "gRuntimePMDelay=2000"
                if (tb == 1) {
                    print "gBusBandwidthHighThreshold=1000"
                    print "gBusBandwidthMidHighThreshold=2500"
                    print "gBusBandwidthVeryHighThreshold=5000"
                }
            }
        }
        /^[[:blank:]]*END[[:blank:]]*$/ && !done_ins {
            emit_keys()
            done_ins = 1
        }
        { print }
        END {
            if (!done_ins) {
                emit_keys()
            }
        }
    ' "$dst" > "${dst}.tmp" || ! mv -f "${dst}.tmp" "$dst"; then
        rm -f "${dst}.tmp" "$dst" 2>/dev/null
        return 1
    fi
    PATCHED_W="$target_w"
    PATCHED_P="$target_p"
    PATCHED_CAC="$cac_val"
    PATCHED_RMAX="$rmax_val"
    return 0
}

IGNORE_CAC=$(read_install_cfg IGNORE_CAC 0)
ROUTER_MAX=$(read_install_cfg ROUTER_MAX 1)

# 1. Dynamic Qualcomm WCNSS_qcom_cfg.ini tuning (Samsung Flip3/4/5/S23/S24/S25/Fold, OnePlus, Xiaomi)
INI_SRC=""
for cand in \
    /vendor/etc/wifi/qca6490/WCNSS_qcom_cfg.ini \
    /vendor/etc/wifi/kiwi_v2/WCNSS_qcom_cfg.ini \
    /vendor/etc/wifi/peach_v2/WCNSS_qcom_cfg.ini \
    /vendor/etc/wifi/qca6390/WCNSS_qcom_cfg.ini \
    /vendor/etc/wifi/*/WCNSS_qcom_cfg.ini \
    /vendor/etc/wifi/WCNSS_qcom_cfg.ini \
    /vendor/firmware/wlan/qca_cld/kiwi_v2/WCNSS_qcom_cfg.ini \
    /vendor/firmware/wlan/qca_cld/peach_v2/WCNSS_qcom_cfg.ini \
    /vendor/firmware/wlan/qca_cld/WCNSS_qcom_cfg.ini \
    /vendor/firmware/wlan/qca_cld/*/WCNSS_qcom_cfg.ini \
    /odm/etc/wifi/kiwi_v2/WCNSS_qcom_cfg.ini \
    /odm/etc/wifi/peach_v2/WCNSS_qcom_cfg.ini \
    /odm/etc/wifi/WCNSS_qcom_cfg.ini \
    /odm/etc/wifi/*/WCNSS_qcom_cfg.ini \
    /odm/firmware/wlan/qca_cld/*/WCNSS_qcom_cfg.ini
do
    if [ -f "$cand" ]; then
        INI_SRC=$(readlink -f "$cand" 2>/dev/null || echo "$cand")
        [ -f "$INI_SRC" ] && break
        INI_SRC=""
    fi
done

if [ -n "$INI_SRC" ]; then
    ui_print "- Found Qualcomm Wi-Fi INI: $INI_SRC"
    if patch_wcnss_ini "$INI_SRC" "$MODPATH/files/WCNSS_qcom_cfg.ini" "$IGNORE_CAC" "$ROUTER_MAX"; then
        printf '%s\n' "$INI_SRC" > "$MODPATH/files/ini_target.txt"
        # Preserve original stock INI SHA across dirty updates so post-fs-data detects ROM OTA updates
        CUR_INI_SHA=$(file_sha256 "$INI_SRC")
        OLD_INI_SHA=$(head -n 1 "$OLD_MOD/files/ini.stock_sha256" 2>/dev/null)
        OLD_MOD_INI_SHA=$(file_sha256 "$OLD_MOD/files/WCNSS_qcom_cfg.ini")
        if [ -n "$OLD_INI_SHA" ] && [ -n "$OLD_MOD_INI_SHA" ] && [ "$CUR_INI_SHA" = "$OLD_MOD_INI_SHA" ]; then
            printf '%s\n' "$OLD_INI_SHA" > "$MODPATH/files/ini.stock_sha256"
        elif [ -n "$CUR_INI_SHA" ]; then
            printf '%s\n' "$CUR_INI_SHA" > "$MODPATH/files/ini.stock_sha256"
        fi
        printf '%s:%s\n' "$PATCHED_CAC" "$PATCHED_RMAX" > "$MODPATH/files/ini.flags"
        printf '%s\n' "$PATCHED_CAC" > "$MODPATH/files/ini.ignore_cac"
        ui_print "- Cloned & tuned WCNSS_qcom_cfg.ini (width=${PATCHED_W}, MaxPeers=${PATCHED_P}, IgnoreCAC=${PATCHED_CAC}, RouterMax=${PATCHED_RMAX})"
    fi
else
    if [ -f /vendor/etc/wifi/wifi.cfg ] || [ -f /vendor/firmware/wifi.cfg ]; then
        ui_print "- MediaTek Wi-Fi detected (using safe overlay, props, RPS & TCP tuning)"
    elif ls /vendor/etc/wifi/nvram_net* /vendor/firmware/scsc/* /vendor/etc/wifi/*hcf >/dev/null 2>&1; then
        ui_print "- Exynos/Broadcom Wi-Fi detected (preserving RF blobs; applying overlay, props, RPS & TCP)"
    else
        ui_print "- Non-Qualcomm Wi-Fi detected; skipping WCNSS INI step"
    fi
fi

# 2. Smart Universal SoftAP RRO:
# - Exact check for com.android.wifi.resources (avoids mismatch on Pixel com.google.android.wifi.resources)
# - On verified b5q with stock SoftapOverlay.apk: keep proven bind-mount
# - On all other Samsung (Flip3/4, S23/S24/S25, Fold, Exynos), OnePlus, Xiaomi, AOSP:
#   stage additive DuySoftapOverlay.apk (priority=999, unique package) under system/product/overlay ONLY
#   so stock OEM SoftAP features (6GHz / Wi-Fi 7 11be / Bridged Dual-Band / WPA3-SAE) are 100% preserved!
WIFI_RES_OK=0
PIXEL_WIFI_RES=0
if command -v pm >/dev/null 2>&1; then
    PM_PKGS=$(pm list packages 2>/dev/null)
    if printf '%s\n' "$PM_PKGS" | grep -Eq '^package:com\.android\.wifi\.resources$'; then
        WIFI_RES_OK=1
    elif printf '%s\n' "$PM_PKGS" | grep -Eq '^package:com\.google\.android\.wifi\.resources$'; then
        PIXEL_WIFI_RES=1
    fi
fi
if [ "$WIFI_RES_OK" = "0" ] && [ "$PIXEL_WIFI_RES" = "0" ] && [ -d /apex/com.android.wifi ]; then
    WIFI_RES_OK=1
fi

OVL_TARGET=""
if [ "$DEV" = "b5q" ]; then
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
fi

if [ "$WIFI_RES_OK" = "1" ]; then
    if [ "$DEV" = "b5q" ] && [ -n "$OVL_TARGET" ] && [ -f "$MODPATH/common/SoftapOverlay.apk" ]; then
        cp -f "$MODPATH/common/SoftapOverlay.apk" "$MODPATH/files/SoftapOverlay.apk"
        printf '%s\n' "$OVL_TARGET" > "$MODPATH/files/overlay_target.txt"
        ui_print "- Staged b5q verified SoftapOverlay (32-client) for $OVL_TARGET"
    elif [ -f "$MODPATH/common/DuySoftapOverlay.apk" ]; then
        mkdir -p "$MODPATH/system/product/overlay/DuySoftapOverlay"
        cp -f "$MODPATH/common/DuySoftapOverlay.apk" "$MODPATH/system/product/overlay/DuySoftapOverlay/DuySoftapOverlay.apk"
        ui_print "- Staged additive RRO (priority=999, preserves OEM SoftAP): /system/product/overlay/DuySoftapOverlay"
    fi
elif [ "$PIXEL_WIFI_RES" = "1" ]; then
    ui_print "- Google Pixel WifiResources detected (com.google.android.wifi.resources); skipping AOSP RRO, applying props/TCP/RPS"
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
    local dest="$1" cur="$2" old="$3" kind="$4" prev=""
    if [ "$kind" = "hostapd" ] && is_b5q_hostapd_stock "$cur"; then
        printf '%s\n' "$cur" > "$dest"
        return 0
    fi
    if [ "$kind" = "semwifi" ] && is_b5q_semwifi_stock "$cur"; then
        printf '%s\n' "$cur" > "$dest"
        return 0
    fi
    prev=$(head -n 1 "$old" 2>/dev/null)
    if [ "$kind" = "hostapd" ] && is_b5q_hostapd_stock "$prev"; then
        printf '%s\n' "$prev" > "$dest"
        return 0
    fi
    if [ "$kind" = "semwifi" ] && is_b5q_semwifi_stock "$prev"; then
        printf '%s\n' "$prev" > "$dest"
        return 0
    fi
    rm -f "$dest" 2>/dev/null
    return 0
}

if [ -d "$MODPATH/devices/$DEV" ]; then
    if [ -f "$MODPATH/devices/$DEV/hostapd" ] && [ -f /vendor/bin/hw/hostapd ]; then
        CUR_H=$(file_sha256 /vendor/bin/hw/hostapd)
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
        CUR_J=$(file_sha256 /system/framework/semwifi-service.jar)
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

# Merge existing user settings safely using awk (immune to sed special chars, quotes, tabs)
if [ -f "$OLD_MOD/config.conf" ]; then
    for cfg_k in WIFI_COUNTRY FULL_5G_NO_PSM NET_TUNING RPS_TUNE RPS_PROFILE ROUTER_MAX IGNORE_CAC; do
        cfg_v=$(grep -m1 "^[[:space:]]*${cfg_k}=" "$OLD_MOD/config.conf" 2>/dev/null \
            | cut -d= -f2- | cut -d'#' -f1 | tr -d '\r\n\t"'\'' ')
        if [ -n "$cfg_v" ]; then
            awk -v k="$cfg_k" -v v="$cfg_v" '
                BEGIN { found = 0 }
                $0 ~ "^[[:blank:]]*" k "=" {
                    print k "=" v
                    found = 1
                    next
                }
                { print }
                END { if (!found) print k "=" v }
            ' "$MODPATH/config.conf" > "$MODPATH/config.conf.tmp" && \
                mv -f "$MODPATH/config.conf.tmp" "$MODPATH/config.conf"
        fi
    done
    ui_print "- Merged existing user settings into config.conf"
fi
[ -f "$OLD_MOD/.orig_settings" ] && cp -f "$OLD_MOD/.orig_settings" "$MODPATH/.orig_settings"
[ -f "$OLD_MOD/.orig_rps" ] && cp -f "$OLD_MOD/.orig_rps" "$MODPATH/.orig_rps"

# Clean staging folders not needed at runtime
rm -rf "$MODPATH/common" "$MODPATH/devices" "$MODPATH/overlay-src" "$MODPATH/tools" 2>/dev/null

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
[ -f "$MODPATH/action.sh" ] && set_perm "$MODPATH/action.sh" 0 0 0755
[ -f "$MODPATH/uninstall.sh" ] && set_perm "$MODPATH/uninstall.sh" 0 0 0755
[ -f "$MODPATH/files/hostapd" ] && set_perm "$MODPATH/files/hostapd" 0 2000 0755

ui_print "- Installation complete. Reboot to apply!"
# [/VERIFIED-GOLDEN]
