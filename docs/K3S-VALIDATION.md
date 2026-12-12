# Biên bản nghiệm thu

Ngày kiểm tra 05/12/2026 UTC. HEAD nguồn c160dc0, bộ manifest là thay đổi trong working tree. Kiến trúc đích gồm ubuntu-vm trên Dell và hai agent trên hai máy vật lý khác. Phiên bản K3s và digest thực chạy trên cụm chờ ghi sau triển khai.

| Tiêu chí | Trạng thái | Quan sát |
| --- | --- | --- |
| Manifest và script | Đạt ở bước kiểm tra tĩnh | bash -n deploy/k3s/deploy.sh thành công. kubeconform -strict -summary deploy/k3s/*.yaml báo 15 tài nguyên hợp lệ, 0 lỗi, 0 bỏ qua. |
| Image ứng dụng | Đạt ở registry | Truy vấn HEAD tới Docker Hub trả HTTP 200 và digest trùng khớp cho cả hai image ghim trong app.yaml. |
| Ba node Ready | Chưa đạt | Dell đã bật lại ubuntu-vm. Trong guest, command -v k3s chưa trả đường dẫn, sudo -n yêu cầu xác thực. WSL chưa có kubeconfig và chưa xác định được hai VM agent. |
| Một lệnh deploy, Job hoàn tất, các pod Ready | Chưa kiểm chứng | Chờ cụm và secret. Chạy deploy/k3s/deploy.sh trên server rồi lưu kết quả kubectl -n trang-truyen-k3s get jobs,pods -o wide. |
| Truy cập qua tailnet và health | Chưa kiểm chứng | Sau khi deploy, dùng thiết bị khác trong tailnet mở APP_URL/api/health và ghi HTTP status cùng phản hồi. |
| Đăng ký và xác minh | Chưa kiểm chứng | Đăng ký trên URL K3s, mở hộp thư Mailpit của namespace K3s, dùng liên kết và ghi trạng thái tài khoản sau xác minh. Lược bỏ token. |

Để hoàn tất biên bản, ghi phiên bản server/agent từ kubectl get nodes -o wide, node chứa từng PVC từ kubectl describe pv, imageID trong status.containerStatuses của web/worker, commit chứa manifest và thời điểm demo. Đối chiếu với [runbook](K3S.md).

## Triển khai ngày 09/12/2026 (UTC)

Đặc tả áp dụng ở lần này là `spec.md` tại gốc repo. Cụm mới dùng K3s `v1.37.3+k3s1`, SQLite và namespace `trang-truyen-k3s`. UID của namespace `kube-system` là `238f15f7-6fea-4601-a9a6-7c4304dca6bb`. Địa chỉ ứng dụng đã chọn là `http://100.66.227.69:8080`. MagicDNS đang tắt trên toàn tailnet. Tailscale Serve chuyển luồng TCP trên cổng 8080 đến HTTP loopback để Host dạng IP hoạt động.

| Thành phần | Kết quả đã đo |
| --- | --- |
| Gigabyte | Domain dùng 2 vCPU và 4096 MiB RAM cố định. Guest nhận 3830 MiB khả dụng cho Linux; node server có InternalIP 100.66.227.69. |
| Acer | Agent có InternalIP 100.81.65.18. Pod Acer phân giải Service trên Gigabyte và tải đủ 1.048.576 byte qua overlay. |
| Web / migration | Image Docker Hub `hezikaneki/trang-truyen@sha256:a16ebdf3ca0620b1a0ea58b03b99ca602f057313545e742d0d9fd51de94ddc43` đã pull trên Gigabyte. |
| Worker | Image Docker Hub `hezikaneki/trang-truyen@sha256:7d08f3ef4d7cea01eebfe7109c5644f1a63ee78ceca4a47f299f6e3ee2568ba6` đã pull trên Acer. |

Trên Gigabyte, bộ manifest dùng để triển khai nằm ở `~/novel-k3s/deploy/k3s`, kubeconfig của người vận hành nằm ở `~/.kube/config`. File `~/.config/novel-k3s/app.env` chứa thông tin đăng nhập quản trị mới và có quyền 0600. Để dùng kubectl trong phiên SSH, đặt `export KUBECONFIG=$HOME/.kube/config`.

### Kiểm tra tiếp ngày 10/12/2026 UTC

Đã bật lại VM Gigabyte từ libvirt. Server Gigabyte và agent Dell đều Ready với K3s `v1.37.3+k3s1`. Dell mang nhãn `novel-worker=true`; cả bảy container Compose trên Dell đang chạy. Pod ở Dell đã phân giải tên Service và tải đủ 1 MiB từ pod ở Gigabyte qua mạng cụm. SHA-256 là `30e14955ebf1352266dc2ff8067e68104607e750abb9d3b36582b8af909fcb58`. Đã dọn các tài nguyên thử mạng.

Lúc 13:12 UTC, Acer chưa kết nối lại sau khi server khởi động. Node chuyển sang NotReady. Bốn PVC đang chờ pod sử dụng theo WaitForFirstConsumer. Lần triển khai ứng dụng và phép thử mất nguồn Dell đang chờ Acer trở lại.
Dell đã pull đúng digest worker và chạy thành công tiến trình Node.js từ image đó. Pod thử image đã được xóa.

### Triển khai và kiểm chứng dữ liệu ngày 10/12/2026 UTC

Sau khi Acer kết nối lại, đã bật domain `acer-vm` và kiểm tra cả ba node Ready. PostgreSQL, Redis, Mailpit và web (gồm Caddy) chạy trên Gigabyte. Worker ban đầu chạy trên Dell. Bốn PV `local-path` đều có node affinity tới `gigabyte-vm`. Dung lượng trống trên đĩa Gigabyte sau backup khoảng 17 GiB.

| Phép kiểm | Kết quả |
| --- | --- |
| Cơ sở dữ liệu mới | Sau migration và seed, truy vấn bảng Story trả về 0 hàng. Trình duyệt trên WSL Gigabyte đăng nhập được bằng admin mới qua IP Tailscale. |
| Email và phiên đăng nhập HTTP | Đăng ký trên web, nhận thư ở Mailpit, mở liên kết xác minh đúng origin, đăng nhập được bằng tài khoản vừa tạo. Worker Dell đã xử lý job gửi thư. |
| Truyện và ảnh thử | ID `cmxhm2flc00065p010xrljd8l`. Ảnh bìa do ứng dụng xử lý có SHA-256 `a5fa9a1fe9e6774d5660cb14503e5e37ea98eab54b2414a7c2fcbe094030dbfc`. |
| Backup và restore | Job `backup-check-1796910432` tạo dump 71.801 byte. Đã dùng pg_restore phục hồi vào database thử, đối chiếu đúng ID truyện rồi xóa database thử. |
| Thay pod và chạy lại deploy | Thay pod PostgreSQL và xác minh cùng ID truyện. Chạy lại deploy với Secret và các PVC cũ, Job schema hoàn tất, web và worker Ready. Phiên đăng nhập trước đó mở được cùng truyện, checksum ảnh vẫn khớp. |
| Khởi động ứng dụng | Script đưa APP_URL và app.env vào cùng một nguồn env-file cho kubectl. Lần migration đầu phải retry do Corepack tải pnpm qua mạng. Lần deploy sau gọi cùng hai script migration/seed bằng npm đi kèm image và chạy worker bằng tsx đã đóng gói trong image. |

URL vận hành là [Trang Truyện qua Tailscale](http://100.66.227.69:8080). Tài khoản quản trị là `admin@novel.test`. Đọc riêng trường `ADMIN_PASSWORD` trong file quyền 0600 trên Gigabyte khi cần đăng nhập.

Phép thử tắt nguồn guest ngày 10/12 đã dừng trước khi worker chuyển sang Acer. Máy vật lý Dell vẫn chạy. Đã bật lại ubuntu-vm, xác minh NIC up và cả ba node Ready. Theo điều chỉnh của người dùng, lần thử tiếp theo chỉ ngắt rồi nối lại NIC của ubuntu-vm. Kiểm tra worker Dell Ready và xử lý được job trước khi bắt đầu.

### Kết quả thử mất kết nối VM Dell ngày 10/12/2026 UTC

Trước phép thử, worker Dell đã trở lại Ready và xử lý xong job gửi thư số 18. Phép thử dùng `virsh domif-setlink` với NIC đang chạy của `ubuntu-vm`. Hypervisor và VM Dell đều hoạt động trong suốt phép thử. Hẹn giờ trên hypervisor dùng để nối lại NIC nếu phiên điều khiển bị gián đoạn.

| Mốc UTC | Quan sát |
| --- | --- |
| 13:55:37 | Bắt đầu ngắt NIC của VM Dell. Hypervisor xác nhận guest `running` và NIC `down`. |
| 13:56:33 | Quan sát trạng thái Ready của node Dell chuyển thành `Unknown`. |
| 14:01:41 | Quan sát pod thay thế trên Acer, UID `fa7823e6-6c0c-4347-9170-93c4bcf45f92`. |
| 14:01:57 | Worker trên Acer báo Ready. |
| 14:02:08 | Nối lại NIC sau khi xác minh job và dữ liệu. |

Worker Acer xử lý job gửi thư số 30 trong khi NIC VM Dell còn ngắt. Trình duyệt nhận thư qua Mailpit, mở liên kết xác minh và đăng nhập được. Tất cả 72 mẫu kiểm tra `/api/health` đều thành công trong quá trình chờ worker thay thế. Trình duyệt mở lại cùng ID truyện và đối chiếu đúng SHA-256 của ảnh bìa. Sau khi nối mạng, cả ba node Ready, chỉ còn một worker K3s trên Acer và đủ bảy container Compose đang chạy trên Dell.
