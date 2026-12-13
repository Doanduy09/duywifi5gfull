#!/system/bin/sh
# Shared by the boot service and the read-only KernelSU Action.
read_value() {
    cat "$1" 2>/dev/null || printf 'unknown\n'
}
cpu_mask() {
    # Android CPU lists can contain holes. Preserve CPU 0 for other work.
    awk -F, '{
        for (i=1; i<=NF; i++) {
            if ($i !~ /^[0-9]+(-[0-9]+)?$/) exit 1
            n=split($i,a,"-"); last=n==2 ? a[2] : a[1]
            if (last+0>=31 || a[1]+0>last+0) exit 1
            for (j=a[1]+0;j<=last;j++) if (j>0) mask+=2^j
        }
        if (mask>0) printf "%x\n",mask
    }'
}
network_paths() {
    for iface in /sys/class/net/wlan* /sys/class/net/swlan* /sys/class/net/rmnet_data*; do
        [ -d "$iface" ] || continue
        case "$iface" in
            */rmnet_data0|*/wlan0) ;;
            *) case "$(read_value "$iface/operstate")" in down|lowerlayerdown) continue ;; esac ;;
        esac
        echo "$iface"
    done
}
snapshot() {
    echo "--- $(date '+%F %T') ---"
    read_value "$MODDIR/boot.log"
    for p in /sys/class/remoteproc/remoteproc*; do
        case "$(read_value "$p/name")" in
            *adsp) echo "adsp=$(read_value "$p/state") recovery=$(read_value "$p/recovery")" ;;
        esac
    done
    dumpsys thermalservice 2>/dev/null | grep -m1 'Thermal Status:'
    echo "cc=$(read_value /proc/sys/net/ipv4/tcp_congestion_control) default_qdisc=$(read_value /proc/sys/net/core/default_qdisc)"
    echo "rmem=$(read_value /proc/sys/net/ipv4/tcp_rmem) wmem=$(read_value /proc/sys/net/ipv4/tcp_wmem)"
    echo "online=$(read_value /sys/devices/system/cpu/online) psm_5G=$(settings get global psm_5G_mode 2>/dev/null)"
    echo "hotspot_setting=$(settings get secure wifi_ap_chip_maxclient 2>/dev/null) (not a tested client count)"
    cmd wifi get-country-code 2>/dev/null | grep '^Wifi Country Code = [A-Z][A-Z]$'
    for iface in $(network_paths); do
        name=${iface##*/}
        queues=$(tc qdisc show dev "$name" 2>/dev/null | awk '$1=="qdisc" {count[$2]++} END {for(k in count) printf "%s:%d ",k,count[k]}')
        masks=$(cat "$iface"/queues/rx-*/rps_cpus 2>/dev/null | sort -u | tr '\n' ' ')
        echo "$name state=$(read_value "$iface/operstate") qdisc=${queues:-unknown} rps=${masks:-unknown}"
    done
    return 0
}
