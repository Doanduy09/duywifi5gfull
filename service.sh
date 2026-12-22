#!/system/bin/sh
# [VERIFIED-GOLDEN: v1.6.0-service-core | 2026-12-17 | DO NOT MODIFY UNLESS TARGETED]
case "$0" in
    */*) MODDIR=${0%/*} ;;
    *) MODDIR="." ;;
esac
LOG="$MODDIR/module.log"
PIDFILE="/dev/.duywifi5gfull_netmon.pid"
LOCKFILE="/dev/.duywifi5gfull.flock"
WATCH_GEN_FILE="/dev/.duywifi5gfull_watch.gen"
CC_MARKER="/dev/.duywifi5gfull_cc_forced"
ORIG_FILE="$MODDIR/.orig_settings"
ORIG_RPS_FILE="$MODDIR/.orig_rps"
ORIG_QDISC_LEDGER="$MODDIR/.orig_qdisc_ledger"
EARLY_NET_FILE="/dev/.duywifi5gfull_early_net"
OVERLAY_PKG="com.doanduy.wifi.softap.overlay"

# Bind non-watcher invocations to persistent kernel VFS flock FD 0 (close-on-exec safe on mksh/dash/bash; never unlinked)
if [ "$1" != "--watch" ] && [ "${DUYWIFI_LOCK_FD0:-0}" != "1" ] && command -v flock >/dev/null 2>&1; then
    SH_BIN_BOOT=$(command -v sh 2>/dev/null)
    [ -z "$SH_BIN_BOOT" ] && SH_BIN_BOOT="/system/bin/sh"
    DUYWIFI_LOCK_FD0=1 exec "$SH_BIN_BOOT" "$0" "$@" <>"$LOCKFILE"
fi

# Isolate Android Binder CLIs from FD 0 ($LOCKFILE): system_server rejects root tmpfs flock FD 0 under SELinux (Failed transaction 2147483646)
for _binder_cli in cmd settings dumpsys pm am svc wm content service; do
    if command -v "$_binder_cli" >/dev/null 2>&1; then
        eval "${_binder_cli}() { command ${_binder_cli} \"\$@\" </dev/null; }"
    fi
done
unset _binder_cli

read_cfg() {
    local key="$1" def="$2" val=""
    if [ -f "$MODDIR/config.conf" ]; then
        val=$(grep -m1 "^[[:space:]]*${key}=" "$MODDIR/config.conf" 2>/dev/null \
            | cut -d= -f2- | cut -d'#' -f1 | tr -d '\r\n\t"'\'' ')
    fi
    [ -n "$val" ] && echo "$val" || echo "$def"
}

WIFI_COUNTRY=$(read_cfg WIFI_COUNTRY US | tr 'a-z' 'A-Z')
case "$WIFI_COUNTRY" in
    AUTO|[A-Z][A-Z]) ;;
    *) WIFI_COUNTRY="US" ;;
esac
FULL_5G_NO_PSM=$(read_cfg FULL_5G_NO_PSM 1)
NET_TUNING=$(read_cfg NET_TUNING 1)
RPS_TUNE=$(read_cfg RPS_TUNE 1)
ROUTER_MAX=$(read_cfg ROUTER_MAX 1)
RPS_PROFILE=$(read_cfg RPS_PROFILE auto | tr 'A-Z' 'a-z')
case "$RPS_PROFILE" in
    auto|balanced|performance) ;;
    *) RPS_PROFILE="auto" ;;
esac

# Pure POSIX /proc/meminfo reader (no awk dependency; works in mksh/Toybox/BusyBox)
get_mem_kb() {
    local k v _
    while read -r k v _; do
        case "$k" in
            MemTotal:) echo "$v"; return 0 ;;
        esac
    done < /proc/meminfo 2>/dev/null
    return 1
}

set_sysctl_min() {
    local path="$1" min_val="$2" cur
    [ -w "$path" ] || return 0
    cur=$(cat "$path" 2>/dev/null)
    if [ -z "$cur" ] || [ "$cur" -lt "$min_val" ] 2>/dev/null; then
        echo "$min_val" > "$path" 2>/dev/null
    fi
}

# Pure POSIX CPU cluster RPS bitmask calculator (zero awk/libm dependency; no string-sort bug)
compute_rps_mask() {
    local profile="${1:-balanced}" c d idx onf f
    local min_f=0 max_f=0 next_f=0
    local pairs="" p pid pf mask=0 cnt=0 mid_added=0 mid_cap=0

    for c in /sys/devices/system/cpu/cpu[0-9]*/cpufreq/cpuinfo_max_freq; do
        [ -r "$c" ] || continue
        d=${c%/cpufreq/cpuinfo_max_freq}
        idx=${d##*/cpu}
        case "$idx" in
            ''|*[!0-9]*) continue ;;
        esac
        [ "$idx" -ge 31 ] && continue
        onf="/sys/devices/system/cpu/cpu${idx}/online"
        [ -r "$onf" ] && [ "$(cat "$onf" 2>/dev/null)" = "0" ] && continue
        f=$(cat "$c" 2>/dev/null | tr -dc '0-9')
        [ -z "$f" ] && continue
        pairs="$pairs ${idx}:${f}"
        if [ "$min_f" -eq 0 ] || [ "$f" -lt "$min_f" ]; then
            min_f=$f
        fi
        if [ "$f" -gt "$max_f" ]; then
            max_f=$f
        fi
    done

    if [ -z "$pairs" ]; then
        echo "06"
        return 0
    fi

    # Find lowest non-LITTLE, non-Prime frequency tier (lower-Mid cluster)
    for p in $pairs; do
        pf=${p#*:}
        if [ "$pf" -gt "$min_f" ] && [ "$pf" -lt "$max_f" ]; then
            if [ "$next_f" -eq 0 ] || [ "$pf" -lt "$next_f" ]; then
                next_f=$pf
            fi
        fi
    done

    # Pass 1: non-CPU0 LITTLE cores (freq == min_f)
    for p in $pairs; do
        pid=${p%%:*}
        pf=${p#*:}
        if [ "$pid" -gt 0 ] && [ "$pf" -eq "$min_f" ]; then
            mask=$((mask | (1 << pid)))
            cnt=$((cnt + 1))
        fi
    done

    # Pass 2: if performance mode OR device has < 2 non-CPU0 LITTLE cores (e.g. SM8650 2-LITTLE),
    # add at most 2 cores from the lowest Mid tier (never flood all Big/Prime cores!)
    if [ "$profile" = "performance" ] || [ "$cnt" -lt 2 ]; then
        mid_cap=2
        if [ "$next_f" -gt 0 ]; then
            for p in $pairs; do
                pid=${p%%:*}
                pf=${p#*:}
                if [ "$pid" -gt 0 ] && [ "$pf" -eq "$next_f" ] && [ "$mid_added" -lt "$mid_cap" ]; then
                    mask=$((mask | (1 << pid)))
                    cnt=$((cnt + 1))
                    mid_added=$((mid_added + 1))
                fi
            done
        fi
        # Fallback if only 2 frequency tiers exist (e.g. all-big-core / 2-cluster) and cnt still < 2
        if [ "$cnt" -lt 2 ] && [ "$min_f" -lt "$max_f" ]; then
            for p in $pairs; do
                pid=${p%%:*}
                pf=${p#*:}
                if [ "$pid" -gt 0 ] && [ "$pf" -gt "$min_f" ] && [ "$mid_added" -lt "$mid_cap" ]; then
                    mask=$((mask | (1 << pid)))
                    cnt=$((cnt + 1))
                    mid_added=$((mid_added + 1))
                fi
            done
        fi
    fi

    if [ "$mask" -eq 0 ]; then
        for p in $pairs; do
            pid=${p%%:*}
            [ "$pid" -gt 0 ] && mask=$((mask | (1 << pid)))
        done
    fi
    [ "$mask" -eq 0 ] && mask=6
    printf '%02x\n' "$mask"
}

snapshot_rps_once() {
    local rps="$1" key cur fc cur_fc
    key=${rps#/sys/class/net/}
    key=${key%/rps_cpus}
    [ -z "$key" ] && return 0
    if ! grep -q "^${key}=" "$ORIG_RPS_FILE" 2>/dev/null; then
        cur=$(cat "$rps" 2>/dev/null | tr -d '\r\n ')
        [ -n "$cur" ] && printf '%s=%s\n' "$key" "$cur" >> "$ORIG_RPS_FILE" 2>/dev/null
    fi
    fc="${rps%rps_cpus}rps_flow_cnt"
    if [ -r "$fc" ] && ! grep -q "^${key}:fc=" "$ORIG_RPS_FILE" 2>/dev/null; then
        cur_fc=$(cat "$fc" 2>/dev/null | tr -d '\r\n ')
        [ -n "$cur_fc" ] && printf '%s:fc=%s\n' "$key" "$cur_fc" >> "$ORIG_RPS_FILE" 2>/dev/null
    fi
}

read_orig_rps() {
    local val legacy
    val=$(grep -m1 "^${1}=" "$ORIG_RPS_FILE" 2>/dev/null | cut -d= -f2- | tr -d '\r\n ')
    if [ -z "$val" ]; then
        case "$1" in
            *:fc) ;;
            */*)
                legacy=${1%/queues/*}
                val=$(grep -m1 "^${legacy}=" "$ORIG_RPS_FILE" 2>/dev/null | cut -d= -f2- | tr -d '\r\n ')
                ;;
        esac
    fi
    printf '%s\n' "$val"
}

record_qdisc_ledger() {
    local prefix="$1" entry="$2"
    [ -n "$ORIG_QDISC_LEDGER" ] || return 1
    if grep -qF "$prefix" "$ORIG_QDISC_LEDGER" 2>/dev/null; then
        return 0
    fi
    printf '%s\n' "$entry" >> "$ORIG_QDISC_LEDGER" 2>/dev/null
}

drop_qdisc_ledger_prefix() {
    local prefix="$1" tmpf="${ORIG_QDISC_LEDGER}.drop" grc=0
    [ -n "$ORIG_QDISC_LEDGER" ] && [ -f "$ORIG_QDISC_LEDGER" ] || return 0
    : > "$tmpf" 2>/dev/null || return 1
    grep -vF "$prefix" "$ORIG_QDISC_LEDGER" > "$tmpf" 2>/dev/null || grc=$?
    if [ "$grc" -gt 1 ]; then
        rm -f "$tmpf" 2>/dev/null
        return 1
    fi
    if [ -s "$tmpf" ]; then
        mv -f "$tmpf" "$ORIG_QDISC_LEDGER" 2>/dev/null
    else
        rm -f "$tmpf" "$ORIG_QDISC_LEDGER" 2>/dev/null
    fi
}

# Topology-aware Smart Qdisc helper (FQ for BBR/BBRv3, fq_codel for CUBIC when compiled in kernel):
# - NEVER flattens or root-replaces multi-queue 'mq' (17-queue Wi-Fi WMM / 31-queue rmnet)!
# - Strictly skips interfaces when 'clsact', 'ingress', 'noqueue' (ap_br_*), or any foreign shaper (cake/htb/tbf) is present.
# - Write-ahead records exact pre-change slots in .orig_qdisc_ledger BEFORE calling tc qdisc replace.
ensure_smart_qdisc_on_iface() {
    local dev="$1" want_qd="${2:-fq}" qout _qrem _nl ql qkw qkind qhandle qwhere qparent
    local has_mq=0 root_kind="" had_prior=0
    case "$want_qd" in
        fq|fq_codel) ;;
        *) return 0 ;;
    esac
    command -v tc >/dev/null 2>&1 || return 0
    [ -d "/sys/class/net/$dev" ] || return 0
    qout=$(tc qdisc show dev "$dev" 2>/dev/null)
    [ -z "$qout" ] && return 0
    _nl=$(printf '\nx'); _nl=${_nl%x}
    # Pass 1: Zero-heredoc in-memory scan (immune to unusable TMPDIR) — skip if clsact/noqueue/foreign qdisc exists
    _qrem="${qout}${_nl}"
    while [ -n "$_qrem" ]; do
        ql="${_qrem%%"$_nl"*}"
        _qrem="${_qrem#*"$_nl"}"
        [ -z "$ql" ] && continue
        set -f; set -- $ql; set +f
        qkw="$1"
        qkind="$2"
        [ "$qkw" = "qdisc" ] || continue
        case "$qkind" in
            mq) has_mq=1 ;;
            pfifo_fast|fq|fq_codel) [ "$4" = "root" ] && root_kind="$qkind" ;;
            *) return 0 ;;
        esac
    done
    # Pass 2: Write-ahead ledger + per-leaf replacement on addressable mq leaves (or single-queue stock root)
    if [ "$has_mq" = "1" ]; then
        _qrem="${qout}${_nl}"
        while [ -n "$_qrem" ]; do
            ql="${_qrem%%"$_nl"*}"
            _qrem="${_qrem#*"$_nl"}"
            [ -z "$ql" ] && continue
            set -f; set -- $ql; set +f
            qkw="$1"
            qkind="$2"
            qhandle="$3"
            qwhere="$4"
            qparent="$5"
            [ "$qkw" = "qdisc" ] && [ "$qwhere" = "parent" ] && [ -n "$qparent" ] || continue
            if [ "$qkind" = "pfifo_fast" ] || { [ "$want_qd" = "fq" ] && [ "$qkind" = "fq_codel" ]; }; then
                case "$qparent" in
                    :*) ;;
                    *)
                        had_prior=0
                        grep -qF "${dev}|parent|${qparent}|" "$ORIG_QDISC_LEDGER" 2>/dev/null && had_prior=1
                        record_qdisc_ledger "${dev}|parent|${qparent}|" "${dev}|parent|${qparent}|${qkind}" || continue
                        if ! tc qdisc replace dev "$dev" parent "$qparent" "$want_qd" >/dev/null 2>&1; then
                            [ "$had_prior" = "0" ] && drop_qdisc_ledger_prefix "${dev}|parent|${qparent}|"
                        fi
                        ;;
                esac
            fi
        done
    else
        if [ "$root_kind" = "pfifo_fast" ] || { [ "$want_qd" = "fq" ] && [ "$root_kind" = "fq_codel" ]; }; then
            had_prior=0
            grep -qF "${dev}|root||" "$ORIG_QDISC_LEDGER" 2>/dev/null && had_prior=1
            if record_qdisc_ledger "${dev}|root||" "${dev}|root||${root_kind}"; then
                if ! tc qdisc replace dev "$dev" root "$want_qd" >/dev/null 2>&1; then
                    [ "$had_prior" = "0" ] && drop_qdisc_ledger_prefix "${dev}|root||"
                fi
            fi
        fi
    fi
}

restore_qdisc_from_ledger() {
    local l_dev l_mode l_parent l_old _nl _rem _line _r qout _qrem ql _skip _has_mq _root_k _cur_pk _restored keepf _ledger_data
    local _any_unresolved=0 _keep_err=0
    [ -f "$ORIG_QDISC_LEDGER" ] || return 0
    command -v tc >/dev/null 2>&1 || return 1
    _ledger_data=$(cat "$ORIG_QDISC_LEDGER" 2>/dev/null) || return 1
    keepf="${ORIG_QDISC_LEDGER}.keep"
    : > "$keepf" 2>/dev/null || return 1
    _nl=$(printf '\nx'); _nl=${_nl%x}
    # Pure in-memory parameter-expansion iteration: zero here-doc temp files (100% immune to broken/RO TMPDIR on mksh)
    _rem="${_ledger_data}${_nl}"
    while [ -n "$_rem" ]; do
        _line="${_rem%%"$_nl"*}"
        _rem="${_rem#*"$_nl"}"
        [ -z "$_line" ] && continue
        case "$_line" in
            *"|"*"|"*"|"*) ;;
            *) continue ;;
        esac
        l_dev="${_line%%"|"*}"; _r="${_line#*"|"}"
        l_mode="${_r%%"|"*}"; _r="${_r#*"|"}"
        l_parent="${_r%%"|"*}"; l_old="${_r#*"|"}"
        [ -n "$l_dev" ] && [ -n "$l_old" ] || continue
        _restored=0
        if [ -d "/sys/class/net/$l_dev" ]; then
            qout=$(tc qdisc show dev "$l_dev" 2>/dev/null)
            if [ -n "$qout" ]; then
                _skip=0
                _has_mq=0
                _root_k=""
                _cur_pk=""
                _qrem="${qout}${_nl}"
                while [ -n "$_qrem" ]; do
                    ql="${_qrem%%"$_nl"*}"
                    _qrem="${_qrem#*"$_nl"}"
                    [ -z "$ql" ] && continue
                    set -f; set -- $ql; set +f
                    [ "$1" = "qdisc" ] || continue
                    case "$2" in
                        mq) _has_mq=1 ;;
                        pfifo_fast|fq|fq_codel)
                            [ "$4" = "root" ] && _root_k="$2"
                            [ "$4" = "parent" ] && [ "$5" = "$l_parent" ] && _cur_pk="$2"
                            ;;
                        *) _skip=1; break ;;
                    esac
                done
                if [ "$_skip" = "0" ]; then
                    if [ "$l_mode" = "root" ] && [ "$_has_mq" = "0" ] && [ -n "$_root_k" ]; then
                        if [ "$_root_k" = "$l_old" ] || tc qdisc replace dev "$l_dev" root "$l_old" >/dev/null 2>&1; then
                            _restored=1
                        fi
                    elif [ "$l_mode" = "parent" ] && [ "$_has_mq" = "1" ] && [ -n "$l_parent" ] && [ -n "$_cur_pk" ]; then
                        if [ "$_cur_pk" = "$l_old" ] || tc qdisc replace dev "$l_dev" parent "$l_parent" "$l_old" >/dev/null 2>&1; then
                            _restored=1
                        fi
                    fi
                fi
            fi
        fi
        if [ "$_restored" != "1" ]; then
            _any_unresolved=1
            if ! printf '%s|%s|%s|%s\n' "$l_dev" "$l_mode" "$l_parent" "$l_old" >> "$keepf" 2>/dev/null; then
                _keep_err=1
            fi
        fi
    done
    if [ "$_keep_err" = "1" ]; then
        rm -f "$keepf" 2>/dev/null
        return 1
    elif [ "$_any_unresolved" = "1" ]; then
        mv -f "$keepf" "$ORIG_QDISC_LEDGER" 2>/dev/null || return 1
    else
        rm -f "$keepf" "$ORIG_QDISC_LEDGER" 2>/dev/null
    fi
}

ensure_fq_on_iface() {
    ensure_smart_qdisc_on_iface "$1" fq
}

apply_smart_qdisc_on_ifaces() {
    local want_qd="${1:-fq}" dev
    case "$want_qd" in
        fq|fq_codel) ;;
        *) return 0 ;;
    esac
    command -v tc >/dev/null 2>&1 || return 0
    for dev in /sys/class/net/rmnet* /sys/class/net/v4-rmnet* /sys/class/net/ccmni* /sys/class/net/v4-ccmni* \
               /sys/class/net/wlan* /sys/class/net/swlan* /sys/class/net/ap* /sys/class/net/rndis* \
               /sys/class/net/ncm*; do
        [ -d "$dev" ] || continue
        ensure_smart_qdisc_on_iface "${dev#/sys/class/net/}" "$want_qd"
    done
}

apply_fq_on_ifaces() {
    apply_smart_qdisc_on_ifaces fq
}

# Detect if Mobile Hotspot or USB Tethering is actively UP (drives RPS_PROFILE=auto gearshift)
is_tether_active() {
    local d st
    for d in /sys/class/net/swlan* /sys/class/net/ap_br_* /sys/class/net/ap[0-9]* /sys/class/net/wlan[1-9]* \
             /sys/class/net/rndis* /sys/class/net/ncm*; do
        [ -d "$d" ] || continue
        st=$(cat "$d/operstate" 2>/dev/null)
        [ "$st" = "up" ] && return 0
        if [ "$st" = "unknown" ] && [ "$(cat "$d/carrier" 2>/dev/null)" = "1" ]; then
            return 0
        fi
    done
    return 1
}

select_active_rps_mask() {
    local bal="$1" perf="$2"
    case "$RPS_PROFILE" in
        performance) echo "$perf" ;;
        balanced) echo "$bal" ;;
        auto)
            if is_tether_active; then
                echo "$perf"
            else
                echo "$bal"
            fi
            ;;
    esac
}

apply_rps_on_iface() {
    local dev="$1" rps_mask="$2" rps cur fc cur_fc
    [ "$RPS_TUNE" = "1" ] && [ -n "$rps_mask" ] || return 0
    for rps in /sys/class/net/"$dev"/queues/rx-*/rps_cpus; do
        [ -w "$rps" ] || continue
        snapshot_rps_once "$rps"
        cur=$(cat "$rps" 2>/dev/null)
        [ "$cur" != "$rps_mask" ] && echo "$rps_mask" > "$rps" 2>/dev/null
        if [ "$ROUTER_MAX" = "1" ]; then
            fc="${rps%rps_cpus}rps_flow_cnt"
            if [ -w "$fc" ]; then
                cur_fc=$(cat "$fc" 2>/dev/null)
                [ -z "$cur_fc" ] || [ "$cur_fc" -lt 4096 ] 2>/dev/null && echo "4096" > "$fc" 2>/dev/null
            fi
        fi
    done
}

apply_net_tuning() {
    local rps_mask="$1" mem_kb="$2" avail_cc cc cc_is_bbr=0 cur_qd rps key orig_v cur fc cur_fc
    if [ "$NET_TUNING" = "1" ]; then
        avail_cc=$(tr '\n\t' '  ' < /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null)
        for cc in bbr3 bbr; do
            case " $avail_cc " in
                *" $cc "*)
                    if echo "$cc" > /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null; then
                        cc_is_bbr=1
                        break
                    fi
                    ;;
            esac
        done
        # Only force fq when BBR/BBRv3 is actually active; upgrade CUBIC live queues to fq_codel when kernel supports it!
        if [ "$cc_is_bbr" = "1" ]; then
            echo "fq" > /proc/sys/net/core/default_qdisc 2>/dev/null
        else
            cur_qd=$(cat /proc/sys/net/core/default_qdisc 2>/dev/null)
            if [ "$cur_qd" = "pfifo_fast" ]; then
                echo "fq_codel" > /proc/sys/net/core/default_qdisc 2>/dev/null
            fi
        fi
        cur_qd=$(cat /proc/sys/net/core/default_qdisc 2>/dev/null)
        if [ "$cur_qd" = "fq" ] || [ "$cur_qd" = "fq_codel" ]; then
            apply_smart_qdisc_on_ifaces "$cur_qd"
        fi

        if [ -n "$mem_kb" ] && [ "$mem_kb" -ge 6291456 ] 2>/dev/null; then
            set_sysctl_min /proc/sys/net/core/rmem_max 16777216
            set_sysctl_min /proc/sys/net/core/wmem_max 8388608
            echo "4096 262144 16777216" > /proc/sys/net/ipv4/tcp_rmem 2>/dev/null
            echo "4096 131072 8388608" > /proc/sys/net/ipv4/tcp_wmem 2>/dev/null
        else
            set_sysctl_min /proc/sys/net/core/rmem_max 8388608
            set_sysctl_min /proc/sys/net/core/wmem_max 4194304
            echo "4096 131072 8388608" > /proc/sys/net/ipv4/tcp_rmem 2>/dev/null
            echo "4096 65536 4194304" > /proc/sys/net/ipv4/tcp_wmem 2>/dev/null
        fi
        set_sysctl_min /proc/sys/net/core/netdev_max_backlog 5000
        echo "131072" > /proc/sys/net/ipv4/tcp_notsent_lowat 2>/dev/null
        echo "1" > /proc/sys/net/ipv4/tcp_fastopen 2>/dev/null
        echo "1" > /proc/sys/net/ipv4/tcp_window_scaling 2>/dev/null
        echo "1" > /proc/sys/net/ipv4/tcp_mtu_probing 2>/dev/null
        echo "0" > /proc/sys/net/ipv4/tcp_slow_start_after_idle 2>/dev/null

        # Router-Max UDP/QUIC/Hysteria2/WireGuard + NAPI + Conntrack + Loopback TW Reuse (Red-Team verified)
        if [ "$ROUTER_MAX" = "1" ]; then
            set_sysctl_min /proc/sys/net/core/optmem_max 65536
            set_sysctl_min /proc/sys/net/ipv4/udp_rmem_min 16384
            set_sysctl_min /proc/sys/net/ipv4/udp_wmem_min 16384
            set_sysctl_min /proc/sys/net/core/netdev_budget 600
            set_sysctl_min /proc/sys/net/netfilter/nf_conntrack_max 65536
            [ -w /proc/sys/net/ipv4/tcp_tw_reuse ] && echo "2" > /proc/sys/net/ipv4/tcp_tw_reuse 2>/dev/null
        elif [ -f "$ORIG_FILE" ]; then
            for _rp in \
                "ORIG_OPTMEM:/proc/sys/net/core/optmem_max" \
                "ORIG_UDP_R:/proc/sys/net/ipv4/udp_rmem_min" \
                "ORIG_UDP_W:/proc/sys/net/ipv4/udp_wmem_min" \
                "ORIG_BUDGET:/proc/sys/net/core/netdev_budget" \
                "ORIG_CONNTRACK:/proc/sys/net/netfilter/nf_conntrack_max" \
                "ORIG_TW:/proc/sys/net/ipv4/tcp_tw_reuse"
            do
                _rv=$(grep -m1 "^${_rp%%:*}=" "$ORIG_FILE" 2>/dev/null | cut -d= -f2- | tr -d '\r\n')
                [ -n "$_rv" ] && [ -w "${_rp#*:}" ] && echo "$_rv" > "${_rp#*:}" 2>/dev/null
            done
        fi
    fi

    if [ "$RPS_TUNE" = "1" ] && [ -n "$rps_mask" ]; then
        if [ "$ROUTER_MAX" = "1" ]; then
            set_sysctl_min /proc/sys/net/core/rps_sock_flow_entries 32768
        fi
        for rps in \
            /sys/class/net/rmnet*/queues/rx-*/rps_cpus \
            /sys/class/net/v4-rmnet*/queues/rx-*/rps_cpus \
            /sys/class/net/ccmni*/queues/rx-*/rps_cpus \
            /sys/class/net/v4-ccmni*/queues/rx-*/rps_cpus \
            /sys/class/net/wlan*/queues/rx-*/rps_cpus \
            /sys/class/net/swlan*/queues/rx-*/rps_cpus \
            /sys/class/net/ap*/queues/rx-*/rps_cpus \
            /sys/class/net/rndis*/queues/rx-*/rps_cpus \
            /sys/class/net/ncm*/queues/rx-*/rps_cpus
        do
            [ -w "$rps" ] || continue
            snapshot_rps_once "$rps"
            cur=$(cat "$rps" 2>/dev/null)
            [ "$cur" != "$rps_mask" ] && echo "$rps_mask" > "$rps" 2>/dev/null
            if [ "$ROUTER_MAX" = "1" ]; then
                fc="${rps%rps_cpus}rps_flow_cnt"
                if [ -w "$fc" ]; then
                    cur_fc=$(cat "$fc" 2>/dev/null)
                    [ -z "$cur_fc" ] || [ "$cur_fc" -lt 4096 ] 2>/dev/null && echo "4096" > "$fc" 2>/dev/null
                fi
            fi
        done
    elif [ "$RPS_TUNE" = "0" ]; then
        cur=$(read_orig ORIG_RFS_GLOBAL)
        [ -w /proc/sys/net/core/rps_sock_flow_entries ] && echo "${cur:-0}" > /proc/sys/net/core/rps_sock_flow_entries 2>/dev/null
        for rps in \
            /sys/class/net/rmnet*/queues/rx-*/rps_cpus \
            /sys/class/net/v4-rmnet*/queues/rx-*/rps_cpus \
            /sys/class/net/ccmni*/queues/rx-*/rps_cpus \
            /sys/class/net/v4-ccmni*/queues/rx-*/rps_cpus \
            /sys/class/net/wlan*/queues/rx-*/rps_cpus \
            /sys/class/net/swlan*/queues/rx-*/rps_cpus \
            /sys/class/net/ap*/queues/rx-*/rps_cpus \
            /sys/class/net/rndis*/queues/rx-*/rps_cpus \
            /sys/class/net/ncm*/queues/rx-*/rps_cpus
        do
            [ -w "$rps" ] || continue
            key=${rps#/sys/class/net/}
            key=${key%/rps_cpus}
            orig_v=$(read_orig_rps "$key")
            [ -z "$orig_v" ] && orig_v="00"
            echo "$orig_v" > "$rps" 2>/dev/null
            fc="${rps%rps_cpus}rps_flow_cnt"
            if [ -w "$fc" ]; then
                orig_fc=$(read_orig_rps "${key}:fc")
                echo "${orig_fc:-0}" > "$fc" 2>/dev/null
            fi
        done
    fi
}

read_orig() {
    grep -m1 "^${1}=" "$ORIG_FILE" 2>/dev/null | cut -d= -f2- | tr -d '\r\n'
}

snapshot_orig_net() {
    local cur_cc cur_qd
    grep -q '^ORIG_CC=' "$ORIG_FILE" 2>/dev/null && return 0
    # Prefer pre-module values captured in post-fs-data.sh before early BBR/FQ activation
    cur_cc=""
    cur_qd=""
    if [ -f "$EARLY_NET_FILE" ]; then
        cur_cc=$(grep -m1 '^ORIG_CC=' "$EARLY_NET_FILE" 2>/dev/null | cut -d= -f2- | tr -d '\r\n')
        cur_qd=$(grep -m1 '^ORIG_QDISC=' "$EARLY_NET_FILE" 2>/dev/null | cut -d= -f2- | tr -d '\r\n')
    fi
    [ -z "$cur_cc" ] && cur_cc=$(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null)
    [ -z "$cur_qd" ] && cur_qd=$(cat /proc/sys/net/core/default_qdisc 2>/dev/null)
    {
        printf 'ORIG_CC=%s\n' "${cur_cc:-cubic}"
        printf 'ORIG_QDISC=%s\n' "$cur_qd"
        printf 'ORIG_RMEM_MAX=%s\n' "$(cat /proc/sys/net/core/rmem_max 2>/dev/null)"
        printf 'ORIG_WMEM_MAX=%s\n' "$(cat /proc/sys/net/core/wmem_max 2>/dev/null)"
        printf 'ORIG_RMEM=%s\n' "$(cat /proc/sys/net/ipv4/tcp_rmem 2>/dev/null)"
        printf 'ORIG_WMEM=%s\n' "$(cat /proc/sys/net/ipv4/tcp_wmem 2>/dev/null)"
        printf 'ORIG_BACKLOG=%s\n' "$(cat /proc/sys/net/core/netdev_max_backlog 2>/dev/null)"
        printf 'ORIG_NOTSENT=%s\n' "$(cat /proc/sys/net/ipv4/tcp_notsent_lowat 2>/dev/null)"
        printf 'ORIG_TFO=%s\n' "$(cat /proc/sys/net/ipv4/tcp_fastopen 2>/dev/null)"
        printf 'ORIG_WS=%s\n' "$(cat /proc/sys/net/ipv4/tcp_window_scaling 2>/dev/null)"
        printf 'ORIG_MTU=%s\n' "$(cat /proc/sys/net/ipv4/tcp_mtu_probing 2>/dev/null)"
        printf 'ORIG_SSAI=%s\n' "$(cat /proc/sys/net/ipv4/tcp_slow_start_after_idle 2>/dev/null)"
        printf 'ORIG_OPTMEM=%s\n' "$(cat /proc/sys/net/core/optmem_max 2>/dev/null)"
        printf 'ORIG_UDP_R=%s\n' "$(cat /proc/sys/net/ipv4/udp_rmem_min 2>/dev/null)"
        printf 'ORIG_UDP_W=%s\n' "$(cat /proc/sys/net/ipv4/udp_wmem_min 2>/dev/null)"
        printf 'ORIG_BUDGET=%s\n' "$(cat /proc/sys/net/core/netdev_budget 2>/dev/null)"
        printf 'ORIG_CONNTRACK=%s\n' "$(cat /proc/sys/net/netfilter/nf_conntrack_max 2>/dev/null)"
        printf 'ORIG_TW=%s\n' "$(cat /proc/sys/net/ipv4/tcp_tw_reuse 2>/dev/null)"
        printf 'ORIG_RFS_GLOBAL=%s\n' "$(cat /proc/sys/net/core/rps_sock_flow_entries 2>/dev/null)"
    } >> "$ORIG_FILE" 2>/dev/null
}

restore_net_tuning() {
    local v rps key orig_v orig_fc fc
    if [ -f "$ORIG_FILE" ]; then
        for pair in \
            "ORIG_CC:/proc/sys/net/ipv4/tcp_congestion_control" \
            "ORIG_QDISC:/proc/sys/net/core/default_qdisc" \
            "ORIG_RMEM_MAX:/proc/sys/net/core/rmem_max" \
            "ORIG_WMEM_MAX:/proc/sys/net/core/wmem_max" \
            "ORIG_RMEM:/proc/sys/net/ipv4/tcp_rmem" \
            "ORIG_WMEM:/proc/sys/net/ipv4/tcp_wmem" \
            "ORIG_BACKLOG:/proc/sys/net/core/netdev_max_backlog" \
            "ORIG_NOTSENT:/proc/sys/net/ipv4/tcp_notsent_lowat" \
            "ORIG_TFO:/proc/sys/net/ipv4/tcp_fastopen" \
            "ORIG_WS:/proc/sys/net/ipv4/tcp_window_scaling" \
            "ORIG_MTU:/proc/sys/net/ipv4/tcp_mtu_probing" \
            "ORIG_SSAI:/proc/sys/net/ipv4/tcp_slow_start_after_idle" \
            "ORIG_OPTMEM:/proc/sys/net/core/optmem_max" \
            "ORIG_UDP_R:/proc/sys/net/ipv4/udp_rmem_min" \
            "ORIG_UDP_W:/proc/sys/net/ipv4/udp_wmem_min" \
            "ORIG_BUDGET:/proc/sys/net/core/netdev_budget" \
            "ORIG_CONNTRACK:/proc/sys/net/netfilter/nf_conntrack_max" \
            "ORIG_TW:/proc/sys/net/ipv4/tcp_tw_reuse"
        do
            v=$(read_orig "${pair%%:*}")
            [ -n "$v" ] && [ -w "${pair#*:}" ] && echo "$v" > "${pair#*:}" 2>/dev/null
        done
    fi
    restore_qdisc_from_ledger
    if [ "$1" = "with_rps" ] || [ "$RPS_TUNE" = "0" ]; then
        v=$(read_orig ORIG_RFS_GLOBAL)
        [ -w /proc/sys/net/core/rps_sock_flow_entries ] && echo "${v:-0}" > /proc/sys/net/core/rps_sock_flow_entries 2>/dev/null
        for rps in \
            /sys/class/net/rmnet*/queues/rx-*/rps_cpus \
            /sys/class/net/v4-rmnet*/queues/rx-*/rps_cpus \
            /sys/class/net/ccmni*/queues/rx-*/rps_cpus \
            /sys/class/net/v4-ccmni*/queues/rx-*/rps_cpus \
            /sys/class/net/wlan*/queues/rx-*/rps_cpus \
            /sys/class/net/swlan*/queues/rx-*/rps_cpus \
            /sys/class/net/ap*/queues/rx-*/rps_cpus \
            /sys/class/net/rndis*/queues/rx-*/rps_cpus \
            /sys/class/net/ncm*/queues/rx-*/rps_cpus
        do
            [ -w "$rps" ] || continue
            key=${rps#/sys/class/net/}
            key=${key%/rps_cpus}
            orig_v=$(read_orig_rps "$key")
            [ -z "$orig_v" ] && orig_v="00"
            echo "$orig_v" > "$rps" 2>/dev/null
            fc="${rps%rps_cpus}rps_flow_cnt"
            if [ -w "$fc" ]; then
                orig_fc=$(read_orig_rps "${key}:fc")
                echo "${orig_fc:-0}" > "$fc" 2>/dev/null
            fi
        done
    fi
}

stop_watcher() {
    local old_pid p _cmd
    # Invalidate active watcher generation token FIRST under exclusive flock so even a pre-exec forked child exits immediately
    rm -f "$WATCH_GEN_FILE" 2>/dev/null
    if [ -f "$PIDFILE" ]; then
        old_pid=$(cat "$PIDFILE" 2>/dev/null | tr -dc '0-9')
        if [ -n "$old_pid" ] && [ -r "/proc/$old_pid/cmdline" ] && grep -q "service.sh" "/proc/$old_pid/cmdline" 2>/dev/null; then
            # Kill children BEFORE parent AND kill the entire setsid process group to prevent PPID=1 orphans
            pkill -P "$old_pid" 2>/dev/null
            kill -TERM -"$old_pid" 2>/dev/null
            kill "$old_pid" 2>/dev/null
            if [ -d "/proc/$old_pid" ]; then
                sleep 1
                pkill -9 -P "$old_pid" 2>/dev/null
                kill -9 -"$old_pid" 2>/dev/null
                kill -9 "$old_pid" 2>/dev/null
            fi
        fi
        rm -f "$PIDFILE" 2>/dev/null
    fi
    # Sweep /proc directly for any PIDFILE-less watcher (e.g. if parent exited on SIGTERM before writing $!)
    for p in /proc/[0-9]*/cmdline; do
        [ -r "$p" ] || continue
        _cmd=$(tr '\0' ' ' < "$p" 2>/dev/null)
        case "$_cmd" in
            *"duywifi5gfull/service.sh --watch"*|*"service.sh --watch"*)
                old_pid=${p#/proc/}
                old_pid=${old_pid%/cmdline}
                [ "$old_pid" = "$$" ] && continue
                pkill -P "$old_pid" 2>/dev/null
                kill -TERM -"$old_pid" 2>/dev/null
                kill "$old_pid" 2>/dev/null
                if [ -d "/proc/$old_pid" ]; then
                    sleep 1
                    pkill -9 -P "$old_pid" 2>/dev/null
                    kill -9 -"$old_pid" 2>/dev/null
                    kill -9 "$old_pid" 2>/dev/null
                fi
                ;;
        esac
    done
    rm -f "$MODDIR/.netmon.pid" 2>/dev/null
}

# Kernel VFS advisory flock on FD 0: never manually unlocked before process exit; INT/TERM exit immediately so critical section can never overlap
acquire_lock() {
    local tries=0
    command -v flock >/dev/null 2>&1 || return 1
    while ! flock -x -n 0 2>/dev/null; do
        tries=$((tries + 1))
        if [ "$tries" -ge 20 ]; then
            return 1
        fi
        sleep 1
    done
    return 0
}

if [ "$1" = "--restore-net" ]; then
    acquire_lock || exit 1
    trap 'exit 130' INT
    trap 'exit 143' TERM
    stop_watcher
    restore_net_tuning with_rps
    exit 0
fi

# Watcher sub-mode: ultra-low-CPU event-driven netlink monitor with generation-token, flock-serialized tuning & interruptible wait
if [ "$1" = "--watch" ]; then
    LOOP_PID=""
    _WSP=""
    _CLEANED=0
    W_SELF="$$"
    SH_W=$(command -v sh 2>/dev/null)
    [ -z "$SH_W" ] && SH_W="/system/bin/sh"
    kill_children_of() {
        local _p="$1" _st _s _cp _rest
        [ -n "$_p" ] || return 0
        if command -v pkill >/dev/null 2>&1; then
            pkill -P "$_p" 2>/dev/null
        else
            for _st in /proc/[0-9]*/stat; do
                [ -r "$_st" ] || continue
                IFS= read -r _s < "$_st" 2>/dev/null || [ -n "$_s" ] || continue
                _cp=${_s%%" ("*}
                _rest=${_s##*") "}
                set -f; set -- $_rest; set +f
                [ "$2" = "$_p" ] && [ "$_cp" != "$$" ] && kill -TERM "$_cp" 2>/dev/null
            done
        fi
    }
    cleanup_watch() {
        [ "$_CLEANED" = "1" ] && return 0
        _CLEANED=1
        [ -n "$_WSP" ] && kill -TERM "$_WSP" 2>/dev/null
        [ -n "$LOOP_PID" ] && kill_children_of "$LOOP_PID"
        [ -n "$LOOP_PID" ] && kill -TERM "$LOOP_PID" 2>/dev/null
        kill_children_of "$$"
    }
    trap '' HUP
    trap 'cleanup_watch' EXIT
    trap 'exit 0' INT TERM
    BAL_MASK="$2"
    PERF_MASK="$3"
    MEM_KB="$4"
    WATCH_DELAY="${5:-20}"
    WATCH_TOKEN="$6"
    watch_still_valid() {
        [ -n "$WATCH_TOKEN" ] && [ -r "$WATCH_GEN_FILE" ] || return 1
        printf '%s\n' "$WATCH_TOKEN" | cmp -s - "$WATCH_GEN_FILE" 2>/dev/null
    }
    acquire_watch_flock() {
        local wt=0
        while ! flock -x -n 0 2>/dev/null; do
            watch_still_valid || return 10
            wt=$((wt + 1))
            [ "$wt" -ge 25 ] && return 1
            sleep 1
        done
        watch_still_valid || return 10
        return 0
    }
    watch_still_valid || exit 0
    (
        acquire_watch_flock || exit 1
        printf '%s\n' "$$" > "$PIDFILE" 2>/dev/null || exit 1
    ) <>"$LOCKFILE" || exit 0
    watch_still_valid || exit 0
    [ -z "$MEM_KB" ] && MEM_KB=$(get_mem_kb)
    [ -z "$BAL_MASK" ] && BAL_MASK="06"
    [ -z "$PERF_MASK" ] && PERF_MASK="$BAL_MASK"
    _wd=0
    while [ "$WATCH_DELAY" -gt 0 ] 2>/dev/null && [ "$_wd" -lt "$WATCH_DELAY" ]; do
        watch_still_valid || exit 0
        sleep 1 &
        _WSP=$!
        wait "$_WSP" 2>/dev/null
        _WSP=""
        _wd=$((_wd + 1))
    done
    watch_still_valid || exit 0
    CUR_RPS_MASK=$(select_active_rps_mask "$BAL_MASK" "$PERF_MASK")
    (
        acquire_watch_flock || exit $?
        apply_net_tuning "$CUR_RPS_MASK" "$MEM_KB"
    ) <>"$LOCKFILE"
    [ "$?" -eq 10 ] && exit 0
    WANT_CC=$(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null)
    if command -v ip >/dev/null 2>&1; then
        while watch_still_valid; do
            (
                SUB_PID=$("$SH_W" -c 'echo $PPID' 2>/dev/null)
                stop_watch_loop() {
                    [ -n "$SUB_PID" ] && kill_children_of "$SUB_PID"
                    [ -n "$SUB_PID" ] && kill -TERM "$SUB_PID" 2>/dev/null
                    kill -TERM "$W_SELF" 2>/dev/null
                    exit 0
                }
                last_ts=0
                last_cell_cc_ts=0
                ip monitor link 2>/dev/null | while IFS= read -r line; do
                    watch_still_valid || stop_watch_loop
                    # Ignore link-layer detail lines; handle tether DOWN/Deleted only for auto-RPS downshift
                    case "$line" in
                        *"link/"*) continue ;;
                    esac
                    is_down=0
                    case "$line" in
                        Deleted*|*"NO-CARRIER"*|*" state DOWN "*) is_down=1 ;;
                    esac
                    if [ "$is_down" = "1" ]; then
                        # In RPS_PROFILE=auto, downshift from PERF_MASK -> BAL_MASK cleanly when tether turns off
                        if [ "$RPS_PROFILE" = "auto" ] && [ "$CUR_RPS_MASK" != "$BAL_MASK" ]; then
                            case "$line" in
                                *swlan*|*ap_br_*|*ap[0-9]*|*wlan[1-9]*|*rndis*|*ncm*)
                                    if ! is_tether_active; then
                                        CUR_RPS_MASK="$BAL_MASK"
                                        (
                                            flock -x -n 0 2>/dev/null || exit 0
                                            watch_still_valid || exit 10
                                            apply_net_tuning "$CUR_RPS_MASK" "$MEM_KB"
                                        ) <>"$LOCKFILE"
                                        [ "$?" -eq 10 ] && stop_watch_loop
                                    fi
                                    ;;
                            esac
                        fi
                        continue
                    fi
                    # Only react to genuine link-up events
                    case "$line" in
                        *"LOWER_UP"*|*" state UP "*|*"POINTOPOINT"*"UP"*) ;;
                        *) continue ;;
                    esac
                    set -- $line
                    iface=${2%:}
                    iface=${iface%@*}
                    tag=""
                    case "$iface" in
                        rmnet*|v4-rmnet*|ccmni*|v4-ccmni*) tag="cell" ;;
                        swlan*|ap[0-9]*|ap_br_*|wlan[1-9]*) tag="swlan" ;;
                        wlan0) tag="wlan" ;;
                        rndis*|ncm*) tag="usb" ;;
                        tun*|ppp*) tag="vpn" ;;
                    esac
                    [ -z "$tag" ] && continue
                    # Fast-path per-interface tuning runs IMMEDIATELY on every link-up under non-blocking flock + generation check
                    if [ "$tag" != "vpn" ]; then
                        (
                            flock -x -n 0 2>/dev/null || exit 0
                            watch_still_valid || exit 10
                            apply_rps_on_iface "$iface" "$CUR_RPS_MASK"
                            if [ "$NET_TUNING" = "1" ]; then
                                LIVE_DEF_QD=$(cat /proc/sys/net/core/default_qdisc 2>/dev/null)
                                if [ "$LIVE_DEF_QD" = "fq" ] || [ "$LIVE_DEF_QD" = "fq_codel" ]; then
                                    ensure_smart_qdisc_on_iface "$iface" "$LIVE_DEF_QD"
                                    [ "$tag" = "cell" ] && ensure_smart_qdisc_on_iface "rmnet_ipa0" "$LIVE_DEF_QD"
                                fi
                            fi
                        ) <>"$LOCKFILE"
                        [ "$?" -eq 10 ] && stop_watch_loop
                    fi
                    now_ts=$(date +%s 2>/dev/null)
                    # Global 2s cooldown rate-limits cluster gearshift, sysctl drift checks & Wi-Fi Country Code IPC
                    if [ -z "$now_ts" ] || [ $((now_ts - last_ts)) -ge 2 ]; then
                        [ -n "$now_ts" ] && last_ts=$now_ts
                        NEW_RPS_MASK=$(select_active_rps_mask "$BAL_MASK" "$PERF_MASK")
                        if [ "$NEW_RPS_MASK" != "$CUR_RPS_MASK" ]; then
                            CUR_RPS_MASK="$NEW_RPS_MASK"
                            (
                                flock -x -n 0 2>/dev/null || exit 0
                                watch_still_valid || exit 10
                                apply_net_tuning "$CUR_RPS_MASK" "$MEM_KB"
                            ) <>"$LOCKFILE"
                            [ "$?" -eq 10 ] && stop_watch_loop
                        elif [ "$NET_TUNING" = "1" ]; then
                            cur_cc=$(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null)
                            cur_ns=$(cat /proc/sys/net/ipv4/tcp_notsent_lowat 2>/dev/null)
                            if [ -n "$WANT_CC" ] && { [ "$cur_cc" != "$WANT_CC" ] || [ "$cur_ns" != "131072" ]; }; then
                                (
                                    flock -x -n 0 2>/dev/null || exit 0
                                    watch_still_valid || exit 10
                                    apply_net_tuning "$CUR_RPS_MASK" "$MEM_KB"
                                ) <>"$LOCKFILE"
                                [ "$?" -eq 10 ] && stop_watch_loop
                            fi
                        fi
                        # Re-enforce Country Code on STA/SoftAP up OR cellular reconnect (rate-limited 30s for cell)
                        if [ "$WIFI_COUNTRY" != "AUTO" ]; then
                            do_cc=0
                            case "$tag" in
                                wlan|swlan) do_cc=1 ;;
                                cell)
                                    if [ -z "$now_ts" ] || [ $((now_ts - last_cell_cc_ts)) -ge 30 ]; then
                                        [ -n "$now_ts" ] && last_cell_cc_ts=$now_ts
                                        do_cc=1
                                    fi
                                    ;;
                            esac
                            if [ "$do_cc" = "1" ]; then
                                (
                                    flock -x -n 0 2>/dev/null || exit 0
                                    watch_still_valid || exit 10
                                    cur_wcc=$(cmd wifi get-country-code 2>/dev/null)
                                    case "$cur_wcc" in
                                        *"= $WIFI_COUNTRY"*) ;;
                                        *)
                                            cmd wifi force-country-code enabled "$WIFI_COUNTRY" >/dev/null 2>&1
                                            touch "$CC_MARKER" 2>/dev/null
                                            ;;
                                    esac
                                ) <>"$LOCKFILE"
                                [ "$?" -eq 10 ] && stop_watch_loop
                            fi
                        fi
                    fi
                done
            ) &
            LOOP_PID=$!
            while kill -0 "$LOOP_PID" 2>/dev/null; do
                if ! watch_still_valid; then
                    cleanup_watch
                    wait "$LOOP_PID" 2>/dev/null
                    LOOP_PID=""
                    exit 0
                fi
                sleep 1 &
                _WSP=$!
                wait "$_WSP" 2>/dev/null
                _WSP=""
            done
            wait "$LOOP_PID" 2>/dev/null
            LOOP_PID=""
            watch_still_valid || break
            _rs=0
            while [ "$_rs" -lt 5 ]; do
                watch_still_valid || exit 0
                sleep 1 &
                _WSP=$!
                wait "$_WSP" 2>/dev/null
                _WSP=""
                _rs=$((_rs + 1))
            done
        done
    fi
    exit 0
