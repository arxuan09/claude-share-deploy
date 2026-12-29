#!/usr/bin/env bash
# 在线升级：管理台点「立即升级」后，由宿主机上的 systemd 服务执行升级。
#
# 网关容器碰不到 Docker，只能在 data/upgrade/in 里放一个 request 文件。本脚本只看它在不在，不读内容，
# 收到后固定执行「拉取部署仓库 + update.sh」，新版本起不来时换回原来的版本。
# 进度写在 data/upgrade/out，容器只能读。
set -uo pipefail

UNIT=claude-share-upgrade
UNIT_DIR=/etc/systemd/system

info() { printf '\033[32m==>\033[0m %s\n' "$*"; }
die()  { printf '\033[31m[错误]\033[0m %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
用法: ./online-upgrade.sh <命令>

  enable    开启在线升级（安装一个 systemd 服务，需要 root）
  disable   关闭在线升级并删除这个服务
  status    查看是否已开启
EOF
}

env_get() {
  sed -n "s/^$1=//p" .env 2>/dev/null | tail -n 1 | sed -e "s/^['\"]//" -e "s/['\"]$//"
}

prepare_dirs() {
  mkdir -p data/upgrade/in data/upgrade/out || return 1
  chmod 755 data/upgrade data/upgrade/out
  chmod 777 data/upgrade/in
}

enable() {
  [ "$(id -u)" = 0 ] || die "请用 root 运行"
  if ! command -v systemctl >/dev/null 2>&1 || [ ! -d /run/systemd/system ]; then
    die "这台服务器没有使用 systemd，不能开启在线升级。请继续用 git pull && ./update.sh 升级"
  fi
  [ -f docker-compose.yml ] && [ -f .env ] || die "请在部署目录内运行，并先用 ./install.sh 完成安装"
  case "$PWD" in *[!A-Za-z0-9._/-]*) die "部署目录的路径里有空格或特殊字符，不能开启在线升级：$PWD" ;; esac
  prepare_dirs || die "无法创建 data/upgrade 目录"
  rm -rf data/upgrade/in/request

  cat >"$UNIT_DIR/$UNIT.service" <<EOF
[Unit]
Description=claude-share online upgrade
After=docker.service network-online.target

[Service]
Type=oneshot
WorkingDirectory=$PWD
Environment=HOME=/root
ExecStart=/bin/bash $PWD/online-upgrade.sh run
TimeoutStartSec=3h
EOF
  cat >"$UNIT_DIR/$UNIT.path" <<EOF
[Unit]
Description=Watch for claude-share upgrade requests

[Path]
PathExists=$PWD/data/upgrade/in/request

[Install]
WantedBy=multi-user.target
EOF
  if ! { systemctl daemon-reload && systemctl enable "$UNIT.path" >/dev/null 2>&1 && systemctl restart "$UNIT.path"; }; then
    die "systemd 服务启动失败，请查看：systemctl status $UNIT.path"
  fi
  date +%s >data/upgrade/out/enabled
  info "在线升级已开启。以后可以在管理台「系统升级」页面升级"
}

disable() {
  [ "$(id -u)" = 0 ] || die "请用 root 运行"
  systemctl disable --now "$UNIT.path" >/dev/null 2>&1
  rm -f "$UNIT_DIR/$UNIT.path" "$UNIT_DIR/$UNIT.service" data/upgrade/out/enabled
  systemctl daemon-reload >/dev/null 2>&1
  info "在线升级已关闭"
}

# ---------- 执行升级 ----------

out=data/upgrade/out
started_at=0
finished=0

# write_status 状态 说明。说明里不要有引号和反斜杠。
write_status() {
  local end=0
  [ "$1" = running ] || { end=$(date +%s); finished=1; }
  printf '{"state":"%s","message":"%s","startedAt":%s,"finishedAt":%s}\n' "$1" "$2" "$started_at" "$end" >"$out/.status.tmp" \
    && chmod 644 "$out/.status.tmp" && mv -f "$out/.status.tmp" "$out/status.json"
}

fail() { echo "[升级失败] $1"; write_status failed "$1"; exit 1; }

port() { local p; p=$(env_get GATEWAY_PORT); echo "${p:-8080}"; }
healthy() { curl --noproxy '*' -fsS -m 3 "http://127.0.0.1:$(port)/health" >/dev/null 2>&1; }

