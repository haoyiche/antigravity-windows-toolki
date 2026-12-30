#!/usr/bin/env bash
set -euo pipefail

ENV_FILE="/usr/local/etc/xray/vless-reality.env"
CONFIG_DIR="/usr/local/etc/xray"
CONFIG_FILE="${CONFIG_DIR}/config.json"

if [[ ${EUID} -ne 0 ]]; then
  echo "[ERR] Please run as root (e.g. sudo bash vps-setup-vless-reality.sh)" >&2
  exit 1
fi

install_missing_deps() {
  local missing=()
  command -v curl >/dev/null 2>&1 || missing+=(curl)
  command -v unzip >/dev/null 2>&1 || missing+=(unzip)
  command -v openssl >/dev/null 2>&1 || missing+=(openssl)
  command -v ss >/dev/null 2>&1 || missing+=(iproute2)

  if [[ ${#missing[@]} -eq 0 ]]; then
    return 0
  fi

  echo "[INFO] Installing missing packages: ${missing[*]}"
  if command -v apt-get >/dev/null 2>&1; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -y
    apt-get install -y "${missing[@]}"
  elif command -v dnf >/dev/null 2>&1; then
    local pkgs=()
    for p in "${missing[@]}"; do
      if [[ "$p" == "iproute2" ]]; then pkgs+=(iproute); else pkgs+=("$p"); fi
    done
    dnf install -y "${pkgs[@]}"
  elif command -v yum >/dev/null 2>&1; then
    local pkgs=()
    for p in "${missing[@]}"; do
      if [[ "$p" == "iproute2" ]]; then pkgs+=(iproute); else pkgs+=("$p"); fi
    done
    yum install -y "${pkgs[@]}"
  else
    echo "[ERR] Missing commands (${missing[*]}), and no apt-get/dnf/yum found." >&2
    exit 1
  fi
}

pick_free_port() {
  local cand
  for cand in 443 8443 2053; do
    if ! ss -tlnH "sport = :${cand}" 2>/dev/null | grep -q .; then
      echo "$cand"
      return 0
    fi
  done
  echo "[ERR] Ports 443 / 8443 / 2053 are all busy; set VLESS_PORT=<port> manually." >&2
  return 1
}

pick_reality_sni() {
  local cand out
  for cand in www.icloud.com addons.mozilla.org www.apple.com www.microsoft.com; do
    out="$(timeout 6 openssl s_client -servername "$cand" -connect "${cand}:443" -alpn h2 </dev/null 2>/dev/null || true)"
    if grep -q "TLSv1.3" <<<"$out" && grep -qi "ALPN protocol: h2" <<<"$out"; then
      echo "$cand"
      return 0
    fi
  done
  echo "www.icloud.com"
}

install_missing_deps

# 1. Install or reuse Xray-core
if [[ ! -x /usr/local/bin/xray ]]; then
  echo "[INFO] /usr/local/bin/xray not found, installing official Xray-core..."
  bash -c "$(curl -fsSL https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install
fi
echo "[OK] $(/usr/local/bin/xray version | head -n 1)"

mkdir -p "$CONFIG_DIR"

# 2. Idempotently load or generate parameters
if [[ -f "$ENV_FILE" ]]; then
  echo "[OK] Found existing env file ${ENV_FILE}, reusing keys and port"
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  for var in VLESS_PORT VLESS_UUID REALITY_PRIVATE_KEY REALITY_PUBLIC_KEY REALITY_SHORT_ID REALITY_SNI; do
    if [[ -z "${!var:-}" ]]; then
      echo "[ERR] Env file ${ENV_FILE} is missing variable ${var}." >&2
      exit 1
    fi
  done
else
  if [[ -n "${VLESS_PORT:-}" ]]; then
    echo "[INFO] Using specified VLESS_PORT=${VLESS_PORT}"
  else
    VLESS_PORT="$(pick_free_port)"
    echo "[OK] Selected free port: ${VLESS_PORT}"
  fi

  VLESS_UUID="$(/usr/local/bin/xray uuid)"

  X25519_OUT="$(/usr/local/bin/xray x25519)"
  # Supports both Xray v26.12+ ("Password (PublicKey):") and legacy ("Public key:") formats
  REALITY_PRIVATE_KEY="$(awk '/^[Pp]rivate[[:space:]]*[Kk]ey[^:]*:/ { sub(/^[^:]*:[[:space:]]*/, ""); gsub(/[[:space:]]/, ""); print; exit }' <<<"$X25519_OUT")"
  REALITY_PUBLIC_KEY="$(awk '/^([Pp]ublic[[:space:]]*[Kk]ey|[Pp]assword)[^:]*:/ { sub(/^[^:]*:[[:space:]]*/, ""); gsub(/[[:space:]]/, ""); print; exit }' <<<"$X25519_OUT")"

  if [[ -z "$REALITY_PRIVATE_KEY" || -z "$REALITY_PUBLIC_KEY" ]]; then
    LABELS="$(awk -F: '/:/ { print $1 }' <<<"$X25519_OUT" | tr '\n' ' ')"
    echo "[ERR] Failed to parse xray x25519 output (labels found: ${LABELS})" >&2
    exit 1
  fi

  REALITY_SHORT_ID="$(openssl rand -hex 8)"
  REALITY_SNI="$(pick_reality_sni)"
  echo "[OK] Selected Reality SNI: ${REALITY_SNI}"

  (
    umask 077
    cat > "$ENV_FILE" <<EOF
VLESS_PORT=${VLESS_PORT}
VLESS_UUID=${VLESS_UUID}
REALITY_PRIVATE_KEY=${REALITY_PRIVATE_KEY}
REALITY_PUBLIC_KEY=${REALITY_PUBLIC_KEY}
REALITY_SHORT_ID=${REALITY_SHORT_ID}
REALITY_SNI=${REALITY_SNI}
EOF
  )
  chown root:root "$ENV_FILE"
  chmod 600 "$ENV_FILE"
  echo "[OK] Saved parameters to ${ENV_FILE} (600 root:root)"
fi

# 3. Write Xray config (backup existing config.json; do not touch WireGuard or sshd)
if [[ -f "$CONFIG_FILE" ]]; then
  BACKUP="${CONFIG_FILE}.bak.$(date +%Y%m%d%H%M%S)"
  cp "$CONFIG_FILE" "$BACKUP"
  echo "[OK] Backed up previous config to: ${BACKUP}"
fi

cat > "$CONFIG_FILE" <<EOF
{
  "log": {
    "loglevel": "warning"
  },
  "inbounds": [
    {
      "tag": "vless-reality-in",
      "listen": "0.0.0.0",
      "port": ${VLESS_PORT},
      "protocol": "vless",
      "settings": {
        "clients": [
          {
            "id": "${VLESS_UUID}",
            "flow": "xtls-rprx-vision"
          }
        ],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "show": false,
          "minClientVer": "1.8.2",
          "dest": "${REALITY_SNI}:443",
          "xver": 0,
          "serverNames": [
            "${REALITY_SNI}"
          ],
          "privateKey": "${REALITY_PRIVATE_KEY}",
          "shortIds": [
            "${REALITY_SHORT_ID}"
          ]
        }
      },
      "sniffing": {
        "enabled": true,
        "destOverride": [
          "http",
          "tls",
          "quic"
        ],
        "routeOnly": true
      }
    }
  ],
  "outbounds": [
    {
      "tag": "direct",
      "protocol": "freedom"
    },
    {
      "tag": "block",
      "protocol": "blackhole"
    }
  ],
  "routing": {
    "domainStrategy": "AsIs",
    "rules": [
      {
        "type": "field",
        "ip": [
          "127.0.0.0/8",
          "10.0.0.0/8",
          "172.16.0.0/12",
          "192.168.0.0/16",
          "169.254.0.0/16",
          "::1/128",
          "fc00::/7"
        ],
        "outboundTag": "block"
      }
    ]
  }
}
EOF

# Ensure xray.service user (e.g. xray or nobody) can read config.json
XRAY_USER="$(systemctl show -p User --value xray 2>/dev/null || true)"
if [[ -z "$XRAY_USER" ]]; then
  XRAY_USER="nobody"
fi
if id "$XRAY_USER" >/dev/null 2>&1; then
  chown "${XRAY_USER}:root" "$CONFIG_FILE"
  chmod 600 "$CONFIG_FILE"
  echo "[OK] Set ${CONFIG_FILE} permissions to 600 (${XRAY_USER}:root)"
else
  chmod 644 "$CONFIG_FILE"
  echo "[OK] User ${XRAY_USER} not found; set ${CONFIG_FILE} permissions to 644"
fi

# 4. Validate config
echo "[INFO] Testing Xray configuration..."
/usr/local/bin/xray run -test -config "$CONFIG_FILE"

# 5. Non-destructively open firewall TCP port
if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -qi "Status: active"; then
  ufw allow "${VLESS_PORT}/tcp"
  echo "[OK] ufw allowed ${VLESS_PORT}/tcp"
fi

if command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
  firewall-cmd --permanent --add-port="${VLESS_PORT}/tcp"
  firewall-cmd --reload
  echo "[OK] firewalld allowed ${VLESS_PORT}/tcp"
fi

if command -v iptables >/dev/null 2>&1; then
  IPT_INPUT="$(iptables -S INPUT 2>/dev/null || true)"
  if grep -Eq '^-P INPUT (DROP|REJECT)$|-j REJECT' <<<"$IPT_INPUT"; then
    if ! grep -Eq -- "--dport ${VLESS_PORT}\b.*-j ACCEPT" <<<"$IPT_INPUT"; then
      iptables -I INPUT 1 -p tcp --dport "${VLESS_PORT}" -j ACCEPT
      echo "[OK] iptables inserted ACCEPT rule for ${VLESS_PORT}/tcp"
    else
      echo "[OK] iptables already allows ${VLESS_PORT}/tcp"
    fi
  fi
fi

# 6. Enable, restart, and verify xray service
systemctl daemon-reload
systemctl enable xray
systemctl restart xray
sleep 1

if ! systemctl is-active --quiet xray; then
  echo "[ERR] xray service is not active; recent journal logs:" >&2
  journalctl -u xray -n 30 --no-pager >&2 || true
  exit 1
fi

if ! ss -tlnp 2>/dev/null | grep -E ":${VLESS_PORT}\b" | grep -q xray; then
  echo "[ERR] xray is not listening on TCP port ${VLESS_PORT}; recent journal logs:" >&2
  journalctl -u xray -n 30 --no-pager >&2 || true
  exit 1
fi

SERVER_IP="${VLESS_SERVER:-$(curl -4fsSL --max-time 6 https://api.ipify.org 2>/dev/null || echo "<YOUR_LANDING_IP>")}"
CC_ALGO="$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null || echo unknown)"
WG_STATUS="inactive/absent"
if command -v wg >/dev/null 2>&1 && wg show wg0 >/dev/null 2>&1; then
  WG_STATUS="active (untouched)"
fi

echo "[OK] xray is running and listening on TCP ${VLESS_PORT}"
echo "[INFO] TCP congestion control: ${CC_ALGO} | WireGuard wg0: ${WG_STATUS}"
echo ""
echo "=== CLIENT PARAMETERS (PUT INTO MIHOMO / FLCLASH YAML) ==="
echo "VLESS_SERVER=${SERVER_IP}"
echo "VLESS_PORT=${VLESS_PORT}"
echo "VLESS_UUID=${VLESS_UUID}"
echo "REALITY_PUBLIC_KEY=${REALITY_PUBLIC_KEY}"
echo "REALITY_SHORT_ID=${REALITY_SHORT_ID}"
echo "REALITY_SNI=${REALITY_SNI}"
