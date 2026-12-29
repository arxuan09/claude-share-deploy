# claude-share 部署文档

Claude 号池共享网关。部署后，用户从你的业务系统登录、选车，直接使用 Claude 网页版。你需要准备授权码、Claude 账号，以及（正式运营时）用户中心接口。

网关提供两种「车」：

| | Web 车 | API 车 |
| --- | --- | --- |
| 用什么回答 | 号池里的 Claude 网页版账号 | Anthropic `/v1/messages` 接口，用你的 API Key |
| 费用 | 账号订阅费 | 按 Token 计费 |
| 额度限制 | 受账号的官网限额约束 | 取决于你的 API 额度 |
| 需要准备 | Claude 账号的 sessionKey | API Key，外加至少一个 Claude 账号用来加载网页（不消耗对话额度） |

两种车的界面都是 Claude 网页版，可以只开一种，也可以同时开。

## 看不懂？让 agent 帮你装

**如果你看不懂下面这些内容，强烈建议使用 AI agent 来配置**，例如 Claude Code、Codex。它可以直接在服务器上执行命令、检查结果、排查问题，你只要回答它的提问。

1. 在服务器上安装并打开一个 agent；也可以在自己电脑上用，让它通过 SSH 连接服务器；
2. 把下面这段话发给它：

```text
请帮我在这台服务器上部署 claude-share。

部署仓库：https://github.com/arxuan09/claude-share-deploy
克隆到 claude-share-deploy 目录（已经有了就直接用），先完整阅读里面的 AGENTS.md，再按它的要求操作。

我不熟悉 Linux 和 Docker，请你：
- 先检查服务器是否符合要求，再一次性告诉我需要准备什么；
- 安装软件、修改已有配置、删除任何东西之前，先跟我说明并等我同意；
- 不要在对话里显示密码、授权码等密钥；
- 装完后逐项检查，告诉我哪些正常、哪些有问题，以及接下来我要做什么。
```

**已经装好、要升级的**，用[这段话](docs/maintenance.md#让-agent-帮你升级)。

以后配置域名、对接网站、排查问题，也可以这样说：

```text
请先阅读 claude-share-deploy 目录里的 AGENTS.md，然后帮我：（写你要做的事，或者遇到的问题）
```

agent 执行命令前一般会请你确认，看不懂就让它先解释。Claude 账号的 sessionKey 和 API Key 请自己在管理台里填，不要发给 agent。

## 文档目录

| 文档 | 内容 |
| --- | --- |
| [部署](docs/deploy.md) | 服务器要求、安装步骤、端口与防火墙、外部 MySQL / Redis |
| [域名与 HTTPS](docs/reverse-proxy.md) | nginx、宝塔、Nginx Proxy Manager、Caddy 的配置 |
| [配置说明](docs/configuration.md) | `.env` 里每一项的含义 |
| [授权](docs/license.md) | 授权码怎么用、换服务器、授权不通过怎么办 |
| [管理台使用](docs/admin.md) | 账号池、代理、测试用户、会话、限速、文件存储 |
| [API 车](docs/api-car.md) | API Key、模型、联网搜索、代码沙箱 |
| [沙箱部署到另一台服务器](docs/remote-sandbox.md) | 服务器性能不够，或想把沙箱与主服务器隔离时使用 |
| [对接用户中心](docs/user-center.md) | 登录、限速、计次三个接口，一键登录链接，示例代码 |
| [升级、备份与迁移](docs/maintenance.md) | 升级、回滚、备份恢复、换服务器、日志、磁盘清理 |
| [常见问题](docs/faq.md) | 按现象查原因 |
| [更新记录](CHANGELOG.md) | 每个版本的变化和升级时要做的事 |

## 快速开始

需要一台 **x86_64（amd64）** 的 Linux 服务器，装好 Docker 和 Docker Compose v2，建议 2 核、4 GB 以上内存、40 GB 以上磁盘。用户经常让 AI 运行代码时，需要更高的配置，见[沙箱需要多少性能](docs/deploy.md#沙箱需要多少性能)。完整要求见[部署](docs/deploy.md#服务器要求)。

```bash
git clone https://github.com/arxuan09/claude-share-deploy.git
cd claude-share-deploy
./install.sh
```

脚本会引导你填写授权码、后台密码（可选）和端口，然后拉取镜像、启动服务，最后打印管理台地址。

也可以不交互，把配置写在命令前面：

```bash
LICENSE_KEY=你的授权码 GATEWAY_PORT=8080 ./install.sh
```

## 装好之后

1. **登录管理台**：打开 `http://服务器IP:8080/admin/`，用后台密码登录。没设置后台密码时，填授权码。
2. **添加账号**：「账号池 → 添加账号」，填 Claude 账号的 sessionKey。获取方法见[添加账号](docs/admin.md#添加账号)。
3. **先自己试一遍**：「测试用户」里建一个用户，点「复制链接」，在浏览器打开，选车后发一条消息。
4. **配域名和 HTTPS**：见[域名与 HTTPS](docs/reverse-proxy.md)。
5. **对接用户中心**：在「设置 → 外部服务」填写三个接口地址，见[对接用户中心](docs/user-center.md)。上线后停用或删除测试用户。
6. **需要 API 车的话**：在「API 车」页填写 API Key 并启用，见 [API 车](docs/api-car.md)。

## 常用命令

都在部署目录里执行：

```bash
git pull && ./update.sh                           # 升级到最新版，也可以在管理台「系统升级」里点
docker compose ps                                 # 看各个服务是否正常
docker compose logs -f --tail 200 claude-share    # 看网关日志
docker compose restart claude-share               # 重启网关
docker compose up -d                              # 改完 .env 后生效
```

## 访问地址

| 地址 | 用途 |
| --- | --- |
| `/admin/` | 管理台 |
| `/userlogin` | 用户登录页 |
| `/userlogin?user_token=<token>` | 一键登录 |
| `/userlogin/select` | 选车页 |
| `/health` | 健康检查，网关进程正常时返回 200。它**不反映授权状态** |

## 目录里有什么

| 文件 | 说明 |
| --- | --- |
| `.env` | 你的配置，安装时生成，不会进 git。含密码和授权码，不要发给别人 |
| `.env.example` | 配置模板 |
| `docker-compose.yml` | 服务定义，不需要修改 |
| `claudelist.js` | 聊天页的快捷菜单，可以自己改，见[修改快捷菜单](docs/admin.md#修改快捷菜单) |
| `sandbox-seccomp.json` | 代码沙箱的安全规则，`docker-compose.yml` 会用到，不要删 |
| `install.sh` / `update.sh` | 安装 / 升级脚本 |
| `online-upgrade.sh` | 开启或关闭[在管理台升级](docs/maintenance.md#在管理台升级) |
| `AGENTS.md` / `CLAUDE.md` | 给 AI agent 看的操作说明 |
| `sandbox-server/` | 把沙箱部署到另一台服务器时使用，平时不用管 |
| `data/` | 全部数据，备份时要包含它 |
