# Đặc tả triển khai Trang Truyện trên cụm K3s ba VM

## 1. Mục tiêu và phạm vi

### 1.1 Mục tiêu

Dựng một cụm K3s mới với bộ dữ liệu hoàn toàn mới, trong đó:

- **Gigabyte** chạy K3s server và giữ toàn bộ dữ liệu (PostgreSQL, Redis, ảnh tải lên, backup).
- **Dell** chạy worker xử lý hàng đợi trong điều kiện bình thường.
- **Acer** nhận worker thay thế do K3s tự khởi tạo khi VM Dell mất kết nối.
- Người dùng truy cập **cùng một URL HTTP trong tailnet** trước, trong và sau phép thử.

### 1.2 Phạm vi phục hồi tự động

Chỉ gồm một kịch bản: **worker chuyển từ Dell sang Acer**. Web và dữ liệu luôn ở Gigabyte để giữ quyền truy cập ảnh.

### 1.3 Ngoài phạm vi

- Không nhập dump, ảnh, Redis hoặc secret từ bản Compose trên Dell.
- Không có HA cho control plane, PostgreSQL hay web.
- Không sao lưu ảnh (CronJob chỉ sao lưu PostgreSQL).
- Không mở Internet công khai (Tailscale Funnel luôn tắt).

---

## 2. Node và tài nguyên

| Máy vật lý | VM | IP Tailscale | Vai trò | Cấu hình mục tiêu |
| --- | --- | --- | --- | --- |
| Gigabyte | `gigabyte-vm` | `100.66.227.69` | Server duy nhất; chạy pod ứng dụng và pod lưu trữ | 2 vCPU, **4 GiB RAM cố định**, đĩa 24 GiB |
| Dell | `ubuntu-vm` | `100.67.144.107` | Agent ưu tiên cho worker; ngắt mạng VM trong phép thử | 2 vCPU, 2 GiB RAM cố định, dùng đĩa hiện có |
| Acer | `acer-vm` | `100.81.65.18` | Agent nhận worker thay thế | 4 vCPU, 4 GiB RAM cố định, đĩa 32 GiB |

**Yêu cầu về tài nguyên**

1. Nâng RAM Gigabyte từ preset 2 GiB lên 4 GiB trước khi cài, vì VM này chạy đồng thời control plane, web và PostgreSQL.
2. Cập nhật preset và cấu hình domain bền vững; kiểm tra bộ nhớ WSL còn trống; xác minh RAM bên trong guest sau khi khởi động.
3. Giữ trần CPU/RAM của từng VM cố định. Áp lực RAM có thể khiến Linux kết thúc tiến trình hoặc Kubernetes thu hồi pod dù VM vẫn chạy.
4. Phép thử mất node chỉ ngắt liên kết mạng ảo của ubuntu-vm. Cả VM và máy Dell vật lý phải tiếp tục chạy.

---

## 3. Cụm và mạng

### 3.1 Kiểm tra trước khi cài

Trên mỗi VM, xác minh:

- hostname và địa chỉ trên `tailscale0`;
- đường kết nối đến hai peer còn lại;
- dung lượng đĩa trống, đồng bộ giờ, quyền sudo;
- khả năng pull image;
- có sẵn K3s, volume cũ hoặc workload đang chạy hay không.

Dell còn có bản Compose riêng. Nếu gặp cụm hoặc volume đã dùng, **nhận diện chủ sở hữu trước khi chọn đích cài mới**.

### 3.2 Phiên bản và CIDR

- Chọn một bản K3s **stable cụ thể**, ghi phiên bản đầy đủ và cài đúng phiên bản đó trên cả ba VM.
- Mặc định CIDR pod là `10.42.0.0/16`, Service là `10.43.0.0/16`. Đối chiếu với route của WSL, libvirt và tailnet; chọn hai dải trống **trước khi khởi tạo**.

### 3.3 Server (Gigabyte)

| Tham số | Giá trị |
| --- | --- |
| Datastore | SQLite tích hợp |
| `node-name` | `gigabyte-vm` |
| `node-ip` / `advertise-address` | `100.66.227.69` |
| `flannel-iface` | `tailscale0` |
| TLS SAN | địa chỉ API dùng khi join |
| Thành phần bật | Flannel VXLAN, CoreDNS, local-path provisioner |
| Thành phần tắt | Traefik, ServiceLB (đường vào web dùng Tailscale Serve) |

