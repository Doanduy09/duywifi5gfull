# DuyWiFi5GFull

Samsung, OnePlus, Xiaomi & Android Root Module (**KernelSU / KernelSU Next / APatch / Magisk**) tối ưu **Wi-Fi 160 MHz (2401/2402 Mbps)**, **Hotspot 32 thiết bị (Additive RRO + HAL/prop)**, **5G NR + LTE-CA + Early BBRv3/FQ + Pure-POSIX Multi-SoC RPS**, hỗ trợ **cập nhật OTA trực tiếp qua `updateJson`**.

## Tính năng chính

1. **Mở rộng kết nối Điểm phát Wi-Fi (Hotspot Max Clients — Đa thiết bị, không xóa cấu hình gốc của hãng)**
   - Trên **`b5q` (Galaxy Z Flip5)** giữ nguyên bind-mount `SoftapOverlay.apk` đã kiểm chứng thực tế cùng bản vá SHA256-guarded `semwifi-service.jar` & `hostapd` CH36 `160 MHz`.
   - Trên mọi máy **Samsung khác (`Z Flip3/4`, `S23/S24/S25`, `Z Fold`, `Exynos`), OnePlus (`OxygenOS`), Xiaomi (`HyperOS/MIUI`) và AOSP**: tự động triển khai **Additive RRO** (`DuySoftapOverlay.apk`, package riêng `com.doanduy.wifi.softap.overlay`, `priority=999` tại duy nhất `/system/product/overlay/DuySoftapOverlay`) chồng lên trên RRO gốc, **bảo toàn 100% tính năng 6 GHz / Wi-Fi 7 11be / Dual-Band Bridged / WPA3-SAE của hãng** (tự nhận diện và bỏ qua an toàn trên Pixel dùng `com.google.android.wifi.resources`).
   - Đồng bộ `vendor.wifiap.debug.maxclient`, `vendor.wifiap.defaultmaxclient`, `vendor.wifiap.maxclient` và `wifi_ap_chip_maxclient` ở boot.

2. **Wi-Fi STA & Hotspot 5 GHz 160 MHz (2401 / 2402 Mbps) + công suất phát**
   - **Giữ `WIFI_COUNTRY=US` (mặc định) hoặc `DE`** trong [config.conf](config.conf) để đạt công suất TX / bảng kênh đầy đủ. Chọn **`DE`** nếu hay bắt Wi-Fi quán café/khách sạn phát **2.4 GHz Kênh 12–13** (vẫn hỗ trợ 5 GHz 160 MHz CH 36–64).
   - Trên mọi máy **Qualcomm (`qca6390`/`qca6490`/`kiwi_v2`/`peach_v2`, Samsung/OnePlus/Xiaomi)**, tự động nhân bản `WCNSS_qcom_cfg.ini` gốc của máy và tự **refresh lại lúc boot** nếu ROM OTA cập nhật file gốc hoặc khi anh đổi `IGNORE_CAC` trong `config.conf`:
     - `gVhtChannelWidth=3` (không hạ cấp nếu Wi-Fi 7 gốc `> 3`), `gStaPrefer80MHzOver160MHz=0`
     - `gEnableDFSMasterCap=1`, `gEnableSAPManadatoryChanList=0`, `gindoor_channel_support=1`, `g_mark_sap_indoor_as_disable=0`, `gSapAllowAllChannel=1`
     - `gIgnoreCAC` theo `IGNORE_CAC` trong `config.conf` (`1` = phát 160 MHz tức thì, không chờ DFS ~60s)
     - `g_sta_sap_scc_on_dfs_chan=2` (chạy song song Wi-Fi 160 MHz + Hotspot 160 MHz)
     - `gSoftApMaxPeers=16` (ngưỡng an toàn firmware QCA chống crash `RDDM`, không hạ cấp nếu gốc `> 16`; tầng UI/framework/hostapd vẫn mở `32` thiết bị)
   - Không bao giờ cưỡng bức tắt Wi-Fi khi đang phát Hotspot, đang gọi VoWiFi/di động, hoặc khi boot chưa kết nối xong AP (`mDriverCountryCode=null`).

3. **Tối ưu 5G, Tầng mạng nhân Linux, Pin & Nhiệt độ (`v1.5.0`)**
   - Tự tắt giới hạn tiết kiệm pin 5G (`psm_5G_mode=0` Single-SIM / `0,0` Dual-SIM), chống làm hỏng bản sao lưu khi Direct Boot (BFU).
   - Bật sớm `bbr3`/`bbr` + `fq` ngay từ `post-fs-data.sh` (trước khi `rmnet`/`wlan` tạo) kết hợp `tc qdisc replace ... root fq`; trên kernel chỉ có `cubic` (như Z Flip3 / Exynos / MediaTek stock) tự giữ `fq_codel`/stock tránh mất AQM.
   - **Pure-POSIX Multi-SoC RPS (`RPS_PROFILE=balanced|performance`)**: không phụ thuộc `awk`/`libm`, tự nhận đúng cụm nhân trên `SM8350/SM8475/SM8550/SM8650/SM8750`, `Exynos 2400` 10 nhân và `Dimensity 9300+`; lưu `rps_cpus` gốc của hãng để rollback trung thực.
   - Watcher sự kiện `ip monitor link` lọc bỏ `NO-CARRIER`/`state DOWN`, gộp burst 2s, tự khôi phục Country Code sau khi tắt Chế độ máy bay, và diệt sạch cả process group (`PGID`) khi bấm `Action` hoặc gỡ module (0 tiến trình mồ côi).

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
