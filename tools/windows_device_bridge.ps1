# Run on the Windows PC that has the phone on USB.
# Collects on-device module status cleanly using LF line endings for Android sh.
$ErrorActionPreference = 'Stop'
$adb = Get-Command adb -ErrorAction SilentlyContinue
if (-not $adb) {
    $sdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
    if (Test-Path $sdk) { $adb = $sdk } else { throw 'adb not found. Install Android platform-tools.' }
} else { $adb = $adb.Source }

& $adb start-server | Out-Null
$devs = & $adb devices | Select-Object -Skip 1 | Where-Object { $_ -match '\tdevice$' }
if (-not $devs) { throw 'No authorized device. Unlock phone, allow USB debugging, tap Allow.' }

Write-Host "Devices:`n$($devs -join "`n")"
$out = Join-Path $PSScriptRoot 'device_verify_out.txt'
$script = @'
#!/system/bin/sh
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
echo "ini_stamp=$(cat $MOD/files/ini.stock_sha256 2>/dev/null) ignore_cac=$(cat $MOD/files/ini.ignore_cac 2>/dev/null)"
echo "---- props ----"
echo "maxclient=$(getprop vendor.wifiap.maxclient) chip=$(settings get secure wifi_ap_chip_maxclient)"
echo "psm=$(settings get global psm_5G_mode)"
echo "tcp=$(cat /proc/sys/net/ipv4/tcp_congestion_control) qdisc=$(cat /proc/sys/net/core/default_qdisc)"
echo "---- logs ----"
[ -f $MOD/mount_skip.log ] && cat $MOD/mount_skip.log || echo "mount_skip: empty"
[ -f $MOD/module.log ] && tail -n 30 $MOD/module.log
echo "======== done ========"
'@
$tmp = Join-Path $env:TEMP 'duywifi_on_device_verify.sh'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[IO.File]::WriteAllText($tmp, ($script -replace "`r`n?", "`n") + "`n", $utf8NoBom)
& $adb push $tmp /data/local/tmp/on_device_verify.sh | Out-Null
& $adb shell "su -c 'sh /data/local/tmp/on_device_verify.sh'" | Tee-Object -FilePath $out
Write-Host "`nSaved: $out"
