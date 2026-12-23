# ============================================================================
# Общие функции
# ============================================================================
require_root() {
  [[ $EUID -eq 0 ]] || die "Запустите от root: sudo js-mail (или войдите как root: su -)"
}

# На минимальном Debian может не быть curl, sudo, jq и т. д. — ставим то,
# без чего не работают ни меню, ни отдельные команды.
# IPv6-адрес есть, но IPv6 наружу не работает (частая история за домашним роутером):
# apt и curl тогда подолгу висят на подключении. Переключаем систему на IPv4.
fix_broken_ipv6() {
  local v6 addr
  [[ -f /etc/apt/apt.conf.d/99js-mail-ipv4 ]] && return 0
  # /proc есть всегда, даже без iproute2: 4-е поле 00 — глобальный адрес
  v6=$(awk '$4 == "00" && $6 != "lo" {print $1; exit}' /proc/net/if_inet6 2>/dev/null || true)
  [[ -n "$v6" ]] || return 0
  # Проверяем без DNS: прямое подключение к публичным DNS Cloudflare и Google по IPv6
  for addr in 2606:4700:4700::1111 2001:4860:4860::8888; do
    if timeout 5 bash -c "exec 3<>/dev/tcp/$addr/443" 2>/dev/null; then return 0; fi
  done
  printf ' %s⚠%s %s\n' "$C_Y" "$C_0" "IPv6 на сервере настроен, но не выходит в интернет — переключаю apt и систему на IPv4." >&2
  printf 'Acquire::ForceIPv4 "true";\n' >/etc/apt/apt.conf.d/99js-mail-ipv4
  if ! grep -qs '^precedence ::ffff:0:0/96' /etc/gai.conf; then
    printf '# js-mail: IPv4 в приоритете (IPv6 наружу не работает)\nprecedence ::ffff:0:0/96  100\n' >>/etc/gai.conf
  fi
}

bootstrap_deps() {
  local -A need=([curl]=curl [jq]=jq [openssl]=openssl [ip]=iproute2 [ss]=iproute2
    [flock]=util-linux [awk]=gawk [sudo]=sudo [update-ca-certificates]=ca-certificates)
  local cmd pkgs=()
  fix_broken_ipv6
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
  for f in "$CLUSTER_ENV" "$NOTIFY_ENV" "$BACKUP_ENV" "$RELAY_ENV" "$DDNS_ENV"; do
    if [[ -r "$f" ]]; then
      # shellcheck disable=SC1090
      . "$f"
    fi
  done
  for k in "${!ENV_OVERRIDE[@]}"; do printf -v "$k" '%s' "${ENV_OVERRIDE[$k]}"; done
  : "${NC_DOMAIN:=}" "${WEBMAIL:=}" "${MAIL_DOMAIN:=}" "${MAIL_HOSTNAME:=}" "${NPM_DOMAIN:=}"
  : "${ADMIN_EMAIL:=}" "${ADMIN_PASSWORD:=}" "${STALWART_ADMIN_USER:=}" "${STALWART_INIT_PASS:=}"
  : "${STALWART_API_KEY:=}" "${EXTRA_DOMAINS:=}" "${PREV_MAIL_DOMAIN:=}"
  : "${APACHE_IP_BINDING:=127.0.0.1}" "${GITHUB_REPO_URL:=$DEFAULT_REPO_URL}"
  : "${MAX_BOT_TOKEN:=}" "${MAX_CHAT_ID:=}" "${MAX_RULE:=24}"
  : "${MAX_ADMINS:=}" "${MAX_CHATS:=}" "${MAX_QUIET=23-8}" "${MAX_WATCH:=}" "${MAX_HOOK:=0}"
  : "${WEB_ON=}" "${WEB_MAXAPP:=0}" "${WEB_HOST:=}"
  : "${S3_ENDPOINT:=}" "${S3_REGION:=}" "${S3_BUCKET:=}" "${S3_PREFIX:=js-mail}"
  : "${S3_ACCESS_KEY:=}" "${S3_SECRET_KEY:=}"
  : "${BACKUP_KEY:=}" "${BACKUP_KEEP:=7}" "${BACKUP_KEEP_WEEKLY:=4}" "${BACKUP_KEEP_MONTHLY:=6}"
  : "${BACKUP_TIME:=03:30}"
  : "${RELAY_HOST:=}" "${RELAY_PORT:=587}" "${RELAY_USER:=}" "${RELAY_PASS:=}" "${RELAY_SPF:=}" "${BACKUP_MX:=}"
  : "${REGRU_USER:=}" "${REGRU_PASS:=}" "${MONITOR_URL:=}"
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
  local keys=(NC_DOMAIN WEBMAIL MAIL_DOMAIN MAIL_HOSTNAME NPM_DOMAIN ADMIN_EMAIL ADMIN_PASSWORD
    EXTRA_DOMAINS PREV_MAIL_DOMAIN
    STALWART_ADMIN_USER STALWART_INIT_PASS STALWART_API_KEY APACHE_IP_BINDING)
  # Шаблонный URL не сохраняем, иначе он перекрыл бы настоящий после self-update
  if [[ "$GITHUB_REPO_URL" != *"<USER>"* ]]; then keys+=(GITHUB_REPO_URL); fi
  save_env "$CLUSTER_ENV" "${keys[@]}"
}
save_notify() { save_env "$NOTIFY_ENV" MAX_BOT_TOKEN MAX_CHAT_ID MONITOR_URL MAX_RULE MAX_ADMINS MAX_CHATS MAX_QUIET MAX_WATCH MAX_HOOK WEB_ON WEB_MAXAPP WEB_HOST; }
save_relay() { save_env "$RELAY_ENV" RELAY_HOST RELAY_PORT RELAY_USER RELAY_PASS RELAY_SPF BACKUP_MX; }
save_ddns() { save_env "$DDNS_ENV" REGRU_USER REGRU_PASS; }
save_backup() {
  save_env "$BACKUP_ENV" S3_ENDPOINT S3_REGION S3_BUCKET S3_PREFIX S3_ACCESS_KEY \
    S3_SECRET_KEY BACKUP_KEY BACKUP_KEEP BACKUP_KEEP_WEEKLY BACKUP_KEEP_MONTHLY BACKUP_TIME
}

