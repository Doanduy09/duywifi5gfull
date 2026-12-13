# DuyWiFi5GFull 1.1.0 · Balanced

Gói KernelSU đã kiểm thử ở bước cài trên Galaxy Z Flip5 SM-F731B, bản dựng F731BXXS5EYI1. Hiệu năng sau khởi động cần được đo trên máy.

## Hoạt động

- Ưu tiên BBRv3, BBR rồi CUBIC nếu kernel cung cấp. Thử đặt hàng đợi mặc định fq, giữ hàng đợi đang có của từng giao diện. RPS tính lại theo CPU online sau khi Android sẵn sàng và sau 30 giây.
- Android tự quản lý bộ đệm TCP, vùng Wi-Fi, DFS và chế độ tiết kiệm pin 5G. Không bật tắt Wi-Fi khi khởi động. Bản 1.1 không ghi Android Settings. Các giá trị do bản 1.0 ghi trước đây có thể còn lưu, vì bản cũ không sao lưu trạng thái ban đầu.
- Chỉ điều chỉnh hai tùy chọn độ rộng kênh Wi-Fi trên SM-F731B b5q F731BXXS5EYI1 khi thông tin build và vendor khớp lúc cài, INI có đúng một END và chưa có mount khác. Sau OTA hãy đánh giá lại khả năng tương thích.
- Gói dùng dịch vụ và overlay Samsung gốc. Các tệp nhị phân trong devices, common và sepolicy.rule của v1.0 không nằm trong ZIP. Đo lại 160 MHz và số máy khách sau khi khởi động. Chỉ số hotspot_setting là giá trị cài đặt, không phải số kết nối thực tế.

## Kiểm tra

Trong KernelSU chọn DuyWiFi5GFull → Action để đọc trạng thái. Xem module.log và previous.log trong /data/adb/modules/duywifi5gfull. Các mốc ghi gần lúc Android sẵn sàng, sau 30 giây và sau 5 phút. Kiểm tra ADSP, nhiệt, thuật toán TCP, RPS, hàng đợi và thông số bộ đệm sau đổi mạng. Mục Action chỉ đọc.

Khi cần hoàn tác, tắt module trong KernelSU rồi khởi động lại. Các thay đổi tạm thời của bản này hết hiệu lực sau khởi động khi đã tắt. Không sửa firmware, kernel hay cơ chế phục hồi ADSP. Nếu gặp lỗi khởi động lặp lại, ưu tiên khôi phục bằng phương án đã chuẩn bị riêng cho máy.

## Đóng gói

Chạy PowerShell từ thư mục repo: ./tools/build_module.ps1
Tệp đầu ra: dist/duywifi5gfull.zip. Chỉ đóng gói tám tệp theo danh sách trong script.
