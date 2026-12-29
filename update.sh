#!/usr/bin/env bash
# claude-share 更新：检查网关和沙箱镜像，健康检查通过后清理本项目的旧镜像。
set -euo pipefail

cd "$(dirname "$0")"

for arg in "$@"; do
  case "$arg" in
    --pull-image|--with-sandbox) ;; # 兼容旧版调用
    -h|--help)
      cat <<'EOF'
用法: ./update.sh [选项]

默认检查网关与离线沙箱的镜像更新。镜像和配置未变的运行中容器会继续运行。

选项:
  --with-sandbox  兼容旧版调用，行为与默认相同
  -h, --help      显示此帮助信息
EOF
      exit 0
      ;;
    *)
      printf '\033[31m[错误]\033[0m 未知参数: %s\n' "$arg" >&2
      exit 1
      ;;
  esac
done

info() { printf '\033[32m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[33m[提示]\033[0m %s\n' "$*"; }
die()  { printf '\033[31m[错误]\033[0m %s\n' "$*" >&2; exit 1; }

[ -f docker-compose.yml ] && [ -f sandbox-seccomp.json ] || die "请在部署目录内运行（找不到 docker-compose.yml 或 sandbox-seccomp.json）"
[ -f .env ] || die "还没有 .env 配置文件，请先运行 ./install.sh 完成首次部署"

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

# 本机健康检查。服务器设置了 http_proxy 时也不能走代理。
gateway_healthy() { curl --noproxy '*' -fsS -m 3 "http://127.0.0.1:${port}/health" >/dev/null 2>&1; }

# 网关启动失败会不停重启：等待期间又重启了 3 次以上，就不用等到超时。
gateway_restarts() {
  local id
  id=$(docker compose ps -aq claude-share 2>/dev/null </dev/null | head -n 1) || true
  if [ -z "$id" ] || ! docker inspect -f '{{.RestartCount}}' "$id" 2>/dev/null; then echo 0; fi
}
gateway_crashing() { [ $(($(gateway_restarts) - restarts_before)) -ge 3 ] && ! gateway_healthy; }

# 显示已等待的秒数。输出到文件时不打印，免得刷屏。
show_wait() { [ ! -t 1 ] || printf '\r    已等待 %s 秒 ' "$1"; }
end_wait() { [ ! -t 1 ] || printf '\r\033[K'; }

# 按最近的日志说明数据库问题怎么处理。
explain_failure() {
  local last
  last=$(docker compose logs --no-log-prefix --tail 80 claude-share 2>/dev/null </dev/null | grep 'failed to initialize mysql' | tail -n 1 || true)
  case "$last" in
    "") ;;
    *"Access denied"*)
      warn "数据库密码不对：.env 里的 MYSQL_PASSWORD 和首次安装时的不一样。请改回原来的密码再运行本脚本，不要删除 data/ 目录" ;;
    *)
      warn "网关连不上数据库，MySQL 容器的状态和最近日志如下（常见原因：内存不够、磁盘满了）。不要删除 data/ 目录"
      docker compose ps -a mysql >&2 || true
      docker compose logs --no-log-prefix --tail 20 mysql >&2 || true ;;
  esac
}

# 授权在启动后异步校验。没通过时用户入口返回 503，管理台仍可登录。
wait_license() {
  local code last
  for _ in $(seq 1 45); do
    code=$(curl --noproxy '*' -s -o /dev/null -w '%{http_code}' -m 5 "http://127.0.0.1:${port}/userlogin" || true)
    case "$code" in 000|503) ;; *) return 0 ;; esac
    last=$(docker compose logs --no-log-prefix --tail 200 claude-share 2>/dev/null </dev/null | grep 'license check' | tail -n 1 || true)
    case "$last" in *rejected*) break ;; esac
    sleep 2
  done
  warn "授权校验没有通过，用户入口暂时返回 503（管理台仍可登录）。"
  [ -z "${last:-}" ] || warn "最近一次校验：$last"
  warn "请检查 .env 里的 LICENSE_KEY，以及授权绑定的是否为这台服务器的公网 IP；处理方法见管理台「授权」页"
  return 1
}

# 缺少授权码时不更新，避免新版本启动后用户无法访问；正在运行的版本不受影响。
[ -n "$(env_get LICENSE_KEY)" ] || die "LICENSE_KEY（授权码）还没填。请编辑 .env 填写后重新运行 ./update.sh"

if [ -z "$(env_get SANDBOX_TOKEN)" ]; then
  env_set SANDBOX_TOKEN "$(gen_secret 24)"
  info "已自动补全随机 SANDBOX_TOKEN"
fi
if [ -z "$(env_get WARP_SOCKS_PASSWORD)" ]; then
  env_set WARP_SOCKS_PASSWORD "$(gen_secret 20)"
  info "已自动补全随机 WARP_SOCKS_PASSWORD"
fi
mkdir -p data/files data/warp data/upgrade/in data/upgrade/out
chmod a+rwx data/files data/upgrade/in