fi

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

if [ "$1" != "--apply" ]; then
    until [ "$(getprop sys.boot_completed)" = "1" ]; do
        sleep 2
    done
    sleep 3
fi

acquire_lock || exit 1
trap 'exit 130' INT
trap 'exit 143' TERM
# Stop any prior watcher generation IMMEDIATELY upon acquiring exclusive flock (before SettingsProvider/snapshot work)
stop_watcher

# Wait briefly for SettingsProvider (guards Direct Boot / BFU against poisoning .orig_settings)
SETTINGS_OK=0
s_try=0
while [ $s_try -lt 10 ]; do
    if settings get global device_provisioned >/dev/null 2>&1; then
        SETTINGS_OK=1
        break
    fi
    [ "$1" = "--apply" ] && break
    sleep 2
    s_try=$((s_try + 1))
done

# Snapshot pre-module settings once (ONLY when SettingsProvider responded with rc=0)
if [ "$SETTINGS_OK" = "1" ]; then
    if [ ! -f "$ORIG_FILE" ] || ! grep -q '^ORIG_PSM=' "$ORIG_FILE" 2>/dev/null; then
        opsm=$(settings get global psm_5G_mode 2>/dev/null)
        rc_psm=$?
        ochip=$(settings get secure wifi_ap_chip_maxclient 2>/dev/null)
        rc_chip=$?
        if [ "$rc_psm" -eq 0 ] && [ "$rc_chip" -eq 0 ]; then
            [ -z "$opsm" ] || [ "$opsm" = "null" ] && opsm="__NULL__"
            [ -z "$ochip" ] || [ "$ochip" = "null" ] && ochip="__NULL__"
            {
                printf 'ORIG_PSM=%s\n' "$opsm"
                printf 'ORIG_CHIP=%s\n' "$ochip"
            } >> "$ORIG_FILE" 2>/dev/null
        fi
    fi
    if ! grep -q '^ORIG_APPS=' "$ORIG_FILE" 2>/dev/null; then
        oapps=$(settings get secure wifi_ap_powersave_mode 2>/dev/null)
        if [ "$?" -eq 0 ] && [ -n "$oapps" ] && [ "$oapps" != "null" ]; then
            printf 'ORIG_APPS=%s\n' "$oapps" >> "$ORIG_FILE" 2>/dev/null
        fi
    fi
