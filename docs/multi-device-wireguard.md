# 多台电脑共用同一个 WireGuard 落地端点的注意事项

> **提示**：如果你改用本仓库推荐的 **`VLESS + Reality`（纯 TCP 落地）**（见 [docs/vps-vless-reality-setup.md](vps-vless-reality-setup.md)），多台电脑同时在线可以**直接共用同一组 `UUID` + `public-key` + `short-id`，零冲突且无需额外开 Peer**。以下注意事项仅适用于 **WireGuard 备份链路**。

如果你同时拥有两台电脑（例如家用台式机 + 笔记本/办公机）并连接到同一个自建 WireGuard 服务端，务必注意以下两个常见暗坑：

## 1. 每台设备必须使用独立的密钥对与内网 IP

WireGuard 通过客户端公钥识别设备并路由回程数据包。如果两台电脑共用同一套 `private-key` 和内网 IP（例如 `10.66.66.2`）：
- 两台设备不同时在线时可以勉强复用；
- 一旦**同时在线**，服务端会不断把该公钥的 `endpoint` 在两台电脑之间来回切换，导致双方频繁互相踢下线。

**正确做法**：为第二台电脑在服务端单独生成密钥对，并追加一个独立的 `[Peer]`：

```bash
wg genkey | tee pc2.key | wg pubkey > pc2.pub
```

```ini
# /etc/wireguard/wg0.conf 新增第二个 Peer
[Peer]
PublicKey = <pc2.pub 内容>
AllowedIPs = 10.66.66.3/32
```

第二台电脑的客户端配置中对应填写 `ip: 10.66.66.3` 与 `pc2.key` 的私钥。

---

## 2. 检查服务端 `PostUp` / `PostDown` 的 NAT 与转发网段

很多一键脚本生成的 `wg0.conf` 会把 `PostUp` / `PostDown` 里的源地址**写死成单个客户端 IP `10.66.66.2`**，例如：

```ini
PostUp = iptables -t nat -A POSTROUTING -s 10.66.66.2 -o eth0 -j MASQUERADE; iptables -A FORWARD -s 10.66.66.2 -j ACCEPT; ...
```

这种情况下，即使你在末尾加了 `10.66.66.3/32` 的 `[Peer]` 且双方握手成功，第二台电脑依然无法转发上网。

**修复方法**：将服务端 `[Interface]` 中的 `PostUp` / `PostDown` 的单 IP `10.66.66.2` 统一改为整个子网 **`10.66.66.0/24`**，并确认 `[Interface]` 下存在 `MTU = 1280`，然后重启生效：

```bash
sudo systemctl restart wg-quick@wg0
sudo wg show
```
