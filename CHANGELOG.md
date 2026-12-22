# Changelog

## v1.7.16 (Real-Hardware Critical Fix: Android Binder FD-0 `flock` Isolation & `b5q` 5 GHz 160 MHz Hotspot Auto-Off Fix)
- **Critical (Android Binder SELinux `Failed transaction (2147483646)` Fix across `service.sh` & `uninstall.sh`)**: Caught live on Galaxy Z Flip5 (`SM-F731B`, Android 15 One UI 7): binding FD 0 (`stdin`) to `/dev/.duywifi5gfull.flock` caused every Android Binder CLI (`cmd`, `settings`, `dumpsys`, `pm`, `am`, `svc`, `wm`, `content`, `service`) to forward the root tmpfs flock FD over Binder IPC to `system_server`, which SELinux rejected with `Failed transaction (2147483646)` (silently breaking `WIFI_COUNTRY`, `wifi_ap_chip_maxclient=32`, `psm_5G_mode`, overlay enable, and uninstall rollback since `v1.7.6`). Both `service.sh` and `uninstall.sh` now wrap all Android Binder CLIs with `</dev/null` while preserving the parent shell's exclusive kernel `flock` on FD 0.
- **Critical (`b5q` 5 GHz Hotspot Instant Auto-Off & 60s CAC Fix)**: Restored `WIFI_COUNTRY=US` and `IGNORE_CAC=1` defaults in `config.conf` so 5 GHz CH 36 160 MHz (2402 Mbps) Hotspot broadcasts immediately (`AP-ENABLED`) instead of failing under `VN` regdom (`nl80211: (extension) channel is disabled`) or stalling 60s in `DFS-CAC-START`; added `hostapd_skip_auto_cc` safety gate in `post-fs-data.sh` so `b5q` falls back cleanly to stock `hostapd` whenever a user explicitly sets `WIFI_COUNTRY=AUTO`.

## v1.7.15 (Raw Binary Byte-Exact `cmp -s` `WATCH_GEN_FILE` Validation Rejecting Embedded NUL Bytes)
- **Binary Byte-Exact Token Check (`B1`)**: `watch_still_valid` uses `printf '%s\n' "$WATCH_TOKEN" | cmp -s - "$WATCH_GEN_FILE"` (raw C byte-for-byte comparison, zero command-substitution NUL-byte stripping), rejecting embedded NUL bytes (`TOK\x00\n`), multi-line appends, blank lines, and truncated writes.

## v1.7.14 (Exact Whole-File Byte-Sentinel `WATCH_GEN_FILE` Validation)
- **Whole-File Token Validation (`B1`)**: `watch_still_valid` reads the entire `$WATCH_GEN_FILE` with a trailing `printf x` sentinel (`_gt=$(cat "$WATCH_GEN_FILE" 2>/dev/null && printf x)`) and requires exact whole-file equality (`${WATCH_TOKEN}\n` or `${WATCH_TOKEN}`), rejecting multi-line appends (`TOK\nREPLACED\n`) or trailing blank lines during the 1s poll (`<= 2s` teardown bound).

## v1.7.13 (Token-Only Silent-Monitor Teardown Supervision Loop & Zero-Fork Builtin `read` Token Check)
- **Token-Only Silent-Monitor Teardown (`B1`)**: `--watch` supervises `LOOP_PID` (`ip monitor link | while ...`) in a 1s interruptible `while kill -0 "$LOOP_PID"` loop with zero-fork builtin `IFS= read -r _gt < "$WATCH_GEN_FILE"`, calling `cleanup_watch` and exiting in `<= 1s` even when `WATCH_GEN_FILE` changes while `ip monitor link` emits zero events and zero signals arrive.

## v1.7.12 (Zero-HereDoc In-Memory Qdisc/Ledger Parser & Interruptible Subshell `wait` Watcher Teardown)
- **Zero Here-Documents (`<<EOF`) Anywhere in `service.sh` / `uninstall.sh`**: Replaced all `<<EOF` loops in `ensure_smart_qdisc_on_iface`, `restore_qdisc_from_ledger`, `WIFI_META`, and `uninstall.sh` with pure in-memory POSIX parameter expansion (`_rem="${data}\n"` with quoted `"|"`), eliminating Android `mksh` `$TMPDIR` temp-file here-doc setup failures so an unusable `TMPDIR` can never skip loop execution or delete `.orig_qdisc_ledger`.
- **Immediate Quiet-Monitor Watcher Teardown (`B1`)**: Backgrounded `( SUB_PID=...; ip monitor link | while ... ) & LOOP_PID=$!; wait "$LOOP_PID"` so external `INT`/`TERM` interrupts `wait` immediately (never deferred by a quiet foreground pipeline on `mksh`), and internal generation invalidation (`stop_watch_loop`) directly kills `SUB_PID`'s children (`ip monitor link`) via `pkill -P` + `/proc/[0-9]*/stat` PPID scan before signaling `W_SELF`.

