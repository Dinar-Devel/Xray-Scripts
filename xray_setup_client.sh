#!/usr/bin/env bash
set -euo pipefail

if [[ ! -x /usr/local/bin/xray ]]; then
  echo "Xray не найден по пути /usr/local/bin/xray. Установи его перед запуском."
  exit 1
fi

if [[ $EUID -ne 0 ]]; then
  echo "Запускай через sudo"
  exit 1
fi

LOGLEVEL="warning"
SNIFFING_ENABLED="true"
ROUTE_ONLY="true"
MTU="1500"
DNS="1.1.1.1,8.8.8.8"
SERVER_PORT="443"
FLOW="xtls-rprx-vision"
FINGERPRINT="firefox"
MEMORY_MAX="700M"
MEMORY_HIGH="500M"


serverData(){
  echo ">>> Введите данные для подключения к серверу:"
  read -rp "IP сервера: " SERVER_IP
  read -rp "Порт [443]: " INPUT
  SERVER_PORT=${INPUT:-$SERVER_PORT}
  read -rp "UUID: " UUID
  read -rp "Public Key: " PUBLIC_KEY
  read -rp "Short ID: " SHORT_ID
  read -rp "Server Name (SNI): " SERVER_NAME

  echo ""
  echo ">>> Проверка данных:"
  echo "  IP:         $SERVER_IP"
  echo "  Порт:       $SERVER_PORT"
  echo "  UUID:       $UUID"
  echo "  PublicKey:  $PUBLIC_KEY"
  echo "  ShortID:    $SHORT_ID"
  echo "  ServerName: $SERVER_NAME"
}

while true; do
  serverData
  read -rp "Всё верно? (Y/n): " INPUT
  if [[ -n "$INPUT" && "$INPUT" != "y" && "$INPUT" != "Y"  ]]; then
    read -rp "Ввести данные повторно? (Y/n):" INPUT
    if [[ -n "$INPUT" && "$INPUT" != "Y" && "$INPUT" != "y" ]]; then
      echo ">>> Завершаю выполнение скрипта"
      exit 0
    else
      continue 
    fi  
  else
    break
  fi
done

read -rp "Желаете дополнительно скорректировать настройки? (Y/n): " INPUT 
if [[  "$INPUT" == ""  || "$INPUT" == "y" || "$INPUT" == "Y" ]]; then
  echo ">>> Введите желаемые данные:"

  read -rp "Loglevel[$LOGLEVEL]: " INPUT
  LOGLEVEL=${INPUT:-$LOGLEVEL}

  read -rp "Sniffing Enabled? (Y/n): " INPUT
  if [[ -n "$INPUT" && "$INPUT" != "Y" && "$INPUT" != "y" ]]; then
      SNIFFING_ENABLED="false"
  fi
  read -rp "Route Only Enabled? (Y/n): " INPUT
  if [[ -n "$INPUT" && "$INPUT" != "Y" && "$INPUT" != "y" ]]; then
      ROUTE_ONLY="false"
  fi
  read -rp "MTU[$MTU]: " INPUT
  MTU=${INPUT:-$MTU}

  read -rp "Flow[$FLOW]: " INPUT
  FLOW=${INPUT:-$FLOW}

  read -rp "Fingerprint[$FINGERPRINT]: " INPUT
  FINGERPRINT=${INPUT:-$FINGERPRINT}

  read -rp "DNS[1.1.1.1,8.8.8.8]: " INPUT
  DNS=${INPUT:-$DNS}

  read -rp "MemoryMax[700M]: " INPUT
  MEMORY_MAX=${INPUT:-$MEMORY_MAX}

  read -rp "MemoryHigh[500M]: " INPUT
  MEMORY_HIGH=${INPUT:-$MEMORY_HIGH}
fi

DNS_JSON=$(echo "$DNS" | awk -F',' '{
  for(i=1;i<=NF;i++){
    gsub(/^[ \t]+|[ \t]+$/, "", $i);
    printf "%s\"%s\"", (i>1?", ":""), $i
  }
}')

DNS_SPACE=$(echo "$DNS" | awk -F',' '{
  for(i=1;i<=NF;i++){
    gsub(/^[ \t]+|[ \t]+$/, "", $i);
    printf "%s%s", (i>1?" ":""), $i
  }
}')

echo ">>> Продолжаю выполнения скрипта"

echo ">>> Останавливаю сервис..."
systemctl stop xray 2>/dev/null || true

echo ">>> Определяю физический интерфейс и шлюз..."
PHYS_IFACE=$(ip route show default | awk '/default/ {print $5; exit}')
GATEWAY=$(ip route show default | awk '/default/ {print $3; exit}')

if [[ -z "$PHYS_IFACE" || -z "$GATEWAY" ]]; then
  echo "Не удалось определить интерфейс/шлюз. Проверь 'ip route show default' вручную."
  exit 1
fi
echo "Интерфейс: $PHYS_IFACE   Шлюз: $GATEWAY"

echo ">>> Делаю бэкап старого конфига и юнита"
backup_file(){
  local file="$1"
  if [[ -f "$file" ]]; then
    cp -f "$file" "${file}.bak"
    echo "Бэкап создан: ${file}.bak"
  fi
}
backup_file /usr/local/etc/xray/config.json
backup_file /etc/systemd/system/xray.service

