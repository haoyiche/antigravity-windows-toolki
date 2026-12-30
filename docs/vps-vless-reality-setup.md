# 云主机部署 VLESS + Reality（TCP 落地端，推荐首选）

相比使用 WireGuard（UDP）作为链式代理第 2 跳，使用 **VLESS + Reality + XTLS-Vision（纯 TCP）** 作为第 2 跳落地端具有 3 个决定性优势：

1. **彻底根治「WireGuard 套 Hysteria2」大包上传黑洞**：
   - 双层 UDP 封装（WireGuard `mtu: 1280` 套进 HY2 QUIC）容易在上传超过 256 KB~1 MB 时触发分片/丢包卡死，直接导致 **Antigravity 10 分钟静默超时（`stream idle timeout`）** 和 **Codex 80 秒反复重连**；
   - 改用纯 TCP 落地后，HY2 转发 TCP 流可跑满带宽且无 UDP 分片问题。
2. **解锁真正的多地区 × 多协议冗余**：
   - 只要第 1 跳能正常转发 TCP 就能带动 `Landing-VLESS`；你可以在同一个 `Auto-TCP`（`fallback`）组里同时放入 **`Hysteria2` → `AnyTLS` → `VMess`**，自动故障转移，既不怕单节点宕机，也不怕校园网/公司网封锁 UDP。
3. **多台电脑共用零冲突**：
   - 与 WireGuard 不同，VLESS 无需为每台电脑分配独立私钥和内网 IP；多台电脑同时在线**直接共用同一组 `UUID` + `public-key` + `short-id`** 即可。

---

## 一、一键部署脚本（幂等、保留已有 WireGuard）

脚本位于 [scripts/vps-setup-vless-reality.sh](../scripts/vps-setup-vless-reality.sh)。它不会修改 `/etc/wireguard/wg0.conf` 或 `sshd`，会自动安装缺失依赖与官方 `Xray-core`、探测空闲端口（优先 `443`，占用时回退 `8443` / `2053`）、探测支持 `TLSv1.3 + h2` 的 Reality 目标域名，并将参数持久化到 `/usr/local/etc/xray/vless-reality.env`（`600 root:root`）。

### 方式一：PowerShell 一条命令（只需输一次 VPS root 密码）

```powershell
Get-Content -Raw -Encoding UTF8 .\scripts\vps-setup-vless-reality.sh | ssh root@<YOUR_LANDING_IP> "tr -d '\r' | bash -s"
```

### 方式二：管道不弹密码时改用两行

```powershell
scp .\scripts\vps-setup-vless-reality.sh root@<YOUR_LANDING_IP>:/tmp/
ssh root@<YOUR_LANDING_IP> "sed -i 's/\r$//' /tmp/vps-setup-vless-reality.sh && bash /tmp/vps-setup-vless-reality.sh"
```

执行成功后，终端末尾会打印 6 行客户端参数（**不会打印私钥**）：

```text
VLESS_SERVER=<YOUR_LANDING_IP>
VLESS_PORT=443
VLESS_UUID=<VLESS_UUID>
REALITY_PUBLIC_KEY=<REALITY_PUBLIC_KEY>
REALITY_SHORT_ID=<REALITY_SHORT_ID>
REALITY_SNI=<REALITY_SNI>
```

---

## 二、客户端 YAML 配置（FlClash / Mihomo）

将上述 6 行参数填入脱敏模板 [templates/mihomo-chained-proxy.example.yaml](../templates/mihomo-chained-proxy.example.yaml) 的 `Landing-VLESS` 与 `Landing-VLESS-Direct`：

```yaml
proxies:
  # 主力：经 Transit-Relay 多协议中转组接入独享落地 VPS
  - name: Landing-VLESS
    type: vless
    server: <YOUR_LANDING_IP>
    port: 443
    uuid: <VLESS_UUID>
    network: tcp
    tls: true
    udp: true
    flow: xtls-rprx-vision
    servername: <REALITY_SNI>
    client-fingerprint: chrome
    reality-opts:
      public-key: <REALITY_PUBLIC_KEY>
      short-id: <REALITY_SHORT_ID>
      support-x25519mlkem768: true
    dialer-proxy: Transit-Relay

  # 应急：不走中转直接连接落地 VPS（机场整体维护或过期时切换）
  - name: Landing-VLESS-Direct
    type: vless
    server: <YOUR_LANDING_IP>
    port: 443
    uuid: <VLESS_UUID>
    network: tcp
    tls: true
    udp: true
    flow: xtls-rprx-vision
    servername: <REALITY_SNI>
    client-fingerprint: chrome
    reality-opts:
      public-key: <REALITY_PUBLIC_KEY>
      short-id: <REALITY_SHORT_ID>
      support-x25519mlkem768: true
```

---

## 三、Xray `v26+` × Mihomo / FlClash 必看 3 个兼容性要点

1. **公钥字段名变化**：新版 `xray x25519` 将公钥打印为 `Password (PublicKey):`（而非旧版 `Public key:`），请务必取该字段填入 `public-key`，不要误填 `Hash32:`。脚本已同时兼容新旧两种格式。
2. **服务端必须设置 `"minClientVer": "1.8.2"`**：Xray `v26.7.11+` 默认要求客户端版本号 `>= 26.3.27`，而 Mihomo / FlClash 握手时硬编码 `1.8.2`，不写此项会导致握手被服务端静默拒绝（`502 Bad Gateway` / 5s 超时）。脚本已自动写入。
3. **客户端必须开启 `support-x25519mlkem768: true`**：Xray `v26.9.8+` 强制要求 REALITY ClientHello 携带后量子密钥交换 `X25519MLKEM768`，而 Mihomo 默认会剥离该扩展。务必在 `reality-opts` 中显式加上 `support-x25519mlkem768: true`。

---

## 四、规则模式与全局模式切换说明

- **日常推荐规则模式（Rule）**：国内流量与局域网直连，Google / Antigravity / OpenAI / Codex 走 `AI-Exit`（默认选中 `Landing-VLESS`）。
- **需要临时切全局模式（Global）时**：直接在 FlClash 切换即可，**无需额外改配置**；只要模板中 `GLOBAL` 策略组将 `Landing-VLESS`（或 `AI-Exit`）排在首位，切到全局后确认选中的是 `Landing-VLESS` 或 `AI-Exit` 即可正常走独享出口。
- **多台电脑同步使用**：直接复制相同配置（或各电脑保留自己的中转订阅节点、填入同一组 6 行 VLESS 参数）即可同时在线，互不踢线。

> 如需在旧电脑继续保留 WireGuard 协议作为备用，请参阅 [docs/vps-wireguard-setup.md](vps-wireguard-setup.md) 与 [docs/multi-device-wireguard.md](multi-device-wireguard.md)。