## v1.7.11 (Single-Open EIO-Safe Ledger Slurp & Immediate Post-Flock Watcher Invalidation + Pipeline Child Reap)
- **Ledger Single-Open EIO Safety**: `restore_qdisc_from_ledger` (`service.sh`) and `uninstall.sh` read `.orig_qdisc_ledger` once via `_ledger_data=$(cat "$ORIG_QDISC_LEDGER")` before creating `.keep` and iterate in memory via `<<EOF`, eliminating any two-open TOCTOU or mid-stream `read` `EIO` from erasing rollback state.
- **Watcher Lifecycle**: `service.sh` calls `stop_watcher` immediately after acquiring `flock`, `--watch` requires `$PIDFILE` publication under `flock` (`|| exit 0`), sets `EXIT` trap `pkill -P $$`, and signals `$$` from the `ip monitor link` pipeline subshell on generation invalidation so `ip monitor link` exits immediately.

## v1.7.10 (Watcher Generation-Token + `flock`-Serialized Watcher Actions & Input-Read-Failure Ledger Guard)
- **Concurrency (Pre-Exec Watcher Escape Closed via `WATCH_GEN_FILE` Token + Per-Action `flock`)**: `service.sh` writes an authorization token to `/dev/.duywifi5gfull_watch.gen` under `flock` before launching `--watch`, while `stop_watcher` and `uninstall.sh` invalidate `/dev/.duywifi5gfull_watch.gen` first under `flock`; `--watch` acquires non-blocking `flock` and validates `WATCH_GEN_FILE == WATCH_TOKEN` before publishing `$PIDFILE` and before every tuning step, preventing even a pre-`exec` paused child from surviving cleanup or reapplying tuning.
- **Ledger Read-Failure Guard (`_read_err`)**: Both `restore_qdisc_from_ledger` (`service.sh`) and `uninstall.sh` verify ledger readability and capture the compound `< "$ORIG_QDISC_LEDGER"` redirection exit status (`_read_err`), refusing to delete or overwrite `.orig_qdisc_ledger` if opening or reading the ledger fails.

## v1.7.9 (Zero Lock-Path Unlink Anywhere & Direct Uninstall Lock Smoke Test)
- **Concurrency Clarity**: Removed obsolete legacy `/dev/.duywifi5gfull.lock` cleanup commands from `service.sh` and `uninstall.sh` so zero `rm` commands touch any lock path anywhere in the codebase (`LOCKFILE="/dev/.duywifi5gfull.flock"` is never unlinked), and added direct smoke assertion verifying zero lock-path unlinks and `--watch </dev/null` FD-0 isolation.

## v1.7.8 (PIDFILE-Less `/proc` Watcher Sweep & `ENOSPC`-Safe Qdisc Ledger Retention)
- **Concurrency (Self-Published `--watch` PID + `/proc` Watcher Sweep)**: `--watch` immediately writes its own `$$` to `$PIDFILE` on entry, and both `stop_watcher` (`service.sh`) and `uninstall.sh` (while holding `flock`) sweep `/proc/[0-9]*/cmdline` for `service.sh --watch` in addition to `$PIDFILE`, guaranteeing zero surviving watcher even if the parent exited on `SIGTERM` before writing `$!`.
- **I/O-Failure-Safe Qdisc Ledger (`.keep` Write Error Guard)**: `restore_qdisc_from_ledger` in both `service.sh` and `uninstall.sh` tracks `_any_unresolved` and `_keep_err` separately, refusing to delete or overwrite `.orig_qdisc_ledger` if any write to `.keep` fails (e.g. `ENOSPC`).

