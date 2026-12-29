# 升级、备份与迁移

[返回目录](../README.md#文档目录)

> **看不懂这篇？** 强烈建议使用 AI agent 来配置，[把这段话发给它](../README.md#看不懂让-agent-帮你装)就行。

除特别说明外，命令都在部署目录里执行。

## 升级

先看[更新记录](../CHANGELOG.md)里有没有需要手动处理的内容，再[备份](#备份)，然后执行：

```bash
git pull && ./update.sh
```

脚本会拉取新镜像、重启有变化的服务、检查是否正常，成功后清理旧镜像。数据库和 Redis 不会重启。

- 网关重启时，正在生成的回复会中断，建议在用户少的时候升级；
- 用户不用重新登录，对话不会丢失；
- 沙箱在另一台服务器时，那边也要升级，见[教程](remote-sandbox.md#升级)。

`git pull` 提示本地有修改时，说明改过仓库里的文件。用 `git stash` 先收起来，升级后再决定要不要恢复。自定义的内容请写在 `.env` 或 `docker-compose.override.yml` 里，这两个文件不会被覆盖。

### 让 agent 帮你升级

从 v1.0.41 或更早的版本升级，建议交给 AI agent（例如 Claude Code、Codex）：这中间 `docker-compose.yml` 有改动，自己改过文件的还要先处理冲突。把这段话发给它：

```text
请帮我把这台服务器上的 claude-share 升级到最新版。

先进入部署目录，执行 git fetch，再用 git show origin/main:AGENTS.md 阅读最新的说明，按里面「升级」一节操作。

我不熟悉 Linux 和 Docker，请你：
- 先检查现状，告诉我这次会改什么、要不要停机，等我同意再开始；
- 升级前先备份，不要删除任何数据；
- 我改过的文件不要直接丢掉，先告诉我改了什么；
- 不要在对话里显示密码、授权码等密钥；
- 升级后逐项检查，再问我要不要开启「在管理台升级」。
```

升级完成并开启下面的功能后，以后就能在管理台里升级，不用再登录服务器。

### 在管理台升级

v1.0.42 起，可以在管理台「系统升级」页查看新版本和更新说明，点「立即升级」完成升级，不用登录服务器。

首次安装时会自动开启。以前安装的，升级到 v1.0.42 或更新的版本后，用 root 在部署目录运行一次：

```bash
./online-upgrade.sh enable     # 开启
./online-upgrade.sh disable    # 关闭
```

- 它做的事和 `git pull && ./update.sh` 一样，只能升级到最新版，**不会自动备份**，升级前请先[备份](#备份)；
- 新版本起不来时，会自动换回原来的版本，并在页面上显示原因和日志；
- 需要服务器使用 systemd，常见的 Ubuntu、Debian、CentOS 都有。没有的话继续用命令升级；
- 部署目录移动过位置的，要在新位置重新运行一次 `enable`；
- 沙箱在另一台服务器时，那台仍然要登录上去升级。

| 页面提示 | 处理 |
| --- | --- |
| 部署文件更新失败 | 改过仓库里的文件，或连不上 GitHub。改过 `claudelist.js` 的见[下面](#改过-claudelistjs-的升级方法) |
| 版本被固定 | 删掉 `.env` 里的 `IMAGE_TAG`，再重新升级 |
| 服务器没有响应升级请求 | 用 root 重新运行一次 `./online-upgrade.sh enable` |
| 检查新版本失败 | 服务器连不上 GitHub，稍后再试，或用命令升级 |

### 改过 claudelist.js 的升级方法

先备份自己的版本，换回原版再升级：

```bash
cp claudelist.js claudelist.my.js
git checkout claudelist.js
git pull && ./update.sh
```

然后对照 `claudelist.my.js`，把自己的改动重新加到新的 `claudelist.js` 里，再执行 `docker compose restart claude-share`。不要直接用旧文件覆盖，否则会缺少新版本的按钮和修复。

## 回滚

新版本有问题时，在 `.env` 里指定以前的版本号，例如：

```bash
IMAGE_TAG=v1.0.26
```

然后运行 `./update.sh`。版本号见[更新记录](../CHANGELOG.md)。

指定后会一直停在这个版本。想恢复自动更新时，删掉这一行，再运行 `./update.sh`。

## 备份

需要备份三样东西：

| 内容 | 位置 |
| --- | --- |
| 数据库：账号、对话、设置、测试用户 | 用下面的命令导出 |
| 用户文件 | `data/files` |
| 配置 | `.env`，以及 `docker-compose.override.yml`、改过的 `claudelist.js`（有的话） |

手动备份一次：

```bash
mkdir -p backup && chmod 700 backup
docker compose exec -T mysql sh -c \
  'exec mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --single-transaction --no-tablespaces "$MYSQL_DATABASE"' \
  </dev/null | gzip > backup/mysql.sql.gz
tar czf backup/files.tar.gz data/files .env
ls -lh backup
```

提示 `Using a password on the command line` 可以忽略。`mysql.sql.gz` 只有几十字节时，说明导出失败了，要看报错。

### 每天自动备份

在部署目录新建 `backup/run.sh`，保留最近 7 天：

```bash
#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
day=$(date +%F)
docker compose exec -T mysql sh -c \
  'exec mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --single-transaction --no-tablespaces "$MYSQL_DATABASE"' \
  </dev/null | gzip > "backup/mysql-$day.sql.gz"
tar czf "backup/files-$day.tar.gz" data/files .env
find backup -name '*.gz' -mtime +7 -delete
```

加上执行权限，再用 `crontab -e` 设置每天凌晨 4 点运行（路径换成你的）：

```bash
chmod +x backup/run.sh
```

```
0 4 * * * /root/claude-share-deploy/backup/run.sh >> /root/claude-share-deploy/backup/run.log 2>&1
```

备份里有账号的 sessionKey、授权码和用户对话，**请加密后再复制到其他地方，不要公开**。只放在同一台服务器上，服务器坏了就一起丢了。

## 恢复

会用备份覆盖现在的数据，执行前先确认。

```bash
docker compose stop claude-share
gzip -dc backup/mysql.sql.gz | docker compose exec -T mysql sh -c \
  'exec mysql -uroot -p"$MYSQL_ROOT_PASSWORD" "$MYSQL_DATABASE"'
tar xzf backup/files.tar.gz data/files
docker compose up -d
```

上面只恢复数据库和用户文件。`.env` 不要直接覆盖，需要时从压缩包里取出来对照。

## 换服务器

1. **联系授权方**，把授权换绑到新服务器的公网 IP。换绑后旧服务器会停止服务，请安排好时间；
2. 在旧服务器上停止网关，防止产生新数据，再[备份](#备份)：

   ```bash
   docker compose stop claude-share
   ```

3. 在新服务器上克隆本仓库，把 `backup/` 目录复制到部署目录里；
4. 用旧的配置安装：

   ```bash
   tar xzf backup/files.tar.gz .env data/files
   ./install.sh
   ```

5. 恢复数据库：

   ```bash
   docker compose stop claude-share
   gzip -dc backup/mysql.sql.gz | docker compose exec -T mysql sh -c \
     'exec mysql -uroot -p"$MYSQL_ROOT_PASSWORD" "$MYSQL_DATABASE"'
   docker compose up -d
   ```

6. 登录管理台，确认账号和对话都在，再把域名解析改到新服务器。

用户需要重新登录，当天的本地限速用量会重新计算。沙箱里的临时工作区不会迁移，已经生成的文件不受影响。有 `docker-compose.override.yml` 的，也要一起复制。使用独立沙箱时，还要在沙箱服务器上把 `GATEWAY_IP` 改成新 IP，并更新安全组。

## 查看日志

```bash
docker compose logs -f --tail 200 claude-share    # 网关，按 Ctrl+C 退出
docker compose logs --since 1h claude-share       # 最近 1 小时
docker compose logs --tail 100 sandbox            # 沙箱
docker compose logs --tail 100 mysql              # 数据库
```

日志会自动轮换，不会占满磁盘。

发日志给别人求助之前，请先检查并删掉用户信息。使用过 `.env` 里的 `SESSIONS` 导入账号时，启动日志里会有完整的 sessionKey，一定要删掉。

## 磁盘空间

```bash
df -h .                # 剩余空间
du -sh data/*          # 各项数据占用
docker system df       # 镜像和容器占用
```

| 占用大的目录 | 处理 |
| --- | --- |
| `data/files` | 在「设置 → 文件存储」调低本地上限，或启用对象存储 |
| `data/sandbox` | 调低 `SANDBOX_MAX_TOTAL_BYTES` |
| `data/mysql` | 在「设置 → 会话保留」设置天数，在「调用日志」清理旧日志。清理后空间会被重复使用，但文件不一定马上变小 |
| Docker 镜像 | `docker image prune` 清理没有名称的旧镜像。会影响这台服务器上的所有项目 |

服务器剩余空间不足 10 GB 时，网关会提前清理用户的旧文件，见[文件存储](admin.md#文件存储)。

不要手动删除 `data/` 里的文件。

## 修改管理台密码

编辑 `.env` 的 `ADMIN_PASSWORD`，然后执行：

```bash
docker compose up -d
```

已经登录的浏览器在到期前仍然有效。需要立即全部失效时，把 `ADMIN_JWT_SECRET` 也改成新的随机值：

```bash
openssl rand -hex 32
```
