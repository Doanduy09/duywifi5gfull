#!/system/bin/sh
MODDIR=${0%/*}
umask 077
# Always start from the current vendor file. Do not clone a previous module's bind mount.
prepare_wifi() {
    [ "$(getprop ro.product.device)" = b5q ] && [ "$(getprop ro.product.model)" = SM-F731B ] || return 1
    build=$(getprop ro.build.fingerprint)
    vendor=$(getprop ro.vendor.build.fingerprint)
    [ -n "$build" ] && [ -n "$vendor" ] || return 1
    [ "$(getprop ro.build.PDA)" = F731BXXS5EYI1 ] || return 1
    [ "$build" = "$(sed -n '1p' "$MODDIR/build.id")" ] &&
        [ "$vendor" = "$(sed -n '2p' "$MODDIR/build.id")" ] || return 1
    target=/vendor/etc/wifi/qca6490/WCNSS_qcom_cfg.ini
    [ -f "$target" ] && [ ! -L "$target" ] || return 1
    awk -v path="$target" '$2==path {found=1} END {exit found}' /proc/mounts || return 1
    output="$MODDIR/wifi.ini"
    # Keep stock channel eligibility, DFS and peer limits. Only adjust STA preferences.
    awk '
        /^[[:space:]]*(gVhtChannelWidth|gStaPrefer80MHzOver160MHz)[[:space:]]*=/ { next }
        /^[[:space:]]*END[[:space:]]*$/ {
            ends++
            print "gVhtChannelWidth=3"
            print "gStaPrefer80MHzOver160MHz=0"
        }
        { print }
        END { if (ends != 1) exit 1 }
    ' "$target" > "$output.tmp" || return 1
    mv -f "$output.tmp" "$output" && chmod 0644 "$output" || return 1
    chcon --reference="$target" "$output" 2>/dev/null ||
        chcon u:object_r:vendor_configs_file:s0 "$output" || return 1
    mount -o bind "$output" "$target"
}
if prepare_wifi; then
    echo "sta=vendor+width-preference" > "$MODDIR/boot.log"
else
    echo "sta=unchanged (device, firmware, existing mount or INI check)" > "$MODDIR/boot.log"
fi
exit 0
