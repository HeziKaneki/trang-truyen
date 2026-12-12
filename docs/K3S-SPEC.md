# Đặc tả triển khai Trang Truyện trên K3s

## Nhiệm vụ của agent

Triển khai ứng dụng Trang Truyện hiện có lên một cụm K3s ba node. Tạo một lệnh triển khai có thể lặp lại và xác minh ứng dụng hoạt động qua tailnet. Viết và cập nhật tài liệu Markdown trong suốt quá trình, để chủ dự án có thể hiểu cách hệ thống được dựng, tự chạy lại và đối chiếu kết quả.

Đọc [yêu cầu gốc của website](../PROMPT.md), [README](../README.md), [hướng dẫn triển khai hiện có](DEPLOY.md), `compose.yaml`, `docker/Dockerfile` và `.env.example` trước khi làm. Dùng các tệp này để xác định các thành phần, lệnh chạy và biến môi trường thực tế. Giữ `PROMPT.md` làm mốc của website và giữ luồng Compose hiện có hoạt động. Nếu cần thay đổi ứng dụng hoặc image để chạy trên K3s, giới hạn thay đổi theo nhu cầu triển khai và ghi rõ lý do. Khi hướng dẫn K3s đã có, thêm liên kết đến hướng dẫn đó trong `README.md`.

## Hạ tầng và ranh giới tự động hóa

- Dùng một cụm K3s gồm một server và hai agent. Mỗi node chạy trong một VM Ubuntu trên một máy vật lý riêng. Theo thiết kế đã thống nhất, `ubuntu-vm` trên Dell làm server và hai VM mới làm agent. Xác minh thông tin máy và quyền truy cập trước khi thao tác.
- Ba VM, cụm K3s hoạt động, kết nối tailnet, kubeconfig trỏ đúng cụm, quyền lấy image và các secret được cấp là điều kiện đầu vào của lệnh triển khai ứng dụng. Ghi lại cách chuẩn bị từng điều kiện trong tài liệu. Nếu chưa có điều kiện nào, hoàn thành các phần làm được trong repo và ghi rõ bước đang chờ cùng lý do.
- Website phục vụ qua tailnet. PostgreSQL, Redis và Mailpit dùng mạng nội bộ cụm. Hướng dẫn mở giao diện Mailpit qua port-forward hoặc SSH tunnel. Cấu hình URL gốc của ứng dụng và proxy theo địa chỉ người dùng thực sự mở để đăng ký và liên kết xác minh hoạt động.
- Kiểm tra xung đột cổng với Caddy của bản Compose trên Dell. Sử dụng namespace và vùng lưu trữ riêng cho bản K3s. Mọi quyết định dừng bản Compose hoặc chuyển dữ liệu hiện có cần được xử lý riêng với chủ dự án.

## Yêu cầu triển khai

1. Đặt manifest, script và mẫu cấu hình trong `deploy/k3s/`. Cung cấp một lệnh chạy từ repo trên cụm đã chuẩn bị. Lệnh báo lỗi rõ khi thiếu đầu vào, đi sai cụm hoặc hết thời gian chờ.
2. Dùng image Docker Hub cho web và worker. Ghi lại phiên bản của từng image và ưu tiên tham chiếu bằng digest để lần chạy sau dùng cùng nội dung. Đối chiếu khả năng chạy của image trên các node, gồm hỗ trợ CPU cho `sharp`. Nếu cần build và phát hành lại image, tài liệu phải ghi lệnh, nguồn và phiên bản thực tế.
3. Triển khai web, worker, PostgreSQL, Redis, Mailpit và đường vào web. Dùng Service nội bộ cho các thành phần cần được truy cập từ pod khác. Dùng ConfigMap và Secret để cấp cấu hình, PVC cho dữ liệu PostgreSQL, Redis và ảnh tải lên. Giữ web ở một replica với lưu trữ cục bộ. Ghi rõ dữ liệu gắn với node nào và bố trí đường phục vụ ảnh theo cách lưu trữ đó. Dùng CronJob cho backup PostgreSQL và ghi vị trí lưu bản sao.
4. Điều phối theo thứ tự PostgreSQL và Redis sẵn sàng, Job migration hoàn tất, rồi web và worker sẵn sàng. Kiểm tra lệnh khởi chạy của image hiện có để web không tự chạy lại migration đã giao cho Job. Ghi cách chạy seed nếu cần. Lệnh triển khai phải chờ trạng thái thực tế thay vì chỉ báo rằng manifest đã được áp dụng. Thiết kế để chạy lại sau lỗi mà vẫn giữ dữ liệu.
5. Giữ mật khẩu, token, kubeconfig và tệp môi trường thật ngoài Git. Chỉ đưa tên biến, giá trị mẫu và hướng dẫn cấp secret vào tài liệu. Che thông tin nhạy cảm trong log và bằng chứng nghiệm thu.

