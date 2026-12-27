#!/usr/bin/env bash
# 独立沙箱服务器的安装与更新脚本，在 sandbox-server 目录内运行。
# 重复运行是安全的：已有的 .env 不会被覆盖；更新时先 git pull，再运行一次本脚本。
#
# 免交互示例：
#   GATEWAY_IP=主服务器公网IP ./install.sh
#   GATEWAY_IP=10.0.0.2 SANDBOX_HOST=10.0.0.3 ./install.sh    # 两台在同一内网
set -euo pipefail

cd "$(dirname "$0")"

info() { printf '\033[32m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[33m[提示]\033[0m %s\n' "$*"; }
die()  { printf '\033[31m[错误]\033[0m %s\n' "$*" >&2; exit 1; }

command -v docker >/dev/null 2>&1 \
  || die "没有安装 Docker。可以用官方脚本安装：curl -fsSL https://get.docker.com | sh"
docker info >/dev/null 2>&1 \
  || die "无法连接 Docker（没启动，或当前用户没有权限）。请用 root 运行，或先 systemctl start docker"
docker compose version >/dev/null 2>&1 \
  || die "需要 Docker Compose v2（docker compose 命令）"
[ -f ../docker-compose.yml ] && [ -f ../sandbox-seccomp.json ] \
  || die "找不到上一级目录的 docker-compose.yml 或 sandbox-seccomp.json，请完整克隆部署仓库后再运行"

env_get() {
  sed -n "s/^$1=//p" .env | tail -n 1 | sed -e "s/^['\"]//" -e "s/['\"]$//"
}

env_set() {
  local key=$1 value=$2 tmp
  tmp=$(mktemp)
  KEY="$key" VALUE="$value" awk '
    BEGIN { k = ENVIRON["KEY"]; v = ENVIRON["VALUE"]; done = 0 }
    index($0, k "=") == 1 { if (!done) { print k "=" v; done = 1 } ; next }
    { print }
    END { if (!done) print k "=" v }
  ' .env >"$tmp"
  cat "$tmp" >.env
  rm -f "$tmp"
}

gen_secret() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex "$1"
  else
    head -c "$1" /dev/urandom | od -An -tx1 | tr -d ' \n'
  fi
}

ask() {
  local input
  read -r -p "$2: " input || true
  if [ -n "$input" ]; then env_set "$1" "$input"; fi
}

# ---------- 配置 ----------
if [ -f .env ]; then
  info "使用已有的 .env（不会覆盖）"
else
  (umask 077 && cp .env.example .env)
  chmod 600 .env
  cores=$(nproc 2>/dev/null || echo 2)
  if [ "$cores" -lt 2 ]; then env_set SANDBOX_CPUS "$cores"; fi
  for key in GATEWAY_IP SANDBOX_HOST SANDBOX_PORT SANDBOX_TOKEN SANDBOX_CPUS SANDBOX_MEMORY; do
    if [ -n "${!key:-}" ]; then env_set "$key" "${!key}"; fi
  done
  if [ -t 0 ] && [ -t 1 ]; then
    [ -n "$(env_get GATEWAY_IP)" ] || ask GATEWAY_IP "主服务器的 IP（只有它能访问沙箱；走内网时填内网 IP）"
    [ -n "$(env_get SANDBOX_HOST)" ] || ask SANDBOX_HOST "主服务器用哪个 IP 连接本机（直接回车使用公网 IP；两台在同一内网时填本机的内网 IP）"
  fi
fi
[ -n "$(env_get SANDBOX_TOKEN)" ] || env_set SANDBOX_TOKEN "$(gen_secret 24)"
[ -n "$(env_get WARP_SOCKS_PASSWORD)" ] || env_set WARP_SOCKS_PASSWORD "$(gen_secret 20)"

[ -n "$(env_get GATEWAY_IP)" ] || die "GATEWAY_IP（主服务器的 IP）还没填。请编辑 .env 后重新运行"
host=$(env_get SANDBOX_HOST)
if [ -z "$host" ]; then
  for site in https://api.ipify.org https://ipv4.icanhazip.com https://checkip.amazonaws.com; do
    host=$(curl -4fsS -m 8 "$site" 2>/dev/null | tr -d ' \r\n' || true)
    case "$host" in *[!0-9.]*|"") host="" ;; *) break ;; esac
  done
  [ -n "$host" ] || die "查不到本机的公网 IP。请在 .env 里填写 SANDBOX_HOST 后重新运行"
  env_set SANDBOX_HOST "$host"
fi
case "$host" in */*|*:*) die "SANDBOX_HOST 只填 IP 或域名，不要带 https:// 或端口：$host" ;; esac
port=$(env_get SANDBOX_PORT); port=${port:-8443}

# ---------- 启动 ----------
mkdir -p data/sandbox data/warp data/entry
info "拉取镜像（首次约 1 GB）"
docker compose pull
info "启动服务"
docker compose up -d --remove-orphans

info "等待沙箱就绪"
ok=0
for _ in $(seq 1 45); do
  if docker compose exec -T entry curl --noproxy '*' -fsSk -m 3 https://127.0.0.1:8443/health >/dev/null 2>&1 </dev/null; then
    ok=1
    break
  fi
  sleep 2
done
docker compose ps
if [ "$ok" != 1 ]; then
  docker compose logs --tail 50 >&2 || true
  die "沙箱没有就绪，请检查上面的日志"
fi

fingerprint=$(docker compose exec -T entry cat /data/fingerprint </dev/null | tr -d '\r\n')
[ -n "$fingerprint" ] || die "读不到证书指纹，请查看 docker compose logs entry"

echo
info "沙箱已启动。把下面三行写进主服务器的 .env（替换原来的 SANDBOX_TOKEN），后续步骤见 docs/remote-sandbox.md"
echo "SANDBOX_URL=https://$host:$port"
echo "SANDBOX_TOKEN=$(env_get SANDBOX_TOKEN)"
echo "SANDBOX_CERT_SHA256=$fingerprint"
echo
warn "请在安全组里放行 $port 端口，只允许主服务器（$(env_get GATEWAY_IP)）访问"