fi
snapshot_orig_net

# 0. Ensure additive RRO overlay is enabled if partition OverlayConfig defaulted it off
if [ -f "$MODDIR/system/product/overlay/DuySoftapOverlay/DuySoftapOverlay.apk" ] && command -v cmd >/dev/null 2>&1; then
    ovl_state=$(cmd overlay list --user 0 2>/dev/null | grep -m1 "$OVERLAY_PKG")
    case "$ovl_state" in
        *"[ ] $OVERLAY_PKG"*)
            cmd overlay enable --user 0 "$OVERLAY_PKG" >/dev/null 2>&1
            cmd overlay set-priority "$OVERLAY_PKG" highest >/dev/null 2>&1
            ;;
    esac
fi

# 1. Unlock Hotspot max clients & Router-Max Samsung AP flags cleanly
set_resetprop vendor.wifiap.debug.maxclient 32
set_resetprop vendor.wifiap.defaultmaxclient 32
set_resetprop vendor.wifiap.maxclient 32
if [ "$ROUTER_MAX" = "1" ]; then
    set_resetprop vendor.wifiap.5gindoor 1
    set_resetprop vendor.wifiap.axmode 1
    set_resetprop vendor.wifiap.11acmode 1
fi
if [ "$SETTINGS_OK" = "1" ]; then
    settings put secure wifi_ap_chip_maxclient 32 >/dev/null 2>&1
    oapps=$(read_orig ORIG_APPS)
    if [ -n "$oapps" ]; then
        if [ "$ROUTER_MAX" = "1" ]; then
            settings put secure wifi_ap_powersave_mode 0 >/dev/null 2>&1
        else
            settings put secure wifi_ap_powersave_mode "$oapps" >/dev/null 2>&1
        fi
    fi
