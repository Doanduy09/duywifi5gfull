# DuyWiFi5GFull

Universal Samsung Root Module (**KernelSU / KernelSU Next / APatch / Magisk**) tối ưu toàn diện **Wi-Fi 160 MHz (2401/2402 Mbps)**, **Hotspot 32+ thiết bị**, và **5G Full Bandwidth (NR + LTE-CA + TCP BBRv3/BBR + FQ + Dynamic RPS)**.

## Tính năng chính

1. **Mở rộng kết nối Điểm phát Wi-Fi (Hotspot Max Clients)**
   - Gắn runtime RRO `SoftapOverlay.apk` (`config_wifiHardwareSoftapMaxClientCount=32`) khi ROM có overlay tương ứng.
   - Đồng bộ `vendor.wifiap.debug.maxclient`, `vendor.wifiap.defaultmaxclient`, `vendor.wifiap.maxclient` và `wifi_ap_chip_maxclient` ở boot.
   - Hỗ trợ bản vá `semwifi-service.jar` cho model đã kiểm chứng (`SM-F731B` / `b5q`, kiểm tra SHA256 nghiêm ngặt).

2. **Wi-Fi STA & Hotspot 5 GHz 160 MHz (2401 / 2402 Mbps)**
   - Mở khóa `Country Code = US` tự động cho driver Wi-Fi để chạy full kênh 5 GHz 160 MHz (`2401/2401 Mbps`).
   - Trên Samsung chạy **Qualcomm (`qcacld-3.0`)**, tự động nhân bản `WCNSS_qcom_cfg.ini` gốc của chính thiết bị lúc flash và chèn trước marker `END`:
     - `gVhtChannelWidth=3`, `gStaPrefer80MHzOver160MHz=0`
     - `gEnableDFSMasterCap=1`, `gEnableSAPManadatoryChanList=0`, `gindoor_channel_support=1`, `g_mark_sap_indoor_as_disable=0`, `gSapAllowAllChannel=1`
     - `gIgnoreCAC=1` (Hotspot 160 MHz phát tức thì, không chờ quét DFS 60 giây)
     - `g_sta_sap_scc_on_dfs_chan=2` (chạy song song Wi-Fi 160 MHz + Hotspot 160 MHz)
     - `gSoftApMaxPeers=16` (ngưỡng an toàn firmware QCA/WCNSS tránh crash `RDDM`; tầng UI/framework/hostapd vẫn mở `32` thiết bị)
   - Hỗ trợ bản vá `/vendor/bin/hw/hostapd` kênh 36 (`5180 MHz`, `op_class=129`, `VHT160/HE160`) có kiểm tra điều kiện `5000 <= freq < 5900` (giữ nguyên tương thích 2.4 GHz & 6 GHz) cho thiết bị đã kiểm chứng SHA256 (`SM-F731B`).

3. **Tối ưu 5G & Tầng mạng nhân Linux**
   - Tự tắt giới hạn tiết kiệm pin 5G (`psm_5G_mode=0` cho Single-SIM / `0,0` cho Dual-SIM).
   - Tự chọn thuật toán kiểm soát nghẽn tốt nhất nhân hỗ trợ (`bbr3` → `bbr` → `cubic`), hàng đợi `fq`, `tcp_mtu_probing=1`, `tcp_slow_start_after_idle=0`.
   - Tự co giãn buffer `tcp_rmem` / `tcp_wmem` theo dung lượng RAM (`MemTotal`) và tính toán mặt nạ CPU online cho `rmnet*` / `wlan*` RPS.

## Kết quả đo thực tế trên Galaxy Z Flip5 (`SM-F731B`, Viettel 5G)

- **Wi-Fi STA (`TPT Lam 5G`, 5180 MHz, 11ax)**: `2401 / 2401 Mbps`.
- **Hotspot (`DOAN DUY`, 5 GHz CH 36, 160 MHz) nối Windows 11 Intel AX211**: `2402 / 2402 Mbps`.
- **5G Viettel (`EN-DC LTE Band 3 + SecondaryServing NR`)**: `292.9 Mbps` (1 luồng) / `439.4 Mbps` (4 luồng song song).

## Cách build & cài đặt

```powershell
powershell -ExecutionPolicy Bypass -File tools/build_module.ps1
```

File flash sinh ra tại `dist/duywifi5gfull.zip`. Cài trực tiếp qua **KernelSU / APatch / Magisk Manager** rồi khởi động lại máy. Kiểm tra log sau boot tại `/data/adb/modules/duywifi5gfull/module.log`.

## Cơ chế an toàn đa thiết bị

- `customize.sh` **không bao giờ** ghi đè nhị phân (`hostapd`, `semwifi-service.jar`) sang máy khác model/SHA256; khi cài trên máy Samsung khác (`S23/S24/S25/Fold/Exynos`), module tự bỏ qua patch nhị phân đặc thù và áp dụng toàn bộ tối ưu tương thích (`WCNSS_qcom_cfg.ini` riêng của máy đó, `SoftapOverlay` nếu hợp lệ, props, Country US, `psm_5G_mode`, BBR/TCP/RPS).
- Ghi chú: Nếu dùng VPN/Proxy cục bộ (như `TPProxy`/`Xray`), hãy kiểm tra cấu hình bypass/routing khi dùng 5G cellular nếu ứng dụng chặn dữ liệu di động lúc khởi động.
