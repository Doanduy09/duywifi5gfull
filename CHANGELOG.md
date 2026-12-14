# Changelog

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