fi

# 2. Disable 5G Power Saving throttling dynamically (or restore stock if FULL_5G_NO_PSM=0)
SLOTS=$(getprop ro.multisim.simslotcount)
[ -z "$SLOTS" ] && case "$(getprop persist.radio.multisim.config)" in dsds|dsda) SLOTS=2 ;; *) SLOTS=1 ;; esac
if [ "$SETTINGS_OK" = "1" ]; then
    CUR_PSM=$(settings get global psm_5G_mode 2>/dev/null)
    if [ "$FULL_5G_NO_PSM" = "1" ]; then
        if [ "$SLOTS" = "2" ] || echo "$CUR_PSM" | grep -q ','; then
            settings put global psm_5G_mode 0,0 >/dev/null 2>&1
        else
            settings put global psm_5G_mode 0 >/dev/null 2>&1
        fi
    elif [ -f "$ORIG_FILE" ]; then
        opsm=$(grep -m1 '^ORIG_PSM=' "$ORIG_FILE" 2>/dev/null | cut -d= -f2- | tr -d '\r\n ')
        if [ "$opsm" = "__NULL__" ]; then
            settings delete global psm_5G_mode >/dev/null 2>&1
        elif [ -n "$opsm" ]; then
            settings put global psm_5G_mode "$opsm" >/dev/null 2>&1
        fi
    fi