## v1.7.7 (Unanimous Council Sign-Off: Exit-On-Signal `flock` Handoff, Post-Lock Watcher Stop & Write-Ahead Retained Qdisc Ledger)
- **Concurrency (Zero Critical-Section Overlap on `INT`/`TERM` & Post-Lock Watcher Stop)**: Removed manual `flock -u` traps and changed `INT`/`TERM` traps to `exit 130`/`exit 143` so `service.sh` and `uninstall.sh` can never continue executing unlocked after receiving a signal; `uninstall.sh` now acquires the exclusive kernel `flock` **before** stopping the watcher process group so no concurrent `service.sh` can respawn a watcher during rollback.
- **Write-Ahead & Failure-Retained Qdisc Ledger**: `ensure_smart_qdisc_on_iface` writes `.orig_qdisc_ledger` **before** executing `tc qdisc replace` (dropping the newly added entry only if `tc` failed and no prior entry existed), and `restore_qdisc_from_ledger` verifies topology (`_has_mq=0` for `root` entries, `_has_mq=1` + matching parent for `parent` entries) while retaining any failed/unrestored ledger entries in `.orig_qdisc_ledger` for retry.

## v1.7.6 (Final Council Sign-Off: Kernel VFS `flock` Mutex & Ledger-Exact Per-Slot Qdisc Rollback)
- **Concurrency (Kernel VFS `flock(2)` on Persistent FD 0)**: Replaced user-space symlink/directory locks with kernel advisory `flock -x -n 0` on `/dev/.duywifi5gfull.flock` (never unlinked by contenders), eliminating multi-contender stale-delete races across `service.sh` (`boot`, `--apply`, `--restore-net`) and `uninstall.sh`, with automatic kernel release on process exit or crash.
- **Ledger-Exact Qdisc Rollback (`.orig_qdisc_ledger`)**: `ensure_smart_qdisc_on_iface` records exact modified `(dev, root/parent, handle, prev_kind)` tuples in `.orig_qdisc_ledger`, and `restore_qdisc_from_ledger` in `service.sh` and `uninstall.sh` restores **only** the roots/leaves actually modified by the module (never overwriting pre-existing `fq` leaves or untouched interfaces).

## v1.7.5 (Round-4 Final Council Sign-Off: Single-Syscall Atomic Symlink Lock, Lock-Guarded `--restore-net`/Uninstall & Non-Destructive Live Qdisc Rollback)
- **Concurrency (Single-Syscall Atomic Symlink Mutex `ln -s "$$" "$LOCKDIR"`)**: Replaced 2-step `mkdir` + `pid`-file locking across `service.sh` and `uninstall.sh` with atomic `symlink("$$", "$LOCKDIR")` creation so owner PID publication has zero race window; `service.sh --restore-net` now acquires `$LOCKDIR` and stops the watcher before restoring; `uninstall.sh` never breaks out to run unlocked if a live foreign holder owns `$LOCKDIR`.
- **Traffic Control Preservation & Live Qdisc Rollback**: `ensure_smart_qdisc_on_iface` never root-replaces implicit `0:` `mq` trees (replaces only explicitly addressable `parent M:N` leaves or single-queue stock roots when no `clsact`/foreign shaper is attached), and `restore_net_tuning` / `uninstall.sh` now actively restore live modified qdisc trees back to `ORIG_QDISC`.

## v1.7.4 (Round-3 Final Council Sign-Off: Zero-`adb_data_file` Sepolicy, Per-Leaf `mq` & `clsact` Ownership Guard, Safe `AUTO`/CAC Defaults & Lock-Guarded Uninstall)
- **Security (Zero `adb_data_file` Grants in `sepolicy.rule`)**: Removed `allow hal_wifi_hostapd_default adb_data_file ...` completely, leaving only the single surgical `allow init hal_wifi_hostapd_default process2 nosuid_transition` rule, because fail-closed `apply_ctx` guarantees `$MODDIR/files/hostapd` is labeled `u:object_r:hal_wifi_hostapd_default_exec:s0` prior to bind-mount.
- **Universal Multi-Phone Safe Defaults (`WIFI_COUNTRY=AUTO`, `IGNORE_CAC=0`)**: Shipped compliant stock-country and stock-DFS-CAC defaults out-of-the-box so 2.4 GHz CH 12–13 and local regulatory domains work accurately across all phones worldwide, while preserving documented `US`/`DE` and `IGNORE_CAC=1` opt-in across OTA updates.
- **Traffic Control & Rollback Precision**: `ensure_smart_qdisc_on_iface` strictly skips interfaces with `clsact`/`ingress`/`noqueue`/foreign shapers and performs per-leaf `parent M:N` replacement on explicit-handle `mq` trees without touching already-upgraded leaves or `root mq`; `uninstall.sh` now acquires `$LOCKDIR` before restoring sysctls/RPS/settings and releases on `EXIT`.

