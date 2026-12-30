# Antigravity Windows Toolkit

> Windows 下稳定运行 **Google Antigravity / `agy` CLI / Gemini / OpenAI Codex CLI** 的免 TUN 代理配置方案、排错指南与全局效率插件合集。

本项目总结自真实排障实践，专门解决以下常见痛点：
- 不想开启 **TUN 虚拟网卡**（避免劫持国内软件、局域网与公司/校园内网），但关闭 TUN 后 Antigravity / `agy` 无法联网；
- 浏览器和 `curl` 秒通，但 Antigravity 频繁出现 **`TLS handshake timeout`**；
- 长对话/大上下文场景频繁出现 **`stream reading error: unexpected EOF`**（30~60 秒断流）；
- 新对话仅 1~2 轮就长期卡在「正在运行」无思考输出（**`stream idle timeout (10m0s)`**）或 **Codex 80s 反复重连**（双层 UDP 大包上传黑洞）；
- 共享节点 IP 被误判为中国区（**`Detected location: CN.` / `HTTP 400`**）；
- 想把 **分阶段小步开发（防上下文爆炸）** 和 **Codex CLI（`gpt-6.2-sol` `high` / `xhigh`）** 打包成开箱即用的 Antigravity 全局插件。

---

## 一、免 TUN 规则模式架构

```mermaid
flowchart LR
    A["Windows 本机 (关闭 TUN / 启用环境变量)"] --> B{"FlClash / Mihomo 规则模式"}
    B -->|"国内网站 / 局域网 / 内网"| C["DIRECT 直连"]
    B -->|"Google / Antigravity / Gemini / OpenAI"| D["AI-Exit 策略组"]
    D -->|"第 1 跳 (Auto-TCP: HY2 → AnyTLS → VMess)"| E["Transit-Relay 多协议冗余中转组"]
    E -->|"第 2 跳 (VLESS+Reality TCP，首选)"| F["Landing-VLESS 独享纯净出口"]
    F --> G["Google / OpenAI API"]
```

---

## 二、快速开始（完整链路）

### 第 0 步（推荐首选）：在云主机部署 VLESS + Reality（纯 TCP 落地端）

**强烈推荐优先部署纯 TCP 的 `VLESS + Reality` 落地端**：既彻底消除「WireGuard 套 Hysteria2」的大包上传黑洞，又让 `Hysteria2` / `AnyTLS` / `VMess` 全部加入 `Auto-TCP` 多协议自动冗余，且**多台电脑同时在线共用同一组参数零冲突**。

- 一键脚本：[scripts/vps-setup-vless-reality.sh](scripts/vps-setup-vless-reality.sh)（幂等、不修改已有 WireGuard、已内置 Xray `v26+` 的 `minClientVer: "1.8.2"` 与 `Password (PublicKey)` 适配）；
- 完整教程：[docs/vps-vless-reality-setup.md](docs/vps-vless-reality-setup.md)；
- 如需保留旧版 WireGuard 作为协议备份，请参考 [docs/vps-wireguard-setup.md](docs/vps-wireguard-setup.md)。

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

### 第 2 步：配置 Mihomo / FlClash（规则模式 + 多协议链式代理模板）

参考脱敏模板 [templates/mihomo-chained-proxy.example.yaml](templates/mihomo-chained-proxy.example.yaml)：
1. **关闭 TUN 模式**，开启 **系统代理**（端口与第 1 步一致，如 `7890`），出站模式设为 **规则（Rule）**；
2. 主力第 2 跳使用 **`Landing-VLESS`**（纯 TCP `VLESS + Reality`），务必在 `reality-opts` 中开启 **`support-x25519mlkem768: true`**（适配 Xray `v26.9.8+`）；另附 `Landing-VLESS-Direct` 直连应急与 `Landing-WG`（`mtu: 1280`）备份；
3. 模板已内置 **`Auto-TCP`**（`fallback` 多协议自动故障转移组：`Hysteria2` → `AnyTLS` → `VMess`，探测 `https://cp.cloudflare.com/generate_204`，`interval: 180`）以及 **`GLOBAL`** 策略组（首选 `Landing-VLESS`，需要临时切全局模式时直接切换即可，无需改配置）；
4. 多台电脑同时使用时，**`Landing-VLESS` 可直接共用同一组 `UUID` + `public-key` + `short-id`，零冲突**；仅当使用 `Landing-WG` 备份时才需参考 [docs/multi-device-wireguard.md](docs/multi-device-wireguard.md) 分配独立私钥和内网 IP；
5. 若前置节点是 `hysteria2` 且上游订阅下发了远超真实带宽的 `up` / `down`（如 `3000`），建议删除 `up` / `down` 回退到 QUIC BBR 拥塞控制。

### 第 3 步：一键验收网络、上传黑洞与日志

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\2-verify-network.ps1 -CheckLogs
```

脚本会依次检查：
- 当前用户环境变量；
- 代理出口 IP 与归属地；
- `daily-cloudcode-pa.googleapis.com` 连续 5 次 TLS 握手耗时；
- `gemini.google.com`、`api.openai.com`、`chatgpt.com` 与国内直连（`baidu.com`）耗时；
- **1 MB / 2 MB 上传黑洞压测**（POST `https://speed.cloudflare.com/__up`，可加 `-SkipUpload` 跳过）；
- `%APPDATA%\Antigravity\logs\language_server.log` 最近 200 行是否存在 `Detected location: CN.` / `HTTP 400` / `TLS handshake timeout` / **`stream idle timeout`**。

### 第 4 步（可选）：安装全局插件与 `codex.cmd`

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\3-install-plugins.ps1
```

---

## 三、核心排错经验速查

完整教程与文档索引：
- **云主机 VLESS + Reality 服务端部署（推荐首选）**：[docs/vps-vless-reality-setup.md](docs/vps-vless-reality-setup.md)
- **云主机 WireGuard 服务端从零部署（可选备份）**：[docs/vps-wireguard-setup.md](docs/vps-wireguard-setup.md)
- **多台电脑共用同一个 WireGuard 落地端**：[docs/multi-device-wireguard.md](docs/multi-device-wireguard.md)
- **代理与长连接排错原理**：[docs/troubleshooting.md](docs/troubleshooting.md)

| 常见现象 | 根因定位 | 解决方案 |
|---|---|---|
| 关闭 TUN 后 Antigravity / `agy` 连不上 | Go 后端 `language_server` 默认不读 Windows 系统代理 | 设置用户环境变量 `HTTP_PROXY` / `HTTPS_PROXY` / `NO_PROXY` |
| `curl` 秒通但 Antigravity 报 `TLS handshake timeout` | Go 后量子 `ML-KEM` ClientHello 包过大产生分片 | 设置 `GODEBUG=tlsmlkem=0` |
| 新对话 1~2 轮就卡死零思考（`stream idle timeout`）或 Codex 80s 反复重连 | `WireGuard (UDP)` 套 `Hysteria2 (QUIC/UDP)` 触发大包上传黑洞 | 改用 **`VLESS+Reality` 纯 TCP 落地**（多协议 `Auto-TCP` 冗余） |
| Xray `v26+` REALITY 走 FlClash/Mihomo 报 `502` / 5s 超时 | `minClientVer` 默认 `26.3.27` 且强检 `X25519MLKEM768` | 服务端设 `"minClientVer": "1.8.2"`，客户端加 `support-x25519mlkem768: true` |
| 部分 `AnyTLS` 节点探活通但 WireGuard 断链 | 服务端未实际转发 WireGuard `UDP:51820` | 改用 `Landing-VLESS` 纯 TCP 落地，或为 WG 单独实测 UDP 节点 |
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
