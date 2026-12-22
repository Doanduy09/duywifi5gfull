#!/system/bin/sh
# [VERIFIED-GOLDEN: v1.6.0-post-fs-data | 2026-12-17 | DO NOT MODIFY UNLESS TARGETED]
case "$0" in
    */*) MODDIR=${0%/*} ;;
    *) MODDIR="." ;;
esac

DEV=$(getprop ro.product.device)
VER_CODE=$(grep -m1 '^versionCode=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2)
EARLY_NET_FILE="/dev/.duywifi5gfull_early_net"

read_cfg() {
    local key="$1" def="$2" val=""
    if [ -f "$MODDIR/config.conf" ]; then
        val=$(grep -m1 "^[[:space:]]*${key}=" "$MODDIR/config.conf" 2>/dev/null \
            | cut -d= -f2- | cut -d'#' -f1 | tr -d '\r\n\t"'\'' ')
    fi
    [ -n "$val" ] && echo "$val" || echo "$def"
}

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
    local target="$1" src="$2" ctx
    ctx=$(get_selinux_ctx "$target")
    if [ -z "$ctx" ]; then
        echo "ctx_discover_fail target=$target src=$src" >> "$MODDIR/mount_skip.log" 2>/dev/null
        return 1
    fi
    if ! chcon "$ctx" "$src" 2>/dev/null; then
        echo "chcon_fail ctx=$ctx src=$src" >> "$MODDIR/mount_skip.log" 2>/dev/null
        return 1
    fi
    return 0
}

# Symlink-aware, regex-free exact column-2 mount check on /proc/mounts
is_mounted() {
    local want real mp _
    want="$1"
    real=$(readlink -f "$want" 2>/dev/null || echo "$want")
    while read -r _ mp _; do
        if [ "$mp" = "$want" ] || [ "$mp" = "$real" ]; then
            return 0
        fi
    done < /proc/mounts 2>/dev/null
    return 1
}

file_sha256() {
    for tok in $(sha256sum "$1" 2>/dev/null); do
        echo "$tok"
        return 0
    done
    return 1
}

refresh_wcnss_ini() {
    local src="$1" dst="$2" ignore_cac="${3:-0}" router_max="${4:-1}"
    local cur_w target_w cur_p target_p cur_med tune_bus=1 cac_val=0 rmax_val=1 k
    cp -f "$src" "$dst" || return 1
    sed -i 's/\r$//' "$dst"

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
        rm -f "${dst}.tmp" 2>/dev/null
        return 1
    fi
    return 0
}

# Persistent skip/warning log (module.log is rewritten after boot_completed)
: > "$MODDIR/mount_skip.log" 2>/dev/null

# 0. Early BBR/BBRv3 + FQ (or CUBIC + fq_codel when supported) BEFORE netd/rmnet/wlan bring up interfaces
NET_TUNING=$(read_cfg NET_TUNING 1)
if [ "$NET_TUNING" = "1" ]; then
    if [ ! -f "$EARLY_NET_FILE" ]; then
        {
            printf 'ORIG_CC=%s\n' "$(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null)"
            printf 'ORIG_QDISC=%s\n' "$(cat /proc/sys/net/core/default_qdisc 2>/dev/null)"
        } > "$EARLY_NET_FILE" 2>/dev/null
    fi
    avail_cc=$(tr '\n\t' '  ' < /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null)
    bbr_set=0
    for cc in bbr3 bbr; do
        case " $avail_cc " in
            *" $cc "*)
                if echo "$cc" > /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null; then
                    echo "fq" > /proc/sys/net/core/default_qdisc 2>/dev/null
                    bbr_set=1
                    break
                fi
                ;;
        esac
    done
    if [ "$bbr_set" = "0" ] && [ "$(cat /proc/sys/net/core/default_qdisc 2>/dev/null)" = "pfifo_fast" ]; then
        echo "fq_codel" > /proc/sys/net/core/default_qdisc 2>/dev/null
    fi
fi

# 1. Qualcomm WCNSS_qcom_cfg.ini bind mount (auto-refreshes on ROM OTA, IGNORE_CAC, or ROUTER_MAX edit!)
if [ -f "$MODDIR/files/WCNSS_qcom_cfg.ini" ] && [ -f "$MODDIR/files/ini_target.txt" ]; then
    INI_TARGET=$(head -n 1 "$MODDIR/files/ini_target.txt")
    if [ -n "$INI_TARGET" ] && [ -f "$INI_TARGET" ] && ! is_mounted "$INI_TARGET"; then
        CFG_CAC=$(read_cfg IGNORE_CAC 1)
        [ "$CFG_CAC" = "1" ] || CFG_CAC=0
        CFG_RMAX=$(read_cfg ROUTER_MAX 1)
        [ "$CFG_RMAX" != "0" ] && CFG_RMAX=1
        WANT_FLAGS="${CFG_CAC}:${CFG_RMAX}"
        OLD_FLAGS=$(head -n 1 "$MODDIR/files/ini.flags" 2>/dev/null)
        LIVE_INI_SHA=$(file_sha256 "$INI_TARGET")
        EXPECT_INI_SHA=$(head -n 1 "$MODDIR/files/ini.stock_sha256" 2>/dev/null)
        NEED_INI_REFRESH=0
        if [ -n "$LIVE_INI_SHA" ] && [ "$LIVE_INI_SHA" != "$EXPECT_INI_SHA" ]; then
            NEED_INI_REFRESH=1
        fi
        if [ "$WANT_FLAGS" != "$OLD_FLAGS" ]; then
            NEED_INI_REFRESH=1
        fi
        INI_READY=1
        if [ "$NEED_INI_REFRESH" = "1" ]; then
            if refresh_wcnss_ini "$INI_TARGET" "$MODDIR/files/WCNSS_qcom_cfg.ini" "$CFG_CAC" "$CFG_RMAX"; then
                [ -n "$LIVE_INI_SHA" ] && printf '%s\n' "$LIVE_INI_SHA" > "$MODDIR/files/ini.stock_sha256"
                printf '%s\n' "$WANT_FLAGS" > "$MODDIR/files/ini.flags"
                printf '%s\n' "$CFG_CAC" > "$MODDIR/files/ini.ignore_cac"
            else
                INI_READY=0
                echo "wcnss_ini_refresh_skip target=$INI_TARGET" >> "$MODDIR/mount_skip.log" 2>/dev/null
            fi
        fi
        if [ "$INI_READY" = "1" ]; then
            chmod 0644 "$MODDIR/files/WCNSS_qcom_cfg.ini"
            if apply_ctx "$INI_TARGET" "$MODDIR/files/WCNSS_qcom_cfg.ini"; then
                mount -o bind "$MODDIR/files/WCNSS_qcom_cfg.ini" "$INI_TARGET"
            else
                echo "wcnss_ini_ctx_skip target=$INI_TARGET" >> "$MODDIR/mount_skip.log" 2>/dev/null
            fi
        fi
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

# 2. Boot-time stock SHA256 guard for b5q hostapd (stamp preferred; stock allowlist fallback)
# Gate on WIFI_COUNTRY != AUTO: b5q 160 MHz CH 36 patch fails under restrictive regdoms (e.g. VN)
# with "nl80211: kernel reports: (extension) channel is disabled" when country is left AUTO.
CFG_CC=$(read_cfg WIFI_COUNTRY US | tr 'a-z' 'A-Z')
if [ "$DEV" = "b5q" ] && [ -f "$MODDIR/files/hostapd" ] && [ -f /vendor/bin/hw/hostapd ]; then
    if [ "$CFG_CC" = "AUTO" ]; then
        echo "hostapd_skip_auto_cc" >> "$MODDIR/mount_skip.log" 2>/dev/null
    elif ! is_mounted /vendor/bin/hw/hostapd; then
        STOCK_H=$(file_sha256 /vendor/bin/hw/hostapd)
        EXPECT_H=$(head -n 1 "$MODDIR/files/hostapd.stock_sha256" 2>/dev/null)
        HOSTAPD_OK=0
        if [ -n "$EXPECT_H" ] && is_b5q_hostapd_stock "$EXPECT_H" && [ "$STOCK_H" = "$EXPECT_H" ]; then
            HOSTAPD_OK=1
        elif is_b5q_hostapd_stock "$STOCK_H"; then
            HOSTAPD_OK=1
            printf '%s\n' "$STOCK_H" > "$MODDIR/files/hostapd.stock_sha256"
        fi
        if [ "$HOSTAPD_OK" = "1" ]; then
            chown 0:2000 "$MODDIR/files/hostapd"
            chmod 0755 "$MODDIR/files/hostapd"
            if apply_ctx /vendor/bin/hw/hostapd "$MODDIR/files/hostapd"; then
                mount -o bind "$MODDIR/files/hostapd" /vendor/bin/hw/hostapd
            else
                echo "hostapd_ctx_skip" >> "$MODDIR/mount_skip.log" 2>/dev/null
            fi
        else
            echo "hostapd_skip sha=$STOCK_H expect=${EXPECT_H:-none}" >> "$MODDIR/mount_skip.log" 2>/dev/null
        fi
    fi
fi

# 3. SoftapOverlay RRO bind mount (b5q verified path) + cache version check
CACHE_DIRTY=0
CUR_STAMP=$(cat "$MODDIR/.cache_ver" 2>/dev/null)
[ "$CUR_STAMP" != "$VER_CODE" ] && CACHE_DIRTY=1

if [ -f "$MODDIR/files/SoftapOverlay.apk" ] && [ -f "$MODDIR/files/overlay_target.txt" ]; then
    OVL_TARGET=$(head -n 1 "$MODDIR/files/overlay_target.txt")
    if [ -n "$OVL_TARGET" ] && [ -f "$OVL_TARGET" ] && ! is_mounted "$OVL_TARGET"; then
        chmod 0644 "$MODDIR/files/SoftapOverlay.apk"
        if apply_ctx "$OVL_TARGET" "$MODDIR/files/SoftapOverlay.apk"; then
            if mount -o bind "$MODDIR/files/SoftapOverlay.apk" "$OVL_TARGET" && [ "$CACHE_DIRTY" = "1" ]; then
                rm -f /data/resource-cache/*SoftapOverlay*idmap 2>/dev/null
            fi
        else
            echo "overlay_ctx_skip target=$OVL_TARGET" >> "$MODDIR/mount_skip.log" 2>/dev/null
        fi
    fi
fi

# 4. Boot-time stock SHA256 guard for b5q semwifi-service.jar
if [ "$DEV" = "b5q" ] && [ -f "$MODDIR/files/semwifi-service.jar" ] && [ -f /system/framework/semwifi-service.jar ]; then
    if ! is_mounted /system/framework/semwifi-service.jar; then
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
            if apply_ctx /system/framework/semwifi-service.jar "$MODDIR/files/semwifi-service.jar"; then
                if mount -o bind "$MODDIR/files/semwifi-service.jar" /system/framework/semwifi-service.jar && [ "$CACHE_DIRTY" = "1" ]; then
                    rm -f /data/dalvik-cache/*/system@framework@semwifi-service.jar* 2>/dev/null
                fi
            else
                echo "semwifi_ctx_skip" >> "$MODDIR/mount_skip.log" 2>/dev/null
            fi
        else
            echo "semwifi_skip sha=$STOCK_J expect=${EXPECT_J:-none}" >> "$MODDIR/mount_skip.log" 2>/dev/null
            # Clear stale dalvik-cache if ROM OTA upgraded semwifi-service.jar
            rm -f /data/dalvik-cache/*/system@framework@semwifi-service.jar* 2>/dev/null
        fi
    fi
fi

# 5. Additive universal RRO (single canonical system/product/overlay path)
DUY_OVL="$MODDIR/system/product/overlay/DuySoftapOverlay/DuySoftapOverlay.apk"
if [ -f "$DUY_OVL" ]; then
    chmod 0644 "$DUY_OVL"
    chcon u:object_r:system_file:s0 "$DUY_OVL" 2>/dev/null
    if [ "$CACHE_DIRTY" = "1" ]; then
        rm -f /data/resource-cache/*SoftapOverlay*idmap /data/resource-cache/*DuySoftapOverlay*idmap 2>/dev/null
    fi
fi

if [ "$CACHE_DIRTY" = "1" ] && [ -n "$VER_CODE" ]; then
    printf '%s\n' "$VER_CODE" > "$MODDIR/.cache_ver" 2>/dev/null
fi

set_resetprop vendor.wifiap.debug.maxclient 32
set_resetprop vendor.wifiap.defaultmaxclient 32
set_resetprop vendor.wifiap.maxclient 32
if [ "$(read_cfg ROUTER_MAX 1)" != "0" ]; then
    set_resetprop vendor.wifiap.5gindoor 1
    set_resetprop vendor.wifiap.axmode 1
    set_resetprop vendor.wifiap.11acmode 1
fi
# [/VERIFIED-GOLDEN]