## Tài liệu Markdown bắt buộc

Tài liệu là sản phẩm bàn giao bắt buộc. Agent phải cập nhật các tệp dưới đây trong khi thực hiện, rồi rà lại sau lần chạy cuối. Viết bằng tiếng Việt, giải thích mỗi bước làm gì và vì sao cần bước đó. Ghi rõ lệnh chạy ở WSL, máy vật lý hay VM nào, cần quyền gì, và dấu hiệu nào cho thấy bước đó thành công. Dùng liên kết tới manifest và script trong repo. Ghi lệnh thực tế đã dùng, cùng ví dụ có chỗ điền cho các giá trị riêng của môi trường.

| Tệp bắt buộc | Nội dung tối thiểu |
| --- | --- |
| `docs/K3S.md` | Sơ đồ ba VM và đường đi của yêu cầu từ trình duyệt qua tailnet tới web. Hướng dẫn chuẩn bị VM, cấu hình mạng, dựng K3s server, nối agent và cấu hình kubeconfig. Liệt kê đầu vào, cách cấp secret, lệnh triển khai, cách kiểm tra node/pod/Job, cách mở web và Mailpit, lưu trữ, sao lưu và cách chẩn đoán các lỗi thường gặp trong lần triển khai. |
| `docs/K3S-IMPLEMENTATION.md` | Nhật ký kỹ thuật theo từng giai đoạn. Ghi phần đã có từ trước, tệp và cấu hình được thêm hoặc sửa, thao tác thực hiện trên máy nào, lý do chọn cách làm, lỗi gặp phải, cách xử lý và giới hạn còn lại. Ghi nguồn tham khảo khi dùng hướng dẫn bên ngoài. |
| `docs/K3S-VALIDATION.md` | Biên bản nghiệm thu với ngày chạy, commit, phiên bản K3s, cấu hình cụm và image thực tế. Ghi từng tiêu chí, lệnh hoặc thao tác kiểm tra, kết quả quan sát và bằng chứng đã lược bỏ bí mật. Phân biệt rõ `Đạt`, `Chưa đạt` và `Chưa kiểm chứng`. |

Khi một bước chưa chạy được, ghi điều kiện còn thiếu, lệnh cần chạy khi có điều kiện và kết quả mong đợi. Giữ kết quả mong đợi tách khỏi kết quả quan sát. Người đọc phải có thể dựa vào repo để hiểu và tái hiện quy trình mà không cần xem lịch sử trò chuyện.

## Nghiệm thu

- `kubectl get nodes` cho thấy ba node `Ready` trên cụm đích.
- Từ cụm đã chuẩn bị, một lệnh triển khai hoàn tất. Biên bản có trạng thái Job migration và đầu ra `kubectl get pods -o wide` cho thấy các pod cần thiết đã sẵn sàng.
- Từ thiết bị trong tailnet, mở được website và health endpoint báo thành công. Đăng ký bằng tài khoản thử nghiệm, nhận thư trong Mailpit và mở liên kết xác minh để hoàn tất xác minh tài khoản.
- Repo có manifest, script và đủ ba tệp Markdown. Hướng dẫn khớp với những lệnh và kết quả thực tế. Chỉ ghi hoàn thành toàn bộ khi các tiêu chí trên đã được kiểm chứng trên cụm đích.

Phạm vi đồ án tập trung vào triển khai tự động và kiểm tra chức năng. Đo hiệu năng, so sánh với Compose, thử mất node, rollback, đa cụm và AI nằm ngoài phạm vi.
