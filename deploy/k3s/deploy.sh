#!/usr/bin/env bash
# Chạy trên VM server với kubeconfig đã cấp cho người vận hành.
set -euo pipefail
cd "$(dirname "$0")"
export KUBECONFIG="$HOME/.kube/config"
: "${CLUSTER_UID:?Thiếu UID namespace kube-system của cụm đích}"
: "${APP_URL:?Thiếu URL HTTP của Tailscale Serve}"
tail_ip=$(tailscale ip -4)
[[ "$APP_URL" == "http://$tail_ip:8080" ]] || { echo "APP_URL phải là http://$tail_ip:8080" >&2; exit 1; }
ns=trang-truyen-k3s
k() { kubectl --request-timeout=6m -n "$ns" "$@"; }
[[ "$(k get namespace kube-system -o jsonpath='{.metadata.uid}')" == "$CLUSTER_UID" ]] || { echo "Sai cụm" >&2; exit 1; }
exec 9>"${XDG_RUNTIME_DIR:-$HOME}/trang-truyen-deploy.lock"
flock -n 9 || { echo "Một lượt triển khai khác đang chạy" >&2; exit 1; }
k get nodes -o json | python3 -c '
import json,sys
nodes=json.load(sys.stdin)["items"]
if len(nodes)!=3 or not all(any(c["type"]=="Ready" and c["status"]=="True" for c in n["status"]["conditions"]) for n in nodes):
    sys.exit("Cần đủ ba node Ready")'
k get secret app-secret -o json | python3 -c '
import json,sys
data=json.load(sys.stdin).get("data",{})
for key in ("AUTH_SECRET","DATABASE_URL","POSTGRES_PASSWORD","ADMIN_EMAIL","ADMIN_PASSWORD"):
    if not data.get(key): sys.exit("Secret thiếu "+key)'
k create configmap app-config --from-env-file=<(cat app.env; printf '\nAPP_URL=%s\n' "$APP_URL") --dry-run=client -o yaml | k apply -f -
k create configmap proxy --from-file=Caddyfile --dry-run=client -o yaml | k apply -f -
k create configmap backup-script --from-file=../../scripts/backup.sh --dry-run=client -o yaml | k apply -f -
k apply -f infra.yaml
for name in postgres redis mailpit; do k rollout status deployment/"$name" --timeout=5m; done
job=$(k create -f migration.yaml -o name)
if ! k wait --for=condition=complete --timeout=5m "$job"; then
  echo "Kiểm tra kubectl -n $ns describe $job" >&2
  exit 1
fi
k apply -f app.yaml
# envFrom chỉ được đọc khi khởi tạo pod. Nạp cấu hình hiện hành mỗi lượt deploy.
for name in web worker; do
  k rollout restart deployment/"$name"
  k rollout status deployment/"$name" --timeout=5m
done
# Serve hỗ trợ upstream loopback. systemd giữ port-forward và kết nối lại khi pod bị thay.
systemctl --user restart trang-truyen-forward.service
for i in {1..30}; do
  if curl -fsS --max-time 2 http://127.0.0.1:18080/api/health >/dev/null; then break; fi
  sleep 1
done
curl -fsS --max-time 5 http://127.0.0.1:18080/api/health
tailscale serve --bg --tcp=8080 tcp://127.0.0.1:18080
curl -fsS --retry 5 --retry-all-errors --max-time 10 "$APP_URL/api/health"
