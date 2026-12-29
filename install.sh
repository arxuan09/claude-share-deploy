#!/usr/bin/env bash
# claude-share 一键安装部署（在部署目录内运行）：
#   1. 检查 Docker / Docker Compose v2
#   2. 没有 .env 时生成一份，自动填充随机数据库密码与 JWT 密钥，并引导填写授权码、管理后台密码和端口
#   3. 准备数据目录、拉取线上镜像并启动
#   4. 等待健康检查与授权校验通过，打印管理台与用户入口地址
#
# 免交互部署示例：
#   LICENSE_KEY=your_license_key GATEWAY_PORT=8080 ./install.sh
#
# 重复运行是安全的：已有 .env 不会被覆盖，数据不会丢。
# OAuth / 审计限速 / 计次接口不在这里配置，部署后到管理台「设置」页面填写。
set -euo pipefail

cd "$(dirname "$0")"

for arg in "$@"; do
  case "$arg" in
    --pull-image) ;;
    -h|--help)
      cat <<'EOF'
用法: ./install.sh [选项]

默认直接从 Docker Hub 拉取预构建镜像（arxuan123/claude-share 与 arxuan123/claude-share-sandbox）并启动。

选项:
  -h, --help     显示此帮助信息

免交互示例:
  LICENSE_KEY=your_license_key GATEWAY_PORT=8080 ./install.sh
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

# ---------- 1. 环境检查 ----------
command -v docker >/dev/null 2>&1 \
  || die "没有安装 Docker。可以用官方脚本安装：curl -fsSL https://get.docker.com | sh"
docker info >/dev/null 2>&1 \
  || die "无法连接 Docker（没启动，或当前用户没有权限）。请用 root 运行，或先 systemctl start docker"
docker compose version >/dev/null 2>&1 \
  || die "需要 Docker Compose v2（docker compose 命令）。请升级 Docker，或安装 docker-compose-plugin"
[ -f docker-compose.yml ] && [ -f .env.example ] && [ -f sandbox-seccomp.json ] \
  || die "请在部署目录内运行（找不到 docker-compose.yml / .env.example / sandbox-seccomp.json）"

# ---------- 2. 配置文件 .env ----------

# env_get KEY：读 .env 里 KEY 的值（去掉首尾引号）。
env_get() {
  [ -f .env ] || return 0
  sed -n "s/^$1=//p" .env | tail -n 1 | sed -e "s/^['\"]//" -e "s/['\"]$//"
}

# env_set KEY VALUE：写入 / 替换 .env 里的 KEY。值原样写入，不经过 sed 转义。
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

is_tty() { [ -t 0 ] && [ -t 1 ]; }

# ask_secret KEY 提示语：不回显的输入（密码），回车保留当前值。
ask_secret() {
  local key=$1 prompt=$2 input
  read -r -s -p "$prompt: " input || true
  echo
  if [ -n "$input" ]; then env_set "$key" "$input"; fi
}

# ask KEY 提示语：交互式询问，回车保留当前值。
ask() {
  local key=$1 prompt=$2 cur input
  cur=$(env_get "$key")
  if [ -n "$cur" ]; then
    read -r -p "$prompt [当前：$cur，回车保留]: " input || true
  else
    read -r -p "$prompt: " input || true
  fi
  if [ -n "$input" ]; then env_set "$key" "$input"; fi
}

first_install=0
if [ -f .env ]; then
  info "使用已有的 .env（不会覆盖）"
else
  first_install=1
  cp .env.example .env
  chmod 600 .env
  info "已生成 .env"

  # 自动生成随机数据库密码与 JWT 签名密钥（仅在未预设时）
  if [ -z "$(env_get MYSQL_PASSWORD)" ]; then
    env_set MYSQL_PASSWORD "$(gen_secret 16)"
  fi
  if [ -z "$(env_get ADMIN_JWT_SECRET)" ]; then
    env_set ADMIN_JWT_SECRET "$(gen_secret 24)"
  fi
  if [ -z "$(env_get SANDBOX_TOKEN)" ]; then
    env_set SANDBOX_TOKEN "$(gen_secret 24)"
  fi
  if [ -z "$(env_get WARP_SOCKS_PASSWORD)" ]; then
    env_set WARP_SOCKS_PASSWORD "$(gen_secret 20)"
  fi

  # 命令行传入的环境变量优先（免交互部署）
  for key in LICENSE_KEY ADMIN_PASSWORD ADMIN_JWT_SECRET MYSQL_PASSWORD GATEWAY_PORT IMAGE_REPO IMAGE_TAG SANDBOX_IMAGE_REPO SANDBOX_IMAGE_TAG; do
    if [ -n "${!key:-}" ]; then env_set "$key" "${!key}"; fi
  done

  if is_tty; then
    echo
    echo "请填写配置（直接回车保留默认值，之后也可以编辑 .env 再重新运行本脚本）："
    ask LICENSE_KEY "授权码（必填）"
    ask_secret ADMIN_PASSWORD "管理后台密码（可选，留空则用授权码登录后台）"
    ask GATEWAY_PORT "对外端口"
  fi