image_ref() {
  local repo tag
  repo=$(env_get "$1"); tag=$(env_get "$2")
  echo "${repo:-$3}:${tag:-latest}"
}
# 容器正在使用的镜像。不按标签找：上次只下载没换成功时，标签已经指向新镜像了。
running_image() {
  local id
  id=$(docker compose ps -aq "$1" 2>/dev/null | head -n 1)
  [ -z "$id" ] || docker inspect --format '{{.Image}}' "$id" 2>/dev/null
}

repo_git() { git -c safe.directory="$PWD" "$@"; }

run() {
  prepare_dirs || exit 1
  # 先删请求：留着的话 systemd 会反复启动本脚本
  rm -rf data/upgrade/in/request
  exec 9>"$out/.lock"
  flock -n 9 || exit 0

  started_at=$(date +%s)
  exec >"$out/log.txt" 2>&1
  chmod 644 "$out/log.txt"
  write_status running "正在更新部署文件"
  trap '[ "$finished" = 1 ] || write_status failed "升级意外中断，请登录服务器检查"' EXIT
  trap 'exit 1' INT TERM
  # 每 10 秒更新一次文件时间，管理台据此判断升级还在进行
  ( while kill -0 $$ 2>/dev/null; do touch -c "$out/status.json"; sleep 10; done ) 9>&- >/dev/null 2>&1 &

  local gateway sandbox old_gateway old_sandbox old_commit="" tag
  tag=$(env_get IMAGE_TAG)
  case "$tag" in ""|latest) ;; *) fail "版本被固定在 $tag。请删掉 .env 里的 IMAGE_TAG，再重新升级" ;; esac
  gateway=$(image_ref IMAGE_REPO IMAGE_TAG arxuan123/claude-share)
  sandbox=$(image_ref SANDBOX_IMAGE_REPO SANDBOX_IMAGE_TAG arxuan123/claude-share-sandbox)
  old_gateway=$(running_image claude-share)
  old_sandbox=$(running_image sandbox)

  if [ -d .git ] && command -v git >/dev/null 2>&1; then
    old_commit=$(repo_git rev-parse HEAD 2>/dev/null)
    repo_git pull --ff-only \
      || fail "部署文件更新失败，服务没有变动。常见原因是改过 claudelist.js 等文件，或服务器连不上 GitHub，详情见日志"
  else
    echo "[提示] 部署目录不是用 git 克隆的，只更新镜像"
  fi

  write_status running "正在下载镜像并重启服务，期间管理台会断开几秒到几十秒"
  if CLAUDE_SHARE_ONLINE_UPGRADE=1 bash ./update.sh; then
    if docker compose config --services 2>/dev/null | grep -qx sandbox; then
      write_status ok "升级完成"
    else
      write_status ok "升级完成。沙箱在另一台服务器上，请到那台服务器单独升级"
    fi
    exit 0
  fi

  # 部署文件退回原来的版本，--keep 保留本地改动
  [ -z "$old_commit" ] || repo_git reset -q --keep "$old_commit"
  if healthy && [ "$(running_image claude-share)" = "$old_gateway" ] && [ "$(running_image sandbox)" = "$old_sandbox" ]; then
    fail "升级没有完成，服务仍在运行原来的版本，原因见日志"
  fi
  [ -n "$old_gateway" ] || fail "新版本没有正常启动，也找不到旧镜像，请登录服务器检查"

  write_status running "新版本没有正常启动，正在换回原来的版本"
  echo "==> 换回原来的版本"
  docker tag "$old_gateway" "$gateway"
  [ -z "$old_sandbox" ] || docker tag "$old_sandbox" "$sandbox"
  local services=(claude-share) name
  for name in sandbox warp; do
    if docker compose config --services 2>/dev/null | grep -qx "$name"; then services+=("$name"); fi
  done
  docker compose up -d --no-deps "${services[@]}"
  local waited
  for waited in $(seq 1 45); do
    if healthy; then fail "新版本没有正常启动，已自动换回原来的版本，服务正常。请把日志发给授权方"; fi
    sleep 2
  done
  fail "新版本没有正常启动，换回原来的版本后仍不正常，请登录服务器检查"
}

# 整个脚本读完才开始执行：升级过程中 git 会替换这个文件
main() {
  cd "$(dirname "$0")" || exit 1
  case "${1:-}" in
    enable|disable) "$1" ;;
    run) run ;;
    status)
      if systemctl is-active --quiet "$UNIT.path" 2>/dev/null; then info "在线升级已开启"; else info "在线升级没有开启"; fi ;;
    -h|--help) usage ;;
    *) usage; exit 1 ;;
  esac
}
main "$@"
exit