echo ">>> Пишу новый конфиг..."
mkdir -p /usr/local/etc/xray
cat > /usr/local/etc/xray/config.json <<EOF
{
  "log": { "loglevel": "$LOGLEVEL" },
  "inbounds": [
    {
      "tag": "tun",
      "protocol": "tun",
      "sniffing": {
        "enabled": $SNIFFING_ENABLED,
        "destOverride": ["http", "tls"],
        "routeOnly": $ROUTE_ONLY
      },
      "settings": {
        "name": "xray_tun",
        "mtu": $MTU,
        "gateway": ["172.18.0.1/30"],
        "dns": [$DNS_JSON]
      }
    }
  ],
  "outbounds": [
    {
      "tag": "proxy",
      "protocol": "vless",
      "settings": {
        "vnext": [
          {
            "address": "$SERVER_IP",
            "port": $SERVER_PORT,
            "users": [
              {
                "id": "$UUID",
                "encryption": "none",
                "flow": "$FLOW"
              }
            ]
          }
        ]
      },
      "streamSettings": {
        "network": "raw",
        "security": "reality",
        "realitySettings": {
          "serverName": "$SERVER_NAME",
          "fingerprint": "$FINGERPRINT",
          "publicKey": "$PUBLIC_KEY",
          "shortId": "$SHORT_ID",
          "spiderX": "/"
        },
        "sockopt": {
          "mark": 255,
          "tcpKeepAliveInterval": 15,
          "tcpKeepAliveIdle": 30
        }
      }
    },
    { "tag": "direct", "protocol": "freedom" },
    { "tag": "block", "protocol": "blackhole" }
  ],
  "routing": {
    "domainStrategy": "AsIs",
    "rules": [
      { "type": "field", "inboundTag": ["tun"], "ip": ["geoip:private"], "outboundTag": "direct" },
      { "type": "field", "port": "53", "inboundTag": ["tun"], "outboundTag": "proxy" },
      { "type": "field", "network": "udp", "port": "443", "outboundTag": "block" },
      { "type": "field", "port": "0-65535", "outboundTag": "proxy" }
    ]
  }
}


EOF

HAS_RESOLVED=false
if command -v resolvectl >/dev/null 2>&1 && systemctl is-active --quiet systemd-resolved 2>/dev/null; then
  HAS_RESOLVED=true
fi

RESOLVE_POSTS=""
if $HAS_RESOLVED; then
  RESOLVE_POSTS=$(cat <<EOP
ExecStartPost=/usr/bin/resolvectl dns xray_tun $DNS_SPACE
ExecStartPost=/usr/bin/resolvectl domain xray_tun "~."
ExecStartPost=/usr/bin/resolvectl default-route xray_tun yes
EOP
)
else
  echo "!!! systemd-resolved не найден — DNS через xray_tun настроен не будет."
  echo "!!! Установи resolvectl (systemd-resolved) или настрой DNS вручную (/etc/resolv.conf)."
fi

echo ">>> Пишу новый systemd юнит..."
cat > /etc/systemd/system/xray.service <<EOF
[Unit]
Description=Xray Service
Documentation=https://github.com/xtls
After=network-online.target nss-lookup.target
Wants=network-online.target

[Service]
Type=simple
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true
ReadWritePaths=/usr/local/etc/xray

ExecStartPre=/bin/bash -c 'mkdir -p /run/xray; sysctl -n net.ipv6.conf.all.disable_ipv6 > /run/xray/ipv6_all.bak 2>/dev/null || echo 0 > /run/xray/ipv6_all.bak; sysctl -n net.ipv6.conf.default.disable_ipv6 > /run/xray/ipv6_default.bak 2>/dev/null || echo 0 > /run/xray/ipv6_default.bak'
ExecStartPre=/usr/local/bin/xray run -test -config /usr/local/etc/xray/config.json
ExecStart=/usr/local/bin/xray run -config /usr/local/etc/xray/config.json
ExecStartPost=/bin/bash -c 'sysctl -w net.ipv6.conf.all.disable_ipv6=1 net.ipv6.conf.default.disable_ipv6=1 >/dev/null'
ExecStartPost=/bin/bash -c 'for i in \$(seq 1 30); do ip link show xray_tun >/dev/null 2>&1 && break; sleep 0.2; done'
ExecStartPost=/usr/bin/ip addr add 172.18.0.1/30 dev xray_tun
$RESOLVE_POSTS
ExecStartPost=/usr/bin/ip route replace default via $GATEWAY dev $PHYS_IFACE table 100
ExecStartPost=/usr/bin/ip rule add fwmark 255 table 100 priority 100
ExecStartPost=/usr/bin/ip route replace default dev xray_tun metric 1

