#!/system/bin/sh
MODDIR=${0%/*}
. "$MODDIR/monitor.sh" || exit 1
snapshot
