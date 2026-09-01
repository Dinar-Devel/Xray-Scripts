#!/usr/bin/env bash 
set -euo pipefail 

if [[ $EUID -ne 0 ]]; then 
  echo "Запускай через sudo!" 
  exit 1 
fi 

REPO_USER="Dinar-Devel"
REPO_NAME="Xray-Scripts"
REPO_BRANCH="main"

RAW_BASE="https://raw.githubusercontent.com/${REPO_USER}/${REPO_NAME}/${REPO_BRANCH}"
FALLBACK_BASE="https://cdn.jsdelivr.net/gh/${REPO_USER}/${REPO_NAME}@${REPO_BRANCH}"

CURL_OPTS=(--connect-timeout 8 --max-time 30 -fsSL)

fetch_remote(){
    local url="$1" dest="$2"
    curl "${CURL_OPTS[@]}" -o "$dest" "$url"
} 

run_remote_script() {
  local name="$1"
  local dest="${TMP_DIR}/${name}"

  echo ">>> Скачиваю ${name}..."
  if ! fetch_remote "${RAW_BASE}/${name}" "$dest"; then
    echo "!!! Основной источник raw.githubusercontent.com не доступен, пробую jsDelivr, просьба оставить жалобу на работу домена !!!"
    if ! fetch_remote "${FALLBACK_BASE}/${name}" "$dest"; then
        echo "!!! Не удалось скачать $name ни с одного из источников, пожалуйтесь на работу доменов raw.githubusercontent.com и cdn.jsdelivr.net !!!"
        echo "Попробуй вручную: ${FALLBACK_BASE}/${name}"
        exit 1
    fi
  fi

  chmod +x "$dest"
  bash "$dest"
}

echo ">>> Определяю архитектуру..." 
case "$(uname -m)" in 
  x86_64) XRAY_ARCH="64" ;; 
  aarch64) XRAY_ARCH="arm64-v8a" ;; 
  armv7l) XRAY_ARCH="arm32-v7a" ;; 
  *) echo "Неизвестная архитектура $(uname -m), устанавливай вручную." ; 
  exit 1 ;; 
esac 
echo "Архитектура: $XRAY_ARCH" 
 
get_latest_xray_version() { 
  local url 
  url=$(curl -sIL --connect-timeout 8 --max-time 20 -o /dev/null -w '%{url_effective}' https://github.com/XTLS/Xray-core/releases/latest) 
 
  local version="${url##*/}" 
 
  if [[ -z "$version" || "$version" == "latest" ]]; then 
    return 1 
  fi 
 
  echo "$version" 
} 
 
if [[ -z "${XRAY_VERSION:-}" ]]; then 
  echo  ">>> Определяю последнюю версию Xray-core" 
  if XRAY_VERSION=$(get_latest_xray_version); then 
    echo "Последняя версия: $XRAY_VERSION" 
  else 
    echo "Не удалось определить версию автоматически." 
    read -rp "Введите версию вручную (например v26.3.27): " XRAY_VERSION 
    [[ -z "$XRAY_VERSION" ]] && { echo "Версия не указана."; exit 1; } 
  fi 
fi 
 
echo ">>> Скачиваю xray-core ${XRAY_VERSION}..." 
TMP_DIR=$(mktemp -d) 
trap 'rm  -rf "$TMP_DIR"' EXIT 

XRAY_ZIP_URL="https://github.com/XTLS/Xray-core/releases/download/${XRAY_VERSION}/Xray-linux-${XRAY_ARCH}.zip"
XRAY_ZIP_MIRRORS=(
    "https://ghfast.top/github.com/XTLS/Xray-core/releases/download/${XRAY_VERSION}/Xray-linux-${XRAY_ARCH}.zip"
    "https://gh-proxy.com/github.com/XTLS/Xray-core/releases/download/${XRAY_VERSION}/Xray-linux-${XRAY_ARCH}.zip"
    "https://ghproxy.net/github.com/XTLS/Xray-core/releases/download/${XRAY_VERSION}/Xray-linux-${XRAY_ARCH}.zip"
    )
 
DOWNLOAD=0    
if fetch_remote "$XRAY_ZIP_URL" "$TMP_DIR/xray.zip"; then
    echo "Успешно скачано напрямую с github"
    DOWNLOAD=1
else
   echo "!!! raw.githubusercontent.com не доступен, пожалуйтесь на работу домена, использую зеркало в репозитории !!!"
   for mirror in "${XRAY_ZIP_MIRRORS[@]}"; do
       echo ">>> Пробую $mirror"
       if fetch_remote "$mirror" "$TMP_DIR/xray.zip"; then
           echo "Успешно скачано через зеркало"
           DOWNLOAD=1
           break
       fi
   done  
fi

if [[ "$DOWNLOAD" -ne 1 ]]; then
    echo "!!! Не удалось скачать релиз ни с одного из источноков !!!"
    echo "Скачайте вручную: $XRAY_ZIP_URL"
    exit 1
fi

unzip -oq "$TMP_DIR/xray.zip" -d "$TMP_DIR" 
 
install -m 755 "$TMP_DIR/xray" /usr/local/bin/xray 
 
mkdir -p /usr/local/share/xray 
install -m 664 "$TMP_DIR/geoip.dat" /usr/local/share/xray  2>/dev/null || true 
install -m 664 "$TMP_DIR/geosite.dat" /usr/local/share/xray  2>/dev/null || true 
 
echo ">>> Установленна версия: $(/usr/local/bin/xray version | head -1)" 


read -rp "Желаете настроить Xray-core? (Y/n): " INPUT
if [[ -n "$INPUT" && "$INPUT" != "y" && "$INPUT" != "Y" ]]; then
    echo "Отменено"
    exit 0
fi

read -rp "Настроить клиентский(C) или серверный(S) Xray-core? (C/s): " INPUT
if [[ "$INPUT" == "s" ||  "$INPUT" == "S" ]]; then
    run_remote_script "xray_setup_server.sh"
elif [[ -z "$INPUT" || "$INPUT" == "c"  || "$INPUT" == "C" ]]; then
    run_remote_script "xray_setup_client.sh"
else 
    echo "Неизвестный вариант."
    exit 1
fi