## v1.7.3 (Round-2 Council Security & Resilience Hardening: Least-Privilege Sepolicy, Mixed-Leaf `mq` Repair, Fail-Closed `apply_ctx` & Safe Lock)
- **Security (SELinux Least-Privilege + Fail-Closed Label Discovery)**: Removed broad `vendor_wcnss_service`/`hal_wifi_default` `adb_data_file` grants from `sepolicy.rule` (relying strictly on `apply_ctx` setting exact `vendor_firmware_file`/`vendor_configs_file` before bind-mount), removed hardcoded fallback labels in `apply_ctx`, and gated `WCNSS_qcom_cfg.ini` bind-mount on `refresh_wcnss_ini` succeeding when OTA/flag refresh is required.
- **Resilience (Mixed-Leaf `mq` Repair, Strict Foreign-Shaper Skip, Live Lock Protection & Explicit SoftAP Idle Check)**: `ensure_smart_qdisc_on_iface` now upgrades mixed `fq`+`pfifo_fast` `mq` trees and skips interfaces with any non-stock qdisc; `acquire_lock` never steals a lock from a live PID; `uninstall.sh` coordinates with active `service.sh` lock holders; and Wi-Fi country-code cycling requires explicit `mCurrentSoftApInfoMap {}` + `! is_tether_active`.

## v1.7.2 (Screen-Off One UI 7 Wi-Fi Auto-Reconnect + `mksh` `MAX_ARG_STRLEN` + Multi-Phone Hardened Release)
- **Critical (Screen-Off Wi-Fi Auto-Reconnect After Driver Country-Code Switch)**: Caught live on `Z Flip3` (`SM-F711B`, One UI 7.0) with screen locked/off: Samsung's `WifiConnectivityManager` defers PNO/auto-join scanning after `cmd wifi set-wifi-enabled enabled` while the screen is off. `service.sh` now triggers `cmd wifi start-scan` after re-enabling Wi-Fi so saved 5 GHz SSIDs reconnect within `< 4s` even when the screen is off at boot or in headless mode.

## v1.7.1 (One UI 7 `mksh` `MAX_ARG_STRLEN` Real-Hardware Fix + Multi-Phone Hardened Release)
- **Critical (`dumpsys wifi` >128 KB `Argument list too long` Fix on Android `mksh`)**: Caught live on One UI 7 (`Z Flip5` & `Z Flip3`) after multi-hour uptime: Android's `/system/bin/sh` (`mksh`) executes external `/system/bin/printf`, causing `printf '%s\n' "$WIFI_DUMP"` to fail with `E2BIG` (`Argument list too long` > `131,072 bytes`), blanking out `mDriverCountryCode` and `mCurrentSoftApInfoMap` detection. `service.sh` now pipes `dumpsys wifi` directly through `grep -E` and parses via here-doc (`<<EOF`), completely immune to `MAX_ARG_STRLEN` regardless of uptime.

## v1.7.0 (Multi-Phone Z Flip5 KSU + Z Flip3 Magisk & Multi-Kernel Hardened Release)
- **Critical (SELinux `apply_ctx` Mount Gate + `vendor_wcnss_service` Sepolicy)**: `post-fs-data.sh` now strictly gates every `mount -o bind` (`WCNSS_qcom_cfg.ini`, `hostapd`, `SoftapOverlay.apk`, `semwifi-service.jar`) on `apply_ctx` (`chcon`) succeeding first, logging `*_ctx_skip` to `mount_skip.log` instead of bind-mounting an `adb_data_file` over `vendor_firmware_file` (e.g. Z Flip3 `/vendor/firmware/wlan/qca_cld/WCNSS_qcom_cfg.ini`) or `system_file`. Expanded `sepolicy.rule` with `vendor_wcnss_service` and `hal_wifi_default` read rules for Magisk defense-in-depth.
- **Multi-Kernel Smart Qdisc (`BBRv3/BBR + fq`, `CUBIC + fq_codel`, Legacy Non-GKI `5.4` Safe Fallback)**:
  - `post-fs-data.sh` now enables `default_qdisc=fq_codel` early on CUBIC-only GKI kernels before interfaces initialize.
  - `service.sh` replaces `ensure_fq_on_iface` with `ensure_smart_qdisc_on_iface` (`fq` for BBR/BBRv3, `fq_codel` for CUBIC when supported by the kernel, and zero-error no-op on legacy non-GKI `5.4` kernels without `CONFIG_NET_SCH_FQ_CODEL`), preserving multi-queue `mq`, Android eBPF `clsact ffff:`, `noqueue` bridges, VPN `tun*` devices, and custom traffic shapers (`cake`/`htb`/`tbf`).
