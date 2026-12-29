# 域名与 HTTPS

[返回目录](../README.md#文档目录)

> **看不懂这篇？** 强烈建议使用 AI agent 来配置，[把这段话发给它](../README.md#看不懂让-agent-帮你装)就行。

正式使用时，在网关前面加一层反向代理（nginx、宝塔、Nginx Proxy Manager、Caddy 等），把域名转发到 `127.0.0.1:8080`，证书配在反向代理上。

浏览器只允许 HTTPS 网站使用麦克风，所以**语音输入必须配 HTTPS 才能用**。

## 必须配置的几项

| 配置 | 不配会怎样 |
| --- | --- |
| 关闭缓冲 | 回复不会逐字出现，而是卡住很久后整段出来 |
| 加长超时 | 长回复、API 车运行代码时，中途断开 |
| 放开上传大小 | 上传文件报 413。nginx 默认只允许 1 MB |
| 支持 WebSocket | 语音输入用不了 |
| 传递 `Host` 和 `X-Forwarded-Proto` | 网关不知道用户访问的域名和协议，作品预览等页面可能打不开 |
| 调大响应头缓冲区 | 个别页面可能报 502，日志里有 `upstream sent too big header` |

**套了多层反向代理时，每一层都要配。**

前面还有 CDN 或另一层反代，并且是用 HTTP 转发到这台服务器的，下面 nginx 配置里的 `X-Forwarded-Proto` 不能用 `$scheme`，要直接写成 `https`：

```nginx
proxy_set_header X-Forwarded-Proto https;
```

否则网关会以为用户用的是 HTTP，页面能打开但一直加载不完，提示「Couldn't finish loading」。

## nginx / 宝塔

先在 `http { }` 里加上（宝塔：「软件商店 → Nginx → 设置 → 配置修改」）：

```nginx
map $http_upgrade $connection_upgrade {
    default upgrade;
    ''      close;
}
```

再配置网站（宝塔：「网站 → 设置 → 配置文件」）：

```nginx
server {
    listen 80;
    server_name claude.example.com;
    return 301 https://$host$request_uri;
}

server {
    listen 443 ssl;
    server_name claude.example.com;

    ssl_certificate     /path/to/fullchain.pem;
    ssl_certificate_key /path/to/privkey.pem;

    client_max_body_size 110m;

    location / {
        proxy_pass http://127.0.0.1:8080;
        proxy_http_version 1.1;

        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;

        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;

        proxy_buffering off;
        proxy_request_buffering off;
        proxy_read_timeout 900s;
        proxy_send_timeout 900s;

        proxy_buffer_size 64k;
        proxy_buffers 8 64k;
        proxy_busy_buffers_size 128k;
    }
}
```

宝塔用户注意：

- 只保留一个 `location /`。宝塔的「反向代理」功能会另外生成一个，两个同时存在会报错。
- 不要给这个网站开启缓存。
- 如果开了网站防火墙（WAF），它可能误拦聊天内容。遇到发消息报 403，先关掉它试一下。

改完检查并生效：

```bash
nginx -t && nginx -s reload
```

## Nginx Proxy Manager

1. **Proxy Hosts → Add Proxy Host**：
   - Forward Hostname / IP 填服务器的内网 IP。NPM 自己也跑在容器里，**不能填 `127.0.0.1`**；
   - Forward Port 填 `8080`；
   - 打开 **Websockets Support**，不要打开 Cache Assets。
2. **SSL** 选项卡：申请证书，打开 Force SSL。
3. **Advanced** 选项卡，填入：

```nginx
client_max_body_size 110m;
proxy_buffering off;
proxy_request_buffering off;
proxy_read_timeout 900s;
proxy_send_timeout 900s;
proxy_buffer_size 64k;
proxy_buffers 8 64k;
proxy_busy_buffers_size 128k;
```

## Caddy

Caddy 会自动申请证书，也自带 WebSocket 支持：

```
claude.example.com {
    reverse_proxy 127.0.0.1:8080 {
        flush_interval -1
    }
}
```

## 用了 Cloudflare

- 「SSL/TLS」模式选 **Full (strict)**，不要选 Flexible，否则可能出现重定向死循环。
- 免费版和 Pro 版单次上传上限是 100 MB，再大的文件会被 Cloudflare 拒绝。
- 不要对整站开启缓存规则（Cache Everything），否则可能把一个用户的页面缓存给另一个用户。
- 不要开启 Rocket Loader，它会改写页面脚本，可能导致页面白屏。

## 检查是否配好

1. 打开 `https://你的域名/userlogin`，能看到登录页；
2. 登录、选车，发一条消息，回复应该**逐字出现**；
3. 上传一个几 MB 的文件；
4. 确认正常后，在云服务商的安全组里关掉 8080 端口的外网访问。
