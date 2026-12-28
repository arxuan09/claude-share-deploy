# 部署

[返回目录](../README.md#文档目录)

> **看不懂这篇？** 强烈建议使用 AI agent 来配置，[把这段话发给它](../README.md#看不懂让-agent-帮你装)就行。

## 服务器要求

| 项目 | 要求 |
| --- | --- |
| 系统 | Linux，**x86_64（amd64）**。镜像不支持 ARM 服务器 |
| Docker | Docker 与 Docker Compose v2（能执行 `docker compose version`） |
| CPU | 建议 2 核以上，经常让 AI 运行代码的建议 4 核，见[沙箱需要多少性能](#沙箱需要多少性能)。单核也能安装，沙箱会自动限制为 1 核 |
| 内存 | 建议 4 GB 以上。其中代码沙箱最多占用 2 GB |
| 磁盘 | 建议 40 GB 以上。镜像约占 4.5 GB，沙箱工作区默认最多 5 GB，用户文件默认最多 10 GB，另外会给系统保留 10 GB 空闲 |
| 其他 | 一台服务器只能部署一套（容器名是固定的） |

服务器配置不够，或者不想让用户的代码在主服务器上运行时，可以[把沙箱部署到另一台服务器](remote-sandbox.md)。

### 沙箱需要多少性能

> **用 API 车的话，服务器性能主要看代码沙箱。** 用户让 AI 运行代码、处理 Excel、把 Word 或 PPT 转成 PDF 时，这些都在你的服务器上执行。只聊天、不运行代码时几乎不占性能；只用 Web 车的，可以跳过这一节。

不运行代码时，整套服务一共约占 600 MB 内存。运行代码时，单个任务实测如下：

| 任务 | 内存 | 占满 1 核的时间 |
| --- | --- | --- |
| 简单的 Python、Node 脚本 | 20 MB 以内 | 不到 1 秒 |
| 用 pandas 分析 20 万行数据并画图 | 约 100 MB | 约 1 秒 |
| Word 转 PDF、20 页 PPT 转 PDF 再转图片 | 约 150 MB | 约 2 秒 |
| 写入并读取 20 万行的 Excel | 约 350 MB | 约 13 秒 |

测试用的是较快的桌面处理器（i5-14600K），普通云服务器估计要 2～3 倍的时间，内存差不多。

**推荐配置**，按同时聊天的人数选：

| 同时聊天 | 服务器（全部装在一台） | `SANDBOX_CPUS` | `SANDBOX_MEMORY` | `SANDBOX_MAX_CONCURRENT_EXEC` |
| --- | --- | --- | --- | --- |
| 20 人以内 | 2 核 4 GB | `1` | `1g` | `2` |
| 50 人左右 | 4 核 4 GB | `2`（默认） | `2g`（默认） | `4`（默认） |
| 100 人左右 | 6 核 8 GB | `4` | `4g` | `8` |
| 200 人左右 | 建议[沙箱单独一台](remote-sandbox.md)，8 核 16 GB | `8` | `8g` | `16`（最大） |

人数是**推算的，不是压测结果**，假设每人 2 分钟发一条消息，三分之一的消息会运行代码，每条运行 5 次命令，每次占用 1 核 1.5 秒。你的用户经常处理大文件的话，请选高一档。

性能不够时会这样：

- **CPU 不够**：命令变慢，超过 90 秒（`BASH_TIMEOUT_SEC`）会被终止。沙箱和网关在同一台时，所有用户都可能变卡，所以 `SANDBOX_CPUS` 最好比服务器核数少 1；
- **内存不够**：正在运行的命令会被系统终止，AI 会看到 `Killed`。沙箱本身不受影响，后面的命令照常运行。所有命令共用 `SANDBOX_MEMORY`，一个很大的任务也会影响别人的命令；
- **同时运行的命令太多**：超出 `SANDBOX_MAX_CONCURRENT_EXEC` 的会排队，不会报错。调大它时，内存也要一起加，每条命令至少留 512 MB。

在 `.env` 里修改，改完执行 `docker compose up -d`。想看实际占用，在用户多的时候执行：

```bash
docker stats --no-stream claude-share-sandbox
```

`CPU %` 经常接近核数 × 100%（2 核就是 200%），或者 `MEM %` 经常超过 80%，就该加配置了。

### 需要能访问的地址

| 地址 | 用途 | 访问不了会怎样 |
| --- | --- | --- |
| Docker Hub | 拉取镜像 | 无法安装和升级 |
| `auth.rawaigc.com` | 授权校验 | 用户侧停止服务，见[授权](license.md) |
| `api.ipify.org` 等查询公网 IP 的网站 | 授权校验时确认本机出口 IP | 同上。内置了多个，有一个能访问即可 |
| `claude.ai` | 加载 Claude 网页、Web 车对话 | 给账号绑定代理后，由代理访问 |
| API 接口地址（默认 `api.anthropic.com`） | API 车 | 可以在「API 车」页单独设置代理 |
| `api.tavily.com` | API 车的联网搜索和网页抓取 | 只影响 Tavily 搜索和网页抓取 |
| Cloudflare WARP | 代码沙箱访问公网 | 沙箱仍能运行代码，但不能联网 |

### 安装 Docker

没装 Docker 时，可以用官方脚本安装：

```bash
curl -fsSL https://get.docker.com | sh
```

## 安装

先拿到授权码。授权码绑定服务器的公网 IPv4 地址，在服务器上执行下面的命令可以查到，把它发给授权方登记：

```bash
curl -4 https://api.ipify.org
```

### 交互安装（推荐）

```bash
git clone https://github.com/arxuan09/claude-share-deploy.git
cd claude-share-deploy
./install.sh
```

脚本会依次：

1. 检查 Docker 和 Docker Compose；
2. 生成 `.env`，自动填入随机的数据库密码和内部密钥，并询问授权码、后台密码（可以留空）和端口；
3. 创建数据目录、拉取镜像、启动服务；
4. 等待网关启动和授权校验，打印管理台地址。

第一次要下载约 1.5 GB 镜像，并初始化数据库，时间取决于网速。

### 免交互安装

把配置写在命令前面：

```bash
LICENSE_KEY=你的授权码 ADMIN_PASSWORD=后台密码 GATEWAY_PORT=8080 ./install.sh
```

这种写法只在第一次生成 `.env` 时有效。以后要改配置，直接编辑 `.env`。

### 先写好配置再安装

```bash
cp .env.example .env
chmod 600 .env
vim .env          # 至少填 LICENSE_KEY
./install.sh      # 留空的数据库密码和内部密钥会自动补上随机值
```

`install.sh` 可以重复运行：已有的 `.env` 不会被覆盖，数据不会丢。

## 检查是否装好

```bash
docker compose ps
```

应该有 5 个服务，都显示 `healthy`：

| 容器 | 作用 |
| --- | --- |
| `claude-share` | 网关和管理台 |
| `claude-share-mysql` | 数据库：账号、对话、设置 |
| `claude-share-redis` | 登录状态、当日用量、缓存 |
| `claude-share-sandbox` | API 车的代码沙箱 |
| `claude-share-warp` | 代码沙箱访问公网的出口 |

`claude-share-warp` 不健康时，只影响沙箱联网，其他功能正常。

再确认授权通过：

```bash
docker compose logs claude-share | grep "license check" | tail -n 1
```

看到 `license check: ok` 就可以用了。显示 `rejected` 或 `failed` 时，见[授权不通过](license.md#授权不通过)。

## 端口与防火墙

默认对外端口是 `8080`，在 `.env` 的 `GATEWAY_PORT` 里改，改完执行 `docker compose up -d`。数据库、Redis 和沙箱都不对外开放端口。

用了域名和反向代理后，建议在**云服务商的安全组**里只开放 80 和 443，不对外开放 8080。Docker 映射的端口会绕过 `ufw` 的规则，只在 `ufw` 里禁止是不够的。

## 使用外部 MySQL / Redis

默认使用自带的 MySQL 和 Redis 容器，大多数情况不用改。

已经有自己的数据库时，按下面的步骤操作。可以只换其中一个。

**1. 准备数据库**

- MySQL 8.0：提前建好库，账号要有这个库的全部权限。表由网关启动时自动创建。

  ```sql
  CREATE DATABASE claude_gateway CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
  ```

- Redis 7：选一个没被占用的库编号（`REDIS_DB`，默认 `1`）。

**2. 修改 `.env`**

```bash
MYSQL_HOST=10.0.0.5
MYSQL_PORT=3306
MYSQL_USER=claude
MYSQL_PASSWORD=数据库密码
MYSQL_DATABASE=claude_gateway

REDIS_HOST=10.0.0.5
REDIS_PORT=6379
REDIS_PASSWORD=Redis密码
REDIS_DB=1
```

网关跑在容器里，所以 `127.0.0.1` 指的是容器自己。数据库就在同一台服务器上时，要填服务器的内网 IP，并让数据库监听这个 IP、允许 Docker 网段（通常是 `172.16.0.0/12`）连接。

**3. 不再启动自带的数据库（可选）**

自带的容器空跑着不影响使用。想停掉的话，在部署目录新建 `docker-compose.override.yml`。它不会被 `git pull` 覆盖，需要 Docker Compose 2.24.4 以上：

```yaml
services:
  claude-share:
    depends_on: !reset {}
  mysql:
    profiles: ["disabled"]
  redis:
    profiles: ["disabled"]
```

只换了 MySQL 时，写成这样：

```yaml
services:
  claude-share:
    depends_on: !override
      redis:
        condition: service_healthy
  mysql:
    profiles: ["disabled"]
```

**4. 启动**

```bash
docker compose up -d
docker rm -f claude-share-mysql claude-share-redis    # 之前启动过自带容器、现在不用了才执行；只删容器，data/ 里的数据还在
docker compose logs --tail 50 claude-share            # 没有 mysql / redis 报错就是连上了
```

已有数据要搬到外部数据库时，先按[备份](maintenance.md#备份)导出，再导入新库。

## 卸载

```bash
docker compose down
```

这只会删除容器，数据还在 `data/` 里，重新运行 `./install.sh` 就能恢复。确定不再需要数据时，再自己删除部署目录。
