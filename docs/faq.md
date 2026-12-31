# 常见问题

[返回目录](../README.md#文档目录)

## 安装和启动

**`install.sh` 提示无法连接 Docker**

Docker 没启动，或当前用户没有权限。用 root 运行，或先执行 `systemctl start docker`。

**提示端口被占用（`port is already allocated`）**

在 `.env` 里把 `GATEWAY_PORT` 换成没用过的端口，再运行 `./install.sh`。

**报 `no matching manifest` 或 `exec format error`**

服务器是 ARM 架构，镜像只支持 x86_64（amd64）。

**报 `range of CPUs is from 0.01 to 1.00`**

服务器只有 1 核。在 `.env` 里设置 `SANDBOX_CPUS=1`，再运行 `./install.sh`。

**拉取镜像很慢或超时**

服务器访问 Docker Hub 不畅，需要给 Docker 配置镜像加速或代理，然后重新运行 `./install.sh`。

**网关一直重启，日志里有 `Access denied`**

`.env` 里的 `MYSQL_PASSWORD` 与数据库里的不一致，一般是安装后改过它。改回原来的密码，再执行 `docker compose up -d`。

**网关一直重启，日志里有 `lookup mysql`、`server misbehaving` 或 `no such host`**

MySQL 容器没有在运行。先看它的状态、日志和服务器资源：

```bash
docker compose ps -a mysql
docker compose logs --no-log-prefix --tail 30 mysql
free -h; df -h .
```

常见原因：

- 内存不够，MySQL 被系统终止：关掉占内存的程序，或增加内存、swap；
- 磁盘满了：清理出空间；
- 日志里有 `InnoDB`、`upgrade`、`Permission denied` 等报错：可能是 `data/mysql` 里的数据损坏、来自其他版本的 MySQL，或者权限不对。把日志发给授权方，**不要删除 `data/`**。

处理好后执行 `docker compose up -d`。

**`install.sh` 一直停在「等待网关就绪」**

正常情况下几秒就好。v1.0.36 起，启动失败时脚本会立刻说明原因；旧版脚本请先执行 `git pull` 再运行。

## 打不开

**用户页面显示「服务暂不可用」（503）**

授权没有通过，见[授权不通过](license.md#授权不通过)。

**域名打不开，但 `http://服务器IP:8080` 可以**

是反向代理的问题，对照[域名与 HTTPS](reverse-proxy.md)检查。

**都打不开**

执行 `docker compose ps`，确认 `claude-share` 是 `healthy`；再检查云服务商的安全组有没有放行端口。

**管理台提示密码错误**

设置了 `ADMIN_PASSWORD` 时只能用它登录，不能用授权码；没设置时用授权码登录。改过 `.env` 后，要执行 `docker compose up -d` 才会生效。

## 登录和选车

**一键登录显示「无法进入」**

登录接口没有通过。按[上线前检查](user-center.md#上线前检查)用 `curl` 测试，常见原因：

- `code` 返回的不是数字 `1`；
- `user_id` 返回了数字，必须是字符串；
- 接口地址写成了 `127.0.0.1`，网关在容器里访问不到。

**选车页没有车，或者车是灰色的**

- 账号没有启用，或勾选了「仅作外壳」；
- 账号显示「会话失效」，见[处理方法](admin.md#账号显示会话失效)；
- API 车没有启用，或「运行状态」显示配置未完整、缺少外壳号。

**更新了 sessionKey，还是显示「会话失效」**

用批量导入更新的，还要到「模型列表」点一次「同步账号模型」。单独编辑账号的，说明新的 sessionKey 也已失效，请重新获取。（v1.0.41 及更早版本，编辑后也要点一次「刷新模型」。）

**用户说以前的对话不见了**

- 检查你的登录接口，同一个用户每次返回的 `user_id` 必须相同；
- Web 车的对话属于当时的那个账号，账号被删除后只能查看本地保存的内容；
- 检查「设置 → 会话保留」是否设置了自动删除。

## 对话

**回复不会逐字出现，等很久后一次出来**

反向代理没有关闭缓冲。套了多层代理的，每一层都要检查。

**长回复中途断开**

反向代理的超时太短，设置成 900 秒。

API 车的回复末尾显示「生成中断」时，是模型接口出了问题。网关已经自动重试过，稍后发送「继续」可以接着做。经常出现时，联系接口提供方或换一家。

**发消息提示次数用完，或被拒绝**

- 接了限速接口：提示内容就是你的接口返回的。提示 `audit HTTP 500` 之类，说明接口报错了；
- 没接限速接口：在「设置 → 本地限速」检查额度。

**没有设置限额，用户却提示达到限制**

这是 Claude 账号自己的官网限额，换一辆车，或等账号恢复。

**Web 车经常打不开，或频繁「会话失效」**

- 账号可能被 Cloudflare 拦截，或者 IP 质量不好。给账号绑定固定的代理，见[代理池](admin.md#代理池)；
- 同一个 sessionKey 不要同时在其他地方使用，也不要在原来的浏览器里退出登录。

**语音输入用不了**

需要 HTTPS，并且反向代理要支持 WebSocket。

## API 车

**「测试 Anthropic 连通性」失败**

- `401`：API Key 不正确；
- `404`：Base URL 多写了 `/v1/messages`，或中转站不支持 Anthropic 原生接口；
- 超时：服务器不能直接访问接口，填写「上游代理 URL」；
- 提示模型不存在：检查模型 ID，中转站的模型名不同时填「上游映射名」。

**能聊天，但不能联网搜索**

接口不支持官方搜索，又没有填写 Tavily API Key，见[联网搜索](api-car.md#联网搜索)。

**AI 不能运行代码**

在「API 车」点「检测沙箱健康」。沙箱不可达时，执行 `docker compose ps` 和 `docker compose logs --tail 100 sandbox` 查看原因。

**运行代码很慢、超时，或提示 `Killed`**

服务器性能不够。`Killed` 一般是内存用完了，见[沙箱需要多少性能](deploy.md#沙箱需要多少性能)。

**所有命令都报 `bwrap: Can't fork for pid 1` 或 `Resource temporarily unavailable`**

v1.0.41 及更早版本的问题，沙箱用久了就会出现。先执行 `docker compose restart sandbox` 恢复，再[升级](maintenance.md#升级)到 v1.0.42 或更新的版本。

**沙箱能运行代码，但不能安装依赖**

先执行 `docker compose restart warp`，等一分钟再试。v1.0.46 及更早版本用几天后，WARP 会因为内存不足退出，而且不会自己恢复，重启后请[升级](maintenance.md#升级)到 v1.0.47 或更新的版本。

重启后还不行，执行 `docker compose logs --tail 50 warp`，查看 WARP 是否连上。服务器网络限制了 WARP 时，沙箱不能联网，其他功能不受影响。使用白名单模式时，检查域名是否已加入。

**回答到一半停了**

达到了「单次最大输出」，思考内容也计算在内。网关会自动接着做几次，仍没写完时，回复末尾会提示「已达到单次输出上限」，发送「继续」可以接着做。经常出现时，在管理台「API 车」页面调高，最大 128000。

## 文件

**上传提示 413**

反向代理限制了上传大小。nginx 设置 `client_max_body_size 110m;`。

**上传失败，或以前的文件打不开**

- 单个文件最大 100 MB，每个用户最多 1 GB，保留 30 天；
- 服务器剩余磁盘不足 10 GB 时会提前清理，见[磁盘空间](maintenance.md#磁盘空间)。

## 计次不对

- 在「设置」里查看最近一次计次的结果，API 车在「调用日志」里看「Token 回调」；
- API 车一条消息会通知多次，按次计费只计 `status` 为 `ok` 的，按 Token 计费每次都计入，见[计次接口](user-center.md#三计次接口)；
- **按次多扣**：检查是不是没看 `status`，把 `partial` 也算了；
- 只有连不上你的接口时才会重试，超时或返回错误不会重试；
- 本地测试用户的 token 也会发给你的接口。

## 还是解决不了

求助时请提供：

1. 做了什么操作、看到什么提示，最好有截图；
2. `docker compose ps` 的输出；
3. 出问题前后的日志：`docker compose logs --since 30m claude-share`；
4. 某段对话有问题时，在管理台「会话」打开它，点「导出完整数据」，把文件一起发来，见[会话](admin.md#会话)。

**不要**发送 `.env`、授权码、sessionKey 和 API Key。日志发出前，请先检查[有没有敏感信息](maintenance.md#查看日志)。