fi

# 3. Stop old watcher process group FIRST so it cannot race live sysctl/RPS/Country Code apply
stop_watcher

MEM_KB=$(get_mem_kb)
BAL_MASK=$(compute_rps_mask balanced)
PERF_MASK=$(compute_rps_mask performance)
[ -z "$BAL_MASK" ] && BAL_MASK="06"
[ -z "$PERF_MASK" ] && PERF_MASK="$BAL_MASK"
RPS_MASK=$(select_active_rps_mask "$BAL_MASK" "$PERF_MASK")
[ "$NET_TUNING" = "0" ] && restore_net_tuning
apply_net_tuning "$RPS_MASK" "$MEM_KB"

# 4. Unlock Wi-Fi 160MHz via Country Code (safe: never kills active Hotspot/VoWiFi or unassociated boot Wi-Fi)
wifi_on=$(settings get global wifi_on 2>/dev/null)
ap_mode=$(settings get global airplane_mode_on 2>/dev/null)
prev_cc=""
drv_before=""
if [ "$WIFI_COUNTRY" = "AUTO" ]; then
    if [ -f "$CC_MARKER" ]; then
        cmd wifi force-country-code disabled >/dev/null 2>&1
        rm -f "$CC_MARKER" 2>/dev/null
    fi
else
    if [ "$wifi_on" = "1" ] || cmd wifi status 2>/dev/null | grep -q 'Wifi is enabled'; then
        i=0
        while [ $i -lt 8 ]; do
            prev_cc=$(cmd wifi get-country-code 2>/dev/null)
            case "$prev_cc" in
                *"= "*) break ;;
            esac
            sleep 1
            i=$((i + 1))
        done
        WIFI_META=$(dumpsys wifi 2>/dev/null | grep -E 'mDriverCountryCode:|mCurrentSoftApInfoMap \{' | head -n 6)
        drv_before=""
        ap_line=""
        _wnl=$(printf '\nx'); _wnl=${_wnl%x}
        _wrem="${WIFI_META}${_wnl}"
        while [ -n "$_wrem" ]; do
            _wl="${_wrem%%"$_wnl"*}"
            _wrem="${_wrem#*"$_wnl"}"
            case "$_wl" in
                *mDriverCountryCode:*) [ -z "$drv_before" ] && drv_before="$_wl" ;;
                *"mCurrentSoftApInfoMap {"*) [ -z "$ap_line" ] && ap_line="$_wl" ;;
            esac
        done
        ap_known_idle=0
        case "$ap_line" in
            *"mCurrentSoftApInfoMap {}"*)
                if ! is_tether_active; then
                    ap_known_idle=1
                fi
                ;;
        esac
        in_call=0
        if dumpsys telephony.registry 2>/dev/null | grep -qE 'mCallState=[12]'; then
            in_call=1
        fi
        # Extract 2-letter driver country code cleanly (empty/null means Wi-Fi is still associating)
        drv_code=$(printf '%s\n' "$drv_before" | sed 's/.*mDriverCountryCode:[[:space:]]*//' | tr -dc 'A-Za-z')
        case "$drv_code" in
            "$WIFI_COUNTRY"|""|null|NULL)
                cmd wifi force-country-code enabled "$WIFI_COUNTRY" >/dev/null 2>&1
                touch "$CC_MARKER" 2>/dev/null
                ;;
            *)
                if [ "$wifi_on" = "1" ] && [ "$in_call" = "0" ] && [ "$ap_known_idle" = "1" ]; then
                    cmd wifi set-wifi-enabled disabled >/dev/null 2>&1
                    sleep 3
                    cmd wifi force-country-code enabled "$WIFI_COUNTRY" >/dev/null 2>&1
                    touch "$CC_MARKER" 2>/dev/null
                    cmd wifi set-wifi-enabled enabled >/dev/null 2>&1
                    sleep 1
                    cmd wifi start-scan >/dev/null 2>&1
                    j=0
                    while [ $j -lt 8 ]; do
                        sleep 2
                        cmd wifi status 2>/dev/null | grep -q 'Supplicant state: COMPLETED' && break
                        [ "$j" = "2" ] && cmd wifi start-scan >/dev/null 2>&1
                        j=$((j + 1))
                    done
                else
                    cmd wifi force-country-code enabled "$WIFI_COUNTRY" >/dev/null 2>&1
                    touch "$CC_MARKER" 2>/dev/null
                fi
                ;;
        esac
    elif [ "$ap_mode" != "1" ]; then
        cmd wifi force-country-code enabled "$WIFI_COUNTRY" >/dev/null 2>&1
        touch "$CC_MARKER" 2>/dev/null
    fi