### 3.4 Agent (Dell, Acer)

- Join qua `https://100.66.227.69:6443` bằng token của server.
- Đặt `node-name` và `node-ip` theo bảng ở mục 2; dùng `tailscale0` cho Flannel.
- Lưu token trong file chỉ root đọc.
- TLS của API Kubernetes độc lập với HTTP của trang truyện.

### 3.5 Firewall

| Cổng | Phạm vi cho phép |
| --- | --- |
| TCP 6443 → Gigabyte | Chỉ agent và máy quản trị được phép |
| UDP 8472 (VXLAN) | Giữa ba VM, qua tailnet |
| TCP 10250 (kubelet) | Giữa các node cần truy cập kubelet |

Kiểm tra firewall trên cả các giao diện khác, đặc biệt với VXLAN. Xác minh:

- phân giải DNS của Service;
- kết nối TCP giữa pod khác node;
- truyền payload lớn qua overlay.

### 3.6 Truy cập quản trị

- Trên Gigabyte, dùng kubeconfig riêng cho người vận hành, quyền file `0600`.
- `kubectl get nodes -o wide` phải thấy đúng ba node `Ready` với InternalIP khớp bảng ở mục 2.
- Ghi UID của namespace `kube-system` làm `CLUSTER_UID` cho công cụ deploy.

---

## 4. Bố trí pod và volume

### 4.1 Nhãn node và ràng buộc

Namespace: `trang-truyen-k3s`.

| Nhãn | Gán cho |
| --- | --- |
| `novel-storage=true` | Gigabyte |
| `novel-worker=true` | Dell, Acer |

Áp dụng ràng buộc vào pod template **ngay từ lần tạo đầu tiên** (kể cả template của CronJob) để local-path tạo volume đúng máy.

### 4.2 Thành phần

| Thành phần | Vị trí / số lượng | Dữ liệu và giao tiếp |
| --- | --- | --- |
| PostgreSQL 16 | Gigabyte, 1 replica, `Recreate` | PVC `db` 3 GiB; database và user `novel`; Service `postgres:5432` |
| Redis 7 | Gigabyte, 1 replica, `Recreate` | PVC `redis` 1 GiB; bật AOF, chính sách `noeviction`; Service `redis:6379` (hàng đợi và heartbeat) |
| Web + Caddy | Gigabyte, 1 pod hai container, `Recreate` | PVC `uploads` 2 GiB; web ghi `/app/uploads`, Caddy đọc `/srv/uploads` và phục vụ `/uploads/*`; Service `web:8080` |
| Worker | 1 replica; **bắt buộc** node có `novel-worker=true`; **ưu tiên** hostname `ubuntu-vm` (preferred node affinity) | Kết nối Redis và PostgreSQL qua Service DNS; không gắn PVC local; Acer phải đủ allocatable để nhận pod |
| Mailpit | Gigabyte, 1 replica | SMTP nội bộ 1025, UI nội bộ 8025; hộp thư có thể mất khi tạo lại pod |
| Job schema | Gigabyte, một Job cho mỗi lượt migration | Dùng image web, chạy migration rồi seed; kết nối PostgreSQL qua Service |
| CronJob backup | Gigabyte, 02:00 UTC hằng ngày, `concurrencyPolicy: Forbid` | PVC `backups` 1 GiB; dump PostgreSQL dạng custom, giữ ~7 ngày theo script trong repo |

### 4.3 Lưu trữ

- Bốn PVC (`db`, `redis`, `uploads`, `backups`) dùng `local-path`, ReadWriteOnce. Kiểm tra mỗi PV có node affinity trỏ về Gigabyte.
- Dung lượng yêu cầu của PVC local-path **không** bảo đảm giới hạn ghi trên filesystem. Kiểm tra dung lượng đĩa thật trước deploy và sau backup.

### 4.4 Tài nguyên

- Đặt CPU/memory requests theo mức đo khi khởi động và khi xử lý một job thực.
- Chỉ nghiệm thu khi: Dell còn đủ tài nguyên cho worker trong lúc Compose hoạt động, **và** Acer còn đủ tài nguyên cho chính worker đó.

