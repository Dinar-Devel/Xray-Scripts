#!/usr/bin/env bash
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
   echo "Запускай через sudo"
   exit 1
fi

LOGLEVEL="warning"
MTU="1280"
DNS="1.1.1.1,8.8.8.8"
SERVER_PORT="443"
FLOW="xtls-rprx-vision"
MEMORY_MAX="700M"
MEMORY_HIGH="500M"
FINGERPRINT="firefox"
WARP_PEER_PUBLIC_KEY="bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo="
WARP_ENDPOINT="162.159.192.1:2408"
WARP_ADDR_V4="172.16.0.2/32"
WARP_ADDR_V6="2606:4700:110:8c28:d589:648e:68f:54f9/128"
WARP_DOMAINS_DEFAULT="domain:google.com,domain:googleapis.com,domain:aistudio.google.com,domain:generativelanguage.googleapis.com,domain:notebooklm.google,domain:notebooklm.google.com,domain:labs.google,domain:labs.google.com"


build_dns_servers() {
    local dns_csv="$1"
    local arr=()
    IFS=',' read -ra ips <<< "$dns_csv"
    for ip in "${ips[@]}"; do
        ip=$(echo "$ip" | xargs)
        [[ -n "$ip" ]] && arr+=("\"https://$ip/dns-query\"")
    done
    local IFS=,
    echo "[${arr[*]}]"
}

build_domains_json() {
    local csv="$1"
    local arr=()
    IFS=',' read -ra items <<< "$csv"
    for d in "${items[@]}"; do
        d=$(echo "$d" | xargs)
        [[ -n "$d" ]] && arr+=("        \"$d\"")
    done
    local result=""
    local i
    for i in "${!arr[@]}"; do
        if [[ $i -gt 0 ]]; then
            result+=$',\n'
        fi
        result+="${arr[$i]}"
    done
    printf '%s' "$result"
}

register_warp() {
    echo ">>> Регистрирую новую WARP-identity через Cloudflare API..."

    if ! command -v python3 &>/dev/null; then
        echo "!!! Нужен python3 для разбора ответа API. Установи: apt install -y python3"
        return 1
    fi

    local keys reg_priv reg_pub
    keys=$(xray x25519)
    reg_priv=$(echo "$keys" | awk '/[Pp]rivate.*[Kk]ey/ {print $NF}')
    reg_pub=$(echo "$keys" | awk '/[Pp]ublic.*[Kk]ey/ {print $NF}')

    if [[ -z "$reg_priv" || -z "$reg_pub" ]]; then
        echo "!!! Не удалось сгенерировать ключевую пару."
        return 1
    fi

    local tos resp
    tos=$(date -u +"%Y-%m-%dT%H:%M:%S.000Z")

    resp=$(curl -s --max-time 10 -X POST "https://api.cloudflareclient.com/v0a2158/reg" \
        -H "Content-Type: application/json" \
        -H "User-Agent: okhttp/3.12.1" \
        -H "CF-Client-Version: a-6.30-2223" \
        -d "{\"key\":\"$reg_pub\",\"install_id\":\"\",\"fcm_token\":\"\",\"tos\":\"$tos\",\"type\":\"Android\",\"locale\":\"en_US\"}") || true

    if [[ -z "$resp" ]]; then
        echo "!!! Пустой ответ от api.cloudflareclient.com — проверь сеть/DNS на сервере."
        return 1
    fi

    local parsed
    parsed=$(echo "$resp" | python3 - <<'EOPY'
import json, sys
try:
    d = json.load(sys.stdin)["result"]
    addr = d["config"]["interface"]["addresses"]
    peer = d["config"]["peers"][0]
    host = peer["endpoint"]["host"]
    if ":" not in host:
        host = f"{host}:2408"
    print(addr["v4"])
    print(addr["v6"])
    print(peer["public_key"])
    print(host)
    print(d["id"])
    print(d["token"])
except Exception:
    sys.exit(1)
EOPY
)
    if [[ $? -ne 0 || -z "$parsed" ]]; then
        echo "!!! Не удалось разобрать ответ регистрации. Сырой ответ API:"
        echo "$resp"
        return 1
    fi

    WARP_ADDR_V4="$(echo "$parsed" | sed -n '1p')/32"
    WARP_ADDR_V6="$(echo "$parsed" | sed -n '2p')/128"
    WARP_PEER_PUBLIC_KEY="$(echo "$parsed" | sed -n '3p')"
    WARP_ENDPOINT="$(echo "$parsed" | sed -n '4p')"
    WARP_PRIVATE_KEY="$reg_priv"

    local dev_id token
    dev_id="$(echo "$parsed" | sed -n '5p')"
    token="$(echo "$parsed" | sed -n '6p')"

    cat > ~/xray-warp-account.txt <<EOF
device_id=$dev_id
token=$token
private_key=$reg_priv
public_key=$reg_pub
address_v4=$WARP_ADDR_V4
address_v6=$WARP_ADDR_V6
peer_public_key=$WARP_PEER_PUBLIC_KEY
endpoint=$WARP_ENDPOINT
EOF
    chmod 600 ~/xray-warp-account.txt

    echo ">>> WARP-identity зарегистрирована. Данные сохранены в ~/xray-warp-account.txt"
    return 0
}

