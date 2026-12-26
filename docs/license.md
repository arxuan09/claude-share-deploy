# 授权

[返回目录](../README.md#文档目录)

## 规则

- 授权码绑定服务器的**公网出口 IPv4**。换服务器或换 IP 后，要联系授权方更新。
- 网关启动后，以及之后每 5 分钟，自动校验一次。
- 续费、换绑 IP 后**不用重启**，最多等 5 分钟，或在管理台「授权」页点「立即校验」。
- 授权校验始终直连，不经过代理池里的代理。

授权没通过时：

| 受影响 | 不受影响 |
| --- | --- |
| 用户页面和所有对话，显示「服务暂不可用」（HTTP 503） | 管理台可以正常登录和使用 |
| | `/health` 仍返回 200 |
| | 已有数据不会丢失 |

授权中心临时连不上时，从最近一次校验通过算起，网关还能继续服务 6 小时。这段时间内**不要重启网关**，重启后要重新校验通过才能服务。

## 填写或更换授权码

编辑 `.env` 里的 `LICENSE_KEY`，然后执行：

```bash
docker compose up -d
```

没有设置 `ADMIN_PASSWORD` 时，管理台的登录密码也会变成新的授权码。

## 授权不通过

打开管理台「授权」页查看原因，也可以看日志：

```bash
docker compose logs claude-share | grep "license check" | tail -n 3
```

| 页面显示 | 日志里的 reason | 处理 |
| --- | --- | --- |
| 没有填写授权码 | `license_key_missing` | 在 `.env` 里填写 `LICENSE_KEY`，执行 `docker compose up -d` |
| 授权码不存在，或不属于本应用 | `not_found` | 检查有没有抄错、多空格，是不是拿了其他产品的授权码 |
| 服务器出口 IP 与授权绑定的 IP 不一致 | `ip_mismatch` | 把「授权」页显示的出口 IP 发给授权方换绑 |
| 授权已到期 | `expired` | 联系授权方续费 |
| 授权已暂停 / 已吊销 | `suspended` / `revoked` | 联系授权方 |
| 当前版本过低，请先升级 | `version_unsupported` | [升级](maintenance.md#升级)到最新版 |

日志显示 `license check failed` 或 `egress ip lookup failed`，说明服务器连不上授权中心，或者查不到自己的公网 IP。在服务器上测试：

```bash
curl -4 -m 10 https://api.ipify.org; echo
curl -m 10 -o /dev/null -w '%{http_code}\n' https://auth.rawaigc.com
```

第一条应该返回 IP，第二条应该返回一个三位数状态码。返回 `000` 说明连不上，检查服务器的防火墙、安全组出站规则和 DNS。

服务器有多个公网 IP 时，要绑定的是**访问外网时使用的那个**，以「授权」页显示的为准。