### 4.5 Hành vi khi có sự cố

| Sự cố | Kết quả |
| --- | --- |
| Pod PostgreSQL bị thay | Pod mới trên Gigabyte mở lại cùng PVC. Chỉ một tiến trình sở hữu volume nên không cần đồng bộ replica |
| Gigabyte mất nguồn | API điều phối, web và dữ liệu cùng gián đoạn đến khi máy phục hồi |
| Mất đĩa Gigabyte | PVC và dump cục bộ đều có thể mất; ảnh nằm ở PVC riêng và không được backup |
| VM Dell mất kết nối | Worker chuyển sang Acer (phạm vi của bài thử này) |

---

## 5. Quy trình triển khai

### 5.1 Khởi tạo tài nguyên nền

1. Tạo namespace, bốn PVC mới và Secret `app-secret` với các khóa:

   | Khóa | Yêu cầu |
   | --- | --- |
   | `AUTH_SECRET` | Ngẫu nhiên, ≥ 32 ký tự |
   | `ADMIN_PASSWORD` | Ngẫu nhiên, ≥ 12 ký tự |
   | `ADMIN_EMAIL` | Tài khoản quản trị của môi trường mới |
   | `POSTGRES_PASSWORD` | Riêng, không dùng chung với khóa khác |
   | `DATABASE_URL` | Trỏ tới database `novel` ở Service `postgres`; mã hóa URL phần mật khẩu nếu có ký tự đặc biệt |

2. Lưu thông tin đăng nhập **ngoài Git** để người vận hành nhận được. Khi chạy lại, giữ nguyên Secret và PVC.
3. Tạo ConfigMap từ `deploy/k3s/app.env`, `Caddyfile` và `scripts/backup.sh`, với:
   - `SEED_DEMO=false`;
   - SMTP trỏ Mailpit;
   - `REDIS_URL=redis://redis:6379`;
   - `APP_URL=http://100.66.227.69:8080` (IP Tailscale đã chọn vì MagicDNS đang tắt).

### 5.2 Chỉnh phụ thuộc HTTPS (trước khi chạy deploy)

- `deploy/k3s/deploy.sh`: đổi điều kiện kiểm tra `APP_URL`, cổng và lệnh Serve sang HTTP 8080.
- `deploy/k3s/Caddyfile`: gửi `X-Forwarded-Proto http` về web; giữ Host khớp `APP_URL`.
- Kiểm thử cookie đăng nhập, CSRF, redirect và liên kết xác thực email bằng URL HTTP thực từ trình duyệt trong tailnet.

### 5.3 Triển khai ứng dụng

1. Áp dụng hạ tầng; đợi PostgreSQL, Redis và Mailpit `Ready`.
2. Dùng **digest** image web và worker trong manifest, đã xác minh pull được trên các node đích.
3. Tạo Job chạy `pnpm db:migrate && pnpm db:seed`; đợi `Complete` **trước khi** mở web và worker.
4. Web khởi động bằng `node server.js`.
5. Khi triển khai lại: dùng migration hiện có; seed phải chạy lặp an toàn trên cùng database.

### 5.4 Đưa web lên tailnet

1. Trên Gigabyte, chạy systemd user service trong repo để giữ `127.0.0.1:18080` forward đến Service `web:8080`. Bật linger để service sống qua logout và reboot.
2. Chuyển tiếp nguyên luồng HTTP qua TCP để chấp nhận Host là IP: `tailscale serve --bg --tcp=8080 tcp://127.0.0.1:18080`.
3. Giới hạn truy cập cổng 8080 theo tailnet; giữ Funnel tắt.
4. PostgreSQL, Redis, SMTP và UI Mailpit chỉ dùng ClusterIP.

### 5.5 Bảo vệ khi deploy

Script hiện tại phải giữ nguyên: khóa chống deploy đồng thời, kiểm tra UID cụm, kiểm tra Secret bắt buộc và thứ tự chờ rollout.

Nếu Job schema lỗi: đọc log Job, sửa lỗi **trước khi** triển khai web, rồi chạy lại trên cùng bộ volume.

### 5.6 Biên bản triển khai

