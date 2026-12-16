#!/usr/bin/env bash
# JS-MAIL-SCRIPT — маркер, по которому скрипт проверяет свои копии и обновления.
#
# js-mail: Nginx Proxy Manager + Nextcloud AIO + Stalwart Mail Server + Fail2ban
#          + оповещения в MAX + зашифрованные бэкапы в S3 для Debian 13 (Trixie).
#
# Запуск:  sudo bash install.sh          (далее просто: sudo js-mail)
# Справка: sudo js-mail help

# Весь скрипт заключён в { }: bash прочитает его целиком до выполнения.
# Без этого при "curl ... | bash" дочерние команды могли бы "съесть" остаток скрипта.
{

set -Eeuo pipefail
umask 027

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin${PATH:+:$PATH}"
export LC_ALL=C.UTF-8 LANG=C.UTF-8

# ============================================================================
# Константы
# ============================================================================
JS_VERSION="1.0.0"
# При форке замените RJ-Bond на свой ник GitHub. Можно переопределить переменной окружения
# или строкой GITHUB_REPO_URL=... в /opt/js-mail/cluster.env
DEFAULT_REPO_URL="https://raw.githubusercontent.com/RJ-Bond/js-mail/main/install.sh"

BASE_DIR="/opt/js-mail"
SELF_PATH="$BASE_DIR/install.sh"
LINK_PATH="/usr/local/bin/js-mail"
CLUSTER_ENV="$BASE_DIR/cluster.env"
NOTIFY_ENV="$BASE_DIR/notify.env"
BACKUP_ENV="$BASE_DIR/backup.env"
DNS_ZONE_FILE="$BASE_DIR/dns-zone.txt"
HEALTH_STATE="$BASE_DIR/health.state"
LOCK_FILE="/run/js-mail.lock"

NPM_DIR="/opt/npm"
STALWART_DIR="/opt/stalwart"
AIO_DIR="/opt/nextcloud-aio"

NPM_IMAGE="jc21/nginx-proxy-manager:latest"
STALWART_IMAGE="stalwartlabs/stalwart:v1"
STALWART_CLI_IMAGE="ghcr.io/stalwartlabs/cli:2"
AIO_IMAGE="ghcr.io/nextcloud-releases/all-in-one:latest"
IMAPSYNC_IMAGE="gilleslamiral/imapsync:latest"

NPM_API="http://127.0.0.1:81/api"
MAX_API="https://platform-api2.max.ru"

# SHA-256 отпечаток корневого сертификата Минцифры (Russian Trusted Root CA)
RU_ROOT_FP="D2:6D:2D:02:31:B7:C3:9F:92:CC:73:85:12:BA:54:10:35:19:E4:40:5D:68:B5:BD:70:3E:97:88:CA:8E:CF:31"
RU_ROOT_URL="https://gu-st.ru/content/lending/russian_trusted_root_ca_pem.crt"
RU_SUB_URL="https://gu-st.ru/content/lending/russian_trusted_sub_ca_pem.crt"

# Переменные, которые можно передать через окружение (приоритетнее файлов .env)
ENV_KEYS=(NC_DOMAIN MAIL_DOMAIN MAIL_HOSTNAME NPM_DOMAIN ADMIN_EMAIL ADMIN_PASSWORD
  APACHE_IP_BINDING GITHUB_REPO_URL MAX_BOT_TOKEN MAX_CHAT_ID
  S3_ENDPOINT S3_REGION S3_BUCKET S3_PREFIX S3_ACCESS_KEY S3_SECRET_KEY
  BACKUP_KEY BACKUP_KEEP BACKUP_TIME)
declare -A ENV_OVERRIDE=()
for _k in "${ENV_KEYS[@]}"; do
  if [[ -n "${!_k:-}" ]]; then ENV_OVERRIDE[$_k]="${!_k}"; fi
done
unset _k

PUBLIC_IP_CACHE=""

# ============================================================================
# Вывод и ввод
# ============================================================================
if [[ -t 1 ]]; then
  C_R=$'\e[31m'; C_G=$'\e[32m'; C_Y=$'\e[33m'; C_C=$'\e[36m'; C_B=$'\e[1m'; C_0=$'\e[0m'
else
  C_R=""; C_G=""; C_Y=""; C_C=""; C_B=""; C_0=""
fi

log()  { printf '%s[INFO]%s %s\n' "$C_C" "$C_0" "$*"; }
ok()   { printf '%s[ OK ]%s %s\n' "$C_G" "$C_0" "$*"; }
warn() { printf '%s[WARN]%s %s\n' "$C_Y" "$C_0" "$*" >&2; }
err()  { printf '%s[FAIL]%s %s\n' "$C_R" "$C_0" "$*" >&2; }
die()  { err "$*"; exit 1; }
step() { printf '\n%s==> %s%s\n' "$C_B" "$*" "$C_0"; }

has_tty() { { : </dev/tty; } 2>/dev/null; }

# ask ПЕРЕМЕННАЯ "Вопрос" ["значение по умолчанию"]
ask() {
  local __var="$1" __prompt="$2" __def="${3:-}" __ans=""
  has_tty || die "Нет терминала для ввода: «$__prompt». Передайте значение переменной окружения."
  if [[ -n "$__def" ]]; then __prompt="$__prompt [$__def]"; fi
  read -r -p "$__prompt: " __ans </dev/tty || die "Ввод прерван."
  printf -v "$__var" '%s' "${__ans:-$__def}"
}

# Скрытый ввод; пустой ответ оставляет прежнее значение
ask_secret() {
  local __var="$1" __prompt="$2" __def="${3:-}" __ans=""
  has_tty || die "Нет терминала для ввода: «$__prompt». Передайте значение переменной окружения."
  if [[ -n "$__def" ]]; then __prompt="$__prompt [Enter — оставить прежнее]"; fi
  read -r -s -p "$__prompt: " __ans </dev/tty || die "Ввод прерван."
  printf '\n' >/dev/tty
  printf -v "$__var" '%s' "${__ans:-$__def}"
}

confirm() {
  local ans=""
  has_tty || return 1
  read -r -p "$1 (y/N): " ans </dev/tty || return 1
  [[ "$ans" =~ ^([yY]|[дД])$ ]]
}

pause() {
  has_tty || return 0
  printf '\n'
  read -r -p "Нажмите [Enter], чтобы вернуться в главное меню..." _ </dev/tty || true
}

# ============================================================================
# Общие функции
# ============================================================================
require_root() {
  [[ $EUID -eq 0 ]] || die "Запустите от root: sudo js-mail (или войдите как root: su -)"
}

# На минимальном Debian может не быть curl, sudo, jq и т. д. — ставим то,
# без чего не работают ни меню, ни отдельные команды.
bootstrap_deps() {
  local -A need=([curl]=curl [jq]=jq [openssl]=openssl [ip]=iproute2 [ss]=iproute2
    [flock]=util-linux [awk]=gawk [sudo]=sudo [update-ca-certificates]=ca-certificates)
  local cmd pkgs=()
  for cmd in "${!need[@]}"; do
    command -v "$cmd" >/dev/null 2>&1 || pkgs+=("${need[$cmd]}")
  done
  [[ -f /etc/ssl/certs/ca-certificates.crt ]] || pkgs+=(ca-certificates)
  [[ ${#pkgs[@]} -gt 0 ]] || return 0
  mapfile -t pkgs < <(printf '%s\n' "${pkgs[@]}" | sort -u)
  command -v apt-get >/dev/null 2>&1 || die "Нет apt-get. Нужна Debian 13 (Trixie)."
  log "Установка базовых утилит: ${pkgs[*]}"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq || die "apt-get update завершился с ошибкой. Проверьте интернет и /etc/apt/sources.list."
  apt_install "${pkgs[@]}" >/dev/null || die "Не удалось установить: ${pkgs[*]}"
}

require_debian13() {
  local id="" ver=""
  if [[ -r /etc/os-release ]]; then
    id=$(. /etc/os-release && echo "${ID:-}")
    ver=$(. /etc/os-release && echo "${VERSION_ID:-}")
  fi
  if [[ "$id" != "debian" || "$ver" != "13" ]]; then
    [[ "${ALLOW_UNSUPPORTED_OS:-0}" == "1" ]] \
      || die "Нужна Debian 13 (Trixie), обнаружено: ${id:-?} ${ver:-?}. (Обход: ALLOW_UNSUPPORTED_OS=1)"
    warn "Неподдерживаемая ОС: ${id:-?} ${ver:-?}"
  fi
}

load_env() {
  local f k
  for f in "$CLUSTER_ENV" "$NOTIFY_ENV" "$BACKUP_ENV"; do
    if [[ -r "$f" ]]; then
      # shellcheck disable=SC1090
      . "$f"
    fi
  done
  for k in "${!ENV_OVERRIDE[@]}"; do printf -v "$k" '%s' "${ENV_OVERRIDE[$k]}"; done
  : "${NC_DOMAIN:=}" "${MAIL_DOMAIN:=}" "${MAIL_HOSTNAME:=}" "${NPM_DOMAIN:=}"
  : "${ADMIN_EMAIL:=}" "${ADMIN_PASSWORD:=}" "${STALWART_ADMIN_USER:=}" "${STALWART_INIT_PASS:=}"
  : "${APACHE_IP_BINDING:=0.0.0.0}" "${GITHUB_REPO_URL:=$DEFAULT_REPO_URL}"
  : "${MAX_BOT_TOKEN:=}" "${MAX_CHAT_ID:=}"
  : "${S3_ENDPOINT:=}" "${S3_REGION:=}" "${S3_BUCKET:=}" "${S3_PREFIX:=js-mail}"
  : "${S3_ACCESS_KEY:=}" "${S3_SECRET_KEY:=}"
  : "${BACKUP_KEY:=}" "${BACKUP_KEEP:=7}" "${BACKUP_TIME:=03:30}"
}

# save_env ФАЙЛ КЛЮЧ...
save_env() {
  local file="$1" k tmp
  shift
  mkdir -p "$BASE_DIR"
  tmp=$(mktemp "$BASE_DIR/.env.XXXXXX")
  for k in "$@"; do printf '%s=%q\n' "$k" "${!k:-}" >>"$tmp"; done
  chmod 600 "$tmp"
  mv -f "$tmp" "$file"
}

save_cluster() {
  local keys=(NC_DOMAIN MAIL_DOMAIN MAIL_HOSTNAME NPM_DOMAIN ADMIN_EMAIL ADMIN_PASSWORD
    STALWART_ADMIN_USER STALWART_INIT_PASS APACHE_IP_BINDING)
  # Шаблонный URL не сохраняем, иначе он перекрыл бы настоящий после self-update
  if [[ "$GITHUB_REPO_URL" != *"<USER>"* ]]; then keys+=(GITHUB_REPO_URL); fi
  save_env "$CLUSTER_ENV" "${keys[@]}"
}
save_notify() { save_env "$NOTIFY_ENV" MAX_BOT_TOKEN MAX_CHAT_ID; }
save_backup() {
  save_env "$BACKUP_ENV" S3_ENDPOINT S3_REGION S3_BUCKET S3_PREFIX S3_ACCESS_KEY \
    S3_SECRET_KEY BACKUP_KEY BACKUP_KEEP BACKUP_TIME
}

gen_password() {
  local p=""
  while [[ ${#p} -lt 20 ]]; do p+=$(openssl rand -base64 48 | tr -dc 'A-Za-z0-9'); done
  printf '%s' "${p:0:20}"
}

acquire_lock() {
  exec 9>"$LOCK_FILE"
  flock -n 9 || die "Уже выполняется другая операция js-mail (backup/update/restore/install)."
}

public_ip() {
  if [[ -z "$PUBLIC_IP_CACHE" ]]; then
    local url ip
    for url in https://api.ipify.org https://ifconfig.me/ip; do
      ip=$(curl -4 -fsS -m 4 "$url" 2>/dev/null || true)
      if [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then PUBLIC_IP_CACHE="$ip"; break; fi
    done
    if [[ -z "$PUBLIC_IP_CACHE" ]]; then
      PUBLIC_IP_CACHE=$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p' || true)
    fi
    PUBLIC_IP_CACHE="${PUBLIC_IP_CACHE:-unknown}"
  fi
  printf '%s' "$PUBLIC_IP_CACHE"
}

container_running() {
  [[ "$(docker inspect -f '{{.State.Running}}' "$1" 2>/dev/null || true)" == "true" ]]
}

compose() {
  local dir="$1"
  shift
  docker compose --project-directory "$dir" -f "$dir/compose.yaml" "$@"
}

# Строка для YAML внутри compose ($ экранируется как $$)
yaml_q() {
  local s="${1//\$/\$\$}"
  jq -Rn --arg v "$s" '$v'
}

# ============================================================================
# Самоустановка: /opt/js-mail/install.sh и команда js-mail
# ============================================================================
download_script() {
  local dest="$1"
  [[ "$GITHUB_REPO_URL" != *"<USER>"* ]] \
    || { err "GITHUB_REPO_URL не настроен: замените <USER> на ник GitHub (в скрипте или в $CLUSTER_ENV)."; return 1; }
  curl -fsSL -m 60 "$GITHUB_REPO_URL" -o "$dest" || { err "Не удалось скачать $GITHUB_REPO_URL"; return 1; }
  grep -q '^# JS-MAIL-SCRIPT' "$dest" || { err "Скачанный файл не похож на js-mail."; return 1; }
  bash -n "$dest" || { err "Скачанный скрипт содержит синтаксические ошибки."; return 1; }
}

ensure_self_installed() {
  local src="${BASH_SOURCE[0]:-}" tmp
  mkdir -p "$BASE_DIR"
  chmod 750 "$BASE_DIR"
  if [[ -n "$src" && -f "$src" ]] && grep -q '^# JS-MAIL-SCRIPT' "$src" 2>/dev/null; then
    if [[ "$(readlink -f "$src")" != "$(readlink -f "$SELF_PATH" 2>/dev/null || true)" ]]; then
      install -m 755 "$src" "$SELF_PATH"
    fi
  elif [[ ! -f "$SELF_PATH" ]]; then
    # Запуск через "curl | bash": своего файла нет — скачиваем копию из репозитория
    command -v curl >/dev/null || die "Не найден curl."
    tmp=$(mktemp)
    if download_script "$tmp"; then
      install -m 755 "$tmp" "$SELF_PATH"
      rm -f "$tmp"
    else
      rm -f "$tmp"
      die "Не удалось сохранить копию скрипта. Скачайте его файлом: curl -fsSLo install.sh <URL> && sudo bash install.sh"
    fi
  fi
  ln -sfn "$SELF_PATH" "$LINK_PATH"
}

# ============================================================================
# Подготовка Debian 13
# ============================================================================
apt_install() {
  DEBIAN_FRONTEND=noninteractive apt-get install -y -o Dpkg::Options::=--force-confold "$@"
}

install_packages() {
  step "Обновление списка пакетов и установка зависимостей"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get purge -y 'exim4*' || warn "Не удалось удалить exim4."
  apt_install curl ca-certificates gnupg ufw fail2ban python3-systemd jq dnsutils openssl tmux \
    rclone tar zstd netcat-openbsd logrotate unattended-upgrades apt-listchanges \
    cron procps iproute2 util-linux sudo wget
}

setup_hostname() {
  step "Имя хоста: $MAIL_HOSTNAME"
  hostnamectl set-hostname "$MAIL_HOSTNAME" 2>/dev/null || hostname "$MAIL_HOSTNAME" 2>/dev/null \
    || warn "Не удалось установить hostname."
  if [[ -w /etc/hosts ]] && ! grep -qF " $MAIL_HOSTNAME" /etc/hosts; then
    printf '127.0.1.1 %s %s\n' "$MAIL_HOSTNAME" "${MAIL_HOSTNAME%%.*}" >>/etc/hosts
  fi
}

setup_swap() {
  step "Проверка swap"
  local mem_kb
  mem_kb=$(awk '/^MemTotal:/{print $2}' /proc/meminfo)
  if [[ -n "$(swapon --show --noheadings 2>/dev/null)" ]]; then
    ok "Swap уже активен."
  elif [[ "${SKIP_SWAP:-0}" == "1" ]]; then
    warn "SKIP_SWAP=1 — swap не создаётся."
  elif (( mem_kb < 6 * 1024 * 1024 )); then
    if [[ ! -f /swapfile ]]; then
      fallocate -l 2G /swapfile || dd if=/dev/zero of=/swapfile bs=1M count=2048
    fi
    chmod 600 /swapfile
    if mkswap /swapfile >/dev/null && swapon /swapfile; then
      grep -qE '^/swapfile[[:space:]]' /etc/fstab 2>/dev/null \
        || echo '/swapfile none swap sw 0 0' >>/etc/fstab
      ok "Создан swap-файл 2 ГБ."
    else
      warn "Не удалось включить swap (ограничения виртуализации?)."
      rm -f /swapfile
    fi
  else
    ok "RAM ≥ 6 ГБ, swap не требуется."
  fi
}

setup_auto_updates() {
  step "Автообновления безопасности Debian"
  echo "unattended-upgrades unattended-upgrades/enable_auto_updates boolean true" | debconf-set-selections
  dpkg-reconfigure -f noninteractive unattended-upgrades
}

setup_sysctl() {
  step "Sysctl hardening"
  cat >/etc/sysctl.d/99-js-mail-security.conf <<'EOF'
net.ipv4.tcp_syncookies = 1
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1
net.ipv4.icmp_echo_ignore_broadcasts = 1
net.ipv4.conf.all.accept_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
EOF
  chmod 644 /etc/sysctl.d/99-js-mail-security.conf
  sysctl --system >/dev/null 2>&1 || warn "Часть параметров sysctl не применилась."
}

# Скачивает и устанавливает корневые сертификаты Минцифры (нужны для API MAX)
install_ru_ca() {
  step "Корневые сертификаты Минцифры РФ"
  local tmp fp
  tmp=$(mktemp -d)
  if ! curl -fsSL -m 30 "$RU_ROOT_URL" -o "$tmp/root.crt" || ! curl -fsSL -m 30 "$RU_SUB_URL" -o "$tmp/sub.crt"; then
    warn "Не удалось скачать сертификаты Минцифры (gu-st.ru). Оповещения MAX не заработают, пока они не установлены."
    rm -rf "$tmp"
    return 0
  fi
  fp=$(openssl x509 -in "$tmp/root.crt" -noout -fingerprint -sha256 2>/dev/null | cut -d= -f2 || true)
  if [[ "$fp" != "$RU_ROOT_FP" ]]; then
    warn "Отпечаток корневого сертификата не совпал с ожидаемым — сертификаты НЕ установлены."
    rm -rf "$tmp"
    return 0
  fi
  if ! openssl verify -CAfile "$tmp/root.crt" "$tmp/sub.crt" >/dev/null 2>&1; then
    warn "Промежуточный сертификат не подписан ожидаемым корневым — сертификаты НЕ установлены."
    rm -rf "$tmp"
    return 0
  fi
  install -m 644 "$tmp/root.crt" /usr/local/share/ca-certificates/russian_trusted_root_ca.crt
  install -m 644 "$tmp/sub.crt" /usr/local/share/ca-certificates/russian_trusted_sub_ca.crt
  update-ca-certificates >/dev/null
  rm -rf "$tmp"
  ok "Сертификаты установлены."
}

ssh_ports() {
  local p
  p=$(sshd -T 2>/dev/null | awk '$1=="port"{print $2}' | sort -u | tr '\n' ' ' || true)
  printf '%s' "${p:-22}"
}

setup_fail2ban() {
  step "Fail2ban"
  local ports
  ports=$(ssh_ports)
  ports=$(echo $ports | tr ' ' ',')
  cat >/etc/fail2ban/jail.local <<EOF
[DEFAULT]
bantime  = 1h
maxretry = 5
banaction = ufw

[sshd]
enabled = true
backend = systemd
port = ${ports}
EOF
  chmod 644 /etc/fail2ban/jail.local
  systemctl enable fail2ban >/dev/null 2>&1 || true
  systemctl restart fail2ban || warn "Fail2ban не запустился: journalctl -u fail2ban"
}

setup_logrotate() {
  step "Ротация логов"
  cat >/etc/logrotate.d/js-mail <<'EOF'
/var/log/js-mail-*.log /var/log/imapsync.log {
    weekly
    rotate 4
    compress
    missingok
    notifempty
    su root root
}
EOF
  chmod 644 /etc/logrotate.d/js-mail
}

check_port25() {
  step "Проверка исходящего порта 25"
  if nc -zw5 gmail-smtp-in.l.google.com 25 2>/dev/null || nc -zw5 mxs.mail.ru 25 2>/dev/null; then
    ok "Исходящий порт 25 открыт."
  else
    warn "Исходящий порт 25 закрыт — письма не будут уходить. Напишите в поддержку хостера."
  fi
}

prepare_system() {
  install_packages
  setup_hostname
  setup_swap
  setup_auto_updates
  setup_sysctl
  install_ru_ca
  setup_fail2ban
  setup_logrotate
  setup_cron_jobs
  check_port25
}

setup_cron_jobs() {
  cat >/etc/cron.d/js-mail <<'EOF'
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
*/30 * * * * root /usr/local/bin/js-mail health --cron >> /var/log/js-mail-health.log 2>&1
17 4 * * * root /usr/local/bin/js-mail sync-certs >> /var/log/js-mail-certs.log 2>&1
EOF
  chmod 644 /etc/cron.d/js-mail
  systemctl enable --now cron >/dev/null 2>&1 || warn "Не удалось включить cron."
}

# ============================================================================
# Docker и UFW
# ============================================================================
setup_docker() {
  step "Docker Engine и Compose V2"
  local daemon=/etc/docker/daemon.json changed=0 tmp
  mkdir -p /etc/docker
  if [[ ! -s "$daemon" ]]; then
    printf '%s\n' '{' '  "log-driver": "json-file",' '  "log-opts": { "max-size": "10m", "max-file": "3" }' '}' >"$daemon"
    changed=1
  elif ! jq -e 'has("log-driver")' "$daemon" >/dev/null 2>&1; then
    tmp=$(mktemp)
    jq '. + {"log-driver":"json-file","log-opts":{"max-size":"10m","max-file":"3"}}' "$daemon" >"$tmp" \
      || die "$daemon повреждён — исправьте JSON."
    cat "$tmp" >"$daemon"
    rm -f "$tmp"
    changed=1
  fi
  chmod 644 "$daemon"

  if ! command -v docker >/dev/null || ! docker compose version >/dev/null 2>&1; then
    # Официальный репозиторий Docker для Debian
    install -m 755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
    chmod a+r /etc/apt/keyrings/docker.asc
    cat >/etc/apt/sources.list.d/docker.sources <<EOF
Types: deb
URIs: https://download.docker.com/linux/debian
Suites: $(. /etc/os-release && echo "$VERSION_CODENAME")
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
    chmod 644 /etc/apt/sources.list.d/docker.sources
    apt-get update
    apt_install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    changed=0
  fi
  systemctl enable docker >/dev/null 2>&1 || true
  if [[ $changed -eq 1 ]]; then systemctl restart docker; else systemctl start docker; fi
  docker info >/dev/null 2>&1 || die "Docker не запустился: journalctl -u docker"
}

setup_firewall() {
  step "UFW"
  local p
  for p in $(ssh_ports) 22 80 443 8080 25 465 587 993 4190; do
    ufw allow "${p}/tcp" >/dev/null || warn "ufw: не удалось открыть порт $p"
  done
  ufw --force enable >/dev/null || warn "Не удалось включить ufw."
}

ensure_networks() {
  local n
  for n in proxy-net nextcloud-aio; do
    docker network inspect "$n" >/dev/null 2>&1 || docker network create "$n" >/dev/null
  done
}

check_ports_free() {
  local p busy
  for p in 80 443 25 465 587 993; do
    busy=$(ss -H -ltnp "sport = :$p" 2>/dev/null | grep -v docker-proxy || true)
    [[ -z "$busy" ]] || die "Порт $p занят другой программой: $busy"
  done
}

# ============================================================================
# Nginx Proxy Manager
# ============================================================================
write_npm_compose() {
  local with_init="${1:-0}" env_block=""
  if [[ "$with_init" == "1" ]]; then
    env_block=$(printf '    environment:\n      INITIAL_ADMIN_EMAIL: %s\n      INITIAL_ADMIN_PASSWORD: %s' \
      "$(yaml_q "${ADMIN_EMAIL,,}")" "$(yaml_q "$ADMIN_PASSWORD")")
  fi
  mkdir -p "$NPM_DIR/data" "$NPM_DIR/letsencrypt"
  cat >"$NPM_DIR/compose.yaml" <<EOF
services:
  npm:
    image: ${NPM_IMAGE}
    container_name: npm
    restart: unless-stopped
${env_block}
    ports:
      - "80:80"
      - "443:443"
      - "127.0.0.1:81:81"
    volumes:
      - ./data:/data
      - ./letsencrypt:/etc/letsencrypt
    networks:
      - proxy-net
      - nextcloud-aio
networks:
  proxy-net:
    external: true
  nextcloud-aio:
    external: true
EOF
  chmod 600 "$NPM_DIR/compose.yaml"
}

NPM_TOKEN=""

npm_wait() {
  local i
  for i in $(seq 1 90); do
    if curl -fsS -m 3 "$NPM_API/" >/dev/null 2>&1; then return 0; fi
    sleep 2
  done
  die "Nginx Proxy Manager не ответил за 3 минуты: docker logs npm"
}

npm_login() {
  local email="$1" pass="$2" resp
  resp=$(jq -n --arg i "$email" --arg s "$pass" '{identity:$i,secret:$s}' \
    | curl -sS -m 20 -H 'Content-Type: application/json' --data @- "$NPM_API/tokens" 2>/dev/null || true)
  NPM_TOKEN=$(jq -r '.token // empty' <<<"$resp" 2>/dev/null || true)
  [[ -n "$NPM_TOKEN" ]]
}

# npm_api МЕТОД путь [JSON] — токен передаётся через stdin, чтобы не светиться в ps
npm_api() {
  local method="$1" path="$2" body="${3:-}" args=()
  args=(-sS -m 240 -X "$method" -H 'Content-Type: application/json')
  if [[ -n "$body" ]]; then args+=(--data "$body"); fi
  printf 'header = "Authorization: Bearer %s"\n' "$NPM_TOKEN" | curl -K - "${args[@]}" "$NPM_API$path"
}

npm_authenticate() {
  if npm_login "${ADMIN_EMAIL,,}" "$ADMIN_PASSWORD"; then return 0; fi
  # Старые версии NPM создавали учётную запись admin@example.com / changeme
  if npm_login "admin@example.com" "changeme"; then
    log "NPM: меняю стандартные email и пароль."
    npm_api PUT /users/1 "$(jq -n --arg e "${ADMIN_EMAIL,,}" \
      '{email:$e,name:"Administrator",nickname:"Admin",is_disabled:false,roles:["admin"]}')" >/dev/null
    npm_api PUT /users/1/auth "$(jq -n --arg n "$ADMIN_PASSWORD" \
      '{type:"password",current:"changeme",secret:$n}')" >/dev/null
    npm_login "${ADMIN_EMAIL,,}" "$ADMIN_PASSWORD" && return 0
  fi
  return 1
}

domain_points_here() {
  local d="$1" ips
  if [[ "${FORCE_SSL:-0}" == "1" ]]; then return 0; fi
  ips=$(dig +short +time=3 +tries=2 A "$d" @1.1.1.1 2>/dev/null || true)
  grep -qxF "$(public_ip)" <<<"$ips"
}

# npm_ensure_host домен хост порт advanced_config
npm_ensure_host() {
  local domain="$1" fhost="$2" fport="$3" adv="$4"
  local hosts id cert_id resp certs payload
  payload=$(jq -n --arg d "$domain" --arg h "$fhost" --argjson p "$fport" --arg a "$adv" \
    '{domain_names:[$d],forward_scheme:"http",forward_host:$h,forward_port:$p,
      allow_websocket_upgrade:true,block_exploits:false,advanced_config:$a}')

  hosts=$(npm_api GET /nginx/proxy-hosts)
  id=$(jq -r --arg d "$domain" '[.[] | select(.domain_names | index($d))][0].id // empty' <<<"$hosts")
  if [[ -z "$id" ]]; then
    resp=$(npm_api POST /nginx/proxy-hosts "$payload")
    id=$(jq -r '.id // empty' <<<"$resp")
    [[ -n "$id" ]] || { warn "NPM: не удалось создать прокси-хост $domain: $resp"; return 0; }
    ok "NPM: прокси-хост $domain -> $fhost:$fport"
  else
    ok "NPM: прокси-хост $domain уже есть."
  fi

  cert_id=$(jq -r --arg d "$domain" '[.[] | select(.domain_names | index($d))][0].certificate_id // 0' <<<"$hosts")
  if [[ "${cert_id:-0}" != "0" ]]; then return 0; fi

  certs=$(npm_api GET /nginx/certificates)
  cert_id=$(jq -r --arg d "$domain" \
    '[.[] | select(.provider=="letsencrypt" and (.domain_names | index($d)))][0].id // empty' <<<"$certs")
  if [[ -z "$cert_id" ]]; then
    if ! domain_points_here "$domain"; then
      warn "SSL для $domain пропущен: A-запись не указывает на $(public_ip). После настройки DNS повторите «js-mail install»."
      return 0
    fi
    log "Выпуск сертификата Let's Encrypt для $domain..."
    resp=$(npm_api POST /nginx/certificates "$(jq -n --arg d "$domain" \
      '{provider:"letsencrypt",domain_names:[$d],meta:{dns_challenge:false}}')" || true)
    cert_id=$(jq -r '.id // empty' <<<"$resp" 2>/dev/null || true)
    if [[ -z "$cert_id" ]]; then
      warn "Не удалось выпустить SSL для $domain: $(jq -r '.error.message // .' <<<"$resp" 2>/dev/null | tail -n 3 || true)"
      return 0
    fi
  fi
  resp=$(npm_api PUT "/nginx/proxy-hosts/$id" "$(jq --argjson c "$cert_id" \
    '. + {certificate_id:$c,ssl_forced:true,http2_support:true}' <<<"$payload")")
  if [[ -n "$(jq -r '.id // empty' <<<"$resp" 2>/dev/null || true)" ]]; then
    ok "SSL для $domain подключён."
  else
    warn "NPM: не удалось подключить сертификат к $domain: $resp"
  fi
}

setup_npm() {
  step "Nginx Proxy Manager"
  local first=0
  if [[ ! -f "$NPM_DIR/data/database.sqlite" ]]; then first=1; fi
  write_npm_compose "$first"
  compose "$NPM_DIR" up -d
  npm_wait
  if ! npm_authenticate; then
    warn "NPM: не удалось войти под $ADMIN_EMAIL (пароль меняли в веб-интерфейсе?). Прокси-хосты не настраиваются."
    write_npm_compose 0
    return 0
  fi
  if [[ $first -eq 1 ]]; then
    # Убираем пароль из compose.yaml и из логов контейнера
    write_npm_compose 0
    compose "$NPM_DIR" up -d --force-recreate
    npm_wait
    npm_authenticate || die "NPM: не удалось повторно войти."
  fi

  local nc_adv
  nc_adv=$'client_max_body_size 0;\nproxy_read_timeout 3600s;\nproxy_send_timeout 3600s;\nsend_timeout 3600s;'
  npm_ensure_host "$NC_DOMAIN" nextcloud-aio-apache 11000 "$nc_adv"
  npm_ensure_host "$MAIL_HOSTNAME" stalwart-mail 8080 ""
  npm_ensure_host "$NPM_DOMAIN" npm 81 ""
}

# ============================================================================
# Stalwart Mail Server
# ============================================================================
write_stalwart_compose() {
  local recovery="${1:-}" extra=""
  if [[ -n "$recovery" ]]; then
    extra="      STALWART_RECOVERY_ADMIN: $(yaml_q "admin:$recovery")"
  fi
  cat >"$STALWART_DIR/compose.yaml" <<EOF
services:
  stalwart:
    image: ${STALWART_IMAGE}
    container_name: stalwart-mail
    hostname: ${MAIL_HOSTNAME}
    restart: unless-stopped
    environment:
      STALWART_PUBLIC_URL: "https://${MAIL_HOSTNAME}"
${extra}
    ports:
      - "25:25"
      - "465:465"
      - "587:587"
      - "993:993"
      - "4190:4190"
    volumes:
      - ./etc:/etc/stalwart
      - ./data:/var/lib/stalwart
      - ./certs:/etc/stalwart/certs:ro
    networks:
      - proxy-net
      - nextcloud-aio
networks:
  proxy-net:
    external: true
  nextcloud-aio:
    external: true
EOF
  chmod 600 "$STALWART_DIR/compose.yaml"
}

stalwart_wait() {
  local i code
  for i in $(seq 1 90); do
    code=$(docker exec stalwart-mail curl -s -m 3 -o /dev/null -w '%{http_code}' \
      http://127.0.0.1:8080/healthz/live 2>/dev/null || true)
    if [[ -n "$code" && "$code" != "000" ]]; then return 0; fi
    sleep 2
  done
  die "Stalwart не ответил за 3 минуты: docker logs stalwart-mail"
}

# st_cli_as ЛОГИН ПАРОЛЬ аргументы... — пароль передаётся через окружение, а не аргументом
st_cli_as() {
  local user="$1" pass="$2"
  shift 2
  STALWART_URL="http://stalwart-mail:8080" STALWART_USER="$user" STALWART_PASSWORD="$pass" \
    docker run --rm -i --network proxy-net \
    -e STALWART_URL -e STALWART_USER -e STALWART_PASSWORD \
    "$STALWART_CLI_IMAGE" "$@" </dev/null
}

st_cli() { st_cli_as "$STALWART_ADMIN_USER" "$STALWART_INIT_PASS" "$@"; }

st_bootstrap() {
  local tmp_pass out payload
  log "Первичная инициализация Stalwart..."
  tmp_pass=$(gen_password)
  write_stalwart_compose "$tmp_pass"
  compose "$STALWART_DIR" up -d --force-recreate
  stalwart_wait
  payload=$(jq -cn --arg h "$MAIL_HOSTNAME" --arg d "$MAIL_DOMAIN" \
    '{defaultHostname:$h,defaultDomain:$d,requestTlsCertificate:false,
      tracer:{"@type":"Stdout",enable:true,level:"info",ansi:false}}')
  out=$(st_cli_as admin "$tmp_pass" update bootstrap singleton --json "$payload" 2>&1) \
    || die "Инициализация Stalwart не удалась: $out"
  STALWART_ADMIN_USER=$(sed -n 's/.*username: *"\([^"]*\)".*/\1/p' <<<"$out")
  STALWART_INIT_PASS=$(sed -n 's/.*secret: *"\([^"]*\)".*/\1/p' <<<"$out")
  [[ -n "$STALWART_ADMIN_USER" && -n "$STALWART_INIT_PASS" ]] \
    || die "Не удалось получить пароль администратора Stalwart. Ответ: $out"
  save_cluster
  ok "Администратор Stalwart: $STALWART_ADMIN_USER"
}

# Порт 587 и корректная работа за прокси
st_configure() {
  local names proxy_subnet ips
  names=$(st_cli query networklistener --fields name --json) || { warn "Stalwart: нет доступа к API, настройка пропущена."; return 0; }
  if ! grep -q '"name":"submission"' <<<"$names"; then
    st_cli create networklistener --field name=submission --field protocol=smtp \
      --field 'bind={"[::]:587":true}' --field implicitTls=false --field useTls=true >/dev/null \
      || warn "Stalwart: не удалось добавить порт 587."
  fi
  st_cli update http --field clientIpSource=xForwardedFor >/dev/null \
    || warn "Stalwart: не удалось включить X-Forwarded-For."
  proxy_subnet=$(docker network inspect proxy-net -f '{{(index .IPAM.Config 0).Subnet}}' 2>/dev/null || true)
  if [[ -n "$proxy_subnet" ]]; then
    ips=$(st_cli query allowedip --fields address --json 2>/dev/null || true)
    if ! grep -qF "$proxy_subnet" <<<"$ips"; then
      st_cli create allowedip --field address="$proxy_subnet" >/dev/null \
        || warn "Stalwart: не удалось добавить $proxy_subnet в разрешённые адреса."
    fi
  fi
}

# Сохраняет DNS-зону домена (в том числе DKIM) в файл
st_export_dns() {
  local list id zone
  list=$(st_cli query domain --fields id,name --json 2>/dev/null) || return 0
  id=$(jq -r --arg d "$MAIL_DOMAIN" 'select(.name==$d) | .id' <<<"$list" 2>/dev/null || true)
  [[ -n "$id" ]] || return 0
  zone=$(st_cli get domain "$id" --json 2>/dev/null | jq -r '.dnsZoneFile // empty' || true)
  if [[ -n "$zone" ]]; then
    printf '%s\n' "$zone" >"$DNS_ZONE_FILE"
    chmod 600 "$DNS_ZONE_FILE"
  fi
}

setup_stalwart() {
  step "Stalwart Mail Server"
  mkdir -p "$STALWART_DIR/etc" "$STALWART_DIR/data" "$STALWART_DIR/certs"
  chown -R 2000:2000 "$STALWART_DIR/etc" "$STALWART_DIR/data" "$STALWART_DIR/certs"
  if [[ ! -s "$STALWART_DIR/etc/config.json" ]]; then
    st_bootstrap
  fi
  write_stalwart_compose ""
  compose "$STALWART_DIR" up -d --force-recreate
  stalwart_wait
  if [[ -n "$STALWART_INIT_PASS" ]]; then
    st_configure
    docker restart stalwart-mail >/dev/null
    stalwart_wait
    st_export_dns
  else
    warn "Пароль администратора Stalwart неизвестен — автонастройка пропущена."
  fi
}

# ----------------------------------------------------------------------------
# Синхронизация сертификата NPM -> Stalwart
# ----------------------------------------------------------------------------
# Подходит ли PEM-сертификат из stdin для указанного имени
cert_matches() {
  [[ "$(openssl x509 -noout -checkhost "$1" 2>/dev/null || true)" == *"does match"* ]]
}

# Каталог самого свежего сертификата, выпущенного для MAIL_HOSTNAME
find_mail_cert_dir() {
  local d end best="" best_end=0
  for d in "$NPM_DIR"/letsencrypt/live/*/; do
    [[ -f "${d}fullchain.pem" && -f "${d}privkey.pem" ]] || continue
    cert_matches "$MAIL_HOSTNAME" < "${d}fullchain.pem" || continue
    end=$(date -d "$(openssl x509 -in "${d}fullchain.pem" -noout -enddate | cut -d= -f2)" +%s)
    if (( end > best_end )); then best_end=$end; best="$d"; fi
  done
  printf '%s' "$best"
}

st_register_cert() {
  [[ -n "$STALWART_INIT_PASS" ]] || return 1
  local list id
  list=$(st_cli query certificate --fields id,subjectAlternativeNames --json 2>/dev/null) || return 1
  id=$(jq -r --arg h "$MAIL_HOSTNAME" 'select(.subjectAlternativeNames[$h]) | .id' <<<"$list" 2>/dev/null | head -n 1 || true)
  if [[ -z "$id" ]]; then
    st_cli create certificate \
      --field 'certificate={"@type":"File","filePath":"/etc/stalwart/certs/fullchain.pem"}' \
      --field 'privateKey={"@type":"File","filePath":"/etc/stalwart/certs/privkey.pem"}' >/dev/null || return 1
    list=$(st_cli query certificate --fields id,subjectAlternativeNames --json) || return 1
    id=$(jq -r --arg h "$MAIL_HOSTNAME" 'select(.subjectAlternativeNames[$h]) | .id' <<<"$list" | head -n 1)
  fi
  [[ -n "$id" ]] || return 1
  st_cli update systemsettings --field defaultCertificateId="$id" >/dev/null || return 1
}

do_sync_certs() {
  local src
  [[ -n "$MAIL_HOSTNAME" ]] || { warn "MAIL_HOSTNAME не задан — сначала выполните установку."; return 0; }
  src=$(find_mail_cert_dir)
  if [[ -z "$src" ]]; then
    warn "Сертификат для $MAIL_HOSTNAME в NPM ещё не выпущен."
    return 0
  fi
  mkdir -p "$STALWART_DIR/certs"
  if cmp -s "${src}fullchain.pem" "$STALWART_DIR/certs/fullchain.pem" \
     && cmp -s "${src}privkey.pem" "$STALWART_DIR/certs/privkey.pem" \
     && [[ -f "$STALWART_DIR/certs/.registered" ]]; then
    ok "Сертификат Stalwart актуален."
    return 0
  fi
  install -o 2000 -g 2000 -m 644 "${src}fullchain.pem" "$STALWART_DIR/certs/fullchain.pem"
  install -o 2000 -g 2000 -m 600 "${src}privkey.pem" "$STALWART_DIR/certs/privkey.pem"
  chown 2000:2000 "$STALWART_DIR/certs"
  if ! container_running stalwart-mail; then
    warn "Контейнер stalwart-mail не запущен; сертификат скопирован, но не применён."
    return 0
  fi
  if st_register_cert; then
    touch "$STALWART_DIR/certs/.registered"
  elif [[ ! -f "$STALWART_DIR/certs/.registered" ]]; then
    warn "Не удалось зарегистрировать сертификат в Stalwart (пароль администратора изменён?)."
    warn "Добавьте его в веб-интерфейсе: файлы /etc/stalwart/certs/fullchain.pem и privkey.pem."
  fi
  docker restart stalwart-mail >/dev/null
  stalwart_wait
  ok "Сертификат $MAIL_HOSTNAME передан в Stalwart."
}

cmd_sync_certs() (
  acquire_lock
  do_sync_certs
)

# ============================================================================
# Nextcloud All-in-One
# ============================================================================
write_aio_compose() {
  mkdir -p "$AIO_DIR"
  cat >"$AIO_DIR/compose.yaml" <<EOF
name: nextcloud-aio
services:
  nextcloud-aio-mastercontainer:
    image: ${AIO_IMAGE}
    init: true
    restart: always
    container_name: nextcloud-aio-mastercontainer
    volumes:
      - nextcloud_aio_mastercontainer:/mnt/docker-aio-config
      - /var/run/docker.sock:/var/run/docker.sock:ro
    ports:
      - "8080:8080"
    environment:
      APACHE_PORT: "11000"
      APACHE_IP_BINDING: "${APACHE_IP_BINDING}"
      SKIP_DOMAIN_VALIDATION: "true"
    networks:
      - nextcloud-aio
volumes:
  nextcloud_aio_mastercontainer:
    name: nextcloud_aio_mastercontainer
networks:
  nextcloud-aio:
    external: true
EOF
  chmod 600 "$AIO_DIR/compose.yaml"
}

setup_aio() {
  step "Nextcloud All-in-One"
  write_aio_compose
  compose "$AIO_DIR" up -d
}

# Есть ли уже контейнеры самого Nextcloud (создаются из веб-интерфейса AIO)
aio_deployed() { docker inspect nextcloud-aio-nextcloud >/dev/null 2>&1; }

aio_script() {
  docker exec --env DAILY_BACKUP=0 --env CHECK_BACKUP=0 "$@" nextcloud-aio-mastercontainer /daily-backup.sh
}

aio_child_containers() {
  docker ps --format '{{.Names}}' | grep '^nextcloud-aio-' | grep -v '^nextcloud-aio-mastercontainer$' || true
}

# ============================================================================
# Установка и сведения
# ============================================================================
valid_domain() { [[ "$1" =~ ^([A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,}$ ]]; }

# Пароль администратора с повторным вводом. Пусто — сгенерировать;
# при повторной установке Enter оставляет прежний пароль.
ask_admin_password() {
  local old="$ADMIN_PASSWORD" p1 p2 hint
  if [[ -n "$old" ]]; then hint="(Enter — оставить прежний)"; else hint="(пусто — сгенерировать)"; fi
  while true; do
    read -r -s -p "Пароль администратора, от 8 символов $hint: " p1 </dev/tty || die "Ввод прерван."
    printf '\n' >/dev/tty
    if [[ -z "$p1" ]]; then
      ADMIN_PASSWORD="$old"
      if [[ -z "$old" ]]; then log "Пароль будет сгенерирован и показан в конце установки."; fi
      return 0
    fi
    if [[ ${#p1} -lt 8 ]]; then
      warn "Пароль короче 8 символов, попробуйте ещё раз."
      continue
    fi
    read -r -s -p "Повторите пароль: " p2 </dev/tty || die "Ввод прерван."
    printf '\n' >/dev/tty
    if [[ "$p1" == "$p2" ]]; then
      ADMIN_PASSWORD="$p1"
      ok "Пароль принят."
      return 0
    fi
    warn "Пароли не совпадают, попробуйте ещё раз."
  done
}

collect_install_params() {
  local d
  if [[ -z "${ENV_OVERRIDE[NC_DOMAIN]:-}" || -z "${ENV_OVERRIDE[MAIL_DOMAIN]:-}" ]] && has_tty; then
    ask MAIL_DOMAIN "Почтовый домен (то, что после @), например example.com" "$MAIL_DOMAIN"
    ask NC_DOMAIN "Домен Nextcloud" "${NC_DOMAIN:-cloud.$MAIL_DOMAIN}"
    ask MAIL_HOSTNAME "Имя почтового сервера" "${MAIL_HOSTNAME:-mail.$MAIL_DOMAIN}"
    ask NPM_DOMAIN "Домен панели Nginx Proxy Manager" "${NPM_DOMAIN:-npm.$MAIL_DOMAIN}"
    ask ADMIN_EMAIL "Email администратора" "${ADMIN_EMAIL:-admin@$MAIL_DOMAIN}"
    ask_admin_password
  fi
  [[ -n "$MAIL_DOMAIN" && -n "$NC_DOMAIN" ]] || die "Задайте MAIL_DOMAIN и NC_DOMAIN."
  MAIL_HOSTNAME="${MAIL_HOSTNAME:-mail.$MAIL_DOMAIN}"
  NPM_DOMAIN="${NPM_DOMAIN:-npm.$MAIL_DOMAIN}"
  ADMIN_EMAIL="${ADMIN_EMAIL:-admin@$MAIL_DOMAIN}"
  MAIL_DOMAIN="${MAIL_DOMAIN,,}"; MAIL_HOSTNAME="${MAIL_HOSTNAME,,}"
  NC_DOMAIN="${NC_DOMAIN,,}"; NPM_DOMAIN="${NPM_DOMAIN,,}"
  for d in "$MAIL_DOMAIN" "$MAIL_HOSTNAME" "$NC_DOMAIN" "$NPM_DOMAIN"; do
    valid_domain "$d" || die "Некорректный домен: $d (кириллические домены указывайте в punycode)."
  done
  [[ "$NC_DOMAIN" != "$MAIL_HOSTNAME" && "$NC_DOMAIN" != "$NPM_DOMAIN" && "$MAIL_HOSTNAME" != "$NPM_DOMAIN" ]] \
    || die "Домены Nextcloud, почтового сервера и NPM должны различаться."
  [[ "$ADMIN_EMAIL" == *@*.* ]] || die "Некорректный ADMIN_EMAIL."
  if [[ -z "$ADMIN_PASSWORD" ]]; then ADMIN_PASSWORD=$(gen_password); fi
  [[ ${#ADMIN_PASSWORD} -ge 8 ]] || die "Пароль администратора должен быть не короче 8 символов."
}

do_install() (
  require_debian13
  collect_install_params
  save_cluster
  export DEBIAN_FRONTEND=noninteractive
  prepare_system
  acquire_lock
  setup_docker
  check_ports_free
  setup_firewall
  ensure_networks
  # AIO стартует после NPM и Stalwart; NPM разрешает имена контейнеров в момент запроса
  setup_stalwart
  setup_npm
  setup_aio
  step "Синхронизация SSL-сертификата в Stalwart"
  do_sync_certs
  step "Установка завершена"
  do_info
  notify "✅ js-mail: установка на $MAIL_HOSTNAME завершена."
)

print_dns_table() {
  local ip
  ip=$(public_ip)
  printf '\n%sDNS-записи, которые нужно создать:%s\n' "$C_B" "$C_0"
  printf '  %-6s %-34s %s\n' "Тип" "Имя" "Значение"
  printf '  %-6s %-34s %s\n' A "$NC_DOMAIN" "$ip"
  printf '  %-6s %-34s %s\n' A "$MAIL_HOSTNAME" "$ip"
  printf '  %-6s %-34s %s\n' A "$NPM_DOMAIN" "$ip"
  printf '  %-6s %-34s %s\n' MX "$MAIL_DOMAIN" "10 $MAIL_HOSTNAME."
  printf '  %-6s %-34s %s\n' TXT "$MAIL_DOMAIN" "v=spf1 mx -all"
  printf '  %-6s %-34s %s\n' TXT "_dmarc.$MAIL_DOMAIN" "v=DMARC1; p=quarantine; rua=mailto:postmaster@$MAIL_DOMAIN"
  printf '  %-6s %-34s %s\n' PTR "$ip" "$MAIL_HOSTNAME  (настраивается в панели хостера)"
  if [[ -s "$DNS_ZONE_FILE" ]]; then
    printf '\n%sDKIM (скопируйте значения целиком, части в кавычках склеиваются):%s\n' "$C_B" "$C_0"
    awk '/_domainkey/{p=1; multi=index($0,"(")>0} p{print "  "$0; if(!multi || index($0,")")>0) p=0}' "$DNS_ZONE_FILE"
  else
    printf '\n  DKIM: возьмите в веб-интерфейсе Stalwart (Domains → DNS records).\n'
  fi
}

do_info() {
  [[ -n "$MAIL_HOSTNAME" ]] || { warn "Данных нет — сначала выполните установку."; return 0; }
  local ip aio_pass=""
  ip=$(public_ip)
  if command -v docker >/dev/null && container_running nextcloud-aio-mastercontainer; then
    aio_pass=$(docker exec nextcloud-aio-mastercontainer cat /mnt/docker-aio-config/data/configuration.json 2>/dev/null \
      | jq -r '.password // empty' 2>/dev/null || true)
  fi
  st_export_dns_if_possible
  printf '\n%s──────── Адреса и доступы ────────%s\n' "$C_B" "$C_0"
  printf 'Nextcloud:            https://%s\n' "$NC_DOMAIN"
  printf 'Мастер Nextcloud AIO: https://%s:8080  (самоподписанный сертификат — это нормально)\n' "$ip"
  if [[ -n "$aio_pass" ]]; then printf '  пароль-фраза AIO:   %s\n' "$aio_pass"; fi
  printf 'Stalwart (админка):   https://%s/admin\n' "$MAIL_HOSTNAME"
  printf '  логин:              %s\n' "${STALWART_ADMIN_USER:-—}"
  printf '  начальный пароль:   %s\n' "${STALWART_INIT_PASS:-—}"
  printf 'Nginx Proxy Manager:  https://%s\n' "$NPM_DOMAIN"
  printf '  логин:              %s\n' "$ADMIN_EMAIL"
  printf '  пароль:             %s\n' "$ADMIN_PASSWORD"
  printf '  без DNS:            ssh -L 8181:127.0.0.1:81 root@%s → http://localhost:8181\n' "$ip"
  printf '\nПочта для клиентов:   сервер %s, IMAP 993 (SSL), SMTP 465 (SSL) или 587 (STARTTLS)\n' "$MAIL_HOSTNAME"
  if [[ -n "$BACKUP_KEY" ]]; then
    printf '\n%sКлюч шифрования бэкапов:%s %s\n' "$C_Y" "$C_0" "$BACKUP_KEY"
    printf '  Сохраните его вне этого сервера: без ключа восстановление невозможно.\n'
  fi
  print_dns_table
}

st_export_dns_if_possible() {
  if command -v docker >/dev/null && container_running stalwart-mail && [[ -n "$STALWART_INIT_PASS" ]]; then
    st_export_dns || true
  fi
}

# ============================================================================
# Мессенджер MAX
# ============================================================================
# max_api МЕТОД путь [JSON]
max_api() {
  local method="$1" path="$2" body="${3:-}" args=()
  args=(-sS -m 100 -X "$method")
  if [[ -n "$body" ]]; then args+=(-H 'Content-Type: application/json' --data "$body"); fi
  printf 'header = "Authorization: %s"\n' "$MAX_BOT_TOKEN" | curl -K - "${args[@]}" "$MAX_API$path"
}

max_send() {
  local text="${1:0:3900}" code
  [[ -n "$MAX_BOT_TOKEN" && -n "$MAX_CHAT_ID" ]] || return 1
  code=$(printf 'header = "Authorization: %s"\n' "$MAX_BOT_TOKEN" \
    | curl -K - -sS -m 20 -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' \
      --data "$(jq -n --arg t "$text" '{text:$t}')" "$MAX_API/messages?chat_id=$MAX_CHAT_ID" 2>/dev/null || true)
  [[ "$code" == "200" ]]
}

# Уведомление, которое никогда не прерывает основную операцию
notify() {
  if [[ -n "${MAX_BOT_TOKEN:-}" && -n "${MAX_CHAT_ID:-}" ]]; then
    max_send "$1" || warn "Не удалось отправить сообщение в MAX."
  fi
}

do_notify_setup() (
  command -v jq >/dev/null || { apt-get update && apt_install jq curl ca-certificates; }
  if [[ ! -f /usr/local/share/ca-certificates/russian_trusted_root_ca.crt ]]; then install_ru_ca; fi

  if [[ -z "${ENV_OVERRIDE[MAX_BOT_TOKEN]:-}" ]]; then
    ask_secret MAX_BOT_TOKEN "Токен бота MAX" "$MAX_BOT_TOKEN"
  fi
  [[ "$MAX_BOT_TOKEN" =~ ^[A-Za-z0-9._=+/-]+$ ]] || die "Токен пустой или содержит недопустимые символы."

  local me name marker="" resp found="" i q
  me=$(max_api GET /me) || die "Нет связи с $MAX_API (проверьте сертификаты Минцифры)."
  name=$(jq -r '.username // .first_name // .name // empty' <<<"$me" 2>/dev/null || true)
  [[ -n "$name" ]] || die "MAX отклонил токен: $me"
  ok "Бот найден: $name"

  if [[ -n "${ENV_OVERRIDE[MAX_CHAT_ID]:-}" ]]; then
    found="$MAX_CHAT_ID"
  else
    log "Откройте бота в MAX, нажмите «Начать» или отправьте ему любое сообщение. Жду до 3 минут..."
    for i in $(seq 1 6); do
      q="/updates?timeout=30&types=message_created,bot_started"
      if [[ -n "$marker" ]]; then q+="&marker=$marker"; fi
      resp=$(max_api GET "$q" || true)
      found=$(jq -r '[.updates[]? | (.chat_id // .message.recipient.chat_id // empty)] | last // empty' <<<"$resp" 2>/dev/null || true)
      [[ -z "$found" ]] || break
      marker=$(jq -r '.marker // empty' <<<"$resp" 2>/dev/null || true)
      printf '.'
    done
    printf '\n'
    if [[ -z "$found" ]]; then
      warn "chat_id не определён автоматически."
      ask found "Введите chat_id вручную (пусто — отмена)" "$MAX_CHAT_ID"
    fi
  fi
  [[ "$found" =~ ^-?[0-9]+$ ]] || die "chat_id не задан."
  MAX_CHAT_ID="$found"
  save_notify
  ok "chat_id: $MAX_CHAT_ID"
  max_send "🔔 js-mail: оповещения настроены для $(hostname)." \
    && ok "Тестовое сообщение отправлено." \
    || die "Настройки сохранены, но тестовое сообщение не отправилось."
)

# ============================================================================
# S3-бэкапы
# ============================================================================
rclone_s3() {
  local provider="Other"
  if [[ "$S3_ENDPOINT" == *amazonaws.com* ]]; then provider="AWS"; fi
  RCLONE_CONFIG_S3_TYPE=s3 \
  RCLONE_CONFIG_S3_PROVIDER="$provider" \
  RCLONE_CONFIG_S3_ENDPOINT="$S3_ENDPOINT" \
  RCLONE_CONFIG_S3_REGION="$S3_REGION" \
  RCLONE_CONFIG_S3_ACCESS_KEY_ID="$S3_ACCESS_KEY" \
  RCLONE_CONFIG_S3_SECRET_ACCESS_KEY="$S3_SECRET_KEY" \
  RCLONE_S3_NO_CHECK_BUCKET=true \
  rclone --config /dev/null "$@"
}

s3_path() {
  local p="${S3_PREFIX#/}"
  p="${p%/}"
  printf 's3:%s%s' "$S3_BUCKET" "${p:+/$p}"
}

s3_configured() { [[ -n "$S3_BUCKET" && -n "$S3_ACCESS_KEY" && -n "$S3_SECRET_KEY" && -n "$BACKUP_KEY" ]]; }

ask_s3_params() {
  ask S3_ENDPOINT "S3 endpoint (например https://storage.yandexcloud.net)" "${S3_ENDPOINT:-https://storage.yandexcloud.net}"
  ask S3_REGION "Регион" "${S3_REGION:-ru-central1}"
  ask S3_BUCKET "Имя бакета (должен уже существовать)" "$S3_BUCKET"
  ask S3_PREFIX "Папка внутри бакета" "$S3_PREFIX"
  ask S3_ACCESS_KEY "Access Key ID" "$S3_ACCESS_KEY"
  ask_secret S3_SECRET_KEY "Secret Access Key" "$S3_SECRET_KEY"
  [[ -n "$S3_BUCKET" && -n "$S3_ACCESS_KEY" && -n "$S3_SECRET_KEY" ]] || die "Заполнены не все параметры S3."
}

write_backup_cron() {
  local hh="${BACKUP_TIME%:*}" mm="${BACKUP_TIME#*:}"
  cat >/etc/cron.d/js-mail-backup <<EOF
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
$((10#$mm)) $((10#$hh)) * * * root /usr/local/bin/js-mail backup >> /var/log/js-mail-backup.log 2>&1
EOF
  chmod 644 /etc/cron.d/js-mail-backup
}

do_backup_setup() (
  command -v rclone >/dev/null || { apt-get update && apt_install rclone gnupg zstd cron; }
  if has_tty && [[ -z "${ENV_OVERRIDE[S3_BUCKET]:-}" ]]; then
    ask_s3_params
    ask BACKUP_TIME "Время ночного бэкапа (ЧЧ:ММ, время сервера)" "$BACKUP_TIME"
    ask BACKUP_KEEP "Сколько копий хранить" "$BACKUP_KEEP"
  fi
  [[ "$BACKUP_TIME" =~ ^([01]?[0-9]|2[0-3]):[0-5][0-9]$ ]] || die "Время должно быть в формате ЧЧ:ММ."
  [[ "$BACKUP_KEEP" =~ ^[1-9][0-9]*$ ]] || die "Количество копий должно быть положительным числом."
  local new_key=0
  if [[ -z "$BACKUP_KEY" ]]; then BACKUP_KEY=$(openssl rand -hex 32); new_key=1; fi

  log "Проверка доступа к бакету..."
  local probe
  probe="$(s3_path)/.js-mail-probe"
  echo ok | rclone_s3 rcat "$probe" || die "Нет доступа на запись в $(s3_path). Проверьте endpoint, ключи и бакет."
  rclone_s3 deletefile "$probe" </dev/null || warn "Нет права на удаление — старые копии не будут очищаться."
  save_backup
  write_backup_cron
  ok "S3 настроен, бэкап ежедневно в $BACKUP_TIME."
  if [[ $new_key -eq 1 ]]; then
    printf '\n%sКлюч шифрования бэкапов (запишите и храните ВНЕ сервера):%s\n%s\n' "$C_Y" "$C_0" "$BACKUP_KEY"
  fi
)

do_backup() (
  require_root
  s3_configured || die "Сначала настройте S3: js-mail backup-setup"
  acquire_lock

  local name target stopped_aio=0 stopped_stalwart=0 stopped_npm=0 uploaded=0 success=0
  local -a paths=() aio_running=()
  name="js-mail-$(hostname -s)-$(date -u +%Y%m%d-%H%M%S).tar.zst.gpg"
  target="$(s3_path)/$name"

  restart_services() {
    local c
    if [[ $stopped_stalwart -eq 1 ]]; then compose "$STALWART_DIR" start || warn "Не запустился Stalwart!"; stopped_stalwart=0; fi
    if [[ $stopped_aio -eq 1 ]]; then
      if ! aio_script --env STOP_CONTAINERS=0 --env START_CONTAINERS=1; then
        for c in "${aio_running[@]}"; do docker start "$c" >/dev/null || warn "Не запустился $c"; done
      fi
      stopped_aio=0
    fi
    if [[ $stopped_npm -eq 1 ]]; then compose "$NPM_DIR" start || warn "Не запустился NPM!"; stopped_npm=0; fi
  }
  on_exit() {
    local rc=$?
    set +e
    restart_services
    if [[ $success -ne 1 ]]; then
      if [[ $uploaded -eq 1 ]]; then rclone_s3 deletefile "$target" </dev/null 2>/dev/null; fi
      notify "❌ js-mail: бэкап на $(hostname) НЕ выполнен (код $rc). Лог: /var/log/js-mail-backup.log"
    fi
  }
  trap on_exit EXIT
  trap 'exit 130' INT TERM HUP

  log "Остановка сервисов на время копирования..."
  if aio_deployed; then
    mapfile -t aio_running < <(aio_child_containers)
    if [[ ${#aio_running[@]} -gt 0 ]]; then
      stopped_aio=1
      aio_script --env STOP_CONTAINERS=1 || true
      local -a left=()
      mapfile -t left < <(aio_child_containers)
      if [[ ${#left[@]} -gt 0 ]]; then docker stop -t 120 "${left[@]}" >/dev/null; fi
    fi
  fi
  if container_running stalwart-mail; then stopped_stalwart=1; compose "$STALWART_DIR" stop; fi
  if container_running npm; then stopped_npm=1; compose "$NPM_DIR" stop; fi

  local p v mount
  for p in "$BASE_DIR" "$NPM_DIR" "$STALWART_DIR" "$AIO_DIR"; do
    if [[ -d "$p" ]]; then paths+=("${p#/}"); fi
  done
  for v in $(docker volume ls -q --filter name=nextcloud_aio); do
    mount=$(docker volume inspect -f '{{.Mountpoint}}' "$v")
    paths+=("${mount#/}")
  done

  log "Архивирование, шифрование и загрузка в $target ..."
  uploaded=1
  # tar возвращает 1, если файл изменился во время чтения — это не фатально
  { tar -C / --numeric-owner --acls --xattrs -cf - "${paths[@]}" || [[ $? -eq 1 ]]; } \
    | zstd -q -T0 -3 \
    | gpg --batch --quiet --pinentry-mode loopback --symmetric --cipher-algo AES256 --compress-algo none \
        --passphrase-file <(printf '%s' "$BACKUP_KEY") \
    | rclone_s3 rcat --s3-chunk-size 64M "$target"

  restart_services

  local size
  size=$(rclone_s3 size --json "$target" </dev/null | jq -r '.bytes // 0')
  [[ "$size" -gt 0 ]] || die "Загруженный файл пуст."
  success=1
  date +%s >"$BASE_DIR/last-backup"

  log "Очистка старых копий (храним $BACKUP_KEEP)..."
  local -a old=()
  mapfile -t old < <(rclone_s3 lsf --files-only "$(s3_path)" </dev/null \
    | grep -E "^js-mail-$(hostname -s)-[0-9]{8}-[0-9]{6}\.tar\.zst\.gpg$" | sort -r | tail -n +$((BACKUP_KEEP + 1)))
  for p in "${old[@]}"; do
    rclone_s3 deletefile "$(s3_path)/$p" </dev/null || warn "Не удалось удалить $p"
  done

  local human
  human=$(numfmt --to=iec "$size")
  ok "Бэкап загружен: $name (${human}B)"
  notify "✅ js-mail: бэкап $(hostname) выполнен, ${human}B."
)

# ============================================================================
# Восстановление из S3
# ============================================================================
s3_decrypt_stream() {
  rclone_s3 cat "$1" </dev/null \
    | gpg --batch --quiet --pinentry-mode loopback --decrypt --passphrase-file <(printf '%s' "$BACKUP_KEY") \
    | zstd -q -d
}

do_restore() (
  require_debian13
  export DEBIAN_FRONTEND=noninteractive
  if ! command -v rclone >/dev/null || ! command -v gpg >/dev/null || ! command -v jq >/dev/null; then
    apt-get update
    apt_install rclone gnupg zstd jq curl ca-certificates tar util-linux openssl
  fi
  # Параметры можно передать окружением (S3_*, BACKUP_KEY) — тогда вопросов не будет
  if ! s3_configured && has_tty; then
    ask_s3_params
    ask_secret BACKUP_KEY "Ключ шифрования бэкапов" "$BACKUP_KEY"
  fi
  s3_configured || die "Укажите S3_ENDPOINT, S3_BUCKET, S3_ACCESS_KEY, S3_SECRET_KEY и BACKUP_KEY."

  local -a files=()
  mapfile -t files < <(rclone_s3 lsf --files-only "$(s3_path)" </dev/null | grep -E '\.tar\.zst\.gpg$' | sort -r)
  [[ ${#files[@]} -gt 0 ]] || die "В $(s3_path) нет бэкапов."

  local choice="${RESTORE_FILE:-}" i num
  if [[ -z "$choice" ]]; then
    printf '\nДоступные копии (сначала новые):\n'
    for i in "${!files[@]}"; do
      if (( i >= 20 )); then break; fi
      printf '  %2d) %s\n' "$((i + 1))" "${files[$i]}"
    done
    ask num "Номер копии" "1"
    [[ "$num" =~ ^[1-9][0-9]*$ && $num -le ${#files[@]} ]] || die "Неверный номер."
    choice="${files[$((num - 1))]}"
  fi
  local src
  src="$(s3_path)/$choice"

  local workdir list
  workdir=$(mktemp -d /var/tmp/js-mail-restore.XXXXXX)
  trap 'rm -rf "$workdir"' EXIT
  list="$workdir/list"
  log "Проверка копии (расшифровка и чтение оглавления, без изменений на диске)..."
  s3_decrypt_stream "$src" | tar -tf - >"$list" || die "Копия повреждена или ключ неверен. Ничего не изменено."

  warn "Текущие данные NPM, Stalwart и тома Nextcloud на этом сервере будут ЗАМЕНЕНЫ данными из $choice."
  if [[ "${ASSUME_YES:-0}" != "1" ]]; then
    local answer
    ask answer "Для продолжения введите ДА"
    [[ "$answer" == "ДА" ]] || die "Отменено."
  fi

  prepare_packages_for_restore
  acquire_lock
  setup_docker
  setup_firewall
  ensure_networks

  log "Остановка сервисов..."
  local -a children=()
  if [[ -f "$NPM_DIR/compose.yaml" ]]; then compose "$NPM_DIR" down || true; fi
  if [[ -f "$STALWART_DIR/compose.yaml" ]]; then compose "$STALWART_DIR" down || true; fi
  if [[ -f "$AIO_DIR/compose.yaml" ]]; then compose "$AIO_DIR" down || true; fi
  mapfile -t children < <(docker ps -a --format '{{.Names}}' | grep '^nextcloud-aio-' || true)
  if [[ ${#children[@]} -gt 0 ]]; then docker rm -f "${children[@]}" >/dev/null; fi

  local ts d v
  ts=$(date +%Y%m%d-%H%M%S)
  for d in "$NPM_DIR" "$STALWART_DIR" "$AIO_DIR"; do
    if [[ -d "$d" ]]; then mv "$d" "$d.pre-restore-$ts"; fi
  done
  while IFS= read -r v; do
    if docker volume inspect "$v" >/dev/null 2>&1; then docker volume rm -f "$v" >/dev/null; fi
    docker volume create "$v" >/dev/null
  done < <(sed -n 's#^var/lib/docker/volumes/\([^/]*\)/.*#\1#p' "$list" | sort -u)

  log "Распаковка..."
  s3_decrypt_stream "$src" | tar -C / --numeric-owner --acls --xattrs -xpf - \
    --exclude="${SELF_PATH#/}" --exclude="${BACKUP_ENV#/}"

  # Настройки берём из восстановленных файлов
  load_env
  save_backup
  [[ -n "$MAIL_HOSTNAME" ]] || die "В копии нет $CLUSTER_ENV."
  prepare_system
  write_backup_cron

  log "Запуск сервисов..."
  compose "$STALWART_DIR" up -d
  compose "$NPM_DIR" up -d
  compose "$AIO_DIR" up -d
  log "Жду готовности Nextcloud AIO..."
  local started=0
  for i in $(seq 1 12); do
    sleep 10
    if aio_script --env STOP_CONTAINERS=0 --env START_CONTAINERS=1; then started=1; break; fi
  done
  if [[ $started -ne 1 ]]; then
    warn "Контейнеры Nextcloud не запущены автоматически: откройте https://$(public_ip):8080 и нажмите «Start containers»."
  fi

  ok "Восстановление завершено. Прежние каталоги сохранены с суффиксом .pre-restore-$ts."
  warn "Если IP сервера сменился — обновите A-записи и PTR (js-mail info)."
  notify "♻️ js-mail: сервер $(hostname) восстановлен из копии $choice."
)

prepare_packages_for_restore() {
  if [[ -r "$CLUSTER_ENV" ]]; then load_env; fi
  apt-get update
  apt_install curl ca-certificates gnupg ufw jq openssl rclone tar zstd util-linux
}

# ============================================================================
# Перенос почты (imapsync)
# ============================================================================
do_migrate() (
  container_running stalwart-mail || die "Stalwart не запущен — сначала выполните установку."
  local choice host1 user1 pass1 user2 pass2
  local -a extra=()
  cat <<'EOF'

Откуда переносим почту?
  1) Яндекс   (imap.yandex.ru)
  2) Mail.ru  (imap.mail.ru)
  3) Gmail    (imap.gmail.com)
  4) Другой IMAP-сервер
  0) Назад

Нужен «пароль приложения», а не обычный пароль; IMAP в настройках ящика должен быть включён.
EOF
  ask choice "Выбор" "1"
  case "$choice" in
    1) host1="imap.yandex.ru" ;;
    2) host1="imap.mail.ru" ;;
    3) host1="imap.gmail.com"
       # «Вся почта» дублирует остальные папки Gmail
       extra+=(--exclude 'All Mail|&BBIEQQRP- &BD8EPgRHBEIEMA-') ;;
    4) ask host1 "IMAP-сервер источника" ;;
    0) exit 0 ;;
    *) die "Неверный выбор." ;;
  esac
  ask user1 "Старый адрес (логин)"
  ask_secret pass1 "Пароль приложения старого ящика"
  printf 'Новый ящик должен быть уже создан в https://%s/admin\n' "$MAIL_HOSTNAME"
  ask user2 "Новый адрес на вашем сервере" "${user1%@*}@$MAIL_DOMAIN"
  ask_secret pass2 "Пароль нового ящика"
  [[ -n "$host1" && -n "$user1" && -n "$pass1" && -n "$user2" && -n "$pass2" ]] || die "Заполнены не все поля."

  export IMAPSYNC_PASSWORD1="$pass1" IMAPSYNC_PASSWORD2="$pass2"
  local -a base=(docker run --rm --network proxy-net -e IMAPSYNC_PASSWORD1 -e IMAPSYNC_PASSWORD2
    "$IMAPSYNC_IMAGE" imapsync
    --host1 "$host1" --port1 993 --ssl1 --user1 "$user1"
    --host2 stalwart-mail --port2 993 --ssl2 --user2 "$user2" --nolog)

  log "Проверка входа в оба ящика..."
  "${base[@]}" --justlogin </dev/null >>/var/log/imapsync.log 2>&1 \
    || die "Не удалось войти. Подробности: tail -n 40 /var/log/imapsync.log"
  ok "Вход успешен. Начинаю перенос (повторный запуск докачает только новое)."
  log "Для больших ящиков запускайте внутри tmux, чтобы обрыв SSH не прервал перенос."
  if "${base[@]}" --automap --addheader "${extra[@]}" </dev/null 2>&1 | tee -a /var/log/imapsync.log; then
    ok "Перенос $user1 → $user2 завершён."
    notify "📥 js-mail: почта $user1 перенесена в $user2."
  else
    die "Перенос завершился с ошибками: /var/log/imapsync.log"
  fi
)

# ============================================================================
# Обновления
# ============================================================================
do_update() (
  [[ -f "$NPM_DIR/compose.yaml" && -f "$STALWART_DIR/compose.yaml" ]] || die "Сначала выполните установку."
  acquire_lock
  install_ru_ca
  step "Nginx Proxy Manager"
  compose "$NPM_DIR" pull
  compose "$NPM_DIR" up -d
  step "Stalwart"
  compose "$STALWART_DIR" pull
  compose "$STALWART_DIR" up -d
  stalwart_wait
  step "Служебные образы"
  docker pull -q "$STALWART_CLI_IMAGE" >/dev/null || warn "Не удалось обновить stalwart-cli."
  step "Nextcloud AIO"
  if aio_deployed; then
    aio_script --env AUTOMATIC_UPDATES=1 \
      || warn "AIO обновляется сам или вернул ошибку — проверьте https://$(public_ip):8080"
  elif [[ -f "$AIO_DIR/compose.yaml" ]]; then
    compose "$AIO_DIR" pull
    compose "$AIO_DIR" up -d
  fi
  step "Сертификаты"
  npm_wait
  do_sync_certs
  step "Очистка неиспользуемых образов"
  docker image prune -f
  ok "Обновление завершено."
  notify "🔄 js-mail: контейнеры на $(hostname) обновлены."
)

do_self_update() (
  local tmp
  tmp=$(mktemp)
  trap 'rm -f "$tmp"' EXIT
  download_script "$tmp" || die "Обновление отменено."
  if cmp -s "$tmp" "$SELF_PATH"; then
    ok "У вас уже последняя версия ($JS_VERSION)."
    exit 0
  fi
  if [[ -f "$SELF_PATH" ]]; then cp -p "$SELF_PATH" "$SELF_PATH.bak"; fi
  install -m 755 "$tmp" "$SELF_PATH.new"
  mv -f "$SELF_PATH.new" "$SELF_PATH"
  ln -sfn "$SELF_PATH" "$LINK_PATH"
  ok "js-mail обновлён. Прежняя версия: $SELF_PATH.bak"
)

# ============================================================================
# Диагностика
# ============================================================================
do_health() (
  local cron_mode="${1:-}"
  local -a keys=() problems=()
  set +e
  set +o pipefail

  good() { [[ "$cron_mode" == "--cron" ]] || ok "$*"; }
  bad() { # bad ключ сообщение
    keys+=("$1"); problems+=("$2")
    [[ "$cron_mode" == "--cron" ]] || err "$2" 2>&1
  }
  section() { [[ "$cron_mode" == "--cron" ]] || step "$1"; }

  [[ -n "$MAIL_HOSTNAME" ]] || die "Сначала выполните установку."
  local ip c
  ip=$(public_ip)

  section "Контейнеры и службы"
  for c in npm stalwart-mail nextcloud-aio-mastercontainer; do
    if container_running "$c"; then good "$c работает"; else bad "c-$c" "Контейнер $c не работает"; fi
  done
  if docker inspect nextcloud-aio-apache >/dev/null 2>&1; then
    if container_running nextcloud-aio-apache; then good "Nextcloud работает"; else bad c-nc "Nextcloud остановлен"; fi
  fi
  if systemctl is-active --quiet fail2ban; then good "fail2ban активен"; else bad f2b "fail2ban не работает"; fi

  section "Ресурсы"
  local disk mem
  disk=$(df --output=pcent / | tail -n 1 | tr -dc '0-9')
  if (( disk < 90 )); then good "Диск занят на ${disk}%"; else bad disk "Диск заполнен на ${disk}%"; fi
  mem=$(awk '/^MemAvailable:/{a=$2} /^MemTotal:/{t=$2} END{printf "%d", (t-a)*100/t}' /proc/meminfo)
  if (( mem < 95 )); then good "RAM занята на ${mem}%"; else bad ram "RAM занята на ${mem}%"; fi

  section "DNS"
  local d res
  for d in "$NC_DOMAIN" "$MAIL_HOSTNAME" "$NPM_DOMAIN"; do
    res=$(dig +short +time=3 +tries=2 A "$d" @1.1.1.1)
    if grep -qxF "$ip" <<<"$res"; then good "A $d → $ip"; else bad "a-$d" "A-запись $d не указывает на $ip"; fi
  done
  res=$(dig +short +time=3 MX "$MAIL_DOMAIN" @1.1.1.1)
  if grep -qiF "$MAIL_HOSTNAME." <<<"$res"; then good "MX настроен"; else bad mx "MX $MAIL_DOMAIN не указывает на $MAIL_HOSTNAME"; fi
  res=$(dig +short +time=3 TXT "$MAIL_DOMAIN" @1.1.1.1)
  if grep -q 'v=spf1' <<<"$res"; then good "SPF есть"; else bad spf "Нет SPF-записи"; fi
  res=$(dig +short +time=3 TXT "_dmarc.$MAIL_DOMAIN" @1.1.1.1)
  if grep -q 'v=DMARC1' <<<"$res"; then good "DMARC есть"; else bad dmarc "Нет DMARC-записи"; fi
  res=$(dig +short +time=3 -x "$ip" @1.1.1.1)
  if grep -qiF "$MAIL_HOSTNAME." <<<"$res"; then good "PTR настроен"; else bad ptr "PTR для $ip не равен $MAIL_HOSTNAME"; fi

  section "Спам-листы (DNSBL)"
  if [[ "$ip" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
    local rev bl
    rev="${BASH_REMATCH[4]}.${BASH_REMATCH[3]}.${BASH_REMATCH[2]}.${BASH_REMATCH[1]}"
    for bl in zen.spamhaus.org b.barracudacentral.org bl.spamcop.net psbl.surriel.com dnsbl.dronebl.org; do
      res=$(dig +short +time=3 +tries=1 A "$rev.$bl")
      if grep -q '^127\.255\.255\.' <<<"$res"; then
        [[ "$cron_mode" == "--cron" ]] || warn "$bl: запрос отклонён (публичный DNS-резолвер), проверьте вручную"
      elif grep -q '^127\.' <<<"$res"; then
        bad "bl-$bl" "IP $ip в спам-листе $bl"
      else
        good "$bl: чисто"
      fi
    done
  fi

  section "Порты"
  local port listening
  listening=$(ss -H -ltn | awk '{print $4}')
  for port in 25 80 443 465 587 993 4190 8080; do
    if grep -qE "[:.]${port}\$" <<<"$listening"; then good "порт $port слушается"; else bad "p-$port" "Порт $port не слушается"; fi
  done
  if nc -zw5 gmail-smtp-in.l.google.com 25 2>/dev/null || nc -zw5 mxs.mail.ru 25 2>/dev/null; then
    good "исходящий 25 открыт"
  else
    bad out25 "Исходящий порт 25 закрыт"
  fi

  section "SSL-сертификаты"
  local pair host cert
  for pair in "$NC_DOMAIN:443" "$MAIL_HOSTNAME:443" "$NPM_DOMAIN:443" "$MAIL_HOSTNAME:993" "$MAIL_HOSTNAME:465"; do
    host="${pair%:*}"; port="${pair#*:}"
    cert=$(timeout 10 openssl s_client -connect "127.0.0.1:$port" -servername "$host" </dev/null 2>/dev/null \
      | openssl x509 2>/dev/null)
    if [[ -z "$cert" ]]; then
      bad "ssl-$pair" "SSL $pair: сертификат не получен"
    elif ! cert_matches "$host" <<<"$cert"; then
      bad "ssl-$pair" "SSL $pair: сертификат выдан не на это имя"
    elif [[ "$(openssl x509 -noout -subject <<<"$cert" | cut -d= -f2-)" == "$(openssl x509 -noout -issuer <<<"$cert" | cut -d= -f2-)" ]]; then
      bad "ssl-$pair" "SSL $pair: самоподписанный сертификат"
    elif ! openssl x509 -noout -checkend $((14 * 86400)) <<<"$cert" >/dev/null; then
      bad "ssl-$pair" "SSL $pair: истекает менее чем через 14 дней"
    else
      good "SSL $pair в порядке"
    fi
  done

  section "Бэкапы"
  if s3_configured; then
    local last=0
    [[ -r "$BASE_DIR/last-backup" ]] && last=$(<"$BASE_DIR/last-backup")
    if (( $(date +%s) - last < 2 * 86400 )); then good "Бэкап свежий"; else bad backup "Нет успешного бэкапа за последние 48 часов"; fi
  else
    [[ "$cron_mode" == "--cron" ]] || warn "Бэкапы не настроены."
  fi

  local text
  text=$(printf '• %s\n' "${problems[@]}")
  if [[ "$cron_mode" == "--cron" ]]; then
    # Сообщаем при изменении списка проблем и напоминаем раз в сутки
    local sig prev="" prev_ts=0 now
    now=$(date +%s)
    sig=$(printf '%s\n' "${keys[@]}" | sha256sum | cut -d' ' -f1)
    [[ -r "$HEALTH_STATE" ]] && read -r prev prev_ts <"$HEALTH_STATE"
    if [[ ${#problems[@]} -gt 0 ]]; then
      printf '%s проблем: %s\n%s\n' "$(date -Is)" "${#problems[@]}" "$text"
      if [[ "$sig" != "$prev" ]] || (( now - prev_ts >= 86400 )); then
        if max_send "⚠️ js-mail ($(hostname)):"$'\n'"$text"; then echo "$sig $now" >"$HEALTH_STATE"; fi
      fi
    elif [[ -n "$prev" ]]; then
      max_send "✅ js-mail ($(hostname)): все проблемы устранены."
      rm -f "$HEALTH_STATE"
    fi
  else
    printf '\n'
    if [[ ${#problems[@]} -eq 0 ]]; then ok "Проблем не найдено."; else warn "Найдено проблем: ${#problems[@]}"; fi
  fi
  [[ ${#problems[@]} -eq 0 ]]
)

# ============================================================================
# Меню
# ============================================================================
dot() { if "$@" >/dev/null 2>&1; then printf '\e[32m●\e[0m'; else printf '\e[31m●\e[0m'; fi; }

# Правая граница ставится позиционированием курсора — ширина эмодзи не важна
row() { printf '║%s\e[68G║\n' "${1:-}"; }
bar() { printf '%s══════════════════════════════════════════════════════════════════%s\n' "$1" "$2"; }

configured_word() { if "$@"; then echo "Настроен"; else echo "Не настроен"; fi; }
max_configured() { [[ -n "$MAX_BOT_TOKEN" && -n "$MAX_CHAT_ID" ]]; }

draw_dashboard() {
  local mem disk domain
  load_env
  public_ip >/dev/null
  PUBLIC_IP_CACHE=$(public_ip)
  mem=$(awk '/^MemAvailable:/{a=$2} /^MemTotal:/{t=$2}
    END{printf "%.1f / %.1f ГБ (%d%%)", (t-a)/1048576, t/1048576, (t-a)*100/t}' /proc/meminfo)
  disk=$(df -k / | awk 'NR==2{printf "%.0f / %.0f ГБ (%s)", $3/1048576, $2/1048576, $5}')
  if [[ -n "$MAIL_DOMAIN" ]]; then domain="https://$NC_DOMAIN"; else domain="не настроен"; fi

  clear 2>/dev/null || printf '\033c'
  bar "╔" "╗"
  row "   🚀 JS-MAIL :: ПАНЕЛЬ УПРАВЛЕНИЯ ПОЧТОЙ И ОБЛАКОМ (Debian 13)"
  bar "╠" "╣"
  row "  🌐 Домен: ${domain:0:36}"
  row "  📍 IP: $PUBLIC_IP_CACHE"
  row "  🧠 RAM: $mem    💽 Диск: $disk"
  row "  📦 NPM $(dot container_running npm) | Stalwart $(dot container_running stalwart-mail) | Nextcloud AIO $(dot container_running nextcloud-aio-mastercontainer) | Fail2ban $(dot systemctl is-active --quiet fail2ban)"
  row "  🔔 MAX-бот: $(configured_word max_configured) $(dot max_configured)      💾 S3-бэкап: $(configured_word s3_configured) $(dot s3_configured)"
  bar "╠" "╣"
  row "  УСТАНОВКА И МИГРАЦИЯ"
  row "    1) 🚀 Полная установка (NPM + Nextcloud + Stalwart + Fail2ban)"
  row "    2) 📥 Перенести старую почту (Яндекс / Mail.ru / Gmail)"
  row "    3) 🔑 Показать сохранённые пароли, URL и DNS-шпаргалку"
  row
  row "  УВЕДОМЛЕНИЯ И РЕЗЕРВНОЕ КОПИРОВАНИЕ"
  row "    4) 🔔 Настроить оповещения в мессенджер MAX (и тест)"
  row "    5) 💾 Бэкапы в S3 (Настройка S3 / Запустить бэкап сейчас)"
  row "    6) ♻️  Восстановить сервер из S3-бэкапа"
  row
  row "  ОБСЛУЖИВАНИЕ И ДИАГНОСТИКА"
  row "    7) 🩺 Проверить здоровье системы (DNS, DNSBL, SSL, порты)"
  row "    8) 🔄 Обновить контейнеры (NPM + Stalwart) и очистить образы"
  row "    9) ⚡ Обновить сам скрипт js-mail с GitHub (self-update)"
  row
  row "    0) 🚪 Выход"
  bar "╚" "╝"
}

# Ошибка внутри действия не должна закрывать меню. Код возврата — в ACTION_RC.
# Важно: не вызывать через "||" или "if" — bash отключил бы set -e внутри действия.
ACTION_RC=0
run_action() {
  set +e
  ( set -e; "$@" )
  ACTION_RC=$?
  set -e
  load_env
}

# SUBMENU_BACK=1, если пользователь вернулся назад без действия
SUBMENU_BACK=0
backup_submenu() {
  local c
  SUBMENU_BACK=0
  while true; do
    printf '\n💾 Бэкапы в S3\n'
    printf '  1) ⚙️  Настроить S3-хранилище и ночное расписание (cron)\n'
    printf '  2) ▶️  Запустить зашифрованный бэкап прямо сейчас\n'
    printf '  0) ↩️  Назад в главное меню\n'
    read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
    case "$c" in
      1) run_action do_backup_setup; return 0 ;;
      2) run_action do_backup; return 0 ;;
      0) SUBMENU_BACK=1; return 0 ;;
      *) warn "Нет такого пункта." ;;
    esac
  done
}

menu() {
  has_tty || die "Меню требует терминала. Команды: js-mail help"
  local choice
  while true; do
    draw_dashboard
    read -r -p "Выберите пункт: " choice </dev/tty || exit 0
    case "$choice" in
      1) run_action do_install ;;
      2) run_action do_migrate ;;
      3) run_action do_info ;;
      4) run_action do_notify_setup ;;
      5) backup_submenu; if [[ $SUBMENU_BACK -eq 1 ]]; then continue; fi ;;
      6) run_action do_restore ;;
      7) run_action do_health ;;
      8) run_action do_update ;;
      9) run_action do_self_update
         if [[ $ACTION_RC -eq 0 ]]; then pause; exec "$SELF_PATH"; fi ;;
      0) printf 'До встречи!\n'; exit 0 ;;
      *) warn "Нет такого пункта." ;;
    esac
    pause
  done
}

usage() {
  cat <<EOF
js-mail $JS_VERSION — управление почтой и облаком

Использование: sudo js-mail [команда]
  (без команды)    интерактивное меню
  install          полная установка
  info             адреса, пароли, DNS-записи
  notify-setup     настройка оповещений MAX
  backup-setup     настройка S3 и расписания
  backup           бэкап в S3 прямо сейчас
  restore          восстановление из S3
  migrate          перенос писем (imapsync)
  update           обновление контейнеров и сертификатов
  self-update      обновление самого js-mail
  sync-certs       передать SSL-сертификат из NPM в Stalwart
  health [--cron]  диагностика
EOF
}

main() {
  local cmd="${1:-menu}"
  case "$cmd" in
    help|-h|--help) usage; return 0 ;;
  esac
  require_root
  bootstrap_deps
  load_env
  ensure_self_installed
  case "$cmd" in
    menu)         menu ;;
    install)      do_install ;;
    info)         do_info ;;
    notify-setup) do_notify_setup ;;
    backup-setup) do_backup_setup ;;
    backup)       do_backup ;;
    restore)      do_restore ;;
    migrate)      do_migrate ;;
    update)       do_update ;;
    self-update)  do_self_update ;;
    sync-certs)   cmd_sync_certs ;;
    health)       do_health "${2:-}" ;;
    *)            usage; return 1 ;;
  esac
}

main "$@" </dev/null
exit $?
}