ExecStopPost=-/bin/bash -c 'sysctl -w net.ipv6.conf.all.disable_ipv6=$(cat /run/xray/ipv6_all.bak 2>/dev/null || echo 0) net.ipv6.conf.default.disable_ipv6=$(cat /run/xray/ipv6_default.bak 2>/dev/null || echo 0) >/dev/null'
ExecStopPost=-/usr/bin/ip rule del fwmark 255 table 100 priority 100
ExecStopPost=-/usr/bin/ip route del default dev xray_tun metric 1
ExecStopPost=-/usr/bin/ip route del default table 100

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

echo "== Определяю активный сетевой менеджер =="

USE_NM=false
USE_NETWORKD=false

if systemctl is-active --quiet NetworkManager 2>/dev/null; then
  USE_NM=true
fi

if systemctl is-active --quiet systemd-networkd 2>/dev/null; then
  USE_NETWORKD=true
fi

if $USE_NM; then
  echo "Найден NetworkManager -> ставлю dispatcher-скрипт"

  DISPATCHER_DIR="/etc/NetworkManager/dispatcher.d"
  mkdir -p "$DISPATCHER_DIR"
  SCRIPT_PATH="$DISPATCHER_DIR/90-xray-route.sh"

  cat > "$SCRIPT_PATH" <<'EOF'
#!/bin/bash
IFACE="$1"
ACTION="$2"

[ "$IFACE" = "xray_tun" ] && exit 0

case "$ACTION" in
  up|dhcp4-change|dhcp6-change)
    GW=$(ip route show default | awk '!/xray_tun/{print $3; exit}')
    DEV=$(ip route show default | awk '!/xray_tun/{print $5; exit}')
    if [ -n "$GW" ] && [ -n "$DEV" ]; then
      ip route replace default via "$GW" dev "$DEV" table 100
      logger -t xray-route "table 100 updated: via $GW dev $DEV (trigger: $IFACE $ACTION)"
    fi
    ;;
esac
EOF

  chmod +x "$SCRIPT_PATH"
  echo "Создан: $SCRIPT_PATH"

elif $USE_NETWORKD; then
  echo "Найден systemd-networkd -> ставлю таймер-фолбэк"

  SERVICE_PATH="/etc/systemd/system/xray-route-fix.service"
  TIMER_PATH="/etc/systemd/system/xray-route-fix.timer"

  cat > "$SERVICE_PATH" <<'EOF'
[Unit]
Description=Refresh xray fwmark route (table 100)

[Service]
Type=oneshot
ExecStart=/bin/bash -c 'GW=$(ip route show default | awk "!/xray_tun/{print \$3; exit}"); DEV=$(ip route show default | awk "!/xray_tun/{print \$5; exit}"); [ -n "$GW" ] && ip route replace default via "$GW" dev "$DEV" table 100'
EOF

  cat > "$TIMER_PATH" <<'EOF'
[Unit]
Description=Periodically refresh xray fwmark route

[Timer]
OnBootSec=10
OnUnitActiveSec=15

[Install]
WantedBy=timers.target
EOF

  systemctl daemon-reload
  systemctl enable --now xray-route-fix.timer

  echo "Созданы: $SERVICE_PATH, $TIMER_PATH"

else
  echo "Не определил ни NetworkManager, ни systemd-networkd как активные."
  echo "Ставлю универсальный вариант через таймер (работает независимо от менеджера сети)."

  SERVICE_PATH="/etc/systemd/system/xray-route-fix.service"
  TIMER_PATH="/etc/systemd/system/xray-route-fix.timer"

  cat > "$SERVICE_PATH" <<'EOF'
[Unit]
Description=Refresh xray fwmark route (table 100)

[Service]
Type=oneshot
ExecStart=/bin/bash -c 'GW=$(ip route show default | awk "!/xray_tun/{print \$3; exit}"); DEV=$(ip route show default | awk "!/xray_tun/{print \$5; exit}"); [ -n "$GW" ] && ip route replace default via "$GW" dev "$DEV" table 100'
EOF

  cat > "$TIMER_PATH" <<'EOF'
[Unit]
Description=Periodically refresh xray fwmark route

[Timer]
OnBootSec=10
OnUnitActiveSec=15

[Install]
WantedBy=timers.target
EOF

  systemctl daemon-reload
  systemctl enable --now xray-route-fix.timer

  echo "Созданы: $SERVICE_PATH, $TIMER_PATH"
fi

echo ">>> Запускаю..."
systemctl daemon-reload
systemctl enable --now xray

sleep 2

if ! systemctl is-active --quiet xray; then
  echo "Сервис xray не запустился. Смотри: journalctl -u xray -n 50"
  exit 1
fi

echo ""
echo "=== Готово. Проверка: ==="
echo ""

REAL_IP=$(curl -4 -s --max-time 10 https://ifconfig.me || true)
if [[ "$SERVER_IP" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]]; then
  EXPECTED_IP="$SERVER_IP"
else
  EXPECTED_IP=$(getent ahostsv4 "$SERVER_IP" | awk '{print $1; exit}')
fi

 if [[ "$REAL_IP" == "$SERVER_IP" ]]; then
   echo "Успешно: зашифрованный тунель активен."
   echo "Твой IP сейчас: $REAL_IP."
 else
   echo "Неудачно: по какой-то причине тунель взял выходной и решил не работать( Сообщите в issue о проблеме!"
   exit 1
 fi