Ghi lại: tên node, phiên bản K3s đầy đủ, digest hai image, URL thực và kết quả các phép kiểm tra ở mục 6.

---

## 6. Nghiệm thu

| Phép thử | Điều kiện đạt |
| --- | --- |
| **Bố trí ban đầu** | Ba node `Ready`. `kubectl -n trang-truyen-k3s get pods -o wide` cho thấy web và kho dữ liệu ở Gigabyte, worker ở Dell. Nếu scheduler chọn Acer ngay từ đầu: kiểm tra requests, allocatable, taint, affinity rồi thiết lập lại điều kiện ban đầu trước khi thử mất node |
| **Dữ liệu mới** | Đăng nhập được bằng admin mới. Không có truyện hoặc ảnh cũ từ Dell. Tạo một truyện và tải một ảnh; lưu ID truyện và checksum ảnh để đối chiếu |
| **Truy cập từ tailnet** | Mở URL HTTP từ thiết bị khác. `/api/health` thành công. Đăng ký tài khoản thử, đọc thư qua port-forward Mailpit, mở liên kết xác thực, đăng nhập được. Tải lại ảnh cho đúng checksum ban đầu |
| **Khởi động lại pod dữ liệu** | Tạo lại riêng pod PostgreSQL, đợi `Ready`, truyện còn đúng ID. Tạo lại pod web, ảnh còn nguyên. Tên PVC và PV trước/sau trùng nhau |
| **Backup** | Tạo Job thủ công từ CronJob, đợi `Complete`. Khôi phục dump vào database thử riêng và đối chiếu truyện theo ID. Ghi kích thước dump để đánh giá dung lượng giữ bảy ngày |
| **Chạy lại deploy** | Áp dụng lại cùng cấu hình. Migration/seed hoàn tất; đăng nhập cũ còn dùng được; truyện và ảnh thử còn nguyên |

---

## 7. Phép thử mất Dell

### 7.1 Chuẩn bị

1. Xác minh worker đang chạy trên Dell và đã xử lý được một job. Ghi pod UID, node, thời gian, trạng thái job.
2. Xác nhận cửa sổ ngắt mạng của VM, vì các kết nối tới Compose trên VM sẽ gián đoạn.

### 7.2 Thực hiện

1. Từ hypervisor Dell, đối chiếu UUID và MAC của ubuntu-vm, đặt hẹn giờ tự nối lại mạng rồi dùng virsh domif-setlink với trạng thái down cho NIC đang chạy. Xác minh guest vẫn running. Giữ nguyên manifest và pod.
2. Bắt đầu theo dõi node, pod và event từ Gigabyte.
3. Ghi hai mốc thời gian:
   - Dell chuyển `Ready` → `Unknown`/`NotReady`;
   - worker UID mới xuất hiện trên Acer.

   Với toleration mặc định, thời gian chờ thu hồi thường khoảng **300 giây** sau khi node bị đánh dấu unreachable, cộng thời gian phát hiện, lập lịch và khởi động. Đo thời gian thực tế.
4. Trong lúc VM Dell mất mạng, gửi một thao tác có sinh job từ web; ghi ID và xác minh worker trên Acer xử lý đến trạng thái hoàn tất. Kiểm tra kết quả nghiệp vụ, truyện và checksum ảnh.

   > Lưu ý: heartbeat dùng chung trong Redis có thể còn giá trị từ pod trước, nên riêng readiness probe chưa đủ chứng minh chuyển tải thành công.

### 7.3 Khôi phục

1. Nối lại NIC bằng virsh domif-setlink với trạng thái up; đợi đủ ba node `Ready`.
2. Kiểm tra chỉ còn **một** worker hoạt động và Compose trên Dell chạy bình thường.
3. Worker khỏe trên Acer có thể tiếp tục ở đó. Khi cần lặp lại phép thử, tái tạo worker có kiểm soát rồi xác nhận vị trí thực tế.

### 7.4 Tiêu chí đạt

Phép thử đạt khi **đồng thời**:

- worker mới xử lý được job trên Acer;
- người vận hành không phải sửa manifest hay di chuyển volume trong lúc VM Dell mất kết nối;
- trang truyện vẫn đọc được dữ liệu qua cùng URL.
