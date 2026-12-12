# Chạy Trang Truyện trên K3s

Đọc [đặc tả](../spec.md), [quyết định triển khai](K3S-IMPLEMENTATION.md) và [biên bản thực nghiệm](K3S-VALIDATION.md). Các lệnh bên dưới là quy trình cho cụm đích. Biên bản ghi bước nào đã thực sự chạy.

    Gigabyte / gigabyte-vm (server) ── Tailscale ── Dell / ubuntu-vm (agent)
                              └─ Tailscale ── Acer / acer-vm (agent)

    Trình duyệt → HTTP trong tailnet :8080 → Tailscale Serve trên server
      → localhost:18080 → kubectl port-forward → Service web → Caddy
      → Next.js hoặc PVC ảnh. Web → PostgreSQL và Redis → worker → Mailpit.

## Chuẩn bị cụm

Trên từng máy vật lý, chuẩn bị một VM Ubuntu với tên duy nhất, CPU amd64 hỗ trợ SSE4.2 (libvirt host-model đã dùng được trên Dell), dung lượng cho image và PVC, và kết nối Internet để pull image. Kiểm tra bằng lscpu, free -h và df -h /. Server Gigabyte được cấp 2 vCPU và 4 GiB RAM. Dell dùng 2 GiB RAM và còn chạy Compose. Theo [yêu cầu K3s](https://docs.k3s.io/installation/requirements), riêng server cần tối thiểu 2 CPU/2 GB, còn phải tính phần ứng dụng.

Trên từng VM, kết nối cùng tailnet, kiểm tra tailscale ip -4 và tailscale ping giữa từng cặp VM. Cho phép TCP 6443 từ agent tới server, UDP 8472 giữa ba node cho Flannel VXLAN, TCP 10250 giữa node theo nhu cầu kubelet, và TCP 8080 từ thiết bị demo tới server trong chính sách tailnet. Chọn dải Pod/Service không trùng với các mạng hiện hữu. Kiểm tra cổng Compose bằng docker ps trên Dell.

Trên VM server, dùng tài khoản có sudo. Ghi phiên bản K3s stable đã duyệt vào biến VERSION trên cả ba VM. Cài cùng phiên bản. Chọn tailscale0 làm mạng liên node và tắt Traefik/ServiceLB để không tranh cổng với Compose.

```sh
VERSION=v1.37.3+k3s1
curl -fsSL https://get.k3s.io -o /tmp/install-k3s.sh
sudo env INSTALL_K3S_VERSION="$VERSION" sh /tmp/install-k3s.sh server \
  --node-ip="$(tailscale ip -4)" --flannel-iface=tailscale0 \
  --advertise-address="$(tailscale ip -4)" --tls-san="$(tailscale ip -4)" --disable=traefik --disable=servicelb
sudo systemctl is-active k3s
install -d -m 700 ~/.kube
sudo install -m 600 -o "$(id -u)" -g "$(id -g)" /etc/rancher/k3s/k3s.yaml ~/.kube/config
export KUBECONFIG="$HOME/.kube/config"
```

Trên mỗi VM agent, đặt SERVER_IP bằng IP tailnet của server. Chuyển token từ /var/lib/rancher/k3s/server/node-token trên server qua kênh SSH riêng vào tệp /etc/rancher/k3s/join-token chỉ root đọc. Chạy trên agent với sudo:

```sh
: "${VERSION:?}" "${SERVER_IP:?}"
curl -fsSL https://get.k3s.io -o /tmp/install-k3s.sh
sudo env INSTALL_K3S_VERSION="$VERSION" K3S_URL="https://$SERVER_IP:6443" \
  K3S_TOKEN_FILE=/etc/rancher/k3s/join-token sh /tmp/install-k3s.sh agent \
  --node-ip="$(tailscale ip -4)" --flannel-iface=tailscale0
sudo systemctl is-active k3s-agent
```

Trên server, gắn nhãn cho pod lưu trữ và worker trước lần deploy đầu.

```sh
kubectl label node gigabyte-vm novel-storage=true --overwrite
kubectl label node ubuntu-vm acer-vm novel-worker=true --overwrite
```

Xác nhận ba hostname đúng bằng `kubectl get nodes -o wide`. Ghi UID của cụm đã đối chiếu bằng `kubectl get ns kube-system -o jsonpath='{.metadata.uid}'`. Dùng giá trị đã ghi làm CLUSTER_UID cho các lần deploy sau. [Hướng dẫn K3s](https://docs.k3s.io/quick-start)

## Chuẩn bị đầu vào một lần

Đưa bản repo chứa deploy/k3s lên server. Từ thư mục gốc repo, dùng tài khoản vận hành có kubeconfig ở trên. Kiểm tra namespace trước khi cấp secret. Nếu namespace đã có secret, dùng lại secret tương ứng với database hiện có.

```bash
kubectl create ns trang-truyen-k3s
# Chạy một lần để tạo secret ban đầu. Lưu mật khẩu admin trong trình quản lý mật khẩu.
(
  set -eu
  umask 077
  f=$(mktemp)
  trap 'rm -f "$f"' EXIT
  read -rp 'Email admin: ' admin_email
  read -rsp 'Mật khẩu admin (ít nhất 12 ký tự): ' admin_pass; echo
  [[ ${#admin_pass} -ge 12 ]]
  pg=$(openssl rand -hex 32)
  printf '%s\n' "POSTGRES_PASSWORD=$pg" "DATABASE_URL=postgresql://novel:$pg@postgres:5432/novel" \
    "ADMIN_EMAIL=$admin_email" "ADMIN_PASSWORD=$admin_pass" "AUTH_SECRET=$(openssl rand -hex 32)" > "$f"
  kubectl -n trang-truyen-k3s create secret generic app-secret --from-env-file="$f"
)
```

Cấp quyền cấu hình Serve cho tài khoản vận hành trên server. Kiểm tra tailscale serve status để dành riêng cổng 8080. Unit systemd giữ kết nối từ loopback tới web. Kiểm tra /usr/local/bin/kubectl tồn tại (đường dẫn mặc định của bộ cài K3s).

```sh
sudo tailscale set --operator="$(id -un)"
sudo loginctl enable-linger "$(id -un)"
mkdir -p ~/.config/systemd/user
install -m 644 deploy/k3s/trang-truyen-forward.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable trang-truyen-forward.service
export KUBECONFIG="$HOME/.kube/config"
export CLUSTER_UID='238f15f7-6fea-4601-a9a6-7c4304dca6bb'
export APP_URL='http://100.66.227.69:8080'
```

## Triển khai và kiểm tra

Trên server, ở gốc repo, chạy **`./deploy/k3s/deploy.sh`**. Script kiểm tra cụm, tạo cấu hình, chờ các dịch vụ dữ liệu, chạy migration và seed, khởi động ứng dụng và kiểm tra HTTP qua Tailscale Serve. Seed tạo admin theo Secret. Dữ liệu demo mặc định tắt. Cấu hình SMTP nằm trong [app.env](../deploy/k3s/app.env).

```sh
kubectl -n trang-truyen-k3s get jobs,pods -o wide
kubectl -n trang-truyen-k3s get pvc,cronjobs
kubectl get pv
```

PVC local-path gắn với node mà K3s chọn ở lần cấp phát. Xem node thực trong pod và nodeAffinity của PV bằng kubectl describe pv. Caddy và web cùng mount PVC uploads. Backup PostgreSQL lúc 02:00 UTC ghi vào PVC backups, thư mục /backups trong pod Job.

Từ máy trong tailnet, mở APP_URL, kiểm tra /api/health, đăng ký bằng email thử. Trên server chạy `kubectl -n trang-truyen-k3s port-forward svc/mailpit 18025:8025`. Tại WSL mở terminal khác chạy `ssh -N -L 28025:127.0.0.1:18025 gigabyte-vm` rồi mở http://localhost:28025. Bấm liên kết trong thư và kiểm tra tài khoản đã xác minh. Ghi kết quả vào biên bản.

Nếu Job thất bại, xem kubectl logs job/TÊN_JOB trong namespace triển khai. Với pod Pending, xem kubectl describe pod để kiểm tra RAM và PVC. Nếu web báo 500, kiểm tra log web và SSE4.2 trên node đang chạy pod. Nếu URL lỗi, kiểm tra tailscale serve status, systemctl --user status trang-truyen-forward và curl http://127.0.0.1:18080/api/health trên server. Chạy lại lệnh triển khai sau khi sửa nguyên nhân.
