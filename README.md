# Xray Installer

Набор bash-скриптов для быстрой установки и настройки [Xray-core](https://github.com/XTLS/Xray-core) на Linux-сервере (серверная часть, VLESS + Reality) и на клиенте (TUN-интерфейс, весь трафик машины через прокси).

## Возможности

- Автоматическое определение архитектуры и скачивание последнего релиза Xray-core с GitHub.
- Интерактивная настройка **сервера**: VLESS + Reality, генерация UUID/ключей/Short ID, опциональный WARP-outbound для обхода гео-блоков (Google, TikTok, Cloudflare и др.).
- Интерактивная настройка **клиента**: полноценный TUN-интерфейс (`xray_tun`), маршрутизация всего трафика через туннель, автоопределение сетевого менеджера (NetworkManager / systemd-networkd / фолбэк через таймер) для восстановления маршрутов при смене сети.
- systemd-юниты с hardening (`ProtectSystem`, `NoNewPrivileges`, ограничение capabilities и т.д.).
- Полное и чистое удаление всех компонентов одной командой.

## Требования

- Linux с systemd (Debian/Ubuntu и производные проверялись; должно работать и на других systemd-дистрибутивах).
- Права root (запуск через `sudo`).
- Установленные `curl`, `unzip`. Для серверной части с WARP также нужен `python3` и `openssl`.
- Публичный домен/IP для сервера (для клиента — публичный IP или домен сервера).

## Быстрая установка

```bash
sudo bash -c "$(curl -fsSL https://raw.githubusercontent.com/Dinar-Devel/Xray-Scripts/main/install_xray_tun.sh)"
```

Скрипт скачает Xray-core, спросит, нужно ли сразу настроить конфигурацию, и предложит выбрать роль — клиент или сервер. Соответствующий скрипт настройки будет автоматически скачан из этого репозитория и запущен. Начиная с текущей версии `install_xray_tun.sh` и `uninstall-xray.sh` сами переключаются на зеркало, если основной домен недоступен — см. раздел ниже, если всё равно не получилось.

### Если `raw.githubusercontent.com` не отвечает (частая ситуация в РФ)

Домен `raw.githubusercontent.com`, через который скачиваются сами файлы скриптов, у части российских провайдеров периодически недоступен, хотя `github.com` при этом открывается нормально. Скрипты уже пытаются откатиться на зеркало автоматически, но если и первая команда выше зависает надолго — сразу используй эту версию, которая идёт через зеркало напрямую:

```bash
sudo bash -c "$(curl -fsSL https://cdn.jsdelivr.net/gh/Dinar-Devel/Xray-Scripts@main/install_xray_tun.sh)"
```
```bash
sudo bash -c "$(curl -fsSL https://ghfast.top/raw.githubusercontent.com/Dinar-Devel/Xray-Scripts/main/install_xray_tun.sh)"
```

```bash
sudo bash -c "$(curl -fsSL https://gh-proxy.com/raw.githubusercontent.com/Dinar-Devel/Xray-Scripts/main/install_xray_tun.sh)"
```

```bash
sudo bash -c "$(curl -fsSL https://ghproxy.net/raw.githubusercontent.com/Dinar-Devel/Xray-Scripts/main/install_xray_tun.sh)"
```

Проверить вручную, какой источник у тебя доступен:
```bash
curl -v --connect-timeout 8 https://raw.githubusercontent.com
curl -v --connect-timeout 8 https://cdn.jsdelivr.net
curl -v --connect-timeout 8 https://ghfast.top/raw.githubusercontent.com
curl -v --connect-timeout 8 https://gh-proxy.com/raw.githubusercontent.com
curl -v --connect-timeout 8 https://ghproxy.net/raw.githubusercontent.com
```

## Файлы

| Файл | Назначение |
|---|---|
| `install_xray_tun.sh` | Устанавливает бинарник Xray-core, geoip/geosite базы, затем предлагает настроить клиент или сервер |
| `xray_setup_client.sh` | Настраивает клиентскую часть: TUN-интерфейс, маршрутизация, systemd-юнит, DNS через `resolvectl` |
| `xray_setup_server.sh` | Настраивает серверную часть: VLESS + Reality inbound, опционально WARP-outbound, systemd-юнит |
| `uninstall-xray.sh` | Полностью удаляет Xray: сервис, юниты, конфиги, бинарник, интерфейс `xray_tun`, маршруты |

## Ручной запуск отдельных скриптов

Если Xray уже установлен и нужно только перенастроить клиент или сервер:

```bash
# клиент
sudo bash -c "$(curl -fsSL https://raw.githubusercontent.com/Dinar-Devel/Xray-Scripts/main/xray_setup_client.sh)"

# сервер
sudo bash -c "$(curl -fsSL https://raw.githubusercontent.com/Dinar-Devel/Xray-Scripts/main/xray_setup_server.sh)"
```

Если основной домен недоступен, используй зеркала (см. раздел выше):

```bash
# клиент
sudo bash -c "$(curl -fsSL https://cdn.jsdelivr.net/gh/Dinar-Devel/Xray-Scripts@main/xray_setup_client.sh)"

# сервер
sudo bash -c "$(curl -fsSL https://cdn.jsdelivr.net/gh/Dinar-Devel/Xray-Scripts@main/xray_setup_server.sh)"
```

```bash
# клиент
sudo bash -c "$(curl -fsSL https://ghfast.top/raw.githubusercontent.com/Dinar-Devel/Xray-Scripts/main/xray_setup_client.sh)"

# сервер
sudo bash -c "$(curl -fsSL https://ghfast.top/raw.githubusercontent.com/Dinar-Devel/Xray-Scripts/main/xray_setup_server.sh)"
```

```bash
# клиент
sudo bash -c "$(curl -fsSL https://gh-proxy.com/raw.githubusercontent.com/Dinar-Devel/Xray-Scripts/main/xray_setup_client.sh)"

# сервер
sudo bash -c "$(curl -fsSL https://gh-proxy.com/raw.githubusercontent.com/Dinar-Devel/Xray-Scripts/main/xray_setup_server.sh)"
```

```bash
# клиент
sudo bash -c "$(curl -fsSL https://ghproxy.net/raw.githubusercontent.com/Dinar-Devel/Xray-Scripts/main/xray_setup_client.sh)"

# сервер
sudo bash -c "$(curl -fsSL https://ghproxy.net/raw.githubusercontent.com/Dinar-Devel/Xray-Scripts/main/xray_setup_server.sh)"
```

### Что спросит настройка клиента
IP/домен сервера, порт, UUID, Public Key, Short ID, SNI — данные, которые выдаст серверный скрипт по завершении установки. Дополнительно можно скорректировать loglevel, MTU, flow, fingerprint, DNS, лимиты памяти.

### Что спросит настройка сервера
Порт, SNI (Server Name). UUID, ключи Reality и Short ID генерируются автоматически и сохраняются в `~/xray-creds.txt` вместе с готовой `vless://` ссылкой для подключения. Отдельно предлагается подключить WARP-outbound (со своими ключами или автоматической регистрацией новой identity через Cloudflare API).

## Удаление

```bash
sudo bash -c "$(curl -fsSL https://raw.githubusercontent.com/Dinar-Devel/Xray-Scripts/main/uninstall_xray.sh)"
```

Если основной домен недоступен:
```bash
sudo bash -c "$(curl -fsSL https://cdn.jsdelivr.net/gh/Dinar-Devel/Xray-Scripts@main/uninstall_xray.sh)"
```

```bash
sudo bash -c "$(curl -fsSL https://ghfast.top/raw.githubusercontent.com/Dinar-Devel/Xray-Scripts/main/uninstall_xray.sh)"
```

```bash
sudo bash -c "$(curl -fsSL https://gh-proxy.com/raw.githubusercontent.com/Dinar-Devel/Xray-Scripts/main/uninstall_xray.sh)"
```

```bash
sudo bash -c "$(curl -fsSL https://ghproxy.net/raw.githubusercontent.com/Dinar-Devel/Xray-Scripts/main/uninstall_xray.sh)"
```

Останавливает и вычищает сервис, юниты, конфиги, интерфейс `xray_tun`, маршруты; дополнительно прогоняет официальный uninstall-скрипт Xray-core.

## Как отвечать на вопросы скриптов

Скрипты интерактивные — что не введёшь, спросят. Пара условностей:

- **`(Y/n)` / `(y/N)`** — заглавная буква показывает вариант по умолчанию. Просто нажми **Enter**, чтобы его выбрать, не обязательно печатать `y` или `n` явно.
- **`Порт [443]`** — значение в квадратных скобках подставится автоматически, если нажать **Enter**, не вводя ничего. Хочешь другое значение — впиши его и нажми Enter.

Перед финальным подтверждением данных сервера/клиента (IP, UUID, ключи) стоит перепроверить введённое — опечатка там ломает весь конфиг.

## Важно

- Все скрипты нужно запускать от root (`sudo`).
- Клиентский скрипт меняет маршрут по умолчанию на машине — если что-то пойдёт не так на удалённом сервере (SSH и т.п.), можно потерять доступ. Тестируйте сначала на машине с локальным/консольным доступом.
- Файлы `~/xray-creds.txt` и `~/xray-warp-account.txt` содержат приватные ключи — храните их в безопасности.

## Лицензия

Проект распространяется под лицензией MIT — подробности в файле [LICENSE](LICENSE).