fi

# 5. Re-apply now, then launch detached watcher in its own session (PGID == PID)
RPS_MASK=$(select_active_rps_mask "$BAL_MASK" "$PERF_MASK")
apply_net_tuning "$RPS_MASK" "$MEM_KB"

WATCH_DELAY=20
[ "$1" = "--apply" ] && WATCH_DELAY=0
SH_BIN=$(command -v sh 2>/dev/null)
[ -z "$SH_BIN" ] && SH_BIN="/system/bin/sh"
WATCH_TOKEN="$$_$(date +%s 2>/dev/null)_${RANDOM:-0}"
if printf '%s\n' "$WATCH_TOKEN" > "$WATCH_GEN_FILE" 2>/dev/null; then
    if command -v setsid >/dev/null 2>&1; then
        setsid "$SH_BIN" "$MODDIR/service.sh" --watch "$BAL_MASK" "$PERF_MASK" "$MEM_KB" "$WATCH_DELAY" "$WATCH_TOKEN" </dev/null >/dev/null 2>&1 &
    else
        "$SH_BIN" "$MODDIR/service.sh" --watch "$BAL_MASK" "$PERF_MASK" "$MEM_KB" "$WATCH_DELAY" "$WATCH_TOKEN" </dev/null >/dev/null 2>&1 &
    fi
    echo "$!" > "$PIDFILE"
