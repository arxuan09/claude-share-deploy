# 把沙箱部署到另一台服务器

[返回目录](../README.md#文档目录)

> **看不懂这篇？** 强烈建议使用 AI agent 来配置，[把这段话发给它](../README.md#看不懂让-agent-帮你装)就行。

代码沙箱是 API 专线车用来运行代码、处理文件的容器。默认和网关装在同一台服务器上，**大多数情况不用拆开**。

下面两种情况适合拆开：

- **主服务器配置不高**：沙箱最多会用 2 核 CPU 和 2 GB 内存，运行代码时可能拖慢网关。沙箱镜像也占约 2.6 GB 磁盘。
- **更看重主服务器的安全**：沙箱运行的是 AI 按用户要求写的代码。沙箱本身已经做了隔离，再放到单独的机器上，就算隔离被突破，那台机器上也没有你的 Claude 账号、API Key、数据库和聊天记录。

只用 Web 车的话用不到沙箱，不需要看这篇。

## 工作方式

```
用户 ──> 主服务器（网关、数据库） ──> 沙箱服务器（入口 ──> 沙箱 ──> WARP 出口 ──> 公网）
```

- 只有主服务器会主动连接沙箱服务器，沙箱服务器不需要访问主服务器。
- 两台之间用 HTTPS 加密。证书在安装时自动生成，**不需要域名，也不用申请证书**。主服务器会核对证书指纹，防止连到冒充的服务器。
- 沙箱服务器的入口只放行你填写的主服务器 IP，并且要求访问令牌。
- 沙箱服务器不需要授权码。

## 准备

沙箱服务器的要求：x86_64（amd64）的 Linux，Docker 和 Docker Compose v2，建议 2 核 4 GB、20 GB 以上磁盘，用户多时按[沙箱需要多少性能](deploy.md#沙箱需要多少性能)选择。最好离主服务器近一些，每次运行代码、读写文件都要在两台之间传输。

还需要确认两个 IP：

| | 通过公网连接 | 两台在同一内网（或用 WireGuard / Tailscale 连通） |
| --- | --- | --- |
| 主服务器的 IP | 公网**出口** IPv4，在主服务器上用 `curl -4 https://api.ipify.org` 查看 | 主服务器的内网 IP |
| 沙箱服务器的 IP | 公网 IPv4，安装时自动获取 | 沙箱服务器的内网 IP |

能走内网时优先走内网，更快，也不用对公网开放端口。

然后在沙箱服务器的安全组里放行 **8443** 端口，来源只填主服务器的 IP。

## 第一步：安装沙箱服务器

在**沙箱服务器**上执行：

```bash
git clone https://github.com/arxuan09/claude-share-deploy.git
cd claude-share-deploy/sandbox-server
./install.sh
```

脚本会询问主服务器的 IP，以及主服务器用哪个 IP 连接本机（走公网时直接回车）。其余的自动生成。

也可以不交互：

```bash
# 通过公网连接
GATEWAY_IP=主服务器公网IP ./install.sh

# 两台在同一内网
GATEWAY_IP=主服务器内网IP SANDBOX_HOST=沙箱服务器内网IP ./install.sh
```

完成后会打印三行配置，下一步要用：

```bash
SANDBOX_URL=https://203.0.113.10:8443
SANDBOX_TOKEN=一串随机字符
SANDBOX_CERT_SHA256=证书指纹
```

`SANDBOX_TOKEN` 相当于沙箱的密码，不要发给别人。忘了记录时，重新运行 `./install.sh` 会再打印一次，内容不变。

## 第二步：修改主服务器

在**主服务器**的部署目录里操作。

**1. 编辑 `.env`**，写入上面三行。`SANDBOX_TOKEN` 原来就有，要**替换掉旧值**，不要写成两行。

**2. 停用主服务器自带的沙箱：**

```bash
cp sandbox-server/main-server.override.yml docker-compose.override.yml
```

如果已经有自己的 `docker-compose.override.yml`（比如用了外部数据库），不要覆盖，把里面 `sandbox` 和 `warp` 两段加进去。

**3. 重启生效，并删除不再使用的容器：**

```bash
docker compose up -d
docker rm -f claude-share-sandbox claude-share-warp
```

重启时，正在生成的回复最多等 60 秒，建议在用户少的时候操作。

## 第三步：检查

**1.** 打开管理台「API 车 → 自动接管与上下文」，点「检测沙箱健康」。显示「沙箱就绪」和「WARP 正常」就可以了。这一步会同时检查地址、证书和令牌。刚安装完时 WARP 可能还没连上，等一分钟再试。

**2.** 选 API 专线车，发一句「用 Python 算一下 1 到 100 的和」，确认能运行。

确认都正常后，主服务器上的 `data/sandbox` 可以删除。它只存放沙箱里的临时工作文件；用户上传的文件和 AI 交付的文件存放在 `data/files`，**不要删**。切换后，旧对话里没有交付的中间文件不会带到新沙箱。

## 安全建议

- 这台服务器只跑沙箱，不要放别的网站、数据库或密钥。
- 不要在它上面保存能登录主服务器的 SSH 密钥。
- 两台在同一内网时，在安全组里禁止沙箱服务器主动访问主服务器。
- 安全组只开放 SSH 和 8443，8443 只允许主服务器访问。

## 按机器配置调整

在沙箱服务器的 `sandbox-server/.env` 里改，改完重新运行 `./install.sh`：

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `SANDBOX_CPUS` | `2` | 最多使用几核。**不能超过服务器的核数**，否则启动报错。安装时检测到单核会自动改成 1 |
| `SANDBOX_MEMORY` | `2g` | 最多使用多少内存 |
| `SANDBOX_MAX_CONCURRENT_EXEC` | `4` | 同时执行几条命令，超出的排队。怎么设置见[推荐配置](deploy.md#沙箱需要多少性能) |
| `SANDBOX_MAX_TOTAL_BYTES` | `5368709120` | 工作区总磁盘上限（字节） |
| `SANDBOX_PORT` | `8443` | 对外端口。改了以后，主服务器的 `SANDBOX_URL` 和安全组也要改 |
| `GATEWAY_IP` | 无 | 允许访问的主服务器 IP。主服务器换 IP 后要改；多个用空格隔开 |

其他带 * 的变量见[配置说明](configuration.md#代码沙箱)，需要时自己加到这个文件里。

单条命令的超时、是否允许联网、域名黑白名单，仍然在**主服务器**的 `.env` 里设置，见[配置说明](configuration.md#代码沙箱)。

## 升级

两台服务器都要升级，先升级沙箱服务器：

```bash
# 沙箱服务器
cd claude-share-deploy && git pull && cd sandbox-server && ./install.sh

# 主服务器
cd claude-share-deploy && git pull && ./update.sh
```

## 出问题时

| 现象 | 原因和处理 |
| --- | --- |
| 检测提示「访问令牌不一致」 | 两边 `.env` 的 `SANDBOX_TOKEN` 不一样。改好后在主服务器执行 `docker compose up -d` |
| 检测提示 `EOF` 或 `connection reset` | 主服务器的 IP 不在 `GATEWAY_IP` 里。执行 `docker compose logs entry`，`rejected connection from` 后面就是主服务器实际使用的 IP。填好后在沙箱服务器重新运行 `./install.sh` |
| 检测提示 `timeout` 或 `connection refused` | 安全组没放行端口，或沙箱没启动。在沙箱服务器执行 `docker compose ps` 查看 |
| 检测提示「证书指纹不一致」 | `SANDBOX_CERT_SHA256` 填错，或沙箱服务器重装过。在沙箱服务器重新运行 `./install.sh`，用新打印的值替换 |
| 检测提示 `failed to verify certificate` | 主服务器的 `.env` 里漏填了 `SANDBOX_CERT_SHA256` |
| 检测提示「WARP 不可用」 | 沙箱能运行代码，但不能联网。看 `docker compose logs warp` |
| 启动报 `range of CPUs` | `SANDBOX_CPUS` 超过了服务器核数，改小 |

表里的 `docker compose` 命令在沙箱服务器的 `sandbox-server` 目录里执行。

## 改回本机沙箱

在主服务器上：

1. 删除 `docker-compose.override.yml`（自己加过别的内容时，只删 `sandbox` 和 `warp` 两段）；
2. 从 `.env` 里删掉 `SANDBOX_URL` 和 `SANDBOX_CERT_SHA256` 这两行；
3. 运行 `./update.sh`。

然后在沙箱服务器的 `sandbox-server` 目录执行 `docker compose down`。