SERVICE="claude-share"
IMAGE_REPO=$(env_get IMAGE_REPO);                 IMAGE_REPO=${IMAGE_REPO:-arxuan123/claude-share}
IMAGE_TAG=$(env_get IMAGE_TAG);                   IMAGE_TAG=${IMAGE_TAG:-latest}
IMAGE_REF="${IMAGE_REPO}:${IMAGE_TAG}"
SANDBOX_REPO=$(env_get SANDBOX_IMAGE_REPO);       SANDBOX_REPO=${SANDBOX_REPO:-arxuan123/claude-share-sandbox}
SANDBOX_TAG=$(env_get SANDBOX_IMAGE_TAG);         SANDBOX_TAG=${SANDBOX_TAG:-latest}
SANDBOX_REF="${SANDBOX_REPO}:${SANDBOX_TAG}"
port=$(env_get GATEWAY_PORT);                     port=${port:-8080}

# 记录更新前镜像 ID；等新容器健康后再精确删旧镜像，绝不动 mysql / redis 或宿主机其他镜像。
old_image_id="$(docker image inspect --format '{{.Id}}' "${IMAGE_REF}" 2>/dev/null || true)"
old_sandbox_id="$(docker image inspect --format '{{.Id}}' "${SANDBOX_REF}" 2>/dev/null || true)"

# 沙箱部署在另一台服务器时，docker-compose.override.yml 会停用本机的 sandbox / warp，这里跳过它们。
enabled=" $(docker compose config --services | tr '\n' ' ') "
services=("$SERVICE")
local_sandbox=0
for name in sandbox warp; do
  case "$enabled" in *" $name "*) services+=("$name"); [ "$name" != sandbox ] || local_sandbox=1 ;; esac
done

info "检查镜像更新：${services[*]}"
docker compose pull "${services[@]}"
info "应用更新"
docker compose up -d --no-deps "${services[@]}"
[ "$local_sandbox" = 1 ] || info "沙箱在另一台服务器上，请到那台服务器的 sandbox-server 目录运行 ./install.sh 更新"

sandbox_healthy() {
  [ "$local_sandbox" = 1 ] || return 0
  docker compose exec -T sandbox curl --noproxy '*' -fsS -m 3 http://127.0.0.1:8090/health >/dev/null 2>&1 </dev/null
}

info "等待服务通过健康检查"
ok=0
started=$SECONDS
restarts_before=$(gateway_restarts)
while [ $((SECONDS - started)) -lt 90 ]; do
  if gateway_healthy && sandbox_healthy; then
    ok=1
    break
  fi
  if gateway_crashing; then break; fi
  show_wait $((SECONDS - started))
  sleep 2
done
end_wait

docker compose ps
if [ "$ok" != 1 ]; then
  warn "健康检查未通过，旧镜像已保留便于回滚。最近日志如下："
  docker compose logs --tail 80 "${services[@]}" >&2 || true
  explain_failure
  die "更新失败，请检查上述日志"
fi

# 清理放在新容器健康之后：万一新版本起不来，旧镜像仍在，可直接回滚。
removed=0
remove_image() {
  if docker image rm "$1" >/dev/null 2>&1; then
    removed=$((removed + 1))
  fi
}

cleanup_repo() {
  local repo="$1" old_id="$2" ref="$3"
  local new_id
  new_id="$(docker image inspect --format '{{.Id}}' "${ref}" 2>/dev/null || true)"
  if [ -n "$old_id" ] && [ "$old_id" != "$new_id" ]; then
    remove_image "$old_id"
  fi
  while read -r id; do
    [ -n "$id" ] || continue
    digests="$(docker image inspect "$id" --format '{{join .RepoDigests " "}}' 2>/dev/null || true)"
    case " $digests " in
      *" ${repo}@"*) remove_image "$id" ;;
    esac
  done < <(docker images -q --filter dangling=true 2>/dev/null || true)

  while read -r id; do
    [ -n "$id" ] || continue
    remove_image "$id"
  done < <(docker images --format '{{.ID}} {{.Repository}}:{{.Tag}}' 2>/dev/null \
    | awk -v r="${repo}:<none>" '$2==r {print $1}' || true)
}

cleanup_repo "$IMAGE_REPO" "$old_image_id" "$IMAGE_REF"
cleanup_repo "$SANDBOX_REPO" "$old_sandbox_id" "$SANDBOX_REF"

if [ "$removed" -gt 0 ]; then
  info "已清理 ${removed} 个本项目的旧镜像"
fi
info "等待授权校验"
if wait_license; then
  info "更新完成（管理台：http://127.0.0.1:${port}/admin/）"
else
  warn "更新已完成，但授权还没通过"
fi
if [ ! -f data/upgrade/out/enabled ] && [ -d /run/systemd/system ]; then
  info "想在管理台里直接升级，用 root 运行一次：./online-upgrade.sh enable"
fi