get_public_ip() {
    for service in "ifconfig.me" "icanhazip.com" "api.ipify.org" "ipinfo.io/ip"; do
        ip=$(curl -s -4 --max-time 5 "https://$service") || true
        if [[ -n "$ip" ]]; then
            echo "$ip"
            return
        fi
    done
    echo ""
}

SERVER_IP=$(get_public_ip)

UUID=$(xray uuid)

KEYS=$(xray x25519)
PRIVATE_KEY=$(echo "$KEYS" | awk '/[Pp]rivate.*[Kk]ey/ {print $NF}')
PUBLIC_KEY=$(echo "$KEYS" | awk '/[Pp]ublic.*[Kk]ey/ {print $NF}')

if [[ -z "$PRIVATE_KEY" || -z "$PUBLIC_KEY" ]]; then
    echo "!!! Не удалось распарсить ключи из вывода 'xray x25519':"
    echo "$KEYS"
    echo "!!! Проверь формат вывода вручную и поправь парсинг в скрипте."
    exit 1
fi

SHORT_ID=$(openssl rand -hex 8)

echo ">>> Данные для подключения к серверу:"
read -rp "Введите Server Port[$SERVER_PORT]: " INPUT
SERVER_PORT=${INPUT:-$SERVER_PORT}
read -rp "Введите Server Name(SNI): " SERVER_NAME

echo ">>>Все данные записанны в ~/xray-creds.txt"
cat > ~/xray-creds.txt <<EOF
IP=$SERVER_IP
SERVER_PORT=$SERVER_PORT
UUID=$UUID
PRIVATE_KEY=$PRIVATE_KEY
PUBLIC_KEY=$PUBLIC_KEY
SHORT_ID=$SHORT_ID
SERVER_NAME=$SERVER_NAME
EOF

read -rp "Подключить WARP outbound (для обхода гео-блоков Google/TikTok/Cloudflare)? (Y/n): " INPUT
if [[ -z "$INPUT" || "$INPUT" == "y" || "$INPUT" == "Y" ]]; then
    USE_WARP=true
else
    USE_WARP=false
fi

OUTBOUNDS_EXTRA=""
ROUTING_WARP_RULES=""