- **Hardened Qualcomm `WCNSS_qcom_cfg.ini` Parser**: Strips inline `#` comments before extracting numeric `gVhtChannelWidth`, `gSoftApMaxPeers`, and `gBusBandwidthMediumThreshold` values (preventing comment-digit concatenation), enforces monotonic CNSS bus bandwidth thresholds (`Medium < High < MidHigh < VeryHigh`), and fails closed if `awk`/`mv` write fails.
- **Zero-Drop Netlink `--watch` & Race-Free Live `--apply`**:
  - `--watch` now applies per-interface `RPS/RFS` and smart qdisc **immediately** on every interface link-up event so simultaneous multi-interface bursts (`rmnet_data0` + `wlan0` / `wlan2` within `< 2s`) never drop the second interface, while keeping the 2s/30s cooldown on global sysctl drift checks and `cmd wifi` Country Code IPC.
  - `service.sh` now terminates the previous watcher process group **before** `apply_net_tuning` / `restore_net_tuning` to eliminate live `--apply` races.
- **Exact Per-Queue RPS/RFS & Conntrack Rollback + Accurate Telemetry**: Snapshots and restores per-queue `rps_cpus` (`<iface>/queues/rx-N`) and `rps_flow_cnt`, adds `ORIG_CONNTRACK` to `.orig_settings` snapshot/restore, verifies `service.sh --apply` exit status and `[x] com.doanduy.wifi.softap.overlay` active state in `action.sh`, and expands `on_device_verify.sh`.

## v1.6.0 (Super 5G & Wi-Fi 160 MHz Router Mode — Real Z Flip5 + Red-Team Verified)
- **24-Hour Dual-Band Bridged Keep-Alive (RRO)**: Added `config_wifiFrameworkSoftApShutDownIdleInstanceInBridgedModeTimeoutMillisecond=86400000` to both `SoftapOverlay.apk` and `DuySoftapOverlay.apk`, preventing Android from shutting down the 5 GHz 160 MHz (`wlan2`) radio after 5 minutes of idle time in Dual-Band Hotspot mode.
- **Adaptive Auto-RPS Gearshift (`RPS_PROFILE=auto`)**: Automatically shifts to `performance` cluster mask (e.g., `0x1e` = 2 LITTLE + 2 lower-Mid A710 on SM8550) whenever Mobile Hotspot (`swlan*`/`ap_br_*`/`ap0`) or USB Tethering (`rndis*`/`ncm*`) is active for zero-bottleneck 5G + Proxy/VPN + 2402 Mbps forwarding, and drops back to `balanced` (`0x06` LITTLE-only) when tethering stops.
- **Router-Max Engine (`ROUTER_MAX=1`, Red-Team Audited)**:
  - **Qualcomm WCNSS Router Unlock**: `discardDFSchannelforMode=0`, `enable_bus_suspend_in_sap_mode=0` (eliminates PCIe suspend jitter during Hotspot), `gRuntimePMDelay=2000`, and faster CNSS/IPA bus ramp thresholds (`1000 / 2500 / 5000`); dynamically refreshed at boot when `ROUTER_MAX` or `IGNORE_CAC` changes.
  - **UDP / QUIC / Hysteria2 / WireGuard + RFS + NAPI Turbo**: Raises `optmem_max >= 65536`, `udp_rmem_min/udp_wmem_min >= 16384`, `netdev_budget >= 600`, `nf_conntrack_max >= 65536`, `tcp_tw_reuse=2` (loopback-only for `box_for_root`/local proxy with zero CGNAT risk), and enables RFS (`rps_sock_flow_entries=32768`, `rps_flow_cnt=4096`), all snapshotted for clean rollback.
  - **Samsung 5G/Hotspot Flags**: Unlocks `vendor.wifiap.5gindoor=1`, `vendor.wifiap.axmode=1`, `vendor.wifiap.11acmode=1`, and disables `wifi_ap_powersave_mode` (when present, snapshotted); deliberately leaves `tether_offload_disabled` untouched for `box_for_root`/TPROXY compatibility and keeps passive `tcp_ecn=2` for CGNAT safety.