fi

ALLOWED_S0=$(cmd phone get-allowed-network-types-for-users -s 0 2>/dev/null)
ALLOWED_S1=""
[ "$SLOTS" = "2" ] && ALLOWED_S1=$(cmd phone get-allowed-network-types-for-users -s 1 2>/dev/null)

{
    echo "boot=$(date)"
    echo "device=$(getprop ro.product.model) ($(getprop ro.product.device)) slots=$SLOTS mem_kb=$MEM_KB cfg_cc=$WIFI_COUNTRY psm_cfg=$FULL_5G_NO_PSM rps_prof=$RPS_PROFILE router_max=$ROUTER_MAX"
    echo "maxclient=debug:$(getprop vendor.wifiap.debug.maxclient)|default:$(getprop vendor.wifiap.defaultmaxclient)|sec:$(settings get secure wifi_ap_chip_maxclient)|5gindoor:$(getprop vendor.wifiap.5gindoor)"
    echo "mounts=$(mount | grep -E 'WCNSS_qcom_cfg|/vendor/bin/hw/hostapd|SoftapOverlay|semwifi-service')"
    if [ -s "$MODDIR/mount_skip.log" ]; then
        echo "mount_skip=$(tr '\n' ';' < "$MODDIR/mount_skip.log")"
    fi
    echo "tcp=cc:$(cat /proc/sys/net/ipv4/tcp_congestion_control)|qdisc:$(cat /proc/sys/net/core/default_qdisc)|rmem:$(cat /proc/sys/net/ipv4/tcp_rmem)|wmem:$(cat /proc/sys/net/ipv4/tcp_wmem)|rmem_max:$(cat /proc/sys/net/core/rmem_max)|rps:$RPS_MASK(bal:$BAL_MASK/perf:$PERF_MASK)|rfs:$(cat /proc/sys/net/core/rps_sock_flow_entries 2>/dev/null)"
    echo "5g=psm:$(settings get global psm_5G_mode)|s0:$ALLOWED_S0|s1:$ALLOWED_S1"
    echo "wifi_cc=prev:$prev_cc|drv_before:$drv_before|drv_after:$(dumpsys wifi 2>/dev/null | grep -m1 'mDriverCountryCode:')|now:$(cmd wifi get-country-code 2>/dev/null)"
    echo "wifi_info=$(cmd wifi status 2>/dev/null | grep -m1 'WifiInfo:')"
} > "$LOG"
# [/VERIFIED-GOLDEN]