if [[ "$USE_WARP" == "true" ]]; then
    echo ""
    echo "Домены по умолчанию, которые пойдут через WARP:"
    echo "  $WARP_DOMAINS_DEFAULT"
    read -rp "Оставить как есть? Если нет — введи свой список через запятую (Y/n): " INPUT
    if [[ -z "$INPUT" || "$INPUT" == "y" || "$INPUT" == "Y" ]]; then
        WARP_DOMAINS="$WARP_DOMAINS_DEFAULT"
    else
        read -rp "Список доменов (domain:x.com,domain:y.com): " WARP_DOMAINS
    fi
    WARP_DOMAINS_JSON=$(build_domains_json "$WARP_DOMAINS")

    read -rp "У тебя уже есть готовые ключи/данные WARP (свой private key + адреса)? (y/N): " INPUT
    if [[ "$INPUT" == "y" || "$INPUT" == "Y" ]]; then
        read -rp "WARP private key: " WARP_PRIVATE_KEY
        read -rp "WARP address v4 [$WARP_ADDR_V4]: " INPUT
        WARP_ADDR_V4=${INPUT:-$WARP_ADDR_V4}
        read -rp "WARP address v6 [$WARP_ADDR_V6]: " INPUT
        WARP_ADDR_V6=${INPUT:-$WARP_ADDR_V6}
        read -rp "WARP peer public key [$WARP_PEER_PUBLIC_KEY]: " INPUT
        WARP_PEER_PUBLIC_KEY=${INPUT:-$WARP_PEER_PUBLIC_KEY}
        read -rp "WARP endpoint [$WARP_ENDPOINT]: " INPUT
        WARP_ENDPOINT=${INPUT:-$WARP_ENDPOINT}
    else
        if ! register_warp; then
            echo "!!! Автоматическая регистрация не удалась."
            read -rp "Продолжить установку БЕЗ WARP? (Y/n): " INPUT
            if [[ -z "$INPUT" || "$INPUT" == "y" || "$INPUT" == "Y" ]]; then
                USE_WARP=false
            else
                echo "Отмена установки."
                exit 1
            fi
        fi
    fi
fi

if [[ "$USE_WARP" == "true" ]]; then
OUTBOUNDS_EXTRA=$(cat <<EOW
,
    {
      "tag": "warp",
      "protocol": "wireguard",
      "settings": {
        "secretKey": "$WARP_PRIVATE_KEY",
        "address": [
          "$WARP_ADDR_V4",
          "$WARP_ADDR_V6"
        ],
        "peers": [
          {
            "publicKey": "$WARP_PEER_PUBLIC_KEY",
            "endpoint": "$WARP_ENDPOINT"
          }
        ],
        "mtu": $MTU,
        "noKernelTun": true
      }
    }
EOW
)

ROUTING_WARP_RULES=$(cat <<EOR
      { "type": "field", "port": 53, "outboundTag": "warp" },
      { "type": "field", "domain": ["geosite:tiktok"], "outboundTag": "warp" },
      {
        "type": "field",
        "domain": [
$WARP_DOMAINS_JSON
        ],
        "outboundTag": "warp"
      },
      { "type": "field", "ip": ["geoip:cloudflare"], "outboundTag": "warp" },
EOR
)

fi

read -rp "Желаете дополнительно скорректировать настройки? (Y/n): " INPUT
if [[  "$INPUT" == ""  || "$INPUT" == "y" || "$INPUT" == "Y" ]]; then
  echo ">>> Введите желаемые данные:"

  read -rp "Loglevel[$LOGLEVEL]: " INPUT
  LOGLEVEL=${INPUT:-$LOGLEVEL}

  read -rp "MTU[$MTU]: " INPUT
  MTU=${INPUT:-$MTU}

  read -rp "Flow[$FLOW]: " INPUT
  FLOW=${INPUT:-$FLOW}

  read -rp "DNS[1.1.1.1,8.8.8.8]: " INPUT
  DNS=${INPUT:-$DNS}

  read -rp "MemoryMax[700M]: " INPUT
  MEMORY_MAX=${INPUT:-$MEMORY_MAX}

  read -rp "MemoryHigh[500M]: " INPUT
  MEMORY_HIGH=${INPUT:-$MEMORY_HIGH}

  read -rp "Fingerprint[$FINGERPRINT]: " INPUT
  FINGERPRINT=${INPUT:-$FINGERPRINT}

  read -rp "Имя сервиса[xray-${SERVER_IP}]: " INPUT
  VPN_NAME=${INPUT:-xray-${SERVER_IP}}
fi

DNS_SERVERS_JSON=$(build_dns_servers "$DNS")
REALITY_DEST_PORT="443"

