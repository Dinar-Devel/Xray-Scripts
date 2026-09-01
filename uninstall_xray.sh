#!/usr/bin/env bash
set -uo pipefail

echo ">>> Останавливаю и отключаю сервис xray..."
systemctl stop xray 2>/dev/null || true
systemctl disable xray 2>/dev/null || true

echo ">>> Подчищаю маршруты на случай, если ExecStopPost не отработал..."
ip route del default dev xray_tun metric 1 2>/dev/null || true
ip link del xray_tun 2>/dev/null || true

echo ">>> Сбрасываю DNS-настройки, если остались"
resolvectl revert xray_tun 2>/dev/null || true

echo ">>> Удаляю systemd юнит и override..."
rm -f /etc/systemd/system/xray.service
rm -rf /etc/systemd/system/xray.service.d
rm -f /etc/systemd/system/multi-user.target.wants/xray.service
systemctl daemon-reload
systemctl reset-failed xray 2>/dev/null || true

echo ">>> Удаляю бинарник и конфиги через официальный скрипт установки..."
INSTALL_SCRIPT_URL="https://github.com/XTLS/Xray-install/raw/main/install-release.sh"
INSTALL_SCRIPT_MIRRORS_URL=(
    "https://cdn.jsdelivr.net/gh/XTLS/Xray-install@main/install-release.sh"
    "https://ghfast.top/github.com/XTLS/Xray-install/raw/main/install-release.sh"
    "https://gh-proxy.com/github.com/XTLS/Xray-install/raw/main/install-release.sh"
    "https://ghproxy.net/github.com/XTLS/Xray-install/raw/main/install-release.sh"
    )
CURL_OPTS=(--connect-timeout 8 --max-time 30 -fsSL)

TMP_UNINSTALL=$(mktemp)
trap 'rm -f "$TMP_UNINSTALL"' EXIT

DOWNLOAD=0
if curl "${CURL_OPTS[@]}" -o "$TMP_UNINSTALL" "$INSTALL_SCRIPT_URL" 2>/dev/null; then
    bash "$TMP_UNINSTALL" remove --purge 2>/dev/null || true
    DOWNLOAD=1
else 
    echo "!!! github недоступен, использую альтернативы"
    for mirror in "${INSTALL_SCRIPT_MIRRORS_URL[@]}"; do
        echo "Пробую $mirror"
        if curl "${CURL_OPTS[@]}" -o "$TMP_UNINSTALL" "$mirror" 2>/dev/null; then
            echo "Успешно скачанно альтернативным способом"
            bash "$TMP_UNINSTALL" remove --purge 2>/dev/null || true
            DOWNLOAD=1
            break
        fi
    done
fi

if [[ "$DOWNLOAD" -ne 1 ]]; then
    echo "!!! Не удалось скачать скрипт !!!"
fi


echo ">>> Выполняется ручная очистка..."
rm -rf /usr/local/etc/xray
rm -rf /usr/local/share/xray
rm -f /usr/local/bin/xray
rm -rf /var/log/xray
rm -rf /run/xray

echo ""
echo "=== Проверка, что ничего не осталось ==="

LEFTOVER=0

if systemctl list-unit-files 2>/dev/null | grep -q '^xray\.service'; then
  echo "! Юнит xray.service всё ещё виден в systemd."
  LEFTOVER=1
fi

if [[ -e /usr/local/bin/xray ]]; then
  echo "! Бинарник /usr/local/bin/xray всё ещё существует."
  LEFTOVER=1
fi

if [[ -d /usr/local/etc/xray ]]; then
  echo "! Каталог конфигов /usr/local/etc/xray всё ещё существует."
  LEFTOVER=1
fi

if ip link show xray_tun >/dev/null 2>&1; then
  echo "! Интерфейс xray_tun всё ещё существует."
  LEFTOVER=1
fi

if [[ "$LEFTOVER" -eq 0 ]]; then
  echo "Готово: xray, юниты, конфиги и маршруты полностью удалены."
else
  echo "Готово, но остались следы выше — проверь вручную."
fi
