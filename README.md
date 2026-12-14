# DuyWiFi5GFull

Samsung & Android Root Module (**KernelSU / KernelSU Next / APatch / Magisk**) tối ưu **Wi-Fi 160 MHz (2401/2402 Mbps)**, **Hotspot 32 thiết bị (UI/HAL)**, **5G NR + LTE-CA + TCP BBRv3/BBR + FQ + LITTLE-core RPS đa SoC**, hỗ trợ **cập nhật OTA trực tiếp qua `updateJson`**.

## Tính năng chính

1. **Mở rộng kết nối Điểm phát Wi-Fi (Hotspot Max Clients — Đa thiết bị)**
   - Tự dò `pm path com.samsung.android.wifi.softap.resources` hoặc các đường dẫn `/product`, `/system/product`, `/vendor`, `/odm`, `/system_ext` để bind-mount RRO `SoftapOverlay.apk` (`config_wifiHardwareSoftapMaxClientCount=32`, `priority=99`).
   - Tự fallback sang native module overlay (`/system/product/overlay/DuySoftapOverlay`) nếu thiết bị chưa có `SoftapOverlay` gốc (Android 12–16 / AOSP / dòng máy không phải Samsung).
   - Đồng bộ `vendor.wifiap.debug.maxclient`, `vendor.wifiap.defaultmaxclient`, `vendor.wifiap.maxclient` và `wifi_ap_chip_maxclient` ở boot.
   - Hỗ trợ bản vá `semwifi-service.jar` cho model đã kiểm chứng (`SM-F731B` / `b5q`, kiểm tra SHA256 nghiêm ngặt).

2. **Wi-Fi STA & Hotspot 5 GHz 160 MHz (2401 / 2402 Mbps) + công suất phát**
   - **Giữ `WIFI_COUNTRY=US` (mặc định) hoặc `DE`** trong [config.conf](config.conf) để đạt công suất TX / bảng kênh đầy đủ trên Samsung Qualcomm. `AUTO` giữ country stock/SIM (thường VN) có thể **hạ công suất 5 GHz** và giới hạn 160 MHz. Bản **v1.4.2+** bắt buộc cho mount `hostapd`/`semwifi` sau dirty update và overlay SoftAP đúng AOSP.
   - `US` = max STA/Hotspot power + 5 GHz 160 MHz (CH 36–64 / 149–165). `DE` = EU (160 MHz CH 36–64 + 2.4 GHz CH 12–13, vẫn dùng bảng công suất EU mạnh). Đổi trong `config.conf` (giữ lại khi OTA).
   - Trên Samsung chạy **Qualcomm (`qcacld-3.0`)**, tự động nhân bản `WCNSS_qcom_cfg.ini` gốc của chính thiết bị lúc flash và chèn trước marker `END` (không hạ cấp các máy Wi-Fi 7 nếu INI gốc đã cao hơn):
     - `gVhtChannelWidth=3` (nếu gốc `< 3`), `gStaPrefer80MHzOver160MHz=0`
     - `gEnableDFSMasterCap=1`, `gEnableSAPManadatoryChanList=0`, `gindoor_channel_support=1`, `g_mark_sap_indoor_as_disable=0`, `gSapAllowAllChannel=1`
     - `gIgnoreCAC` theo `IGNORE_CAC` trong `config.conf` (mặc định `1` = Hotspot 160 MHz phát tức thì, không chờ DFS ~60s)
     - `g_sta_sap_scc_on_dfs_chan=2` (chạy song song Wi-Fi 160 MHz + Hotspot 160 MHz)
     - `gSoftApMaxPeers=16` (ngưỡng an toàn firmware QCA/WCNSS tránh crash `RDDM`, không hạ cấp nếu gốc `> 16`; tầng UI/framework/hostapd vẫn mở `32` thiết bị)
   - Hỗ trợ bản vá `/vendor/bin/hw/hostapd` kênh 36 (`5180 MHz`, `op_class=129`, `VHT160/HE160`) thu hẹp ép `160 MHz` đúng dải `5180..5649 MHz` (`CH 36–64`, `100–128`) và tự chuyển kênh mặc định UI `149` sang `36` (`160 MHz`) cho thiết bị đã kiểm chứng SHA256 (`SM-F731B`), tương thích cả Single-Band và Dual-Band (`2,4 GHz + 5 GHz`).

3. **Tối ưu 5G, Tầng mạng nhân Linux, Pin & Nhiệt độ (`v1.1.0`)**
   - Tự tắt giới hạn tiết kiệm pin 5G (`psm_5G_mode=0` cho Single-SIM / `0,0` cho Dual-SIM), kiểm tra cả SIM 1 & SIM 2.
   - Tự chọn thuật toán kiểm soát nghẽn tốt nhất nhân hỗ trợ (`bbr3` → `bbr` → giữ nguyên gốc), hàng đợi `fq`, `tcp_notsent_lowat=131072`, `tcp_fastopen=3`, `tcp_mtu_probing=1`, `tcp_slow_start_after_idle=0`.
   - Bộ đệm TCP chuẩn chống hao RAM/pin nền (`tcp_rmem="4096 131072 16777216"`, `tcp_wmem="4096 65536 8388608"` trên máy `>= 6 GB` RAM) kèm nâng tối thiểu `rmem_max`/`wmem_max`/`netdev_max_backlog` không hạ cấp gốc.
   - **LITTLE-core RPS (`compute_rps_mask`) đa SoC**: tự tính bitmask CPU theo cụm nhân tiết kiệm điện của từng máy (Qualcomm SM8550/8650/8750, Exynos 8/10 nhân, MediaTek Dimensity), áp dụng cho `rmnet*`, `ccmni*`, `wlan*`, `swlan*`, `ap_br_*`, `ap*`; tự động áp dụng lại qua `ip monitor link` (ngủ trong kernel, `0%` CPU khi nhàn rỗi).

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