echo ">>> Пишу новый конфиг..."
  mkdir -p /usr/local/etc/xray
 cat > /usr/local/etc/xray/config.json <<EOF
{
  "log": { "loglevel": "$LOGLEVEL" },
  "dns": {
    "servers": $DNS_SERVERS_JSON
  },
  "asset": {
    "location": "/usr/local/share/xray/"
  },
  "inbounds": [
    {
      "port": $SERVER_PORT,
      "protocol": "vless",
      "settings": {
        "clients": [
          {
            "id": "$UUID",
            "flow": "$FLOW"
          }
        ],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "tcp",
        "security": "reality",
        "realitySettings": {
          "show": false,
          "dest": "$SERVER_NAME:$REALITY_DEST_PORT",
          "xver": 0,
          "serverNames": ["$SERVER_NAME"],
          "privateKey": "$PRIVATE_KEY",
          "shortIds": ["$SHORT_ID"]
        }
      }
    }
  ],
  "outbounds": [
    {
      "tag": "direct",
      "protocol": "freedom",
      "settings": {
        "domainStrategy": "UseIPv4"
      }
    }$OUTBOUNDS_EXTRA
  ],
  "routing": {
    "domainStrategy": "IPIfNonMatch",
    "rules": [
$ROUTING_WARP_RULES
      { "type": "field", "network": "tcp,udp", "outboundTag": "direct" }
    ]
  }
}


EOF

if ! id -u xray &>/dev/null; then
    useradd --system --no-create-home --shell /usr/sbin/nologin xray
fi
chown -R xray:xray /usr/local/etc/xray


echo ">>> Пишу новый systemd юнит..."

if [[ "$USE_WARP" == "true" ]]; then
    UNIT_CAPS="CAP_NET_ADMIN CAP_NET_BIND_SERVICE"
else
    UNIT_CAPS="CAP_NET_BIND_SERVICE"
fi

  cat > /etc/systemd/system/xray.service <<EOF
[Unit]
Description=Xray Service
Documentation=https://github.com/xtls
After=network-online.target nss-lookup.target
Wants=network-online.target

[Service]
Type=simple
User=xray
Group=xray

CapabilityBoundingSet=$UNIT_CAPS
AmbientCapabilities=$UNIT_CAPS
NoNewPrivileges=true

ProtectSystem=strict
ProtectHome=true
PrivateTmp=true
ProtectKernelTunables=true
ProtectKernelModules=true
ProtectControlGroups=true
RestrictAddressFamilies=AF_INET AF_INET6 AF_NETLINK
ReadOnlyPaths=/usr/local/etc/xray /usr/local/share/xray

ExecStartPre=/usr/local/bin/xray run -test -config /usr/local/etc/xray/config.json
ExecStart=/usr/local/bin/xray run -config /usr/local/etc/xray/config.json

Restart=on-failure
RestartSec=2
RestartPreventExitStatus=23
StartLimitIntervalSec=60
StartLimitBurst=5

LimitNPROC=10000
LimitNOFILE=1000000
MemoryMax=$MEMORY_MAX
MemoryHigh=$MEMORY_HIGH

RuntimeDirectory=xray
RuntimeDirectoryMode=0755

[Install]
WantedBy=multi-user.target


EOF

systemctl daemon-reload
systemctl enable xray
systemctl restart xray

VLESS_LINK="vless://${UUID}@${SERVER_IP}:${SERVER_PORT}?encryption=none&flow=${FLOW}&security=reality&sni=${SERVER_NAME}&fp=${FINGERPRINT}&pbk=${PUBLIC_KEY}&sid=${SHORT_ID}&type=tcp#${VPN_NAME}"
echo "$VLESS_LINK" >> ~/xray-creds.txt

echo ">>> Готово! Статус сервиса:"
systemctl status xray --no-pager -l || true
echo ""
echo "Vless ссылка: $VLESS_LINK"
echo "Данные для нативного Xray core:"
echo "Server IP:          $SERVER_IP"
echo "Server Port:        $SERVER_PORT"
echo "UUID:               $UUID"
echo "Public Key:         $PUBLIC_KEY"
echo "Short ID:           $SHORT_ID"
echo "Server Name(SNI):   $SERVER_NAME"
