# Nhật ký triển khai K3s

## 05/12/2026 · Kiểm kê từ WSL

Repo tại commit c160dc0 đã có hai target Docker, luồng migrate/seed trong CMD web, cấu hình Compose, API health và script pg_dump. Đã đối chiếu [spec](K3S-SPEC.md) với những thành phần này. Cấu hình CPU host-model từng được áp dụng trên Dell cần được kiểm tra cả trên hai VM agent mới.

Đã chạy tailscale status, SSH theo alias dell và ubuntu-vm. Alias LAN của Dell bị từ chối kết nối. SSH qua IP tailnet của Dell thành công. Trên Dell, virsh list --all cho thấy ubuntu-vm đang tắt. Đã chạy virsh start ubuntu-vm. Sau khi VM lên, SSH vào guest cho thấy bảy container Compose đang chạy, chưa tìm thấy k3s, sudo cần xác thực, filesystem gốc còn 19 GiB. Chưa có thông tin định danh hai VM agent.

## Bộ triển khai được thêm trong repo

- [Hạ tầng](../deploy/k3s/infra.yaml) dùng ClusterIP cho PostgreSQL, Redis và Mailpit, PVC riêng cho DB, Redis, ảnh và dump. Mỗi dịch vụ dữ liệu dùng một replica với chiến lược Recreate phù hợp lab một bản dữ liệu.
- [Job theo lần chạy](../deploy/k3s/migration.yaml) dùng image web để migrate và seed trước khi web mới được chạy. [Deployment web](../deploy/k3s/app.yaml) gọi node server.js trực tiếp. Caddy nằm trong cùng pod để đọc được cùng volume ảnh cục bộ. Worker chạy độc lập và báo sẵn sàng qua heartbeat Redis. CronJob gọi lại script backup từ repo.
- [Lệnh triển khai](../deploy/k3s/deploy.sh) nhận UID cụm và URL, kiểm tra ba node, chờ các Deployment và Job với timeout, tái nạp cấu hình rồi kiểm tra URL. Digest của hai image lấy từ bản chạy trên Dell đã ghi trong session, được đối chiếu lại với Docker Hub. Cấu hình lab dùng dữ liệu mới.
- Chọn Serve HTTPS riêng ở 8443, chuyển qua loopback trên server. [Unit systemd](../deploy/k3s/trang-truyen-forward.service) nối lại khi pod web thay đổi. Serve và port-forward thích hợp demo nội bộ, phụ thuộc vào server và kubeconfig của người vận hành. Cần xác minh đường truy cập này trực tiếp trên cụm.
- [Quy trình cho người vận hành](K3S.md) ghi từng bước trên ba VM. [Biên bản](K3S-VALIDATION.md) ghi kết quả và phần đang chờ. README gốc có liên kết tới hướng dẫn.

Tham khảo [K3s quick start](https://docs.k3s.io/quick-start), [yêu cầu mạng](https://docs.k3s.io/installation/requirements), [local storage](https://docs.k3s.io/add-ons/storage) và [Tailscale Serve](https://tailscale.com/kb/1242/tailscale-serve).
