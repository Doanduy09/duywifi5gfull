# DuyWiFi5GFull

Samsung, OnePlus, Xiaomi & Android **Super 5G & Wi-Fi 160 MHz Router Root Module** (**KernelSU / KernelSU Next / APatch / Magisk**) tối ưu tối đa tốc độ phát Wi-Fi 6/6E **160 MHz (2401/2402 Mbps)**, **giữ sóng 5 GHz 160 MHz liên tục 24h ở chế độ Dual-Band Bridged**, **Hotspot 32 thiết bị (Additive RRO + HAL/prop)**, **5G NR + LTE-CA + Early BBRv3 + `mq`-safe FQ + UDP/QUIC/Hysteria2 Turbo + RFS + Adaptive Auto-RPS đa SoC**, hỗ trợ **cập nhật OTA trực tiếp qua `updateJson`**.

## Tính năng chính (`v1.7.15` Multi-Phone & Multi-Kernel Router-Max — [Tải bản mới nhất `/releases/latest`](https://github.com/Doanduy09/duywifi5gfull/releases/latest))

1. **Mở rộng & Giữ ổn định Điểm phát Wi-Fi (Hotspot 32 thiết bị + Giữ 5 GHz 160 MHz 24h)**
   - **24h Dual-Band Bridged Keep-Alive (`86400000 ms`)**: Chống Android tự tắt băng tần 5 GHz 160 MHz (`wlan2`) sau 5 phút rảnh khi chạy chế độ phát song song `2.4 GHz + 5 GHz`.
   - Trên **`b5q` (Galaxy Z Flip5)** giữ nguyên bind-mount `SoftapOverlay.apk` đã kiểm chứng thực tế cùng bản vá SHA256-guarded `semwifi-service.jar` & `hostapd` CH36 `160 MHz`.
   - Trên mọi máy **Samsung khác (`Z Flip3/4`, `S23/S24/S25`, `Z Fold`, `Exynos`), OnePlus (`OxygenOS`), Xiaomi (`HyperOS/MIUI`) và AOSP**: tự động triển khai **Additive RRO** (`DuySoftapOverlay.apk`, package riêng `com.doanduy.wifi.softap.overlay`, `priority=999` tại duy nhất `/system/product/overlay/DuySoftapOverlay`) chồng lên trên RRO gốc, **bảo toàn 100% tính năng 6 GHz / Wi-Fi 7 11be / Dual-Band Bridged / WPA3-SAE của hãng** (tự nhận diện và bỏ qua an toàn trên Pixel dùng `com.google.android.wifi.resources`).
   - Mở `vendor.wifiap.*maxclient=32`, `vendor.wifiap.5gindoor=1`, `vendor.wifiap.axmode=1`, tắt `wifi_ap_powersave_mode` (nếu có, tự sao lưu để khôi phục khi gỡ).

2. **Wi-Fi STA & Hotspot 5 GHz 160 MHz (2401 / 2402 Mbps) + Qualcomm WCNSS Router-Max**
   - **Mặc định an toàn đa vùng `WIFI_COUNTRY=AUTO` & `IGNORE_CAC=0`** trong [config.conf](config.conf) (giữ nguyên chuẩn tần số gốc, Kênh 12–13 2.4 GHz và DFS CAC trên mọi điện thoại); hỗ trợ **tùy chọn chủ động (opt-in) `US` / `DE` và `IGNORE_CAC=1`** (tự bảo toàn qua mọi lần cập nhật OTA) khi sử dụng ở môi trường/kênh tuân thủ quy định tần số địa phương.
   - Trên mọi máy **Qualcomm (`qca6390`/`qca6490`/`kiwi_v2`/`peach_v2`, Samsung/OnePlus/Xiaomi)**, tự động nhân bản `WCNSS_qcom_cfg.ini` gốc và **tự refresh lúc boot** khi ROM OTA cập nhật hoặc khi anh đổi `IGNORE_CAC` / `ROUTER_MAX`:
     - `gVhtChannelWidth=3` (không hạ cấp nếu Wi-Fi 7 gốc `> 3`), `gStaPrefer80MHzOver160MHz=0`, `discardDFSchannelforMode=0`
     - `gEnableDFSMasterCap=1`, `gEnableSAPManadatoryChanList=0`, `gindoor_channel_support=1`, `g_mark_sap_indoor_as_disable=0`, `gSapAllowAllChannel=1`, `gIgnoreCAC=0` (hoặc `1` khi bật `IGNORE_CAC=1`), `g_sta_sap_scc_on_dfs_chan=2`
     - **`ROUTER_MAX=1` (mặc định):** `enable_bus_suspend_in_sap_mode=0` (triệt tiêu giật lag do ngủ bus PCIe khi đang phát Hotspot), `gRuntimePMDelay=2000`, tăng tốc nâng xung bus CNSS/IPA (`1000 / 2500 / 5000`)
     - `gSoftApMaxPeers=16` (ngưỡng an toàn firmware QCA chống crash `RDDM`, không hạ cấp nếu gốc `> 16`; tầng UI/framework/hostapd vẫn mở `32` thiết bị)
   - Không bao giờ cưỡng bức tắt Wi-Fi khi đang phát Hotspot, đang gọi VoWiFi/di động, hoặc khi boot chưa kết nối xong AP (`mDriverCountryCode=null`).

