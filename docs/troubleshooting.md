# Antigravity Windows 代理与长连接排错手册

本文记录 Windows 环境下不使用 TUN 模式稳定运行 Antigravity、`agy` CLI、Gemini 与 OpenAI Codex CLI 时的 6 类典型网络问题与排查方法。

---

## 1. 关闭 TUN 后 Antigravity / `agy` 无法连接，但浏览器正常

### 原因
Antigravity 的核心后端 `language_server`（Go 进程）在默认情况下**不会读取 Windows 的 WinINet 系统代理设置**；浏览器走系统代理所以正常，而 `language_server` 会直接直连导致超时或连接失败。

### 解决
显式配置 Windows **用户环境变量**：
- `HTTP_PROXY=http://127.0.0.1:7890`
- `HTTPS_PROXY=http://127.0.0.1:7890`
- `NO_PROXY=localhost,127.0.0.1,::1`

写完后必须**彻底退出 Antigravity（包括右下角托盘图标）并重启**，`language_server` 子进程才会继承新环境变量。可直接使用 `scripts\1-setup-env.ps1`。

> 注意：如果你在本地完全关闭了代理软件，命令行工具读取到 `HTTP_PROXY` 后会报 `connectex: No connection could be made because the target machine actively refused it`。此时重新打开代理软件，或运行 `1-setup-env.ps1 -Undo` 清除即可。

---

## 2. `curl` 测速秒通，但 Antigravity 日志频繁报 `TLS handshake timeout`

### 原因
新版 Go 运行时默认启用了后量子密钥交换（`ML-KEM`），会使 TLS `ClientHello` 数据包明显变大并产生分片。部分代理中转网关或防火墙对分片 `ClientHello` 兼容性差，导致系统 `curl` 一切正常，而 Go 客户端频繁卡死在 TLS 握手阶段。

### 解决
设置用户环境变量：
```powershell
GODEBUG=tlsmlkem=0
```
强制 Go 回退到经典的 X25519 密钥交换（`1-setup-env.ps1` 已自动包含该项）。

---

## 3. 长对话 / 大上下文 30~60 秒后必报 `stream reading error: unexpected EOF`

### 常见诱因
1. **中转或落地节点走 WebSocket + 反代/CDN**：不少服务端反代（如 Nginx/CDN）默认存在 **60 秒空闲读超时**；当模型深度思考超过 30~60 秒未吐字时，长连接会被中转端直接掐断。
2. **TCP 保活阈值过长**：Mihomo 默认 `keep-alive-idle` 较长，若中间 NAT/网关在 30~60 秒回收空闲连接，也会触发 `unexpected EOF`。
3. **单轮对话体积过大**：积累几十轮历史记录、长日志或大量截图后，每次请求都要上传巨大上下文并延长首字等待时间。

### 解决
- 在代理配置文件中显式启用短间隔保活：
  ```yaml
  disable-keep-alive: false
  keep-alive-idle: 15
  keep-alive-interval: 15
  ```
- 优先使用直连 TCP/TLS 或 WireGuard 协议作为干净落地，避免长期依赖带 60s 反代超时限制的节点。
- 对长任务采用分阶段开发（可安装本仓库的 `phased-execution` 插件），及时使用 `/compact` 压缩上下文或新开干净对话交接。

---

## 4. Hysteria2 节点发短消息正常，发长上下文频繁超时

### 原因
Hysteria2 基于 UDP/QUIC 并自带 **Brutal 拥塞控制**。许多订阅下发的节点配置中带有极大的 `up` / `down` 值（例如 `up: 3000` / `down: 3000`，在 Mihomo 中不带单位默认表示 **3000 Mbps**）。
一旦上传大段上下文，Brutal 会按 3 Gbps 目标速率猛发 UDP 数据包，超出真实跨境链路承载上限后立刻引发队列溢出、严重自我丢包与运营商 UDP QoS 限速。

### 解决
移除 Hysteria2 节点中的 `up` 和 `down` 字段（让客户端回退到自适应的 **QUIC BBR 拥塞控制**），或将其调小至明显低于真实上行带宽的保守值。

---

## 5. 日志出现 `Detected location: CN.` 或 `HTTP 400: User location is not supported`

### 如何精准诊断
第三方 IP 查询网站（如 `ip.sb` / `ip-api`）的地理库经常滞后。最准确的方法是直接检查 Antigravity 本地日志 `%APPDATA%\Antigravity\logs\language_server.log`：

```powershell
Select-String -Path "$env:APPDATA\Antigravity\logs\language_server.log" -Pattern 'Detected location|USER_LOCATION|HTTP 400' | Select-Object -Last 10
```

- 仅辅助接口 `aicode.googleapis.com` 报 `Detected location: CN.` 时，客户端通常会 `falling back to CCPA` 暂时可用，但说明该共享 IP 已被标脏。
- 一旦主接口返回 `FAILED_PRECONDITION (code 400): User location is not supported for the API use.`，说明该出口 IP 已被彻底地区封禁，无法通过本地调参绕过，必须更换干净的海外独享出口 IP。

---

## 6. WireGuard 跨网超时与 `dialer-proxy` 链式代理要点

1. **双端 MTU 统一设为 `1280`**：在宽带 PPPoE 或链式封装场景下，WireGuard 默认 `1420` MTU 很容易导致大包分片丢弃（表现为能 ping 通、小请求通，但 TLS 拉证书或网页加载卡死）。不仅客户端 `Landing-WG` 要设 `mtu: 1280`，Linux VPS 端也要同步设置：
   ```bash
   sudo ip link set dev wg0 mtu 1280
   ip link show wg0   # 确认输出包含 mtu 1280
   ```
   同时在 `/etc/wireguard/wg0.conf` 的 `[Interface]` 段写入 `MTU = 1280`，确保重启不失效。
2. **避开双层 UDP（Hysteria2 + WireGuard）间歇性黑洞**：国内宽带（尤其电信）对持续 UDP 流量易触发 2~5 分钟 QoS 丢包黑洞。建议 `Transit-Relay` 优先使用带 `udp: true` 的 **TCP 中转节点（VMess+WS / AnyTLS）** 并配合 `Auto-TCP`（`fallback` 组，探测地址使用 `https://cp.cloudflare.com/generate_204`），将 Hysteria2 作为手动备用。
3. **手动切换 `Transit-Relay` 后秒级恢复技巧**：Mihomo 的 WireGuard 出站会复用旧底层 UDP 会话，切换中转节点后往往要等 1~3 分钟超时才会重握。切换后顺手在 FlClash **连接 → 全部关闭（Close All）**，即可在 3~5 秒内重建握手。
4. **直连落地 VPS 的 SSH 超时怎么办**：在规则顶部添加 `IP-CIDR,<YOUR_LANDING_IP>/32,Transit-Relay,no-resolve`（注意走 `Transit-Relay` 而非 `Landing-WG`，避免回环），再用 Git 自带的 `connect.exe -S 127.0.0.1:7890 %h %p` 经本机代理 SSH 登录（示例见 `templates/ssh-config.example`）。
