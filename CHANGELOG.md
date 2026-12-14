# Changelog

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
