# Antigravity Windows Toolkit

> Windows 下稳定运行 **Google Antigravity / `agy` CLI / Gemini / OpenAI Codex CLI** 的免 TUN 代理配置方案、排错指南与全局效率插件合集。

本项目总结自真实排障实践，专门解决以下常见痛点：
- 不想开启 **TUN 虚拟网卡**（避免劫持国内软件、局域网与公司/校园内网），但关闭 TUN 后 Antigravity / `agy` 无法联网；
- 浏览器和 `curl` 秒通，但 Antigravity 频繁出现 **`TLS handshake timeout`**；
- 长对话/大上下文场景频繁出现 **`stream reading error: unexpected EOF`**（30~60 秒断流）；
- 共享节点 IP 被误判为中国区（**`Detected location: CN.` / `HTTP 400`**）；
- 想把 **分阶段小步开发（防上下文爆炸）** 和 **Codex CLI（`gpt-6.2-sol` `high` / `xhigh`）** 打包成开箱即用的 Antigravity 全局插件。

---

## 一、免 TUN 规则模式架构

```mermaid
flowchart LR
    A["Windows 本机 (关闭 TUN / 启用环境变量)"] --> B{"FlClash / Mihomo 规则模式"}
    B -->|"国内网站 / 局域网 / 内网"| C["DIRECT 直连"]
    B -->|"Google / Antigravity / Gemini / OpenAI"| D["AI-Exit 策略组"]
    D -->|"第 1 跳 (可随时切换)"| E["Transit-Relay 中转节点"]
    E -->|"第 2 跳 (WireGuard mtu=1280)"| F["Landing-WG 独享纯净出口"]
    F --> G["Google / OpenAI API"]
```

---

## 二、快速开始（完整链路）

### 第 0 步（如需自建独享落地）：在云主机部署 WireGuard 服务端

如果你还没有 WireGuard 落地端，可按 [docs/vps-wireguard-setup.md](docs/vps-wireguard-setup.md) 在全新 Ubuntu / Debian 云主机上 5 分钟搭好服务端（模板已默认预配 **`MTU = 1280`** 与 **`10.66.66.0/24` 多设备 NAT 转发**）。已有可用服务端可跳过此步。

### 第 1 步：写入 Windows 免 TUN 用户环境变量

在仓库根目录打开 **PowerShell** 运行：

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\1-setup-env.ps1
```

该脚本会写入 4 个用户级环境变量：
- `HTTP_PROXY` = `http://127.0.0.1:7890`
- `HTTPS_PROXY` = `http://127.0.0.1:7890`
- `NO_PROXY` = `localhost,127.0.0.1,::1`
- `GODEBUG` = `tlsmlkem=0`（关闭 Go 后量子 ML-KEM 大包分片，显著降低 `TLS handshake timeout`）

> - 如处于公司/校园内网，可追加内网直连网段：`.\scripts\1-setup-env.ps1 -ExtraNoProxy "10.*,172.16.*,192.168.*,*.company.com"`
> - 如代理端口不是 `7890`，使用 `-Port <端口号>`。
> - 如需撤销，运行：`.\scripts\1-setup-env.ps1 -Undo`。
> - **重要**：写入后请彻底退出 Antigravity（包含系统托盘图标）再重新打开生效。

### 第 2 步：配置 Mihomo / FlClash（规则模式 + 链式代理模板）

参考脱敏模板 [templates/mihomo-chained-proxy.example.yaml](templates/mihomo-chained-proxy.example.yaml)：
1. **关闭 TUN 模式**，开启 **系统代理**（端口与第 1 步一致，如 `7890`），出站模式设为 **规则（Rule）**；
2. 若使用 WireGuard 落地或链式代理（`dialer-proxy`），务必在**双端（本地配置与 VPS 端 `wg0`）均设置 `mtu: 1280`** 与 **`persistent-keepalive: 15`**；
3. 模板已内置 **`Auto-TCP`**（TCP 中转优先的 `fallback` 自动故障转移组，探测 `https://cp.cloudflare.com/generate_204`），用于规避电信等宽带下“WireGuard over Hysteria2”双层 UDP 间歇性断流；规则区覆盖低流量的 Google 生态（含 Google Wallet/Pay，不含 YouTube）、OpenAI / Claude / Cursor / Perplexity、GitHub 与技术问答、以及经中转直连落地 VPS 的 SSH 管理规则；
4. 若手动选用 Hysteria2 备用节点且上游订阅下发了远超真实带宽的 `up` / `down`（如 `3000`），建议删除 `up` / `down` 回退到温和的 QUIC BBR 拥塞控制，并保证前置节点开启 `udp: true`。

