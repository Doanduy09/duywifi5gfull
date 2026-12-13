#!/system/bin/sh
SKIPUNZIP=0
ui_print "- DuyWiFi5GFull 1.1.0 | Android $(getprop ro.build.version.release)"
for script in service.sh post-fs-data.sh monitor.sh action.sh; do
    [ -s "$MODPATH/$script" ] || abort "Missing $script"
    /system/bin/sh -n "$MODPATH/$script" || abort "Invalid $script"
done
getprop ro.build.fingerprint > "$MODPATH/build.id"
getprop ro.vendor.build.fingerprint >> "$MODPATH/build.id"
[ -s "$MODPATH/build.id" ] || abort "Cannot record firmware"
set_perm_recursive "$MODPATH" 0 0 0755 0644
for script in service.sh post-fs-data.sh monitor.sh action.sh; do
    set_perm "$MODPATH/$script" 0 0 0755
done
ui_print "- Android manages country, DFS, tethering and 5G power policy."
ui_print "- Existing Android settings are preserved. Reboot manually to apply."
