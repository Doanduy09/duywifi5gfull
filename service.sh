#!/system/bin/sh
MODDIR=${0%/*}
umask 077
. "$MODDIR/monitor.sh" || exit 1
# Limit startup work. No restart of the radio and no polling daemon.
count=0
until [ "$(getprop sys.boot_completed)" = 1 ]; do
    count=$((count+1))
    [ "$count" -le 90 ] || exit 0
    sleep 2
done
sleep 3
[ ! -f "$MODDIR/disable" ] && [ ! -f "$MODDIR/remove" ] || exit 0
LOG="$MODDIR/module.log"
[ ! -f "$LOG" ] || mv -f "$LOG" "$MODDIR/previous.log"
exec > "$LOG" 2>&1
chmod 0600 "$LOG"
write_value() {
    [ -w "$1" ] || return 0
    [ "$(read_value "$1")" != "$2" ] || return 0
    printf '%s\n' "$2" > "$1" || echo "write_failed=$1"
}
tune_rps() {
    mask=$(cpu_mask < /sys/devices/system/cpu/online) || return 0
    [ -n "$mask" ] || return 0
    for path in $(network_paths); do
        for queue in "$path"/queues/rx-*/rps_cpus; do
            write_value "$queue" "$mask"
        done
    done
}
available=$(read_value /proc/sys/net/ipv4/tcp_available_congestion_control)
for cc in bbr3 bbr cubic; do
    case " $available " in
        *" $cc "*)
            write_value /proc/sys/net/ipv4/tcp_congestion_control "$cc"
            [ "$(read_value /proc/sys/net/ipv4/tcp_congestion_control)" = "$cc" ] && break
            ;;
    esac
done
# Respect Android's per-network buffer sizing and existing queue disciplines.
write_value /proc/sys/net/ipv4/tcp_mtu_probing 1
write_value /proc/sys/net/core/default_qdisc fq
tune_rps
snapshot
(
    sleep 30
    [ ! -f "$MODDIR/disable" ] && [ ! -f "$MODDIR/remove" ] || exit 0
    tune_rps
    snapshot
    sleep 270
    [ ! -f "$MODDIR/disable" ] && [ ! -f "$MODDIR/remove" ] || exit 0
    snapshot
) </dev/null >> "$LOG" 2>&1 &
exit 0
