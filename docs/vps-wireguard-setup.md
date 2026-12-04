# 从零在 Linux 云主机部署 WireGuard 落地服务端

本文面向新购 **Ubuntu 22.04 / 24.04** 或 **Debian 12** 独享海外云主机（VPS），提供一套开箱即用、**已内置 `MTU = 1280` 与 `10.66.66.0/24` 多设备 NAT 转发**的 WireGuard 服务端部署流程，可直接配合本仓库的 [templates/mihomo-chained-proxy.example.yaml](../templates/mihomo-chained-proxy.example.yaml) 使用。

---

## 第 1 步：确认公网默认网卡名称

SSH 登录云主机后，执行：

```bash
ip route show default
```

记录输出中 `dev` 后面的网卡名（常见为 `eth0`、`ens3` 或 `enp1s0`），下文统一记为 `<ETH_IFACE>`。

---

## 第 2 步：安装 WireGuard 与 iptables

```bash
sudo apt update && sudo apt install -y wireguard iptables
```

---

## 第 3 步：开启内核 IPv4 转发（持久化）

```bash
echo "net.ipv4.ip_forward = 1" | sudo tee /etc/sysctl.d/99-wireguard.conf
sudo sysctl --system
```

确认输出末尾包含 `net.ipv4.ip_forward = 1`。

---

## 第 4 步：生成服务端与第 1 台电脑密钥对

建议直接在 `/etc/wireguard` 下生成（自动限制权限，避免私钥泄漏）：

```bash
sudo -i
cd /etc/wireguard
umask 077
wg genkey | tee server.key | wg pubkey > server.pub
wg genkey | tee pc1.key    | wg pubkey > pc1.pub
```

查看需要填写的密钥内容（**切勿分享或提交到公开仓库**）：

```bash
cat server.key   # 服务端私钥 -> 填入下方 /etc/wireguard/wg0.conf
cat server.pub   # 服务端公钥 -> 填入本地模板 <SERVER_WG_PUBLIC_KEY>
cat pc1.key      # 客户端私钥 -> 填入本地模板 <YOUR_WG_PRIVATE_KEY>
cat pc1.pub      # 客户端公钥 -> 填入下方 /etc/wireguard/wg0.conf 的 [Peer]
```

### 客户端与服务端字段对应关系（最容易填反，请核对）

| 本地客户端模板占位符 | 云主机上的来源 |
|---|---|
| `<YOUR_LANDING_IP>` | 云主机的公网 IPv4 地址 |
| `<YOUR_WG_PRIVATE_KEY>` | `pc1.key` 的内容（客户端私钥） |
| `<SERVER_WG_PUBLIC_KEY>` | `server.pub` 的内容（服务端公钥） |

---

## 第 5 步：写入 `/etc/wireguard/wg0.conf`

将下面模板中的 `<SERVER_PRIVATE_KEY>`、`<ETH_IFACE>` 和 `<PC1_PUBLIC_KEY>` 替换为实际值后保存（如 `nano /etc/wireguard/wg0.conf`）：

```ini
[Interface]
Address = 10.66.66.1/24
ListenPort = 51820
MTU = 1280
PrivateKey = <SERVER_PRIVATE_KEY>

# 关键：放行整个 10.66.66.0/24 子网，方便后续接入第 2 台电脑（如 10.66.66.3）
PostUp = iptables -t nat -A POSTROUTING -s 10.66.66.0/24 -o <ETH_IFACE> -j MASQUERADE; iptables -A FORWARD -i wg0 -j ACCEPT; iptables -A FORWARD -o wg0 -j ACCEPT
PostDown = iptables -t nat -D POSTROUTING -s 10.66.66.0/24 -o <ETH_IFACE> -j MASQUERADE; iptables -D FORWARD -i wg0 -j ACCEPT; iptables -D FORWARD -o wg0 -j ACCEPT

[Peer]
# 第 1 台电脑
PublicKey = <PC1_PUBLIC_KEY>
AllowedIPs = 10.66.66.2/32
```

> 说明：
> - **`MTU = 1280`**：与客户端 `mtu: 1280` 双端对齐，避免跨境/链式代理大包分片导致 TLS 卡死或 `EOF`。
> - **`10.66.66.0/24`**：相比部分一键脚本写死的单 IP `10.66.66.2`，直接写整个 `/24` 网段可让多设备无需修改防火墙规则即可扩展。

---

## 第 6 步：锁定权限、放行端口并启动服务

1. 锁定配置文件权限并退出 root shell：
   ```bash
   chmod 600 /etc/wireguard/wg0.conf
   exit
   ```
2. 若系统启用了 `ufw` 防火墙，放行 **UDP 51820**（若云厂商网页控制台还有安全组/防火墙，也要同步放行 UDP `51820`）：
   ```bash
   sudo ufw status
   # 如果显示 Status: active，再执行：
   sudo ufw allow 51820/udp
   ```
3. 启动并设为开机自启：
   ```bash
   sudo systemctl enable --now wg-quick@wg0
   ```

---

## 第 7 步：验收服务端状态

```bash
ip link show wg0
sudo wg show
```

- `ip link show wg0` 第一行看到 `UP` 与 **`mtu 1280`** 即为网卡正常。
- 本地 FlClash 启动并在 `AI-Exit` 选好落地节点触发请求后，再执行 `sudo wg show`，能看到 `latest handshake`（几秒前）和 `transfer` 双向流量增长，即代表打通。

---

## 后续扩展与关联文档

- **接入第 2 台电脑**：见 [docs/multi-device-wireguard.md](multi-device-wireguard.md)（生成 `pc2.key` / `pc2.pub`，分配 `10.66.66.3/32`）。
- **本机通过代理 SSH 管理云主机**：若直连云主机 SSH 超时，见 [templates/ssh-config.example](../templates/ssh-config.example) 与 [docs/troubleshooting.md](troubleshooting.md#6-wireguard-%E8%B7%A8%E7%BD%91%E8%B6%85%E6%97%B6%E4%B8%8E-dialer-proxy-%E9%93%BE%E5%BC%8F%E4%BB%A3%E7%90%86%E8%A6%81%E7%82%B9)。
