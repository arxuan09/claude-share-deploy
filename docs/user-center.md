# 对接用户中心

[返回目录](../README.md#文档目录)

> **看不懂这篇？** 强烈建议使用 AI agent 来配置，[把这段话发给它](../README.md#看不懂让-agent-帮你装)就行。

网关自己不管注册、付费和套餐，这些由你的业务系统（用户中心）负责。你需要提供三个接口：

| 接口 | 在「设置 → 外部服务」里的名称 | 什么时候调用 | 必须 |
| --- | --- | --- | --- |
| [登录](#一登录接口) | OAuth 验证 URL | 用户进入时 | 是 |
| [限速](#二限速接口) | 审计限速 URL | 每次发消息之前 | 否，不填就用[本地限速](admin.md#本地限速) |
| [计次](#三计次接口) | 审计计次 URL | Web 车每次回复完成之后；API 车每次调用模型之后 | 否 |

Web 车和 API 车共用这三个地址。填写限速或计次地址前，必须先填登录地址。

整个流程：

1. 用户在你的网站登录，你给他生成一个 token；
2. 用户点击[一键登录链接](#一键登录链接)进入网关；
3. 网关把 token 发给你的**登录接口**，得到用户 ID；
4. 用户每次发消息前，网关询问你的**限速接口**，允许才发送；
5. 网关通知你的**计次接口**，由你扣次数或扣费。Web 车在回复完成后通知一次，API 车每调用一次模型通知一次。

接口要求：

- 网关能访问到，建议使用 HTTPS；
- 返回 JSON；
- **15 秒**内响应，超时按失败处理。限速接口的耗时会直接算进用户的等待时间，应尽量快。

> 接口和网关在同一台服务器时，地址不能写 `127.0.0.1`，那是容器自己。请写域名或服务器的内网 IP。

## 一键登录链接

```
https://你的域名/userlogin?user_token=<token>
```

| 参数 | 说明 |
| --- | --- |
| `user_token` | 用户的 token，也可以写成 `userToken`。含特殊字符时要做 URL 编码 |
| `car` | 可选。填账号的名称或 ID，直接进入这个账号；填 `api`，直接进入 API 车。不填则进入选车页 |

- 指定的车不可用时，会进入选车页让用户自己选；
- token 验证失败时，显示「无法进入」，几秒后回到登录页；
- 登录状态保持 24 小时，期间访问会自动续期。

token 出现在网址里，相当于用户的登录凭证。建议使用随机的长字符串，设置有效期。但要注意：网关会**一直用登录时的 token** 调用限速和计次接口，token 过期后用户就不能发消息了，需要重新从你的网站进入。

### 返回首页

用户点聊天页快捷菜单里的「返回首页」，会回到你的网站。带 `car` 参数直接进入聊天页时，一般能自动记住来源网站；从选车页进入时不会自动记住。

也可以在聊天页网址后面加 `shareUrl` 指定，例如 `https://你的域名/new?shareUrl=https://www.example.com`。加在 `/userlogin` 后面不会生效。

## 一、登录接口

网关发送：

```http
POST <OAuth 验证 URL>
Content-Type: application/x-www-form-urlencoded

userToken=<token>
```

验证成功时返回：

```json
{"code": 1, "user_id": "10001", "email": "user@example.com"}
```

| 字段 | 说明 |
| --- | --- |
| `code` | 必须是数字 `1`，其他值都算失败 |
| `user_id` | 必须是**字符串**，不能为空，建议不超过 64 个字符 |
| `email` | 可选 |

失败时返回其他 `code` 即可。用户看到的是统一的提示，不会显示你返回的错误信息。

> **`user_id` 必须长期不变。** 用户的对话和文件都归在它名下，变了以后，用户就看不到以前的对话。请使用数据库里的用户 ID，不要用昵称、邮箱或 token。

## 二、限速接口

网关发送：

```http
POST <审计限速 URL>
Authorization: Bearer <token>
Content-Type: application/json
```

```json
{
  "action": "next",
  "model": "claude-sonnet-5-6",
  "messages": [{"content": {"parts": ["用户这次发的内容"]}}]
}
```

API 车会多带三个字段，Web 车没有：

| 字段 | 说明 |
| --- | --- |
| `car_type` | 固定为 `"api"` |
| `conversation_id` | 对话 ID |
| `estimated_input_tokens` | 本次内容的 Token 粗略估算，**不含历史对话**，实际用量通常更大 |

允许发送时返回：

```json
{"status": "approved"}
```

拒绝时返回原因，会直接显示给用户：

```json
{"status": "rejected", "error": "今日次数已用完，升级套餐可继续使用"}
```

**只有 `status` 为 `approved` 才放行。** 你的接口报错、超时或返回其他内容，用户都不能发消息，所以要保证它稳定。

`model` 的取值见管理台「模型列表」。不想区分模型时，在「设置」里打开「发给外部限速和计次接口时，模型名一律写成 claude-default」。

## 三、计次接口

网关在后台通知你，不影响用户看到回复。请求方式与限速接口相同，也用 `Authorization: Bearer <token>` 识别用户。

**Web 车**只在回复成功后通知，内容与限速接口一样，没有 Token 用量。

**API 车**会带上用量。AI 使用工具时，一条消息会多次调用模型，**每调用一次就通知一次**，不等整条消息结束。例如用户发一条消息，AI 先执行命令、再搜索、最后回答，你会依次收到 3 次通知：

| 第几次 | `status` | `is_final` | `usage` |
| --- | --- | --- | --- |
| 1 | `partial` | `false` | 第 1 次调用的用量 |
| 2 | `partial` | `false` | 第 2 次调用的用量 |
| 3 | `ok` | `true` | 第 3 次调用的用量 |

不使用工具的消息通常只有 1 次通知，直接是 `ok`。内容如下：

```json
{
  "action": "next",
  "event_id": "7d0c0c5e-…",
  "turn_id": "3b1f…",
  "step": 1,
  "is_final": true,
  "model": "claude-sonnet-5-6",
  "upstream_model": "claude-sonnet-5-6",
  "car_type": "api",
  "conversation_id": "0f8c…",
  "status": "ok",
  "agent_steps": 1,
  "tool_calls": 0,
  "search_calls": 0,
  "duration_ms": 1200,
  "ttft_ms": 300,
  "usage": {
    "input_tokens": 100,
    "cache_creation_input_tokens": 400,
    "cache_creation_1h_input_tokens": 0,
    "cache_read_input_tokens": 1500,
    "total_input_tokens": 2000,
    "output_tokens": 250,
    "output_estimated": false,
    "total_tokens": 2250,
    "web_search_requests": 0,
    "cache_hit_rate": 0.75
  },
  "messages": [{"content": {"parts": ["用户这次发的内容"]}}]
}
```

| 字段 | 说明 |
| --- | --- |
| `event_id` | 每次通知都不同，用来去重 |
| `turn_id` | 同一条消息的所有通知相同 |
| `step` | 这条消息的第几次通知，从 1 开始 |
| `is_final` | 是不是这条消息的最后一次通知 |
| `status` | `partial` 这条消息还没结束。最后一次通知是整条消息的结果：`ok` 成功，`error` 失败，`canceled` 用户中途停止 |
| `usage.input_tokens` | 没有用到缓存的输入 |
| `usage.cache_creation_input_tokens` | 写入缓存的输入 |
| `usage.cache_creation_1h_input_tokens` | 上一项里保留 1 小时的部分，单价更高；其余保留 5 分钟 |
| `usage.cache_read_input_tokens` | 从缓存读取的输入，单价通常低很多 |
| `usage.total_input_tokens` | 没用到缓存、写入缓存、从缓存读取三项之和 |
| `usage.output_tokens` | 输出，包含思考 |
| `usage.output_estimated` | 输出是不是估算的，见[中途停止怎么计费](#中途停止怎么计费) |
| `agent_steps` | 调用了几次模型 |
| `usage.web_search_requests` | 其中用官方搜索的次数，由模型接口按次收费，不在 Token 里 |
| `search_calls` | 联网搜索和读取网页的总次数，包含官方搜索和 Tavily |
| `duration_ms` / `ttft_ms` | 耗时 / 整条消息的首字耗时（毫秒） |

除了 `ttft_ms`，用量、次数和耗时都是**这一次新增的，不是累计值**，把同一条消息的几次通知相加就是总量。

怎么扣：

- **按 Token 计费**：每次通知都计入，包括 `partial`、`error` 和 `canceled`。建议换算成美元，见[按美元额度计费](#建议按美元额度计费)；
- **按次计费**：只计 `status` 为 `ok` 的，一条成功的消息正好一次。Web 车没有 `status` 字段，直接计一次。

**标题总结的通知**：新对话起标题也会调用一次模型，用量单独通知一次（没成功时会换模型重试，或在后面的回复完成后再补，每次消耗了 Token 的调用各通知一次）：`status` 是 `partial`，`is_final` 是 `false`，`turn_id` 与消息的不同，之后没有最后一次通知。按上面的规则处理即可：按 Token 计费的照常入账，按次计费的不计。`upstream_model` 是后台设置的标题总结模型，记得把它的价格也录入。

### 中途停止怎么计费

| 情况 | 通知的用量 |
| --- | --- |
| 正常完成 | 模型接口返回的真实用量 |
| 模型接口报错后自动重试 | 失败的那次返回了用量就计入，没返回就不计 |
| 执行命令或搜索时停止 | 之前的调用都已经通知过，最后一次通知的用量是 0 |
| **正在输出时停止**，或连接中断、超时 | 输入是真实用量；输出按已经收到的内容估算，`output_estimated` 为 `true` |
| 没有消耗 Token 就失败 | 不通知 |

正在输出时停止需要估算，是因为模型接口只在输出结束时才给出真实的输出用量。估算会有误差。用户关闭或刷新网页不算停止，后台会继续完成，按完整用量通知。

### 返回结果

处理成功后返回：

```json
{"status": "ok"}
```

用户的额度在一条消息中途用完时，加上 `stop`，网关就不再继续调用模型：

```json
{"status": "ok", "stop": true, "error": "本月额度已用完"}
```

- `error` 会直接显示给用户，不填则显示「额度已用完」。已经输出的内容会保留；
- `status` 仍然返回 `ok`，表示这次通知已经入账；`stop` 要写成布尔值 `true`；
- 停止后还会收到这条消息的最后一次通知，`status` 是 `error`，用量是 0；
- 网关在下一次调用前最多等你 2 秒，**超时一次后，这条消息不再等待**，只看已经收到的结果。所以接口要尽快返回；
- 只对 API 车有效。需要网关 v1.0.32 或更高版本，旧版本会忽略这个字段。

连不上你的接口时，API 车会重试 2 次，`event_id` 不变；**其他失败不会重试**，包括超时和返回错误，因为你可能已经扣过费。通知失败不影响用户看到的回复。最近一次通知的结果在「设置」里显示，API 车每次的结果在「调用日志」里显示。

## 建议：按美元额度计费

API 车建议给每个用户设一个**美元额度**，按每次通知的 Token 用量换算成美元扣除，不要直接限制 Token 总数。不同 Token 的价格差别很大：同样是 100 万 Token，Claude Opus 5.6 的输出是 20 美元，读取缓存只要 0.2 美元。只看 `total_tokens` 会算不准成本。

做法分三步：

1. **给用户加额度**：例如套餐每月 20 美元，用户表里存剩余额度；
2. **录入模型价格**：建一张价格表，每个模型存输入、缓存写入（5 分钟）、缓存写入（1 小时）、缓存读取、输出五个单价；
3. **接口里使用**：限速接口检查剩余额度，大于 0 才返回 `approved`；计次接口每收到一次通知，就算出美元并扣除，扣完没有余额时返回 `"stop": true`。

### 模型价格

单位是**美元 / 100 万 Token**，2026 年 12 月 27 日从 Anthropic 官网抄录。价格会调整，录入前请核对[官方价格页](https://platform.claude.com/docs/en/about-claude/pricing)。

| 模型 | 输入 | 缓存写入（5 分钟） | 缓存写入（1 小时） | 缓存读取 | 输出 |
| --- | --- | --- | --- | --- | --- |
| `claude-fable-5-2` | 8 | 10 | 16 | 0.20 | 40 |
| `claude-fable-5-1` | 10 | 12.50 | 20 | 0.25 | 50 |
| `claude-fable-5` | 10 | 12.50 | 20 | 1 | 50 |
| `claude-opus-5-6`、`claude-opus-5-5` | 4 | 5 | 8 | 0.20 | 20 |
| `claude-opus-5`、`claude-opus-4-8`、`claude-opus-4-7`、`claude-opus-4-6` | 5 | 6.25 | 10 | 0.50 | 25 |
| `claude-sonnet-5-6`、`claude-sonnet-5-5` | 2 | 2.50 | 4 | 0.10 | 10 |
| `claude-sonnet-5` | 2 | 2.50 | 4 | 0.20 | 10 |
| `claude-sonnet-4-6` | 3 | 3.75 | 6 | 0.30 | 15 |
| `claude-haiku-5-5`，输入不超过 10 万 Token | 0.10 | 0.125 | 0.20 | 0.01 | 0.50 |
| `claude-haiku-5-5`，输入超过 10 万 Token | 0.50 | 0.625 | 1 | 0.05 | 2.50 |
| `claude-haiku-4-5` | 1 | 1.25 | 2 | 0.10 | 5 |

- **缓存写入有两种价格**：保留 5 分钟的是输入价的 1.25 倍，保留 1 小时的是 2 倍。网关默认只申请 5 分钟，管理台的「提示词缓存保留时间」选了 1 小时才会申请 1 小时。另外**有的中转站会自己改成 1 小时**，所以两种都要录入，用 `usage.cache_creation_1h_input_tokens` 区分；
- 对接后请和中转站的账单核对一次。中转站账单标着 1 小时，而通知里 `cache_creation_1h_input_tokens` 一直是 0，说明它没有返回这项明细，这时把缓存写入全部按 1 小时的价格算；
- `claude-haiku-5-5` 按**单次调用**的 `usage.total_input_tokens` 判断是否超过 10 万，超过后这次调用全部按高价算。每次通知对应一次调用，直接判断即可，不要把整条消息加起来再判断；
- 使用中转站时，按中转站的价格录入。

### 计算公式

```
费用（美元）=（input_tokens × 输入价
            +（cache_creation_input_tokens − cache_creation_1h_input_tokens）× 5 分钟写入价
            + cache_creation_1h_input_tokens × 1 小时写入价
            + cache_read_input_tokens × 缓存读取价
            + output_tokens × 输出价）÷ 1,000,000
```

以上面的通知为例，模型是 `claude-sonnet-5-6`：

```
（100 × 2 + 400 × 2.5 + 1500 × 0.1 + 250 × 10）÷ 1,000,000 = 0.00385 美元
```

如果这 400 个缓存写入都是 1 小时的（`cache_creation_1h_input_tokens` 也是 400），就是：

```
（100 × 2 + 400 × 4 + 1500 × 0.1 + 250 × 10）÷ 1,000,000 = 0.00445 美元
```

`cache_creation_1h_input_tokens` 已经包含在 `cache_creation_input_tokens` 里，`total_input_tokens` 也已经包含全部输入，都不要重复加。

### 参考代码

用 SQLite 演示，换成你自己的数据库时，**去重、记账、扣额度要放在同一个事务里**。

```python
import json
import re
import sqlite3
from decimal import Decimal as D

# 美元 / 100 万 Token：输入、缓存写入 5 分钟、缓存写入 1 小时、缓存读取、输出。正式使用时放到数据库，方便调价
PRICES = {
    "claude-opus-5-6": (D("4"), D("5"), D("8"), D("0.20"), D("20")),
    "claude-sonnet-5-6": (D("2"), D("2.50"), D("4"), D("0.10"), D("10")),
    "claude-haiku-5-5": (D("0.10"), D("0.125"), D("0.20"), D("0.01"), D("0.50")),
}
HAIKU_55_LONG = (D("0.50"), D("0.625"), D("1"), D("0.05"), D("2.50"))
FALLBACK = (D("10"), D("12.50"), D("20"), D("1"), D("50"))  # 没录入的模型先按最高价算，并提醒自己补录
MARKUP = D("1")  # 加价倍率，例如 1.2 表示加价 20%


def cost_usd(data):
    usage = data["usage"]
    model = re.sub(r"-\d{8}$", "", data["upstream_model"])  # 去掉日期后缀
    price = PRICES.get(model)
    if price is None:
        print("没有录入价格的模型：", model)
        price = FALLBACK
    if model == "claude-haiku-5-5" and usage["total_input_tokens"] > 100_000:
        price = HAIKU_55_LONG
    write_1h = usage["cache_creation_1h_input_tokens"]
    tokens = (
        usage["input_tokens"],
        usage["cache_creation_input_tokens"] - write_1h,
        write_1h,
        usage["cache_read_input_tokens"],
        usage["output_tokens"],
    )
    return sum(t * p for t, p in zip(tokens, price)) / 1_000_000 * MARKUP


# 金额用整数存，单位是十亿分之一美元，避免小数误差
db = sqlite3.connect(":memory:")
db.execute("CREATE TABLE users (id TEXT PRIMARY KEY, balance INTEGER NOT NULL)")
db.execute("CREATE TABLE charges (event_id TEXT PRIMARY KEY, user_id TEXT, turn_id TEXT, amount INTEGER, raw TEXT)")


def can_send(user_id):
    """限速接口：还有额度才允许发送"""
    row = db.execute("SELECT balance FROM users WHERE id = ?", (user_id,)).fetchone()
    return row is not None and row[0] > 0


def charge(user_id, data):
    """计次接口：partial、ok、error、canceled 都要扣"""
    amount = int((cost_usd(data) * 1_000_000_000).to_integral_value())
    with db:  # 同一个事务
        added = db.execute(
            "INSERT OR IGNORE INTO charges VALUES (?, ?, ?, ?, ?)",
            (data["event_id"], user_id, data["turn_id"], amount, json.dumps(data)),
        ).rowcount
        if added:  # event_id 重复时不再扣
            db.execute("UPDATE users SET balance = balance - ? WHERE id = ?", (amount, user_id))
    if can_send(user_id):
        return {"status": "ok"}
    return {"status": "ok", "stop": True, "error": "额度已用完"}  # 计次接口直接返回这个结果
```

### 注意事项

- **用 `upstream_model` 查价格**，不要用 `model`。`model` 是你在管理台里起的名称，打开统一模型名后还会全部变成 `claude-default`；`upstream_model` 才是实际调用的模型。
- **没录入价格的模型不要按 0 算**，否则上线新模型后就是免费的。先按最高价扣并提醒自己，或者在限速接口里拒绝。
- **计次接口一定要返回 `stop`**。一条消息最多会调用 50 次模型，而限速接口只在消息开始前检查一次。不返回 `stop`，额度用完后这条消息仍会继续跑，可能超出几美元。
- **额度仍可能扣成小额负数**。费用要等调用结束才知道，所以最多超出大约一次调用的费用；用户同时发送多条消息时，每条都可能超出一次。想再减少，可以要求剩余额度高于一个最低值（例如 0.1 美元）才放行。
- **Web 车没有用量**，通知里没有 `usage`，不能按 Token 算。可以每条扣固定金额，或者单独限制次数。
- **联网搜索另外花钱**。按次收取的搜索费不在 Token 里：官方搜索按 `usage.web_search_requests` 算，Anthropic 官方价是每次 0.01 美元；其余的由 Tavily 收取。需要的话每次加一笔。
- **保存每次通知的原文和当时的扣费金额**。调价以后，旧账单不会跟着变，用户有疑问时也能查。

## 示例代码

下面是一个完整的例子，只需要 Python 3.9 以上，不用安装依赖。数据存在内存里，只用来理解流程和联调，正式使用时换成你自己的数据库。

```python
import json
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs

# 演示数据：token -> 用户。正式使用时从数据库查询
USERS = {
    "demo-token-alice": {"id": "10001", "email": "alice@example.com", "remaining": 50},
    "demo-token-bob": {"id": "10002", "email": "bob@example.com", "remaining": 0},
}
LOCK = threading.Lock()


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        size = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(size).decode("utf-8")

        if self.path == "/oauth":
            token = parse_qs(body).get("userToken", [""])[0]
            user = USERS.get(token)
            if not user:
                return self.reply({"code": 0, "msg": "token 无效"})
            return self.reply({"code": 1, "user_id": user["id"], "email": user["email"]})

        if self.path not in ("/limit", "/notify"):
            return self.reply({"error": "not found"}, 404)

        user = USERS.get(self.headers.get("Authorization", "").removeprefix("Bearer "))
        if not user:
            return self.reply({"status": "rejected", "error": "登录已过期，请重新进入"})
        data = json.loads(body)

        if self.path == "/limit":
            if user["remaining"] <= 0:
                return self.reply({"status": "rejected", "error": "次数已用完"})
            return self.reply({"status": "approved"})

        # /notify：按次计费，只计成功的，partial 不计。Web 车没有 status 字段，收到就是成功
        if data.get("status", "ok") == "ok":
            with LOCK:
                user["remaining"] -= 1
        tokens = data.get("usage", {}).get("total_tokens", 0)
        print(f"用户 {user['id']} 模型 {data['model']} Token {tokens} 剩余 {user['remaining']} 次", flush=True)
        self.reply({"status": "ok"})

    def reply(self, data, status=200):
        raw = json.dumps(data, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)


ThreadingHTTPServer(("0.0.0.0", 9000), Handler).serve_forever()
```

保存为 `user_center.py`，运行：

```bash
python3 user_center.py
```

然后在「设置 → 外部服务」填写：

| 名称 | 地址 |
| --- | --- |
| OAuth 验证 URL | `http://服务器内网IP:9000/oauth` |
| 审计限速 URL | `http://服务器内网IP:9000/limit` |
| 审计计次 URL | `http://服务器内网IP:9000/notify` |

用 `https://你的域名/userlogin?user_token=demo-token-alice` 登录，发几条消息，终端里会打印每次的计次结果。

## 上线前检查

先用命令模拟网关，确认三个接口的返回正确。把地址和 token 换成你的：

```bash
curl -d 'userToken=demo-token-alice' http://127.0.0.1:9000/oauth

curl -H 'Authorization: Bearer demo-token-alice' -H 'Content-Type: application/json' \
  -d '{"action":"next","model":"claude-sonnet-5-6","messages":[{"content":{"parts":["你好"]}}]}' \
  http://127.0.0.1:9000/limit

curl -H 'Authorization: Bearer demo-token-alice' -H 'Content-Type: application/json' \
  -d '{"action":"next","model":"claude-sonnet-5-6","car_type":"api","status":"ok","usage":{"total_tokens":2250},"messages":[{"content":{"parts":["你好"]}}]}' \
  http://127.0.0.1:9000/notify
```

管理台里的「测试」按钮只检查网络连通，**不能代替这一步**。

再逐项确认：

- [ ] 用错误的 token 登录会失败；
- [ ] 两个不同的用户登录后，互相看不到对话；
- [ ] 额度用完后不能发消息，并且能看到你写的提示；
- [ ] Web 车和 API 车各发一条，计次都正确；
- [ ] API 车发一条需要执行命令的消息（例如「用 Python 算一下 123*456」），会收到多次通知：按次只扣 1 次，按 Token 每次都扣；
- [ ] 登录接口通过后，**停用或删除管理台里的测试用户**，他们仍然可以登录。

## 用脚本管理账号和代理

管理台的功能都有对应的接口，可以在自己的系统里调用。全部是 POST + JSON：

```bash
# 登录，返回的 data.token 默认 12 小时有效
curl -H 'Content-Type: application/json' -d '{"password":"后台密码"}' \
  https://你的域名/admin/api/login

# 之后的请求带上 token
curl -H 'Authorization: Bearer <data.token>' -H 'Content-Type: application/json' -d '{}' \
  https://你的域名/admin/api/accounts/list
```

| 接口 | 用途 |
| --- | --- |
| `/admin/api/accounts/list`、`create`、`update`、`delete` | 账号 |
| `/admin/api/accounts/refresh-models` | 刷新账号的套餐和模型 |
| `/admin/api/proxies/list`、`create`、`update`、`delete`、`check` | 代理 |
| `/admin/api/local-users/list`、`create`、`update`、`delete` | 测试用户 |

返回格式是 `{"code": …, "data": …, "msg": "…"}`。具体参数可以在浏览器开发者工具的「网络」里，照着管理台的请求来写。

这些接口拥有全部管理权限，账号列表里还包含完整的 sessionKey。只能在你的后端调用，不要放到网页前端。
