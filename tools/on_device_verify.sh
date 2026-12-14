#!/system/bin/sh
# Run on-device (adb shell su -c "sh /data/local/tmp/on_device_verify.sh")
MOD=/data/adb/modules/duywifi5gfull
echo "======== DuyWiFi5GFull on-device verify ========"
echo "device=$(getprop ro.product.model) $(getprop ro.product.device) sdk=$(getprop ro.build.version.sdk)"
echo "module=$(grep -m1 ^version= $MOD/module.prop 2>/dev/null)"
echo "cfg_cc=$(grep -m1 '^[[:space:]]*WIFI_COUNTRY=' $MOD/config.conf 2>/dev/null)"
echo "wifi_cc=$(cmd wifi get-country-code 2>/dev/null)"
echo "driver_cc=$(dumpsys wifi 2>/dev/null | grep -m1 mDriverCountryCode)"
echo "---- mounts ----"
mount | grep -E 'WCNSS_qcom_cfg|/vendor/bin/hw/hostapd|SoftapOverlay|semwifi-service' || echo "(none)"
echo "---- stamps ----"
echo "hostapd_stock_stamp=$(cat $MOD/files/hostapd.stock_sha256 2>/dev/null)"
echo "hostapd_live=$(sha256sum /vendor/bin/hw/hostapd 2>/dev/null)"
echo "hostapd_mod=$(sha256sum $MOD/files/hostapd 2>/dev/null)"
echo "semwifi_stamp=$(cat $MOD/files/semwifi-service.stock_sha256 2>/dev/null)"
echo "---- props / settings ----"
echo "maxclient=$(getprop vendor.wifiap.maxclient) chip=$(settings get secure wifi_ap_chip_maxclient)"
echo "psm=$(settings get global psm_5G_mode)"
echo "tcp=$(cat /proc/sys/net/ipv4/tcp_congestion_control) qdisc=$(cat /proc/sys/net/core/default_qdisc)"
echo "---- logs ----"
[ -f $MOD/mount_skip.log ] && cat $MOD/mount_skip.log || echo "mount_skip: empty"
[ -f $MOD/module.log ] && tail -n 20 $MOD/module.log
echo "======== done ========"
