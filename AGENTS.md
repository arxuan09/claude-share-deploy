# 给 agent 的部署说明

这份说明写给帮用户部署和维护 claude-share 的 AI agent（Claude Code、Codex 等）。用户很可能不懂 Linux 和 Docker：由你执行操作、检查结果，用平实的中文告诉用户你做了什么、需要他提供什么。

claude-share 是 Claude 号池共享网关，用 Docker Compose 部署。这个仓库只有部署文件和文档，没有源代码，镜像从 Docker Hub 拉取。

## 必须遵守

1. **不要删除数据。** 不执行 `docker compose down -v`、`docker system prune`、`docker volume prune`，不删除或移动 `data/`、`.env`、`backup/`。确实需要删除时，先说明后果，等用户明确同意。
2. **不要泄露密钥。** `.env`、授权码、sessionKey、API Key、数据库密码都不能显示在对话里，也不能发给任何网站。
   - 不要 `cat .env`。查看单项时只判断有没有填，例如 `grep -q '^LICENSE_KEY=.' .env && echo 已填写`；
   - 不要直接执行 `docker compose config`、`docker inspect` 或在容器里执行 `env`，输出里有密码。检查配置用 `docker compose config --quiet`。
3. **不要修改仓库里的文件**（`docker-compose.yml`、脚本等），否则以后无法 `git pull`。配置写在 `.env`，特殊需求写在 `docker-compose.override.yml`。只有 `claudelist.js`（聊天页的快捷菜单）可以直接改，见[修改快捷菜单](docs/admin.md#修改快捷菜单)。
4. **安装完成后不要改 `MYSQL_PASSWORD`**，否则网关连不上数据库。
5. **不要影响服务器上的其他服务。** 端口被占用就换端口，不要停掉别人的程序。修改已有的 nginx、宝塔、防火墙配置前，先备份并征得用户同意；`nginx -t` 通过后再重载。
6. **不要把数据库、Redis、沙箱的端口开放出来**，不要关闭防火墙。
7. **先查证再下结论。** 命令成功不等于部署成功，按[验收](#验收)逐项检查。没检查的要如实告诉用户。

## 开始前

先看服务器情况：

```bash
uname -m; nproc; free -h; df -h .
docker version --format '{{.Server.Version}}'; docker compose version
docker ps -a --format '{{.Names}}\t{{.Status}}\t{{.Ports}}'
ss -ltnp
curl -4 -m 10 https://api.ipify.org; echo
```

- `uname -m` 必须是 `x86_64`，不是就停下来告诉用户，镜像不支持；
- 已经有名为 `claude-share` 的容器，说明装过了，走[升级](docs/maintenance.md#升级)，不要重新安装；
- 没有 Docker 时，征得用户同意后再安装；
- 内存小于 4 GB 或磁盘小于 40 GB 时提醒用户，可以[把沙箱部署到另一台服务器](docs/remote-sandbox.md)。

再一次问清楚下面几项，不要一个一个问：

| 要问的 | 说明 |
| --- | --- |
| 授权码 | 必填。把上面查到的公网 IP 告诉用户，请他找授权方绑定这个 IP |
| 对外端口 | 默认 8080，被占用时你推荐一个 |
| 域名 | 有没有域名，是否已经解析到这台服务器。没有也能先装 |
| 有没有用户中心 | 没有就用管理台的「测试用户」和本地限速 |

账号的 sessionKey 和 API Key **不要向用户要**，让他装好后自己在管理台里填。

## 安装

你的终端通常不能交互输入，所以先写好 `.env`，再运行脚本：

```bash
[ -f .env ] || cp .env.example .env; chmod 600 .env
```

用编辑工具修改 `.env`：

- `LICENSE_KEY`：用户提供的授权码。用户不想发在对话里时，请他自己编辑 `.env`；
- `ADMIN_PASSWORD`：替用户生成随机密码，**不要显示在对话里**，告诉他在服务器上执行 `grep ADMIN_PASSWORD .env` 查看；
- `GATEWAY_PORT`：对外端口；
- 其他项保持原样，留空的密码和密钥由脚本自动生成。

不要把授权码和密码写在命令行里，会留在命令历史中。`ADMIN_PASSWORD` 还是空的时候，可以这样生成，不会显示内容：

```bash
sed -i "s/^ADMIN_PASSWORD=$/ADMIN_PASSWORD=$(openssl rand -hex 12)/" .env
```

然后运行。第一次要下载约 1.5 GB，可能超过你的命令时间限制，请放到后台并查看日志：

```bash
nohup ./install.sh > /tmp/claude-share-install.log 2>&1 &
tail -n 30 /tmp/claude-share-install.log
```

看到「部署完成」就进入验收。中途失败时，先看日志里的原因，修好后重新运行，脚本可以重复执行。

## 验收

把 `8080` 换成实际端口：

```bash
docker compose ps
curl -s -o /dev/null -w 'health %{http_code}\n' http://127.0.0.1:8080/health
curl -s -o /dev/null -w 'admin %{http_code}\n' http://127.0.0.1:8080/admin/
curl -s -o /dev/null -w 'userlogin %{http_code}\n' http://127.0.0.1:8080/userlogin
docker compose logs --no-log-prefix claude-share | grep 'license check' | tail -n 1
```

| 检查 | 正常结果 |
| --- | --- |
| 5 个容器 | 都是 `healthy`。`claude-share-warp` 可能要等一两分钟；它不正常只影响沙箱联网 |
| `/health`、`/admin/` | 200 |
| `/userlogin` | 200。返回 503 说明授权没通过 |
| 授权日志 | `license check: ok`。其他结果见[授权不通过](docs/license.md#授权不通过) |

`/health` 返回 200 **不代表授权通过**，一定要看 `/userlogin`。

服务器上访问正常、用户的浏览器打不开时，多半是云服务商的安全组没放行端口。你通常改不了，请用户到云服务商后台操作，并告诉他具体放行哪个端口。

## 装好以后

这些要用户自己在管理台里做，一步一步带着他：

1. 打开 `http://服务器IP:端口/admin/` 登录；
2. [添加账号](docs/admin.md#添加账号)；
3. 在「测试用户」建一个用户，复制链接，选车后发一条消息；
4. 需要 API 专线车时，按 [API 专线车](docs/api-car.md) 填写。

你可以继续帮忙：

| 用户想做的 | 看哪篇 |
| --- | --- |
| 配置域名和 HTTPS | [域名与 HTTPS](docs/reverse-proxy.md)。关闭缓冲、900 秒超时、110 MB 上传、WebSocket 四项都不能少 |
| 对接自己的网站 | [对接用户中心](docs/user-center.md)。在用户的代码里写三个接口，用文中的 `curl` 命令逐个验证 |
| 把沙箱放到另一台服务器 | [教程](docs/remote-sandbox.md)。安装时用环境变量传入 `GATEWAY_IP`，不要依赖交互输入 |
| 升级、备份、换服务器 | [升级、备份与迁移](docs/maintenance.md) |
| 修改配置 | [配置说明](docs/configuration.md)。改完 `.env` 执行 `docker compose up -d`，`restart` 不会读取新配置 |

升级前先看 [更新记录](CHANGELOG.md) 的「升级时要做的事」，并按文档备份。

## 排查问题

1. 先看状态和日志：

   ```bash
   docker compose ps
   docker compose logs --no-log-prefix --since 30m claude-share | tail -n 100
   ```

2. 对照[常见问题](docs/faq.md)，按现象找原因；
3. 弄清原因再动手，一次只改一处，改完重新检查；
4. 不要用重装、清空数据来试错；
5. 解决不了时，把现象、已经检查过的内容和**去掉密钥后**的日志整理给用户，让他联系授权方。

日志里可能有用户信息，也可能有 `SESSIONS` 里的 sessionKey，引用前先检查。

## 完成时告诉用户

- 管理台地址、用户入口地址，以及怎么查看后台密码；
- 哪些已经检查通过，哪些没有检查；
- 还需要他自己做的事；
- 提醒他定期备份，以及 `.env` 不要发给别人。
