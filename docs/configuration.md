# 配置说明

[返回目录](../README.md#文档目录)

> **看不懂这篇？** 强烈建议使用 AI agent 来配置，[把这段话发给它](../README.md#看不懂让-agent-帮你装)就行。

所有配置都在部署目录的 `.env` 里，`docker-compose.yml` 不需要改。修改后执行下面的命令生效：

```bash
docker compose up -d
```

只执行 `docker compose restart` **不会**读取新配置。

密码请只用字母和数字。`@`、`/`、`:`、`$`、`#` 这类字符可能导致连接失败。

用户中心接口、账号、代理、限速、API 车的 API Key 都不在 `.env` 里，在管理台设置，保存后立即生效。

## 必填和常用

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `LICENSE_KEY` | 无，**必填** | 授权码，见[授权](license.md) |
| `ADMIN_PASSWORD` | 空 | 管理台密码。留空时用授权码登录；设置后，授权码不能再登录管理台 |
| `GATEWAY_PORT` | `8080` | 对外端口 |
| `TZ` | `Asia/Shanghai` | 时区。每日限额按这个时区的零点清零 |

## 管理台登录

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `ADMIN_JWT_SECRET` | 安装时随机生成 | 登录状态的签名密钥。改掉它，所有已登录的管理台都要重新登录 |
| `ADMIN_JWT_EXPIRE_MIN` | `720` | 登录一次的有效时间（分钟） |

只改 `ADMIN_PASSWORD` 时，已经登录的浏览器在到期前仍然有效。怀疑密码泄露时，把 `ADMIN_JWT_SECRET` 也换掉。

## 数据库

使用自带的数据库时一般不用改。换成外部数据库见[使用外部 MySQL / Redis](deploy.md#使用外部-mysql--redis)。

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `MYSQL_HOST` / `MYSQL_PORT` | `mysql` / `3306` | 地址和端口。`mysql` 就是自带的容器 |
| `MYSQL_USER` | `root` | 自带的 MySQL 只支持 `root` |
| `MYSQL_PASSWORD` | 安装时随机生成 | 自带的 MySQL 只在第一次启动时使用它设置密码，**之后不要改**，否则网关连不上数据库 |
| `MYSQL_DATABASE` | `claude_gateway` | 库名 |
| `REDIS_HOST` / `REDIS_PORT` | `redis` / `6379` | 地址和端口。`redis` 就是自带的容器 |
| `REDIS_PASSWORD` | 空 | 自带的 Redis 填了密码后会自动启用验证 |
| `REDIS_DB` | `1` | 库编号 |

## 代码沙箱

只影响 API 车。带 * 的变量，沙箱在另一台服务器上时要改那台服务器的配置，见[按机器配置调整](remote-sandbox.md#按机器配置调整)。

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `AGENT_TOOLS_ENABLED` | `true` | 文件工具总开关。关闭后，AI 不能读写文件和运行命令 |
| `BASH_TOOL_ENABLED` | `true` | 是否允许运行命令 |
| `AGENT_MAX_STEPS` | `50` | 一条消息最多跑几步，1–100。每一步调用一次模型，调低可以限制单条消息的费用 |
| `AGENT_TIMEOUT_MIN` | `30` | 一条消息最长运行几分钟，10–120 |
| `BASH_TIMEOUT_SEC` | `90` | 单条命令最长运行几秒，5–180 |
| `SANDBOX_URL` | 本机沙箱 | 沙箱在另一台服务器时填它的地址，见[教程](remote-sandbox.md) |
| `SANDBOX_CERT_SHA256` | 空 | 沙箱在另一台服务器时填它的证书指纹 |
| `SANDBOX_TOKEN` | 安装时随机生成 | 网关访问沙箱的令牌 |
| `SANDBOX_CPUS` * | `2` | 最多使用几核，不能超过服务器的核数。安装时检测到单核会自动改成 1 |
| `SANDBOX_MEMORY` * | `2g` | 最多使用多少内存 |
| `SANDBOX_MAX_CONCURRENT_EXEC` * | `4` | 同时执行几条命令，1–16，超出的排队。怎么设置见[推荐配置](deploy.md#沙箱需要多少性能) |
| `SANDBOX_MAX_TOTAL_BYTES` * | `5368709120`（5 GB） | 所有对话的工作区总磁盘上限，超出后清理最久没用的。`0` 表示不限 |
| `SANDBOX_MAX_SESSION_BYTES` * | `536870912`（512 MB） | 单个对话的磁盘上限，64 MB–4 GB |
| `SANDBOX_MAX_SESSION_FILES` * | `20000` | 单个对话的文件数上限，100–100000 |
| `SANDBOX_HOME_CLEANUP_MINUTES` * | `60` | 依赖包等临时目录闲置多久后清理（分钟），10–10080 |

## 沙箱联网

沙箱只能通过 Cloudflare WARP 访问公网的 80 和 443 端口，不会暴露服务器的 IP，也访问不到服务器内网。

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `SANDBOX_EGRESS_ENABLED` | `true` | 是否允许联网。关闭后不能安装依赖、下载文件 |
| `SANDBOX_EGRESS_MODE` | `denylist` | `denylist`：只禁止黑名单里的域名；`allowlist`：只允许白名单里的域名 |
| `SANDBOX_EGRESS_BLOCKED_DOMAINS` | 空 | 黑名单，用英文逗号隔开，自动包含子域名 |
| `SANDBOX_EGRESS_ALLOWED_DOMAINS` | 空 | 白名单，格式同上 |
| `SANDBOX_EGRESS_MAX_BYTES_PER_EXEC` | `524288000`（500 MB） | 单条命令的流量上限，最大 2 GB。沙箱在另一台服务器时，两边都要设置 |
| `WARP_SOCKS_USER` / `WARP_SOCKS_PASSWORD` | `warp` / 随机生成 | 内部使用，不用改 |
| `WARP_LICENSE` | 空 | WARP+ 密钥，留空使用免费版 |
| `WARP_MEMORY` | `512m` | WARP 容器的内存上限 |

只允许安装 Python 和 npm 依赖的例子：

```bash
SANDBOX_EGRESS_MODE=allowlist
SANDBOX_EGRESS_ALLOWED_DOMAINS=pypi.org,files.pythonhosted.org,registry.npmjs.org
```

## 其他

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `IMAGE_TAG` | `latest` | 网关镜像版本，[回滚](maintenance.md#回滚)时使用 |
| `SANDBOX_IMAGE_TAG` | `latest` | 沙箱镜像版本 |
| `SESSIONS` | 空 | 首次启动时导入账号。不建议使用，请在管理台添加账号 |