- **`mq`-Safe Traffic Control & Ultra-Low-CPU `--watch`**: Upgrades single-queue `pfifo_fast` pipes (`rmnet_ipa0`, `tun0`) to `fq` while strictly preserving `mq` multi-queue (31-queue `rmnet_data*` / 17-queue Wi-Fi WMM) and `noqueue` bridges (`ap_br_*`); fast-path `--watch` supports `rndis*`/`ncm*` USB Tethering and auto-recovers if `box_for_root` resets `bbr3` → `cubic`.

## v1.5.1 (Real-Hardware Galaxy Z Flip5 Verified)
- **Critical (`mq`-Safe Traffic Control)**: Fixed `ensure_fq_on_iface()` so multi-queue interfaces (`rmnet_data*` 31-queue `mq`, `wlan0`/`swlan0` 17-queue `mq` with Wi-Fi WMM QoS) are NEVER flattened into single-queue `fq`, bridges (`ap_br_*`) stay `noqueue`, and single-queue `pfifo_fast` pipes (`rmnet_ipa0`, `tun0`) cleanly upgrade to `fq` (or `mq` children refresh via `root mq`).
- **USB Tethering (`rndis*`/`ncm*`) Support**: Added `rndis*`/`ncm*` to RPS tuning, `--watch`, `action.sh`, and rollback so USB tethering packets offload off CPU0 cleanly.
- **Ultra-Low-CPU Watcher Fast-Path & `box_for_root` Coexistence**: `--watch` now tunes ONLY the newly-UP interface instead of rewriting 35+ sysfs/sysctl files on every event, auto-recovers if co-installed proxy modules (`box_for_root`) downgrade `bbr3` → `cubic` or `tcp_notsent_lowat`, and rate-limits `cell` Country Code checks to 30s (slashing 3-day watcher CPU time by >95%).
- **Qualcomm DFS Channel Unlock**: Added `discardDFSchannelforMode=0` in `WCNSS_qcom_cfg.ini` patching so Samsung's stock `discardDFSchannelforMode=3` no longer strips DFS channels in `getUsableChannel`.
- **Faster 5G/160MHz TCP Ramp & Telemetry**: Tuned `>=6 GB` RAM `tcp_rmem`/`tcp_wmem` defaults to `262144`/`131072` (4×–8× leaner than 1 MB stock while ramping 2× faster); `action.sh` now reports `mq+fq`, `rmnet_ipa0` qdisc, and `usb` RPS.

## v1.5.0
- **Critical (Zero Orphan Watchers & Concurrency Lock)**: Added atomic mutex lock (`/dev/.duywifi5gfull.lock`) in `service.sh` preventing overlapping boot/`--apply` races; switched watcher shutdown to full process-group kill (`pkill -P` + `kill -TERM -PGID`) eliminating `PPID=1` orphan `ip monitor link` leaks when pressing `Action`.
- **Critical (Pure-POSIX Multi-SoC RPS Engine)**: Replaced `awk` in `compute_rps_mask()` with 100% POSIX shell bit-shift arithmetic (`$((1 << idx))`), fixing the `awk` string-key comparison bug (`"4" < "31"`) that dropped `cpu4..cpu9` on SM8650/SM8750/Exynos 2400/Dimensity 9300 and avoiding `busybox awk` `2^id` `libm` crashes. Added `RPS_PROFILE=balanced|performance` and true vendor `rps_cpus` snapshot/rollback (`.orig_rps`).
- **Critical (Additive Universal RRO)**: Added `common/DuySoftapOverlay.apk` (`com.doanduy.wifi.softap.overlay`, `priority=999`) staged solely under `system/product/overlay/DuySoftapOverlay/` for Samsung Flip3/4, S23/24/25, Fold, Exynos, OnePlus, Xiaomi, and AOSP — preserving 100% of stock OEM SoftAP features (6 GHz, Wi-Fi 7 11be, Bridged Dual-Band, WPA3-SAE) while keeping the hardware-proven `SoftapOverlay.apk` bind-mount on `b5q` and safely skipping Pixel `com.google.android.wifi.resources`.
- **Early BBRv3/BBR + `fq` & CUBIC Protection**: Sets `bbr3`/`bbr` + `default_qdisc=fq` early in `post-fs-data.sh` (before `rmnet`/`wlan` come up) + `tc qdisc replace ... root fq` on live interfaces ONLY when BBR is active; preserves `fq_codel`/stock on CUBIC-only kernels (e.g. Z Flip3, stock Exynos/MediaTek). Set `tcp_fastopen=1` for CGNAT stability.
- **Dynamic OTA-Safe `WCNSS_qcom_cfg.ini` & `IGNORE_CAC`**: Added `peach_v2`/`qca6390`/`odm` INI discovery; `post-fs-data.sh` now detects ROM OTA stock INI hash changes AND `config.conf` `IGNORE_CAC` edits to auto-refresh INI at boot. Replaced Toybox-unsafe `sed '[ \t]'` with `[[:blank:]]` and single-shot `END` insertion.
- **Hardened Boot/Daily-Use Safety**: Guarded `.orig_settings` against Direct Boot (BFU) `SettingsProvider` unavailability; prevented `service.sh` from toggling Wi-Fi off when SoftAP/VoWiFi is active or `mDriverCountryCode=null`; filtered `NO-CARRIER`/`state DOWN` false triggers in `--watch` with global 2s burst cooldown and post-Airplane-Mode Country Code recovery; made `uninstall.sh` boot-stage safe (defers `settings`/`cmd wifi` restore if executed pre-boot); fixed `windows_device_bridge.ps1` LF output and `build_module.sh`/`ps1` API 35 parity.