fi

# 校验必填项与端口数字
if [ -z "$(env_get LICENSE_KEY)" ]; then
  # 旧版本生成的 .env 没有授权码：优先用命令行传入的值，其次交互填写
  if [ -n "${LICENSE_KEY:-}" ]; then
    env_set LICENSE_KEY "$LICENSE_KEY"
  elif is_tty; then
    ask LICENSE_KEY "授权码（必填）"
  fi
fi
[ -n "$(env_get LICENSE_KEY)" ] || die "LICENSE_KEY（授权码）还没填。请编辑 .env 填写后重新运行 ./install.sh"
if [ -z "$(env_get MYSQL_PASSWORD)" ]; then
  env_set MYSQL_PASSWORD "$(gen_secret 16)"
  info "已自动补全随机 MYSQL_PASSWORD"
fi
if [ -z "$(env_get ADMIN_JWT_SECRET)" ]; then
  env_set ADMIN_JWT_SECRET "$(gen_secret 24)"
  info "已自动补全随机 ADMIN_JWT_SECRET"
fi
if [ -z "$(env_get SANDBOX_TOKEN)" ]; then
  env_set SANDBOX_TOKEN "$(gen_secret 24)"
  info "已自动补全随机 SANDBOX_TOKEN"
fi
if [ -z "$(env_get WARP_SOCKS_PASSWORD)" ]; then
  env_set WARP_SOCKS_PASSWORD "$(gen_secret 20)"
  info "已自动补全随机 WARP_SOCKS_PASSWORD"
fi

# 沙箱默认最多用 2 核，超过服务器核数时 Docker 会拒绝启动
cores=$(nproc 2>/dev/null || echo 2)
if [ "$cores" -lt 2 ] && [ -z "$(env_get SANDBOX_CPUS)" ]; then
  env_set SANDBOX_CPUS "$cores"
  info "服务器只有 ${cores} 核，已把 SANDBOX_CPUS 设为 ${cores}"
fi

for key in MYSQL_PORT REDIS_PORT REDIS_DB; do
  val=$(env_get "$key")
  case "$val" in *[!0-9]*) die "$key 必须是数字：$val" ;; esac
done
port=$(env_get GATEWAY_PORT); port=${port:-8080}
case "$port" in ''|*[!0-9]*) die "GATEWAY_PORT 必须是数字：$port" ;; esac

# ---------- 3. 拉取线上镜像并启动 ----------
mkdir -p data/mysql data/redis data/sandbox data/files data/warp data/upgrade/in data/upgrade/out
chmod a+rwx data/files data/upgrade/in

info "拉取线上镜像"
docker compose pull

info "启动服务"
docker compose up -d

# ---------- 4. 等待就绪 ----------
info "等待网关就绪（通常几秒，最多 3 分钟）"
ok=0
started=$SECONDS
restarts_before=$(gateway_restarts)
while [ $((SECONDS - started)) -lt 180 ]; do
  if gateway_healthy; then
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
  warn "最近日志如下："
  docker compose logs --tail 80 claude-share >&2 || true
  explain_failure
  if gateway_crashing; then die "网关启动失败，正在反复重启，原因见上面的日志"; fi
  die "网关 3 分钟内没有就绪。查看完整日志：docker compose logs -f claude-share"
fi

info "等待授权校验"
wait_license && license_ok=1 || license_ok=0

# 首次安装时开启在线升级；不支持 systemd 或不是 root 时跳过，不影响使用
if [ "$first_install" = 1 ] && [ "$(id -u)" = 0 ] && [ -d /run/systemd/system ]; then
  if bash ./online-upgrade.sh enable; then info "不需要在线升级的话，可以运行 ./online-upgrade.sh disable 关闭"; fi
fi

ip=$(hostname -I 2>/dev/null | awk '{print $1}')
if [ -n "$(env_get ADMIN_PASSWORD)" ]; then login_hint="用 .env 里的 ADMIN_PASSWORD 登录"; else login_hint="用授权码登录"; fi
echo
if [ "$license_ok" = 1 ]; then info "部署完成"; else warn "服务已启动，但授权还没通过"; fi
echo "    管理台：  http://${ip:-服务器IP}:${port}/admin/   （${login_hint}）"
echo "    用户入口：http://${ip:-服务器IP}:${port}/userlogin"
echo "    下一步：1) 管理台「设置」按需配置外部 OAuth / 审计限速接口（留空 = 本地测试用户与本地限速模式）"
echo "            2) 管理台「账号池」添加 Claude 账号（可同时配置代理池与浏览器指纹）"
echo "            3) 线上使用语音输入请前置 HTTPS 反向代理并开启 WebSocket 透传"