### 第 3 步：一键验收网络与日志

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\2-verify-network.ps1 -CheckLogs
```

脚本会依次检查：
- 当前用户环境变量；
- 代理出口 IP 与归属地；
- `daily-cloudcode-pa.googleapis.com` 连续 5 次 TLS 握手耗时；
- `gemini.google.com`、`api.openai.com`、`chatgpt.com` 与国内直连（`baidu.com`）耗时；
- `%APPDATA%\Antigravity\logs\language_server.log` 最近 200 行是否存在 `Detected location: CN.` / `HTTP 400` / `TLS handshake timeout`。

### 第 4 步（可选）：安装全局插件与 `codex.cmd`

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\3-install-plugins.ps1
```

---

## 三、核心排错经验速查

完整教程与文档索引：
- **云主机 WireGuard 服务端从零部署**：[docs/vps-wireguard-setup.md](docs/vps-wireguard-setup.md)
- **多台电脑共用同一个 WireGuard 落地端**：[docs/multi-device-wireguard.md](docs/multi-device-wireguard.md)
- **代理与长连接排错原理**：[docs/troubleshooting.md](docs/troubleshooting.md)

| 常见现象 | 根因定位 | 解决方案 |
|---|---|---|
| 关闭 TUN 后 Antigravity / `agy` 连不上 | Go 后端 `language_server` 默认不读 Windows 系统代理 | 设置用户环境变量 `HTTP_PROXY` / `HTTPS_PROXY` / `NO_PROXY` |
| `curl` 秒通但 Antigravity 报 `TLS handshake timeout` | Go 后量子 `ML-KEM` ClientHello 包过大产生分片 | 设置 `GODEBUG=tlsmlkem=0` |
| 长对话 30~60s 报 `unexpected EOF` | 中转节点 WebSocket/CDN 60s 空闲断开或默认保活过长 | 调低 `keep-alive-idle: 15`，减少单轮体积并用 `/compact` |
| Hysteria2 传大上下文频繁超时 | 订阅写死过高 `up`/`down` 触发 Brutal 暴力发包与 UDP QoS | 删掉 `up` / `down` 改用 QUIC BBR |
| 报 `Detected location: CN.` 或 `HTTP 400` | 共享出口 IP 被 Google 地理库标记为不支持地区 | 更换干净独享落地 IP（或通过链式代理固定纯净出口） |
| 裸连 WireGuard 跑几 MB 后连同 SSH 一起超时 | 跨境直连裸 WireGuard 易触发阻断且默认 MTU 1420 易分片 | 用 `dialer-proxy` 中转并设 `mtu: 1280` |

---

## 四、内置全局插件与工具说明

- **[`phased-execution`](plugins/phased-execution/README.md)**（全局规则 + 按需 Skill）：强制将复杂多步任务拆为 2~5 个小阶段逐段推进、按需检索小片段并限制终端输出行数、主动提示 `/compact` 或生成交接摘要，显著降低长上下文引起的响应慢与 SSE 断流风险。
- **[`codex-cli`](plugins/codex-cli/README.md)**（按需 Skill + UTF-8 封装脚本）：让 Antigravity 通过非交互模式调用本地 OpenAI Codex CLI（默认模型 `gpt-6.2-sol`，支持 `high` / `xhigh` 推理深度），配合 [bin/codex.cmd](bin/codex.cmd) 自动解析微软商店版 `OpenAI.Codex` 中的最新版 `codex.exe`。

---

## 五、安全与合规提醒

- 本仓库仅包含通用教程、脱敏示例模板与本地效率插件，**不含任何个人 IP、密钥或订阅内容**。
- 在自己使用时，请勿将真实私钥、服务器配置或个人订阅文件提交到任何公开仓库（`.gitignore` 已默认屏蔽常见敏感文件）。