## v1.4.2
- **Critical**: Restore AOSP bool name `config_wifiSofapClientForceDisconnectSupported` (=`true`). The v1.4.1 “Softap” rename did not match WifiResources, so the overlay bool was a no-op; `false` would also disable max-client force-disconnect.
- **Critical**: Dirty-update SHA stamp no longer records the *patched* binary hash as stock. Stock vs patch allowlists are split; poisoned stamps recover from live stock on next boot. Fixes silent hostapd/semwifi unmount after OTA flash on Flip5.
- **Diagnostics**: Mount skips go to persistent `mount_skip.log` (survives `module.log` rewrite); Action shows driver country code.
- **RRO fallback**: Stage both `product/overlay` and `system/product/overlay` for split `/product` partitions.

## v1.4.1
- **Fix boot mount miss for `hostapd` / `semwifi-service.jar`**: Install now stamps the verified stock SHA256; `post-fs-data.sh` remounts using that stamp (plus stock allowlist fallback).
- **Safer TCP snapshot**: `.orig_settings` records live sysctls as-is (no forced `cubic` rewrite when BBR is already active).
- **Config**: keep `WIFI_COUNTRY=US`/`DE` for full STA/Hotspot TX power; add `IGNORE_CAC` toggle; `action.sh` reports hostapd/semwifi mount health.

## v1.4.0
- **Expanded Multi-Device & Multi-SoC Support**:
  - **Universal `SoftapOverlay` Discovery & Fallback**: Queries `pm path com.samsung.android.wifi.softap.resources` dynamically during install, scans `/product`, `/system/product`, `/vendor`, `/odm`, `/system_ext`, and falls back cleanly to `$MODPATH/system/product/overlay/DuySoftapOverlay/DuySoftapOverlay.apk` (`priority=99`) on non-Samsung / AOSP / older Android 12–16 ROMs without existing `SoftapOverlay`.
  - **Qualcomm Wi-Fi 7 (`WCN7850` / `kiwi_v2`) + ODM INI Paths**: Added `/odm/etc/wifi/` and `kiwi_v2` INI discovery while preserving higher stock `gVhtChannelWidth`/`gSoftApMaxPeers` caps; safe platform detection for Exynos (`SCSC`/`Broadcom`) and MediaTek (`connac`/`wifi.cfg`) without touching calibration blobs.
  - **MediaTek & Dual-Band `--watch` Support**: Added `ccmni*`/`v4-ccmni*` cellular RPS tuning + `ap_br_*` & `wlan[1-9]*` SoftAP matching so Dual-Band `wlan2` never falsely triggers `force-country-code` STA logic.
- **Full Live Rollback (`NET_TUNING=0` / `RPS_TUNE=0`) & Clean Boot**: Snapshots original TCP sysctls to `.orig_settings` for instant live rollback via `action.sh` and `uninstall.sh`; skips unnecessary country-code forcing during Airplane Mode with Wi-Fi off; displays live `SoftAP` state + `wlan2`/`cell` RPS in `action.sh`.