gen_password() {
  local p=""
  while [[ ${#p} -lt 20 ]]; do p+=$(openssl rand -base64 48 | tr -dc 'A-Za-z0-9'); done
  printf '%s' "${p:0:20}"
}

# Пароль есть в базах утечек? Проверка по k-анонимности (Have I Been Pwned):
# на сервис уходят только первые 5 знаков SHA-1 пароля, сам пароль и его хеш —
# нет. Нет связи или проверка выключена (PWNED_CHECK=0) — считаем, что не найден.
# 0 — найден (печатает, сколько раз), 1 — не найден или проверить не удалось.
pass_pwned() {
  [[ "${PWNED_CHECK:-1}" == 1 && -n "$1" ]] || return 1
  local h pre suf n
  h=$(printf '%s' "$1" | sha1sum 2>/dev/null | awk '{print toupper($1)}')
  [[ ${#h} == 40 ]] || return 1
  pre="${h:0:5}"; suf="${h:5}"
  n=$(curl -fsS -m 4 -H "Add-Padding: true" -A "js-mail" "https://api.pwnedpasswords.com/range/$pre" 2>/dev/null \
    | tr -d '\r' | awk -F: -v s="$suf" '$1 == s {print $2; exit}') || return 1
  [[ "$n" =~ ^[0-9]+$ ]] && (( n > 0 )) || return 1
  printf '%s' "$n"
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

# Все почтовые домены: основной первым, затем дополнительные (по одному в строке)
mail_domains() {
  local d
  [[ -n "$MAIL_DOMAIN" ]] && printf '%s\n' "$MAIL_DOMAIN"
  for d in $EXTRA_DOMAINS; do
    [[ "$d" != "$MAIL_DOMAIN" ]] && printf '%s\n' "$d"
  done
  return 0
}

is_mail_domain() { grep -qxF -- "$1" < <(mail_domains); }

# Строка для YAML внутри compose ($ экранируется как $$)
yaml_q() {
  local s="${1//\$/\$\$}"
  jq -Rn --arg v "$s" '$v'
}