3. **Tối ưu 5G, Router Forwarding, QUIC/UDP, USB Tethering & Chống xung đột `box_for_root`**
   - Tự tắt giới hạn tiết kiệm pin 5G (`psm_5G_mode=0` Single-SIM / `0,0` Dual-SIM), chống làm hỏng bản sao lưu khi Direct Boot (BFU).
   - Bật sớm `bbr3`/`bbr` + **`mq`-safe `fq`** (hoặc **`cubic` + `fq_codel`** trên GKI kernel không có BBR, và tự bỏ qua không sinh lỗi trên kernel 5.4 legacy không biên dịch `fq`/`fq_codel` như Z Flip3 SM8350): bảo toàn 100% đa hàng đợi `mq`, Android eBPF `clsact ffff:`, bridge `noqueue` (`ap_br_*`), thiết bị VPN `tun*` và các bộ điều tiết lưu lượng tùy chỉnh (`cake`/`htb`/`tbf`).
   - Bảo vệ SELinux `apply_ctx` fail-closed (`vendor_firmware_file` / `vendor_configs_file` / `hal_wifi_hostapd_default_exec` / `system_file`) bắt buộc `chcon` thành công trước mọi lệnh `mount -o bind`, kèm duy nhất 1 rule `nosuid_transition` tối giản trong `sepolicy.rule` (0 quyền `adb_data_file`).
   - **QUIC / HTTP3 / Hysteria2 / WireGuard + RFS + NAPI (`ROUTER_MAX=1`)**: `tcp_rmem="4096 262144 16777216"`, `tcp_wmem="4096 131072 8388608"`, `optmem_max >= 65536`, `udp_rmem_min/udp_wmem_min >= 16384`, `netdev_budget >= 600`, `nf_conntrack_max >= 65536`, `tcp_tw_reuse=2` (chỉ loopback cho `box_for_root`, không xung đột CGNAT 5G), RFS `32768/4096` tự lưu & khôi phục.
   - **Adaptive Auto-RPS (`RPS_PROFILE=auto`, thuần POSIX không `awk`/`libm`)**: tự động chuyển lên mức `performance` (vd `0x1e` = 2 nhân LITTLE + 2 nhân Mid A710 trên SM8550) ngay khi bật Hotspot hoặc USB Tethering (`rndis0`/`ncm0`) để kéo 5G + `box_for_root` + 2402 Mbps không nghẽn `ksoftirqd`, và tự hạ về `balanced` (`0x06` LITTLE mát máy) khi tắt phát mạng.
   - Watcher sự kiện `ip monitor link` fast-path (giảm >95% CPU nền), lọc `NO-CARRIER`, tự phục hồi `bbr3` nếu module proxy (`box_for_root`) hạ về `cubic`, và diệt sạch cả process group (`PGID`) khi bấm `Action` hoặc gỡ module.

## Kết quả đo thực tế trên Galaxy Z Flip5 (`SM-F731B`, Viettel 5G)

- **Wi-Fi STA (`TPT Lam 5G`, 5180 MHz, 11ax)**: `2401 / 2401 Mbps`.
- **Hotspot (`DOAN DUY`, 5 GHz CH 36, 160 MHz) nối Windows 11 Intel AX211**: `2402 / 2402 Mbps`.
- **5G Viettel (`EN-DC LTE Band 3 + SecondaryServing NR`)**: `292.9 Mbps` (1 luồng) / `439.4 Mbps` (4 luồng song song).

## Cách build & cài đặt

```powershell
powershell -ExecutionPolicy Bypass -File tools/build_module.ps1
```

File flash sinh ra tại `dist/duywifi5gfull.zip`. Cài trực tiếp qua **KernelSU / KernelSU Next / APatch / Magisk Manager** rồi khởi động lại máy. Kiểm tra log sau boot tại `/data/adb/modules/duywifi5gfull/module.log`.

- **Cập nhật OTA trong app Root**: Module đã gắn `updateJson` trỏ tới `https://raw.githubusercontent.com/Doanduy09/duywifi5gfull/main/update.json`. Khi có bản mới trên GitHub Releases, KernelSU / APatch / Magisk sẽ tự báo nút **Update** để anh nâng cấp trực tiếp, tự merge giữ nguyên lựa chọn trong `config.conf`.
- **Nút `Action` 1 chạm trong KernelSU / APatch (`action.sh`)**: Bấm trực tiếp trong app Root để xem thông số live (BBRv3, RPS, Wi-Fi 160 MHz, Hotspot, 5G) và áp dụng ngay sửa đổi ở `config.conf` không cần khởi động lại máy.
- **Gỡ sạch nguyên bản (`uninstall.sh`)**: Sao lưu cài đặt gốc trước khi chỉnh (`.orig_settings`) và tự khôi phục `psm_5G_mode`, `wifi_ap_chip_maxclient`, country code khi gỡ module.
- **Tùy chỉnh nhanh (`config.conf`)**: `WIFI_COUNTRY` (`US`/`DE` cho full công suất; `AUTO` giữ stock), `IGNORE_CAC` (`1`/`0`), `FULL_5G_NO_PSM`, `NET_TUNING`, `RPS_TUNE`.

## Cơ chế an toàn đa thiết bị

- `customize.sh` **không bao giờ** ghi đè nhị phân (`hostapd`, `semwifi-service.jar`) sang máy khác model/SHA256; khi cài trên máy khác (`S23/S24/S25/Fold/Flip/Exynos/MediaTek`), module tự bỏ qua patch nhị phân đặc thù và áp dụng toàn bộ tối ưu tương thích (`WCNSS_qcom_cfg.ini` Qualcomm kể cả `kiwi_v2` WCN7850 hoặc giữ nguyên blob RF trên Exynos/MediaTek, `SoftapOverlay` + fallback RRO, props, Country US, `psm_5G_mode`, BBR/TCP/RPS đa nhân).
- Ghi chú: Nếu dùng VPN/Proxy cục bộ (như `TPProxy`/`Xray`), hãy kiểm tra cấu hình bypass/routing khi dùng 5G cellular nếu ứng dụng chặn dữ liệu di động lúc khởi động.