## v1.3.2
- **Fix One UI Mobile Hotspot Startup Crash & Unlock UI 160 MHz (`b5q`)**:
  - Narrowed `devices/b5q/hostapd` forced `chwidth=2` range from `5000..5900` to `5180..5649` (`CH 36-64` and `CH 100-128`), eliminating `160 MHz: HT40 channel band is not in 160 MHz band` crashes on UNII-3 (`5745+` / CH 149+).
  - Added `devices/b5q/hostapd` codecave (`0x18cd44` -> `0x19c0e0`) redirecting Samsung One UI's hardcoded 5 GHz default (`band=2, channel=149`) to `channel=36, op_class=129, 160 MHz` (`5180 MHz`, up to `2402 Mbps`) for both Single-Band (`Ưu tiên 5 GHz`) and Dual-Band (`2,4 GHz và 5 GHz`) modes without breaking Bridged Dual-AP support in `SoftapOverlay`.
  - Updated `customize.sh` SHA256 allowlist for smooth live OTA/dirty-flash upgrades.

## v1.3.1
- **Fix Live Country Code Switch Race**: Stop old `--watch` daemon before applying `config.conf` country changes during `action.sh` / `service.sh --apply`, preventing the old cached `WIFI_COUNTRY` from overwriting a new `DE`/`AUTO` choice on Wi-Fi re-enable.

## v1.3.0
- **KernelSU / APatch `action.sh`**: Added one-tap **Action** button support inside the root manager to apply `config.conf` edits live without rebooting and view live Wi-Fi / Hotspot / 5G / TCP / RPS telemetry.
- **Smart `config.conf` OTA Merge**: Preserves user key values (`WIFI_COUNTRY`, `FULL_5G_NO_PSM`, `NET_TUNING`, `RPS_TUNE`) across updates without overwriting new config options/comments.
- **Clean `uninstall.sh` & Config Rollback**: Snapshots original pre-module `psm_5G_mode` and `wifi_ap_chip_maxclient` to `.orig_settings` and restores stock values on uninstall or when toggling options off (`FULL_5G_NO_PSM=0`, `WIFI_COUNTRY=AUTO`).

## v1.2.0
- **OTA Update Support**: Added `updateJson` in `module.prop` + `update.json` for one-tap OTA updates in KernelSU / KernelSU Next / APatch / Magisk.
- **Fix `--watch` Buffer/RPS Downgrade**: Removed `awk` dependency from `--watch` and `/proc/meminfo` parsing so `/system/bin/sh` (`mksh`) never downgrades `tcp_rmem`/`tcp_wmem` after 20s.
- **Fix Stale PID Collision**: Moved runtime watcher PID file to `/dev/.duywifi5gfull_netmon.pid` (RAM tmpfs) and verify `/proc/<pid>/cmdline` before signaling.
- **Fix `SoftapOverlay` Channel Lock & Signing**: Removed `strings.xml` channel restrictions (`1-11` / `149`) so non-b5q Samsung devices keep full 5 GHz 160 MHz and 2.4 GHz CH 12-13 support; switched `build_module.ps1` to persistent signing keystore + strict `$LASTEXITCODE` checks.
- **Boot-Time OTA Safety Guard**: `post-fs-data.sh` re-verifies stock ROM SHA256 for `hostapd` and `semwifi-service.jar` on every boot before bind-mounting (prevents OTA bootloops) and clones exact SELinux labels via `ls -Z` without relying on `--reference`.
- **Hardened INI & Config Parsing**: CRLF-safe `WCNSS_qcom_cfg.ini` parser; safe `config.conf` parsing with `FULL_5G_NO_PSM`, `NET_TUNING`, `RPS_TUNE`, `WIFI_COUNTRY`; skip 30s wait on `AUTO`; avoid turning Wi-Fi on during Airplane Mode (`wifi_on=2`); exclude `tap*` and `Deleted` in `ip monitor link` while catching `tun*`/`ppp*` VPN events.

## v1.1.1
- LITTLE-core RPS (`06` on SM8550), `setsid` netlink watcher, low-memory-pressure TCP buffers (`4096 131072 16777216`), non-downgrading INI guard, `config.conf`.

## v1.0.0
- Initial release (`SM-F731B` verified).
