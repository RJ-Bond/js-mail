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
JS_VERSION="1.33.0"
# При форке замените RJ-Bond на свой ник GitHub. Можно переопределить переменной окружения
# или строкой GITHUB_REPO_URL=... в /opt/js-mail/cluster.env
DEFAULT_REPO_URL="https://raw.githubusercontent.com/RJ-Bond/js-mail/main/install.sh"

BASE_DIR="/opt/js-mail"
SELF_PATH="$BASE_DIR/install.sh"
LINK_PATH="/usr/local/bin/js-mail"
CLUSTER_ENV="$BASE_DIR/cluster.env"
NOTIFY_ENV="$BASE_DIR/notify.env"
BACKUP_ENV="$BASE_DIR/backup.env"
# SMTP-релей для исходящей почты и автообновление DNS в reg.ru
RELAY_ENV="$BASE_DIR/relay.env"
DDNS_ENV="$BASE_DIR/ddns.env"
# Последний IP, успешно записанный в DNS reg.ru
DDNS_STATE="$BASE_DIR/ddns-ip"
# Зоны DNS почтовых доменов из Stalwart (<домен>.zone) и файлы для импорта (import-<зона>.zone)
DNS_DIR="$BASE_DIR/dns"
# Файлы версий до 1.2 (удаляются при обновлении)
LEGACY_DNS_FILES=("$BASE_DIR/dns-zone.txt" "$BASE_DIR/dns-import.zone")
HEALTH_STATE="$BASE_DIR/health.state"
# Итог последней проверки для шапки меню: "время число_проблем очередь<TAB>первая проблема"
HEALTH_LAST="$BASE_DIR/health-last"
# Последняя версия js-mail на GitHub: "время_проверки версия"
LATEST_STATE="$BASE_DIR/latest-version"
BACKUP_CHECK_STATE="$BASE_DIR/last-backup-check"
INSTALL_LOG="/var/log/js-mail-install.log"
FW_SCRIPT="/usr/local/sbin/js-mail-docker-fw"
FW_UNIT="/etc/systemd/system/js-mail-docker-fw.service"
LOCK_FILE="/run/js-mail.lock"

NPM_DIR="/opt/npm"
STALWART_DIR="/opt/stalwart"
AIO_DIR="/opt/nextcloud-aio"

# Тег "2" — последние версии ветки 2.x; защищает от несовместимого перехода на v3
NPM_IMAGE="jc21/nginx-proxy-manager:2"
STALWART_IMAGE="stalwartlabs/stalwart:v1"
STALWART_CLI_IMAGE="ghcr.io/stalwartlabs/cli:2"
AIO_IMAGE="ghcr.io/nextcloud-releases/all-in-one:latest"
IMAPSYNC_IMAGE="gilleslamiral/imapsync:latest"

# Локальные теги образов, к которым откатывается «js-mail rollback»
ROLLBACK_NPM="js-mail-rollback:npm"
ROLLBACK_STALWART="js-mail-rollback:stalwart"

# Порты, которые снаружи могут достучаться до контейнеров (остальное режет js-mail-docker-fw)
PUBLIC_CONTAINER_PORTS="80 443 25 465 587 993 4190 8080 3478"
# UDP-порты контейнеров (3478 — звонки Nextcloud Talk)
PUBLIC_UDP_PORTS="3478"

NPM_API="http://127.0.0.1:81/api"
MAX_API="${JS_MAX_API:-https://platform-api2.max.ru}"

# SHA-256 отпечаток корневого сертификата Минцифры (Russian Trusted Root CA)
RU_ROOT_FP="D2:6D:2D:02:31:B7:C3:9F:92:CC:73:85:12:BA:54:10:35:19:E4:40:5D:68:B5:BD:70:3E:97:88:CA:8E:CF:31"
RU_ROOT_URL="https://gu-st.ru/content/lending/russian_trusted_root_ca_pem.crt"
RU_SUB_URL="https://gu-st.ru/content/lending/russian_trusted_sub_ca_pem.crt"

# Переменные, которые можно передать через окружение (приоритетнее файлов .env)
ENV_KEYS=(NC_DOMAIN MAIL_DOMAIN MAIL_HOSTNAME NPM_DOMAIN ADMIN_EMAIL ADMIN_PASSWORD
  EXTRA_DOMAINS APACHE_IP_BINDING GITHUB_REPO_URL MAX_BOT_TOKEN MAX_CHAT_ID
  S3_ENDPOINT S3_REGION S3_BUCKET S3_PREFIX S3_ACCESS_KEY S3_SECRET_KEY
  BACKUP_KEY BACKUP_KEEP BACKUP_KEEP_WEEKLY BACKUP_KEEP_MONTHLY BACKUP_TIME
  RELAY_HOST RELAY_PORT RELAY_USER RELAY_PASS RELAY_SPF REGRU_USER REGRU_PASS MONITOR_URL)
declare -A ENV_OVERRIDE=()
for _k in "${ENV_KEYS[@]}"; do
  if [[ -n "${!_k:-}" ]]; then ENV_OVERRIDE[$_k]="${!_k}"; fi
done
unset _k

PUBLIC_IP_CACHE=""
# Почтовые домены, удалённые из Stalwart в этом запуске (их прокси-хосты убирает setup_npm)
REMOVED_DOMAINS=""

# ============================================================================
# Вывод и ввод
# ============================================================================
if [[ -t 1 ]]; then
  C_R=$'\e[31m'; C_G=$'\e[32m'; C_Y=$'\e[33m'; C_C=$'\e[36m'; C_B=$'\e[1m'; C_0=$'\e[0m'
else
  C_R=""; C_G=""; C_Y=""; C_C=""; C_B=""; C_0=""
fi

log()  { printf ' %s›%s %s\n' "$C_C" "$C_0" "$*"; }
ok()   { printf ' %s✔%s %s\n' "$C_G" "$C_0" "$*"; }
warn() { printf ' %s⚠%s %s\n' "$C_Y" "$C_0" "$*" >&2; }
err()  { printf ' %s✖%s %s\n' "$C_R" "$C_0" "$*" >&2; }
die()  { err "$*"; exit 1; }

# Шаги долгих операций: «[3/8] Stalwart», время каждого шага и итог
STEP_N=0; STEP_TOTAL=0; STEP_T0=0; STEP_START=0
dur() {
  local t="${1:-0}"
  if (( t < 60 )); then printf '%d с' "$t"; else printf '%d мин %d с' "$(( t / 60 ))" "$(( t % 60 ))"; fi
}
steps_begin() { STEP_TOTAL="$1"; STEP_N=0; STEP_T0=0; STEP_START=$(date +%s); }
step_took() {
  local now
  now=$(date +%s)
  if (( STEP_T0 > 0 && now - STEP_T0 >= 3 )); then printf '   %s⏱ %s%s\n' "${C_D:-}" "$(dur $(( now - STEP_T0 )))" "$C_0"; fi
  STEP_T0=$now
}
step() {
  local n=""
  step_took
  if (( STEP_TOTAL > 0 )); then
    STEP_N=$(( STEP_N + 1 ))
    (( STEP_N <= STEP_TOTAL )) || STEP_TOTAL=$STEP_N
    n="[$STEP_N/$STEP_TOTAL] "
  fi
  printf '\n%s▶%s %s%s%s%s\n' "$C_C" "$C_0" "$C_B" "$n" "$*" "$C_0"
  # Задание из мини-приложения: шаг виден там же
  [[ -z "${JS_JOB_STEP:-}" ]] || printf '%s\t%s\t%s\n' "${STEP_N:-0}" "${STEP_TOTAL:-0}" "$*" >"$JS_JOB_STEP" 2>/dev/null || true
}
steps_end() {
  step_took
  if (( STEP_START > 0 )); then ok "${1:-Готово} за $(dur $(( $(date +%s) - STEP_START )))."; fi
  STEP_TOTAL=0; STEP_T0=0; STEP_START=0
}

# Красная рамка перед необратимым действием: danger "Заголовок" "строка"...
danger() {
  local t="$1" l
  shift
  printf '\n%s┌──────────────────────────────────────────────────────────────────┐%s\n' "$C_R" "$C_0"
  printf '%s│%s %s⛔ %s%s\e[68G%s│%s\n' "$C_R" "$C_0" "$C_R$C_B" "$t" "$C_0" "$C_R" "$C_0"
  for l in "$@"; do printf '%s│%s   %s\e[68G%s│%s\n' "$C_R" "$C_0" "$l" "$C_R" "$C_0"; done
  printf '%s└──────────────────────────────────────────────────────────────────┘%s\n' "$C_R" "$C_0"
}

# Простой режим для консоли без эмодзи (текстовая консоль Linux: TERM=linux) или JS_THEME=plain:
# весь вывод проходит через фильтр, который заменяет эмодзи и редкие символы на ASCII.
JS_PLAIN=0
PLAIN_PL='use utf8; $|=1; binmode STDOUT;
my %m = ("✔"=>"+","✖"=>"x","⚠"=>"!","●"=>"*","○"=>"o","★"=>"*","→"=>"->","←"=>"<-","━"=>"=","…"=>"...",
  "›"=>">","▶"=>">","✅"=>"[+]","❌"=>"[x]","⬜"=>"[ ]","—"=>"-","–"=>"-","⏱"=>"t","⛔"=>"!!","✗"=>"x","┌"=>"+","┐"=>"+","└"=>"+","┘"=>"+","│"=>"|","─"=>"-");
my $re = join("|", map { quotemeta } sort { length($b) <=> length($a) } keys %m);
my $r = "";
while (sysread(STDIN, my $b, 8192)) {
  $r .= $b; my $cut = length($r);
  for my $i (1 .. 3) { last if $i > length($r); my $c = ord(substr($r, -$i, 1));
    if (($c & 0xC0) == 0xC0) { my $need = $c >= 0xF0 ? 4 : $c >= 0xE0 ? 3 : 2; $cut = length($r) - $i if $need > $i; last }
    last if ($c & 0x80) == 0 }
  my $s = substr($r, 0, $cut); $r = substr($r, $cut);
  utf8::decode($s); $s =~ s/($re)/$m{$1}/g;
  $s =~ s/[\x{1F000}-\x{1FAFF}\x{2600}-\x{27BF}\x{2B00}-\x{2BFF}\x{2300}-\x{23FF}\x{2190}-\x{21FF}\x{2800}-\x{28FF}\x{FE0F}\x{200D}]//g;
  utf8::encode($s); print $s }'
PLAIN_PID=""
theme_detect() {
  local t="${JS_THEME:-}"
  [[ -n "$t" || ! -r "$BASE_DIR/theme" ]] || t=$(<"$BASE_DIR/theme")
  case "${t:-auto}" in
    plain) JS_PLAIN=1 ;;
    color) JS_PLAIN=0 ;;
    *) if [[ "${TERM:-}" == "linux" ]]; then JS_PLAIN=1; fi ;;
  esac
}
plain_filter_on() {
  (( JS_PLAIN )) && [[ -t 1 && -z "$PLAIN_PID" ]] || return 0
  command -v perl >/dev/null 2>&1 || return 0
  exec 7>&1 8>&2
  exec > >(perl -e "$PLAIN_PL") 2>&1
  PLAIN_PID=$!
  trap plain_filter_off EXIT
}
plain_filter_off() {
  [[ -n "$PLAIN_PID" ]] || return 0
  exec 1>&7 2>&8 7>&- 8>&-
  wait "$PLAIN_PID" 2>/dev/null || true
  PLAIN_PID=""
}

# Индикатор хода: spin_start "текст" … spin_stop (только в терминале)
SPIN_PID=""
spin_start() {
  spin_stop
  [[ -t 1 ]] || [[ -n "$PLAIN_PID" ]] || return 0
  has_tty || return 0
  local frames='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏' text="$1"
  (( JS_PLAIN )) && frames='|/-\'
  (( JS_PLAIN )) && text="${text//…/...}"
  ( trap 'exit 0' TERM
    while :; do
      for (( i = 0; i < ${#frames}; i++ )); do
        printf '\r\e[K  %s%s%s %s' "$C_C" "${frames:i:1}" "$C_0" "$text" >/dev/tty; sleep 0.1
      done
    done ) 2>/dev/null &
  SPIN_PID=$!
}
spin_stop() {
  [[ -n "$SPIN_PID" ]] || return 0
  kill "$SPIN_PID" 2>/dev/null || true
  wait "$SPIN_PID" 2>/dev/null || true
  SPIN_PID=""
  printf '\r\e[K' >/dev/tty 2>/dev/null || true
}

has_tty() { { : </dev/tty; } 2>/dev/null; }

# ask ПЕРЕМЕННАЯ "Вопрос" ["значение по умолчанию"]
ask() {
  local __var="$1" __prompt="$2" __def="${3:-}" __ans=""
  has_tty || die "Нет терминала для ввода: «$__prompt». Передайте значение переменной окружения."
  if [[ -n "$__def" ]]; then __prompt="$__prompt [$__def]"; fi
  read -r -p "$__prompt: " __ans </dev/tty || die "Ввод прерван."
  printf -v "$__var" '%s' "${__ans:-$__def}"
}

# Ввод пароля или ключа (виден на экране); пустой ответ оставляет прежнее значение
ask_secret() {
  local __var="$1" __prompt="$2" __def="${3:-}" __ans=""
  has_tty || die "Нет терминала для ввода: «$__prompt». Передайте значение переменной окружения."
  if [[ -n "$__def" ]]; then __prompt="$__prompt [Enter — оставить прежнее]"; fi
  printf '%s   (вставить — правой кнопкой мыши, Shift+Insert или Ctrl+Shift+V)%s\n' "$C_D" "$C_0" >/dev/tty
  read -r -p "$__prompt: " __ans </dev/tty || die "Ввод прерван."
  # Маркеры вставки (\e[200~ … \e[201~), если терминал их прислал
  __ans="${__ans//$'\e[200~'/}"; __ans="${__ans//$'\e[201~'/}"
  # Убираем случайные пробелы и переводы строк по краям вставленного текста
  __ans="${__ans#"${__ans%%[![:space:]]*}"}"
  __ans="${__ans%"${__ans##*[![:space:]]}"}"
  if [[ -n "$__ans" ]]; then
    printf ' ✔ получено %d симв. (…%s)\n' "${#__ans}" "${__ans: -4}" >/dev/tty
  fi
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
  : "${NC_DOMAIN:=}" "${MAIL_DOMAIN:=}" "${MAIL_HOSTNAME:=}" "${NPM_DOMAIN:=}"
  : "${ADMIN_EMAIL:=}" "${ADMIN_PASSWORD:=}" "${STALWART_ADMIN_USER:=}" "${STALWART_INIT_PASS:=}"
  : "${STALWART_API_KEY:=}" "${EXTRA_DOMAINS:=}" "${PREV_MAIL_DOMAIN:=}"
  : "${APACHE_IP_BINDING:=127.0.0.1}" "${GITHUB_REPO_URL:=$DEFAULT_REPO_URL}"
  : "${MAX_BOT_TOKEN:=}" "${MAX_CHAT_ID:=}" "${MAX_RULE:=24}"
  : "${MAX_ADMINS:=}" "${MAX_CHATS:=}" "${MAX_QUIET=23-8}" "${MAX_WATCH:=}" "${MAX_HOOK:=0}"
  : "${WEB_ON=}" "${WEB_MAXAPP:=0}"
  : "${S3_ENDPOINT:=}" "${S3_REGION:=}" "${S3_BUCKET:=}" "${S3_PREFIX:=js-mail}"
  : "${S3_ACCESS_KEY:=}" "${S3_SECRET_KEY:=}"
  : "${BACKUP_KEY:=}" "${BACKUP_KEEP:=7}" "${BACKUP_KEEP_WEEKLY:=4}" "${BACKUP_KEEP_MONTHLY:=6}"
  : "${BACKUP_TIME:=03:30}"
  : "${RELAY_HOST:=}" "${RELAY_PORT:=587}" "${RELAY_USER:=}" "${RELAY_PASS:=}" "${RELAY_SPF:=}"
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
  local keys=(NC_DOMAIN MAIL_DOMAIN MAIL_HOSTNAME NPM_DOMAIN ADMIN_EMAIL ADMIN_PASSWORD
    EXTRA_DOMAINS PREV_MAIL_DOMAIN
    STALWART_ADMIN_USER STALWART_INIT_PASS STALWART_API_KEY APACHE_IP_BINDING)
  # Шаблонный URL не сохраняем, иначе он перекрыл бы настоящий после self-update
  if [[ "$GITHUB_REPO_URL" != *"<USER>"* ]]; then keys+=(GITHUB_REPO_URL); fi
  save_env "$CLUSTER_ENV" "${keys[@]}"
}
save_notify() { save_env "$NOTIFY_ENV" MAX_BOT_TOKEN MAX_CHAT_ID MONITOR_URL MAX_RULE MAX_ADMINS MAX_CHATS MAX_QUIET MAX_WATCH MAX_HOOK WEB_ON WEB_MAXAPP; }
save_relay() { save_env "$RELAY_ENV" RELAY_HOST RELAY_PORT RELAY_USER RELAY_PASS RELAY_SPF; }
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

# ============================================================================
# Самоустановка: /opt/js-mail/install.sh и команда js-mail
# ============================================================================
# Адрес скрипта, привязанный к последнему коммиту: raw.githubusercontent.com кэширует
# файл по ветке до 5 минут, а ссылка на конкретный коммит всегда свежая.
# Если API GitHub недоступен или адрес не с GitHub — возвращает адрес как есть.
script_fresh_url() {
  local url="$GITHUB_REPO_URL" owner repo branch path sha
  if [[ "$url" =~ ^https://raw\.githubusercontent\.com/([^/]+)/([^/]+)/([^/]+)/(.+)$ ]]; then
    owner="${BASH_REMATCH[1]}"; repo="${BASH_REMATCH[2]}"; branch="${BASH_REMATCH[3]}"; path="${BASH_REMATCH[4]}"
    sha=$(curl -fsSL -m 10 -H 'Accept: application/vnd.github.sha' \
      "https://api.github.com/repos/$owner/$repo/commits/$branch" 2>/dev/null || true)
    if [[ "$sha" =~ ^[0-9a-f]{40}$ ]]; then
      printf 'https://raw.githubusercontent.com/%s/%s/%s/%s' "$owner" "$repo" "$sha" "$path"
      return 0
    fi
  fi
  printf '%s' "$url"
}

DL_URL=""
download_script() {
  local dest="$1" url
  [[ "$GITHUB_REPO_URL" != *"<USER>"* ]] \
    || { err "GITHUB_REPO_URL не настроен: замените <USER> на ник GitHub (в скрипте или в $CLUSTER_ENV)."; return 1; }
  url=$(script_fresh_url)
  DL_URL="$url"
  curl -fsSL -m 60 "$url" -o "$dest" || { err "Не удалось скачать $url"; return 1; }
  grep -q '^# JS-MAIL-SCRIPT' "$dest" || { err "Скачанный файл не похож на js-mail."; return 1; }
  bash -n "$dest" || { err "Скачанный скрипт содержит синтаксические ошибки."; return 1; }
}

ensure_self_installed() {
  local src="${BASH_SOURCE[0]:-}" tmp
  mkdir -p "$BASE_DIR"
  chmod 750 "$BASE_DIR"
  if [[ -n "$src" && -f "$src" ]] && grep -q '^# JS-MAIL-SCRIPT' "$src" 2>/dev/null; then
    if [[ "$(readlink -f "$src")" != "$(readlink -f "$SELF_PATH" 2>/dev/null || true)" ]]; then
      # Старая копия (например, ~/install.sh) не должна откатывать установленную новую версию
      local inst_v
      inst_v=$(sed -n 's/^JS_VERSION="\([0-9][0-9.]*\)".*/\1/p' "$SELF_PATH" 2>/dev/null | head -n 1 || true)
      if [[ -n "$inst_v" ]] && version_gt "$inst_v" "$JS_VERSION"; then
        warn "Запущена старая копия скрипта: $src (версия $JS_VERSION). Установлена $inst_v — запускаю её."
        note "Старый файл можно удалить: rm $src   Дальше запускайте просто: sudo js-mail"
        exec "$SELF_PATH" "$@"
      fi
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
    rclone restic tar zstd netcat-openbsd logrotate unattended-upgrades apt-listchanges \
    cron procps iproute2 iptables util-linux sudo wget qrencode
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
  if [[ -f "$AIO_READY_FLAG" ]]; then setup_nextcloud_fail2ban || true; fi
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

# Исходящий порт 25: «open», «blocked» или «intercepted ПРИВЕТСТВИЕ» — соединение
# устанавливается, но отвечает не почтовый сервер Google/Mail.ru, а прокси провайдера.
port25_status() {
  local pair host want ip banner
  for pair in "gmail-smtp-in.l.google.com|google" "mxs.mail.ru|mail.ru"; do
    host="${pair%%|*}"; want="${pair#*|}"
    ip=$(getent ahostsv4 "$host" 2>/dev/null | awk 'NR == 1 { print $1 }')
    [[ -n "$ip" ]] || continue
    banner=$(timeout 12 bash -c 'exec 3<>"/dev/tcp/$1/25" && IFS= read -r -t 10 l <&3 && printf "%s" "$l"' _ "$ip" 2>/dev/null || true)
    banner="${banner%$'\r'}"
    [[ -n "$banner" ]] || continue
    if [[ "$banner" == 220* && "${banner,,}" == *"$want"* ]]; then echo open; else echo "intercepted ${banner:0:80}"; fi
    return 0
  done
  echo blocked
}

relay_configured() { [[ -n "$RELAY_HOST" ]]; }

# SPF почтовых доменов: свой сервер (mx) и, если есть, SMTP-релей
spf_value() { printf 'v=spf1 mx%s -all' "${RELAY_SPF:+ include:$RELAY_SPF}"; }

check_port25() {
  step "Проверка исходящего порта 25"
  local st
  st=$(port25_status)
  if relay_configured; then
    ok "Исходящая почта идёт через SMTP-релей $RELAY_HOST:$RELAY_PORT (порт 25 не нужен)."
    return 0
  fi
  case "$st" in
    open) ok "Исходящий порт 25 открыт." ;;
    intercepted*)
      warn "Порт 25 перехватывает провайдер (отвечает «${st#intercepted }») — письма могут не доходить."
      warn "  Попросите провайдера снять ограничение или настройте релей: js-mail relay" ;;
    *)
      warn "Исходящий порт 25 закрыт — письма не будут уходить."
      warn "  Попросите хостера/провайдера открыть порт 25 или настройте SMTP-релей: js-mail relay" ;;
  esac
}

# Журнал systemd не больше 500 МБ (логи контейнеров Docker ограничены в setup_docker)
setup_journald() {
  local f=/etc/systemd/journald.conf.d/js-mail.conf want
  want=$'# Создано js-mail\n[Journal]\nSystemMaxUse=500M\nSystemKeepFree=1G\nMaxRetentionSec=1month'
  mkdir -p /etc/systemd/journald.conf.d
  if [[ "$(cat "$f" 2>/dev/null || true)" != "$want" ]]; then
    printf '%s\n' "$want" >"$f"
    chmod 644 "$f"
    systemctl restart systemd-journald >/dev/null 2>&1 || true
    ok "Журнал systemd ограничен 500 МБ."
  fi
}

prepare_system() {
  install_packages
  setup_hostname
  setup_guest_agent
  setup_swap
  setup_auto_updates
  setup_sysctl
  install_ru_ca
  setup_fail2ban
  setup_logrotate
  setup_journald
  setup_cron_jobs
  check_port25
}

# Спам-фильтр учится на переносах в «Спам» и обратно; на небольшом сервере 100 примеров
# каждого вида (по умолчанию) набираются месяцами — начинаем обучение с 30
st_spam_threshold() {
  if [[ "$(st_cli get spamclassifier --json 2>/dev/null | jq -r '.minSpamSamples // empty' 2>/dev/null)" == "100" ]]; then
    st_cli update spamclassifier --field minSpamSamples=30 --field minHamSamples=30 >/dev/null 2>&1 || true
  fi
}

# После self-update: новая версия донастраивает сервер — задания cron, служба бота,
# лёгкие настройки Stalwart (без переустановки контейнеров)
do_post_update() {
  setup_logrotate >/dev/null 2>&1 || true
  docker_dns_guard >/dev/null 2>&1 || true
  setup_cron_jobs
  if container_running stalwart-mail; then st_spam_threshold; postmaster_ensure; fi
  web_sync >/dev/null 2>&1 || true
  web_autoenable >/dev/null 2>&1 || true
  # QR-коды приглашений в панели
  command -v qrencode >/dev/null 2>&1 || timeout 300 apt-get install -y qrencode >/dev/null 2>&1 || true
}

setup_cron_jobs() {
  cat >/etc/cron.d/js-mail <<'EOF'
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
*/30 * * * * root /usr/local/bin/js-mail health --cron >> /var/log/js-mail-health.log 2>&1
@reboot root sleep 240; /usr/local/bin/js-mail health --cron >> /var/log/js-mail-health.log 2>&1
17 4 * * * root /usr/local/bin/js-mail sync-certs >> /var/log/js-mail-certs.log 2>&1
0 9 * * 1 root /usr/local/bin/js-mail report >> /var/log/js-mail-report.log 2>&1
10 6 * * 0 root /usr/local/bin/js-mail test-send --auto >> /var/log/js-mail-testsend.log 2>&1
5 9 * * 1 root /usr/local/bin/js-mail dmarc --cron >> /var/log/js-mail-report.log 2>&1
10 9 1 * * root /usr/local/bin/js-mail report month >> /var/log/js-mail-report.log 2>&1
EOF
  chmod 644 /etc/cron.d/js-mail
  systemctl enable --now cron >/dev/null 2>&1 || warn "Не удалось включить cron."
  bot_sync
  echo "$JS_VERSION" >"$BASE_DIR/setup-version"
}

# Обновились старой версией self-update (она не донастраивает сервер) — донастраиваем
# при первом запуске новой версии: из меню, cron или вручную
post_update_check() {
  case "$1" in install|uninstall|post-update|bot|web|copy-run|restore|help) return 0 ;; esac
  [[ -f /etc/cron.d/js-mail && "$(cat "$BASE_DIR/setup-version" 2>/dev/null)" != "$JS_VERSION" ]] || return 0
  ( do_post_update ) >/dev/null 2>&1 || true
}

# --- Порты -------------------------------------------------------------------
# Порты, которые должны быть доступны из интернета: "протокол порт обязательность назначение"
PORT_TABLE=(
  "TCP|80|1|сайты и выпуск сертификатов Let's Encrypt"
  "TCP|443|1|Nextcloud, админка почты, NPM (HTTPS)"
  "TCP|25|1|приём почты от других почтовых серверов"
  "TCP|465|1|отправка почты из программ (SSL/TLS)"
  "TCP|587|0|отправка почты из программ (STARTTLS)"
  "TCP|993|1|IMAP — чтение почты в программах"
  "TCP|4190|0|фильтры и автоответы (ManageSieve)"
  "TCP|8080|0|мастер Nextcloud AIO — только на время настройки"
  "TCP+UDP|3478|0|звонки Nextcloud Talk (если включены)"
)

# Локальный IPv4 сервера (через который он ходит в интернет)
local_ipv4() {
  ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p' | head -n 1 || true
}

# Сервер за роутером (NAT): внешнего IP нет на сетевых интерфейсах
behind_nat() {
  local ip
  ip=$(public_ip)
  [[ "$ip" =~ ^[0-9.]+$ ]] || return 1
  ! grep -qF " $ip/" < <(ip -4 -o addr show 2>/dev/null)
}

# MAC-адрес интерфейса, через который сервер выходит в интернет
local_mac() {
  local dev
  dev=$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* dev \([^ ]*\).*/\1/p' | head -n 1 || true)
  [[ -n "$dev" && -r "/sys/class/net/$dev/address" ]] && cat "/sys/class/net/$dev/address"
  return 0
}

print_ports_table() {
  local row proto port req what mark lip nat=0 target
  lip=$(local_ipv4)
  if behind_nat; then nat=1; fi
  if [[ $nat -eq 1 ]]; then
    printf '   %s🏠 Сервер за роутером — нужен проброс портов%s\n' "$C_Y" "$C_0"
    kv "🌍" "Внешний IP" "$(public_ip)  (адрес роутера в интернете)"
    kv "🎯" "Куда" "${lip:-?}  ← внутренний IP этого сервера: его и указывайте на роутере"
    kv "🔖" "MAC сервера" "$(local_mac)"
    note "     Где на роутере: «Переадресация портов» / «Port forwarding» / «Виртуальные серверы» / «NAT»."
    note "     Закрепите за сервером IP ${lip:-} по MAC-адресу («Резервирование DHCP», «Статический IP»),"
    note "     иначе после перезагрузки роутер может выдать другой адрес и проброс перестанет работать."
    note "     Внешний и внутренний порт одинаковые; протокол — как в таблице (TCP+UDP = оба или «Все»)."
    note "     Чтобы сайты и почта по домену открывались и из домашней сети, на роутере нужен hairpin NAT"
    note "     (NAT loopback). Готовые команды для MikroTik: js-mail ports mikrotik"
  else
    note "Внешний IP назначен самому серверу — роутер не нужен, порты уже открыты в UFW."
    note "Если у хостера есть свой фаервол («Группы безопасности», «Firewall») — откройте там:"
  fi
  local col=""
  if [[ $nat -eq 1 ]]; then col="Пробросить на           "; fi
  printf '   %s    Протокол  Порт   %sНазначение%s\n' "$C_D" "$col" "$C_0"
  for row in "${PORT_TABLE[@]}"; do
    IFS='|' read -r proto port req what <<<"$row"
    if [[ "$req" == "1" ]]; then mark="${C_R}●${C_0}"; else mark="${C_D}○${C_0}"; fi
    target=""
    if [[ $nat -eq 1 ]]; then target=$(printf '→ %-22s' "${lip:-?}:$port"); fi
    printf '   %s  %-8s  %s%-5s%s  %s%s\n' "$mark" "$proto" "$C_V" "$port" "$C_0" "$target" "$what"
  done
  note "● обязательно   ○ по желанию"
  note "⚠️  Порт 25 часто закрыт у домашних провайдеров и у некоторых хостеров (уточните в поддержке)."
}

# Локальная сеть сервера в виде 192.168.88.0/24
local_subnet() {
  local lip cidr n pfx mask
  lip=$(local_ipv4)
  cidr=$(ip -4 -o addr show 2>/dev/null | awk -v ip="$lip" '{ split($4, x, "/"); if (x[1] == ip) { print $4; exit } }')
  [[ "$cidr" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)\.([0-9]+)/([0-9]+)$ ]] || return 0
  n=$(( (${BASH_REMATCH[1]} << 24) | (${BASH_REMATCH[2]} << 16) | (${BASH_REMATCH[3]} << 8) | ${BASH_REMATCH[4]} ))
  pfx=${BASH_REMATCH[5]}
  mask=$(( pfx == 0 ? 0 : (0xFFFFFFFF << (32 - pfx)) & 0xFFFFFFFF ))
  n=$(( n & mask ))
  printf '%d.%d.%d.%d/%d' $(( n >> 24 & 255 )) $(( n >> 16 & 255 )) $(( n >> 8 & 255 )) $(( n & 255 )) "$pfx"
}

# Готовые команды для роутера MikroTik (RouterOS 7, Terminal / New Terminal)
print_mikrotik() {
  local pub lip lan tcp udp mac
  pub=$(public_ip); lip=$(local_ipv4); lan=$(local_subnet); mac=$(local_mac)
  tcp=$(public_tcp_ports | tr ' ' ',')
  udp=$(printf '%s' "$PUBLIC_UDP_PORTS" | tr ' ' ',')
  [[ -n "$lip" && -n "$lan" && "$pub" =~ ^[0-9.]+$ ]] || return 0
  hdr "🧰 MIKROTIK: ГОТОВЫЕ КОМАНДЫ"
  note "Winbox / WebFig → New Terminal: вставьте нужные блоки целиком."
  note "Если проброс уже настроен вручную — блок 1 пропустите, нужен только блок 2."
  printf '\n   %s1. Проброс портов из интернета на сервер%s\n' "$C_B" "$C_0"
  printf '%s/ip firewall nat add chain=dstnat in-interface-list=WAN protocol=tcp dst-port=%s action=dst-nat to-addresses=%s comment="js-mail"\n' "$C_V" "$tcp" "$lip"
  printf '/ip firewall nat add chain=dstnat in-interface-list=WAN protocol=udp dst-port=%s action=dst-nat to-addresses=%s comment="js-mail"%s\n' "$udp" "$lip" "$C_0"
  printf '\n   %s2. Hairpin NAT — чтобы из домашней сети (Wi-Fi) работали почта и сайты по домену%s\n' "$C_B" "$C_0"
  printf '%s/ip firewall nat add chain=dstnat src-address=%s dst-address=%s protocol=tcp dst-port=%s action=dst-nat to-addresses=%s comment="js-mail hairpin"\n' "$C_V" "$lan" "$pub" "$tcp" "$lip"
  printf '/ip firewall nat add chain=srcnat src-address=%s dst-address=%s protocol=tcp dst-port=%s action=masquerade comment="js-mail hairpin"%s\n' "$lan" "$lip" "$tcp" "$C_0"
  note "Для WireGuard повторите обе строки блока 2, заменив $lan на подсеть WireGuard"
  note "(её показывает /ip address print — строка с интерфейсом wireguard)."
  note "⚠️  Если внешний IP $pub сменится — обновите его в первой строке блока 2:"
  note "    /ip firewall nat set [find comment=\"js-mail hairpin\" chain=dstnat] dst-address=НОВЫЙ_IP"
  printf '\n   %s3. Закрепить IP %s за сервером%s\n' "$C_B" "$lip" "$C_0"
  if [[ -n "$mac" ]]; then
    printf '%s/ip dhcp-server lease make-static [find mac-address="%s"]%s\n' "$C_V" "${mac^^}" "$C_0"
  fi
  note "Проверить: /ip firewall nat print stats  — счётчики правил js-mail растут при подключениях."
}

do_ports() {
  if [[ "${1:-}" == "mikrotik" ]]; then print_mikrotik; return 0; fi
  hdr "🔌 ПОРТЫ"
  print_ports_table
  if behind_nat && has_tty && [[ -z "${1:-}" ]] && confirm "У вас роутер MikroTik? Показать готовые команды для него?"; then
    print_mikrotik
  fi
}

# ============================================================================
# Docker и UFW
# ============================================================================
# DNS для контейнеров. Docker запоминает DNS из /etc/resolv.conf в момент запуска контейнера.
# Если при загрузке Docker стартовал раньше, чем DHCP выдал DNS (интерфейс «allow-hotplug»
# не задерживает загрузку), контейнеры получают 127.0.0.1, где никто не отвечает, — почта
# не находит серверы получателей («DNS resolution error … Server Failure»), пока контейнер
# не перезапустят. Поэтому Docker ждёт DNS при загрузке, а проверка здоровья лечит застрявшие.
host_dns_ready() { awk '$1 == "nameserver" && $2 !~ /^(127\.0\.0\.1|::1)$/ { f = 1 } END { exit !f }' /etc/resolv.conf 2>/dev/null; }

docker_dns_guard() {
  local sc=/usr/local/sbin/js-mail-wait-dns dd=/etc/systemd/system/docker.service.d new
  new=$(cat <<'EOF'
#!/bin/sh
# js-mail: Docker ждёт DNS от DHCP (до 90 с), иначе контейнеры останутся без DNS до перезапуска
i=0
while [ $i -lt 90 ]; do
  awk '$1 == "nameserver" && $2 !~ /^(127\.0\.0\.1|::1)$/ { f = 1 } END { exit !f }' /etc/resolv.conf 2>/dev/null && exit 0
  sleep 1; i=$((i + 1))
done
echo "js-mail: DNS за 90 с не появился, Docker запускается без него" >&2
exit 0
EOF
)
  [[ "$(cat "$sc" 2>/dev/null)" == "$new" ]] || { printf '%s\n' "$new" >"$sc"; chmod 755 "$sc"; }
  mkdir -p "$dd"
  new=$'[Unit]\nAfter=network-online.target\n\n[Service]\nExecStartPre=-'"$sc"
  if [[ "$(cat "$dd/js-mail-dns.conf" 2>/dev/null)" != "$new" ]]; then
    printf '%s\n' "$new" >"$dd/js-mail-dns.conf"
    systemctl daemon-reload >/dev/null 2>&1 || true
  fi
}

# Работающие контейнеры, у которых DNS застрял на 127.0.0.1 / ::1 (а у сервера DNS уже есть)
docker_dns_stale() {
  host_dns_ready || return 0
  local c f
  for c in $(docker ps --format '{{.Names}}' 2>/dev/null); do
    f=$(docker inspect -f '{{.ResolvConfPath}}' "$c" 2>/dev/null) || continue
    [[ -r "$f" ]] && grep -q '^nameserver 127\.0\.0\.11' "$f" || continue
    grep -qE '^# ExtServers: \[host\((127\.0\.0\.1|::1)\)( host\((127\.0\.0\.1|::1)\))*\]' "$f" && echo "$c"
  done
}

# Перезапускает контейнеры с застрявшим DNS; печатает имена перезапущенных.
# Письма, которые копились в очереди, пока DNS не работал, отправляются сразу, а не через сутки.
docker_dns_fix() {
  local c out=()
  for c in $(docker_dns_stale); do
    docker restart -t 30 "$c" >/dev/null 2>&1 && out+=("$c")
  done
  if (( ${#out[@]} )); then
    [[ " ${out[*]} " != *" stalwart-mail "* ]] || sleep 10
    st_queue_retry >/dev/null 2>&1 || true
    echo "${out[*]}"
  fi
  return 0
}

# Повторить отправку всей очереди сейчас; печатает, сколько писем. Stalwart после неудач
# откладывает повтор всё дальше (до суток и больше) — после починки сети ждать незачем.
st_queue_retry() {
  local id n=0 now
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  for id in $(st_cli query queuedmessage --fields id --json 2>/dev/null | jq -r '.id // empty' 2>/dev/null); do
    [[ "$id" =~ ^[A-Za-z0-9]+$ ]] || continue
    st_cli update queuedmessage "$id" --field "nextRetry=$now" >/dev/null 2>&1 && n=$(( n + 1 ))
  done
  echo "$n"
}
# Сколько писем в очереди ждут из-за ошибки DNS
st_queue_dns_stuck() {
  st_cli query queuedmessage --fields id,recipients --json 2>/dev/null \
    | jq -r 'select([.recipients[]?.status.errorType // ""] | index("dnsError")) | .id' 2>/dev/null | grep -c . || true
}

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
  docker_dns_guard
  if [[ $changed -eq 1 ]]; then systemctl restart docker; else systemctl start docker; fi
  docker info >/dev/null 2>&1 || die "Docker не запустился: journalctl -u docker"
}

setup_firewall() {
  step "UFW"
  local p
  for p in $(ssh_ports) 22 $(public_tcp_ports); do
    ufw allow "${p}/tcp" >/dev/null || warn "ufw: не удалось открыть порт $p"
  done
  for p in $PUBLIC_UDP_PORTS; do
    ufw allow "${p}/udp" >/dev/null || warn "ufw: не удалось открыть порт $p/udp"
  done
  ufw --force enable >/dev/null || warn "Не удалось включить ufw."
  setup_docker_firewall
}

# Docker публикует порты в обход UFW. Цепочка JS-MAIL-DOCKER в DOCKER-USER
# пропускает к контейнерам снаружи только нужные порты; systemd-юнит
# восстанавливает правила после перезапуска Docker и перезагрузки.
setup_docker_firewall() {
  step "Защита портов Docker"
  cat >"$FW_SCRIPT" <<EOF
#!/bin/sh
# Создано js-mail. Разрешает внешний доступ к контейнерам только на порты: TCP $(public_tcp_ports); UDP ${PUBLIC_UDP_PORTS}
set -e
CHAIN=JS-MAIL-DOCKER
if [ "\${1:-}" = "stop" ]; then
  iptables -D DOCKER-USER -j \$CHAIN 2>/dev/null || true
  iptables -F \$CHAIN 2>/dev/null || true
  iptables -X \$CHAIN 2>/dev/null || true
  exit 0
fi
iptables -N DOCKER-USER 2>/dev/null || true
iptables -N \$CHAIN 2>/dev/null || true
iptables -F \$CHAIN
iptables -A \$CHAIN -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN
for net in 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 127.0.0.0/8; do
  iptables -A \$CHAIN -s "\$net" -j RETURN
done
for port in $(public_tcp_ports); do
  iptables -A \$CHAIN -p tcp -m conntrack --ctorigdstport "\$port" --ctdir ORIGINAL -j RETURN
done
for port in ${PUBLIC_UDP_PORTS}; do
  iptables -A \$CHAIN -p udp -m conntrack --ctorigdstport "\$port" --ctdir ORIGINAL -j RETURN
done
iptables -A \$CHAIN -o docker0 -j DROP
iptables -A \$CHAIN -o br-+ -j DROP
iptables -C DOCKER-USER -j \$CHAIN 2>/dev/null || iptables -I DOCKER-USER 1 -j \$CHAIN
EOF
  chmod 755 "$FW_SCRIPT"
  cat >"$FW_UNIT" <<EOF
[Unit]
Description=js-mail: firewall rules for Docker published ports
After=docker.service
PartOf=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=$FW_SCRIPT
ExecStop=$FW_SCRIPT stop

[Install]
WantedBy=docker.service
EOF
  chmod 644 "$FW_UNIT"
  systemctl daemon-reload
  systemctl enable js-mail-docker-fw.service >/dev/null 2>&1 || true
  if systemctl restart js-mail-docker-fw.service; then
    local tcp
    tcp=$(public_tcp_ports)
    ok "Снаружи к контейнерам открыты только порты: TCP ${tcp// /, }; UDP ${PUBLIC_UDP_PORTS// /, }."
  else
    warn "Не удалось применить правила для портов Docker: journalctl -u js-mail-docker-fw"
  fi
}

docker_firewall_active() {
  iptables -C DOCKER-USER -j JS-MAIL-DOCKER >/dev/null 2>&1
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

# npm_wait [soft] — в режиме soft при таймауте возвращает 1 вместо выхода
npm_wait() {
  local i
  for i in $(seq 1 90); do
    if curl -fsS -m 3 "$NPM_API/" >/dev/null 2>&1; then return 0; fi
    sleep 2
  done
  [[ "${1:-}" == "soft" ]] && return 1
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

# --- DNS-запросы ---------------------------------------------------------------
# Публичные DNS бывают недоступны с сервера (провайдер режет порт 53 или теряет пакеты),
# поэтому запрос идёт к первому ответившему: 1.1.1.1, 8.8.8.8, 77.88.8.8, затем системный.
# Таймаут никогда не считается «записи нет».
DNS_SERVERS="${DNS_SERVERS:-1.1.1.1 8.8.8.8 77.88.8.8}"
DNS_LIVE=""

# Выбирает работающий DNS-сервер (вызывать не в подоболочке, чтобы выбор запомнился)
dns_init() {
  local s
  [[ -z "$DNS_LIVE" ]] || return 0
  for s in $DNS_SERVERS; do
    if dig +short +time=2 +tries=2 NS . "@$s" >/dev/null 2>&1; then DNS_LIVE="$s"; return 0; fi
  done
  DNS_LIVE="system"
}

# dnsq аргументы_dig... — ответ без служебных строк; код 1, если не ответил ни один сервер
dnsq() {
  local s out
  for s in $DNS_LIVE $DNS_SERVERS system; do
    if [[ "$s" == "system" ]]; then
      out=$(dig +time=2 +tries=1 "$@" 2>/dev/null) || continue
    else
      out=$(dig +time=2 +tries=1 "$@" "@$s" 2>/dev/null) || continue
    fi
    grep -v '^;' <<<"$out" | sed '/^[[:space:]]*$/d' || true
    return 0
  done
  return 1
}

domain_points_here() {
  local d="$1" ips
  if [[ "${FORCE_SSL:-0}" == "1" ]]; then return 0; fi
  dns_init
  ips=$(dnsq +short A "$d" || true)
  grep -qxF "$(public_ip)" <<<"$ips"
}

# npm_ensure_host домен хост порт advanced_config [optional]
# optional — запись DNS необязательная: если её нет, без предупреждения
npm_ensure_host() {
  local domain="$1" fhost="$2" fport="$3" adv="$4" optional="${5:-}"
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
    [[ -n "$optional" ]] || ok "NPM: прокси-хост $domain -> $fhost:$fport"
  else
    [[ -n "$optional" ]] || ok "NPM: прокси-хост $domain уже есть."
  fi

  cert_id=$(jq -r --arg d "$domain" '[.[] | select(.domain_names | index($d))][0].certificate_id // 0' <<<"$hosts")
  if [[ "${cert_id:-0}" != "0" ]]; then return 0; fi

  certs=$(npm_api GET /nginx/certificates)
  cert_id=$(jq -r --arg d "$domain" \
    '[.[] | select(.provider=="letsencrypt" and (.domain_names | index($d)))][0].id // empty' <<<"$certs")
  if [[ -z "$cert_id" ]]; then
    if ! domain_points_here "$domain"; then
      if [[ -n "$optional" ]]; then
        log "Автонастройка: $domain появится после добавления DNS-записи (js-mail info)."
      else
        warn "SSL для $domain пропущен: A-запись не указывает на $(public_ip). После настройки DNS повторите «js-mail install»."
      fi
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

  local d
  while read -r d; do npm_mail_domain_hosts "$d"; done < <(mail_domains)
  for d in $REMOVED_DOMAINS; do npm_cleanup_domain "$d"; done
  REMOVED_DOMAINS=""
}

# Автонастройка почтовых программ (Thunderbird, Outlook) и политика MTA-STS:
# Stalwart сам отдаёт эти файлы, нужны только HTTPS-хосты
npm_mail_domain_hosts() {
  local h
  for h in mta-sts autoconfig autodiscover ua-auto-config; do
    npm_ensure_host "$h.$1" stalwart-mail 8080 "" optional
  done
}

# Удаляет прокси-хосты js-mail для домена, который больше не используется
# (только те, что ведут в контейнеры js-mail; чужие хосты не трогаем)
npm_cleanup_domain() {
  local old="$1" hosts id name
  [[ -n "$old" && -n "${NPM_TOKEN:-}" ]] || return 0
  hosts=$(npm_api GET /nginx/proxy-hosts 2>/dev/null) || return 0
  while IFS=$'\t' read -r id name; do
    [[ -n "$id" ]] || continue
    npm_api DELETE "/nginx/proxy-hosts/$id" >/dev/null 2>&1 \
      && ok "NPM: удалён прокси-хост старого домена $name" \
      || warn "NPM: не удалось удалить прокси-хост $name"
  done < <(jq -r --arg o "$old" --arg k " $NC_DOMAIN $MAIL_HOSTNAME $NPM_DOMAIN " '.[]
      | select(.forward_host == "stalwart-mail" or .forward_host == "nextcloud-aio-apache" or .forward_host == "npm")
      | select(any(.domain_names[]; . == $o or endswith("." + $o)))
      | select(all(.domain_names[]; . as $n | ($k | contains(" " + $n + " ")) | not))
      | [.id, (.domain_names | join(","))] | @tsv' <<<"$hosts" 2>/dev/null || true)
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
      proxy-net: {}
      nextcloud-aio:
        # Nextcloud (веб-почта) подключается к почте по этому имени напрямую, без выхода в интернет
        aliases:
          - ${MAIL_HOSTNAME}
networks:
  proxy-net:
    external: true
  nextcloud-aio:
    external: true
EOF
  chmod 600 "$STALWART_DIR/compose.yaml"
}

# stalwart_wait [soft]
stalwart_wait() {
  local i code
  for i in $(seq 1 90); do
    code=$(docker exec stalwart-mail curl -s -m 3 -o /dev/null -w '%{http_code}' \
      http://127.0.0.1:8080/healthz/live 2>/dev/null || true)
    if [[ -n "$code" && "$code" != "000" ]]; then return 0; fi
    sleep 2
  done
  [[ "${1:-}" == "soft" ]] && return 1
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

# Автоматизация работает через API-ключ: он не зависит от пароля администратора,
# который пользователь меняет в веб-интерфейсе. Пароль — только запасной путь.
st_cli() {
  if [[ -n "$STALWART_API_KEY" ]]; then
    STALWART_URL="http://stalwart-mail:8080" STALWART_TOKEN="$STALWART_API_KEY" \
      docker run --rm -i --network proxy-net -e STALWART_URL -e STALWART_TOKEN \
      "$STALWART_CLI_IMAGE" "$@" </dev/null
  else
    st_cli_as "$STALWART_ADMIN_USER" "$STALWART_INIT_PASS" "$@"
  fi
}

st_has_auth() { [[ -n "$STALWART_API_KEY" || -n "$STALWART_INIT_PASS" ]]; }

# Создаёт (или пересоздаёт) API-ключ для автоматизации.
# Ключ принимается только из частных сетей Docker: запросы из интернета идут через NPM
# с заголовком X-Forwarded-For и получают внешний IP, поэтому ключ снаружи не сработает.
st_ensure_api_key() {
  local out key old
  if [[ -n "$STALWART_API_KEY" ]] && st_cli query domain --fields id >/dev/null 2>&1; then return 0; fi
  if [[ -z "$STALWART_INIT_PASS" ]]; then
    warn "Stalwart: нет ни рабочего API-ключа, ни начального пароля — автоматизация недоступна."
    return 1
  fi
  out=$(st_cli_as "$STALWART_ADMIN_USER" "$STALWART_INIT_PASS" create apikey \
    --field 'description=js-mail automation' \
    --field 'allowedIps={"10.0.0.0/8":true,"172.16.0.0/12":true,"192.168.0.0/16":true}' 2>&1) || {
    warn "Stalwart: не удалось создать API-ключ (начальный пароль администратора уже изменён?)."
    return 1
  }
  key=$(sed -n 's/.*Secret: *\([^[:space:]]*\).*/\1/p' <<<"$out" | head -n 1)
  [[ -n "$key" ]] || { warn "Stalwart: ключ создан, но не прочитан: $out"; return 1; }
  # Удаляем прежние ключи js-mail, чтобы не копились
  old=$(st_cli_as "$STALWART_ADMIN_USER" "$STALWART_INIT_PASS" query apikey --fields id,description --json 2>/dev/null \
    | jq -r 'select(.description=="js-mail automation") | .id' 2>/dev/null || true)
  STALWART_API_KEY="$key"
  save_cluster
  local newid id
  newid=$(st_cli query apikey --fields id,description --json 2>/dev/null | jq -r 'select(.description=="js-mail automation") | .id' | sort | tail -n 1 || true)
  for id in $old; do
    if [[ "$id" != "$newid" ]]; then st_cli delete apikey --ids "$id" >/dev/null 2>&1 || true; fi
  done
  ok "Stalwart: создан API-ключ для автоматизации (пароль администратора теперь можно менять)."
}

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
  # Контейнеры живут в IPv4-сетях Docker, поэтому исходящая почта идёт только по IPv4.
  # Явно запрещаем попытки IPv6, чтобы не ждать таймаутов и не зависеть от PTR для IPv6.
  local route_id
  route_id=$(st_cli query mtaroute --json 2>/dev/null | jq -r 'select(.name=="mx") | .id' 2>/dev/null | head -n 1 || true)
  if [[ -n "$route_id" ]]; then
    st_cli update mtaroute "$route_id" --field ipLookupStrategy=v4Only >/dev/null \
      || warn "Stalwart: не удалось включить доставку только по IPv4."
  fi
  st_security
  # Пересылка на несколько адресов и автоответ одновременно (по умолчанию — 1 пересылка)
  # Спам-фильтр учится на переносах в «Спам» и обратно; на небольшом сервере 100 примеров
  # каждого вида (по умолчанию) набираются месяцами — начинаем обучение с 30
  st_spam_threshold
  { st_cli update sieveuserinterpreter --field maxRedirects=5 --field maxOutMessages=6 >/dev/null 2>&1 && st_reload; } \
    || warn "Stalwart: не удалось поднять лимит пересылок."
  st_relay_apply || true
  proxy_subnet=$(docker network inspect proxy-net -f '{{(index .IPAM.Config 0).Subnet}}' 2>/dev/null || true)
  if [[ -n "$proxy_subnet" ]]; then
    ips=$(st_cli query allowedip --fields address --json 2>/dev/null || true)
    if ! grep -qF "$proxy_subnet" <<<"$ips"; then
      st_cli create allowedip --field address="$proxy_subnet" >/dev/null \
        || warn "Stalwart: не удалось добавить $proxy_subnet в разрешённые адреса."
    fi
  fi
}

# Домены Stalwart: строки "id<TAB>имя"
st_domains() {
  st_cli query domain --fields id,name --json 2>/dev/null | jq -r '[.id, .name] | @tsv' 2>/dev/null
}

st_domain_id() {
  st_domains | awk -F'\t' -v d="$1" '$2 == d { print $1; exit }'
}

# Создаёт домен, если его нет (Stalwart сразу генерирует ключи DKIM)
st_ensure_domain() {
  local id
  id=$(st_domain_id "$1")
  if [[ -z "$id" ]]; then
    st_cli create domain --field name="$1" >/dev/null 2>&1 || { warn "Stalwart: не удалось добавить домен $1."; return 1; }
    id=$(st_domain_id "$1")
    [[ -n "$id" ]] || return 1
    ok "Stalwart: добавлен домен $1 (ключи DKIM созданы)." >&2
  fi
  printf '%s' "$id"
}

# Учётные записи домена: строки "id<TAB>адрес"
st_domain_accounts() {
  st_cli query account --where domainId="$1" --fields id,emailAddress --json 2>/dev/null \
    | jq -r '[.id, (.emailAddress // "")] | @tsv' 2>/dev/null
}

# Удаляет домен вместе с его ключами DKIM; домены с ящиками не удаляются
st_delete_domain() {
  local id="$1" ids
  if [[ -n "$(st_domain_accounts "$id")" ]]; then return 2; fi
  ids=$(st_cli query dkimsignature --where domainId="$id" --fields id --json 2>/dev/null \
    | jq -r '.id' 2>/dev/null | paste -sd, - || true)
  ST_DEL_ERR=""
  if [[ -n "$ids" ]] && ! ST_DEL_ERR=$(st_cli delete dkimsignature --ids "$ids" 2>&1); then
    ST_DEL_ERR=$(grep -E '✗|Linked|error' <<<"$ST_DEL_ERR" | head -3 | tr '\n' ' '); return 1
  fi
  if ! ST_DEL_ERR=$(st_cli delete domain --ids "$id" 2>&1); then
    ST_DEL_ERR=$(grep -E '✗|Linked|error' <<<"$ST_DEL_ERR" | head -3 | tr '\n' ' '); return 1
  fi
  ST_DEL_ERR=""
}

# Приводит Stalwart в соответствие с настройками js-mail:
#  * все почтовые домены существуют, основной — MAIL_DOMAIN, имя сервера — MAIL_HOSTNAME;
#  * при смене домена администратор переезжает в новый домен, а пустой старый домен удаляется;
#  * домены, созданные в веб-интерфейсе Stalwart, попадают в EXTRA_DOMAINS.
# Возвращает 0, если что-то поменялось и нужен перезапуск Stalwart.
st_sync_domains() {
  local d id main_id="" settings changed=1 admin_dom admin_dom_id old_doms acc_id=""
  while read -r d; do
    id=$(st_ensure_domain "$d") || continue
    if [[ "$d" == "$MAIL_DOMAIN" ]]; then main_id="$id"; fi
  done < <(mail_domains)
  [[ -n "$main_id" ]] || { warn "Stalwart: домен $MAIL_DOMAIN недоступен."; return 1; }

  settings=$(st_cli get systemsettings --json 2>/dev/null) || return 1
  if [[ "$(jq -r '.defaultDomainId // empty' <<<"$settings")" != "$main_id" \
     || "$(jq -r '.defaultHostname // empty' <<<"$settings")" != "$MAIL_HOSTNAME" ]]; then
    if st_cli update systemsettings --field defaultDomainId="$main_id" \
         --field defaultHostname="$MAIL_HOSTNAME" >/dev/null 2>&1; then
      ok "Stalwart: основной домен $MAIL_DOMAIN, имя сервера $MAIL_HOSTNAME."
      changed=0
    else
      warn "Stalwart: не удалось сменить основной домен."
    fi
  fi

  # Администратор, созданный при установке, живёт в домене, который ввели тогда
  admin_dom="${STALWART_ADMIN_USER#*@}"
  [[ "$STALWART_ADMIN_USER" == *@* ]] || admin_dom=""
  old_doms=" $PREV_MAIL_DOMAIN "
  if [[ -n "$admin_dom" ]] && ! is_mail_domain "$admin_dom"; then
    old_doms+=" $admin_dom "
    admin_dom_id=$(st_domain_id "$admin_dom")
    if [[ -n "$admin_dom_id" ]]; then
      acc_id=$(st_domain_accounts "$admin_dom_id" \
        | awk -F'\t' -v a="$STALWART_ADMIN_USER" '$2 == a { print $1; exit }')
    fi
    if [[ -n "$acc_id" ]] && st_cli update account "$acc_id" --field domainId="$main_id" >/dev/null 2>&1; then
      STALWART_ADMIN_USER="${STALWART_ADMIN_USER%@*}@$MAIL_DOMAIN"
      save_cluster
      ok "Stalwart: администратор теперь $STALWART_ADMIN_USER"
      changed=0
    fi
  fi

  # Домены, о которых js-mail не знает
  local name rc
  while IFS=$'\t' read -r id name; do
    [[ -n "$name" ]] && ! is_mail_domain "$name" || continue
    if [[ "$old_doms" == *" $name "* ]]; then
      # Сразу после перезапуска Stalwart удаление иногда не проходит — пробуем ещё
      for _ in 1 2 3 4 5 6 7 8 9 10; do
        rc=0; st_delete_domain "$id" || rc=$?
        [[ $rc -eq 1 ]] || break
        sleep 3
      done
      if [[ $rc -eq 1 ]]; then
        warn "Stalwart: старый домен $name удалить не удалось — он оставлен как дополнительный (js-mail domain del $name)."
        [[ -z "${ST_DEL_ERR:-}" ]] || log "Stalwart ответил: $ST_DEL_ERR"
      fi
      if [[ $rc -eq 0 ]]; then
        ok "Stalwart: удалён старый домен $name (ящиков в нём не было)."
        REMOVED_DOMAINS+=" $name"
        changed=0
        continue
      fi
      [[ $rc -eq 2 ]] && warn "Stalwart: в старом домене $name есть ящики — он оставлен как дополнительный."
    fi
    EXTRA_DOMAINS="${EXTRA_DOMAINS:+$EXTRA_DOMAINS }$name"
    log "Stalwart: домен $name добавлен в список дополнительных доменов js-mail."
  done < <(st_domains)
  PREV_MAIL_DOMAIN=""
  save_cluster
  return $changed
}

# Сохраняет DNS-зоны почтовых доменов (DKIM, SRV, MTA-STS…) в $DNS_DIR
st_export_dns() {
  local list d id zone f
  list=$(st_domains) || return 0
  [[ -n "$list" ]] || return 0
  mkdir -p "$DNS_DIR"
  chmod 700 "$DNS_DIR"
  rm -f "${LEGACY_DNS_FILES[@]}"
  # Зоны доменов, которых больше нет, удаляем — иначе в таблице всплывут старые ключи DKIM
  for f in "$DNS_DIR"/*.zone; do
    [[ -e "$f" ]] || continue
    d=$(basename "$f" .zone)
    [[ "$d" == import-* ]] && continue
    is_mail_domain "$d" || rm -f "$f"
  done
  while read -r d; do
    id=$(awk -F'\t' -v d="$d" '$2 == d { print $1; exit }' <<<"$list")
    [[ -n "$id" ]] || continue
    zone=$(st_cli get domain "$id" --json 2>/dev/null | jq -r '.dnsZoneFile // empty' || true)
    if [[ -n "$zone" ]]; then
      printf '%s\n' "$zone" >"$DNS_DIR/$d.zone"
      chmod 600 "$DNS_DIR/$d.zone"
    fi
  done < <(mail_domains)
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
  if st_has_auth && st_ensure_api_key; then
    st_configure
    st_sync_domains || true
    docker restart stalwart-mail >/dev/null
    stalwart_wait
    st_export_dns
  else
    warn "Нет доступа к API Stalwart — автонастройка пропущена."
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
  st_has_auth || return 1
  local list id
  list=$(st_cli query certificate --fields id,certificate,subjectAlternativeNames --json 2>/dev/null) || return 1
  # Объект, читающий файл из certs/, переиспользуем — даже если имя сервера сменилось
  id=$(jq -r 'select(.certificate.filePath? == "/etc/stalwart/certs/fullchain.pem") | .id' <<<"$list" 2>/dev/null | head -n 1 || true)
  if [[ -z "$id" ]]; then
    id=$(jq -r --arg h "$MAIL_HOSTNAME" 'select(.subjectAlternativeNames[$h]) | .id' <<<"$list" 2>/dev/null | head -n 1 || true)
  fi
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
    warn "Не удалось зарегистрировать сертификат в Stalwart (нет доступа к API)."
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

# Сертификаты Let's Encrypt в NPM: id <TAB> домены <TAB> дней до окончания
ssl_list() {
  local certs id dn ex d
  npm_authenticate >/dev/null 2>&1 || return 1
  certs=$(npm_api GET /nginx/certificates 2>/dev/null) || return 1
  jq -e 'type == "array"' >/dev/null 2>&1 <<<"$certs" || return 1
  while IFS=$'\t' read -r id dn ex; do
    d=""
    [[ -n "$ex" ]] && d=$(( ($(date -d "$ex" +%s 2>/dev/null || date +%s) - $(date +%s)) / 86400 ))
    printf '%s\t%s\t%s\n' "$id" "$dn" "$d"
  done < <(jq -r '.[] | select(.provider == "letsencrypt") | [.id, (.domain_names | join(" ")), (.expires_on // "")] | @tsv' <<<"$certs")
}

# Продлить сертификат(ы) сейчас: ID, домен или all. NPM продлевает и сам за 30 дней до конца —
# кнопка нужна, если автопродление не прошло (порт 80, DNS) или сертификат уже истёк.
do_ssl_renew() {
  local want="${1:-all}" list id dn d resp n=0 bad=0
  [[ -n "$MAIL_HOSTNAME" ]] || die "Сначала выполните установку."
  container_running npm || die "Nginx Proxy Manager не запущен: docker start npm"
  list=$(ssl_list) || die "Nginx Proxy Manager не ответил (вход в его API не удался)."
  [[ -n "$list" ]] || die "Сертификатов Let's Encrypt пока нет — они выпускаются при установке (js-mail install)."
  while IFS=$'\t' read -r id dn d; do
    [[ "$want" == all || "$want" == "$id" || " $dn " == *" $want "* ]] || continue
    n=$((n + 1))
    step "🔐 $dn (осталось ${d:-?} дн.)"
    resp=$(npm_api POST "/nginx/certificates/$id/renew" 2>&1 || true)
    if jq -e '.id' >/dev/null 2>&1 <<<"$resp"; then
      ok "Продлён до $(jq -r '.expires_on // "?"' <<<"$resp" | cut -c1-10)"
    else
      bad=$((bad + 1))
      err "Не продлился: $(jq -r '.error.message // .' <<<"$resp" 2>/dev/null | tr -s '\n' ' ' | cut -c1-300)"
    fi
  done <<<"$list"
  (( n > 0 )) || die "Сертификат «$want» не найден: js-mail ssl"
  do_sync_certs
  if (( bad > 0 )); then
    warn "Let's Encrypt проверяет домен по HTTP: A-запись должна указывать на сервер, а порт 80 — быть открыт (js-mail health)."
    warn "Повторять часто не стоит: не больше 5 выпусков одного сертификата в неделю."
    return 1
  fi
}

cmd_ssl() (
  local l id dn d
  case "${1:-list}" in
    list)
      l=$(ssl_list) || die "Nginx Proxy Manager не ответил."
      [[ -n "$l" ]] || { note "Сертификатов Let's Encrypt пока нет."; return 0; }
      while IFS=$'\t' read -r id dn d; do printf '  %-4s %-45s %s\n' "$id" "$dn" "${d:+ещё $d дн.}"; done <<<"$l"
      note "Продлить: js-mail ssl renew [домен|all]" ;;
    renew) acquire_lock; do_ssl_renew "${2:-all}" ;;
    *) die "Использование: js-mail ssl [list | renew [домен|all]]" ;;
  esac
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

# Порт 11000 контейнера Apache, опубликованный на хосте ("0.0.0.0", "127.0.0.1" или пусто)
aio_apache_binding() {
  docker inspect nextcloud-aio-apache -f '{{range $p, $b := .HostConfig.PortBindings}}{{range $b}}{{.HostIP}} {{end}}{{end}}' 2>/dev/null \
    | awk '{print $1}' || true
}

setup_aio() {
  step "Nextcloud All-in-One"
  write_aio_compose
  compose "$AIO_DIR" up -d
  # Контейнеры Nextcloud создаёт сам AIO; привязка порта меняется только при их пересоздании
  local current
  current=$(aio_apache_binding)
  if aio_deployed && [[ -n "$current" && "${current:-0.0.0.0}" != "$APACHE_IP_BINDING" ]]; then
    log "Nextcloud: перевожу порт 11000 на $APACHE_IP_BINDING (контейнеры перезапустятся, около минуты)..."
    sleep 15
    if aio_script --env STOP_CONTAINERS=1 && aio_script --env STOP_CONTAINERS=0 --env START_CONTAINERS=1; then
      current=$(aio_apache_binding)
    fi
    if [[ "$current" == "$APACHE_IP_BINDING" ]]; then
      ok "Порт 11000 Nextcloud теперь доступен только с $APACHE_IP_BINDING."
    else
      warn "Порт 11000 всё ещё на ${current:-?}: в мастере AIO (https://$(public_ip):8080) нажмите «Stop containers», затем «Start containers»."
    fi
  fi
}

# Есть ли уже контейнеры самого Nextcloud (создаются из веб-интерфейса AIO)
aio_deployed() { docker inspect nextcloud-aio-nextcloud >/dev/null 2>&1; }

# Пароль-фраза для входа в мастер AIO (пусто, если мастер ещё не запущен)
aio_passphrase() {
  command -v docker >/dev/null 2>&1 && container_running nextcloud-aio-mastercontainer || return 0
  docker exec nextcloud-aio-mastercontainer cat /mnt/docker-aio-config/data/configuration.json 2>/dev/null \
    | jq -r '.password // empty' 2>/dev/null || true
}

# Начальный пароль пользователя admin в Nextcloud (его создаёт мастер AIO)
aio_nc_admin_password() {
  local p=""
  command -v docker >/dev/null 2>&1 || return 0
  if container_running nextcloud-aio-mastercontainer; then
    p=$(docker exec nextcloud-aio-mastercontainer cat /mnt/docker-aio-config/data/configuration.json 2>/dev/null \
      | jq -r '.secrets.NEXTCLOUD_PASSWORD // empty' 2>/dev/null || true)
  fi
  # Запасной путь: AIO передаёт пароль контейнеру Nextcloud в переменной ADMIN_PASSWORD
  if [[ -z "$p" ]] && docker inspect nextcloud-aio-nextcloud >/dev/null 2>&1; then
    p=$(docker inspect nextcloud-aio-nextcloud -f '{{range .Config.Env}}{{println .}}{{end}}' 2>/dev/null \
      | sed -n 's/^ADMIN_PASSWORD=//p' | head -n 1 || true)
  fi
  printf '%s' "$p"
}

# Адрес мастера AIO: за роутером — по внутреннему IP (из домашней сети)
aio_master_url() {
  local lip
  if behind_nat; then
    lip=$(local_ipv4)
    printf 'https://%s:8080' "${lip:-$(public_ip)}"
  else
    printf 'https://%s:8080' "$(public_ip)"
  fi
}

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

# Прежние почтовые домены: из прошлой установки и из логина администратора Stalwart
previous_domains() {
  local d
  for d in "$PREV_MAIL_DOMAIN" "${INSTALLED_MAIL_DOMAIN:-}" "${STALWART_ADMIN_USER#*@}"; do
    [[ -n "$d" && "$d" == *.* && "$d" != "$MAIL_DOMAIN" ]] && printf '%s\n' "$d"
  done | sort -u
}

# При смене почтового домена имена вида mail.<старый домен> переводятся на новый,
# если их не задали явно через переменные окружения
retarget_names() {
  local old var val
  while read -r old; do
    [[ -n "$old" ]] || continue
    for var in NC_DOMAIN MAIL_HOSTNAME NPM_DOMAIN; do
      [[ -z "${ENV_OVERRIDE[$var]:-}" ]] || continue
      val="${!var}"
      if [[ "$val" == *".$old" && "${val%".$old"}" != *.* ]]; then
        printf -v "$var" '%s' "${val%".$old"}.$MAIL_DOMAIN"
      fi
    done
  done < <(previous_domains)
}

# Домен, на котором Nextcloud AIO уже развёрнут (пусто, если ещё нет)
aio_configured_domain() {
  command -v docker >/dev/null 2>&1 && container_running nextcloud-aio-mastercontainer || return 0
  docker exec nextcloud-aio-mastercontainer cat /mnt/docker-aio-config/data/configuration.json 2>/dev/null \
    | jq -r '.domain // empty' 2>/dev/null || true
}

collect_install_params() {
  local d
  # Домен прошлой установки берём из файла: переменная окружения уже могла его заменить
  INSTALLED_MAIL_DOMAIN=$(sed -n 's/^MAIL_DOMAIN=//p' "$CLUSTER_ENV" 2>/dev/null | head -n 1 || true)
  if [[ -z "${ENV_OVERRIDE[NC_DOMAIN]:-}" || -z "${ENV_OVERRIDE[MAIL_DOMAIN]:-}" ]] && has_tty; then
    ask MAIL_DOMAIN "Почтовый домен (то, что после @), например example.com" "$MAIL_DOMAIN"
    MAIL_DOMAIN="${MAIL_DOMAIN,,}"
    retarget_names
    ask NC_DOMAIN "Домен Nextcloud" "${NC_DOMAIN:-cloud.$MAIL_DOMAIN}"
    ask MAIL_HOSTNAME "Имя почтового сервера" "${MAIL_HOSTNAME:-mail.$MAIL_DOMAIN}"
    ask NPM_DOMAIN "Домен панели Nginx Proxy Manager" "${NPM_DOMAIN:-npm.$MAIL_DOMAIN}"
    ask ADMIN_EMAIL "Email администратора" "${ADMIN_EMAIL:-admin@$MAIL_DOMAIN}"
    ask_admin_password
  fi
  [[ -n "$MAIL_DOMAIN" && -n "$NC_DOMAIN" ]] || die "Задайте MAIL_DOMAIN и NC_DOMAIN."
  MAIL_DOMAIN="${MAIL_DOMAIN,,}"
  retarget_names
  if [[ -n "$INSTALLED_MAIL_DOMAIN" && "$INSTALLED_MAIL_DOMAIN" != "$MAIL_DOMAIN" ]]; then
    PREV_MAIL_DOMAIN="$INSTALLED_MAIL_DOMAIN"
    log "Почтовый домен меняется: $INSTALLED_MAIL_DOMAIN → $MAIL_DOMAIN"
  fi
  # Удалённый из списка основной домен не должен остаться среди дополнительных
  EXTRA_DOMAINS=$(mail_domains | tail -n +2 | paste -sd' ' - || true)
  local aio_dom
  aio_dom=$(aio_configured_domain)
  if [[ -n "$aio_dom" && "$aio_dom" != "${NC_DOMAIN,,}" ]]; then
    warn "Nextcloud уже развёрнут на домене $aio_dom, а вы указали ${NC_DOMAIN,,}."
    warn "  Сам Nextcloud AIO про новый домен не узнает — см. README, раздел «Смена домена»."
  fi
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

# Свободное место (ГБ) в разделе, где Docker хранит данные
free_space_gb() {
  local dir=/var/lib/docker
  [[ -d "$dir" ]] || dir=/var/lib
  df -BG --output=avail "$dir" | tail -n 1 | tr -dc '0-9'
}

check_disk_space() {
  local free
  free=$(free_space_gb)
  if (( free < 10 )); then
    [[ "${FORCE_LOW_DISK:-0}" == "1" ]] \
      || die "Свободно ${free} ГБ, нужно минимум 10 ГБ (рекомендуется 25+). Обход: FORCE_LOW_DISK=1"
    warn "Свободно всего ${free} ГБ — продолжаю по FORCE_LOW_DISK=1."
  elif (( free < 25 )); then
    warn "Свободно ${free} ГБ. Для почты и файлов Nextcloud рекомендуется от 25 ГБ."
  else
    ok "Свободно ${free} ГБ."
  fi
}

# Глобальный IPv6 на сервере: контейнеры работают по IPv4, поэтому для mail-хоста
# нельзя заводить AAAA (входящая почта по IPv6 потеряла бы IP отправителя)
server_ipv6() {
  ip -6 addr show scope global 2>/dev/null | awk '/inet6/{sub(/\/.*/,"",$2); print $2; exit}' || true
}

check_ipv6() {
  local v6
  v6=$(server_ipv6)
  if [[ -n "$v6" ]]; then
    warn "У сервера есть IPv6 ($v6). Почта будет работать только по IPv4:"
    warn "  не создавайте AAAA-запись для $MAIL_HOSTNAME; исходящие письма уходят по IPv4 (PTR для IPv6 не нужен)."
  fi
}

do_install() (
  require_debian13
  # Старые версии ставили Nextcloud на 0.0.0.0:11000 — переводим на localhost
  if [[ -z "${ENV_OVERRIDE[APACHE_IP_BINDING]:-}" && "$APACHE_IP_BINDING" == "0.0.0.0" ]]; then
    APACHE_IP_BINDING="127.0.0.1"
  fi
  collect_install_params
  save_cluster
  # Шагов обычно 17; +1 за роутером, +1 в ВМ KVM (гостевой агент)
  local nsteps=17
  if behind_nat; then nsteps=$(( nsteps + 1 )); fi
  case "$(systemd-detect-virt 2>/dev/null || true)" in kvm|qemu) nsteps=$(( nsteps + 1 )) ;; esac
  steps_begin "$nsteps"
  step "Проверка места на диске и памяти"
  check_disk_space
  check_memory

  # Полный журнал установки (без экрана с паролями в конце)
  touch "$INSTALL_LOG"
  chmod 600 "$INSTALL_LOG"
  printf '\n===== %s js-mail %s install =====\n' "$(date -Is)" "$JS_VERSION" >>"$INSTALL_LOG"
  exec 3>&1 4>&2
  exec > >(tee -a "$INSTALL_LOG") 2>&1

  export DEBIAN_FRONTEND=noninteractive
  prepare_system
  acquire_lock
  setup_docker
  check_ports_free
  setup_firewall
  if behind_nat; then
    step "Сервер за роутером"
    warn "Внешний IP $(public_ip) не назначен серверу — нужен проброс портов на роутере:"
    print_ports_table
  fi
  ensure_networks
  check_ipv6
  # AIO стартует после NPM и Stalwart; NPM разрешает имена контейнеров в момент запроса
  setup_stalwart
  setup_npm
  setup_aio
  step "Синхронизация SSL-сертификата в Stalwart"
  do_sync_certs
  if [[ -f "$AIO_READY_FLAG" ]]; then nc_webmail_setup || true; else aio_post_deploy || true; fi
  steps_end "Установка завершена"
  log "Журнал установки: $INSTALL_LOG"

  exec 1>&3 2>&4 3>&- 4>&-
  sleep 0.2
  do_info
  notify "$(mx_msg "✅" "Установка завершена" "☁️ Облако: $(h "https://$NC_DOMAIN")" "📮 Почта: $(h "$MAIL_HOSTNAME")" "" "🔑 Адреса и пароли: <code>js-mail info</code>")"
)

# ----------------------------------------------------------------------------
# Оформление экранов
# ----------------------------------------------------------------------------
C_D=""; C_V=""
if [[ -t 1 ]]; then C_D=$'\e[2m'; C_V=$'\e[1;32m'; fi

# Заголовок раздела: ━━━ 🔑 ТЕКСТ ━━━━━━
hdr() {
  printf '\n%s━━━ %s %s%s\n' "$C_B$C_C" "$1" "$(printf '━%.0s' $(seq 1 $((52 - ${#1}))))" "$C_0"
}
# Строка «иконка подпись значение»
# (ширину считаем в символах: printf %-Ns считает байты и сбивает кириллицу)
kv() {
  local label="$2" pad
  pad=$(( 13 - ${#label} )); (( pad < 1 )) && pad=1
  printf '   %s %s%s%*s%s%s%s%s\n' "$1" "$C_D" "$label" "$pad" "" "$C_0" "$C_V" "$3" "$C_0"
}
note() { printf '   %s%s%s\n' "$C_D" "$*" "$C_0"; }

# ----------------------------------------------------------------------------
# DNS-шпаргалка
# ----------------------------------------------------------------------------
# Зона из Stalwart → строки "имя<TAB>тип<TAB>значение": многострочные записи
# склеиваются, части TXT в кавычках объединяются в одну строку.
zone_records() {
  [[ -s "$1" ]] || return 0
  awk '
    function flush() {
      if (buf == "") return
      n = split(buf, f, /[ \t]+/)
      name = f[1]; type = f[3]; val = ""
      for (i = 4; i <= n; i++) val = val (i > 4 ? " " : "") f[i]
      gsub(/[()]/, "", val)
      if (type == "TXT") { gsub(/"[ \t]*"/, "", val); gsub(/"/, "", val) }
      gsub(/^[ \t]+|[ \t]+$/, "", val)
      sub(/\.$/, "", name)
      print tolower(name) "\t" type "\t" val
      buf = ""
    }
    {
      line = $0
      if (depth > 0) { buf = buf " " line } else { flush(); buf = line }
      depth += gsub(/\(/, "(", line) - gsub(/\)/, ")", line)
      if (depth <= 0) { depth = 0; flush() }
    }
    END { flush() }
  ' "$1"
}

# dns_present ТИП ИМЯ ОЖИДАЕМОЕ — есть ли в публичном DNS запись с таким содержимым
dns_present() {
  local t="$1" n="$2" e="$3" r
  if [[ "$t" == "PTR" ]]; then
    r=$(dnsq +short -x "$n" || true)
  else
    r=$(dnsq +short "$t" "$n" || true)
  fi
  r=$(sed 's/" "//g; s/"//g' <<<"$r")
  [[ -n "$r" ]] && grep -qiF -- "$e" <<<"$r"
}

# Что искать в ответе DNS: для известных TXT — только тег (у вас может быть свой SPF/DMARC)
dns_expect() {
  local t="$1" v="$2"
  case "$t:$v" in
    TXT:v=spf1*include:*) v="${v#*include:}"; echo "include:${v%% *}" ;;
    TXT:v=spf1*)     echo "v=spf1" ;;
    TXT:v=DMARC1*)   echo "v=DMARC1" ;;
    TXT:v=TLSRPTv1*) echo "v=TLSRPTv1" ;;
    TXT:v=STSv1*)    echo "v=STSv1" ;;
    TXT:*)           echo "${v: -30}" ;;
    MX:*|SRV:*|CNAME:*) echo "${v##* }" ;;
    *)               echo "$v" ;;
  esac
}

# Домен у регистратора по виду имени (если спросить DNS не получилось)
zone_guess() {
  local n="$1" two
  two=$(awk -F. 'NF >= 2 { print $(NF-1) "." $NF }' <<<"$n")
  case "$two" in
    com.ru|net.ru|org.ru|pp.ru|msk.ru|spb.ru|msk.su|spb.su|com.ua|kiev.ua|org.ua|com.kz|org.kz|\
    com.by|co.uk|org.uk|com.tr|com.au|com.br|co.il|co.jp|com.cn)
      awk -F. 'NF >= 3 { print $(NF-2) "." $(NF-1) "." $NF; next } { print }' <<<"$n" ;;
    *) printf '%s\n' "${two:-$n}" ;;
  esac
}

declare -A DNS_ZONE_CACHE=()
# Зона DNS (домен у регистратора), в которой редактируются записи этого имени
dns_zone_of() {
  local n="$1" z
  if [[ -z "${DNS_ZONE_CACHE[$n]:-}" ]]; then
    z=$(dnsq +noall +answer +authority SOA "$n" \
      | awk '$4 == "SOA" { print $1; exit }' || true)
    z="${z%.}"; z="${z,,}"
    if [[ "$z" != *.* || ( "$n" != "$z" && "$n" != *".$z" ) ]]; then z=$(zone_guess "$n"); fi
    DNS_ZONE_CACHE[$n]="$z"
  fi
  printf '%s' "${DNS_ZONE_CACHE[$n]}"
}

# dns_add обязательна(1/0) тип полное_имя значение — запись в общий список
dns_add() {
  local req="$1" t="$2" n="$3" v="$4" z best=""
  for z in "${DNS_ZONES[@]}"; do
    if [[ "$n" == "$z" || "$n" == *".$z" ]] && (( ${#z} > ${#best} )); then best="$z"; fi
  done
  [[ -n "$best" ]] || { best=$(zone_guess "$n"); DNS_ZONES+=("$best"); }
  [[ -z "${DNS_SEEN[$t $n]:-}" ]] || return 0
  DNS_SEEN[$t $n]=1
  DNS_ROWS+=("$req"$'\t'"$best"$'\t'"$n"$'\t'"$t"$'\t'"$v")
}

# Строка таблицы: статус, тип, имя относительно зоны, значение и отдельные поля
dns_show() {
  local req="$1" zone="$2" n="$3" t="$4" v="$5" icon rel val hint="" pad p w port
  if dns_present "$t" "$n" "$(dns_expect "$t" "$v")"; then
    icon="✅"; DNS_OK=$((DNS_OK + 1))
  elif [[ "$req" == "1" ]]; then
    icon="❌"; DNS_MISSING=$((DNS_MISSING + 1))
  else
    icon="⬜"
  fi
  if [[ "$n" == "$zone" ]]; then rel="@"; else rel="${n%".$zone"}"; fi
  val="$v"
  case "$t" in
    MX)    read -r p val <<<"$v"; hint="приоритет $p" ;;
    SRV)   read -r p w port val <<<"$v"; hint="приоритет $p · вес $w · порт $port" ;;
  esac
  val="${val%.}"
  pad=$(( 30 - ${#rel} ))
  if (( pad >= 1 && ${#val} + ${#hint} <= 52 )); then
    printf '   %s  %-5s %s%*s %s%s%s%s\n' "$icon" "$t" "$rel" "$pad" "" "$C_V" "$val" "$C_0" \
      "${hint:+   $C_D$hint$C_0}"
  else
    printf '   %s  %-5s %s%s\n' "$icon" "$t" "$rel" "${hint:+   $C_D$hint$C_0}"
    printf '          %s%s%s\n' "$C_V" "$val" "$C_0"
  fi
  # Файл зоны в формате BIND — для панелей с импортом
  case "$t" in
    TXT) printf '%s.\t3600\tIN\tTXT\t"%s"\n' "$n" "$v" ;;
    *)   printf '%s.\t3600\tIN\t%s\t%s\n' "$n" "$t" "$v" ;;
  esac >>"$DNS_DIR/import-$zone.zone.tmp"
}

print_dns_table() {
  local ip d n z r name type val zone req t v f p
  local -a recs=()
  ip=$(public_ip)
  dns_init
  DNS_OK=0; DNS_MISSING=0
  DNS_ROWS=(); DNS_ZONES=()
  declare -gA DNS_SEEN=()
  mkdir -p "$DNS_DIR"
  chmod 700 "$DNS_DIR"
  rm -f "$DNS_DIR"/import-*.zone "$DNS_DIR"/import-*.zone.tmp

  # Зоны у регистратора: основной домен первым
  for n in $(mail_domains) "$NC_DOMAIN" "$MAIL_HOSTNAME" "$NPM_DOMAIN"; do
    z=$(dns_zone_of "$n")
    [[ " ${DNS_ZONES[*]} " == *" $z "* ]] || DNS_ZONES+=("$z")
  done

  dns_add 1 A "$NC_DOMAIN" "$ip"
  dns_add 1 A "$MAIL_HOSTNAME" "$ip"
  dns_add 1 A "$NPM_DOMAIN" "$ip"
  while read -r d; do
    dns_add 1 MX "$d" "10 $MAIL_HOSTNAME."
    dns_add 1 TXT "$d" "$(spf_value)"
    dns_add 1 TXT "_dmarc.$d" "v=DMARC1; p=quarantine; rua=mailto:postmaster@$d"
    mapfile -t recs < <(zone_records "$DNS_DIR/$d.zone")
    for r in "${recs[@]}"; do
      IFS=$'\t' read -r name type val <<<"$r"
      if [[ "$name" == *._domainkey.* && "$type" == "TXT" ]]; then dns_add 1 TXT "$name" "$val"; fi
    done
    for r in "${recs[@]}"; do
      IFS=$'\t' read -r name type val <<<"$r"
      case "$type:$name" in
        TLSA:*|SRV:_pop3s.*|*:*._domainkey.*|TXT:_dmarc.*|MX:*) continue ;;
        TXT:"$d") continue ;;
        SRV:*|CNAME:*|TXT:*) dns_add 0 "$type" "$name" "$val" ;;
      esac
    done
  done < <(mail_domains)

  hdr "🌍 DNS-ЗАПИСИ"
  note "Как вносить: панель регистратора домена → «DNS» / «Управление зоной» → «Добавить запись»."
  note " • Имя (хост, поддомен) — как в таблице; @ — сам домен. Домен к имени дописывать не нужно."
  note " • Значение — целиком, без кавычек; точка в конце не нужна (если панель требует — поставьте)."
  note " • У MX и SRV приоритет, вес и порт вводятся в отдельные поля. TTL — любой."
  note "Статус: ✅ уже работает   ❌ нужно добавить   ⬜ по желанию (пока нет)"
  if [[ "$DNS_LIVE" == "system" ]]; then
    note "Проверка через системный DNS (публичные DNS с сервера недоступны); новые записи видны через 5–60 минут."
  else
    note "Проверка через $DNS_LIVE; новые записи становятся видны через 5–60 минут."
  fi

  local has_opt has_any row
  for zone in "${DNS_ZONES[@]}"; do
    has_opt=0; has_any=0
    for row in "${DNS_ROWS[@]}"; do
      IFS=$'\t' read -r req z n t v <<<"$row"
      [[ "$z" == "$zone" ]] || continue
      has_any=1
      if [[ "$req" == "0" ]]; then has_opt=1; fi
    done
    [[ $has_any -eq 1 ]] || continue
    printf '\n   %s📌 Домен %s%s %s— записи вносятся у регистратора этого домена%s\n' \
      "$C_B" "$zone" "$C_0" "$C_D" "$C_0"
    printf '   %s    Тип   Имя                            Значение%s\n' "$C_D" "$C_0"
    for row in "${DNS_ROWS[@]}"; do
      IFS=$'\t' read -r req z n t v <<<"$row"
      [[ "$z" == "$zone" && "$req" == "1" ]] && dns_show "$req" "$z" "$n" "$t" "$v"
    done
    if [[ $has_opt -eq 1 ]]; then
      printf '   %s   🪄 по желанию: автонастройка почтовых программ, MTA-STS, отчёты%s\n' "$C_D" "$C_0"
      for row in "${DNS_ROWS[@]}"; do
        IFS=$'\t' read -r req z n t v <<<"$row"
        [[ "$z" == "$zone" && "$req" == "0" ]] && dns_show "$req" "$z" "$n" "$t" "$v"
      done
    fi
  done

  local ptr_icon="❌" nat=0
  behind_nat && nat=1
  if [[ $nat -eq 1 ]]; then
    printf '\n   %s🏠 У интернет-провайдера (владельца IP %s)%s %s— не у регистратора!%s\n' "$C_B" "$ip" "$C_0" "$C_D" "$C_0"
  else
    printf '\n   %s🏢 У хостинг-провайдера сервера%s %s— не у регистратора!%s\n' "$C_B" "$C_0" "$C_D" "$C_0"
  fi
  if dns_present PTR "$ip" "$MAIL_HOSTNAME."; then ptr_icon="✅"; else DNS_MISSING=$((DNS_MISSING + 1)); fi
  printf '   %s  PTR   %s  →  %s%s%s\n' "$ptr_icon" "$ip" "$C_V" "$MAIL_HOSTNAME" "$C_0"
  if [[ $nat -eq 1 ]]; then
    note "     Обратную запись для вашего IP делает интернет-провайдер: напишите в поддержку"
    note "     «Прошу настроить PTR (обратную DNS-запись) для IP $ip на имя $MAIL_HOSTNAME»."
    note "     Нужен статический («белый») IP; часто это услуга для юрлиц и ИП."
    note "     Если провайдер отказывает — отправляйте почту через SMTP-релей (README, «Домашний сервер»)."
  else
    note "     Обратная запись (rDNS): в панели VPS («PTR», «rDNS», «Обратная зона») или через поддержку."
  fi
  note "     Без неё Gmail, Mail.ru и Яндекс отправляют письма в спам или отклоняют их."

  for f in "$DNS_DIR"/import-*.zone.tmp; do
    [[ -e "$f" ]] || continue
    mv -f "$f" "${f%.tmp}"
    chmod 600 "${f%.tmp}"
  done
  printf '\n'
  note "⛔ Не создавайте AAAA-запись для $MAIL_HOSTNAME: почта работает только по IPv4."
  note "ℹ️  Записи TLSA (DANE) не нужны: ключ сертификата меняется при каждом продлении."
  note "📄 Файлы для импорта зоны (формат BIND): $DNS_DIR/import-<домен>.zone"
  note "🔁 Проверить снова: js-mail dns"
  if (( DNS_MISSING > 0 )); then
    printf '\n   %s⚠️  Не хватает обязательных записей: %d%s\n' "$C_Y" "$DNS_MISSING" "$C_0"
  else
    printf '\n   %s🎉 Все обязательные записи на месте%s\n' "$C_G" "$C_0"
  fi
}

do_dns() {
  [[ -n "$MAIL_HOSTNAME" ]] || { warn "Данных нет — сначала выполните установку."; return 0; }
  st_export_dns_if_possible
  print_dns_table
}

do_info() {
  [[ -n "$MAIL_HOSTNAME" ]] || { warn "Данных нет — сначала выполните установку."; return 0; }
  local ip aio_pass="" deployed=0
  ip=$(public_ip)
  aio_pass=$(aio_passphrase)
  if command -v docker >/dev/null && aio_deployed; then deployed=1; fi
  st_export_dns_if_possible

  hdr "🔑 АДРЕСА И ДОСТУПЫ"

  printf '\n   %s☁️  Nextcloud%s\n' "$C_B" "$C_0"
  kv "🌐" "Адрес" "https://$NC_DOMAIN"
  kv "🧭" "Мастер AIO" "$(aio_master_url)"
  if [[ -f "$AIO_READY_FLAG" ]]; then
    note "     (из интернета закрыт; из локальной сети — по адресу выше, с VPS — через туннель:"
    note "      ssh -L 8080:127.0.0.1:8080 root@$ip  →  https://localhost:8080)"
  elif behind_nat; then
    note "     (адрес для домашней сети; из интернета — https://$ip:8080, если порт 8080 проброшен)"
  fi
  if [[ $deployed -eq 1 ]]; then
    local nc_pass
    nc_pass=$(aio_nc_admin_password)
    kv "👤" "Логин" "admin"
    if [[ -n "$nc_pass" ]]; then
      kv "🔐" "Нач. пароль" "$nc_pass"
    else
      kv "🔐" "Нач. пароль" "— (показан в мастере AIO)"
    fi
    note "     Если пароль уже меняли или забыли — задать новый:"
    note "     docker exec -it --user www-data nextcloud-aio-nextcloud php occ user:resetpassword admin"
    kv "✉️ " "Веб-почта" "приложение «Почта» в Nextcloud (js-mail webmail — подробности)"
  fi
  note "     (браузер предупредит о самоподписанном сертификате — это нормально)"
  if [[ -n "$aio_pass" ]]; then kv "🔐" "Пароль-фраза" "$aio_pass"; fi
  if [[ $deployed -eq 0 ]]; then
    printf '   %s⏳ Nextcloud ещё не запущен (до этого %s отвечает 502). Следующий шаг:%s\n' "$C_Y" "$NC_DOMAIN" "$C_0"
    note "     1. Откройте мастер AIO по адресу выше и войдите по пароль-фразе."
    note "     2. Введите домен ${NC_DOMAIN} (без https://) и нажмите «Submit domain»."
    note "     3. Отметьте компоненты, нажмите «Download and start containers» и подождите 5–15 минут."
    note "     4. Мастер покажет пароль пользователя admin для входа в Nextcloud."
  fi

  printf '\n   %s📮 Почтовый сервер Stalwart%s\n' "$C_B" "$C_0"
  kv "🌐" "Админка" "https://$MAIL_HOSTNAME/admin"
  kv "👤" "Логин" "${STALWART_ADMIN_USER:-—}"
  kv "🔐" "Нач. пароль" "${STALWART_INIT_PASS:-—}"
  if [[ -n "$STALWART_API_KEY" ]]; then
    note "     Смените пароль в админке — автоматизация js-mail работает через API-ключ."
  fi

  printf '\n   %s🔀 Nginx Proxy Manager%s\n' "$C_B" "$C_0"
  kv "🌐" "Адрес" "https://$NPM_DOMAIN"
  kv "👤" "Логин" "$ADMIN_EMAIL"
  kv "🔐" "Пароль" "$ADMIN_PASSWORD"
  kv "🛟" "Без DNS" "ssh -L 8181:127.0.0.1:81 root@$ip  →  http://localhost:8181"

  printf '\n   %s📱 Почтовые программы (iPhone, Android, Outlook, Thunderbird)%s\n' "$C_B" "$C_0"
  kv "📥" "IMAP" "$MAIL_HOSTNAME · порт 993 · SSL/TLS"
  kv "📤" "SMTP" "$MAIL_HOSTNAME · порт 465 · SSL/TLS  (или 587 · STARTTLS)"
  kv "👤" "Логин" "полный адрес ящика, например ivan@$MAIL_DOMAIN"

  if [[ -n "$BACKUP_KEY" ]]; then
    printf '\n   %s💾 Бэкапы%s\n' "$C_B" "$C_0"
    kv "🗝️ " "Ключ" "$BACKUP_KEY"
    printf '   %s⚠️  Храните ключ ВНЕ сервера: без него восстановление невозможно.%s\n' "$C_Y" "$C_0"
  fi
  hdr "🔌 ПОРТЫ"
  print_ports_table
  print_dns_table
}

st_export_dns_if_possible() {
  if command -v docker >/dev/null && container_running stalwart-mail && st_has_auth; then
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

# max_post ЧАТ JSON — 0, если MAX принял сообщение (превью ссылок отключено: иначе под
# каждым сообщением появлялась бы карточка сайта)
max_post() {
  local code
  code=$(printf 'header = "Authorization: %s"\n' "$MAX_BOT_TOKEN" \
    | curl -K - -sS -m 20 -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' \
      --data "$2" "$MAX_API/messages?$(max_dest "$1")&disable_link_preview=true" 2>/dev/null || true)
  [[ "$code" == "200" ]]
}

# Куда писать: номер чата или «u<user_id>» — человек, чей чат с ботом ещё не известен
# (ящик зарегистрирован в мини-приложении); при первом его сообщении боту номер подставится
max_dest() { if [[ "$1" =~ ^u([0-9]+)$ ]]; then printf 'user_id=%s' "${BASH_REMATCH[1]}"; else printf 'chat_id=%s' "$1"; fi; }
mu_fix_chat() { # UID ЧАТ
  [[ -s "$MU_FILE" && "$2" =~ ^-?[0-9]+$ ]] || return 0
  awk -F'\t' -v u="$1" '$1 == u && $2 == "u" u { f = 1 } END { exit !f }' "$MU_FILE" || return 0
  awk -F'\t' -v OFS='\t' -v u="$1" -v c="$2" '$1 == u && $2 == "u" u { $2 = c } 1' "$MU_FILE" >"$MU_FILE.tmp" && mv "$MU_FILE.tmp" "$MU_FILE"
  chmod 600 "$MU_FILE"
}

# Все получатели оповещений: основной чат и добавленные (люди, группы)
max_chats() { printf '%s\n' $MAX_CHAT_ID $MAX_CHATS | awk 'NF && !seen[$0]++'; }

# max_send_to ЧАТ ТЕКСТ [КНОПКИ] — одно сообщение в один чат; если MAX не примет
# разметку, уходит простым текстом. MAX_SILENT=1 — без звука.
max_send_to() {
  local chat="$1" text="${2:0:3900}" kbd="${3:-}" plain n=true
  [[ "${MAX_SILENT:-0}" == "1" ]] && n=false
  [[ -n "$kbd" ]] || kbd=null
  max_post "$chat" "$(jq -cn --arg t "$text" --argjson k "$kbd" --argjson n "$n" \
    '{text: $t, format: "html", notify: $n} + (if $k then {attachments: $k} else {} end)')" && return 0
  plain=$(sed -e 's/<[^>]*>//g' -e 's/&lt;/</g; s/&gt;/>/g; s/&quot;/"/g; s/&amp;/\&/g' <<<"$text")
  max_post "$chat" "$(jq -cn --arg t "$plain" --argjson n "$n" '{text: $t, notify: $n}')"
}

# max_send ТЕКСТ [КНОПКИ] — во все чаты оповещений; текст в HTML-разметке MAX
# (<b>, <i>, <code>…). Кнопки прикрепляются, только если работает бот (js-mail bot).
max_send() {
  local text="$1" kbd="${2:-}" c rc=1
  [[ -n "$MAX_BOT_TOKEN" && -n "$MAX_CHAT_ID" ]] || return 1
  if [[ -n "$kbd" ]] && ! bot_active; then kbd=""; fi
  while read -r c; do
    if max_send_to "$c" "$text" "$kbd"; then rc=0; fi
  done < <(max_chats)
  return $rc
}

# Тихие часы (MAX_QUIET="23-8"): несрочные сообщения приходят без звука
quiet_now() { quiet_in "$MAX_QUIET"; }
# quiet_in «23-8» — сейчас внутри промежутка часов?
quiet_in() {
  [[ "${1:-}" =~ ^([0-9]{1,2})-([0-9]{1,2})$ ]] || return 1
  local f=$(( 10#${BASH_REMATCH[1]} )) t=$(( 10#${BASH_REMATCH[2]} )) hr
  hr=$(( 10#$(date +%H) ))
  if (( f > t )); then (( hr >= f || hr < t )); else (( hr >= f && hr < t )); fi
}

# max_info ТЕКСТ [КНОПКИ] — несрочное сообщение: в тихие часы без звука
max_info() { if quiet_now; then MAX_SILENT=1 max_send "$@"; else max_send "$@"; fi; }

# kb_row "Текст|действие" ... — строка кнопок; kb СТРОКА... — клавиатура для сообщения
# Действие «https://…» — кнопка-ссылка, «@app» — мини-приложение бота
kb_row() {
  local b t p
  for b in "$@"; do
    t="${b%%|*}"; p="${b#*|}"
    case "$p" in
      https://*) jq -cn --arg t "$t" --arg u "$p" '{type: "link", text: $t, url: $u}' ;;
      @app)      jq -cn --arg t "$t" --arg w "$(bot_username)" '{type: "open_app", text: $t, web_app: $w}' ;;
      *)         jq -cn --arg t "$t" --arg p "$p" '{type: "callback", text: $t, payload: $p}' ;;
    esac
  done | jq -sc .
}
kb() { printf '%s\n' "$@" | jq -sc '[{type: "inline_keyboard", payload: {buttons: .}}]'; }
# kb_grid "Текст|payload"… — кнопки по две в ряд (три в ряд MAX обрезает)
kb_grid() {
  local -a rows=()
  while (( $# > 0 )); do
    if (( $# >= 2 )); then rows+=("$(kb_row "$1" "$2")"); shift 2; else rows+=("$(kb_row "$1")"); shift; fi
  done
  kb "${rows[@]}"
}

# Экранирование для HTML-разметки MAX
h() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

# mx_msg ЭМОДЗИ ЗАГОЛОВОК [строка...] — оформленное сообщение:
#   ✅ Заголовок (жирный)
#   🖥 JS Mail · сервер (курсив)
#   (пустая строка, затем строки текста — уже в HTML, данные экранируйте через h)
# Имя сервера без ссылки: MAX делает из mail.example.com ссылку и карточку сайта под
# сообщением; точка-заменитель «․» (U+2024) выглядит так же, но ссылкой не становится
nolink() { printf '%s' "${1//./․}"; }

# Линия с именем сервера посередине: ━━━ mail․example․com ━━━ (длина — js-mail notify-width)
mx_rule() {
  local host="$1" n="$2" l r
  l=$(( (n - ${#host} - 2) / 2 )); (( l >= 2 )) || l=2
  r=$(( n - ${#host} - 2 - l )); (( r >= 2 )) || r=2
  printf '%s <i>%s</i> %s' "$(printf '━%.0s' $(seq 1 "$l"))" "$(h "$host")" "$(printf '━%.0s' $(seq 1 "$r"))"
}

# mx_msg ЗНАЧОК ЗАГОЛОВОК [СТРОКА…] — сообщение MAX. Две строки шапки: заголовок и линия
# с именем сервера; линия одной длины делает сообщения одинаковой ширины (MAX подбирает
# ширину по самой длинной строке). Короткое сообщение (одна строка текста) — без линии.
mx_msg() {
  local icon="$1" title="$2" out l n=0 host rule="${MAX_RULE:-24}"
  shift 2
  host=$(nolink "${MAIL_HOSTNAME:-$(hostname)}")
  [[ "$rule" =~ ^[0-9]+$ ]] || rule=24
  for l in "$@"; do
    [[ -z "$l" ]] || n=$(( n + 1 ))
    [[ "$l" != *$'\n'* ]] || n=$(( n + 1 ))
  done
  if (( n <= 1 || rule == 0 )); then
    out="$icon <b>$(h "$title")</b> · <i>$(h "$host")</i>"
  else
    out="$icon <b>$(h "$title")</b>"$'\n'"$(mx_rule "$host" "$rule")"
  fi
  for l in "$@"; do out+=$'\n'"$l"; done
  printf '%s' "$out"
}

# plural N один два пять — «1 событие», «2 события», «5 событий»
plural() {
  local n=$(( $1 % 100 ))
  if (( n >= 11 && n <= 14 )); then printf '%s' "$4"
  elif (( n % 10 == 1 )); then printf '%s' "$2"
  elif (( n % 10 >= 2 && n % 10 <= 4 )); then printf '%s' "$3"
  else printf '%s' "$4"; fi
}

# Заголовок и первая строка текста из готового сообщения (для коротких и ночной сводки)
mx_head() { sed -n '1{s| · <i>[^<]*</i>$||;p;q}' <<<"$1"; }
mx_first() { sed -n '2,${/^━/d;/^[[:space:]]*$/d;p;q}' <<<"$1"; }

# Уведомление, которое никогда не прерывает основную операцию: notify — важное (со звуком),
# notify_info — несрочное (в тихие часы без звука). Второй аргумент — кнопки.
notify() {
  local k="${2:-}"
  if [[ -z "$k" && "${BTN_RETRY:-0}" == "1" ]]; then k=$(kb "$(kb_row "💾 Повторить бэкап|ask:backup")"); fi
  if [[ -n "${MAX_BOT_TOKEN:-}" && -n "${MAX_CHAT_ID:-}" ]]; then
    max_send "$1" "$k" || warn "Не удалось отправить сообщение в MAX."
  fi
}
# notify_info ТЕКСТ [КНОПКИ] [full] — об удачном: заголовок и главная строка, без звука
# (full — целиком). В тихие часы не отправляется сразу, а копится в утреннюю сводку.
DIGEST_FILE="$BASE_DIR/max-digest"
notify_info() {
  [[ -n "${MAX_BOT_TOKEN:-}" && -n "${MAX_CHAT_ID:-}" ]] || return 0
  local t="$1" hd f1
  hd=$(mx_head "$t"); f1=$(mx_first "$t")
  if quiet_now; then
    { printf '%s\n' "$hd"; [[ -z "$f1" ]] || printf '      %s\n' "$f1"; printf '%s\n' "$(date +%H:%M)"; } \
      | jq -Rsc 'split("\n") | {h: .[0], t: (.[1:-2] | join("\n")), at: .[-2]}' >>"$DIGEST_FILE" 2>/dev/null && return 0
  fi
  [[ "${3:-}" == "full" ]] || t="$hd · <i>$(h "$(nolink "${MAIL_HOSTNAME:-$(hostname)}")")</i>${f1:+$'\n'$f1}"
  MAX_SILENT=1 max_send "$t" "${2:-}" || warn "Не удалось отправить сообщение в MAX."
}

# Утренняя сводка: всё несрочное за тихие часы — одним сообщением (из cron и бота)
digest_flush() {
  [[ -s "$DIGEST_FILE" ]] || return 0
  quiet_now && return 0
  local tmp="$DIGEST_FILE.$$" n l
  mv -f "$DIGEST_FILE" "$tmp" 2>/dev/null || return 0
  local -a L=()
  while IFS= read -r l; do L+=("$l"); done < <(jq -r '"\(.h) <i>\(.at)</i>" + (if .t != "" then "\n" + .t else "" end)' "$tmp" 2>/dev/null)
  n=$(grep -c . "$tmp")
  if (( ${#L[@]} > 0 )) && max_send "$(mx_msg "🌅" "За ночь: $n $(plural "$n" событие события событий)" "${L[@]}")"; then
    rm -f "$tmp"
  else
    cat "$tmp" >>"$DIGEST_FILE"; rm -f "$tmp"
  fi
}

# Длина линии под заголовком сообщений MAX (от неё зависит ширина коротких сообщений)
do_notify_width() (
  local n="${1:-}"
  max_configured || die "MAX не настроен: js-mail notify-setup"
  if [[ -z "$n" ]]; then
    kv "📏" "Линия" "$MAX_RULE символов"
    has_tty || return 0
    note "Больше — сообщения шире; если линия переносится на вторую строку, уменьшите. 0 — без линии."
    ask n "Длина линии (12–40)" "$MAX_RULE"
  fi
  [[ "$n" =~ ^[0-9]+$ ]] && (( n == 0 || (n >= 8 && n <= 60) )) || die "Длина — число от 8 до 60 или 0."
  MAX_RULE="$n"
  save_notify
  max_send "$(mx_msg "📏" "Пример ширины" "Линия: $n символов." "Так выглядят все сообщения JS Mail.")" \
    && ok "Сохранено: $n. Пример отправлен в MAX." || warn "Сохранено: $n, но MAX не принял сообщение."
)

# ---- Нагрузка сервера: процессор, память, swap, температура --------------------
SYS_HISTORY="$BASE_DIR/sys-history"
# Загрузка процессора, %: два снимка /proc/stat с паузой (по умолчанию 0,4 с)
cpu_pct() {
  local a b
  a=$(awk '/^cpu /{print $2+$3+$4+$5+$6+$7+$8+$9, $5+$6}' /proc/stat); sleep "${1:-0.4}"
  b=$(awk '/^cpu /{print $2+$3+$4+$5+$6+$7+$8+$9, $5+$6}' /proc/stat)
  awk -v a="$a" -v b="$b" 'BEGIN { split(a, x, " "); split(b, y, " "); t = y[1] - x[1]; i = y[2] - x[2]; printf "%d", (t > 0 ? (t - i) * 100 / t + 0.5 : 0) }'
}
mem_pct() { awk '/^MemAvailable:/{a=$2} /^MemTotal:/{t=$2} END{printf "%d", (t > 0 ? (t-a)*100/t + 0.5 : 0)}' /proc/meminfo; }
# Самая горячая температура датчиков, °C (пусто — датчиков нет, как в большинстве виртуалок)
cpu_temp() {
  local f t m=""
  for f in /sys/class/thermal/thermal_zone*/temp /sys/class/hwmon/hwmon*/temp1_input; do
    [[ -r "$f" ]] || continue
    t=$(<"$f"); [[ "$t" =~ ^[0-9]+$ ]] || continue
    (( t > 1000 )) && t=$(( t / 1000 ))
    (( t > 0 && t < 130 )) || continue
    [[ -n "$m" ]] && (( m >= t )) || m=$t
  done
  printf '%s' "$m"
}
# Раз в 10 минут из цикла бота: «время процессор% память%», 144 записи — сутки
sys_history_add() {
  local last=0 c
  [[ -r "$SYS_HISTORY" ]] && last=$(tail -n 1 "$SYS_HISTORY" | cut -d' ' -f1)
  (( $(date +%s) - ${last:-0} >= 590 )) || return 0
  c=$(cpu_pct 1)
  { [[ -r "$SYS_HISTORY" ]] && tail -n 143 "$SYS_HISTORY"; printf '%s %s %s\n' "$(date +%s)" "$c" "$(mem_pct)"; } >"$SYS_HISTORY.tmp"
  mv "$SYS_HISTORY.tmp" "$SYS_HISTORY"
}
# JSON для «Обзора»: {cpu, load[3], cores, temp, swap{used,total}, cont{run,all}, hist[[ts,cpu,mem]…]}
sys_json() {
  local l1 l5 l15 st sw cr ca
  read -r l1 l5 l15 _ </proc/loadavg
  sw=$(awk '/^SwapTotal:/{t=$2} /^SwapFree:/{f=$2} END{printf "%d %d", (t-f)*1024, t*1024}' /proc/meminfo)
  cr=$(docker ps -q 2>/dev/null | grep -c . || true); ca=$(docker ps -aq 2>/dev/null | grep -c . || true)
  st=$( { [[ -r "$SYS_HISTORY" ]] && cat "$SYS_HISTORY"; } | awk 'NF == 3 { printf "[%d,%d,%d]\n", $1, $2, $3 }' | jq -sc .)
  jq -cn --arg c "$(cpu_pct)" --arg l1 "$l1" --arg l5 "$l5" --arg l15 "$l15" --arg n "$(nproc 2>/dev/null || echo 1)" --arg t "$(cpu_temp)" \
    --arg su "${sw% *}" --arg stt "${sw#* }" --arg cr "${cr:-0}" --arg ca "${ca:-0}" --argjson h "${st:-[]}" \
    '{cpu: ($c | tonumber? // 0), load: [$l1, $l5, $l15] | map(tonumber? // 0), cores: ($n | tonumber? // 1), temp: ($t | tonumber? // null),
      swap: {used: ($su | tonumber? // 0), total: ($stt | tonumber? // 0)}, cont: {run: ($cr | tonumber? // 0), all: ($ca | tonumber? // 0)}, hist: $h}'
}
# Строка-график за сутки для бота: ▁▂▃… по часам; КОЛОНКА 2 — процессор, 3 — память
sys_spark() {
  [[ -r "$SYS_HISTORY" ]] || return 0
  awk -v c="${1:-2}" -v now="$(date +%s)" 'NF == 3 && now - $1 < 86400 { h = int((now - $1) / 3600); s[h] += $c; n[h]++ }
    END { split("▁ ▂ ▃ ▄ ▅ ▆ ▇ █", b, " "); o = ""; k = 0
      for (h = 23; h >= 0; h--) { if (!n[h]) continue; v = s[h] / n[h]; i = int(v / 12.5) + 1; if (i > 8) i = 8; o = o b[i]; k++ }
      if (k >= 3) print o }' "$SYS_HISTORY"
}

# ---- Прогноз заполнения диска ------------------------------------------------
DISK_HISTORY="$BASE_DIR/disk-history"
# Раз в сутки: «время занято_КБ»; хранится 60 записей
disk_history_add() {
  local last=0 used
  [[ -r "$DISK_HISTORY" ]] && last=$(tail -n 1 "$DISK_HISTORY" | cut -d' ' -f1)
  (( $(date +%s) - ${last:-0} >= 72000 )) || return 0
  used=$(df -k --output=used / | tail -n 1 | tr -dc '0-9')
  [[ -n "$used" ]] || return 0
  { [[ -r "$DISK_HISTORY" ]] && tail -n 59 "$DISK_HISTORY"; printf '%s %s\n' "$(date +%s)" "$used"; } >"$DISK_HISTORY.tmp"
  mv "$DISK_HISTORY.tmp" "$DISK_HISTORY"
}
# Через сколько дней кончится место при нынешнем росте (пусто — данных мало или не растёт)
disk_days_left() {
  local avail now used
  [[ -r "$DISK_HISTORY" ]] || return 0
  avail=$(df -k --output=avail / | tail -n 1 | tr -dc '0-9')
  used=$(df -k --output=used / | tail -n 1 | tr -dc '0-9')
  now=$(date +%s)
  # Самая старая запись не старше 30 дней и не моложе 3 дней
  awk -v now="$now" -v used="$used" -v avail="$avail" '
    now - $1 <= 30 * 86400 && now - $1 >= 3 * 86400 && !t0 { t0 = $1; u0 = $2 }
    END {
      if (!t0) exit
      rate = (used - u0) / ((now - t0) / 86400)
      if (rate <= 0) exit
      printf "%d", avail / rate
    }' "$DISK_HISTORY"
}

# ---- Статистика почты: отправлено, принято, спам (из журнала Stalwart) ---------
# Считает и cron (раз в 30 минут), и бот (раз в минуту) — кто первый, тот и считает.
STATS_DIR="$BASE_DIR/stats"
SEND_LIMIT_FILE="$BASE_DIR/send-limit"

# Порог «подозрительной рассылки»: писем на внешние адреса за час с одного ящика (0 — выкл)
send_limit() {
  local v
  v=$(cat "$SEND_LIMIT_FILE" 2>/dev/null || true)
  if [[ "$v" =~ ^[0-9]+$ ]]; then printf '%s' "$v"; else printf '100'; fi
}

# log_list ПОЛЕ СТРОКА — значения поля-списка из строки журнала: to = ["a", "b"]
log_list() {
  local v
  v=$(sed -n "s/.*[ ,]$1 = \\[\\([^]]*\\)\\].*/\\1/p" <<<"$2" | head -n 1)
  if [[ -n "$v" ]]; then tr ',' '\n' <<<"$v" | tr -d '" ' | sed '/^$/d'
  else log_field "$1" "$2"; fi
}

# Снимок размеров ящиков на начало месяца (для отчёта за месяц)
stats_boxes_snapshot() {
  local f
  f="$STATS_DIR/boxes-$(date +%Y-%m)"
  [[ -s "$f" ]] && return 0
  st_cli query account --fields emailAddress,usedDiskQuota --json 2>/dev/null \
    | jq -r 'select(.emailAddress) | "\(.emailAddress)\t\(.usedDiskQuota // 0)"' >"$f.tmp" 2>/dev/null \
    && [[ -s "$f.tmp" ]] && mv "$f.tmp" "$f"
  rm -f "$f.tmp"
}

mail_stats_scan() {
  local since now l mon dd from t d n ext first kind nowe doms add="" recent=""
  container_running stalwart-mail || return 0
  mkdir -p "$STATS_DIR"; chmod 700 "$STATS_DIR"
  exec 6>"$STATS_DIR/.lock"
  flock -n 6 || return 0
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ); nowe=$(date +%s)
  since=$(cat "$STATS_DIR/since" 2>/dev/null || true)
  echo "$now" >"$STATS_DIR/since"
  [[ -s "$STATS_DIR/started" ]] || date +%s >"$STATS_DIR/started"
  stats_boxes_snapshot
  [[ -n "$since" ]] || return 0
  doms=" $(mail_domains | tr '\n' ' ' | tr '[:upper:]' '[:lower:]') "
  while IFS= read -r l; do
    mon="${l:0:7}"; dd="${l:8:2}"
    [[ "$mon" =~ ^[0-9]{4}-[0-9]{2}$ && "$dd" =~ ^[0-9]{2}$ ]] || { mon=$(date +%Y-%m); dd=$(date +%d); }
    case "$l" in
      *"(queue.authenticated-message-queued)"*)
        from=$(log_field from "$l"); from="${from,,}"
        [[ -n "$from" && "$from" != "$TEST_USER@"* ]] || continue
        n=0; ext=0; first=""
        while IFS= read -r t; do
          [[ -n "$t" ]] || continue
          n=$(( n + 1 )); d="${t##*@}"
          if [[ "$doms" != *" ${d,,} "* ]]; then ext=$(( ext + 1 )); [[ -n "$first" ]] || first="$t"; fi
        done < <(log_list to "$l")
        add+="$mon out 1"$'\n'"$mon rcpt $n"$'\n'"$mon out:$from 1"$'\n'"$mon day:$dd:out 1"$'\n'
        (( ext == 0 )) || recent+="$nowe $from $ext $first"$'\n' ;;
      *"(message-ingest.ham)"*|*"(message-ingest.spam)"*)
        kind=in; [[ "$l" == *"(message-ingest.spam)"* ]] && kind=spam
        while IFS= read -r t; do
          [[ -n "$t" ]] || continue
          add+="$mon $kind 1"$'\n'"$mon $kind:${t,,} 1"$'\n'"$mon day:$dd:$kind 1"$'\n'
        done < <(log_list to "$l") ;;
      *"(security."*)
        add+="$mon ban 1"$'\n' ;;
    esac
  done < <(docker logs --since "$since" stalwart-mail 2>&1 \
    | grep -E '\((queue\.authenticated-message-queued|message-ingest\.(ham|spam)|security\.[a-z-]*(ban|block)[a-z-]*)\)' || true)
  if [[ -n "$add" ]]; then
    while read -r mon; do
      grep "^$mon " <<<"$add" | cut -d' ' -f2- >>"$STATS_DIR/$mon"
      # Сжимаем: одна строка на ключ
      if (( $(wc -l <"$STATS_DIR/$mon") > 3000 )); then
        awk '{ s[$1] += $2 } END { for (k in s) print k, s[k] }' "$STATS_DIR/$mon" >"$STATS_DIR/$mon.tmp" && mv "$STATS_DIR/$mon.tmp" "$STATS_DIR/$mon"
      fi
    done < <(cut -d' ' -f1 <<<"$add" | sort -u | grep -E '^[0-9]{4}-[0-9]{2}$')
  fi
  # Отправка на внешние адреса за последний час — признак взломанного ящика
  { [[ -r "$STATS_DIR/out-recent" ]] && awk -v t=$(( nowe - 7200 )) '$1 >= t' "$STATS_DIR/out-recent"; printf '%s' "$recent"; } \
    >"$STATS_DIR/out-recent.tmp" 2>/dev/null && mv "$STATS_DIR/out-recent.tmp" "$STATS_DIR/out-recent"
  [[ -n "$recent" ]] && send_alert_check
  return 0
}

send_alert_check() {
  local lim from cnt first last=0 nowe
  lim=$(send_limit); (( lim > 0 )) || return 0
  nowe=$(date +%s)
  while read -r from cnt first; do
    [[ -n "$from" ]] && (( cnt > lim )) || continue
    last=$(awk -v f="$from" '$1 == f { print $2 }' "$STATS_DIR/send-alerted" 2>/dev/null | tail -n 1)
    (( nowe - ${last:-0} > 6 * 3600 )) || continue
    { grep -v "^$from " "$STATS_DIR/send-alerted" 2>/dev/null; echo "$from $nowe"; } >"$STATS_DIR/send-alerted.tmp"
    mv "$STATS_DIR/send-alerted.tmp" "$STATS_DIR/send-alerted"
    printf '%s подозрительная рассылка: %s — %s писем за час\n' "$(date -Is)" "$from" "$cnt"
    notify "$(mx_msg "🚨" "Подозрительная рассылка" \
      "📮 <b>$(h "$from")</b> за час отправил <b>$cnt</b> писем на внешние адреса (порог $lim)." \
      "✉️ Например: $(h "$first")" "" \
      "Если это не он — пароль, скорее всего, украли и с ящика идёт спам. Тогда домен могут внести в спам-листы.")" \
      "$(kb_grid "⛔ Запретить отправку|ask:sendoff:$from" "🔐 Новый пароль|ask:mbpass:$from" "📬 Очередь|queue" "✅ Это нормально|ok")"
  done < <(awk -v t=$(( nowe - 3600 )) '$1 >= t { c[$2] += $3; if (!($2 in f)) f[$2] = $4 } END { for (k in c) print k, c[k], f[k] }' "$STATS_DIR/out-recent" 2>/dev/null)
}

# ---- Запрет отправки для ящика (право emailSend в Stalwart) -------------------
# mb_send_state ID — on (может отправлять) | off (запрещено)
mb_send_state() {
  st_cli get account "$1" --json 2>/dev/null \
    | jq -r 'if (.permissions["@type"] == "Merge" and (.permissions.disabledPermissions.emailSend // false)) then "off" else "on" end' 2>/dev/null
}

mb_send() {
  local addr="${1:-}" act="${2:-}" id cur perms r
  if [[ -z "$addr" ]]; then has_tty || die "Использование: js-mail mailbox send <ящик> on|off"; ask addr "Адрес ящика"; fi
  addr=$(mb_addr "$addr")
  mb_need_stalwart
  id=$(mb_find "$addr")
  if [[ -z "$act" ]]; then
    kv "✉️ " "Отправка с $addr" "$( [[ "$(mb_send_state "$id")" == off ]] && echo "запрещена" || echo "разрешена")"
    has_tty || return 0
    ask act "off — запретить отправку, on — разрешить" "off"
  fi
  cur=$(st_cli get account "$id" --json 2>/dev/null | jq -c '.permissions // {"@type": "Inherit"}') || die "Stalwart не ответил."
  [[ "$(jq -r '.["@type"]' <<<"$cur")" != "Replace" ]] || die "У $addr права заданы вручную (Replace) — измените их в админке Stalwart."
  case "$act" in
    off) perms=$(jq -c 'if .["@type"] == "Merge" then .disabledPermissions.emailSend = true
                        else {"@type": "Merge", disabledPermissions: {emailSend: true}, enabledPermissions: {}} end' <<<"$cur") ;;
    on)  perms=$(jq -c 'if .["@type"] == "Merge" then (del(.disabledPermissions.emailSend)
                        | if ((.disabledPermissions // {}) | length) == 0 and ((.enabledPermissions // {}) | length) == 0
                          then {"@type": "Inherit"} else . end) else . end' <<<"$cur") ;;
    *) die "Действие — on или off." ;;
  esac
  r=$(jm "$(jq -cn --arg i "$id" --argjson p "$perms" '[["x:Account/set", {update: {($i): {permissions: $p}}}, "0"]]')" 2>/dev/null)
  jq -e --arg i "$id" '.methodResponses[0][1].updated | has($i)' >/dev/null 2>&1 <<<"$r" \
    || die "Stalwart не изменил права: $(jq -c '.methodResponses[0][1].notUpdated // .' <<<"$r" 2>/dev/null)"
  if [[ "$act" == off ]]; then
    ok "Отправка с $addr запрещена: войти можно, письма читаются, но отправить нельзя."
    note "Смените пароль (js-mail mailbox passwd $addr), потом разрешите отправку: js-mail mailbox send $addr on"
  else
    ok "Отправка с $addr снова разрешена."
  fi
}

do_send_limit() (
  local v="${1:-}"
  if [[ -z "$v" ]]; then
    kv "🚨" "Порог рассылки" "$( (( $(send_limit) > 0 )) && echo "$(send_limit) писем на внешние адреса в час с одного ящика" || echo "выключен")"
    has_tty || return 0
    note "Если ящик отправит больше — придёт сообщение в MAX с кнопками «Запретить отправку» и «Новый пароль»."
    ask v "Писем в час (off — не следить)" "$(send_limit)"
  fi
  case "$v" in off|0) v=0 ;; esac
  [[ "$v" =~ ^[0-9]+$ ]] || die "Число писем в час или off."
  echo "$v" >"$SEND_LIMIT_FILE"
  if (( v > 0 )); then ok "Порог рассылки: $v писем на внешние адреса в час."; else ok "Слежение за рассылкой выключено."; fi
)

# ---- postmaster@ для отчётов DMARC и TLS-RPT ------------------------------------
# В DNS указано rua=mailto:postmaster@домен. Stalwart сам разбирает отчёты, но адрес
# должен существовать — добавляем псевдоним к главному ящику домена (admin@ или первому).
postmaster_missing() {
  local accts d did
  accts=$(st_cli query account --fields emailAddress,aliases,domainId --json 2>/dev/null | jq -sc . 2>/dev/null) || return 0
  while read -r d; do
    [[ -n "$d" ]] || continue
    did=$(st_domain_id "$d")
    [[ -n "$did" ]] || continue
    jq -e --arg a "postmaster@$d" --arg did "$did" 'any(.[]; ((.emailAddress // "") | ascii_downcase) == $a
        or any(.aliases // {} | .[]; .name == "postmaster" and .domainId == $did))' >/dev/null 2>&1 <<<"$accts" \
      || printf '%s\n' "$d"
  done < <(mail_domains)
}

postmaster_ensure() {
  local d target
  container_running stalwart-mail && st_has_auth || return 0
  if [[ "$(st_cli get reportsettings --json 2>/dev/null | jq -r '.inboundReportForwarding // empty')" == "true" ]]; then
    # Отчёты разбирает Stalwart, js-mail присылает сводку — XML-письма в ящик не нужны
    st_cli update reportsettings --field inboundReportForwarding=false >/dev/null 2>&1 && st_reload >/dev/null 2>&1 || true
  fi
  while read -r d; do
    [[ -n "$d" ]] || continue
    target=""
    [[ -n "$(mb_resolve "admin@$d")" ]] && target="admin@$d"
    [[ -n "$target" ]] || target=$(st_cli query account --fields emailAddress --json 2>/dev/null \
      | jq -r --arg d "@$d" 'select((.emailAddress // "") | ascii_downcase | endswith($d)) | .emailAddress' 2>/dev/null \
      | grep -v "^$TEST_USER@" | head -n 1)
    [[ -n "$target" ]] || continue
    ( mb_alias "$target" add "postmaster@$d" ) >/dev/null 2>&1 && log "postmaster@$d → $target (для отчётов DMARC и TLS)"
  done < <(postmaster_missing)
  return 0
}

# ---- Отчёты DMARC: кто отправляет письма от имени ваших доменов ------------------
# dmarc_json ДНЕЙ — сводка отчётов, полученных за N дней
dmarc_json() {
  local since
  since=$(date -u -d "-${1:-7} days" +%Y-%m-%dT%H:%M:%SZ)
  jm "$(jq -cn '[["x:DmarcExternalReport/query", {}, "0"],
    ["x:DmarcExternalReport/get", {"#ids": {resultOf: "0", name: "x:DmarcExternalReport/query", path: "/ids"},
      properties: ["receivedAt", "from", "report"]}, "1"]]')" 2>/dev/null \
  | jq -c --arg s "$since" '
      def arr: if type == "object" then [.[]] elif type == "array" then . else [] end;
      [.methodResponses[1][1].list[]? | select((.receivedAt // "") >= $s)] as $r
      | [$r[] | .report as $p | ($p.records | arr)[] | {ip: (.sourceIp // "?"), n: (.count // 0),
          dom: (.headerFrom // ($p.policyDomain // "")), dkim: (.evaluatedDkim // "?"), spf: (.evaluatedSpf // "?"),
          ok: ((.evaluatedDkim == "pass") or (.evaluatedSpf == "pass"))}] as $rows
      | {reports: ($r | length), orgs: ($r | map(.report.orgName // "?") | unique),
         pass: ([$rows[] | select(.ok) | .n] | add // 0), passips: ([$rows[] | select(.ok) | .ip] | unique | length),
         fail: ([$rows[] | select(.ok | not) | .n] | add // 0),
         failips: ([$rows[] | select(.ok | not)] | group_by(.ip)
                   | map({ip: .[0].ip, n: (map(.n) | add), dom: .[0].dom, dkim: .[0].dkim, spf: .[0].spf}) | sort_by(-.n) | .[0:5])}'
}

# dmarc_lines ДНЕЙ — строки сводки (HTML для MAX); код 2 — есть письма, не прошедшие проверку
dmarc_lines() {
  local j days="${1:-7}" ip n dom dk sp ptr
  j=$(dmarc_json "$days") || return 1
  [[ -n "$j" ]] || return 1
  if [[ "$(jq -r .reports <<<"$j")" == "0" ]]; then
    printf '%s\n' "📭 За $days дн. отчётов не было." \
      "Их присылают Gmail, Mail.ru, Яндекс и др., получив ваши письма, — на postmaster@ваш-домен."
    return 0
  fi
  printf '%s\n' "📨 Отчётов: <b>$(jq -r .reports <<<"$j")</b> от $(h "$(jq -r '.orgs | join(", ")' <<<"$j")")"
  printf '%s\n' "✅ Прошли проверку: <b>$(jq -r .pass <<<"$j")</b> писем с $(jq -r .passips <<<"$j") сервер(ов)"
  if [[ "$(jq -r .fail <<<"$j")" == "0" ]]; then
    printf '%s\n' "❌ Не прошли: 0 — от вашего имени никто посторонний не отправлял"
    return 0
  fi
  printf '%s\n' "❌ Не прошли: <b>$(jq -r .fail <<<"$j")</b> писем:"
  while IFS=$'\x1f' read -r ip n dom dk sp; do
    ptr=$(dnsq +short -x "$ip" 2>/dev/null | head -n 1); ptr="${ptr%.}"
    printf '%s\n' "• <code>$(h "$ip")</code>${ptr:+ ($(h "$(nolink "$ptr")"))} — $n · $(h "$(nolink "$dom")") · SPF $( [[ $sp == pass ]] && echo ✔ || echo ✖) DKIM $( [[ $dk == pass ]] && echo ✔ || echo ✖)"
  done < <(jq -r '.failips[] | [.ip, (.n | tostring), .dom, .dkim, .spf] | join("\u001f")' <<<"$j")
  printf '%s\n' "" "Если это ваш сервис (сайт, рассылка, 1С) — добавьте его в SPF (js-mail dns)." \
    "Если нет — кто-то подделывает ваш адрес; DMARC отправляет такие письма в «Спам»."
  return 2
}

do_dmarc() (
  set +e
  local days="${1:-7}" cron="" out rc
  [[ "$days" == "--cron" ]] && { cron=1; days=7; }
  [[ "$days" =~ ^[0-9]+$ ]] || die "Использование: js-mail dmarc [дней]"
  container_running stalwart-mail && st_has_auth || die "Stalwart не запущен."
  postmaster_ensure
  out=$(dmarc_lines "$days"); rc=$?
  (( rc != 1 )) || die "Stalwart не вернул отчёты DMARC."
  if [[ -z "$cron" ]]; then
    hdr "📊 DMARC ЗА $days ДН."
    sed -e 's/<[^>]*>//g' -e 's/&lt;/</g; s/&gt;/>/g; s/&amp;/\&/g; s/․/./g' -e 's/^/   /' <<<"$out"
    note "Отчёты принимает адрес postmaster@домен (создаётся сам). Сводка в MAX — по понедельникам."
    return 0
  fi
  grep -q '^📨' <<<"$out" || return 0
  if (( rc == 2 )); then
    notify "$(mx_msg "📊" "DMARC: есть чужие письма от вашего имени" "${out}")" "$(kb "$(kb_row "🌍 DNS-записи|job:dns" "📋 Меню|menu")")"
  else
    notify_info "$(mx_msg "📊" "DMARC за неделю: всё в порядке" "$(sed -n 2p <<<"$out")" "$(sed -n 1p <<<"$out")")"
  fi
)

# ---- Отчёт за месяц -----------------------------------------------------------
# stats_sum МЕСЯЦ КЛЮЧ — сумма счётчика; stats_top МЕСЯЦ ПРЕФИКС N — «адрес n» по убыванию
stats_sum() { awk -v k="$2" '$1 == k { s += $2 } END { printf "%d", s }' "$STATS_DIR/$1" 2>/dev/null || echo 0; }
stats_top() {
  awk -v p="$2:" 'index($1, p) == 1 { s[substr($1, length(p) + 1)] += $2 } END { for (k in s) print s[k], k }' "$STATS_DIR/$1" 2>/dev/null \
    | sort -rn | head -n "$3"
}

# day_vals С_ДАТЫ ДНЕЙ ВИД — счётчики писем по дням (in, out, spam) через пробел
day_vals() {
  local from="$1" n="$2" kind="$3" i d m files=() seen=" "
  for (( i = 0; i < n; i++ )); do
    m=$(date -d "$from +$i day" +%Y-%m)
    [[ "$seen" == *" $m "* ]] && continue
    seen+="$m "
    [[ -r "$STATS_DIR/$m" ]] && files+=("$STATS_DIR/$m")
  done
  { for d in "${files[@]}"; do awk -v m="${d##*/}" -v k="$kind" '$1 ~ /^day:/ { split($1, a, ":"); if (a[3] == k) s[m "-" a[2]] += $2 } END { for (x in s) print x, s[x] }' "$d"; done; } \
    | awk -v from="$from" -v n="$n" 'BEGIN { for (i = 0; i < n; i++) { cmd = "date -d \"" from " +" i " day\" +%Y-%m-%d"; cmd | getline d; close(cmd); o[i] = d } }
        { v[$1] = $2 } END { for (i = 0; i < n; i++) printf "%s%d", (i ? " " : ""), v[o[i]] + 0; print "" }'
}

# spark ЧИСЛА… — «▁▂▃▅▇»: высота столбика по доле от максимума (ноль — «▁»)
spark() {
  local -a b=(▁ ▂ ▃ ▄ ▅ ▆ ▇ █)
  local v max=0 out=""
  for v in "$@"; do (( v > max )) && max=$v; done
  for v in "$@"; do
    if (( max == 0 || v == 0 )); then out+="▁"; else out+="${b[$(( (v * 7 + max - 1) / max ))]}"; fi
  done
  printf '%s' "$out"
}

# spark_line ПОДПИСЬ С_ДАТЫ ДНЕЙ ВИД — «📥 ▁▂▅▇▃ макс. 41» (пусто, если писем не было)
spark_line() {
  local -a v
  read -ra v <<<"$(day_vals "$2" "$3" "$4")"
  local x max=0 sum=0
  for x in "${v[@]}"; do sum=$(( sum + x )); (( x > max )) && max=$x; done
  (( sum > 0 )) || return 0
  printf '%s <code>%s</code> <i>макс. %s в день</i>' "$1" "$(spark "${v[@]}")" "$max"
}

report_month() (
  set +e
  set +o pipefail
  local m="${1:-}" nxt mname inn spam out rcpt bans f2b started disk0 disk1 a u0 u1 n
  [[ -n "$m" ]] || m=$(date -d "$(date +%Y-%m-15) -1 month" +%Y-%m)
  [[ "$m" =~ ^[0-9]{4}-[0-9]{2}$ ]] || die "Использование: js-mail report month [ГГГГ-ММ]"
  nxt=$(date -d "$m-15 +1 month" +%Y-%m)
  mname=$(LC_ALL=C date -d "$m-01" +%m.%Y)
  local -a L=()
  inn=$(stats_sum "$m" in); spam=$(stats_sum "$m" spam); out=$(stats_sum "$m" out); rcpt=$(stats_sum "$m" rcpt)
  started=$(cat "$STATS_DIR/started" 2>/dev/null || echo 0)
  if [[ ! -s "$STATS_DIR/$m" ]]; then
    L+=("📭 Статистики писем за этот месяц нет (она собирается с $(date -d "@${started:-0}" +%d.%m.%Y 2>/dev/null || echo "версии 1.15"))")
  else
    (( started > $(date -d "$m-01" +%s) )) && L+=("<i>Статистика собирается с $(date -d "@$started" +%d.%m.%Y) — месяц неполный</i>")
    L+=("<b>📨 Письма</b>")
    L+=("📥 Принято: <b>$inn</b>$( (( inn + spam > 0 )) && printf ' · 🗑️ в «Спам»: %d (%d%%)' "$spam" $(( spam * 100 / (inn + spam) )))")
    L+=("📤 Отправлено: <b>$out</b> (получателей: $rcpt)")
    local sl ndays
    ndays=$(date -d "$nxt-01 -1 day" +%d); ndays=$(( 10#$ndays ))
    sl=$(spark_line "📥" "$m-01" "$ndays" in); [[ -z "$sl" ]] || L+=("$sl")
    sl=$(spark_line "📤" "$m-01" "$ndays" out); [[ -z "$sl" ]] || L+=("$sl")
    [[ -z "$(spark_line x "$m-01" "$ndays" in)$(spark_line x "$m-01" "$ndays" out)" ]] || L+=("<i>по дням: 1 → $ndays число</i>")
    while read -r n a; do [[ -n "$a" ]] && L+=("   ▫️ $(h "$a") — отправил $n"); done < <(stats_top "$m" out 3)
    while read -r n a; do [[ -n "$a" ]] && L+=("   ▫️ $(h "$a") — получил $n"); done < <(stats_top "$m" in 3)
  fi
  # Рост ящиков: снимок на начало месяца → снимок на начало следующего (или сейчас)
  if [[ -s "$STATS_DIR/boxes-$m" ]]; then
    local cur
    if [[ -s "$STATS_DIR/boxes-$nxt" ]]; then cur=$(<"$STATS_DIR/boxes-$nxt")
    else cur=$(st_cli query account --fields emailAddress,usedDiskQuota --json 2>/dev/null | jq -r 'select(.emailAddress) | "\(.emailAddress)\t\(.usedDiskQuota // 0)"'); fi
    L+=("" "<b>📮 Ящики</b>")
    u0=$(awk -F'\t' '{ s += $2 } END { printf "%d", s }' "$STATS_DIR/boxes-$m")
    u1=$(awk -F'\t' '{ s += $2 } END { printf "%d", s }' <<<"$cur")
    L+=("💽 Всего: $(human_bytes "$u1") ($( (( u1 >= u0 )) && echo "+$(human_bytes $(( u1 - u0 )))" || echo "−$(human_bytes $(( u0 - u1 )))") за месяц)")
    while IFS=$'\t' read -r a n; do
      [[ -n "$a" ]] && (( n > 0 )) && L+=("   ▫️ $(h "$a") +$(human_bytes "$n")")
    done < <(awk -F'\t' 'NR == FNR { s[$1] = $2; next } { print $1 "\t" ($2 - s[$1]) }' "$STATS_DIR/boxes-$m" <(printf '%s\n' "$cur") | sort -t$'\t' -k2 -rn | head -n 3)
  fi
  # Диск: по истории занятого места
  if [[ -r "$DISK_HISTORY" ]]; then
    disk0=$(awk -v t="$(date -d "$m-01" +%s)" '$1 >= t { print $2; exit }' "$DISK_HISTORY")
    disk1=$(tail -n 1 "$DISK_HISTORY" | cut -d' ' -f2)
    [[ -n "$disk0" && -n "$disk1" ]] && L+=("" "💽 Диск сервера: $(human_bytes $(( disk1 * 1024 ))) ($( (( disk1 >= disk0 )) && echo "+$(human_bytes $(( (disk1 - disk0) * 1024 )))" || echo "−$(human_bytes $(( (disk0 - disk1) * 1024 )))"))")
  fi
  # Атаки: блокировки Fail2ban и Stalwart за месяц
  f2b=$( { cat /var/log/fail2ban.log /var/log/fail2ban.log.1 2>/dev/null; zcat /var/log/fail2ban.log.*.gz 2>/dev/null; } | grep -c "^$m.* Ban ")
  bans=$(stats_sum "$m" ban)
  L+=("" "🛡️ Заблокировано атак: <b>$(( f2b + bans ))</b> (Fail2ban: $f2b, Stalwart: $bans)")
  # Nextcloud
  if nc_ready 2>/dev/null; then
    n=$(nc_occ user:list --output=json 2>/dev/null | jq 'length' 2>/dev/null)
    [[ -n "$n" ]] && L+=("☁️ Nextcloud: пользователей $n")
  fi
  local text
  text=$(mx_msg "📅" "Отчёт за $mname" "${L[@]}")
  if [[ "${REPORT_QUIET:-0}" != "1" ]]; then
    hdr "📅 ОТЧЁТ ЗА $mname"
    sed -e '1,2d' -e 's/<[^>]*>//g' -e 's/&lt;/</g; s/&gt;/>/g; s/&amp;/\&/g' -e 's/^/   /' <<<"$text"
  fi
  if max_configured; then
    max_send "$text" "$(kb "$(kb_row "📋 Меню|menu")")" >/dev/null \
      && { [[ "${REPORT_QUIET:-0}" == "1" ]] || ok "Отчёт отправлен в MAX."; }
  fi
)

# ---- Nextcloud: пользователи, место, пароли, обновления приложений --------------
# nc_user_rows — uid, имя, email, включён, последний вход (разделитель \x1f: пустые поля не теряются)
nc_user_rows() {
  nc_occ user:list --info --output=json 2>/dev/null | jq -r 'to_entries[] | [.key, (.value.display_name // .key),
      (.value.email // ""), (if .value.enabled == false then "off" else "on" end), ((.value.last_seen // "")[0:10])] | join("\u001f")' 2>/dev/null
}
# nc_user_used UID — занято, байт
nc_user_used() { nc_occ user:info "$1" --output=json 2>/dev/null | jq -r '.storage.used // 0' 2>/dev/null; }
nc_app_updates() { nc_occ app:update --showonly 2>/dev/null | grep -v -e 'up-to-date' -e '^$' || true; }

nc_need() {
  container_running nextcloud-aio-nextcloud && nc_ready || die "Nextcloud не запущен (или ещё не установлен в мастере AIO)."
}

do_nextcloud() (
  local sub="${1:-status}" u p v w l out
  shift || true
  nc_need
  case "$sub" in
    status|users)
      hdr "☁️  NEXTCLOUD"
      v=$(nc_occ status --output=json 2>/dev/null | jq -r '.versionstring // "?"')
      kv "🏷️ " "Версия" "$v$(nc_occ status --output=json 2>/dev/null | jq -r 'if .maintenance then " · режим обслуживания!" else "" end')"
      out=$(nc_app_updates)
      kv "🧩" "Приложения" "$( [[ -n "$out" ]] && echo "есть обновления: $(wc -l <<<"$out") — js-mail nextcloud apps update" || echo "обновлены")"
      printf '\n'
      while IFS=$'\x1f' read -r u p v w l; do
        [[ -n "$u" ]] || continue
        printf '   %s %s%s%s  %s  %s%s\n' "$( [[ $w == on ]] && echo "👤" || echo "⛔")" "$C_V" "$u" "$C_0" "$p" \
          "${C_D}занято $(human_bytes "$(nc_user_used "$u")"), вход: ${l:-никогда}" "$C_0"
      done < <(nc_user_rows)
      note "Пароль: js-mail nextcloud passwd <пользователь> · отключить: js-mail nextcloud disable <пользователь>" ;;
    passwd)
      u="${1:-}"; [[ -n "$u" ]] || { has_tty || die "Использование: js-mail nextcloud passwd <пользователь>"; ask u "Пользователь Nextcloud"; }
      nc_occ user:info "$u" >/dev/null 2>&1 || die "Пользователя $u в Nextcloud нет."
      p="${NC_PASSWORD:-}"
      if [[ -z "$p" ]] && has_tty; then ask p "Новый пароль (Enter — сгенерировать)" ""; fi
      [[ -n "$p" ]] || p=$(gen_password)
      out=$(nc_occ_pass "$p" user:resetpassword --password-from-env "$u" 2>&1) || die "Nextcloud не сменил пароль: $(tail -n 2 <<<"$out" | tr '\n' ' ')"
      ok "Пароль пользователя $u в Nextcloud изменён."
      kv "🔐" "Пароль" "$p"
      [[ "$u" != *@* ]] || note "Пароль почтового ящика $u не меняется: js-mail mailbox passwd $u" ;;
    disable|enable)
      u="${1:-}"; [[ -n "$u" ]] || { has_tty || die "Использование: js-mail nextcloud $sub <пользователь>"; ask u "Пользователь Nextcloud"; }
      nc_occ "user:$sub" "$u" >/dev/null 2>&1 || die "Nextcloud не выполнил user:$sub $u."
      if [[ "$sub" == disable ]]; then ok "Пользователь $u отключён: войти в Nextcloud нельзя, файлы сохранены."; else ok "Пользователь $u включён."; fi ;;
    apps)
      if [[ "${1:-}" == "update" ]]; then
        out=$(nc_occ app:update --all 2>&1) || die "Обновление приложений не удалось: $(tail -n 3 <<<"$out" | tr '\n' ' ')"
        ok "Приложения Nextcloud обновлены."
        grep -i 'updated' <<<"$out" | sed 's/^/   /' || true
      else
        out=$(nc_app_updates)
        if [[ -n "$out" ]]; then sed 's/^/   /' <<<"$out"; note "Обновить: js-mail nextcloud apps update"
        else ok "Все приложения Nextcloud обновлены."; fi
      fi ;;
    *) die "Использование: js-mail nextcloud [status | passwd <пользователь> | disable|enable <пользователь> | apps [update]]" ;;
  esac
)

nextcloud_submenu() {
  local c
  SUBMENU_BACK=0
  printf '\n☁️  Nextcloud\n'
  printf '  1) 👥 Пользователи, место, версия\n  2) 🔐 Сменить пароль пользователю\n'
  printf '  3) ⛔ Отключить пользователя\n  4) ✅ Включить пользователя\n  5) 🧩 Обновить приложения\n  0) ↩️  Назад\n'
  read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
  case "$c" in
    1) run_action do_nextcloud status ;;
    2) run_action do_nextcloud passwd ;;
    3) run_action do_nextcloud disable ;;
    4) run_action do_nextcloud enable ;;
    5) run_action do_nextcloud apps update ;;
    *) SUBMENU_BACK=1 ;;
  esac
}

reports_submenu() {
  local c
  SUBMENU_BACK=0
  printf '\n📊 Сводки и отчёты\n'
  printf '  1) 📈 Сводка сейчас (и в MAX)\n  2) 📅 Отчёт за прошлый месяц\n  3) 📊 Отчёты DMARC за неделю\n  0) ↩️  Назад\n'
  read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
  case "$c" in
    1) run_action do_report ;;
    2) run_action report_month ;;
    3) run_action do_dmarc 7 ;;
    *) SUBMENU_BACK=1 ;;
  esac
}

# ---- Экраны бота: Nextcloud, DMARC ----------------------------------------------
bot_screen_nc() {
  local v upd u p e w l
  local -a L=() rows=()
  if ! container_running nextcloud-aio-nextcloud || ! nc_ready; then
    scr "$(mx_msg "☁️" "Nextcloud не запущен" "Запустите его в мастере AIO.")" "$(kb "$(kb_row "⬅️ Сервер|e/sec:server")")"; return 0
  fi
  v=$(nc_occ status --output=json 2>/dev/null | jq -r '.versionstring // "?"')
  upd=$(nc_app_updates | grep -c . || true)
  L+=("🏷️ Версия $(h "$v") · 🧩 $( (( upd > 0 )) && echo "обновлений приложений: $upd" || echo "приложения обновлены")" "")
  while IFS=$'\x1f' read -r u p e w l; do
    [[ -n "$u" ]] || continue
    L+=("$( [[ $w == on ]] && echo "👤" || echo "⛔") $(h "$u")$( [[ "$p" != "$u" ]] && printf ' · %s' "$(h "$p")") · вход: ${l:-никогда}")
    (( ${#rows[@]} < 12 )) && rows+=("$(kb_row "👤 $u|e/ncu:$u")")
  done < <(nc_user_rows)
  (( upd > 0 )) && rows+=("$(kb_row "🧩 Обновить приложения|e/ask:ncapps")")
  rows+=("$(kb_row "⬅️ Сервер|e/sec:server" "🔄 Обновить|e/nc")")
  scr "$(mx_msg "☁️" "Nextcloud" "${L[@]}")" "$(kb "${rows[@]}")"
}

bot_screen_ncu() {
  local u="$1" j
  j=$(nc_occ user:info "$u" --output=json 2>/dev/null) || { scr "$(mx_msg "❓" "Пользователя $(h "$u") нет")" "$(kb "$(kb_row "⬅️ Nextcloud|e/nc")")"; return 0; }
  local en; en=$(jq -r '.enabled' <<<"$j")
  scr "$(mx_msg "👤" "$u" "📛 $(h "$(jq -r '.display_name // ""' <<<"$j")")" \
    "📧 $(h "$(jq -r '.email // "—"' <<<"$j")")" \
    "💽 Занято $(human_bytes "$(jq -r '.storage.used // 0' <<<"$j")") · квота $(h "$(jq -r '.quota // "none"' <<<"$j" | sed 's/^none$/нет/')")" \
    "🕐 Последний вход: $(jq -r '(.last_seen // "")[0:16] | sub("T"; " ")' <<<"$j")" \
    "$( [[ $en == true ]] && echo "✅ Включён" || echo "⛔ Отключён")")" \
    "$(kb "$(kb_row "🔐 Новый пароль|e/ask:ncpass:$u" "$( [[ $en == true ]] && echo "⛔ Отключить|e/ask:ncoff:$u" || echo "✅ Включить|e/ncon:$u")")" \
       "$(kb_row "⬅️ Nextcloud|e/nc")")"
}

bot_screen_dmarc() {
  local out
  out=$(dmarc_lines 7)
  scr "$(mx_msg "📊" "DMARC за 7 дней" "${out:-Stalwart не вернул отчёты}")" "$(kb "$(back_row dmarc)")"
}

# ============================================================================
# Пользователи MAX: свой ящик через бота, заявки, приглашения
# ============================================================================
MU_FILE="$BASE_DIR/max-users"     # uid  чат  адрес  имя  уведомления(0|1)  создан
REG_ENV="$BASE_DIR/selfreg.env"
REG_REQ="$BASE_DIR/reg-requests"  # id  вид(new|link)  uid  чат  адрес  имя  время
INV_FILE="$BASE_DIR/invites"      # код  домен  осталось  действует_до  создан
REG_RESERVED_BASE="admin administrator postmaster abuse hostmaster webmaster root info support noreply no-reply mailer-daemon security dmarc js-mail-test"

reg_load() {
  REG_ON=0; REG_OPEN=0; REG_DOMAINS=""; REG_QUOTA=5; REG_RESERVED=""; REG_WEB=1
  # shellcheck disable=SC1090
  [[ -r "$REG_ENV" ]] && . "$REG_ENV"
  [[ -n "$REG_DOMAINS" ]] || REG_DOMAINS="$MAIL_DOMAIN"
  [[ "$REG_QUOTA" =~ ^[0-9]+$ ]] || REG_QUOTA=5
}
reg_save() { save_env "$REG_ENV" REG_ON REG_OPEN REG_DOMAINS REG_QUOTA REG_RESERVED REG_WEB; }
# Открытая регистрация: не больше стольких ящиков в сутки, дальше — обычные заявки
REG_OPEN_DAY_MAX=20
# Режим: off — только приглашения, req — по заявкам, open — сразу, без подтверждения
reg_mode() { if [[ "$REG_ON" != "1" ]]; then echo off; elif [[ "$REG_OPEN" == "1" ]]; then echo open; else echo req; fi; }
reg_mode_set() { # off|req|open
  case "$1" in
    off) REG_ON=0 ;; req) REG_ON=1; REG_OPEN=0 ;; open) REG_ON=1; REG_OPEN=1 ;; *) return 1 ;;
  esac
  reg_save
}
reg_mode_text() {
  case "$(reg_mode)" in
    open) echo "открыта для всех — ящик сразу, без подтверждения" ;;
    req)  echo "открыта по заявкам — вы подтверждаете" ;;
    *)    echo "закрыта — только по приглашениям" ;;
  esac
}
# Сколько ящиков выдано открытой регистрацией за сегодня
reg_open_today() { local n; n=$(grep -c "^$(date +%F) " "$BASE_DIR/reg-open.log" 2>/dev/null) || true; echo "${n:-0}"; }

# Таблицы через табуляцию; пустых полей не бывает (иначе read сдвинет колонки)
clean_name() { local s="${1//[$'\t\r\n']/ }"; s="${s:0:60}"; printf '%s' "${s:--}"; }
tsv_get() { [[ -r "$1" ]] && awk -F'\t' -v c="$2" -v v="$3" '$c == v { print; f = 1; exit } END { exit !f }' "$1"; }
tsv_del() {
  [[ -r "$1" ]] || return 0
  awk -F'\t' -v c="$2" -v v="$3" '$c != v' "$1" >"$1.tmp" && mv "$1.tmp" "$1"
  chmod 600 "$1"
}
# Когда менялся пароль ящика (для проверки «пароль давно не меняли»)
PASS_TS="$BASE_DIR/pass-ts"
pass_ts_set() { tsv_set "$PASS_TS" "${1,,}"$'\t'"$(date +%s)" 2>/dev/null || true; }
pass_ts_get() { tsv_get "$PASS_TS" 1 "${1,,}" 2>/dev/null | cut -f2; }
# Настройки уведомлений о письмах у пользователя MAX: uid, тихие часы, начало письма (1/0), только от
WP_FILE="$BASE_DIR/watch-prefs"
tsv_set() { # ФАЙЛ СТРОКА — заменить строку с тем же ключом (первая колонка)
  local key="${2%%$'\t'*}"
  { [[ -r "$1" ]] && awk -F'\t' -v v="$key" '$1 != v' "$1"; printf '%s\n' "$2"; } >"$1.tmp"
  mv "$1.tmp" "$1"; chmod 600 "$1"
}

mu_line() { tsv_get "$MU_FILE" 1 "$1"; }
mu_line_addr() { tsv_get "$MU_FILE" 3 "${1,,}"; }
mu_addr() { local l; l=$(mu_line "$1") || return 1; cut -f3 <<<"$l"; }
mu_set() { tsv_set "$MU_FILE" "$1"$'\t'"$2"$'\t'"${3,,}"$'\t'"$(clean_name "$4")"$'\t'"${5:-0}"$'\t'"$(date +%s)"; }
mu_field_set() { # uid КОЛОНКА ЗНАЧЕНИЕ
  [[ -r "$MU_FILE" ]] || return 1
  awk -F'\t' -v OFS='\t' -v i="$1" -v c="$2" -v v="$3" '$1 == i { $c = v } { print }' "$MU_FILE" >"$MU_FILE.tmp" \
    && mv "$MU_FILE.tmp" "$MU_FILE"
  chmod 600 "$MU_FILE"
}
mu_readdr() { # СТАРЫЙ НОВЫЙ — ящик сменил адрес
  [[ -r "$MU_FILE" ]] || return 0
  awk -F'\t' -v OFS='\t' -v o="${1,,}" -v n="${2,,}" '$3 == o { $3 = n } { print }' "$MU_FILE" >"$MU_FILE.tmp" \
    && mv "$MU_FILE.tmp" "$MU_FILE"
  chmod 600 "$MU_FILE"
}
# Сообщение владельцу ящика в MAX (если ящик привязан)
mu_tell() { # АДРЕС ТЕКСТ [КНОПКИ]
  local l
  l=$(mu_line_addr "$1") || return 0
  max_send_to "$(cut -f2 <<<"$l")" "$2" "${3:-}" >/dev/null 2>&1 || true
}

req_add() { # ВИД UID ЧАТ АДРЕС ИМЯ → id заявки
  local id
  id="$(date +%s)$(( RANDOM % 900 + 100 ))"
  tsv_set "$REG_REQ" "$id"$'\t'"$1"$'\t'"$2"$'\t'"$3"$'\t'"${4,,}"$'\t'"$(clean_name "$5")"$'\t'"$(date +%s)"
  printf '%s' "$id"
}
# Заявки старше недели забываются
req_prune() {
  [[ -r "$REG_REQ" ]] || return 0
  awk -F'\t' -v t=$(( $(date +%s) - 7 * 86400 )) '$7 >= t' "$REG_REQ" >"$REG_REQ.tmp" && mv "$REG_REQ.tmp" "$REG_REQ"
}
# req_count — сколько заявок ждут решения (за последние 7 дней); mu_count — привязано людей в MAX
req_count() {
  [[ -s "$REG_REQ" ]] || { echo 0; return 0; }
  awk -F'\t' -v t=$(( $(date +%s) - 7 * 86400 )) '$7 >= t {n++} END {print n + 0}' "$REG_REQ"
}
mu_count() { if [[ -s "$MU_FILE" ]]; then grep -c . "$MU_FILE"; else echo 0; fi; }
req_of_uid() { tsv_get "$REG_REQ" 3 "$1"; }
req_of_addr() { tsv_get "$REG_REQ" 5 "${1,,}"; }

inv_new() { # ДОМЕН КОЛ-ВО ДНЕЙ → код
  local code
  code="j$(openssl rand -hex 5)"
  tsv_set "$INV_FILE" "$code"$'\t'"${1,,}"$'\t'"$2"$'\t'"$(( $(date +%s) + $3 * 86400 ))"$'\t'"$(date +%s)"
  printf '%s' "$code"
}
inv_valid() { # КОД → строка приглашения, если оно действует
  local l
  [[ "$1" =~ ^j[0-9a-f]{10}$ ]] || return 1
  l=$(tsv_get "$INV_FILE" 1 "$1") || return 1
  awk -F'\t' -v now="$(date +%s)" '$3 > 0 && $4 > now { ok = 1 } END { exit !ok }' <<<"$l" || return 1
  printf '%s' "$l"
}
inv_use() {
  [[ -r "$INV_FILE" ]] || return 0
  awk -F'\t' -v OFS='\t' -v c="$1" '$1 == c { $3 = $3 - 1 } { print }' "$INV_FILE" >"$INV_FILE.tmp" && mv "$INV_FILE.tmp" "$INV_FILE"
  chmod 600 "$INV_FILE"
}
inv_prune() {
  [[ -r "$INV_FILE" ]] || return 0
  awk -F'\t' -v now="$(date +%s)" '$3 > 0 && $4 > now' "$INV_FILE" >"$INV_FILE.tmp" && mv "$INV_FILE.tmp" "$INV_FILE"
}
# Ник бота для ссылок max.ru/<ник> (запоминается)
bot_username() {
  local f="$BASE_DIR/bot-username" u=""
  [[ -s "$f" ]] && u=$(<"$f")
  if [[ -z "$u" ]] && max_configured; then
    u=$(bot_api GET /me | jq -r '.username // empty' 2>/dev/null)
    [[ -z "$u" ]] || echo "$u" >"$f"
  fi
  printf '%s' "$u"
}
inv_link() { local u; u=$(bot_username); [[ -n "$u" ]] && printf 'https://max.ru/%s?start=%s' "$u" "$1"; }
# Приглашение, по которому человек пришёл в бота (действует сутки)
bot_inv_code() {
  local f="$BASE_DIR/bot-inv-$1" c
  [[ -r "$f" ]] && (( $(date +%s) - $(stat -c %Y "$f") < 86400 )) || return 1
  c=$(<"$f")
  inv_valid "$c" >/dev/null || { rm -f "$f"; return 1; }
  printf '%s' "$c"
}

# Адрес занят: ящик или чей-то псевдоним
addr_taken() {
  local a="${1,,}" did
  [[ -n "$(mb_resolve "$a")" ]] && return 0
  did=$(st_domain_id "${a#*@}")
  [[ -n "$did" ]] || return 1
  st_cli query account --where text="${a%@*}" --fields aliases --json 2>/dev/null \
    | jq -e --arg n "${a%@*}" --arg d "$did" 'select(any(.aliases // {} | .[]; .name == $n and .domainId == $d))' >/dev/null 2>&1
}

# reg_problem ИМЯ ДОМЕН — почему такой ящик выдать нельзя (пусто — можно)
reg_problem() {
  local l="${1,,}" d="${2,,}" w
  if [[ ! "$l" =~ ^[a-z0-9]([a-z0-9._-]*[a-z0-9])?$ ]]; then echo "имя ящика — латинские буквы, цифры, точка, дефис и подчёркивание"; return; fi
  if (( ${#l} < 2 || ${#l} > 40 )); then echo "имя ящика — от 2 до 40 символов"; return; fi
  for w in $REG_RESERVED_BASE $REG_RESERVED; do
    if [[ "$l" == "${w,,}" ]]; then echo "имя «$l» служебное — выберите другое"; return; fi
  done
  if ! is_mail_domain "$d"; then echo "домен $d не подключён"; return; fi
  if addr_taken "$l@$d" || req_of_addr "$l@$d" >/dev/null; then echo "адрес $l@$d уже занят — выберите другое имя"; return; fi
}

# reg_create UID ЧАТ АДРЕС ИМЯ — создать ящик и привязать к человеку; печатает пароль
# (при ошибке — её текст и код 1)
reg_create() {
  local pass out
  pass=$(gen_password)
  if ! out=$(MB_PASSWORD="$pass" MB_QUOTA_GB="${RC_QUOTA:-${REG_QUOTA:-0}}" mb_add "$3" "$4" 2>&1); then
    strip_ansi <<<"$out" | grep -v '^[[:space:]]*$' | tail -n 3
    return 1
  fi
  mu_set "$1" "$2" "$3" "$4" 0
  printf '%s' "$pass"
}

reg_creds_text() { # АДРЕС ПАРОЛЬ
  local -a L=("📮 Логин: <code>$(h "$1")</code>" "🔐 Пароль: <code>$(h "$2")</code>" ""
    "<b>Что дальше</b>"
    "1️⃣ «📲 Настроить почту» — пошагово для телефона и компьютера"
    "2️⃣ «📮 Мой ящик» → «📩 Письма в MAX» — новые письма будут приходить сюда")
  if nc_ready; then L+=("3️⃣ Веб-почта: https://$(h "$NC_DOMAIN") — тот же логин и пароль, приложение «Почта»"); fi
  L+=("" "🔒 Сохраните пароль в надёжном месте и удалите это сообщение.")
  mx_msg "🎉" "Ваш почтовый ящик готов" "${L[@]}"
}
reg_creds_kb() {
  local -a r=("$(kb_row "📲 Настроить почту|u/help" "📮 Мой ящик|u/home")")
  if [[ "${WEB_MAXAPP:-0}" == "1" ]] && web_on && [[ -n "$(bot_username)" ]]; then r+=("$(kb_row "📊 Открыть приложение|@app")"); fi
  kb "${r[@]}"
}

# Латиница из имени: «Иван Петров» → «Ivan Petrov»
translit() {
  sed -e 's/щ/sch/g; s/Щ/Sch/g; s/ж/zh/g; s/Ж/Zh/g; s/ч/ch/g; s/Ч/Ch/g; s/ш/sh/g; s/Ш/Sh/g; s/ю/yu/g; s/Ю/Yu/g; s/я/ya/g; s/Я/Ya/g; s/х/kh/g; s/Х/Kh/g; s/ц/ts/g; s/Ц/Ts/g' \
      -e 's/а/a/g; s/А/A/g; s/б/b/g; s/Б/B/g; s/в/v/g; s/В/V/g; s/г/g/g; s/Г/G/g; s/д/d/g; s/Д/D/g; s/е/e/g; s/Е/E/g; s/ё/e/g; s/Ё/E/g; s/з/z/g; s/З/Z/g' \
      -e 's/и/i/g; s/И/I/g; s/й/y/g; s/Й/Y/g; s/к/k/g; s/К/K/g; s/л/l/g; s/Л/L/g; s/м/m/g; s/М/M/g; s/н/n/g; s/Н/N/g; s/о/o/g; s/О/O/g; s/п/p/g; s/П/P/g' \
      -e 's/р/r/g; s/Р/R/g; s/с/s/g; s/С/S/g; s/т/t/g; s/Т/T/g; s/у/u/g; s/У/U/g; s/ф/f/g; s/Ф/F/g; s/ъ//g; s/Ъ//g; s/ы/y/g; s/Ы/Y/g; s/ь//g; s/Ь//g; s/э/e/g; s/Э/E/g' <<<"$1"
}
# reg_suggest ИМЯ ДОМЕН — до 3 свободных имён ящика из имени человека, по строке
reg_suggest() {
  local t w1="" w2="" c n=0
  local -a cand=()
  t=$(translit "$1" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9\n' ' ')
  read -r w1 w2 _ <<<"$t" || true
  [[ -n "$w1" ]] || return 0
  if [[ -n "$w2" ]]; then cand=("$w1.$w2" "${w1:0:1}.$w2" "$w1$w2" "$w2.$w1" "$w1.${w2:0:1}")
  else cand=("$w1" "$w1.mail" "$w1.$(date +%y)"); fi
  for c in "${cand[@]}"; do
    (( n < 3 )) || break
    [[ -z "$(reg_problem "$c" "$2")" ]] || continue
    printf '%s\n' "$c"; n=$(( n + 1 ))
  done
}

# reg_apply UID ЧАТ ИМЯ_ЯЩИКА ДОМЕН ИМЯ [КОД_ПРИГЛАШЕНИЯ] — ящик сразу (приглашение, открытая
# регистрация) или заявка администратору. Итог: RA_ST new|req|err, RA_ADDR, RA_PASS, RA_MSG
reg_apply() {
  local uid="$1" chat="$2" login="${3,,}" dom="${4,,}" name="${5//|/ }" code="${6:-}" prob l id
  RA_ST=err; RA_ADDR="$login@$dom"; RA_PASS=""; RA_MSG=""
  reg_load
  l=$(mu_addr "$uid" 2>/dev/null || true)
  [[ -z "$l" ]] || { RA_MSG="У вас уже есть ящик: $l"; return 1; }
  prob=$(reg_problem "$login" "$dom")
  [[ -z "$prob" ]] || { RA_MSG="${prob^}"; return 1; }
  if [[ -n "$code" ]]; then
    l=$(inv_valid "$code") && [[ "$(cut -f2 <<<"$l")" == "$dom" ]] || { RA_MSG="Приглашение больше не действует — попросите у администратора новую ссылку"; return 1; }
    RA_PASS=$(reg_create "$uid" "$chat" "$RA_ADDR" "$name") || { RA_MSG="Ящик не создан: $RA_PASS"; RA_PASS=""; return 1; }
    inv_use "$code"; rm -f "$BASE_DIR/bot-inv-$chat"
    notify_info "$(mx_msg "🆕" "Ящик по приглашению" "📮 $(h "$(nolink "$RA_ADDR")") · 👤 $(h "$name")")"
    RA_ST=new; return 0
  fi
  [[ "$REG_ON" == "1" ]] || { RA_MSG="Регистрация закрыта — попросите у администратора приглашение"; return 1; }
  ! req_of_uid "$uid" >/dev/null || { RA_MSG="Заявка уже отправлена — дождитесь решения администратора"; return 1; }
  [[ " ${REG_DOMAINS:-$MAIL_DOMAIN} " == *" $dom "* ]] || { RA_MSG="В домене $dom ящики не выдаются"; return 1; }
  if [[ "$REG_OPEN" == "1" ]] && (( $(reg_open_today) < REG_OPEN_DAY_MAX )); then
    RA_PASS=$(reg_create "$uid" "$chat" "$RA_ADDR" "$name") || { RA_MSG="Ящик не создан: $RA_PASS"; RA_PASS=""; return 1; }
    printf '%s %s %s\n' "$(date +%F)" "$uid" "$RA_ADDR" >>"$BASE_DIR/reg-open.log"
    notify_info "$(mx_msg "🆕" "Ящик через открытую регистрацию" "📮 $(h "$(nolink "$RA_ADDR")") · 👤 $(h "$name")")"
    RA_ST=new; return 0
  fi
  [[ "$REG_OPEN" != "1" ]] || notify_info "$(mx_msg "⚠️" "Открытая регистрация: за сутки уже $REG_OPEN_DAY_MAX ящиков" "Следующие — заявками на ваше подтверждение.")"
  id=$(req_add new "$uid" "$chat" "$RA_ADDR" "$name")
  reg_notify_admins "$id" new "$RA_ADDR" "$name" "$uid"
  RA_ST=req
}
# Один ящик — один пользователь. link_problem UID АДРЕС → текст, почему ящик нельзя привязать
# (пусто — можно): нет такого, уже зарегистрирован за другим, на него ждёт чужая заявка
link_problem() {
  local uid="$1" ad="${2,,}" l
  valid_email "$ad" || { echo "Это не похоже на адрес почты"; return; }
  if [[ -z "$(mb_resolve "$ad")" || "$ad" == "${STALWART_ADMIN_USER,,}" ]]; then echo "Такого ящика на этом сервере нет"; return; fi
  if l=$(mu_line_addr "$ad") && [[ "$(cut -f1 <<<"$l")" != "$uid" ]]; then
    echo "Ящик $ad уже зарегистрирован за другим пользователем. Если это ваш ящик — напишите администратору"; return; fi
  if l=$(req_of_addr "$ad") && [[ "$(cut -f3 <<<"$l")" != "$uid" ]]; then
    echo "На ящик $ad уже подана заявка другим пользователем — дождитесь решения администратора"; return; fi
  if l=$(mu_addr "$uid" 2>/dev/null) && [[ -n "$l" ]]; then echo "У вас уже есть ящик: $l"; return; fi
}

# mb_pass_ok АДРЕС ПАРОЛЬ — пароль подходит к ящику (вход в почтовый сервер от имени ящика)
mb_pass_ok() {
  local code
  [[ -n "$2" && ${#2} -le 200 ]] || return 1
  code=$(printf 'user = %s\n' "$(curl_cfg_q "${1,,}:$2")" \
    | docker exec -i stalwart-mail curl -s -m 20 -o /dev/null -w '%{http_code}' -K - http://stalwart-mail:8080/jmap/session 2>/dev/null)
  [[ "$code" == "200" ]]
}

# Неверные пароли при привязке: не больше 5 в час на человека и 30 в час всего — подбор не пройдёт,
# а почтовый сервер не заблокирует сам себя за неудачные входы
LINK_FAILS="$BASE_DIR/link-fails"
link_fails() { # [UID] → сколько неудач за час
  [[ -r "$LINK_FAILS" ]] || { echo 0; return; }
  awk -v t=$(( $(date +%s) - 3600 )) -v u="${1:-}" '$1 >= t && (u == "" || $2 == u) {n++} END {print n + 0}' "$LINK_FAILS"
}
link_fail_add() {
  [[ -r "$LINK_FAILS" ]] && awk -v t=$(( $(date +%s) - 3600 )) '$1 >= t' "$LINK_FAILS" >"$LINK_FAILS.tmp" && mv "$LINK_FAILS.tmp" "$LINK_FAILS"
  printf '%s %s %s\n' "$(date +%s)" "$1" "${2,,}" >>"$LINK_FAILS"; chmod 600 "$LINK_FAILS"
}

# reg_link_pass UID ЧАТ АДРЕС ПАРОЛЬ ИМЯ — привязать свой ящик, подтвердив паролем; RA_ST link|err, RA_MSG
reg_link_pass() {
  local uid="$1" chat="$2" ad="${3,,}" pw="$4" nm="$5" prob left l
  RA_ST=err; RA_ADDR="$ad"; RA_MSG=""
  prob=$(link_problem "$uid" "$ad"); [[ -z "$prob" ]] || { RA_MSG="$prob"; return 1; }
  if (( $(link_fails "$uid") >= 5 || $(link_fails) >= 30 )); then
    RA_MSG="Слишком много неверных паролей — попробуйте через час или попросите администратора"; return 1; fi
  if ! mb_pass_ok "$ad" "$pw"; then
    link_fail_add "$uid" "$ad"
    left=$(( 5 - $(link_fails "$uid") ))
    if (( left > 0 )); then RA_MSG="Пароль не подошёл. Осталось попыток: $left"
    else RA_MSG="Пароль не подошёл. Попытки закончились — попробуйте через час или попросите администратора"; fi
    (( $(link_fails "$uid") != 3 )) || notify_info "$(mx_msg "⚠️" "Подбор пароля к ящику?" "📮 $(h "$(nolink "$ad")") · 👤 $(h "$nm") · <code>$uid</code>" "Три неверных пароля подряд при привязке ящика.")"
    return 1
  fi
  # заявка этого человека на тот же ящик больше не нужна
  if l=$(req_of_uid "$uid") && [[ "$(cut -f5 <<<"$l")" == "$ad" ]]; then tsv_del "$REG_REQ" 1 "$(cut -f1 <<<"$l")"; fi
  mu_set "$uid" "$chat" "$ad" "$nm" 0
  notify_info "$(mx_msg "🔗" "Ящик привязан по паролю" "📮 $(h "$(nolink "$ad")") · 👤 $(h "$nm") · <code>$uid</code>")"
  RA_ST="link"
}

# reg_link_apply UID ЧАТ АДРЕС ИМЯ — запрос администратору привязать ящик (если пароль забыт); RA_ST req|err, RA_MSG
reg_link_apply() {
  local uid="$1" chat="$2" ad="${3,,}" nm="$4" id prob
  RA_ST=err; RA_ADDR="$ad"; RA_MSG=""
  prob=$(link_problem "$uid" "$ad"); [[ -z "$prob" ]] || { RA_MSG="$prob"; return 1; }
  ! req_of_uid "$uid" >/dev/null || { RA_MSG="Заявка уже отправлена — дождитесь решения администратора"; return 1; }
  id=$(req_add link "$uid" "$chat" "$ad" "$nm")
  reg_notify_admins "$id" link "$ad" "$nm" "$uid"
  RA_ST=req
}
# Экран «Шаг 2 из 2»: проверить адрес и имя; выбор запоминается до нажатия «Создать»
reg_confirm() { # ЧАТ АДРЕС ИМЯ
  local chat="$1" ad="$2" nm="${3//|/ }" how btn q=""
  printf '%s|%s|%s\n' "$ad" "$(clean_name "$nm")" "$(date +%s)" >"$BASE_DIR/bot-regp-$chat"
  reg_load
  if bot_inv_code "$chat" >/dev/null || [[ "$(reg_mode)" == open ]]; then how="⚡ Ящик создастся сразу — логин и пароль придут сюда."; btn="✅ Создать ящик"
  else how="⏳ Заявку подтвердит администратор — логин и пароль придут сюда."; btn="📨 Отправить заявку"; fi
  [[ "${REG_QUOTA:-0}" =~ ^[1-9] ]] && q="💽 Размер ящика: $REG_QUOTA ГБ"
  scr "$(mx_msg "✅" "Шаг 2 из 2 · Всё верно?" "📮 <b>$(h "$(nolink "$ad")")</b>" "👤 $(h "${nm:-без имени}") — так будут подписаны письма" ${q:+"$q"} "" "$how")" \
    "$(kb "$(kb_row "$btn|u/regok:$ad")" "$(kb_row "✏️ Другое имя|u/regd:${ad#*@}" "✖ Отмена|u/home")")"
}

# ============================================================================
# Копирование писем между своими ящиками (JMAP Email/copy, внутри сервера)
# ============================================================================
COPY_DIR="$BASE_DIR/copy"

# Папки ящика: «id<TAB>роль<TAB>путь» (путь — «Родитель/Папка»)
mb_folders() {
  jm "$(jq -cn --arg a "$1" '[["Mailbox/get", {accountId: $a, properties: ["name", "parentId", "role"]}, "0"]]')" \
    | jq -r '.methodResponses[0][1].list as $l | ($l | map({(.id): .}) | add // {}) as $m
      | def path(x): if (x.parentId // null) != null and $m[x.parentId] then path($m[x.parentId]) + "/" + x.name else x.name end;
      $l[] | [.id, (.role // "-"), path(.)] | join("\t")'
}

# copy_box ЯЩИК ПУТЬ — папка в ящике-получателе (создаётся при необходимости); id в COPY_ID.
# Уже известные папки — в COPY_BOXES (в формате mb_folders)
copy_box() {
  local acc="$1" path="$2" id parent="" cur="" part r
  local -a parts=()
  COPY_ID=""
  IFS='/' read -ra parts <<<"$path"
  for part in "${parts[@]}"; do
    [[ -n "$part" ]] || continue
    cur="${cur:+$cur/}$part"
    id=$(awk -F'\t' -v p="$cur" '$3 == p { print $1; exit }' <<<"$COPY_BOXES")
    if [[ -z "$id" ]]; then
      r=$(jm "$(jq -cn --arg a "$acc" --arg n "$part" --arg p "$parent" \
        '[["Mailbox/set", {accountId: $a, create: {n: {name: $n, parentId: (if $p == "" then null else $p end)}}}, "0"]]')") || return 1
      id=$(jq -r '.methodResponses[0][1].created.n.id // empty' <<<"$r")
      [[ -n "$id" ]] || return 1
      COPY_BOXES+=$'\n'"$id"$'\t'"-"$'\t'"$cur"
    fi
    parent="$id"
  done
  COPY_ID="$parent"
  [[ -n "$COPY_ID" ]]
}

# copy_folder ОТКУДА КУДА ПАПКА_ИСТОЧНИКА ПАПКА_ПОЛУЧАТЕЛЯ copy|move — пачками по 50;
# счётчики в CP_DONE, CP_DUP, CP_FAIL. Письмо, которое уже есть у получателя (тот же
# Message-ID), Stalwart не дублирует — поэтому повторный запуск безопасен.
copy_folder() {
  local fid="$1" tid="$2" sb="$3" tb="$4" mode="$5" pos=0 r ids cnt cr made dk dn nf mv=false
  [[ "$mode" == "move" ]] && mv=true
  while true; do
    r=$(jm "$(jq -cn --arg a "$fid" --arg b "$sb" --argjson p "$pos" \
      '[["Email/query", {accountId: $a, filter: {inMailbox: $b}, sort: [{property: "receivedAt", isAscending: true}], position: $p, limit: 50}, "0"]]')") || { CP_FAIL=$(( CP_FAIL + 1 )); return 1; }
    ids=$(jq -c '.methodResponses[0][1].ids // []' <<<"$r")
    cnt=$(jq 'length' <<<"$ids")
    (( cnt > 0 )) || break
    # Уже скопированные раньше (учёт в CP_STATE): у писем без Message-ID Stalwart дубли не узнаёт
    local seen=0 x
    if [[ "$mv" != true && -n "${CP_STATE:-}" ]]; then
      local -a cpkeep=()
      while read -r x; do
        if [[ -n "${CP_SEEN[$x]:-}" ]]; then seen=$(( seen + 1 )); else cpkeep+=("$x"); fi
      done < <(jq -r '.[]' <<<"$ids")
      CP_DUP=$(( CP_DUP + seen ))
      if (( ${#cpkeep[@]} == 0 )); then pos=$(( pos + cnt )); continue; fi
      ids=$(printf '%s\n' "${cpkeep[@]}" | jq -Rsc 'split("\n") | map(select(length > 0))')
    fi
    cr=$(jq -c --arg b "$tb" '[to_entries[] | {key: ("c\(.key)"), value: {id: .value, mailboxIds: {($b): true}}}] | from_entries' <<<"$ids")
    r=$(st_jmap "$(jq -cn --argjson u "$JMAP_USING" --arg f "$fid" --arg a "$tid" --argjson c "$cr" --argjson mv "$mv" \
      '{using: $u, methodCalls: [["Email/copy", {fromAccountId: $f, accountId: $a, create: $c, onSuccessDestroyOriginal: $mv}, "0"]]}')" 2>&1) || r='{}'
    made=$(jq '[.methodResponses[]? | select(.[0] == "Email/copy") | .[1].created // {} | length] | add // 0' <<<"$r" 2>/dev/null || echo 0)
    dk=$(jq -c '[.methodResponses[]? | select(.[0] == "Email/copy") | .[1].notCreated // {} | to_entries[] | select(.value.type == "alreadyExists") | .key | ltrimstr("c") | tonumber]' <<<"$r" 2>/dev/null || echo '[]')
    dn=$(jq 'length' <<<"$dk")
    nf=$(( cnt - seen - made - dn )); (( nf >= 0 )) || nf=0
    if [[ "$mv" != true && -n "${CP_STATE:-}" ]]; then
      while read -r x; do [[ -n "$x" ]] && { CP_SEEN[$x]=1; echo "$x" >>"$CP_STATE"; }; done < <(jq -r --argjson ids "$ids" \
        '[.methodResponses[]? | select(.[0] == "Email/copy") | .[1] | ((.created // {} | keys[]), (.notCreated // {} | to_entries[] | select(.value.type == "alreadyExists") | .key)) | ltrimstr("c") | tonumber | $ids[.]] | .[]' <<<"$r" 2>/dev/null)
    fi
    CP_DONE=$(( CP_DONE + made )); CP_DUP=$(( CP_DUP + dn )); CP_FAIL=$(( CP_FAIL + nf ))
    if [[ "$mv" == true ]]; then
      # Уже лежащие у получателя письма при переносе тоже убираем из источника
      if (( dn > 0 )); then
        jm "$(jq -cn --arg a "$fid" --argjson ids "$ids" --argjson k "$dk" '[["Email/set", {accountId: $a, destroy: [$k[] as $i | $ids[$i]]}, "0"]]')" >/dev/null 2>&1 || true
      fi
      pos=$(( pos + nf ))
    else
      pos=$(( pos + cnt ))
    fi
    printf '  …%s: скопировано %s, уже были %s, ошибок %s\n' "$(date +%H:%M:%S)" "$CP_DONE" "$CP_DUP" "$CP_FAIL"
    copy_tick
  done
}

# copy_tick — ход копирования: файл ЗАДАНИЕ.prog и, раз в 10 секунд, правка сообщения «⏳ Копирую…» в MAX
copy_tick() {
  local n=$(( CP_DONE + CP_DUP + CP_FAIL )) t=${CP_TOTAL:-0} p=0 now
  (( t > 0 )) && { p=$(( n * 100 / t )); (( p <= 100 )) || p=100; }
  [[ -z "${CP_JOB:-}" ]] || printf '%s\t%s\n' "$n" "$t" >"$CP_JOB.prog" 2>/dev/null || true
  [[ -n "${C_CHAT:-}" && -n "${C_MID:-}" ]] || return 0
  now=$(date +%s)
  (( now - ${CP_TICK:-0} >= 10 )) || return 0
  CP_TICK=$now
  local verb="Копирую"; [[ "${C_MODE:-}" == "move" ]] && verb="Переношу"
  local body
  body=$(jq -cn --arg t "$(mx_msg "⏳" "$verb письма… $( (( t > 0 )) && echo "$p%")" \
      "📤 $(h "$(nolink "$C_FROM")") → 📮 $(h "$(nolink "$C_TO")")" \
      "$( (( t > 0 )) && echo "$(tbar "$n" "$t" 12) $n из $t" || echo "Обработано: $n")" \
      "✉️ Новых: $CP_DONE · уже были: $CP_DUP$( (( CP_FAIL > 0 )) && echo " · ошибок: $CP_FAIL")" \
      "Когда закончится, это сообщение обновится.")" '{text: $t, format: "html", attachments: []}')
  bot_api PUT "/messages?message_id=$(jq -rn --arg m "$C_MID" '$m | @uri')" "$body" >/dev/null 2>&1 || true
}

# Фоновое задание (js-mail copy-run ЗАДАНИЕ): настройки в ЗАДАНИЕ.env
mb_copy_run() (
  local job="$1" fid tid src id role path tb rc=0 t0
  [[ -f "$job.env" ]] || die "Нет задания $job"
  local C_FROM="" C_TO="" C_MODE=copy C_DEST="" C_ALL=0 C_CHAT="" C_MID=""
  # shellcheck disable=SC1090
  . "$job.env"
  echo "$BASHPID" >"$job.pid"
  exec >>"$job.log" 2>&1
  t0=$(date +%s)
  printf '=== %s: %s → %s (%s%s)\n' "$(date '+%d.%m.%Y %H:%M:%S')" "$C_FROM" "$C_TO" "$C_MODE" "${C_DEST:+, в папку «$C_DEST»}"
  CP_DONE=0; CP_DUP=0; CP_FAIL=0; COPY_BOXES=""; CP_TOTAL=0; CP_JOB=""; CP_TICK=0
  fid=$(mb_resolve "$C_FROM"); tid=$(mb_resolve "$C_TO")
  # Учёт скопированного для пары ящиков и папки назначения: повтор не создаёт дублей
  declare -gA CP_SEEN=()
  CP_STATE="$COPY_DIR/seen-$(printf '%s' "$fid>$tid>$C_DEST" | sha256sum | cut -c1-16)"
  if [[ -r "$CP_STATE" ]]; then local x; while read -r x; do [[ -n "$x" ]] && CP_SEEN[$x]=1; done <"$CP_STATE"; fi
  if [[ -z "$fid" || -z "$tid" ]]; then
    echo "Ящика нет: $C_FROM или $C_TO"; rc=1
  else
    src=$(mb_folders "$fid" | sort -t$'\t' -k3) || rc=1
    COPY_BOXES=$(mb_folders "$tid") || rc=1
    # Сколько писем всего — для хода копирования в процентах
    CP_TOTAL=$(jm "$(jq -cn --arg a "$fid" '[["Mailbox/get", {accountId: $a, properties: ["role", "totalEmails"]}, "0"]]')" 2>/dev/null \
      | jq --arg all "$C_ALL" '[.methodResponses[0][1].list[] | select($all == "1" or ((.role // "") | IN("trash", "junk") | not)) | .totalEmails // 0] | add // 0' 2>/dev/null || echo 0)
    CP_JOB="$job"; CP_TICK=$(date +%s)
    copy_tick
  fi
  if (( rc == 0 )); then
    while IFS=$'\t' read -r id role path; do
      [[ -n "$id" ]] || continue
      if [[ "$C_ALL" != "1" && ( "$role" == "trash" || "$role" == "junk" ) ]]; then echo "Пропускаю «$path»"; continue; fi
      tb=""
      if [[ -z "$C_DEST" ]]; then
        [[ "$role" == "-" ]] || tb=$(awk -F'\t' -v r="$role" '$2 == r { print $1; exit }' <<<"$COPY_BOXES")
        if [[ -z "$tb" ]] && copy_box "$tid" "$path"; then tb="$COPY_ID"; fi
      elif copy_box "$tid" "$C_DEST/$path"; then tb="$COPY_ID"; fi
      if [[ -z "$tb" ]]; then echo "Не удалось создать папку для «$path»"; CP_FAIL=$(( CP_FAIL + 1 )); continue; fi
      echo "«$path»:"
      copy_folder "$fid" "$tid" "$id" "$tb" "$C_MODE" || true
    done <<<"$src"
  fi
  (( CP_FAIL == 0 )) || rc=1
  printf '%s\t%s\t%s\t%s\t%s\n' "$(date +%s)" "$rc" "$CP_DONE" "$CP_DUP" "$CP_FAIL" >"$job.done"
  rm -f "$job.pid" "$job.env" "$job.prog"
  printf '=== итог: скопировано %s, уже были %s, ошибок %s\n' "$CP_DONE" "$CP_DUP" "$CP_FAIL"
  local verb="Письма скопированы" icon="📦" took
  [[ "$C_MODE" == "move" ]] && verb="Письма перенесены"
  (( rc == 0 )) || { verb="$verb с ошибками"; icon="⚠️"; }
  took=$(( $(date +%s) - t0 ))
  local -a L=("📤 $(h "$C_FROM") → 📮 $(h "$C_TO")$([[ -n "$C_DEST" ]] && printf ' (папка «%s»)' "$(h "$C_DEST")")"
    "✉️ $( [[ "$C_MODE" == "move" ]] && echo Перенесено || echo Скопировано): <b>$CP_DONE</b> · уже были: $CP_DUP$( (( CP_FAIL > 0 )) && echo " · ошибок: $CP_FAIL")")
  (( took < 60 )) || L+=("⏱ Заняло $(dur "$took")")
  (( rc == 0 )) || L+=("📄 <code>$(h "$job.log")</code>" "Повторный запуск докопирует остальное без дублей.")
  if [[ -n "$C_CHAT" ]]; then
    bot_done "$C_CHAT" "$C_MID" "$(mx_msg "$icon" "$verb" "${L[@]}")" "$(kb "$(kb_row "📮 $C_TO|e/mb:$C_TO" "📋 Меню|menu")")"
  elif (( rc == 0 )); then
    notify_info "$(mx_msg "$icon" "$verb" "${L[@]}")" "" full
  else
    notify "$(mx_msg "$icon" "$verb" "${L[@]}")"
  fi
  find "$COPY_DIR" -maxdepth 1 -name '*.info' -printf '%f\n' 2>/dev/null | sort -r | tail -n +11 \
    | while read -r f; do rm -f "$COPY_DIR/${f%.info}".*; done
)

copy_running() {
  local p
  for p in "$COPY_DIR"/*.pid; do
    [[ -r "$p" ]] && kill -0 "$(cat "$p")" 2>/dev/null && return 0
  done
  return 1
}

# mb_copy_start ОТКУДА КУДА copy|move ПАПКА(пусто — в те же папки) ВСЕ(0|1) [ЧАТ MID]
mb_copy_start() {
  local job
  copy_running && { echo "уже идёт другое копирование — дождитесь его окончания (js-mail mailbox copy status)"; return 1; }
  mkdir -p "$COPY_DIR"; chmod 700 "$COPY_DIR"
  job="$COPY_DIR/$(date +%Y%m%d-%H%M%S)"
  { printf 'C_FROM=%q\nC_TO=%q\nC_MODE=%q\nC_DEST=%q\nC_ALL=%q\n' "$1" "$2" "$3" "$4" "$5"
    printf 'C_CHAT=%q\nC_MID=%q\n' "${6:-}" "${7:-}"; } >"$job.env"
  printf '%s\t%s\t%s\t%s\t%s\n' "$(date +%s)" "$1" "$2" "$3" "${4:--}" >"$job.info"
  if command -v systemd-run >/dev/null 2>&1 \
     && systemd-run --quiet --collect --unit "js-mail-copy-${job##*/}" ${JS_MAX_API:+--setenv=JS_MAX_API="$JS_MAX_API"} \
          "$LINK_PATH" copy-run "$job" >/dev/null 2>&1; then
    :
  else
    setsid "$LINK_PATH" copy-run "$job" </dev/null >/dev/null 2>&1 &
  fi
  printf '%s' "$job"
}

copy_status() {
  local f base ts fr to mode dest dts rc cdone dup fail prog
  hdr "📦 КОПИРОВАНИЕ ПИСЕМ МЕЖДУ ЯЩИКАМИ"
  if ! compgen -G "$COPY_DIR/*.info" >/dev/null; then note "Копирований ещё не было: js-mail mailbox copy <откуда> <куда>"; return 0; fi
  while read -r f; do
    base="${f%.info}"
    IFS=$'\t' read -r ts fr to mode dest <"$f"
    printf '   %s%s%s → %s%s%s  %s(%s%s, %s)%s\n' "$C_V" "$fr" "$C_0" "$C_V" "$to" "$C_0" "$C_D" \
      "$([[ "$mode" == move ]] && echo перенос || echo копия)" "$([[ "$dest" != "-" ]] && echo " в «$dest»")" "$(date -d "@$ts" '+%d.%m %H:%M')" "$C_0"
    if [[ -f "$base.done" ]]; then
      IFS=$'\t' read -r dts rc cdone dup fail <"$base.done"
      if [[ "$rc" == "0" ]]; then note "   ✅ $(date -d "@$dts" '+%d.%m %H:%M'): готово $cdone, уже были $dup"
      else note "   ⚠️  $(date -d "@$dts" '+%d.%m %H:%M'): готово $cdone, уже были $dup, ошибок $fail — журнал $base.log"; fi
    elif [[ -r "$base.pid" ]] && kill -0 "$(cat "$base.pid")" 2>/dev/null; then
      prog=$(grep -a '^  …' "$base.log" 2>/dev/null | tail -n 1 | sed 's/^  …[0-9:]*: //')
      local pn=0 pt=0
      [[ -r "$base.prog" ]] && IFS=$'\t' read -r pn pt <"$base.prog"
      if (( pt > 0 )); then
        note "   ⏳ $(tbar "$pn" "$pt" 20) $pn из $pt ($(( pn * 100 / pt > 100 ? 100 : pn * 100 / pt ))%)${prog:+ · $prog}"
      else
        note "   ⏳ идёт${prog:+: $prog}"
      fi
    else
      note "   ❓ прервано — запустите ещё раз, дубли не появятся"
    fi
  done < <(find "$COPY_DIR" -maxdepth 1 -name '*.info' | sort -r | head -n 5)
}

# js-mail mailbox copy <откуда> <куда> [--move] [--merge] [--all] [--into=Папка] | status
mb_copy() {
  local from="${1:-}" to="${2:-}" mode=copy merge=0 all=0 dest="" a job c
  if [[ "$from" == "status" ]]; then copy_status; return 0; fi
  shift 2 2>/dev/null || shift $#
  for a in "$@"; do
    case "$a" in
      --move) mode=move ;; --merge) merge=1 ;; --all) all=1 ;;
      --into=*) dest="${a#--into=}" ;;
      *) die "Использование: js-mail mailbox copy <откуда> <куда> [--move] [--merge] [--all] [--into=Папка] | status" ;;
    esac
  done
  mb_need_stalwart
  if [[ -z "$from" || -z "$to" ]]; then
    has_tty || die "Использование: js-mail mailbox copy <откуда> <куда> [--move] [--merge]"
    note "Письма копируются внутри сервера, пароли ящиков не нужны. Повторный запуск не создаёт дублей."
    [[ -n "$from" ]] || ask from "Из какого ящика"
    [[ -n "$to" ]] || ask to "В какой ящик"
    printf '  1) 📁 Копия в отдельную папку «Из %s»\n  2) 🔀 Копия в те же папки (Входящие → Входящие…)\n  3) 📦 Перенести: в те же папки, из старого ящика удалить\n' "$(mb_addr "$from")"
    ask c "Как копировать" "1"
    case "$c" in 2) merge=1 ;; 3) merge=1; mode=move ;; 1) ;; *) die "Неверный выбор." ;; esac
    confirm "Копировать и «Корзину» со «Спамом»?" && all=1
  fi
  from=$(mb_addr "$from"); to=$(mb_addr "$to")
  [[ "$from" != "$to" ]] || die "Это один и тот же ящик."
  mb_find "$from" >/dev/null; mb_find "$to" >/dev/null
  (( merge )) || [[ -n "$dest" ]] || dest="Из $from"
  (( merge )) && dest=""
  [[ "$dest" != */* ]] || die "Имя папки без «/»."
  if [[ "$mode" == "move" && "${ASSUME_YES:-0}" != "1" ]] && has_tty; then
    confirm "Перенести письма $from → $to? Из $from они будут удалены." || { log "Отменено."; return 0; }
  fi
  job=$(mb_copy_start "$from" "$to" "$mode" "$dest" "$all") || die "$job"
  ok "$([[ "$mode" == move ]] && echo Перенос || echo Копирование) $from → $to${dest:+ (в папку «$dest»)} запущено в фоне."
  note "Ход: js-mail mailbox copy status · журнал: $job.log"
  if max_configured; then note "Когда закончится, придёт сообщение в MAX."; fi
}

# ============================================================================
# Смена адреса ящика (имя и/или домен): письма, папки и пароль остаются
# ============================================================================
# mb_rename АДРЕС НОВЫЙ_АДРЕС|@домен [--no-alias]
mb_rename() {
  local addr="${1:-}" new="${2:-}" keep=1 id nl nd did odid cur out u
  [[ "${3:-}" == "--no-alias" ]] && keep=0
  mb_ask_addr addr "js-mail mailbox rename <ящик> <новый адрес | @домен> [--no-alias]"
  if [[ -z "$new" ]]; then
    has_tty || die "Укажите новый адрес: js-mail mailbox rename $addr <новый адрес | @домен>"
    ask new "Новый адрес (или только @новый-домен)"
  fi
  new="${new,,}"
  [[ "$new" == @* ]] && new="${addr%@*}$new"
  [[ "$new" == *@* ]] || new="$new@${addr#*@}"
  [[ "$new" != "$addr" ]] || die "Это тот же адрес."
  [[ "$addr" != "${STALWART_ADMIN_USER,,}" ]] || die "$addr — администратор Stalwart, через него работает js-mail. Его адрес менять нельзя."
  nl="${new%@*}"; nd="${new#*@}"
  [[ "$nl" =~ ^[a-z0-9]([a-z0-9._-]*[a-z0-9])?$ ]] || die "Недопустимое имя ящика «$nl»."
  is_mail_domain "$nd" || die "Домен $nd не подключён (js-mail domain add $nd)."
  mb_need_stalwart
  id=$(mb_find "$addr")
  [[ -z "$(mb_resolve "$new")" ]] || die "Ящик $new уже есть. Объединить письма: js-mail mailbox copy $addr $new --move"
  did=$(st_domain_id "$nd"); odid=$(st_domain_id "${addr#*@}")
  [[ -n "$did" && -n "$odid" ]] || die "Stalwart не знает домен $nd."
  cur=$(st_cli get account "$id" --json 2>/dev/null \
    | jq -c '[.aliases // {} | to_entries | sort_by(.key | tonumber? // 0)[] | .value
              | {name, domainId, enable: (.enable // true), description: (.description // null)}]') \
    || die "Stalwart не вернул данные ящика."
  # Новый адрес — псевдоним этого же ящика: просто меняем их местами
  if ! jq -e --arg n "$nl" --arg d "$did" 'any(.[]; .name == $n and .domainId == $d)' <<<"$cur" >/dev/null && addr_taken "$new"; then
    die "$new уже занят: это псевдоним другого ящика."
  fi
  cur=$(jq -c --arg n "$nl" --arg d "$did" 'map(select(.name != $n or .domainId != $d))' <<<"$cur")
  if (( keep )); then
    cur=$(jq -c --arg n "${addr%@*}" --arg d "$odid" '. + [{name: $n, domainId: $d, enable: true, description: null}]' <<<"$cur")
  fi
  cur=$(jq -c '[to_entries[] | {(.key | tostring): .value}] | add // {}' <<<"$cur")
  if [[ "${ASSUME_YES:-0}" != "1" ]] && has_tty; then
    note "Письма, папки, пароль и пароли приложений останутся. $( ((keep)) && echo "Старый адрес станет псевдонимом: письма на него будут приходить сюда же.")"
    confirm "Сменить адрес $addr → $new?" || { log "Отменено."; return 0; }
  fi
  out=$(st_cli update account "$id" --field name="$nl" --field domainId="$did" --field "aliases=$cur" 2>&1) \
    || die "Stalwart не сменил адрес: $(tail -n 3 <<<"$out" | tr '\n' ' ')"
  [[ "$(mb_resolve "$new")" == "$id" ]] || die "Stalwart принял изменения, но ящик $new не найден — проверьте в админке."
  # Всё, что было завязано на старый адрес
  if [[ " $MAX_WATCH " == *" $addr "* ]]; then MAX_WATCH=$(words_add "$(words_del "$MAX_WATCH" "$addr")" "$new"); save_notify; fi
  mu_readdr "$addr" "$new"
  [[ -r "$WATCH_STATE" ]] && { awk -v a="$addr" '$1 != a' "$WATCH_STATE" >"$WATCH_STATE.tmp" && mv "$WATCH_STATE.tmp" "$WATCH_STATE"; }
  [[ -r "$QUOTA_STATE" ]] && { awk -v a="$addr" '$1 != a' "$QUOTA_STATE" >"$QUOTA_STATE.tmp" && mv "$QUOTA_STATE.tmp" "$QUOTA_STATE"; }
  if nc_ready; then
    while read -r u; do
      [[ -n "$u" ]] && nc_occ user:setting "$u" settings email "$new" >/dev/null 2>&1 \
        && ok "Nextcloud: у пользователя $u теперь email $new (веб-почта подхватит новый адрес)."
    done < <(nc_users_by_email "$addr")
  fi
  ok "Ящик $addr теперь называется $new — письма, папки и пароль остались."
  if (( keep )); then note "Старый адрес $addr стал псевдонимом: письма на него приходят сюда же, войти можно и под ним."
  else note "Старый адрес $addr больше не работает."; fi
  note "В почтовых программах лучше сменить логин на $new."
  mu_tell "$new" "$(mx_msg "🔀" "Адрес вашего ящика изменён" "📮 Новый адрес: <code>$(h "$new")</code>" \
    "$( ((keep)) && echo "Письма на $(h "$addr") по-прежнему приходят к вам." )" "Пароль прежний. В почтовых программах смените логин на новый адрес.")"
}

# ============================================================================
# Инструкции по настройке почты и профиль для iPhone/Mac
# ============================================================================
help_text() { # ПЛАТФОРМА [АДРЕС] → сообщение
  local p="$1" a="${2:-}" icon title
  local -a L=()
  local login="${a:-ваш полный адрес}" tb="https://www.thunderbird.net/ru/"
  case "$p" in
    android) icon="🤖"; title="Почта на Android"
      L=("<b>1.</b> Установите <a href=\"https://play.google.com/store/apps/details?id=net.thunderbird.android\">Thunderbird</a> из Google Play — бесплатно и без рекламы. Нет Google Play — <a href=\"https://f-droid.org/packages/net.thunderbird.android/\">F-Droid</a>."
         "<b>2.</b> «Добавить учётную запись» → адрес и пароль → «Далее». Серверы обычно подставятся сами; если программа спросит — кнопка «⚙️ Настройки серверов»."
         "" "Подойдёт и другая программа с IMAP, например Gmail: «Добавить аккаунт» → «Другой».") ;;
    iphone) icon="🍏"; title="Почта на iPhone и iPad"
      L=("<b>Быстрее всего — профилем:</b> кнопка «📲 Профиль для iPhone» → ссылку откройте в <b>Safari</b> → «Разрешить» → «Настройки» → «Профиль загружен» → «Установить». Почта настроится сама."
         "" "<b>Вручную:</b> «Настройки» → «Приложения» → «Почта» → «Учётные записи» → «Новая учётная запись» → «Другое» → «Новая учётная запись»."
         "Имя, адрес и пароль → «Далее» → IMAP. Сервер входящей и исходящей почты — <code>$(h "$MAIL_HOSTNAME")</code>, имя пользователя — <code>$(h "$login")</code>.") ;;
    windows) icon="🪟"; title="Почта на Windows"
      L=("<b>1.</b> Скачайте и установите <a href=\"$tb\">Thunderbird</a>."
         "<b>2.</b> При первом запуске: имя, адрес и пароль → «Продолжить» — серверы найдутся сами → «Готово»."
         "" "<b>Outlook:</b> «Файл» → «Добавить учётную запись» → адрес → «Дополнительные параметры» → «Настроить учётную запись вручную» → IMAP, данные — кнопка «⚙️ Настройки серверов».") ;;
    mac) icon="🍎"; title="Почта на Mac"
      L=("<b>Встроенная «Почта»:</b> «Почта» → «Добавить учётную запись» → «Другая учётная запись «Почты»» → имя, адрес и пароль → «Войти». Если спросит серверы — <code>$(h "$MAIL_HOSTNAME")</code> для входящей и исходящей почты."
         "" "Можно и профилем: кнопка «📲 Профиль для iPhone» работает и на Mac — файл откройте двойным щелчком, затем «Системные настройки» → «Профили»."
         "Или <a href=\"$tb\">Thunderbird</a> — как на Windows.") ;;
    web) icon="🌐"; title="Веб-почта"
      if nc_ready; then
        L=("Откройте <a href=\"https://$NC_DOMAIN\">$(h "$NC_DOMAIN")</a> в браузере — на компьютере или телефоне."
           "Логин — <code>$(h "$login")</code>, пароль — пароль ящика. Почта — в приложении «Почта» (значок конверта); там же файлы, календарь и контакты.")
      else
        L=("Веб-почта на этом сервере не настроена — пользуйтесь почтовой программой.")
      fi ;;
    servers) icon="⚙️"; title="Настройки серверов"
      L=("👤 Логин: <code>$(h "$login")</code> (адрес целиком)"
         "🔐 Пароль: пароль ящика или пароль приложения"
         "📥 Входящие, IMAP: <code>$(h "$MAIL_HOSTNAME")</code> · порт <b>993</b> · SSL/TLS"
         "📤 Исходящие, SMTP: <code>$(h "$MAIL_HOSTNAME")</code> · порт <b>465</b> · SSL/TLS"
         "     или порт 587 · STARTTLS; вход с тем же логином и паролем"
         "" "💡 Для каждой программы лучше завести отдельный пароль приложения («🔑 Пароль приложения» в «Мой ящик»): потеряли телефон — отключите только его пароль.") ;;
    *) return 1 ;;
  esac
  mx_msg "$icon" "$title" "${L[@]}"
}

# mobileconfig АДРЕС ПАРОЛЬ [ИМЯ] — профиль настройки почты для iPhone, iPad и Mac
mobileconfig() {
  local a="$1" p="$2" nm="${3:-$1}" u1 u2 id
  u1=$(tr 'a-z' 'A-Z' </proc/sys/kernel/random/uuid); u2=$(tr 'a-z' 'A-Z' </proc/sys/kernel/random/uuid)
  id="ru.js-mail.$(tr -c 'A-Za-z0-9.-' '-' <<<"$MAIL_HOSTNAME.${a/@/.}" | sed 's/-*$//')"
  cat <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>PayloadContent</key>
  <array>
    <dict>
      <key>EmailAccountDescription</key><string>$(h "$a")</string>
      <key>EmailAccountName</key><string>$(h "$nm")</string>
      <key>EmailAccountType</key><string>EmailTypeIMAP</string>
      <key>EmailAddress</key><string>$(h "$a")</string>
      <key>IncomingMailServerAuthentication</key><string>EmailAuthPassword</string>
      <key>IncomingMailServerHostName</key><string>$MAIL_HOSTNAME</string>
      <key>IncomingMailServerPortNumber</key><integer>993</integer>
      <key>IncomingMailServerUseSSL</key><true/>
      <key>IncomingMailServerUsername</key><string>$(h "$a")</string>
      <key>IncomingPassword</key><string>$(h "$p")</string>
      <key>OutgoingMailServerAuthentication</key><string>EmailAuthPassword</string>
      <key>OutgoingMailServerHostName</key><string>$MAIL_HOSTNAME</string>
      <key>OutgoingMailServerPortNumber</key><integer>465</integer>
      <key>OutgoingMailServerUseSSL</key><true/>
      <key>OutgoingMailServerUsername</key><string>$(h "$a")</string>
      <key>OutgoingPasswordSameAsIncomingPassword</key><true/>
      <key>PayloadDisplayName</key><string>Почта $(h "$a")</string>
      <key>PayloadIdentifier</key><string>$id.mail</string>
      <key>PayloadType</key><string>com.apple.mail.managed</string>
      <key>PayloadUUID</key><string>$u1</string>
      <key>PayloadVersion</key><integer>1</integer>
    </dict>
  </array>
  <key>PayloadDescription</key><string>Настройка почты $(h "$a") (сервер $MAIL_HOSTNAME)</string>
  <key>PayloadDisplayName</key><string>Почта $(h "$a")</string>
  <key>PayloadIdentifier</key><string>$id</string>
  <key>PayloadOrganization</key><string>$MAIL_HOSTNAME</string>
  <key>PayloadRemovalDisallowed</key><false/>
  <key>PayloadType</key><string>Configuration</string>
  <key>PayloadUUID</key><string>$u2</string>
  <key>PayloadVersion</key><integer>1</integer>
</dict>
</plist>
EOF
}

# mb_app_create АДРЕС НАЗВАНИЕ — новый пароль приложения (печатает его)
mb_app_create() {
  local id out
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || return 1
  out=$(jm "$(jq -cn --arg a "$id" --arg d "$2" '[["x:AppPassword/set", {accountId: $a, create: {p: {description: $d}}}, "0"]]')" 2>/dev/null) || return 1
  jq -er '.methodResponses[0][1].created.p.secret // empty' <<<"$out"
}

# ============================================================================
# Веб-панель и мини-приложение MAX: https://MAIL_HOSTNAME/js-mail-app/
# Страницу и проверку входа обслуживает контейнер js-mail-hook (тот же, что принимает
# webhook), а запросы выполняет js-mail: systemd следит за папкой запросов.
# ============================================================================
WEB_SVC="/etc/systemd/system/js-mail-web.service"
WEB_PATHU="/etc/systemd/system/js-mail-web.path"
WEB_LOG="/var/log/js-mail-web.log"
web_on() { [[ "${WEB_ON:-0}" == "1" ]]; }
web_url() { printf 'https://%s/js-mail-app/' "$MAIL_HOSTNAME"; }
web_wanted() { [[ "${MAX_HOOK:-0}" == "1" ]] || web_on; }

web_write_app() {
  mkdir -p "$HOOK_DIR/app"
  cat >"$HOOK_DIR/app/index.html.tmp" <<'APPEOF'
<!DOCTYPE html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="robots" content="noindex">
<title>JS Mail</title>
<link rel="icon" href="data:image/webp;base64,UklGRrwMAABXRUJQVlA4WAoAAAAQAAAAXwAAXwAAQUxQSLMCAAABh+SgjSRHOtfMfeZPOFKIiDx8hEmpRdLIn/NE0AwhCHsZrT/BbnOZbU43VwbRKw2sdz4Titq2gdTu5o+5fQ1ARP8nIAI6PdLgT7vGZaoI0JFtW7XdzLXP/0/MTJGMoX/ocgvcADfSpdAcMTMzw2dG6d27l/j9qrdFWURMAHet1hs4emByP90EvSwrQ5mhtEACFJ0hwpYzJCe3+trOxgYQSrPL0ZkzTz925OD+yWAc+2tbm+u/fTMPrd+VMJPPvfD8gHHf/u/zj7sgR1My9ezlAb1DaEyMUw3+e/MT2kji1NR5+j7EuDtp/HhlQaNw4RS9migx3ZZeYtQjx3BQZzfhgyNMKoNSE7W7MGtYFGuzjW9j/t+UKdfa+RcDbtPzYQp2zM40A/33mJLNDx0OfbQaWVQsvaeM1S8jKbqPL9Zb9+p8Kyvb3BviJVG4XrnKM8660lO0U4q6Qsd14jiqSxw9fnafK/PBS2dJCk9O7KP4vQeqO+TqVJ+quwe6OmV1dnWoOnXVmfu9VHWarC5cnbM8qldfnqq7B+p+T1EdWZ1UnV0d9em+z+WVr/Iegas6tfJcHfd/9/1WdfWrvPp131e/XF23Vd3qsLqr00Rlwez/m3Jd1s708jqVsbrUzznrSs8P4ayiqtAZobWLuCpzcYU2PHQgVZNy/7Euev9/lKo4Om0cV2NfqiLlXm2HIf5q4Yocg7+CW7s/JlQRg786bnVsTA9wNfZgZi18C4j9UjEWBxF3e22orCTDHaNurBJZRYqVFUb/b56gt8bOvRsL/zG6WfrkL6L1DoHGw9i0xv9fzeLRyMYX7/y8vY9xH/7+3kfI7KbBn7749BOHDu4fCHQbC93GaCSN5GtbO8t/XHlvSCS7nC0ADhwcSOJ2EQLZlsCAcAPjCWgYwnYYDTc31hPUkrsGAFZQOCDiCQAAcCgAnQEqYABgAD49GotDoiGhFVoFqCADxLYATplhIL/gPkz+Tasf4z+xcBkc6pV9mvmAfqH+rnrXewfzAfsB64for/1/qE/zzzwPYT9AD9QPTR9jT9wf2o9pL//3r/9i7hP1H93/MDzANYN+z80f8p4l/ArUC/GP5T/iOBhAB+WfzT/UcYvcf/8DkCaAn5o88r6l89H5Z/if/X7hP8o/qH+9/uv+I7lX68+zX+tAyewZ206hbdX+2AIa9wwM+mNJCZzQeJm9OPIkNJdgrKtOO+lnXNYN7EbM0EUOpGvNzhHHQPhUL6uUN9CgJAPxd7jZnH38h9OnO32HTiC2L5GaM0eodk20iGa7n8R9Fp4F3D3vetILDau21bMNjurZbq89FDYzrMDUlroVmuiJwH2s8CgGNJGXYO7i9NnfPxPRdVvIiGSQ42tLSW6KqgAA/ujKDyt/sEPgbhzqmJ9wNhYcmX46imNLeLLJwpCIrhvOhwLqRD28p2KzW9/0p/pHN3T928rsk+pcdDgeCMW3H6IiPafjTbK5P3OryXhNJx3mHT/aENH28PecAEfgLFP8pikYNbGCpm79cg13WiqUCCvFgpa39zK2sH/A2jb2LNydH6p2Lk64Q8sRTKuft/mvOD3RQOJ4gU1a4rZ6AN9YfB/Pcsvp84iafsoGJpUrHDuuXfoyUZ2W33Uv+lUpIJ0uUCAw0a6TICfPHm3ezbYGwPcOHd9t/kcDu8/hR8uuH6TQgHx4F5HoJCBk/8axWieNUNZyhZMxt+1p364lv8/rEqzWQNq3MmBin+i7mXOduGv0Agnp2A1ZlnAfdo0ftrLiHB9+i8tXPFKP/mP8kwP6vCZbwR3JDZa5//Td3ZzuyJ07kJNHb7gGTlSZqsvOQiTdR/IYAjKhCQ3zhe0R89ECnDZo1DkWZD9S4pQWd5Yn+YxvP/iEW+4a5lAJ26E4bxLAbRSK4PtLVOGMgbXCfqH3I+6sNxoR4cF0/9SwHXloGl3RGDaLTdyJnY7hmHOaxf9P58VmWXqLGUV9QZzDQi2zhT1Njf7A9Ofk98ap65yc/YHOY4YyX13gcmNL9uRDMrBlk0BP3EP+vIfAwxm5bHBeetKca1QIIkhHuGY3StfJC/AlgHAjQIF+6UT8oSrpckDKZWRTW8aym9Y4XSpaHu0GO/rS+dCzQhz7cPRuozJhYFk5nfLngG6wBQYqKlj0l2nbG8G8Ok6oQL58dGqdh1UzzqeU9SD5RDf6N/rimnLg4tYoInl2mnO1d78mPnWpcCLdgCS//6XaSuV7vWNG3HPJoQloQ/zGv6SVEkJEEnKqenzHMQfTxt+zY3iZf7rESgzDmmFqIzkV7U/+MTXktaA0jsU1k8wBDf1Mj3cq/z/zGpBvx2CjP4TtxN91OyGb6Wz+2h2QCYlKy8xyYB+yaMxZF46MepdGQeay8yi5yWRHNTM5Gn1EZZvf8HPp51pzU6tcfUYBh6a4BmAb/zOOsZmZWV5SOpQjcWBplp7yzP5mHkiHSdYlPHYyvtmZz61dtSmQ/DvO+Z3uRhOB6jlFludlVy3pTxEyrAwy/Bwu+6wiK2G/BMaKaSCvLPiSeZ/NKSgzei0CjlVyoXZGrdonDQlOBOg+rXuYdRmfbeHTKD4dG7Oi/JPkdO5/c+zs5lmrKBY1MihAHd9rqwzbGewF5obbtCcFIj+Vz07TqE7pyeqvPGA0n9F6VyNAlbJaVEBG4fJKj35sibx7UWkwH0VSoqNbLiGK6oudrFIkUk0pHR6BDT8rlb5ABDgMjGWu1T4QcyQiAoZcH69fPIJElgosZ9vItZmKlNYufStidqWaAd08a97H+y+QxZY9QiLmtGTqZ2F3EXkxlK+Hf3Y0klq3lNTYQvk7z2a982MNMXicfcDmDEhNrxUY+s9jAofeytOcfTlnPHmOCuBG91Add0E8OVky/dlszpDCRtcuGGCkeHqPt3EgZM3gd3vnJpQXC3snAlW39F7c26y8WMkY3zZT5Vc1/Vg3W7eHZjZ6dcmFr6m0pM14CUy+SxAS9Fb/nbvlGtKndeJjqjp/SY6Vy/UOoke2eInexyDyptnV4wqYCQQWuSB+6F9AHeuGPJImrUWBUk8Egyf5hZhPDfJGbRhv1gmXG71chDw1LOtwqLpkjbJ7yWaLnynrktZ5sX4xdyhSC8+HUuS8NV/yPxD3lKvzTNT/jEkAfhrqMJ6beK+ovO8l/KXkx5l01teoxoIPoZvzKN+8n+LReNBQv1E3PBcB5UkAHzzzHH9AfIo1tJvz3T/9KRRTyKs/3R4kJdYwUMceQTNh9XG/H+9eoJhq+DSOk3/1Cf/rxfEI8rmwGPjEnaDH378gO/A8QM/yMYDoQLY42afKt9UpY/dh/IF91WpsKD/BsZ3ROFBEgq05uxZ8qTkA462sobEh5lL/wHdrd/hSwo5Pq+vwLPXflgCnCbI+G5m9i3iT0w5/cnv7hq7lHCKHpdQ8rk/Ml3f/b+ufzsxCl2cvjz+wBBaDY6/WIfCCOG7/rhyZJPBh5tGFg29Iu3rDjgRVCynTyzyud1+Jde3HaQz01TThCestq2y0XrA7frcP/RYCcyrxMezoffsOdqQpPRswWnNGnC2cbtnoX/pJvr+9AdXS0WijNbouE9DCaCkS+tYRSzNv4aCUesP4sOHkfQ7HH3zQ0dVVQWZDcYMHlWd+ou7s0Y9Se0I7Bh/cOpo6OnD8Lj2PhJX+7j4DiQZMdn8fg/4BngvccYgdRI8/xH0exIRKL/OzB8zdXAsj2upfZWRC5vu7Xery8qmD4gVuZOeAeJnxCNayxPBkzSF6pUIZuv0c+b4l4P6Zb6ply9ZCQ2br9F9m+Mxz4bwc/0cQ3vMCS039olmxadu+/7l6kkm5vZ4tKAalPZczJG1Bwv1P8GH0KI/Yc+0UeM4IwVKE4u4WTCOYlxqz+KfGW9BG/vV7eoH0h+RcEIBnuRonxTUF51OEjpujjOSM1ywF/WzjOClf+iUPNhVwqv0pMeNllVqFra+wTp94saeYiZlgsRxPTzBXX+mO903XZCqs9y8Kqvtkj2sLtwtuKOVr9ZC4HZpPPwn1+iVspLNtAazeIv7XKSVBQ/asIwdW3xW7DeYFxKjHGJFFTiaeoZs7x4sUIZxvBdifD0pJao4RF9sdyMIhRngrMz1yX6+MVm8bGQPY/R7qvMHgY7hw9mgR0jzVAo807jN10VlZpPaIu7/+deqOygTnPAo3OGaNSFzMgoELYVIZ9lufv0ThhyoJOmCRz653jYOEKs9Qy6z5giitFMn0fwQtamOkm0yX9A6ox9tsydd1Q/eymScMeMhVELi399/qD+d7vj9aswz8I/7syGzwWWpCMowyVZcqHM87UfHtDBhVa/MAAA==">
<script src="https://st.max.ru/js/max-web-app.js"></script>
<style>
:root{--bg:#f4f5fa;--card:#fff;--ink:#0f172a;--mute:#64748b;--line:rgba(15,23,42,.08);--acc:#6366f1;--acc2:#a855f7;--ok:#16a34a;--warn:#d97706;--bad:#e11d48;--in:#3b82f6;--out:#10b981;--spam:#f59e0b;--r:20px;--tint:rgba(99,102,241,.1);--glass:rgba(244,245,250,.78);--sh:0 1px 2px rgba(15,23,42,.04),0 10px 28px -14px rgba(15,23,42,.14);--glow:rgba(99,102,241,.45)}
:root{color-scheme:light dark}:root[data-theme=light]{color-scheme:light}:root[data-theme=dark]{color-scheme:dark}
@media (prefers-color-scheme:dark){:root:not([data-theme=light]){--bg:#0a0b10;--card:#15171e;--ink:#f1f5f9;--mute:#94a3b8;--line:rgba(255,255,255,.08);--acc:#818cf8;--acc2:#c084fc;--bad:#f43f5e;--tint:rgba(129,140,248,.14);--glass:rgba(10,11,16,.72);--sh:0 0 0 1px rgba(255,255,255,.02);--glow:rgba(129,140,248,.35)}}
:root[data-theme=dark]{--bg:#0a0b10;--card:#15171e;--ink:#f1f5f9;--mute:#94a3b8;--line:rgba(255,255,255,.08);--acc:#818cf8;--acc2:#c084fc;--bad:#f43f5e;--tint:rgba(129,140,248,.14);--glass:rgba(10,11,16,.72);--sh:0 0 0 1px rgba(255,255,255,.02);--glow:rgba(129,140,248,.35)}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
body{margin:0;background:var(--bg);color:var(--ink);font:15px/1.45 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,"Helvetica Neue",Arial,sans-serif;padding-bottom:calc(76px + env(safe-area-inset-bottom))}
header{background:linear-gradient(135deg,var(--acc),var(--acc2));color:#fff;padding:18px 18px 22px;border-radius:0 0 24px 24px}
header h1{margin:0;font-size:20px;font-weight:700;letter-spacing:-.01em}
header .sub{opacity:.85;font-size:13px;margin-top:2px}
main{padding:14px;max-width:720px;margin:0 auto}
.card{background:var(--card);border-radius:var(--r);padding:14px 16px;margin-bottom:12px;box-shadow:0 1px 2px rgba(0,0,0,.04)}
.card h2{font-size:13px;text-transform:uppercase;letter-spacing:.06em;color:var(--mute);margin:0 0 10px;font-weight:600}
.row{display:flex;align-items:center;justify-content:space-between;gap:10px;padding:7px 0;border-top:1px solid var(--line)}
.row:first-of-type{border-top:0}
.row .k{color:var(--mute)}
.row .v{text-align:right;font-weight:500;word-break:break-all}
.chips{display:flex;flex-wrap:wrap;gap:8px}
.chip{display:inline-flex;align-items:center;gap:6px;padding:6px 10px;border-radius:999px;background:var(--bg);font-size:13px;font-weight:500}
.dot{width:8px;height:8px;border-radius:50%;background:var(--ok)}
.dot.bad{background:var(--bad)}.dot.warn{background:var(--warn)}
.grid{display:grid;grid-template-columns:1fr 1fr;gap:12px}
.stat .n{font-size:24px;font-weight:700;letter-spacing:-.02em}
.stat .l{color:var(--mute);font-size:13px}
.bar{height:8px;background:var(--line);border-radius:99px;overflow:hidden;margin-top:6px}
.bar i{display:block;height:100%;background:var(--acc);border-radius:99px}
.bar i.warn{background:var(--warn)}.bar i.bad{background:var(--bad)}
.btns{display:flex;flex-wrap:wrap;gap:8px;margin-top:10px}
button,.btn{appearance:none;border:0;border-radius:12px;padding:10px 14px;font:inherit;font-weight:600;background:var(--acc);color:#fff;cursor:pointer;text-decoration:none;display:inline-block}
button.sec,.btn.sec{background:var(--bg);color:var(--ink)}
button.danger{background:var(--bad)}
button:disabled{opacity:.5}
.list .item{display:block;padding:10px 0;border-top:1px solid var(--line);cursor:pointer}
.list .item:first-child{border-top:0}
.item .t{display:flex;justify-content:space-between;gap:8px;font-weight:600}
.item .s{color:var(--mute);font-size:13px}
.prob{color:var(--bad);font-size:14px;padding:3px 0}
.muted{color:var(--mute);font-size:13px}
.tabs{position:fixed;left:0;right:0;bottom:0;display:flex;background:var(--card);border-top:1px solid var(--line);padding:6px 6px calc(6px + env(safe-area-inset-bottom))}
.tabs button{flex:1;background:none;color:var(--mute);padding:6px 2px;font-size:11px;font-weight:600;border-radius:10px}
.tabs button b{display:block;font-size:20px;line-height:1.2}
.tabs button.on{color:var(--acc);background:var(--bg)}
svg{width:100%;height:auto;display:block}
.legend{display:flex;gap:12px;font-size:12px;color:var(--mute);margin-top:6px}
.legend span:before{content:"";display:inline-block;width:9px;height:9px;border-radius:3px;margin-right:5px;vertical-align:-1px;background:var(--c)}
.seg{display:flex;flex-wrap:wrap;gap:6px;margin-bottom:12px}
.seg button{background:var(--card);color:var(--ink);padding:8px 12px;font-weight:500}
.seg button.on{background:var(--acc);color:#fff}
.howto p{margin:8px 0}
.howto a{color:var(--acc)}
code,.mono{font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:14px;background:var(--bg);padding:1px 6px;border-radius:6px}
input,textarea{width:100%;font:inherit;padding:10px 12px;border-radius:12px;border:1px solid var(--line);background:var(--bg);color:var(--ink)}
textarea{min-height:80px;resize:vertical}
.modal{position:fixed;inset:0;background:rgba(0,0,0,.45);display:flex;align-items:flex-end;justify-content:center;z-index:9}
.sheet{background:var(--card);width:100%;max-width:720px;border-radius:22px 22px 0 0;padding:18px 18px calc(18px + env(safe-area-inset-bottom));max-height:88vh;overflow:auto}
.sheet h3{margin:0 0 8px;font-size:18px}
.secret{font-family:ui-monospace,Menlo,Consolas,monospace;font-size:18px;padding:12px;border-radius:12px;background:var(--bg);word-break:break-all;margin:10px 0;user-select:all}
.center{text-align:center;padding:40px 10px;color:var(--mute)}
.toast{position:fixed;left:50%;bottom:calc(86px + env(safe-area-inset-bottom));transform:translateX(-50%);background:var(--ink);color:var(--bg);padding:10px 16px;border-radius:12px;font-size:14px;z-index:10;max-width:90%}
.switch{display:flex;justify-content:space-between;align-items:center;padding:8px 0;border-top:1px solid var(--line)}
.chead{display:flex;justify-content:space-between;align-items:center;margin-bottom:8px}
.chead h2{margin:0}
.mini{display:inline-flex;background:var(--bg);border-radius:10px;padding:2px}
.mini button{background:none;color:var(--mute);padding:5px 10px;font-size:12px;border-radius:8px}
.mini button.on{background:var(--card);color:var(--ink);box-shadow:0 1px 2px rgba(0,0,0,.08)}
.hit{fill:transparent;cursor:pointer}
.hit.on{fill:var(--acc);fill-opacity:.14}
.cd{font-size:13px;color:var(--mute);min-height:20px;margin-top:6px}
.cd b{color:var(--ink)}
.tabs button{position:relative}
.badge{position:absolute;top:2px;left:calc(50% + 6px);min-width:18px;height:18px;padding:0 5px;border-radius:9px;background:var(--bad);color:#fff;font-size:11px;font-style:normal;line-height:18px}
.chip.bad{background:rgba(220,38,38,.1);color:var(--bad)}
.act{display:flex;gap:6px;margin-top:8px;flex-wrap:wrap}
.act button{padding:7px 12px;font-size:13px}
.link{font-family:ui-monospace,Menlo,Consolas,monospace;font-size:12px;color:var(--mute);word-break:break-all;margin-top:4px}
.form{display:grid;grid-template-columns:2fr 1fr 1fr;gap:8px;margin-top:10px}
.form label{font-size:12px;color:var(--mute)}
select{width:100%;font:inherit;padding:10px 12px;border-radius:12px;border:1px solid var(--line);background:var(--bg);color:var(--ink)}
.big{font-size:18px;font-weight:700;word-break:break-all}
.sk{background:linear-gradient(90deg,var(--line) 25%,var(--bg) 50%,var(--line) 75%);background-size:300% 100%;animation:sk 1.3s ease-in-out infinite;border-radius:8px;height:12px;margin:8px 0}
@keyframes sk{0%{background-position:100% 0}100%{background-position:0 0}}
#ptr{position:fixed;left:50%;top:8px;transform:translate(-50%,-64px);display:flex;align-items:center;gap:8px;background:var(--card);color:var(--ink);border-radius:99px;padding:6px 14px 6px 6px;font-size:13px;font-weight:600;box-shadow:0 6px 20px -6px rgba(0,0,0,.3);z-index:30;opacity:0;transition:opacity .15s;pointer-events:none}
#ptr.on,#ptr.spin{opacity:1}
#ptr.spin{transition:transform .25s cubic-bezier(.2,.8,.2,1),opacity .15s}
#ptr .pi{width:30px;height:30px;border-radius:50%;display:inline-flex;align-items:center;justify-content:center;background:var(--tint);color:var(--acc);transition:background .2s,color .2s}
#ptr .pi .ico{width:17px;height:17px}
#ptr.ready .pi,#ptr.spin .pi{background:var(--acc);color:#fff}
#ptr.spin .pi{animation:ptrs .8s linear infinite}
@keyframes ptrs{to{transform:rotate(360deg)}}
.upd{display:flex;align-items:center;gap:12px;max-width:340px;margin:14px auto 6px;padding:10px 16px 10px 10px;border-radius:18px;background:var(--card);border:1px dashed var(--line);color:var(--mute);font-size:12px;cursor:pointer;-webkit-tap-highlight-color:transparent}
.upd .ui{width:36px;height:36px;border-radius:12px;flex:none;display:inline-flex;align-items:center;justify-content:center;background:var(--tint);color:var(--acc)}
.upd .ui .ico{width:18px;height:18px;animation:updn 2.4s ease-in-out infinite}
.upd.spin .ui .ico{animation:ptrs .8s linear infinite}
@keyframes updn{0%,60%,100%{transform:translateY(0)}30%{transform:translateY(3px) rotate(40deg)}}
.upd b{display:block;color:var(--ink);font-size:13px;font-weight:600}
.upd span{display:block}
.sysch{width:100%;height:90px;display:block;margin:4px 0 2px}
.sysl{display:flex;gap:12px;align-items:center;font-size:12px;color:var(--mute);margin-bottom:6px;flex-wrap:wrap}
.sysl i{display:inline-block;width:10px;height:3px;border-radius:2px;margin-right:5px;vertical-align:middle}
.sysl .muted{margin-left:auto}
.status{display:flex;gap:12px;align-items:center}
.status .ic{font-size:30px;line-height:1}
.status b{font-size:17px}
.tiles{display:grid;grid-template-columns:1fr 1fr;gap:12px;margin-bottom:12px}
.tiles .card{margin:0}
.tile .l{color:var(--mute);font-size:13px}
.tile .n{font-size:26px;font-weight:800;letter-spacing:-.02em;line-height:1.2}
.tile svg{height:26px}
.hsec{border-top:1px solid var(--line)}
.hsec:first-of-type{border-top:0}
.sech{display:flex;justify-content:space-between;align-items:center;padding:11px 0;cursor:pointer;font-weight:600}
.cnt{min-width:26px;height:22px;border-radius:11px;padding:0 8px;display:inline-flex;align-items:center;justify-content:center;font-size:12px;font-weight:700}
.cnt.bad{background:rgba(220,38,38,.12);color:var(--bad)}.cnt.ok{background:rgba(22,163,74,.12);color:var(--ok)}
.pi{padding:0 0 12px}
.pi .pt{color:var(--bad);font-size:14px;font-weight:500}
.pi .pf{color:var(--mute);font-size:13px;margin:4px 0 6px}
.rec{background:var(--bg);border-radius:10px;padding:8px 10px;margin:6px 0;font-size:12px}
.rec .rn{font-family:ui-monospace,Menlo,Consolas,monospace;font-weight:600;word-break:break-all}
.rec .rv{font-family:ui-monospace,Menlo,Consolas,monospace;color:var(--mute);word-break:break-all;margin-top:2px;max-height:54px;overflow:hidden}
.rec .act{margin-top:6px}
.av{width:38px;height:38px;border-radius:50%;display:inline-flex;align-items:center;justify-content:center;color:#fff;font-weight:700;font-size:14px;flex:none}
.li{display:flex;gap:12px;align-items:center;padding:10px 0;border-top:1px solid var(--line);cursor:pointer}
.li:first-child{border-top:0}
.li .t{flex:1;min-width:0}
.li .t .a{font-weight:600;word-break:break-all}
.agrid{display:grid;grid-template-columns:repeat(3,1fr);gap:8px;margin:12px 0}
.agrid button{background:var(--bg);color:var(--ink);padding:12px 4px;font-size:12px;border-radius:14px;line-height:1.25}
.agrid button b{display:block;font-size:22px;margin-bottom:3px}
.agrid button.red{color:var(--bad)}
.agrid.card3 button{background:var(--card)}
.agrid.card3 button[style*="--c"] b{background:color-mix(in srgb,var(--c) 15%,transparent);color:var(--c)}
.agrid.card3 button.pri b{background:linear-gradient(135deg,var(--acc),var(--acc2));color:#fff;box-shadow:0 8px 16px -8px var(--glow)}
.agrid.card3 button small{display:block;color:var(--mute);font-size:11px;font-weight:500;margin-top:2px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;padding:0 4px}
.tile .wel{margin-top:8px;padding:7px 10px;font-size:12.5px;width:100%}
.tile.emp .n{font-size:24px;line-height:1.3;color:var(--mute)}
.feed h2{display:flex;align-items:center;justify-content:space-between}
.feed h2 a{font-size:13px;font-weight:600;color:var(--acc);text-decoration:none}
.cmp .cf{display:flex;align-items:center;gap:10px;border-bottom:1px solid var(--line);padding:2px 0;margin:0}
.cmp .cf>span{color:var(--mute);font-size:13px;min-width:56px}
.cmp .cf input{border:0;background:none;padding:12px 0;flex:1;min-width:0;box-shadow:none;border-radius:0;margin:0}
.cmp textarea{border:0;background:none;margin:8px 0 0;min-height:220px;resize:none;box-shadow:none;padding:6px 0;border-radius:0;font-size:15px;line-height:1.5}
.cmp .ccb{background:none;box-shadow:none;color:var(--acc);padding:6px 0 0;font-size:13px;font-weight:600}
.cmp .cmf{display:flex;align-items:center;gap:6px;color:var(--mute);font-size:12.5px;margin-top:8px}
.cmp .cmf .ico{width:15px;height:15px}
.rbar{display:grid;grid-template-columns:repeat(auto-fit,minmax(90px,1fr));gap:8px;margin:0 0 12px}
.rbar button{display:flex;flex-direction:column;align-items:center;gap:4px;padding:12px 4px;font-size:12.5px;border-radius:16px;background:var(--card);color:var(--ink);border:1px solid var(--line)}
.rbar button .ico{width:21px;height:21px;color:var(--acc)}
.li.att{cursor:pointer}
.li.att.busy{opacity:.55;pointer-events:none}
.fopt{float:right;background:none;box-shadow:none;color:var(--mute);padding:0 4px}
.onill{position:relative;width:150px;height:130px;margin:0 auto}
.onill .eic.big{position:absolute;left:25px;top:15px;background:linear-gradient(135deg,var(--acc),var(--acc2));color:#fff;box-shadow:0 18px 36px -14px var(--glow)}
.onill i{position:absolute;display:flex;align-items:center;justify-content:center;width:40px;height:40px;border-radius:14px;background:var(--card);color:var(--acc);box-shadow:0 8px 20px -8px rgba(0,0,0,.25);animation:bob 3s ease-in-out infinite}
.onill i .ico{width:20px;height:20px}
.onill i.b1{right:0;top:0}
.onill i.b2{left:0;bottom:0;animation-delay:-1.5s}
@keyframes bob{50%{transform:translateY(-6px)}}
.orl{display:flex;align-items:center;gap:12px;color:var(--mute);font-size:12.5px;margin:4px 6px 12px}
.orl::before,.orl::after{content:"";flex:1;height:1px;background:var(--line)}
.maxb{background:linear-gradient(135deg,#3C22FE,#8419FF)!important;color:#fff!important}
.mxi{display:inline-block;width:16px;height:16px;vertical-align:-3px;flex:none;cursor:pointer;background:url("data:image/svg+xml,<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 100 100'><defs><linearGradient id='g' x1='0' y1='1' x2='1' y2='0'><stop offset='0' stop-color='%2300EAFF'/><stop offset='.5' stop-color='%233C22FE'/><stop offset='1' stop-color='%238419FF'/></linearGradient></defs><path fill='url(%23g)' fill-rule='evenodd' d='M50.76 .26C78.29 .26 99.89 22.6 99.89 50.15 99.89 77.7 77.61 99.49 51.02 99.49 41.59 99.49 37.01 98.16 29.65 92.95 29.14 92.59 28.45 92.68 28.02 93.14 22.36 99.18 7.85 103.43 7.19 95.18 7.19 80.79 0 71.45 0 49.88 0 21.55 23.22 .26 50.76 .26ZM51.53 24.81C38.46 24.13 28.26 33.2 26.01 47.38 24.15 59.13 27.45 73.45 30.28 74.18 31.48 74.48 34.36 72.28 36.46 70.3 36.85 69.93 37.45 69.86 37.91 70.15 41.18 72.15 44.88 73.65 48.96 73.86 62.37 74.56 74.26 64.06 74.96 50.65 75.66 37.23 64.94 25.5 51.53 24.81Z'/></svg>") center/contain no-repeat}
.mxw{width:22px;height:22px;border-radius:50%;background-color:#fff;background-size:16px;margin-right:8px;vertical-align:-6px}
.mxu{display:inline-flex;align-items:center;gap:5px;padding:2px 9px 2px 6px;border-radius:999px;background:var(--tint);font-size:12px;font-weight:600;color:var(--ink);vertical-align:1px}
.status .ic .mxi{width:30px;height:30px}
#lgs{margin-bottom:12px}
.onc .act2{display:block;width:100%;margin-top:10px;padding:12px;font-size:15px;background:var(--tint);color:var(--acc);box-shadow:none}
.hero{background:linear-gradient(135deg,var(--acc),var(--acc2));color:#fff;border-radius:var(--r);padding:18px;text-align:center;margin-bottom:12px}
.hero svg{width:120px;height:120px;margin:0 auto}
.hero .a{font-weight:700;font-size:16px;word-break:break-all;margin-top:6px}
.hero .h{opacity:.85;font-size:13px}
.ev{display:flex;gap:12px;padding:10px 0;border-top:1px solid var(--line)}
.ev:first-child{border-top:0}
.ev .i{width:36px;height:36px;border-radius:50%;display:flex;align-items:center;justify-content:center;flex:none;font-size:17px;background:var(--bg)}
.ev .i.ok{background:rgba(22,163,74,.12)}.ev .i.bad{background:rgba(220,38,38,.12)}.ev .i.warn{background:rgba(217,119,6,.14)}.ev .i.info{background:rgba(79,70,229,.12)}
.ev .t{flex:1;min-width:0}.ev .t div:first-child{font-weight:600;font-size:14px;word-break:break-word}
.ev .go{color:var(--acc);font-weight:600}
.day{font-size:12px;font-weight:700;color:var(--mute);text-transform:uppercase;letter-spacing:.06em;margin:14px 4px 6px}
pre.log{font-family:ui-monospace,Menlo,Consolas,monospace;font-size:11px;white-space:pre-wrap;word-break:break-all;background:var(--bg);border-radius:10px;padding:10px;max-height:55vh;overflow:auto}
/* Современный вид */
body{font-family:Inter,-apple-system,BlinkMacSystemFont,"SF Pro Text","Segoe UI",Roboto,"Helvetica Neue",Arial,sans-serif;-webkit-font-smoothing:antialiased;letter-spacing:-.006em;min-height:100vh;padding-bottom:calc(104px + env(safe-area-inset-bottom));
  background:radial-gradient(900px 420px at 110% -8%,rgba(168,85,247,.13),transparent 60%),radial-gradient(800px 380px at -15% -5%,rgba(99,102,241,.12),transparent 60%),var(--bg);background-attachment:fixed}
header{position:sticky;top:0;z-index:6;background:var(--glass);-webkit-backdrop-filter:saturate(180%) blur(18px);backdrop-filter:saturate(180%) blur(18px);color:var(--ink);padding:10px 16px;border-radius:0;border-bottom:1px solid transparent;transition:border-color .2s;display:flex;align-items:center;gap:10px}
header.sc{border-bottom-color:var(--line)}
header .logo{width:36px;height:36px;flex:none;border-radius:9px;box-shadow:0 6px 16px -6px var(--glow)}
header .bt{flex:1;min-width:0}
header h1{font-size:15px;font-weight:700;letter-spacing:-.01em;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
header .sub{opacity:1;color:var(--mute);font-size:12px;margin-top:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
header .ht{font-weight:700;font-size:15px;opacity:0;transform:translateY(4px);transition:opacity .2s,transform .2s;white-space:nowrap}
header.sc .ht{opacity:1;transform:none}
.lt{max-width:720px;margin:0 auto;padding:14px 18px 2px;font-size:32px;font-weight:800;letter-spacing:-.03em;line-height:1.1}
.lt:empty{display:none}
main{padding:12px 14px}
.card{border-radius:var(--r);padding:16px;margin-bottom:12px;border:1px solid var(--line);box-shadow:var(--sh)}
.card h2{font-size:15px;text-transform:none;letter-spacing:-.01em;color:var(--ink);font-weight:700;margin-bottom:12px}
.row{padding:9px 0}
.v,.n,.big,.tile .n,.stat .n,.cnt,.badge{font-variant-numeric:tabular-nums}
.chip{background:var(--bg);border:1px solid var(--line);padding:6px 11px}
.dot{box-shadow:0 0 0 3px rgba(22,163,74,.16)}
.dot.bad{box-shadow:0 0 0 3px rgba(225,29,72,.16)}
.bar{height:6px;background:rgba(127,127,127,.16)}
.bar i{background:linear-gradient(90deg,var(--acc),var(--acc2))}
button,.btn{border-radius:14px;padding:11px 16px;font-weight:600;letter-spacing:-.005em;transition:transform .12s ease,opacity .2s,background .2s,box-shadow .2s}
button:active:not(:disabled),.btn:active{transform:scale(.97)}
.btns>button:not(.sec):not(.danger),.btns>.btn:not(.sec),.switch>button:not(.sec){background:linear-gradient(135deg,var(--acc),var(--acc2));box-shadow:0 8px 18px -8px var(--glow)}
button.sec,.btn.sec{background:var(--tint);color:var(--acc)}
button.danger{background:var(--bad);box-shadow:0 8px 18px -8px rgba(225,29,72,.5)}
.tabs{left:12px;right:12px;bottom:calc(10px + env(safe-area-inset-bottom));max-width:560px;margin:0 auto;border:1px solid var(--line);border-radius:26px;background:var(--glass);-webkit-backdrop-filter:saturate(180%) blur(20px);backdrop-filter:saturate(180%) blur(20px);padding:6px;gap:2px;box-shadow:0 14px 34px -14px rgba(15,23,42,.35)}
.tabs button{font-size:10.5px;padding:7px 2px 6px;border-radius:20px;font-weight:600;transition:color .2s,background .25s}
.tabs button b{height:24px;margin-bottom:2px}
.tabs svg{width:24px;height:24px;margin:0 auto;fill:none;stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round}
.tabs button.on{background:var(--tint);color:var(--acc)}
.tabs button.on svg{stroke-width:2.2}
.tabs[hidden]{display:none}
.badge{top:3px;left:calc(50% + 4px);border:2px solid var(--card);height:20px;line-height:16px;border-radius:10px}
.seg{gap:8px;overflow-x:auto;flex-wrap:nowrap;scrollbar-width:none;padding-bottom:2px}
.seg::-webkit-scrollbar{display:none}
.seg button{border:1px solid var(--line);border-radius:999px;white-space:nowrap;padding:8px 14px}
.seg button.on{background:var(--ink);color:var(--card);border-color:var(--ink)}
.mini{border-radius:12px;padding:3px}
.mini button{border-radius:9px}
input,textarea,select{border-radius:14px;background:var(--card);transition:border-color .15s,box-shadow .15s}
input:focus,textarea:focus,select:focus{outline:none;border-color:var(--acc);box-shadow:0 0 0 4px var(--tint)}
.modal{background:rgba(8,10,20,.42);-webkit-backdrop-filter:blur(4px);backdrop-filter:blur(4px);animation:fade .2s ease}
.sheet{border-radius:28px 28px 0 0;padding:10px 18px calc(18px + env(safe-area-inset-bottom));animation:up .32s cubic-bezier(.2,.8,.2,1)}
.sheet:before{content:"";display:block;width:40px;height:5px;border-radius:3px;background:rgba(127,127,127,.35);margin:0 auto 14px}
.sheet h3{font-size:20px;font-weight:800;letter-spacing:-.02em}
.sns{display:grid;grid-template-columns:repeat(3,1fr);gap:8px}
.sn{background:var(--tint);border-radius:14px;padding:10px;text-align:center}.sn b{display:block;font-size:22px;font-weight:800;line-height:1.2}.sn span{font-size:11.5px;color:var(--mute)}
.dlr{display:flex;align-items:center;gap:8px;padding:8px 0;border-top:1px solid var(--line)}.dlr:first-of-type{border-top:0}
.dlr .dot{width:9px;height:9px;border-radius:50%;flex:none}.dlr .ico{width:17px;height:17px;opacity:.7}.dlr .k{flex:1}.dlr .v{font-weight:600;text-align:right}
.dco{display:flex;align-items:center;gap:6px;padding:6px 0;border-top:1px solid var(--line)}.dco label{flex:1;display:flex;gap:10px;align-items:center}.dco.off span{opacity:.5}
.dco button{padding:6px 10px;min-width:0}
.nwi{padding:4px 0}.nwi+.nwi{border-top:1px solid var(--line);padding-top:10px;margin-top:8px}
.nwb{white-space:pre-wrap;word-break:break-word;margin-top:4px}.nwb.clamp{display:-webkit-box;-webkit-line-clamp:4;-webkit-box-orient:vertical;overflow:hidden}
.nwc{cursor:pointer}.nwc h2{display:flex;justify-content:space-between;align-items:center}
.chat{display:flex;flex-direction:column;gap:8px;max-height:42vh;overflow:auto;margin:4px 0 10px}.chat:empty{display:none}
.chat .bu,.chat .ba{max-width:86%;padding:8px 12px;border-radius:16px;white-space:pre-wrap;word-break:break-word}
.chat .bu{align-self:flex-end;background:var(--acc);color:#fff;border-bottom-right-radius:5px}
.chat .ba{align-self:flex-start;background:var(--tint);border:1px solid var(--line);border-bottom-left-radius:5px}
.chat .bm{font-size:11px;opacity:.7;margin-top:3px}
.toast{bottom:calc(100px + env(safe-area-inset-bottom));border-radius:999px;padding:11px 18px;font-weight:600;box-shadow:0 10px 30px -10px rgba(0,0,0,.4);animation:pop .25s cubic-bezier(.2,.8,.2,1)}
.secret{border:1px dashed var(--line)}
.st-ok{background:linear-gradient(135deg,rgba(22,163,74,.14),rgba(22,163,74,.02) 70%),var(--card)}
.st-bad{background:linear-gradient(135deg,rgba(225,29,72,.14),rgba(225,29,72,.02) 70%),var(--card)}
.st-warn{background:linear-gradient(135deg,rgba(217,119,6,.15),rgba(217,119,6,.02) 70%),var(--card)}
.status{gap:14px}
.status .ic{width:46px;height:46px;border-radius:15px;flex:none;display:flex;align-items:center;justify-content:center;font-size:22px;font-weight:800;color:#fff;background:var(--mute)}
.st-ok .ic{background:var(--ok);animation:pulse 2.4s ease-out infinite}
.st-bad .ic{background:var(--bad);box-shadow:0 8px 18px -8px rgba(225,29,72,.6)}
.st-warn .ic{background:var(--warn)}
.status b{font-size:18px;letter-spacing:-.015em}
.tiles{gap:10px}
.tile{padding:14px}
.tile .l{font-size:12.5px;font-weight:500}
.tile .n{font-size:28px;font-weight:800;letter-spacing:-.03em;margin:2px 0}
.sech{padding:12px 0}
.cnt{height:24px;border-radius:12px}
.pi .pt{font-weight:600}
.rec{border:1px solid var(--line);border-radius:14px;padding:10px 12px}
.av{width:40px;height:40px;border-radius:14px;font-size:15px}
.li{padding:11px 0}
.agrid{gap:10px}
.agrid button{border:1px solid var(--line);border-radius:18px;padding:14px 4px;font-weight:600}
.agrid button b{font-size:24px}
.hero{border-radius:26px;padding:22px 18px;position:relative;overflow:hidden;background:radial-gradient(circle at 15% 0%,rgba(255,255,255,.28),transparent 45%),linear-gradient(135deg,var(--acc),var(--acc2) 65%,var(--acc3,#ec4899));box-shadow:0 18px 40px -18px var(--glow)}
.ev .i{border-radius:13px}
.day{letter-spacing:.04em;margin:16px 4px 8px}
.upd{margin:10px 0 4px}
#ptr{border:1px solid var(--line)}
.sk{border-radius:10px;background:linear-gradient(90deg,rgba(127,127,127,.12) 25%,rgba(127,127,127,.22) 50%,rgba(127,127,127,.12) 75%);background-size:300% 100%}
#main.anim>*{animation:in .38s cubic-bezier(.2,.7,.2,1) both}
#main.anim>*:nth-child(2){animation-delay:.04s}#main.anim>*:nth-child(3){animation-delay:.08s}#main.anim>*:nth-child(4){animation-delay:.12s}#main.anim>*:nth-child(5){animation-delay:.16s}#main.anim>*:nth-child(n+6){animation-delay:.2s}
@keyframes in{from{opacity:0;transform:translateY(10px)}to{opacity:1;transform:none}}
@keyframes up{from{transform:translateY(100%)}to{transform:none}}
@keyframes fade{from{opacity:0}to{opacity:1}}
@keyframes pop{from{opacity:0;transform:translate(-50%,10px) scale(.96)}to{opacity:1;transform:translate(-50%,0)}}
@keyframes pulse{0%{box-shadow:0 0 0 0 rgba(22,163,74,.35)}70%{box-shadow:0 0 0 12px rgba(22,163,74,0)}100%{box-shadow:0 0 0 0 rgba(22,163,74,0)}}
@media (prefers-color-scheme:dark){html:not([data-theme=light]) .card{box-shadow:none}html:not([data-theme=light]) .tabs{box-shadow:0 14px 34px -10px rgba(0,0,0,.7)}html:not([data-theme=light]) .seg button.on{background:var(--acc);border-color:var(--acc);color:#fff}}
html[data-theme=dark] .card{box-shadow:none}html[data-theme=dark] .tabs{box-shadow:0 14px 34px -10px rgba(0,0,0,.7)}html[data-theme=dark] .seg button.on{background:var(--acc);border-color:var(--acc);color:#fff}

/* Значки, плитки, переключатели, свайпы */
.ico{width:18px;height:18px;fill:none;stroke:currentColor;stroke-width:2;stroke-linecap:round;stroke-linejoin:round;display:inline-block;vertical-align:-3px;flex:none}
button .ico{width:17px;height:17px;margin:0 6px 0 -2px;vertical-align:-3.5px}
.card h2 .ico{width:18px;height:18px;color:var(--acc);vertical-align:-3px;margin-right:2px}
.sheet h3 .ico{width:22px;height:22px;color:var(--acc);vertical-align:-4px;margin-right:2px}
.card{scroll-margin-top:72px}
.greet{color:var(--mute);font-size:14px;margin:-4px 4px 12px}
.tile{cursor:pointer;transition:transform .12s ease}
.tile:active{transform:scale(.98)}
.tile .th{display:flex;align-items:center;justify-content:space-between;gap:6px;margin-bottom:4px}
.tl{display:flex;align-items:center;gap:9px;min-width:0}
.tic{position:relative;width:30px;height:30px;border-radius:10px;display:inline-flex;align-items:center;justify-content:center;color:var(--c,var(--acc));flex:none}
.tic:before{content:"";position:absolute;inset:0;border-radius:inherit;background:currentColor;opacity:.13}
.tic .ico{width:16px;height:16px;position:relative}
.chev{width:16px;height:16px;color:var(--mute);opacity:.55;flex:none}
.flash{animation:flash 1.3s ease}
@keyframes flash{0%,100%{box-shadow:var(--sh)}25%{box-shadow:0 0 0 3px var(--acc)}}
.sech .tl{font-weight:600}
.rq{display:flex;gap:12px;padding:12px 0;border-top:1px solid var(--line)}
.chead+.rq,.list>.rq:first-child{border-top:0}
.rq .t{flex:1;min-width:0}
.rq .t b{display:block}
.pill{display:inline-block;font-size:11px;font-weight:600;padding:1px 8px;border-radius:99px;background:var(--tint);color:var(--acc);vertical-align:1px;word-break:normal}
.pill.bad{background:rgba(225,29,72,.12);color:var(--bad)}
.agrid button b{display:flex;width:44px;height:44px;margin:0 auto 7px;border-radius:14px;align-items:center;justify-content:center;background:var(--tint);color:var(--acc)}
.agrid button b .ico{width:22px;height:22px;margin:0}
.agrid button.red b{background:rgba(225,29,72,.12);color:var(--bad)}
.ev{align-items:center}
.ev .i{color:var(--acc)}.ev .i.ok{color:var(--ok)}.ev .i.bad{color:var(--bad)}.ev .i.warn{color:var(--warn)}
.ev .i .ico{width:18px;height:18px}
.empty,.errb{text-align:center;padding:18px 8px}
.errb{padding:28px 16px}
.eic{width:66px;height:66px;border-radius:22px;margin:0 auto 14px;display:flex;align-items:center;justify-content:center;color:#fff;background:radial-gradient(circle at 25% 15%,rgba(255,255,255,.35),transparent 50%),linear-gradient(135deg,var(--acc),var(--acc2));box-shadow:0 14px 26px -12px var(--glow)}
.eic .ico{width:30px;height:30px}
.eic.bad{background:radial-gradient(circle at 25% 15%,rgba(255,255,255,.35),transparent 50%),linear-gradient(135deg,#f43f5e,#f97316);box-shadow:0 14px 26px -12px rgba(244,63,94,.55)}
.empty b,.errb b{display:block;font-size:17px;letter-spacing:-.01em;margin-bottom:4px}
.empty .muted,.errb .muted{max-width:320px;margin:0 auto}
.empty .btns,.errb .btns{justify-content:center}
.tg{display:flex;align-items:center;justify-content:space-between;gap:12px;padding:12px 0;border-top:1px solid var(--line);cursor:pointer;-webkit-user-select:none;user-select:none}
.tg:first-child,h2+.tg{border-top:0}
.tg .tt{min-width:0;font-weight:600}
.tg .tt small{display:block;color:var(--mute);font-size:12.5px;font-weight:400;word-break:break-word;margin-top:1px}
.tg .tt small a{color:var(--acc);font-weight:600;text-decoration:none}
.tg input{position:absolute;opacity:0;pointer-events:none;width:0;height:0}
.tg i{flex:none;width:51px;height:31px;border-radius:16px;background:rgba(127,127,127,.28);position:relative;transition:background .2s}
.tg i:after{content:"";position:absolute;top:3px;left:3px;width:25px;height:25px;border-radius:50%;background:#fff;box-shadow:0 2px 5px rgba(0,0,0,.22);transition:transform .22s cubic-bezier(.2,.8,.2,1)}
.tg input:checked+i{background:var(--ok)}
.tg input:checked+i:after{transform:translateX(20px)}
.tg input:disabled+i{opacity:.55}
.tgs{margin:6px 0 4px}
.swr{position:relative;overflow:hidden}
.swr+.swr{border-top:1px solid var(--line)}
.swr .li{border-top:0}
.swa{position:absolute;top:0;right:0;bottom:0;display:flex}
.swa button{border-radius:0;width:82px;padding:0 4px;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:4px;font-size:12px;color:#fff;box-shadow:none}
.swa button .ico{margin:0;width:20px;height:20px}
.swa .sa1{background:var(--acc)}.swa .sa2{background:var(--bad)}.swa .sa3{background:var(--ok)}
.swc{position:relative;z-index:1;background:var(--card);transition:transform .25s cubic-bezier(.2,.8,.2,1);touch-action:pan-y}
.steps{margin:-4px 0}
.clis{display:grid;grid-template-columns:repeat(auto-fit,minmax(96px,1fr));gap:8px;margin:2px 0 12px}
.clis button{display:flex;flex-direction:column;align-items:flex-start;gap:2px;padding:10px 12px;border-radius:14px;background:var(--bg);color:var(--ink);border:1px solid var(--line);text-align:left;box-shadow:none}
.clis button b{font-size:14px}
.clis button span{font-size:11.5px;color:var(--mute);font-weight:500;line-height:1.25}
.clis button.on{border-color:var(--acc);background:var(--tint);color:var(--acc)}
.shot{margin:0 0 10px;border-radius:18px;overflow:hidden;background:linear-gradient(135deg,var(--acc),var(--acc2));aspect-ratio:4/3;position:relative}
.shot img{width:100%;height:100%;object-fit:cover;display:block}
.shot .ph{display:none;position:absolute;inset:0;flex-direction:column;align-items:center;justify-content:center;gap:6px;color:#fff;background:radial-gradient(300px 160px at 80% 0,rgba(255,255,255,.25),transparent 60%)}
.shot .ph .ico{width:44px;height:44px;margin-bottom:4px}
.shot .ph b{font-size:18px}
.shot .ph span{font-size:12.5px;opacity:.85}
.shot.none{aspect-ratio:16/7}
.shot.none img{display:none}
.shot.none .ph{display:flex}
.step{display:flex;gap:14px;padding:12px 0}
.step+.step{border-top:1px solid var(--line)}
.sn{width:32px;height:32px;border-radius:50%;flex:none;display:flex;align-items:center;justify-content:center;font-weight:800;color:#fff;background:linear-gradient(135deg,var(--acc),var(--acc2));box-shadow:0 6px 14px -6px var(--glow)}
.step .sc{min-width:0;flex:1}
.step b{display:block;font-size:15.5px;margin:5px 0 2px}
.step a{color:var(--acc);font-weight:600}
.step .wide{display:flex;align-items:center;justify-content:center;width:100%;margin-top:10px;background:linear-gradient(135deg,var(--acc),var(--acc2));box-shadow:0 8px 18px -8px var(--glow);color:#fff}
.cp{display:flex;align-items:center;justify-content:space-between;gap:10px;padding:12px 14px;border:1px solid var(--line);border-radius:16px;margin-bottom:8px;background:var(--bg);transition:transform .12s}
.cp[data-c]{cursor:pointer}
.cp[data-c]:active{transform:scale(.985)}
.cp .k{color:var(--mute);font-size:12px}
.cp .v{font-size:16px;font-weight:700;word-break:break-all;background:none;padding:0}
.cp .ico{color:var(--acc);width:20px;height:20px}
.ports{display:grid;grid-template-columns:repeat(3,1fr);gap:8px;margin-top:4px}
.ports div{background:var(--bg);border:1px solid var(--line);border-radius:14px;padding:10px 6px;text-align:center}
.ports b{display:block;font-size:13px}
.ports span{font-size:12px;color:var(--mute)}
.accs{display:flex;gap:14px;margin:4px 2px 0}
.accs button{width:38px;height:38px;border-radius:50%;padding:0;border:3px solid var(--card);box-shadow:0 0 0 1px var(--line)}
.accs button.on{box-shadow:0 0 0 2px var(--ink)}
#busy{position:fixed;left:50%;bottom:calc(94px + env(safe-area-inset-bottom));transform:translate(-50%,16px);opacity:0;pointer-events:none;background:var(--card);border:1px solid var(--line);border-radius:999px;padding:10px 18px 12px;font-size:13px;font-weight:600;box-shadow:0 12px 30px -12px rgba(15,23,42,.4);z-index:9;transition:opacity .2s,transform .2s;overflow:hidden;max-width:92%;white-space:nowrap;text-overflow:ellipsis}
#busy.on{opacity:1;transform:translate(-50%,0)}
#busy i{position:absolute;left:0;bottom:0;height:3px;width:40%;background:linear-gradient(90deg,var(--acc),var(--acc2));border-radius:3px;animation:busy 1.2s ease-in-out infinite}
@keyframes busy{0%{left:-40%}100%{left:100%}}
.rg{animation:ringin 1.1s cubic-bezier(.2,.7,.2,1) both}
@keyframes ringin{from{stroke-dasharray:0 100}}
.bar i{animation:barin .9s cubic-bezier(.2,.7,.2,1) both}
@keyframes barin{from{width:0}}
.pvb{position:sticky;top:56px;z-index:5;display:flex;align-items:center;gap:10px;padding:8px 12px 8px 16px;background:linear-gradient(90deg,var(--acc),var(--acc2));color:#fff;font-size:13px;box-shadow:0 8px 20px -12px var(--glow)}
.pvb[hidden]{display:none}
.pvb span{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.pvb .ico{width:18px;height:18px}
.pvb button{background:rgba(255,255,255,.22);color:#fff;padding:6px 12px;border-radius:10px;font-size:13px;box-shadow:none}
.page{position:fixed;inset:0;z-index:8;background:var(--bg);overflow:auto;-webkit-overflow-scrolling:touch;padding-bottom:calc(30px + env(safe-area-inset-bottom))}
.page.pin{animation:pgin .32s cubic-bezier(.2,.8,.2,1)}
@keyframes pgin{from{transform:translateX(100%)}to{transform:none}}
.pghd{position:sticky;top:0;z-index:2;display:flex;align-items:center;gap:6px;padding:8px 10px;background:var(--glass);-webkit-backdrop-filter:saturate(180%) blur(18px);backdrop-filter:saturate(180%) blur(18px);border-bottom:1px solid var(--line)}
.pghd b{font-size:16px}
.pgb{background:none;color:var(--acc);padding:6px 8px;box-shadow:none}
.pgb .back{transform:rotate(180deg);color:var(--acc);opacity:1;margin:0 2px 0 -4px}
.pgc{max-width:720px;margin:0 auto;padding:12px 14px}
body.noscroll{overflow:hidden}
svg.scr{touch-action:pan-y;cursor:crosshair}
.hl{fill:transparent}.hl.on{fill:var(--acc);fill-opacity:.12}
.ml{display:flex;gap:10px;padding:10px 0;border-top:1px solid var(--line)}
h2+.ml{border-top:0}
.ml .t{flex:1;min-width:0}
.md{width:8px;height:8px;border-radius:50%;margin-top:7px;flex:none}
.ml.new .md{background:var(--acc)}
.mf{display:flex;justify-content:space-between;gap:8px;font-weight:500}
.ml.new .mf{font-weight:700}
.mf span:first-child{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.mf .muted{flex:none;font-weight:400}
.ms{color:var(--mute);font-size:13.5px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.td{display:flex;gap:12px;padding:12px 0;border-top:1px solid var(--line)}
h2+.td{border-top:0}
.td .t{flex:1;min-width:0}
.td .act:empty{display:none}
.todo{border-color:rgba(217,119,6,.3)}
.svcs{display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:10px}
.svc{border:1px solid var(--line);border-radius:16px;padding:12px;background:var(--bg)}
.svc .th{display:flex;justify-content:space-between;align-items:center;margin-bottom:8px}
.svc b{display:block;font-size:14.5px}
.svc .muted{font-size:12px}
.svc .sv{font-size:12.5px;margin-top:6px;font-weight:600;color:var(--ok)}
.svc.bad{border-color:rgba(225,29,72,.4)}
.svc.bad .sv{color:var(--bad)}
.tabind{position:absolute;top:0;left:0;width:0;height:0;border-radius:20px;background:var(--tint);transition:transform .38s cubic-bezier(.2,.8,.2,1),width .38s cubic-bezier(.2,.8,.2,1),height .38s cubic-bezier(.2,.8,.2,1);z-index:0;pointer-events:none}
.tabs button{z-index:1}
.tabs button.on{background:none}
#main.anim.sr>*{animation-name:inr}
#main.anim.sl>*{animation-name:inl}
@keyframes inr{from{opacity:0;transform:translateX(22px)}to{opacity:1;transform:none}}
@keyframes inl{from{opacity:0;transform:translateX(-22px)}to{opacity:1;transform:none}}
.qr{background:#fff;border-radius:22px;padding:16px;max-width:250px;margin:14px auto 10px;box-shadow:0 10px 30px -14px rgba(15,23,42,.35)}
.qr svg{width:100%;height:auto;display:block}
.onb{position:fixed;inset:0;z-index:11;background:radial-gradient(700px 360px at 100% 0,rgba(168,85,247,.16),transparent 60%),radial-gradient(600px 320px at 0 100%,rgba(99,102,241,.14),transparent 60%),var(--bg);display:flex;align-items:center;justify-content:center;padding:24px;animation:fade .25s ease}
.onc{max-width:380px;width:100%;text-align:center;animation:in .38s cubic-bezier(.2,.7,.2,1)}
.onsk{position:fixed;top:calc(12px + env(safe-area-inset-top));right:12px;background:none;color:var(--mute);box-shadow:none}
.eic.big{width:100px;height:100px;border-radius:32px}
.eic.big .ico{width:46px;height:46px}
.onc h2{font-size:26px;letter-spacing:-.025em;margin:20px 0 8px}
.onc p{font-size:15.5px;line-height:1.5;margin:0 0 24px}
.dots{display:flex;gap:6px;justify-content:center;margin-bottom:24px}
.dots i{width:7px;height:7px;border-radius:4px;background:rgba(127,127,127,.3);transition:width .25s}
.dots i.on{width:22px;background:var(--acc)}
.onc .wide{display:block;width:100%;padding:14px;font-size:16px;background:linear-gradient(135deg,var(--acc),var(--acc2));color:#fff;box-shadow:0 10px 22px -10px var(--glow)}
.lbl{color:var(--mute);font-size:12.5px;font-weight:600;margin:14px 2px 8px}
.ml[data-mid]{cursor:pointer}
.ml .mp{color:var(--mute);font-size:12.5px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;opacity:.8}
.ms .att{width:13px;height:13px;margin-right:4px;vertical-align:-2px}
.msubj{font-size:19px;line-height:1.3;margin:0 0 10px;word-break:break-word}
.mhd{font-size:13.5px;padding-bottom:12px;border-bottom:1px solid var(--line);margin-bottom:12px;word-break:break-word}
.mhd .k{color:var(--mute);display:inline-block;min-width:52px}
.mbody{white-space:pre-wrap;word-break:break-word;font-size:15px;line-height:1.55}
.mbody a{color:var(--acc)}
.ms .dsn{color:var(--bad);font-weight:600;margin-right:6px}
.qchips{margin:2px 0 8px}
.bscr .bsh{font-size:17px;margin-bottom:8px}
.bscr .bst{white-space:pre-wrap;font-size:14px;line-height:1.5;overflow-wrap:anywhere}
.bscr .bst code,.bscr .bst pre{font-size:12.5px;background:var(--bg);border-radius:8px;padding:1px 5px;white-space:pre-wrap}
.bscr textarea{margin-top:10px}
.bkb{display:flex;flex-direction:column;gap:8px;margin:4px 0 12px}
.bkr{display:flex;gap:8px}
.bkr button{flex:1;min-width:0;padding:11px 10px;font-size:14px;white-space:normal;line-height:1.25}
.qchips .chip{cursor:pointer;padding:8px 13px;font-size:14px;background:var(--bg);color:var(--ink);border:1px solid var(--line)}
.qchips .chip.on{background:var(--acc);border-color:var(--acc);color:#fff}
.qchips .chip .ico{width:14px;height:14px}
.qx{margin-bottom:6px}
.qwarn{display:flex;gap:8px;align-items:flex-start;color:var(--bad);font-size:13px;margin-top:8px}
.qwarn .ico{width:16px;height:16px;flex:none;margin-top:1px}
.row.tap{cursor:pointer}
.row.tap .chev{width:14px;height:14px;vertical-align:-2px;opacity:.5}
.nobox .status .ic{background:var(--tint);color:var(--acc)}
.nobox .status .ic .ico{width:20px;height:20px}
.lt{transform-origin:18px 100%;will-change:transform,opacity}
@media (max-width:899px){.tabs,.fab{transition:transform .35s cubic-bezier(.2,.8,.2,1)}body.tdn .tabs{transform:translateY(calc(100% + 30px))}body.tdn .fab{transform:translateY(84px)}}
.ml{-webkit-user-select:none;user-select:none;-webkit-touch-callout:none}
.ml.lp{background:var(--tint);border-radius:12px}
.mmh{padding:0 4px 12px;border-bottom:1px solid var(--line);margin-bottom:6px}
.mmh b{display:block;font-size:15px}
.mmh .muted{white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.mmenu{display:flex;flex-direction:column}
.sheet .mmenu button{width:100%;background:none;color:var(--ink);justify-content:flex-start;text-align:left;padding:13px 8px;border-radius:12px;font-weight:500;font-size:15px;box-shadow:none}
.mmenu button:active{background:var(--tint)}
.mmenu button .ico{color:var(--acc);margin-right:6px}
.mmenu button.dng,.mmenu button.dng .ico{color:var(--bad)}
.rg{transition:stroke-dasharray 1.3s cubic-bezier(.2,.8,.2,1) .1s}
.mcard{perspective:1200px;margin-bottom:12px;cursor:pointer;-webkit-tap-highlight-color:transparent}
.mci{position:relative;transition:transform .7s cubic-bezier(.3,.9,.3,1);transform-style:preserve-3d}
.mcard.fl .mci{transform:rotateY(180deg)}
.mcf,.mcb{-webkit-backface-visibility:hidden;backface-visibility:hidden;border-radius:26px}
.mcf{position:relative;overflow:hidden;color:#fff;padding:16px 18px 18px;min-height:212px;display:flex;flex-direction:column;justify-content:space-between;
  background:radial-gradient(circle at 88% -10%,rgba(255,255,255,.34),transparent 45%),radial-gradient(circle at -10% 115%,rgba(255,255,255,.16),transparent 40%),linear-gradient(135deg,var(--acc),var(--acc2) 60%,var(--acc3,#ec4899));box-shadow:0 18px 40px -18px var(--glow)}
.mcf::after{content:"";position:absolute;right:-50px;bottom:-70px;width:210px;height:210px;border-radius:50%;border:30px solid rgba(255,255,255,.08);pointer-events:none}
.mcb{position:absolute;inset:0;transform:rotateY(180deg);background:var(--card);border:1px solid var(--line);box-shadow:var(--sh);display:flex;flex-direction:column;align-items:center;justify-content:center;padding:12px;text-align:center}
.mctop{display:flex;align-items:center;gap:8px;font-size:12.5px;font-weight:600;opacity:.95;position:relative;z-index:1}
.mclogo{width:26px;height:26px;border-radius:8px;background:rgba(255,255,255,.22);display:inline-flex;align-items:center;justify-content:center}
.mclogo .ico{width:15px;height:15px}
.mcflip{margin-left:auto;display:inline-flex;align-items:center;gap:5px;background:rgba(255,255,255,.2);padding:4px 10px;border-radius:99px}
.mcflip .ico{width:13px;height:13px}
.mcrow{display:flex;align-items:center;gap:16px;margin-top:12px;position:relative;z-index:1}
.mcrow svg{width:108px;height:108px;flex:none;margin:0}
.mct{min-width:0}
.mct .h{font-size:20px;font-weight:800;letter-spacing:-.02em;line-height:1.2}
.mct .a{font-size:14px;font-weight:600;opacity:.92;word-break:break-all;margin-top:4px}
.mcq{display:inline-flex;align-items:center;gap:6px;margin-top:10px;font-size:12px;font-weight:600;background:rgba(255,255,255,.2);padding:4px 10px;border-radius:99px}
.mcq i{width:8px;height:8px;border-radius:50%}
.mcqr svg{width:116px;height:116px;background:#fff;padding:6px;border-radius:12px;display:block;margin:0 auto}
.mcba{font-weight:700;margin-top:8px;word-break:break-all;font-size:14px}
.mcbb{display:flex;gap:8px;margin-top:10px}
.mcbb button{padding:8px 12px;font-size:13px}
.dense .ml{padding:7px 0;gap:10px}
.dense .ml .mp{display:none}
.dense .ml .av{width:32px;height:32px;font-size:12px}
.dense .ml .md{width:10px;height:10px}
.dense .mgrp{padding:10px 0 2px}
.dense .li{padding-top:8px;padding-bottom:8px}
.accs{flex-wrap:wrap}
.seg button .ico{width:15px;height:15px;margin:0 5px -2px -2px}
.sprog .sph{display:flex;gap:14px;align-items:center}
.sprog .spn{width:56px;height:56px;border-radius:18px;flex:none;display:flex;align-items:baseline;justify-content:center;padding-top:13px;font-size:22px;font-weight:800;color:#fff;background:linear-gradient(135deg,var(--acc),var(--acc2))}
.sprog .spn span{font-size:13px;opacity:.8;font-weight:700}
.sprog .sph b{font-size:16px}
.spbar{height:8px;border-radius:99px;background:var(--line);margin:14px 0 6px;overflow:hidden}
.spbar i{display:block;height:100%;border-radius:99px;background:linear-gradient(90deg,var(--acc),var(--acc2));transition:width 1.1s cubic-bezier(.2,.8,.2,1)}
.spi{display:flex;align-items:center;gap:12px;padding:9px 0;border-top:1px solid var(--line)}
.spi:first-of-type{border-top:0}
.spi .t{flex:1;min-width:0;font-size:14px}
.spi .spc{width:30px;height:30px;border-radius:10px;display:inline-flex;align-items:center;justify-content:center;background:var(--tint);color:var(--acc);flex:none}
.spi .spc .ico{width:16px;height:16px}
.spi.ok .spc{background:#22c55e;color:#fff}
.spi.ok .t{color:var(--mute)}
.spi button{padding:7px 12px;font-size:13px}
.avw{position:relative;flex:none;align-self:flex-start}
.ml .av{width:40px;height:40px;border-radius:50%;font-size:14.5px}
.ml .md{position:absolute;top:-1px;right:-1px;width:12px;height:12px;margin:0;border:2.5px solid var(--card);display:none}
.ml.new .md{display:block}
.av.avd{background:linear-gradient(135deg,#f43f5e,#f97316);font-size:18px}
.mgrp{font-size:11.5px;font-weight:700;color:var(--mute);text-transform:uppercase;letter-spacing:.07em;padding:16px 0 4px}
.mgrp+.ml{border-top:0}
h2+.mgrp{padding-top:4px}
.ml{animation:fin .32s cubic-bezier(.2,.8,.2,1) both;transition:height .3s,opacity .25s,transform .3s,padding .3s}
.ml.out{opacity:0;transform:translateX(40%);height:0!important;padding-top:0;padding-bottom:0;overflow:hidden;border-color:transparent}
@keyframes fin{from{opacity:0;transform:translateY(8px)}}
@keyframes pp{from{opacity:0;transform:scale(.4)}}
.mwho{display:flex;gap:12px;align-items:center;margin-bottom:8px}
.mwho .av{width:44px;height:44px;border-radius:50%}
.mwho b{display:block;font-size:15px;word-break:break-word}
.seg button .ico{width:15px;height:15px;margin:0 5px -2px -2px}
.seg button.mut:not(.on){color:var(--mute)}
.toast{display:flex;align-items:center;gap:8px;transition:opacity .25s,transform .25s}
.toast.out{opacity:0;transform:translate(-50%,8px)}
.toast .tic2{display:inline-flex;width:20px;height:20px;border-radius:50%;background:#22c55e;color:#fff;align-items:center;justify-content:center;flex:none;animation:pp .35s .05s cubic-bezier(.2,1.6,.4,1) both}
.toast.bad .tic2{background:#f43f5e}
.toast .tic2 .ico{width:13px;height:13px;stroke-width:3}
.badge.bump{animation:pp .35s cubic-bezier(.2,1.6,.4,1)}
.empty{position:relative}
.empty .eic{box-shadow:0 0 0 10px var(--tint),0 0 0 22px var(--tint),0 14px 26px -12px rgba(99,102,241,.5);margin-top:16px;margin-bottom:28px;animation:float 5s ease-in-out infinite}
@keyframes float{50%{transform:translateY(-4px)}}
.card .empty{padding:8px 4px 6px}
.rghero .rgic{width:64px;height:64px;border-radius:22px;margin:0 auto 12px;display:flex;align-items:center;justify-content:center;background:rgba(255,255,255,.2);box-shadow:inset 0 0 0 1px rgba(255,255,255,.35)}
.rghero .rgic .ico{width:32px;height:32px}
.rghero .a{font-size:22px}
.rsteps{display:flex;align-items:center;gap:6px;margin-bottom:12px}
.rsteps span{width:26px;height:26px;border-radius:50%;display:inline-flex;align-items:center;justify-content:center;font-size:12.5px;font-weight:700;background:var(--line);color:var(--mute);transition:background .3s,color .3s}
.rsteps span.on{background:var(--acc);color:#fff}
.rsteps i{flex:1;height:2px;background:var(--line);border-radius:2px}
.rgin{display:flex;align-items:center;border:1px solid var(--line);border-radius:14px;background:var(--bg);padding:0 12px;transition:border-color .2s,box-shadow .2s}
.rgin:focus-within{border-color:var(--acc);box-shadow:0 0 0 4px var(--tint)}
.rgin input{border:0!important;background:transparent!important;box-shadow:none!important;padding:12px 0;flex:1;min-width:0;font-size:16px;outline:0}
.rgin .rdom{color:var(--mute);font-size:15px;white-space:nowrap;padding-left:2px}
.rst{min-height:20px;font-size:13px;margin:8px 2px 0;display:flex;align-items:center;gap:6px}
.rst .ico{width:15px;height:15px}
.rst.ok{color:#16a34a}.rst.bad{color:var(--bad)}.rst.wait{color:var(--mute)}
.chips{display:flex;flex-wrap:wrap;gap:6px;align-items:center;margin-top:8px;font-size:12.5px}
.chip{padding:6px 12px;border-radius:999px;background:var(--tint);color:var(--acc);font-weight:600;font-size:13px;border:0}
.rgpv{margin-top:14px;font-size:12.5px}
.rgfrom{display:flex;gap:10px;align-items:center;margin-top:6px;padding:10px 12px;border-radius:14px;background:var(--bg);border:1px dashed var(--line)}
.rgfrom .av{border-radius:50%}
.rgfrom b{display:block;font-size:14.5px;word-break:break-word}
.rgnote{display:flex;gap:8px;align-items:flex-start;color:var(--mute);font-size:13px;margin-top:10px}
.rgnote .ico{width:16px;height:16px;flex:none;margin-top:1px;color:var(--acc)}
button.big{width:100%;justify-content:center;padding:14px;font-size:16px}
button.big:disabled{opacity:.45}
.rgok{text-align:center;position:relative;overflow:hidden}
.rgok .eic.big{background:radial-gradient(circle at 25% 15%,rgba(255,255,255,.35),transparent 50%),linear-gradient(135deg,#22c55e,#14b8a6);margin:14px auto 14px;animation:pp .5s cubic-bezier(.2,1.6,.4,1) both}
.rgok h2{justify-content:center;font-size:22px}
.rgok .big{font-size:18px;font-weight:700;margin-bottom:12px;word-break:break-all}
.rgok .cp{text-align:left}
.cf{position:absolute;inset:0;pointer-events:none}
.cf i{position:absolute;top:-12px;width:7px;height:12px;border-radius:2px;opacity:0;animation:cf 1.6s ease-in both}
@keyframes cf{0%{opacity:1;transform:translateY(0) rotate(0)}100%{opacity:0;transform:translateY(340px) rotate(540deg)}}
.seg button .cnt{font-size:11.5px;opacity:.7;margin-left:3px}
.mact{margin-top:16px;padding-top:12px;border-top:1px solid var(--line)}
.dsnr{font-size:13.5px;margin-top:10px;word-break:break-word}.dsnr .k{color:var(--mute);margin-right:6px}
.dsnl{font-size:12px;color:var(--mute);margin-top:6px;word-break:break-word;font-family:ui-monospace,Menlo,Consolas,monospace}
.li>button.sec{padding:8px 10px;flex:none}
.li>button .ico{margin:0}
#myspace .li>button.sec .ico{margin:0 4px 0 -2px}
/* Заставка при запуске */
#splash{position:fixed;inset:0;z-index:12;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:14px;background:radial-gradient(700px 360px at 100% 0,rgba(168,85,247,.16),transparent 60%),radial-gradient(600px 320px at 0 100%,rgba(99,102,241,.14),transparent 60%),var(--bg);transition:opacity .35s ease,visibility .35s}
#splash img{width:96px;height:96px;border-radius:26px;box-shadow:0 18px 40px -16px var(--glow);animation:breath 1.8s ease-in-out infinite}
#splash b{font-size:22px;font-weight:800;letter-spacing:-.02em}
#splash i{width:120px;height:3px;border-radius:3px;background:rgba(127,127,127,.18);position:relative;overflow:hidden}
#splash i:after{content:"";position:absolute;top:0;bottom:0;left:-40%;width:40%;border-radius:3px;background:linear-gradient(90deg,var(--acc),var(--acc2));animation:busy 1.2s ease-in-out infinite}
#splash.out{opacity:0;visibility:hidden}
@keyframes breath{50%{transform:scale(1.05)}}
/* Кнопка «+» и быстрые действия */
.fab{position:fixed;right:18px;bottom:calc(98px + env(safe-area-inset-bottom));z-index:7;width:56px;height:56px;border-radius:19px;padding:0;display:flex;align-items:center;justify-content:center;background:linear-gradient(135deg,var(--acc),var(--acc2));box-shadow:0 14px 28px -10px var(--glow)}
.fab .ico{width:26px;height:26px;margin:0;stroke-width:2.4}
.fab[hidden]{display:none}
.qa{display:block;margin-top:4px}
.qa button{display:flex;align-items:center;gap:12px;width:100%;text-align:left;background:none;color:var(--ink);padding:11px 4px;border-radius:14px;box-shadow:none;font-weight:600}
.qa button+button{border-top:1px solid var(--line);border-radius:0}
.qa button small{display:block;color:var(--mute);font-weight:400;font-size:12.5px}
.qa .tic{width:40px;height:40px;border-radius:13px}
.qa .tic .ico{width:19px;height:19px}
.addr{display:flex;align-items:center;gap:6px}
.addr input{flex:1;min-width:0}
.addr select{width:auto;max-width:55%}
.fsel{display:flex;align-items:center;justify-content:space-between;gap:8px;width:100%;min-width:0;background:var(--card);color:var(--ink);border:1px solid var(--line);border-radius:14px;padding:11px 12px;font:inherit;font-weight:600;box-shadow:none;text-align:left}
.fsel span{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.fsel .dn{width:16px;height:16px;flex:none;transform:rotate(90deg);opacity:.55}
.fsel.one{background:none;border-color:transparent;padding-left:0;opacity:1;cursor:default}
.addr .fsel{width:auto;max-width:60%;flex:none}
.fopts{display:flex;flex-direction:column;gap:4px;margin-top:4px}
.sheet .fopts button{display:flex;align-items:center;width:100%;justify-content:space-between;background:none;color:var(--ink);box-shadow:none;border:1px solid var(--line);border-radius:14px;padding:13px 14px;font-weight:600;text-align:left}
.sheet .fopts button.on{border-color:var(--acc);background:var(--tint);color:var(--acc)}
.fopts button .ico{width:18px;height:18px}
.addr span{color:var(--mute);font-weight:700}
.tg.lnk{cursor:pointer}
/* Обновления и ход задания */
.up{display:flex;gap:12px;padding:10px 0;border-top:1px solid var(--line)}
h2+.up{border-top:0}
.up .t{flex:1;min-width:0}
.up .t>b{display:block}
.jp{margin-top:12px;padding:12px 14px;border-radius:16px;background:var(--bg);border:1px solid var(--line)}
.jp .bar{margin-top:8px;position:relative}
.jp .bar.ind i{position:absolute;top:0;bottom:0;width:40%!important;animation:busy 1.2s ease-in-out infinite}
.jp.ok{border-color:rgba(22,163,74,.35)}.jp.fail{border-color:rgba(225,29,72,.4)}
.jp .jt{display:flex;justify-content:space-between;gap:8px;font-weight:600}
.jp.ok .jt .ico{color:var(--ok)}.jp.fail .jt .ico{color:var(--bad)}
#updcard h2:only-child{display:none}
.li.sel{background:linear-gradient(var(--tint),var(--tint)),var(--card)}
/* Планшет и компьютер: меню слева, ящик открывается панелью справа */
@media (min-width:900px){
  body{padding-left:112px;padding-bottom:28px}
  header{padding-left:22px}
  .tabs{left:14px;right:auto;top:76px;bottom:auto;width:86px;max-width:none;margin:0;flex-direction:column;gap:4px;padding:8px 6px}
  .tabs button{flex:none;padding:10px 2px 8px}
  .lt,main{max-width:1080px;margin-left:auto;margin-right:auto}
  #main[data-v=dash]{column-count:2;column-gap:12px}
  #main[data-v=dash]>*{break-inside:avoid}
  .page{left:auto;width:min(540px,46vw);border-left:1px solid var(--line);box-shadow:-24px 0 48px -32px rgba(15,23,42,.45);padding-bottom:30px}
  body.noscroll{overflow:auto}
  body.split .lt,body.split main{max-width:none;margin-left:0;margin-right:min(540px,46vw)}
  .modal{align-items:center}
  .sheet{border-radius:26px;max-width:560px;padding:20px 22px 22px;animation:dlg .25s cubic-bezier(.2,.8,.2,1)}
  .sheet:before{display:none}
  .fab{right:28px;bottom:28px}
  body.split .fab{right:calc(min(540px,46vw) + 24px)}
  .toast{bottom:32px}
  #busy{bottom:96px}
}
@keyframes dlg{from{opacity:0;transform:scale(.96)}to{opacity:1;transform:none}}
@media (prefers-reduced-motion:reduce){*,*:before{animation:none!important;transition:none!important}}
</style>
</head>
<body>
<header id="hd"><img class="logo" alt="" src="data:image/webp;base64,UklGRrwMAABXRUJQVlA4WAoAAAAQAAAAXwAAXwAAQUxQSLMCAAABh+SgjSRHOtfMfeZPOFKIiDx8hEmpRdLIn/NE0AwhCHsZrT/BbnOZbU43VwbRKw2sdz4Titq2gdTu5o+5fQ1ARP8nIAI6PdLgT7vGZaoI0JFtW7XdzLXP/0/MTJGMoX/ocgvcADfSpdAcMTMzw2dG6d27l/j9qrdFWURMAHet1hs4emByP90EvSwrQ5mhtEACFJ0hwpYzJCe3+trOxgYQSrPL0ZkzTz925OD+yWAc+2tbm+u/fTMPrd+VMJPPvfD8gHHf/u/zj7sgR1My9ezlAb1DaEyMUw3+e/MT2kji1NR5+j7EuDtp/HhlQaNw4RS9migx3ZZeYtQjx3BQZzfhgyNMKoNSE7W7MGtYFGuzjW9j/t+UKdfa+RcDbtPzYQp2zM40A/33mJLNDx0OfbQaWVQsvaeM1S8jKbqPL9Zb9+p8Kyvb3BviJVG4XrnKM8660lO0U4q6Qsd14jiqSxw9fnafK/PBS2dJCk9O7KP4vQeqO+TqVJ+quwe6OmV1dnWoOnXVmfu9VHWarC5cnbM8qldfnqq7B+p+T1EdWZ1UnV0d9em+z+WVr/Iegas6tfJcHfd/9/1WdfWrvPp131e/XF23Vd3qsLqr00Rlwez/m3Jd1s708jqVsbrUzznrSs8P4ayiqtAZobWLuCpzcYU2PHQgVZNy/7Euev9/lKo4Om0cV2NfqiLlXm2HIf5q4Yocg7+CW7s/JlQRg786bnVsTA9wNfZgZi18C4j9UjEWBxF3e22orCTDHaNurBJZRYqVFUb/b56gt8bOvRsL/zG6WfrkL6L1DoHGw9i0xv9fzeLRyMYX7/y8vY9xH/7+3kfI7KbBn7749BOHDu4fCHQbC93GaCSN5GtbO8t/XHlvSCS7nC0ADhwcSOJ2EQLZlsCAcAPjCWgYwnYYDTc31hPUkrsGAFZQOCDiCQAAcCgAnQEqYABgAD49GotDoiGhFVoFqCADxLYATplhIL/gPkz+Tasf4z+xcBkc6pV9mvmAfqH+rnrXewfzAfsB64for/1/qE/zzzwPYT9AD9QPTR9jT9wf2o9pL//3r/9i7hP1H93/MDzANYN+z80f8p4l/ArUC/GP5T/iOBhAB+WfzT/UcYvcf/8DkCaAn5o88r6l89H5Z/if/X7hP8o/qH+9/uv+I7lX68+zX+tAyewZ206hbdX+2AIa9wwM+mNJCZzQeJm9OPIkNJdgrKtOO+lnXNYN7EbM0EUOpGvNzhHHQPhUL6uUN9CgJAPxd7jZnH38h9OnO32HTiC2L5GaM0eodk20iGa7n8R9Fp4F3D3vetILDau21bMNjurZbq89FDYzrMDUlroVmuiJwH2s8CgGNJGXYO7i9NnfPxPRdVvIiGSQ42tLSW6KqgAA/ujKDyt/sEPgbhzqmJ9wNhYcmX46imNLeLLJwpCIrhvOhwLqRD28p2KzW9/0p/pHN3T928rsk+pcdDgeCMW3H6IiPafjTbK5P3OryXhNJx3mHT/aENH28PecAEfgLFP8pikYNbGCpm79cg13WiqUCCvFgpa39zK2sH/A2jb2LNydH6p2Lk64Q8sRTKuft/mvOD3RQOJ4gU1a4rZ6AN9YfB/Pcsvp84iafsoGJpUrHDuuXfoyUZ2W33Uv+lUpIJ0uUCAw0a6TICfPHm3ezbYGwPcOHd9t/kcDu8/hR8uuH6TQgHx4F5HoJCBk/8axWieNUNZyhZMxt+1p364lv8/rEqzWQNq3MmBin+i7mXOduGv0Agnp2A1ZlnAfdo0ftrLiHB9+i8tXPFKP/mP8kwP6vCZbwR3JDZa5//Td3ZzuyJ07kJNHb7gGTlSZqsvOQiTdR/IYAjKhCQ3zhe0R89ECnDZo1DkWZD9S4pQWd5Yn+YxvP/iEW+4a5lAJ26E4bxLAbRSK4PtLVOGMgbXCfqH3I+6sNxoR4cF0/9SwHXloGl3RGDaLTdyJnY7hmHOaxf9P58VmWXqLGUV9QZzDQi2zhT1Njf7A9Ofk98ap65yc/YHOY4YyX13gcmNL9uRDMrBlk0BP3EP+vIfAwxm5bHBeetKca1QIIkhHuGY3StfJC/AlgHAjQIF+6UT8oSrpckDKZWRTW8aym9Y4XSpaHu0GO/rS+dCzQhz7cPRuozJhYFk5nfLngG6wBQYqKlj0l2nbG8G8Ok6oQL58dGqdh1UzzqeU9SD5RDf6N/rimnLg4tYoInl2mnO1d78mPnWpcCLdgCS//6XaSuV7vWNG3HPJoQloQ/zGv6SVEkJEEnKqenzHMQfTxt+zY3iZf7rESgzDmmFqIzkV7U/+MTXktaA0jsU1k8wBDf1Mj3cq/z/zGpBvx2CjP4TtxN91OyGb6Wz+2h2QCYlKy8xyYB+yaMxZF46MepdGQeay8yi5yWRHNTM5Gn1EZZvf8HPp51pzU6tcfUYBh6a4BmAb/zOOsZmZWV5SOpQjcWBplp7yzP5mHkiHSdYlPHYyvtmZz61dtSmQ/DvO+Z3uRhOB6jlFludlVy3pTxEyrAwy/Bwu+6wiK2G/BMaKaSCvLPiSeZ/NKSgzei0CjlVyoXZGrdonDQlOBOg+rXuYdRmfbeHTKD4dG7Oi/JPkdO5/c+zs5lmrKBY1MihAHd9rqwzbGewF5obbtCcFIj+Vz07TqE7pyeqvPGA0n9F6VyNAlbJaVEBG4fJKj35sibx7UWkwH0VSoqNbLiGK6oudrFIkUk0pHR6BDT8rlb5ABDgMjGWu1T4QcyQiAoZcH69fPIJElgosZ9vItZmKlNYufStidqWaAd08a97H+y+QxZY9QiLmtGTqZ2F3EXkxlK+Hf3Y0klq3lNTYQvk7z2a982MNMXicfcDmDEhNrxUY+s9jAofeytOcfTlnPHmOCuBG91Add0E8OVky/dlszpDCRtcuGGCkeHqPt3EgZM3gd3vnJpQXC3snAlW39F7c26y8WMkY3zZT5Vc1/Vg3W7eHZjZ6dcmFr6m0pM14CUy+SxAS9Fb/nbvlGtKndeJjqjp/SY6Vy/UOoke2eInexyDyptnV4wqYCQQWuSB+6F9AHeuGPJImrUWBUk8Egyf5hZhPDfJGbRhv1gmXG71chDw1LOtwqLpkjbJ7yWaLnynrktZ5sX4xdyhSC8+HUuS8NV/yPxD3lKvzTNT/jEkAfhrqMJ6beK+ovO8l/KXkx5l01teoxoIPoZvzKN+8n+LReNBQv1E3PBcB5UkAHzzzHH9AfIo1tJvz3T/9KRRTyKs/3R4kJdYwUMceQTNh9XG/H+9eoJhq+DSOk3/1Cf/rxfEI8rmwGPjEnaDH378gO/A8QM/yMYDoQLY42afKt9UpY/dh/IF91WpsKD/BsZ3ROFBEgq05uxZ8qTkA462sobEh5lL/wHdrd/hSwo5Pq+vwLPXflgCnCbI+G5m9i3iT0w5/cnv7hq7lHCKHpdQ8rk/Ml3f/b+ufzsxCl2cvjz+wBBaDY6/WIfCCOG7/rhyZJPBh5tGFg29Iu3rDjgRVCynTyzyud1+Jde3HaQz01TThCestq2y0XrA7frcP/RYCcyrxMezoffsOdqQpPRswWnNGnC2cbtnoX/pJvr+9AdXS0WijNbouE9DCaCkS+tYRSzNv4aCUesP4sOHkfQ7HH3zQ0dVVQWZDcYMHlWd+ou7s0Y9Se0I7Bh/cOpo6OnD8Lj2PhJX+7j4DiQZMdn8fg/4BngvccYgdRI8/xH0exIRKL/OzB8zdXAsj2upfZWRC5vu7Xery8qmD4gVuZOeAeJnxCNayxPBkzSF6pUIZuv0c+b4l4P6Zb6ply9ZCQ2br9F9m+Mxz4bwc/0cQ3vMCS039olmxadu+/7l6kkm5vZ4tKAalPZczJG1Bwv1P8GH0KI/Yc+0UeM4IwVKE4u4WTCOYlxqz+KfGW9BG/vV7eoH0h+RcEIBnuRonxTUF51OEjpujjOSM1ywF/WzjOClf+iUPNhVwqv0pMeNllVqFra+wTp94saeYiZlgsRxPTzBXX+mO903XZCqs9y8Kqvtkj2sLtwtuKOVr9ZC4HZpPPwn1+iVspLNtAazeIv7XKSVBQ/asIwdW3xW7DeYFxKjHGJFFTiaeoZs7x4sUIZxvBdifD0pJao4RF9sdyMIhRngrMz1yX6+MVm8bGQPY/R7qvMHgY7hw9mgR0jzVAo807jN10VlZpPaIu7/+deqOygTnPAo3OGaNSFzMgoELYVIZ9lufv0ThhyoJOmCRz653jYOEKs9Qy6z5giitFMn0fwQtamOkm0yX9A6ox9tsydd1Q/eymScMeMhVELi399/qD+d7vj9aswz8I/7syGzwWWpCMowyVZcqHM87UfHtDBhVa/MAAA=="><div class="bt"><h1 id="ttl">JS Mail</h1><div class="sub" id="sub">Загрузка…</div></div><span class="ht" id="ht"></span></header>
<div id="splash"><img alt="" id="splogo"><b>JS Mail</b><i></i></div>
<script>document.getElementById("splogo").src = document.querySelector("#hd .logo").src;</script>
<div class="pvb" id="pvb" hidden></div>
<div class="lt" id="lt"></div>
<main id="main"><div class="card"><div class="sk" style="width:40%"></div><div class="sk"></div><div class="sk" style="width:70%"></div></div><div class="center" style="padding:10px">Загрузка…</div></main>
<nav class="tabs" id="tabs" hidden></nav>
<script>
// Свой код — в своей области: скрипт MAX объявляет глобальные e, d, f
(() => {
"use strict";
const W = window.WebApp || null;
const $ = (s) => document.querySelector(s);
const e = (s) => String(s == null ? "" : s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
// Ошибка скрипта — на экран, а не вечная «Загрузка…»
window.addEventListener("error", (ev) => { unsplash(); const m = $("#main"); if (m && /Загрузка/.test(m.textContent)) m.innerHTML = '<div class="card center">Ошибка в панели: ' + e(ev.message) + '<div class="btns" style="justify-content:center"><button onclick="location.reload()">Повторить</button></div></div>'; });
function unsplash() { const s = $("#splash"); if (!s) return; s.classList.add("out"); setTimeout(() => s.remove(), 400); }
const wide = () => !!(window.matchMedia && window.matchMedia("(min-width: 900px)").matches);
// Внутри MAX хранилище браузера может быть запрещено — тогда просто не запоминаем
const store = (kind) => { try { const s = window[kind]; s.getItem("x"); return s; } catch (x) { return null; } };
const SS = store("sessionStorage"), LS = store("localStorage");
const sget = (st, k) => { try { return (st && st.getItem(k)) || ""; } catch (x) { return ""; } };
const sset = (st, k, v) => { try { if (st) { if (v) st.setItem(k, v); else st.removeItem(k); } } catch (x) { /* запрещено */ } };
const API = "/js-mail-app/api";
let SID = sget(SS, "jsm_sid"), ME = null, TAB = "", PLAT = "";
const hp = new URLSearchParams(location.hash.slice(1));
let TOKEN = hp.get("t") || "";
// В обычном браузере — сохранённый вход с сайта (30 дней)
const INMAX = () => !!(W && W.initData);
if (!SID && !TOKEN && !INMAX()) SID = sget(LS, "jsm_wsid");
if (location.hash) try { history.replaceState(null, "", location.pathname); } catch (x) { /* внутри MAX */ }

// Просмотр «как пользователь»: администратор видит экраны пользователя, но ничего не меняет
let PREVIEW = null;
const PV_RO = ["myquotareq", "mypass", "myapp", "myfwd", "myvac", "mywatch", "mysig", "profile", "mymail", "mymails", "mymailact", "myclean", "myappdel", "mynotme", "myask", "mychat", "mywprefs", "myqr", "regdo", "reglink", "reglinkchk", "mysend", "myatt", "myfolder", "mylogoutall", "mywelcome"];
const myBox = () => (PREVIEW ? PREVIEW.a : ME.box);
async function call(action, args) {
  if (PREVIEW && PV_RO.includes(action)) throw new Error(["mymail", "mymails", "mymailact"].includes(action) ? "Это просмотр: письма пользователя не открываются — это его переписка" : "Это просмотр — здесь кнопки только показывают, как всё устроено у пользователя");
  const bs = busyOn(action, args || {});
  try { return await call0(action, args); } finally { busyOff(bs); }
}
async function call0(action, args) {
  const q = { action, args: args || {} };
  if (SID) q.sid = SID; else if (W && W.initData) q.initData = W.initData; else if (TOKEN) { q.token = TOKEN; TOKEN = ""; }
  let r, o;
  const ac = typeof AbortController === "function" ? new AbortController() : null;
  const tm = setTimeout(() => { if (ac) ac.abort(); }, 70000);
  try { r = await fetch(API, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(q), signal: ac ? ac.signal : undefined }); o = await r.json(); }
  catch (x) { throw new Error(x && x.name === "AbortError" ? "Сервер не ответил за минуту. На сервере: sudo js-mail web status" : "Нет связи с сервером"); }
  finally { clearTimeout(tm); }
  if (r.status === 401) {
    if (SID && SID.startsWith("w.")) sset(LS, "jsm_wsid", "");
    if (SID) { SID = ""; sset(SS, "jsm_sid", ""); if (W && W.initData) return call(action, args); }
    throw new Error("auth");
  }
  if (o.sid) { SID = o.sid; sset(SS, "jsm_sid", SID); if (SID.startsWith("w.")) sset(LS, "jsm_wsid", SID); }
  if (o.error) throw new Error(o.error);
  return o;
}
// Возможности MAX (вне MAX — тихо ничего не делают)
const hap = (kind, v) => { try { const H = W && W.HapticFeedback; if (!H) return; const r = kind === "n" ? H.notificationOccurred(v) : kind === "s" ? H.selectionChanged() : H.impactOccurred(v || "light"); if (r && r.catch) r.catch(() => {}); } catch (x) { /* нет вибро */ } };
const BACK = [];
let FIRST = "";
function syncBack() {
  try { if (!W || !W.BackButton) return; if (BACK.length || (TAB && TAB !== FIRST)) W.BackButton.show(); else W.BackButton.hide(); } catch (x) { /* старый MAX */ }
}
let LASTY = 0;
window.addEventListener("scroll", () => {
  const y = window.scrollY, h = $("#hd"), lt = $("#lt");
  if (h) h.classList.toggle("sc", y > 44);
  if (lt) { const k = Math.min(Math.max(y, 0), 64) / 64; lt.style.transform = "scale(" + (1 - k * 0.2).toFixed(3) + ")"; lt.style.opacity = (1 - k * 0.9).toFixed(2); }
  if (y > LASTY + 8 && y > 140) document.body.classList.add("tdn");
  else if (y < LASTY - 8 || y < 60) document.body.classList.remove("tdn");
  if (Math.abs(y - LASTY) > 8) LASTY = y;
}, { passive: true });
function onBack() { if (BACK.length) BACK[BACK.length - 1](); else if (TAB !== FIRST) go(FIRST); }
try { if (W && W.BackButton) W.BackButton.onClick(onBack); } catch (x) { /* старый MAX */ }
document.addEventListener("keydown", (ev) => { if (ev.key === "Escape" && BACK.length) BACK[BACK.length - 1](); });
// Нажатие любой кнопки — лёгкий отклик; внешние ссылки — во внешнем браузере
document.addEventListener("click", (ev) => {
  const b = ev.target.closest("button"); if (b && !b.disabled) hap("i", "light");
  const a = ev.target.closest('a[target="_blank"]');
  if (a && W && W.openLink) { ev.preventDefault(); try { W.openLink(a.href); } catch (x) { location.href = a.href; } }
}, true);
function toast(t, bad) {
  hap("n", bad ? "error" : "success");
  document.querySelectorAll(".toast").forEach((x) => x.remove());
  const d = document.createElement("div"); d.className = "toast" + (bad ? " bad" : "");
  d.innerHTML = '<span class="tic2">' + ic(bad ? "x" : "check") + "</span><span></span>"; d.lastChild.textContent = t;
  document.body.appendChild(d); setTimeout(() => { d.classList.add("out"); setTimeout(() => d.remove(), 250); }, 2600);
}
const fail = (x) => toast(x && x.message ? x.message : String(x), true);
function sheet(html) {
  const m = document.createElement("div"); m.className = "modal";
  m.innerHTML = '<div class="sheet">' + html + '<div class="btns"><button class="sec" data-close>Закрыть</button></div></div>';
  const close = () => { m.remove(); const i = BACK.indexOf(close); if (i >= 0) BACK.splice(i, 1); syncBack(); };
  m.close = close;
  m.addEventListener("click", (ev) => { if (ev.target === m || ev.target.hasAttribute("data-close")) close(); });
  document.body.appendChild(m); BACK.push(close); syncBack(); return m;
}
async function copyText(t, ok) {
  try { await navigator.clipboard.writeText(t); toast(ok || "Скопировано"); } catch (x) { toast("Выделите и скопируйте вручную", true); }
}
function share(text, link) {
  try { if (W && W.shareMaxContent) { W.shareMaxContent({ text: text, link: link }); return; } } catch (x) { /* ниже — запасные пути */ }
  try { if (W && W.shareContent) { W.shareContent({ text: text, link: link }); return; } } catch (x) { /* ниже */ }
  if (navigator.share) { navigator.share(link ? { text: text, url: link } : { text: text }).catch(() => {}); return; }
  copyText(link || text, link ? "Ссылка скопирована" : "Скопировано");
}
function secretSheet(title, login, pass, note) {
  const m = sheet("<h3>" + e(title) + "</h3>" + (login ? '<div class="muted">Логин</div><div class="secret">' + e(login) + "</div>" : "") +
    '<div class="muted">Пароль</div><div class="secret" id="sp">' + e(pass) + '</div><div class="btns"><button id="cp">Скопировать пароль</button></div>' +
    '<p class="muted">' + e(note || "Он показывается один раз. Сохраните его в надёжном месте.") + "</p>");
  m.querySelector("#cp").onclick = () => copyText(pass);
}
function openLink(u) { try { if (W && W.openLink) { W.openLink(u); return; } } catch (x) { /* вне MAX */ } location.href = u; }
const fmtB = (b) => { b = Number(b) || 0; const u = ["Б", "КБ", "МБ", "ГБ", "ТБ"]; let i = 0; while (b >= 1024 && i < 4) { b /= 1024; i++; } return (i ? b.toFixed(b < 10 ? 1 : 0) : b) + " " + u[i]; };
const pct = (u, q) => (q > 0 ? Math.min(100, Math.round((u * 100) / q)) : 0);
const barCls = (p) => (p >= 95 ? "bad" : p >= 80 ? "warn" : "");
// Новости
function newsItem(n, full) {
  return '<div class="nwi"><b>' + e(n.t) + '</b><div class="muted">' + fmtD(n.ts) + "</div><div class=\"nwb" + (full ? "" : " clamp") + '">' + e(n.b) + "</div></div>";
}
async function newsPage() {
  const m = page('<div class="card"><h2>' + ic("news") + ' Новости</h2><div id="nwl"><div class="sk" style="height:80px"></div></div></div>', "Новости");
  try {
    const r = await call("news"), l = r.news || [];
    if (l.length) sset(LS, "jm_news_seen", l[0].id);
    m.querySelector("#nwl").innerHTML = l.length ? l.map((n) => newsItem(n, true)).join("") : empty("news", "Новостей пока нет", "Здесь появятся объявления администратора.");
  } catch (x) { fail(x); }
}
async function newsAdmin(box, again) {
  let r;
  try { r = await call("adm_news", { op: "list" }); } catch (x) { box.innerHTML = ""; return; }
  const st = (n) => !n.sent ? "не рассылалась" : n.sent.done ? "доставлено " + n.sent.ok + " из " + n.sent.tot + (n.sent.bad ? ", не дошло " + n.sent.bad : "") : "рассылается… " + (n.sent.ok + n.sent.bad) + " из " + n.sent.tot;
  box.innerHTML = '<div class="card"><h2>' + ic("news") + " Новости</h2>" +
    (r.news.length ? r.news.slice(0, 5).map((n) => '<div class="li" style="cursor:default"><div class="t"><div class="a">' + e(n.t) + '</div><div class="muted">' + fmtD(n.ts) + " · " + st(n) + '</div></div><button class="sec" data-nwd="' + e(n.id) + '" aria-label="Удалить">' + ic("trash") + "</button></div>").join("")
      : '<div class="muted">Новость увидят все пользователи на «Мой ящик» в мини-приложении и на сайте, а бот пришлёт её в MAX.</div>') +
    '<div class="btns"><button id="nwa">' + ic("pen") + "Написать новость</button></div></div>";
  box.querySelector("#nwa").onclick = () => {
    const m = sheet("<h3>" + ic("news") + ' Новость</h3><input id="nwt" maxlength="120" placeholder="Заголовок"><textarea id="nwb" rows="6" maxlength="3000" placeholder="Текст новости"></textarea>' +
      '<label class="row tap" style="gap:10px"><input type="checkbox" id="nws"' + (r.bot ? " checked" : " disabled") + '><span class="k">Разослать в MAX' + '<div class="muted" style="font-size:12px">' + (r.bot ? r.users + " " + plural(r.users, "пользователь", "пользователя", "пользователей") : "бот не подключён") + "</div></span></label>" +
      '<div class="btns"><button id="nwo">' + ic("send") + "Опубликовать</button></div>");
    m.querySelector("#nwo").onclick = async () => {
      const t = m.querySelector("#nwt").value.trim(), b = m.querySelector("#nwb").value.trim();
      if (!t || !b) return toast("Нужны заголовок и текст", true);
      const bt = m.querySelector("#nwo"); bt.disabled = true;
      try { await call("adm_news", { op: "add", t: t, b: b, send: m.querySelector("#nws").checked }); m.close(); hap("s"); toast("Новость опубликована"); newsAdmin(box, 0); }
      catch (x) { fail(x); bt.disabled = false; }
    };
  };
  box.querySelectorAll("[data-nwd]").forEach((b) => (b.onclick = async () => {
    if (!confirm("Удалить новость? Сообщения в MAX останутся у людей.")) return;
    try { await call("adm_news", { op: "del", id: b.dataset.nwd }); toast("Удалено"); newsAdmin(box, 0); } catch (x) { fail(x); }
  }));
  if ((again || 0) < 40 && r.news.some((n) => n.sent && !n.sent.done)) setTimeout(() => { if (box.isConnected) newsAdmin(box, (again || 0) + 1); }, 4000);
}
// Последний вход: [время, откуда] или null
function seenBest(s) {
  if (!s) return null;
  const c = [];
  if (s.mail && s.mail.ts) c.push([s.mail.ts, VIA[s.mail.via] || s.mail.via || "почта"]);
  if (s.app) c.push([s.app, VIA.app]);
  if (s.web) c.push([s.web, VIA.web]);
  c.sort((a, b) => b[0] - a[0]);
  return c[0] || null;
}
function seenHtml(s, own) {
  const r = [];
  if (s && s.mail && s.mail.ts) r.push(["mail", "Почтовая программа", ago(s.mail.ts) + " · " + (VIA[s.mail.via] || s.mail.via || "") + (s.mail.ip ? " · IP " + s.mail.ip : "")]);
  if (s && s.app) r.push(["phone", "Мини-приложение MAX", ago(s.app)]);
  if (s && s.web) r.push(["globe", "Сайт почты", ago(s.web)]);
  if (!r.length) return '<div class="muted">' + (own ? "Входов пока не было." : "Пользователь ещё ни разу не входил в ящик.") + "</div>";
  return r.map((x) => '<div class="li" style="cursor:default"><span class="tic">' + ic(x[0]) + '</span><div class="t"><div class="a">' + x[1] + '</div><div class="muted">' + e(x[2]) + "</div></div></div>").join("");
}
// Официальный значок MAX: подсказка при наведении, «MAX» при нажатии
const MXI = (n, cls) => '<span class="mxi' + (cls ? " " + cls : "") + '" title="' + (n ? "MAX · " + e(n) : "MAX") + '" role="img" aria-label="MAX"' + (n ? ' data-mxn="' + e(n) + '"' : "") + "></span>";
document.addEventListener("click", (ev) => {
  const x = ev.target && ev.target.closest ? ev.target.closest(".mxi") : null;
  if (!x || x.closest("button")) return;
  ev.preventDefault(); ev.stopPropagation();
  toast(x.dataset.mxn ? "MAX · " + x.dataset.mxn : "MAX");
}, true);
const ago = (ts) => { if (!ts) return "никогда"; const s = Date.now() / 1000 - ts; if (s < 3600) return Math.max(1, Math.round(s / 60)) + " мин назад"; if (s < 86400) return Math.round(s / 3600) + " ч назад"; return Math.round(s / 86400) + " дн. назад"; };
function usage(u, q) {
  if (!(q > 0)) return '<div class="muted">' + fmtB(u) + " · без ограничения</div>";
  const p = pct(u, q);
  return '<div class="muted">' + fmtB(u) + " из " + fmtB(q) + " (" + p + '%)</div><div class="bar"><i class="' + barCls(p) + '" style="width:' + p + '%"></i></div>';
}

let RANGE = Number(sget(LS, "jsm_range")) === 7 ? 7 : 30, MAILDAYS = [];
function niceMax(v) {
  if (v <= 4) return 4;
  const p = Math.pow(10, Math.floor(Math.log10(v)));
  for (const k of [1, 2, 2.5, 5, 10]) if (k * p >= v) return k * p;
  return 10 * p;
}
const fmtN = (n) => (n >= 1000 ? (n / 1000).toFixed(n >= 10000 ? 0 : 1) + "k" : String(n));
function mailChart(all) {
  if (!all || !all.length) return '<div class="muted">Статистика появится через сутки.</div>';
  const days = all.slice(-RANGE); MAILDAYS = days;
  const L = 28, W0 = 320, H = 120, n = days.length, bw = (W0 - L) / n;
  const mx = niceMax(Math.max(1, ...days.map((d) => d.in + d.out + d.spam)));
  let s = '<svg class="scr" viewBox="0 0 ' + W0 + " " + (H + 16) + '" role="img" aria-label="Письма по дням">';
  for (const f of [0, 0.5, 1]) {
    const y = (H - f * (H - 6)).toFixed(1);
    s += '<line x1="' + L + '" x2="' + W0 + '" y1="' + y + '" y2="' + y + '" stroke="var(--line)" stroke-width="1"' + (f ? ' stroke-dasharray="3 3"' : "") + "/>";
    s += '<text x="' + (L - 5) + '" y="' + (Number(y) + 3) + '" font-size="9" text-anchor="end" fill="var(--mute)">' + fmtN(Math.round(mx * f)) + "</text>";
  }
  const every = n <= 10 ? 1 : 7;
  days.forEach((d, i) => {
    let y = H;
    const x = L + i * bw;
    for (const [k, c] of [["in", "var(--in)"], ["out", "var(--out)"], ["spam", "var(--spam)"]]) {
      const h = (d[k] / mx) * (H - 6);
      if (h > 0) { y -= h; s += '<rect x="' + (x + 1).toFixed(1) + '" y="' + y.toFixed(1) + '" width="' + Math.max(1, bw - 2).toFixed(1) + '" height="' + h.toFixed(1) + '" rx="1.5" fill="' + c + '"/>'; }
    }
    if ((n - 1 - i) % every === 0) s += '<text x="' + (x + bw / 2).toFixed(1) + '" y="' + (H + 13) + '" font-size="9" text-anchor="middle" fill="var(--mute)">' + e(d.d) + "</text>";
  });
  days.forEach((d, i) => { s += '<rect class="hit" data-i="' + i + '" x="' + (L + i * bw).toFixed(1) + '" y="0" width="' + bw.toFixed(1) + '" height="' + H + '"><title>' + e(d.d) + ": принято " + d.in + ", отправлено " + d.out + ", спам " + d.spam + "</title></rect>"; });
  const t = days.reduce((a, d) => ({ in: a.in + d.in, out: a.out + d.out, spam: a.spam + d.spam }), { in: 0, out: 0, spam: 0 });
  return s + '</svg><div class="legend"><span style="--c:var(--in)">принято</span><span style="--c:var(--out)">отправлено</span><span style="--c:var(--spam)">спам</span></div>' +
    '<div class="cd" id="cd">За ' + RANGE + " дн.: принято <b>" + t.in + "</b> · отправлено <b>" + t.out + "</b> · спам <b>" + t.spam + "</b> <span>· проведите по графику</span></div>";
}
function bindChart(box, all) {
  const draw = () => {
    box.querySelector("#mc").innerHTML = mailChart(all);
    box.querySelectorAll(".mini [data-r]").forEach((b) => b.classList.toggle("on", Number(b.dataset.r) === RANGE));
    const show = (i) => {
      box.querySelectorAll("#mc .hit").forEach((x) => x.classList.toggle("on", Number(x.dataset.i) === i));
      const d = MAILDAYS[i];
      box.querySelector("#cd").innerHTML = "<b>" + e(d.d) + "</b>: принято <b>" + d.in + "</b> · отправлено <b>" + d.out + "</b> · спам <b>" + d.spam + "</b>";
    };
    const bw = (320 - 28) / MAILDAYS.length;
    scrub(box.querySelector("#mc svg"), (x) => Math.floor((x - 28) / bw), MAILDAYS.length, show);
  };
  box.querySelectorAll(".mini [data-r]").forEach((b) => (b.onclick = () => { RANGE = Number(b.dataset.r); sset(LS, "jsm_range", String(RANGE)); draw(); }));
  draw();
}
let DISKXY = [], DISKPTS = [];
function diskChart(pts, total, days) {
  if (!pts || pts.length < 2) return '<div class="muted">График появится через пару дней.</div>';
  const L = 0, W0 = 320, H = 90, t0 = pts[0][0], tl = pts[pts.length - 1][0] || t0 + 1;
  const vals = pts.map((p) => p[1]), lo = Math.min(...vals), hi = Math.max(...vals);
  const mx = Math.max(total || 0, hi) || 1;
  // Прогноз: до заполнения диска, но не дальше половины ширины графика
  const fd = days && total ? Math.min(days, Math.max(7, (tl - t0) / 86400)) : 0;
  const t1 = tl + fd * 86400, cur = vals[vals.length - 1];
  const xy = pts.map((p) => [L + ((p[0] - t0) / Math.max(1, t1 - t0)) * (W0 - L), H - (p[1] / mx) * (H - 6)]);
  const fv = fd ? cur + ((total - cur) / days) * fd : 0;
  const fy = H - (fv / mx) * (H - 6);
  const line = xy.map((p, i) => (i ? "L" : "M") + p[0].toFixed(1) + " " + p[1].toFixed(1)).join(" ");
  const dt = (ts) => { const d = new Date(ts * 1000); return String(d.getDate()).padStart(2, "0") + "." + String(d.getMonth() + 1).padStart(2, "0"); };
  const last = xy[xy.length - 1];
  DISKXY = xy; DISKPTS = pts;
  return '<svg class="scr" viewBox="0 0 ' + W0 + " " + (H + 14) + '" role="img" aria-label="Занято на диске">' +
    '<line id="dcur" x1="0" x2="0" y1="6" y2="' + H + '" stroke="var(--acc)" stroke-width="1" stroke-dasharray="2 2" opacity="0"/>' +
    '<line x1="0" x2="' + W0 + '" y1="6" y2="6" stroke="var(--line)" stroke-dasharray="3 3"/>' +
    '<text x="2" y="17" font-size="9" fill="var(--mute)">' + (total ? "диск " + e(fmtB(total)) : e(fmtB(mx))) + "</text>" +
    '<path d="' + line + " L" + last[0].toFixed(1) + " " + H + " L" + L + " " + H + ' Z" fill="var(--acc)" opacity=".12"/><path d="' + line + '" fill="none" stroke="var(--acc)" stroke-width="2"/>' +
    (fd ? '<path d="M' + last[0].toFixed(1) + " " + last[1].toFixed(1) + " L" + W0 + " " + fy.toFixed(1) + '" fill="none" stroke="' + (days < 30 ? "var(--bad)" : "var(--warn)") + '" stroke-width="2" stroke-dasharray="4 3"/>' +
      (fd >= days ? '<circle cx="' + (W0 - 3) + '" cy="' + fy.toFixed(1) + '" r="3" fill="var(--bad)"/>' : "") : "") +
    '<circle cx="' + last[0].toFixed(1) + '" cy="' + last[1].toFixed(1) + '" r="3" fill="var(--acc)"/>' +
    '<text x="2" y="' + (H + 12) + '" font-size="9" fill="var(--mute)">' + dt(t0) + "</text>" +
    '<text x="' + W0 + '" y="' + (H + 12) + '" font-size="9" text-anchor="end" fill="var(--mute)">' + dt(t1) + "</text></svg>" +
    '<div class="cd">Сейчас <b>' + e(fmtB(vals[vals.length - 1])) + "</b> · за период от " + e(fmtB(lo)) + " до " + e(fmtB(hi)) + "</div>";
}

// Прогноз места под графиком диска
function diskFc(d) {
  const p = d.diskh || [];
  let rate = 0;
  if (p.length >= 2) { const a = p[Math.max(0, p.length - 15)], b = p[p.length - 1]; if (b[0] > a[0]) rate = (b[1] - a[1]) / ((b[0] - a[0]) / 86400); }
  if (!d.disk.days) return '<div class="row"><span class="k">Прогноз</span><span class="v" style="color:var(--ok)">' + (rate > 0 ? "растёт медленно — места хватит надолго" : "рост не заметен") + "</span></div>";
  const end = new Date(Date.now() + d.disk.days * 86400000), col = d.disk.days < 30 ? "bad" : d.disk.days < 90 ? "warn" : "ok";
  return '<div class="row"><span class="k">Закончится</span><span class="v" style="color:var(--' + col + ')">через ~' + d.disk.days + " дн. (" + String(end.getDate()).padStart(2, "0") + "." + String(end.getMonth() + 1).padStart(2, "0") + "." + end.getFullYear() + ")</span></div>" +
    (rate > 0 ? '<div class="row"><span class="k">Растёт</span><span class="v">~' + e(fmtB(rate)) + " в день</span></div>" : "");
}
// Карточки «Обзора»: скрыть и поменять порядок
const DKN = { st: "Состояние", todo: "Что сделать сегодня", upd: "Обновления", rq: "Заявки", tiles: "Плитки", sec: "Безопасность", dl: "Сроки", ev: "Последние события", check: "Проверка", svc: "Службы", mail: "Почта по дням", disk: "Место на диске", ctl: "Управление сервером", sys: "Сервер" };
const DKD = Object.keys(DKN);
function dashOrder() { const o = ((PREF.dash && PREF.dash.o) || []).filter((k) => DKN[k]); return o.concat(DKD.filter((k) => !o.includes(k))); }
function applyDash(M) {
  const hid = new Set((PREF.dash && PREF.dash.h) || []);
  for (const k of dashOrder()) M.querySelectorAll(':scope > [data-dk="' + k + '"]').forEach((el) => (hid.has(k) ? el.remove() : M.appendChild(el)));
  const b = document.createElement("div");
  b.className = "btns"; b.style.justifyContent = "center";
  b.innerHTML = '<button class="sec" id="dcfg">' + ic("sliders") + "Настроить обзор</button>";
  M.appendChild(b);
  b.querySelector("#dcfg").onclick = dashCfg;
}
function dashCfg() {
  let o = dashOrder();
  const hid = new Set((PREF.dash && PREF.dash.h) || []);
  const m = sheet("<h3>" + ic("sliders") + ' Настроить обзор</h3><p class="muted">Выключите ненужные карточки и расставьте остальные стрелками.</p><div id="dco"></div><div class="btns"><button id="dcs">' + ic("ok") + 'Готово</button><button class="sec" id="dcr">Как было</button></div>');
  const draw = () => {
    m.querySelector("#dco").innerHTML = o.map((k, i) => '<div class="dco' + (hid.has(k) ? " off" : "") + '"><label><input type="checkbox" data-dh="' + k + '"' + (hid.has(k) ? "" : " checked") + "><span>" + e(DKN[k]) + "</span></label>" +
      '<button class="sec" data-du="' + i + '"' + (i ? "" : " disabled") + ' aria-label="Выше">▲</button><button class="sec" data-dd="' + i + '"' + (i < o.length - 1 ? "" : " disabled") + ' aria-label="Ниже">▼</button></div>').join("");
    m.querySelectorAll("[data-dh]").forEach((c) => (c.onchange = () => { if (c.checked) hid.delete(c.dataset.dh); else hid.add(c.dataset.dh); draw(); }));
    m.querySelectorAll("[data-du]").forEach((b) => (b.onclick = () => { const i = +b.dataset.du; [o[i - 1], o[i]] = [o[i], o[i - 1]]; hap("s"); draw(); }));
    m.querySelectorAll("[data-dd]").forEach((b) => (b.onclick = () => { const i = +b.dataset.dd; [o[i + 1], o[i]] = [o[i], o[i + 1]]; hap("s"); draw(); }));
  };
  draw();
  m.querySelector("#dcs").onclick = () => { PREF.dash = { o: o, h: [...hid] }; savePrefs(); m.close(); vDash().catch(fail); };
  m.querySelector("#dcr").onclick = () => { delete PREF.dash; savePrefs(); m.close(); vDash().catch(fail); };
}

// ---------- Общие элементы
const SK = {
  card: (n) => '<div class="card"><div class="sk" style="width:35%"></div>' + '<div class="sk"></div>'.repeat(n || 2) + "</div>",
  tiles: () => '<div class="tiles">' + '<div class="card"><div class="sk" style="width:60%"></div><div class="sk" style="height:24px;width:45%"></div><div class="sk"></div></div>'.repeat(4) + "</div>",
  list: (n) => '<div class="card">' + '<div class="li" style="cursor:default"><span class="av sk" style="margin:0"></span><div class="t"><div class="sk" style="width:70%"></div><div class="sk" style="width:40%"></div></div></div>'.repeat(n || 5) + "</div>",
  hero: () => '<div class="hero"><div class="sk" style="width:120px;height:120px;border-radius:50%;margin:0 auto;opacity:.4"></div></div>',
  mrows: (n) => '<div class="sk" style="width:32%;height:14px;margin-top:2px"></div>' + '<div class="ml" style="animation:none"><span class="avw"><span class="av sk" style="margin:0;border-radius:50%"></span></span><div class="t"><div class="sk" style="width:50%;margin-top:4px"></div><div class="sk" style="width:85%"></div></div></div>'.repeat(n || 6),
  chips: (n) => '<span class="sk" style="display:inline-block;width:110px;height:36px;border-radius:99px;margin:0"></span>'.repeat(n || 4),
  mcard: () => '<div class="mcard"><div class="mci"><div class="mcf"><div class="mctop"><span class="sk" style="width:90px;opacity:.35;margin:0"></span></div><div class="mcrow"><div class="sk" style="width:104px;height:104px;border-radius:50%;opacity:.3;margin:0;flex:none"></div><div style="flex:1"><div class="sk" style="width:75%;height:18px;opacity:.35"></div><div class="sk" style="width:60%;opacity:.3"></div></div></div><div></div></div></div></div>',
  agrid: () => '<div class="agrid card3">' + '<button disabled style="opacity:1"><b><span class="sk" style="display:block;width:24px;height:24px;margin:0"></span></b><span class="sk" style="display:block;width:60%;margin:8px auto 0"></span></button>'.repeat(6) + "</div>",
  rows: (n) => '<div class="card">' + '<div class="li" style="cursor:default"><span class="tic sk" style="margin:0"></span><div class="t"><div class="sk" style="width:40%"></div><div class="sk" style="width:65%"></div></div></div>'.repeat(n || 4) + "</div>",
  steps: () => '<div class="card">' + '<div class="step"><span class="sk" style="width:28px;height:28px;border-radius:50%;margin:0;flex:none"></span><div class="sc" style="flex:1"><div class="sk" style="width:45%"></div><div class="sk" style="width:80%"></div></div></div>'.repeat(3) + "</div>",
};
const SKEL = {
  dash: () => SK.card(1) + SK.tiles() + SK.card(4) + '<div class="card"><div class="sk" style="width:35%"></div><div class="sk" style="height:110px"></div></div>',
  events: () => SK.list(7), boxes: () => SK.list(6), people: () => SK.card(3) + SK.list(3),
  my: () => SK.mcard() + '<div class="tiles">' + '<div class="card tile"><div class="sk" style="width:40%;height:24px;margin:0 auto"></div><div class="sk" style="width:60%;margin:8px auto 0"></div></div>'.repeat(2) + "</div>" + SK.agrid() + SK.rows(4),
  setup: () => '<div class="seg">' + SK.chips(5) + "</div>" + SK.steps() + SK.card(2),
};
// Цветной кружок с инициалами
function avatar(name, addr) {
  const src = (name || addr || "?").trim();
  const w = src.includes("@") ? src.split("@")[0].split(/[._-]+/) : src.split(/\s+/);
  const ini = ((w[0] || "?")[0] + ((w[1] || "")[0] || "")).toUpperCase();
  let h = 0; for (const c of addr || src) h = (h * 31 + c.charCodeAt(0)) % 360;
  return '<span class="av" style="background:hsl(' + h + ',55%,52%)">' + e(ini) + "</span>";
}
// Кольцо заполнения: доля 0..1, подписи в центре
function ring(frac, t1, t2, col) {
  const c = 2 * Math.PI * 15, f = Math.max(0.02, Math.min(1, frac || 0));
  return '<svg viewBox="0 0 36 36"><circle cx="18" cy="18" r="15" fill="none" stroke="rgba(255,255,255,.25)" stroke-width="3.4"/>' +
    '<circle class="rg" cx="18" cy="18" r="15" fill="none" stroke="' + (col || "#fff") + '" stroke-width="3.4" stroke-linecap="round" stroke-dasharray="0 ' + c.toFixed(1) + '" data-da="' + (c * f).toFixed(1) + " " + c.toFixed(1) + '" transform="rotate(-90 18 18)"/>' +
    '<text x="18" y="18" text-anchor="middle" font-size="6.2" font-weight="800" fill="#fff">' + e(t1) + "</text>" +
    '<text x="18" y="23.5" text-anchor="middle" font-size="3.4" fill="#fff" opacity=".85">' + e(t2) + "</text></svg>";
}
// Цвет нагрузки: зелёный — норма, жёлтый — много, красный — на пределе
const cpuCol = (p) => (p >= 90 ? "var(--bad)" : p >= 70 ? "var(--warn)" : "var(--ok)");
// График процессора и памяти за сутки (точка раз в 10 минут)
function sysChart(hs) {
  const W = 320, H = 90, t0 = hs[0][0], t1 = hs[hs.length - 1][0] || t0 + 1;
  const xy = (i, v) => (((hs[i][0] - t0) / Math.max(1, t1 - t0)) * W).toFixed(1) + "," + (H - 4 - (Math.min(100, v) / 100) * (H - 10)).toFixed(1);
  const line = (k, c) => '<polyline fill="none" stroke="' + c + '" stroke-width="2" stroke-linejoin="round" stroke-linecap="round" points="' + hs.map((x, i) => xy(i, x[k])).join(" ") + '"/>';
  const area = '<polygon fill="var(--acc)" opacity=".1" points="0,' + H + " " + hs.map((x, i) => xy(i, x[1])).join(" ") + " " + W + "," + H + '"/>';
  const hh = (t) => { const d = new Date(t * 1000); return String(d.getHours()).padStart(2, "0") + ":" + String(d.getMinutes()).padStart(2, "0"); };
  return '<svg class="sysch" viewBox="0 0 ' + W + " " + H + '" preserveAspectRatio="none">' +
    [25, 50, 75].map((p) => '<line x1="0" x2="' + W + '" y1="' + (H - 4 - (p / 100) * (H - 10)).toFixed(1) + '" y2="' + (H - 4 - (p / 100) * (H - 10)).toFixed(1) + '" stroke="var(--line)" stroke-dasharray="3 4"/>').join("") +
    area + line(2, "var(--acc2)") + line(1, "var(--acc)") + "</svg>" +
    '<div class="sysl"><span><i style="background:var(--acc)"></i>процессор</span><span><i style="background:var(--acc2)"></i>память</span><span class="muted">' + hh(t0) + " → " + hh(t1) + "</span></div>";
}
// Кольца плавно наполняются после показа
function ringGo(root) {
  const rs = (root || document).querySelectorAll(".rg[data-da]");
  requestAnimationFrame(() => requestAnimationFrame(() => rs.forEach((r) => { r.setAttribute("stroke-dasharray", r.dataset.da); r.removeAttribute("data-da"); })));
}
// Линия тренда для плитки; rel — от наименьшего до наибольшего (видно даже малый рост)
function spark(vals, color, rel) {
  if (!vals || vals.length < 2) return "";
  const mn = rel ? Math.min(...vals) : 0, mx = Math.max(mn + 1, ...vals), W0 = 100, H = 26;
  const pts = vals.map((v, i) => ((i / (vals.length - 1)) * W0).toFixed(1) + "," + (H - 2 - ((v - mn) / (mx - mn)) * (H - 6)).toFixed(1)).join(" ");
  return '<svg viewBox="0 0 ' + W0 + " " + H + '" preserveAspectRatio="none"><polyline fill="none" stroke="' + color + '" stroke-width="2" stroke-linejoin="round" points="' + pts + '"/></svg>';
}
const hhmm = (d) => String(d.getHours()).padStart(2, "0") + ":" + String(d.getMinutes()).padStart(2, "0");
// ---------- Значки в одном стиле (линейные)
const IC = {
  laptop: '<rect x="4" y="4.5" width="16" height="11" rx="2"/><path d="M2 19.5h20"/>',
  in: '<path d="M12 3v10m-4-4 4 4 4-4"/><path d="M3 14h4l2 3h6l2-3h4v5a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>',
  send: '<path d="M22 2 11 13"/><path d="M22 2 15 22l-4-9-9-4z"/>',
  spam: '<path d="M8 2h8l6 6v8l-6 6H8l-6-6V8z"/><path d="M12 8v4M12 16h.01"/>',
  disk: '<rect x="2" y="13" width="20" height="8" rx="2"/><path d="M5 13 7.5 4h9L19 13M6 17h.01M10 17h.01"/>',
  clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
  news: '<path d="M3 11v2a1 1 0 0 0 1 1h2l6 4V6L6 10H4a1 1 0 0 0-1 1z"/><path d="M16 9a3 3 0 0 1 0 6M19 6a7 7 0 0 1 0 12"/>',
  lock: '<rect x="4" y="11" width="16" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>',
  key: '<circle cx="7.5" cy="15.5" r="4.5"/><path d="m10.7 12.3 9.3-9.3M17 6l3 3M15 8l2 2"/>',
  tag: '<path d="M3 12V4a1 1 0 0 1 1-1h8l9 9-9 9z"/><circle cx="7.5" cy="7.5" r="1.5"/>',
  fwd: '<path d="m15 4 5 5-5 5"/><path d="M20 9H9a5 5 0 0 0-5 5v6"/>',
  sun: '<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/>',
  gauge: '<path d="m12 14 4-4"/><path d="M3.5 18a10 10 0 1 1 17 0"/>',
  list: '<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>',
  copy: '<rect x="8" y="8" width="13" height="13" rx="2"/><path d="M16 8V5a2 2 0 0 0-2-2H5a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h3"/>',
  ban: '<circle cx="12" cy="12" r="9"/><path d="m5.6 5.6 12.8 12.8"/>',
  mail: '<rect x="2.5" y="4.5" width="19" height="15" rx="3"/><path d="m3.5 7 8.5 6.2L20.5 7"/>',
  bell: '<path d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9"/><path d="M10.3 21a1.9 1.9 0 0 0 3.4 0"/>',
  phone: '<rect x="6" y="2.5" width="12" height="19" rx="3"/><path d="M11 18.5h2"/>',
  globe: '<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3a14 14 0 0 1 0 18M12 3a14 14 0 0 0 0 18"/>',
  server: '<rect x="3" y="3" width="18" height="7" rx="2"/><rect x="3" y="14" width="18" height="7" rx="2"/><path d="M7 6.5h.01M7 17.5h.01"/>',
  cloud: '<path d="M7 18a5 5 0 1 1 1-9.9A6 6 0 0 1 19.5 10 4 4 0 0 1 18 18z"/><path d="M12 12v6m-3-3 3-3 3 3"/>',
  cloudoff: '<path d="m3 3 18 18"/><path d="M8.6 6.4A6 6 0 0 1 19.5 10a4 4 0 0 1 1.4 7.2M16 18H7a5 5 0 0 1-1.7-9.7"/>',
  cpu: '<rect x="5" y="5" width="14" height="14" rx="2"/><rect x="9" y="9" width="6" height="6"/><path d="M9 2v3M15 2v3M9 19v3M15 19v3M2 9h3M2 15h3M19 9h3M19 15h3"/>',
  sliders: '<path d="M4 6h10M18 6h2M4 12h4M12 12h8M4 18h12"/><circle cx="16" cy="6" r="2"/><circle cx="10" cy="12" r="2"/><circle cx="18" cy="18" r="2"/>',
  check: '<circle cx="12" cy="12" r="9"/><path d="m8 12 3 3 5-6"/>',
  userp: '<circle cx="9" cy="8" r="4"/><path d="M2 21v-1a5 5 0 0 1 5-5h4a5 5 0 0 1 5 5v1M19 8v6M16 11h6"/>',
  user: '<circle cx="12" cy="8" r="4"/><path d="M4 21v-1a6 6 0 0 1 6-6h4a6 6 0 0 1 6 6v1"/>',
  refresh: '<path d="M21 12a9 9 0 1 1-3-6.7L21 8"/><path d="M21 3v5h-5"/>',
  search: '<circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/>',
  zap: '<path d="M13 2 4 14h7l-1 8 9-12h-7z"/>',
  pkg: '<path d="M21 8 12 3 3 8v8l9 5 9-5z"/><path d="m3 8 9 5 9-5M12 13v8"/>',
  shield: '<path d="M12 3 4 6v6c0 5 3.5 8 8 9 4.5-1 8-4 8-9V6z"/>',
  ticket: '<path d="M3 7a1 1 0 0 1 1-1h16a1 1 0 0 1 1 1v3a2 2 0 0 0 0 4v3a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1v-3a2 2 0 0 0 0-4z"/><path d="M14 6v12" stroke-dasharray="2 2"/>',
  chev: '<path d="m9 6 6 6-6 6"/>',
  x: '<path d="M6 6l12 12M18 6 6 18"/>',
  ok: '<path d="m5 12 5 5 9-10"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  share: '<path d="M12 3v13M7 8l5-5 5 5"/><path d="M5 14v5a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-5"/>',
  trash: '<path d="M3 6h18M8 6V4h8v2M6 6l1 14h10l1-14"/>',
  qr: '<rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><path d="M14 14h3v3h-3zM20 14h1M14 20h1M17 17h4v4h-4"/>',
  eye: '<path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>',
  more: '<circle cx="5" cy="12" r="1"/><circle cx="12" cy="12" r="1"/><circle cx="19" cy="12" r="1"/>',
  pen: '<path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z"/>',
  up: '<path d="M12 19V5M5 12l7-7 7 7"/>',
  reply: '<path d="M9 17 4 12l5-5"/><path d="M20 18v-2a4 4 0 0 0-4-4H4"/>',
  rall: '<path d="M7 17 2 12l5-5"/><path d="M12 17 7 12l5-5"/><path d="M22 18v-2a4 4 0 0 0-4-4H7"/>',
  folder: '<path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>',
  clip: '<path d="m21 11-8.5 8.5a5 5 0 0 1-7-7L14 4a3.5 3.5 0 0 1 5 5l-8.5 8.5a2 2 0 0 1-3-3L15 7"/>',
  logout: '<path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><path d="m16 17 5-5-5-5"/><path d="M21 12H9"/>',
  gift: '<rect x="3" y="8" width="18" height="4" rx="1"/><path d="M12 8v13M19 12v7a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2v-7"/><path d="M7.5 8a2.5 2.5 0 0 1 0-5C11 3 12 8 12 8s1-5 4.5-5a2.5 2.5 0 0 1 0 5"/>',
};
const ic = (n, c) => '<svg class="ico' + (c ? " " + c : "") + '" viewBox="0 0 24 24" aria-hidden="true">' + (IC[n] || IC.more) + "</svg>";
// Значки событий и разделов проверки приходят с сервера эмодзи — показываем линейные
const EVI = { "✉️": "mail", "👤": "user", "💾": "cloud", "📦": "pkg", "🔄": "refresh", "🔍": "search", "🔐": "lock", "🙋": "userp", "🛡": "shield", "🩺": "check", "⚡": "zap" };
const SECI = { dns: "globe", ssl: "lock", mail: "send", svc: "server", backup: "cloud", res: "cpu", boxes: "in", other: "sliders" };
const plural = (n, a, b, c) => { const m10 = n % 10, m100 = n % 100; return m10 === 1 && m100 !== 11 ? a : m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14) ? b : c; };
// Пустой экран с картинкой и действием
const empty = (icn, title, text, btn) => '<div class="empty"><div class="eic">' + ic(icn) + "</div><b>" + e(title) + '</b><div class="muted">' + text + "</div>" + (btn ? '<div class="btns">' + btn + "</div>" : "") + "</div>";
// Ошибка загрузки с понятным объяснением
const errBox = (msg, auth) => '<div class="card errb"><div class="eic bad">' + ic(auth ? "lock" : "cloudoff") + "</div><b>" + (auth ? "Сессия закончилась" : "Не получилось загрузить") + '</b><div class="muted">' + e(msg) + '</div><div class="btns"><button id="rt">' + ic("refresh") + "Повторить</button></div></div>";
// Переключатель: подпись, пояснение (готовый HTML), значок
const tgl = (id, title, sub, on, icn) => '<label class="tg"><span class="tl">' + (icn ? '<span class="tic">' + ic(icn) + "</span>" : "") + '<span class="tt">' + title + (sub ? "<small>" + sub + "</small>" : "") + '</span></span><input type="checkbox" data-tg="' + id + '"' + (on ? " checked" : "") + "><i></i></label>";
function onTg(root, map) {
  root.querySelectorAll("[data-ed]").forEach((a) => a.addEventListener("click", (ev) => { ev.preventDefault(); ev.stopPropagation(); Promise.resolve(map["ed_" + a.dataset.ed]()).catch(fail); }));
  root.querySelectorAll("[data-tg]").forEach((inp) => (inp.onchange = async () => {
    const on = inp.checked; inp.disabled = true; hap("s");
    let keep = false;
    try { keep = (await map[inp.dataset.tg](on)) !== false; } catch (x) { fail(x); }
    if (!keep) inp.checked = !on;
    inp.disabled = false;
  }));
}
// Числа «досчитываются», если человек не просил меньше движения
function countUp(root) {
  if (window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
  root.querySelectorAll("[data-n]").forEach((el) => {
    const to = Number(el.dataset.n), suf = el.dataset.s || "";
    if (!(to > 1)) return;
    const t0 = performance.now(), dur = 750;
    const step = (t) => { const k = Math.min(1, (t - t0) / dur); el.textContent = Math.round(to * (1 - Math.pow(1 - k, 3))) + suf; if (k < 1) requestAnimationFrame(step); };
    el.textContent = "0" + suf; requestAnimationFrame(step);
  });
}
// Плавно к карточке и подсветить её
function jump(el) { if (!el) return; el.scrollIntoView({ behavior: "smooth", block: "start" }); el.classList.remove("flash"); void el.offsetWidth; el.classList.add("flash"); hap("s"); }
// Свайп строки влево — быстрые действия
let SWOPEN = null;
function swClose(el) { el.style.transform = ""; delete el.dataset.open; if (SWOPEN === el) SWOPEN = null; }
function bindSwipe(root) {
  root.querySelectorAll(".swc").forEach((el) => {
    let x0 = 0, y0 = 0, dx = 0, mode = "", base = 0;
    const W0 = () => el.previousElementSibling.offsetWidth;
    el.addEventListener("touchstart", (ev) => { x0 = ev.touches[0].clientX; y0 = ev.touches[0].clientY; dx = 0; mode = ""; base = el.dataset.open ? -W0() : 0; el.style.transition = "none"; if (SWOPEN && SWOPEN !== el) swClose(SWOPEN); }, { passive: true });
    el.addEventListener("touchmove", (ev) => {
      const mx = ev.touches[0].clientX - x0, my = ev.touches[0].clientY - y0;
      if (!mode) mode = Math.abs(mx) > 8 && Math.abs(mx) > Math.abs(my) ? "x" : Math.abs(my) > 8 ? "y" : "";
      if (mode !== "x") return;
      dx = mx; el.style.transform = "translateX(" + Math.max(-W0() - 24, Math.min(0, base + dx)) + "px)";
    }, { passive: true });
    el.addEventListener("touchend", () => {
      el.style.transition = "";
      if (mode !== "x") return;
      if (base + dx < -W0() / 2) { el.style.transform = "translateX(" + -W0() + "px)"; el.dataset.open = "1"; SWOPEN = el; hap("s"); } else swClose(el);
    });
  });
}
// Оформление: тема и цвет; храним в браузере или в хранилище MAX на устройстве
const ACC = { violet: ["#6366f1", "#a855f7", "#ec4899"], blue: ["#2563eb", "#06b6d4", "#0ea5e9"], teal: ["#0d9488", "#06b6d4", "#22c55e"], green: ["#059669", "#22c55e", "#84cc16"],
  amber: ["#d97706", "#f59e0b", "#ef4444"], orange: ["#f97316", "#ef4444", "#f59e0b"], red: ["#e11d48", "#f97316", "#be123c"], pink: ["#ec4899", "#8b5cf6", "#f43f5e"],
  indigo: ["#4338ca", "#6366f1", "#0ea5e9"], graphite: ["#334155", "#64748b", "#0f172a"] };
const ACCN = { violet: "фиолетовый", blue: "синий", teal: "бирюзовый", green: "зелёный", amber: "янтарный", orange: "оранжевый", red: "красный", pink: "розовый", indigo: "индиго", graphite: "графит" };
let PREF = { theme: "", acc: "violet", fs: "", dense: "", onb: 0 };
const rgba = (h, o) => "rgba(" + parseInt(h.slice(1, 3), 16) + "," + parseInt(h.slice(3, 5), 16) + "," + parseInt(h.slice(5, 7), 16) + "," + o + ")";
function applyPrefs() {
  const r = document.documentElement;
  const hr = new Date().getHours(), th = PREF.theme === "time" ? (hr >= 20 || hr < 7 ? "dark" : "light") : PREF.theme;
  if (th) r.dataset.theme = th; else delete r.dataset.theme;
  r.classList.toggle("dense", !!PREF.dense);
  document.body.style.zoom = { l: "1.12", xl: "1.25" }[PREF.fs] || "";
  for (const k of ["--acc", "--acc2", "--acc3", "--tint", "--glow"]) r.style.removeProperty(k);
  const a = ACC[PREF.acc] && ACC[PREF.acc].slice();
  const dk = th === "dark" || (!th && window.matchMedia && matchMedia("(prefers-color-scheme: dark)").matches);
  if (a && PREF.acc === "graphite" && dk) a[0] = "#94a3b8";
  if (a && PREF.acc !== "violet") { r.style.setProperty("--acc", a[0]); r.style.setProperty("--acc2", a[1]); r.style.setProperty("--acc3", a[2]); r.style.setProperty("--tint", rgba(a[0], 0.12)); r.style.setProperty("--glow", rgba(a[0], 0.45)); }
}
setInterval(() => { if (PREF.theme === "time") applyPrefs(); }, 600000);
async function loadPrefs() {
  let v = sget(LS, "jsm_pref");
  if (!v && W && W.DeviceStorage) {
    try { const r = await Promise.race([W.DeviceStorage.getItem("jsm_pref"), new Promise((ok) => setTimeout(ok, 800))]); v = r && typeof r === "object" ? r.value : r; } catch (x) { /* хранилища нет */ }
  }
  try { if (v) PREF = Object.assign(PREF, JSON.parse(v)); } catch (x) { /* испорчено — по умолчанию */ }
  applyPrefs();
}
function savePrefs() {
  const v = JSON.stringify(PREF);
  sset(LS, "jsm_pref", v);
  try { if (W && W.DeviceStorage) Promise.resolve(W.DeviceStorage.setItem("jsm_pref", v)).catch(() => {}); } catch (x) { /* хранилища нет */ }
  applyPrefs();
}
// Отдельный экран поверх вкладки (выезжает справа, «Назад» — системной кнопкой MAX или вверху)
function page(html, title, quiet) {
  if (wide()) document.querySelectorAll(".page").forEach((p) => p.close && p.close());
  const m = document.createElement("div");
  m.className = "page" + (quiet ? "" : " pin");
  m.innerHTML = '<div class="pghd"><button class="pgb" data-close>' + ic("chev", "back") + "Назад</button><b>" + e(title || "") + '</b></div><div class="pgc">' + html + "</div>";
  const close = () => {
    m.remove(); const i = BACK.indexOf(close); if (i >= 0) BACK.splice(i, 1); syncBack();
    const any = !!document.querySelector(".page");
    document.body.classList.toggle("noscroll", any); document.body.classList.toggle("split", any && wide());
    if (m.onclose) m.onclose();
  };
  m.close = close;
  m.addEventListener("click", (ev) => { if (ev.target.closest("[data-close]")) close(); });
  document.body.appendChild(m); document.body.classList.add("noscroll"); document.body.classList.toggle("split", wide()); BACK.push(close); syncBack();
  return m;
}
// Палец или мышь по графику: idxAt(x в единицах viewBox) → номер точки
function scrub(svg, idxAt, n, on) {
  if (!svg || !n) return;
  const vb = svg.viewBox.baseVal;
  const pick = (ev) => {
    const r = svg.getBoundingClientRect(); if (!r.width) return;
    const i = Math.max(0, Math.min(n - 1, idxAt(((ev.clientX - r.left) / r.width) * vb.width)));
    if (i !== svg._i) { svg._i = i; hap("s"); on(i); }
  };
  svg.addEventListener("pointerdown", (ev) => { svg._dn = true; pick(ev); });
  svg.addEventListener("pointermove", (ev) => { if (svg._dn || ev.pointerType === "mouse") pick(ev); });
  const up = () => { svg._dn = false; };
  svg.addEventListener("pointerup", up); svg.addEventListener("pointercancel", up); svg.addEventListener("pointerleave", up);
}
// Неделя по ящику: принято и отправлено рядом
function weekChart(days) {
  const W0 = 320, H = 100, n = days.length, bw = W0 / n, w = (bw - 12) / 2;
  const mx = niceMax(Math.max(1, ...days.map((x) => Math.max(x.in, x.out))));
  let h = '<svg class="scr" viewBox="0 0 ' + W0 + " " + (H + 16) + '" role="img" aria-label="Письма за неделю">';
  days.forEach((d, i) => {
    const x = i * bw, hi = (d.in / mx) * (H - 6), ho = (d.out / mx) * (H - 6);
    h += '<rect class="hl" data-i="' + i + '" x="' + x.toFixed(1) + '" y="0" width="' + bw.toFixed(1) + '" height="' + H + '" rx="8"/>' +
      '<rect x="' + (x + 5).toFixed(1) + '" y="' + (H - Math.max(hi, 1.5)).toFixed(1) + '" width="' + w.toFixed(1) + '" height="' + Math.max(hi, 1.5).toFixed(1) + '" rx="2.5" fill="var(--in)"/>' +
      '<rect x="' + (x + 7 + w).toFixed(1) + '" y="' + (H - Math.max(ho, 1.5)).toFixed(1) + '" width="' + w.toFixed(1) + '" height="' + Math.max(ho, 1.5).toFixed(1) + '" rx="2.5" fill="var(--out)"/>' +
      '<text x="' + (x + bw / 2).toFixed(1) + '" y="' + (H + 13) + '" font-size="9" text-anchor="middle" fill="var(--mute)">' + e(d.d) + "</text>";
  });
  return h + "</svg>";
}
const VIA = { app: "мини-приложение MAX", web: "сайт почты", imaps: "почта на устройстве (IMAP)", imap: "почта на устройстве (IMAP)", pop3s: "почта на устройстве (POP3)", submissions: "отправка писем", submission: "отправка писем", http: "веб-почта и облако", https: "веб-почта и облако", sieve: "фильтры и автоответ" };
const innerIp = (ip) => /^(10\.|172\.(1[6-9]|2\d|3[01])\.|192\.168\.|127\.|::1|fd)/.test(ip || "");
const isoTs = (t) => (Date.parse(t) || 0) / 1000;
// Подробности ящика: full — для администратора (неделя, входы, устройства), extra — кнопки под письмами
function moreHtml(d, full, extra) {
  let h = "";
  if (full) {
    const tin = d.days.reduce((a, x) => a + x.in, 0), tout = d.days.reduce((a, x) => a + x.out, 0);
    h += '<div class="card"><h2>Письма за неделю</h2>' + weekChart(d.days) + '<div class="legend"><span style="--c:var(--in)">принято</span><span style="--c:var(--out)">отправлено</span></div>' +
      '<div class="cd" data-wk>За 7 дней: принято <b>' + tin + "</b> · отправлено <b>" + tout + "</b> <span>· проведите по графику</span></div></div>";
  }
  h += '<div class="card"><h2>Последние письма</h2>' + (d.recent.length ? d.recent.map((x) => '<div class="ml' + (x.seen ? "" : " new") + '"><span class="md"></span><div class="t"><div class="mf"><span>' + e(x.from || "без отправителя") + '</span><span class="muted">' + ago(isoTs(x.ts)) + '</span></div><div class="ms">' + e(x.subj || "(без темы)") + "</div></div></div>").join("") : empty("in", "Писем пока нет", "Во «Входящих» пусто — новые письма появятся здесь.")) + (extra || "") + "</div>";
  if (full) {
    h += '<div class="card"><h2>Входы за 3 дня</h2>' + (d.logins.length ? d.logins.map((x) => '<div class="li" style="cursor:default"><span class="tic">' + ic(/sub/.test(x.via) ? "send" : /http/.test(x.via) ? "globe" : /sieve/.test(x.via) ? "sliders" : "mail") + '</span><div class="t"><div class="a">' + e(VIA[x.via] || x.via) + '</div><div class="muted">' + (innerIp(x.ip) ? "внутренний адрес " : "IP ") + e(x.ip) + " · " + ago(isoTs(x.ts)) + (x.n > 1 ? " · ×" + x.n : "") + "</div></div></div>").join("") : empty("lock", "Входов не было", "За 3 дня в ящик никто не входил.")) + "</div>";
    h += '<div class="card"><h2>Устройства</h2>' + (d.apps.length ? d.apps.map((x) => '<div class="li" style="cursor:default"><span class="tic">' + ic("phone") + '</span><div class="t"><div class="a">' + e(x.desc || "без названия") + '</div><div class="muted">пароль приложения' + (x.ts ? " · с " + fmtD(isoTs(x.ts)) : "") + "</div></div></div>").join("") : empty("phone", "Отдельных паролей нет", "Все устройства входят основным паролем. Свой пароль у телефона пригодится, если он потеряется.")) + "</div>";
  }
  return h;
}
function bindMore(el, d) {
  const svg = el.querySelector("svg.scr"), cd = el.querySelector("[data-wk]");
  if (!svg || !cd) return;
  const bw = 320 / d.days.length;
  scrub(svg, (x) => Math.floor(x / bw), d.days.length, (i) => {
    svg.querySelectorAll(".hl").forEach((r) => r.classList.toggle("on", Number(r.dataset.i) === i));
    const x = d.days[i]; cd.innerHTML = "<b>" + e(x.d) + "</b>: принято <b>" + x.in + "</b> · отправлено <b>" + x.out + "</b>";
  });
}
// Знакомство для нового пользователя: три экрана
function onboard(save) {
  // [значок, два маленьких рядом, заголовок, текст, кнопка-действие, что она делает]
  const S = [["mail", "in", "disk", "Это ваш почтовый ящик", "Сколько места занято, сколько писем не прочитано, кто написал последним — всё на первом экране.", "", null],
    ["phone", "lock", "laptop", "Подключите телефон", "Во вкладке «Настройка» — по шагам для iPhone, Android и компьютера. Для телефона лучше отдельный пароль: если он потеряется, отключите только его.", "Открыть настройку", () => go("setup")],
    ["bell", "mail", "zap", "Новые письма — в MAX", "Бот пришлёт уведомление о каждом письме: от кого, тема и начало текста.", "Включить уведомления",
      async () => { const b = (await call("my")).box; if (!b.watch) await call("mywatch"); toast("Новые письма будут приходить в MAX"); if (TAB === "my") vMy(); }],
    ["pen", "reply", "clip", "Пишите письма прямо здесь", "Новое письмо, ответ, пересылка, вложения и папки — не выходя из MAX.", "Написать письмо", () => compose()]];
  if (ME && ME.web) S.splice(2, 1);
  let k = 0;
  const m = document.createElement("div"); m.className = "onb";
  const done = () => { m.remove(); if (save) { PREF.onb = 1; savePrefs(); } };
  const draw = () => {
    const x = S[k];
    m.innerHTML = '<button class="onsk" id="osk">Пропустить</button><div class="onc"><div class="onill"><div class="eic big">' + ic(x[0]) + '</div><i class="b1">' + ic(x[1]) + '</i><i class="b2">' + ic(x[2]) + "</i></div><h2>" + x[3] + '</h2><p class="muted">' + x[4] + '</p><div class="dots">' +
      S.map((_, i) => "<i" + (i === k ? ' class="on"' : "") + "></i>").join("") + '</div><button class="wide" id="onx">' + (k < S.length - 1 ? "Далее" : "Готово") + "</button>" +
      (x[5] && !PREVIEW ? '<button class="act2" id="ona">' + x[5] + "</button>" : "") + "</div>";
    m.querySelector("#osk").onclick = done;
    m.querySelector("#onx").onclick = () => { hap("s"); if (k < S.length - 1) { k++; draw(); } else done(); };
    const a = m.querySelector("#ona");
    if (a) a.onclick = () => { hap("s"); done(); Promise.resolve().then(x[6]).catch(fail); };
  };
  draw(); document.body.appendChild(m);
}
// QR-код ссылки-приглашения
async function qrSheet(link) {
  let r;
  try { r = await call("adm_qr", { text: link }); } catch (x) { return fail(x); }
  const svg = String(r.svg || ""), i = svg.indexOf("<svg");
  const m = sheet("<h3>" + ic("qr") + " QR-код приглашения</h3><p class=\"muted\">Пользователь наводит камеру телефона — откроется бот MAX, и ящик создастся сразу. Можно распечатать или показать с экрана.</p>" +
    '<div class="qr">' + (i >= 0 ? svg.slice(i) : "") + '</div><div class="link" style="text-align:center">' + e(link) + '</div><div class="btns"><button id="c1">' + ic("copy") + 'Копировать ссылку</button><button class="sec" id="s1">' + ic("share") + "Поделиться</button></div>");
  m.querySelector("#c1").onclick = () => copyText(link, "Ссылка скопирована");
  m.querySelector("#s1").onclick = () => share("Почтовый ящик на " + ME.host + ": откройте ссылку в MAX, бот создаст ящик.", link);
}
const dur = (sec) => { sec = Math.max(0, Math.floor(sec)); const d = Math.floor(sec / 86400), hh = Math.floor((sec % 86400) / 3600), mm = Math.floor((sec % 3600) / 60); return d ? d + " дн." + (hh ? " " + hh + " ч" : "") : hh ? hh + " ч " + mm + " мин" : mm + " мин"; };
// Полоска хода для действий, которые идут дольше секунды
const QUIET = ["adm_users", "myqr", "reglinkchk", "regmeta", "regcheck", "regsug", "me", "dash", "adm_health", "adm_events", "boxes", "adm_users", "my", "box", "adm_jobst", "my_more", "box_more", "myfolders", "mymails"];
const BUSYTXT = { adm_regok: "Создаю ящик…", adm_pass: "Меняю пароль…", mypass: "Меняю пароль…", myapp: "Создаю пароль для телефона…", adm_invadd: "Создаю приглашение…", adm_send: "Сохраняю…", profile: "Готовлю профиль…", adm_boxadd: "Создаю ящик…", mysig: "Сохраняю подпись…", adm_regmode: "Сохраняю…", mymail: "Открываю письмо…", mymailact: "Секунду…", regdo: "Создаю ящик…", reglink: "Проверяю…", myclean: "Удаляю письма…", myappdel: "Отключаю устройство…", mynotme: "Меняю пароль…", myask: "Отправляю…", myqr: "Готовлю QR-код…", mywprefs: "Сохраняю…" };
const JOBTXT = { health: "Запускаю проверку…", testsend: "Отправляю тестовое письмо…", testru: "Проверяю Яндекс и Mail.ru…", backup: "Запускаю бэкап…", synccerts: "Передаю сертификаты…", sslrenew: "Продлеваю сертификат…", update: "Запускаю обновление…", selfupdate: "Запускаю обновление JS Mail…" };
let BUSYN = 0;
function busyOn(action, args) {
  if (QUIET.includes(action)) return null;
  const txt = action === "adm_job" ? JOBTXT[args.job] : action === "adm_mb" ? ({ copy: "Запускаю копирование…", app_add: "Создаю пароль…", log: "Читаю журнал…", sig: "Сохраняю подпись…", folders: "" }[args.op] || "Секунду…") : BUSYTXT[action];
  const st = { shown: false };
  st.tm = setTimeout(() => {
    st.shown = true; BUSYN++;
    let b = $("#busy"); if (!b) { b = document.createElement("div"); b.id = "busy"; document.body.appendChild(b); }
    b.innerHTML = "<span>" + e(txt || "Секунду…") + "</span><i></i>"; b.classList.add("on");
  }, 600);
  return st;
}
function busyOff(st) { if (!st) return; clearTimeout(st.tm); if (st.shown && --BUSYN <= 0) { BUSYN = 0; const b = $("#busy"); if (b) b.classList.remove("on"); } }
// «Потяните вниз, чтобы обновить»
(function () {
  // В MAX (Android) система забирает жест у страницы и шлёт touchcancel — поэтому тянем сами:
  // touchmove не пассивный и гасит прокрутку, пока тянем вниз от самого верха; отмена = отпускание
  let y0 = null, dy = 0, busy = false, pg = null, buzz = false;
  const ind = document.createElement("div"); ind.id = "ptr";
  ind.innerHTML = '<span class="pi">' + ic("refresh") + '</span><span class="pt">Потяните, чтобы обновить</span>'; document.body.appendChild(ind);
  const pi = ind.querySelector(".pi"), pt = ind.querySelector(".pt");
  const top = () => { const a = document.querySelectorAll(".page"); return a.length ? a[a.length - 1] : null; };
  const scTop = () => (pg ? pg.scrollTop : Math.max(window.scrollY, document.documentElement.scrollTop, document.body.scrollTop));
  const hide = () => { ind.classList.remove("on", "spin", "ready"); ind.style.transform = ""; };
  document.addEventListener("touchstart", (ev) => {
    if (busy || ev.touches.length > 1) { y0 = null; return; }
    pg = BACK.length ? top() : null;
    const ok = pg ? !!pg.refresh && !document.querySelector(".modal") : !BACK.length && TAB && !document.querySelector(".modal");
    y0 = ok && scTop() <= 0 ? ev.touches[0].clientY : null; dy = 0; buzz = false;
  }, { passive: true });
  document.addEventListener("touchmove", (ev) => {
    if (y0 === null) return;
    dy = ev.touches[0].clientY - y0;
    if (dy <= 0 || scTop() > 0) { if (dy < -10) y0 = null; hide(); return; }
    if (ev.cancelable) ev.preventDefault();
    const k = Math.min(dy, 140) * 0.6;
    ind.classList.add("on"); ind.classList.toggle("ready", dy > 80);
    ind.style.transform = "translate(-50%," + (k - 64) + "px)";
    pi.style.transform = "rotate(" + Math.round(dy * 2.4) + "deg)";
    pt.textContent = dy > 80 ? "Отпустите — обновлю" : "Потяните, чтобы обновить";
    if (dy > 80 && !buzz) { buzz = true; hap("s"); }
  }, { passive: false });
  const end = () => {
    if (y0 === null) return;
    const go2 = dy > 80; y0 = null;
    if (!go2) return hide();
    busy = true; hap("i", "medium");
    ind.classList.add("spin"); ind.style.transform = "translate(-50%,14px)"; pi.style.transform = ""; pt.textContent = "Обновляю…";
    Promise.resolve().then(() => (pg ? pg.refresh() : go(TAB))).catch(() => {}).finally(() => setTimeout(() => { busy = false; hide(); }, 350));
  };
  document.addEventListener("touchend", end);
  document.addEventListener("touchcancel", end);
  // «Обновлено в …» внизу экрана — по нажатию тоже обновляет
  document.addEventListener("click", (ev) => { const u = ev.target.closest(".upd"); if (u && TAB && !busy) { hap("s"); u.classList.add("spin"); go(TAB); } });
})();
// Смахнуть влево-вправо — соседняя вкладка
(function () {
  let x0 = null, y0 = 0, t0 = 0;
  const skip = (el) => !!el.closest(".seg,.swc,svg,input,textarea,select,.chips,.accs,.modal,.page,.tabs,.mcard,.tiles,[data-noswipe]");
  document.addEventListener("touchstart", (ev) => {
    const t = ev.touches[0];
    x0 = BACK.length || !TAB || ev.touches.length > 1 || wide() || t.clientX < 24 || t.clientX > window.innerWidth - 24 || skip(ev.target) ? null : t.clientX;
    y0 = t.clientY; t0 = Date.now();
  }, { passive: true });
  document.addEventListener("touchend", (ev) => {
    if (x0 === null) return;
    const t = ev.changedTouches[0], dx = t.clientX - x0, dy = t.clientY - y0; x0 = null;
    if (Date.now() - t0 > 700 || Math.abs(dx) < 70 || Math.abs(dy) > Math.abs(dx) * 0.6) return;
    const order = [...document.querySelectorAll(".tabs button")].map((b) => b.dataset.t), i = order.indexOf(TAB) + (dx < 0 ? 1 : -1);
    if (i >= 0 && i < order.length) { hap("s"); go(order[i]); }
  }, { passive: true });
})();
// Нижняя шторка с кнопкой назад к предыдущей
function subSheet(html, back) {
  const m = sheet(html);
  if (back) { const b = document.createElement("button"); b.className = "sec"; b.textContent = "← Назад"; b.onclick = () => { m.close(); back(); }; m.querySelector(".sheet > .btns:last-child").prepend(b); }
  return m;
}

// ---------- Задания на сервере: запуск и ход
const JOBN = { update: "Обновление контейнеров", selfupdate: "Обновление JS Mail", backup: "Бэкап", health: "Проверка сервера", testsend: "Тест доставки", testru: "Яндекс и Mail.ru", sslrenew: "Продление SSL", synccerts: "Сертификаты", rollback: "Откат контейнеров", install: "Применение настроек", ncapps: "Приложения Nextcloud" };
const JOBASK = { backup: "Сделать бэкап сейчас? Почта остановится примерно на минуту.",
  update: "Обновить контейнеры? Сначала делается бэкап, при сбое — автооткат. Почта и сайты будут недоступны несколько минут.",
  selfupdate: "Обновить JS Mail до новой версии? Панель перезапустится." };
async function runJob(job) {
  if (JOBASK[job] && !confirm(JOBASK[job])) return;
  const r = await call("adm_job", { job: job });
  toast(r.message || "Запущено");
  if (r.track) { if (TAB === "dash") vDash(); else go("dash"); }
}
let JOBT = null;
function jobHtml(j) {
  if (!j) return "";
  const el = Math.max(0, (j.end || j.now || 0) - j.t0), name = JOBN[j.act] || "Задание";
  const sec = (x) => (x < 60 ? x + " с" : Math.floor(x / 60) + " мин " + (x % 60) + " с");
  if (j.state === "queued" || j.state === "run") {
    const p = j.total ? Math.min(100, Math.round(((j.n - 0.5) * 100) / j.total)) : 0;
    return '<div class="jp"><div class="jt"><span>' + e(name) + '</span><span class="muted">' + sec(el) + "</span></div>" +
      '<div class="muted">' + (j.state === "queued" ? "Запускаю…" : j.total ? "Шаг " + j.n + " из " + j.total + (j.step ? ": " + e(j.step) : "") : e(j.step || "Выполняется…")) + "</div>" +
      '<div class="bar' + (j.total ? "" : " ind") + '"><i style="width:' + Math.max(4, p) + '%"></i></div>' + (j.offline ? '<div class="muted" style="margin-top:6px">Связь с сервером прервалась — службы перезапускаются, жду…</div>' : "") + "</div>";
  }
  if (j.state === "fail") return '<div class="jp fail"><div class="jt"><span>' + ic("x") + " " + e(name) + ' — ошибка</span></div><div class="muted">' + e(j.msg || "Подробности — в сообщении бота в MAX.") + "</div></div>";
  return '<div class="jp ok"><div class="jt"><span>' + ic("ok") + " " + e(name) + ' — готово</span><span class="muted">за ' + sec(el) + "</span></div>" +
    (j.act === "selfupdate" ? '<div class="btns"><button data-reload>' + ic("refresh") + "Перезапустить панель</button></div>" : "") + "</div>";
}
const jobLive = (j) => !!j && (j.state === "queued" || j.state === "run");
// Следим за заданием, пока открыт «Обзор»: ход — в карточке, итог — всплывашкой
function trackJob() {
  if (JOBT) return;
  let miss = 0, last = null;
  const t0 = Date.now();
  const tick = async () => {
    const box = $("#jobbox");
    if (TAB !== "dash" || !box || Date.now() - t0 > 3600e3) { JOBT = null; return; }
    let j;
    try { j = (await call("adm_jobst")).job; miss = 0; } catch (x) { miss++; j = last ? Object.assign({}, last, { offline: true }) : null; }
    const box2 = $("#jobbox");
    if (j && box2) { if (!j.offline) last = j; box2.innerHTML = jobHtml(j); bindJob(box2); }
    if (j && !jobLive(j)) {
      JOBT = null;
      if (j.state === "fail") toast((JOBN[j.act] || "Задание") + ": ошибка", true); else toast((JOBN[j.act] || "Задание") + " — готово");
      if (j.act === "update") setTimeout(() => { if (TAB === "dash") vDash(); }, 1500);
      return;
    }
    JOBT = setTimeout(tick, miss ? 6000 : 3000);
  };
  JOBT = setTimeout(tick, 1500);
}
function bindJob(root) { root.querySelectorAll("[data-reload]").forEach((b) => (b.onclick = () => location.reload())); }

// Быстрые действия: кнопка «+»
function quick() {
  const it = [["userp", "Новый ящик", "адрес, имя и квота — пароль сразу", newBox], ["ticket", "Приглашение", "ссылка или QR-код для пользователей", newInvite],
    ["check", "Проверить сервер", "итог придёт в MAX", () => runJob("health")], ["send", "Тест доставки", "письмо наружу и обратно", () => runJob("testsend")], ["globe", "Яндекс и Mail.ru", "примут ли письма, без отправки", () => runJob("testru")],
    ["cloud", "Бэкап сейчас", "почта остановится примерно на минуту", () => runJob("backup")]];
  const m = sheet('<h3>Быстрые действия</h3><div class="qa">' + it.map((x, i) => '<button data-q="' + i + '"><span class="tic">' + ic(x[0]) + "</span><span>" + x[1] + "<small>" + x[2] + "</small></span></button>").join("") + "</div>");
  m.querySelectorAll("[data-q]").forEach((b) => (b.onclick = () => { m.close(); Promise.resolve().then(it[Number(b.dataset.q)][3]).catch(fail); }));
}
function fab(on) {
  let b = $("#fab");
  if (!b) { b = document.createElement("button"); b.id = "fab"; b.className = "fab"; b.setAttribute("aria-label", "Быстрые действия"); b.innerHTML = ic("plus"); b.onclick = quick; document.body.appendChild(b); }
  b.hidden = !on;
}
// Текст бота (HTML MAX) → безопасный HTML: только b, i, u, s, code, pre и ссылки https
function botHtml(t) {
  const d = new DOMParser().parseFromString("<div>" + String(t || "") + "</div>", "text/html").body.firstChild, out = document.createElement("div");
  const walk = (src, dst) => src.childNodes.forEach((n) => {
    if (n.nodeType === 3) { dst.appendChild(document.createTextNode(n.textContent)); return; }
    if (n.nodeType !== 1) return;
    const tg = n.tagName.toLowerCase();
    let x = null;
    if (["b", "strong", "i", "em", "u", "s", "code", "pre"].includes(tg)) x = document.createElement(tg);
    else if (tg === "a" && /^https:\/\//.test(n.getAttribute("href") || "")) { x = document.createElement("a"); x.href = n.getAttribute("href"); }
    if (x) { walk(n, x); dst.appendChild(x); } else walk(n, dst);
  });
  if (d) walk(d, out);
  return out.innerHTML;
}
// Экран бота в мини-приложении: текст и кнопки как в MAX
function botPage(p, title) {
  const m = page('<div id="bpg">' + SK.card(4) + "</div>", title || "Управление");
  const box = m.querySelector("#bpg");
  let cur = p;
  const render = (r) => {
    const sc = r.scr;
    if (!sc) { box.innerHTML = '<div class="card">' + empty("check", r.note || "Готово", "Итог операции придёт в бот MAX.") + "</div>"; return; }
    const lines = String(sc.text || "").split("\n").filter((l) => !/━━━/.test(l));
    const head = lines.shift() || "";
    const rows = ((sc.attachments || [])[0] || { payload: { buttons: [] } }).payload.buttons || [];
    box.innerHTML = '<div class="card bscr"><div class="bsh">' + botHtml(head) + '</div><div class="bst">' + botHtml(lines.join("\n").replace(/^\n+/, "")) + "</div></div>" +
      (rows.length ? '<div class="bkb">' + rows.map((row) => '<div class="bkr">' + row.filter((b) => b.type !== "open_app").map((b) =>
        '<button class="' + (/^(⬅️|✖|🔄)/.test(b.text) ? "sec" : "") + '" data-bt="' + e(b.type) + '" data-bp="' + e(b.payload || b.url || "") + '">' + e(b.text) + "</button>").join("") + "</div>").join("") + "</div>" : "");
    box.querySelectorAll("[data-bp]").forEach((b) => (b.onclick = () => press(b.dataset.bt, b.dataset.bp)));
  };
  const ask = (w) => {
    box.innerHTML = '<div class="card bscr"><div class="bsh">✍️ <b>Жду ответ</b></div><div class="bst">' + e(w.prompt) + '</div><textarea id="bwt" rows="3" placeholder="Ваш ответ"></textarea><div class="btns"><button id="bws">' + ic("send") + 'Отправить</button><button class="sec" id="bwc">Отмена</button></div></div>';
    const tx = box.querySelector("#bwt"); setTimeout(() => tx.focus(), 200);
    box.querySelector("#bwc").onclick = () => run(cur);
    box.querySelector("#bws").onclick = async () => {
      const b = box.querySelector("#bws"); b.disabled = true;
      try { const r = await call("adm_botwait", { kind: w.kind, arg: w.arg, text: tx.value }); if (r.note) toast(r.note); render(r); } catch (x) { fail(x); b.disabled = false; }
    };
  };
  const press = (t, v) => {
    hap("s");
    if (t === "link") return openLink(v);
    if (/^u\//.test(v)) { m.close(); return go(ME.box ? "my" : "setup"); }
    run(v);
  };
  const run = async (v) => {
    try {
      const r = await call("adm_bot", { p: v });
      if (r.wait) return ask(r.wait);
      if (r.note) toast(r.note);
      if (r.scr) cur = v;
      if (r.scr || !box.querySelector(".bscr")) render(r);
      m.querySelector(".pgc").scrollTop = 0;
    } catch (x) { fail(x); }
  };
  m.refresh = () => run(cur);
  run(p);
  return m;
}
// Добавить почтовый домен
function domainAdd() {
  const m = sheet("<h3>" + ic("globe") + ' Новый почтовый домен</h3><p class="muted">Например, example.org. Сервер подключит домен к почте и пришлёт в бот MAX DNS-записи, которые нужно добавить у регистратора домена.</p><input id="dna" autocapitalize="off" autocomplete="off" spellcheck="false" placeholder="example.org"><div class="btns"><button class="big" id="dns">' + ic("plus") + "Добавить домен</button></div>");
  const i = m.querySelector("#dna"); setTimeout(() => i.focus(), 250);
  m.querySelector("#dns").onclick = async () => {
    const v = i.value.trim().toLowerCase().replace(/^@/, "");
    if (!/^[a-z0-9.-]+\.[a-z]{2,}$/.test(v)) return toast("Это не похоже на домен", true);
    const b = m.querySelector("#dns"); b.disabled = true;
    try { await call("adm_botwait", { kind: "domadd", arg: "", text: v }); m.close(); hap("n", "success"); toast("Добавляю " + v + " — DNS-записи придут в бот"); } catch (x) { fail(x); b.disabled = false; }
  };
}
// Выпадающие списки — в стиле приложения: кнопка и шторка с вариантами вместо системного окна.
// Один вариант — просто текст. Значение остаётся в скрытом <select>, код работает с ним как раньше.
function upSel(sel) {
  if (sel.dataset.up) return;
  sel.dataset.up = "1";
  const b = document.createElement("button");
  b.type = "button"; b.className = "fsel";
  const one = () => sel.options.length < 2;
  const lab = () => { const o = sel.options[sel.selectedIndex]; b.disabled = one(); b.classList.toggle("one", one()); b.innerHTML = "<span>" + e(o ? o.text : "—") + "</span>" + (one() ? "" : ic("chev", "dn")); };
  sel.hidden = true; sel.after(b); lab();
  sel.addEventListener("change", lab);
  b.onclick = () => {
    const m = sheet("<h3>" + e(sel.dataset.t || "Выберите") + '</h3><div class="fopts">' + [...sel.options].map((o, i) =>
      '<button type="button" class="' + (i === sel.selectedIndex ? "on" : "") + '" data-i="' + i + '"><span>' + e(o.text) + "</span>" + (i === sel.selectedIndex ? ic("check") : "") + "</button>").join("") + "</div>");
    m.querySelectorAll("[data-i]").forEach((x) => (x.onclick = () => { sel.selectedIndex = Number(x.dataset.i); sel.dispatchEvent(new Event("change", { bubbles: true })); hap("s"); m.close(); }));
  };
}
new MutationObserver(() => document.querySelectorAll("select:not([data-up])").forEach(upSel)).observe(document.documentElement, { childList: true, subtree: true });
// Выбор размера ящика: кнопки 1…100 ГБ, «без ограничения», «другое»; up — только больше этого
const QSTEPS = [1, 2, 5, 10, 20, 50, 100];
function qPicker(el, cur, used, up) {
  let v = cur;
  const steps = QSTEPS.filter((g) => !up || g > up).concat([0]), custom = !steps.includes(cur) && cur != null && !up;
  el.innerHTML = '<div class="chips qchips">' + steps.map((g) => '<button type="button" class="chip' + (!custom && g === cur ? " on" : "") + '" data-g="' + g + '">' + (g ? g + " ГБ" : "∞ Без ограничения") + "</button>").join("") +
    (up ? "" : '<button type="button" class="chip' + (custom ? " on" : "") + '" data-g="x">' + ic("pen") + "Другое</button>") + "</div>" +
    '<input type="number" class="qx" min="1" max="10000" inputmode="numeric" placeholder="Сколько ГБ"' + (custom ? ' value="' + cur + '"' : " hidden") + '><div class="qpv"></div>';
  const x = el.querySelector(".qx"), pv = el.querySelector(".qpv");
  const show = () => {
    if (used == null || !(v >= 0)) { pv.innerHTML = ""; return; }
    if (v === 0) { pv.innerHTML = '<div class="muted" style="margin-top:8px">Без ограничения — ящик может занять всё свободное место на сервере.</div>'; return; }
    const qb = v * 1073741824;
    pv.innerHTML = usage(used, qb) + (used > qb ? '<div class="qwarn">' + ic("x") + "Меньше, чем уже занято (" + fmtB(used) + "), — новые письма перестанут приходить, пока не освободится место.</div>" : "");
  };
  el.querySelectorAll("[data-g]").forEach((b) => (b.onclick = () => {
    el.querySelectorAll("[data-g]").forEach((c) => c.classList.toggle("on", c === b)); hap("s");
    if (b.dataset.g === "x") { x.hidden = false; x.focus(); x.oninput(); } else { x.hidden = true; v = Number(b.dataset.g); }
    show();
  }));
  x.oninput = () => { v = Math.floor(Number(x.value)); if (!(v >= 1 && v <= 10000)) v = NaN; show(); };
  if (up && !steps.includes(v)) v = NaN;
  show();
  return { val: () => v };
}
const qLabel = (g) => (g > 0 ? g + " ГБ" : "без ограничения");
// Одобрить заявку: новый ящик — с выбором размера
async function regApprove(b, after) {
  const id = b.dataset.ok;
  if (b.dataset.k !== "new") { b.disabled = true; try { const r = await call("adm_regok", { id: id }); toast(r.message || "Готово"); after(); } catch (x) { fail(x); b.disabled = false; } return; }
  let dq = 0;
  try { dq = (await call("adm_users")).reg.quota || 0; } catch (x) { /* размер по умолчанию — без ограничения */ }
  const m = sheet("<h3>" + ic("userp") + ' Создать ящик</h3><p class="muted">' + e(b.dataset.n || "") + " · <b>" + e(b.dataset.a || "") + '</b><br>Пароль бот пришлёт человеку сам.</p><div class="lbl">Размер ящика</div><div id="aqp"></div><div class="btns"><button class="big" id="aqs">' + ic("ok") + "Создать ящик</button></div>");
  const qp = qPicker(m.querySelector("#aqp"), dq, null);
  m.querySelector("#aqs").onclick = async () => {
    const q = qp.val(); if (!Number.isInteger(q)) return toast("Укажите размер в ГБ", true);
    const s2 = m.querySelector("#aqs"); s2.disabled = true;
    try { const r = await call("adm_regok", { id: id, q: q }); m.close(); hap("n", "success"); toast(r.message || "Готово"); after(); } catch (x) { fail(x); s2.disabled = false; }
  };
}
// Пользователь: попросить больше места
function quotaReq(d) {
  const cur = Math.round(d.q / 1073741824);
  const m = sheet("<h3>" + ic("disk") + ' Больше места</h3><p class="muted">Сейчас: ' + qLabel(cur) + ", занято " + fmtB(d.used) + '. Сколько нужно? Администратор получит запрос, а ответ придёт в бот.</p><div id="rqp"></div><div class="btns"><button class="big" id="rqs">' + ic("send") + "Отправить запрос</button></div>");
  const qp = qPicker(m.querySelector("#rqp"), null, d.used, cur || 0);
  m.querySelector("#rqs").onclick = async () => {
    const q = qp.val(); if (!Number.isInteger(q)) return toast("Выберите размер", true);
    const b = m.querySelector("#rqs"); b.disabled = true;
    try { await call("myquotareq", { gb: q }); m.close(); hap("n", "success"); toast("Запрос отправлен — ответ придёт в бот"); } catch (x) { fail(x); b.disabled = false; }
  };
}
// Новый ящик прямо из панели
async function newBox() {
  const d = await call("boxes");
  if (!d.domains.length) return toast("Сначала подключите почтовый домен", true);
  const m = sheet("<h3>" + ic("userp") + " Новый ящик</h3>" +
    '<div class="lbl">Адрес</div><div class="addr"><input id="nl" placeholder="ivan" autocapitalize="off" autocomplete="off" spellcheck="false"><span>@</span><select id="nd" data-t="Домен">' + d.domains.map((x) => "<option>" + e(x) + "</option>").join("") + "</select></div>" +
    '<div class="lbl">Имя владельца</div><input id="nn" placeholder="Иван Петров" autocomplete="off">' +
    '<div class="lbl">Размер ящика</div><div id="nqp"></div>' +
    '<div class="muted" style="margin-top:8px">Пароль сгенерируется сам и покажется один раз. Размер можно изменить потом.</div>' +
    '<div class="btns"><button id="nc">' + ic("plus") + "Создать ящик</button></div>");
  const nl = m.querySelector("#nl"), nqp = qPicker(m.querySelector("#nqp"), d.quota || 0, null);
  nl.addEventListener("input", () => {
    const v = nl.value; if (!v.includes("@")) return;
    const k = v.indexOf("@"), dd = v.slice(k + 1).toLowerCase(); nl.value = v.slice(0, k);
    const o = [...m.querySelectorAll("#nd option")].find((x) => x.value === dd); if (o) { m.querySelector("#nd").value = o.value; m.querySelector("#nd").dispatchEvent(new Event("change")); }
  });
  m.querySelector("#nc").onclick = async () => {
    const l = nl.value.trim().toLowerCase(), q = nqp.val();
    if (!/^[a-z0-9]([a-z0-9._-]*[a-z0-9])?$/.test(l)) return toast("Имя ящика: латиница, цифры, точка, дефис", true);
    if (!(q >= 0 && q <= 10000) || Math.floor(q) !== q) return toast("Квота — целое число ГБ", true);
    const b = m.querySelector("#nc"); b.disabled = true;
    try { const r = await call("adm_boxadd", { local: l, domain: m.querySelector("#nd").value, name: m.querySelector("#nn").value.trim(), q: q }); m.close(); boxCreated(r); }
    catch (x) { fail(x); b.disabled = false; }
  };
}
function boxCreated(r) {
  const txt = "Ваша почта на " + ME.host + "\nЛогин: " + r.addr + "\nПароль: " + r.password + "\nСервер: " + ME.host + " (IMAP 993 и SMTP 465, SSL)";
  const m = sheet("<h3>" + ic("ok") + " Ящик создан</h3>" + '<div class="muted">Логин</div><div class="secret">' + e(r.addr) + '</div><div class="muted">Пароль — показывается один раз</div><div class="secret">' + e(r.password) + "</div>" +
    '<div class="btns"><button id="c1">' + ic("copy") + 'Пароль</button><button class="sec" id="c2">' + ic("copy") + 'Всё вместе</button><button class="sec" id="s1">' + ic("share") + 'Поделиться</button><button class="sec" id="o1">' + ic("in") + "Открыть ящик</button></div>" +
    '<p class="muted">Передайте данные владельцу лично. Пароль потом можно сменить на странице ящика.</p>');
  m.querySelector("#c1").onclick = () => copyText(r.password, "Пароль скопирован");
  m.querySelector("#c2").onclick = () => copyText(txt);
  m.querySelector("#s1").onclick = () => share(txt);
  m.querySelector("#o1").onclick = () => { m.close(); boxSheet(r.addr); };
  if (TAB === "boxes") vBoxes();
}
// Приглашение: из «+» и из вкладки «Люди»
async function newInvite() {
  const d = await call("boxes");
  if (!d.domains.length) return toast("Сначала подключите почтовый домен", true);
  const m = sheet("<h3>" + ic("ticket") + ' Приглашение</h3><p class="muted">По ссылке пользователь откроет бота в MAX, и ящик создастся сразу, без вашего подтверждения.</p>' +
    '<div class="form"><div><label>Домен</label><select id="idom" data-t="Домен">' + d.domains.map((x) => "<option>" + e(x) + "</option>").join("") + "</select></div>" +
    '<div><label>Человек</label><input id="in" type="number" min="1" max="500" value="10"></div><div><label>Дней</label><input id="idy" type="number" min="1" max="90" value="7"></div></div>' +
    '<div class="btns"><button id="ia">' + ic("ticket") + "Создать</button></div>");
  m.querySelector("#ia").onclick = async () => {
    const b = m.querySelector("#ia"); b.disabled = true;
    try { const r = await call("adm_invadd", { domain: m.querySelector("#idom").value, n: Number(m.querySelector("#in").value), days: Number(m.querySelector("#idy").value) }); m.close(); invCreated(r); if (TAB === "people") vPeople(); }
    catch (x) { fail(x); b.disabled = false; }
  };
}
function invCreated(r) {
  const m = sheet("<h3>" + ic("ticket") + " Приглашение создано</h3>" + (r.link ? '<p class="muted">Отправьте ссылку пользователям: в MAX она откроет бота, и ящик создастся сразу.</p><div class="secret">' + e(r.link) + '</div><div class="btns"><button id="c1">' + ic("copy") + 'Копировать</button><button class="sec" id="s1">' + ic("share") + 'Поделиться</button><button class="sec" id="q1">' + ic("qr") + "QR-код</button></div>" : "<p>Код приглашения: <code>" + e(r.code) + "</code> — его можно прислать боту сообщением.</p>"));
  if (r.link) { m.querySelector("#q1").onclick = () => { m.close(); qrSheet(r.link); }; m.querySelector("#c1").onclick = () => copyText(r.link, "Ссылка скопирована"); m.querySelector("#s1").onclick = () => share("Почтовый ящик на " + ME.host + ": откройте ссылку в MAX, бот создаст ящик.", r.link); }
}
// Подпись к письмам
const sigRow = (sig) => '<div class="tg lnk" data-sig><span class="tl"><span class="tic">' + ic("pen") + '</span><span class="tt">Подпись<small>' + (sig ? "«" + e(sig.split("\n").filter(Boolean).slice(0, 2).join(" · ").slice(0, 48)) + "»" : "не задана") + "</small></span></span>" + ic("chev", "chev") + "</div>";
function sigSheet(cur, name, addr, save) {
  const tpl = "С уважением,\n" + (name || "Имя Фамилия") + "\n" + addr;
  const m = sheet("<h3>" + ic("pen") + " Подпись</h3>" + '<textarea id="sg" rows="5" placeholder="' + e(tpl) + '">' + e(cur || "") + "</textarea>" +
    '<div class="btns"><button id="sv">Сохранить</button>' + (cur ? "" : '<button class="sec" id="st">Шаблон</button>') + '<button class="sec" id="sc">' + ic("copy") + "Скопировать</button>" + (cur ? '<button class="sec" id="sd">' + ic("trash") + "Убрать</button>" : "") + "</div>" +
    '<p class="muted">Подпись хранится на почтовом сервере. В Thunderbird, Outlook и почте на телефоне подпись задаётся в самой программе — скопируйте её туда: Thunderbird — «Параметры учётной записи» → «Текст подписи»; iPhone — «Настройки» → «Почта» → «Подпись»; Android — настройки учётной записи → «Подпись».</p>');
  const ta = m.querySelector("#sg");
  const save2 = async (t) => { try { await save(t); toast(t ? "Подпись сохранена" : "Подпись убрана"); m.close(); } catch (x) { fail(x); } };
  m.querySelector("#sv").onclick = () => save2(ta.value.replace(/\s+$/, ""));
  m.querySelector("#sc").onclick = () => { const t = ta.value.trim(); if (!t) return toast("Подпись пустая", true); copyText(t, "Подпись скопирована"); };
  if (m.querySelector("#st")) m.querySelector("#st").onclick = () => { ta.value = tpl; ta.focus(); };
  if (m.querySelector("#sd")) m.querySelector("#sd").onclick = () => save2("");
}

// ---------- Обзор (администратор)
function greet() { const hr = new Date().getHours(), first = (ME.name || "").split(" ")[0]; return (hr < 5 ? "Доброй ночи" : hr < 12 ? "Доброе утро" : hr < 18 ? "Добрый день" : "Добрый вечер") + (first ? ", " + first : ""); }
async function vDash() {
  const [d, hl, evs] = await Promise.all([call("dash"), call("adm_health").catch(() => null), call("adm_events").catch(() => null)]);
  const rq = d.people && d.people.requests ? await call("adm_users").catch(() => null) : null;
  const SVCI = { NPM: ["globe", "сайты и сертификаты"], "Почта": ["mail", "приём и отправка писем"], Nextcloud: ["cloud", "облако и веб-почта"], Fail2ban: ["shield", "защита от подбора паролей"], "Бот MAX": ["bell", "уведомления и панель"] };
  const now = Date.now() / 1000;
  const svc = d.services.map((x) => { const m = SVCI[x.n] || ["server", ""]; return '<div class="svc' + (x.ok ? "" : " bad") + '"><div class="th"><span class="tic" style="--c:var(--' + (x.ok ? "ok" : "bad") + ')">' + ic(m[0]) + '</span><span class="dot' + (x.ok ? "" : " bad") + '"></span></div><b>' + e(x.n) + '</b><div class="muted">' + m[1] + '</div><div class="sv">' +
    (x.ok ? (x.since ? "работает " + dur(now - x.since) : "работает") : "остановлена") + (x.rs ? ' · <span style="color:var(--warn)">сбоев: ' + x.rs + "</span>" : "") + "</div></div>"; }).join("");
  const JOBL = { synccerts: ic("lock") + "Передать сертификаты", testsend: ic("send") + "Тест доставки", backup: ic("cloud") + "Бэкап сейчас", selfupdate: ic("up") + "Обновить JS Mail", update: ic("up") + "Обновить" };
  const dp = pct(d.disk.used, d.disk.total), mp = pct(d.mem.used, d.mem.total);
  const days = d.mail.days || [], last7 = days.slice(-7), today = days[days.length - 1] || { in: 0, out: 0, spam: 0 };
  let h = "", st;
  if (d.health.stale) st = ["warn", "↻", "После перезагрузки ещё не проверялось", "проверка запустится сама через пару минут"];
  else if (d.health.n === null) st = ["none", "?", "Проверка ещё не выполнялась", "нажмите «Проверить»"];
  else if (d.health.n === 0) st = ["ok", "✓", "Всё в порядке", "проверка " + ago(d.health.ts)];
  else st = ["bad", "!", d.health.n + " " + plural(d.health.n, "проблема", "проблемы", "проблем"), (d.health.cats || "") + " · " + ago(d.health.ts)];
  const mails = today.in + today.out;
  h += '<div class="greet">Сервер работает ' + e(d.uptime) + " · сегодня " + mails + " " + plural(mails, "письмо", "письма", "писем") + "</div>";
  h += '<div class="card st-' + st[0] + '" id="stcard" data-dk="st" style="cursor:pointer"><div class="status"><span class="ic">' + st[1] + "</span><div><b>" + e(st[2]) + '</b><div class="muted">' + e(st[3]) + "</div></div></div></div>";
  // Что сделать сегодня: самое важное из проверки, бэкапов, диска и обновлений
  const tH = [], todo = [];
  if (hl && hl.sections) for (const sc of hl.sections) for (const it of sc.items) tH.push({ i: SECI[sc.id] || "more", t: it.text, f: it.fix, sec: sc.id, job: it.job, box: it.box });
  if (!d.backup.conf) todo.push({ i: "cloud", t: "Бэкапы не настроены", f: "Если с сервером что-то случится, почту не вернуть. Настройте их в меню сервера: sudo js-mail → «Бэкапы»." });
  else if (d.backup.last && now - d.backup.last > 3 * 86400) todo.push({ i: "cloud", t: "Бэкап не делался " + Math.floor((now - d.backup.last) / 86400) + " дн.", f: "Сделайте его сейчас — почта остановится примерно на минуту.", job: "backup" });
  if (d.disk.days && d.disk.days < 30) todo.push({ i: "disk", t: "Место на диске закончится через ~" + d.disk.days + " дн.", f: "Удалите лишние письма и старые бэкапы или увеличьте диск." });
  if (d.newv) todo.push({ i: "refresh", t: "Вышла JS Mail " + d.newv, f: "У вас " + d.version + ". Можно обновить отсюда — итог придёт и в MAX.", job: "selfupdate" });
  // Проблемы проверки и прочие дела — через одно, чтобы в первые три попало разное
  const tO = todo.splice(0);
  while (tH.length || tO.length) { if (tH.length) todo.push(tH.shift()); if (tO.length) todo.push(tO.shift()); }
  if (todo.length)
    h += '<div class="card todo" data-dk="todo"><h2>' + ic("check") + " Что сделать сегодня</h2>" + todo.slice(0, 3).map((x, k) => '<div class="td"><span class="tic" style="--c:var(--' + (k ? "warn" : "bad") + ')">' + ic(x.i) + '</span><div class="t"><b>' + e(x.t) + '</b><div class="muted">' + e(x.f) + '</div><div class="act">' +
      (x.job ? '<button data-job="' + e(x.job) + '">' + (JOBL[x.job] || "Запустить") + "</button>" : "") + (x.box ? '<button data-box="' + e(x.box) + '">' + ic("in") + "Открыть ящик</button>" : "") + (x.sec ? '<button class="sec" data-show="' + e(x.sec) + '">Подробнее</button>' : "") + "</div></div></div>").join("") +
      (todo.length > 3 ? '<div class="muted" style="margin-top:4px">И ещё ' + (todo.length - 3) + " — в разделе «Проверка».</div>" : "") + "</div>";
  // Обновления контейнеров и ход последнего задания
  const upd = d.upd || [], j = d.job, jshow = !!j && (jobLive(j) || (j.end && j.now - j.end < 900 && ["update", "selfupdate", "backup", "rollback"].includes(j.act)));
  if (upd.length || jshow) {
    h += '<div class="card" id="updcard" data-dk="upd">' + (upd.length ? "<h2>" + ic("up") + " Доступны обновления</h2>" : "");
    for (const u of upd) {
      const nm = u.n.replace(" (почта)", "");
      const what = u.cur && u.new && u.cur !== u.new ? e(u.cur) + " → <b>" + e(u.new) + "</b>" : u.cur ? e(u.cur) + ": новая сборка" + (u.bd ? " от " + e(u.bd) : "") : "новая версия" + (u.bd ? " от " + e(u.bd) : "");
      h += '<div class="up"><span class="tic">' + ic(/Nextcloud/.test(u.n) ? "cloud" : /Nginx/.test(u.n) ? "globe" : "mail") + '</span><div class="t"><b>' + e(nm) + '</b><div class="muted">' + what + (u.ncv ? " · сейчас Nextcloud " + e(u.ncv) : "") + "</div></div></div>";
    }
    if (upd.length) h += '<div class="btns"><button data-job="update"' + (jobLive(j) ? " disabled" : "") + ">" + ic("up") + (upd.length > 1 ? "Обновить всё" : "Обновить") + '</button></div><div class="muted" style="margin-top:8px">' + (d.backup.conf ? "Сначала делается бэкап, при" : "Бэкапы не настроены — обновление пройдёт без страховочной копии. При") + " сбое — автооткат. Почта и сайты недоступны несколько минут.</div>";
    h += '<div id="jobbox">' + (jshow ? jobHtml(j) : "") + "</div></div>";
  }
  // Заявки — сразу с кнопками
  if (rq && rq.requests && rq.requests.length) {
    h += '<div class="card" id="rqcard" data-dk="rq"><div class="chead"><h2>' + ic("userp") + " Ждут решения: " + rq.requests.length + "</h2></div>";
    for (const r of rq.requests.slice(0, 3))
      h += '<div class="rq">' + avatar(r.name, r.addr) + '<div class="t"><b>' + e(r.name || "без имени") + '</b><div class="muted">' + (r.kind === "link" ? "привязать свой: " : "новый ящик: ") + e(r.addr) + " · " + ago(r.ts) + "</div>" +
        '<div class="act"><button data-ok="' + e(r.id) + '" data-k="' + e(r.kind) + '" data-n="' + e(r.name || "") + '" data-a="' + e(r.addr) + '">' + ic("ok") + (r.kind === "link" ? "Привязать" : "Создать") + '</button><button class="sec" data-no="' + e(r.id) + '">' + ic("x") + "Отклонить</button></div></div></div>";
    if (rq.requests.length > 3) h += '<div class="btns"><button class="sec" id="gp">Ещё ' + (rq.requests.length - 3) + " — во вкладке «Люди»</button></div>";
    h += "</div>";
  } else if (d.people && d.people.requests) h += '<div class="card" data-dk="rq"><div class="switch" style="border:0;padding:0"><span>' + ic("userp") + " <b>Ждут решения: " + d.people.requests + '</b></span><button id="gp">Открыть</button></div></div>';
  // Плитки: нажатие ведёт к подробностям
  const tile = (o) => '<div class="card tile" data-to="' + o.to + '"><div class="th"><span class="tl"><span class="tic" style="--c:' + o.c + '">' + ic(o.i) + '</span><span class="l">' + o.l + "</span></span>" + ic("chev", "chev") + "</div>" +
    '<div class="n"' + (typeof o.n === "number" ? ' data-n="' + o.n + '"' + (o.s ? ' data-s="' + o.s + '"' : "") : "") + (o.col ? ' style="color:' + o.col + '"' : "") + ">" + o.n + (o.s || "") + "</div>" + (o.x || "") + "</div>";
  h += '<div class="tiles" data-dk="tiles">' +
    tile({ to: "mailcard", i: "in", c: "var(--in)", l: "Принято сегодня", n: today.in, x: spark(last7.map((x) => x.in), "var(--in)") }) +
    tile({ to: "mailcard", i: "send", c: "var(--out)", l: "Отправлено", n: today.out, x: spark(last7.map((x) => x.out), "var(--out)") }) +
    tile({ to: "mailcard", i: "spam", c: "var(--spam)", l: "Спам", n: today.spam, x: spark(last7.map((x) => x.spam), "var(--spam)") }) +
    tile({ to: "diskcard", i: "disk", c: "var(--acc)", l: "Диск", n: dp, s: "%", x: spark((d.diskh || []).slice(-14).map((x) => x[1]), "var(--acc)", true) + '<div class="bar"><i class="' + barCls(dp) + '" style="width:' + dp + '%"></i></div><div class="muted" style="margin-top:4px">' + (d.disk.days ? "хватит на ~" + d.disk.days + " дн." : fmtB(d.disk.used) + " из " + fmtB(d.disk.total)) + "</div>" }) +
    tile({ to: "sec:mail", i: "clock", c: d.queue ? "var(--warn)" : "var(--ok)", l: "Очередь", n: d.queue, col: "var(--" + (d.queue ? "warn" : "ok") + ")", x: '<div class="muted">' + (d.queue ? "ждут отправки" : "все письма ушли") + "</div>" }) +
    tile({ to: "sec:ssl", i: "lock", c: "var(--acc2)", l: "SSL", n: d.ssl === null ? "—" : d.ssl, x: '<div class="muted">дней до продления</div>' }) +
    (d.sys ? tile({ to: "syscard", i: "cpu", c: cpuCol(d.sys.cpu), l: "Процессор", n: d.sys.cpu, s: "%", x: spark(d.sys.hist.slice(-36).map((x) => x[1]), cpuCol(d.sys.cpu)) + '<div class="bar"><i class="' + barCls(d.sys.cpu) + '" style="width:' + d.sys.cpu + '%"></i></div><div class="muted" style="margin-top:4px">нагрузка ' + d.sys.load[0].toFixed(2) + " · ядер " + d.sys.cores + "</div>" }) +
      tile({ to: "syscard", i: "gauge", c: cpuCol(mp), l: "Память", n: mp, s: "%", x: spark(d.sys.hist.slice(-36).map((x) => x[2]), cpuCol(mp)) + '<div class="bar"><i class="' + barCls(mp) + '" style="width:' + mp + '%"></i></div><div class="muted" style="margin-top:4px">' + fmtB(d.mem.used) + " из " + fmtB(d.mem.total) + "</div>" }) : "") + "</div>";
  // Безопасность за сутки
  const sc = d.sec;
  if (sc) {
    const sn = (n, l, c) => '<div class="sn"><b' + (c ? ' style="color:var(--' + c + ')"' : "") + ">" + n + "</b><span>" + l + "</span></div>";
    h += '<div class="card" id="seccard" data-dk="sec"><h2>' + ic("shield") + ' Безопасность <span class="muted" style="font-weight:400">· сутки</span></h2><div class="sns">' +
      sn(sc.ban, "заблокировано IP", sc.ban ? "warn" : "") + sn(sc.fail, "неудачных входов", sc.fail > 50 ? "bad" : sc.fail ? "warn" : "") + sn(sc.logins, "входов · " + sc.ips + " IP", "") + "</div>" +
      (sc.newl.length ? '<div class="muted" style="margin:8px 0 2px">Входы с нового места:</div>' + sc.newl.slice(0, 3).map((x) => '<div class="li" style="cursor:default"><span class="tic" style="--c:var(--warn)">' + ic("lock") + '</span><div class="t"><div class="a">' + e(x.a) + '</div><div class="muted">IP ' + e(x.ip) + (x.org ? " · " + e(x.org) : "") + " · " + ago(x.ts) + "</div></div></div>").join("")
        : '<div class="muted" style="margin-top:8px">Входов с новых мест не было' + (sc.blocked ? " · сейчас в блоке " + sc.blocked + " IP" : "") + ".</div>") +
      '<div class="btns"><button class="sec" data-bot="e/unban">' + ic("shield") + 'Блокировки</button><button class="sec" data-bot="e/logins">' + ic("lock") + "Входы за сутки</button></div></div>";
  }
  // Сроки: SSL, бэкап, обновления — зелёный, жёлтый, красный
  const dlr = (c, i, k, v) => '<div class="dlr"><span class="dot" style="background:var(--' + c + ')"></span>' + ic(i) + '<span class="k">' + k + '</span><span class="v" style="color:var(--' + (c === "ok" ? "ink" : c) + ')">' + v + "</span></div>";
  const ldays = (t) => (t ? (now - t) / 86400 : 1e9);
  h += '<div class="card" id="dlcard" data-dk="dl"><h2>' + ic("clock") + " Сроки</h2>" +
    dlr(d.ssl === null ? "mute" : d.ssl < 7 ? "bad" : d.ssl < 20 ? "warn" : "ok", "lock", "SSL-сертификат", d.ssl === null ? "нет данных" : "ещё " + d.ssl + " дн.") +
    dlr(!d.backup.conf ? "bad" : ldays(d.backup.last) < 1.5 ? "ok" : ldays(d.backup.last) < 3 ? "warn" : "bad", "cloud", "Последний бэкап", d.backup.conf ? (d.backup.last ? ago(d.backup.last) : "ещё не было") : "не настроен") +
    dlr((d.upd || []).length ? "warn" : !d.lupd || !d.lupd.cont ? "mute" : ldays(d.lupd.cont) < 45 ? "ok" : ldays(d.lupd.cont) < 120 ? "warn" : "bad", "up", "Обновление контейнеров",
      (d.lupd && d.lupd.cont ? ago(d.lupd.cont) : "не обновлялись отсюда") + ((d.upd || []).length ? " · есть новые" : "")) +
    dlr(d.newv ? "warn" : "ok", "server", "JS Mail " + e(d.version), d.newv ? "есть " + e(d.newv) : d.lupd && d.lupd.self ? "последняя · " + ago(d.lupd.self) : "последняя") + "</div>";
  // Последние события
  if (evs && evs.events) {
    const ev = evs.events.slice(0, 5);
    h += '<div class="card" id="evcard" data-dk="ev"><div class="chead"><h2>' + ic("list") + ' Последние события</h2><a href="#" id="evall">Все →</a></div>' +
      (ev.length ? ev.map((x) => '<div class="li" style="cursor:default"><span class="tic" style="--c:var(--' + (x.kind === "bad" ? "bad" : x.kind === "warn" ? "warn" : "acc") + ')">' + e(x.icon) + '</span><div class="t"><div class="a">' + e(x.title) + '</div><div class="muted">' + (x.sub ? e(x.sub) + " · " : "") + ago(x.ts) + "</div></div></div>").join("")
        : '<div class="muted">За три дня событий не было.</div>') + "</div>";
  }
  // Проверка по разделам
  h += '<div class="card" id="hcard" data-dk="check"><h2>Проверка</h2>';
  if (hl && hl.sections) {
    for (const sc of hl.sections) {
      const n = sc.items.length;
      h += '<div class="hsec"><div class="sech" data-sec="' + sc.id + '"><span class="tl"><span class="tic" style="--c:var(--' + (n ? "bad" : "acc") + ')">' + ic(SECI[sc.id] || "more") + "</span>" + e(sc.name) + '</span><span class="cnt ' + (n ? "bad" : "ok") + '">' + (n ? n + " ▾" : "✓") + "</span></div>";
      if (n) {
        h += '<div class="secb" data-secb="' + sc.id + '"' + (hl.sections.filter((x) => x.items.length)[0] === sc ? "" : " hidden") + ">";
        for (const it of sc.items) {
          h += '<div class="pi"><div class="pt">• ' + e(it.text) + '</div><div class="pf">' + e(it.fix) + "</div>";
          for (const r of it.rec || []) h += '<div class="rec"><div class="rn">' + e(r.name) + " · " + e(r.type) + '</div><div class="rv">' + e(r.val) + '</div><div class="act"><button class="sec" data-cp="' + e(r.val) + '">' + ic("copy") + 'Значение</button><button class="sec" data-cp="' + e(r.name) + '">Имя</button></div></div>';
          if (it.job) h += '<div class="act"><button data-job="' + e(it.job) + '">' + (JOBL[it.job] || "Запустить") + "</button></div>";
          if (it.box) h += '<div class="act"><button data-box="' + e(it.box) + '">' + ic("in") + "Открыть ящик</button></div>";
          h += "</div>";
        }
        h += "</div>";
      }
      h += "</div>";
    }
  } else if (d.health.problems && d.health.problems.length) h += d.health.problems.map((p) => '<div class="prob">• ' + e(p) + "</div>").join("");
  h += '<div class="btns"><button data-job="health">' + ic("refresh") + 'Проверить снова</button><button class="sec" data-job="testsend">' + ic("send") + 'Тест доставки</button><button class="sec" data-job="testru">' + ic("globe") + "Яндекс и Mail.ru</button>" + (d.backup.conf ? '<button class="sec" data-job="backup">' + ic("cloud") + "Бэкап</button>" : "") + "</div></div>";
  h += '<div class="card" data-dk="svc"><h2>Службы</h2><div class="svcs">' + svc + "</div></div>";
  h += '<div class="card" id="mailcard" data-dk="mail"><div class="chead"><h2>Почта по дням</h2><div class="mini"><button data-r="7">7 дней</button><button data-r="30">30 дней</button></div></div><div id="mc"></div><div class="row"><span class="k">В этом месяце</span><span class="v">принято ' + d.mail.month.in + " · отправлено " + d.mail.month.out + " · спам " + d.mail.month.spam + "</span></div>" +
    '<div class="row"><span class="k">Блокировок атак</span><span class="v">' + d.mail.month.ban + "</span></div></div>";
  h += '<div class="card" id="diskcard" data-dk="disk"><h2>Место на диске</h2>' + diskChart(d.diskh, d.disk.total, d.disk.days) + diskFc(d) + "</div>";
  h += '<div class="card" data-dk="ctl"><h2>Управление сервером</h2><div class="agrid">' + [["sec:mail", "mail", "Почта"], ["sec:guard", "shield", "Защита"], ["sec:net", "globe", "Сеть и DNS"], ["sec:backup", "cloud", "Бэкапы"],
    ["updates", "up", "Обновления"], ["sec:server", "server", "Сервер"], ["ssl", "lock", "SSL"], ["sec:notify", "bell", "Оповещения"], ["people", "userp", "Доступ"], ["status", "gauge", "Состояние"]]
    .map((x) => '<button data-bot="e/' + x[0] + '"><b>' + ic(x[1]) + "</b>" + x[2] + "</button>").join("") + '</div><div class="muted" style="margin-top:8px">Всё, что умеет бот, — здесь же: те же разделы и кнопки.</div></div>';
  const sy = d.sys;
  h += '<div class="card" id="syscard" data-dk="sys"><h2>Сервер</h2>' + (sy && sy.hist.length > 2 ? sysChart(sy.hist) : "") +
    (sy ? '<div class="row"><span class="k">Процессор</span><span class="v">' + sy.cpu + "% · нагрузка " + sy.load.map((x) => x.toFixed(2)).join(" ") + "</span></div>" +
      '<div class="row"><span class="k">Ядер</span><span class="v">' + sy.cores + (sy.load[0] > sy.cores ? ' · <b style="color:var(--bad)">перегружен</b>' : "") + "</span></div>" +
      (sy.temp !== null ? '<div class="row"><span class="k">Температура</span><span class="v"' + (sy.temp >= 80 ? ' style="color:var(--bad)"' : "") + ">" + sy.temp + " °C</span></div>" : "") : "") +
    '<div class="row"><span class="k">Память</span><span class="v">' + mp + "% · " + fmtB(d.mem.used) + " из " + fmtB(d.mem.total) + "</span></div>" +
    (sy && sy.swap.total ? '<div class="row"><span class="k">Подкачка (swap)</span><span class="v">' + fmtB(sy.swap.used) + " из " + fmtB(sy.swap.total) + "</span></div>" : "") +
    (sy ? '<div class="row"><span class="k">Контейнеры</span><span class="v">' + sy.cont.run + " из " + sy.cont.all + " работают</span></div>" : "") +
    '<div class="row"><span class="k">Бэкап</span><span class="v">' + (d.backup.conf ? ago(d.backup.last) : "не настроен") + "</span></div>" +
    '<div class="row"><span class="k">Работает</span><span class="v">' + e(d.uptime) + "</span></div>" +
    '<div class="row"><span class="k">JS Mail</span><span class="v">' + e(d.version) + (d.newv ? " → есть " + e(d.newv) : "") + "</span></div></div>";
  $("#main").innerHTML = h;
  if (TAB === "dash") $("#lt").textContent = greet();
  const M = $("#main");
  applyDash(M);
  setBadge(rq && rq.requests ? rq.requests.length : d.people ? d.people.requests : 0);
  if ($("#gp")) $("#gp").onclick = () => go("people");
  bindChart($("#mailcard"), d.mail.days);
  const openSec = (id) => { const b = M.querySelector('[data-secb="' + id + '"]'); if (b) b.hidden = false; return M.querySelector('[data-sec="' + id + '"]'); };
  M.querySelectorAll("[data-bot]").forEach((b) => (b.onclick = () => botPage(b.dataset.bot, b.textContent.trim())));
  M.querySelectorAll("[data-to]").forEach((t) => (t.onclick = () => { const to = t.dataset.to; if (to.startsWith("sec:")) { const x = openSec(to.slice(4)); jump(x ? x.closest(".card") : $("#hcard")); } else jump($("#" + to)); }));
  M.querySelectorAll("[data-show]").forEach((b) => (b.onclick = () => { const x = openSec(b.dataset.show); jump(x || $("#hcard")); }));
  // Карточка состояния ведёт к проблеме: первый раздел проверки с замечаниями
  if ($("#stcard")) $("#stcard").onclick = () => {
    if (st[0] === "none" || st[0] === "warn") { runJob("health").catch(fail); return; }
    const sb = hl && hl.sections ? hl.sections.find((x) => x.items.length) : null;
    const x = sb ? openSec(sb.id) : null;
    if ($("#hcard")) jump(x || $("#hcard")); else dashCfg();
  };
  if ($("#evall")) $("#evall").onclick = (ev) => { ev.preventDefault(); go("events"); };
  const ds = $("#diskcard svg.scr");
  if (ds && DISKXY.length) {
    const dt = (ts) => { const x = new Date(ts * 1000); return String(x.getDate()).padStart(2, "0") + "." + String(x.getMonth() + 1).padStart(2, "0"); };
    scrub(ds, (x) => { let b = 0; DISKXY.forEach((q, i) => { if (Math.abs(q[0] - x) < Math.abs(DISKXY[b][0] - x)) b = i; }); return b; }, DISKXY.length, (i) => {
      const q = DISKXY[i], c = ds.querySelector("#dcur"), dot = ds.querySelector("circle");
      c.setAttribute("x1", q[0]); c.setAttribute("x2", q[0]); c.setAttribute("opacity", "1");
      if (dot) { dot.setAttribute("cx", q[0]); dot.setAttribute("cy", q[1]); }
      $("#diskcard .cd").innerHTML = "<b>" + dt(DISKPTS[i][0]) + "</b>: занято <b>" + e(fmtB(DISKPTS[i][1])) + "</b>";
    });
  }
  M.querySelectorAll("[data-sec]").forEach((x) => (x.onclick = () => { const b = M.querySelector('[data-secb="' + x.dataset.sec + '"]'); if (b) { b.hidden = !b.hidden; hap("s"); } }));
  M.querySelectorAll("[data-cp]").forEach((b) => (b.onclick = () => copyText(b.dataset.cp)));
  M.querySelectorAll("[data-box]").forEach((b) => (b.onclick = () => boxSheet(b.dataset.box)));
  M.querySelectorAll("[data-ok]").forEach((b) => (b.onclick = () => regApprove(b, vDash)));
  M.querySelectorAll("[data-no]").forEach((b) => (b.onclick = async () => { if (!confirm("Отклонить заявку? Человеку придёт сообщение.")) return; b.disabled = true; try { await call("adm_regno", { id: b.dataset.no }); toast("Заявка отклонена"); vDash(); } catch (x) { fail(x); b.disabled = false; } }));
  M.querySelectorAll("[data-job]").forEach((b) => (b.onclick = async () => {
    b.disabled = true;
    try { await runJob(b.dataset.job); } catch (x) { fail(x); }
    b.disabled = false;
  }));
  bindJob(M);
  if (jobLive(j)) trackJob();
  countUp(M);
}

// ---------- События (администратор)
let EVF = "all";
async function vEvents() {
  const d = await call("adm_events");
  const flt = { all: () => true, bad: (x) => x.kind === "bad" || x.kind === "warn", login: (x) => x.icon === "🔐" };
  let h = '<div class="seg">' + [["all", "Все"], ["bad", "Проблемы"], ["login", "Входы"]].map(([k, t]) => '<button class="' + (k === EVF ? "on" : "") + '" data-f="' + k + '">' + t + "</button>").join("") + "</div>";
  const list = d.events.filter(flt[EVF]);
  if (!list.length) h += '<div class="card">' + (EVF === "bad" ? empty("check", "Проблем не было", "За три дня на сервере всё шло гладко.") : EVF === "login" ? empty("lock", "Входов не было", "За три дня в ящики никто не входил из новых мест.") : empty("clock", "Тихо", "За три дня ничего не произошло.")) + "</div>";
  const dayName = (ts) => { const a = new Date(ts * 1000), n = new Date(); const t0 = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime() / 1000;
    return ts >= t0 ? "Сегодня" : ts >= t0 - 86400 ? "Вчера" : String(a.getDate()).padStart(2, "0") + "." + String(a.getMonth() + 1).padStart(2, "0"); };
  let cur = "";
  for (const x of list) {
    const dn = dayName(x.ts);
    if (dn !== cur) { if (cur) h += "</div>"; h += '<div class="day">' + dn + '</div><div class="card">'; cur = dn; }
    h += '<div class="ev"' + (x.go ? ' data-go="' + e(x.go) + '" style="cursor:pointer"' : "") + '><span class="i ' + e(x.kind) + '">' + ic(EVI[x.icon] || "more") + '</span><div class="t"><div>' + e(x.title) + '</div><div class="muted">' + hhmm(new Date(x.ts * 1000)) + (x.sub ? " · " + e(x.sub) : "") + "</div></div>" + (x.go ? ic("chev", "chev") : "") + "</div>";
  }
  if (cur) h += "</div>";
  $("#main").innerHTML = h;
  $("#main").querySelectorAll("[data-f]").forEach((b) => (b.onclick = () => { EVF = b.dataset.f; hap("s"); vEvents(); }));
  $("#main").querySelectorAll("[data-go]").forEach((x) => (x.onclick = () => go(x.dataset.go)));
}

// ---------- Ящики (администратор)
async function vBoxes() {
  const d = await call("boxes");
  const touch = "ontouchstart" in window;
  let h = '<div class="card"><div class="chead"><h2>Ящики: ' + d.boxes.length + "</h2>" + (touch && d.boxes.length ? '<span class="muted">← смахните строку</span>' : "") + '</div><div class="list">';
  if (!d.boxes.length) h += empty("in", "Ящиков пока нет", "Создайте первый — пароль покажется сразу. Или откройте регистрацию во вкладке «Люди».", '<button id="nb0">' + ic("plus") + "Создать ящик</button>");
  for (const b of d.boxes) {
    const p = pct(b.used, b.q);
    h += '<div class="swr"><div class="swa"><button class="sa1" data-sp="' + e(b.a) + '">' + ic("key") + "Пароль</button>" +
      '<button class="' + (b.send ? "sa2" : "sa3") + '" data-ss="' + e(b.a) + '" data-on="' + (b.send ? 1 : 0) + '">' + ic(b.send ? "ban" : "send") + (b.send ? "Запрет" : "Разрешить") + "</button></div>" +
      '<div class="li swc" data-a="' + e(b.a) + '">' + avatar(b.name, b.a) + '<div class="t"><div class="a">' + e(b.a) + (b.send ? "" : ' <span class="pill bad">не отправляет</span>') + (b.user ? " " + MXI(b.user) : "") + "</div>" +
      (b.q > 0 ? '<div class="bar"><i class="' + barCls(p) + '" style="width:' + p + '%"></i></div>' : "") +
      '<div class="muted">' + fmtB(b.used) + (b.q > 0 ? " из " + fmtB(b.q) : "") + (b.name ? " · " + e(b.name) : "") + " · " + (seenBest(b.seen) ? "вход " + ago(seenBest(b.seen)[0]) : '<span style="color:var(--warn)">не заходил</span>') + "</div></div>" + ic("chev", "chev") + "</div></div>";
  }
  h += "</div>" + (d.boxes.length ? '<div class="btns"><button class="sec" id="nb1">' + ic("plus") + "Новый ящик</button></div>" : "") + "</div>";
  h += '<div class="card"><div class="chead"><h2>Почтовые домены: ' + d.domains.length + '</h2></div><div class="list">' +
    d.domains.map((x) => '<div class="li" data-dom="' + e(x) + '"><span class="tic">' + ic("globe") + '</span><div class="t"><div class="a">' + e(x) + '</div><div class="muted">' + d.boxes.filter((b) => b.a.endsWith("@" + x)).length + " ящ.</div></div>" + ic("chev", "chev") + "</div>").join("") +
    '</div><div class="btns"><button class="sec" id="dadd">' + ic("plus") + 'Добавить домен</button><button class="sec" data-bot2="e/domains">' + ic("list") + "Все домены</button><button class=\"sec\" data-bot2=\"job:dns\">" + ic("globe") + "DNS-записи</button></div></div>";
  $("#main").innerHTML = h;
  const M = $("#main");
  for (const id of ["#nb0", "#nb1"]) if ($(id)) $(id).onclick = () => newBox().catch(fail);
  $("#dadd").onclick = () => domainAdd();
  M.querySelectorAll("[data-bot2]").forEach((b) => (b.onclick = () => botPage(b.dataset.bot2, b.textContent.trim())));
  M.querySelectorAll("[data-dom]").forEach((x) => (x.onclick = () => botPage("e/domains", "Домены")));
  const cur = document.querySelector(".page[data-box]");
  if (cur) M.querySelectorAll("[data-a]").forEach((x) => x.classList.toggle("sel", x.dataset.a === cur.dataset.box));
  M.querySelectorAll("[data-a]").forEach((x) => (x.onclick = () => { if (x.dataset.open) return swClose(x); boxSheet(x.dataset.a); }));
  M.querySelectorAll("[data-sp]").forEach((x) => (x.onclick = async () => {
    const a = x.dataset.sp; if (!confirm("Задать " + a + " новый пароль? Старый перестанет работать.")) return;
    try { const r = await call("adm_pass", { addr: a }); secretSheet("Новый пароль ящика", a, r.password, "Старый пароль больше не работает."); } catch (y) { fail(y); }
  }));
  M.querySelectorAll("[data-ss]").forEach((x) => (x.onclick = async () => {
    const a = x.dataset.ss, on = x.dataset.on === "1";
    if (on && !confirm("Запретить отправку писем с " + a + "?")) return;
    try { await call("adm_send", { addr: a, on: !on }); toast(on ? "Отправка запрещена" : "Отправка разрешена"); vBoxes(); } catch (y) { fail(y); }
  }));
  bindSwipe(M);
}
const mbcall = (a, op, extra) => call("adm_mb", Object.assign({ addr: a, op: op }, extra || {}));
async function boxSheet(a, quiet) {
  let b;
  try { b = (await call("box", { addr: a })).box; } catch (x) { return fail(x); }
  const p = pct(b.used, b.q);
  const m = page('<div class="card"><div style="display:flex;gap:12px;align-items:center">' + avatar(b.name, b.a) + '<div style="min-width:0"><h3 style="margin:0;word-break:break-all">' + e(b.a) + '</h3><div class="muted">' + e(b.name || "") + (b.user ? ' <span class="mxu">' + MXI(b.user) + e(b.user) + "</span>" : "") + "</div></div></div>" +
    (b.q > 0 ? '<div class="bar"><i class="' + barCls(p) + '" style="width:' + p + '%"></i></div>' : "") +
    '<div class="muted" style="margin-top:4px">' + fmtB(b.used) + (b.q > 0 ? " из " + fmtB(b.q) + " (" + p + "%)" : " · без ограничения") + (b.unread !== null && b.unread !== undefined ? " · " + b.unread + " непрочитанных" : "") + "</div>" +
    '<div class="seen"><h2 style="font-size:15px;margin:12px 0 2px">' + ic("clock") + " Последний вход" + (seenBest(b.seen) ? ' <span class="muted" style="font-weight:400">· ' + ago(seenBest(b.seen)[0]) + "</span>" : "") + "</h2>" + seenHtml(b.seen) + "</div>" +
    '<div class="agrid">' +
    '<button data-x="pass"><b>' + ic("lock") + '</b>Пароль</button><button data-x="apps"><b>' + ic("key") + "</b>Приложения · " + b.napp + '</button><button data-x="alias"><b>' + ic("tag") + "</b>Псевдонимы</button>" +
    '<button data-x="quota"><b>' + ic("gauge") + '</b>Квота</button><button data-x="log"><b>' + ic("list") + '</b>Журнал</button><button data-x="copy"><b>' + ic("copy") + "</b>Копировать</button></div>" +
    '<div class="tgs">' + tgl("fwd", "Пересылка", b.fw ? e(b.fw) + ' · <a href="#" data-ed="fwd">изменить</a>' : "выключена", !!b.fw, "fwd") +
    tgl("vac", "Автоответ", b.vac ? 'включён · <a href="#" data-ed="vac">изменить</a>' : "выключен", !!b.vac, "sun") +
    tgl("send", "Отправка писем", b.send ? "разрешена" : "запрещена — ящик только принимает", !!b.send, "send") + sigRow(b.sig) + "</div>" +
    '<div class="row"><span class="k">Псевдонимы</span><span class="v">' + e(b.aliases || "нет") + "</span></div>" +
    '<div class="btns"><button class="sec" id="pvo">' + ic("eye") + "Открыть как пользователь</button></div></div>" +
    '<div id="bmore">' + SK.card(3) + SK.card(2) + "</div>", "Ящик", quiet);
  call("box_more", { addr: a }).then((d) => { const el = m.querySelector("#bmore"); if (el) { el.innerHTML = moreHtml(d, true); bindMore(el, d); } },
    (x) => { const el = m.querySelector("#bmore"); if (el) el.innerHTML = '<div class="card muted">Подробности не загрузились: ' + e(x.message) + "</div>"; });
  m.querySelector("#pvo").onclick = () => { m.close(); previewStart(a, b.user || b.name); };
  const again = () => { m.close(); boxSheet(a, true); };
  m.refresh = again;
  m.dataset.box = a;
  const mark = (on) => document.querySelectorAll("#main .li[data-a]").forEach((x) => x.classList.toggle("sel", on && x.dataset.a === a));
  mark(true); m.onclose = () => { if (!document.querySelector(".page[data-box]")) mark(false); };
  m.querySelector("[data-sig]").onclick = () => sigSheet(b.sig, b.name, a, async (t) => { await mbcall(a, "sig", { text: t }); again(); });
  const act = {
    pass: async () => { if (!confirm("Задать " + a + " новый пароль? Старый перестанет работать.")) return; const r = await call("adm_pass", { addr: a }); secretSheet("Новый пароль ящика", a, r.password, "Старый пароль больше не работает."); },
    send: async () => { if (b.send && !confirm("Запретить отправку писем с " + a + "?")) return; await call("adm_send", { addr: a, on: !b.send }); toast(b.send ? "Отправка запрещена" : "Отправка разрешена"); again(); if (TAB === "boxes") vBoxes(); },
    apps: async () => {
      const r = await mbcall(a, "apps");
      const s2 = subSheet("<h3>" + ic("key") + " Пароли приложений</h3><p class=\"muted\">Отдельный пароль для телефона или программы. Удалите — и с ним больше не войти, основной пароль не меняется.</p>" +
        (r.apps.length ? r.apps.map((x) => '<div class="row"><span>' + e(x.desc || "без названия") + '</span><button class="sec" data-del="' + x.n + '">🗑</button></div>').join("") : '<div class="muted">Пока нет.</div>') +
        '<input id="ad" placeholder="Для чего: Телефон Ивана" style="margin-top:10px"><div class="btns"><button id="aa"' + (r.apps.length >= 5 ? " disabled" : "") + ">" + ic("plus") + "Создать</button></div>", again);
      s2.querySelectorAll("[data-del]").forEach((x) => (x.onclick = async () => { if (!confirm("Удалить пароль?")) return; try { await mbcall(a, "app_del", { n: Number(x.dataset.del) }); toast("Удалён"); s2.close(); act.apps(); } catch (y) { fail(y); } }));
      s2.querySelector("#aa").onclick = async () => { try { const q = await mbcall(a, "app_add", { desc: s2.querySelector("#ad").value.trim() }); s2.close(); secretSheet("Пароль приложения", a, q.password, "Вставьте его в программу вместо основного пароля."); } catch (y) { fail(y); } };
    },
    alias: async () => {
     
      const list = (b.aliases || "").split(", ").filter(Boolean);
      const s2 = subSheet("<h3>" + ic("tag") + " Псевдонимы</h3><p class=\"muted\">Письма на эти адреса приходят в " + e(a) + ".</p>" +
        (list.length ? list.map((x) => '<div class="row"><span class="mono">' + e(x) + '</span><button class="sec" data-del="' + e(x) + '">✕</button></div>').join("") : '<div class="muted">Пока нет.</div>') +
        '<input id="al" placeholder="info или info@' + e(a.split("@")[1]) + '" style="margin-top:10px"><div class="btns"><button id="aa">' + ic("plus") + 'Добавить</button></div>', again);
      s2.querySelectorAll("[data-del]").forEach((x) => (x.onclick = async () => { try { const r = await mbcall(a, "alias_del", { alias: x.dataset.del }); toast(r.message || "Удалён"); s2.close(); again(); } catch (y) { fail(y); } }));
      s2.querySelector("#aa").onclick = async () => { const v = s2.querySelector("#al").value.trim(); if (!v) return toast("Укажите псевдоним", true); try { const r = await mbcall(a, "alias_add", { alias: v }); toast(r.message || "Добавлен"); s2.close(); again(); } catch (y) { fail(y); } };
    },
    fwd: async () => {
     
      const s2 = subSheet("<h3>" + ic("fwd") + " Пересылка</h3><input id=\"ft\" placeholder=\"адрес@пример.ру, через запятую\" value=\"" + e(b.fw) + '"><div class="muted" style="margin-top:6px">Копия письма остаётся в ящике.</div><div class="btns"><button id="fs">Сохранить</button>' + (b.fw ? '<button class="sec" id="fo">Выключить</button>' : "") + "</div>", again);
      s2.querySelector("#fs").onclick = async () => { const v = s2.querySelector("#ft").value.trim(); if (!v) return toast("Укажите адрес", true); try { await mbcall(a, "fwd", { to: v }); toast("Пересылка включена"); s2.close(); again(); } catch (y) { fail(y); } };
      if (s2.querySelector("#fo")) s2.querySelector("#fo").onclick = async () => { try { await mbcall(a, "fwd", { to: "off" }); toast("Пересылка выключена"); s2.close(); again(); } catch (y) { fail(y); } };
    },
    vac: async () => {
      const v = await mbcall(a, "vac_get");
      const s2 = subSheet("<h3>" + ic("sun") + " Автоответ</h3><textarea id=\"vt\" placeholder=\"Я в отпуске до 10 января…\">" + e(v.text) + '</textarea><div class="btns"><button id="vs">' + (v.on ? "Сохранить" : "Включить") + "</button>" + (v.on ? '<button class="sec" id="vo">Выключить</button>' : "") + "</div>", again);
      s2.querySelector("#vs").onclick = async () => { const t = s2.querySelector("#vt").value.trim(); if (!t) return toast("Напишите текст", true); try { await mbcall(a, "vac", { on: true, text: t }); toast("Автоответ включён"); s2.close(); again(); } catch (y) { fail(y); } };
      if (s2.querySelector("#vo")) s2.querySelector("#vo").onclick = async () => { try { await mbcall(a, "vac", { on: false }); toast("Автоответ выключен"); s2.close(); again(); } catch (y) { fail(y); } };
    },
    quota: async () => {
     
      const s2 = subSheet("<h3>" + ic("gauge") + " Размер ящика</h3><p class=\"muted\">Сейчас: " + (b.q > 0 ? fmtB(b.q) : "без ограничения") + ", занято " + fmtB(b.used) + '. Владельцу придёт сообщение в MAX.</p><div id="qgp"></div><div class="btns"><button id="qs">Сохранить</button></div>', again);
      const qp = qPicker(s2.querySelector("#qgp"), b.q > 0 ? Math.round(b.q / 1073741824) : 0, b.used);
      s2.querySelector("#qs").onclick = async () => { const q = qp.val(); if (!Number.isInteger(q)) return toast("Укажите размер в ГБ", true); try { const r = await mbcall(a, "quota", { gb: q }); toast(r.message || "Сохранено"); s2.close(); again(); if (TAB === "boxes") vBoxes(); } catch (y) { fail(y); } };
    },
    log: async () => {
      const r = await mbcall(a, "log");
      subSheet("<h3>" + ic("list") + " Журнал за 3 дня</h3><pre class=\"log\">" + e(r.text || "Писем не было.") + "</pre>", again);
    },
    copy: async () => {
      const all = (await call("boxes")).boxes.map((x) => x.a).filter((x) => x !== a);
      const s2 = subSheet("<h3>" + ic("copy") + " Скопировать письма</h3><p class=\"muted\">Все папки " + e(a) + ' (кроме «Корзины» и «Спама»). Повторный запуск докопирует новое без дублей.</p><label class="muted">Куда</label><select id="ct" data-t="Куда скопировать">' + all.map((x) => "<option>" + e(x) + "</option>").join("") +
        '</select><div class="seg" style="margin:10px 0 0"><button class="on" data-m="0">Копировать в папку «Из ' + e(a) + '»</button><button data-m="1">Перенести (удалить здесь)</button></div><div class="btns"><button id="cs">Начать</button></div>', again);
      let mv = false;
      s2.querySelectorAll("[data-m]").forEach((x) => (x.onclick = () => { mv = x.dataset.m === "1"; s2.querySelectorAll("[data-m]").forEach((y) => y.classList.toggle("on", y === x)); }));
      s2.querySelector("#cs").onclick = async () => { if (mv && !confirm("Перенести письма? Из " + a + " они удалятся.")) return; try { const r = await mbcall(a, "copy", { to: s2.querySelector("#ct").value, move: mv }); toast(r.message); s2.close(); } catch (y) { fail(y); } };
    },
  };
  m.querySelectorAll("[data-x]").forEach((x) => (x.onclick = async () => { x.disabled = true; try { await act[x.dataset.x](); } catch (y) { fail(y); } x.disabled = false; }));
  onTg(m, {
    fwd: async (on) => { if (on) { await act.fwd(); return false; } await mbcall(a, "fwd", { to: "off" }); toast("Пересылка выключена"); m.close(); again(); },
    vac: async (on) => { if (on) { await act.vac(); return false; } await mbcall(a, "vac", { on: false }); toast("Автоответ выключен"); m.close(); again(); },
    send: async (on) => { if (!on && !confirm("Запретить отправку писем с " + a + "?")) return false; await call("adm_send", { addr: a, on: on }); toast(on ? "Отправка разрешена" : "Отправка запрещена"); if (TAB === "boxes") vBoxes(); },
    ed_fwd: () => act.fwd(), ed_vac: () => act.vac(),
  });
}

// ---------- Люди: заявки, приглашения, пользователи MAX (администратор)
const fmtD = (ts) => { const d = new Date(ts * 1000); return String(d.getDate()).padStart(2, "0") + "." + String(d.getMonth() + 1).padStart(2, "0") + "." + d.getFullYear(); };
async function vPeople() {
  const d = await call("adm_users");
  setBadge(d.requests.length);
  const touch = "ontouchstart" in window;
  const RM = { open: ["Открытая", "Любой, кто найдёт бота в MAX, сразу получает ящик — один на человека, не больше " + d.reg.dmax + " в сутки" + (d.reg.mode === "open" ? " (сегодня: " + d.reg.today + ")" : "") + ". Привязка уже существующего ящика — всё равно по вашему подтверждению."],
    req: ["По заявкам", "Человек просит ящик в боте, вы создаёте или отклоняете — здесь и на «Обзоре»."], off: ["Закрыта", "Ящики через бота — только по приглашениям."] };
  const mode = d.reg.mode || (d.reg.on ? "req" : "off");
  let h = '<div id="pnews"></div><div class="card"><h2>Регистрация через бота</h2><div class="seg" style="margin-bottom:8px">' + ["open", "req", "off"].map((k) => '<button class="' + (k === mode ? "on" : "") + '" data-rm="' + k + '">' + RM[k][0] + "</button>").join("") + "</div>" +
    '<div class="muted"' + (mode === "open" ? ' style="color:var(--warn)"' : "") + ">" + e(RM[mode][1]) + "</div>" +
    '<div class="row tap" id="rwrow"><span class="k">Регистрация на сайте' + (d.reg.url ? '<div class="muted" style="font-size:12px">' + e(d.reg.url) + "</div>" : "") + '</span><span class="v">' + (d.reg.web ? "да" : "нет") + " " + ic("chev", "chev") + "</span></div>" +
    '<div class="row"><span class="k">Домены</span><span class="v">' + e(d.reg.domains.join(", ")) + "</span></div>" +
    '<div class="row tap" id="rqrow"><span class="k">Размер нового ящика</span><span class="v">' + qLabel(d.reg.quota) + " " + ic("chev", "chev") + "</span></div></div>";
  h += '<div class="card"><h2>Заявки' + (d.requests.length ? ": " + d.requests.length : "") + '</h2><div class="list">';
  if (!d.requests.length) h += empty("userp", "Заявок нет", "Когда кто-то попросит ящик в боте, заявка появится здесь и на «Обзоре».");
  for (const r of d.requests)
    h += '<div class="rq">' + avatar(r.name, r.addr) + '<div class="t"><b>' + e(r.name || "без имени") + '</b><div class="muted">' + (r.kind === "link" ? "привязать свой: " : "новый ящик: ") + e(r.addr) + " · " + ago(r.ts) + "</div>" +
      '<div class="act"><button data-ok="' + e(r.id) + '" data-k="' + e(r.kind) + '" data-n="' + e(r.name || "") + '" data-a="' + e(r.addr) + '">' + ic("ok") + (r.kind === "link" ? "Привязать" : "Создать") + '</button><button class="sec" data-no="' + e(r.id) + '">' + ic("x") + "Отклонить</button></div></div></div>";
  h += "</div></div>";
  h += '<div class="card"><h2>Приглашения</h2><div class="list">';
  if (!d.invites.length) h += empty("ticket", "Приглашений нет", "По приглашению ящик создаётся сразу, без вашего подтверждения. Создайте первое ниже.");
  for (const i of d.invites)
    h += '<div class="item" style="cursor:default"><div class="t"><span>@' + e(i.domain) + '</span><span class="muted">осталось ' + i.left + " · до " + fmtD(i.exp) + "</span></div>" +
      (i.link ? '<div class="link">' + e(i.link) + "</div>" : '<div class="muted">Код: <code>' + e(i.code) + "</code></div>") +
      '<div class="act">' + (i.link ? '<button data-cp="' + e(i.link) + '">' + ic("copy") + 'Копировать</button><button class="sec" data-sh="' + e(i.link) + '">' + ic("share") + "Поделиться</button>" : "") +
      (i.link ? '<button class="sec" data-qr="' + e(i.link) + '">' + ic("qr") + "QR-код</button>" : "") + '<button class="sec" data-del="' + e(i.code) + '">' + ic("trash") + "Удалить</button></div></div>";
  h += '</div><div class="form" id="invform"><div><label>Домен</label><select id="idom" data-t="Домен">' + d.domains.map((x) => "<option>" + e(x) + "</option>").join("") + "</select></div>" +
    '<div><label>Человек</label><input id="in" type="number" min="1" max="500" value="10"></div><div><label>Дней</label><input id="idy" type="number" min="1" max="90" value="7"></div></div>' +
    '<div class="btns"><button id="ia">' + ic("ticket") + "Создать приглашение</button></div></div>";
  h += '<div class="card"><div class="chead"><h2>Пользователи MAX' + (d.users.length ? ": " + d.users.length : "") + "</h2>" + (touch && d.users.length ? '<span class="muted">← смахните строку</span>' : "") + '</div><div class="list">';
  if (!d.users.length) h += empty("user", "Пока никого", "Люди появятся здесь, когда получат ящик через бота.");
  for (const u of d.users)
    h += '<div class="swr"><div class="swa"><button class="sa2" data-ul="' + e(u.uid) + '" data-un="' + e(u.name || u.addr) + '">' + ic("x") + "Отвязать</button></div>" +
      '<div class="li swc" data-uu="' + e(u.uid) + '" data-un="' + e(u.name || u.addr) + '" data-ua="' + e(u.addr) + '">' + avatar(u.name, u.addr) + '<div class="t"><div class="a">' + e(u.name || "без имени") + " " + MXI(u.name) + (u.watch ? ' <span class="pill">уведомления</span>' : "") + '</div><div class="muted">' + e(u.addr) + " · с " + fmtD(u.ts) + "</div></div>" + ic("chev", "chev") + "</div></div>";
  h += "</div></div>";
  $("#main").innerHTML = h;
  newsAdmin($("#pnews"));
  const M = $("#main"), busy = async (b, fn) => { b.disabled = true; try { await fn(); } catch (x) { fail(x); b.disabled = false; } };
  const unlink = (uid, name) => { if (confirm("Отвязать " + name + " от MAX? Сам ящик останется.")) call("adm_unlink", { uid: uid }).then(() => { toast("Отвязано"); vPeople(); }, fail); };
  M.querySelectorAll("[data-rm]").forEach((b) => (b.onclick = async () => {
    const k = b.dataset.rm; if (k === mode) return;
    if (k === "open" && !confirm("Открыть регистрацию для всех? Любой, кто найдёт бота в MAX, сможет сразу создать себе ящик.")) return;
    try { await call("adm_regmode", { mode: k }); hap("s"); toast(k === "open" ? "Открытая регистрация включена" : k === "req" ? "Регистрация по заявкам" : "Регистрация закрыта"); vPeople(); } catch (x) { fail(x); }
  }));
  M.querySelectorAll("[data-ok]").forEach((b) => (b.onclick = () => regApprove(b, vPeople)));
  if ($("#rwrow")) $("#rwrow").onclick = async () => {
    if (d.reg.web && !confirm("Выключить регистрацию на сайте? Вход на сайт по паролю останется.")) return;
    if (!d.reg.web && !confirm("Разрешить регистрацию на сайте? При открытой регистрации любой сможет создать ящик без MAX — не больше 3 с одного IP в сутки.")) return;
    try { const r = await call("adm_regweb"); hap("s"); toast(r.web ? "Регистрация на сайте включена" : "Регистрация на сайте выключена"); vPeople(); } catch (x) { fail(x); }
  };
  M.querySelector("#rqrow").onclick = () => {
    const m = sheet("<h3>" + ic("gauge") + ' Размер новых ящиков</h3><p class="muted">Такой размер получат ящики, созданные через бота: по заявке, приглашению или открытой регистрации. При одобрении заявки можно выбрать другой.</p><div id="rqq"></div><div class="btns"><button id="rqsv">Сохранить</button></div>');
    const qp = qPicker(m.querySelector("#rqq"), d.reg.quota || 0, null);
    m.querySelector("#rqsv").onclick = async () => { const q = qp.val(); if (!Number.isInteger(q)) return toast("Укажите размер в ГБ", true); try { const r = await call("adm_regquota", { gb: q }); m.close(); toast(r.message); vPeople(); } catch (x) { fail(x); } };
  };
  M.querySelectorAll("[data-no]").forEach((b) => (b.onclick = () => { if (confirm("Отклонить заявку? Человеку придёт сообщение.")) busy(b, async () => { await call("adm_regno", { id: b.dataset.no }); toast("Заявка отклонена"); vPeople(); }); }));
  M.querySelectorAll("[data-cp]").forEach((b) => (b.onclick = () => copyText(b.dataset.cp, "Ссылка скопирована")));
  M.querySelectorAll("[data-sh]").forEach((b) => (b.onclick = () => share("Почтовый ящик на " + ME.host + ": откройте ссылку в MAX, бот создаст ящик.", b.dataset.sh)));
  M.querySelectorAll("[data-del]").forEach((b) => (b.onclick = () => { if (confirm("Удалить приглашение? Ссылка перестанет работать.")) busy(b, async () => { await call("adm_invdel", { code: b.dataset.del }); toast("Приглашение удалено"); vPeople(); }); }));
  M.querySelectorAll("[data-ul]").forEach((b) => (b.onclick = () => unlink(b.dataset.ul, b.dataset.un)));
  M.querySelectorAll("[data-qr]").forEach((b) => (b.onclick = () => qrSheet(b.dataset.qr)));
  M.querySelectorAll("[data-uu]").forEach((x) => (x.onclick = () => {
    if (x.dataset.open) return swClose(x);
    const m = sheet('<div style="display:flex;gap:12px;align-items:center">' + avatar(x.dataset.un, x.dataset.ua) + '<div style="min-width:0"><h3 style="margin:0">' + e(x.dataset.un) + '</h3><div class="muted">' + e(x.dataset.ua) + '</div></div></div><p class="muted">Ящик привязан к MAX: человек управляет им через бота. Отвязка не удаляет ящик.</p><div class="btns"><button class="danger" id="uu">' + ic("x") + "Отвязать от MAX</button></div>");
    m.querySelector("#uu").onclick = () => { m.close(); unlink(x.dataset.uu, x.dataset.un); };
  }));
  $("#ia").onclick = () => busy($("#ia"), async () => {
    const r = await call("adm_invadd", { domain: $("#idom").value, n: Number($("#in").value), days: Number($("#idy").value) });
    invCreated(r);
    vPeople();
  });
  bindSwipe(M);
}
let UNREAD = 0;
function setUnread(n) { UNREAD = Math.max(0, Number(n) || 0); setBadge(UNREAD, "my"); }
function setBadge(n, t) {
  const b = document.querySelector('.tabs button[data-t="' + (t || "people") + '"]'); if (!b) return;
  let i = b.querySelector(".badge");
  if (!n) { if (i) i.remove(); return; }
  if (!i) { i = document.createElement("i"); i.className = "badge"; b.appendChild(i); }
  if (i.textContent !== String(n > 99 ? "99+" : n)) { i.textContent = n > 99 ? "99+" : n; i.classList.remove("bump"); void i.offsetWidth; i.classList.add("bump"); }
}

// ---------- Мой ящик
function myFwd(d) {
  const s2 = sheet("<h3>" + ic("fwd") + " Пересылка</h3><input id=\"ft\" placeholder=\"адрес@пример.ру, через запятую\" value=\"" + e(d.fw) + '"><div class="muted" style="margin-top:6px">Копия письма остаётся в ящике.</div><div class="btns"><button id="fs">Сохранить</button></div>');
  s2.querySelector("#fs").onclick = async () => { const t = s2.querySelector("#ft").value.trim(); if (!t) return toast("Укажите адрес", true); try { await call("myfwd", { to: t }); toast("Пересылка включена"); s2.close(); vMy(); } catch (x) { fail(x); } };
}
function myVac(d) {
  const s2 = sheet("<h3>" + ic("sun") + " Автоответ</h3><textarea id=\"vt\" placeholder=\"Я в отпуске до 10 января…\">" + e(d.vac.text) + '</textarea><div class="btns"><button id="vs">' + (d.vac.on ? "Сохранить" : "Включить") + "</button></div>");
  s2.querySelector("#vs").onclick = async () => { const t = s2.querySelector("#vt").value.trim(); if (!t) return toast("Напишите текст автоответа", true); try { await call("myvac", { on: true, text: t }); toast("Автоответ включён"); s2.close(); vMy(); } catch (x) { fail(x); } };
}
// Письма, папки, устройства — общие помощники экрана «Мой ящик»
const FNAME = { inbox: "Входящие", sent: "Отправленные", drafts: "Черновики", trash: "Корзина", junk: "Спам", archive: "Архив" };
const FICON = { inbox: "in", sent: "send", drafts: "pen", trash: "trash", junk: "spam", archive: "pkg" };
const fmtDT = (iso) => { const t = isoTs(iso); if (!t) return ""; const d = new Date(t * 1000), n = new Date(); const t0 = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime() / 1000;
  return (t >= t0 ? "сегодня" : t >= t0 - 86400 ? "вчера" : String(d.getDate()).padStart(2, "0") + "." + String(d.getMonth() + 1).padStart(2, "0") + (d.getFullYear() !== n.getFullYear() ? "." + d.getFullYear() : "")) + " " + hhmm(d); };
// HTML письма → обычный текст: разбор в «неживом» документе, ничего не загружается и не выполняется
function html2text(h) {
  try {
    const doc = new DOMParser().parseFromString(String(h || "").replace(/<(br|\/p|\/div|\/tr|\/h[1-6]|\/li|\/blockquote)\b[^>]*>/gi, "$&\n").replace(/<\/t[dh]>/gi, "$& "), "text/html");
    doc.querySelectorAll("script,style,head,title").forEach((x) => x.remove());
    return (doc.body ? doc.body.textContent : "").replace(/[ \t ]+\n/g, "\n").replace(/\n{3,}/g, "\n\n").trim();
  } catch (x) { return ""; }
}
const linkify = (t) => e(t).replace(/https?:\/\/[^\s<]+[^\s<.,;:!?)»"'\]]/g, (u) => '<a href="' + u + '" target="_blank" rel="noopener">' + u + "</a>");
// Одно письмо отдельным экраном; hk — что сделать со строкой списка: seen, unread, gone
const NOPV = "Это просмотр: письма пользователя не открываются — это его переписка";
const MACT = {
  junk: [["notspam", "in", "Не спам", "sec"], ["del", "trash", "Удалить навсегда", "danger"]],
  trash: [["restore", "in", "Восстановить", "sec"], ["del", "trash", "Удалить навсегда", "danger"]],
  sent: [["del", "trash", "Удалить", "sec"]], drafts: [["del", "trash", "Удалить", "sec"]],
  "": [["unread", "mail", "Непрочитанным", "sec"], ["spam", "spam", "Это спам", "sec"], ["del", "trash", "Удалить", "sec"]],
};
// «Имя <адрес>» → аватар, имя крупно, адрес мельче
function mWho(f, dsn) {
  const mm = /^(.*?)\s*<([^>]+)>$/.exec(f || ""), nm = mm ? mm[1] : f || "", ad = mm ? mm[2] : "";
  return '<div class="mwho">' + (dsn ? '<span class="av avd">!</span>' : avatar(nm || ad, ad || nm)) + '<div style="min-width:0"><b>' + e(nm || ad || "без отправителя") + "</b>" + (ad && nm ? '<div class="muted">' + e(ad) + "</div>" : "") + "</div></div>";
}
async function mailPage(id, hk) {
  if (PREVIEW) return toast(NOPV, true);
  hk = hk || {};
  let m;
  try { m = await call("mymail", { id: id }); } catch (x) { return fail(x); }
  if (hk.seen) hk.seen();
  const body = m.text && /\S/.test(m.text) ? m.text : html2text(m.html);
  const ds = m.dsn;
  const acts = (MACT[m.role] || MACT[""]).slice();
  if (!["junk", "trash", "drafts"].includes(m.role)) acts.splice(acts.length - 1, 0, ["move", "folder", "В папку", "sec"]);
  const self = (myBox() || "").toLowerCase();
  const others = (m.toe || []).concat(m.cce || []).filter((a) => a && a.toLowerCase() !== self && a.toLowerCase() !== (m.fe || "").toLowerCase());
  const canRe = !["drafts", "junk", "sent"].includes(m.role) && !!(m.rt || m.fe);
  const rbar = '<div class="rbar">' + (canRe ? '<button data-rp="re">' + ic("reply") + "Ответить</button>" + (others.length ? '<button data-rp="all">' + ic("rall") + "Ответить всем</button>" : "") : "") +
    (m.role !== "drafts" ? '<button data-rp="fwd">' + ic("share") + "Переслать</button>" : "") + "</div>";
  const pg = page((ds ? '<div class="card ' + (ds.temp ? "st-warn" : "st-bad") + '"><div class="status"><span class="ic">' + (ds.temp ? "…" : "!") + "</span><div><b>" + (ds.temp ? "Письмо пока не доставлено" : "Ваше письмо не доставлено") + '</b><div class="muted">' + e(ds.why) + "</div></div></div>" +
      (ds.rcpt && ds.rcpt.length ? '<div class="dsnr"><span class="k">Кому</span> ' + ds.rcpt.map(e).join(", ") + "</div>" : "") +
      (ds.line ? '<div class="dsnl">Ответ сервера: ' + e(ds.line) + "</div>" : "") + "</div>" : "") +
    '<div class="card"><h3 class="msubj">' + e(m.subj || "(без темы)") + "</h3>" +
    '<div class="mhd">' + mWho(m.from, ds) + (m.to ? '<div><span class="k">Кому</span> ' + e(m.to) + "</div>" : "") + (m.cc ? '<div><span class="k">Копия</span> ' + e(m.cc) + "</div>" : "") +
    '<div class="muted">' + e(fmtDT(m.ts)) + "</div></div>" +
    '<div class="mbody">' + (body ? linkify(body) : '<span class="muted">Текста нет — только вложения.</span>') + "</div>" +
    (m.trunc ? '<div class="muted" style="margin-top:10px">Письмо длинное — здесь его начало. Целиком — в почтовой программе.</div>' : "") +
    '<div class="btns mact">' + acts.map((a) => '<button class="' + a[3] + '" data-op="' + a[0] + '">' + ic(a[1]) + a[2] + "</button>").join("") + "</div></div>" +
    (m.att && m.att.length ? '<div class="card"><h2>' + ic("clip") + " Вложения: " + m.att.length + "</h2>" + m.att.map((a, i) => '<div class="li att" data-att="' + i + '"><span class="tic">' + ic(/image/.test(a.type) ? "eye" : "clip") + '</span><div class="t"><div class="a">' + e(a.name) + '</div><div class="muted">' + fmtB(a.size) + (a.size > 26214400 ? " · больше 25 МБ — только в почтовой программе" : " · нажмите, чтобы открыть") + "</div></div>" + ic("chev", "chev") + "</div>").join("") + "</div>" : "") +
    rbar, "Письмо");
  const body0 = body || "";
  const qhead = fmtDT(m.ts) + ", " + (m.from || "");
  pg.querySelectorAll("[data-rp]").forEach((b) => (b.onclick = () => {
    const k = b.dataset.rp, sj = m.subj || "";
    if (k === "fwd") return compose({ subj: (/^(fwd?|пересл)[:.]/i.test(sj) ? "" : "Fwd: ") + sj, fwd: id, natt: (m.att || []).length,
      text: "\n\n---------- Пересланное письмо ----------\nОт: " + (m.from || "") + "\nДата: " + fmtDT(m.ts) + "\nТема: " + sj + (m.to ? "\nКому: " + m.to : "") + "\n\n" + body0 });
    compose({ to: m.rt || m.fe, cc: k === "all" ? others.join(", ") : "", re: id, subj: (/^(re|ответ)[:.]/i.test(sj) ? "" : "Re: ") + sj,
      text: "\n\n" + qhead + " пишет:\n" + body0.split("\n").slice(0, 300).map((l) => "> " + l).join("\n") });
  }));
  pg.querySelectorAll("[data-att]").forEach((r) => (r.onclick = async () => {
    const a = m.att[Number(r.dataset.att)];
    if (a && a.size > 26214400) return toast("Файл больше 25 МБ — откройте его в почтовой программе", true);
    r.classList.add("busy");
    try { const x = await call("myatt", { id: id, n: Number(r.dataset.att) }); openLink(x.url); } catch (y) { fail(y); } finally { r.classList.remove("busy"); }
  }));
  pg.querySelectorAll("[data-op]").forEach((b) => (b.onclick = async () => {
    const op = b.dataset.op;
    if (op === "move") return moveSheet(id, () => { if (hk.gone) hk.gone(); pg.close(); });
    if (op === "del" && (m.role === "trash" || m.role === "junk") && !confirm("Удалить письмо насовсем? Вернуть его не получится.")) return;
    b.disabled = true;
    try {
      const r = await call("mymailact", { id: id, op: op });
      hap("s"); toast(r.message);
      if (r.gone) { if (hk.gone) hk.gone(); } else if (op === "unread" && hk.unread) hk.unread();
      pg.close();
    } catch (x) { fail(x); b.disabled = false; }
  }));
}
// Строка письма; to — показывать получателя (для «Отправленных» и «Черновиков»)
const mailAv = (x, to) => '<span class="avw">' + (x.dsn ? '<span class="av avd">!</span>' : avatar(to ? x.to : x.from, to ? x.to : x.from)) + '<span class="md"></span></span>';
const mailRow = (x, to) => '<div class="ml' + (x.seen ? "" : " new") + '" data-mid="' + e(x.id || "") + '">' + mailAv(x, to) + '<div class="t"><div class="mf"><span>' + (to ? "Кому: " + e(x.to || "—") + (x.more ? " и др." : "") : e(x.from || "без отправителя")) + '</span><span class="muted">' + ago(isoTs(x.ts)) + "</span></div>" +
  '<div class="ms">' + (x.dsn ? '<span class="dsn">не доставлено</span>' : "") + (x.att ? ic("pkg", "att") : "") + e(x.subj || "(без темы)") + "</div>" + (x.prev ? '<div class="mp">' + e(x.prev) + "</div>" : "") + "</div></div>";
// Письма по дням: «Сегодня», «Вчера», «На этой неделе», дальше — месяцы
const MON = ["Январь", "Февраль", "Март", "Апрель", "Май", "Июнь", "Июль", "Август", "Сентябрь", "Октябрь", "Ноябрь", "Декабрь"];
function dayGrp(iso) {
  const t = isoTs(iso); if (!t) return "Раньше";
  const d = new Date(t * 1000), n = new Date(), t0 = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime() / 1000;
  if (t >= t0) return "Сегодня";
  if (t >= t0 - 86400) return "Вчера";
  if (t >= t0 - 6 * 86400) return "На этой неделе";
  if (d.getFullYear() === n.getFullYear() && d.getMonth() === n.getMonth()) return "В этом месяце";
  return MON[d.getMonth()] + (d.getFullYear() !== n.getFullYear() ? " " + d.getFullYear() : "");
}
function mailRows(list, to, st) {
  st = st || { g: "" };
  return list.map((x) => { const g = dayGrp(x.ts); const hd = g !== st.g ? '<div class="mgrp">' + g + "</div>" : ""; st.g = g; return hd + mailRow(x, to); }).join("");
}
// Строка уходит плавно; пустой заголовок дня — вместе с ней
function rowOut(r, done) {
  r.style.height = r.offsetHeight + "px"; r.classList.add("out");
  setTimeout(() => {
    const p = r.previousElementSibling, n = r.nextElementSibling; r.remove();
    if (p && p.classList.contains("mgrp") && (!n || !n.classList.contains("ml"))) p.remove();
    if (done) done();
  }, 320);
}
function bindMails(root, onGone, role) {
  const inbox = role === "inbox";
  root.querySelectorAll("[data-mid]").forEach((r) => {
    if (!r.dataset.mid) return;
    const hk = {
      seen: () => { if (r.classList.contains("new")) { r.classList.remove("new"); if (inbox && !PREVIEW) setUnread(UNREAD - 1); } },
      unread: () => { if (!r.classList.contains("new")) { r.classList.add("new"); if (inbox && !PREVIEW) setUnread(UNREAD + 1); } },
      gone: () => rowOut(r, onGone),
    };
    // Долгое нажатие (или правая кнопка мыши) — меню действий
    let tm = 0, sx = 0, sy = 0, lp = false;
    const menu = () => { lp = true; hap("i", "medium"); r.classList.add("lp"); setTimeout(() => r.classList.remove("lp"), 260); mailMenu(r, role || "", hk); };
    r.addEventListener("pointerdown", (ev) => { lp = false; sx = ev.clientX; sy = ev.clientY; clearTimeout(tm); tm = setTimeout(menu, 480); });
    r.addEventListener("pointermove", (ev) => { if (Math.abs(ev.clientX - sx) > 8 || Math.abs(ev.clientY - sy) > 8) clearTimeout(tm); });
    for (const t of ["pointerup", "pointercancel", "pointerleave"]) r.addEventListener(t, () => clearTimeout(tm));
    r.addEventListener("contextmenu", (ev) => { ev.preventDefault(); clearTimeout(tm); if (!lp) menu(); });
    r.onclick = () => { if (lp) { lp = false; return; } mailPage(r.dataset.mid, hk); };
  });
}
function mailMenu(r, role, hk) {
  if (PREVIEW) return toast(NOPV, true);
  const isNew = r.classList.contains("new");
  const sj = r.querySelector(".ms"), fr = r.querySelector(".mf span");
  const it = [["open", "eye", "Открыть"]]
    .concat(role === "junk" || role === "trash" ? [] : [[isNew ? "read" : "unread", "mail", isNew ? "Прочитанным" : "Непрочитанным"]])
    .concat(["junk", "trash", "drafts"].includes(role) ? [] : [["move", "folder", "В папку…"]])
    .concat((MACT[role] || MACT[""]).filter((a) => a[0] !== "unread").map((a) => [a[0], a[1], a[2]]));
  const m = sheet('<div class="mmh"><b>' + e(fr ? fr.textContent : "") + '</b><div class="muted">' + e(sj ? sj.textContent : "") + '</div></div><div class="mmenu">' +
    it.map((x) => '<button class="' + (x[0] === "del" ? "dng" : "") + '" data-mo="' + x[0] + '">' + ic(x[1]) + x[2] + "</button>").join("") + "</div>");
  m.querySelectorAll("[data-mo]").forEach((b) => (b.onclick = async () => {
    const op = b.dataset.mo; m.close();
    if (op === "open") return mailPage(r.dataset.mid, hk);
    if (op === "move") return moveSheet(r.dataset.mid, () => hk.gone());
    if (op === "del" && (role === "trash" || role === "junk") && !confirm("Удалить письмо насовсем? Вернуть его не получится.")) return;
    try {
      const res = await call("mymailact", { id: r.dataset.mid, op: op });
      hap("s"); toast(res.message);
      if (res.gone) hk.gone(); else if (op === "unread") hk.unread(); else if (op === "read") hk.seen();
    } catch (x) { fail(x); }
  }));
}
// Новое письмо, ответ (re — id исходного) или пересылка (fwd — id; вложения перешлёт сервер)
function compose(o) {
  if (PREVIEW) return toast(NOPV, true);
  if (!myBox()) return toast("Сначала нужен почтовый ящик", true);
  o = o || {};
  const plain = !o.re && !o.fwd && !o.to;
  const DK = "jm_draft_" + myBox();
  let dr = null;
  if (plain) try { dr = JSON.parse(localStorage.getItem(DK) || "null"); } catch (x) { dr = null; }
  const pg = page('<div class="card cmp"><label class="cf"><span>Кому</span><input id="cto" inputmode="email" autocapitalize="off" autocomplete="email" spellcheck="false" placeholder="адрес@почта.ру, …"></label>' +
    '<label class="cf" id="ccw" hidden><span>Копия</span><input id="ccc" inputmode="email" autocapitalize="off" spellcheck="false" placeholder="ещё адреса через запятую"></label>' +
    '<button class="ccb" id="ccb">+ Копия</button>' +
    '<label class="cf"><span>Тема</span><input id="csj" maxlength="250" placeholder="О чём письмо"></label>' +
    '<textarea id="ctx" placeholder="Текст письма"></textarea>' +
    (o.natt ? '<div class="cmf">' + ic("clip") + "Вложения исходного письма (" + o.natt + ") уйдут вместе с ним</div>" : "") +
    '<div class="cmf">' + ic("mail") + "От: " + e(myBox()) + " · подпись добавится сама</div>" +
    '<div class="btns"><button class="big" id="csend">' + ic("send") + "Отправить</button></div></div>", o.re ? "Ответ" : o.fwd ? "Пересылка" : "Новое письмо");
  const T = pg.querySelector("#cto"), C = pg.querySelector("#ccc"), J = pg.querySelector("#csj"), X = pg.querySelector("#ctx"), B = pg.querySelector("#csend");
  const src = dr || o;
  T.value = src.to || ""; C.value = src.cc || ""; J.value = src.subj || ""; X.value = src.text || "";
  const showCc = () => { pg.querySelector("#ccw").hidden = false; pg.querySelector("#ccb").hidden = true; };
  if (C.value) showCc();
  pg.querySelector("#ccb").onclick = () => { showCc(); C.focus(); };
  const grow = () => { X.style.height = "auto"; X.style.height = Math.max(220, X.scrollHeight + 4) + "px"; };
  let tm = 0;
  const save = () => { if (!plain) return; clearTimeout(tm); tm = setTimeout(() => { try { localStorage.setItem(DK, JSON.stringify({ to: T.value, cc: C.value, subj: J.value, text: X.value })); } catch (x) { /* нет места */ } }, 400); };
  X.addEventListener("input", () => { grow(); save(); });
  for (const i of [T, C, J]) i.addEventListener("input", save);
  setTimeout(() => { grow(); if (!T.value) T.focus(); else { X.focus(); try { X.setSelectionRange(0, 0); } catch (x) { /* старый браузер */ } X.scrollTop = 0; } }, 320);
  if (dr && (dr.to || dr.text)) toast("Черновик восстановлен");
  B.onclick = async () => {
    if (!T.value.trim() && !C.value.trim()) { toast("Укажите, кому отправить", true); return T.focus(); }
    if (!J.value.trim() && !confirm("Отправить письмо без темы?")) return;
    B.disabled = true;
    try {
      const r = await call("mysend", { to: T.value, cc: C.value, subj: J.value, text: X.value, re: o.re || "", fwd: o.fwd || "" });
      if (plain) try { localStorage.removeItem(DK); } catch (x) { /* нет хранилища */ }
      clearTimeout(tm); pg.close(); hap("n", "success"); toast(r.message || "Письмо отправлено");
      if (TAB === "my") vMy();
    } catch (x) { fail(x); B.disabled = false; }
  };
}
// Название папки: новая или переименование
function folderName(title, val, cb) {
  const s = sheet("<h3>" + ic("folder") + " " + e(title) + '</h3><input id="fnm" maxlength="60" placeholder="Например: Работа, Счета, Семья"><div class="btns"><button id="fns">' + ic("check") + "Сохранить</button></div>");
  const i = s.querySelector("#fnm"), b = s.querySelector("#fns");
  i.value = val || "";
  setTimeout(() => i.focus(), 300);
  i.onkeydown = (ev) => { if (ev.key === "Enter") b.click(); };
  b.onclick = async () => {
    const v = i.value.trim(); if (!v) return toast("Введите название", true);
    b.disabled = true;
    try { await cb(v); s.close(); } catch (x) { fail(x); b.disabled = false; }
  };
}
// «В папку…»: выбрать, куда перенести письмо
async function moveSheet(id, done) {
  let fl;
  try { fl = (await call("myfolders")).folders.filter((x) => !["drafts", "sent", "junk", "trash"].includes(x.role)); } catch (x) { return fail(x); }
  const m = sheet("<h3>" + ic("folder") + ' В папку</h3><div class="list">' + fl.map((x) => '<div class="li" data-to="' + e(x.id) + '" data-tn="' + e(FNAME[x.role] || x.name) + '"><span class="tic">' + ic(FICON[x.role] || "folder") + '</span><div class="t"><div class="a">' + e(FNAME[x.role] || x.name) + '</div><div class="muted">' + x.total + " " + plural(x.total, "письмо", "письма", "писем") + "</div></div>" + ic("chev", "chev") + "</div>").join("") +
    '</div><div class="btns"><button class="sec" id="mvn">' + ic("plus") + "Новая папка</button></div>");
  const mv = async (to, nm) => {
    try { await call("mymailact", { id: id, op: "move", to: to }); m.close(); hap("s"); toast("Перенесено в «" + nm + "»"); if (done) done(); } catch (x) { fail(x); }
  };
  m.querySelectorAll("[data-to]").forEach((r) => (r.onclick = () => mv(r.dataset.to, r.dataset.tn)));
  m.querySelector("#mvn").onclick = () => folderName("Новая папка", "", async (v) => {
    await call("myfolder", { op: "add", name: v });
    const f = (await call("myfolders")).folders.find((x) => !x.role && x.name.toLowerCase() === v.toLowerCase());
    if (f) await mv(f.id, f.name); else m.close();
  });
}
// Почта по папкам, по 25 писем; fid — с какой папки начать (по умолчанию «Входящие»)
async function mailsPage(fid) {
  if (PREVIEW) return toast(NOPV, true);
  const m = page('<div class="seg" id="fseg">' + SK.chips(4) + '</div><div class="btns" style="margin:0 0 12px"><button class="big" id="mnew">' + ic("pen") + 'Написать письмо</button></div><div class="card" id="mlist">' + SK.mrows(6) + "</div>", "Почта");
  m.querySelector("#mnew").onclick = () => compose();
  const box = m.querySelector("#mlist"), seg = m.querySelector("#fseg");
  let FL = [], cur = fid || "", pos = 0, total = 0, gen = 0, st = { g: "" };
  try { FL = (await call("myfolders")).folders.filter((x) => !x.sub || x.total); } catch (x) { FL = []; }
  if (!cur) cur = (FL.find((x) => x.role === "inbox") || {}).id || "";
  const fo = () => FL.find((x) => x.id === cur) || { role: "inbox", name: "Inbox" };
  const head = () => {
    const f = fo(), h2 = box.querySelector("h2");
    h2.innerHTML = e(FNAME[f.role] || f.name) + ": " + total + (f.role === "trash" || f.role === "junk" ? ' <span class="muted" style="font-weight:400;font-size:12.5px">· удаляются насовсем</span>' : "") +
      (f.role ? "" : '<button class="fopt" aria-label="Папка">' + ic("more") + "</button>");
    const fb = h2.querySelector(".fopt");
    if (fb) fb.onclick = () => {
      const s = sheet('<div class="mmh"><b>' + ic("folder") + " " + e(f.name) + '</b><div class="muted">' + total + " " + plural(total, "письмо", "письма", "писем") + '</div></div><div class="mmenu"><button data-fo="ren">' + ic("pen") + 'Переименовать</button><button class="dng" data-fo="del">' + ic("trash") + "Удалить папку</button></div>");
      s.querySelector("[data-fo=ren]").onclick = () => { s.close(); folderName("Переименовать папку", f.name, async (v) => { const r = await call("myfolder", { op: "ren", id: f.id, name: v }); toast(r.message); m.refresh(); }); };
      s.querySelector("[data-fo=del]").onclick = async () => {
        if (!confirm("Удалить папку «" + f.name + "»?" + (total ? " " + total + " " + plural(total, "письмо перейдёт", "письма перейдут", "писем перейдут") + " в «Корзину»." : ""))) return;
        s.close();
        try { const r = await call("myfolder", { op: "del", id: f.id }); toast(r.message); cur = (FL.find((x) => x.role === "inbox") || {}).id || ""; m.refresh(); } catch (x) { fail(x); }
      };
    };
  };
  const more = async () => {
    const g = gen, f = fo();
    const r = await call("mymails", { pos: pos, box: cur });
    if (g !== gen) return;
    total = r.total;
    if (!pos) { box.innerHTML = "<h2></h2>"; head(); }
    const old = box.querySelector("#mm"); if (old) old.remove();
    if (!r.list.length && !pos) box.insertAdjacentHTML("beforeend", empty(FICON[f.role] || "in", "Писем нет", "В папке «" + (FNAME[f.role] || f.name) + "» пусто."));
    if (!pos) st = { g: "" };
    box.insertAdjacentHTML("beforeend", mailRows(r.list, f.role === "sent" || f.role === "drafts", st));
    pos += r.list.length;
    if (pos < total) { box.insertAdjacentHTML("beforeend", '<div class="btns" id="mm"><button class="sec">Показать ещё</button></div>'); box.querySelector("#mm button").onclick = () => more().catch(fail); }
    bindMails(box, () => { total--; pos--; head(); }, f.role);
  };
  const open = (id) => {
    cur = id; pos = 0; gen++;
    seg.querySelectorAll("[data-f]").forEach((b) => b.classList.toggle("on", b.dataset.f === cur));
    box.innerHTML = SK.mrows(6);
    more().catch((x) => { box.innerHTML = errBox(x.message); });
  };
  const chips = () => {
    seg.innerHTML = FL.map((x) => '<button data-f="' + e(x.id) + '" class="' + (x.id === cur ? "on" : "") + (x.role === "trash" || x.role === "junk" ? " mut" : "") + '">' + ic(FICON[x.role] || "folder") + e(FNAME[x.role] || x.name) + (x.unread && x.role !== "trash" ? ' <span class="cnt">' + x.unread + "</span>" : "") + "</button>").join("") +
      '<button data-nf="1" class="mut">' + ic("plus") + "Папка</button>";
    seg.querySelector("[data-nf]").onclick = () => folderName("Новая папка", "", async (v) => { const r = await call("myfolder", { op: "add", name: v }); toast(r.message); m.refresh(); });
    seg.querySelectorAll("[data-f]").forEach((b) => (b.onclick = () => { if (b.dataset.f !== cur) { hap("s"); open(b.dataset.f); } }));
    const on = seg.querySelector(".on"); if (on && on.scrollIntoView) on.scrollIntoView({ inline: "center", block: "nearest" });
    const ib = FL.find((x) => x.role === "inbox"); if (ib) setUnread(ib.unread);
  };
  if (FL.length) chips(); else seg.style.display = "none";
  m.refresh = async () => {
    try { FL = (await call("myfolders")).folders.filter((x) => !x.sub || x.total); if (FL.length) { seg.style.display = ""; chips(); } } catch (x) { /* список останется прежним */ }
    open(cur);
  };
  open(cur);
}
// Устройства: отдельный пароль на каждое
function addDevice(after) {
  const m = sheet("<h3>" + ic("phone") + ' Новое устройство</h3><p class="muted">Отдельный пароль для телефона или программы. Если устройство потеряется — удалите его пароль, основной менять не придётся.</p>' +
    '<input id="dv" placeholder="Например: iPhone, рабочий ноутбук" maxlength="60"><div class="btns"><button id="dva">' + ic("plus") + "Создать пароль</button></div>");
  m.querySelector("#dva").onclick = async () => {
    const b = m.querySelector("#dva"); b.disabled = true;
    try { const r = await call("myapp", { desc: m.querySelector("#dv").value.trim() }); m.close(); secretSheet("Пароль для устройства", myBox(), r.password, "Вставьте его в почтовую программу вместо основного пароля. Показывается один раз."); if (after) after(); }
    catch (x) { fail(x); b.disabled = false; }
  };
}
function askAdmin() {
  const m = sheet("<h3>" + ic("bell") + ' Написать администратору</h3><div class="chat" id="qch"></div><p class="muted">Опишите, что случилось: не приходит почта, не входит на телефоне, нужен ещё ящик… ' + (ME.web ? "Ответ появится здесь и придёт письмом на ваш ящик." : "Ответ придёт в MAX и появится здесь.") + '</p><textarea id="qt" rows="5" maxlength="1500" placeholder="Например: с утра не отправляются письма с телефона"></textarea><div class="btns"><button id="qs">' + ic("send") + "Отправить</button></div>");
  m.querySelector("#qs").onclick = async () => {
    const t = m.querySelector("#qt").value.trim(); if (!t) return toast("Напишите, что случилось", true);
    const b = m.querySelector("#qs"); b.disabled = true;
    try { await call("myask", { text: t }); m.close(); toast(ME.web ? "Отправлено — ответ появится здесь и придёт письмом" : "Отправлено — ответ придёт в MAX и появится здесь"); } catch (x) { fail(x); b.disabled = false; }
  };
  if (PREVIEW) return;
  call("mychat").then((r) => {
    const ms = (r && r.msgs) || [], c = m.querySelector("#qch");
    if (!ms.length || !c) return;
    c.innerHTML = ms.map((x) => '<div class="' + (x.f === "a" ? "ba" : "bu") + '"><div class="bt">' + e(x.t) + '</div><div class="bm">' + (x.f === "a" ? "Администратор · " : "") + ago(x.ts) + "</div></div>").join("");
    c.scrollTop = c.scrollHeight;
    const t = $("#mh small"); if (t) t.textContent = "задать вопрос";
    const n = $("#myans"); if (n) n.remove();
  }).catch(() => null);
}
// QR-код в шторке: kind — profile | android | vcard
async function qrShow(kind, title, text, extra) {
  let r;
  try { r = await call("myqr", { kind: kind }); } catch (x) { return fail(x); }
  const svg = String(r.svg || ""), i = svg.indexOf("<svg");
  const m = sheet("<h3>" + ic("qr") + " " + e(title) + '</h3><p class="muted">' + text + '</p><div class="qr">' + (i >= 0 ? svg.slice(i) : "") + "</div>" + (extra || ""));
  return { m: m, r: r };
}
// Настройки уведомлений о новых письмах
function wpSheet(wp, after) {
  wp = wp || { quiet: "", prev: true, from: "" };
  const Q = [["", "Нет"], ["22-7", "22–7"], ["23-8", "23–8"], ["0-9", "0–9"]];
  let q = Q.some((x) => x[0] === wp.quiet) ? wp.quiet : "";
  const m = sheet("<h3>" + ic("bell") + " Уведомления о письмах</h3>" +
    '<div class="lbl">Тихие часы — уведомления приходят без звука</div><div class="seg">' + Q.map((x) => '<button class="' + (x[0] === q ? "on" : "") + '" data-q="' + x[0] + '">' + x[1] + "</button>").join("") + "</div>" +
    tgl("pv", "Показывать начало письма", "иначе — только от кого и тема", wp.prev !== false, "eye") +
    '<div class="lbl">Только от этих отправителей</div><textarea id="wf" rows="3" placeholder="boss@firma.ru, @bank.ru, nalog.ru">' + e(wp.from || "") + "</textarea>" +
    '<div class="muted" style="margin-top:6px">Адреса или домены через запятую. Пусто — обо всех письмах во «Входящих». Спам не присылается.</div><div class="btns"><button id="ws">Сохранить</button></div>');
  m.querySelectorAll("[data-q]").forEach((b) => (b.onclick = () => { q = b.dataset.q; hap("s"); m.querySelectorAll("[data-q]").forEach((x) => x.classList.toggle("on", x === b)); }));
  m.querySelector("#ws").onclick = async () => {
    try { await call("mywprefs", { quiet: q, prev: m.querySelector("[data-tg=pv]").checked, from: m.querySelector("#wf").value }); m.close(); toast("Сохранено"); if (after) after(); } catch (x) { fail(x); }
  };
}
// Проверка ящика: что стоит поправить
function myCheck(d, x, f) {
  const now = Date.now() / 1000, it = [];
  const pq = d.q > 0 ? Math.round((d.used * 100) / d.q) : 0;
  const ext = (d.fw || "").split(/[,\s]+/).filter((a) => a.includes("@") && !(d.doms || []).includes(a.split("@")[1].toLowerCase()));
  if (ext.length) it.push(["warn", "fwd", "Письма пересылаются наружу: " + ext.join(", "), "Если вы не включали пересылку сами — выключите её и смените пароль.", "fwd", "Проверить"]);
  if (x && x.logins) { const ips = new Set(x.logins.filter((l) => !innerIp(l.ip)).map((l) => l.ip)); if (ips.size >= 4) it.push(["warn", "lock", "Входы с " + ips.size + " разных адресов за 3 дня", "Посмотрите, все ли они ваши.", "log", "Посмотреть"]); }
  if (d.pts && now - d.pts > 180 * 86400) it.push(["warn", "lock", "Пароль не меняли " + Math.floor((now - d.pts) / (30 * 86400)) + " мес.", "Время от времени пароль лучше менять.", "pass", "Сменить"]);
  if (!d.napp) it.push(["info", "phone", "Нет отдельного пароля для телефона", "Если телефон потеряется, его можно будет отключить, не меняя основной пароль.", "dev", "Создать"]);
  if (f && f.trash && f.junk && f.trash.size + f.junk.size > 50 * 1048576) it.push(["info", "trash", "В корзине и спаме " + fmtB(f.trash.size + f.junk.size), "Их можно очистить и освободить место.", "space", "Посмотреть"]);
  if (d.vac && d.vac.on) it.push(["info", "sun", "Включён автоответ", "Не забудьте выключить, когда вернётесь.", "vac", "Выключить"]);
  if (!d.watch && !ME.web) it.push(["info", "bell", "Уведомления о письмах выключены", "Бот может сообщать о каждом новом письме.", "watch", "Включить"]);
  if (!it.length && pq >= 90) return "";
  if (!it.length) return '<div class="card st-ok"><div class="status"><span class="ic">✓</span><div><b>С ящиком всё в порядке</b><div class="muted">место есть, пересылок наружу нет, входы обычные</div></div></div></div>';
  const col = { bad: "bad", warn: "warn", info: "acc" };
  return '<div class="card"><h2>' + ic("check") + " Проверка ящика</h2>" + it.map((x) => '<div class="td"><span class="tic" style="--c:var(--' + col[x[0]] + ')">' + ic(x[1]) + '</span><div class="t"><b>' + e(x[2]) + '</b><div class="muted">' + e(x[3]) + '</div><div class="act"><button class="' + (x[0] === "info" ? "sec" : "") + '" data-fix="' + x[4] + '">' + e(x[5]) + "</button></div></div></div>").join("") + "</div>";
}
function spaceHtml(d, f) {
  if (!f || !f.folders) return "";
  const cnt = (n) => n + " " + plural(n, "письмо", "письма", "писем");
  return '<div class="card" id="myspace"><h2>' + ic("disk") + " Место в ящике</h2>" + usage(d.used, d.q) +
    (d.q > 0 ? '<div class="btns" style="margin:4px 0 8px"><button class="sec" data-fix="more">' + ic("plus") + "Попросить больше места</button></div>" : "") +
    f.folders.filter((x) => !x.sub || x.total).map((x) => {
      const cl = x.role === "trash" ? f.trash : x.role === "junk" ? f.junk : null;
      return '<div class="li" data-fid="' + e(x.id || "") + '"><span class="tic"' + (cl ? ' style="--c:var(--mute)"' : "") + ">" + ic(FICON[x.role] || "list") + '</span><div class="t"><div class="a">' + e(FNAME[x.role] || x.name) + '</div><div class="muted">' + cnt(x.total) + (x.unread ? " · новых " + x.unread : "") + (cl && cl.size ? " · " + fmtB(cl.size) : "") + "</div></div>" +
        (cl && cl.n ? '<button class="sec" data-clean="' + x.role + '" data-n="' + cl.n + '">' + ic("trash") + "Очистить</button>" : "") + "</div>";
    }).join("") + "</div>";
}
async function vMy() {
  let d;
  if (PREVIEW) {
    const b = (await call("box", { addr: PREVIEW.a })).box;
    const v = b.vac ? await mbcall(PREVIEW.a, "vac_get").catch(() => null) : null;
    d = Object.assign({}, b, { vac: { on: !!b.vac, text: v && v.text ? v.text : "" } });
  }
  else { d = (await call("my")).box; if (d.unread !== null && d.unread !== undefined) setUnread(d.unread); }
  const first = ((PREVIEW ? PREVIEW.name : ME.name) || "").split(" ")[0];
  const p = d.q > 0 ? d.used / d.q : 0;
  const rcol = d.q > 0 ? (p >= 0.9 ? "#fda4af" : p >= 0.7 ? "#fde68a" : "#86efac") : "#fff";
  let h = '<div class="mcard" id="mcard"><div class="mci"><div class="mcf">' +
    '<div class="mctop"><span class="mclogo">' + ic("mail") + "</span><span>" + e(ME.host) + '</span><span class="mcflip">' + ic("qr") + "визитка</span></div>" +
    '<div class="mcrow">' + (d.q > 0 ? ring(p, fmtB(d.used), "из " + fmtB(d.q), rcol) : ring(1, "∞", "занято " + fmtB(d.used), "rgba(255,255,255,.6)")) +
    '<div class="mct"><div class="h">' + (first ? "Здравствуйте, " + e(first) + "!" : "Мой ящик") + '</div><div class="a">' + e(d.a) + "</div>" +
    '<span class="mcq"><i style="background:' + rcol + '"></i>' + (d.q > 0 ? "свободно " + fmtB(Math.max(0, d.q - d.used)) : "место не ограничено") + "</span></div></div></div>" +
    '<div class="mcb"><div class="mcqr" id="mcqr"><div class="sk" style="width:116px;height:116px;margin:0 auto"></div></div><div class="mcba">' + e(d.a) + "</div>" +
    '<div class="mcbb"><button class="sec" id="mcs">' + ic("share") + 'Поделиться</button><button class="sec" id="mcc">' + ic("copy") + "Скопировать</button></div></div></div></div>";
  if (p >= 0.9) h += '<div class="card st-bad"><div class="status"><span class="ic">!</span><div><b>Ящик почти полон — ' + Math.round(p * 100) + '%</b><div class="muted">Скоро новые письма перестанут приходить.</div></div></div><div class="btns"><button data-fix="space">' + ic("trash") + "Освободить место</button>" + (d.q > 0 ? '<button class="sec" data-fix="more">' + ic("plus") + "Попросить больше места</button>" : "") + "</div></div>";
  if (d.unread !== null && d.unread !== undefined)
    h += '<div class="tiles"><div class="card tile" id="tun" style="text-align:center"><div class="n" style="color:var(--acc)" data-n="' + d.unread + '">' + d.unread + '</div><div class="l">непрочитанных</div></div>' +
      (d.last ? '<div class="card tile" id="tlast" style="text-align:center"><div class="n" style="font-size:20px;line-height:1.55">' + ago(d.last).replace(" назад", "") + '</div><div class="l">последнее письмо' + (d.lfrom ? " · " + e(d.lfrom) : "") + "</div></div></div>"
        : '<div class="card tile emp" style="text-align:center;cursor:default"><div class="n">' + ic("gift") + '</div><div class="l">писем пока нет</div><button class="sec wel" id="mwel">Прислать приветствие</button></div></div>');
  if (d.ask && d.ask.n) h += '<div class="card st-ok" id="myans" style="cursor:pointer"><div class="status"><span class="ic">' + ic("bell") + '</span><div><b>Ответ администратора</b><div class="muted">' + e(String(d.ask.t || "").slice(0, 140)) + '</div></div></div></div>';
  if (d.news) h += '<div class="card nwc" id="mynews"><h2><span>' + ic("news") + " Новости" + (sget(LS, "jm_news_seen") !== d.news.id ? ' <span class="pill">новое</span>' : "") + '</span><a href="#" id="nwall">Все →</a></h2>' + newsItem(d.news, false) + "</div>";
  h += '<div id="myfeed"></div>';
  const AG = [["mw", "pen", "Написать", "новое письмо", ""], ["ml", "in", "Почта", d.unread ? d.unread + " " + plural(d.unread, "новое", "новых", "новых") : "все папки", "#3b82f6"],
    ["ma", "phone", "Устройство", "свой пароль", "#0ea5e9"], ["mp", "lock", "Пароль", "задать новый", "#f59e0b"],
    ["ms", "sliders", "Настройка", "телефон, ПК", "#8b5cf6"], ["mh", "bell", "Админу", d.ask && d.ask.n ? "новый ответ" : "задать вопрос", "#f43f5e"]];
  h += '<div class="agrid card3">' + AG.map((x) => '<button id="' + x[0] + '"' + (x[4] ? ' style="--c:' + x[4] + '"' : ' class="pri"') + "><b>" + ic(x[1]) + "</b>" + x[2] + "<small>" + x[3] + "</small></button>").join("") + "</div>";
  const vt = d.vac.text ? (d.vac.text.length > 40 ? d.vac.text.slice(0, 40) + "…" : d.vac.text) : "";
  const wp = d.wp || { quiet: "", prev: true, from: "" };
  const wsub = d.watch ? "бот пришлёт уведомление" + (wp.from ? " · только от выбранных" : "") + (wp.quiet ? " · тихо " + wp.quiet.replace("-", "–") : "") + ' · <a href="#" data-ed="wp">настроить</a>' : "уведомления выключены";
  h += '<div class="card">' +
    tgl("fwd", "Пересылка", d.fw ? e(d.fw) + ' · <a href="#" data-ed="fwd">изменить</a>' : "копии писем на другой адрес", !!d.fw, "fwd") +
    tgl("vac", "Автоответ", d.vac.on ? (vt ? "«" + e(vt) + "» · " : "включён · ") + '<a href="#" data-ed="vac">изменить</a>' : "ответ всем, кто пишет, пока вас нет", d.vac.on, "sun") +
    (ME.web ? "" : tgl("watch", "Новые письма в MAX", wsub, d.watch, "bell")) + sigRow(d.sig) + "</div>";
  h += '<div id="mycheck"></div><div id="myrest"></div>';
  $("#main").innerHTML = h;
  const M = $("#main");
  ringGo(M);
  const mc = $("#mcard");
  let qrOk = false;
  const flip = async () => {
    mc.classList.toggle("fl"); hap("i", "light");
    if (!mc.classList.contains("fl") || qrOk) return;
    qrOk = true;
    if (PREVIEW) { $("#mcqr").innerHTML = '<div class="muted" style="padding:30px 10px">В просмотре визитка не показывается</div>'; return; }
    try { const r = await call("myqr", { kind: "vcard" }); const sv = String(r.svg || ""), i = sv.indexOf("<svg"); $("#mcqr").innerHTML = i >= 0 ? sv.slice(i) : ""; }
    catch (y) { qrOk = false; $("#mcqr").innerHTML = '<div class="muted">' + e(y.message) + "</div>"; }
  };
  mc.onclick = (ev) => { if (!ev.target.closest("button")) flip(); };
  $("#mcs").onclick = () => share(((PREVIEW ? PREVIEW.name : ME.name) ? (PREVIEW ? PREVIEW.name : ME.name) + ", " : "") + "мой адрес: " + d.a);
  $("#mcc").onclick = () => copyText(d.a, "Адрес скопирован");
  const pMore = (PREVIEW ? call("box_more", { addr: PREVIEW.a }) : call("my_more")).catch(() => null);
  const pFold = (PREVIEW ? mbcall(PREVIEW.a, "folders") : call("myfolders")).catch(() => null);
  const [x, f] = await Promise.all([pMore, pFold]);
  if (!$("#myfeed") || M !== $("#main")) return;
  $("#mycheck").innerHTML = myCheck(d, x, f);
  // Свежие письма сразу под карточкой
  if (x && x.recent.length) {
    $("#myfeed").innerHTML = '<div class="card feed"><h2><span>Свежие письма</span><a href="#" id="ml2">Все →</a></h2>' + mailRows(x.recent.slice(0, 3), false) + "</div>";
    bindMails($("#myfeed"), () => vMy(), "inbox");
  }
  let rest = spaceHtml(d, f);
  if (x) {
    rest += '<div class="card" id="mydev"><h2>' + ic("phone") + " Мои устройства</h2>" + (x.apps.length ? x.apps.map((a) => '<div class="li" style="cursor:default"><span class="tic">' + ic("phone") + '</span><div class="t"><div class="a">' + e(a.desc || "без названия") + '</div><div class="muted">свой пароль' + (a.ts ? " · с " + fmtD(isoTs(a.ts)) : "") + "</div></div>" +
      (a.id ? '<button class="sec" data-ad="' + e(a.id) + '" data-an="' + e(a.desc || "без названия") + '" aria-label="Удалить">' + ic("trash") + "</button>" : "") + "</div>").join("") : empty("phone", "Отдельных паролей нет", "Все устройства входят основным паролем. Свой пароль у телефона пригодится, если он потеряется.")) +
      '<div class="btns"><button class="sec" id="ma2"' + (x.apps.length >= 5 ? " disabled" : "") + ">" + ic("plus") + 'Добавить устройство</button><button class="danger" id="lo">' + ic("logout") + "Выйти везде</button></div>" + (x.apps.length >= 5 ? '<div class="muted">Не больше 5 — удалите ненужные.</div>' : "") +
      '<div class="muted" style="margin-top:6px">«Выйти везде» — новый пароль, все пароли устройств удаляются: телефоны и программы попросят войти заново.</div></div>';
    rest += '<div class="card" id="mylog"><h2>' + ic("lock") + " Входы за 3 дня</h2>" + (d.seen && d.seen.mail && d.seen.mail.ts ? '<div class="muted" style="margin:-4px 0 6px">Последний вход из почтовой программы: ' + ago(d.seen.mail.ts) + " · " + e(VIA[d.seen.mail.via] || d.seen.mail.via || "") + "</div>" : "") + (x.logins.length ? x.logins.map((l) => '<div class="li" style="cursor:default"><span class="tic">' + ic(/sub/.test(l.via) ? "send" : /http/.test(l.via) ? "globe" : /sieve/.test(l.via) ? "sliders" : "mail") + '</span><div class="t"><div class="a">' + e(VIA[l.via] || l.via) + '</div><div class="muted">' + (innerIp(l.ip) ? "внутренний адрес " : "IP ") + e(l.ip) + " · " + ago(isoTs(l.ts)) + (l.n > 1 ? " · ×" + l.n : "") + "</div></div></div>").join("") : empty("lock", "Входов не было", "За 3 дня в ящик никто не входил.")) +
      '<div class="btns"><button class="danger" id="nm">' + ic("x") + 'Это не я</button></div><div class="muted" style="margin-top:6px">Не узнаёте вход — нажмите: пароль сменится сразу, администратор получит предупреждение.</div></div>';
  }
  $("#myrest").innerHTML = rest;
  // Кнопки
  const fix = {
    more: () => (PREVIEW ? call("myquotareq").catch(fail) : quotaReq(d)), space: () => jump($("#myspace")), fwd: () => myFwd(d), log: () => jump($("#mylog")), pass: () => $("#mp").click(), dev: () => addDevice(vMy), watch: async () => { await call("mywatch"); toast("Новые письма будут приходить в MAX"); vMy(); },
    vac: async () => { await call("myvac", { on: false }); toast("Автоответ выключен"); vMy(); },
  };
  M.querySelectorAll("[data-fix]").forEach((b) => (b.onclick = () => Promise.resolve().then(fix[b.dataset.fix]).catch(fail)));
  M.querySelectorAll("[data-fid]").forEach((r) => (r.onclick = () => mailsPage(r.dataset.fid)));
  M.querySelectorAll("[data-clean]").forEach((b) => (b.onclick = async (ev) => {
    ev.stopPropagation();
    const nm = FNAME[b.dataset.clean], n = Number(b.dataset.n);
    if (!confirm("Очистить «" + nm + "»? " + n + " " + plural(n, "письмо удалится", "письма удалятся", "писем удалятся") + " насовсем.")) return;
    b.disabled = true;
    try { const r = await call("myclean", { role: b.dataset.clean }); toast("Удалено: " + r.n); vMy(); } catch (y) { fail(y); b.disabled = false; }
  }));
  M.querySelectorAll("[data-ad]").forEach((b) => (b.onclick = async () => {
    if (!confirm("Удалить пароль «" + b.dataset.an + "»? Это устройство больше не войдёт в почту, остальные продолжат работать.")) return;
    try { await call("myappdel", { id: b.dataset.ad }); toast("Устройство отключено"); vMy(); } catch (y) { fail(y); }
  }));
  for (const id of ["#ml", "#ml2", "#tun", "#tlast"]) if ($(id)) $(id).onclick = (ev) => { if (ev && ev.preventDefault) ev.preventDefault(); mailsPage(); };
  $("#mw").onclick = () => compose();
  if ($("#mwel")) $("#mwel").onclick = async (ev) => {
    const b = ev.currentTarget; b.disabled = true;
    try { await call("mywelcome"); hap("n", "success"); toast("Письмо пришло — загляните во «Входящие»"); vMy(); } catch (y) { fail(y); b.disabled = false; }
  };
  if ($("#lo")) $("#lo").onclick = async () => {
    if (PREVIEW) return call("mylogoutall").catch(fail);
    if (!confirm("Выйти на всех устройствах? Пароль сменится, а все пароли устройств удалятся — на телефонах и в программах нужно будет войти заново.")) return;
    try { const r = await call("mylogoutall"); secretSheet("Новый пароль", d.a, r.password, "Все устройства отключены" + (r.apps ? " (удалено паролей: " + r.apps + ")" : "") + ". Войдите заново с этим паролем там, где нужна почта."); vMy(); } catch (y) { fail(y); }
  };
  $("#mp").onclick = async () => { if (!confirm("Задать новый пароль? Старый перестанет работать во всех программах.")) return; try { const r = await call("mypass"); secretSheet("Новый пароль", d.a, r.password, "Старый пароль больше не работает — обновите его в программах."); } catch (y) { fail(y); } };
  for (const id of ["#ma", "#ma2"]) if ($(id)) $(id).onclick = () => { if (PREVIEW) return call("myapp").catch(fail); addDevice(vMy); };
  $("#ms").onclick = () => go("setup");
  $("#mh").onclick = () => (PREVIEW ? call("myask").catch(fail) : askAdmin());
  if ($("#myans")) $("#myans").onclick = () => askAdmin();
  if ($("#mynews")) $("#mynews").onclick = (ev) => { ev.preventDefault(); newsPage(); };
  if ($("#nm")) $("#nm").onclick = async () => {
    if (PREVIEW) return call("mynotme").catch(fail);
    const ip = x && x.logins ? (x.logins.find((l) => !innerIp(l.ip)) || {}).ip || "" : "";
    if (!confirm("Сменить пароль и сообщить администратору? Почтовые программы на ваших устройствах попросят новый пароль.")) return;
    try { const r = await call("mynotme", { ip: ip }); secretSheet("Новый пароль", d.a, r.password, "Администратор предупреждён. Если в «Моих устройствах» есть незнакомые — удалите их."); vMy(); } catch (y) { fail(y); }
  };
  M.querySelector("[data-sig]").onclick = () => sigSheet(d.sig, PREVIEW ? PREVIEW.name : ME.name, d.a, async (t) => { await call("mysig", { text: t }); vMy(); });
  onTg(M, {
    fwd: async (on) => { if (on) { myFwd(d); return false; } await call("myfwd", { to: "off" }); toast("Пересылка выключена"); vMy(); },
    vac: async (on) => { if (on) { myVac(d); return false; } await call("myvac", { on: false }); toast("Автоответ выключен"); vMy(); },
    watch: async (on) => { await call("mywatch"); toast(on ? "Новые письма будут приходить в MAX" : "Уведомления выключены"); vMy(); },
    ed_fwd: () => myFwd(d), ed_vac: () => myVac(d), ed_wp: () => (PREVIEW ? call("mywprefs").catch(fail) : wpSheet(d.wp, vMy)),
  });
  countUp(M);
}

// ---------- Настройка почты
const PL = [["android", "Android"], ["iphone", "iPhone"], ["windows", "Windows"], ["mac", "Mac"], ["web", "Браузер"]];
// Почтовые программы для каждой платформы: [ключ, название, пояснение]
const CLI = {
  android: [["tb", "Thunderbird", "бесплатно, без рекламы"], ["gmail", "Gmail", "уже есть на телефоне"], ["fair", "FairEmail", "простая и приватная"]],
  iphone: [["mail", "Почта", "встроенная"], ["gmail", "Gmail", "из App Store"], ["outlook", "Outlook", "из App Store"]],
  windows: [["tb", "Thunderbird", "бесплатно"], ["outlook", "Outlook", "из Microsoft 365"], ["em", "eM Client", "есть бесплатный"]],
  mac: [["mail", "Почта", "встроенная"], ["tb", "Thunderbird", "бесплатно"], ["outlook", "Outlook", "из App Store"]],
  web: [["app", "Здесь", "в этом приложении"], ["nc", "Облако", "веб-почта Nextcloud"]],
};
function howto(p) {
  const host = e(ME.host), login = e(myBox() || "ваш полный адрес"), tb = "https://www.thunderbird.net/ru/";
  const A = (u, t) => '<a href="' + u + '" target="_blank" rel="noopener">' + t + "</a>";
  const prof = myBox() ? '<button id="pf" class="wide">' + ic("phone") + "Установить профиль</button>" : "";
  const man = "Если попросит серверы: входящий (IMAP) — <code>" + host + "</code>, порт 993, SSL; исходящий (SMTP) — <code>" + host + "</code>, порт 465, SSL. Логин — <code>" + login + "</code>.";
  const list = (CLI[p] || []).filter((x) => x[0] !== "nc" || ME.nc);
  let c = (PREF.cl && PREF.cl[p]) || "";
  if (!list.some((x) => x[0] === c)) c = (list[0] || [""])[0];
  const S = {
    "android-tb": [["Установите Thunderbird", "Из " + A("https://play.google.com/store/apps/details?id=net.thunderbird.android", "Google Play") + ", а без него — из " + A("https://f-droid.org/packages/net.thunderbird.android/", "F-Droid") + "."],
      ["«Добавить учётную запись»", "Введите адрес и пароль — серверы подставятся сами."], ["Готово", "Письма появятся через минуту. " + man]],
    "android-gmail": [["Откройте Gmail", "Нажмите на фото профиля → «Добавить аккаунт» → «Другой»."], ["Адрес и тип", "Введите <code>" + login + "</code> → «Вручную» → «Личный (IMAP)» → пароль."], ["Серверы", man]],
    "android-fair": [["Установите FairEmail", A("https://play.google.com/store/apps/details?id=eu.faircode.email", "Google Play") + " или " + A("https://f-droid.org/packages/eu.faircode.email/", "F-Droid") + "."],
      ["Мастер настройки", "«Другой провайдер» → имя, адрес и пароль → «Проверить» — серверы найдутся сами."], ["Готово", "«Перейти к входящим». " + man]],
    "iphone-mail": myBox()
      ? [["Установите профиль", "Нажмите кнопку и откройте ссылку в Safari → «Разрешить». Ссылка одноразовая, действует 15 минут." + prof],
        ["Подтвердите в «Настройках»", "«Профиль загружен» → «Установить». Отдельный пароль приложения уже внутри."],
        ["Или вручную", "«Настройки» → «Приложения» → «Почта» → «Учётные записи» → «Новая учётная запись» → «Другое». Сервер — <code>" + host + "</code>, логин — <code>" + login + "</code>."]]
      : [["Откройте «Настройки»", "«Приложения» → «Почта» → «Учётные записи» → «Новая учётная запись» → «Другое»."], ["Укажите сервер", "Входящей и исходящей почты — <code>" + host + "</code>, логин — <code>" + login + "</code>."]],
    "iphone-gmail": [["Установите Gmail", A("https://apps.apple.com/app/id422689480", "Из App Store") + "."], ["Добавьте аккаунт", "Фото профиля → «Добавить аккаунт» → «Другой (IMAP)» → адрес и пароль."], ["Серверы", man]],
    "iphone-outlook": [["Установите Outlook", A("https://apps.apple.com/app/id951937596", "Из App Store") + "."], ["Добавьте аккаунт", "«Добавить аккаунт» → адрес → «Настроить вручную» → «IMAP»."], ["Серверы", man]],
    "windows-tb": [["Скачайте Thunderbird", A(tb, "С сайта Mozilla") + ", бесплатно."], ["Имя, адрес и пароль", "→ «Продолжить» — серверы найдутся сами."], ["Готово", man]],
    "windows-outlook": [["Откройте Outlook", "«Файл» → «Добавить учётную запись»."], ["Адрес", "Введите адрес → «Дополнительно» → «Настроить учётную запись вручную» → «IMAP»."], ["Серверы", man]],
    "windows-em": [["Скачайте eM Client", A("https://www.emclient.com/", "С сайта разработчика") + " — бесплатен для двух ящиков."],
      ["Добавьте ящик", "«Меню» → «Учётные записи» → «Добавить» → «Почта» → адрес → «Далее» — серверы найдутся сами."], ["Пароль", "Введите пароль ящика → «Готово». " + man]],
    "mac-mail": [["Откройте «Почту»", "«Добавить учётную запись» → «Другая учётная запись «Почты»»."], ["Имя, адрес, пароль", "Если спросит серверы — <code>" + host + "</code>."]]
      .concat(myBox() ? [["Или профилем", "Настроит всё сам, с отдельным паролем." + prof]] : []).concat([["Или Thunderbird", A(tb, "Скачать с сайта Mozilla") + "."]]),
    "mac-tb": [["Скачайте Thunderbird", A(tb, "С сайта Mozilla") + ", бесплатно."], ["Имя, адрес, пароль", "→ «Продолжить» — серверы найдутся сами."], ["Готово", man]],
    "mac-outlook": [["Откройте Outlook", "«Outlook» → «Настройки» → «Учётные записи» → «+» → «Новая учётная запись»."], ["Адрес и тип", "Введите адрес → выберите «IMAP/POP»."], ["Серверы", man]],
    "web-app": [["Пишите прямо здесь", "«Мой ящик» → «Написать» — новое письмо; «Почта» — папки, ответы, пересылка и вложения."],
      ["С компьютера", "Откройте " + A(location.origin + location.pathname, e(location.host + location.pathname)) + " в браузере и войдите адресом и паролем ящика — или через MAX."]],
    "web-nc": ME.nc ? [["Откройте облако", A(e(ME.nc), e(ME.nc.replace("https://", ""))) + "."], ["Войдите", "Логин — <code>" + login + "</code>, пароль — пароль ящика."], ["Почта", "Приложение «Почта» в верхнем меню."]] : null,
  }[p + "-" + c];
  if (!S) return '<div class="card">' + empty("globe", "Нет инструкции", "Выберите другую платформу.") + "</div>";
  const cur = list.find((x) => x[0] === c) || ["", ""];
  return '<div class="card"><h2>Почтовая программа</h2>' +
    (list.length > 1 ? '<div class="clis">' + list.map((x) => '<button data-cl="' + x[0] + '" class="' + (x[0] === c ? "on" : "") + '"><b>' + x[1] + "</b><span>" + x[2] + "</span></button>").join("") + "</div>" : "") +
    '<figure class="shot"><img src="img/' + p + "-" + c + '.webp" alt="' + e(cur[1]) + '" loading="lazy" onerror="this.parentNode.classList.add(\'none\')"><div class="ph">' + ic(p === "android" || p === "iphone" ? "phone" : p === "web" ? "globe" : "laptop") + "<b>" + e(cur[1]) + "</b><span>" + e(cur[2]) + "</span></div></figure>" +
    '<div class="steps">' + S.map((x, i) => '<div class="step"><span class="sn">' + (i + 1) + '</span><div class="sc"><b>' + x[0] + '</b><div class="muted">' + x[1] + "</div></div></div>").join("") + "</div></div>";
}
// Насколько почта настроена: по входам с устройств и настройкам ящика
async function setupProg() {
  if (!$("#sprog")) return;
  let d, x;
  try {
    [d, x] = await Promise.all([PREVIEW ? call("box", { addr: PREVIEW.a }).then((r) => r.box) : call("my").then((r) => r.box),
      (PREVIEW ? call("box_more", { addr: PREVIEW.a }) : call("my_more")).catch(() => null)]);
  } catch (y) { if ($("#sprog")) $("#sprog").remove(); return; }
  const el = $("#sprog"); if (!el) return;
  const lg = (x && x.logins) || [], has = (re) => lg.some((l) => re.test(l.via || ""));
  const it = [["phone", "Почта на телефоне или компьютере", has(/imap|jmap|pop/) || !!(x && x.apps.length), "dev", "Как?"],
    ["send", "Отправка писем из программы", has(/sub|smtp/), "dev", "Как?"]]
    .concat(ME.nc ? [["globe", "Веб-почта в облаке", has(/http/), "web", "Как?"]] : [])
    .concat([["key", "Свой пароль для телефона", !!d.napp, "app", "Создать"], ["bell", "Новые письма в MAX", !!d.watch, "watch", "Включить"], ["pen", "Подпись к письмам", !!(d.sig && d.sig.trim()), "sig", "Добавить"]]);
  const n = it.filter((i) => i[2]).length, all = n === it.length, pc = Math.round((n * 100) / it.length);
  el.innerHTML = '<div class="card sprog"><div class="sph"><div class="spn">' + n + "<span>/" + it.length + "</span></div><div><b>" + (all ? "Всё настроено" : "Почта настроена на " + pc + "%") +
    '</b><div class="muted">' + (all ? "Пользуйтесь на всех устройствах" : "Осталось " + (it.length - n) + " " + plural(it.length - n, "шаг", "шага", "шагов")) + '</div></div></div><div class="spbar"><i style="width:0" data-w="' + pc + '%"></i></div>' +
    it.map((i) => '<div class="spi' + (i[2] ? " ok" : "") + '"><span class="spc">' + ic(i[2] ? "check" : i[0]) + '</span><span class="t">' + i[1] + "</span>" + (i[2] ? '<span class="muted">готово</span>' : '<button class="sec" data-sp="' + i[3] + '">' + i[4] + "</button>") + "</div>").join("") + "</div>";
  requestAnimationFrame(() => requestAnimationFrame(() => { const b = el.querySelector(".spbar i"); if (b) b.style.width = b.dataset.w; }));
  const act = {
    dev: () => jump(document.querySelector(".steps")), web: () => { PLAT = "web"; vSetup(); },
    app: () => (PREVIEW ? call("myapp").catch(fail) : addDevice(vSetup)),
    watch: async () => { try { await call("mywatch"); toast("Новые письма будут приходить в MAX"); vSetup(); } catch (y) { fail(y); } },
    sig: () => (PREVIEW ? call("mysig").catch(fail) : sigSheet(d.sig, ME.name, d.a, async (t) => { await call("mysig", { text: t }); vSetup(); })),
  };
  el.querySelectorAll("[data-sp]").forEach((b) => (b.onclick = () => act[b.dataset.sp]()));
}
function vSetup() {
  PLAT = PLAT || (/iPhone|iPad/.test(navigator.userAgent) ? "iphone" : /Android/.test(navigator.userAgent) ? "android" : /Mac/.test(navigator.userAgent) ? "mac" : "windows");
  const PLI = { android: "phone", iphone: "phone", windows: "laptop", mac: "laptop", web: "globe" };
  let h = (myBox() ? '<div id="sprog"></div>' : PREVIEW ? "" : '<div class="card nobox"><div class="status"><span class="ic">' + ic("userp") + '</span><div><b>Подставить ваши данные</b><div class="muted">Ящик к вашему MAX не привязан, поэтому ниже вместо логина — «ваш полный адрес». Привяжите свой ящик (адрес и пароль) — и здесь, и в боте будут ваши данные, появится «Мой ящик».</div></div></div><div class="btns"><button id="slink">' + ic("userp") + "Привязать свой ящик</button></div></div>") + '<div class="seg">' + PL.map(([k, t]) => '<button class="' + (k === PLAT ? "on" : "") + '" data-p="' + k + '">' + ic(PLI[k]) + t + "</button>").join("") + "</div>";
  h += howto(PLAT);
  const cp = (k, v, c) => '<div class="cp"' + (c ? ' data-c="' + e(v) + '"' : "") + '><div style="min-width:0"><div class="k">' + k + '</div><div class="v mono">' + e(v) + "</div></div>" + (c ? ic("copy") : "") + "</div>";
  if (myBox()) {
    const phone = /iPhone|iPad|Android/.test(navigator.userAgent);
    h += '<div class="card"><h2>' + ic("qr") + " Телефон по QR-коду</h2>" +
      '<div class="muted">' + (phone ? "Откройте эту вкладку на компьютере и наведите камеру телефона на QR-код — не придётся ничего вводить." : "Наведите камеру телефона на QR-код — не придётся ничего вводить.") + "</div>" +
      '<div class="btns"><button id="qi">' + ic("phone") + 'Для iPhone</button><button class="sec" id="qa">' + ic("phone") + "Для Android</button></div></div>";
  }
  h += '<div class="card"><h2>Данные для программы</h2>' + cp("Сервер — входящая и исходящая почта", ME.host, true) + cp("Логин", myBox() || "ваш полный адрес", !!myBox()) +
    '<div class="ports"><div><b>IMAP</b><span>993 · SSL/TLS</span></div><div><b>SMTP</b><span>465 · SSL/TLS</span></div><div><b>или SMTP</b><span>587 · STARTTLS</span></div></div></div>';
  h += '<div class="card"><h2>Оформление</h2><div class="seg">' + [["", "Авто"], ["light", "Светлая"], ["dark", "Тёмная"], ["time", "По времени"]].map(([k, t]) => '<button class="' + (PREF.theme === k ? "on" : "") + '" data-th="' + k + '">' + t + "</button>").join("") + "</div>" +
    '<div class="accs">' + Object.keys(ACC).map((k) => '<button class="' + (PREF.acc === k ? "on" : "") + '" data-ac="' + k + '" aria-label="Цвет: ' + ACCN[k] + '" title="' + ACCN[k] + '" style="background:linear-gradient(135deg,' + ACC[k][0] + "," + ACC[k][1] + " 60%," + ACC[k][2] + ')"></button>').join("") + "</div>" +
    '<div class="lbl">Список писем</div><div class="seg">' + [["", "Обычный"], ["1", "Компактный"]].map(([k, t]) => '<button class="' + ((PREF.dense || "") === k ? "on" : "") + '" data-dn="' + k + '">' + t + "</button>").join("") + "</div>" +
    '<div class="lbl">Размер текста</div><div class="seg">' + [["", "Обычный"], ["l", "Крупный"], ["xl", "Очень крупный"]].map(([k, t]) => '<button class="' + ((PREF.fs || "") === k ? "on" : "") + '" data-fs="' + k + '">' + t + "</button>").join("") + "</div>" +
    '<div class="muted" style="margin-top:10px">MAX не сообщает свою тему, поэтому «Авто» — как в настройках телефона. «По времени» — тёмная с 20:00 до 7:00.</div></div>';
  if (!INMAX() && !PREVIEW)
    h += '<div class="card"><div class="status"><span class="ic">' + (ME.web ? ic("globe") : MXI()) + '</span><div><b>Вы вошли на сайте</b><div class="muted">' + e(ME.box || ME.name || "") + (ME.web ? " · по паролю ящика" : " · через MAX") + '</div></div></div><div class="btns"><button class="sec" id="wout">' + ic("logout") + "Выйти</button></div></div>";
  if (ME.role === "admin" && !PREVIEW)
    h += '<div class="card"><h2>Как видят пользователи</h2><div class="muted">Откройте панель так, как её видит пользователь ящика: «Мой ящик» и «Настройка». Это только просмотр — кнопки ничего не меняют.</div><div class="btns"><button id="pvs">' + ic("eye") + 'Смотреть как пользователь</button><button class="sec" id="pvr">' + ic("userp") + "Регистрация нового</button></div></div>";
  $("#main").innerHTML = h;
  const M = $("#main");
  M.querySelectorAll("[data-p]").forEach((b) => (b.onclick = () => { PLAT = b.dataset.p; hap("s"); vSetup(); }));
  M.querySelectorAll("[data-cl]").forEach((b) => (b.onclick = () => { PREF.cl = Object.assign({}, PREF.cl || {}, { [PLAT]: b.dataset.cl }); savePrefs(); hap("s"); vSetup(); }));
  M.querySelectorAll("[data-c]").forEach((b) => (b.onclick = () => copyText(b.dataset.c)));
  M.querySelectorAll("[data-th]").forEach((b) => (b.onclick = () => { PREF.theme = b.dataset.th; savePrefs(); hap("s"); vSetup(); }));
  M.querySelectorAll("[data-ac]").forEach((b) => (b.onclick = () => { PREF.acc = b.dataset.ac; savePrefs(); hap("s"); vSetup(); }));
  M.querySelectorAll("[data-fs]").forEach((b) => (b.onclick = () => { PREF.fs = b.dataset.fs; savePrefs(); hap("s"); vSetup(); }));
  M.querySelectorAll("[data-dn]").forEach((b) => (b.onclick = () => { PREF.dense = b.dataset.dn; savePrefs(); hap("s"); vSetup(); }));
  if ($("#pf")) $("#pf").onclick = async () => { try { const r = await call("profile"); openLink(r.url); } catch (x) { fail(x); } };
  if ($("#pvs")) $("#pvs").onclick = pickPreview;
  if ($("#pvr")) $("#pvr").onclick = previewReg;
  if ($("#wout")) $("#wout").onclick = webLogout;
  if ($("#qi")) $("#qi").onclick = () => qrShow("profile", "iPhone: профиль почты", "Наведите камеру iPhone → откроется Safari → «Разрешить» → в «Настройках» «Профиль загружен» → «Установить». Внутри — отдельный пароль приложения. Код одноразовый, действует 15 минут.");
  setupProg();
  if ($("#slink")) $("#slink").onclick = () => regLink();
  if ($("#qa")) $("#qa").onclick = () => qrShow("android", "Android: данные для входа", "Наведите камеру — появятся сервер и логин. В Thunderbird или «Почте»: «Добавить учётную запись» → адрес и пароль. Пароль в код не входит.");
}

const ICO = {
  dash: '<rect x="3" y="3" width="7" height="9" rx="2"/><rect x="14" y="3" width="7" height="5" rx="2"/><rect x="14" y="12" width="7" height="9" rx="2"/><rect x="3" y="16" width="7" height="5" rx="2"/>',
  events: '<path d="M3 12h4l3-8 4 16 3-8h4"/>',
  boxes: '<path d="M22 12h-6l-2 3h-4l-2-3H2"/><path d="M5.5 5.1 2 12v6a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2v-6l-3.5-6.9A2 2 0 0 0 16.7 4H7.3a2 2 0 0 0-1.8 1.1z"/>',
  people: '<circle cx="9" cy="8" r="4"/><path d="M2 21v-1a5 5 0 0 1 5-5h4a5 5 0 0 1 5 5v1"/><path d="M16 3.5a4 4 0 0 1 0 8"/><path d="M22 21v-1a5 5 0 0 0-3.5-4.8"/>',
  my: '<rect x="2.5" y="4.5" width="19" height="15" rx="3"/><path d="m3.5 7 8.5 6.2L20.5 7"/>',
  setup: '<rect x="6" y="2.5" width="12" height="19" rx="3"/><path d="M11 18.5h2"/>',
};
const VIEWS = { dash: ["📊", "Обзор", vDash], events: ["🕓", "События", vEvents], boxes: ["📮", "Ящики", vBoxes], people: ["🙋", "Люди", vPeople], my: ["👤", "Мой ящик", vMy], setup: ["📲", "Настройка", vSetup] };
function posInd(quiet) {
  const nav = $("#tabs"), b = nav.querySelector("button.on"), i = nav.querySelector(".tabind");
  if (!b || !i) return;
  if (quiet) i.style.transition = "none";
  i.style.width = b.offsetWidth + "px"; i.style.height = b.offsetHeight + "px"; i.style.transform = "translate(" + b.offsetLeft + "px," + b.offsetTop + "px)";
  if (quiet) { void i.offsetWidth; i.style.transition = ""; }
}
window.addEventListener("resize", () => { posInd(true); document.body.classList.toggle("split", wide() && !!document.querySelector(".page")); });
async function go(t) {
  const order = [...document.querySelectorAll(".tabs button")].map((b) => b.dataset.t);
  const dir = order.indexOf(t) >= order.indexOf(TAB) ? "sr" : "sl";
  const first = !TAB;
  TAB = t;
  document.body.classList.remove("tdn");
  while (BACK.length) BACK[BACK.length - 1]();
  syncBack();
  document.querySelectorAll(".tabs button").forEach((b) => b.classList.toggle("on", b.dataset.t === t));
  posInd(first);
  $("#lt").textContent = $("#ht").textContent = VIEWS[t][1];
  const mn = $("#main"); mn.dataset.v = t; mn.classList.remove("anim", "sr", "sl"); void mn.offsetWidth; mn.classList.add("anim", dir);
  clearTimeout(go.at); go.at = setTimeout(() => mn.classList.remove("anim"), 900);
  mn.innerHTML = (SKEL[t] || SKEL.setup)();
  window.scrollTo(0, 0);
  try {
    await VIEWS[t][2]();
    if (TAB === t) { mn.classList.remove("anim"); void mn.offsetWidth; mn.classList.add("anim"); clearTimeout(go.at); go.at = setTimeout(() => mn.classList.remove("anim", "sr", "sl"), 900); }
    if (TAB === t && t !== "setup") $("#main").insertAdjacentHTML("beforeend", '<div class="upd"><span class="ui">' + ic("refresh") + '</span><div><b>Обновлено в ' + hhmm(new Date()) + "</b><span>" + (("ontouchstart" in window) ? "Потяните экран вниз или нажмите здесь" : "Нажмите, чтобы обновить") + "</span></div></div>");
  } catch (x) { $("#main").innerHTML = x.message === "auth" ? errBox("Откройте панель из бота в MAX ещё раз — кнопка «📊 Панель».", true) : errBox(x.message); if ($("#rt")) $("#rt").onclick = () => go(t); }
}
async function start() {
  if (W && W.ready) try { W.ready(); } catch (x) { /* вне MAX */ }
  // Жест «вниз» — обновить панель, а не свернуть её
  try { if (W && W.disableVerticalSwipes) W.disableVerticalSwipes(); } catch (x) { /* старый MAX */ }
  const prefsP = loadPrefs();
  // MAX может передать данные входа не сразу после загрузки
  for (let i = 0; W && !W.initData && !SID && !TOKEN && i < 20; i++) await new Promise((ok) => setTimeout(ok, 100));
  if (!SID && !TOKEN && !INMAX()) { unsplash(); await prefsP; return vLogin(); }
  const slow = setTimeout(() => { unsplash(); $("#main").innerHTML = '<div class="center">Сервер отвечает дольше обычного…</div>'; }, 8000);
  try { ME = await call("me"); }
  catch (x) {
    if (x.message === "auth" && !INMAX()) { unsplash(); return vLogin(); }
    $("#sub").textContent = "";
    $("#main").innerHTML = x.message === "auth" ? errBox(W && !W.initData ? "MAX не передал данные входа. Обновите приложение MAX или откройте панель кнопкой «📊 Панель» в боте." : "Откройте панель из бота в MAX: кнопка «📊 Панель».", true) : errBox(x.message);
    $("#rt").onclick = () => location.reload();
    return;
  } finally { clearTimeout(slow); unsplash(); }
  await boot(prefsP);
}
// ---------- Сайт без MAX: вход паролем ящика, через MAX, регистрация
async function pre(action, args) {
  let r, o;
  try { r = await fetch(API, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ pre: action, args: args || {} }) }); o = await r.json(); }
  catch (x) { throw new Error("Нет связи с сервером"); }
  if (o.error) throw new Error(o.error);
  if (o.wsid) { SID = o.wsid; sset(SS, "jsm_sid", SID); sset(LS, "jsm_wsid", SID); }
  return o;
}
async function loggedIn() {
  try { ME = await call("me"); } catch (x) { return fail(x); }
  $("#tabs").hidden = false;
  hap("n", "success");
  boot(loadPrefs());
}
function webLogout() {
  if (!confirm("Выйти из почты на этом устройстве?")) return;
  sset(LS, "jsm_wsid", ""); sset(SS, "jsm_sid", ""); SID = "";
  location.reload();
}
async function vLogin(tab) {
  tab = tab || "in";
  $("#tabs").hidden = true; fab(false);
  $("#ttl").textContent = "Почта";
  const M = $("#main");
  M.innerHTML = SK.card(3);
  let inf;
  try { inf = await pre("winfo"); } catch (x) { M.innerHTML = errBox(x.message); if ($("#rt")) $("#rt").onclick = () => vLogin(tab); return; }
  $("#sub").textContent = inf.host;
  const dom0 = inf.domains[0] || inf.host.replace(/^mail\./, "");
  const canReg = inf.mode === "open" && inf.web;
  let h = '<div class="hero rghero"><div class="rgic">' + ic("mail") + '</div><div class="a">Почта ' + inf.domains.map((d) => "@" + e(d)).join(", ") + '</div><div class="h">' + (tab === "in" ? "Войдите в свой ящик" : "Свой почтовый ящик за минуту") + "</div></div>" +
    '<div class="seg" id="lgs"><button data-lt="in" class="' + (tab === "in" ? "on" : "") + '">' + ic("lock") + 'Вход</button><button data-lt="reg" class="' + (tab === "reg" ? "on" : "") + '">' + ic("plus") + "Регистрация</button></div>";
  const maxCard = (t) => inf.max ? '<div class="orl"><span>' + t + '</span></div><div class="card"><button class="big maxb" id="lgm">' + MXI("", "mxw") + 'Войти через MAX</button><div class="muted" style="margin-top:8px;text-align:center">Подтвердите вход в боте — пароль не нужен.</div></div>' : "";
  if (tab === "in") {
    h += '<div class="card"><form id="lgf" autocomplete="on"><div class="lbl" style="margin-top:0">Адрес почты</div><input id="lga" type="email" autocomplete="username" autocapitalize="off" spellcheck="false" placeholder="ivan@' + e(dom0) + '">' +
      '<div class="lbl">Пароль</div><input id="lgp" type="password" autocomplete="current-password" placeholder="пароль от ящика"><div class="btns"><button class="big" id="lgo" type="submit">' + ic("ok") + "Войти</button></div></form>" +
      '<div class="muted" style="margin-top:8px">Тот же пароль, что в почтовой программе. Забыли — попросите администратора задать новый.</div></div>' + maxCard("или");
  } else if (canReg) {
    h += '<div class="card rgf"><div class="rsteps"><span class="on">1</span><i></i><span>2</span><i></i><span>3</span></div><h2>Новый почтовый ящик</h2>' +
      (inf.domains.length > 1 ? '<div class="lbl">Домен</div><div class="seg" id="rd">' + inf.domains.map((d, i) => '<button data-d="' + e(d) + '" class="' + (i ? "" : "on") + '">@' + e(d) + "</button>").join("") + "</div>" : "") +
      '<div class="lbl">Адрес</div><label class="rgin"><input id="rl" autocomplete="off" autocapitalize="off" autocorrect="off" spellcheck="false" maxlength="40" placeholder="ivan.petrov"><span class="rdom">@' + e(dom0) + "</span></label>" +
      '<div class="rst" id="rst"></div>' +
      '<div class="lbl">Имя — так подписывать письма</div><input id="rn" maxlength="60" autocomplete="name" placeholder="Иван Петров">' +
      '<div class="lbl">Пароль — от 10 символов</div><input id="rp1" type="password" autocomplete="new-password" placeholder="придумайте пароль">' +
      '<input id="rp2" type="password" autocomplete="new-password" placeholder="ещё раз" style="margin-top:8px"><div class="rst" id="rpst"></div>' +
      '<input id="hpx" tabindex="-1" autocomplete="off" aria-hidden="true" style="position:absolute;left:-9999px;width:1px;height:1px;opacity:0">' +
      (inf.quota ? '<div class="rgnote">' + ic("disk") + "<span>Размер ящика — " + inf.quota + " ГБ</span></div>" : "") +
      '<div class="btns"><button class="big" id="rgo" disabled>' + ic("check") + "Создать ящик</button></div></div>" + maxCard("уже есть MAX?");
  } else {
    h += '<div class="card">' + (inf.mode === "req" ? empty("clock", "Ящики выдаются по заявкам", inf.max ? "Заявку принимает бот MAX: войдите через MAX — откроется форма, а ответ администратора придёт в бот." : "Обратитесь к администратору сервера.")
      : empty("lock", "Ящики выдаются по приглашению", "Попросите у администратора ссылку-приглашение.")) + "</div>" + (inf.mode === "req" ? maxCard("заявка через бота") : "");
  }
  M.innerHTML = h;
  M.querySelectorAll("[data-lt]").forEach((b) => (b.onclick = () => { if (b.dataset.lt !== tab) { hap("s"); vLogin(b.dataset.lt); } }));
  if ($("#lgm")) $("#lgm").onclick = maxLogin;
  const F = $("#lgf");
  if (F) {
    const A = $("#lga"), P = $("#lgp"), B = $("#lgo");
    setTimeout(() => A.focus(), 200);
    F.onsubmit = async (ev) => {
      ev.preventDefault();
      if (!A.value.trim() || !P.value) return toast("Введите адрес и пароль", true);
      B.disabled = true;
      try { await pre("wlogin", { addr: A.value.trim(), pass: P.value }); P.value = ""; loggedIn(); }
      catch (x) { fail(x); B.disabled = false; P.select(); }
    };
    return;
  }
  const L = $("#rl");
  if (!L) return;
  const t0 = Date.now();
  let dom = dom0, ok = false, tm = 0, seq = 0;
  const N = $("#rn"), P1 = $("#rp1"), P2 = $("#rp2"), st = $("#rst"), pst = $("#rpst"), go2 = $("#rgo");
  const steps = (n) => document.querySelectorAll(".rsteps span").forEach((x, i) => x.classList.toggle("on", i < n));
  const pOk = () => P1.value.length >= 10 && P1.value === P2.value;
  const upd = () => {
    pst.className = "rst" + (P2.value ? (pOk() ? " ok" : " bad") : "");
    pst.textContent = !P2.value ? "" : P1.value.length < 10 ? "Пароль короче 10 символов" : P1.value !== P2.value ? "Пароли не совпадают" : "Пароль подходит";
    go2.disabled = !(ok && pOk() && N.value.trim());
    steps(ok ? (pOk() && N.value.trim() ? 3 : 2) : 1);
  };
  const chk = () => {
    ok = false; upd();
    const v = L.value; if (!v) { st.className = "rst"; st.textContent = ""; return; }
    st.className = "rst wait"; st.textContent = "Проверяю…";
    clearTimeout(tm); const my = ++seq;
    tm = setTimeout(async () => {
      try { const c = await pre("wregcheck", { login: v, dom: dom }); if (my !== seq) return; ok = c.ok; st.className = "rst " + (ok ? "ok" : "bad"); st.textContent = ok ? c.addr + " свободен" : c.msg; upd(); }
      catch (x) { if (my === seq) { st.className = "rst bad"; st.textContent = x.message; } }
    }, 450);
  };
  L.addEventListener("input", () => { const c = L.value.toLowerCase().replace(/\s+/g, "").replace(/@.*$/, ""); if (c !== L.value) L.value = c; chk(); });
  for (const i of [N, P1, P2]) i.addEventListener("input", upd);
  if ($("#rd")) $("#rd").querySelectorAll("[data-d]").forEach((b) => (b.onclick = () => {
    dom = b.dataset.d; $(".rdom").textContent = "@" + dom; hap("s");
    $("#rd").querySelectorAll("[data-d]").forEach((x) => x.classList.toggle("on", x === b)); chk();
  }));
  go2.onclick = async () => {
    go2.disabled = true;
    try {
      const r = await pre("wreg", { login: L.value, dom: dom, name: N.value.trim(), pass: P1.value, hp: $("#hpx").value, t: Date.now() - t0 });
      P1.value = P2.value = "";
      M.innerHTML = '<div class="card rgok"><div class="cf">' + Array.from({ length: 26 }, (_, i) => '<i style="left:' + ((i * 37) % 100) + "%;animation-delay:" + ((i % 7) * 0.09).toFixed(2) + "s;background:hsl(" + ((i * 47) % 360) + ',80%,60%)"></i>').join("") + "</div>" +
        '<div class="eic big">' + ic("check") + '</div><h2>Ящик готов!</h2><div class="big">' + e(r.addr) + "</div>" +
        '<div class="muted" style="margin:12px 2px 0">Логин — этот адрес, пароль — тот, что вы придумали. С ними же подключается телефон и почтовая программа: всё по шагам во вкладке «Настройка».</div>' +
        '<div class="btns"><button class="big" id="rgn">' + ic("chev") + "Перейти в ящик</button></div></div>";
      hap("n", "success");
      $("#rgn").onclick = loggedIn;
    } catch (x) { fail(x); upd(); }
  };
}
// «Войти через MAX»: QR-код и ссылка на бота; сайт ждёт, пока вход подтвердят в боте
async function maxLogin() {
  let s;
  try { s = await pre("wlstart"); } catch (x) { return fail(x); }
  const sv = String(s.svg || ""), i = sv.indexOf("<svg");
  const m = sheet("<h3>" + MXI() + ' Вход через MAX</h3><p class="muted">На телефоне нажмите «Открыть MAX», на компьютере — наведите камеру телефона на код. В боте нажмите «✅ Да, войти» — и сайт откроется сам.</p>' +
    (i >= 0 ? '<div class="qr">' + sv.slice(i) + "</div>" : "") + '<div class="btns"><button id="wlo">' + ic("share") + 'Открыть MAX</button></div><div class="rst wait" id="wls" style="justify-content:center">Ждём подтверждения в MAX…</div>');
  m.querySelector("#wlo").onclick = () => { try { window.open(s.link, "_blank", "noopener"); } catch (x) { location.href = s.link; } };
  const st = m.querySelector("#wls"), t0 = Date.now();
  while (m.isConnected && Date.now() - t0 < 600e3) {
    await new Promise((ok) => setTimeout(ok, 2000));
    if (!m.isConnected) return;
    try {
      const r = await pre("wlpoll", { code: s.code, key: s.key });
      if (r.wsid) { m.close(); toast("Вход выполнен"); return loggedIn(); }
    } catch (x) { st.className = "rst bad"; st.textContent = x.message; return; }
  }
  if (m.isConnected) { st.className = "rst bad"; st.textContent = "Время вышло — закройте и начните заново"; }
}
// Параметр запуска из ссылки max.ru/бот?startapp=…: m_ID — открыть письмо
const START = (() => { try { return (W && W.initDataUnsafe && W.initDataUnsafe.start_param) || new URLSearchParams(location.search).get("WebAppStartParam") || ""; } catch (x) { return ""; } })();
async function boot(prefsP) {
  $("#ttl").textContent = ME.role === "admin" ? "Панель сервера" : ME.role === "none" ? "Почта" : "Моя почта";
  $("#sub").textContent = ME.host + (ME.name ? " · " + ME.name : "");
  if (ME.role === "none") { $("#tabs").hidden = true; return vReg(); }
  const tabs = ownTabs();
  setTabs(tabs);
  setBadge(ME.requests || 0);
  setUnread(ME.unread || 0);
  fab(ME.role === "admin");
  const om = /^m_([A-Za-z0-9_-]{1,64})$/.exec(START);
  if (om && ME.box) { await go("my"); mailPage(om[1]); return; }
  go(tabs[0]);
  if (ME.role === "user" && prefsP) { await prefsP; if (!PREF.onb) onboard(true); }
}

// ---------- Регистрация: свой ящик прямо в мини-приложении
async function vReg() {
  const M = $("#main");
  M.innerHTML = SK.card(4);
  let r;
  const isPv = !!(PREVIEW && PREVIEW.reg), PA = isPv ? { pv: true } : {};
  try { r = await call("regmeta", PA); } catch (x) { M.innerHTML = errBox(x.message); if ($("#rt")) $("#rt").onclick = vReg; return; }
  if (isPv) {
    const real = r.mode;
    PREVIEW.mode = PREVIEW.mode || real;
    if (PREVIEW.mode === "pend") { r.pend = "ivan.petrov@" + (r.domains[0] || "example.ru"); r.pkind = "new"; } else r.mode = PREVIEW.mode;
    r.realMode = real;
  }
  const first = (ME.name || "").split(" ")[0];
  let dom = r.domains[0] || "";
  const open = r.mode === "open";
  let h = isPv ? '<div class="card"><div class="lbl" style="margin-top:0">Показать экран, когда регистрация…</div><div class="seg" id="pvm">' +
    [["open", "открыта"], ["req", "по заявкам"], ["off", "закрыта"], ["pend", "заявка ждёт"]].map(([k, t]) => '<button data-pm="' + k + '" class="' + (k === PREVIEW.mode ? "on" : "") + '">' + t + (k === r.realMode ? " •" : "") + "</button>").join("") +
    '</div><div class="muted" style="margin-top:8px">• — так сейчас настроено. Это просмотр: проверка адреса работает, а создать ящик или отправить заявку отсюда нельзя.</div></div>' : "";
  h += '<div class="hero rghero"><div class="rgic">' + ic("mail") + '</div><div class="a">' + (first ? "Здравствуйте, " + e(first) + "!" : "Добро пожаловать!") + '</div><div class="h">Почта ' + r.domains.map((d) => "@" + e(d)).join(", ") + " — ящик за минуту</div></div>";
  if (r.pend) {
    h += '<div class="card st-warn"><div class="status"><span class="ic">…</span><div><b>' + (r.pkind === "link" ? "Запрос на привязку отправлен" : "Заявка отправлена") + '</b><div class="muted">' + e(r.pend) + "</div></div></div>" +
      '<div class="muted" style="margin-top:10px">Администратор уже получил её. Как только одобрит — логин и пароль придут в бот MAX, а здесь откроется ваш ящик.</div><div class="btns"><button class="sec" id="rr">' + ic("refresh") + "Проверить</button></div></div>";
  } else if (r.mode === "off") {
    h += '<div class="card">' + empty("lock", "Ящики выдаются по приглашению", "Попросите у администратора ссылку-приглашение: по ней ящик создастся сразу, без ожидания.") + "</div>";
  } else {
    h += '<div class="card rgf"><div class="rsteps"><span class="on">1</span><i></i><span>2</span><i></i><span>3</span></div><h2>Новый почтовый ящик</h2>' +
      (r.domains.length > 1 ? '<div class="lbl">Домен</div><div class="seg" id="rd">' + r.domains.map((d, i) => '<button data-d="' + e(d) + '" class="' + (i ? "" : "on") + '">@' + e(d) + "</button>").join("") + "</div>" : "") +
      '<div class="lbl">Адрес</div><label class="rgin"><input id="rl" autocomplete="off" autocapitalize="off" autocorrect="off" spellcheck="false" maxlength="40" placeholder="ivan.petrov"><span class="rdom">@' + e(dom) + "</span></label>" +
      '<div class="rst" id="rst"></div><div class="chips" id="rsg"></div>' +
      '<div class="lbl">Как подписывать письма</div><input id="rn" maxlength="60" value="' + e(r.name || "") + '" placeholder="Имя и фамилия">' +
      '<div class="rgpv" id="rpv"></div>' +
      '<div class="rgnote">' + (open ? ic("zap") + "<span>Ящик создастся сразу — логин и пароль покажу здесь и пришлю в бот</span>" : ic("clock") + "<span>Заявку подтвердит администратор — ответ придёт в бот MAX</span>") + "</div>" +
      (r.quota ? '<div class="rgnote">' + ic("disk") + "<span>Размер ящика — " + r.quota + " ГБ</span></div>" : "") +
      '<div class="btns"><button class="big" id="rgo" disabled>' + (open ? ic("check") + "Создать ящик" : ic("send") + "Отправить заявку") + "</button></div></div>";
  }
  if (!r.pend) h += '<div class="card"><div class="li" id="rlk">' + '<span class="tic">' + ic("userp") + '</span><div class="t"><div class="a">У меня уже есть ящик</div><div class="muted">привязать его к MAX — подтвердит администратор</div></div>' + ic("chev", "chev") + "</div></div>";
  M.innerHTML = h;
  if (isPv) M.querySelectorAll("[data-pm]").forEach((b) => (b.onclick = () => { PREVIEW.mode = b.dataset.pm; hap("s"); vReg(); }));
  if ($("#rr")) $("#rr").onclick = async () => { if (isPv) return vReg(); ME = await call("me"); if (ME.role !== "none") boot(); else vReg(); };
  if ($("#rlk")) $("#rlk").onclick = regLink;
  const L = $("#rl");
  if (!L) return;
  const N = $("#rn"), st = $("#rst"), go2 = $("#rgo"), sg = $("#rsg");
  let ok = false, tm = 0, seq = 0;
  const pv = () => { const a = (L.value || "имя") + "@" + dom, nm = N.value.trim() || a; $("#rpv").innerHTML = '<span class="muted">Так увидят ваши письма:</span><div class="rgfrom">' + avatar(nm, a) + '<div style="min-width:0"><b>' + e(nm) + '</b><div class="muted">' + e(a) + "</div></div></div>"; };
  const steps = (n) => document.querySelectorAll(".rsteps span").forEach((x, i) => x.classList.toggle("on", i < n));
  const chk = () => {
    const v = L.value; ok = false; go2.disabled = true; pv();
    if (!v) { st.className = "rst"; st.textContent = ""; steps(1); return; }
    st.className = "rst wait"; st.textContent = "Проверяю…";
    clearTimeout(tm);
    const my = ++seq;
    tm = setTimeout(async () => {
      try {
        const c = await call("regcheck", Object.assign({ login: v, dom: dom }, PA));
        if (my !== seq) return;
        ok = c.ok; go2.disabled = !ok;
        st.className = "rst " + (ok ? "ok" : "bad"); st.innerHTML = ic(ok ? "check" : "x") + "<span></span>"; st.lastChild.textContent = ok ? c.addr + " свободен" : c.msg;
        steps(ok ? 2 : 1); if (ok) hap("s");
      } catch (x) { if (my === seq) { st.className = "rst bad"; st.textContent = x.message; } }
    }, 450);
  };
  const sugs = (list) => {
    sg.innerHTML = list.length ? '<span class="muted">Свободны:</span>' + list.map((x) => '<button class="chip" data-s="' + e(x) + '">' + e(x) + "</button>").join("") : "";
    sg.querySelectorAll("[data-s]").forEach((b) => (b.onclick = () => { L.value = b.dataset.s; hap("s"); chk(); }));
  };
  sugs(r.sug || []);
  L.addEventListener("input", () => { const c = L.value.toLowerCase().replace(/\s+/g, "").replace(/@.*$/, ""); if (c !== L.value) L.value = c; chk(); });
  N.addEventListener("input", pv);
  if ($("#rd")) $("#rd").querySelectorAll("[data-d]").forEach((b) => (b.onclick = async () => {
    dom = b.dataset.d; $(".rdom").textContent = "@" + dom; hap("s");
    $("#rd").querySelectorAll("[data-d]").forEach((x) => x.classList.toggle("on", x === b));
    chk();
    try { sugs((await call("regsug", Object.assign({ dom: dom }, PA))).sug); } catch (x) { sugs([]); }
  }));
  pv();
  go2.onclick = async () => {
    if (!ok) return;
    go2.disabled = true;
    try {
      const res = await call("regdo", { login: L.value, dom: dom, name: N.value.trim() });
      steps(3);
      if (res.st === "new") regDone(res, !!r.nc); else { toast("Заявка отправлена"); vReg(); }
    } catch (x) { fail(x); go2.disabled = false; chk(); }
  };
}
// Ящик создан: праздник, пароль один раз, дальше — настройка
function regDone(res, nc) {
  const M = $("#main");
  M.innerHTML = '<div class="card rgok"><div class="cf">' + Array.from({ length: 26 }, (_, i) => '<i style="left:' + ((i * 37) % 100) + "%;animation-delay:" + ((i % 7) * 0.09).toFixed(2) + "s;background:hsl(" + ((i * 47) % 360) + ',80%,60%)"></i>').join("") + "</div>" +
    '<div class="eic big">' + ic("check") + '</div><h2>Ящик готов!</h2><div class="big">' + e(res.addr) + "</div>" +
    '<div class="cp" data-c="' + e(res.addr) + '"><div style="min-width:0"><div class="k">Логин</div><div class="v mono">' + e(res.addr) + "</div></div>" + ic("copy") + "</div>" +
    '<div class="cp" data-c="' + e(res.password) + '"><div style="min-width:0"><div class="k">Пароль — показывается один раз</div><div class="v mono">' + e(res.password) + "</div></div>" + ic("copy") + "</div>" +
    '<div class="muted" style="margin:10px 2px 0">Логин и пароль также отправлены вам в бот MAX. Сохраните пароль в надёжном месте.' + (nc ? " С ним же входите в веб-почту." : "") + "</div>" +
    '<div class="btns"><button class="big" id="rgn">' + ic("chev") + "Перейти в ящик</button></div></div>";
  hap("n", "success");
  M.querySelectorAll("[data-c]").forEach((x) => (x.onclick = () => copyText(x.dataset.c, "Скопировано")));
  $("#rgn").onclick = async () => { try { ME = await call("me"); } catch (x) { return fail(x); } boot(); if (ME.box) setTimeout(() => go("setup"), 50); };
}
function regLink() {
  const m = sheet("<h3>" + ic("userp") + ' Привязать свой ящик</h3><p class="muted">Ящик на этом сервере, который у вас уже есть. Введите его пароль — так видно, что ящик ваш. Один ящик привязывается только к одному человеку.</p>' +
    '<div class="lbl">Адрес</div><input id="lka" type="email" autocapitalize="off" autocomplete="username" placeholder="ivan@' + e(ME.host.replace(/^mail\./, "")) + '"><div class="rst" id="lkst"></div>' +
    '<div class="lbl">Пароль от ящика</div><input id="lkp" type="password" autocomplete="current-password" placeholder="пароль"><div class="btns"><button class="big" id="lks" disabled>' + ic("ok") + "Привязать</button></div>" +
    '<div class="muted" style="margin-top:12px;text-align:center"><a href="#" id="lkr">Не помню пароль — попросить администратора</a></div>');
  const A = m.querySelector("#lka"), P = m.querySelector("#lkp"), B = m.querySelector("#lks"), st = m.querySelector("#lkst");
  let ok = false, seq = 0, tm = 0;
  const upd = () => { B.disabled = !(ok && P.value); };
  const chk = async () => {
    const v = A.value.trim().toLowerCase(), my = ++seq;
    ok = false; upd();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(v)) { st.className = "rst"; st.textContent = ""; return; }
    st.className = "rst wait"; st.textContent = "Проверяю…";
    try {
      const r = await call("reglinkchk", { addr: v });
      if (my !== seq) return;
      ok = r.ok; st.className = "rst " + (r.ok ? "ok" : "bad"); st.innerHTML = r.ok ? ic("check") + "Ящик найден — введите его пароль" : ic("x") + e(r.msg); upd();
    } catch (x) { if (my === seq) { st.className = "rst bad"; st.textContent = x.message; } }
  };
  A.oninput = () => { clearTimeout(tm); tm = setTimeout(chk, 450); };
  P.oninput = upd;
  P.onkeydown = (ev) => { if (ev.key === "Enter" && !B.disabled) B.click(); };
  B.onclick = async () => {
    B.disabled = true;
    try {
      const r = await call("reglink", { addr: A.value.trim(), pass: P.value });
      P.value = ""; m.close(); hap("n", "success"); toast("Ящик " + r.addr + " привязан");
      ME = await call("me"); boot(); if (ME.box) setTimeout(() => go("my"), 50);
    } catch (x) { P.value = ""; fail(x); upd(); P.focus(); }
  };
  m.querySelector("#lkr").onclick = async (ev) => {
    ev.preventDefault();
    if (!ok) return toast("Сначала введите адрес ящика", true);
    try { await call("reglink", { addr: A.value.trim() }); m.close(); toast("Запрос отправлен — ответ придёт в бот"); vReg(); } catch (x) { fail(x); }
  };
  setTimeout(() => A.focus(), 300);
}
function ownTabs() {
  const tabs = ME.role === "admin" ? ["dash", "events", "boxes", "people"] : [];
  if (ME.box) tabs.push("my");
  tabs.push("setup");
  return tabs;
}
function setTabs(tabs) {
  const nav = $("#tabs");
  nav.innerHTML = '<i class="tabind"></i>' + tabs.map((t) => '<button data-t="' + t + '"><b><svg viewBox="0 0 24 24" aria-hidden="true">' + ICO[t] + "</svg></b>" + VIEWS[t][1] + "</button>").join("");
  nav.hidden = false;
  nav.querySelectorAll("button").forEach((b) => (b.onclick = () => { if (b.dataset.t !== TAB) go(b.dataset.t); }));
  FIRST = tabs[0];
}
function previewStart(addr, name) {
  PREVIEW = { a: addr, name: name || "" };
  const pv = $("#pvb");
  pv.innerHTML = ic("eye") + "<span>Как видит <b>" + e(addr) + '</b></span><button id="pvx">Выйти</button>';
  pv.hidden = false;
  $("#pvx").onclick = previewStop;
  $("#ttl").textContent = "Моя почта";
  $("#sub").textContent = ME.host + (name ? " · " + name : "");
  setTabs(["my", "setup"]);
  fab(false);
  hap("n", "success");
  go("my");
  onboard(false);
}
// Экран регистрации глазами человека, у которого ещё нет ящика
function previewReg() {
  PREVIEW = { a: "", name: "", reg: true };
  const pv = $("#pvb");
  pv.innerHTML = ic("eye") + '<span>Как видит <b>новый пользователь</b></span><button id="pvx">Выйти</button>';
  pv.hidden = false;
  $("#pvx").onclick = previewStop;
  $("#ttl").textContent = "Моя почта";
  $("#sub").textContent = ME.host;
  $("#tabs").hidden = true;
  fab(false);
  hap("n", "success");
  scrollTo(0, 0);
  vReg();
}
function previewStop() {
  PREVIEW = null;
  $("#pvb").hidden = true;
  $("#tabs").hidden = false;
  $("#ttl").textContent = "Панель сервера";
  $("#sub").textContent = ME.host + (ME.name ? " · " + ME.name : "");
  setTabs(ownTabs());
  setBadge(ME.requests || 0);
  fab(true);
  go(FIRST);
}
async function pickPreview() {
  let list;
  try { list = (await call("boxes")).boxes; } catch (x) { return fail(x); }
  if (!list.length) return toast("Ящиков пока нет", true);
  const m = sheet("<h3>" + ic("eye") + " Чьими глазами посмотреть?</h3><div class=\"list\">" + list.map((b) => '<div class="li" data-pa="' + e(b.a) + '" data-pn="' + e(b.user || b.name || "") + '">' + avatar(b.name, b.a) + '<div class="t"><div class="a">' + e(b.a) + '</div><div class="muted">' + e(b.user || b.name || "") + "</div></div>" + ic("chev", "chev") + "</div>").join("") + "</div>");
  m.querySelectorAll("[data-pa]").forEach((x) => (x.onclick = () => { m.close(); previewStart(x.dataset.pa, x.dataset.pn); }));
}
start();
})();
</script>
</body>
</html>
APPEOF
  mv "$HOOK_DIR/app/index.html.tmp" "$HOOK_DIR/app/index.html"
  web_client_imgs || true
}

# Картинки почтовых программ для «Настройки»: assets/clients/*.webp из репозитория, обновляются раз в неделю.
# Нет картинки — в приложении вместо неё заглушка.
WEB_IMGS="android-tb android-gmail android-fair iphone-mail iphone-gmail iphone-outlook windows-tb windows-outlook windows-em mac-mail mac-tb mac-outlook web-app web-nc"
web_client_imgs() {
  local base="${GITHUB_REPO_URL%/*}/assets/clients" n f
  [[ "$base" == https://* ]] || return 0
  mkdir -p "$HOOK_DIR/app/img"
  for n in $WEB_IMGS; do
    f="$HOOK_DIR/app/img/$n.webp"
    [[ -s "$f" && -z "$(find "$f" -mtime +7 2>/dev/null)" ]] && continue
    if curl -fsSL -m 20 --max-filesize 1048576 -o "$f.tmp" "$base/$n.webp" 2>/dev/null && [[ "$(head -c 12 "$f.tmp" | tail -c 4)" == "WEBP" ]]; then
      mv -f "$f.tmp" "$f"
    else
      rm -f "$f.tmp"
    fi
  done
}

web_units() {
  cat >"$WEB_SVC" <<EOF
[Unit]
Description=JS Mail: запросы веб-панели и мини-приложения MAX
StartLimitIntervalSec=0

[Service]
Type=oneshot
ExecStart=$LINK_PATH web handle
StandardOutput=append:$WEB_LOG
StandardError=append:$WEB_LOG
EOF
  cat >"$WEB_PATHU" <<EOF
[Unit]
Description=JS Mail: ожидание запросов веб-панели

[Path]
PathExistsGlob=$HOOK_DIR/req/*.json
TriggerLimitIntervalSec=1s
TriggerLimitBurst=100

[Install]
WantedBy=multi-user.target
EOF
  mkdir -p "$HOOK_DIR/req" "$HOOK_DIR/resp"
  systemctl daemon-reload
  systemctl enable js-mail-web.path >/dev/null 2>&1 || true
  systemctl restart js-mail-web.path
}

web_selftest() {
  local kopt=()
  [[ "${JS_HOOK_INSECURE:-0}" == "1" ]] && kopt=(-k)
  [[ "$(curl -sS -m 10 "${kopt[@]}" -o /dev/null -w '%{http_code}' --resolve "$MAIL_HOSTNAME:443:127.0.0.1" "$(web_url)" 2>/dev/null)" == "200" ]]
}

# Включение: страница, контейнер, путь в NPM, служба запросов, самопроверка. Ошибка — в stdout
web_enable() {
  local i
  max_configured || { echo "сначала подключите MAX: js-mail notify-setup"; return 1; }
  hook_load
  WEB_ON=1
  web_write_app
  hook_container || { echo "не запустился контейнер $HOOK_NAME (нет образа $NPM_IMAGE?)"; return 1; }
  local e; e=$(npm_hook_location on) || { echo "${e:-не удалось добавить путь в NPM для $MAIL_HOSTNAME}"; return 1; }
  web_units
  for i in 1 2 3 4 5 6 7 8 9 10; do web_selftest && break; sleep 2; done
  web_selftest || { echo "$(web_url) не открывается: нужен действующий сертификат Let's Encrypt для $MAIL_HOSTNAME"; return 1; }
}

web_disable() {
  WEB_ON=0
  systemctl disable --now js-mail-web.path >/dev/null 2>&1 || true
  rm -f "$WEB_SVC" "$WEB_PATHU"; systemctl daemon-reload 2>/dev/null || true
  hook_load
  if [[ "${MAX_HOOK:-0}" == "1" ]]; then
    hook_container >/dev/null 2>&1 || true
  else
    docker rm -f "$HOOK_NAME" >/dev/null 2>&1 || true
    npm_hook_location off >/dev/null 2>&1 || true
  fi
}

# После обновления js-mail и из проверки: свежая страница, контейнер, путь, служба
web_sync() {
  web_on || return 0
  hook_load
  web_write_app
  hook_container >/dev/null 2>&1 || true
  web_selftest || npm_hook_location on >/dev/null 2>&1 || true
  [[ -f "$WEB_PATHU" ]] || web_units
}

# Панель включается сама один раз, если всё для неё есть (MAX и сертификат)
web_autoenable() {
  [[ -z "${WEB_ON:-}" ]] && max_configured && mail_cert_ok || return 0
  if web_enable >/dev/null 2>&1; then WEB_ON=1; else web_disable; WEB_ON=""; fi
  save_notify
}

# Одноразовая ссылка входа в панель для человека из MAX (10 минут)
web_login_link() {
  local t
  web_on || return 1
  t=$(openssl rand -hex 16)
  mkdir -p "$HOOK_DIR/tokens"
  printf '%s %s\n' "$1" "$(( $(date +%s) + 600 ))" >"$HOOK_DIR/tokens/$t.tmp" && mv "$HOOK_DIR/tokens/$t.tmp" "$HOOK_DIR/tokens/$t"
  printf '%s#t=%s' "$(web_url)" "$t"
}

# web_file_put ИМЯ ТИП (содержимое — stdin) → ссылка на одноразовый файл (15 минут)
web_file_put() {
  local t
  web_on || return 1
  t=$(openssl rand -hex 16)
  mkdir -p "$HOOK_DIR/files"
  cat >"$HOOK_DIR/files/$t.tmp"
  printf '%s\n%s\n' "$2" "$1" >"$HOOK_DIR/files/$t.meta"
  mv "$HOOK_DIR/files/$t.tmp" "$HOOK_DIR/files/$t"
  printf 'https://%s/js-mail-app/f/%s' "$MAIL_HOSTNAME" "$t"
}

# Ссылка на профиль для iPhone/Mac: с новым паролем приложения
profile_link() { # АДРЕС [ИМЯ]
  local sec
  web_on || return 1
  sec=$(mb_app_create "$1" "iPhone/Mac (профиль) $(date '+%d.%m %H:%M')") || return 2
  mobileconfig "$1" "$sec" "${2:-}" | web_file_put "mail-${1%@*}.mobileconfig" "application/x-apple-aspen-config"
}

# Кнопка «Панель»: мини-приложение (если подключено в business.max.ru) или ссылка в браузер
web_button() { # UID → «текст|действие» для kb_row
  web_on || return 1
  if [[ "${WEB_MAXAPP:-0}" == "1" && -n "$(bot_username)" ]]; then printf '📊 Панель|@app'
  else printf '📊 Панель|u/web'; fi
}

# ---- Обработка запросов панели ----------------------------------------------------
web_handle() {
  local f id q out n=0
  exec 7>"$BASE_DIR/web.lock"
  flock -n 7 || return 0
  mkdir -p "$HOOK_DIR/resp"
  while compgen -G "$HOOK_DIR/req/*.json" >/dev/null && (( n < 500 )); do
    for f in "$HOOK_DIR"/req/*.json; do
      [[ -f "$f" ]] || continue
      n=$(( n + 1 ))
      id="${f##*/}"; q=$(<"$f"); rm -f "$f"
      out=$( (web_api "$q") 2>>"$WEB_LOG" ) || true
      jq -e 'type == "object"' >/dev/null 2>&1 <<<"$out" || out='{"error":"Внутренняя ошибка сервера"}'
      printf '%s' "$out" >"$HOOK_DIR/resp/$id.tmp" && mv "$HOOK_DIR/resp/$id.tmp" "$HOOK_DIR/resp/$id"
    done
  done
}

werr() { jq -cn --arg e "$1" '{error: $e}'; }

web_api() {
  local q="$1" uid nm act args role=none box out rc=0 a np x
  uid=$(jq -r '.uid // empty' <<<"$q"); nm=$(jq -r '.name // empty' <<<"$q")
  act=$(jq -r '.action // "me"' <<<"$q"); args=$(jq -c '.args // {} | if type == "object" then . else {} end' <<<"$q")
  # До входа: сайт без MAX
  if [[ -n "$(jq -r '.pre // empty' <<<"$q")" ]]; then
    printf '%s pre %s\n' "$(date -Is)" "$(jq -r '.pre' <<<"$q")" >&2
    web_pre "$(jq -r '.pre' <<<"$q")" "$(jq -r '.ip // ""' <<<"$q")" "$args"; return
  fi
  # Вход на сайте паролем ящика: действует, пока пароль не сменили
  local wbox wiat pt
  wbox=$(jq -r '.wbox // "" | ascii_downcase' <<<"$q")
  if [[ -n "$wbox" ]]; then
    wiat=$(jq -r '.iat // 0 | tonumber? // 0 | floor' <<<"$q")
    valid_email "$wbox" && [[ -n "$(mb_resolve "$wbox")" ]] || { werr auth; return; }
    pt=$(pass_ts_get "$wbox"); [[ "$pt" =~ ^[0-9]+$ ]] || pt=0
    (( pt <= wiat )) || { werr auth; return; }
    uid="w$(printf '%s' "$wbox" | md5sum | cut -c1-12)"
    [[ -n "$nm" ]] || nm=$(mu_line_addr "$wbox" 2>/dev/null | cut -f4 | sed 's/^-$//')
  fi
  [[ "$uid" =~ ^[0-9]+$ || -n "$wbox" ]] || { werr auth; return; }
  [[ -z "$wbox" && " $MAX_ADMINS " == *" $uid "* ]] && role="admin"
  if [[ -n "$wbox" ]]; then box="$wbox"; else box=$(mu_addr "$uid" 2>/dev/null || true); fi
  if [[ -n "$box" && -z "$(mb_resolve "$box")" ]]; then box=""; fi
  [[ "$role" == "none" && -n "$box" ]] && role=user
  printf '%s %s %s %s\n' "$(date -Is)" "$uid" "$role" "$act" >&2
  [[ -z "$nm" ]] || [[ -n "$(bot_people_name "$uid")" ]] || [[ "$role" != "admin" ]] || bot_people_set "$uid" admin "$nm"
  [[ -n "$nm" ]] || nm=$(bot_people_name "$uid")
  [[ -n "$nm" ]] || nm=$(mu_line "$uid" 2>/dev/null | cut -f4 | sed 's/^-$//')
  case "$act" in
    me)
      [[ -z "$box" ]] || seen_mark "$box" "$(if [[ -n "$wbox" ]]; then echo web; else echo app; fi)" 2>/dev/null || true
      local ncu=""
      nc_ready && ncu="https://$NC_DOMAIN"
      local mrq=0
      [[ "$role" == "admin" ]] && mrq=$(req_count)
      local mun=0 mid
      if [[ -n "$box" ]] && mid=$(mb_resolve "$box") && [[ -n "$mid" ]]; then
        mun=$(jm "$(jq -cn --arg i "$mid" '[["Mailbox/get", {accountId: $i, properties: ["role", "unreadEmails"]}, "0"]]')" 2>/dev/null \
          | jq -r '[.methodResponses[0][1].list[] | select(.role == "inbox") | .unreadEmails][0] // 0' 2>/dev/null) || mun=0
      fi
      jq -cn --arg r "$role" --arg n "$nm" --arg h "$MAIL_HOSTNAME" --arg v "$JS_VERSION" --arg b "$box" --arg nc "$ncu" --argjson rq "${mrq:-0}" --arg un "${mun:-0}" --arg w "${wbox:+1}" \
        '{role: $r, name: $n, host: $h, version: $v, box: $b, nc: $nc, requests: $rq, unread: ($un | tonumber? // 0), web: ($w == "1")}'
      return ;;
  esac
  case "$act" in
    regmeta|regcheck|regsug|regdo|reglink|reglinkchk)
      # Администратор может посмотреть экран регистрации глазами нового пользователя (только чтение)
      if [[ -n "$box" ]]; then
        { [[ "$role" == admin && "$act" =~ ^reg(meta|check|sug)$ ]] && jq -e '.pv == true' >/dev/null 2>&1 <<<"$args"; } \
          || { werr "У вас уже есть ящик"; return; }
      fi
      web_reg "$act" "$uid" "$nm" "$args"; return ;;
  esac
  [[ "$role" != "none" ]] || { werr "Нет доступа"; return; }
  if [[ -n "$wbox" && "$act" =~ ^(mywatch|mywprefs)$ ]]; then werr "Уведомления приходят в MAX — войдите через MAX, чтобы их включить"; return; fi
  case "$act" in
    dash|boxes|box|box_more|adm_qr|adm_pass|adm_send|adm_job|adm_jobst|adm_boxadd|adm_users|adm_regok|adm_regno|adm_regquota|adm_regtoggle|adm_regmode|adm_regweb|adm_news|adm_invadd|adm_invdel|adm_unlink|adm_health|adm_events|adm_mb|adm_bot|adm_botwait)
      [[ "$role" == "admin" ]] || { werr "Только для администратора"; return; } ;;
    my|my_more|mypass|myapp|myvac|myfwd|mywatch|mysig|profile|mymails|mymail|mymailact|myfolders|myclean|myappdel|mynotme|myask|mychat|mywprefs|myqr|myquotareq|mysend|myatt|myfolder|mylogoutall|mywelcome) [[ -n "$box" ]] || { werr "Ящик не привязан"; return; } ;;
    news) ;;
    *) werr "Неизвестное действие"; return ;;
  esac
  case "$act" in
    dash) web_dash ;;
    news) jq -cn --argjson n "$(news_json 30)" '{news: $n}' ;;
    adm_news)
      local nop nt nb nid
      nop=$(jq -r '.op // "list"' <<<"$args")
      case "$nop" in
        list) ;;
        add)
          nt=$(jq -r '.t // "" | .[0:120]' <<<"$args"); nb=$(jq -r '.b // "" | .[0:3000]' <<<"$args")
          nt="${nt#"${nt%%[![:space:]]*}"}"
          [[ -n "$nt" && -n "${nb//[[:space:]]/}" ]] || { werr "Нужны заголовок и текст"; return; }
          nid=$(news_add "$nt" "$nb")
          if [[ "$(jq -r '.send // false' <<<"$args")" == "true" ]] && max_configured; then news_spawn "$nid"; fi ;;
        del|send)
          nid=$(jq -r '.id // ""' <<<"$args")
          [[ "$nid" =~ ^[0-9a-f]{12}$ ]] || { werr "Новость не найдена"; return; }
          if [[ "$nop" == del ]]; then news_del "$nid"
          else max_configured || { werr "Бот MAX не подключён"; return; }; news_spawn "$nid"; fi ;;
        *) werr "Неизвестное действие"; return ;;
      esac
      jq -cn --argjson n "$(news_json 30)" --arg b "$(max_configured && echo 1)" --arg u "$(awk -F'\t' '$2 ~ /^(-?[0-9]+|u[0-9]+)$/' "$MU_FILE" 2>/dev/null | wc -l)" \
        '{ok: true, news: $n, bot: ($b == "1"), users: ($u | tonumber? // 0)}' ;;
    boxes) web_boxes ;;
    box)
      a=$(jq -r '.addr // ""' <<<"$args"); a="${a,,}"
      valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
      jq -cn --argjson b "$(web_box "$a" full)" '{box: $b}' ;;
    my) jq -cn --argjson b "$(web_box "$box")" --argjson wp "$(wp_json "$uid")" --argjson ask "$(ask_unread "$uid")" --argjson nw "$(news_json 1)" '{box: ($b + {wp: $wp, ask: $ask, news: ($nw[0] // null)})}' ;;
    mymails)
      a=$(jq -r '.pos // 0 | tonumber? // 0 | floor | if . < 0 then 0 else . end' <<<"$args")
      web_mails "$box" "$a" "$(jq -r '.box // ""' <<<"$args")" ;;
    mymail) web_mail "$box" "$(jq -r '.id // ""' <<<"$args")" ;;
    mymailact)
      a=$(jq -r '.op // ""' <<<"$args")
      [[ "$a" =~ ^(unread|read|spam|notspam|restore|del|move)$ ]] || { werr "Неизвестное действие"; return; }
      out=$(mb_mail_act "$box" "$(jq -r '.id // ""' <<<"$args")" "$a" "$(jq -r '.to // ""' <<<"$args")" 2>&1) || { werr "$(bot_out 1 <<<"$out" | sed 's/^[[:space:]]*✖[[:space:]]*//; s/[[:space:]]*$//')"; return; }
      jq -cn --arg m "$out" --arg op "$a" '{ok: true, message: $m, gone: ($op | IN("spam", "notspam", "restore", "del", "move"))}' ;;
    myfolders) web_folders "$box" ;;
    myclean)
      a=$(jq -r '.role // ""' <<<"$args")
      [[ "$a" == trash || "$a" == junk ]] || { werr "Очистить можно корзину или спам"; return; }
      out=$(mb_clean "$box" "$a" 2>&1) || { werr "$(bot_out 1 <<<"$out" | sed 's/^[[:space:]]*✖[[:space:]]*//; s/[[:space:]]*$//')"; return; }
      jq -cn --arg n "$out" '{ok: true, n: ($n | tonumber? // 0)}' ;;
    mysend)
      local sf="$BASE_DIR/send-$uid" now
      now=$(date +%s)
      if [[ -r "$sf" ]] && (( $(awk -v t=$(( now - 3600 )) '$1 > t' "$sf" | wc -l) >= 40 )); then werr "Слишком много писем за час — подождите немного"; return; fi
      MS_NAME="$nm" mb_mail_send "$box" "$args" || { werr "$MS_ERR"; return; }
      { [[ -r "$sf" ]] && awk -v t=$(( now - 3600 )) '$1 > t' "$sf"; echo "$now"; } >"$sf.tmp" && mv -f "$sf.tmp" "$sf"
      jq -cn '{ok: true, message: "Письмо отправлено"}' ;;
    myatt)
      local ai an at as tf
      a=$(jq -r '.id // ""' <<<"$args"); ai=$(jq -r '.n // 0 | tonumber? // 0 | floor' <<<"$args")
      [[ "$a" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || { werr "Нет такого письма"; return; }
      x=$(jm "$(jq -cn --arg i "$(mb_resolve "$box")" --arg e "$a" '[["Email/get", {accountId: $i, ids: [$e], properties: ["attachments"]}, "0"]]')" 2>/dev/null         | jq -c --argjson n "$ai" '[.methodResponses[0][1].list[0].attachments[]? | select(.type != "message/delivery-status")][$n] // empty') || x=""
      [[ -n "$x" ]] || { werr "Вложение не найдено"; return; }
      an=$(jq -r '.name // (if .type == "message/rfc822" then "письмо.eml" else "вложение" end) | gsub("[/\\\r\n]"; "_")' <<<"$x")
      at=$(jq -r '.type // "application/octet-stream"' <<<"$x"); as=$(jq -r '.size // 0' <<<"$x")
      (( as <= 26214400 )) || { werr "Файл больше 25 МБ — откройте его в почтовой программе"; return; }
      [[ "$at" =~ ^[A-Za-z0-9.+/-]{3,100}$ ]] || at="application/octet-stream"
      tf=$(mktemp)
      if ! mb_blob "$(mb_resolve "$box")" "$(jq -r '.blobId' <<<"$x")" "$an" "$at" >"$tf" 2>/dev/null || [[ ! -s "$tf" ]]; then rm -f "$tf"; werr "Не удалось скачать вложение"; return; fi
      x=$(web_file_put "$an" "$at" <"$tf"); rm -f "$tf"
      [[ -n "$x" ]] || { werr "Не удалось подготовить файл"; return; }
      jq -cn --arg u "$x" '{url: $u}' ;;
    myfolder)
      a=$(jq -r '.op // ""' <<<"$args")
      [[ "$a" =~ ^(add|ren|del)$ ]] || { werr "Неизвестное действие"; return; }
      mb_folder "$box" "$a" "$(jq -r '.id // ""' <<<"$args")" "$(jq -r '.name // ""' <<<"$args")" || { werr "$MS_ERR"; return; }
      jq -cn --arg op "$a" '{ok: true, message: ({add: "Папка создана", ren: "Папка переименована", del: "Папка удалена"}[$op])}' ;;
    mylogoutall)
      local aid apps
      aid=$(mb_resolve "$box")
      np=$(gen_password)
      out=$(MB_PASSWORD="$np" mb_passwd "$box" 2>&1) || { werr "Пароль не изменён: $(bot_out 2 <<<"$out" | tr '\n' ' ')"; return; }
      apps=$(jm "$(jq -cn --arg i "$aid" '[["x:AppPassword/query", {accountId: $i}, "0"]]')" 2>/dev/null | jq -c '.methodResponses[0][1].ids // []') || apps='[]'
      [[ "$apps" == "[]" ]] || jm "$(jq -cn --arg i "$aid" --argjson l "$apps" '[["x:AppPassword/set", {accountId: $i, destroy: $l}, "0"]]')" >/dev/null 2>&1 || true
      jq -cn --arg p "$np" --argjson n "$(jq 'length' <<<"$apps")" '{ok: true, password: $p, apps: $n}' ;;
    mywelcome)
      mb_welcome "$box" "$nm"; x=$?
      (( x == 0 )) || { werr "$( (( x == 2 )) && echo "Во «Входящих» уже есть письма" || echo "Не получилось — попробуйте позже")"; return; }
      jq -cn '{ok: true}' ;;
    myappdel)
      a=$(jq -r '.id // ""' <<<"$args")
      [[ "$a" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || { werr "Нет такого пароля"; return; }
      jm "$(jq -cn --arg i "$(mb_resolve "$box")" --arg p "$a" '[["x:AppPassword/set", {accountId: $i, destroy: [$p]}, "0"]]')" >/dev/null 2>&1 \
        || { werr "Пароль не удалён"; return; }
      jq -cn '{ok: true}' ;;
    mynotme)
      local ip
      ip=$(jq -r '.ip // ""' <<<"$args"); [[ "$ip" =~ ^[0-9A-Fa-f:.]{2,45}$ ]] || ip=""
      np=$(gen_password)
      out=$(MB_PASSWORD="$np" mb_passwd "$box" 2>&1) || { werr "Пароль не изменён: $(bot_out 2 <<<"$out" | tr '\n' ' ')"; return; }
      max_send "$(mx_msg "⚠️" "Пользователь сообщил о чужом входе" "👤 $(h "${nm:-$uid}") · 📮 $(h "$(nolink "$box")")" "${ip:+🌐 IP: <code>$ip</code>}" "" \
        "Пароль ящика уже сменён из мини-приложения. Старые пароли приложений продолжают работать — при сомнении удалите их." \
        "Проверить: <code>js-mail maillog $box</code>")" \
        "$( [[ -n "$ip" ]] && kb "$(kb_row "🚫 Заблокировать IP|ask:block:$ip" "📮 Ящик|e/mb:$box")" || kb "$(kb_row "📮 Ящик|e/mb:$box")")" >/dev/null 2>&1 || true
      jq -cn --arg p "$np" '{ok: true, password: $p}' ;;
    myask)
      local af="$BASE_DIR/ask-$uid" now
      a=$(jq -r '.text // ""' <<<"$args"); a="${a:0:1500}"
      [[ -n "${a//[[:space:]]/}" ]] || { werr "Напишите, что случилось"; return; }
      now=$(date +%s)
      if [[ -r "$af" ]] && (( $(awk -v t=$(( now - 3600 )) '$1 > t' "$af" | wc -l) >= 5 )); then werr "Слишком много сообщений за час — дождитесь ответа"; return; fi
      { [[ -r "$af" ]] && awk -v t=$(( now - 3600 )) '$1 > t' "$af"; echo "$now"; } >"$af.tmp" && mv -f "$af.tmp" "$af"
      max_send "$(mx_msg "💬" "Вопрос от пользователя" "👤 $(h "${nm:-без имени}") · 📮 $(h "$(nolink "$box")")" "${wbox:+🌐 С сайта, без MAX — ответ придёт ему на сайт и письмом в ящик}" "" "$(h "$a")")" \
        "$(kb "$(kb_row "✍️ Ответить|wait:ureply:$uid" "📮 Ящик|e/mb:$box")")" >/dev/null 2>&1 || { werr "Не удалось отправить — попробуйте позже"; return; }
      ask_log "$uid" u "$a" "$box" "${nm:-}" || true
      jq -cn '{ok: true}' ;;
    mychat)
      local cf="$ASK_DIR/$uid"
      if [[ -r "$cf" ]]; then
        date +%s >"$cf.seen"
        jq -cs '{msgs: .}' "$cf" 2>/dev/null || jq -cn '{msgs: []}'
      else jq -cn '{msgs: []}'; fi ;;
    myquotareq)
      x=$(jq -r '.gb // "" | tostring' <<<"$args")
      q_gb_ok "$x" || { werr "Выберите размер"; return; }
      local qw qc
      read -r qc _ < <(q_now "$box")
      (( qc > 0 )) || { werr "У ящика нет ограничения по размеру"; return; }
      (( x == 0 || x > qc )) || { werr "Выберите размер больше нынешнего ($qc ГБ)"; return; }
      qw=$(q_req_wait "$uid")
      (( qw == 0 )) || { werr "Запрос уже отправлен — повторить можно через $(( (qw + 3599) / 3600 )) ч"; return; }
      q_req_send "$uid" "$box" "$x" "$nm" >/dev/null 2>&1 || { werr "Не удалось отправить — попробуйте позже"; return; }
      touch "$BASE_DIR/qreq-$uid"
      jq -cn '{ok: true}' ;;
    mywprefs)
      local wq wf wp w
      wq=$(jq -r '.quiet // ""' <<<"$args")
      if [[ -n "$wq" ]]; then
        [[ "$wq" =~ ^([0-9]{1,2})-([0-9]{1,2})$ ]] && (( 10#${BASH_REMATCH[1]} < 24 && 10#${BASH_REMATCH[2]} < 24 )) || { werr "Тихие часы — например 23-8"; return; }
      fi
      wp=$(jq -r 'if .prev == false then "0" else "1" end' <<<"$args")
      wf=""
      for w in $(jq -r '.from // ""' <<<"$args" | tr ',;\n' '   ' | tr 'A-Z' 'a-z'); do
        [[ "$w" =~ ^@?[a-z0-9._%+-]*@?[a-z0-9.-]+\.[a-z]{2,}$ ]] || { werr "Не похоже на адрес или домен: $w"; return; }
        wf+="${wf:+, }$w"
      done
      (( $(wc -w <<<"${wf//,/ }") <= 30 )) || { werr "Не больше 30 адресов"; return; }
      tsv_set "$WP_FILE" "$uid"$'\t'"$wq"$'\t'"$wp"$'\t'"$wf"
      jq -cn '{ok: true}' ;;
    myqr)
      local t u=""
      command -v qrencode >/dev/null 2>&1 || { werr "Нет программы qrencode — попросите администратора обновить сервер"; return; }
      case "$(jq -r '.kind // ""' <<<"$args")" in
        profile)
          u=$(profile_link "$box" "$nm") || { werr "Не удалось создать профиль: у ящика уже 5 паролей приложений?"; return; }
          t="$u" ;;
        android)
          t=$(printf 'Почта %s\nСервер: %s\nЛогин: %s\nIMAP: 993, SSL/TLS\nSMTP: 465, SSL/TLS' "$box" "$MAIL_HOSTNAME" "$box") ;;
        vcard)
          local fn="${nm:-${box%@*}}"; fn="${fn//\\/}"; fn="${fn//;/\\;}"; fn="${fn//,/\\,}"
          t=$(printf 'BEGIN:VCARD\nVERSION:3.0\nFN:%s\nEMAIL;TYPE=INTERNET:%s\nEND:VCARD' "$fn" "$box") ;;
        *) werr "Неизвестный QR-код"; return ;;
      esac
      jq -cn --arg s "$(qr_svg "$t")" --arg u "$u" '{svg: $s, url: $u}' ;;
    my_more) web_box_more "$box" ;;
    box_more)
      a=$(jq -r '.addr // ""' <<<"$args"); a="${a,,}"
      valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
      web_box_more "$a" ;;
    adm_qr)
      a=$(jq -r '.text // ""' <<<"$args")
      [[ "$a" =~ ^https://max\.ru/[A-Za-z0-9_]+\?start=[A-Za-z0-9]+$ ]] || { werr "QR-код делается только для ссылок-приглашений"; return; }
      command -v qrencode >/dev/null || { werr "Нет программы qrencode — на сервере: sudo apt install qrencode"; return; }
      jq -cn --arg s "$(qrencode -t SVG -m 1 -l M --rle -o - "$a" 2>/dev/null)" '{svg: $s}' ;;
    adm_pass|mypass)
      a="$box"; [[ "$act" == "adm_pass" ]] && a=$(jq -r '.addr // ""' <<<"$args")
      a="${a,,}"; valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
      np=$(gen_password)
      out=$(MB_PASSWORD="$np" mb_passwd "$a" 2>&1) || { werr "Пароль не изменён: $(bot_out 3 <<<"$out" | tr '\n' ' ')"; return; }
      jq -cn --arg p "$np" '{ok: true, password: $p}' ;;
    adm_send)
      a=$(jq -r '.addr // ""' <<<"$args"); a="${a,,}"
      valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
      out=$(mb_send "$a" "$(jq -r 'if .on then "on" else "off" end' <<<"$args")" 2>&1) || { werr "$(bot_out 3 <<<"$out" | tr '\n' ' ')"; return; }
      jq -cn '{ok: true}' ;;
    adm_jobst) jq -cn --argjson j "$(web_jobst)" '{job: $j}' ;;
    adm_boxadd)
      local bl bd bn bq
      bl=$(jq -r '.local // ""' <<<"$args"); bl="${bl,,}"; bl="${bl//[[:space:]]/}"
      bd=$(jq -r '.domain // ""' <<<"$args"); bd="${bd,,}"
      if [[ "$bl" == *@* ]]; then bd="${bl#*@}"; bl="${bl%%@*}"; fi
      bn=$(jq -r '.name // "" | gsub("[\\r\\n\\t]"; " ")' <<<"$args"); bn="${bn:0:80}"
      bq=$(jq -r '.q // 0 | tonumber? // -1 | floor | tostring' <<<"$args")
      [[ -n "$bl" ]] || { werr "Укажите имя ящика"; return; }
      is_mail_domain "$bd" || { werr "Нет такого домена"; return; }
      [[ "$bq" =~ ^[0-9]+$ ]] && (( bq <= 10000 )) || { werr "Квота — целое число ГБ (0 — без ограничения)"; return; }
      np=$(gen_password)
      out=$(MB_PASSWORD="$np" MB_QUOTA_GB="$bq" ASSUME_YES=1 mb_add "$bl@$bd" "$bn" </dev/null 2>&1) || { werr "$(bot_out 2 <<<"$out" | sed 's/^[[:space:]]*[✖✔›]*[[:space:]]*//' | tr '\n' ' ' | sed 's/ *$//')"; return; }
      jq -cn --arg a "$bl@$bd" --arg p "$np" '{ok: true, addr: $a, password: $p}' ;;
    adm_job)
      a=$(jq -r '.job // ""' <<<"$args")
      if job_busy; then werr "Уже выполняется другая операция — дождитесь её окончания"; return; fi
      case "$a" in
        update|selfupdate)
          jq -cn --arg a "$a" --arg t "$(date +%s)" '{act: $a, t0: ($t | tonumber), state: "queued"}' >"$BASE_DIR/job-state" 2>/dev/null || true
          : >"$BASE_DIR/job-step" 2>/dev/null || true
          bot_spawn "$MAX_CHAT_ID" "$a"
          jq -cn --arg a "$a" '{message: (if $a == "update" then "Обновление запущено" else "Обновляю JS Mail" end), track: true}' ;;
        health)   bot_spawn "$MAX_CHAT_ID" health; jq -cn '{message: "Проверка запущена — итог придёт в MAX через минуту"}' ;;
        testsend) bot_spawn "$MAX_CHAT_ID" testsend; jq -cn '{message: "Тестовое письмо отправляется — отчёт придёт в MAX"}' ;;
        testru)   bot_spawn "$MAX_CHAT_ID" testru; jq -cn '{message: "Проверяю Яндекс и Mail.ru — итог придёт в MAX"}' ;;
        synccerts) bot_spawn "$MAX_CHAT_ID" synccerts; jq -cn '{message: "Передаю сертификаты в почту — итог придёт в MAX"}' ;;
        backup)   s3_configured || { werr "Бэкапы не настроены"; return; }
                  bot_spawn "$MAX_CHAT_ID" backup; jq -cn '{message: "Бэкап запущен — итог придёт в MAX"}' ;;
        *) werr "Неизвестное действие" ;;
      esac ;;
    adm_users) web_users ;;
    adm_health) web_health ;;
    adm_events) web_events ;;
    adm_mb) web_mb "$args" ;;
    adm_bot) web_bot "$args" ;;
    adm_botwait) web_botwait "$args" ;;
    adm_regok|adm_regno)
      a=$(jq -r '.id // ""' <<<"$args")
      [[ "$a" =~ ^[A-Za-z0-9]+$ ]] || { werr "Нет такой заявки"; return; }
      x=$(jq -r '.q // "" | tostring' <<<"$args")
      [[ -z "$x" ]] || q_gb_ok "$x" || { werr "Размер — целое число ГБ (0 — без ограничения)"; return; }
      out=$(RC_QUOTA="$x" reg_decide "$a" "${act#adm_reg}") || { werr "$out"; return; }
      jq -cn --arg m "$out" '{ok: true, message: $m}' ;;
    adm_regquota)
      x=$(jq -r '.gb // "" | tostring' <<<"$args")
      q_gb_ok "$x" || { werr "Размер — целое число ГБ (0 — без ограничения)"; return; }
      reg_load; REG_QUOTA="$x"; reg_save
      jq -cn --arg m "Новым ящикам: $(q_label "$x")" '{ok: true, message: $m}' ;;
    adm_regtoggle)
      reg_load; if [[ "$REG_ON" == "1" ]]; then REG_ON=0; else REG_ON=1; fi; reg_save
      jq -cn --arg o "$REG_ON" '{ok: true, on: ($o == "1")}' ;;
    adm_regweb)
      reg_load; if [[ "$REG_WEB" == "1" ]]; then REG_WEB=0; else REG_WEB=1; fi; reg_save
      jq -cn --arg w "$REG_WEB" '{ok: true, web: ($w == "1")}' ;;
    adm_regmode)
      reg_load; reg_mode_set "$(jq -r '.mode // ""' <<<"$args")" || { werr "Неизвестный режим"; return; }
      jq -cn --arg m "$(reg_mode)" '{ok: true, mode: $m}' ;;
    adm_invadd)
      a=$(jq -r '.domain // ""' <<<"$args"); a="${a,,}"
      is_mail_domain "$a" || { werr "Нет такого домена"; return; }
      local ivn ivd
      ivn=$(jq -r '.n // 10 | tonumber? // 10 | floor' <<<"$args"); ivd=$(jq -r '.days // 7 | tonumber? // 7 | floor' <<<"$args")
      (( ivn >= 1 && ivn <= 500 && ivd >= 1 && ivd <= 90 )) || { werr "Человек: 1–500, дней: 1–90"; return; }
      a=$(inv_new "$a" "$ivn" "$ivd")
      jq -cn --arg c "$a" --arg l "$(inv_link "$a")" '{ok: true, code: $c, link: $l}' ;;
    adm_invdel)
      a=$(jq -r '.code // ""' <<<"$args")
      [[ "$a" =~ ^j[0-9a-f]{10}$ ]] || { werr "Нет такого приглашения"; return; }
      tsv_del "$INV_FILE" 1 "$a"; jq -cn '{ok: true}' ;;
    adm_unlink)
      a=$(jq -r '.uid // "" | tostring' <<<"$args")
      [[ "$a" =~ ^[0-9]+$ ]] && mu_line "$a" >/dev/null || { werr "Нет такого пользователя"; return; }
      tsv_del "$MU_FILE" 1 "$a"; jq -cn '{ok: true}' ;;
    myapp)
      a=$(jq -r '.desc // "" | gsub("[\\r\\n\\t]"; " ")' <<<"$args"); a="${a:0:60}"
      np=$(mb_app_create "$box" "${a:-Панель $(date '+%d.%m %H:%M')}") || { werr "Не удалось: у ящика уже 5 паролей приложений?"; return; }
      jq -cn --arg p "$np" '{ok: true, password: $p}' ;;
    myvac)
      if [[ "$(jq -r '.on // false' <<<"$args")" == "true" ]]; then
        a=$(jq -r '.text // ""' <<<"$args"); a="${a:0:2000}"
        [[ -n "${a//[[:space:]]/}" ]] || { werr "Напишите текст автоответа"; return; }
        out=$(mb_vacation "$box" on "$a" 2>&1) || rc=$?
      else
        out=$(mb_vacation "$box" off 2>&1) || rc=$?
      fi
      (( rc == 0 )) && jq -cn '{ok: true}' || werr "$(bot_out 3 <<<"$out" | tr '\n' ' ')" ;;
    myfwd)
      a=$(jq -r '.to // ""' <<<"$args"); a="${a:0:500}"
      if [[ "${a,,}" == "off" ]]; then out=$(mb_forward "$box" off 2>&1) || rc=$?
      else out=$(mb_forward "$box" "$a" copy 2>&1) || rc=$?; fi
      (( rc == 0 )) && jq -cn '{ok: true}' || werr "$(bot_out 3 <<<"$out" | tr '\n' ' ')" ;;
    mysig)
      a=$(jq -r '.text // ""' <<<"$args"); a="${a:0:2000}"
      out=$(mb_signature "$box" "$a" </dev/null 2>&1) || { werr "$(bot_out 2 <<<"$out" | sed 's/^[[:space:]]*[✖✔›]*[[:space:]]*//' | tr '\n' ' ' | sed 's/ *$//')"; return; }
      jq -cn '{ok: true}' ;;
    mywatch)
      a=$(mu_line "$uid" | cut -f5)
      mu_field_set "$uid" 5 "$([[ "$a" == "1" ]] && echo 0 || echo 1)"
      jq -cn '{ok: true}' ;;
    profile)
      a=$(profile_link "$box" "$nm") || { werr "Не удалось создать профиль: у ящика уже 5 паролей приложений?"; return; }
      jq -cn --arg u "$a" '{url: $u}' ;;
  esac
}

# Карточка ящика для панели (JSON); full — с полями для администратора
web_box() {
  local a="$1" id acc info fw vac vt napp sig user="" ul
  id=$(mb_resolve "$a")
  acc=$(st_cli get account "$id" --json 2>/dev/null || echo '{}')
  info=$(jm "$(jq -cn --arg i "$id" '[["x:MailRule/get", {accountId: $i}, "0"], ["VacationResponse/get", {accountId: $i}, "1"],
      ["x:AppPassword/query", {accountId: $i}, "2"], ["Identity/get", {accountId: $i}, "3"]]')" 2>/dev/null || echo '{}')
  fw=$(jq -r --arg n "$FWD_RULE" '[.methodResponses[0][1].list[]? | select(.name == $n) | .actions.redirect.addresses | keys[]] | join(", ")' <<<"$info" 2>/dev/null)
  vac=$(jq -r '.methodResponses[1][1].list[0].isEnabled // false' <<<"$info" 2>/dev/null)
  vt=$(jq -r '.methodResponses[1][1].list[0].textBody // ""' <<<"$info" 2>/dev/null)
  napp=$(jq -r '.methodResponses[2][1].ids | length' <<<"$info" 2>/dev/null)
  sig=$(jq -r --arg a "$a" '(.methodResponses[3][1].list // []) | ([.[] | select(.email == $a)] + .) | [.[].textSignature // "" | select(length > 0)][0] // ""' <<<"$info" 2>/dev/null)
  local w="" doms un="" tot="" lts="" lfrom="" pts
  if ul=$(mu_line_addr "$a"); then user=$(cut -f4 <<<"$ul"); w=$(cut -f5 <<<"$ul"); fi
  IFS=$'\t' read -r un tot lts lfrom < <(box_stats "$id"; echo) || true
  doms=$(st_domains | jq -R 'split("\t") | {(.[0]): .[1]}' | jq -sc 'add // {}')
  [[ -n "$doms" ]] || doms='{}'
  pts=$(pass_ts_get "$a")
  jq -cn --arg pts "${pts:-0}" --arg a "$a" --argjson acc "$acc" --arg fw "$fw" --arg vac "${vac:-false}" --arg vt "$vt" --arg n "${napp:-0}" --arg sig "$sig" \
    --arg u "$user" --arg w "$w" --arg full "${2:-}" --argjson d "$doms" \
    --arg un "$un" --arg tot "$tot" --arg lts "$lts" --arg lfrom "$lfrom" --argjson s "$(seen_all)" "$JQ_SEEN"'
    {a: $a, seen: seen($s; $a), name: ($acc.description // ""), used: ($acc.usedDiskQuota // 0), q: ($acc.quotas.maxDiskQuota // 0),
     fw: $fw, vac: {on: ($vac == "true"), text: $vt}, napp: ($n | tonumber? // 0), watch: ($w == "1"),
     unread: ($un | tonumber? // null), total: ($tot | tonumber? // null), last: ($lts | tonumber? // 0), lfrom: $lfrom, sig: $sig,
     pts: ($pts | tonumber? // 0), doms: [$d[]]}
    + (if $full != "" then {user: $u, vac: ($vac == "true"),
         send: (($acc.permissions["@type"] == "Merge" and ($acc.permissions.disabledPermissions.emailSend // false)) | not),
         aliases: ([$acc.aliases // {} | .[] | .name + "@" + ($d[.domainId] // "?")] | join(", "))} else {} end)'
}

# Подробности ящика для панели: письма по дням за неделю, 5 последних писем, входы за 3 дня, пароли приложений
web_box_more() { # АДРЕС
  local a="$1" id r inb snt days="" i t0 lg apps
  id=$(mb_resolve "$a")
  [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["role"]}, "0"],
      ["x:AppPassword/query", {accountId: $i}, "1"],
      ["x:AppPassword/get", {accountId: $i, "#ids": {resultOf: "1", name: "x:AppPassword/query", path: "/ids"}}, "2"]]')" 2>/dev/null) || r='{}'
  inb=$(jq -r '[.methodResponses[0][1].list[]? | select(.role == "inbox")][0].id // empty' <<<"$r" 2>/dev/null)
  snt=$(jq -r '[.methodResponses[0][1].list[]? | select(.role == "sent")][0].id // empty' <<<"$r" 2>/dev/null)
  apps=$(jq -c '[.methodResponses[2][1].list[]? | {id: .id, desc: (.description // ""), ts: (.createdAt // "")}] | sort_by(.ts)' <<<"$r" 2>/dev/null) || apps='[]'
  # Границы суток — по часам сервера
  for i in 6 5 4 3 2 1 0; do
    t0=$(date -d "$(date +%F) -$i day" +%s)
    days+=$(date -d "@$t0" +%d.%m)$'\t'$(date -u -d "@$t0" +%FT%TZ)$'\t'$(date -u -d "@$(( t0 + 86400 ))" +%FT%TZ)$'\n'
  done
  days=$(jq -Rsc 'split("\n") | map(select(length > 0) | split("\t"))' <<<"$days")
  [[ -n "$inb" ]] && r=$(jm "$(jq -cn --arg i "$id" --arg in "$inb" --arg sn "$snt" --argjson d "$days" '
      [($d | to_entries[] | .key as $k | .value as $v
        | ["Email/query", {accountId: $i, filter: {inMailbox: $in, after: $v[1], before: $v[2]}, calculateTotal: true, limit: 1}, "i\($k)"],
          (if $sn != "" then ["Email/query", {accountId: $i, filter: {inMailbox: $sn, after: $v[1], before: $v[2]}, calculateTotal: true, limit: 1}, "o\($k)"] else empty end)),
       ["Email/query", {accountId: $i, filter: {inMailbox: $in}, sort: [{property: "receivedAt", isAscending: false}], limit: 5}, "rq"],
       ["Email/get", {accountId: $i, "#ids": {resultOf: "rq", name: "Email/query", path: "/ids"}, properties: ["from", "subject", "receivedAt", "keywords"]}, "rg"]]')" 2>/dev/null) || r='{}'
  [[ -n "$inb" ]] || r='{}'
  # Входы: имя входа — адрес целиком или его часть до @; служебные входы по ключу API не считаем
  lg=$(docker logs --since 72h stalwart-mail 2>&1 | grep -F '(auth.success)' | grep -vF 'API key' \
    | awk -v a="$a" -v n="${a%@*}" '{
        an = ""; ip = ""; l = ""
        if (match($0, /accountName = "[^"]*"/)) an = tolower(substr($0, RSTART + 15, RLENGTH - 16))
        if (an != a && an != n) next
        if (match($0, /remoteIp = [0-9A-Fa-f:.]+/)) ip = substr($0, RSTART + 11, RLENGTH - 11)
        if (match($0, /listenerId = "[^"]*"/)) l = substr($0, RSTART + 14, RLENGTH - 15)
        k = ip " " l; last[k] = $1; c[k]++; I[k] = ip; L[k] = l
      } END { for (k in last) print last[k] "\t" I[k] "\t" L[k] "\t" c[k] }' | sort -r | head -n 8 \
    | jq -Rsc 'split("\n") | map(select(length > 0) | split("\t") | {ts: .[0], ip: .[1], via: .[2], n: (.[3] | tonumber? // 1)})')
  jq -cn --argjson r "$r" --argjson d "$days" --argjson l "${lg:-[]}" --argjson ap "${apps:-[]}" '
    ($r.methodResponses // []) as $m
    | {days: [$d | to_entries[] | .key as $k | {d: .value[0],
         in: ([$m[] | select(.[2] == "i\($k)")][0][1].total // 0), out: ([$m[] | select(.[2] == "o\($k)")][0][1].total // 0)}],
       recent: ([([$m[] | select(.[2] == "rg")][0][1].list // [])[]
         | {id: .id, from: ((.from // [])[0] // {} | if (.name // "") != "" then .name else (.email // "") end), subj: (.subject // ""),
            ts: (.receivedAt // ""), seen: ((.keywords // {})["$seen"] // false)}] | sort_by(.ts) | reverse),
       logins: $l, apps: $ap}'
}

# ---- Мини-приложение: письма, папки, устройства, QR-коды ящика -------------------
qr_svg() { command -v qrencode >/dev/null 2>&1 || return 1; qrencode -t SVG -m 1 -l M --rle -o - "$1" 2>/dev/null; }

# Входящие постранично: АДРЕС С_КАКОГО
web_mails() { # АДРЕС ПОЗИЦИЯ [ID_ПАПКИ — по умолчанию «Входящие»]
  local id inb r
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  if [[ -n "${3:-}" ]]; then
    [[ "$3" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || { werr "Нет такой папки"; return; }
    inb="$3"
  else
    inb=$(jm_role_box "$id" inbox 2>/dev/null) || inb=""
    [[ -n "$inb" ]] || { werr "Нет папки «Входящие»"; return; }
  fi
  r=$(jm "$(jq -cn --arg i "$id" --arg b "$inb" --argjson p "${2:-0}" '[
      ["Email/query", {accountId: $i, filter: {inMailbox: $b}, sort: [{property: "receivedAt", isAscending: false}], position: $p, limit: 25, calculateTotal: true}, "0"],
      ["Email/get", {accountId: $i, "#ids": {resultOf: "0", name: "Email/query", path: "/ids"}, properties: ["from", "to", "subject", "receivedAt", "keywords", "preview", "hasAttachment"]}, "1"]]')" 2>/dev/null) \
    || { werr "Почтовый сервер не ответил"; return; }
  jq -c --arg dre "$DSN_SUBJ_RE" 'def nm: (. // [])[0] // {} | if (.name // "") != "" then .name else (.email // "") end;
    {total: (.methodResponses[0][1].total // 0), pos: (.methodResponses[0][1].position // 0),
    list: ([.methodResponses[1][1].list[]? | {id: .id, from: (.from | nm), to: (.to | nm), more: (((.to // []) | length) > 1),
      subj: (.subject // ""), ts: (.receivedAt // ""), seen: ((.keywords // {})["$seen"] // false), prev: ((.preview // "") | .[0:140]),
      att: (.hasAttachment // false),
      dsn: ((((.from // [])[0].email // "") | test("^mailer-daemon@"; "i")) or ((.subject // "") | test($dre; "i")))}] | sort_by(.ts) | reverse)}' <<<"$r"
}

# Одно письмо: текст, вложения списком; заодно отмечается прочитанным. АДРЕС ID_ПИСЬМА
web_mail() {
  local id m r
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  [[ "$2" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || { werr "Нет такого письма"; return; }
  r=$(jm "$(jq -cn --arg i "$id" --arg e "$2" '[["Email/get", {accountId: $i, ids: [$e],
      properties: ["from", "to", "cc", "replyTo", "subject", "receivedAt", "textBody", "htmlBody", "bodyValues", "attachments", "keywords", "mailboxIds"],
      fetchTextBodyValues: true, fetchHTMLBodyValues: true, maxBodyValueBytes: 60000}, "0"],
      ["Mailbox/get", {accountId: $i, properties: ["role"]}, "1"]]')" 2>/dev/null) \
    || { werr "Почтовый сервер не ответил"; return; }
  m=$(jq -c '.methodResponses[0][1].list[0] // empty' <<<"$r")
  [[ -n "$m" ]] || { werr "Письмо не найдено — возможно, его уже удалили"; return; }
  local role dsn='null' fe sj
  role=$(jq -r --argjson m "$m" '[.methodResponses[1][1].list[]? | select($m.mailboxIds[.id]) | .role // empty] | .[0] // ""' <<<"$r")
  fe=$(jq -r '(.from // [])[0].email // ""' <<<"$m"); sj=$(jq -r '.subject // ""' <<<"$m")
  if dsn_is "$fe" "$sj"; then
    dsn=$(dsn_info "$1" "$sj" "$(jq -r '. as $m | [$m.textBody[]? | ($m.bodyValues // {})[.partId].value // ""] | join("\n")' <<<"$m")")
  fi
  if jq -e '((.keywords // {})["$seen"] // false) | not' >/dev/null <<<"$m"; then
    jm "$(jq -cn --arg i "$id" --arg e "$2" '[["Email/set", {accountId: $i, update: {($e): {"keywords/$seen": true}}}, "0"]]')" >/dev/null 2>&1 || true
  fi
  jq -c --arg role "$role" --argjson dsn "$dsn" 'def who: [(. // [])[] | if (.name // "") != "" then .name + " <" + (.email // "") + ">" else (.email // "") end] | join(", ");
    . as $m | ($m.bodyValues // {}) as $bv
    | ([$m.textBody[]? | select(.type == "text/plain") | $bv[.partId].value // ""] | join("\n")) as $t
    | ([$m.htmlBody[]? | select(.type == "text/html") | $bv[.partId].value // ""] | join("\n")) as $h
    | {from: ($m.from | who), to: ($m.to | who), cc: ($m.cc | who), subj: ($m.subject // ""), ts: ($m.receivedAt // ""),
       text: $t, html: (if ($t | test("\\S")) then "" else $h end), trunc: ([$bv[] | .isTruncated // false] | any),
       att: [$m.attachments[]? | select(.type != "message/delivery-status") | {name: (.name // (if .type == "message/rfc822" then "исходное письмо" else "без имени" end)), size: (.size // 0), type: (.type // "")}],
       fe: (($m.from // [])[0].email // ""), rt: ([($m.replyTo // [])[] | .email] | join(", ")),
       toe: [($m.to // [])[] | .email], cce: [($m.cc // [])[] | .email],
       role: $role, dsn: $dsn}' <<<"$m"
}

# Папки с числом писем; сколько весят корзина и спам. АДРЕС
web_folders() {
  local id r bx tr jk q
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  bx=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["name", "role", "totalEmails", "unreadEmails", "sortOrder", "parentId"]}, "0"]]')" 2>/dev/null) \
    || { werr "Почтовый сервер не ответил"; return; }
  bx=$(jq -c '.methodResponses[0][1].list // []' <<<"$bx")
  tr=$(jq -r '[.[] | select(.role == "trash")][0].id // empty' <<<"$bx")
  jk=$(jq -r '[.[] | select(.role == "junk")][0].id // empty' <<<"$bx")
  q=$(jq -cn --arg i "$id" --arg t "$tr" --arg j "$jk" '[($t, $j) | select(. != "") as $b | ($b | if . == $t then "t" else "j" end) as $k
      | ["Email/query", {accountId: $i, filter: {inMailbox: $b}, limit: 2000}, "\($k)q"],
        ["Email/get", {accountId: $i, "#ids": {resultOf: "\($k)q", name: "Email/query", path: "/ids"}, properties: ["size"]}, "\($k)g"]]')
  r='{}'
  [[ "$q" == "[]" ]] || r=$(jm "$q" 2>/dev/null) || r='{}'
  jq -cn --argjson b "$bx" --argjson r "$r" '
    ($r.methodResponses // []) as $m
    | def sz($k): ([$m[] | select(.[2] == $k + "g")][0][1].list // []) | {n: length, size: (map(.size // 0) | add // 0)};
    {folders: [$b[] | {id: .id, name: (.name // ""), role: (.role // ""), total: (.totalEmails // 0), unread: (.unreadEmails // 0), sub: (.parentId != null)}]
       | sort_by(.role as $r | (["inbox", "drafts", "sent", "archive", "junk", "trash"] | map(. == $r) | index(true)) // 50, .name),
     trash: sz("t"), junk: sz("j")}'
}

# ---- Мини-приложение: написать письмо, ответить, переслать, вложения, папки ----------
# «a@b.ru, Имя <c@d.ru>» → JSON [{email, name?}]
mail_addrs() {
  jq -cn --arg s "$1" '[$s | splits("[,;\n]+") | gsub("^\\s+|\\s+$"; "") | select(. != "")
    | if test("<[^<>]+>\\s*$") then {name: (capture("^(?<n>[^<]*)<").n | gsub("^[\\s\"]+|[\\s\"]+$"; "")), email: (capture("<(?<e>[^<>]+)>").e | gsub("\\s"; ""))}
      else {email: .} end
    | .email |= ascii_downcase | if (.name // "") == "" then del(.name) else . end]'
}

# Скачать вложение из ящика: УЧЁТКА BLOB ИМЯ ТИП → stdout
mb_blob() {
  local auth url
  if [[ -n "$STALWART_API_KEY" ]]; then auth="header = $(curl_cfg_q "Authorization: Bearer $STALWART_API_KEY")"
  else auth="user = $(curl_cfg_q "$STALWART_ADMIN_USER:$STALWART_INIT_PASS")"; fi
  url="http://stalwart-mail:8080/jmap/download/$1/$2/$(jq -rn --arg n "$3" '$n | @uri')?accept=$(jq -rn --arg t "$4" '$t | @uri')"
  printf '%s\nurl = %s\n' "$auth" "$(curl_cfg_q "$url")" | docker exec -i stalwart-mail curl -sS -f -m 180 -K -
}

# mb_mail_send — отправить письмо от имени ящика: АДРЕС ARGS(JSON: to, cc, subj, text, re, fwd). Ошибка — в MS_ERR
mb_mail_send() {
  local a="$1" args="$2" id to cc n bad subj text re fw r ident drafts sent sig fname calls orig att='[]' extra='{}'
  MS_ERR=""
  id=$(mb_resolve "$a"); [[ -n "$id" ]] || { MS_ERR="Ящика нет"; return 1; }
  to=$(mail_addrs "$(jq -r '.to // ""' <<<"$args")") && cc=$(mail_addrs "$(jq -r '.cc // ""' <<<"$args")") || { MS_ERR="Не разобрал адреса"; return 1; }
  bad=$(jq -rn --argjson t "$to" --argjson c "$cc" '[$t[], $c[] | .email | select(test("^[^@\\s<>\",;]+@[a-z0-9.-]+\\.[a-z0-9-]{2,}$") | not)] | join(", ")')
  [[ -z "$bad" ]] || { MS_ERR="Неверный адрес: $bad"; return 1; }
  n=$(jq -n --argjson t "$to" --argjson c "$cc" '($t | length) + ($c | length)')
  (( n > 0 )) || { MS_ERR="Укажите, кому отправить"; return 1; }
  (( n <= 20 )) || { MS_ERR="Не больше 20 получателей в одном письме"; return 1; }
  subj=$(jq -r '.subj // "" | gsub("[\\r\\n\\t]+"; " ") | .[0:250]' <<<"$args")
  text=$(jq -r '.text // "" | .[0:100000]' <<<"$args")
  [[ -n "${subj//[[:space:]]/}${text//[[:space:]]/}" ]] || { MS_ERR="Письмо пустое"; return 1; }
  re=$(jq -r '.re // ""' <<<"$args"); fw=$(jq -r '.fwd // ""' <<<"$args")
  [[ -z "$re" || "$re" =~ ^[A-Za-z0-9_-]{1,64}$ ]] && [[ -z "$fw" || "$fw" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || { MS_ERR="Нет такого письма"; return 1; }
  calls=$(jq -cn --arg i "$id" --arg o "${re:-$fw}" '[["Identity/get", {accountId: $i}, "0"], ["Mailbox/get", {accountId: $i, properties: ["role"]}, "1"]]
      + (if $o != "" then [["Email/get", {accountId: $i, ids: [$o], properties: ["messageId", "references", "attachments"]}, "2"]] else [] end)')
  r=$(jm "$calls" 2>&1) || { MS_ERR="Почтовый сервер не ответил"; return 1; }
  ident=$(jq -c --arg a "$a" '(.methodResponses[0][1].list // []) | ([.[] | select(.email == $a)] + .)[0] // {}' <<<"$r")
  drafts=$(jq -r '[.methodResponses[1][1].list[]? | select(.role == "drafts")][0].id // empty' <<<"$r")
  sent=$(jq -r '[.methodResponses[1][1].list[]? | select(.role == "sent")][0].id // empty' <<<"$r")
  [[ -n "$drafts$sent" ]] || { MS_ERR="В ящике нет папки «Отправленные»"; return 1; }
  sig=$(jq -r '.textSignature // ""' <<<"$ident"); fname=$(jq -r '.name // ""' <<<"$ident")
  [[ -n "$fname" ]] || fname="${MS_NAME:-}"
  [[ -z "${sig//[[:space:]]/}" ]] || text+=$'\n\n-- \n'"$sig"
  if [[ -n "$re$fw" ]]; then
    orig=$(jq -c '.methodResponses[2][1].list[0] // empty' <<<"$r")
    [[ -n "$orig" ]] || { MS_ERR="Исходное письмо не найдено — возможно, его удалили"; return 1; }
    if [[ -n "$re" ]]; then
      extra=$(jq -c 'if (.messageId // []) | length > 0 then {inReplyTo: .messageId, references: ((.references // []) + .messageId)} else {} end' <<<"$orig")
    else
      att=$(jq -c '[.attachments[]? | select(.type != "message/delivery-status") | {blobId, type, name, disposition: "attachment"}
        | with_entries(select(.value != null))]' <<<"$orig")
      (( $(jq '[.attachments[]?.size // 0] | add // 0' <<<"$orig") <= 26214400 )) || { MS_ERR="Вложения больше 25 МБ — перешлите из почтовой программы"; return 1; }
    fi
  fi
  local box="${drafts:-$sent}" upd
  upd=$(jq -cn --arg d "$drafts" --arg s "$sent" 'if $d != "" and $s != "" then {("mailboxIds/" + $d): null, ("mailboxIds/" + $s): true, "keywords/$draft": null}
      elif $d != "" then {"keywords/$draft": null} else {} end')
  calls=$(jq -cn --arg i "$id" --arg a "$a" --arg fn "$fname" --argjson t "$to" --argjson c "$cc" --arg sj "$subj" --arg tx "$text" \
      --arg b "$box" --argjson at "$att" --argjson x "$extra" --arg ii "$(jq -r '.id // ""' <<<"$ident")" --argjson u "$upd" --arg re "$re" '
    [["Email/set", {accountId: $i, create: {e: ({mailboxIds: {($b): true}, keywords: {"$draft": true, "$seen": true},
        from: [{email: $a} + (if $fn != "" then {name: $fn} else {} end)], to: $t, subject: $sj,
        bodyValues: {t: {value: $tx}}, textBody: [{partId: "t", type: "text/plain"}]}
        + (if ($c | length) > 0 then {cc: $c} else {} end) + (if ($at | length) > 0 then {attachments: $at} else {} end) + $x)}}, "0"],
     ["EmailSubmission/set", {accountId: $i, create: {s: ({emailId: "#e"} + (if $ii != "" then {identityId: $ii} else {} end))},
        onSuccessUpdateEmail: {"#s": $u}}, "1"]]
    + (if $re != "" then [["Email/set", {accountId: $i, update: {($re): {"keywords/$answered": true}}}, "2"]] else [] end)')
  r=$(jm "$calls" 2>&1) || {
    MS_ERR="Не отправилось: $(sed 's/^JMAP: //' <<<"$r" | head -c 300)"
    return 1; }
  return 0
}

# Действия с папками ящика: АДРЕС add|ren|del ID ИМЯ
mb_folder() {
  local id r f role tot tr name="$4" ids
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || { MS_ERR="Ящика нет"; return 1; }
  name=$(jq -rn --arg n "$name" '$n | gsub("[\\r\\n\\t/]+"; " ") | gsub("^\\s+|\\s+$"; "") | .[0:60]')
  r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["name", "role", "totalEmails", "parentId"]}, "0"]]')" 2>/dev/null) \
    || { MS_ERR="Почтовый сервер не ответил"; return 1; }
  if [[ "$2" == add || "$2" == ren ]]; then
    [[ -n "$name" ]] || { MS_ERR="Введите название папки"; return 1; }
    jq -e --arg n "$name" --arg x "$3" '[.methodResponses[0][1].list[] | select(.id != $x and (.name | ascii_downcase) == ($n | ascii_downcase) and .parentId == null)] | length == 0' >/dev/null <<<"$r" \
      || { MS_ERR="Папка «$name» уже есть"; return 1; }
  fi
  if [[ "$2" != add ]]; then
    f=$(jq -c --arg x "$3" '[.methodResponses[0][1].list[] | select(.id == $x)][0] // empty' <<<"$r")
    [[ -n "$f" ]] || { MS_ERR="Папка не найдена"; return 1; }
    role=$(jq -r '.role // ""' <<<"$f")
    [[ -z "$role" ]] || { MS_ERR="Системную папку менять нельзя"; return 1; }
  fi
  case "$2" in
    add) jm "$(jq -cn --arg i "$id" --arg n "$name" '[["Mailbox/set", {accountId: $i, create: {m: {name: $n, parentId: null}}}, "0"]]')" >/dev/null 2>&1 \
           || { MS_ERR="Папка не создалась — возможно, папка с таким названием уже есть"; return 1; } ;;
    ren) jm "$(jq -cn --arg i "$id" --arg x "$3" --arg n "$name" '[["Mailbox/set", {accountId: $i, update: {($x): {name: $n}}}, "0"]]')" >/dev/null 2>&1 \
           || { MS_ERR="Не переименовалась"; return 1; } ;;
    del)
      tot=$(jq -r '.totalEmails // 0' <<<"$f")
      if (( tot > 0 )); then
        (( tot <= 5000 )) || { MS_ERR="В папке больше 5000 писем — удалите её в почтовой программе"; return 1; }
        tr=$(jq -r '[.methodResponses[0][1].list[] | select(.role == "trash")][0].id // empty' <<<"$r")
        [[ -n "$tr" ]] || { MS_ERR="Нет корзины"; return 1; }
        ids=$(jm "$(jq -cn --arg i "$id" --arg x "$3" '[["Email/query", {accountId: $i, filter: {inMailbox: $x}, limit: 5000}, "0"]]')" 2>/dev/null \
          | jq -c '.methodResponses[0][1].ids // []') || { MS_ERR="Почтовый сервер не ответил"; return 1; }
        jm "$(jq -cn --arg i "$id" --arg t "$tr" --argjson l "$ids" '[["Email/set", {accountId: $i, update: ([$l[] | {key: ., value: {mailboxIds: {($t): true}}}] | from_entries)}, "0"]]')" >/dev/null 2>&1 \
          || { MS_ERR="Письма не перенеслись в корзину"; return 1; }
      fi
      jm "$(jq -cn --arg i "$id" --arg x "$3" '[["Mailbox/set", {accountId: $i, destroy: [$x], onDestroyRemoveEmails: true}, "0"]]')" >/dev/null 2>&1 \
        || { MS_ERR="Папка не удалилась"; return 1; } ;;
    *) MS_ERR="Неизвестное действие"; return 1 ;;
  esac
}

# Приветственное письмо во «Входящие» нового ящика: подсказки, с чего начать
mb_welcome() { # АДРЕС ИМЯ
  local id r inb tx
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || return 1
  r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["role", "totalEmails"]}, "0"]]')" 2>/dev/null) || return 1
  inb=$(jq -r '[.methodResponses[0][1].list[] | select(.role == "inbox")][0] | select(.totalEmails == 0) | .id // empty' <<<"$r")
  [[ -n "$inb" ]] || return 2
  tx="Здравствуйте${2:+, ${2%% *}}!

Это ваш почтовый ящик $1. Несколько советов, с чего начать:

1. Подключите телефон и компьютер — в мини-приложении MAX, вкладка «Настройка»: пошагово для iPhone, Android, Windows и Mac.
2. Для телефона лучше сделать отдельный пароль («Новое устройство»): если телефон потеряется, его можно отключить, не меняя основной пароль.
3. Включите «Новые письма в MAX» — бот будет сообщать о каждом письме.
4. Писать, отвечать и пересылать письма можно прямо в мини-приложении.
5. Добавьте подпись — она будет в конце каждого письма.

Если что-то не получается — «Написать админу» на экране «Мой ящик».

Хорошей почты!"
  jm "$(jq -cn --arg i "$id" --arg b "$inb" --arg a "$1" --arg d "${1#*@}" --arg tx "$tx" --arg ts "$(date -u +%FT%TZ)" '
    [["Email/set", {accountId: $i, create: {w: {mailboxIds: {($b): true}, keywords: {}, receivedAt: $ts,
       from: [{name: "Почта \($d)", email: ("postmaster@" + $d)}], to: [{email: $a}], subject: "Добро пожаловать в почту!",
       bodyValues: {t: {value: $tx}}, textBody: [{partId: "t", type: "text/plain"}]}}}, "0"]]')" >/dev/null 2>&1
}

# Новости: строки JSON {id, ts, t — заголовок, b — текст}; итог рассылки — NEWS_ST: id, доставлено, ошибок, всего, готово
NEWS_FILE="$BASE_DIR/news"
NEWS_ST="$BASE_DIR/news-sent"
news_json() { # [N] — последние новости, новые первыми, с итогом рассылки
  local st='{}'
  [[ -s "$NEWS_FILE" ]] || { echo '[]'; return; }
  [[ -r "$NEWS_ST" ]] && st=$(jq -Rn '[inputs | split("\t") | {(.[0]): {ok: (.[1] | tonumber? // 0), bad: (.[2] | tonumber? // 0), tot: (.[3] | tonumber? // 0), done: (.[4] == "1")}}] | add // {}' "$NEWS_ST" 2>/dev/null || echo '{}')
  tail -n "${1:-20}" "$NEWS_FILE" | jq -sc --argjson st "$st" 'reverse | map(. + {sent: ($st[.id] // null)})' 2>/dev/null || echo '[]'
}
news_add() { # ЗАГОЛОВОК ТЕКСТ → id
  local id
  id=$(head -c 6 /dev/urandom | od -An -tx1 | tr -d ' \n')
  touch "$NEWS_FILE"; chmod 600 "$NEWS_FILE"
  { tail -n 99 "$NEWS_FILE"; jq -cn --arg id "$id" --arg t "$1" --arg b "$2" --argjson ts "$(date +%s)" '{id: $id, ts: $ts, t: $t, b: $b}'; } >"$NEWS_FILE.tmp" \
    && mv -f "$NEWS_FILE.tmp" "$NEWS_FILE" && chmod 600 "$NEWS_FILE"
  echo "$id"
}
news_del() { # ID
  [[ -s "$NEWS_FILE" ]] || return 1
  jq -c --arg id "$1" 'select(.id != $id)' "$NEWS_FILE" >"$NEWS_FILE.tmp" && mv -f "$NEWS_FILE.tmp" "$NEWS_FILE" && chmod 600 "$NEWS_FILE"
  [[ -r "$NEWS_ST" ]] && tsv_del "$NEWS_ST" 1 "$1"
  return 0
}
news_spawn() { # ID — рассылка в фоне, не мешает другим операциям бота
  tsv_set "$NEWS_ST" "$1"$'\t'0$'\t'0$'\t'"$( { [[ -r "$MU_FILE" ]] && awk -F'\t' '$2 ~ /^(-?[0-9]+|u[0-9]+)$/ { print $2 }' "$MU_FILE"; } | sort -u | wc -l)"$'\t'0
  if command -v systemd-run >/dev/null 2>&1; then
    systemd-run --quiet --collect --unit "js-mail-news-$(date +%s%N)" ${JS_MAX_API:+--setenv=JS_MAX_API="$JS_MAX_API"} \
      "$LINK_PATH" bot news "$1" >/dev/null 2>&1 && return 0
  fi
  setsid "$LINK_PATH" bot news "$1" >>"$BOT_LOG" 2>&1 </dev/null &
}
news_send() { # ID — разослать новость всем, у кого ящик привязан к MAX
  local id="$1" l t b msg chat ok=0 bad=0 tot
  [[ -s "$NEWS_FILE" ]] || return 1
  l=$(jq -c --arg id "$id" 'select(.id == $id)' "$NEWS_FILE" 2>/dev/null | tail -n 1); [[ -n "$l" ]] || return 1
  t=$(jq -r '.t' <<<"$l"); b=$(jq -r '.b' <<<"$l")
  msg=$(mx_msg "📣" "$(h "$t")" "$(h "$b")" "" "Все новости — в мини-приложении, «Мой ящик».")
  local -a chats=()
  mapfile -t chats < <( { [[ -r "$MU_FILE" ]] && awk -F'\t' '$2 ~ /^(-?[0-9]+|u[0-9]+)$/ { print $2 }' "$MU_FILE"; } | sort -u)
  tot=${#chats[@]}
  tsv_set "$NEWS_ST" "$id"$'\t'0$'\t'0$'\t'"$tot"$'\t'0
  for chat in "${chats[@]}"; do
    if max_send_to "$chat" "$msg" "$(kb "$(kb_row "📮 Мой ящик|u/home")")" >/dev/null 2>&1; then ok=$(( ok + 1 )); else bad=$(( bad + 1 )); fi
    (( (ok + bad) % 10 )) || tsv_set "$NEWS_ST" "$id"$'\t'"$ok"$'\t'"$bad"$'\t'"$tot"$'\t'0
    sleep 0.3
  done
  tsv_set "$NEWS_ST" "$id"$'\t'"$ok"$'\t'"$bad"$'\t'"$tot"$'\t'1
  printf '%s новость %s разослана: %s из %s, ошибок %s\n' "$(date -Is)" "$id" "$ok" "$tot" "$bad"
}

# Переписка пользователя с администратором: строки JSON {ts, f: u — пользователь | a — админ, t}
ASK_DIR="$BASE_DIR/asks"
ask_log() { # UID u|a ТЕКСТ [ЯЩИК ИМЯ]
  [[ "$1" =~ ^([0-9]+|w[0-9a-f]{12})$ ]] || return 1
  local f="$ASK_DIR/$1"
  mkdir -p "$ASK_DIR" && chmod 700 "$ASK_DIR"
  [[ -z "${4:-}" ]] || printf '%s\t%s\n' "$4" "${5:-}" >"$f.who"
  { [[ -r "$f" ]] && tail -n 49 "$f"; jq -cn --arg f "$2" --arg t "$3" --argjson ts "$(date +%s)" '{ts: $ts, f: $f, t: $t}'; } >"$f.tmp" && mv -f "$f.tmp" "$f"
}
ask_unread() { # UID → {n, t}: ответы админа, которые пользователь ещё не видел
  local f="$ASK_DIR/$1" seen=0
  [[ -r "$f" ]] || { echo '{"n":0,"t":null}'; return; }
  [[ -r "$f.seen" ]] && read -r seen <"$f.seen"
  jq -cs --argjson s "${seen:-0}" '[.[] | select(.f == "a" and .ts > $s)] | {n: length, t: (last.t // null)}' "$f" 2>/dev/null || echo '{"n":0,"t":null}'
}
# Письмо от postmaster во «Входящие»: АДРЕС ТЕМА ТЕКСТ
mb_note() {
  local id r inb
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || return 1
  r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["role"]}, "0"]]')" 2>/dev/null) || return 1
  inb=$(jq -r '[.methodResponses[0][1].list[] | select(.role == "inbox")][0].id // empty' <<<"$r")
  [[ -n "$inb" ]] || return 1
  r=$(jm "$(jq -cn --arg i "$id" --arg b "$inb" --arg a "$1" --arg d "${1#*@}" --arg s "$2" --arg tx "$3" --arg ts "$(date -u +%FT%TZ)" '
    [["Email/set", {accountId: $i, create: {n: {mailboxIds: {($b): true}, keywords: {}, receivedAt: $ts,
       from: [{name: "Администратор \($d)", email: ("postmaster@" + $d)}], to: [{email: $a}], subject: $s,
       bodyValues: {t: {value: $tx}}, textBody: [{partId: "t", type: "text/plain"}]}}}, "0"]]')" 2>/dev/null) || return 1
  jq -e '.methodResponses[0][1].created.n' >/dev/null <<<"$r"
}

# ---- Сайт без MAX: вход паролем ящика, вход через MAX (подтверждение в боте), регистрация ----
# Удачный вход отвечает полем wl: {b: ящик} или {u: id MAX}; из него hook.js делает подписанный
# вход на 30 дней. Вход по паролю перестаёт действовать, когда пароль сменили («Выйти везде»).
WL_DIR="$BASE_DIR/web-login"   # код → «состояние время ip», id MAX, имя, ключ браузера
web_pre() { # ДЕЙСТВИЕ IP ARGS
  local act="$1" ip="$2" args="$3" a p c f l n st k
  [[ "$ip" =~ ^[0-9A-Fa-f:.]{2,45}$ ]] || ip="?"
  reg_load
  case "$act" in
    winfo)
      jq -cn --arg h "$MAIL_HOSTNAME" --arg m "$(reg_mode)" --arg w "$REG_WEB" --arg d "$REG_DOMAINS" --arg bu "$(bot_username 2>/dev/null)" --arg q "$REG_QUOTA" \
        '{host: $h, mode: $m, web: ($w == "1"), domains: ($d | split(" ") | map(select(. != ""))), max: ($bu != ""), quota: ($q | tonumber? // 0)}' ;;
    wlogin)
      a=$(jq -r '.addr // "" | ascii_downcase | gsub("^\\s+|\\s+$"; "")' <<<"$args"); p=$(jq -r '.pass // ""' <<<"$args")
      (( $(link_fails "ip:$ip") < 5 && $(link_fails) < 30 )) || { werr "Слишком много неудачных попыток — подождите час"; return; }
      if ! valid_email "$a" || [[ -z "$(mb_resolve "$a")" || "$a" == "${STALWART_ADMIN_USER,,}" ]] || ! mb_pass_ok "$a" "$p"; then
        link_fail_add "ip:$ip" "$a"; werr "Неверный адрес или пароль"; return
      fi
      n=$(mu_line_addr "$a" 2>/dev/null | cut -f4 | sed 's/^-$//')
      printf '%s %s %s\n' "$(date -Is)" "$ip" "$a" >>"$BASE_DIR/web-logins.log"
      jq -cn --arg b "$a" --arg n "$n" '{wl: {b: $b, n: $n}}' ;;
    wregcheck)
      a=$(jq -r '.login // "" | ascii_downcase | gsub("^\\s+|\\s+$"; "")' <<<"$args"); a="${a%%@*}"
      c=$(jq -r '.dom // "" | ascii_downcase' <<<"$args")
      [[ -n "$a" ]] || { jq -cn '{ok: false, msg: ""}'; return; }
      [[ " $REG_DOMAINS " == *" $c "* ]] || { jq -cn '{ok: false, msg: "В этом домене ящики не выдаются"}'; return; }
      l=$(reg_problem "$a" "$c")
      jq -cn --arg m "${l^}" --arg a "$a@$c" '{ok: ($m == ""), msg: $m, addr: $a}' ;;
    wreg)
      [[ "$(reg_mode)" == open && "$REG_WEB" == "1" ]] || { werr "Регистрация на сайте сейчас закрыта"; return; }
      [[ -z "$(jq -r '.hp // ""' <<<"$args")" ]] || { werr "Не получилось — попробуйте ещё раз"; return; }
      (( $(jq -r '.t // 0 | tonumber? // 0' <<<"$args") >= 4000 )) || { werr "Слишком быстро — проверьте данные и нажмите ещё раз"; return; }
      a=$(jq -r '.login // "" | ascii_downcase | gsub("^\\s+|\\s+$"; "")' <<<"$args"); a="${a%%@*}"
      c=$(jq -r '.dom // "" | ascii_downcase' <<<"$args")
      n=$(jq -r '.name // "" | gsub("[\\t\\r\\n|]"; " ") | gsub("^\\s+|\\s+$"; "") | .[0:60]' <<<"$args")
      p=$(jq -r '.pass // ""' <<<"$args")
      [[ " $REG_DOMAINS " == *" $c "* ]] || { werr "В домене $c ящики не выдаются"; return; }
      l=$(reg_problem "$a" "$c"); [[ -z "$l" ]] || { werr "${l^}"; return; }
      (( ${#p} >= 10 && ${#p} <= 100 )) || { werr "Пароль — от 10 до 100 символов"; return; }
      [[ "${p,,}" != *"${a,,}"* ]] || { werr "Пароль не должен содержать имя ящика"; return; }
      [[ -n "${n// /}" ]] || { werr "Укажите имя — оно будет в ваших письмах"; return; }
      l=$(grep -c "^$(date +%F) web $ip " "$BASE_DIR/reg-open.log" 2>/dev/null) || true
      (( ${l:-0} < 3 )) || { werr "С вашего адреса сегодня уже создано 3 ящика — попробуйте завтра"; return; }
      (( $(reg_open_today) < REG_OPEN_DAY_MAX )) || { werr "Сегодня ящиков больше не выдаём — попробуйте завтра"; return; }
      l=$(MB_PASSWORD="$p" MB_QUOTA_GB="${REG_QUOTA:-0}" ASSUME_YES=1 mb_add "$a@$c" "$n" </dev/null 2>&1) \
        || { werr "Ящик не создан: $(bot_out 2 <<<"$l" | sed 's/^[[:space:]]*[✖✔›]*[[:space:]]*//' | tr '\n' ' ')"; return; }
      printf '%s web %s %s\n' "$(date +%F)" "$ip" "$a@$c" >>"$BASE_DIR/reg-open.log"
      notify_info "$(mx_msg "🆕" "Ящик через сайт" "📮 $(h "$(nolink "$a@$c")") · 👤 $(h "$n")" "🌐 IP: <code>$(h "$ip")</code>")"
      jq -cn --arg b "$a@$c" --arg n "$n" '{wl: {b: $b, n: $n}, addr: $b}' ;;
    wlstart)
      l=$(bot_username 2>/dev/null); [[ -n "$l" ]] || { werr "Вход через MAX не настроен"; return; }
      mkdir -p "$WL_DIR"; chmod 700 "$WL_DIR"
      find "$WL_DIR" -type f -mmin +15 -delete 2>/dev/null || true
      (( $(grep -lx "wait [0-9]* $ip" "$WL_DIR"/* 2>/dev/null | wc -l) < 10 )) || { werr "Слишком много попыток — подождите немного"; return; }
      c=$(openssl rand -hex 8); k=$(openssl rand -hex 16)
      printf 'wait %s %s\n\n\n%s\n' "$(date +%s)" "$ip" "$k" >"$WL_DIR/$c"
      a="https://max.ru/$l?start=wl$c"
      jq -cn --arg c "$c" --arg k "$k" --arg l "$a" --arg s "$(qr_svg "$a")" '{code: $c, key: $k, link: $l, svg: $s}' ;;
    wlpoll)
      c=$(jq -r '.code // ""' <<<"$args"); k=$(jq -r '.key // ""' <<<"$args"); f="$WL_DIR/$c"
      [[ "$c" =~ ^[0-9a-f]{16}$ && -r "$f" && "$(sed -n 4p "$f")" == "$k" ]] || { werr "Код устарел — начните вход заново"; return; }
      read -r st n _ <"$f"
      (( $(date +%s) - ${n:-0} <= 600 )) || { rm -f "$f"; werr "Время вышло — начните вход заново"; return; }
      case "$st" in
        ok) l=$(sed -n 2p "$f"); n=$(sed -n 3p "$f"); rm -f "$f"
            [[ "$l" =~ ^[0-9]+$ ]] || { werr "Вход не удался — начните заново"; return; }
            jq -cn --arg u "$l" --arg n "$n" '{wl: {u: $u, n: $n}}' ;;
        no) rm -f "$f"; werr "Вход отклонён в MAX" ;;
        *)  jq -cn '{wait: true}' ;;
      esac ;;
    *) werr "Неизвестное действие" ;;
  esac
}

# Бот: человек открыл ссылку «Войти через MAX» с сайта
bot_wl_ask() { # ЧАТ КОД
  local f="$WL_DIR/$2" st ts ip
  if [[ ! -r "$f" ]] || ! read -r st ts ip <"$f" || [[ "$st" != wait ]] || (( $(date +%s) - ts > 600 )); then
    bot_send "$1" "$(mx_msg "⌛" "Ссылка для входа устарела" "Откройте сайт и нажмите «Войти через MAX» ещё раз.")"; return 0
  fi
  bot_send "$1" "$(mx_msg "🔐" "Вход на сайт почты" "Кто-то — возможно, вы — входит на $(h "$MAIL_HOSTNAME") через MAX." "${ip:+🌐 IP: <code>$(h "$ip")</code>}" "" \
    "Подтвердите, только если это вы сейчас на сайте.")" "$(kb "$(kb_row "✅ Да, войти|wlok:$2" "✖ Это не я|wlno:$2")")"
}
bot_wl_answer() { # CB ok|no КОД UID ИМЯ
  local f="$WL_DIR/$3" st ts ip k
  if [[ ! -r "$f" ]] || ! read -r st ts ip <"$f" || [[ "$st" != wait ]] || (( $(date +%s) - ts > 600 )); then
    bot_answer "$1" "$(scr "$(mx_msg "⌛" "Ссылка для входа устарела" "Начните вход на сайте заново.")")" ""; return 0
  fi
  k=$(sed -n 4p "$f")
  if [[ "$2" == ok ]]; then
    printf 'ok %s %s\n%s\n%s\n%s\n' "$ts" "$ip" "$4" "$(clean_name "$5" | sed 's/^-$//')" "$k" >"$f.tmp" && mv -f "$f.tmp" "$f"
    bot_answer "$1" "$(scr "$(mx_msg "✅" "Вход подтверждён" "Вернитесь на сайт — он откроется сам.")")" ""
  else
    printf 'no %s %s\n\n\n%s\n' "$ts" "$ip" "$k" >"$f.tmp" && mv -f "$f.tmp" "$f"
    bot_answer "$1" "$(scr "$(mx_msg "✖" "Вход отклонён" "Без вашего подтверждения войти через MAX нельзя — можно ничего не делать.")")" ""
  fi
}

# Регистрация в мини-приложении: те же правила, что в боте; сообщения бот шлёт по user_id
web_reg() { # ДЕЙСТВИЕ UID ИМЯ ARGS
  local act="$1" uid="$2" nm="$3" args="$4" l d login dom name pend="" pk=""
  reg_load
  d="${REG_DOMAINS:-$MAIL_DOMAIN}"
  login=$(jq -r '.login // "" | ascii_downcase | gsub("^\\s+|\\s+$"; "")' <<<"$args"); login="${login%%@*}"
  dom=$(jq -r '.dom // "" | ascii_downcase' <<<"$args")
  case "$act" in
    regmeta)
      if ! jq -e '.pv == true' >/dev/null 2>&1 <<<"$args" && l=$(req_of_uid "$uid"); then pk=$(cut -f2 <<<"$l"); pend=$(cut -f5 <<<"$l"); fi
      jq -cn --arg m "$(reg_mode)" --arg d "$d" --arg q "$REG_QUOTA" --arg p "$pend" --arg pk "$pk" --arg n "$nm" \
        --arg s "$(reg_suggest "$nm" "${d%% *}" | paste -sd' ' -)" --arg nc "$(nc_ready && echo 1)" \
        '{mode: $m, domains: ($d | split(" ") | map(select(. != ""))), quota: ($q | tonumber? // 0), pend: $p, pkind: $pk, name: $n,
          sug: ($s | split(" ") | map(select(. != ""))), nc: ($nc == "1")}' ;;
    regsug)
      [[ " $d " == *" $dom "* ]] || { werr "В этом домене ящики не выдаются"; return; }
      jq -cn --arg s "$(reg_suggest "$nm" "$dom" | paste -sd' ' -)" '{sug: ($s | split(" ") | map(select(. != "")))}' ;;
    regcheck)
      [[ -n "$login" ]] || { jq -cn '{ok: false, msg: ""}'; return; }
      l=$(reg_problem "$login" "$dom")
      jq -cn --arg m "${l^}" --arg a "$login@$dom" '{ok: ($m == ""), msg: $m, addr: $a}' ;;
    regdo)
      name=$(jq -r '.name // "" | gsub("[\\t\\r\\n|]"; " ") | .[0:60]' <<<"$args"); [[ -n "${name// /}" ]] || name="$nm"
      reg_apply "$uid" "u$uid" "$login" "$dom" "$name" "" || { werr "$RA_MSG"; return; }
      if [[ "$RA_ST" == new ]]; then
        bot_send "u$uid" "$(reg_creds_text "$RA_ADDR" "$RA_PASS")" "$(reg_creds_kb)"
        jq -cn --arg a "$RA_ADDR" --arg p "$RA_PASS" '{st: "new", addr: $a, password: $p}'
      else jq -cn --arg a "$RA_ADDR" '{st: "req", addr: $a}'; fi ;;
    reglinkchk)
      l=$(jq -r '.addr // "" | ascii_downcase | gsub("^\\s+|\\s+$"; "")' <<<"$args")
      [[ "$l" == *@*.* ]] || { jq -cn '{ok: false, msg: ""}'; return; }
      l=$(link_problem "$uid" "$l")
      jq -cn --arg m "$l" '{ok: ($m == ""), msg: $m}' ;;
    reglink)
      l=$(jq -r '.addr // "" | gsub("^\\s+|\\s+$"; "")' <<<"$args")
      if jq -e '(.pass // "") != ""' >/dev/null <<<"$args"; then
        reg_link_pass "$uid" "u$uid" "$l" "$(jq -r '.pass' <<<"$args")" "$nm" || { werr "$RA_MSG"; return; }
        jq -cn --arg a "$RA_ADDR" '{st: "link", addr: $a}'
      else
        reg_link_apply "$uid" "u$uid" "$l" "$nm" || { werr "$RA_MSG"; return; }
        jq -cn --arg a "$RA_ADDR" '{st: "req", addr: $a}'
      fi ;;
  esac
}

# Экраны бота администратора в мини-приложении: тот же текст и кнопки, что в MAX.
# Нажатие кнопки выполняется как в боте; ответ бота перехватывается и уходит в мини-приложение,
# а долгие операции (тест, бэкап, обновление…) идут как обычно — их итог приходит в MAX.
web_bot_cap() { # КАТАЛОГ КОМАНДА... — выполнить, перехватив ответы бота
  local cap="$1"; shift
  (
    bot_answer() { [[ -z "${2:-}" ]] || printf '%s' "$2" >"$cap/scr"; [[ -z "${3:-}" ]] || printf '%s' "$3" >"$cap/note"; return 0; }
    bot_send() { jq -cn --arg t "${2:-}" --argjson k "${3:-[]}" '{text: $t, attachments: $k}' >>"$cap/sent" 2>/dev/null; return 0; }
    bot_loader_start() { :; }
    bot_progress_begin() { :; }
    "$@"
  ) >/dev/null 2>&1 </dev/null
  local sc note
  if [[ -s "$cap/scr" ]]; then sc=$(<"$cap/scr"); elif [[ -s "$cap/sent" ]]; then sc=$(tail -n 1 "$cap/sent"); else sc=null; fi
  note=$(cat "$cap/note" 2>/dev/null)
  note="${note//ход будет виден в сообщении ниже/итог придёт в бот MAX}"
  jq -cn --argjson s "$sc" --arg n "$note" '{scr: $s, note: $n}' 2>/dev/null || jq -cn --arg n "$note" '{scr: null, note: $n}'
}
web_bot() { # {p: кнопка}
  local p k cap
  p=$(jq -r '.p // ""' <<<"$1")
  [[ "$p" =~ ^(e/)?[a-z]+(:[A-Za-z0-9@._:/+-]*)?$ ]] || { werr "Неизвестная кнопка"; return; }
  k="${p#e/}"
  if [[ "$k" == wait:* ]]; then
    k="${k#wait:}"
    bot_wait_prompt "${k%%:*}" "$( [[ "$k" == *:* ]] && echo "${k#*:}")" >/dev/null || { werr "Неизвестная кнопка"; return; }
    jq -cn --arg k "${k%%:*}" --arg a "$( [[ "$k" == *:* ]] && echo "${k#*:}")" --arg t "$(bot_wait_prompt "${k%%:*}" "$( [[ "$k" == *:* ]] && echo "${k#*:}")")" \
      '{wait: {kind: $k, arg: $a, prompt: $t}}'
    return
  fi
  cap=$(mktemp -d)
  web_bot_cap "$cap" bot_action "$p" "$MAX_CHAT_ID" web
  rm -rf "$cap"
}
web_botwait() { # {kind, arg, text} — ответ текстом на вопрос бота
  local k a t cap f bak=""
  k=$(jq -r '.kind // ""' <<<"$1"); a=$(jq -r '.arg // ""' <<<"$1"); t=$(jq -r '.text // ""' <<<"$1")
  [[ "$k" =~ ^[a-z]+$ && "$a" =~ ^[A-Za-z0-9@._:/+-]*$ ]] && bot_wait_prompt "$k" "$a" >/dev/null || { werr "Неизвестный вопрос"; return; }
  [[ -n "${t//[[:space:]]/}" ]] || { werr "Напишите ответ"; return; }
  f="$BASE_DIR/bot-wait-$MAX_CHAT_ID"
  # если в чате MAX тоже ждут ответа — сохранить и вернуть
  [[ -r "$f" ]] && bak=$(<"$f")
  printf '%s|%s|%s\n' "$k" "$a" "$(date +%s)" >"$f"
  cap=$(mktemp -d)
  web_bot_cap "$cap" bot_wait_handle "$MAX_CHAT_ID" "${t:0:4000}"
  rm -rf "$cap" "$f"
  [[ -z "$bak" ]] || printf '%s\n' "$bak" >"$f"
}

# Действие с письмом: АДРЕС ID unread|read|spam|notspam|restore|del → что сделано
# del: из корзины и спама — насовсем, из остальных папок — в корзину
mb_mail_act() {
  local id r cur to="" tid="" kw msg
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || die "Ящика $1 нет."
  [[ "$2" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || die "Нет такого письма."
  r=$(jm "$(jq -cn --arg i "$id" --arg e "$2" '[["Email/get", {accountId: $i, ids: [$e], properties: ["mailboxIds", "keywords"]}, "0"],
      ["Mailbox/get", {accountId: $i, properties: ["role"]}, "1"]]')") || die "Почтовый сервер не ответил."
  jq -e '.methodResponses[0][1].list[0]' >/dev/null <<<"$r" || die "Письмо не найдено — возможно, его уже удалили."
  cur=$(jq -r '.methodResponses[0][1].list[0].mailboxIds as $m | [.methodResponses[1][1].list[] | select($m[.id]) | .role // ""] | join(" ")' <<<"$r")
  kw=$(jq -c '.methodResponses[0][1].list[0].keywords // {} | del(."$junk", ."$notjunk")' <<<"$r")
  case "$3" in
    unread) kw=$(jq -c 'del(."$seen")' <<<"$kw"); msg="Отмечено непрочитанным" ;;
    read) kw=$(jq -c '. + {"$seen": true}' <<<"$kw"); msg="Отмечено прочитанным" ;;
    spam) to=junk; kw=$(jq -c '. + {"$junk": true}' <<<"$kw"); msg="Перенесено в «Спам»" ;;
    notspam) to=inbox; kw=$(jq -c '. + {"$notjunk": true}' <<<"$kw"); msg="Перенесено во «Входящие»" ;;
    restore) to=inbox; msg="Возвращено во «Входящие»" ;;
    move)
      tid=$(jq -r --arg t "${4:-}" '[.methodResponses[1][1].list[] | select(.id == $t) | .id][0] // empty' <<<"$r")
      [[ -n "$tid" ]] || die "Нет такой папки."
      msg="Перенесено в папку" ;;
    del)
      if [[ " $cur " == *" trash "* || " $cur " == *" junk "* ]]; then
        jm "$(jq -cn --arg i "$id" --arg e "$2" '[["Email/set", {accountId: $i, destroy: [$e]}, "0"]]')" >/dev/null || die "Письмо не удалилось."
        echo "Удалено насовсем"; return 0
      fi
      to=trash; msg="Перенесено в «Корзину»" ;;
    *) die "Неизвестное действие." ;;
  esac
  if [[ -n "$to" ]]; then
    tid=$(jq -r --arg r "$to" '[.methodResponses[1][1].list[] | select(.role == $r) | .id][0] // empty' <<<"$r")
    [[ -n "$tid" ]] || die "Нет нужной папки."
  fi
  jm "$(jq -cn --arg i "$id" --arg e "$2" --arg t "${tid:-}" --argjson k "$kw" \
      '[["Email/set", {accountId: $i, update: {($e): ({keywords: $k} + (if $t != "" then {mailboxIds: {($t): true}} else {} end))}}, "0"]]')" >/dev/null \
    || die "Не получилось."
  echo "$msg"
}

# Недоставки: письма от MAILER-DAEMON и им подобных — понятным языком
DSN_SUBJ_RE='undeliver|failed to deliver|delivery status notification|delivery (has )?fail|mail delivery failed|returned mail|returned to sender|delay in message delivery|delayed mail|недостав|не доставлен'
dsn_is() { # АДРЕС_ОТПРАВИТЕЛЯ ТЕМА
  [[ "${1,,}" == mailer-daemon@* ]] && return 0
  [[ "${2,,}" =~ $DSN_SUBJ_RE ]]
}
dsn_info() { # СВОЙ_АДРЕС ТЕМА ТЕКСТ → {why, rcpt:[…], line, temp}
  local own="${1,,}" s="${2,,}" t="${3:0:20000}" why temp=false rc line
  if [[ "$s" =~ delay|задерж|warning ]] || grep -qiE 'still (trying|attempting)|will (retry|continue to (try|attempt))|temporary (problem|failure)|временн' <<<"$t"; then
    temp=true; why="Письмо пока не доставлено — сервер ещё пытается. Если не получится, придёт ещё одно сообщение"
  elif grep -qiE 'no mx record|failed to lookup|nxdomain|host or domain name not found|domain (name )?not found|unrouteable|no such domain' <<<"$t"; then
    why="Нет такого домена — проверьте часть адреса после @"
  elif grep -qiE '5\.1\.[0-9]|user unknown|unknown user|no such (user|mailbox|recipient)|does ?n.t exist|not exist|recipient address rejected|mailbox unavailable|mailbox not found|invalid (recipient|mailbox)|address rejected|not found|нет такого|не существует' <<<"$t"; then
    why="У получателя нет такого адреса — проверьте написание"
  elif grep -qiE '5\.2\.2|4\.2\.2|quota|mailbox (is )?full|insufficient storage|переполнен' <<<"$t"; then
    why="Ящик получателя переполнен — попробуйте позже или свяжитесь с ним иначе"
  elif grep -qiE '5\.3\.4|too (large|big)|size limit|exceeds.*size|message size' <<<"$t"; then
    why="Письмо слишком большое для получателя — уменьшите вложения или отправьте ссылкой"
  elif grep -qiE '5\.7\.[0-9]|spam|block(ed|list)|black ?list|policy|spf|dkim|dmarc|reputation|refused|denied' <<<"$t"; then
    why="Сервер получателя отклонил письмо как подозрительное. Сообщите администратору — он проверит настройки сервера"
  elif grep -qiE 'timed? ?out|connection refused|could not connect|unreachable|network' <<<"$t"; then
    why="Сервер получателя не отвечает — попробуйте позже"
  else
    why="Сервер получателя не принял письмо"
  fi
  rc=$(grep -oiE '[a-z0-9._%+=-]+@[a-z0-9.-]+\.[a-z]{2,}' <<<"$t" | tr 'A-Z' 'a-z' | awk -v o="$own" '$0 != o && $0 !~ /^(mailer-daemon|postmaster)@/ && !s[$0]++ && n++ < 3' || true)
  line=$(grep -m1 -iE 'code [45][0-9][0-9]|[45][0-9][0-9][ -][45]\.[0-9]|failed to lookup|rejected|said:' <<<"$t" | tr -s ' \t' ' ' | cut -c1-300 || true)
  jq -cn --arg w "$why" --arg r "$rc" --arg l "$line" --argjson tp "$temp" '{why: $w, rcpt: ($r | split("\n") | map(select(. != ""))), line: $l, temp: $tp}'
}

# Очистить корзину или спам: АДРЕС trash|junk → сколько писем удалено
mb_clean() {
  local id box ids n=0 i
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || die "Ящика $1 нет."
  box=$(jm_role_box "$id" "$2") || box=""
  [[ -n "$box" ]] || die "Нет такой папки."
  for i in $(seq 1 40); do
    ids=$(jm "$(jq -cn --arg i "$id" --arg b "$box" '[["Email/query", {accountId: $i, filter: {inMailbox: $b}, limit: 500}, "0"]]')" | jr 0 | jq -c '.ids // []') || die "Почтовый сервер не ответил."
    [[ "$ids" != "[]" ]] || break
    jm "$(jq -cn --arg i "$id" --argjson d "$ids" '[["Email/set", {accountId: $i, destroy: $d}, "0"]]')" >/dev/null || die "Письма не удалились."
    n=$(( n + $(jq 'length' <<<"$ids") ))
  done
  echo "$n"
}

# Уведомления: строка настроек пользователя → JSON
wp_json() { # UID
  local q="" pv=1 fr=""
  IFS=$'\x1f' read -r _ q pv fr < <(tsv_get "$WP_FILE" 1 "$1" 2>/dev/null | tr '\t' '\037'; echo) || true
  jq -cn --arg q "$q" --arg p "${pv:-1}" --arg f "$fr" '{quiet: $q, prev: ($p != "0"), from: $f}'
}
# Подходит ли отправитель под список «только от»: АДРЕС_ОТПРАВИТЕЛЯ СПИСОК
wp_from_ok() {
  local f="${1,,}" w
  [[ -n "${2// /}" ]] || return 0
  for w in ${2//,/ }; do
    w="${w,,}"
    case "$w" in
      @*) [[ "$f" == *"$w" ]] && return 0 ;;
      *@*) [[ "$f" == "$w" ]] && return 0 ;;
      *) [[ "$f" == *"@$w" || "$f" == *".$w" ]] && return 0 ;;
    esac
  done
  return 1
}

web_boxes() {
  local acc users doms
  reg_load
  doms=$(mail_domains | jq -Rsc 'split("\n") | map(select(length > 0))')
  acc=$(st_cli query account --fields emailAddress,usedDiskQuota,quotas,description,permissions --json 2>/dev/null || true)
  users=$( { [[ -r "$MU_FILE" ]] && awk -F'\t' '{ print $3 "\t" $4 }' "$MU_FILE"; } | jq -Rn '[inputs | split("\t") | {(.[0]): .[1]}] | add // {}')
  jq -sc --argjson u "$users" --argjson d "${doms:-[]}" --arg rq "$REG_QUOTA" --argjson s "$(seen_all)" "$JQ_SEEN"'{domains: $d, quota: ($rq | tonumber? // 0), boxes: [.[] | select(.emailAddress) | {a: .emailAddress, name: (.description // ""),
      used: (.usedDiskQuota // 0), q: (.quotas.maxDiskQuota // 0), user: ($u[.emailAddress] // ""), seen: seen($s; .emailAddress),
      send: ((.permissions["@type"] == "Merge" and (.permissions.disabledPermissions.emailSend // false)) | not)}] | sort_by(.a)}' <<<"$acc"
}

# Вкладка «Люди»: настройки регистрации, заявки, пользователи MAX, приглашения
web_users() {
  local doms invs reqs users bu
  reg_load; req_prune; inv_prune 2>/dev/null || true
  bu=$(bot_username 2>/dev/null || true)
  doms=$(mail_domains | jq -Rsc 'split("\n") | map(select(length > 0))')
  reqs=$( { [[ -r "$REG_REQ" ]] && cat "$REG_REQ"; } | jq -Rsc 'split("\n") | map(select(length > 0) | split("\t")
      | {id: .[0], kind: .[1], uid: .[2], addr: .[4], name: .[5], ts: (.[6] | tonumber? // 0)})')
  users=$( { [[ -r "$MU_FILE" ]] && cat "$MU_FILE"; } | jq -Rsc 'split("\n") | map(select(length > 0) | split("\t")
      | {uid: .[0], addr: .[2], name: (if .[3] == "-" then "" else .[3] end), watch: (.[4] == "1"), ts: (.[5] | tonumber? // 0)})')
  invs=$( { [[ -r "$INV_FILE" ]] && cat "$INV_FILE"; } | jq -Rsc --arg bu "$bu" 'split("\n") | map(select(length > 0) | split("\t")
      | {code: .[0], domain: .[1], left: (.[2] | tonumber? // 0), exp: (.[3] | tonumber? // 0),
         link: (if $bu != "" then "https://max.ru/\($bu)?start=\(.[0])" else "" end)})')
  jq -cn --arg on "$REG_ON" --arg mode "$(reg_mode)" --arg today "$(reg_open_today)" --arg dmax "$REG_OPEN_DAY_MAX" --arg rd "$REG_DOMAINS" --arg q "$REG_QUOTA" --argjson d "${doms:-[]}" \
    --argjson r "${reqs:-[]}" --argjson u "${users:-[]}" --argjson i "${invs:-[]}" --arg bot "$bu" \
    --arg web "$REG_WEB" --arg url "$(web_url 2>/dev/null)" \
    '{reg: {on: ($on == "1"), web: ($web == "1"), url: $url, mode: $mode, today: ($today | tonumber? // 0), dmax: ($dmax | tonumber? // 0), domains: ($rd | split(" ") | map(select(length > 0))), quota: ($q | tonumber? // 0)},
      domains: $d, requests: $r, users: $u, invites: $i, bot: $bot}'
}

# Безопасность за сутки для «Обзора». Кэш 5 минут: журналы Docker читаются небыстро.
sec_json() {
  local f="$BASE_DIR/sec-cache.json" since lg ban fail ok ips blk nl now
  if [[ -s "$f" ]] && (( $(date +%s) - $(stat -c %Y "$f") < 300 )); then cat "$f"; return; fi
  now=$(date +%s)
  since=$(date -d '-24 hours' '+%Y-%m-%d %H:%M:%S')
  ban=$( { cat /var/log/fail2ban.log.1 /var/log/fail2ban.log 2>/dev/null; } | awk -v s="$since" '/ Ban / { if ($1 " " substr($2, 1, 8) >= s) n++ } END { print n + 0 }')
  lg=$(docker logs --since 24h stalwart-mail 2>&1 | grep -F -e '(auth.failed)' -e '(auth.success)' | grep -vF 'API key' || true)
  fail=$(grep -cF '(auth.failed)' <<<"$lg" || true)
  ok=$(grep -F '(auth.success)' <<<"$lg" | sed -n 's/.*remoteIp = \([0-9A-Fa-f:.]*\).*/\1/p')
  ips=$(sort -u <<<"$ok" | grep -c . || true)
  blk=$(bot_blocked_ips 2>/dev/null | grep -c . || true)
  nl=$( { [[ -r "$BASE_DIR/new-logins.log" ]] && awk -F'\t' -v t=$(( now - 86400 )) '$1 > t' "$BASE_DIR/new-logins.log"; } \
    | tail -n 5 | jq -Rsc 'split("\n") | map(select(length > 0) | split("\t") | {ts: (.[0] | tonumber? // 0), a: .[1], ip: .[2], org: (.[3] // "")}) | reverse')
  jq -cn --argjson b "${ban:-0}" --argjson f "${fail:-0}" --argjson l "$(grep -c . <<<"$ok" || true)" --argjson i "${ips:-0}" --argjson k "${blk:-0}" --argjson n "${nl:-[]}" \
    '{ban: $b, fail: $f, logins: $l, ips: $i, blocked: $k, newl: $n}' | tee "$f.tmp" && mv -f "$f.tmp" "$f"
}

web_dash() {
  local c n ok svcs="" hts=0 hn="" hq="" stale=false probs="[]" q days="" dl last=0 newv up mon dh
  local since rs si
  for c in npm stalwart-mail nextcloud-aio-mastercontainer; do
    case "$c" in npm) n="NPM" ;; stalwart-mail) n="Почта" ;; *) n="Nextcloud" ;; esac
    if container_running "$c"; then ok=true; else ok=false; fi
    si=$(docker inspect -f '{{.State.StartedAt}}|{{.RestartCount}}' "$c" 2>/dev/null || true)
    since=$(date -d "${si%%|*}" +%s 2>/dev/null || echo 0); rs="${si##*|}"
    svcs+=$(jq -cn --arg n "$n" --argjson o "$ok" --arg s "$since" --arg r "$rs" '{n: $n, ok: $o, since: ($s | tonumber? // 0), rs: ($r | tonumber? // 0)}')$'\n'
  done
  for c in fail2ban js-mail-bot; do
    if systemctl is-active --quiet "$c"; then ok=true; else ok=false; fi
    si=$(systemctl show -p ActiveEnterTimestamp --value "$c" 2>/dev/null || true)
    since=$(date -d "$si" +%s 2>/dev/null || echo 0)
    rs=$(systemctl show -p NRestarts --value "$c" 2>/dev/null || echo 0)
    n="Fail2ban"; [[ "$c" == js-mail-bot ]] && n="Бот MAX"
    svcs+=$(jq -cn --arg n "$n" --argjson o "$ok" --arg s "$since" --arg r "$rs" '{n: $n, ok: $o, since: ($s | tonumber? // 0), rs: ($r | tonumber? // 0)}')$'\n'
  done
  [[ -r "$HEALTH_LAST" ]] && IFS=$' \t' read -r hts hn hq _ <"$HEALTH_LAST"
  if [[ -n "$hn" ]] && health_before_boot "$hts"; then stale=true; fi
  [[ -r "$BASE_DIR/health-problems" ]] && probs=$(head -n 15 "$BASE_DIR/health-problems" | jq -Rn '[inputs | select(length > 0)]')
  q=$(st_cli query queuedmessage --fields id --json 2>/dev/null | grep -c . || true)
  dl=$(disk_days_left)
  [[ -r "$BASE_DIR/last-backup" ]] && last=$(<"$BASE_DIR/last-backup")
  newv=$(newer_version 2>/dev/null || true)
  up=$(awk '{ s = int($1); d = int(s / 86400); hr = int(s % 86400 / 3600); m = int(s % 3600 / 60)
    if (d > 0) printf "%d дн. %d ч", d, hr; else if (hr > 0) printf "%d ч %d мин", hr, m; else printf "%d мин", m }' /proc/uptime)
  days=$(web_mail_days)
  mon=$(date +%Y-%m)
  dh=$( { [[ -r "$DISK_HISTORY" ]] && cat "$DISK_HISTORY"; } | awk 'NF == 2 { printf "[%d,%d]\n", $1, $2 * 1024 }' | jq -sc .)
  jq -n --argjson s "$(jq -sc . <<<"$svcs")" \
    --argjson mu "$(awk '/^MemAvailable:/{a=$2} /^MemTotal:/{t=$2} END{printf "%d", (t-a)*1024}' /proc/meminfo)" \
    --argjson mt "$(awk '/^MemTotal:/{printf "%d", $2*1024}' /proc/meminfo)" \
    --argjson du "$(df -k --output=used / | tail -n 1 | tr -dc '0-9')" --argjson dt "$(df -k --output=size / | tail -n 1 | tr -dc '0-9')" \
    --arg dl "$dl" --arg hts "$hts" --arg hn "$hn" --argjson st "$stale" --argjson p "$probs" --argjson q "${q:-0}" \
    --arg hc "$(health_cats)" --argjson rq "$(req_count)" --argjson mun "$(mu_count)" \
    --argjson bc "$(s3_configured && echo true || echo false)" --arg bl "$last" --arg ssl "$(mail_cert_days)" \
    --arg v "$JS_VERSION" --arg nv "$newv" --arg up "$up" --argjson days "${days:-[]}" --argjson dh "${dh:-[]}" \
    --argjson upd "$(web_updates)" --argjson job "$(web_jobst)" --argjson sys "$(sys_json 2>/dev/null || echo null)" \
    --argjson sec "$(sec_json 2>/dev/null || echo null)" --arg lu "$(cat "$BASE_DIR/last-update" 2>/dev/null)" --arg ls "$(stat -c %Y "$SELF_PATH" 2>/dev/null)" \
    --argjson mi "$(stats_sum "$mon" in)" --argjson mo "$(stats_sum "$mon" out)" --argjson ms "$(stats_sum "$mon" spam)" --argjson mb "$(stats_sum "$mon" ban)" \
    '{services: $s, mem: {used: $mu, total: $mt}, disk: {used: ($du * 1024), total: ($dt * 1024), days: ($dl | tonumber? // null)},
      health: {ts: ($hts | tonumber? // 0), n: ($hn | tonumber? // null), stale: $st, problems: $p, cats: $hc}, queue: $q,
      people: {requests: $rq, users: $mun},
      backup: {conf: $bc, last: ($bl | tonumber? // 0)}, ssl: ($ssl | tonumber? // null), version: $v, newv: $nv, uptime: $up,
      mail: {days: $days, month: {in: $mi, out: $mo, spam: $ms, ban: $mb}}, diskh: $dh, upd: $upd, job: $job, sys: $sys,
      sec: $sec, lupd: {cont: ($lu | tonumber? // 0), self: ($ls | tonumber? // 0)}}'
}

# Письма по дням за 30 дней (счётчики day:ДД:вид в файлах статистики)
web_mail_days() {
  local i d
  {
    for i in 1 0; do
      d=$(date -d "$(date +%Y-%m-15) -$i month" +%Y-%m)
      [[ -r "$STATS_DIR/$d" ]] && awk -v m="$d" '$1 ~ /^day:/ { split($1, k, ":"); s[m "-" k[2] " " k[3]] += $2 } END { for (x in s) print x, s[x] }' "$STATS_DIR/$d"
    done
  } | awk -v from="$(date -d '-29 day' +%Y-%m-%d)" '$1 >= from { v[$1 " " $2] = $3 }
      END { for (x in v) print x, v[x] }' >"$BASE_DIR/.webdays.$$" 2>/dev/null
  for i in $(seq 29 -1 0); do
    d=$(date -d "-$i day" +%Y-%m-%d)
    awk -v d="$d" 'BEGIN { a["in"] = 0; a["out"] = 0; a["spam"] = 0 } $1 == d { a[$2] = $3 }
      END { printf "{\"d\":\"%s\",\"in\":%d,\"out\":%d,\"spam\":%d}\n", substr(d, 9, 2) "." substr(d, 6, 2), a["in"], a["out"], a["spam"] }' "$BASE_DIR/.webdays.$$"
  done | jq -sc .
  rm -f "$BASE_DIR/.webdays.$$"
}

do_web() (
  local sub="${1:-status}" err
  case "$sub" in
    handle) web_handle ;;
    on)
      log "Включаю веб-панель: $(web_url)"
      if ! err=$(web_enable); then web_disable; die "Панель не включена: $err"; fi
      WEB_ON=1; save_notify
      ok "Веб-панель работает: $(web_url)"
      note "Вход — только через бота: кнопка «📊 Панель» в MAX (одноразовая ссылка на 10 минут)."
      note "Мини-приложение внутри MAX: в business.max.ru → Чат-боты → ваш бот → Настройки укажите"
      note "адрес $(web_url), затем: js-mail web maxapp on" ;;
    off)
      web_disable; WEB_ON=0; WEB_MAXAPP=0; save_notify
      ok "Веб-панель выключена." ;;
    maxapp)
      case "${2:-}" in
        on)  web_on || die "Сначала включите панель: js-mail web on"
             WEB_MAXAPP=1; save_notify
             ok "Кнопка «📊 Панель» в боте теперь открывает мини-приложение внутри MAX."
             note "Если MAX ответит, что приложения нет, — проверьте адрес $(web_url) в настройках бота на business.max.ru." ;;
        off) WEB_MAXAPP=0; save_notify; ok "Кнопка «📊 Панель» открывает панель в браузере по одноразовой ссылке." ;;
        *) die "Использование: js-mail web maxapp on|off" ;;
      esac ;;
    link)
      web_on || die "Панель выключена: js-mail web on"
      local id="${2:-}"
      [[ -n "$id" ]] || id="${MAX_ADMINS%% *}"
      [[ "$id" =~ ^[0-9]+$ ]] || die "Нет администратора MAX: js-mail web link <id пользователя MAX>"
      ok "Ссылка для входа (одноразовая, 10 минут):"
      printf '   %s\n' "$(web_login_link "$id")" ;;
    status)
      hdr "🌐 ВЕБ-ПАНЕЛЬ И МИНИ-ПРИЛОЖЕНИЕ MAX"
      if ! web_on; then kv "⏸️ " "Панель" "выключена · включить: js-mail web on"; return 0; fi
      if web_selftest; then ok "Панель работает: $(web_url)"; else warn "$(web_url) не открывается (сертификат, NPM или контейнер $HOOK_NAME)"; fi
      if systemctl is-active --quiet js-mail-web.path; then ok "Служба запросов работает"; else warn "Служба js-mail-web.path не запущена — js-mail web on"; fi
      local stuck
      stuck=$(find "$HOOK_DIR/req" -name '*.json' -mmin +1 2>/dev/null | wc -l)
      (( stuck == 0 )) || warn "Запросов ждут обработки больше минуты: $stuck — смотрите журнал $WEB_LOG"
      if [[ -s "$WEB_LOG" ]]; then
        note "Последние запросы ($WEB_LOG):"
        tail -n 5 "$WEB_LOG" | cut -c1-150 | sed 's/^/     /'
      fi
      [[ -n "$MAX_BOT_TOKEN" ]] || warn "Нет токена бота — вход из мини-приложения не проверить"
      kv "📱" "В MAX" "$([[ "${WEB_MAXAPP:-0}" == "1" ]] && echo "мини-приложение" || echo "ссылка в браузер (мини-приложение: js-mail web maxapp on)")" ;;
    *) die "Использование: js-mail web on|off|status|link [id]|maxapp on|off" ;;
  esac
)

# ---- Бот для пользователей (кнопки u/…): свой ящик, заявки, инструкции ----------

bot_user_welcome() { # UID ЧАТ (имя — в BU_NAME)
  local uid="$1" chat="$2" inv="" l dom first="${BU_NAME:-}" title="Почта" doms=""
  local -a L=() rows=()
  reg_load
  inv=$(bot_inv_code "$chat" || true)
  first="${first%% *}"
  [[ -n "$first" ]] && title="Здравствуйте, ${first:0:30}!"
  for dom in ${REG_DOMAINS:-$MAIL_DOMAIN}; do doms+="${doms:+, }<a href=\"https://$(h "$dom")\">@$(h "$dom")</a>"; done
  L=("Это почта <b>$doms</b>." "Здесь можно получить ящик, настроить почту на телефоне и компьютере, сменить пароль.")
  if l=$(req_of_uid "$uid"); then
    L+=("" "⏳ Ваша заявка на <b>$(h "$(cut -f5 <<<"$l")")</b> ждёт решения администратора.")
  elif [[ -n "$inv" ]]; then
    dom=$(tsv_get "$INV_FILE" 1 "$inv" | cut -f2)
    L+=("" "🎟 У вас приглашение: ящик <b>@$(h "$(nolink "$dom")")</b> создаётся сразу, без ожидания.")
    rows+=("$(kb_row "📮 Создать ящик|u/reg")")
  elif [[ "$REG_ON" == "1" ]]; then
    rows+=("$(kb_row "📮 Получить ящик|u/reg")")
  else
    L+=("" "Новые ящики выдаются по приглашению — попросите ссылку у администратора.")
  fi
  local wb
  if wb=$(web_button "$uid"); then rows+=("$(kb_row "✨ ${wb#* }")"); fi
  rows+=("$(kb_row "🔗 У меня уже есть ящик|u/link")" "$(kb_row "📲 Как настроить почту|u/help" "🛠 Я администратор|u/admreq")")
  scr "$(mx_msg "👋" "$title" "${L[@]}")" "$(kb "${rows[@]}")"
}

# tbar ЗАНЯТО ВСЕГО [ШИРИНА] — текстовая полоска «▓▓▓░░░░░░░»
tbar() {
  local w="${3:-10}" f=0 i out=""
  (( ${2:-0} > 0 )) && f=$(( $1 * w / $2 ))
  (( $1 > 0 && f == 0 )) && f=1
  (( f > w )) && f=$w
  for (( i = 0; i < w; i++ )); do if (( i < f )); then out+="▓"; else out+="░"; fi; done
  printf '%s' "$out"
}

# box_stats ID — непрочитанные и всего во «Входящих», когда и от кого последнее письмо:
# «UNREAD<TAB>TOTAL<TAB>UNIX<TAB>ОТ» (пусто, если почта недоступна)
box_stats() {
  local id="$1" r inbox
  r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["role", "unreadEmails", "totalEmails"]}, "0"]]')" 2>/dev/null) || return 0
  inbox=$(jq -r '[.methodResponses[0][1].list[] | select(.role == "inbox")][0] // empty | [.id, .unreadEmails, .totalEmails] | @tsv' <<<"$r" 2>/dev/null)
  [[ -n "$inbox" ]] || return 0
  local mid un tot last="" ts=0 from=""
  IFS=$'\t' read -r mid un tot <<<"$inbox"
  last=$(jm "$(jq -cn --arg i "$id" --arg m "$mid" '[["Email/query", {accountId: $i, filter: {inMailbox: $m}, sort: [{property: "receivedAt", isAscending: false}], limit: 1}, "q"],
      ["Email/get", {accountId: $i, "#ids": {resultOf: "q", name: "Email/query", path: "/ids"}, properties: ["receivedAt", "from"]}, "g"]]')" 2>/dev/null \
    | jq -r '.methodResponses[1][1].list[0] // empty | [.receivedAt, ((.from // [])[0] | (.name // "") as $n | if $n != "" then $n else (.email // "") end)] | @tsv' 2>/dev/null) || last=""
  if [[ -n "$last" ]]; then
    ts=$(date -d "${last%%$'\t'*}" +%s 2>/dev/null || echo 0); from="${last#*$'\t'}"
  fi
  printf '%s\t%s\t%s\t%s\n' "${un:-0}" "${tot:-0}" "$ts" "$from"
}

bot_user_box() { # UID АДРЕС
  local uid="$1" a="$2" id acc used q info fw vac w wb
  local -a L=() rows=()
  id=$(mb_resolve "$a")
  acc=$(st_cli get account "$id" --json 2>/dev/null || echo '{}')
  used=$(jq -r '.usedDiskQuota // 0' <<<"$acc"); q=$(jq -r '.quotas.maxDiskQuota // 0' <<<"$acc")
  info=$(jm "$(jq -cn --arg i "$id" '[["x:MailRule/get", {accountId: $i}, "0"], ["VacationResponse/get", {accountId: $i}, "1"]]')" 2>/dev/null || true)
  fw=$(jq -r --arg n "$FWD_RULE" '[.methodResponses[0][1].list[]? | select(.name == $n) | .actions.redirect.addresses | keys[]] | join(", ")' <<<"$info" 2>/dev/null)
  vac=$(jq -r '.methodResponses[1][1].list[0].isEnabled // false' <<<"$info" 2>/dev/null)
  w=$(mu_line "$uid" | cut -f5)
  local un tot lts lfrom
  IFS=$'\t' read -r un tot lts lfrom < <(box_stats "$id"; echo) || true
  L=("📮 <b>$(h "$(nolink "$a")")</b>")
  if (( q > 0 )); then L+=("💽 $(tbar "$used" "$q") $(( used * 100 / q ))% · $(human_bytes "$used") из $(human_bytes "$q")"); else L+=("💽 Занято $(human_bytes "$used")"); fi
  if [[ -n "$un" ]]; then
    if (( un > 0 )); then L+=("📥 <b>Непрочитанных: $un</b> · всего во «Входящих»: $tot"); else L+=("📥 Всё прочитано · во «Входящих»: $tot"); fi
    (( ${lts:-0} > 0 )) && L+=("🕓 Последнее письмо: $(ago "$lts")${lfrom:+ — от $(h "$(nolink "${lfrom:0:40}")")}")
  fi
  L+=("" "↪️ Пересылка: $(h "$(nolink "${fw:-выключена}")")" "🏖️ Автоответ: $( [[ $vac == true ]] && echo включён || echo выключен)"
      "📩 Новые письма в MAX: $( [[ $w == 1 ]] && echo включены || echo выключены)")
  rows=()
  if wb=$(web_button "$uid"); then rows+=("$(kb_row "$wb")"); fi
  (( q > 0 )) && rows+=("$(kb_row "💽 Попросить больше места|u/qreq")")
  rows+=("$(kb_row "🔐 Новый пароль|u/pass" "🔑 Пароль для телефона|u/app")"
        "$(kb_row "$( [[ $vac == true ]] && echo "🏖️ Выключить автоответ" || echo "🏖️ Автоответ")|u/vac" "↪️ Пересылка|u/fwd")"
        "$(kb_row "$( [[ $w == 1 ]] && echo "🔕 Не присылать письма" || echo "📩 Письма в MAX")|u/watch" "📲 Настроить почту|u/help")"
        "$(kb_row "🔄 Обновить|u/home")")
  local nm="${BU_NAME:-}"
  [[ -n "$nm" ]] || nm=$(mu_line "$uid" | cut -f4)
  [[ "$nm" == "-" ]] && nm=""
  scr "$(mx_msg "👤" "Мой ящик${nm:+ · ${nm%% *}}" "${L[@]}")" "$(kb "${rows[@]}")"
}

bot_user_home() { # UID ЧАТ
  local a
  a=$(mu_addr "$1" 2>/dev/null || true)
  if [[ -n "$a" && -z "$(mb_resolve "$a")" ]]; then tsv_del "$MU_FILE" 1 "$1"; a=""; fi
  if [[ -n "$a" ]]; then bot_user_box "$1" "$a"; else bot_user_welcome "$1" "$2"; fi
}

bot_user_panel() { # ЧАТ UID — новым сообщением
  local body
  body=$(bot_user_home "$2" "$1")
  bot_send "$1" "$(jq -r .text <<<"$body")" "$(jq -c .attachments <<<"$body")"
}

bot_help_menu() { # [АДРЕС]
  local -a rows=()
  rows=("$(kb_row "🤖 Android|u/help:android" "🍏 iPhone, iPad|u/help:iphone")"
        "$(kb_row "🪟 Windows|u/help:windows" "🍎 Mac|u/help:mac")"
        "$(kb_row "🌐 Веб-почта|u/help:web" "⚙️ Настройки серверов|u/help:servers")")
  [[ -n "${1:-}" ]] && web_on && rows+=("$(kb_row "📲 Профиль для iPhone и Mac|u/prof")")
  rows+=("$(kb_row "⬅️ Назад|u/home")")
  scr "$(mx_msg "📲" "Как настроить почту" "Выберите устройство — пришлю инструкцию: где скачать программу и что нажать." \
    "${1:+Ваш логин: <code>$(h "$1")</code>}")" "$(kb "${rows[@]}")"
}

# Заявка администраторам: новый ящик или привязка существующего
reg_notify_admins() { # ID ВИД АДРЕС ИМЯ UID
  local t
  reg_load
  if [[ "$2" == "new" ]]; then t="🙋 Заявка на почтовый ящик"; else t="🔗 Привязать ящик к MAX"; fi
  max_send "$(mx_msg "${t%% *}" "${t#* }" "👤 $(h "$4") · <code>$5</code>" "📮 $(h "$(nolink "$3")")" "" \
    "$( [[ "$2" == "new" ]] && echo "Создать ящик? Пароль бот пришлёт человеку сам." || echo "Человек сможет менять пароль ящика, автоответ и пересылку.")")" \
    "$(if [[ "$2" == "new" ]]; then kb "$(kb_row "✅ Создать · $(q_label "${REG_QUOTA:-0}")|regok:$1")" "$(kb_row "📏 Другой размер|e/rqok:$1" "✖ Отклонить|regno:$1")"
       else kb "$(kb_row "✅ Привязать|regok:$1" "✖ Отклонить|regno:$1")"; fi)" >/dev/null 2>&1 || true
}

# --- Размер ящика (квота) кнопками ---------------------------------------------
QUOTA_STEPS="1 2 5 10 20 50 100"
q_label() { if (( ${1:-0} > 0 )); then echo "$1 ГБ"; else echo "без ограничения"; fi; }
# q_rows ПРЕФИКС ТЕКУЩАЯ_ГБ [ТОЛЬКО_БОЛЬШЕ] → строки кнопок (по одной на строку вывода): ПРЕФИКС:ГБ
q_rows() {
  local p="$1" cur="${2:-}" up="${3:-}" g
  local -a b=()
  for g in $QUOTA_STEPS; do
    [[ -z "$up" ]] || (( g > up )) || continue
    b+=("$( [[ "$g" == "$cur" ]] && echo "✅ ")$g ГБ|$p:$g")
  done
  (( ${#b[@]} == 0 )) || kb_row "${b[@]:0:4}"
  (( ${#b[@]} <= 4 )) || kb_row "${b[@]:4}"
  kb_row "$( [[ "$cur" == "0" ]] && echo "✅ ")♾ Без ограничения|$p:0"
}
q_gb_ok() { [[ "$1" =~ ^[0-9]+$ ]] && (( $1 <= 10000 )); }
# Размер ящика в ГБ сейчас (0 — без ограничения) и занято байт: печатает «ГБ БАЙТ»
q_now() {
  local acc
  acc=$(st_cli get account "$(mb_resolve "$1")" --json 2>/dev/null || echo '{}')
  jq -r '"\(((.quotas.maxDiskQuota // 0) / 1073741824) | round) \(.usedDiskQuota // 0)"' <<<"$acc"
}
# q_apply АДРЕС ГБ — сменить размер и сказать владельцу в MAX; печатает итог, код 1 — ошибка
q_apply() {
  local out used
  out=$(mb_quota "$1" "$2" </dev/null 2>&1) || { strip_ansi <<<"$out" | sed 's/^[[:space:]]*[✖✔›]*[[:space:]]*//' | grep -v '^$' | tail -n 2; return 1; }
  read -r _ used < <(q_now "$1")
  mu_tell "$1" "$(mx_msg "💽" "Размер ящика изменён" "📮 $(h "$(nolink "$1")")" "Теперь: <b>$(q_label "$2")</b> · занято $(human_bytes "${used:-0}")")"
  echo "Размер $1: $(q_label "$2")$( (( $2 > 0 && ${used:-0} > $2 * 1073741824 )) && echo " — меньше, чем уже занято: новые письма не придут, пока не освободится место")"
}
# Экран выбора размера ящика для администратора
bot_screen_qpick() { # АДРЕС
  local a="$1" cur used
  [[ -n "$(mb_resolve "$a")" ]] || { scr "$(mx_msg "❓" "Ящика $(h "$a") нет")" "$(kb "$(kb_row "⬅️ Ящики|e/boxes")")"; return 0; }
  read -r cur used < <(q_now "$a")
  local -a rows=()
  mapfile -t rows < <(q_rows "e/qset:$a" "$cur")
  rows+=("$(kb_row "✍️ Своё число|e/wait:quota:$a" "⬅️ Ящик|e/mb:$a")")
  scr "$(mx_msg "📏" "Размер ящика" "📮 <b>$(h "$(nolink "$a")")</b>" "Сейчас: $(q_label "$cur") · занято $(human_bytes "$used")" "" "Выберите новый размер. Если он меньше занятого, новые письма перестанут приходить, пока владелец не освободит место.")" "$(kb "${rows[@]}")"
}
# Пользователь просит больше места: администраторам — кнопки размеров
q_req_send() { # UID АДРЕС ГБ ИМЯ
  local cur used
  read -r cur used < <(q_now "$2")
  max_send "$(mx_msg "💽" "Просят больше места" "👤 $(h "${4:-без имени}") · 📮 $(h "$(nolink "$2")")" \
    "Сейчас: $(q_label "$cur") · занято $(human_bytes "$used")$( (( cur > 0 )) && echo " ($(( used * 100 / (cur * 1073741824) ))%)")" "Просит: <b>$(q_label "$3")</b>")" \
    "$(kb "$(kb_row "✅ Дать $(q_label "$3")|qok:$2:$3")" "$(kb_row "📏 Другой размер|e/qpick:$2" "✖ Отказать|qno:$2")")"
}
q_req_wait() { # UID → секунд до следующего запроса (0 — можно)
  local f="$BASE_DIR/qreq-$1" t
  [[ -r "$f" ]] || { echo 0; return; }
  t=$(( $(stat -c %Y "$f") + 43200 - $(date +%s) )); (( t > 0 )) || t=0; echo "$t"
}

# reg_decide ID ok|no — решение по заявке: создать/привязать ящик или отказать, человеку пишет бот.
# Итог в RD_ST: gone (уже обработана), no, has (уже есть ящик), fail, new, link; RD_ADDR, RD_NAME, RD_MSG.
reg_decide() {
  local rl rk ru rc2 rp
  RD_ST=""; RD_ADDR=""; RD_NAME=""; RD_MSG=""
  rl=$(tsv_get "$REG_REQ" 1 "$1") || { RD_ST=gone; echo "Заявка уже обработана"; return 1; }
  IFS=$'\t' read -r _ rk ru rc2 RD_ADDR RD_NAME _ <<<"$rl"
  tsv_del "$REG_REQ" 1 "$1"
  if [[ "$2" == "no" ]]; then
    RD_ST=no
    bot_send "$rc2" "$(mx_msg "✖" "Заявка отклонена" "$( [[ "$rk" == new ]] && echo "Ящик $(h "$(nolink "$RD_ADDR")") не создан." || echo "Ящик $(h "$(nolink "$RD_ADDR")") не привязан.") Если это ошибка — свяжитесь с администратором.")" >/dev/null 2>&1 || true
    echo "Заявка отклонена: $RD_NAME → $RD_ADDR"; return 0
  fi
  if [[ -n "$(mu_addr "$ru" 2>/dev/null)" ]]; then
    RD_ST=has; RD_MSG=$(mu_addr "$ru"); echo "У человека уже есть ящик: $RD_MSG"; return 1
  fi
  reg_load
  if [[ "$rk" == "new" ]]; then
    rp=$(reg_problem "${RD_ADDR%@*}" "${RD_ADDR#*@}")
    if [[ -n "$rp" ]] || ! rp=$(reg_create "$ru" "$rc2" "$RD_ADDR" "$RD_NAME"); then
      RD_ST=fail; RD_MSG="${rp:-не удалось создать $RD_ADDR}"
      bot_send "$rc2" "$(mx_msg "❌" "Ящик не создан" "Адрес $(h "$(nolink "$RD_ADDR")") недоступен — попробуйте другое имя.")" "$(kb "$(kb_row "📮 Получить ящик|u/reg")")" >/dev/null 2>&1 || true
      echo "Ящик не создан: $RD_MSG"; return 1
    fi
    RD_ST=new
    bot_send "$rc2" "$(reg_creds_text "$RD_ADDR" "$rp")" "$(reg_creds_kb)" >/dev/null 2>&1 || true
    echo "Ящик создан: $RD_ADDR ($RD_NAME), пароль отправлен в MAX"
  else
    if [[ -z "$(mb_resolve "$RD_ADDR")" ]]; then RD_ST=fail; RD_MSG="Ящика $RD_ADDR уже нет"; echo "$RD_MSG"; return 1; fi
    if rp=$(mu_line_addr "$RD_ADDR") && [[ "$(cut -f1 <<<"$rp")" != "$ru" ]]; then
      RD_ST=fail; RD_MSG="Ящик $RD_ADDR уже зарегистрирован за другим пользователем ($(cut -f4 <<<"$rp"))"
      bot_send "$rc2" "$(mx_msg "✖" "Ящик не привязан" "$(h "$(nolink "$RD_ADDR")") уже зарегистрирован за другим пользователем.")" >/dev/null 2>&1 || true
      echo "$RD_MSG"; return 1
    fi
    mu_set "$ru" "$rc2" "$RD_ADDR" "$RD_NAME" 0
    RD_ST="link"
    bot_send "$rc2" "$(mx_msg "🔗" "Ящик привязан" "📮 $(h "$(nolink "$RD_ADDR")")" "Теперь здесь можно сменить пароль, включить автоответ и пересылку, получать уведомления о письмах.")" "$(kb "$(kb_row "📮 Мой ящик|u/home" "📲 Настроить почту|u/help")")" >/dev/null 2>&1 || true
    echo "Ящик привязан: $RD_ADDR ($RD_NAME)"
  fi
}

# Ответ пользователя текстом на вопрос бота; 0 — обработано
bot_user_wait() { # ЧАТ UID ИМЯ ТЕКСТ
  local chat="$1" uid="$2" nm="$3" text="$4" f="$BASE_DIR/bot-wait-$1" kind arg ts a dom code login name prob pass out rc=0 l id
  [[ -r "$f" ]] || return 1
  IFS='|' read -r kind arg ts <"$f"
  [[ "$kind" =~ ^(ureg|ulink|ulinkp|uvac|ufwd)$ ]] || return 1
  rm -f "$f"
  (( $(date +%s) - ${ts:-0} < 900 )) || return 1
  text="${text#"${text%%[![:space:]]*}"}"; text="${text%"${text##*[![:space:]]}"}"
  if [[ "${text,,}" =~ ^/?(отмена|cancel|меню|menu|start)$ ]]; then return 1; fi
  reg_load
  a=$(mu_addr "$uid" 2>/dev/null || true)
  local back; back=$(kb "$(kb_row "📮 Мой ящик|u/home")")
  case "$kind" in
    ureg)
      dom="${arg%%:*}"
      [[ -z "$a" ]] || { bot_send "$chat" "$(mx_msg "📮" "У вас уже есть ящик" "$(h "$(nolink "$a")")")" "$back"; return 0; }
      login="${text%%[[:space:]]*}"; name="${text#"$login"}"; name="${name#"${name%%[![:space:]]*}"}"
      login="${login,,}"; login="${login%%@*}"
      [[ -n "$name" ]] || name="$nm"
      prob=$(reg_problem "$login" "$dom")
      if [[ -n "$prob" ]]; then
        printf '%s|%s|%s\n' ureg "$dom" "$(date +%s)" >"$f"
        bot_send "$chat" "$(mx_msg "❌" "Такое имя не подойдёт" "$(h "${prob^}")." "" "Пришлите другое имя — или выберите из предложенных выше.")" "$(kb "$(kb_row "✖ Отмена|u/home")")"
        return 0
      fi
      out=$(reg_confirm "$chat" "$login@$dom" "$name")
      bot_send "$chat" "$(jq -r .text <<<"$out")" "$(jq -c .attachments <<<"$out")" ;;
    ulink)
      text="${text,,}"
      prob=$(link_problem "$uid" "$text")
      if [[ -n "$prob" ]]; then
        bot_send "$chat" "$(mx_msg "❌" "Не получилось" "$(h "$prob").")" "$(kb "$(kb_row "✍️ Другой адрес|u/link" "✖ Отмена|u/home")")"
      else
        printf '%s|%s|%s\n' ulinkp "$text" "$(date +%s)" >"$f"
        bot_send "$chat" "$(mx_msg "🔐" "Шаг 2 из 2 · пароль" "📮 <b>$(h "$(nolink "$text")")</b>" "" "Пришлите пароль от этого ящика — так видно, что он ваш. Сообщение с паролем я сразу удалю.")" \
          "$(kb "$(kb_row "🙋 Не помню пароль — спросить администратора|u/linkreq:$text")" "$(kb_row "✖ Отмена|u/home")")"
      fi ;;
    ulinkp)
      local gone=1
      [[ -z "${BOT_UMID:-}" ]] || bot_api DELETE "/messages?message_id=$(jq -rn --arg m "$BOT_UMID" '$m | @uri')" 2>/dev/null | jq -e '.success == true' >/dev/null 2>&1 || gone=0
      if reg_link_pass "$uid" "$chat" "$arg" "$text" "$nm"; then
        bot_send "$chat" "$(mx_msg "🔗" "Ящик привязан" "📮 $(h "$(nolink "$RA_ADDR")")" "Теперь здесь можно читать письма, менять пароль, включить автоответ и уведомления о письмах." \
          "$( ((gone)) || printf '\n%s' "⚠️ Удалите сообщение с паролем из чата — у меня не получилось.")")" "$(kb "$(kb_row "📮 Мой ящик|u/home" "📲 Настроить почту|u/help")")"
      else
        [[ "$RA_MSG" != Пароль\ не\ подошёл.\ Осталось* ]] || printf '%s|%s|%s\n' ulinkp "$arg" "$(date +%s)" >"$f"
        bot_send "$chat" "$(mx_msg "❌" "Не получилось" "$(h "$RA_MSG")." "$( [[ -r "$f" ]] && echo "Пришлите пароль ещё раз.")" "$( ((gone)) || echo "⚠️ Удалите сообщение с паролем из чата.")")" \
          "$(kb "$(kb_row "🙋 Спросить администратора|u/linkreq:$arg")" "$(kb_row "✖ Отмена|u/home")")"
      fi ;;
    uvac)
      [[ -n "$a" ]] || return 0
      out=$(mb_vacation "$a" on "${text:0:2000}" 2>&1) || rc=$?
      bot_send "$chat" "$(mx_msg "$( ((rc)) && echo "❌" || echo "🏖️")" "$( ((rc)) && echo "Автоответ не включён" || echo "Автоответ включён")" \
        "$( ((rc)) && pre "$(bot_out 4 <<<"$out")" || echo "Отправители получат ваш текст (не чаще раза в несколько дней каждому).")")" "$back" ;;
    ufwd)
      [[ -n "$a" ]] || return 0
      if [[ "${text,,}" == "off" || "${text,,}" == "выкл" ]]; then out=$(mb_forward "$a" off 2>&1) || rc=$?
      else out=$(mb_forward "$a" "$text" copy 2>&1) || rc=$?; fi
      bot_send "$chat" "$(mx_msg "$( ((rc)) && echo "❌" || echo "↪️")" "Пересылка" "$(pre "$(bot_out 4 <<<"$out")")")" "$back" ;;
    *) return 1 ;;
  esac
  return 0
}

# Нажатие пользовательской кнопки (u/…): доступно любому, работает только с ЕГО ящиком
bot_user_action() { # ПОЛЕЗНАЯ_НАГРУЗКА ЧАТ CALLBACK UID ИМЯ
  local raw="${1#u/}" chat="$2" cb="$3" uid="$4" nm="$5" act arg a body="" out rc=0 np sec url dom l
  BU_NAME="$nm"
  bot_loader_start u
  [[ "$raw" =~ ^[a-z]+(:[A-Za-z0-9@._:/+-]*)?$ ]] || { bot_answer "$cb" "" "Неизвестная кнопка"; return 0; }
  act="${raw%%:*}"; arg=""; [[ "$raw" == *:* ]] && arg="${raw#*:}"
  printf '%s кнопка u/%s от %s\n' "$(date -Is)" "$raw" "$uid"
  a=$(mu_addr "$uid" 2>/dev/null || true)
  [[ -z "$a" || -n "$(mb_resolve "$a")" ]] || { tsv_del "$MU_FILE" 1 "$uid"; a=""; }
  reg_load
  local wait="$BASE_DIR/bot-wait-$chat" cancel
  cancel=$(kb "$(kb_row "✖ Отмена|u/home")")
  case "$act" in
    home) rm -f "$wait"; body=$(bot_user_home "$uid" "$chat") ;;
    help)
      if [[ -z "$arg" ]]; then body=$(bot_help_menu "$a")
      else
        out=$(help_text "$arg" "$a") || { bot_answer "$cb" "" ""; return 0; }
        local -a hr=()
        if [[ ( "$arg" == iphone || "$arg" == mac ) && -n "$a" ]] && web_on; then hr+=("$(kb_row "📲 Профиль для iPhone и Mac|u/prof")"); fi
        [[ "$arg" == servers ]] || hr+=("$(kb_row "⚙️ Настройки серверов|u/help:servers")")
        hr+=("$(kb_row "⬅️ Устройства|u/help" "📮 Мой ящик|u/home")")
        bot_answer "$cb" "" ""
        bot_send "$chat" "$out" "$(kb "${hr[@]}")"
        return 0
      fi ;;
    admreq)
      rm -f "$BASE_DIR/bot-asked-$chat"
      bot_request_access "$chat" "$uid" "$nm"
      bot_answer "$cb" "" "Запрос отправлен администратору"
      return 0 ;;
    reg|regd)
      [[ -z "$a" ]] || { bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "У вас уже есть ящик"; return 0; }
      if l=$(req_of_uid "$uid"); then bot_answer "$cb" "" "Заявка на $(cut -f5 <<<"$l") уже ждёт решения"; return 0; fi
      local code="" doms
      code=$(bot_inv_code "$chat" || true)
      if [[ -n "$code" ]]; then doms=$(tsv_get "$INV_FILE" 1 "$code" | cut -f2)
      elif [[ "$REG_ON" == "1" ]]; then doms="$REG_DOMAINS"
      else bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "Регистрация только по приглашению"; return 0; fi
      if [[ "$act" == "regd" ]]; then
        [[ " $doms " == *" $arg "* ]] || return 0
        dom="$arg"
      elif [[ $(wc -w <<<"$doms") -gt 1 ]]; then
        local -a dr=()
        for dom in $doms; do dr+=("@$dom|u/regd:$dom"); done
        bot_answer "$cb" "$(scr "$(mx_msg "🌐" "Выберите домен" "В каком домене нужен ящик?")" "$(kb_grid "${dr[@]}" "✖ Отмена|u/home")")" ""
        return 0
      else
        dom="${doms%% *}"
      fi
      printf '%s|%s|%s\n' ureg "$dom" "$(date +%s)" >"$wait"
      local -a sr=()
      local sg
      while read -r sg; do [[ -z "$sg" ]] || sr+=("$(kb_row "📮 $sg@$dom|u/regpk:$sg@$dom")"); done < <(reg_suggest "$nm" "$dom")
      body=$(scr "$(mx_msg "✍️" "Шаг 1 из 2 · Имя ящика" "$( ((${#sr[@]})) && echo "Выберите готовый адрес или пришлите своё имя латиницей." || echo "Пришлите имя ящика латиницей.")" "" \
        "Пример: <code>ivan.petrov</code> → ivan.petrov@$(h "$(nolink "$dom")")" "Можно: латинские буквы, цифры, точка, дефис." "" \
        "Подпись в письмах — как в MAX. Чтобы другая, пришлите через пробел: <code>ivan.petrov Иван Петров</code>")" "$(kb "${sr[@]}" "$(kb_row "✖ Отмена|u/home")")") ;;
    regpk)
      [[ -z "$a" ]] || { bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "У вас уже есть ящик"; return 0; }
      l=$(reg_problem "${arg%@*}" "${arg#*@}")
      [[ -z "$l" ]] || { bot_answer "$cb" "" "${l^}"; return 0; }
      rm -f "$wait"
      body=$(reg_confirm "$chat" "$arg" "$nm") ;;
    regok)
      [[ -z "$a" ]] || { bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "У вас уже есть ящик"; return 0; }
      local pa="" pn="" pt=0
      [[ -r "$BASE_DIR/bot-regp-$chat" ]] && IFS='|' read -r pa pn pt <"$BASE_DIR/bot-regp-$chat"
      if [[ "$pa" != "$arg" ]] || (( $(date +%s) - ${pt:-0} > 1800 )); then bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "Выбор устарел — начните заново"; return 0; fi
      rm -f "$BASE_DIR/bot-regp-$chat" "$wait"
      [[ "$pn" != "-" ]] || pn="$nm"
      if reg_apply "$uid" "$chat" "${arg%@*}" "${arg#*@}" "$pn" "$(bot_inv_code "$chat" || true)"; then
        if [[ "$RA_ST" == new ]]; then body=$(scr "$(reg_creds_text "$RA_ADDR" "$RA_PASS")" "$(reg_creds_kb)")
        else body=$(scr "$(mx_msg "📨" "Заявка отправлена" "📮 <b>$(h "$(nolink "$RA_ADDR")")</b>" "" "Администратор уже получил её. Как только одобрит — пришлю сюда логин и пароль." "А пока можно посмотреть, как настроить почту.")" "$(kb "$(kb_row "📲 Как настроить почту|u/help")")"); fi
      else
        body=$(scr "$(mx_msg "❌" "Ящик не создан" "$(h "$RA_MSG").")" "$(kb "$(kb_row "✍️ Другое имя|u/regd:${arg#*@}" "✖ Отмена|u/home")")")
      fi ;;
    link)
      [[ -z "$a" ]] || { bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "Ящик уже привязан"; return 0; }
      printf '%s|%s|%s\n' ulink "" "$(date +%s)" >"$wait"
      body=$(scr "$(mx_msg "🔗" "Привязать свой ящик · шаг 1 из 2" "Пришлите адрес ящика на этом сервере." "Затем я попрошу пароль от него — так видно, что ящик ваш. Один ящик можно привязать только к одному человеку.")" "$cancel") ;;
    qreq|qreqs)
      [[ -n "$a" ]] || { bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "Сначала получите ящик"; return 0; }
      local qc qu qw
      read -r qc qu < <(q_now "$a")
      (( qc > 0 )) || { bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "У ящика нет ограничения"; return 0; }
      qw=$(q_req_wait "$uid")
      if (( qw > 0 )); then
        body=$(scr "$(mx_msg "⏳" "Запрос уже отправлен" "Администратор получил его. Повторить можно через $(( (qw + 3599) / 3600 )) ч.")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")")
      elif [[ "$act" == qreq ]]; then
        local -a qr=()
        mapfile -t qr < <(q_rows "u/qreqs" "" "$qc")
        qr+=("$(kb_row "✖ Отмена|u/home")")
        body=$(scr "$(mx_msg "💽" "Больше места" "📮 $(h "$(nolink "$a")")" "Сейчас: $(q_label "$qc") · занято $(human_bytes "$qu") ($(( qu * 100 / (qc * 1073741824) ))%)" "" "Сколько нужно? Администратор получит запрос и решит.")" "$(kb "${qr[@]}")")
      else
        q_gb_ok "$arg" && { (( arg == 0 || arg > qc )); } || { bot_answer "$cb" "" "Выберите размер больше нынешнего"; return 0; }
        if q_req_send "$uid" "$a" "$arg" "$nm" >/dev/null 2>&1; then
          touch "$BASE_DIR/qreq-$uid"
          body=$(scr "$(mx_msg "📨" "Запрос отправлен" "Просите: <b>$(q_label "$arg")</b>." "Когда администратор решит, я напишу сюда. А пока можно освободить место — очистить «Корзину» и «Спам».")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")")
        else
          body=$(scr "$(mx_msg "❌" "Не получилось отправить" "Попробуйте позже.")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")")
        fi
      fi ;;
    linkreq)
      [[ -z "$a" ]] || { bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "Ящик уже привязан"; return 0; }
      rm -f "$wait"
      if reg_link_apply "$uid" "$chat" "$arg" "$nm"; then
        body=$(scr "$(mx_msg "⏳" "Запрос отправлен" "Администратор проверит, что $(h "$(nolink "$RA_ADDR")") — ваш ящик. Ответ придёт сюда.")" "$(kb "$(kb_row "📮 Главная|u/home")")")
      else
        body=$(scr "$(mx_msg "❌" "Не получилось" "$(h "$RA_MSG").")" "$(kb "$(kb_row "✍️ Другой адрес|u/link" "✖ Отмена|u/home")")")
      fi ;;
    *)
      if [[ -z "$a" ]]; then bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "Сначала получите или привяжите ящик"; return 0; fi
      case "$act" in
        ml)
          [[ "${arg%%:*}" =~ ^(spam|del)$ ]] || { bot_answer "$cb" "" "Неизвестная кнопка"; return 0; }
          body=$(mail_btn_done "${arg%%:*}" "${arg#*:}" "$a" "$(kb "$(kb_row "📮 Мой ящик|u/home")")") ;;
        pass)
          body=$(scr "$(mx_msg "❓" "Новый пароль ящика?" "Старый пароль перестанет работать во всех программах и на телефоне — там нужно будет ввести новый." \
            "Забыли пароль? Это и есть восстановление.")" "$(kb "$(kb_row "✅ Да, новый пароль|u/passdo:$(date +%s)" "✖ Отмена|u/home")")") ;;
        passdo)
          if [[ ! "$arg" =~ ^[0-9]+$ ]] || (( $(date +%s) - arg > 600 )); then bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "Кнопка устарела"; return 0; fi
          np=$(gen_password)
          if out=$(MB_PASSWORD="$np" mb_passwd "$a" 2>&1); then
            body=$(scr "$(mx_msg "🔐" "Новый пароль" "📮 <code>$(h "$a")</code>" "🔐 <code>$(h "$np")</code>" "" \
              "Введите его в почтовых программах. Сохраните пароль и удалите это сообщение.")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")")
          else
            body=$(scr "$(mx_msg "❌" "Пароль не изменён" "$(pre "$(bot_out 4 <<<"$out")")")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")")
          fi ;;
        app)
          if sec=$(mb_app_create "$a" "MAX $(date '+%d.%m %H:%M')"); then
            bot_send "$chat" "$(mx_msg "🔑" "Пароль приложения" "📮 Логин: <code>$(h "$a")</code>" "🔐 Пароль: <code>$(h "$sec")</code>" "" \
              "Вставьте его в почтовую программу вместо основного пароля. Отдельный пароль для каждого устройства: потеряли телефон — администратор отключит только его." \
              "Удалите это сообщение, когда настроите программу.")"
            bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "🔑 Пароль создан"
          else
            bot_answer "$cb" "" "Не удалось: у ящика уже 5 паролей приложений"
          fi
          return 0 ;;
        vac)
          if [[ "$(jm "$(jq -cn --arg i "$(mb_resolve "$a")" '[["VacationResponse/get", {accountId: $i}, "0"]]')" 2>/dev/null | jq -r '.methodResponses[0][1].list[0].isEnabled // false')" == "true" ]]; then
            ( mb_vacation "$a" off ) >/dev/null 2>&1 || true
            bot_answer "$cb" "$(bot_user_home "$uid" "$chat")" "🏖️ Автоответ выключен"; return 0
          fi
          printf '%s|%s|%s\n' uvac "" "$(date +%s)" >"$wait"
          body=$(scr "$(mx_msg "✍️" "Текст автоответа" "Пришлите текст. Пример: Я в отпуске до 10 января, по срочным вопросам — info@…")" "$cancel") ;;
        fwd)
          printf '%s|%s|%s\n' ufwd "" "$(date +%s)" >"$wait"
          body=$(scr "$(mx_msg "✍️" "Пересылка" "Пришлите адреса через запятую — куда пересылать письма (копия останется в ящике)." "<code>off</code> — выключить пересылку.")" "$cancel") ;;
        watch)
          l=$(mu_line "$uid" | cut -f5)
          mu_field_set "$uid" 5 "$([[ "$l" == "1" ]] && echo 0 || echo 1)"
          body=$(bot_user_home "$uid" "$chat") ;;
        prof)
          if url=$(profile_link "$a" "$nm"); then
            bot_send "$chat" "$(mx_msg "📲" "Профиль почты для iPhone и Mac" "Нажмите кнопку и откройте ссылку в <b>Safari</b> (на Mac — в любом браузере)." \
              "iPhone: «Разрешить» → «Настройки» → «Профиль загружен» → «Установить»." "Mac: откройте скачанный файл → «Системные настройки» → «Профили»." "" \
              "Ссылка одноразовая и действует 15 минут. В профиле — отдельный пароль приложения.")" "$(kb "$(kb_row "📲 Установить профиль|$url")")"
            bot_answer "$cb" "" "Ссылка отправлена"
          else
            rc=$?
            bot_answer "$cb" "" "$( (( rc == 2 )) && echo "У ящика уже 5 паролей приложений" || echo "Панель на сервере выключена — настройте вручную")"
          fi
          return 0 ;;
        web)
          url=$(web_login_link "$uid") || { bot_answer "$cb" "" "Веб-панель выключена"; return 0; }
          bot_send "$chat" "$(mx_msg "📊" "Панель" "Ссылка одноразовая и действует 10 минут.")" "$(kb "$(kb_row "📊 Открыть панель|$url")")"
          bot_answer "$cb" "" ""
          return 0 ;;
        *) bot_answer "$cb" "" "Неизвестная кнопка"; return 0 ;;
      esac ;;
  esac
  bot_answer "$cb" "$body" ""
}

# ---- Бот: экраны администратора для пользователей, приглашений, копирования ------
bot_screen_users() {
  local rid kind u c a n ts w cnt=0
  local -a L=() rows=()
  reg_load; req_prune
  L=("📝 Регистрация: $(reg_mode_text)$( [[ "$(reg_mode)" == open ]] && echo " (сегодня: $(reg_open_today) из $REG_OPEN_DAY_MAX)")"
     "🌐 Домены: $(h "$(nolink "$REG_DOMAINS")") · 📏 новым ящикам: $( (( REG_QUOTA > 0 )) && echo "$REG_QUOTA ГБ" || echo "без ограничения")")
  if [[ -s "$REG_REQ" ]]; then
    L+=("" "⏳ <b>Заявки:</b>")
    while IFS=$'\t' read -r rid kind u c a n ts; do
      [[ -n "$rid" ]] || continue
      L+=("• $(h "$n") → $(h "$(nolink "$a")")$( [[ "$kind" == link ]] && echo " (привязать свой)")")
      if [[ "$kind" == link ]]; then rows+=("$(kb_row "✅ ${a%@*}|e/regok:$rid" "✖ Отклонить|e/regno:$rid")")
      else rows+=("$(kb_row "✅ ${a%@*} · $(q_label "$REG_QUOTA")|e/regok:$rid" "📏|e/rqok:$rid" "✖|e/regno:$rid")"); fi
    done <"$REG_REQ"
  fi
  if [[ -s "$MU_FILE" ]]; then
    L+=("" "👤 <b>Пользователи MAX:</b>")
    while IFS=$'\t' read -r u c a n w ts; do
      [[ -n "$u" ]] || continue
      cnt=$(( cnt + 1 ))
      (( cnt <= 25 )) && L+=("• $(h "$n") — $(h "$(nolink "$a")")$( [[ "$w" == 1 ]] && echo " 📩")")
      (( cnt <= 6 )) && rows+=("$(kb_row "✖ Отвязать ${n:0:20}|e/ask:unlink:$u")")
    done <"$MU_FILE"
  else
    L+=("" "Пока никто не получил ящик через бота.")
  fi
  local -a rm=()
  [[ "$(reg_mode)" == open ]] || rm+=("⚡ Открытая|e/regmode:open")
  [[ "$(reg_mode)" == req ]] || rm+=("📝 По заявкам|e/regmode:req")
  [[ "$(reg_mode)" == off ]] || rm+=("🔒 Закрыть|e/regmode:off")
  rows+=("$(kb_row "${rm[@]}")" "$(kb_row "🎟 Приглашения|e/inv" "$([[ "$REG_WEB" == "1" ]] && echo "🌐 С сайта: да" || echo "🌐 С сайта: нет")|e/regweb")")
  rows+=("$(kb_row "📏 Размер новых: $(q_label "$REG_QUOTA")|e/rqpick" "🌐 Домены|e/wait:regdom")")
  rows+=("$(kb_row "📣 Написать новость|e/wait:news")")
  rows+=("$(kb_row "⬅️ Почта|e/sec:mail" "🔄 Обновить|e/users")")
  scr "$(mx_msg "🙋" "Пользователи и заявки" "${L[@]}")" "$(kb "${rows[@]}")"
}

bot_screen_inv() {
  local code d left exp c n=0 dom
  local -a L=() rows=() add=()
  inv_prune
  if [[ -s "$INV_FILE" ]]; then
    while IFS=$'\t' read -r code d left exp c; do
      [[ -n "$code" ]] || continue
      n=$(( n + 1 ))
      L+=("🎟 <code>$code</code> · @$(h "$(nolink "$d")") · осталось $left · до $(date -d "@$exp" '+%d.%m')")
      rows+=("$(kb_row "🔗 Ссылка $code|e/invshow:$code" "🗑 Удалить|e/invdel:$code")")
    done <"$INV_FILE"
  fi
  (( n > 0 )) || L+=("Приглашений нет.")
  L+=("" "По ссылке-приглашению человек сам создаёт ящик в боте — без вашего подтверждения. Новое приглашение: 10 человек, 7 дней.")
  for dom in $(mail_domains | head -n 4); do add+=("➕ @$dom|e/invadd:$dom"); done
  rows+=("$(kb_grid "${add[@]}" | jq -c '.[0].payload.buttons[]')")
  rows+=("$(kb_row "⬅️ Пользователи|e/users")")
  scr "$(mx_msg "🎟" "Приглашения" "${L[@]}")" "$(kb "${rows[@]}")"
}

bot_send_invite() { # ЧАТ КОД
  local l link
  l=$(tsv_get "$INV_FILE" 1 "$2") || return 0
  link=$(inv_link "$2")
  local -a L=("🌐 Домен: @$(h "$(nolink "$(cut -f2 <<<"$l")")") · 👥 осталось: $(cut -f3 <<<"$l") · ⏳ до $(date -d "@$(cut -f4 <<<"$l")" '+%d.%m.%Y')" "")
  if [[ -n "$link" ]]; then L+=("Перешлите ссылку людям — по ней бот сразу предложит создать ящик:" "$link")
  else L+=("Пусть человек найдёт бота в MAX и пришлёт ему код: <code>$2</code>"); fi
  bot_send "$1" "$(mx_msg "🎟" "Приглашение" "${L[@]}")" "$(kb "$(kb_row "🎟 Приглашения|e/inv")")"
}

bot_screen_mbcp() { # АДРЕС — куда копировать
  local a="$1" x
  local -a b=()
  while read -r x; do
    [[ -n "$x" && "$x" != "$a" ]] || continue
    b+=("📮 $x|e/mbcpt:$a/$x")
  done < <(bot_mail_accounts)
  b+=("⬅️ Ящик|e/mb:$a")
  scr "$(mx_msg "📦" "Скопировать письма" "Из $(h "$(nolink "$a")") — в какой ящик?" "Копирование идёт внутри сервера, пароли не нужны; повторный запуск не создаёт дублей.")" "$(kb_grid "${b[@]}")"
}

bot_screen_mbcpt() { # ОТКУДА/КУДА — как копировать
  local f="${1%%/*}" t="${1#*/}"
  scr "$(mx_msg "📦" "Как копировать?" "📤 $(h "$(nolink "$f")") → 📮 $(h "$(nolink "$t")")" "" \
    "📁 В папку — всё ляжет в отдельную папку «Из $(h "$(nolink "$f")")»." "🔀 В те же папки — Входящие во Входящие, Отправленные в Отправленные." \
    "📦 Перенести — как «в те же папки», но из старого ящика письма удалятся." "«Корзина» и «Спам» не копируются.")" \
    "$(kb "$(kb_row "📁 В папку|e/ask:mbcp:$1/f")" "$(kb_row "🔀 В те же папки|e/ask:mbcp:$1/m")" "$(kb_row "📦 Перенести|e/ask:mbcp:$1/v")" "$(kb_row "⬅️ Назад|e/mbcp:$f")")"
}

bot_screen_mbmv() { # АДРЕС — сменить адрес или домен
  local a="$1" d
  local -a b=()
  for d in $(mail_domains); do
    [[ "$d" != "${a#*@}" ]] && b+=("→ @$d|e/ask:mbren:$a/${a%@*}@$d")
  done
  b+=("✍️ Другой адрес|e/wait:mbren:$a" "⬅️ Ящик|e/mb:$a")
  scr "$(mx_msg "🔀" "Сменить адрес ящика" "📮 $(h "$(nolink "$a")")" "" \
    "Письма, папки и пароль останутся. Старый адрес станет псевдонимом — письма на него будут приходить сюда же." \
    "$( (( ${#b[@]} > 2 )) && echo "Перевести в другой домен:" || echo "Других доменов нет — можно сменить имя ящика.")")" "$(kb_grid "${b[@]}")"
}

# ---- Консоль: регистрация, приглашения, пользователи ----------------------------
do_selfreg() (
  local sub="${1:-status}" v w
  reg_load
  case "$sub" in
    on)  reg_mode_set req; ok "Регистрация через бота открыта: человек пишет боту → «Получить ящик» → вы подтверждаете заявку." ;;
    open) reg_mode_set open; ok "Открытая регистрация: любой, кто найдёт бота, сразу получает ящик (один на человека, не больше $REG_OPEN_DAY_MAX в сутки)." ;;
    off) reg_mode_set off; ok "Регистрация закрыта: ящики через бота — только по приглашениям (js-mail invite add)." ;;
    quota)
      v="${2:-}"; [[ "$v" =~ ^[0-9]+$ ]] || die "Использование: js-mail selfreg quota <ГБ> (0 — без ограничения)"
      REG_QUOTA="$v"; reg_save; ok "Новым ящикам из бота: $( ((v)) && echo "$v ГБ" || echo "без ограничения")." ;;
    domains)
      shift; [[ $# -gt 0 ]] || die "Использование: js-mail selfreg domains <домен> [домен…]"
      for w in "$@"; do is_mail_domain "${w,,}" || die "Домен $w не подключён."; done
      REG_DOMAINS="${*,,}"; reg_save; ok "Через бота можно получить ящик в: $REG_DOMAINS" ;;
    reserve)
      case "${2:-}" in
        add) [[ -n "${3:-}" ]] || die "Укажите имя"; REG_RESERVED=$(words_add "$REG_RESERVED" "${3,,}") ;;
        del) REG_RESERVED=$(words_del "$REG_RESERVED" "${3,,}") ;;
        *) die "Использование: js-mail selfreg reserve add|del <имя>" ;;
      esac
      reg_save; ok "Запрещённые имена (кроме служебных): ${REG_RESERVED:-нет}" ;;
    status)
      hdr "🙋 РЕГИСТРАЦИЯ ЯЩИКОВ ЧЕРЕЗ MAX"
      kv "📝" "Регистрация" "$(reg_mode_text)"
      kv "🌐" "Домены" "$REG_DOMAINS"
      kv "📏" "Квота новых" "$( ((REG_QUOTA)) && echo "$REG_QUOTA ГБ" || echo "без ограничения")"
      kv "⛔" "Служебные имена" "$REG_RESERVED_BASE${REG_RESERVED:+ $REG_RESERVED}"
      kv "👤" "Один человек" "— один ящик"
      req_prune
      if [[ -s "$REG_REQ" ]]; then kv "⏳" "Заявок" "$(grep -c . "$REG_REQ") — решать кнопками в MAX (Почта → Пользователи)"; fi
      note "Команды: js-mail selfreg open|on|off | quota <ГБ> | domains <домены> | reserve add|del <имя>"
      note "Приглашения: js-mail invite · пользователи: js-mail users" ;;
    *) die "Использование: js-mail selfreg open|on|off|status | quota <ГБ> | domains <домен…> | reserve add|del <имя>" ;;
  esac
)

do_invite() (
  local sub="${1:-list}" code d left exp c dom n days
  case "$sub" in
    add)
      dom="${2:-$MAIL_DOMAIN}"; n="${3:-10}"; days="${4:-7}"
      is_mail_domain "${dom,,}" || die "Домен $dom не подключён."
      [[ "$n" =~ ^[0-9]+$ && "$days" =~ ^[0-9]+$ ]] && (( n > 0 && days > 0 )) || die "Использование: js-mail invite add [домен] [человек] [дней]"
      code=$(inv_new "$dom" "$n" "$days")
      ok "Приглашение $code: $n человек, $days дн., ящики @$dom"
      if [[ -n "$(inv_link "$code")" ]]; then kv "🔗" "Ссылка" "$(inv_link "$code")"
      else note "Ник бота неизвестен: пусть человек напишет боту код $code."; fi ;;
    del|rm)
      [[ -n "${2:-}" ]] || die "Использование: js-mail invite del <код>"
      tsv_get "$INV_FILE" 1 "$2" >/dev/null || die "Нет приглашения $2"
      tsv_del "$INV_FILE" 1 "$2"; ok "Приглашение $2 удалено." ;;
    list|ls)
      hdr "🎟 ПРИГЛАШЕНИЯ"
      inv_prune
      if [[ ! -s "$INV_FILE" ]]; then note "Приглашений нет: js-mail invite add [домен] [человек] [дней]"; return 0; fi
      while IFS=$'\t' read -r code d left exp c; do
        printf '   %s%s%s  @%s · осталось %s · до %s\n' "$C_V" "$code" "$C_0" "$d" "$left" "$(date -d "@$exp" '+%d.%m.%Y')"
        [[ -z "$(inv_link "$code")" ]] || note "   $(inv_link "$code")"
      done <"$INV_FILE" ;;
    *) die "Использование: js-mail invite [list] | add [домен] [человек] [дней] | del <код>" ;;
  esac
)

do_users() (
  local sub="${1:-list}" u c a n w ts l
  case "$sub" in
    list|ls)
      hdr "👤 ПОЛЬЗОВАТЕЛИ MAX С ПОЧТОВЫМИ ЯЩИКАМИ"
      if [[ ! -s "$MU_FILE" ]]; then note "Пока никого: ящик через бота (js-mail selfreg on, js-mail invite add)."; return 0; fi
      while IFS=$'\t' read -r u c a n w ts; do
        printf '   %s%s%s — %s  %s(MAX %s, с %s%s)%s\n' "$C_V" "$a" "$C_0" "$n" "$C_D" "$u" "$(date -d "@$ts" '+%d.%m.%Y')" "$([[ "$w" == 1 ]] && echo ", письма в MAX")" "$C_0"
      done <"$MU_FILE"
      note "Отвязать: js-mail users unlink <адрес | id>" ;;
    unlink)
      [[ -n "${2:-}" ]] || die "Использование: js-mail users unlink <адрес | id>"
      if l=$(mu_line "$2") || l=$(mu_line_addr "$2"); then
        tsv_del "$MU_FILE" 1 "$(cut -f1 <<<"$l")"
        ok "Ящик $(cut -f3 <<<"$l") отвязан от MAX (сам ящик не тронут)."
      else die "Нет такого пользователя: js-mail users"; fi ;;
    requests|req)
      hdr "⏳ ЗАЯВКИ НА ЯЩИКИ"
      req_prune
      if [[ ! -s "$REG_REQ" ]]; then note "Заявок нет."; return 0; fi
      local rid kind
      while IFS=$'\t' read -r rid kind u c a n ts; do
        [[ -n "$rid" ]] || continue
        printf '   %s%s%s  %s → %s%s%s  %s(%s, MAX %s)%s\n' "$C_B" "$rid" "$C_0" "$n" "$C_V" "$a" "$C_0" "$C_D" \
          "$( [[ "$kind" == link ]] && echo "привязать свой" || echo "новый ящик") · $(date -d "@$ts" '+%d.%m %H:%M')" "$u" "$C_0"
      done <"$REG_REQ"
      note "Решение: js-mail users approve <id> | reject <id>" ;;
    approve|ok|reject|no)
      [[ -n "${2:-}" ]] || die "Использование: js-mail users $sub <id заявки> (список: js-mail users requests)"
      local r=ok; [[ "$sub" == reject || "$sub" == no ]] && r=no
      if l=$(reg_decide "$2" "$r"); then ok "$l"; else die "$l"; fi ;;
    *) die "Использование: js-mail users [list] | requests | approve <id> | reject <id> | unlink <адрес | id>" ;;
  esac
)

selfreg_submenu() {
  local c v
  SUBMENU_BACK=0
  reg_load
  printf '\n🙋 Ящики через бота MAX\n'
  printf '  1) 📝 Режим регистрации (сейчас: %s)\n' "$(reg_mode_text)"
  printf '  2) 🎟 Приглашения: список\n  3) ➕ Новое приглашение\n  4) 📏 Квота новых ящиков (сейчас: %s)\n' "$( ((REG_QUOTA)) && echo "$REG_QUOTA ГБ" || echo "без ограничения")"
  printf '  5) 🌐 Домены для регистрации (сейчас: %s)\n  6) 👤 Пользователи MAX и их ящики\n  7) ℹ️  Состояние\n' "$REG_DOMAINS"
  printf '  8) ⏳ Заявки: одобрить / отклонить%s\n  0) ↩️  Назад\n' "$( v=$(req_count); (( v > 0 )) && printf ' %s(ждут: %s)%s' "$C_Y" "$v" "$C_0")"
  read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
  case "$c" in
    8) run_action do_users requests
       if (( $(req_count) > 0 )); then
         read -r -p "ID заявки (Enter — назад): " v </dev/tty || v=""
         if [[ -n "$v" ]]; then
           local yn; read -r -p "1 — одобрить, 2 — отклонить: " yn </dev/tty || yn=""
           case "$yn" in 1) run_action do_users approve "$v" ;; 2) run_action do_users reject "$v" ;; esac
         fi
       fi ;;
    1) printf '  1) ⚡ Открытая — ящик сразу, без подтверждения\n  2) 📝 По заявкам — вы подтверждаете\n  3) 🔒 Закрыта — только приглашения\n'
       read -r -p "Выбор: " v </dev/tty || v=""
       case "$v" in 1) run_action do_selfreg open ;; 2) run_action do_selfreg on ;; 3) run_action do_selfreg off ;; esac ;;
    2) run_action do_invite list ;;
    3) read -r -p "Домен [$MAIL_DOMAIN]: " v </dev/tty || v=""
       local n d
       read -r -p "Сколько человек [10]: " n </dev/tty || n=""
       read -r -p "Сколько дней действует [7]: " d </dev/tty || d=""
       run_action do_invite add "${v:-$MAIL_DOMAIN}" "${n:-10}" "${d:-7}" ;;
    4) read -r -p "ГБ (0 — без ограничения): " v </dev/tty || v=""; [[ -z "$v" ]] || run_action do_selfreg quota "$v" ;;
    5) read -r -p "Домены через пробел: " v </dev/tty || v=""
       # shellcheck disable=SC2086
       [[ -z "$v" ]] || run_action do_selfreg domains $v ;;
    6) run_action do_users list ;;
    7) run_action do_selfreg status ;;
    *) SUBMENU_BACK=1 ;;
  esac
}

# ---- Веб-панель: проверка по разделам, лента событий, действия с ящиком -----------
# health_cat КЛЮЧ → раздел проверки (как в health_cats)
health_cat() {
  case "$1" in
    a-*|mx-*|spf-*|dmarc-*|dkim-*|ptr|aaaa|mtasts*) echo dns ;;
    ssl-*) echo ssl ;;
    queue|relay|deltest|out|bl-*|mtu) echo mail ;;
    backup|bcheck) echo backup ;;
    disk|diskfc|ram|logs) echo res ;;
    quota-*) echo boxes ;;
    c|c-*|p|p-*|f|bot|stkey|dfw|reboot|web*) echo svc ;;
    *) echo other ;;
  esac
}

# zone_rec ДОМЕН ФИЛЬТР_AWK → JSON-массив записей {name, type, val} из файла зоны (имя — относительно домена)
zone_rec() {
  zone_records "$DNS_DIR/$1.zone" | awk -F'\t' "$2" \
    | jq -Rsc --arg d "$1" 'split("\n") | map(select(length > 0) | split("\t")
        | {name: (if .[0] == $d then "@" else (.[0] | sub("\\." + ($d | gsub("\\."; "\\.")) + "$"; "")) end), type: .[1], val: .[2]})'
}

# health_fix КЛЮЧ → JSON {fix, rec, job, box}: как исправить, запись DNS, кнопка
health_fix() {
  local k="$1" d fix="" rec="[]" job="" box=""
  case "$k" in
    a-*)
      d="${k#a-}"
      fix="У регистратора домена создайте A-запись $d → $(public_ip). Сертификат выпустится сам через несколько минут после этого."
      rec=$(jq -cn --arg n "$d" --arg v "$(public_ip)" '[{name: $n, type: "A", val: $v}]') ;;
    mx-*)    d="${k#mx-}"; fix="У регистратора $d добавьте MX-запись — без неё письма на $d не приходят."
             rec=$(zone_rec "$d" '$2 == "MX"') ;;
    spf-*)   d="${k#spf-}"; fix="Добавьте TXT-запись SPF для $d: она говорит почтовым серверам, что письма от $d отправляет этот сервер."
             rec=$(zone_rec "$d" '$2 == "TXT" && $3 ~ /^v=spf1/') ;;
    dmarc-*) d="${k#dmarc-}"; fix="Добавьте TXT-запись _dmarc для $d — без неё Gmail и Mail.ru чаще отправляют письма в спам."
             rec=$(zone_rec "$d" '$1 ~ /^_dmarc\./') ;;
    dkim-*)  d="${k#dkim-}"; fix="Добавьте DKIM-запись (подпись писем) для $d. Значение длинное — скопируйте его целиком."
             rec=$(zone_rec "$d" '$1 ~ /\._domainkey\./') ;;
    mtasts*) d="${k##*-}"; fix="Обновите TXT-запись _mta-sts для $d (новый id политики)."
             rec=$(zone_rec "$d" '$1 ~ /^_mta-sts\./') ;;
    ptr)     fix="Обратную запись (PTR) делает интернет-провайдер или хостер, не регистратор: попросите для IP $(public_ip) имя $MAIL_HOSTNAME. Если не делают — отправляйте почту через SMTP-релей (js-mail relay)." ;;
    aaaa)    fix="Удалите у регистратора AAAA-запись $MAIL_HOSTNAME: почта по IPv6 теряет адрес отправителя." ;;
    ssl-*)   fix="Сертификат Let's Encrypt выпускается, когда A-запись указывает на сервер и открыт порт 80. Когда он появится, передайте его в почту кнопкой ниже."; job=synccerts ;;
    queue)   fix="Письма не уходят. Частая причина — провайдер закрыл порт 25: подключите SMTP-релей (js-mail relay). Тест доставки покажет, что именно не так."; job=testsend ;;
    relay)   fix="SMTP-релей не отвечает: проверьте логин и пароль у сервиса релея (js-mail relay)." ;;
    bl-*)    fix="IP сервера в спам-листе ${k#bl-}: на сайте списка есть форма удаления. Пока IP в списке, отправляйте через SMTP-релей." ;;
    mtu)     fix="Большие пакеты теряются: включите на роутере MSS clamping (в MikroTik — правило change-mss в mangle)." ;;
    deltest) fix="Тестовое письмо не дошло или не прошло проверку SPF/DKIM. Запустите тест ещё раз — отчёт придёт в MAX."; job=testsend ;;
    quota-*) fix="Ящик почти заполнен: увеличьте квоту или попросите владельца удалить старые письма."; box="${k#quota-}" ;;
    backup)  fix="Бэкап давно не выполнялся. Запустите его вручную и проверьте настройки S3."; job=backup ;;
    bcheck)  fix="Проверка бэкапов не пройдена или давно не выполнялась: js-mail backup-check." ;;
    disk|diskfc) fix="Мало места на диске: удалите старые снимки и логи, увеличьте диск. Что занимает место: js-mail health --full." ;;
    logs)    fix="Логи контейнеров разрослись: js-mail install ограничит их размер." ;;
    ram)     fix="Мало памяти: добавьте RAM или файл подкачки." ;;
    reboot)  fix="Нужна перезагрузка после обновления системы: js-mail reboot (или включите ночную перезагрузку в «Обновлениях»)." ;;
    c-dns)   fix="Контейнеры остались без DNS (Docker запустился раньше сети). Перезапустите их: js-mail health — он делает это сам." ;;
    c-*|c)   fix="Контейнер не работает. Перезапуск со всеми настройками: js-mail install (пункт 16 меню)." ;;
    dfw)     fix="Защита портов Docker не работает: js-mail update." ;;
    *)       fix="Подробности: js-mail health --full на сервере." ;;
  esac
  jq -cn --arg f "$fix" --argjson r "${rec:-[]}" --arg j "$job" --arg b "$box" '{fix: $f, rec: $r, job: $j, box: $b}'
}

web_health() {
  local hts=0 hn="" stale=false items="" k t i=0
  local -a keys=() probs=()
  [[ -r "$HEALTH_LAST" ]] && IFS=$' \t' read -r hts hn _ _ <"$HEALTH_LAST"
  if [[ -n "$hn" ]] && health_before_boot "$hts"; then stale=true; fi
  [[ -r "$BASE_DIR/health-keys" ]] && mapfile -t keys <"$BASE_DIR/health-keys"
  [[ -r "$BASE_DIR/health-problems" ]] && mapfile -t probs <"$BASE_DIR/health-problems"
  for k in "${keys[@]}"; do
    t="${probs[$i]:-}"; i=$(( i + 1 ))
    [[ -n "$k" && -n "$t" ]] || continue
    items+=$(jq -cn --arg c "$(health_cat "$k")" --arg t "$t" --argjson f "$(health_fix "$k")" '{cat: $c, text: $t} + $f')$'\n'
  done
  jq -n --arg hts "$hts" --arg hn "$hn" --argjson st "$stale" --argjson it "$(printf '%s' "$items" | jq -sc .)" '
    [["dns", "🌍", "DNS"], ["ssl", "🔐", "SSL-сертификаты"], ["mail", "📬", "Доставка писем"], ["svc", "🧩", "Службы"],
     ["backup", "💾", "Бэкапы"], ["res", "💽", "Диск и память"], ["boxes", "📮", "Ящики"], ["other", "🛠", "Прочее"]] as $c
    | {ts: ($hts | tonumber? // 0), n: ($hn | tonumber? // null), stale: $st,
       sections: [$c[] as [$id, $ic, $nm] | {id: $id, icon: $ic, name: $nm, items: [$it[] | select(.cat == $id)]}
                  | select((.items | length > 0) or (.id | IN("dns", "ssl", "mail", "svc", "backup")))]}'
}

# Лента событий за 3 дня: время, значок, заголовок, подробности, переход
web_events() {
  local since now ev="" ts l a b c d e n
  now=$(date +%s); since=$(( now - 3 * 86400 ))
  ev_add() { (( ${1:-0} >= since )) && ev+=$(jq -cn --argjson t "$1" --arg i "$2" --arg h "$3" --arg s "${4:-}" --arg g "${5:-}" --arg k "${6:-}" \
    '{ts: $t, icon: $i, title: $h, sub: $s, go: $g, kind: $k}')$'\n'; return 0; }
  if [[ -r "$HEALTH_LAST" ]]; then
    IFS=$' \t' read -r ts n _ _ <"$HEALTH_LAST" || true
    if [[ "$n" == "0" ]]; then ev_add "$ts" "🩺" "Проверка: всё в порядке" "" "" ok
    elif [[ -n "$n" ]]; then ev_add "$ts" "🩺" "Проверка: $n $(plural "$n" проблема проблемы проблем)" "$(health_cats)" dash bad; fi
  fi
  if [[ -r "$BASE_DIR/last-backup" ]]; then ts=$(<"$BASE_DIR/last-backup"); ev_add "$ts" "💾" "Бэкап выполнен" "" "" ok; fi
  if [[ -r "$BACKUP_CHECK_STATE" ]]; then read -r ts a <"$BACKUP_CHECK_STATE" || true
    if [[ "$a" == "OK" ]]; then ev_add "$ts" "🔍" "Проверка бэкапов пройдена" "" "" ok; else ev_add "$ts" "🔍" "Проверка бэкапов не пройдена" "js-mail backup-check" "" bad; fi; fi
  if [[ -r "$BASE_DIR/deltest" ]]; then read -r ts a <"$BASE_DIR/deltest" || true
    if [[ "$a" == "OK" ]]; then ev_add "$ts" "✉️" "Тест доставки пройден" "SPF, DKIM, DMARC в порядке" "" ok; else ev_add "$ts" "✉️" "Тест доставки не пройден" "" "" bad; fi; fi
  if [[ -s "$REG_REQ" ]]; then
    while IFS=$'\t' read -r _ a _ _ d e ts; do
      [[ -n "$ts" ]] && ev_add "$ts" "🙋" "Заявка: $e → $d" "$( [[ "$a" == link ]] && echo "привязать свой ящик" || echo "новый ящик") · ждёт решения" people info
    done <"$REG_REQ"
  fi
  if [[ -s "$MU_FILE" ]]; then
    while IFS=$'\t' read -r _ _ a b _ ts; do [[ -n "$ts" ]] && ev_add "$ts" "👤" "${b/#-/Без имени} — ящик в MAX" "$a" "" ok; done <"$MU_FILE"
  fi
  # Блокировки Fail2ban
  while read -r d e a b; do
    ts=$(date -d "$d ${e%%,*}" +%s 2>/dev/null) || continue
    ev_add "$ts" "🛡" "Заблокирован IP $b" "Fail2ban · $a" "" bad
  done < <( { cat /var/log/fail2ban.log.1 /var/log/fail2ban.log 2>/dev/null; } \
    | awk '/ Ban / { j = ""; if (match($0, /\[[a-z0-9_-]+\] Ban/)) j = substr($0, RSTART + 1, RLENGTH - 6); print $1, $2, j, $NF }' | tail -n 15)
  # Входы в ящики за сутки (последний вход с каждого адреса)
  while read -r d e a b c n; do
    [[ -n "$a" ]] || continue
    ts=$(date -d "$(date +%Y)-$d $e" +%s 2>/dev/null) || continue
    (( ts <= now + 300 )) || ts=$(date -d "$(( $(date +%Y) - 1 ))-$d $e" +%s)
    ev_add "$ts" "🔐" "Вход в $a" "IP $b · ${c:-?} · $n" "" info
  done < <(recent_logins 2>/dev/null | head -n 10)
  # Обновления
  l=$(newer_version 2>/dev/null || true)
  [[ -z "$l" ]] || { read -r ts _ <"$LATEST_STATE" 2>/dev/null || ts=$now; ev_add "${ts:-$now}" "⚡" "Вышла JS Mail $l" "у вас $JS_VERSION · js-mail self-update" "" warn; }
  if [[ -s "$UPDATES_VERS" && -r "$UPDATES_STATE" ]]; then
    read -r ts _ <"$UPDATES_STATE" || true
    while IFS= read -r l; do [[ -z "$l" ]] || ev_add "$ts" "📦" "$l" "доступно обновление" "" warn; done < <(cu_lines)
  fi
  # Копирование писем
  local f
  for f in "$COPY_DIR"/*.done; do
    [[ -r "$f" ]] || continue
    IFS=$'\t' read -r ts a b c e <"$f" || continue
    IFS=$'\t' read -r _ d n _ <"${f%.done}.info" 2>/dev/null || continue
    ev_add "$ts" "📦" "Письма скопированы: $b" "$d → $n$( (( a == 0 )) || echo " · ошибок: $e")" "" "$( (( a == 0 )) && echo ok || echo bad)"
  done
  # Перезагрузка
  ts=$(( now - $(cut -d. -f1 /proc/uptime) ))
  ev_add "$ts" "🔄" "Сервер запущен" "после перезагрузки" "" info
  printf '%s' "$ev" | jq -sc 'sort_by(-.ts) | .[:60] | {events: .}'
}

# Действия с ящиком из панели: adm_mb {addr, op, …}
web_mb() {
  local args="$1" a op out rc=0 id x
  a=$(jq -r '.addr // ""' <<<"$args"); a="${a,,}"; op=$(jq -r '.op // ""' <<<"$args")
  valid_email "$a" && id=$(mb_resolve "$a") && [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  case "$op" in
    alias_add|alias_del)
      x=$(jq -r '.alias // ""' <<<"$args"); x="${x,,}"
      [[ -n "$x" ]] || { werr "Укажите псевдоним"; return; }
      out=$(ASSUME_YES=1 mb_alias "$a" "${op#alias_}" "$x" </dev/null 2>&1) || rc=$? ;;
    fwd)
      x=$(jq -r '.to // ""' <<<"$args"); x="${x:0:500}"
      if [[ "${x,,}" == "off" || -z "$x" ]]; then out=$(mb_forward "$a" off </dev/null 2>&1) || rc=$?
      else out=$(mb_forward "$a" "$x" copy </dev/null 2>&1) || rc=$?; fi ;;
    vac)
      if [[ "$(jq -r '.on // false' <<<"$args")" == "true" ]]; then
        x=$(jq -r '.text // ""' <<<"$args"); x="${x:0:2000}"
        [[ -n "${x//[[:space:]]/}" ]] || { werr "Напишите текст автоответа"; return; }
        out=$(mb_vacation "$a" on "$x" </dev/null 2>&1) || rc=$?
      else out=$(mb_vacation "$a" off </dev/null 2>&1) || rc=$?; fi ;;
    vac_get)
      x=$(jm "$(jq -cn --arg i "$id" '[["VacationResponse/get", {accountId: $i}, "0"]]')" 2>/dev/null | jq -c '.methodResponses[0][1].list[0] // {}')
      [[ -n "$x" ]] || x='{}'
      jq -cn --argjson v "$x" '{on: ($v.isEnabled // false), text: ($v.textBody // "")}'; return ;;
    folders) web_folders "$a"; return ;;
    sig)
      x=$(jq -r '.text // ""' <<<"$args"); x="${x:0:2000}"
      out=$(mb_signature "$a" "$x" </dev/null 2>&1) || rc=$? ;;
    quota)
      x=$(jq -r '.gb // "" | tostring' <<<"$args")
      q_gb_ok "$x" || { werr "Квота — целое число ГБ (0 — без ограничения)"; return; }
      out=$(q_apply "$a" "$x") || rc=$? ;;
    log)
      out=$(MAILLOG_LINES=40 do_maillog "$a" 72 </dev/null 2>&1) || true
      jq -cn --arg t "$(strip_ansi <<<"$out" | grep -v -e '^[[:space:]]*$' -e '^━━━' | tail -n 45 | cut -c1-160)" '{text: $t}'; return ;;
    apps)
      x=$(ap_list_json "$id" 2>/dev/null) || x='[]'
      jq -c '{apps: [to_entries[] | {n: (.key + 1), desc: (.value.description // ""), at: (.value.createdAt // "")}]}' <<<"$x"; return ;;
    app_add)
      x=$(jq -r '.desc // ""' <<<"$args"); x="${x:0:60}"; [[ -n "$x" ]] || x="Панель $(date '+%d.%m %H:%M')"
      x=$(mb_app_create "$a" "$x") || { werr "Не удалось: у ящика уже 5 паролей приложений?"; return; }
      jq -cn --arg p "$x" '{ok: true, password: $p}'; return ;;
    app_del)
      x=$(jq -r '.n // "" | tostring' <<<"$args")
      [[ "$x" =~ ^[0-9]+$ ]] || { werr "Нет такого пароля"; return; }
      out=$(mb_apppass "$a" del "$x" </dev/null 2>&1) || rc=$? ;;
    copy)
      x=$(jq -r '.to // ""' <<<"$args"); x="${x,,}"
      valid_email "$x" && [[ -n "$(mb_resolve "$x")" && "$x" != "$a" ]] || { werr "Выберите другой ящик"; return; }
      local mode dest=""
      mode=$(jq -r 'if .move then "move" else "copy" end' <<<"$args")
      [[ "$mode" == move ]] || dest="Из $a"
      out=$(mb_copy_start "$a" "$x" "$mode" "$dest" 0 2>&1) || { werr "$out"; return; }
      jq -cn --arg m "$( [[ "$mode" == move ]] && echo "Перенос" || echo "Копирование") началось — итог придёт в MAX" '{ok: true, message: $m}'; return ;;
    *) werr "Неизвестное действие"; return ;;
  esac
  if (( rc == 0 )); then
    out=$(strip_ansi <<<"$out")
    x=$(grep -m 1 '✔' <<<"$out" || grep -v '^[[:space:]]*$' <<<"$out" | tail -n 1)
    jq -cn --arg m "$(sed 's/^[[:space:]]*[✔›]*[[:space:]]*//' <<<"$x")" '{ok: true, message: $m}'
  else werr "$(bot_out 3 <<<"$out" | tr '\n' ' ')"; fi
}

# ---- Еженедельный тест доставки ---------------------------------------------
delivery_autotest() {
  local out rc=0 prev=""
  printf '\n===== %s тест доставки =====\n' "$(date -Is)"
  [[ -r "$BASE_DIR/deltest" ]] && read -r _ prev <"$BASE_DIR/deltest"
  out=$(do_test_send 2>&1) || rc=$?
  strip_ansi <<<"$out"
  if (( rc == 0 )); then
    echo "$(date +%s) OK" >"$BASE_DIR/deltest"
    [[ "$prev" != "FAIL" ]] || notify_info "$(mx_msg "✅" "Тест доставки снова проходит" "📬 SPF, DKIM и DMARC в порядке, письма доходят")"
  else
    echo "$(date +%s) FAIL" >"$BASE_DIR/deltest"
    notify "$(mx_msg "📭" "Тест доставки не пройден" "Еженедельная проверка: письмо в port25.com и обратно." "" \
      "$(pre "$(strip_ansi <<<"$out" | grep -v '^[[:space:]]*$' | tail -n 10 | cut -c1-160)")")" \
      "$(kb "$(kb_row "✉️ Повторить тест|job:testsend" "🌍 DNS-записи|job:dns")")"
  fi
}

# ---- Входы в ящики с нового места -------------------------------------------
LOGIN_STATE="$BASE_DIR/login-since"
KNOWN_LOGINS="$BASE_DIR/known-logins"
ip_private() {
  case "$1" in
    10.*|127.*|192.168.*|169.254.*|172.1[6-9].*|172.2[0-9].*|172.3[01].*|::1|[fF][cCdD]*|[fF][eE]80:*) return 0 ;;
    100.*) local o2="${1#100.}"; o2="${o2%%.*}"; (( o2 >= 64 && o2 <= 127 )) ;;
    *) return 1 ;;
  esac
}
# Сеть адреса: IPv4 /24, IPv6 /64
ip_net() { if [[ "$1" == *:* ]]; then cut -d: -f1-4 <<<"$1"; else cut -d. -f1-3 <<<"$1"; fi; }
# Провайдер по обратной записи: host-1-2.dynamic.mts.ru → mts.ru
ip_org() {
  local ptr
  ptr=$(dnsq +short -x "$1" 2>/dev/null | head -n 1)
  ptr="${ptr%.}"
  [[ -n "$ptr" && "$ptr" == *.* ]] || return 0
  zone_guess "${ptr,,}"
}
listener_name() {
  case "$1" in
    imap*) echo "почтовая программа (IMAP)" ;; submission*|smtp*) echo "отправка писем (SMTP)" ;;
    pop3*) echo "почтовая программа (POP3)" ;; http*|jmap*) echo "веб / JMAP" ;; sieve*) echo "фильтры (Sieve)" ;;
    *) echo "${1:-?}" ;;
  esac
}

# Последний вход в ящик. Строка: имя входа (адрес или часть до @; «адрес#app» — мини-приложение,
# «адрес#web» — сайт) \t время UTC \t протокол \t IP. Хранится только самый поздний вход каждого имени.
SEEN_FILE="$BASE_DIR/last-seen"
seen_merge() { # на stdin строки журнала Stalwart; строки «=ключ\tвремя\tпротокол\tIP» добавляются как есть
  {
    flock -w 5 8 || return 0
    { [[ -r "$SEEN_FILE" ]] && cat "$SEEN_FILE"
      awk '/^=/ { print substr($0, 2); next }
        /\(auth\.success\)/ {
          if (index($0, "API key")) next
          an = ""; ip = ""; l = ""
          if (match($0, /accountName = "[^"]*"/)) an = tolower(substr($0, RSTART + 15, RLENGTH - 16))
          if (an == "" || an == "admin") next
          if (match($0, /remoteIp = [0-9A-Fa-f:.]+/)) ip = substr($0, RSTART + 11, RLENGTH - 11)
          if (match($0, /listenerId = "[^"]*"/)) l = substr($0, RSTART + 14, RLENGTH - 15)
          print an "\t" substr($1, 1, 19) "Z\t" l "\t" ip
        }'
    } | awk -F'\t' 'NF >= 2 && $2 ~ /^[0-9]{4}-/ && $2 > T[$1] { T[$1] = $2; R[$1] = $0 } END { for (k in R) print R[k] }' >"$SEEN_FILE.tmp" \
      && mv -f "$SEEN_FILE.tmp" "$SEEN_FILE"
  } 8>"$SEEN_FILE.lock"
}
seen_mark() { # АДРЕС app|web — вход в мини-приложение или на сайт
  [[ -n "$1" ]] || return 0
  printf '=%s#%s\t%s\t%s\t\n' "${1,,}" "$2" "$(date -u +%FT%TZ)" "$2" | seen_merge
}
seen_all() { # все входы JSON-массивом [{k, ts, via, ip}]
  if [[ -r "$SEEN_FILE" ]]; then
    jq -Rsc 'split("\n") | map(select(length > 0) | split("\t") | {k: .[0], ts: (.[1] | fromdateiso8601? // 0), via: (.[2] // ""), ip: (.[3] // "")})' "$SEEN_FILE" 2>/dev/null || echo '[]'
  else echo '[]'; fi
}
# jq: последний вход для адреса — {mail: {ts, via, ip} | null, app: ts, web: ts}
JQ_SEEN='def seen($s; $a): ($a | ascii_downcase) as $x | ($x | split("@")[0]) as $n
  | {mail: ([$s[] | select(.k == $x or .k == $n)] | max_by(.ts)), app: ([$s[] | select(.k == ($x + "#app"))][0].ts // 0),
     web: ([$s[] | select(.k == ($x + "#web"))][0].ts // 0)};'

login_scan() {
  local since now lines l acct ip lst net org first=0 key email
  local -a alerts=()
  container_running stalwart-mail || return 0
  exec 7>"$LOGIN_STATE.lock"
  flock -n 7 || return 0
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  since=$(cat "$LOGIN_STATE" 2>/dev/null || true)
  echo "$now" >"$LOGIN_STATE"
  [[ -f "$KNOWN_LOGINS" ]] || { first=1; touch "$KNOWN_LOGINS"; chmod 600 "$KNOWN_LOGINS"; }
  [[ -n "$since" ]] || since=$(date -u -d '-7 days' +%Y-%m-%dT%H:%M:%SZ)
  [[ -s "$SEEN_FILE" ]] || docker logs --since 720h stalwart-mail 2>&1 | grep -F '(auth.success)' | seen_merge || true
  lines=$(docker logs --since "$since" stalwart-mail 2>&1 | grep -F '(auth.success)' || true)
  [[ -n "$lines" ]] || return 0
  seen_merge <<<"$lines" || true
  while IFS= read -r l; do
    acct=$(log_field accountName "$l")
    ip=$(sed -n 's/.*[ ,]remoteIp = \([0-9A-Fa-f:.]*\).*/\1/p' <<<"$l" | head -n 1)
    lst=$(log_field listenerId "$l")
    [[ -n "$acct" && -n "$ip" ]] || continue
    ip_private "$ip" && continue
    net=$(ip_net "$ip")
    grep -qxF -- "$acct net:$net" "$KNOWN_LOGINS" && continue
    org=$(ip_org "$ip")
    echo "$acct net:$net" >>"$KNOWN_LOGINS"
    if [[ -n "$org" ]]; then
      if grep -qxF -- "$acct org:$org" "$KNOWN_LOGINS"; then continue; fi
      echo "$acct org:$org" >>"$KNOWN_LOGINS"
    fi
    (( first )) && continue
    printf '%s\t%s\t%s\t%s\n' "$(date +%s)" "$acct" "$ip" "$org" >>"$BASE_DIR/new-logins.log"
    key="$acct $ip"
    [[ " ${alerts[*]} " == *"|$key|"* ]] && continue
    alerts+=("|$key|$lst|$org")
  done <<<"$lines"
  if [[ -r "$BASE_DIR/new-logins.log" ]] && (( $(wc -l <"$BASE_DIR/new-logins.log") > 500 )); then
    tail -n 200 "$BASE_DIR/new-logins.log" >"$BASE_DIR/new-logins.log.tmp" && mv -f "$BASE_DIR/new-logins.log.tmp" "$BASE_DIR/new-logins.log"
  fi
  (( ${#alerts[@]} > 0 )) || return 0
  local acc_map a
  acc_map=$(st_cli query account --fields name,emailAddress --json 2>/dev/null | jq -r '"\(.name)\t\(.emailAddress // "")"' 2>/dev/null || true)
  for a in "${alerts[@]:0:5}"; do
    IFS='|' read -r _ key lst org <<<"$a"
    acct="${key% *}"; ip="${key#* }"
    email=$(awk -F'\t' -v n="$acct" '$1 == n { print $2; exit }' <<<"$acc_map")
    max_send "$(mx_msg "🔐" "Вход в ящик с нового места" "📮 <b>$(h "${email:-$acct}")</b>" \
      "🌍 IP <code>$ip</code>${org:+ · $(h "$org")}" "🔌 $(listener_name "$lst")" "" \
      "Если это не вы или ваши программы — заблокируйте IP и смените пароль ящика.")" \
      "$(kb "$(kb_row "🚫 Заблокировать IP|ask:block:$ip" "🔐 Новый пароль|ask:mbpass:${email:-$acct}")" "$(kb_row "✅ Это я|ok")")" >/dev/null || true
  done
}

# Последние входы (для бота): «время ящик IP протокол» за сутки
recent_logins() {
  docker logs --since 24h stalwart-mail 2>&1 | grep -F '(auth.success)' \
    | awk '{
        t = substr($1, 6, 11); sub("T", " ", t)
        a = ""; ip = ""; l = ""
        if (match($0, /accountName = "[^"]*"/)) a = substr($0, RSTART + 15, RLENGTH - 16)
        if (match($0, /remoteIp = [0-9A-Fa-f:.]+/)) ip = substr($0, RSTART + 11, RLENGTH - 11)
        if (match($0, /listenerId = "[^"]*"/)) l = substr($0, RSTART + 14, RLENGTH - 15)
        k = a " " ip; last[k] = t "  " a "  " ip "  " l; n[k]++
      } END { for (k in last) print last[k] "  ×" n[k] }' | sort -r | head -n 15
}

# ---- Обучение спам-фильтра --------------------------------------------------
spam_learn_status() {
  local r sp hm need
  r=$(jm "$(jq -cn '[["x:SpamTrainingSample/query", {}, "0"], ["x:SpamTrainingSample/get", {"#ids": {resultOf: "0", name: "x:SpamTrainingSample/query", path: "/ids"}, properties: ["isSpam"]}, "1"]]')" 2>/dev/null) || return 1
  sp=$(jq '[.methodResponses[1][1].list[] | select(.isSpam == true)] | length' <<<"$r")
  hm=$(jq '[.methodResponses[1][1].list[] | select(.isSpam == false)] | length' <<<"$r")
  need=$(st_cli get spamclassifier --json 2>/dev/null | jq -r '.minSpamSamples // 30' 2>/dev/null)
  printf '%s %s %s\n' "$sp" "$hm" "${need:-30}"
}

# ============================================================================
# Бот MAX: панель управления кнопками (только администраторам), запросы доступа,
# недоставленные письма, уведомления о новых письмах. Служба js-mail-bot.
# ============================================================================
BOT_UNIT="/etc/systemd/system/js-mail-bot.service"
BOT_OFF="$BASE_DIR/bot-off"
BOT_MARKER="$BASE_DIR/bot-marker"
BOT_PEOPLE="$BASE_DIR/max-people"
BOT_LOG="/var/log/js-mail-bot.log"

bot_active() { systemctl is-active --quiet js-mail-bot 2>/dev/null; }

bot_install() {
  max_configured || return 1
  cat >"$BOT_UNIT" <<EOF
[Unit]
Description=JS Mail: бот MAX (кнопки, недоставленные и новые письма)
After=network-online.target docker.service
Wants=network-online.target

[Service]
ExecStart=$LINK_PATH bot run
Restart=always
RestartSec=10
StandardOutput=append:$BOT_LOG
StandardError=append:$BOT_LOG

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable js-mail-bot >/dev/null 2>&1 || true
  systemctl restart js-mail-bot
}

# При установке и обновлении: бот работает, если настроен MAX и его не выключали
bot_sync() {
  if max_configured && [[ ! -f "$BOT_OFF" ]]; then bot_install >/dev/null 2>&1 || true; fi
}

bot_api() { max_api "$@" 2>/dev/null; }
strip_ansi() { sed -E $'s/\x1b\\[[0-9;?]*[A-Za-z]//g; s/\r//g'; }
# Вывод команды для сообщения: без цвета, не длиннее N символов
bot_out() {
  strip_ansi | grep -v -e '^[[:space:]]*$' -e '^━━━' -e 'js-mail ' | sed 's/^   //' | tail -n "${1:-30}" | cut -c1-200
}

# Имя человека для списков: «Имя Фамилия (@ник)»
bot_name_of() { jq -r '[.first_name, .last_name] | map(select(. != null and . != "")) | join(" ")' <<<"$1" 2>/dev/null; }
bot_people_set() { # ID ВИД ИМЯ
  { [[ -r "$BOT_PEOPLE" ]] && awk -F'\t' -v i="$1" '$1 != i' "$BOT_PEOPLE"; printf '%s\t%s\t%s\n' "$1" "$2" "$3"; } >"$BOT_PEOPLE.tmp"
  mv "$BOT_PEOPLE.tmp" "$BOT_PEOPLE"
}
bot_people_name() { [[ -r "$BOT_PEOPLE" ]] || return 0; awk -F'\t' -v i="$1" '$1 == i { print $3; exit }' "$BOT_PEOPLE"; }

words_add() { local l="$1" w="$2"; [[ " $l " == *" $w "* ]] && { printf '%s' "$l"; return; }; printf '%s' "${l:+$l }$w"; }
words_del() { local w out=""; for w in $1; do [[ "$w" == "$2" ]] || out="${out:+$out }$w"; done; printf '%s' "$out"; }

# Администратор ли нажал/написал. Пока администратора нет, им становится тот,
# кто пишет из основного чата-диалога (это и есть владелец, подключивший бота).
bot_is_admin() {
  local uid="$1" chat="$2" ctype="$3"
  [[ "$uid" =~ ^[0-9]+$ ]] || return 1
  [[ " $MAX_ADMINS " == *" $uid "* ]] && return 0
  if [[ -z "$MAX_ADMINS" && "$chat" == "$MAX_CHAT_ID" && "$ctype" == "dialog" ]]; then
    MAX_ADMINS="$uid"; save_notify
    return 0
  fi
  return 1
}

# bot_send ЧАТ ТЕКСТ [КНОПКИ] — ответ бота в конкретный чат
bot_send() { max_send_to "$@" >/dev/null 2>&1 || true; }

# bot_answer CALLBACK_ID [СООБЩЕНИЕ_JSON] [УВЕДОМЛЕНИЕ] — ответ на нажатие:
# заменить сообщение с кнопками и/или показать короткое уведомление
bot_answer() {
  local body m="${2:-}"
  if bot_loader_stop && [[ -z "$m" ]]; then
    # «⏳ Загружаю…» уже показано, а ответ без экрана — не оставлять сообщение пустым
    if [[ "${BOT_LKIND:-e}" == "u" ]]; then m=$(scr "$(mx_msg "✔" "Готово")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")")
    else m=$(scr "$(mx_msg "✔" "Готово")" "$(kb "$(kb_row "📋 Меню|menu")")"); fi
  fi
  body=$(jq -cn --argjson m "${m:-null}" --arg n "${3:-}" \
    '(if $m then {message: $m} else {} end) + (if $n != "" then {notification: $n} else {} end)')
  bot_api POST "/answers?callback_id=$(jq -rn --arg c "$1" '$c | @uri')" "$body" >/dev/null || true
}

# Экран собирается дольше 1,5 секунды — сообщение с кнопками сразу меняется на «⏳ Загружаю…»
# (и повторные нажатия не уходят), потом bot_answer ставит готовый экран
bot_loader_start() { # e|u
  BOT_LOADER=""; BOT_LKIND="${1:-e}"
  [[ -n "${BOT_MID:-}" ]] || return 0
  BOT_LDONE=$(mktemp); rm -f "$BOT_LDONE"
  (
    for _ in 1 2 3 4 5; do sleep 0.3; [[ ! -e "$BOT_LDONE" ]] || exit 0; done
    : >"$BOT_LDONE.fired"
    bot_api PUT "/messages?message_id=$(jq -rn --arg m "$BOT_MID" '$m | @uri')" \
      "$(jq -cn --arg t "$(mx_msg "⏳" "Загружаю…")" '{text: $t, format: "html", attachments: []}')" >/dev/null 2>&1 || true
  ) &
  BOT_LOADER=$!
}
# 0 — «Загружаю…» успело показаться
bot_loader_stop() {
  [[ -n "${BOT_LOADER:-}" ]] || return 1
  local fired=1
  : >"$BOT_LDONE"
  wait "$BOT_LOADER" 2>/dev/null || true
  [[ -e "$BOT_LDONE.fired" ]] && fired=0
  rm -f "$BOT_LDONE" "$BOT_LDONE.fired"; BOT_LOADER=""
  return "$fired"
}

# scr ТЕКСТ [КНОПКИ] — экран бота (тело сообщения)
scr() { jq -cn --arg t "${1:0:3900}" --argjson k "${2:-[]}" '{text: $t, format: "html", attachments: $k}'; }
back_row() { kb_row "⬅️ Меню|e/menu" "🔄 Обновить|e/$1"; }
pre() { printf '<code>%s</code>' "$(h "$1")"; }

bot_menu_kb() { # [ЧИСЛО_ЗАЯВОК]
  local wb rq=()
  if (( ${1:-0} > 0 )); then rq=("$(kb_row "🙋 Заявки ($1) — решить|e/users")"); fi
  if wb=$(web_button 0); then rq+=("$(kb_row "$wb")"); fi
  kb "${rq[@]}" "$(kb_row "📊 Состояние|e/status" "🩺 Проверка|health")" \
     "$(kb_row "📮 Почта|e/sec:mail" "🛡️ Защита|e/sec:guard")" \
     "$(kb_row "📡 Сеть и DNS|e/sec:net" "💾 Бэкапы|e/sec:backup")" \
     "$(kb_row "🔄 Обновления|e/updates" "🖥 Сервер|e/sec:server")" \
     "$(kb_row "🔔 Оповещения|e/sec:notify" "👥 Доступ|e/people")" \
     "$(kb_row "👤 Мой ящик|u/home" "🧹 Очистить чат|e/ask:clean")"
}

bot_screen_section() {
  local t="" d=""
  local -a rows=()
  case "$1" in
    mail) t="📮 Почта"; d="Ящики, домены, журнал, спам, тест доставки."
      rows=("$(kb_row "📋 Ящики|e/boxes" "➕ Новый ящик|e/wait:mbadd")"
            "$(kb_row "🌐 Домены|e/domains" "📬 Очередь|e/queue")"
            "$(kb_row "📜 Журнал|e/log" "🗑️ Спам|e/spam")"
            "$(kb_row "✉️ Тест доставки|job:testsend" "✉️ Тест на адрес|e/wait:sendto")"
            "$(kb_row "🇷🇺 Яндекс и Mail.ru|job:testru")"
            "$(kb_row "🙋 Пользователи и заявки|e/users" "🎟 Приглашения|e/inv")"
            "$(kb_row "📥 Перенос почты|e/migrate" "📲 Инструкции|u/help")") ;;
    guard) t="🛡️ Защита и сводка"; d="Блокировки, входы в ящики, спам-фильтр, сводка."
      rows=("$(kb_row "🔓 Блокировки IP|e/unban" "🔐 Входы за сутки|e/logins")"
            "$(kb_row "🧠 Спам-фильтр|e/spamlearn" "📊 DMARC-отчёты|e/dmarc")"
            "$(kb_row "📈 Сводка в MAX|job:report" "📅 Отчёт за месяц|job:monthreport")") ;;
    net) t="📡 Сеть и DNS"; d="Релей, DNS-записи, reg.ru, мониторинг, автонастройка программ, порты."
      rows=("$(kb_row "📤 Релей|e/relay" "🌍 DNS-записи|job:dns")"
            "$(kb_row "🔄 DNS reg.ru|e/ddns" "🛰️ Мониторинг|e/monitor")"
            "$(kb_row "🪄 Автонастройка|job:clients" "🧰 Порты|job:ports")") ;;
    backup) t="💾 Бэкапы"; d="Восстановление из бэкапа — только в консоли сервера (js-mail restore)."
      rows=("$(kb_row "💾 Бэкап сейчас|e/ask:backup" "🔍 Проверить бэкапы|job:bcheck")"
            "$(kb_row "📋 Снимки|job:snapshots")") ;;
    server) t="🖥 Сервер"; d="Удаление JS Mail — только в консоли сервера."
      rows=("$(kb_row "🔁 Перезагрузка|e/ask:reboot" "🚀 Применить настройки|e/ask:install")"
            "$(kb_row "🔐 SSL-сертификаты|e/ssl" "☁️ Nextcloud|e/nc")") ;;
    notify) t="🔔 Оповещения"
      d="🌙 Тихие часы: ${MAX_QUIET:-выключены} · 📩 письма в MAX: ${MAX_WATCH:-нет}"
      if [[ "${MAX_HOOK:-0}" == "1" ]]; then d+=$'\n'"⚡ События: webhook$([[ -f "$HOOK_DOWN" ]] && echo " (не работает — сейчас опрос)")"
      else d+=$'\n'"📡 События: опрос (long polling)"; fi
      rows=("$(kb_row "📩 Письма в MAX|e/watch" "🌙 Тихие часы|e/quiet")"
            "$(kb_row "🧪 Пример сообщения|job:notifytest" "$([[ "${MAX_HOOK:-0}" == "1" ]] && echo "📡 Webhook: выключить|job:hookoff" || echo "⚡ Webhook: включить|job:hookon")")") ;;
    *) return 1 ;;
  esac
  rows+=("$(kb_row "⬅️ Меню|e/menu")")
  scr "$(mx_msg "${t%% *}" "${t#* }" "$(h "$d")")" "$(kb "${rows[@]}")"
}

# Экран ящиков: кнопка на каждый ящик
bot_screen_boxes() {
  local acc a used q d line
  local -a L=() rows=()
  acc=$(st_cli query account --fields emailAddress,usedDiskQuota,quotas,description --json 2>/dev/null | \
    jq -r '[(.emailAddress // ""), (.usedDiskQuota // 0), (.quotas.maxDiskQuota // 0), (.description // "")] | map(tostring) | join("\t")' 2>/dev/null | sort)
  while IFS=$'\t' read -r a used q d; do
    [[ -n "$a" ]] || continue
    line="📮 $(h "$a")"
    if (( q > 0 )); then line+=" · $(human_bytes "$used") из $(human_bytes "$q") ($(( used * 100 / q ))%)"; else line+=" · $(human_bytes "$used")"; fi
    L+=("$line")
    (( ${#rows[@]} < 20 )) && rows+=("$(kb_row "📮 $a|e/mb:$a")")
  done <<<"$acc"
  rows+=("$(kb_row "➕ Новый ящик|e/wait:mbadd" "⬅️ Почта|e/sec:mail")")
  scr "$(mx_msg "📋" "Ящики: ${#L[@]}" "${L[@]}" "" "Нажмите на ящик — пароль, автоответ, пересылка, квота, удаление.")" "$(kb "${rows[@]}")"
}

# Экран одного ящика
bot_screen_mb() {
  local a="$1" id info acc used q d fw vac napp w
  id=$(mb_resolve "$a")
  [[ -n "$id" ]] || { scr "$(mx_msg "❓" "Ящика $(h "$a") нет")" "$(kb "$(kb_row "⬅️ Ящики|e/boxes")")"; return 0; }
  acc=$(st_cli get account "$id" --json 2>/dev/null)
  used=$(jq -r '.usedDiskQuota // 0' <<<"$acc"); q=$(jq -r '.quotas.maxDiskQuota // 0' <<<"$acc"); d=$(jq -r '.description // ""' <<<"$acc")
  info=$(jm "$(jq -cn --arg i "$id" --arg n "$FWD_RULE" '[
      ["x:MailRule/get", {accountId: $i}, "0"], ["VacationResponse/get", {accountId: $i}, "1"],
      ["x:AppPassword/query", {accountId: $i}, "2"]]')" 2>/dev/null || true)
  fw=$(jq -r --arg n "$FWD_RULE" '[.methodResponses[0][1].list[]? | select(.name == $n) | .actions.redirect.addresses | keys[]] | join(", ")' <<<"$info" 2>/dev/null)
  vac=$(jq -r '.methodResponses[1][1].list[0].isEnabled // false' <<<"$info" 2>/dev/null)
  napp=$(jq -r '.methodResponses[2][1].ids | length' <<<"$info" 2>/dev/null)
  w="выкл"; [[ " $MAX_WATCH " == *" $a "* ]] && w="вкл"
  local snd; snd=$(jq -r 'if (.permissions["@type"] == "Merge" and (.permissions.disabledPermissions.emailSend // false)) then "off" else "on" end' <<<"$acc" 2>/dev/null)
  local -a L=()
  [[ -n "$d" ]] && L+=("👤 $(h "$d")")
  if (( q > 0 )); then L+=("💽 $(human_bytes "$used") из $(human_bytes "$q") ($(( used * 100 / q ))%)"); else L+=("💽 $(human_bytes "$used") · без квоты"); fi
  L+=("↪️ Пересылка: $(h "${fw:-выключена}")" "🏖️ Автоответ: $( [[ $vac == true ]] && echo включён || echo выключен)"
      "🔑 Паролей приложений: ${napp:-0}" "📩 Новые письма в MAX: $w")
  [[ "$snd" != off ]] || L+=("⛔ <b>Отправка запрещена</b>")
  local ul; if ul=$(mu_line_addr "$a"); then L+=("👤 В MAX: $(h "$(cut -f4 <<<"$ul")")"); fi
  scr "$(mx_msg "📮" "$a" "${L[@]}")" "$(kb \
    "$(kb_row "🔐 Новый пароль|e/ask:mbpass:$a" "🔑 Пароль приложения|e/mbapp:$a")" \
    "$(kb_row "🏖️ Автоответ: $( [[ $vac == true ]] && echo выкл. || echo вкл.)|e/mbvac:$a" "↪️ Пересылка|e/wait:fwd:$a")" \
    "$(kb_row "📏 Размер ящика|e/qpick:$a" "📩 В MAX: $( [[ $w == вкл ]] && echo выкл. || echo вкл.)|e/mbwatch:$a")" \
    "$(kb_row "📜 Журнал|e/mblog:$a" "🗑️ Спам|e/mbspam:$a")" \
    "$(kb_row "📦 Скопировать письма|e/mbcp:$a" "🔀 Сменить адрес|e/mbmv:$a")" \
    "$(kb_row "$( [[ "$snd" == off ]] && echo "✉️ Разрешить отправку|e/sendon:$a" || echo "⛔ Запретить отправку|e/ask:sendoff:$a")" "➖ Удалить ящик|e/ask:mbdel:$a")" \
    "$(kb_row "⬅️ Ящики|e/boxes")")"
}

# Итог проверки сделан до последней загрузки сервера — он устарел (например, «нужна перезагрузка»)
health_before_boot() { (( ${1:-0} < $(date +%s) - $(cut -d. -f1 /proc/uptime) )); }

bot_screen_menu() {
  local hts=0 hn="" hq="" hfirst="" l
  [[ -r "$HEALTH_LAST" ]] && IFS=$' \t' read -r hts hn hq hfirst <"$HEALTH_LAST"
  if [[ -z "$hn" ]]; then l="🩺 Проверка ещё не выполнялась"
  elif health_before_boot "$hts"; then l="🩺 После перезагрузки ещё не проверялось — кнопка «Проверка»"
  elif (( hn == 0 )); then l="🟢 Проблем нет · проверка $(ago "$hts")"
  else
    local hc; hc=$(health_cats)
    l="🔴 Проблем: $hn — $(h "$(nolink "${hc:-$hfirst}")")"
  fi
  local disk mem last=0 newv b rql=""
  disk=$(df --output=pcent / | tail -n 1 | tr -dc '0-9')
  mem=$(awk '/^MemAvailable:/{a=$2} /^MemTotal:/{t=$2} END{printf "%d", (t-a)*100/t}' /proc/meminfo)
  if s3_configured; then
    [[ -r "$BASE_DIR/last-backup" ]] && last=$(<"$BASE_DIR/last-backup")
    if (( last > 0 )); then b="💾 Бэкап: $(when "$last")"; else b="💾 Бэкапов ещё не было"; fi
  else b="💾 Бэкапы не настроены"; fi
  newv=$(newer_version 2>/dev/null || true)
  local nrq; nrq=$(req_count)
  if (( nrq > 0 )); then rql="🙋 <b>Ждут решения: $nrq $(plural "$nrq" заявка заявки заявок)</b>"; fi
  scr "$(mx_msg "🎛" "Панель управления" "$l" ${rql:+"$rql"} "💽 Диск ${disk:-?}% · 🧠 RAM ${mem:-?}%" "$b" \
    "🏷️ Версия $JS_VERSION${newv:+ · ⚡ есть $newv}")" "$(bot_menu_kb "$nrq")"
}

# Панель новым сообщением; прежняя панель в этом чате удаляется, чтобы не копились
bot_send_panel() {
  local chat="$1" body resp mid prev f="$BASE_DIR/bot-panel-$1"
  body=$(bot_screen_menu)
  resp=$(bot_api POST "/messages?chat_id=$chat&disable_link_preview=true" "$(jq -c '. + {notify: true}' <<<"$body")")
  mid=$(jq -r '.message.body.mid // empty' <<<"$resp" 2>/dev/null)
  if [[ -z "$mid" ]]; then bot_send "$chat" "$(jq -r .text <<<"$body")" "$(jq -c .attachments <<<"$body")"; return 0; fi
  [[ -r "$f" ]] && prev=$(<"$f")
  [[ -z "${prev:-}" ]] || bot_api DELETE "/messages?message_id=$(jq -rn --arg m "$prev" '$m | @uri')" >/dev/null
  echo "$mid" >"$f"
}

bot_screen_status() {
  local d mem disk days last=0 newv cu up hts=0 hn="" hq="" c
  for c in npm stalwart-mail nextcloud-aio-mastercontainer; do
    if container_running "$c"; then d+="🟢"; else d+="🔴"; fi
    case "$c" in npm) d+=" NPM  " ;; stalwart-mail) d+=" Stalwart  " ;; *) d+=" Nextcloud  " ;; esac
  done
  if systemctl is-active --quiet fail2ban; then d+="🟢 Fail2ban"; else d+="🔴 Fail2ban"; fi
  mem=$(awk '/^MemAvailable:/{a=$2} /^MemTotal:/{t=$2} END{printf "%.1f / %.1f ГБ", (t-a)/1048576, t/1048576}' /proc/meminfo)
  disk=$(df -k / | awk 'NR==2{printf "%.0f / %.0f ГБ (%s)", $3/1048576, $2/1048576, $5}')
  days=$(mail_cert_days)
  [[ -r "$BASE_DIR/last-backup" ]] && last=$(<"$BASE_DIR/last-backup")
  [[ -r "$HEALTH_LAST" ]] && IFS=$' \t' read -r hts hn hq _ <"$HEALTH_LAST"
  newv=$(newer_version); cu=$(container_updates)
  up=$(awk '{ s = int($1); d = int(s / 86400); hr = int(s % 86400 / 3600); m = int(s % 3600 / 60)
    if (d > 0) printf "%d дн. %d ч", d, hr; else if (hr > 0) printf "%d ч %d мин", hr, m; else printf "%d мин", m }' /proc/uptime)
  local cpu l1 l5 l15 tp sw sp
  cpu=$(cpu_pct); read -r l1 l5 l15 _ </proc/loadavg; tp=$(cpu_temp)
  sw=$(awk '/^SwapTotal:/{t=$2} /^SwapFree:/{f=$2} END{ if (t > 0) printf "%.1f / %.1f ГБ", (t-f)/1048576, t/1048576 }' /proc/meminfo)
  local -a L=("$d" "⚙️ Процессор: <b>${cpu}%</b> · нагрузка $l1 $l5 $l15 · ядер: $(nproc 2>/dev/null || echo ?)${tp:+ · 🌡 ${tp}°C}"
    "🧠 RAM: $mem ($(mem_pct)%)${sw:+ · swap $sw} · 💽 $disk")
  sp=$(sys_spark 2); [[ -z "$sp" ]] || L+=("📈 Процессор за сутки: $sp")
  sp=$(sys_spark 3); [[ -z "$sp" ]] || L+=("📈 Память за сутки: $sp")
  L+=("🐳 Контейнеры: $(docker ps -q 2>/dev/null | grep -c . || true) из $(docker ps -aq 2>/dev/null | grep -c . || true) работают")
  L+=("🩺 Проблем: ${hn:-?}$( [[ -n "$hn" ]] && printf ' (проверка %s)' "$(ago "$hts")")")
  L+=("📬 Очередь: ${hq:-?} · 🔐 SSL: ${days:-?} дн.")
  if s3_configured; then
    if (( last > 0 )); then L+=("💾 Бэкап: $(when "$last")"); else L+=("💾 Бэкапов ещё не было"); fi
  else L+=("💾 Бэкапы не настроены"); fi
  L+=("🏷️ JS Mail $JS_VERSION${newv:+ → есть $newv}")
  [[ -z "$cu" ]] || L+=("📦 Обновления: $(h "$(cu_lines short | paste -sd',' - | sed 's/,/, /g')")")
  local dl; dl=$(disk_days_left)
  [[ -z "$dl" ]] || L+=("📈 Диска хватит примерно на $dl дн.")
  L+=("⏱ Сервер работает: $(h "${up:-?}")")
  scr "$(mx_msg "📊" "Состояние" "${L[@]}")" "$(kb "$(back_row status)")"
}

bot_screen_queue() {
  local q n lines
  q=$(st_cli query queuedmessage --fields id,createdAt,recipients --json 2>/dev/null || true)
  n=$(grep -c . <<<"$q" || true)
  lines=$(jq -r '.recipients | to_entries[] | "• \(.key) — \(.value.status["@type"] // "?")\(if .value.status.errorMessage then ": " + .value.status.errorMessage else "" end)"' <<<"$q" 2>/dev/null | head -n 10 | cut -c1-160)
  if (( ${n:-0} > 0 )); then
    scr "$(mx_msg "📬" "Очередь отправки: ${n:-0}" "$(h "$lines")" "" "Stalwart повторяет отправку сам, но после нескольких неудач — всё реже, до суток. Если причина устранена, отправьте сейчас.")" \
      "$(kb "$(kb_row "🔁 Отправить сейчас|e/qretry")" "$(back_row queue)")"
  else
    scr "$(mx_msg "📬" "Очередь отправки: 0" "Пусто — все письма ушли.")" "$(kb "$(back_row queue)")"
  fi
}

bot_screen_ssl() {
  local l id dn d mark
  local -a L=() rows=()
  if ! l=$(ssl_list 2>/dev/null); then
    scr "$(mx_msg "🔐" "SSL-сертификаты" "Nginx Proxy Manager не ответил — попробуйте через минуту.")" "$(kb "$(back_row ssl)")"; return 0
  fi
  while IFS=$'\t' read -r id dn d; do
    [[ -n "$id" ]] || continue
    if [[ -z "$d" ]]; then mark="▫️"; elif (( d < 0 )); then mark="⛔"; elif (( d < 14 )); then mark="⚠️"; else mark="✅"; fi
    L+=("$mark $(h "$dn") — $( [[ -z "$d" ]] && echo "срок неизвестен" || { (( d < 0 )) && echo "<b>истёк</b>" || echo "ещё $d дн."; })")
    (( ${#rows[@]} < 8 )) && rows+=("$(kb_row "🔄 Продлить ${dn%% *}|sslrenew:$id")")
  done <<<"$l"
  (( ${#L[@]} )) || L=("Сертификатов Let's Encrypt пока нет — они выпускаются при установке.")
  (( ${#rows[@]} < 2 )) || rows+=("$(kb_row "🔄 Продлить все|sslrenew:all")")
  rows+=("$(kb_row "📮 Передать в почту|job:synccerts")" "$(back_row ssl)")
  scr "$(mx_msg "🔐" "SSL-сертификаты" "$(printf '%s\n' "${L[@]}")" "" "<i>Продлеваются сами за 30 дней до конца. Кнопка — если автопродление не прошло. Не чаще 5 раз в неделю на сертификат.</i>")" \
    "$(kb "${rows[@]}")"
}

bot_screen_cmd() { # ЗНАЧОК ЗАГОЛОВОК ДЕЙСТВИЕ КОМАНДА...
  local icon="$1" title="$2" act="$3" out
  shift 3
  out=$("$@" 2>&1 | bot_out 30)
  scr "$(mx_msg "$icon" "$title" "$(pre "${out:-нет данных}")")" "$(kb "$(back_row "$act")")"
}

bot_screen_updates() {
  local newv cu x
  refresh_latest_version >/dev/null 2>&1 || true
  newv=$(newer_version); cu=$(container_updates)
  local -a L=() rows=()
  if [[ -n "$newv" ]]; then L+=("⚡ JS Mail: <b>$newv</b> (у вас $JS_VERSION)"); rows+=("$(kb_row "⚡ Обновить JS Mail|e/ask:selfupdate")")
  else L+=("✅ JS Mail $JS_VERSION — последняя версия"); fi
  if [[ -n "$cu" ]]; then
    L+=("📦 <b>Обновления контейнеров:</b>")
    while IFS= read -r x; do [[ -z "$x" ]] || L+=("   ▫️ $(h "$x")"); done < <(cu_lines)
    rows+=("$(kb_row "🔄 Обновить контейнеры|e/ask:update")")
  else L+=("✅ Контейнеры обновлять не нужно"); fi
  local w
  for w in script containers reboot; do
    if autoupdate_has "$w"; then x="✅"; else x="⬜"; fi
    case "$w" in
      script) rows+=("$(kb_row "$x Авто: JS Mail ночью|e/autoupd:$w")") ;;
      containers) rows+=("$(kb_row "$x Авто: контейнеры по вс.|e/autoupd:$w")") ;;
      reboot) rows+=("$(kb_row "$x Авто: перезагрузка|e/autoupd:$w")") ;;
    esac
  done
  rows+=("$(kb_row "↩️ Откатить контейнеры|e/ask:rollback")" "$(back_row updates)")
  scr "$(mx_msg "🔄" "Обновления" "${L[@]}")" "$(kb "${rows[@]}")"
}

bot_blocked_ips() {
  local jail
  if container_running stalwart-mail && st_has_auth; then
    st_cli query blockedip --fields address --json 2>/dev/null | jq -r '.address // empty' 2>/dev/null
  fi
  for jail in $(fail2ban-client status 2>/dev/null | sed -n 's/.*Jail list:[[:space:]]*//p' | tr ',' ' '); do
    fail2ban-client status "$jail" 2>/dev/null | sed -n 's/.*Banned IP list:[[:space:]]*//p' | tr ' ' '\n'
  done
}

bot_screen_unban() {
  local ips n ip
  local -a rows=() pair=()
  ips=$(bot_blocked_ips | sed 's#/32$##' | awk 'NF && !s[$0]++')
  n=$(grep -c . <<<"$ips" || true)
  while read -r ip; do
    [[ -n "$ip" ]] || continue
    pair+=("🔓 $ip|e/unban:$ip")
    if (( ${#pair[@]} == 2 )); then rows+=("$(kb_row "${pair[@]}")"); pair=(); fi
    (( ${#rows[@]} < 8 )) || break
  done <<<"$ips"
  (( ${#pair[@]} == 0 )) || rows+=("$(kb_row "${pair[@]}")")
  rows+=("$(back_row unban)")
  scr "$(mx_msg "🔓" "Заблокированные IP: ${n:-0}" \
    "$( (( ${n:-0} > 0 )) && echo "Нажмите на IP, чтобы снять блокировку (Stalwart и Fail2ban)." || echo "Никто не заблокирован.")")" "$(kb "${rows[@]}")"
}

bot_mail_accounts() {
  st_cli query account --fields emailAddress --json 2>/dev/null | jq -r '.emailAddress // empty' 2>/dev/null | sort | head -n 20
}

bot_screen_watch() {
  local a
  local -a rows=()
  while read -r a; do
    [[ -n "$a" ]] || continue
    if [[ " $MAX_WATCH " == *" $a "* ]]; then rows+=("$(kb_row "🔔 $a|e/watch:$a")"); else rows+=("$(kb_row "🔕 $a|e/watch:$a")"); fi
  done < <(bot_mail_accounts)
  rows+=("$(back_row watch)")
  scr "$(mx_msg "📩" "Новые письма в MAX" "О каждом новом письме во «Входящих» отмеченных ящиков (🔔) бот пришлёт сообщение: от кого, тема и начало текста." "Нажмите на ящик, чтобы включить или выключить.")" "$(kb "${rows[@]}")"
}

bot_screen_people() {
  local id nm
  local -a L=() rows=()
  for id in $MAX_ADMINS; do
    nm=$(bot_people_name "$id"); L+=("👑 $(h "${nm:-администратор}") · <code>$id</code>")
    [[ $(wc -w <<<"$MAX_ADMINS") -gt 1 ]] && rows+=("$(kb_row "✖ Убрать админа ${nm:-$id}|e/rm:$id")")
  done
  L+=("" "🔔 Получают оповещения:")
  L+=("• основной чат <code>$MAX_CHAT_ID</code>")
  for id in $MAX_CHATS; do
    nm=$(bot_people_name "$id"); L+=("• $(h "${nm:-чат}") · <code>$id</code>")
    rows+=("$(kb_row "✖ Не присылать: ${nm:-$id}|e/rm:$id")")
  done
  L+=("" "Добавить человека: пусть он найдёт бота в MAX и нажмёт «Начать» — вам придёт запрос с кнопками." \
      "Группа: добавьте бота в чат администратором и нажмите в нём «Присылать сюда».")
  rows+=("$(back_row people)")
  scr "$(mx_msg "👥" "Доступ к боту" "${L[@]}")" "$(kb "${rows[@]}")"
}

bot_screen_ask() {
  local what="${1%%:*}" arg="" t
  [[ "$1" == *:* ]] && arg="${1#*:}"
  case "$what" in
    backup)     t="Сделать бэкап сейчас? Займёт несколько минут; почта остановится примерно на минуту." ;;
    update)     t="Обновить контейнеры? Сначала бэкап, при сбое — автооткат. Почта и сайты недоступны пару минут." ;;
    rollback)   t="Вернуть NPM и Stalwart к версиям до последнего обновления?" ;;
    selfupdate) t="Обновить JS Mail до новой версии?" ;;
    reboot)     t="Перезагрузить сервер? Почта и сайты будут недоступны 1–3 минуты." ;;
    install)    t="Применить настройки (js-mail install)? Повторная установка ничего не удаляет, займёт несколько минут." ;;
    mbpass)     t="Задать ящику $(h "$arg") новый пароль? Старый перестанет работать (и в веб-почте Nextcloud)." ;;
    mbdel)      t="Удалить ящик $(h "$arg") вместе со всеми письмами? Это необратимо." ;;
    block)      t="Заблокировать IP $(h "$arg") на 30 дней? С него нельзя будет войти в почту." ;;
    sendoff)    t="Запретить отправку писем с $(h "$arg")? Войти и читать почту можно будет, отправлять — нет." ;;
    ncpass)     t="Задать пользователю Nextcloud $(h "$arg") новый пароль? Пароль почтового ящика не изменится." ;;
    ncoff)      t="Отключить пользователя Nextcloud $(h "$arg")? Войти он не сможет, файлы сохранятся." ;;
    ncapps)     t="Обновить приложения Nextcloud? Займёт пару минут." ;;
    clean)      t="Удалить все сообщения бота в этом чате? Ваши сообщения останутся. Самые старые MAX может не дать удалить." ;;
    unlink)     t="Отвязать $(h "$(bot_people_name "$arg")$(mu_line "$arg" 2>/dev/null | cut -f4)") от ящика $(h "$(mu_addr "$arg" 2>/dev/null)")? Сам ящик и письма не тронутся, человек просто не сможет управлять им из MAX." ;;
    mbcp)       local cf cr cm; IFS=/ read -r cf cr cm <<<"$arg"
                case "$cm" in f) t="Скопировать письма $(h "$cf") → $(h "$cr") в папку «Из $(h "$cf")»?" ;;
                  m) t="Скопировать письма $(h "$cf") → $(h "$cr") в те же папки?" ;;
                  v) t="Перенести письма $(h "$cf") → $(h "$cr")? Из $(h "$cf") они будут удалены." ;; *) return 1 ;; esac ;;
    mbren)      t="Сменить адрес $(h "${arg%%/*}") → $(h "${arg#*/}")? Письма, папки и пароль останутся; старый адрес станет псевдонимом." ;;
    *) return 1 ;;
  esac
  scr "$(mx_msg "❓" "Подтвердите" "$t")" "$(kb "$(kb_row "✅ Да|e/do:$(date +%s):$1" "✖ Отмена|e/menu")")"
}

# Состояние последнего задания для мини-приложения: что, когда, чем кончилось, какой шаг
# Вызывается при выходе процесса задания: КОД_ВЫХОДА
job_finish() {
  [[ -n "${JOB_ACT:-}" && -r "$BASE_DIR/job-state" ]] || return 0
  if [[ -z "${JOB_RC:-}" && "${1:-0}" != "0" ]]; then JOB_RC="$1"; JOB_MSG="Задание оборвалось с ошибкой (код $1) — подробности в журнале сервера"; fi
  jq -c --arg r "${JOB_RC:-}" --arg e "$(date +%s)" --arg m "${JOB_MSG:-}" \
    '.state = (if $r == "" then "done" elif $r == "0" then "ok" else "fail" end) | .end = ($e | tonumber) | .msg = $m' \
    "$BASE_DIR/job-state" >"$BASE_DIR/job-state.tmp" 2>/dev/null && mv -f "$BASE_DIR/job-state.tmp" "$BASE_DIR/job-state"
}
job_busy() { ! { flock -n 9; } 9>>"$BASE_DIR/bot-job.lock"; }
# JSON задания или null
web_jobst() {
  local st n="" tot="" sn="" now
  now=$(date +%s)
  st=$(jq -c 'select(type == "object")' "$BASE_DIR/job-state" 2>/dev/null) || st=""
  [[ -n "$st" ]] || { echo null; return; }
  [[ -r "$BASE_DIR/job-step" ]] && IFS=$'\t' read -r n tot sn <"$BASE_DIR/job-step" || true
  # Задание пропало (перезагрузка, сбой) — не держим панель в ожидании вечно
  if jq -e --arg now "$now" '(.state == "run") or (.state == "queued" and ($now | tonumber) - .t0 > 90)' >/dev/null <<<"$st" && ! job_busy; then
    st=$(jq -c --arg now "$now" 'if .state == "run" or (($now | tonumber) - .t0 > 90) then .state = "fail" | .msg = "Задание прервалось — подробности в MAX и в журнале сервера" else . end' <<<"$st")
  fi
  jq -c --arg n "$n" --arg t "$tot" --arg s "$sn" --arg now "$now" \
    '. + {n: ($n | tonumber? // 0), total: ($t | tonumber? // 0), step: $s, now: ($now | tonumber)}' <<<"$st"
}
# Доступные обновления контейнеров: [{n, cur, new, bd, ncv}]
web_updates() {
  local cu name l cur new bd ncv out=""
  cu=$(container_updates)
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    l=$(awk -F'\t' -v n="$name" '$1 == n' "$UPDATES_VERS" 2>/dev/null | head -n 1)
    cur=""; new=""; bd=""; ncv=""
    [[ -z "$l" ]] || IFS=$'\t' read -r _ cur new bd ncv <<<"$l"
    out+=$(jq -cn --arg n "$name" --arg c "$cur" --arg w "$new" --arg b "$bd" --arg v "$ncv" \
      '{n: $n} + ({cur: $c, new: $w, bd: $b, ncv: $v} | with_entries(select(.value != "-" and .value != "")))')$'\n'
  done < <(tr ',' '\n' <<<"$cu")
  jq -sc . <<<"$out"
}

# Долгие действия — отдельным заданием systemd: бот продолжает отвечать,
# а перезапуск бота (например, после самообновления) не прерывает задание
bot_spawn() {
  if command -v systemd-run >/dev/null 2>&1; then
    systemd-run --quiet --collect --unit "js-mail-job-$(date +%s%N)" ${JS_MAX_API:+--setenv=JS_MAX_API="$JS_MAX_API"} ${JS_HOOK_INSECURE:+--setenv=JS_HOOK_INSECURE="$JS_HOOK_INSECURE"} \
      "$LINK_PATH" bot job "$@" >/dev/null 2>&1 && return 0
  fi
  setsid "$LINK_PATH" bot job "$@" >>"$BOT_LOG" 2>&1 </dev/null &
}

bot_health_text() {
  local hts=0 hn="" hq="" t
  [[ -r "$HEALTH_LAST" ]] && IFS=$' \t' read -r hts hn hq _ <"$HEALTH_LAST"
  if [[ "$hn" == "0" ]]; then
    mx_msg "✅" "Проблем нет" "🩺 Все проверки пройдены"
  else
    t=$(sed 's/^/• /' "$BASE_DIR/health-problems" 2>/dev/null | head -n 15)
    mx_msg "⚠️" "Проблем: ${hn:-?}" "$(h "$t")"
  fi
}

# Отправить в чат вывод команды: ЗНАЧОК ЗАГОЛОВОК КОД_ВОЗВРАТА ВЫВОД [строк]
bot_send_out() {
  local icon="$1" title="$2" rc="$3" out="$4" n="${5:-25}" body
  body=$(strip_ansi <<<"$out" | grep -v -e '^[[:space:]]*$' -e '^━━━' | head -n "$n" | cut -c1-170)
  (( rc == 0 )) || icon="❌"
  bot_progress_end
  bot_done "$BOT_CHAT" "${BOT_PMID:-}" "$(mx_msg "$icon" "$title" "$(pre "${body:-готово}")")" "$(kb "$(kb_row "📋 Меню|menu")")"
}

# Долгие кнопки: сразу сообщение «⏳ … обычно ~1 мин 30 с», раз в 10 секунд — сколько прошло
# и что сейчас проверяется; итог потом заменяет это сообщение (BOT_PMID)
bot_progress_begin() { # ЧАТ ДЕЙСТВИЕ ЗАГОЛОВОК
  local chat="$1" act="$2" title="$3" exp=60 resp
  BOT_PACT="$act"; BOT_PT0=$(date +%s); BOT_PMID=""; BOT_TICK=""
  case "$act" in health) exp=90 ;; testsend|sendto) exp=120 ;; report) exp=60 ;; dns|ports) exp=20 ;; *) exp=30 ;; esac
  [[ -r "$BASE_DIR/bot-dur-$act" ]] && exp=$(<"$BASE_DIR/bot-dur-$act")
  [[ "$exp" =~ ^[0-9]+$ ]] && (( exp >= 5 )) || exp=30
  resp=$(bot_api POST "/messages?chat_id=$chat&disable_link_preview=true" \
    "$(jq -cn --arg t "$(bot_progress_text "$title" 0 "$exp" "")" '{text: $t, format: "html"}')" 2>/dev/null) || resp=""
  BOT_PMID=$(jq -r '.message.body.mid // empty' <<<"$resp" 2>/dev/null)
  [[ -n "$BOT_PMID" ]] || return 0
  BOT_PSTOP=$(mktemp); rm -f "$BOT_PSTOP"
  HEALTH_STEP=$(mktemp); export HEALTH_STEP
  (
    local last now el step
    last=$BOT_PT0
    while [[ ! -e "$BOT_PSTOP" ]]; do
      sleep 2
      now=$(date +%s)
      (( now - last >= 10 )) || continue
      [[ ! -e "$BOT_PSTOP" ]] || break
      last=$now; el=$(( now - BOT_PT0 )); step=$(cat "$HEALTH_STEP" 2>/dev/null)
      bot_api PUT "/messages?message_id=$(jq -rn --arg m "$BOT_PMID" '$m | @uri')" \
        "$(jq -cn --arg t "$(bot_progress_text "$title" "$el" "$exp" "$step")" '{text: $t, format: "html", attachments: []}')" >/dev/null 2>&1 || true
    done
  ) &
  BOT_TICK=$!
}
bot_progress_text() { # ЗАГОЛОВОК ПРОШЛО ОБЫЧНО [ШАГ]
  local -a L=()
  if (( $2 == 0 )); then L+=("⏱ Обычно занимает ~$(dur "$3")")
  elif (( $2 <= $3 )); then L+=("$(tbar "$2" "$3" 12) $(dur "$2") из ~$(dur "$3")")
  else L+=("$(tbar 1 1 12) $(dur "$2") — дольше обычного, ещё немного…"); fi
  [[ -z "${4:-}" ]] || L+=("🔎 Сейчас: $(h "${4#* }")")
  L+=("Результат появится в этом сообщении — можно закрыть чат.")
  mx_msg "⏳" "$1…" "${L[@]}"
}
# Остановить обновление «⏳» (до итога, чтобы не перезаписать его) и запомнить, сколько заняло
bot_progress_end() {
  [[ -n "${BOT_PACT:-}" ]] || return 0
  if [[ -n "${BOT_TICK:-}" ]]; then : >"$BOT_PSTOP"; wait "$BOT_TICK" 2>/dev/null || true; rm -f "$BOT_PSTOP"; fi
  rm -f "${HEALTH_STEP:-}"; unset HEALTH_STEP
  echo $(( $(date +%s) - BOT_PT0 )) >"$BASE_DIR/bot-dur-$BOT_PACT" 2>/dev/null || true
  BOT_PACT=""; BOT_TICK=""
}
# Убрать «⏳», если итог приходит отдельным сообщением (сводка, отчёт)
bot_progress_drop() {
  bot_progress_end
  [[ -z "${BOT_PMID:-}" ]] || bot_api DELETE "/messages?message_id=$(jq -rn --arg m "$BOT_PMID" '$m | @uri')" >/dev/null 2>&1 || true
  BOT_PMID=""
}

# Задание бота: ЧАТ ДЕЙСТВИЕ [АРГУМЕНТ]
# bot_clean ЧАТ — удалить сообщения бота в чате (до 1000 последних); выводит «удалено не_удалось»
bot_clean() {
  local chat="$1" resp me to="" m page n=0 fail=0 cnt
  me=$(bot_api GET /me | jq -r '.user_id // empty' 2>/dev/null)
  for page in 1 2 3 4 5 6 7 8 9 10; do
    resp=$(bot_api GET "/messages?chat_id=$chat&count=100${to:+&to=$to}")
    cnt=$(jq '.messages | length' <<<"$resp" 2>/dev/null || echo 0)
    (( ${cnt:-0} > 0 )) || break
    while IFS= read -r m; do
      [[ -n "$m" ]] || continue
      if bot_api DELETE "/messages?message_id=$(jq -rn --arg m "$m" '$m | @uri')" | jq -e '.success == true' >/dev/null 2>&1; then
        n=$(( n + 1 ))
      else
        fail=$(( fail + 1 ))
      fi
    done < <(jq -r --arg me "${me:-0}" '.messages[] | select(.sender.is_bot == true or ((.sender.user_id // 0) | tostring) == $me) | .body.mid // empty' <<<"$resp")
    (( cnt < 100 )) && break
    to=$(jq -r '[.messages[].timestamp // empty] | min // empty | . - 1' <<<"$resp" 2>/dev/null)
    [[ -n "$to" ]] || break
    : "$page"
  done
  printf '%s %s' "$n" "$fail"
}

# bot_done ЧАТ MID ТЕКСТ [КНОПКИ] — итог долгого действия: заменяет «⏳ Выполняю…»,
# если его не удалось изменить (или MID нет) — новым сообщением
bot_done() {
  local body
  if [[ -n "$2" ]]; then
    body=$(jq -cn --arg t "${3:0:3900}" --argjson k "${4:-null}" '{text: $t, format: "html"} + (if $k then {attachments: $k} else {attachments: []} end)')
    bot_api PUT "/messages?message_id=$(jq -rn --arg m "$2" '$m | @uri')" "$body" | jq -e '.success == true' >/dev/null 2>&1 && return 0
  fi
  bot_send "$1" "$3" "${4:-}"
}

bot_job() {
  local chat="$1" act="$2" arg="${3:-}" mid="${4:-}" title out rc=0 t0
  BOT_CHAT="$chat"
  exec 9>"$BASE_DIR/bot-job.lock"
  if ! flock -n 9; then bot_send "$chat" "$(mx_msg "⏳" "Уже выполняется другая операция" "Дождитесь её окончания.")"; return 0; fi
  t0=$(date +%s)
  JOB_ACT="$act"; JOB_RC=""; JOB_MSG=""
  jq -cn --arg a "$act" --arg t "$t0" '{act: $a, t0: ($t | tonumber), state: "run"}' >"$BASE_DIR/job-state" 2>/dev/null || true
  : >"$BASE_DIR/job-step" 2>/dev/null || true
  export JS_JOB_STEP="$BASE_DIR/job-step"
  export ASSUME_YES=1
  local pt=""
  case "$act" in
    health) pt="Проверяю сервер" ;; testsend) pt="Тест доставки" ;; testru) pt="Проверяю Яндекс и Mail.ru" ;; sendto) pt="Тест доставки на $arg" ;;
    report) pt="Готовлю сводку" ;; monthreport) pt="Готовлю отчёт за месяц" ;; dns) pt="Проверяю DNS-записи" ;;
    clients) pt="Проверяю автонастройку" ;; ports) pt="Проверяю порты" ;; bcheck) pt="Проверяю бэкапы" ;;
    snapshots) pt="Читаю список снимков" ;; synccerts) pt="Передаю сертификаты" ;; sslrenew) pt="Продлеваю SSL-сертификат" ;; domadd) pt="Добавляю домен $arg" ;;
  esac
  [[ -z "$pt" ]] || bot_progress_begin "$chat" "$act" "$pt"
  case "$act" in
    health)
      HEALTH_QUIET=1 do_health >/dev/null 2>&1 || true
      bot_progress_end
      bot_done "$chat" "${BOT_PMID:-}" "$(bot_health_text)" "$(kb "$(kb_row "🩺 Ещё раз|health" "📋 Меню|menu")")"
      return 0 ;;
    testsend|sendto)
      out=$(do_test_send "$arg" 2>&1) || rc=$?
      [[ -n "$arg" ]] || echo "$(date +%s) $( (( rc == 0 )) && echo OK || echo FAIL)" >"$BASE_DIR/deltest"
      bot_send_out "✉️" "Тест доставки${arg:+ на $arg}" "$rc" "$(grep -v -e 'Слежу' -e 'Отправка идёт' <<<"$out")" 30
      return 0 ;;
    report)     out=$(do_report 2>&1) || rc=$?; if (( rc == 0 )); then bot_progress_drop; else bot_send_out "📈" "Сводка" "$rc" "$out"; fi; return 0 ;;
    monthreport) out=$(REPORT_QUIET=1 report_month 2>&1) || rc=$?; if (( rc == 0 )); then bot_progress_drop; else bot_send_out "📅" "Отчёт за месяц" "$rc" "$out"; fi; return 0 ;;
    dns)        out=$(do_dns 2>&1) || rc=$?; bot_send_out "🌍" "DNS-записи" "$rc" "$out" 45; return 0 ;;
    clients)    out=$(clients_status 2>&1) || rc=$?; bot_send_out "🪄" "Автонастройка и MTA-STS" "$rc" "$out" 45; return 0 ;;
    ports)      out=$(do_ports 2>&1) || rc=$?; bot_send_out "🧰" "Порты" "$rc" "$out" 40; return 0 ;;
    testru)     out=$(do_test_ru 2>&1) || rc=$?; bot_send_out "🇷🇺" "Доставка в Яндекс и Mail.ru" "$rc" "$out" 45; return 0 ;;
    bcheck)     out=$(do_backup_check 2>&1) || rc=$?; if (( rc == 0 )); then bot_progress_drop; else bot_send_out "🔍" "Проверка бэкапов" "$rc" "$out"; fi; return 0 ;;
    snapshots)
      out=$(rs snapshots --json --tag js-mail 2>&1 | jq -r 'sort_by(.time) | reverse | .[:12][] | "\(.time[0:16] | sub("T"; " "))  \(.short_id)"' 2>&1) || rc=$?
      s3_configured || { out="Бэкапы не настроены: js-mail backup-setup"; rc=1; }
      bot_send_out "📋" "Снимки бэкапа (новые сверху)" "$rc" "$out"; return 0 ;;
    synccerts)  out=$(cmd_sync_certs 2>&1) || rc=$?; bot_send_out "🔐" "Сертификаты" "$rc" "$out"; return 0 ;;
    sslrenew)   out=$(acquire_lock; do_ssl_renew "$arg" 2>&1) || rc=$?; bot_send_out "🔐" "Продление SSL" "$rc" "$out" 40; return 0 ;;
    notifytest) do_notify_test >/dev/null 2>&1; return 0 ;;
    clean)
      local cl dn fl
      cl=$(bot_clean "$chat"); dn="${cl% *}"; fl="${cl#* }"
      rm -f "$BASE_DIR/bot-panel-$chat"
      local -a cm=()
      (( fl == 0 )) || cm=("Не удалось удалить $fl — MAX не даёт удалять старые сообщения.")
      bot_send "$chat" "$(mx_msg "🧹" "Чат очищен: удалено $dn $(plural "$dn" сообщение сообщения сообщений)" "${cm[@]}")" "$(kb "$(kb_row "📋 Меню|menu")")"
      return 0 ;;
    hookon|hookoff)
      out=$(do_bot_webhook "${act#hook}" 2>&1) || rc=$?
      bot_send_out "⚡" "Webhook" "$rc" "$out"; return 0 ;;
    domadd)     out=$(do_domain add "$arg" 2>&1) || rc=$?; bot_send_out "🌐" "Домен $arg" "$rc" "$out" 40; return 0 ;;
    backup)     title="Бэкап";                  out=$(do_backup 2>&1) || rc=$? ;;
    ncapps)     title="Обновление приложений Nextcloud"; out=$(do_nextcloud apps update 2>&1) || rc=$? ;;
    update)     title="Обновление контейнеров"; out=$(do_update 2>&1) || rc=$? ;;
    rollback)   title="Откат контейнеров";      out=$(do_rollback 2>&1) || rc=$? ;;
    selfupdate) title="Обновление JS Mail";     out=$(do_self_update 2>&1) || rc=$? ;;
    install)    title="Применение настроек";    out=$(do_install 2>&1) || rc=$? ;;
    reboot)     do_reboot --yes >/dev/null 2>&1; return 0 ;;
    *) return 1 ;;
  esac
  JOB_RC=$rc
  (( rc == 0 )) || JOB_MSG=$(strip_ansi <<<"$out" | grep -v '^[[:space:]]*$' | tail -n 3 | cut -c1-200)
  if (( rc == 0 )); then
    local took=$(( $(date +%s) - t0 )) info=""
    if [[ "$act" == "selfupdate" ]]; then
      info=$(sed -n 's/^JS_VERSION="\([0-9][0-9.]*\)".*/\1/p' "$SELF_PATH" 2>/dev/null | head -n 1)
      if [[ "$info" == "$JS_VERSION" ]]; then info="🏷️ Уже последняя версия: $JS_VERSION"; else info="🏷️ Версия: $JS_VERSION → <b>${info:-?}</b>"; fi
    fi
    (( took < 2 )) || info+="${info:+$'\n'}⏱ Заняло $(dur "$took")"
    bot_done "$chat" "$mid" "$(mx_msg "✅" "$title — готово" "${info:-✔ Выполнено}")" "$(kb "$(kb_row "📋 Меню|menu")")"
    if [[ "$act" == "selfupdate" ]]; then systemctl try-restart js-mail-bot 2>/dev/null || true; fi
  else
    bot_done "$chat" "$mid" "$(mx_msg "❌" "$title — ошибка" "$(pre "$(strip_ansi <<<"$out" | grep -v '^[[:space:]]*$' | tail -n 12 | cut -c1-200)")")" "$(kb "$(kb_row "📋 Меню|menu")")"
  fi
}

# Ожидание ответа текстом: ЧАТ ВИД [АРГУМЕНТ]
bot_wait_prompt() {
  case "$1" in
    mbadd)  echo "Пришлите адрес нового ящика, можно с именем владельца: ivan@$MAIL_DOMAIN Иван Петров" ;;
    ureply)
      [[ "$2" =~ ^([0-9]+|w[0-9a-f]{12})$ ]] || return 1
      local wn="" wb=""
      [[ -r "$ASK_DIR/$2.who" ]] && IFS=$'\t' read -r wb wn <"$ASK_DIR/$2.who"
      if [[ "$2" =~ ^[0-9]+$ ]] && mu_line "$2" >/dev/null; then wb=$(mu_line "$2" | cut -f3); wn=$(mu_line "$2" | cut -f4 | sed 's/^-$//'); fi
      [[ -n "$wb" ]] || return 1
      if [[ "$2" == w* ]]; then echo "Напишите ответ для ${wn:-пользователя} ($wb) — он увидит его на сайте и получит письмом в ящик."
      else echo "Напишите ответ для ${wn:-пользователя} ($wb) — бот перешлёт его в MAX, ответ будет виден и в мини-приложении."; fi ;;
    sendto) echo "Пришлите адрес, на который отправить тестовое письмо (ваш Gmail, Яндекс…)." ;;
    quota)  echo "Пришлите размер ящика $2 в ГБ (0 — без ограничения)." ;;
    fwd)    echo "Пришлите адреса через запятую, куда пересылать письма ящика $2 (копия остаётся в ящике). off — выключить пересылку." ;;
    vac)    echo "Пришлите текст автоответа для $2. Пример: Я в отпуске до 10 января, по срочным вопросам — info@…" ;;
    domadd) echo "Пришлите почтовый домен, например example.org." ;;
    regquota) echo "Пришлите размер новых ящиков из бота в ГБ (0 — без ограничения)." ;;
    news)   echo "Пришлите новость: первая строка — заголовок, дальше — текст. Её получат все, у кого ящик привязан к MAX, и увидят в мини-приложении." ;;
    regdom) echo "Пришлите домены через пробел, в которых люди могут получить ящик через бота: $(mail_domains | tr '\n' ' ')" ;;
    mbren)  echo "Пришлите новый адрес для $2 (например, ${2%@*}@другой-домен или новое-имя@${2#*@})." ;;
    *) return 1 ;;
  esac
}

# Ответ текстом на вопрос бота; 0 — сообщение обработано
bot_wait_handle() {
  local chat="$1" text="$2" f="$BASE_DIR/bot-wait-$1" kind arg ts out rc=0 pass addr name
  [[ -r "$f" ]] || return 1
  IFS='|' read -r kind arg ts <"$f"
  rm -f "$f"
  (( $(date +%s) - ${ts:-0} < 900 )) || return 1
  text="${text#"${text%%[![:space:]]*}"}"; text="${text%"${text##*[![:space:]]}"}"
  if [[ "${text,,}" =~ ^/?(отмена|cancel|меню|menu)$ ]]; then return 1; fi
  BOT_CHAT="$chat"
  case "$kind" in
    mbadd)
      addr="${text%%[[:space:]]*}"; name="${text#"$addr"}"; name="${name#"${name%%[![:space:]]*}"}"
      pass=$(gen_password)
      out=$(MB_PASSWORD="$pass" MB_QUOTA_GB="" mb_add "$addr" "$name" 2>&1) || rc=$?
      if (( rc == 0 )); then
        addr=$(mb_addr "$addr")
        bot_send "$chat" "$(mx_msg "✅" "Ящик создан" "📮 Логин: <code>$(h "$addr")</code>" "🔐 Пароль: <code>$(h "$pass")</code>" "" \
          "IMAP $MAIL_HOSTNAME:993 SSL · SMTP $MAIL_HOSTNAME:465 SSL" "Удалите это сообщение, когда передадите пароль.")" \
          "$(kb "$(kb_row "📮 Открыть ящик|e/mb:$addr" "📏 Размер ящика|e/qpick:$addr")" "$(kb_row "📋 Ящики|e/boxes")")"
      else bot_send_out "📮" "Ящик не создан" 1 "$out"; fi ;;
    sendto)
      valid_email "$text" || { bot_send "$chat" "$(mx_msg "❌" "Это не похоже на адрес" "$(h "$text")")"; return 0; }
      bot_spawn "$chat" sendto "$text"
      bot_send "$chat" "$(mx_msg "⏳" "Отправляю тестовое письмо" "📮 $(h "$text") · результат придёт через 1–3 минуты")" ;;
    quota)
      [[ "$text" =~ ^[0-9]+$ ]] || { bot_send "$chat" "$(mx_msg "❌" "Нужно целое число гигабайт")"; return 0; }
      out=$(q_apply "$arg" "$text") || rc=$?
      bot_send_out "📏" "Размер ящика $arg" "$rc" "$out" ;;
    fwd)
      out=$(mb_forward "$arg" "$text" copy 2>&1) || rc=$?
      bot_send_out "↪️" "Пересылка $arg" "$rc" "$out" ;;
    vac)
      out=$(mb_vacation "$arg" on "$text" 2>&1) || rc=$?
      bot_send_out "🏖️" "Автоответ $arg" "$rc" "$out" ;;
    domadd)
      [[ "$text" =~ ^[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] || { bot_send "$chat" "$(mx_msg "❌" "Это не похоже на домен" "$(h "$text")")"; return 0; }
      bot_spawn "$chat" domadd "${text,,}"
      bot_send "$chat" "$(mx_msg "⏳" "Добавляю домен $(h "${text,,}")" "Результат и DNS-записи придут сообщением.")" ;;
    news)
      local nt nb nid
      nt="${text%%$'\n'*}"; nb="${text#"$nt"}"; nb="${nb#$'\n'}"
      [[ -n "${nb//[[:space:]]/}" ]] || { nb="$nt"; nt="Новости"; }
      nid=$(news_add "${nt:0:120}" "${nb:0:3000}")
      news_spawn "$nid"
      bot_send "$chat" "$(mx_msg "📣" "Новость опубликована" "📨 Рассылаю всем пользователям MAX: $(awk -F'\t' '$2 ~ /^(-?[0-9]+|u[0-9]+)$/' "$MU_FILE" 2>/dev/null | wc -l)" "📱 Видна в мини-приложении на «Мой ящик»")" ;;
    regquota)
      out=$(do_selfreg quota "$text" 2>&1) || rc=$?
      bot_send_out "📏" "Квота новых ящиков" "$rc" "$out" ;;
    regdom)
      # shellcheck disable=SC2086
      out=$(do_selfreg domains $text 2>&1) || rc=$?
      bot_send_out "🌐" "Домены для регистрации" "$rc" "$out" ;;
    mbren)
      out=$(ASSUME_YES=1 mb_rename "$arg" "$text" 2>&1) || rc=$?
      bot_send_out "🔀" "Смена адреса" "$rc" "$out" ;;
    ureply)
      local uc="" un="" ub="" l where=()
      [[ "$arg" =~ ^([0-9]+|w[0-9a-f]{12})$ ]] || return 1
      [[ -r "$ASK_DIR/$arg.who" ]] && IFS=$'\t' read -r ub un <"$ASK_DIR/$arg.who"
      if [[ "$arg" =~ ^[0-9]+$ ]] && l=$(mu_line "$arg" 2>/dev/null); then
        uc=$(cut -f2 <<<"$l"); ub=$(cut -f3 <<<"$l"); un=$(cut -f4 <<<"$l" | sed 's/^-$//')
      fi
      [[ -n "$ub" ]] || { bot_send "$chat" "$(mx_msg "❌" "Человек больше не привязан к ящику")"; return 0; }
      text="${text:0:3000}"
      ask_log "$arg" a "$text" || true
      where+=("мини-приложение")
      if [[ "$uc" =~ ^(-?[0-9]+|u[0-9]+)$ ]] && bot_send "$uc" "$(mx_msg "💬" "Ответ администратора" "$(h "$text")" "" "Ответ сохранён и в мини-приложении. Ещё вопрос — «Мой ящик» → «Админу».")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")" >/dev/null 2>&1; then
        where=("MAX" "${where[@]}")
      elif [[ "$arg" == w* ]] && mb_note "$ub" "Ответ администратора" "$text

—
Ответ также виден на сайте почты: «Мой ящик» → «Админу»."; then
        where+=("письмо в ящик")
      fi
      bot_send "$chat" "$(mx_msg "✅" "Ответ отправлен" "👤 $(h "${un:-$ub}") · 📮 $(h "$(nolink "$ub")")" "📬 $(IFS=,; sed 's/,/, /g' <<<"${where[*]}")" \
        "$( [[ "$arg" == w* || " ${where[*]} " == *" MAX "* ]] || echo "⚠️ В MAX не доставлено — возможно, человек остановил бота. Ответ он увидит в мини-приложении.")")" ;;
    *) return 1 ;;
  esac
  return 0
}

# Нажатие кнопки администратором
bot_action() {
  local raw="$1" chat="$2" cb="$3" act edit=0 body="" arg ts out rc=0
  BOT_CHAT="$chat"
  if [[ "$raw" == e/* ]]; then edit=1; raw="${raw#e/}"; fi
  [[ "$raw" =~ ^[a-z]+(:[A-Za-z0-9@._:/+-]*)?$ ]] || { bot_answer "$cb" "" "Неизвестная кнопка"; return 0; }
  act="${raw%%:*}"; arg=""; [[ "$raw" == *:* ]] && arg="${raw#*:}"
  (( edit == 0 )) || bot_loader_start e
  case "$act" in
    menu)    rm -f "$BASE_DIR/bot-wait-$chat"; body=$(bot_screen_menu) ;;
    ok)      bot_answer "$cb" "" "👍"; return 0 ;;
    mla)
      local mo="${arg%%:*}" mr="${arg#*:}"
      [[ "$mo" =~ ^(spam|del)$ && "${mr#*:}" == *@* ]] || { bot_answer "$cb" "" "Неизвестная кнопка"; return 0; }
      bot_answer "$cb" "$(mail_btn_done "$mo" "${mr%%:*}" "${mr#*:}" "$(kb "$(kb_row "📋 Меню|menu")")")" ""
      return 0 ;;
    sec)     body=$(bot_screen_section "$arg") || return 0 ;;
    status)  body=$(bot_screen_status) ;;
    ssl)     body=$(bot_screen_ssl) ;;
    queue)   body=$(bot_screen_queue) ;;
    qretry)
      out=$(st_queue_retry); sleep 8
      bot_answer "$cb" "$(bot_screen_queue)" "🔁 Повторно: ${out:-0}"; return 0 ;;
    log)     body=$(MAILLOG_LINES=25 bot_screen_cmd "📜" "Журнал писем за сутки" log do_maillog "" 24) ;;
    spam)    body=$(bot_screen_cmd "🗑️" "Спам за сутки" spam do_spam) ;;
    boxes)   body=$(bot_screen_boxes) ;;
    domains) body=$(bot_screen_cmd "🌐" "Почтовые домены" domains do_domain list)
             body=$(jq -c --argjson k "$(kb "$(kb_row "➕ Добавить домен|e/wait:domadd")" "$(back_row domains)")" '.attachments = $k' <<<"$body") ;;
    migrate) body=$(bot_screen_cmd "📥" "Перенос почты" migrate migrate_status) ;;
    relay)   body=$(bot_screen_cmd "📤" "SMTP-релей" relay do_relay status) ;;
    ddns)    body=$(bot_screen_cmd "🔄" "DNS в reg.ru" ddns do_ddns status) ;;
    monitor) body=$(bot_screen_cmd "🛰️" "Внешний мониторинг" monitor do_monitor status) ;;
    logins)  body=$(scr "$(mx_msg "🔐" "Входы в ящики за сутки" "$(pre "$(recent_logins || true)")" "Внутренние адреса (веб-почта Nextcloud) — это сам сервер.")" "$(kb "$(back_row logins)")") ;;
    spamlearn)
      local sp hm need
      read -r sp hm need < <(spam_learn_status || echo "? ? 30")
      body=$(scr "$(mx_msg "🧠" "Обучение спам-фильтра" "🗑️ Примеров спама: <b>$sp</b> из $need" "✅ Примеров «не спам»: <b>$hm</b> из $need" "" \
        "Фильтр учится, когда вы переносите письма в «Спам» и обратно — в любой программе или на телефоне." \
        "Когда наберётся по $need примеров, он начнёт обучаться сам (раз в 12 часов).")" "$(kb "$(back_row spamlearn)")") ;;
    updates) body=$(bot_screen_updates) ;;
    autoupd)
      case "$arg" in
        script)     if autoupdate_has script; then autoupdate_write "$(au_keep reboot)"; else autoupdate_write "script$(au_keep containers reboot)"; fi ;;
        containers) if autoupdate_has containers; then autoupdate_write "$(au_keep script reboot)"
                    elif s3_configured; then autoupdate_write "script containers$(au_keep reboot)"
                    else bot_answer "$cb" "$(bot_screen_updates)" "Сначала настройте бэкапы в S3"; return 0; fi ;;
        reboot)     if autoupdate_has reboot; then autoupdate_write "$(au_keep script containers)"; else autoupdate_write "$(au_keep script containers) reboot"; fi ;;
      esac
      body=$(bot_screen_updates) ;;
    unban)
      if [[ -n "$arg" ]]; then
        [[ "$arg" =~ ^[0-9A-Fa-f:.]+(/[0-9]+)?$ ]] || { bot_answer "$cb" "" "Неверный IP"; return 0; }
        ( do_unban "$arg" ) >/dev/null 2>&1 || true
        bot_answer "$cb" "$(bot_screen_unban)" "🔓 $arg разблокирован"
        return 0
      fi
      body=$(bot_screen_unban) ;;
    watch|mbwatch)
      if [[ -n "$arg" ]]; then
        if [[ " $MAX_WATCH " == *" $arg "* ]]; then MAX_WATCH=$(words_del "$MAX_WATCH" "$arg")
        elif grep -qxF -- "$arg" < <(bot_mail_accounts); then MAX_WATCH=$(words_add "$MAX_WATCH" "$arg"); fi
        save_notify
      fi
      if [[ "$act" == "mbwatch" ]]; then body=$(bot_screen_mb "$arg"); else body=$(bot_screen_watch); fi ;;
    quiet)
      if [[ -n "$MAX_QUIET" ]]; then MAX_QUIET=""; else MAX_QUIET="23-8"; fi
      save_notify
      body=$(bot_screen_section notify) ;;
    mb)      body=$(bot_screen_mb "$arg") ;;
    users)   body=$(bot_screen_users) ;;
    regtoggle)
      reg_load; if [[ "$REG_ON" == "1" ]]; then REG_ON=0; else REG_ON=1; fi; reg_save
      body=$(bot_screen_users) ;;
    regmode)
      reg_load; reg_mode_set "$arg" || return 0
      body=$(bot_screen_users) ;;
    regweb)
      reg_load; if [[ "$REG_WEB" == "1" ]]; then REG_WEB=0; else REG_WEB=1; fi; reg_save
      body=$(bot_screen_users) ;;
    qpick)   body=$(bot_screen_qpick "$arg") ;;
    qset|qok)
      local qa="${arg%:*}" qg="${arg##*:}"
      [[ "$qa" == *@* ]] && q_gb_ok "$qg" || { bot_answer "$cb" "" "Неизвестная кнопка"; return 0; }
      out=$(q_apply "$qa" "$qg") || rc=$?
      rm -f "$BASE_DIR/qreq-$(mu_line_addr "$qa" | cut -f1)" 2>/dev/null
      if [[ "$act" == qset ]]; then
        bot_answer "$cb" "$(bot_screen_mb "$qa")" "$( ((rc)) && echo "❌ $out" || echo "📏 $(q_label "$qg")")"
      else
        bot_answer "$cb" "$(scr "$(mx_msg "$( ((rc)) && echo "❌" || echo "✅")" "$( ((rc)) && echo "Размер не изменён" || echo "Размер ящика увеличен")" "$(h "$out")" "$( ((rc)) || echo "Владельцу ящика пришло сообщение.")")" "$(kb "$(kb_row "📮 Открыть ящик|e/mb:$qa" "📋 Меню|menu")")")" ""
      fi
      return 0 ;;
    qno)
      [[ "$arg" == *@* ]] || { bot_answer "$cb" "" "Неизвестная кнопка"; return 0; }
      mu_tell "$arg" "$(mx_msg "💽" "Размер ящика не изменён" "Администратор пока не увеличил размер $(h "$(nolink "$arg")")." "Освободить место: «Мой ящик» → «Место в ящике» — очистите «Корзину» и «Спам», удалите старые письма с вложениями.")"
      bot_answer "$cb" "$(scr "$(mx_msg "✖" "Отказано" "📮 $(h "$(nolink "$arg")") — владельцу пришло сообщение.")" "$(kb "$(kb_row "📋 Меню|menu")")")" ""
      return 0 ;;
    rqpick)
      reg_load
      local -a qr=()
      mapfile -t qr < <(q_rows "e/rqset" "$REG_QUOTA")
      qr+=("$(kb_row "✍️ Своё число|e/wait:regquota" "⬅️ Пользователи|e/users")")
      body=$(scr "$(mx_msg "📏" "Размер новых ящиков" "Сейчас: <b>$(q_label "$REG_QUOTA")</b>" "Такой размер получат ящики, созданные через бота: по заявке, приглашению или открытой регистрации. При одобрении заявки можно выбрать другой.")" "$(kb "${qr[@]}")") ;;
    rqset)
      q_gb_ok "$arg" || { bot_answer "$cb" "" "Неизвестная кнопка"; return 0; }
      reg_load; REG_QUOTA="$arg"; reg_save
      bot_answer "$cb" "$(bot_screen_users)" "📏 Новым ящикам: $(q_label "$arg")"; return 0 ;;
    rqok)
      local rl2 rn2 ra2
      rl2=$(tsv_get "$REG_REQ" 1 "$arg") || { bot_answer "$cb" "$(scr "$(mx_msg "ℹ️" "Заявка уже обработана")" "$(kb "$(kb_row "🙋 Пользователи|e/users")")")" ""; return 0; }
      ra2=$(cut -f5 <<<"$rl2"); rn2=$(cut -f6 <<<"$rl2")
      reg_load
      local -a qr=()
      mapfile -t qr < <(q_rows "e/regokq:$arg" "$REG_QUOTA")
      qr+=("$(kb_row "✖ Отклонить|e/regno:$arg" "🙋 Пользователи|e/users")")
      body=$(scr "$(mx_msg "📏" "Какого размера ящик?" "👤 $(h "$rn2") · 📮 $(h "$(nolink "$ra2")")" "" "Нажмите размер — ящик создастся сразу, пароль бот пришлёт человеку сам.")" "$(kb "${qr[@]}")") ;;
    regok|regno|regokq)
      if [[ "$act" == regokq ]]; then
        q_gb_ok "${arg##*:}" || { bot_answer "$cb" "" "Неизвестная кнопка"; return 0; }
        RC_QUOTA="${arg##*:}" reg_decide "${arg%%:*}" ok >/dev/null || true
      else
        reg_decide "$arg" "${act#reg}" >/dev/null || true
      fi
      case "$RD_ST" in
        gone) bot_answer "$cb" "$(scr "$(mx_msg "ℹ️" "Заявка уже обработана")" "$(kb "$(kb_row "🙋 Пользователи|e/users")")")" "" ;;
        no)   bot_answer "$cb" "$(scr "$(mx_msg "✖" "Заявка отклонена" "👤 $(h "$RD_NAME") · 📮 $(h "$(nolink "$RD_ADDR")")")" "$(kb "$(kb_row "🙋 Пользователи|e/users")")")" "" ;;
        has)  bot_answer "$cb" "$(scr "$(mx_msg "ℹ️" "У человека уже есть ящик" "$(h "$RD_MSG")")" "$(kb "$(kb_row "🙋 Пользователи|e/users")")")" "" ;;
        fail) bot_answer "$cb" "$(scr "$(mx_msg "❌" "Ящик не создан" "$(h "$RD_MSG")")" "$(kb "$(kb_row "🙋 Пользователи|e/users")")")" "" ;;
        new)  bot_answer "$cb" "$(scr "$(mx_msg "✅" "Ящик создан" "📮 $(h "$(nolink "$RD_ADDR")") · 👤 $(h "$RD_NAME")" "💽 Размер: $(q_label "$(q_now "$RD_ADDR" | cut -d' ' -f1)")" "Логин и пароль отправлены человеку в MAX.")" "$(kb "$(kb_row "📮 Открыть ящик|e/mb:$RD_ADDR" "📏 Размер|e/qpick:$RD_ADDR")" "$(kb_row "🙋 Пользователи|e/users")")")" "" ;;
        *)    bot_answer "$cb" "$(scr "$(mx_msg "✅" "Ящик привязан" "📮 $(h "$(nolink "$RD_ADDR")") · 👤 $(h "$RD_NAME")")" "$(kb "$(kb_row "🙋 Пользователи|e/users")")")" "" ;;
      esac
      return 0 ;;
    inv)     body=$(bot_screen_inv) ;;
    invadd)
      is_mail_domain "$arg" || return 0
      local ic; ic=$(inv_new "$arg" 10 7)
      bot_answer "$cb" "$(bot_screen_inv)" "🎟 Приглашение создано"
      bot_send_invite "$chat" "$ic"
      return 0 ;;
    invshow) bot_answer "$cb" "" ""; bot_send_invite "$chat" "$arg"; return 0 ;;
    invdel)  tsv_del "$INV_FILE" 1 "$arg"; body=$(bot_screen_inv) ;;
    mbcp)    body=$(bot_screen_mbcp "$arg") ;;
    mbcpt)   body=$(bot_screen_mbcpt "$arg") ;;
    mbmv)    body=$(bot_screen_mbmv "$arg") ;;
    dmarc)   body=$(bot_screen_dmarc) ;;
    nc)      body=$(bot_screen_nc) ;;
    ncu)     body=$(bot_screen_ncu "$arg") ;;
    ncon)    ( nc_occ user:enable "$arg" ) >/dev/null 2>&1 || true; body=$(bot_screen_ncu "$arg") ;;
    sendon)  ( mb_send "$arg" on ) >/dev/null 2>&1 || true; body=$(bot_screen_mb "$arg") ;;
    mblog)   body=$(MAILLOG_LINES=25 bot_screen_cmd "📜" "Журнал $arg" "mblog:$arg" do_maillog "$arg" 72) ;;
    mbspam)  body=$(bot_screen_cmd "🗑️" "Спам $arg" "mbspam:$arg" do_spam "$arg" 72) ;;
    mbapp)
      local sec
      out=$(jm "$(jq -cn --arg a "$(mb_resolve "$arg")" --arg d "MAX $(date '+%d.%m %H:%M')" '[["x:AppPassword/set", {accountId: $a, create: {p: {description: $d}}}, "0"]]')" 2>&1) || rc=$?
      sec=$(jq -r '.methodResponses[0][1].created.p.secret // empty' <<<"$out" 2>/dev/null)
      if [[ -n "$sec" ]]; then
        bot_send "$chat" "$(mx_msg "🔑" "Пароль приложения" "📮 Логин: <code>$(h "$arg")</code>" "🔐 Пароль: <code>$sec</code>" "" \
          "Вставьте его в почтовую программу вместо основного пароля. Отозвать: js-mail mailbox apppass $(h "$arg") del" \
          "Удалите это сообщение, когда настроите программу.")"
        bot_answer "$cb" "$(bot_screen_mb "$arg")" "🔑 Пароль создан"
      else
        bot_answer "$cb" "" "Не удалось: у ящика уже 5 паролей приложений?"
      fi
      return 0 ;;
    mbvac)
      if [[ "$(jm "$(jq -cn --arg a "$(mb_resolve "$arg")" '[["VacationResponse/get", {accountId: $a}, "0"]]')" 2>/dev/null | jq -r '.methodResponses[0][1].list[0].isEnabled // false')" == "true" ]]; then
        ( mb_vacation "$arg" off ) >/dev/null 2>&1 || true
        bot_answer "$cb" "$(bot_screen_mb "$arg")" "🏖️ Автоответ выключен"
        return 0
      fi
      printf '%s|%s|%s\n' vac "$arg" "$(date +%s)" >"$BASE_DIR/bot-wait-$chat"
      bot_answer "$cb" "$(scr "$(mx_msg "✍️" "Текст автоответа" "$(h "$(bot_wait_prompt vac "$arg")")")" "$(kb "$(kb_row "✖ Отмена|e/mb:$arg")")")" ""
      return 0 ;;
    wait)
      local kind="${arg%%:*}" warg=""
      [[ "$arg" == *:* ]] && warg="${arg#*:}"
      bot_wait_prompt "$kind" "$warg" >/dev/null || return 0
      printf '%s|%s|%s\n' "$kind" "$warg" "$(date +%s)" >"$BASE_DIR/bot-wait-$chat"
      bot_answer "$cb" "$(scr "$(mx_msg "✍️" "Жду ответ" "$(h "$(bot_wait_prompt "$kind" "$warg")")" "" "Отправьте обычным сообщением.")" \
        "$(kb "$(kb_row "✖ Отмена|e/menu")")")" ""
      return 0 ;;
    people)  body=$(bot_screen_people) ;;
    rm)
      if [[ " $MAX_ADMINS " == *" $arg "* ]]; then
        if [[ $(wc -w <<<"$MAX_ADMINS") -gt 1 ]]; then MAX_ADMINS=$(words_del "$MAX_ADMINS" "$arg"); fi
      else
        MAX_CHATS=$(words_del "$MAX_CHATS" "$arg")
      fi
      save_notify
      body=$(bot_screen_people) ;;
    grant)   # grant:chat|admin:ЧАТ:ПОЛЬЗОВАТЕЛЬ
      local kind="${arg%%:*}" rest="${arg#*:}" gchat guid nm
      gchat="${rest%%:*}"; guid="${rest#*:}"
      [[ "$gchat" =~ ^-?[0-9]+$ && "$guid" =~ ^[0-9]+$ ]] || return 0
      nm=$(bot_people_name "$gchat"); [[ -n "$nm" ]] || nm=$(bot_people_name "$guid")
      MAX_CHATS=$(words_add "$MAX_CHATS" "$gchat")
      bot_people_set "$gchat" chat "${nm:-чат $gchat}"
      if [[ "$kind" == "admin" && "$guid" != "0" ]]; then
        MAX_ADMINS=$(words_add "$MAX_ADMINS" "$guid"); bot_people_set "$guid" admin "${nm:-$guid}"
      fi
      save_notify
      rm -f "$BASE_DIR/bot-asked-$gchat"
      if [[ "$kind" == "admin" ]]; then
        bot_send "$gchat" "$(mx_msg "👑" "Вы администратор сервера" "Сюда будут приходить оповещения, а кнопки ниже управляют сервером.")" "$(bot_menu_kb)"
      else
        bot_send "$gchat" "$(mx_msg "🔔" "Оповещения подключены" "Сюда будут приходить сообщения сервера $(h "$MAIL_HOSTNAME").")"
      fi
      bot_answer "$cb" "$(scr "$(mx_msg "✅" "Доступ выдан" "$(h "${nm:-$gchat}"): $( [[ $kind == admin ]] && echo "администратор" || echo "получает оповещения")")")" ""
      return 0 ;;
    deny)
      [[ "$arg" =~ ^-?[0-9]+$ ]] || return 0
      touch "$BASE_DIR/bot-denied-$arg"
      bot_answer "$cb" "$(scr "$(mx_msg "✖" "Запрос отклонён" "Повторных запросов из этого чата не будет.")")" ""
      return 0 ;;
    health)
      bot_spawn "$chat" health
      bot_answer "$cb" "" "⏳ Проверяю — ход будет виден в сообщении ниже"
      return 0 ;;
    sslrenew)
      [[ "$arg" =~ ^([0-9]{1,6}|all)$ ]] || return 0
      bot_spawn "$chat" sslrenew "$arg"
      bot_answer "$cb" "" "⏳ Продлеваю — ход будет виден в сообщении ниже"
      return 0 ;;
    job)
      case "$arg" in testsend|testru|report|monthreport|dns|clients|ports|bcheck|snapshots|synccerts|notifytest|hookon|hookoff) ;; *) return 0 ;; esac
      bot_spawn "$chat" "$arg"
      bot_answer "$cb" "" "⏳ Выполняю — ход будет виден в сообщении ниже"
      return 0 ;;
    ask)
      if (( edit )); then bot_answer "$cb" "$(bot_screen_ask "$arg")" ""
      else bot_answer "$cb" "" ""; body=$(bot_screen_ask "$arg") && bot_send "$chat" "$(jq -r .text <<<"$body")" "$(jq -c .attachments <<<"$body")"; fi
      return 0 ;;
    do)      # do:ВРЕМЯ:ДЕЙСТВИЕ[:АРГУМЕНТ]
      ts="${arg%%:*}"; arg="${arg#*:}"
      local what="${arg%%:*}" warg=""
      [[ "$arg" == *:* ]] && warg="${arg#*:}"
      if [[ ! "$ts" =~ ^[0-9]+$ ]] || (( $(date +%s) - ts > 600 )); then
        bot_answer "$cb" "$(bot_screen_menu)" "Кнопка устарела — нажмите ещё раз"; return 0
      fi
      case "$what" in
        clean)
          bot_spawn "$chat" clean
          bot_answer "$cb" "$(scr "$(mx_msg "🧹" "Очищаю чат…")")" "" ;;
        ncapps)
          bot_spawn "$chat" ncapps "" "${BOT_MID:-}"
          bot_answer "$cb" "$(scr "$(mx_msg "⏳" "Обновляю приложения Nextcloud…" "Когда закончится, это сообщение обновится.")")" "" ;;
        unlink)
          tsv_del "$MU_FILE" 1 "$warg"
          bot_answer "$cb" "$(bot_screen_users)" "Отвязан" ;;
        mbcp)
          local pf pt pm pdest="" pmode=copy job
          IFS=/ read -r pf pt pm <<<"$warg"
          case "$pm" in f) pdest="Из $pf" ;; m) ;; v) pmode=move ;; *) return 0 ;; esac
          if job=$(mb_copy_start "$pf" "$pt" "$pmode" "$pdest" 0 "$chat" "${BOT_MID:-}"); then
            bot_answer "$cb" "$(scr "$(mx_msg "⏳" "$( [[ $pmode == move ]] && echo Переношу || echo Копирую) письма…" "📤 $(h "$(nolink "$pf")") → 📮 $(h "$(nolink "$pt")")" "Когда закончится, это сообщение обновится.")")" ""
          else
            bot_answer "$cb" "$(scr "$(mx_msg "❌" "Не запущено" "$(h "$job")")")" ""
          fi ;;
        mbren)
          out=$(ASSUME_YES=1 mb_rename "${warg%%/*}" "${warg#*/}" 2>&1) || rc=$?
          bot_answer "$cb" "$(scr "$(mx_msg "$( (( rc == 0 )) && echo "🔀" || echo "❌")" "$( (( rc == 0 )) && echo "Адрес изменён" || echo "Адрес не изменён")" "$(pre "$(bot_out 6 <<<"$out")")")" \
            "$(kb "$(kb_row "📮 Открыть ящик|e/mb:$( (( rc == 0 )) && echo "${warg#*/}" || echo "${warg%%/*}")" "📋 Ящики|e/boxes")")")" "" ;;
        sendoff)
          out=$(mb_send "$warg" off 2>&1) || rc=$?
          bot_answer "$cb" "$(scr "$(mx_msg "$( (( rc == 0 )) && echo "⛔" || echo "❌")" "$( (( rc == 0 )) && echo "Отправка с $warg запрещена" || echo "Не удалось запретить отправку")" \
            "$( (( rc == 0 )) && echo "Смените пароль ящика, затем разрешите отправку в его карточке." || pre "$(bot_out 5 <<<"$out")")")" \
            "$(kb "$(kb_row "🔐 Новый пароль|e/ask:mbpass:$warg" "📮 Открыть ящик|e/mb:$warg")")")" "" ;;
        ncpass)
          local np; np=$(gen_password)
          out=$(NC_PASSWORD="$np" do_nextcloud passwd "$warg" 2>&1) || rc=$?
          if (( rc == 0 )); then
            bot_answer "$cb" "$(scr "$(mx_msg "🔐" "Новый пароль Nextcloud" "👤 <code>$(h "$warg")</code>" "🔐 <code>$(h "$np")</code>" "" \
              "Удалите это сообщение, когда передадите пароль.")" "$(kb "$(kb_row "👤 Открыть|e/ncu:$warg")")")" ""
          else
            bot_answer "$cb" "$(scr "$(mx_msg "❌" "Пароль не изменён" "$(pre "$(bot_out 6 <<<"$out")")")")" ""
          fi ;;
        ncoff)
          ( nc_occ user:disable "$warg" ) >/dev/null 2>&1 || true
          bot_answer "$cb" "$(bot_screen_ncu "$warg")" "⛔ Отключён" ;;
        backup|update|rollback|selfupdate|reboot|install)
          bot_spawn "$chat" "$what" "" "${BOT_MID:-}"
          local wn
          case "$what" in backup) wn="бэкап" ;; update) wn="обновление контейнеров" ;; rollback) wn="откат контейнеров" ;;
            selfupdate) wn="обновление JS Mail" ;; reboot) wn="перезагрузку сервера" ;; install) wn="применение настроек" ;; esac
          bot_answer "$cb" "$(scr "$(mx_msg "⏳" "Выполняю $wn…" "Когда закончится, это сообщение обновится.")")" "" ;;
        mbpass)
          local np; np=$(gen_password)
          out=$(MB_PASSWORD="$np" mb_passwd "$warg" 2>&1) || rc=$?
          if (( rc == 0 )); then
            bot_answer "$cb" "$(scr "$(mx_msg "🔐" "Новый пароль ящика" "📮 <code>$(h "$warg")</code>" "🔐 <code>$(h "$np")</code>" "" \
              "Старый пароль больше не работает. Удалите это сообщение, когда передадите пароль.")" "$(kb "$(kb_row "📮 Открыть ящик|e/mb:$warg")")")" ""
          else
            bot_answer "$cb" "$(scr "$(mx_msg "❌" "Пароль не изменён" "$(pre "$(bot_out 8 <<<"$out")")")")" ""
          fi ;;
        mbdel)
          out=$(ASSUME_YES=1 MB_DEL_NC=0 mb_del "$warg" 2>&1) || rc=$?
          MAX_WATCH=$(words_del "$MAX_WATCH" "$warg"); save_notify
          bot_answer "$cb" "$(scr "$(mx_msg "$( (( rc == 0 )) && echo "🗑️" || echo "❌")" "Ящик $(h "$warg") $( (( rc == 0 )) && echo удалён || echo "не удалён")" \
            "$(pre "$(strip_ansi <<<"$out" | grep -v '^[[:space:]]*$' | tail -n 6)")")" "$(kb "$(kb_row "📋 Ящики|e/boxes")")")" "" ;;
        block)
          [[ "$warg" =~ ^[0-9A-Fa-f:.]+$ ]] || return 0
          out=$(st_cli create blockedip --field address="$warg" --field expiresAt="$(date -u -d '+30 days' +%Y-%m-%dT%H:%M:%SZ)" 2>&1) || rc=$?
          bot_answer "$cb" "$(scr "$(mx_msg "$( (( rc == 0 )) && echo "🚫" || echo "❌")" "IP $warg $( (( rc == 0 )) && echo "заблокирован на 30 дней" || echo "не заблокирован")" \
            "$( (( rc == 0 )) && echo "Снять блокировку: кнопка «Блокировки IP» или js-mail unban $warg" || pre "$(bot_out 5 <<<"$out")")")")" "" ;;
        *) return 0 ;;
      esac
      return 0 ;;
    *) bot_answer "$cb" "" "Неизвестная кнопка"; return 0 ;;
  esac
  if (( edit )); then
    bot_answer "$cb" "$body" ""
  else
    bot_answer "$cb" "" ""
    bot_send "$chat" "$(jq -r .text <<<"$body")" "$(jq -c .attachments <<<"$body")"
  fi
}

# Незнакомый человек написал боту или нажал «Начать»: просим доступ у администратора
bot_request_access() {
  local chat="$1" uid="$2" nm="$3"
  [[ -f "$BASE_DIR/bot-denied-$chat" ]] && return 0
  if [[ -f "$BASE_DIR/bot-asked-$chat" ]] && (( $(date +%s) - $(stat -c %Y "$BASE_DIR/bot-asked-$chat") < 86400 )); then return 0; fi
  touch "$BASE_DIR/bot-asked-$chat"
  bot_people_set "$chat" pending "${nm:-без имени}"
  bot_send "$chat" "$(mx_msg "🔒" "Служебный бот" "Это бот сервера $(h "$MAIL_HOSTNAME"). Запрос на доступ отправлен администратору.")"
  max_send_to "$MAX_CHAT_ID" "$(mx_msg "🙋" "Запрос доступа к боту" "👤 $(h "${nm:-без имени}") · <code>$uid</code>" "" "Что разрешить?")" \
    "$(kb "$(kb_row "🔔 Оповещения|grant:chat:$chat:$uid" "👑 Админ|grant:admin:$chat:$uid")" "$(kb_row "✖ Отклонить|deny:$chat")")" >/dev/null 2>&1 || true
}

bot_handle() {
  local up="$1" type uid chat ctype text cb payload nm code
  type=$(jq -r '.update_type // empty' <<<"$up")
  case "$type" in
    message_callback)
      uid=$(jq -r '.callback.user.user_id // empty' <<<"$up")
      cb=$(jq -r '.callback.callback_id // empty' <<<"$up")
      payload=$(jq -r '.callback.payload // empty' <<<"$up")
      chat=$(jq -r '.message.recipient.chat_id // empty' <<<"$up")
      ctype=$(jq -r '.message.recipient.chat_type // empty' <<<"$up")
      [[ -n "$cb" ]] || return 0
      [[ "$ctype" != "dialog" ]] || mu_fix_chat "$uid" "$chat"
      # Подтверждение входа на сайт — любой пользователь, своей кнопкой
      if [[ "$payload" =~ ^wl(ok|no):([0-9a-f]{16})$ ]]; then
        bot_wl_answer "$cb" "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "$uid" "$(bot_name_of "$(jq -c '.callback.user // {}' <<<"$up")")"
        return 0
      fi
      if [[ "$payload" == u/* ]]; then
        BOT_MID=$(jq -r '.message.body.mid // empty' <<<"$up")
        bot_user_action "$payload" "$chat" "$cb" "$uid" "$(bot_name_of "$(jq -c '.callback.user // {}' <<<"$up")")"
        return 0
      fi
      if ! bot_is_admin "$uid" "$chat" "$ctype"; then
        # Кнопку «Присылать сюда» в группе нажимает администратор — остальные отказы
        bot_answer "$cb" "" "⛔ Только для администратора"
        return 0
      fi
      printf '%s кнопка %s от %s\n' "$(date -Is)" "$payload" "$uid"
      BOT_MID=$(jq -r '.message.body.mid // empty' <<<"$up")
      bot_action "$payload" "$chat" "$cb" ;;
    message_created)
      [[ "$(jq -r '.message.sender.is_bot // false' <<<"$up")" == "true" ]] && return 0
      uid=$(jq -r '.message.sender.user_id // empty' <<<"$up")
      chat=$(jq -r '.message.recipient.chat_id // empty' <<<"$up")
      ctype=$(jq -r '.message.recipient.chat_type // empty' <<<"$up")
      text=$(jq -r '.message.body.text // ""' <<<"$up")
      nm=$(bot_name_of "$(jq -c '.message.sender // {}' <<<"$up")")
      BOT_UMID=$(jq -r '.message.body.mid // empty' <<<"$up")
      [[ "$ctype" != "dialog" ]] || mu_fix_chat "$uid" "$chat"
      # Код из «js-mail bot claim» делает автора администратором
      if [[ "$text" =~ ^[[:space:]]*([0-9]{6})[[:space:]]*$ && -r "$BASE_DIR/bot-claim" ]]; then
        read -r code _ <"$BASE_DIR/bot-claim"
        if [[ "${BASH_REMATCH[1]}" == "$code" ]] && (( $(date +%s) - $(stat -c %Y "$BASE_DIR/bot-claim") < 900 )); then
          rm -f "$BASE_DIR/bot-claim"
          MAX_ADMINS=$(words_add "$MAX_ADMINS" "$uid"); MAX_CHATS=$(words_add "$MAX_CHATS" "$chat")
          [[ "$chat" == "$MAX_CHAT_ID" ]] && MAX_CHATS=$(words_del "$MAX_CHATS" "$chat")
          save_notify; bot_people_set "$uid" admin "${nm:-$uid}"
          bot_send "$chat" "$(mx_msg "👑" "Вы администратор сервера" "Кнопки ниже управляют сервером.")" "$(bot_menu_kb)"
          return 0
        fi
      fi
      if bot_is_admin "$uid" "$chat" "$ctype"; then
        [[ -n "$(bot_people_name "$uid")" ]] || bot_people_set "$uid" admin "${nm:-$uid}"
        if bot_user_wait "$chat" "$uid" "$nm" "$text"; then return 0; fi
        if bot_wait_handle "$chat" "$text"; then return 0; fi
        # В группах отвечаем только на «меню», в личном чате — на любое сообщение
        if [[ "$ctype" == "dialog" || "${text,,}" =~ ^/?(меню|menu|start)$ ]]; then
          bot_send_panel "$chat"
        fi
      elif [[ "$ctype" == "dialog" ]]; then
        if bot_user_wait "$chat" "$uid" "$nm" "$text"; then return 0; fi
        # Код приглашения, присланный текстом
        if [[ "$text" =~ ^[[:space:]]*(j[0-9a-f]{10})[[:space:]]*$ ]] && inv_valid "${BASH_REMATCH[1]}" >/dev/null; then
          echo "${BASH_REMATCH[1]}" >"$BASE_DIR/bot-inv-$chat"
        fi
        BU_NAME="$nm" bot_user_panel "$chat" "$uid"
      fi ;;
    bot_started)
      uid=$(jq -r '.user.user_id // empty' <<<"$up"); chat=$(jq -r '.chat_id // empty' <<<"$up")
      nm=$(bot_name_of "$(jq -c '.user // {}' <<<"$up")")
      payload=$(jq -r '.payload // empty' <<<"$up")
      if [[ "$payload" =~ ^wl([0-9a-f]{16})$ && -n "$chat" ]]; then bot_wl_ask "$chat" "${BASH_REMATCH[1]}"; return 0; fi
      if bot_is_admin "$uid" "$chat" dialog; then
        bot_send_panel "$chat"
      elif [[ -n "$chat" ]]; then
        # Пришёл по ссылке-приглашению max.ru/<бот>?start=<код>
        if [[ "$payload" =~ ^j[0-9a-f]{10}$ ]] && inv_valid "$payload" >/dev/null; then echo "$payload" >"$BASE_DIR/bot-inv-$chat"; fi
        BU_NAME="$nm" bot_user_panel "$chat" "$uid"
      fi ;;
    bot_added)
      uid=$(jq -r '.user.user_id // empty' <<<"$up"); chat=$(jq -r '.chat_id // empty' <<<"$up")
      [[ -n "$chat" ]] || return 0
      bot_people_set "$chat" pending "$(jq -r '.chat.title // "группа"' <<<"$up")"
      if [[ " $MAX_ADMINS " == *" $uid "* ]]; then
        bot_send "$chat" "$(mx_msg "👋" "Бот сервера $(h "$MAIL_HOSTNAME")" "Присылать сюда оповещения? Нажать может только администратор.")" \
          "$(kb "$(kb_row "🔔 Присылать сюда|grant:chat:$chat:0")")"
      fi ;;
    bot_removed|bot_stopped)
      chat=$(jq -r '.chat_id // empty' <<<"$up")
      [[ -n "$chat" && " $MAX_CHATS " == *" $chat "* ]] || return 0
      MAX_CHATS=$(words_del "$MAX_CHATS" "$chat"); save_notify ;;
  esac
}

# ---- Недоставленные письма (окончательный отказ сервера получателя) ----------
BOUNCE_STATE="$BASE_DIR/bounce-since"
log_field() { sed -n "s/.*[ ,]$1 = \"\\([^\"]*\\)\".*/\\1/p" <<<"$2" | head -n 1; }

bounce_scan() {
  local since now lines l from to host det key n=0
  local -a L=()
  container_running stalwart-mail || return 0
  max_configured || return 0
  exec 8>"$BOUNCE_STATE.lock"
  flock -n 8 || return 0
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  since=$(cat "$BOUNCE_STATE" 2>/dev/null || true)
  echo "$now" >"$BOUNCE_STATE"
  [[ -n "$since" ]] || return 0
  lines=$(docker logs --since "$since" stalwart-mail 2>&1 | grep -F '(delivery.dsn-perm-fail)' || true)
  [[ -n "$lines" ]] || return 0
  while IFS= read -r l; do
    from=$(log_field from "$l"); to=$(log_field to "$l"); host=$(log_field hostname "$l"); det=$(log_field details "$l")
    [[ -n "$to" && "$from" != "<>" && "$from" != "$TEST_USER@"* ]] || continue
    key="$(log_field queueId "$l" || true)$to"
    [[ -z "$key" ]] || ! grep -qxF -- "$key" "$BASE_DIR/bounce-seen" 2>/dev/null || continue
    echo "$key" >>"$BASE_DIR/bounce-seen"
    n=$(( n + 1 ))
    if (( n <= 5 )); then
      L+=("" "📤 $(h "$from") → 📮 <b>$(h "$to")</b>" "❗ $(h "${det:-отказ}")${host:+ <i>($(h "$host"))</i>}")
    fi
  done <<<"$lines"
  tail -n 300 "$BASE_DIR/bounce-seen" >"$BASE_DIR/bounce-seen.tmp" 2>/dev/null && mv "$BASE_DIR/bounce-seen.tmp" "$BASE_DIR/bounce-seen"
  (( n > 0 )) || return 0
  (( n <= 5 )) || L+=("" "…и ещё $(( n - 5 ))")
  max_info "$(mx_msg "📭" "Письмо не доставлено$( (( n > 1 )) && printf ': %d' "$n")" "Сервер получателя окончательно отказал; отправитель получил уведомление о недоставке." "${L[@]}")" \
    "$(kb "$(kb_row "📜 Журнал писем|log")")" >/dev/null || true
}

# ---- Уведомления о новых письмах (MAX_WATCH) ------------------------------------
WATCH_STATE="$BASE_DIR/mailwatch"

# Получатели: «ключ адрес куда» — ящики из MAX_WATCH (в чаты оповещений, «-») и ящики
# пользователей MAX, включивших уведомления (в их личный чат)
mailwatch_targets() {
  local a u c w
  for a in $MAX_WATCH; do printf '%s %s -\n' "$a" "$a"; done
  [[ -s "$MU_FILE" ]] || return 0
  while IFS=$'\t' read -r u c a _ w _; do
    [[ "$w" == "1" && -n "$a" && "$c" =~ ^(-?[0-9]+|u[0-9]+)$ ]] && printf 'u%s %s %s\n' "$u" "$a" "$c"
  done <"$MU_FILE"
}

# Кнопки под уведомлением: открыть письмо в мини-приложении, в спам, удалить
mailwatch_kb() { # КЛЮЧ АДРЕС ID_ПИСЬМА ОТКРЫТЬ(ссылка или пусто) dsn|mail
  local -a r=()
  [[ -z "$4" ]] || r+=("$(kb_row "📖 Открыть письмо|$4")")
  if [[ "$1" == u* ]]; then
    if [[ "$5" == dsn ]]; then r+=("$(kb_row "🗑 Удалить|u/ml:del:$3")"); else r+=("$(kb_row "🚫 В спам|u/ml:spam:$3" "🗑 Удалить|u/ml:del:$3")"); fi
  else
    if [[ "$5" == dsn ]]; then r+=("$(kb_row "🗑 Удалить|mla:del:$3:$2")"); else r+=("$(kb_row "🚫 В спам|mla:spam:$3:$2" "🗑 Удалить|mla:del:$3:$2")"); fi
  fi
  kb "${r[@]}"
}
mailwatch_tick() {
  local key a dest id box last now r cnt sent from subj prev rt targets t fe wq wpv wfr bu="" op
  targets=$(mailwatch_targets)
  [[ -n "$targets" ]] || return 0
  container_running stalwart-mail && st_has_auth || return 0
  touch "$WATCH_STATE"
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  if [[ "${WEB_MAXAPP:-0}" == "1" ]] && web_on; then bu=$(bot_username); fi
  while read -r key a dest; do
    [[ -n "$key" ]] || continue
    id=""; box=""; last=""
    read -r _ id box last < <(awk -v a="$key" '$1 == a' "$WATCH_STATE") || true
    if [[ -z "$id" || -z "$box" ]]; then
      id=$(mb_resolve "$a"); [[ -n "$id" ]] || continue
      box=$(jm_role_box "$id" inbox 2>/dev/null) || continue
      [[ -n "$box" ]] || continue
      last="$now"
    fi
    r=$(jm "$(jq -cn --arg a "$id" --arg b "$box" --arg t "$last" '[
        ["Email/query", {accountId: $a, filter: {inMailbox: $b, after: $t}, sort: [{property: "receivedAt", isAscending: true}], limit: 10}, "0"],
        ["Email/get", {accountId: $a, "#ids": {resultOf: "0", name: "Email/query", path: "/ids"}, properties: ["id", "from", "subject", "preview", "receivedAt"]}, "1"]]')" 2>/dev/null) || continue
    # Свои настройки пользователя MAX: тихие часы, начало письма, только от
    wq=""; wpv=1; wfr=""
    if [[ "$key" == u* ]]; then IFS=$'\x1f' read -r _ wq wpv wfr < <(tsv_get "$WP_FILE" 1 "${key#u}" 2>/dev/null | tr '\t' '\037'; echo) || true; fi
    cnt=0; sent=0
    while IFS=$'\x1f' read -r rt from subj prev fe mid; do
      [[ -n "$rt" ]] || continue
      cnt=$(( cnt + 1 ))
      last=$(date -u -d "$rt + 1 second" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo "$rt")
      op=""; [[ -z "$bu" || "$key" != u* ]] || op="https://max.ru/$bu?startapp=m_$mid"
      if dsn_is "$fe" "$subj"; then
        sent=$(( sent + 1 ))
        (( sent <= 5 )) || continue
        mailwatch_send "$dest" "$(mailwatch_dsn "$id" "$a" "$mid" "$subj")" "$wq" "$(mailwatch_kb "$key" "$a" "$mid" "$op" dsn)"
        continue
      fi
      wp_from_ok "$fe" "$wfr" || continue
      sent=$(( sent + 1 ))
      (( sent <= 5 )) || continue
      if [[ "$wpv" == "0" ]]; then t=$(mx_msg "📩" "Новое письмо · $a" "👤 $(h "$from")" "📝 <b>$(h "${subj:-без темы}")</b>")
      else t=$(mx_msg "📩" "Новое письмо · $a" "👤 $(h "$from")" "📝 <b>$(h "${subj:-без темы}")</b>" "" "<i>$(h "${prev:0:300}")</i>"); fi
      mailwatch_send "$dest" "$t" "$wq" "$(mailwatch_kb "$key" "$a" "$mid" "$op" mail)"
    done < <(jq -r '.methodResponses[1][1].list[]? | [.receivedAt, ((.from // [])[0] | if . then ((.name // "") + " <" + .email + ">") else "?" end), (.subject // "" | gsub("[\u001f\n]"; " ")), ((.preview // "") | gsub("[\t\n\u001f]+"; " ")), ((.from // [])[0].email // "" | ascii_downcase), .id] | join("\u001f")' <<<"$r")
    (( sent <= 5 )) || mailwatch_send "$dest" "$(mx_msg "📩" "Ещё писем в $a: $(( sent - 5 ))")" "$wq"
    { awk -v a="$key" '$1 != a' "$WATCH_STATE"; printf '%s %s %s %s\n' "$key" "$id" "$box" "$last"; } >"$WATCH_STATE.tmp"
    mv "$WATCH_STATE.tmp" "$WATCH_STATE"
  done <<<"$targets"
}
# Сообщение о недоставке: ACCOUNT_ID АДРЕС ID_ПИСЬМА ТЕМА
mailwatch_dsn() {
  local b txt info why rc ln temp
  b=$(jm "$(jq -cn --arg i "$1" --arg e "$3" '[["Email/get", {accountId: $i, ids: [$e], properties: ["textBody", "bodyValues"], fetchTextBodyValues: true, maxBodyValueBytes: 20000}, "0"]]')" 2>/dev/null) || b='{}'
  txt=$(jq -r '.methodResponses[0][1].list[0] as $m | if $m then [$m.textBody[]? | ($m.bodyValues // {})[.partId].value // ""] | join("\n") else "" end' <<<"$b" 2>/dev/null || true)
  info=$(dsn_info "$2" "$4" "$txt")
  why=$(jq -r '.why' <<<"$info"); rc=$(jq -r '.rcpt | join(", ")' <<<"$info"); ln=$(jq -r '.line' <<<"$info"); temp=$(jq -r '.temp' <<<"$info")
  if [[ "$temp" == true ]]; then
    mx_msg "⏳" "Письмо пока не доставлено · $2" ${rc:+"📭 Кому: $(h "$rc")"} "❓ $(h "$why")"
  else
    mx_msg "⚠️" "Письмо не доставлено · $2" ${rc:+"📭 Кому: $(h "$rc")"} "❓ $(h "$why")" ${ln:+""} ${ln:+"<i>Ответ сервера: $(h "$ln")</i>"}
  fi
}
mailwatch_send() { # КУДА(- или чат) ТЕКСТ [СВОИ_ТИХИЕ_ЧАСЫ] [КНОПКИ]
  if [[ "$1" == "-" ]]; then max_info "$2" "${4:-}" >/dev/null || true
  elif quiet_now || quiet_in "${3:-}"; then MAX_SILENT=1 max_send_to "$1" "$2" "${4:-}" >/dev/null 2>&1 || true
  else max_send_to "$1" "$2" "${4:-}" >/dev/null 2>&1 || true; fi
}
# Нажали «В спам» или «Удалить» под уведомлением: сообщение становится отметкой
mail_btn_done() { # ДЕЙСТВИЕ ID АДРЕС КНОПКИ_ПОСЛЕ → экран
  local out
  if out=$(mb_mail_act "$3" "$2" "$1" 2>&1); then
    scr "$(mx_msg "$( [[ "$1" == spam ]] && echo "🚫" || echo "🗑")" "$out" "📮 $(h "$(nolink "$3")")")" "$4"
  else
    scr "$(mx_msg "❌" "Не получилось" "$(h "$(bot_out 1 <<<"$out" | sed 's/^[[:space:]]*✖[[:space:]]*//')")")" "$4"
  fi
}

# Главный цикл бота (служба js-mail-bot)

# ---- Webhook MAX ---------------------------------------------------------------
# MAX присылает события POST-запросом на https://MAIL_HOSTNAME/js-mail-max/<секрет>.
# NPM передаёт их контейнеру js-mail-hook (node из образа NPM, без лишних загрузок),
# тот проверяет заголовок X-Max-Bot-Api-Secret и кладёт событие файлом в $HOOK_DIR/in,
# откуда его забирает бот. Если webhook перестал работать — бот переходит на опрос.
HOOK_ENV="$BASE_DIR/hook.env"
HOOK_DIR="$BASE_DIR/hook"
HOOK_NAME="js-mail-hook"
HOOK_DOWN="$BASE_DIR/hook-down"
HOOK_TYPES='["message_created","message_callback","bot_started","bot_added","bot_removed","bot_stopped"]'

hook_load() {
  HOOK_PATH=""; HOOK_SECRET=""
  # shellcheck disable=SC1090
  [[ -r "$HOOK_ENV" ]] && source "$HOOK_ENV"
  if [[ -z "$HOOK_PATH" || -z "$HOOK_SECRET" ]]; then
    HOOK_PATH=$(openssl rand -hex 16); HOOK_SECRET=$(gen_password)$(gen_password)
    umask 077; printf 'HOOK_PATH=%s\nHOOK_SECRET=%s\n' "$HOOK_PATH" "$HOOK_SECRET" >"$HOOK_ENV"; umask 022
  fi
}
hook_url() { printf 'https://%s/js-mail-max/%s' "$MAIL_HOSTNAME" "$HOOK_PATH"; }

hook_write_js() {
  mkdir -p "$HOOK_DIR/in" "$HOOK_DIR/req" "$HOOK_DIR/resp" "$HOOK_DIR/files" "$HOOK_DIR/tokens" "$HOOK_DIR/app"; chmod 700 "$HOOK_DIR"
  cat >"$HOOK_DIR/hook.js" <<'EOF'
// JS Mail: события MAX (webhook) и веб-панель / мини-приложение MAX.
// Запросы панели проверяются здесь (подпись MAX или одноразовая ссылка из бота),
// а выполняет их сервер: запрос — файлом в /spool/req, ответ — файлом из /spool/resp.
const http = require('http'), fs = require('fs'), crypto = require('crypto');
const HOOK = '/js-mail-max/' + (process.env.HOOK_PATH || 'off'), SECRET = Buffer.from(process.env.HOOK_SECRET || '');
const TOKEN = process.env.MAX_BOT_TOKEN || '', WEB = process.env.WEB_ON === '1', APP = '/js-mail-app/', SP = '/spool';
let n = 0;
for (const d of ['in', 'req', 'resp', 'files', 'tokens', 'app']) fs.mkdirSync(SP + '/' + d, { recursive: true });
const same = (v, b) => { const a = Buffer.from(String(v || '')); return b.length > 0 && a.length === b.length && crypto.timingSafeEqual(a, b); };
const uniq = () => Date.now() + '-' + String(n++ % 1000000).padStart(6, '0');
const put = (dir, body) => {
  const f = SP + '/' + dir + '/' + uniq();
  fs.writeFileSync(f + '.tmp', body, { mode: 0o600 });
  fs.renameSync(f + '.tmp', f + '.json');
  return f + '.json';
};
const base = { 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', 'Referrer-Policy': 'no-referrer' };
const send = (res, code, type, body, extra) => { res.writeHead(code, Object.assign({ 'Content-Type': type }, base, extra || {})); res.end(body); };
const json = (res, code, o) => send(res, code, 'application/json; charset=utf-8', JSON.stringify(o));
const text = (res, code, s) => send(res, code, 'text/plain; charset=utf-8', s);
function body(req, max, cb) {
  const parts = []; let size = 0, big = false;
  req.on('data', (c) => { size += c.length; if (size > max) { big = true; req.destroy(); } else parts.push(c); });
  req.on('end', () => { if (!big) cb(Buffer.concat(parts)); });
}

// Подпись данных запуска мини-приложения MAX (initData)
function maxUser(initData) {
  if (!TOKEN || typeof initData !== 'string' || initData.length > 8192) return null;
  const p = new URLSearchParams(initData), hash = p.get('hash');
  if (!hash) return null;
  p.delete('hash');
  const dcs = [...p.entries()].sort((a, b) => (a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0)).map(([k, v]) => k + '=' + v).join('\n');
  const key = crypto.createHmac('sha256', 'WebAppData').update(TOKEN).digest();
  const h = crypto.createHmac('sha256', key).update(dcs).digest('hex');
  if (!same(hash.toLowerCase(), Buffer.from(h))) return null;
  let t = Number(p.get('auth_date') || 0);
  if (t > 1e12) t /= 1000;
  if (!t || Date.now() / 1000 - t > 86400) return null;
  try {
    const u = JSON.parse(p.get('user') || '{}');
    return u && u.id ? { id: String(u.id), name: [u.first_name, u.last_name].filter(Boolean).join(' ') } : null;
  } catch (e) { return null; }
}
// Одноразовая ссылка из бота: файл /spool/tokens/<токен> = «uid срок»
function tokenUser(t) {
  if (!/^[a-f0-9]{32}$/.test(String(t || ''))) return null;
  const f = SP + '/tokens/' + t;
  let s;
  try { s = fs.readFileSync(f, 'utf8'); fs.unlinkSync(f); } catch (e) { return null; }
  const [uid, exp] = s.trim().split(/\s+/);
  return uid && Number(exp) > Date.now() / 1000 ? { id: uid, name: '' } : null;
}
// Вход с сайта (пароль ящика или подтверждение в MAX): подписанный токен на 30 дней — переживает перезапуск
const WKEY = crypto.createHash('sha256').update('js-mail-web|' + (process.env.HOOK_SECRET || crypto.randomBytes(32).toString('hex'))).digest();
const wSign = (o) => { const p = Buffer.from(JSON.stringify(o)).toString('base64url'); return 'w.' + p + '.' + crypto.createHmac('sha256', WKEY).update(p).digest('base64url'); };
function wUser(sid) {
  const m = /^w\.([A-Za-z0-9_-]{10,2000})\.([A-Za-z0-9_-]{43})$/.exec(String(sid || ''));
  if (!m || !same(m[2], Buffer.from(crypto.createHmac('sha256', WKEY).update(m[1]).digest('base64url')))) return null;
  let o;
  try { o = JSON.parse(Buffer.from(m[1], 'base64url').toString()); } catch (e) { return null; }
  if (!o || !(o.exp > Date.now() / 1000)) return null;
  if (o.b) return { id: '', name: o.n || '', box: String(o.b), iat: o.iat || 0 };
  return /^[0-9]+$/.test(String(o.u || '')) ? { id: String(o.u), name: o.n || '', iat: o.iat || 0 } : null;
}
const PRE = /^w(info|login|reg|regcheck|lstart|lpoll)$/, pres = new Map();
const sessions = new Map();
const newSession = (u) => { const sid = crypto.randomBytes(24).toString('hex'); sessions.set(sid, { u, exp: Date.now() + 12 * 3600e3 }); return sid; };
const sessUser = (sid) => {
  const s = sessions.get(String(sid || ''));
  if (!s) return null;
  if (s.exp < Date.now()) { sessions.delete(sid); return null; }
  return s.u;
};
const fails = new Map();

function api(req, res) {
  const ip = String(req.headers['x-real-ip'] || req.socket.remoteAddress || '');
  const f0 = fails.get(ip) || { n: 0, t: 0 };
  if (f0.n >= 20 && Date.now() - f0.t < 600e3) return json(res, 429, { error: 'Слишком много попыток, подождите 10 минут' });
  body(req, 65536, (b) => {
    let q;
    try { q = JSON.parse(b); } catch (e) { return json(res, 400, { error: 'bad request' }); }
    let u = null, sid = q.sid;
    const pre = typeof q.pre === 'string' && PRE.test(q.pre) ? q.pre : '';
    if (pre) {
      const p0 = pres.get(ip) || { n: 0, t: Date.now() };
      if (Date.now() - p0.t > 600e3) { p0.n = 0; p0.t = Date.now(); }
      if (++p0.n > 600) return json(res, 429, { error: 'Слишком много запросов, подождите 10 минут' });
      pres.set(ip, p0);
    } else if (q.initData) { u = maxUser(q.initData); if (u) sid = newSession(u); }
    else if (q.token) { u = tokenUser(q.token); if (u) sid = newSession(u); }
    else if (String(sid || '').startsWith('w.')) u = wUser(sid);
    else u = sessUser(sid);
    if (!u && !pre) { fails.set(ip, { n: f0.n + 1, t: Date.now() }); return json(res, 401, { error: 'auth' }); }
    const f = put('req', JSON.stringify(pre ? { pre, ip, args: q.args || {} }
      : { uid: u.id, name: u.name, wbox: u.box || '', iat: u.iat || 0, action: String(q.action || 'me').slice(0, 32), args: q.args || {} }));
    const r = f.replace('/req/', '/resp/'), t0 = Date.now();
    const tick = () => fs.readFile(r, 'utf8', (e, s) => {
      if (!e) {
        fs.unlink(r, () => {});
        let o;
        try { o = JSON.parse(s); } catch (x) { o = { error: 'Сервер вернул неверный ответ' }; }
        if (pre) {
          if (o.wl && typeof o.wl === 'object') {
            const now = Math.floor(Date.now() / 1000);
            o.wsid = wSign({ u: String(o.wl.u || ''), b: String(o.wl.b || ''), n: String(o.wl.n || '').slice(0, 60), iat: now, exp: now + 30 * 86400 });
          }
          delete o.wl;
          return json(res, 200, o);
        }
        if (o.error === 'auth' && String(sid || '').startsWith('w.')) return json(res, 401, { error: 'auth' });
        o.sid = sid;
        return json(res, 200, o);
      }
      if (Date.now() - t0 > 55000) { fs.unlink(f, () => {}); return json(res, 504, { error: 'Сервер не ответил вовремя', sid }); }
      setTimeout(tick, 100);
    });
    tick();
  });
}

// Одноразовый файл (профиль для iPhone): отдаётся один раз и живёт 15 минут
function file(res, t) {
  if (!/^[a-f0-9]{32}$/.test(t)) return text(res, 404, 'Not found');
  const f = SP + '/files/' + t;
  let meta, data, age;
  try {
    meta = fs.readFileSync(f + '.meta', 'utf8').split('\n');
    data = fs.readFileSync(f);
    age = Date.now() - fs.statSync(f).mtimeMs;
    fs.unlinkSync(f); fs.unlinkSync(f + '.meta');
  } catch (e) { return text(res, 410, 'Ссылка уже использована или устарела. Запросите новую в боте.'); }
  if (age > 15 * 60e3) return text(res, 410, 'Ссылка устарела. Запросите новую в боте.');
  const nm = String(meta[1] || 'file'), ty = meta[0] || 'application/octet-stream';
  // Картинки, PDF и текст открываются прямо в браузере, остальное скачивается; имя — и по-русски
  const inl = /^(image\/(png|jpeg|gif|webp)|application\/pdf|text\/plain)/.test(ty) && !/svg/.test(ty);
  send(res, 200, ty, data,
    { 'Content-Disposition': (inl ? 'inline' : 'attachment') + '; filename="' + nm.replace(/[^A-Za-z0-9._-]/g, '_') + '"; filename*=UTF-8\'\'' + encodeURIComponent(nm),
      'X-Content-Type-Options': 'nosniff' });
}

// Уборка: зависшие запросы, старые файлы и ссылки
setInterval(() => {
  const now = Date.now();
  for (const [d, ttl] of [['req', 120e3], ['resp', 120e3], ['files', 20 * 60e3], ['tokens', 20 * 60e3]]) {
    let list = [];
    try { list = fs.readdirSync(SP + '/' + d); } catch (e) { continue; }
    for (const x of list) {
      const p = SP + '/' + d + '/' + x;
      try { if (now - fs.statSync(p).mtimeMs > ttl) fs.unlinkSync(p); } catch (e) { /* уже удалён */ }
    }
  }
  for (const [k, s] of sessions) if (s.exp < now) sessions.delete(k);
  for (const [k, v] of fails) if (now - v.t > 600e3) fails.delete(k);
  for (const [k, v] of pres) if (now - v.t > 600e3) pres.delete(k);
}, 60e3);

const CSP = "default-src 'self'; script-src 'self' 'unsafe-inline' https://st.max.ru; style-src 'self' 'unsafe-inline'; img-src 'self' data:; connect-src 'self'; base-uri 'none'; form-action 'none'";

http.createServer((req, res) => {
  const url = req.url.split('?')[0];
  if (req.method === 'POST' && url === HOOK) {
    if (!same(req.headers['x-max-bot-api-secret'], SECRET)) { req.resume(); return json(res, 404, {}); }
    return body(req, 1048576, (b) => {
      try { JSON.parse(b); } catch (e) { return json(res, 400, {}); }
      put('in', b);
      json(res, 200, { ok: true });
    });
  }
  if (WEB && url.startsWith(APP)) {
    const rest = url.slice(APP.length);
    if (req.method === 'GET' && (rest === '' || rest === 'index.html')) {
      let html;
      try { html = fs.readFileSync(SP + '/app/index.html'); } catch (e) { return text(res, 503, 'Панель ещё не готова'); }
      return send(res, 200, 'text/html; charset=utf-8', html, { 'Content-Security-Policy': CSP });
    }
    if (req.method === 'POST' && rest === 'api') return api(req, res);
    if (req.method === 'GET' && rest.startsWith('f/')) return file(res, rest.slice(2));
    if (req.method === 'GET' && /^img\/[a-z0-9-]{2,40}\.webp$/.test(rest))
      return fs.readFile(SP + '/app/' + rest, (e, d) => (e ? text(res, 404, 'Not found') : send(res, 200, 'image/webp', d, { 'Cache-Control': 'public, max-age=86400' })));
  }
  req.resume();
  text(res, 404, 'Not found');
}).listen(8099);
EOF
}

# Контейнер (webhook и веб-панель): запущен на текущем образе NPM и с текущими настройками —
# иначе пересоздаётся (после обновления образа, js-mail или смены токена бота)
hook_container() {
  local want have cfg
  hook_write_js
  want=$(docker image inspect -f '{{.Id}}' "$NPM_IMAGE" 2>/dev/null) || return 1
  have=$(docker inspect -f '{{.Image}}' "$HOOK_NAME" 2>/dev/null || true)
  cfg=$( { printf '%s\n' "$HOOK_PATH" "$HOOK_SECRET" "${WEB_ON:-0}" "$MAX_BOT_TOKEN"; cat "$HOOK_DIR/hook.js"; } | sha256sum | cut -c1-16)
  if [[ "$have" == "$want" && "$(docker inspect -f '{{index .Config.Labels "js.cfg"}}' "$HOOK_NAME" 2>/dev/null)" == "$cfg" ]] \
     && container_running "$HOOK_NAME"; then return 0; fi
  docker rm -f "$HOOK_NAME" >/dev/null 2>&1 || true
  HOOK_PATH="$HOOK_PATH" HOOK_SECRET="$HOOK_SECRET" WEB_ON="$([[ "${WEB_ON:-0}" == 1 ]] && echo 1 || echo 0)" MAX_BOT_TOKEN="$MAX_BOT_TOKEN" \
    docker run -d --name "$HOOK_NAME" --network proxy-net --restart unless-stopped \
    --memory 128m --log-opt max-size=1m --log-opt max-file=2 --label "js.cfg=$cfg" \
    -e HOOK_PATH -e HOOK_SECRET -e WEB_ON -e MAX_BOT_TOKEN \
    -v "$HOOK_DIR:/spool" --entrypoint node "$NPM_IMAGE" /spool/hook.js >/dev/null
}


# Пути /js-mail-max/<секрет> (webhook) и /js-mail-app/ (панель) на сайте MAIL_HOSTNAME.
# Пишутся в data/nginx/custom/server_proxy.conf — NPM подключает этот файл к каждому
# прокси-хосту, поэтому вход в NPM не нужен; на других сайтах пути отвечают 404.
# Имя контейнера через переменную: если его нет, NPM всё равно запустится.
NPM_CUSTOM="$NPM_DIR/data/nginx/custom/server_proxy.conf"
npm_hook_block() {
  printf '%s\n' "# js-mail-hook begin" \
    "location = /js-mail-max/$HOOK_PATH {" \
    "    if (\$host != \"$MAIL_HOSTNAME\") { return 404; }" \
    "    resolver 127.0.0.11 valid=10s;" "    set \$jsmail_hook $HOOK_NAME;" "    client_max_body_size 1m;" \
    "    proxy_pass http://\$jsmail_hook:8099;" "}" \
    "location ^~ /js-mail-app/ {" \
    "    if (\$host != \"$MAIL_HOSTNAME\") { return 404; }" \
    "    resolver 127.0.0.11 valid=10s;" "    set \$jsmail_hook $HOOK_NAME;" "    client_max_body_size 64k;" \
    "    proxy_read_timeout 70s;" "    proxy_pass http://\$jsmail_hook:8099;" "}" \
    "# js-mail-hook end"
}
# Старые версии (1.12–1.16 до этой правки) писали блок в «Advanced» прокси-хоста через API NPM
npm_hook_legacy_off() {
  local hosts id adv new
  container_running npm && npm_authenticate >/dev/null 2>&1 || return 0
  hosts=$(npm_api GET /nginx/proxy-hosts) || return 0
  id=$(jq -r --arg d "$MAIL_HOSTNAME" '[.[] | select(.domain_names | index($d))][0].id // empty' <<<"$hosts" 2>/dev/null)
  [[ -n "$id" ]] || return 0
  adv=$(jq -r --argjson i "$id" '.[] | select(.id == $i) | .advanced_config // ""' <<<"$hosts")
  grep -q '^# js-mail-hook begin' <<<"$adv" || return 0
  new=$(awk '/^# js-mail-hook begin/{skip=1} !skip{print} /^# js-mail-hook end/{skip=0}' <<<"$adv" | sed -e '/./,$!d')
  npm_api PUT "/nginx/proxy-hosts/$id" "$(jq -n --arg a "$new" '{advanced_config:$a}')" >/dev/null 2>&1 || true
}
npm_hook_location() { # on|off — ошибка текстом в stdout
  local mode="$1" old="" new
  container_running npm || { echo "контейнер npm не запущен"; return 1; }
  if ! grep -lqs "server_name[^;]*[[:space:]]${MAIL_HOSTNAME//./\\.}[[:space:];]" "$NPM_DIR"/data/nginx/proxy_host/*.conf; then
    [[ "$mode" == "off" ]] && return 0
    echo "в NPM нет сайта $MAIL_HOSTNAME (прокси-хоста) — выполните js-mail install"; return 1
  fi
  npm_hook_legacy_off
  mkdir -p "${NPM_CUSTOM%/*}"
  [[ -f "$NPM_CUSTOM" ]] && old=$(<"$NPM_CUSTOM")
  new=$(awk '/^# js-mail-hook begin/{skip=1} !skip{print} /^# js-mail-hook end/{skip=0}' <<<"$old")
  [[ "$mode" == "on" ]] && new+=$'\n'"$(npm_hook_block)"
  new=$(sed -e '/./,$!d' <<<"$new")
  [[ "$new" == "$old" ]] && return 0
  printf '%s\n' "$new" >"$NPM_CUSTOM"
  [[ -n "${new//[[:space:]]/}" ]] || rm -f "$NPM_CUSTOM"
  local t
  if ! t=$(docker exec npm nginx -t 2>&1); then
    if [[ -n "$old" ]]; then printf '%s\n' "$old" >"$NPM_CUSTOM"; else rm -f "$NPM_CUSTOM"; fi
    echo "nginx в NPM не принял настройки: $(grep -m1 emerg <<<"$t" || echo "см. docker exec npm nginx -t")"
    return 1
  fi
  docker exec npm nginx -s reload >/dev/null 2>&1 || { echo "nginx в NPM не перезагрузился"; return 1; }
}

# Проверка изнутри: HTTPS (сертификат), NPM и приёмник отвечают на тестовое событие
hook_selftest() {
  local code kopt=()
  [[ "${JS_HOOK_INSECURE:-0}" == "1" ]] && kopt=(-k)
  code=$(printf 'header = "X-Max-Bot-Api-Secret: %s"\n' "$HOOK_SECRET" \
    | curl -K - -sS -m 10 "${kopt[@]}" -o /dev/null -w '%{http_code}' --resolve "$MAIL_HOSTNAME:443:127.0.0.1" \
      -H 'Content-Type: application/json' --data '{"update_type":"js_ping"}' "$(hook_url)" 2>/dev/null || true)
  [[ "$code" == "200" ]]
}

hook_subs() { bot_api GET /subscriptions | jq -r '.subscriptions[]?.url // empty' 2>/dev/null; }
hook_subscribed() { grep -qxF "$(hook_url)" < <(hook_subs); }
hook_subscribe() {
  bot_api POST /subscriptions "$(jq -cn --arg u "$(hook_url)" --arg s "$HOOK_SECRET" --argjson t "$HOOK_TYPES" \
    '{url:$u, secret:$s, update_types:$t}')" | jq -e '.success == true' >/dev/null 2>&1
}
# Снять все подписки бота (иначе MAX не отдаёт события опросом)
hook_unsubscribe_all() {
  local u
  while IFS= read -r u; do
    [[ -n "$u" ]] && bot_api DELETE "/subscriptions?url=$(jq -rn --arg u "$u" '$u | @uri')" >/dev/null
  done < <(hook_subs)
  return 0
}

# Включение: приёмник, путь в NPM, самопроверка, подписка. Ошибка — текстом в stdout
hook_enable() {
  local i
  hook_load
  hook_container || { echo "не запустился контейнер $HOOK_NAME (нет образа $NPM_IMAGE?)"; return 1; }
  local e; e=$(npm_hook_location on) || { echo "${e:-не удалось добавить путь в NPM для $MAIL_HOSTNAME}"; return 1; }
  for i in 1 2 3 4 5 6 7 8 9 10; do hook_selftest && break; sleep 2; done
  hook_selftest || { echo "https://$MAIL_HOSTNAME/js-mail-max/… не отвечает: нужен действующий сертификат Let's Encrypt для $MAIL_HOSTNAME"; return 1; }
  hook_subscribe || { echo "MAX не принял адрес $(hook_url | sed 's|/js-mail-max/.*|/js-mail-max/…|'): нужен порт 443, открытый из интернета, и действующий сертификат"; return 1; }
}
hook_disable() {
  hook_load
  hook_unsubscribe_all
  if ! web_on; then
    docker rm -f "$HOOK_NAME" >/dev/null 2>&1 || true
    npm_hook_location off >/dev/null 2>&1 || true
  fi
  rm -f "$HOOK_DOWN"
}

# Раз в 5 минут из цикла бота: 0 — работаем через webhook, 1 — опросом
hook_watch() {
  local why=""
  if [[ "${MAX_HOOK:-0}" != "1" ]]; then
    [[ -z "$(hook_subs)" ]] || hook_unsubscribe_all
    return 1
  fi
  hook_load
  if [[ -f "$HOOK_DOWN" ]] && grep -q '^MAX снял' "$HOOK_DOWN" \
     && (( $(date +%s) - $(stat -c %Y "$HOOK_DOWN") < 6 * 3600 )); then
    return 1
  fi
  if ! hook_container; then why="контейнер $HOOK_NAME не запускается"
  elif ! hook_selftest; then
    npm_hook_location on >/dev/null 2>&1 || true; sleep 3
    hook_selftest || why="https://$MAIL_HOSTNAME/js-mail-max/… не отвечает (сертификат или NPM)"
  fi
  if [[ -z "$why" ]] && ! hook_subscribed; then
    if [[ -f "$HOOK_DOWN" ]] || ! [[ -f "$BASE_DIR/hook-sub" ]]; then
      hook_subscribe || why="MAX не принимает адрес webhook"
    elif [[ -f "$BASE_DIR/hook-resub" ]] && (( $(date +%s) - $(stat -c %Y "$BASE_DIR/hook-resub") < 6 * 3600 )); then
      # Переподписались недавно, а MAX снова снял подписку: до нас правда не достучаться
      why="MAX снова снял подписку: сервер не отвечал ему по https (порт 443 закрыт снаружи или сервер отвечал слишком медленно)"
    else
      # MAX снимает подписку, когда сервер недолго недоступен (перезагрузка, обновление) — подписываемся заново
      touch "$BASE_DIR/hook-resub"
      printf '%s webhook: MAX снял подписку (сервер был недоступен) — подписываюсь заново\n' "$(date -Is)"
      hook_subscribe || why="MAX не принимает адрес webhook"
    fi
  fi
  if [[ -z "$why" ]]; then
    touch "$BASE_DIR/hook-sub"
    if [[ -f "$HOOK_DOWN" ]]; then
      rm -f "$HOOK_DOWN"
      ( notify_info "$(mx_msg "⚡" "Webhook снова работает" "Бот получает нажатия мгновенно.")" ) >/dev/null 2>&1
    fi
    return 0
  fi
  hook_unsubscribe_all
  rm -f "$BASE_DIR/hook-sub"
  if [[ ! -f "$HOOK_DOWN" ]]; then
    echo "$why" >"$HOOK_DOWN"
    printf '%s webhook не работает: %s — перехожу на опрос\n' "$(date -Is)" "$why"
    ( notify "$(mx_msg "⚠️" "Webhook бота не работает" "$(h "$why")." "Бот перешёл на опрос: кнопки работают, но с задержкой до пары секунд." "Когда причина исчезнет, webhook включится сам.")" ) >/dev/null 2>&1
  fi
  return 1
}

# События, пришедшие через webhook
hook_drain() {
  local f up
  [[ -d "$HOOK_DIR/in" ]] || return 0
  while IFS= read -r f; do
    up=$(<"$f"); rm -f "$f"
    [[ "$(jq -r '.update_type // empty' <<<"$up" 2>/dev/null)" == "js_ping" ]] && continue
    ( bot_handle "$up" )
  done < <(find "$HOOK_DIR/in" -maxdepth 1 -name '*.json' -type f 2>/dev/null | sort)
}

do_bot_webhook() {
  local sub="${1:-status}" err
  max_configured || die "Сначала подключите MAX: js-mail notify-setup"
  case "$sub" in
    on)
      [[ ! -f "$BOT_OFF" ]] || die "Бот выключен: js-mail bot on"
      log "Включаю webhook: https://$MAIL_HOSTNAME/js-mail-max/…"
      if ! err=$(hook_enable); then
        hook_disable
        die "Webhook не включён: $err. Бот продолжает работать опросом."
      fi
      MAX_HOOK=1; save_notify; rm -f "$HOOK_DOWN"; touch "$BASE_DIR/hook-sub"
      systemctl restart js-mail-bot 2>/dev/null || true
      ok "Webhook включён: MAX присылает события на сервер, кнопки срабатывают сразу."
      note "Если webhook перестанет работать (сертификат, порт 443), бот сам перейдёт на опрос и сообщит в MAX." ;;
    off)
      hook_disable; rm -f "$BASE_DIR/hook-sub"
      MAX_HOOK=0; save_notify
      systemctl try-restart js-mail-bot 2>/dev/null || true
      ok "Webhook выключен: бот получает события опросом (long polling)." ;;
    status)
      hook_load
      if [[ "${MAX_HOOK:-0}" != "1" ]]; then kv "📡" "События" "опрос (long polling) · webhook: js-mail bot webhook on"
      elif [[ -f "$HOOK_DOWN" ]]; then kv "⚠️ " "Webhook" "не работает: $(<"$HOOK_DOWN") — бот работает опросом"
      else kv "⚡" "Webhook" "$(hook_url | sed 's|/js-mail-max/.*|/js-mail-max/…|')$(container_running "$HOOK_NAME" && echo " · приёмник работает" || echo " · приёмник не запущен")"; fi ;;
    *) die "Использование: js-mail bot webhook on|off|status" ;;
  esac
}

bot_run() {
  local marker="" resp newm up tick=0 htick=0 hook=1
  set +e +o pipefail
  max_configured || { echo "MAX не настроен"; sleep 60; exit 1; }
  [[ -r "$BOT_MARKER" ]] && marker=$(<"$BOT_MARKER")
  printf '%s бот запущен (JS Mail %s)\n' "$(date -Is)" "$JS_VERSION"
  while true; do
    load_env
    if (( $(date +%s) - htick >= 300 )); then
      htick=$(date +%s); hook=0
      sys_history_add 2>/dev/null || true
      hook_watch && hook=1
      printf '%s события: %s\n' "$(date -Is)" "$( (( hook )) && echo webhook || echo опрос)" >"$BASE_DIR/bot-mode"
    fi
    hook_drain
    if (( hook )); then
      sleep 1
    else
      resp=$(bot_api GET "/updates?timeout=25&types=message_created,message_callback,bot_started,bot_added,bot_removed,bot_stopped${marker:+&marker=$marker}")
      if jq -e '.updates | type == "array"' >/dev/null 2>&1 <<<"$resp"; then
        while IFS= read -r up; do
          [[ -n "$up" ]] && ( bot_handle "$up" )
        done < <(jq -c '.updates[]' <<<"$resp")
        newm=$(jq -r '.marker // empty' <<<"$resp")
        if [[ -n "$newm" && "$newm" != "$marker" ]]; then marker="$newm"; echo "$marker" >"$BOT_MARKER"; fi
      else
        sleep 5
      fi
    fi
    if (( $(date +%s) - tick >= 60 )); then
      tick=$(date +%s)
      ( bounce_scan ) >/dev/null 2>&1
      ( mail_stats_scan ) >>"$BOT_LOG" 2>&1
      ( digest_flush ) >/dev/null 2>&1
      ( login_scan ) >/dev/null 2>&1
      ( mailwatch_tick ) >/dev/null 2>&1
    fi
  done
}

do_bot() (
  local sub="${1:-status}" arg="${2:-}" id nm code
  case "$sub" in
    run) bot_run ;;
    job) shift; trap 'job_finish $?' EXIT; bot_job "$@" ;;
    news) [[ "$arg" =~ ^[0-9a-f]{12}$ ]] || die "Нужен код новости"; news_send "$arg" ;;
    webhook) do_bot_webhook "$arg" ;;
    on)
      max_configured || die "Сначала подключите MAX: js-mail notify-setup"
      rm -f "$BOT_OFF"
      [[ "${MAX_HOOK:-0}" != "1" ]] || rm -f "$BASE_DIR/hook-sub"
      bot_install || die "Не удалось запустить службу js-mail-bot."
      ok "Бот запущен: напишите ему в MAX «меню» — появится панель с кнопками."
      [[ -n "$MAX_ADMINS" ]] || note "Администратором станет тот, кто первым напишет боту из основного чата (или: js-mail bot claim)." ;;
    off)
      touch "$BOT_OFF"
      systemctl disable --now js-mail-bot >/dev/null 2>&1 || true
      [[ "${MAX_HOOK:-0}" != "1" ]] || { hook_disable; rm -f "$BASE_DIR/hook-sub"; }
      rm -f "$BOT_UNIT"; systemctl daemon-reload 2>/dev/null || true
      ok "Бот выключен: оповещения приходят, но без кнопок; уведомлений о новых и недоставленных письмах нет." ;;
    claim)
      max_configured || die "Сначала подключите MAX: js-mail notify-setup"
      code=$(( RANDOM % 900000 + 100000 ))
      echo "$code" >"$BASE_DIR/bot-claim"; chmod 600 "$BASE_DIR/bot-claim"
      ok "Отправьте боту в MAX код $code в течение 15 минут — вы станете администратором." ;;
    remove)
      [[ -n "$arg" ]] || die "Использование: js-mail bot remove <id>"
      MAX_ADMINS=$(words_del "$MAX_ADMINS" "$arg"); MAX_CHATS=$(words_del "$MAX_CHATS" "$arg")
      save_notify; ok "Удалён: $arg" ;;
    status|people)
      hdr "🤖 БОТ MAX"
      if bot_active; then ok "Служба js-mail-bot работает (журнал: $BOT_LOG)."
      elif [[ -f "$BOT_OFF" ]]; then kv "⏸️ " "Бот" "выключен (js-mail bot on)"
      else warn "Служба js-mail-bot не запущена: js-mail bot on"; fi
      for id in $MAX_ADMINS; do nm=$(bot_people_name "$id"); kv "👑" "Админ" "${nm:-?} ($id)"; done
      [[ -n "$MAX_ADMINS" ]] || kv "👑" "Админ" "ещё нет — напишите боту из основного чата или js-mail bot claim"
      kv "🔔" "Оповещения" "основной чат $MAX_CHAT_ID$(for id in $MAX_CHATS; do printf ', %s (%s)' "$(bot_people_name "$id")" "$id"; done)"
      kv "🌙" "Тихие часы" "${MAX_QUIET:-выключены}"
      kv "📩" "Новые письма" "${MAX_WATCH:-ни из одного ящика}"
      do_bot_webhook status ;;
    *) die "Использование: js-mail bot on|off|status|claim|remove <id>|webhook on|off" ;;
  esac
)

do_notify_quiet() (
  local v="${1:-}"
  if [[ -z "$v" ]]; then
    kv "🌙" "Тихие часы" "${MAX_QUIET:-выключены}"
    has_tty || return 0
    note "В это время несрочные сообщения (бэкап, обновления, новые письма) приходят без звука; аварии — со звуком."
    ask v "Часы, например 23-8 (off — выключить)" "${MAX_QUIET:-23-8}"
  fi
  case "$v" in
    off|0|no) MAX_QUIET="" ;;
    *) [[ "$v" =~ ^([0-9]{1,2})-([0-9]{1,2})$ ]] && (( 10#${BASH_REMATCH[1]} < 24 && 10#${BASH_REMATCH[2]} < 24 )) \
         || die "Формат: 23-8 (с 23:00 до 8:00) или off."
       MAX_QUIET="$v" ;;
  esac
  save_notify
  ok "Тихие часы: ${MAX_QUIET:-выключены}."
)

do_notify_mail() (
  local sub="${1:-list}" a="${2:-}"
  case "$sub" in
    list) kv "📩" "Новые письма в MAX" "${MAX_WATCH:-ни из одного ящика}"; note "Включить: js-mail notify-mail add <ящик>" ;;
    add|del)
      [[ -n "$a" ]] || die "Использование: js-mail notify-mail add|del <ящик>"
      a=$(mb_addr "$a")
      if [[ "$sub" == add ]]; then
        mb_need_stalwart; mb_find "$a" >/dev/null
        MAX_WATCH=$(words_add "$MAX_WATCH" "$a")
      else
        MAX_WATCH=$(words_del "$MAX_WATCH" "$a")
      fi
      save_notify
      ok "Новые письма в MAX: ${MAX_WATCH:-ни из одного ящика}."
      bot_active || warn "Сообщения о письмах присылает бот — включите его: js-mail bot on" ;;
    *) die "Использование: js-mail notify-mail list|add|del <ящик>" ;;
  esac
)

do_notify_setup() (
  command -v jq >/dev/null || { apt-get update && apt_install jq curl ca-certificates; }
  if [[ ! -f /usr/local/share/ca-certificates/russian_trusted_root_ca.crt ]]; then install_ru_ca; fi

  local tok="${1:-}"
  if [[ -n "$tok" ]]; then
    MAX_BOT_TOKEN="$tok"
  elif [[ -z "${ENV_OVERRIDE[MAX_BOT_TOKEN]:-}" ]]; then
    # Ввод видимый: так сразу понятно, вставился ли токен (консоль Proxmox/noVNC вставку не поддерживает)
    note "Вставьте токен: правая кнопка мыши, Shift+Insert или Ctrl+Shift+V, затем Enter."
    note "Не вставляется? Консоль Proxmox (noVNC) не умеет вставлять текст — подключитесь по SSH"
    note "(Windows Terminal, PuTTY) или передайте токен командой: js-mail notify-setup ТОКЕН"
    ask tok "Токен бота MAX" "${MAX_BOT_TOKEN:+оставить прежний}"
    [[ "$tok" == "оставить прежний" ]] || MAX_BOT_TOKEN="$tok"
  fi
  MAX_BOT_TOKEN="${MAX_BOT_TOKEN//[[:space:]]/}"
  [[ "$MAX_BOT_TOKEN" =~ ^[A-Za-z0-9._=+/-]+$ ]] || die "Токен пустой или содержит недопустимые символы."

  local me name marker="" resp found="" i q owner="" bot_was=0
  # Бот (js-mail bot) читает те же обновления — на время настройки останавливаем
  if bot_active; then bot_was=1; systemctl stop js-mail-bot 2>/dev/null || true; fi
  me=$(max_api GET /me) || die "Нет связи с $MAX_API (проверьте сертификаты Минцифры)."
  name=$(jq -r '.username // .first_name // .name // empty' <<<"$me" 2>/dev/null || true)
  [[ -n "$name" ]] || die "MAX отклонил токен: $me"
  ok "Бот найден: $name"
  hook_unsubscribe_all; rm -f "$BASE_DIR/hook-sub"

  if [[ -n "${ENV_OVERRIDE[MAX_CHAT_ID]:-}" ]]; then
    found="$MAX_CHAT_ID"
  else
    log "Откройте бота в MAX, нажмите «Начать» или отправьте ему любое сообщение. Жду до 3 минут..."
    for i in $(seq 1 6); do
      q="/updates?timeout=30&types=message_created,bot_started"
      if [[ -n "$marker" ]]; then q+="&marker=$marker"; fi
      resp=$(max_api GET "$q" || true)
      found=$(jq -r '[.updates[]? | (.chat_id // .message.recipient.chat_id // empty)] | last // empty' <<<"$resp" 2>/dev/null || true)
      owner=$(jq -r '[.updates[]? | (.user.user_id // .message.sender.user_id // empty)] | last // empty' <<<"$resp" 2>/dev/null || true)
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
  if [[ "$owner" =~ ^[0-9]+$ && " $MAX_ADMINS " != *" $owner "* ]]; then MAX_ADMINS="${MAX_ADMINS:+$MAX_ADMINS }$owner"; fi
  save_notify
  ok "chat_id: $MAX_CHAT_ID${owner:+ · администратор бота: $owner}"
  if [[ ! -f "$BOT_OFF" ]]; then bot_install && ok "Бот с кнопками запущен: напишите ему «меню»."; elif (( bot_was )); then systemctl start js-mail-bot 2>/dev/null || true; fi
  max_send "$(mx_msg "🔔" "Оповещения подключены" "Сюда будут приходить:" "🩺 проблемы на сервере и их устранение" "💾 результаты бэкапов и их проверки" "🔄 обновления, откаты и смена IP" "📊 сводка по понедельникам в 9:00")" \
    && ok "Тестовое сообщение отправлено." \
    || die "Настройки сохранены, но тестовое сообщение не отправилось."
)

do_notify_test() (
  max_configured || die "MAX не настроен: js-mail notify-setup"
  if max_send "$(mx_msg "🧪" "Проверка оформления" "<b>Жирный</b>, <i>курсив</i>, <code>команда</code>" "" "Каждая строка — с новой строки:" "✅ строка 1" "✅ строка 2" "" "Превью ссылок отключено: $(h "https://$NC_DOMAIN")")" \
     "$(kb "$(kb_row "📋 Панель управления|menu")")"; then
    ok "Сообщение отправлено — посмотрите, как оно выглядит в MAX."
  else
    die "MAX не принял сообщение."
  fi
)

# ============================================================================
# S3-бэкапы (restic: шифрование AES-256, дедупликация, только изменения)
# ============================================================================
RESTIC_CACHE="/var/cache/restic"

restic_repo() {
  local ep="${S3_ENDPOINT%/}" p="${S3_PREFIX#/}"
  p="${p%/}"
  [[ -n "$ep" ]] || ep="https://s3.amazonaws.com"
  [[ "$ep" == http://* || "$ep" == https://* ]] || ep="https://$ep"
  printf 's3:%s/%s/%srestic' "$ep" "$S3_BUCKET" "${p:+$p/}"
}

# rs аргументы... — restic с параметрами из backup.env (секреты только в окружении)
rs() {
  AWS_ACCESS_KEY_ID="$S3_ACCESS_KEY" \
  AWS_SECRET_ACCESS_KEY="$S3_SECRET_KEY" \
  AWS_DEFAULT_REGION="${S3_REGION:-us-east-1}" \
  RESTIC_REPOSITORY="$(restic_repo)" \
  RESTIC_PASSWORD="$BACKUP_KEY" \
  RESTIC_CACHE_DIR="$RESTIC_CACHE" \
  restic -o "s3.region=${S3_REGION:-us-east-1}" "$@"
}

s3_configured() { [[ -n "$S3_BUCKET" && -n "$S3_ACCESS_KEY" && -n "$S3_SECRET_KEY" && -n "$BACKUP_KEY" ]]; }

ensure_backup_tools() {
  if ! command -v restic >/dev/null; then
    apt-get update -qq
    apt_install restic cron >/dev/null
  fi
}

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
40 5 * * 0 root /usr/local/bin/js-mail backup-check >> /var/log/js-mail-backup.log 2>&1
EOF
  chmod 644 /etc/cron.d/js-mail-backup
}

# Проверяет доступ к репозиторию; при отсутствии создаёт его. 0 — готов.
restic_ensure_repo() {
  local rc=0 out
  out=$(rs cat config 2>&1 >/dev/null) || rc=$?
  case "$rc" in
    0) return 0 ;;
    10) log "Создаю репозиторий бэкапов в $(restic_repo) ..."
        rs init >/dev/null || die "Не удалось создать репозиторий restic. Проверьте права ключа на запись." ;;
    12) die "Неверный ключ шифрования: в $(restic_repo) уже есть бэкапы с другим ключом." ;;
    *)  die "Нет доступа к $(restic_repo): $(tail -n 3 <<<"$out")" ;;
  esac
}

do_backup_setup() (
  ensure_backup_tools
  if has_tty && [[ -z "${ENV_OVERRIDE[S3_BUCKET]:-}" ]]; then
    ask_s3_params
    ask BACKUP_TIME "⏰ Время ночного бэкапа (ЧЧ:ММ, время сервера)" "$BACKUP_TIME"
    ask BACKUP_KEEP "📅 Сколько ежедневных копий хранить" "$BACKUP_KEEP"
    ask BACKUP_KEEP_WEEKLY "🗓️  Сколько еженедельных копий хранить" "$BACKUP_KEEP_WEEKLY"
    ask BACKUP_KEEP_MONTHLY "📆 Сколько ежемесячных копий хранить" "$BACKUP_KEEP_MONTHLY"
  fi
  [[ "$BACKUP_TIME" =~ ^([01]?[0-9]|2[0-3]):[0-5][0-9]$ ]] || die "Время должно быть в формате ЧЧ:ММ."
  local n
  for n in "$BACKUP_KEEP" "$BACKUP_KEEP_WEEKLY" "$BACKUP_KEEP_MONTHLY"; do
    [[ "$n" =~ ^[0-9]+$ ]] || die "Количество копий должно быть числом."
  done
  [[ "$BACKUP_KEEP" -ge 1 ]] || die "Храните хотя бы одну ежедневную копию."
  local new_key=0
  if [[ -z "$BACKUP_KEY" ]]; then BACKUP_KEY=$(openssl rand -hex 32); new_key=1; fi

  log "Проверка доступа к хранилищу..."
  restic_ensure_repo
  save_backup
  write_backup_cron
  ok "S3 настроен: бэкап ежедневно в $BACKUP_TIME, проверка целостности по воскресеньям."
  ok "Храним: $BACKUP_KEEP ежедневных, $BACKUP_KEEP_WEEKLY еженедельных, $BACKUP_KEEP_MONTHLY ежемесячных копий."
  if [[ $new_key -eq 1 ]]; then
    printf '\n%s🗝️  Ключ шифрования бэкапов (запишите и храните ВНЕ сервера):%s\n%s\n' "$C_Y" "$C_0" "$BACKUP_KEY"
  fi
)

backup_paths() {
  local p v mount
  for p in "$BASE_DIR" "$NPM_DIR" "$STALWART_DIR" "$AIO_DIR"; do
    if [[ -d "$p" ]]; then printf '%s\n' "$p"; fi
  done
  for v in $(docker volume ls -q --filter name=nextcloud_aio 2>/dev/null); do
    mount=$(docker volume inspect -f '{{.Mountpoint}}' "$v")
    if [[ -d "$mount" ]]; then printf '%s\n' "$mount"; fi
  done
}

do_backup() (
  require_root
  s3_configured || die "Сначала настройте S3: js-mail backup-setup"
  ensure_backup_tools
  acquire_lock
  restic_ensure_repo

  local stopped_aio=0 stopped_stalwart=0 stopped_npm=0 success=0 t0 pre_id="" host
  local -a paths=() aio_running=()
  host=$(hostname -s)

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
      BTN_RETRY=1 notify "$(mx_msg "❌" "Бэкап НЕ выполнен" "⚠️ Код ошибки: <code>$rc</code>" "📄 Журнал: <code>/var/log/js-mail-backup.log</code>")"
    fi
  }
  trap on_exit EXIT
  trap 'exit 130' INT TERM HUP

  # Проход 1 — на работающих сервисах: в хранилище уходит почти всё, сервисы не стоят.
  # Проход 2 — после остановки: досылаются только изменения, поэтому простой короткий.
  # Снимок первого прохода может быть несогласованным и удаляется после второго.
  mapfile -t paths < <(backup_paths)
  # Внутри update бэкап — один из его шагов, поэтому свою нумерацию не ведём
  if (( STEP_TOTAL == 0 )); then steps_begin 4; fi
  step "📦 Проход 1: копирование без остановки сервисов"
  local pre rc=0
  pre=$(rs backup --json --tag js-mail-pre --host "$host" --exclude-caches \
    --exclude "$RESTIC_CACHE" "${paths[@]}" | grep '"message_type":"summary"' | tail -n 1) || rc=$?
  if [[ $rc -eq 0 || $rc -eq 3 ]]; then
    pre_id=$(jq -r '.snapshot_id // empty' <<<"$pre" 2>/dev/null || true)
  else
    warn "Проход 1 не удался (код $rc) — всё будет скопировано при остановленных сервисах."
  fi

  t0=$(date +%s)
  step "⏸️  Остановка сервисов"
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

  mapfile -t paths < <(backup_paths)
  step "📦 Проход 2: изменения в $(restic_repo)"
  local summary
  rc=0
  summary=$(rs backup --json --tag js-mail --host "$host" --exclude-caches ${pre_id:+--parent "$pre_id"} \
    --exclude "$RESTIC_CACHE" "${paths[@]}" | grep '"message_type":"summary"' | tail -n 1) || rc=$?
  # 3 = часть файлов не прочитана (снимок создан, но неполный)
  if [[ $rc -ne 0 && $rc -ne 3 ]]; then die "restic backup завершился с кодом $rc."; fi
  if [[ $rc -eq 3 ]]; then warn "Часть файлов не удалось прочитать — снимок неполный (подробности выше)."; fi

  restart_services
  local down=$(( $(date +%s) - t0 ))
  [[ -n "$summary" ]] || die "restic не сообщил итог резервного копирования."
  success=1
  date +%s >"$BASE_DIR/last-backup"

  step "🧹 Очистка старых копий"
  local -a pres=()
  mapfile -t pres < <(rs snapshots --json --tag js-mail-pre --host "$host" 2>/dev/null | jq -r '.[].id' 2>/dev/null || true)
  if [[ ${#pres[@]} -gt 0 ]]; then rs forget "${pres[@]}" >/dev/null || warn "Не удалось удалить промежуточный снимок."; fi
  rs forget --tag js-mail --host "$host" --keep-daily "$BACKUP_KEEP" \
    --keep-weekly "$BACKUP_KEEP_WEEKLY" --keep-monthly "$BACKUP_KEEP_MONTHLY" --prune >/dev/null \
    || warn "Не удалось удалить старые копии (проверьте право на удаление в бакете)."

  local added total sid
  added=$(jq -r '.data_added // 0' <<<"$summary" | numfmt --to=iec)
  total=$(jq -r '.total_bytes_processed // 0' <<<"$summary" | numfmt --to=iec)
  sid=$(jq -r '.snapshot_id // "?" | .[0:8]' <<<"$summary")
  step_took
  ok "💾 Снимок $sid: данных ${total}B, загружено новых ${added}B, сервисы стояли ${down} с."
  notify_info "$(mx_msg "💾" "Бэкап выполнен" "📦 <b>${total}B</b>, новых <b>${added}B</b> · сервисы стояли ${down} с" "📸 Снимок: <code>$(h "$sid")</code>")"
)

# Еженедельная проверка: целостность структуры, чтение 5% данных и пробное
# восстановление файла настроек из последнего снимка
do_backup_check() (
  require_root
  s3_configured || die "Сначала настройте S3: js-mail backup-check"
  ensure_backup_tools
  local tmp age latest_ts status="FAIL" msg=""
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"; printf "%s %s\n" "$(date +%s)" "$status" >"$BACKUP_CHECK_STATE"' EXIT

  step "🔍 Проверка бэкапов"
  latest_ts=$(rs snapshots --json --tag js-mail --latest 1 2>/dev/null | jq -r '[.[].time] | max // empty' || true)
  if [[ -z "$latest_ts" ]]; then
    msg="в хранилище нет ни одного снимка"
  else
    age=$(( ( $(date +%s) - $(date -d "$latest_ts" +%s) ) / 3600 ))
    log "Последний снимок: $(date -d "$latest_ts" '+%d.%m.%Y %H:%M') ($age ч назад)"
    log "Проверка структуры и чтение 5% данных (может занять несколько минут)..."
    if ! rs check --read-data-subset=5% >"$tmp/check.log" 2>&1; then
      msg="restic check нашёл ошибки: $(tail -n 3 "$tmp/check.log" | tr '\n' ' ')"
    elif ! rs restore latest --tag js-mail --target "$tmp/r" --include "$CLUSTER_ENV" >/dev/null 2>&1 \
         || [[ ! -s "$tmp/r$CLUSTER_ENV" ]]; then
      msg="пробное восстановление файла настроек не удалось"
    elif (( age > 48 )); then
      msg="последний снимок старше 48 часов"
    else
      status="OK"
    fi
  fi
  if [[ "$status" == "OK" ]]; then
    ok "Бэкапы в порядке: структура цела, данные читаются, восстановление работает."
    notify_info "$(mx_msg "🔍" "Проверка бэкапов пройдена" "✅ Хранилище цело, данные читаются, восстановление работает")"
  else
    err "Проверка бэкапов не пройдена: $msg"
    notify "$(mx_msg "🚨" "Проверка бэкапов НЕ пройдена" "$(h "$msg")" "" "🔁 Повторить: <code>js-mail backup-check</code>")"
    exit 1
  fi
)

# ============================================================================
# Восстановление из S3
# ============================================================================
do_restore() (
  require_debian13
  export DEBIAN_FRONTEND=noninteractive
  ensure_backup_tools
  # Параметры можно передать окружением (S3_*, BACKUP_KEY) — тогда вопросов не будет
  if ! s3_configured && has_tty; then
    ask_s3_params
    ask_secret BACKUP_KEY "Ключ шифрования бэкапов" "$BACKUP_KEY"
  fi
  s3_configured || die "Укажите S3_ENDPOINT, S3_BUCKET, S3_ACCESS_KEY, S3_SECRET_KEY и BACKUP_KEY."

  local snaps
  if ! snaps=$(rs snapshots --json --tag js-mail 2>&1); then
    die "Не удалось прочитать бэкапы — неверный ключ шифрования или параметры S3. ($(jq -r '.message // empty' <<<"$snaps" 2>/dev/null | head -n 1 || true))"
  fi
  local -a ids=()
  mapfile -t ids < <(jq -r 'sort_by(.time) | reverse | .[] | "\(.short_id)\t\(.time)\t\(.hostname)"' <<<"$snaps")
  [[ ${#ids[@]} -gt 0 ]] || die "В $(restic_repo) нет снимков js-mail."

  local choice="${RESTORE_SNAPSHOT:-}" i num sid stime shost
  if [[ -z "$choice" ]]; then
    printf '\n📚 Доступные снимки (сначала новые):\n'
    for i in "${!ids[@]}"; do
      if (( i >= 20 )); then break; fi
      IFS=$'\t' read -r sid stime shost <<<"${ids[$i]}"
      printf '  %2d) %s  %s  %s\n' "$((i + 1))" "$sid" "$(date -d "$stime" '+%d.%m.%Y %H:%M')" "$shost"
    done
    ask num "Номер снимка" "1"
    [[ "$num" =~ ^[1-9][0-9]*$ && $num -le ${#ids[@]} ]] || die "Неверный номер."
    choice=$(cut -f1 <<<"${ids[$((num - 1))]}")
  fi

  log "Проверка целостности хранилища (без изменений на диске)..."
  rs check >/dev/null 2>&1 || die "Хранилище повреждено (restic check). Ничего не изменено."
  local -a vols=()
  mapfile -t vols < <(rs ls "$choice" /var/lib/docker/volumes 2>/dev/null \
    | sed -n 's#^/var/lib/docker/volumes/\([^/]*\)$#\1#p' | sort -u)

  danger "ВОССТАНОВЛЕНИЕ ИЗ СНИМКА $choice" \
    "Будут ЗАМЕНЕНЫ данными из снимка:" \
    "• почта Stalwart — письма, пришедшие после снимка, пропадут" \
    "• настройки и сертификаты Nginx Proxy Manager" \
    "• файлы и база Nextcloud" \
    "Сервисы на время восстановления остановятся."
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
  for v in "${vols[@]}"; do
    if docker volume inspect "$v" >/dev/null 2>&1; then docker volume rm -f "$v" >/dev/null; fi
    docker volume create "$v" >/dev/null
  done

  log "📥 Восстановление файлов..."
  rs restore "$choice" --target / --exclude "$SELF_PATH" --exclude "$BACKUP_ENV" \
    || die "restic restore завершился с ошибкой. Прежние каталоги: *.pre-restore-$ts"

  # Настройки берём из восстановленных файлов
  local keep_endpoint="$S3_ENDPOINT" keep_region="$S3_REGION" keep_bucket="$S3_BUCKET" keep_prefix="$S3_PREFIX"
  local keep_ak="$S3_ACCESS_KEY" keep_sk="$S3_SECRET_KEY" keep_key="$BACKUP_KEY"
  load_env
  S3_ENDPOINT="$keep_endpoint"; S3_REGION="$keep_region"; S3_BUCKET="$keep_bucket"; S3_PREFIX="$keep_prefix"
  S3_ACCESS_KEY="$keep_ak"; S3_SECRET_KEY="$keep_sk"; BACKUP_KEY="$keep_key"
  save_backup
  [[ -n "$MAIL_HOSTNAME" ]] || die "В снимке нет $CLUSTER_ENV."
  prepare_system
  write_backup_cron

  log "Запуск сервисов..."
  compose "$STALWART_DIR" up -d
  compose "$NPM_DIR" up -d
  compose "$AIO_DIR" up -d
  if stalwart_wait soft && st_has_auth; then
    st_ensure_api_key || true
    st_configure || true
  fi
  log "Жду готовности Nextcloud AIO..."
  local started=0
  for i in $(seq 1 12); do
    sleep 10
    if aio_script --env STOP_CONTAINERS=0 --env START_CONTAINERS=1; then started=1; break; fi
  done
  if [[ $started -ne 1 ]]; then
    warn "Контейнеры Nextcloud не запущены автоматически: откройте https://$(public_ip):8080 и нажмите «Start containers»."
  fi

  ok "♻️  Восстановление завершено. Прежние каталоги сохранены с суффиксом .pre-restore-$ts."
  warn "Если IP сервера сменился — обновите A-записи и PTR (js-mail info)."
  notify "$(mx_msg "♻️" "Сервер восстановлен из бэкапа" "📸 Снимок: <code>$(h "$choice")</code>" "🌐 Если IP сменился — обновите A-записи и PTR")"
)

prepare_packages_for_restore() {
  apt-get update
  apt_install curl ca-certificates gnupg ufw jq openssl restic tar zstd util-linux iptables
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
  note "«Корзину» и «Спам» обычно не переносят; к тому же Mail.ru часто не отдаёт письма из «Корзины»."
  confirm "Переносить «Корзину» и «Спам»?" || extra+=(--exclude "$MIGRATE_SKIP_RE")

  export IMAPSYNC_PASSWORD1="$pass1" IMAPSYNC_PASSWORD2="$pass2"
  local -a base=(docker run --rm --network proxy-net -e IMAPSYNC_PASSWORD1 -e IMAPSYNC_PASSWORD2
    "$IMAPSYNC_IMAGE" imapsync
    --host1 "$host1" --port1 993 --ssl1 --user1 "$user1"
    --host2 stalwart-mail --port2 993 --ssl2 --user2 "$user2" --nolog --noreleasecheck)

  if [[ "$pass1" == "$pass2" ]]; then
    warn "Пароли старого и нового ящика совпадают. Обычно это ошибка: для старого нужен пароль приложения"
    warn "(Яндекс, Mail.ru, Gmail), для нового — пароль ящика на вашем сервере (js-mail mailbox passwd $user2)."
  fi
  log "Проверка входа в оба ящика..."
  local login_out
  if ! login_out=$("${base[@]}" --justlogin </dev/null 2>&1); then
    printf '%s\n' "$login_out" >>/var/log/imapsync.log
    if grep -q 'Host1 failure' <<<"$login_out"; then
      err "Старый ящик $user1 ($host1) не принял логин или пароль."
      note "Нужен пароль приложения, а не обычный, и включённый доступ по IMAP в настройках старой почты."
    fi
    if grep -q 'Host2 failure' <<<"$login_out"; then
      err "Новый ящик $user2 на вашем сервере не принял логин или пароль."
      note "Это пароль ящика в Stalwart (как в почтовой программе). Задать новый: js-mail mailbox passwd $user2"
      note "Нет такого ящика? Создайте: js-mail mailbox add $user2"
    fi
    die "Не удалось войти. Подробности: tail -n 40 /var/log/imapsync.log"
  fi
  printf '%s\n' "$login_out" >>/var/log/imapsync.log
  ok "Вход успешен."

  # Перенос идёт в фоне: обрыв SSH или закрытие консоли его не прерывают
  local job pid
  job="$MIGRATE_DIR/$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$MIGRATE_DIR"
  chmod 700 "$MIGRATE_DIR"
  ( umask 077
    { printf 'M_HOST1=%q\nM_USER1=%q\nM_USER2=%q\n' "$host1" "$user1" "$user2"
      printf 'IMAPSYNC_PASSWORD1=%q\nIMAPSYNC_PASSWORD2=%q\n' "$pass1" "$pass2"
      printf 'M_EXTRA=(%s)\n' "$( ((${#extra[@]})) && printf '%q ' "${extra[@]}")"
    } >"$job.env"
    printf '%s\t%s\t%s\t%s\n' "$(date +%s)" "$user1" "$host1" "$user2" >"$job.info" )
  setsid "$SELF_PATH" migrate-run "$job" </dev/null >/dev/null 2>&1 &
  pid=$!
  ok "Перенос $user1 → $user2 запущен в фоне — SSH можно закрыть."
  note "Ход переноса: js-mail migrate status · журнал: $job.log"
  if max_configured; then note "Когда перенос закончится, придёт сообщение в MAX."; fi
  note "Повторный перенос докачает только новые письма."
  if has_tty && confirm "Показать ход переноса сейчас? (Ctrl+C — выйти, перенос продолжится)"; then
    for _ in 1 2 3 4 5; do [[ -f "$job.log" ]] && break; sleep 1; done
    trap ':' INT
    tail -n 5 -f "$job.log" --pid="$pid" 2>/dev/null || true
    trap - INT
    printf '\n'
    migrate_status 1
  fi
)

MIGRATE_DIR="$BASE_DIR/migrate"

# Фоновое задание переноса (запускает do_migrate): пароли читаются из файла и сразу удаляются
do_migrate_run() (
  local job="$1" rc=0 moved skipped errs size id
  [[ -f "$job.env" ]] || die "Нет задания $job"
  # shellcheck disable=SC1090
  . "$job.env"
  rm -f "$job.env"
  export IMAPSYNC_PASSWORD1 IMAPSYNC_PASSWORD2
  printf '%s\n' "$BASHPID" >"$job.pid"
  id="js-mail-migrate-${job##*/}"
  {
    printf '=== %s: %s (%s) → %s\n' "$(date '+%d.%m.%Y %H:%M:%S')" "$M_USER1" "$M_HOST1" "$M_USER2"
    docker run --rm --name "$id" --network proxy-net -e IMAPSYNC_PASSWORD1 -e IMAPSYNC_PASSWORD2 \
      "$IMAPSYNC_IMAGE" imapsync \
      --host1 "$M_HOST1" --port1 993 --ssl1 --user1 "$M_USER1" \
      --host2 stalwart-mail --port2 993 --ssl2 --user2 "$M_USER2" --nolog --noreleasecheck \
      --automap --addheader --errorsmax 2000 "${M_EXTRA[@]}" </dev/null 2>&1 || rc=$?
  } >>"$job.log"
  cat "$job.log" >>/var/log/imapsync.log 2>/dev/null || true
  moved=$(sed -n 's/^Messages transferred *: *\([0-9]*\).*/\1/p' "$job.log" | tail -n 1)
  skipped=$(sed -n 's/^Messages skipped *: *\([0-9]*\).*/\1/p' "$job.log" | tail -n 1)
  size=$(sed -n 's/^Total bytes transferred *: *[0-9]* *(\(.*\))/\1/p' "$job.log" | tail -n 1)
  errs=$(sed -n 's/^Detected \([0-9]*\) errors.*/\1/p' "$job.log" | tail -n 1)
  local errdirs; errdirs=$(migrate_err_folders "$job.log")
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$(date +%s)" "$rc" "${moved:-0}" "${skipped:-0}" "${errs:-0}" "$errdirs" >"$job.done"
  rm -f "$job.pid"
  if [[ $rc -eq 0 ]]; then
    notify_info "$(mx_msg "📥" "Почта перенесена" "✉️ $(h "$M_USER1") → $(h "$M_USER2"): <b>${moved:-0}</b>${size:+ ($(h "$size"))}, уже были ${skipped:-0}")"
  else
    notify "$(mx_msg "⚠️" "Перенос почты завершился с ошибками" "📤 $(h "$M_USER1") → 📮 $(h "$M_USER2")" \
      "✉️ Перенесено: ${moved:-0}, уже были: ${skipped:-0}, ошибок: ${errs:-?}" \
      ${errdirs:+"❗ Старый сервер не отдал письма: $(h "$errdirs")"} \
      "🔁 Повторный запуск докачает остальное" "📄 <code>$(h "$job.log")</code>")"
  fi
  # Храним журналы десяти последних переносов
  find "$MIGRATE_DIR" -maxdepth 1 -name '*.info' -printf '%f\n' 2>/dev/null | sort -r | tail -n +11 \
    | while read -r f; do rm -f "$MIGRATE_DIR/${f%.info}".*; done
)

# «Корзина» и «Спам» у разных почт: английские имена и русские в кодировке IMAP (UTF-7)
MIGRATE_SKIP_RE='(^|[/.])(Trash|Spam|Junk|Junk E-mail|Bulk Mail|Deleted|Deleted Items|Deleted Messages|&BBoEPgRABDcEOAQ9BDA-|&BCEEPwQwBDw-|&BCMENAQwBDsENQQ9BD0ESwQ1-|&BCMENAQwBDsEUQQ9BD0ESwQ1-)$'

# Имя папки IMAP (modified UTF-7: &BBoEPgRABDcEOAQ9BDA-) → «Корзина»
mutf7_dec() {
  local s="$1" out="" seg dec
  while [[ "$s" =~ ^([^\&]*)\&([^-]*)-(.*)$ ]]; do
    out+="${BASH_REMATCH[1]}"; seg="${BASH_REMATCH[2]}"; s="${BASH_REMATCH[3]}"
    if [[ -z "$seg" ]]; then out+="&"
    else dec=$(printf '+%s-' "${seg//,//}" | iconv -f UTF-7 -t UTF-8 2>/dev/null) || dec="&$seg-"; out+="$dec"; fi
  done
  printf '%s' "$out$s"
}

# В каких папках старый сервер не отдал письма: «Корзина — 50, Архив — 2»
migrate_err_folders() {
  local n f out=""
  while read -r n f; do
    [[ -n "$f" ]] || continue
    out+="${out:+, }$(mutf7_dec "$f") — $n"
  done < <(sed -n 's/^Err [0-9]*\/[0-9]*: - msg \(.*\)\/[0-9]* {[0-9]*}.*could not be fetched.*/\1/p' "$1" 2>/dev/null \
    | sort | uniq -c | sort -rn | head -n 4)
  printf '%s' "$out"
}

# migrate_status [N] — последние N переносов (по умолчанию 5)
migrate_status() {
  local n="${1:-5}" f base ts u1 h1 u2 pid st moved skipped errs rc dts prog edirs
  hdr "📥 ПЕРЕНОС ПОЧТЫ"
  if ! compgen -G "$MIGRATE_DIR/*.info" >/dev/null; then note "Переносов ещё не было: js-mail migrate"; return 0; fi
  while read -r f; do
    base="${f%.info}"
    IFS=$'\t' read -r ts u1 h1 u2 <"$f"
    printf '   %s%s%s → %s%s%s  %s(%s, %s)%s\n' "$C_V" "$u1" "$C_0" "$C_V" "$u2" "$C_0" "$C_D" "$h1" "$(date -d "@$ts" '+%d.%m %H:%M')" "$C_0"
    if [[ -f "$base.done" ]]; then
      edirs=""
      IFS=$'\t' read -r dts rc moved skipped errs edirs <"$base.done"
      if [[ "$rc" == "0" ]]; then st="✅ завершён"; else st="⚠️  завершён с ошибками ($errs)"; fi
      note "   $st $(date -d "@$dts" '+%d.%m %H:%M'): перенесено $moved, уже были $skipped"
      [[ -z "$edirs" ]] || note "   ❗ старый сервер не отдал письма: $edirs"
      if [[ "$rc" == "115" ]] && grep -q 'nb_errors/max_errors' "$base.log" 2>/dev/null; then
        note "   Перенос остановился после 50 ошибок — остальные папки не перенесены. Запустите ещё раз:"
        note "   с версии 1.13.3 ошибки в одной папке не останавливают перенос, «Корзину» и «Спам» можно пропустить."
      fi
    elif pid=$(cat "$base.pid" 2>/dev/null) && kill -0 "$pid" 2>/dev/null; then
      prog=$(grep -aoE '[0-9]+/[0-9]+ msgs left' "$base.log" 2>/dev/null | tail -n 1 || true)
      note "   ⏳ идёт${prog:+: осталось ${prog% msgs left} писем}. Журнал: tail -f $base.log"
      note "   Остановить: js-mail migrate stop"
    else
      note "   ❓ прерван (сервер перезагружался?) — запустите перенос ещё раз, он докачает остальное"
    fi
  done < <(find "$MIGRATE_DIR" -maxdepth 1 -name '*.info' | sort -r | head -n "$n")
}

migrate_stop() {
  local c
  c=$(docker ps --format '{{.Names}}' | grep '^js-mail-migrate-' || true)
  [[ -n "$c" ]] || { ok "Сейчас перенос не идёт."; return 0; }
  # shellcheck disable=SC2086
  docker stop $c >/dev/null && ok "Перенос остановлен. Повторный запуск продолжит с того же места."
}

# ============================================================================
# Обновления
# ============================================================================
# Запоминаем образы работающих контейнеров, чтобы можно было откатиться
save_rollback_images() {
  local id
  id=$(docker inspect -f '{{.Image}}' npm 2>/dev/null || true)
  if [[ -n "$id" ]]; then docker tag "$id" "$ROLLBACK_NPM"; fi
  id=$(docker inspect -f '{{.Image}}' stalwart-mail 2>/dev/null || true)
  if [[ -n "$id" ]]; then docker tag "$id" "$ROLLBACK_STALWART"; fi
  date +%s >"$BASE_DIR/rollback-ts"
}

# rollback_service npm|stalwart — вернуть образ, сохранённый перед обновлением
rollback_service() {
  local svc="$1" saved image dir
  case "$svc" in
    npm)      saved="$ROLLBACK_NPM"; image="$NPM_IMAGE"; dir="$NPM_DIR" ;;
    stalwart) saved="$ROLLBACK_STALWART"; image="$STALWART_IMAGE"; dir="$STALWART_DIR" ;;
  esac
  docker image inspect "$saved" >/dev/null 2>&1 || { warn "Нет сохранённой версии $svc для отката."; return 1; }
  docker tag "$saved" "$image"
  compose "$dir" up -d --pull never --force-recreate
}

# update_service npm|stalwart — обновить, проверить и при сбое откатить
update_service() {
  local svc="$1" dir before after
  case "$svc" in
    npm) dir="$NPM_DIR" ;;
    stalwart) dir="$STALWART_DIR" ;;
  esac
  before=$(docker inspect -f '{{.Image}}' "$([[ $svc == npm ]] && echo npm || echo stalwart-mail)" 2>/dev/null || true)
  compose "$dir" pull
  compose "$dir" up -d
  after=$(docker inspect -f '{{.Image}}' "$([[ $svc == npm ]] && echo npm || echo stalwart-mail)" 2>/dev/null || true)
  if [[ "$before" == "$after" ]]; then
    ok "$svc: уже последняя версия."
    return 0
  fi
  if { [[ $svc == npm ]] && npm_wait soft; } || { [[ $svc == stalwart ]] && stalwart_wait soft; }; then
    ok "$svc обновлён."
    return 0
  fi
  err "$svc не запустился после обновления — откатываю на прежнюю версию."
  if rollback_service "$svc"; then
    notify "$(mx_msg "⚠️" "Обновление не удалось — откат выполнен" "📦 Сервис: <b>$(h "$svc")</b>" "↩️ Работает прежняя версия")"
  else
    notify "$(mx_msg "🚨" "Сервис не запускается!" "📦 $(h "$svc") не стартовал после обновления, откат тоже не удался." "🩺 Проверьте: <code>js-mail health</code>")"
  fi
  return 1
}

do_update() (
  [[ -f "$NPM_DIR/compose.yaml" && -f "$STALWART_DIR/compose.yaml" ]] || die "Сначала выполните установку."
  # Свежий бэкап перед обновлением: если что-то пойдёт не так, есть к чему вернуться
  if [[ "${1:-}" == "--no-backup" ]]; then UPDATE_NO_BACKUP=1; fi
  local nsteps=10
  if s3_configured && [[ "${UPDATE_NO_BACKUP:-0}" != "1" ]]; then nsteps=11; fi
  steps_begin "$nsteps"
  if s3_configured && [[ "${UPDATE_NO_BACKUP:-0}" != "1" ]]; then
    step "💾 Бэкап перед обновлением"
    if ! do_backup; then
      warn "Бэкап перед обновлением не выполнен."
      if has_tty && confirm "Обновлять без свежего бэкапа?"; then
        warn "Продолжаю без бэкапа."
      else
        die "Обновление отменено. Обновить без бэкапа: js-mail update --no-backup"
      fi
    fi
  elif ! s3_configured; then
    note "Бэкапы не настроены — обновление идёт без страховочной копии (настроить: js-mail backup-setup)."
  fi
  acquire_lock
  local failed=0
  install_ru_ca
  step "🛡️  Защита и настройки"
  setup_docker_firewall
  setup_journald
  # Переход на закреплённую ветку NPM 2.x и прочие изменения compose
  write_npm_compose 0
  write_stalwart_compose ""
  save_rollback_images
  step "🔀 Nginx Proxy Manager"
  update_service npm || failed=1
  step "📮 Stalwart"
  update_service stalwart || failed=1
  # Compose не пересоздаёт контейнер из-за смены псевдонимов сети — проверяем сами
  if container_running stalwart-mail && ! grep -qwF "$MAIL_HOSTNAME" < <(docker inspect stalwart-mail \
      -f '{{range .NetworkSettings.Networks}}{{range .Aliases}}{{.}} {{end}}{{end}}' 2>/dev/null); then
    compose "$STALWART_DIR" up -d --force-recreate
    stalwart_wait soft || true
  fi
  if container_running stalwart-mail && st_has_auth; then
    st_ensure_api_key || true
    st_configure || true
  fi
  step "🧰 Служебные образы"
  docker pull -q "$STALWART_CLI_IMAGE" >/dev/null || warn "Не удалось обновить stalwart-cli."
  step "☁️  Nextcloud AIO"
  if aio_deployed; then
    aio_script --env AUTOMATIC_UPDATES=1 \
      || warn "AIO обновляется сам или вернул ошибку — проверьте https://$(public_ip):8080"
  elif [[ -f "$AIO_DIR/compose.yaml" ]]; then
    write_aio_compose
    compose "$AIO_DIR" pull
    compose "$AIO_DIR" up -d
  fi
  step "🔐 Сертификаты"
  npm_wait soft || true
  do_sync_certs
  step "✉️  Веб-почта и защита Nextcloud"
  if [[ -f "$AIO_READY_FLAG" ]]; then
    nc_webmail_setup || true
    setup_nextcloud_fail2ban || true
  else
    aio_post_deploy || true
  fi
  setup_cron_jobs
  step "🧹 Очистка неиспользуемых образов"
  # Метка от версий js-mail до 1.1 (теперь NPM закреплён на ветке 2.x)
  if [[ "$NPM_IMAGE" != "jc21/nginx-proxy-manager:latest" ]]; then
    docker image rm jc21/nginx-proxy-manager:latest >/dev/null 2>&1 || true
  fi
  docker image prune -f
  refresh_container_updates || true
  if [[ $failed -eq 0 ]]; then
    date +%s >"$BASE_DIR/last-update" 2>/dev/null || true
    steps_end "Обновление завершено"
    note "Откатиться можно командой: js-mail rollback"
    notify_info "$(mx_msg "🔄" "Контейнеры обновлены" "📦 Stalwart, Nginx Proxy Manager, Nextcloud AIO" "↩️ Откатить: <code>js-mail rollback</code>")"
  else
    warn "Часть сервисов не обновилась и была возвращена на прежнюю версию."
    exit 1
  fi
)

do_rollback() (
  acquire_lock
  local ts
  [[ -r "$BASE_DIR/rollback-ts" ]] || die "Обновлений через js-mail ещё не было — откатываться не к чему."
  ts=$(<"$BASE_DIR/rollback-ts")
  warn "NPM и Stalwart будут возвращены к версиям до обновления от $(date -d "@$ts" '+%d.%m.%Y %H:%M')."
  warn "Данные не меняются; при следующем «js-mail update» версии снова обновятся."
  if [[ "${ASSUME_YES:-0}" != "1" ]]; then
    confirm "Выполнить откат?" || die "Отменено."
  fi
  rollback_service npm && npm_wait soft && ok "NPM возвращён к прежней версии."
  rollback_service stalwart && stalwart_wait soft && ok "Stalwart возвращён к прежней версии."
  notify "$(mx_msg "↩️" "Откат выполнен" "📦 NPM и Stalwart возвращены к прежним версиям")"
)

do_uninstall() (
  require_root
  local mode answer
  cat <<EOF

🗑  Удаление js-mail
  1) Удалить контейнеры и служебные файлы, СОХРАНИТЬ данные
     (почта, файлы Nextcloud, настройки остаются в /opt и томах Docker — можно установить заново)
  2) Удалить ВСЁ, включая почту, файлы Nextcloud и сертификаты (необратимо!)
  0) Отмена
EOF
  mode="${UNINSTALL_MODE:-}"
  [[ -n "$mode" ]] || ask mode "Выбор" "0"
  case "$mode" in
    1) ;;
    2) danger "ПОЛНОЕ УДАЛЕНИЕ" \
         "Безвозвратно удалятся:" \
         "• все письма, календари и контакты" \
         "• все файлы и база Nextcloud" \
         "• сертификаты, настройки и ключи DKIM" \
         "Бэкапы в S3 останутся — из них можно восстановиться."
       if [[ "${ASSUME_YES:-0}" != "1" ]]; then
         ask answer "Для подтверждения введите почтовый домен ($MAIL_DOMAIN)"
         [[ -n "$MAIL_DOMAIN" && "$answer" == "$MAIL_DOMAIN" ]] || die "Отменено."
       fi ;;
    *) die "Отменено." ;;
  esac
  acquire_lock

  step "Остановка и удаление контейнеров"
  local -a children=()
  if [[ -f "$NPM_DIR/compose.yaml" ]]; then compose "$NPM_DIR" down || true; fi
  if [[ -f "$STALWART_DIR/compose.yaml" ]]; then compose "$STALWART_DIR" down || true; fi
  if [[ -f "$AIO_DIR/compose.yaml" ]]; then compose "$AIO_DIR" down || true; fi
  mapfile -t children < <(docker ps -a --format '{{.Names}}' 2>/dev/null | grep '^nextcloud-aio-' || true)
  if [[ ${#children[@]} -gt 0 ]]; then docker rm -f "${children[@]}" >/dev/null; fi
  docker rm -f "$HOOK_NAME" >/dev/null 2>&1 || true

  step "Удаление заданий и служб"
  rm -f /etc/cron.d/js-mail /etc/cron.d/js-mail-backup /etc/cron.d/js-mail-autoupdate /etc/logrotate.d/js-mail
  systemctl disable --now js-mail-docker-fw.service js-mail-bot.service js-mail-web.path >/dev/null 2>&1 || true
  rm -f "$FW_UNIT" "$FW_SCRIPT" "$BOT_UNIT" "$WEB_SVC" "$WEB_PATHU"
  systemctl daemon-reload || true

  if [[ "$mode" == "2" ]]; then
    step "Удаление данных"
    local v
    for v in $(docker volume ls -q --filter name=nextcloud_aio 2>/dev/null); do docker volume rm -f "$v" >/dev/null || true; done
    rm -rf "$NPM_DIR" "$STALWART_DIR" "$AIO_DIR" "$RESTIC_CACHE"
    docker network rm proxy-net nextcloud-aio >/dev/null 2>&1 || true
    docker rmi "$NPM_IMAGE" "$STALWART_IMAGE" "$STALWART_CLI_IMAGE" "$AIO_IMAGE" "$IMAPSYNC_IMAGE" \
      "$ROLLBACK_NPM" "$ROLLBACK_STALWART" >/dev/null 2>&1 || true
    rm -rf "$BASE_DIR"
    rm -f "$LINK_PATH"
    ok "js-mail и все его данные удалены."
  else
    rm -f "$LINK_PATH"
    ok "Контейнеры удалены, данные сохранены в $NPM_DIR, $STALWART_DIR, $BASE_DIR и томах nextcloud_aio_*."
    note "Чтобы вернуть всё как было: sudo bash $SELF_PATH install"
  fi
  note "Docker, UFW, Fail2ban и системные настройки оставлены как есть."
  note "Бэкапы в S3 не тронуты."
)

# ----------------------------------------------------------------------------
# Автообновление: JS Mail — каждую ночь, контейнеры — по воскресеньям (с бэкапом)
# ----------------------------------------------------------------------------
AUTOUPDATE_FILE="$BASE_DIR/autoupdate"
AUTOUPDATE_CRON="/etc/cron.d/js-mail-autoupdate"
AUTOUPDATE_LOG="/var/log/js-mail-autoupdate.log"

# Нужна ли перезагрузка (новое ядро или флаг Debian); печатает причину
reboot_needed() {
  local run newest
  run=$(uname -r)
  newest=$(find /boot -maxdepth 1 -name 'vmlinuz-*' -printf '%f\n' 2>/dev/null | sed 's/^vmlinuz-//' | sort -V | tail -n 1)
  if [[ -n "$newest" && "$newest" != "$run" ]]; then
    printf 'новое ядро %s (работает %s)' "$newest" "$run"
    return 0
  fi
  if [[ -f /run/reboot-required ]]; then printf 'обновления системы'; return 0; fi
  return 1
}

reboot_busy() { pgrep -x restic >/dev/null 2>&1 || pgrep -f 'migrate-run' >/dev/null 2>&1; }

do_reboot() (
  local why=""
  if why=$(reboot_needed); then warn "Нужна перезагрузка: $why"; else log "Перезагрузка сейчас не требуется."; fi
  if reboot_busy; then warn "Сейчас идёт бэкап или перенос почты — лучше дождаться окончания."; fi
  if [[ "${1:-}" != "--yes" ]]; then
    has_tty || die "Подтвердите: js-mail reboot --yes"
    confirm "Перезагрузить сервер сейчас? Почта и сайты будут недоступны 1–3 минуты" || { log "Отменено."; return 0; }
  fi
  date +%s >"$BASE_DIR/reboot-planned"
  notify "$(mx_msg "🔁" "Сервер перезагружается" "🧩 $(h "${why:-по команде администратора}")")"
  log "Перезагрузка… Подключитесь снова через 1–3 минуты; когда сервер поднимется, придёт сообщение в MAX."
  sync
  systemctl reboot
)

# Ночная перезагрузка, если её требуют обновления Debian (включается: autoupdate reboot on)
autoupdate_reboot() {
  local why
  autoupdate_has reboot || return 0
  why=$(reboot_needed) || { log "Перезагрузка не требуется."; return 0; }
  if reboot_busy; then log "Перезагрузка отложена до следующей ночи: идёт бэкап или перенос почты."; return 0; fi
  log "Перезагрузка: $why"
  date +%s >"$BASE_DIR/reboot-planned"
  notify "$(mx_msg "🔁" "Плановая перезагрузка сервера" "🧩 Причина: $(h "$why")" "⏱ Почта и сайты недоступны 1–3 минуты; письма за это время отправители доставят повторно.")"
  sync
  systemctl reboot
}

# Сообщение в MAX после перезагрузки сервера: плановой или нет (питание, сбой)
BOOT_STATE="$BASE_DIR/last-boot"
boot_check() {
  local n="$1" bt prev=0 planned=0 l
  bt=$(awk '$1 == "btime" { print $2 }' /proc/stat 2>/dev/null)
  [[ "$bt" =~ ^[0-9]+$ ]] || return 0
  [[ -r "$BOOT_STATE" ]] && prev=$(<"$BOOT_STATE")
  [[ "$prev" =~ ^[0-9]+$ ]] || prev=0
  echo "$bt" >"$BOOT_STATE"
  (( prev > 0 && (bt - prev > 120 || prev - bt > 120) )) || return 0
  [[ -f "$BASE_DIR/reboot-planned" ]] && planned=1
  rm -f "$BASE_DIR/reboot-planned"
  if (( n == 0 )); then l="✅ Все службы работают"; else l="⚠️ Проблем: $n — подробно: <code>js-mail health</code>"; fi
  if (( planned )); then
    max_info "$(mx_msg "🔁" "Сервер перезагружен" "🧩 Ядро: $(h "$(uname -r)")" "$l")" || true
  else
    max_send "$(mx_msg "⚡" "Сервер был перезапущен" "🕒 Включился: $(date -d "@$bt" '+%d.%m %H:%M')" \
      "Перезапуск не через JS Mail: отключение питания, сбой или перезагрузка вручную." "$l")" || true
  fi
}

autoupdate_has() { [[ -r "$AUTOUPDATE_FILE" ]] && grep -qw "$1" "$AUTOUPDATE_FILE"; }

# Какие из слов уже включены (через пробел, с пробелом впереди)
au_keep() { local w out=""; for w in "$@"; do if autoupdate_has "$w"; then out+=" $w"; fi; done; printf '%s' "$out"; }

autoupdate_write() {
  local what="$1"
  what="${what# }"
  if [[ -z "$what" ]]; then
    rm -f "$AUTOUPDATE_FILE" "$AUTOUPDATE_CRON"
    return 0
  fi
  printf '%s\n' "$what" >"$AUTOUPDATE_FILE"
  printf '%s\n' "SHELL=/bin/bash" "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
    "30 4 * * * root $LINK_PATH autoupdate run >> $AUTOUPDATE_LOG 2>&1" >"$AUTOUPDATE_CRON"
  chmod 644 "$AUTOUPDATE_CRON"
}

autoupdate_status() {
  if autoupdate_has script; then
    ok "JS Mail обновляется автоматически каждую ночь в 04:30."
  else
    kv "🤖" "JS Mail" "обновляется вручную (пункт 14)"
  fi
  if autoupdate_has containers; then
    ok "Контейнеры обновляются по воскресеньям в 04:30: сначала бэкап, при сбое — автооткат."
  else
    kv "📦" "Контейнеры" "обновляются вручную (пункт 13)"
  fi
  if autoupdate_has reboot; then
    ok "Сервер сам перезагружается ночью, когда этого требуют обновления Debian (новое ядро)."
  else
    kv "🔁" "Перезагрузка" "вручную: js-mail reboot (когда нужна — сообщит проверка здоровья)"
  fi
  note "О каждом автообновлении приходит сообщение в MAX. Журнал: $AUTOUPDATE_LOG"
}

do_autoupdate() (
  local sub="${1:-status}" arg="${2:-}"
  case "$sub" in
    on)
      autoupdate_write "script$(au_keep containers reboot)"
      ok "Автообновление JS Mail включено: каждую ночь в 04:30, о новой версии — сообщение в MAX."
      note "Почту и данные обновление скрипта не трогает. Вернуть прежнюю версию: cp $SELF_PATH.bak $SELF_PATH" ;;
    containers)
      case "$arg" in
        on)
          s3_configured || die "Сначала настройте бэкапы в S3 (js-mail backup-setup): перед обновлением контейнеров делается бэкап."
          autoupdate_write "script containers$(au_keep reboot)"
          ok "Включено: JS Mail — каждую ночь, контейнеры — по воскресеньям в 04:30 (бэкап → обновление → автооткат при сбое)." ;;
        off)
          autoupdate_write "$(au_keep script reboot)"
          ok "Автообновление контейнеров выключено." ;;
        *) die "Использование: js-mail autoupdate containers on|off" ;;
      esac ;;
    reboot)
      case "$arg" in
        on)
          autoupdate_write "$(au_keep script containers) reboot"
          ok "Включено: если обновления Debian требуют перезагрузки, сервер перезагрузится сам в 04:30."
          note "Перед перезагрузкой и после неё придёт сообщение в MAX. Во время бэкапа или переноса почты — откладывается." ;;
        off)
          autoupdate_write "$(au_keep script containers)"
          ok "Автоперезагрузка выключена: о необходимости перезагрузки сообщит проверка здоровья." ;;
        *) die "Использование: js-mail autoupdate reboot on|off" ;;
      esac ;;
    off)
      autoupdate_write ""
      ok "Автообновление выключено: о новых версиях по-прежнему придёт сообщение в MAX." ;;
    status) hdr "🤖 АВТООБНОВЛЕНИЕ"; autoupdate_status ;;
    run) autoupdate_run; autoupdate_reboot ;;
    containers-run) autoupdate_containers; autoupdate_reboot ;;
    *) die "Использование: js-mail autoupdate on|off|status | containers on|off | reboot on|off" ;;
  esac
)

# Ночной запуск из cron
autoupdate_run() {
  local oldv="$JS_VERSION" newv tmp chl lines l
  printf '\n===== %s автообновление (JS Mail %s) =====\n' "$(date -Is)" "$oldv"
  if autoupdate_has script; then
    tmp=$(mktemp); chl=$(mktemp)
    if download_script "$tmp"; then
      newv=$(sed -n 's/^JS_VERSION="\([0-9][0-9.]*\)".*/\1/p' "$tmp" | head -n 1)
      if [[ -n "$newv" ]] && version_gt "$newv" "$oldv"; then
        lines=""
        if [[ "$DL_URL" == */install.sh ]] && curl -fsSL -m 20 "${DL_URL%/*}/CHANGELOG.md" -o "$chl" 2>/dev/null; then
          lines=$(changelog_since "$oldv" "$chl" | grep '^- ' | head -n 10 | sed -e 's/`//g' -e 's/^- //')
        fi
        if ASSUME_YES=1 do_self_update; then
          echo "$newv" >"$BASE_DIR/latest-notified"
          local -a L=("🏷️ <b>$oldv → $newv</b>")
          if [[ -n "$lines" ]]; then
            L+=("" "<b>Что нового:</b>")
            while IFS= read -r l; do L+=("• $(h "$l")"); done <<<"$lines"
          fi
          L+=("" "↩️ Вернуть прежнюю: <code>cp $SELF_PATH.bak $SELF_PATH</code>")
          notify_info "$(mx_msg "🤖" "JS Mail обновлён автоматически" "${L[@]}")" "" full
        else
          notify "$(mx_msg "⚠️" "Автообновление JS Mail не удалось" "🏷️ $oldv → $newv" "📄 <code>$AUTOUPDATE_LOG</code>")"
        fi
      else
        log "JS Mail $oldv — последняя версия."
      fi
    fi
    rm -f "$tmp" "$chl"
  fi
  # Контейнеры — по воскресеньям, уже новой версией скрипта
  if autoupdate_has containers && [[ "$(date +%u)" == "7" ]]; then
    exec "$SELF_PATH" autoupdate containers-run
  fi
}

autoupdate_containers() {
  local cu
  if ! s3_configured; then
    notify "$(mx_msg "⚠️" "Автообновление контейнеров пропущено" "💾 Бэкапы в S3 не настроены, а без бэкапа обновлять опасно." "⚙️ Настроить: <code>js-mail backup-setup</code>")"
    return 0
  fi
  refresh_container_updates || true
  cu=$(container_updates)
  if [[ -z "$cu" ]]; then log "Контейнеры: обновлений нет."; return 0; fi
  log "Контейнеры: есть обновления ($cu) — бэкап и обновление."
  # do_update сам делает бэкап, отменяется при его сбое и сообщает итог в MAX
  if ! do_update; then
    notify "$(mx_msg "⚠️" "Автообновление контейнеров не выполнено" "📦 $(h "${cu//,/, }")" "📄 <code>$AUTOUPDATE_LOG</code>" "🩺 Проверьте: <code>js-mail health</code>")"
  fi
}

autoupdate_submenu() {
  local c
  SUBMENU_BACK=0
  printf '\n🤖 Автообновление\n'
  autoupdate_status
  printf '\n  1) ✅ Обновлять JS Mail автоматически (каждую ночь)\n'
  printf '  2) 📦 Ещё и контейнеры по воскресеньям (бэкап → обновление → откат при сбое)\n'
  printf '  3) ⏸️  Контейнеры — снова вручную\n'
  printf '  4) 🔁 Перезагружать сервер ночью, когда нужно (новое ядро)\n'
  printf '  5) ⏸️  Перезагрузка — только вручную\n'
  printf '  6) 🔁 Перезагрузить сервер сейчас\n'
  printf '  7) ⛔ Выключить автообновление полностью\n  0) ↩️  Назад\n'
  read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
  case "$c" in
    1) run_action do_autoupdate on ;;
    2) run_action do_autoupdate containers on ;;
    3) run_action do_autoupdate containers off ;;
    4) run_action do_autoupdate reboot on ;;
    5) run_action do_autoupdate reboot off ;;
    6) run_action do_reboot ;;
    7) run_action do_autoupdate off ;;
    *) SUBMENU_BACK=1 ;;
  esac
}

# changelog_since ВЕРСИЯ ФАЙЛ — разделы «## X.Y.Z» CHANGELOG.md новее указанной версии
changelog_since() {
  awk -v cur="$1" '
    function newer(a, b,   x, y, i, n) {
      n = split(a, x, "."); split(b, y, ".")
      for (i = 1; i <= 3; i++) { if ((x[i] + 0) > (y[i] + 0)) return 1; if ((x[i] + 0) < (y[i] + 0)) return 0 }
      return 0
    }
    /^## / { show = newer($2, cur) }
    /^# / { next }
    show' "$2"
}

do_self_update() (
  local tmp chl newv
  tmp=$(mktemp)
  chl=$(mktemp)
  trap 'rm -f "$tmp" "$chl"' EXIT
  download_script "$tmp" || die "Обновление отменено."
  if cmp -s "$tmp" "$SELF_PATH"; then
    ok "У вас уже последняя версия ($JS_VERSION)."
    exit 0
  fi
  newv=$(sed -n 's/^JS_VERSION="\([0-9][0-9.]*\)".*/\1/p' "$tmp" | head -n 1)
  # Что нового: CHANGELOG.md из того же коммита, что и скачанный скрипт
  if [[ "$DL_URL" == */install.sh ]] && curl -fsSL -m 20 "${DL_URL%/*}/CHANGELOG.md" -o "$chl" 2>/dev/null \
      && [[ -n "$(changelog_since "$JS_VERSION" "$chl")" ]]; then
    hdr "🆕 ЧТО НОВОГО: $JS_VERSION → ${newv:-?}"
    changelog_since "$JS_VERSION" "$chl" | sed -e 's/^## \(.*\)/\n   ▶ \1/' -e '/^$/d' -e 's/`//g' -e 's/^- /     • /' -e 's/^  - /       – /'
    printf '\n'
  else
    log "Доступна версия ${newv:-?} (у вас $JS_VERSION)."
  fi
  if has_tty && [[ "${ASSUME_YES:-0}" != "1" ]]; then
    confirm "Обновить js-mail до ${newv:-новой версии}?" || { log "Отменено."; exit 0; }
  fi
  if [[ -f "$SELF_PATH" ]]; then cp -p "$SELF_PATH" "$SELF_PATH.bak"; fi
  install -m 755 "$tmp" "$SELF_PATH.new"
  mv -f "$SELF_PATH.new" "$SELF_PATH"
  ln -sfn "$SELF_PATH" "$LINK_PATH"
  if [[ -n "$newv" ]]; then printf '%s %s\n' "$(date +%s)" "$newv" >"$LATEST_STATE"; fi
  ok "js-mail обновлён до версии ${newv:-?}. Прежняя версия: $SELF_PATH.bak"
  # Новая версия донастраивает сервер (cron, служба бота) и перезапускает бота с новым кодом
  "$SELF_PATH" post-update >/dev/null 2>&1 || warn "Не удалось обновить задания cron и службу бота: js-mail install"
  if [[ -z "${INVOCATION_ID:-}" ]] && bot_active; then systemctl restart js-mail-bot 2>/dev/null || true; fi
)

# ============================================================================
# Nextcloud: веб-почта и действия после первого запуска
# ============================================================================
nc_occ() { docker exec --user www-data nextcloud-aio-nextcloud php occ "$@"; }

# Nextcloud развёрнут через мастер AIO и установлен
nc_ready() {
  command -v docker >/dev/null 2>&1 && container_running nextcloud-aio-nextcloud || return 1
  nc_occ status --output=json 2>/dev/null | jq -e '.installed == true' >/dev/null 2>&1
}

# Приложение «Почта» и автоподключение ящиков: пользователь Nextcloud с email
# name@домен видит свой ящик, если пароль в Nextcloud совпадает с паролем ящика.
nc_webmail_setup() {
  if ! nc_ready; then
    log "Nextcloud ещё не запущен — веб-почта подключится автоматически после его запуска."
    return 0
  fi
  local list d id args
  if ! nc_occ app:list --output=json 2>/dev/null | jq -e '.enabled.mail' >/dev/null 2>&1; then
    if nc_occ app:install mail >/dev/null 2>&1 || nc_occ app:enable mail >/dev/null 2>&1; then
      ok "Nextcloud: установлено приложение «Почта»."
    else
      warn "Nextcloud: не удалось установить приложение «Почта» (нет доступа к магазину приложений?)."
      return 1
    fi
  fi
  list=$(nc_occ mail:provisioning:list --json 2>/dev/null || true)
  jq -e 'type == "array"' >/dev/null 2>&1 <<<"$list" || list='[]'
  while read -r d; do
    [[ -n "$d" ]] || continue
    args=(--email-template='%EMAIL%'
      --imap-user='%EMAIL%' --imap-host="$MAIL_HOSTNAME" --imap-port=993 --imap-ssl-mode=ssl
      --smtp-user='%EMAIL%' --smtp-host="$MAIL_HOSTNAME" --smtp-port=465 --smtp-ssl-mode=ssl
      --sieve-user='%EMAIL%' --sieve-host="$MAIL_HOSTNAME" --sieve-port=4190 --sieve-ssl-mode=tls
      --no-master-password)
    id=$(jq -r --arg d "$d" '.[] | select(.provisioningDomain == $d) | .id' <<<"$list" | head -n 1)
    if [[ -z "$id" ]]; then
      if nc_occ mail:provisioning:create --provisioning-domain="$d" "${args[@]}" >/dev/null 2>&1; then
        ok "Nextcloud: веб-почта для @$d подключена."
      else
        warn "Nextcloud: не удалось настроить веб-почту для @$d."
      fi
    else
      nc_occ mail:provisioning:update "$id" "${args[@]}" >/dev/null 2>&1 || true
    fi
  done < <(mail_domains)
  # Настройки для доменов, которых больше нет
  while read -r id; do
    [[ -n "$id" ]] && nc_occ mail:provisioning:delete "$id" --force >/dev/null 2>&1 || true
  done < <(jq -r --arg l " $(mail_domains | tr '\n' ' ') " \
    '.[] | .provisioningDomain as $p | select(($l | contains(" " + $p + " ")) | not) | .id' <<<"$list" 2>/dev/null)
}

do_webmail() (
  [[ -n "$MAIL_DOMAIN" ]] || die "Сначала выполните установку."
  nc_webmail_setup
  if nc_ready; then
    note "Как пользоваться: пользователю Nextcloud укажите email вида имя@${MAIL_DOMAIN}"
    note "(«Пользователи» → email) и тот же пароль, что у почтового ящика. Ящик появится"
    note "в приложении «Почта» при следующем входе в Nextcloud."
  fi
)

AIO_READY_FLAG="$BASE_DIR/aio-ready"

# Порты, открытые снаружи к контейнерам: после запуска Nextcloud мастер AIO (8080)
# доступен только из локальной сети и через SSH-туннель
public_tcp_ports() {
  local p out=""
  for p in $PUBLIC_CONTAINER_PORTS; do
    if [[ "$p" == "8080" && -f "$AIO_READY_FLAG" ]]; then continue; fi
    out+="$p "
  done
  printf '%s' "${out% }"
}

# Однократно после того, как Nextcloud запущен в мастере AIO
aio_post_deploy() {
  [[ -f "$AIO_READY_FLAG" ]] && return 0
  nc_ready || return 0
  log "Nextcloud запущен — завершаю настройку."
  nc_webmail_setup || true
  touch "$AIO_READY_FLAG"
  setup_nextcloud_fail2ban || true
  ufw delete allow 8080/tcp >/dev/null 2>&1 || true
  setup_docker_firewall >/dev/null 2>&1 || warn "Не удалось обновить правила портов Docker."
  ok "Мастер AIO (порт 8080) закрыт из интернета; он доступен из локальной сети и через SSH-туннель."
  notify_info "$(mx_msg "☁️" "Nextcloud запущен" "🌐 $(h "https://$NC_DOMAIN")" "✉️ Веб-почта подключена" "🔒 Мастер AIO закрыт из интернета")" "" full
}

# ============================================================================
# Fail2ban для Nextcloud и защита почты от подбора паролей
# ============================================================================
NC_LOG="/var/lib/docker/volumes/nextcloud_aio_nextcloud_data/_data/nextcloud.log"

# Неудачные входы в Nextcloud → бан в цепочке DOCKER-USER (трафик идёт в контейнер NPM,
# поэтому обычный бан в INPUT не сработал бы)
setup_nextcloud_fail2ban() {
  [[ -f "$NC_LOG" ]] || return 0
  cat >/etc/fail2ban/filter.d/js-mail-nextcloud.conf <<'EOF'
# Создано js-mail
[Definition]
_groupsre = (?:(?:,?\s*"\w+":(?:"[^"]+"|\w+))*)
failregex = ^\{%(_groupsre)s,?\s*"remoteAddr":"<HOST>"%(_groupsre)s,?\s*"message":"Login failed:
            ^\{%(_groupsre)s,?\s*"remoteAddr":"<HOST>"%(_groupsre)s,?\s*"message":"Two-factor challenge failed:
            ^\{%(_groupsre)s,?\s*"remoteAddr":"<HOST>"%(_groupsre)s,?\s*"message":"Trusted domain error.
datepattern = ,?\s*"time"\s*:\s*"%%Y-%%m-%%d[T ]%%H:%%M:%%S(%%z)?"
EOF
  cat >/etc/fail2ban/jail.d/js-mail-nextcloud.local <<EOF
# Создано js-mail
[js-mail-nextcloud]
enabled  = true
backend  = auto
logpath  = $NC_LOG
filter   = js-mail-nextcloud
maxretry = 5
findtime = 1h
bantime  = 1d
ignoreip = 127.0.0.0/8 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16
banaction = iptables-multiport
chain    = DOCKER-USER
port     = 80,443
protocol = tcp
EOF
  chmod 644 /etc/fail2ban/filter.d/js-mail-nextcloud.conf /etc/fail2ban/jail.d/js-mail-nextcloud.local
  if systemctl restart fail2ban; then
    ok "Fail2ban: защита входа в Nextcloud включена (5 ошибок за час → бан на сутки)."
  else
    warn "Fail2ban не перезапустился с правилом для Nextcloud — правило отключено."
    rm -f /etc/fail2ban/jail.d/js-mail-nextcloud.local
    systemctl restart fail2ban || true
  fi
}

# Встроенная защита Stalwart: бан IP после неудачных входов в IMAP/SMTP/админку
st_security() {
  local net ips
  st_cli update security \
    --field 'authBanRate={"count":15,"period":3600000}' --field authBanPeriod=86400000 \
    --field scanBanPeriod=604800000 --field abuseBanPeriod=86400000 >/dev/null 2>&1 \
    || { warn "Stalwart: не удалось настроить защиту от подбора паролей."; return 0; }
  # Локальная сеть и сети Docker никогда не банятся (иначе за роутером можно забанить всю сеть)
  ips=$(st_cli query allowedip --fields address --json 2>/dev/null || true)
  for net in 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16; do
    if ! grep -qF "\"$net\"" <<<"$ips"; then
      st_cli create allowedip --field address="$net" --field 'reason=js-mail: local network' >/dev/null 2>&1 || true
    fi
  done
}

# Снять блокировку IP: в Stalwart и в Fail2ban
do_unban() (
  local ip="${1:-}" ids jail found=0
  if [[ -z "$ip" ]]; then
    if container_running stalwart-mail && st_has_auth; then
      log "Заблокированные Stalwart адреса:"
      st_cli query blockedip --fields address,reason,expiresAt --json 2>/dev/null \
        | jq -r '"  \(.address)  \(.reason // "")  до \(.expiresAt // "бессрочно")"' || true
    fi
    for jail in $(fail2ban-client status 2>/dev/null | sed -n 's/.*Jail list:[[:space:]]*//p' | tr ',' ' '); do
      log "Fail2ban, $jail: $(fail2ban-client status "$jail" 2>/dev/null | sed -n 's/.*Banned IP list:[[:space:]]*//p')"
    done
    has_tty || { note "Разблокировать: js-mail unban <IP>"; return 0; }
    ask ip "IP для разблокировки (Enter — отмена)" ""
    [[ -n "$ip" ]] || return 0
  fi
  if container_running stalwart-mail && st_has_auth; then
    ids=$(st_cli query blockedip --fields id,address --json 2>/dev/null \
      | jq -r --arg ip "$ip" 'select(.address == $ip or (.address | startswith($ip + "/"))) | .id' | paste -sd, - || true)
    if [[ -n "$ids" ]] && st_cli delete blockedip --ids "$ids" >/dev/null 2>&1; then
      ok "Stalwart: $ip разблокирован."; found=1
    fi
  fi
  for jail in $(fail2ban-client status 2>/dev/null | sed -n 's/.*Jail list:[[:space:]]*//p' | tr ',' ' '); do
    if grep -qwF "$ip" < <(fail2ban-client status "$jail" 2>/dev/null | sed -n 's/.*Banned IP list:[[:space:]]*//p') \
       && fail2ban-client set "$jail" unbanip "$ip" >/dev/null 2>&1; then
      ok "Fail2ban ($jail): $ip разблокирован."; found=1
    fi
  done
  [[ $found -eq 1 ]] || warn "$ip нигде не заблокирован."
)

# ============================================================================
# Почтовые домены
# ============================================================================
domain_list() {
  local d id n role
  hdr "🌐 ПОЧТОВЫЕ ДОМЕНЫ"
  while read -r d; do
    role="дополнительный"; [[ "$d" == "$MAIL_DOMAIN" ]] && role="основной"
    n="?"
    if container_running stalwart-mail && st_has_auth; then
      id=$(st_domain_id "$d")
      if [[ -n "$id" ]]; then n=$(st_domain_accounts "$id" | grep -c . || true); else n="нет в Stalwart"; fi
    fi
    kv "📮" "$d" "$role · ящиков: $n"
  done < <(mail_domains)
  note "Добавить: js-mail domain add example.org   Удалить: js-mail domain remove example.org"
}

domain_add() {
  local d="${1:-}"
  if [[ -z "$d" ]]; then has_tty || die "Укажите домен: js-mail domain add example.org"; ask d "Новый почтовый домен (то, что после @)"; fi
  d="${d,,}"
  valid_domain "$d" || die "Некорректный домен: $d"
  if is_mail_domain "$d"; then ok "Домен $d уже подключён."; return 0; fi
  container_running stalwart-mail && st_has_auth || die "Stalwart недоступен — сначала js-mail install."
  st_ensure_domain "$d" >/dev/null || die "Не удалось добавить домен в Stalwart."
  EXTRA_DOMAINS="${EXTRA_DOMAINS:+$EXTRA_DOMAINS }$d"
  save_cluster
  if container_running npm && npm_authenticate; then npm_mail_domain_hosts "$d"; fi
  nc_webmail_setup || true
  st_export_dns
  ok "Домен $d добавлен. Внесите DNS-записи из таблицы ниже у регистратора домена $d."
  print_dns_table
}

domain_remove() {
  local d="${1:-}" id acc
  if [[ -z "$d" ]]; then has_tty || die "Укажите домен: js-mail domain remove example.org"; ask d "Какой домен удалить"; fi
  d="${d,,}"
  [[ "$d" != "$MAIL_DOMAIN" ]] || die "$d — основной домен. Он меняется через «js-mail install»."
  is_mail_domain "$d" || die "Домен $d не подключён."
  container_running stalwart-mail && st_has_auth || die "Stalwart недоступен."
  id=$(st_domain_id "$d")
  if [[ -n "$id" ]]; then
    acc=$(st_domain_accounts "$id" | cut -f2 | paste -sd' ' - || true)
    [[ -z "$acc" ]] || die "В домене есть ящики: $acc. Удалите их в админке Stalwart и повторите."
    if [[ "${ASSUME_YES:-0}" != "1" ]]; then
      danger "УДАЛЕНИЕ ДОМЕНА $d" "Удалятся домен и его ключи DKIM: письма с @$d перестанут" \
        "приниматься и подписываться. При повторном добавлении DKIM-записи придётся" "заново внести у регистратора."
      confirm "Удалить домен $d?" || return 0
    fi
    st_delete_domain "$id" || die "Stalwart не удалил домен $d. ${ST_DEL_ERR:-}"
  fi
  EXTRA_DOMAINS=$(for x in $EXTRA_DOMAINS; do [[ "$x" != "$d" ]] && printf '%s ' "$x"; done || true)
  EXTRA_DOMAINS="${EXTRA_DOMAINS% }"
  save_cluster
  if container_running npm && npm_authenticate; then npm_cleanup_domain "$d"; fi
  nc_webmail_setup || true
  rm -f "$DNS_DIR/$d.zone"
  ok "Домен $d удалён. DNS-записи у регистратора можно удалить."
}

do_domain() (
  local sub="${1:-list}"
  case "$sub" in
    list|ls) domain_list ;;
    add)     acquire_lock; domain_add "${2:-}" ;;
    remove|rm|del) acquire_lock; domain_remove "${2:-}" ;;
    *) die "Использование: js-mail domain list | add <домен> | remove <домен>" ;;
  esac
)

domain_submenu() {
  local c d
  SUBMENU_BACK=0
  printf '\n🌐 Почтовые домены\n'
  printf '  1) 📋 Список доменов\n  2) ➕ Добавить домен\n  3) ➖ Удалить домен\n  0) ↩️  Назад\n'
  read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
  case "$c" in
    1) run_action do_domain list ;;
    2) ask d "Новый почтовый домен"; run_action do_domain add "$d" ;;
    3) ask d "Какой домен удалить"; run_action do_domain remove "$d" ;;
    *) SUBMENU_BACK=1 ;;
  esac
}

# ============================================================================
# Еженедельная сводка в MAX
# ============================================================================
# Дней до окончания сертификата почтового сервера
mail_cert_days() {
  local f="$STALWART_DIR/certs/fullchain.pem" end
  [[ -f "$f" ]] || return 0
  end=$(date -d "$(openssl x509 -in "$f" -noout -enddate | cut -d= -f2)" +%s 2>/dev/null) || return 0
  printf '%s' $(( (end - $(date +%s)) / 86400 ))
}

human_bytes() {
  awk -v b="${1:-0}" 'BEGIN { split("Б КБ МБ ГБ ТБ", u, " "); i = 1
    while (b >= 1024 && i < 5) { b /= 1024; i++ } printf (i == 1 ? "%d %s" : "%.1f %s"), b, u[i] }'
}

do_report() (
  set +e
  set +o pipefail
  [[ -n "$MAIL_HOSTNAME" ]] || die "Сначала выполните установку."
  local -a L=()
  local accounts n used top disk mem q days last cts cst blocked probs np newv cu
  if container_running stalwart-mail && st_has_auth; then
    accounts=$(st_cli query account --fields emailAddress,usedDiskQuota --json 2>/dev/null)
    n=$(jq -s 'length' <<<"$accounts" 2>/dev/null)
    used=$(jq -s 'map(.usedDiskQuota // 0) | add // 0' <<<"$accounts" 2>/dev/null)
    q=$(st_cli query queuedmessage --fields id --json 2>/dev/null | grep -c . )
    blocked=$(st_cli query blockedip --fields id --json 2>/dev/null | grep -c . )
    L+=("<b>📮 Почта</b>")
    L+=("Ящиков: <b>${n:-0}</b> · занято $(human_bytes "${used:-0}")")
    top=$(jq -rs 'sort_by(-(.usedDiskQuota // 0)) | .[0:3][] | "\(.emailAddress // "?")\t\(.usedDiskQuota // 0)"' <<<"$accounts" 2>/dev/null)
    while IFS=$'\t' read -r a bb; do
      [[ -n "$a" ]] && L+=("   ▫️ $(h "$a") — $(human_bytes "$bb")")
    done <<<"$top"
    if (( ${q:-0} > 0 )); then L+=("📬 В очереди отправки: <b>$q</b>"); else L+=("📬 Очередь отправки пуста"); fi
    L+=("🛡️ Заблокировано IP: ${blocked:-0}")
    L+=("🌐 Домены: $(h "$(mail_domains | paste -sd' ' -)")")
    L+=("")
    local st_in st_out st_spam st_rej st_from st_top
    if IFS=$'\t' read -r st_in st_out st_spam st_rej st_from st_top < <(mail_stats 168); then
      L+=("<b>📈 Почта за неделю</b>$( [[ -n "$st_from" ]] && printf ' <i>(журнал с %s)</i>' "$st_from")")
      L+=("📥 Принято извне: <b>$st_in</b> · 📤 отправлено: <b>$st_out</b>")
      L+=("🗑️ В «Спам»: <b>$st_spam</b> · ⛔ отклонено: <b>$st_rej</b>")
      [[ -z "$st_top" ]] || L+=("Чаще всего в «Спам»: $(h "$st_top")")
      local sl wfrom
      wfrom=$(date -d '-6 day' +%Y-%m-%d)
      sl=$(spark_line "📥" "$wfrom" 7 in); [[ -z "$sl" ]] || L+=("$sl")
      sl=$(spark_line "📤" "$wfrom" 7 out); [[ -z "$sl" ]] || L+=("$sl")
      [[ -z "$(spark_line x "$wfrom" 7 in)$(spark_line x "$wfrom" 7 out)" ]] || L+=("<i>по дням: $(date -d "$wfrom" +%d.%m) → сегодня</i>")
      L+=("")
    fi
  fi
  disk=$(df -k / | awk 'NR==2{printf "%.0f из %.0f ГБ (%s)", $3/1048576, $2/1048576, $5}')
  mem=$(awk '/^MemAvailable:/{a=$2} /^MemTotal:/{t=$2} END{printf "%d%%", (t-a)*100/t}' /proc/meminfo)
  L+=("<b>🖥 Сервер</b>")
  L+=("💽 Диск: $disk")
  L+=("🧠 Память: $mem")
  L+=("⚙️ Нагрузка: $(cut -d' ' -f1-3 /proc/loadavg) (ядер: $(nproc 2>/dev/null || echo ?))")
  days=$(mail_cert_days)
  if [[ -n "$days" ]]; then
    if (( days < 14 )); then L+=("🔐 Сертификат почты: ⚠️ <b>ещё $days дн.</b>"); else L+=("🔐 Сертификат почты: ещё $days дн."); fi
  fi
  relay_configured && L+=("📤 Исходящая почта через релей $(h "$RELAY_HOST")")
  L+=("")
  L+=("<b>💾 Бэкапы</b>")
  if s3_configured; then
    last=0; [[ -r "$BASE_DIR/last-backup" ]] && last=$(<"$BASE_DIR/last-backup")
    if (( last > 0 )); then L+=("Последний: $(date -d "@$last" '+%d.%m в %H:%M')"); else L+=("⚠️ Бэкапов ещё не было"); fi
    cts=0; cst=""
    [[ -r "$BACKUP_CHECK_STATE" ]] && read -r cts cst <"$BACKUP_CHECK_STATE"
    if [[ "$cst" == "OK" ]]; then
      L+=("Проверка: ✅ $(date -d "@$cts" '+%d.%m')")
    elif [[ -n "$cst" ]]; then
      L+=("Проверка: ❌ $(h "$cst") $(date -d "@$cts" '+%d.%m')")
    fi
  else
    L+=("⚠️ Не настроены — пункт 11 меню")
  fi
  L+=("")
  HEALTH_QUIET=1 do_health >/dev/null 2>&1 || true
  probs=$(grep . "$BASE_DIR/health-problems" 2>/dev/null || true)
  if [[ -n "$probs" ]]; then
    np=$(grep -c . <<<"$probs")
    L+=("<b>⚠️ Проблемы: $np</b>")
    while IFS= read -r a; do L+=("• $(h "$a")"); done < <(head -n 10 <<<"$probs")
  else
    L+=("<b>✅ Проблем не найдено</b>")
  fi
  newv=$(newer_version)
  refresh_container_updates
  cu=$(container_updates)
  if [[ -n "$newv" || -n "$cu" ]]; then
    L+=("")
    L+=("<b>🆕 Обновления</b>")
    [[ -n "$newv" ]] && L+=("JS Mail $newv (у вас $JS_VERSION) — <code>js-mail self-update</code>")
    if [[ -n "$cu" ]]; then
      while IFS= read -r x; do [[ -z "$x" ]] || L+=("📦 $(h "$x")"); done < <(cu_lines)
      L+=("▶️ <code>js-mail update</code>")
    fi
  fi
  local text
  text=$(mx_msg "📊" "Сводка за неделю" "${L[@]}")
  sed -e 's/<[^>]*>//g' -e 's/&lt;/</g; s/&gt;/>/g; s/&amp;/\&/g' <<<"$text"
  if [[ -n "$MAX_BOT_TOKEN" && -n "$MAX_CHAT_ID" ]]; then
    if max_send "$text"; then ok "Сводка отправлена в MAX."; else warn "Не удалось отправить сводку в MAX."; fi
  fi
  return 0
)

# ============================================================================
# Контроль внешнего IP (домашний сервер)
# ============================================================================
LAST_IP_FILE="$BASE_DIR/last-ip"

# Сообщает в MAX, если внешний IP сменился; с настроенным reg.ru сам обновляет A-записи
check_ip_change() {
  local cur prev="" synced="" out
  cur=$(public_ip)
  [[ "$cur" =~ ^[0-9.]+$ ]] || return 0
  [[ -r "$LAST_IP_FILE" ]] && prev=$(<"$LAST_IP_FILE")
  if ddns_configured; then
    [[ -r "$DDNS_STATE" ]] && synced=$(<"$DDNS_STATE")
    if [[ "$synced" != "$cur" ]]; then
      if out=$(ddns_sync "$cur" "${synced:-$prev}" 2>&1); then
        printf '%s\n' "$cur" >"$DDNS_STATE"
        if [[ -n "$prev" && "$prev" != "$cur" ]]; then
          notify "$(mx_msg "🔄" "Сменился внешний IP" "🌍 <code>$prev</code> → <code>$cur</code>" "✅ A-записи в reg.ru обновлены автоматически" "" "Не забудьте:" "• PTR для нового IP — у провайдера" "• hairpin-правило на роутере — <code>js-mail ports</code>")"
        fi
      elif [[ "$prev" != "$cur" ]]; then
        # Об ошибке сообщаем один раз на каждый новый IP; повторная попытка — при следующей проверке
        notify "$(mx_msg "⚠️" "IP сменился, DNS не обновлён" "🌍 <code>${prev:-?}</code> → <code>$cur</code>" "❌ reg.ru: $(h "$(sed 's/\x1b\[[0-9;]*m//g' <<<"$out" | tail -n 3 | tr '\n' ' ')")" "🔁 Повторить: <code>js-mail ddns run</code>")"
      fi
    fi
  elif [[ -n "$prev" && "$prev" != "$cur" ]]; then
    notify "$(mx_msg "🔄" "Сменился внешний IP" "🌍 <code>$prev</code> → <code>$cur</code>" "" "Что сделать:" "• у регистратора A-записи $(h "$NC_DOMAIN"), $(h "$MAIL_HOSTNAME"), $(h "$NPM_DOMAIN") → <code>$cur</code>" "• у провайдера PTR <code>$cur</code> → $(h "$MAIL_HOSTNAME")" "" "🤖 Автоматически для reg.ru: <code>js-mail ddns setup</code>")"
  fi
  printf '%s\n' "$cur" >"$LAST_IP_FILE"
}

# ============================================================================
# Автообновление DNS в reg.ru (REG.API 2) при смене внешнего IP
# ============================================================================
REGRU_API="https://api.reg.ru/api/regru2"

ddns_configured() { [[ -n "$REGRU_USER" && -n "$REGRU_PASS" ]]; }

# regru_api МЕТОД JSON — логин и пароль добавляются сюда и уходят в теле POST-запроса,
# а не в аргументах команды (их не видно в списке процессов)
regru_api() {
  local data
  data=$(jq -c --arg u "$REGRU_USER" --arg p "$REGRU_PASS" '. + {username: $u, password: $p, output_content_type: "plain"}' <<<"$2") || return 1
  printf '%s' "$data" | curl -sS -m 30 -d input_format=json --data-urlencode 'input_data@-' "$REGRU_API/$1"
}

# Текст ошибки REG.API (пусто — успех)
regru_error() {
  jq -r 'if .result != "success" then "\(.error_code // "ERROR"): \(.error_text // "нет ответа")"
         elif (.answer.domains // [] | map(select(.result != "success")) | length) > 0 then
           (.answer.domains[] | select(.result != "success") | "\(.dname): \(.error_code // "") \(.error_text // "")")
         else empty end' <<<"$1" 2>/dev/null || echo "непонятный ответ reg.ru: ${1:0:200}"
}

regru_hint() {
  case "$1" in
    *ACCESS_DENIED_FROM_IP*)
      note "     reg.ru не пускает к API с IP $(public_ip). Личный кабинет reg.ru → «Настройки» → «Настройки API»:"
      note "     добавьте этот IP в «Диапазоны IP-адресов». Если IP домашний и меняется — укажите диапазон"
      note "     провайдера (например, $(public_ip | awk -F. '{print $1"."$2".0.0/16"}')), иначе после смены IP доступ пропадёт." ;;
    *PASSWORD_AUTH_FAILED*|*NO_SUCH_USER*|*INVALID_*AUTH*)
      note "     Неверный логин или пароль. Для API лучше задать «Альтернативный пароль» в «Настройках API»." ;;
    *DOMAIN_NOT_FOUND*|*NO_DOMAIN*|*SERVICE_NOT_FOUND*|*NOT_FOUND*)
      note "     Домен не найден в этом аккаунте reg.ru или его DNS обслуживает не reg.ru (NS не ns1/ns2.reg.ru)." ;;
  esac
}

# Имена, которые должны указывать на сервер
ddns_names() { printf '%s\n' "$NC_DOMAIN" "$MAIL_HOSTNAME" "$NPM_DOMAIN" | awk 'NF && !seen[$0]++'; }

# ddns_sync НОВЫЙ_IP [СТАРЫЙ_IP] — меняет в зонах reg.ru A-записи наших имён и все A-записи
# со старым IP; недостающие A-записи наших имён добавляет
ddns_sync() {
  local ip="$1" old="${2:-}" z n res e actions want failed=0
  local -a zones=()
  [[ "$ip" =~ ^[0-9.]+$ ]] || { err "Не удалось определить внешний IP."; return 1; }
  dns_init
  while read -r n; do
    z=$(dns_zone_of "$n")
    [[ " ${zones[*]} " == *" $z "* ]] || zones+=("$z")
  done < <(ddns_names)
  want=$(ddns_names | jq -R . | jq -sc .)
  for z in "${zones[@]}"; do
    res=$(regru_api zone/get_resource_records "$(jq -cn --arg d "$z" '{domains: [{dname: $d}]}')" 2>&1) || true
    e=$(regru_error "$res")
    if [[ -n "$e" ]]; then err "reg.ru, зона $z: $e"; regru_hint "$e"; failed=1; continue; fi
    actions=$(jq -c --arg ip "$ip" --arg old "$old" --arg z "$z" --argjson want "$want" '
      def fq: if .subname == "@" then $z else .subname + "." + $z end;
      def rel: if . == $z then "@" else rtrimstr("." + $z) end;
      ([.answer.domains[0].rrs[]? | select(.rectype == "A")]) as $a
      | [$a[] | select(.content != $ip and ((($old != "") and .content == $old) or (fq as $f | $want | index($f)) != null))] as $bad
      | [$want[] | select(. == $z or endswith("." + $z)) | rel] as $mine
      | ($bad | map({action: "remove_record", subdomain: .subname, record_type: "A", content: .content}))
        + ((($bad | map(.subname)) + $mine) | unique
           | map(. as $s | select(($a | map(select(.subname == $s and .content == $ip)) | length) == 0))
           | map({action: "add_alias", subdomain: ., ipaddr: $ip}))' <<<"$res") || { err "reg.ru, зона $z: не разобран ответ."; failed=1; continue; }
    if [[ "$actions" == "[]" ]]; then
      ok "reg.ru, $z: A-записи уже указывают на $ip."
      continue
    fi
    res=$(regru_api zone/update_records "$(jq -cn --arg d "$z" --argjson l "$actions" '{domains: [{dname: $d, action_list: $l}]}')" 2>&1) || true
    e=$(regru_error "$res")
    if [[ -z "$e" ]]; then
      e=$(jq -r '.answer.domains[0].action_list[]? | select(.result != "success") | "\(.action): \(.error_text // .error_code // "ошибка")"' <<<"$res" 2>/dev/null || true)
    fi
    if [[ -n "$e" ]]; then err "reg.ru, зона $z: $e"; regru_hint "$e"; failed=1; continue; fi
    n=$(jq -r '[.[] | select(.action == "add_alias") | .subdomain] | join(", ")' <<<"$actions")
    ok "reg.ru, $z: A-записи ($n) → $ip"
  done
  [[ $failed -eq 0 ]]
}

do_ddns() (
  local sub="${1:-status}" ip synced=""
  [[ -n "$MAIL_HOSTNAME" ]] || die "Сначала выполните установку."
  case "$sub" in
    setup)
      hdr "🔄 АВТООБНОВЛЕНИЕ DNS В REG.RU"
      note "При смене внешнего IP js-mail сам поменяет A-записи $(ddns_names | paste -sd' ' -)"
      note "(проверка каждые 30 минут). Нужен доступ к API reg.ru:"
      note " 1. Личный кабинет reg.ru → «Настройки» → «Настройки API»."
      note " 2. Задайте «Альтернативный пароль» — он работает только для API, основной пароль не нужен."
      note " 3. В «Диапазоны IP-адресов» добавьте $(public_ip). Если IP меняется — добавьте диапазон"
      note "    провайдера (например, $(public_ip | awk -F. '{print $1"."$2".0.0/16"}')), иначе после смены IP доступ пропадёт."
      note " DNS доменов должен обслуживать reg.ru (NS ns1.reg.ru и ns2.reg.ru)."
      printf '\n'
      if [[ -z "${ENV_OVERRIDE[REGRU_USER]:-}" ]]; then ask REGRU_USER "Логин reg.ru (email или имя договора)" "$REGRU_USER"; fi
      if [[ -z "${ENV_OVERRIDE[REGRU_PASS]:-}" ]]; then ask_secret REGRU_PASS "Пароль API (альтернативный)" "$REGRU_PASS"; fi
      ddns_configured || die "Логин и пароль обязательны."
      ip=$(public_ip)
      if ! ddns_sync "$ip" "$( [[ -r "$LAST_IP_FILE" ]] && cat "$LAST_IP_FILE" )"; then
        die "Проверка не прошла — настройки не сохранены. Исправьте и повторите: js-mail ddns setup"
      fi
      save_ddns
      printf '%s\n' "$ip" >"$DDNS_STATE"
      ok "Автообновление DNS включено. Отключить: js-mail ddns off"
      ;;
    run|sync)
      ddns_configured || die "Не настроено: js-mail ddns setup"
      ip=$(public_ip)
      [[ -r "$DDNS_STATE" ]] && synced=$(<"$DDNS_STATE")
      ddns_sync "$ip" "$synced" || exit 1
      printf '%s\n' "$ip" >"$DDNS_STATE"
      ;;
    off)
      REGRU_USER=""; REGRU_PASS=""
      rm -f "$DDNS_ENV" "$DDNS_STATE"
      ok "Автообновление DNS отключено, логин и пароль reg.ru удалены с сервера."
      ;;
    status)
      if ddns_configured; then
        [[ -r "$DDNS_STATE" ]] && synced=$(<"$DDNS_STATE")
        ok "Автообновление DNS в reg.ru включено (логин $REGRU_USER), последний записанный IP: ${synced:-—}"
        note "Обновить сейчас: js-mail ddns run   Отключить: js-mail ddns off"
      else
        log "Автообновление DNS не настроено. Включить: js-mail ddns setup"
      fi
      ;;
    *) die "Использование: js-mail ddns setup | run | status | off" ;;
  esac
)

# ============================================================================
# SMTP-релей: исходящая почта через внешний сервис (порт 25 закрыт или нет PTR)
# ============================================================================
# "Название|сервер|порт|SPF include"
RELAY_PRESETS=(
  "SMTP.BZ (Россия, оплата в рублях)|connect.smtp.bz|587|spf.smtp.bz"
  "SMTP2GO|mail.smtp2go.com|587|spf.smtp2go.com"
  "Brevo (бывш. Sendinblue)|smtp-relay.brevo.com|587|spf.brevo.com"
  "Mailgun (США)|smtp.mailgun.org|587|mailgun.org"
  "Mailgun (Европа)|smtp.eu.mailgun.org|587|mailgun.org"
  "SendPulse|smtp-pulse.com|465|mxsmtp.sendpulse.com"
)
RELAY_ROUTE="js-relay"

# Строка для файла настроек curl (-K): экранируем \ и "
curl_cfg_q() { local s="${1//\\/\\\\}"; printf '"%s"' "${s//\"/\\\"}"; }

# Вход на релей: 0 — логин и пароль приняты
relay_test_login() {
  local proto=smtp
  [[ "$RELAY_PORT" == "465" ]] && proto=smtps
  curl -sS -m 25 --ssl-reqd --url "$proto://$RELAY_HOST:$RELAY_PORT" -X NOOP \
    -K <(printf 'user = %s\n' "$(curl_cfg_q "$RELAY_USER:$RELAY_PASS")") -o /dev/null
}

# Куда Stalwart отправляет письма на внешние адреса: маршрут ИМЯ (mx — напрямую)
st_set_outbound_route() {
  local want="$1" cur new
  cur=$(st_cli get mtaoutboundstrategy --json 2>/dev/null | jq -c '.route' 2>/dev/null) || return 1
  [[ -n "$cur" && "$cur" != "null" ]] || return 1
  [[ "$(jq -r '.else' <<<"$cur")" == "'$want'" ]] && return 0
  new=$(jq -c --arg r "'$want'" '.else = $r' <<<"$cur")
  st_cli update mtaoutboundstrategy --field "route=$new" >/dev/null 2>&1
}

# Применить изменённые настройки без перезапуска (маршруты очереди иначе не перечитываются)
st_reload() {
  st_cli create action --field '@type=ReloadSettings' >/dev/null 2>&1
}

# Приводит маршрут релея в Stalwart в соответствие с relay.env
st_relay_apply() {
  st_relay_sync || return 1
  st_reload || warn "Stalwart: не удалось перечитать настройки — перезапустите: docker restart stalwart-mail"
}

st_relay_sync() {
  local id auth tls=false cur
  id=$(st_cli query mtaroute --where name="$RELAY_ROUTE" --fields id --json 2>/dev/null | jq -r '.id' 2>/dev/null | head -n 1 || true)
  if relay_configured; then
    [[ "$RELAY_PORT" == "465" ]] && tls=true
    auth=$(jq -cn --arg u "$RELAY_USER" --arg p "$RELAY_PASS" \
      'if $u == "" then {"@type": "None"} else {"@type": "Basic", username: $u, secret: {"@type": "Value", secret: $p}} end')
    if [[ -z "$id" ]]; then
      st_cli create mtaroute --field '@type=Relay' --field name="$RELAY_ROUTE" \
        --field 'description=js-mail: SMTP-релей' --field host="$RELAY_HOST" --field port="$RELAY_PORT" \
        --field implicitTls="$tls" --field protocol=smtp --field "auth=$auth" >/dev/null 2>&1 \
        || { warn "Stalwart: не удалось создать маршрут через релей."; return 1; }
    else
      st_cli update mtaroute "$id" --field host="$RELAY_HOST" --field port="$RELAY_PORT" \
        --field implicitTls="$tls" --field "auth=$auth" >/dev/null 2>&1 \
        || { warn "Stalwart: не удалось обновить маршрут релея."; return 1; }
    fi
    st_set_outbound_route "$RELAY_ROUTE" || { warn "Stalwart: не удалось направить почту через релей."; return 1; }
  else
    cur=$(st_cli get mtaoutboundstrategy --json 2>/dev/null | jq -r '.route.else // empty' 2>/dev/null || true)
    if [[ "$cur" == "'$RELAY_ROUTE'" ]]; then
      st_set_outbound_route mx || { warn "Stalwart: не удалось вернуть прямую отправку."; return 1; }
    fi
    if [[ -n "$id" ]]; then st_cli delete mtaroute --ids "$id" >/dev/null 2>&1 || true; fi
  fi
  return 0
}

# SPF каждого почтового домена из DNS: разрешён ли в нём релей (include:…)
relay_spf_report() {
  local sd scur
  dns_init
  while read -r sd; do
    scur=$(dnsq +short TXT "$sd" 2>/dev/null | sed 's/" "//g; s/"//g' | grep -i '^v=spf1' | head -n 1 || true)
    if [[ " ${scur,,} " == *" include:${RELAY_SPF,,} "* ]]; then
      ok "SPF $sd разрешает релей: $scur"
    elif [[ -n "$scur" ]]; then
      warn "SPF $sd: добавьте include:$RELAY_SPF перед ~all/-all. Сейчас: $scur"
      note "   Например: $(spf_value)   (js-mail dns — проверка)"
    else
      warn "SPF $sd не найден — создайте TXT @: $(spf_value)"
    fi
  done < <(mail_domains)
}

do_relay() (
  local sub="${1:-status}" c i n row name host port spf
  [[ -n "$MAIL_HOSTNAME" ]] || die "Сначала выполните установку."
  case "$sub" in
    setup)
      container_running stalwart-mail && st_has_auth || die "Stalwart недоступен — сначала js-mail install."
      hdr "📤 SMTP-РЕЛЕЙ"
      note "Письма на внешние адреса пойдут через почтовый сервис, а не напрямую с вашего IP."
      note "Нужно, если провайдер закрыл порт 25, не даёт PTR или письма попадают в спам."
      note "Входящая почта по-прежнему приходит прямо на сервер."
      note "В сервисе: зарегистрируйтесь, подтвердите домен $MAIL_DOMAIN (внесите DNS-записи, которые он"
      note "покажет) и создайте SMTP-логин. Бесплатных тарифов хватает для личной почты."
      if [[ -z "${ENV_OVERRIDE[RELAY_HOST]:-}" ]]; then
        printf '\n'
        n=0
        for row in "${RELAY_PRESETS[@]}"; do
          n=$((n + 1))
          IFS='|' read -r name host port spf <<<"$row"
          printf '  %d) %s — %s:%s\n' "$n" "$name" "$host" "$port"
        done
        printf '  %d) Другой сервис (ввести вручную)\n' $((n + 1))
        ask c "Выбор" "1"
        host="$RELAY_HOST"; port="$RELAY_PORT"; spf="$RELAY_SPF"
        if [[ "$c" =~ ^[0-9]+$ ]] && (( c >= 1 && c <= n )); then
          IFS='|' read -r name host port spf <<<"${RELAY_PRESETS[$((c - 1))]}"
          note "Сервер, порт и SPF подставлены — просто нажимайте Enter."
        fi
        if [[ "$host" == "connect.smtp.bz" ]]; then
          note "SMTP.BZ: логин и пароль — в личном кабинете smtp.bz → «Подключение и квота» → вкладка SMTP"
          note "(логин там — адрес почты, с которым вы регистрировались; пароль — значок 👁 рядом)."
          note "Домен $MAIL_DOMAIN нужно добавить и подтвердить в разделе «Домены отправителя»."
          note "Бесплатный тариф: до 100 писем в час и 500 в сутки — для личной почты хватает."
        fi
        ask RELAY_HOST "SMTP-сервер" "$host"
        ask RELAY_PORT "Порт (587 — STARTTLS, 465 — SSL/TLS)" "${port:-587}"
        ask RELAY_USER "SMTP-логин" "$RELAY_USER"
        ask_secret RELAY_PASS "SMTP-пароль (или API-ключ)" "$RELAY_PASS"
        ask RELAY_SPF "Домен для SPF из инструкции сервиса («include:…»; «-» — не добавлять)" "$spf"
      fi
      RELAY_SPF="${RELAY_SPF#include:}"
      [[ "$RELAY_SPF" == "-" ]] && RELAY_SPF=""
      valid_domain "$RELAY_HOST" || die "Некорректный адрес сервера: $RELAY_HOST"
      [[ "$RELAY_PORT" =~ ^[0-9]+$ ]] || die "Некорректный порт: $RELAY_PORT"
      [[ -z "$RELAY_SPF" ]] || valid_domain "$RELAY_SPF" || die "Некорректный домен SPF: $RELAY_SPF"
      log "Проверяю вход на $RELAY_HOST:$RELAY_PORT..."
      if ! relay_test_login; then
        die "Не удалось войти на релей (сервер, порт, логин или пароль). Настройки не сохранены."
      fi
      ok "Логин и пароль приняты."
      save_relay
      st_relay_apply || die "Настройки сохранены, но Stalwart не переключился. Повторите: js-mail relay setup"
      ok "Исходящая почта теперь идёт через $RELAY_HOST:$RELAY_PORT."
      if [[ -n "$RELAY_SPF" ]]; then
        relay_spf_report
      fi
      note "Проверить отправку: js-mail test-send"
      ;;
    off)
      container_running stalwart-mail && st_has_auth || die "Stalwart недоступен."
      RELAY_HOST=""; RELAY_USER=""; RELAY_PASS=""; RELAY_SPF=""
      st_relay_apply || die "Stalwart не переключился на прямую отправку."
      rm -f "$RELAY_ENV"
      ok "Релей отключён: письма снова уходят напрямую (нужен открытый порт 25 и PTR)."
      note "Уберите include из SPF у регистратора: $(spf_value)"
      ;;
    test)
      relay_configured || die "Релей не настроен: js-mail relay setup"
      if relay_test_login; then ok "Релей $RELAY_HOST:$RELAY_PORT: вход успешен."; else die "Релей $RELAY_HOST:$RELAY_PORT: вход не удался."; fi
      ;;
    status)
      if relay_configured; then
        ok "Исходящая почта идёт через релей $RELAY_HOST:$RELAY_PORT (логин $RELAY_USER)."
        if [[ -n "$RELAY_SPF" ]]; then relay_spf_report; fi
        note "Проверить: js-mail relay test   Отключить: js-mail relay off"
      else
        log "Релей не настроен: письма уходят напрямую через порт 25. Настроить: js-mail relay setup"
      fi
      ;;
    *) die "Использование: js-mail relay setup | status | test | off" ;;
  esac
)

# ============================================================================
# Внешний мониторинг: сигнал «я жив» в healthchecks.io / Uptime Kuma каждые 30 минут
# ============================================================================
# monitor_ping ЧИСЛО_ПРОБЛЕМ [ТЕКСТ]
monitor_ping() {
  [[ -n "$MONITOR_URL" ]] || return 0
  local n="${1:-0}" msg="${2:-}" url="$MONITOR_URL" state=up
  if (( n == 0 )); then msg="OK"; else state=down; fi
  if [[ "$url" == */api/push/* ]]; then
    # Uptime Kuma (Push-монитор)
    url="${url%%\?*}?status=$state&msg=$(jq -rn --arg m "${msg:0:200}" '$m | @uri')&ping="
    curl -fsS -m 15 --retry 2 -o /dev/null "$url" 2>/dev/null
  else
    # healthchecks.io и совместимые: /fail — «есть проблемы», тело запроса попадает в журнал
    if [[ "$state" == "down" ]]; then url="${url%/}/fail"; fi
    curl -fsS -m 15 --retry 2 -o /dev/null --data-raw "${msg:0:10000}" "$url" 2>/dev/null
  fi
}

do_monitor() (
  local arg="${1:-}" url=""
  case "$arg" in
    off)
      MONITOR_URL=""; save_notify
      ok "Внешний мониторинг отключён."
      note "Удалите проверку и в самом сервисе, иначе он сообщит, что сервер пропал."
      return 0 ;;
    test)
      [[ -n "$MONITOR_URL" ]] || die "Мониторинг не настроен: js-mail monitor setup"
      if monitor_ping 0; then ok "Сигнал отправлен: $MONITOR_URL"; else die "Сервис мониторинга не ответил."; fi
      return 0 ;;
    status)
      if [[ -n "$MONITOR_URL" ]]; then ok "Сигнал «я жив» уходит каждые 30 минут: $MONITOR_URL"; else log "Внешний мониторинг не настроен: js-mail monitor setup"; fi
      return 0 ;;
    ""|setup)
      hdr "🛰️  ВНЕШНИЙ МОНИТОРИНГ"
      printf '   %sЗачем:%s если пропадёт свет, интернет или зависнет сервер, он сам ничего сообщить\n' "$C_B" "$C_0"
      printf '   не сможет — и MAX промолчит. Поэтому сервер каждые 30 минут отправляет сигнал «я жив»\n'
      printf '   во внешний сервис. Нет сигнала час — сервис сам пришлёт вам письмо (или в Telegram).\n'
      printf '   Когда js-mail health находит проблемы, сервис тоже узнаёт об этом.\n\n'
      printf '   %sВариант 1. healthchecks.io — бесплатно, 5 минут%s\n' "$C_B" "$C_0"
      printf '   1) Откройте %shttps://healthchecks.io%s → «Sign Up», войдите по ссылке из письма.\n' "$C_V" "$C_0"
      printf '   2) Нажмите «Add Check». Откроется новая проверка.\n'
      printf '   3) Справа «Change Schedule…»: Period — %s30 minutes%s, Grace Time — %s30 minutes%s → «Save».\n' "$C_V" "$C_0" "$C_V" "$C_0"
      printf '      (Название можно сменить кнопкой с карандашом, например «JS Mail %s».)\n' "$MAIL_HOSTNAME"
      printf '   4) Скопируйте адрес «Ping URL» вида %shttps://hc-ping.com/1a2b3c4d-…%s\n' "$C_V" "$C_0"
      printf '   5) Вставьте его ниже. Сервер сразу отправит первый сигнал, и проверка станет зелёной (up).\n'
      printf '   6) Оповещения на email уже включены. Telegram и другие — в разделе «Integrations».\n\n'
      printf '   %sВариант 2. Свой Uptime Kuma%s\n' "$C_B" "$C_0"
      printf '   «Add New Monitor» → тип «Push» → Heartbeat Interval %s1800%s → скопируйте «Push URL» → «Save».\n\n' "$C_V" "$C_0"
      has_tty || die "Укажите адрес: js-mail monitor <Ping URL>"
      ask url "Ping URL" "$MONITOR_URL" ;;
    *) url="$arg" ;;
  esac
  [[ "$url" =~ ^https?://[^[:space:]]+$ ]] || die "Нужен адрес вида https://hc-ping.com/…"
  MONITOR_URL="$url"
  monitor_ping 0 || die "Сервис не ответил на $MONITOR_URL — проверьте адрес. Настройки не сохранены."
  save_notify
  ok "Мониторинг включён: первый сигнал отправлен, дальше — каждые 30 минут (вместе с js-mail health)."
  note "Откройте сервис: проверка должна стать зелёной (up). Проверить ещё раз: js-mail monitor test"
  note "Чтобы убедиться, что оповещение придёт, можно временно выключить сервер больше чем на час."
)

# ============================================================================
# Почтовые ящики
# ============================================================================
mb_need_stalwart() {
  container_running stalwart-mail && st_has_auth || die "Stalwart недоступен — сначала js-mail install."
}

# Полный адрес: «ivan» → ivan@основной_домен
mb_addr() {
  local a="${1,,}"
  [[ "$a" == *@* ]] || a="$a@$MAIL_DOMAIN"
  printf '%s' "$a"
}

# Адрес → id учётной записи в Stalwart (пусто, если нет)
mb_resolve() {
  local addr="$1" did
  [[ "$addr" == ?*@?* ]] || return 0
  did=$(st_domain_id "${addr#*@}")
  [[ -n "$did" ]] || return 0
  st_cli query account --where name="${addr%@*}" --where domainId="$did" --fields id,emailAddress --json 2>/dev/null \
    | jq -r --arg a "$addr" 'select((.emailAddress // "" | ascii_downcase) == $a) | .id' 2>/dev/null | head -n 1
}

mb_find() {
  local id
  id=$(mb_resolve "$1")
  [[ -n "$id" ]] || die "Ящика $1 нет (список: js-mail mailbox list)."
  printf '%s' "$id"
}

# mb_ask_password ПЕРЕМЕННАЯ — дважды, или сгенерировать (MB_GENERATED=1); без терминала — из MB_PASSWORD
MB_GENERATED=0
mb_ask_password() {
  local __v="$1" p1 p2
  MB_GENERATED=0
  if [[ -n "${MB_PASSWORD:-}" ]]; then printf -v "$__v" '%s' "$MB_PASSWORD"; return 0; fi
  has_tty || die "Нет терминала: передайте пароль в переменной MB_PASSWORD."
  while true; do
    read -r -s -p "Пароль ящика, от 8 символов (Enter — сгенерировать): " p1 </dev/tty || die "Ввод прерван."
    printf '\n' >/dev/tty
    if [[ -z "$p1" ]]; then
      printf -v "$__v" '%s' "$(gen_password)"
      MB_GENERATED=1
      return 0
    fi
    if (( ${#p1} < 8 )); then warn "Пароль короче 8 символов."; continue; fi
    read -r -s -p "Повторите пароль: " p2 </dev/tty || die "Ввод прерван."
    printf '\n' >/dev/tty
    if [[ "$p1" != "$p2" ]]; then warn "Пароли не совпадают, попробуйте ещё раз."; continue; fi
    printf -v "$__v" '%s' "$p1"
    return 0
  done
}

mb_client_hint() {
  note "Почтовые программы: IMAP $MAIL_HOSTNAME:993 SSL/TLS · SMTP $MAIL_HOSTNAME:465 SSL/TLS · логин $1"
  note "Отдельный пароль для телефона или Outlook: js-mail mailbox apppass $1 add"
  if nc_ready; then
    note "Веб-почта: https://$NC_DOMAIN — вход под $1 с тем же паролем, приложение «Почта»."
  fi
}

# meter ЗАНЯТО ВСЕГО [ширина] — шкала ▓▓▓░░░ с цветом по заполнению
meter() {
  local used="$1" total="$2" w="${3:-10}" f pct col i on="" off=""
  (( total > 0 )) || return 0
  pct=$(( used * 100 / total ))
  f=$(( (used * w + total - 1) / total )); (( f <= w )) || f=$w
  col="$C_G"; (( pct >= 80 )) && col="$C_Y"; (( pct >= 95 )) && col="$C_R"
  for (( i = 0; i < w; i++ )); do if (( i < f )); then on+="▓"; else off+="░"; fi; done
  printf '%s%s%s%s%s' "$col" "$on" "${C_D:-}" "$off" "$C_0"
}

mb_list() {
  local doms acc a id desc used q al info fw vac junk
  local -a extra=()
  mb_need_stalwart
  hdr "📮 ПОЧТОВЫЕ ЯЩИКИ"
  doms=$(st_domains | jq -R 'split("\t") | {(.[0]): .[1]}' | jq -sc 'add // {}')
  acc=$(st_cli query account --fields id,emailAddress,description,usedDiskQuota,quotas,aliases --json 2>/dev/null) \
    || die "Stalwart не вернул список ящиков."
  if [[ -z "$acc" ]]; then note "Ящиков пока нет: js-mail mailbox add"; return 0; fi
  spin_start "читаю ящики…"
  local out=""
  while IFS=$'\x1f' read -r a id desc used q al; do
    [[ -n "$a" ]] || continue
    # Пересылка, автоответ и число писем в «Спаме» — одним JMAP-запросом
    info=$(jm "$(jq -cn --arg i "$id" --arg n "$FWD_RULE" '[
        ["x:MailRule/get", {accountId: $i}, "0"],
        ["VacationResponse/get", {accountId: $i}, "1"],
        ["Mailbox/query", {accountId: $i, filter: {role: "junk"}}, "2"],
        ["Mailbox/get", {accountId: $i, "#ids": {resultOf: "2", name: "Mailbox/query", path: "/ids"}, properties: ["totalEmails"]}, "3"]]')" 2>/dev/null || true)
    fw=""; vac=""; junk=0
    if [[ -n "$info" ]]; then
      fw=$(jq -r --arg n "$FWD_RULE" '[.methodResponses[0][1].list[]? | select(.name == $n) | .actions.redirect.addresses | keys[]] | join(", ")' <<<"$info" 2>/dev/null || true)
      vac=$(jq -r '.methodResponses[1][1].list[0] // {} | select(.isEnabled == true) | if .toDate then "до " + (.toDate | .[8:10] + "." + .[5:7]) else "включён" end' <<<"$info" 2>/dev/null || true)
      junk=$(jq -r '.methodResponses[3][1].list[0].totalEmails // 0' <<<"$info" 2>/dev/null || echo 0)
    fi
    out+=$(printf '   %s📮 %s%s%s%s\n' "" "$C_V" "$a" "$C_0" "${desc:+  ${C_D}— $desc${C_0}}")$'\n'
    if (( q > 0 )); then
      out+=$(printf '      %s %s из %s %s(%d%%)%s' "$(meter "$used" "$q")" "$(human_bytes "$used")" "$(human_bytes "$q")" "$C_D" "$(( used * 100 / q ))" "$C_0")$'\n'
    else
      out+=$(printf '      %sзанято %s · без квоты%s' "$C_D" "$(human_bytes "$used")" "$C_0")$'\n'
    fi
    extra=()
    [[ -z "$al" ]] || extra+=("🏷️  ${al}")
    [[ -z "$fw" ]] || extra+=("${C_C}↪️  → $fw${C_0}")
    [[ -z "$vac" ]] || extra+=("${C_Y}🏖️  автоответ $vac${C_0}")
    (( junk == 0 )) || extra+=("🗑️  в «Спаме»: $junk")
    if [[ ${#extra[@]} -gt 0 ]]; then
      local e line="      "
      for e in "${extra[@]}"; do line+="$e   "; done
      out+="${line%   }"$'\n'
    fi
  done < <(jq -r --argjson d "$doms" '[(.emailAddress // "?"), .id, (.description // ""), (.usedDiskQuota // 0),
      (.quotas.maxDiskQuota // 0), ([.aliases // {} | .[] | .name + "@" + ($d[.domainId] // "?")] | join(" "))] | map(tostring) | join("\u001f")' <<<"$acc" | sort)
  spin_stop
  printf '%s' "$out"
  note "Команды: js-mail mailbox add | passwd | alias | quota | forward | vacation | del <адрес>  (или пункт 1 меню)"
  note "Журнал писем: js-mail maillog <адрес> · спам: js-mail spam"
}

mb_add() {
  local addr="${1:-}" name="${2:-}" l d did pass q out
  if [[ -z "$addr" ]]; then
    has_tty || die "Укажите адрес: js-mail mailbox add ivan@$MAIL_DOMAIN"
    ask addr "Адрес нового ящика (например, ivan@$MAIL_DOMAIN)"
  fi
  addr=$(mb_addr "$addr")
  l="${addr%@*}"; d="${addr#*@}"
  [[ "$l" =~ ^[a-z0-9]([a-z0-9._-]*[a-z0-9])?$ ]] \
    || die "Недопустимое имя ящика «$l»: латиница, цифры, точка, дефис и подчёркивание."
  is_mail_domain "$d" || die "Домен $d не подключён (js-mail domain add $d)."
  mb_need_stalwart
  [[ -z "$(mb_resolve "$addr")" ]] || die "Ящик $addr уже есть."
  did=$(st_domain_id "$d")
  [[ -n "$did" ]] || die "Домена $d нет в Stalwart."
  if [[ -z "$name" ]] && has_tty; then ask name "Имя владельца (например, Иван Петров; можно пусто)" ""; fi
  mb_ask_password pass
  q="${MB_QUOTA_GB:-}"
  if [[ -z "$q" ]] && has_tty; then ask q "Квота, ГБ (Enter — без ограничения)" ""; fi
  [[ -z "$q" || "$q" =~ ^[0-9]+$ ]] || die "Квота — целое число гигабайт."
  local -a args=(create account --field '@type=User' --field name="$l" --field domainId="$did"
    --field "credentials=$(jq -cn --arg p "$pass" '{"0": {"@type": "Password", secret: $p}}')")
  [[ -n "$name" ]] && args+=(--field "description=$name")
  if [[ -n "$q" && "$q" != "0" ]]; then args+=(--field "quotas={\"maxDiskQuota\":$(( q * 1073741824 ))}"); fi
  out=$(st_cli "${args[@]}" 2>&1) || die "Stalwart не создал ящик: $(tail -n 3 <<<"$out" | tr '\n' ' ')"
  ok "Ящик $addr создан."
  pass_ts_set "$addr"
  postmaster_ensure >/dev/null 2>&1 || true
  if [[ $MB_GENERATED -eq 1 ]]; then kv "🔐" "Пароль" "$pass"; fi
  [[ "${MB_NC:-1}" == "0" ]] || nc_user_add "$addr" "$name" "$pass"
  mb_client_hint "$addr"
}

mb_passwd() {
  local addr="${1:-}" id k pass out
  if [[ -z "$addr" ]]; then has_tty || die "Укажите адрес: js-mail mailbox passwd ivan@$MAIL_DOMAIN"; ask addr "Адрес ящика"; fi
  addr=$(mb_addr "$addr")
  mb_need_stalwart
  id=$(mb_find "$addr")
  k=$(st_cli get account "$id" --json 2>/dev/null \
    | jq -r '.credentials // {} | to_entries[] | select(.value["@type"] == "Password") | .key' 2>/dev/null | head -n 1 || true)
  [[ -n "$k" ]] || die "У $addr нет входа по паролю — задайте его в админке Stalwart."
  mb_ask_password pass
  out=$(st_cli update account "$id" --field "credentials/$k/secret=$pass" 2>&1) \
    || die "Stalwart не сменил пароль: $(tail -n 3 <<<"$out" | tr '\n' ' ')"
  ok "Пароль $addr изменён."
  pass_ts_set "$addr"
  if [[ $MB_GENERATED -eq 1 ]]; then kv "🔐" "Пароль" "$pass"; fi
  if [[ "$addr" == "${STALWART_ADMIN_USER,,}" ]]; then
    STALWART_INIT_PASS="$pass"
    save_cluster
    note "Это администратор Stalwart: новый пароль показан и в js-mail info."
  fi
  nc_user_passwd "$addr" "$pass"
  note "Обновите пароль в почтовых программах (телефон, Thunderbird, Outlook)."
}

mb_del() {
  local addr="${1:-}" id
  if [[ -z "$addr" ]]; then has_tty || die "Укажите адрес: js-mail mailbox del ivan@$MAIL_DOMAIN"; ask addr "Какой ящик удалить"; fi
  addr=$(mb_addr "$addr")
  [[ "$addr" != "${STALWART_ADMIN_USER,,}" ]] \
    || die "$addr — администратор Stalwart, через него работает автоматизация js-mail. Его удалять нельзя."
  mb_need_stalwart
  id=$(mb_find "$addr")
  if [[ "${ASSUME_YES:-0}" != "1" ]]; then
    danger "УДАЛЕНИЕ ЯЩИКА $addr" "Безвозвратно удалятся все письма, папки, календари и контакты" \
      "ящика и его псевдонимы. Восстановить можно только из бэкапа целиком."
    confirm "Удалить ящик $addr?" || { log "Отменено."; return 0; }
  fi
  st_cli delete account --ids "$id" >/dev/null 2>&1 || die "Stalwart не удалил ящик."
  ok "Ящик $addr удалён."
  tsv_del "$MU_FILE" 3 "$addr"
  nc_user_del "$addr"
}

# mb_alias АДРЕС add|del ПСЕВДОНИМ
mb_alias() {
  local addr="${1:-}" act="${2:-}" al="${3:-}" id ad did an cur new
  if [[ -z "$addr" ]]; then has_tty || die "Использование: js-mail mailbox alias <ящик> add|del <псевдоним>"; ask addr "Адрес ящика"; fi
  addr=$(mb_addr "$addr")
  mb_need_stalwart
  id=$(mb_find "$addr")
  if [[ -z "$act" ]]; then has_tty || die "Укажите add или del."; ask act "add — добавить псевдоним, del — удалить" "add"; fi
  [[ "$act" == "add" || "$act" == "del" ]] || die "Действие — add или del."
  if [[ -z "$al" ]]; then has_tty || die "Укажите псевдоним."; ask al "Псевдоним (например, info@${addr#*@})"; fi
  al="${al,,}"
  [[ "$al" == *@* ]] || al="$al@${addr#*@}"
  an="${al%@*}"; ad="${al#*@}"
  [[ "$an" =~ ^[a-z0-9]([a-z0-9._-]*[a-z0-9])?$ ]] || die "Недопустимый псевдоним: $al"
  is_mail_domain "$ad" || die "Домен $ad не подключён (js-mail domain add $ad)."
  did=$(st_domain_id "$ad")
  [[ -n "$did" ]] || die "Домена $ad нет в Stalwart."
  cur=$(st_cli get account "$id" --json 2>/dev/null \
    | jq -c '[.aliases // {} | to_entries | sort_by(.key | tonumber? // 0)[] | .value
              | {name, domainId, enable: (.enable // true), description: (.description // null)}]') \
    || die "Stalwart не вернул псевдонимы."
  if [[ "$act" == "add" ]]; then
    if jq -e --arg n "$an" --arg d "$did" 'any(.[]; .name == $n and .domainId == $d)' <<<"$cur" >/dev/null; then
      ok "Псевдоним $al уже есть у $addr."; return 0
    fi
    [[ -z "$(mb_resolve "$al")" ]] || die "$al — это отдельный ящик, псевдонимом он быть не может."
    local owner
    owner=$(st_cli query account --where text="$an" --fields emailAddress,aliases --json 2>/dev/null \
      | jq -r --arg n "$an" --arg d "$did" 'select(any(.aliases // {} | .[]; .name == $n and .domainId == $d)) | .emailAddress' 2>/dev/null | head -n 1 || true)
    [[ -z "$owner" ]] || die "$al уже псевдоним ящика $owner (снять: js-mail mailbox alias $owner del $al)."
    new=$(jq -c --arg n "$an" --arg d "$did" '. + [{name: $n, domainId: $d, enable: true, description: null}]' <<<"$cur")
  else
    jq -e --arg n "$an" --arg d "$did" 'any(.[]; .name == $n and .domainId == $d)' <<<"$cur" >/dev/null \
      || die "У $addr нет псевдонима $al."
    new=$(jq -c --arg n "$an" --arg d "$did" 'map(select(.name != $n or .domainId != $d))' <<<"$cur")
  fi
  new=$(jq -c '[to_entries[] | {(.key | tostring): .value}] | add // {}' <<<"$new")
  st_cli update account "$id" --field "aliases=$new" >/dev/null 2>&1 \
    || die "Stalwart не сохранил псевдонимы (возможно, $al уже занят другим ящиком)."
  if [[ "$act" == "add" ]]; then ok "Письма на $al теперь приходят в $addr."; else ok "Псевдоним $al удалён."; fi
}

# mb_quota АДРЕС ГБ (0 — без ограничения)
mb_quota() {
  local addr="${1:-}" gb="${2:-}" id val
  if [[ -z "$addr" ]]; then has_tty || die "Использование: js-mail mailbox quota <ящик> <ГБ>"; ask addr "Адрес ящика"; fi
  addr=$(mb_addr "$addr")
  mb_need_stalwart
  id=$(mb_find "$addr")
  if [[ -z "$gb" ]]; then has_tty || die "Укажите квоту в ГБ (0 — без ограничения)."; ask gb "Квота, ГБ (0 — без ограничения)" "0"; fi
  [[ "$gb" =~ ^[0-9]+$ ]] || die "Квота — целое число гигабайт."
  if (( gb == 0 )); then val='{}'; else val="{\"maxDiskQuota\":$(( gb * 1073741824 ))}"; fi
  st_cli update account "$id" --field "quotas=$val" >/dev/null 2>&1 || die "Stalwart не изменил квоту."
  if (( gb == 0 )); then ok "Квота $addr снята."; else ok "Квота $addr: $gb ГБ."; fi
}

# ----------------------------------------------------------------------------
# JMAP: пересылка, автоответ, спам. Администратор (API-ключ) работает с любым ящиком,
# передавая его accountId — это id учётной записи из stalwart-cli.
# ----------------------------------------------------------------------------
JMAP_USING='["urn:ietf:params:jmap:core","urn:ietf:params:jmap:mail","urn:ietf:params:jmap:submission","urn:ietf:params:jmap:vacationresponse","urn:stalwart:jmap"]'

# st_jmap ЗАПРОС — сырой JMAP-запрос; curl из контейнера Stalwart, секреты только через stdin
st_jmap() {
  local auth
  if [[ -n "$STALWART_API_KEY" ]]; then
    auth="header = $(curl_cfg_q "Authorization: Bearer $STALWART_API_KEY")"
  else
    auth="user = $(curl_cfg_q "$STALWART_ADMIN_USER:$STALWART_INIT_PASS")"
  fi
  # По имени, а не 127.0.0.1: с адреса loopback Stalwart ключ не принимает
  printf '%s\nheader = "Content-Type: application/json"\ndata-binary = %s\n' "$auth" "$(curl_cfg_q "$1")" \
    | docker exec -i stalwart-mail curl -sS -m 60 -K - http://stalwart-mail:8080/jmap
}

# jm 'ВЫЗОВЫ' — methodCalls в JSON; печатает ответ, при ошибке любого вызова — код 1
jm() {
  local out e
  out=$(st_jmap "$(jq -cn --argjson u "$JMAP_USING" --argjson c "$1" '{using: $u, methodCalls: $c}')" 2>&1) || {
    printf 'JMAP: %s\n' "$out" >&2; return 1; }
  if ! jq -e '.methodResponses | type == "array"' >/dev/null 2>&1 <<<"$out"; then
    printf 'JMAP: %s\n' "$(jq -r '.detail // .title // .' <<<"$out" 2>/dev/null | head -c 300)" >&2
    return 1
  fi
  e=$(jq -r '[.methodResponses[] | select(.[0] == "error") | .[1] | (.type + ": " + (.description // ""))]
      + [.methodResponses[] | .[1] | (.notCreated, .notUpdated, .notDestroyed) // {} | to_entries[]
         | (.value.type + ": " + (.value.description // "") + " " + ((.value.properties // []) | join(",")))]
      | join("; ")' <<<"$out")
  if [[ -n "$e" ]]; then printf 'JMAP: %s\n' "$e" >&2; return 1; fi
  printf '%s' "$out"
}

# Подпись ящика: хранится на сервере в «личностях» (JMAP Identity) всех адресов ящика,
# её подставляют JMAP-клиенты; в Thunderbird и на телефоне её вставляют в настройках программы
mb_signature() { # АДРЕС ТЕКСТ (пустой — убрать)
  local a="$1" t="$2" id r html set
  id=$(mb_resolve "$a"); [[ -n "$id" ]] || die "Ящика $a нет."
  r=$(jm "$(jq -cn --arg i "$id" '[["Identity/get", {accountId: $i}, "0"]]')") || die "Stalwart не ответил."
  html=$(jq -rn --arg t "$t" '$t | @html | gsub("\n"; "<br>")')
  if jq -e '(.methodResponses[0][1].list // []) | length > 0' >/dev/null <<<"$r"; then
    set=$(jq -c --arg t "$t" --arg h "$html" '{update: ([.methodResponses[0][1].list[] | {key: .id, value: {textSignature: $t, htmlSignature: $h}}] | from_entries)}' <<<"$r")
  else
    set=$(jq -cn --arg a "$a" --arg t "$t" --arg h "$html" '{create: {n: {email: $a, name: "", textSignature: $t, htmlSignature: $h}}}')
  fi
  jm "$(jq -cn --arg i "$id" --argjson s "$set" '[["Identity/set", ({accountId: $i} + $s), "0"]]')" >/dev/null || die "Подпись не сохранилась."
  if [[ -n "$t" ]]; then ok "Подпись $a сохранена."; else ok "Подпись $a убрана."; fi
}

# Ответ метода № N (по порядку в запросе)
jr() { jq -c ".methodResponses[$1][1]"; }

mb_ask_addr() {
  local __v="$1" usage="$2" cur="${!1}"
  if [[ -z "$cur" ]]; then
    has_tty || die "Использование: $usage"
    ask cur "Адрес ящика"
  fi
  printf -v "$__v" '%s' "$(mb_addr "$cur")"
}

valid_email() { [[ "$1" =~ ^[^@[:space:],\"\<\>]+@[^@[:space:],\"\<\>]+\.[^@[:space:],\"\<\>]+$ ]]; }

FWD_RULE="js-mail: пересылка"

# mb_forward АДРЕС [куда[,куда2] [copy|move] | off]
mb_forward() {
  local addr="${1:-}" to="${2:-}" mode="${3:-copy}" id rules cur keep a list='{}'
  mb_ask_addr addr "js-mail mailbox forward <ящик> <куда>|off [copy|move]"
  mb_need_stalwart
  id=$(mb_find "$addr")
  rules=$(jm "$(jq -cn --arg a "$id" '[["x:MailRule/get", {accountId: $a}, "0"]]')" | jr 0) \
    || die "Stalwart не вернул правила ящика."
  cur=$(jq -c --arg n "$FWD_RULE" '[.list[] | select(.name == $n)]' <<<"$rules")
  if [[ -z "$to" ]]; then
    if jq -e 'length > 0' >/dev/null <<<"$cur"; then
      kv "↪️ " "Пересылка" "$(jq -r '.[0].actions.redirect.addresses | keys | join(", ")' <<<"$cur")"
      if jq -e '.[0].actions.redirect.keepCopy' >/dev/null <<<"$cur"; then note "Копия остаётся в ящике $addr."
      else note "В ящике $addr письма не остаются."; fi
    else
      kv "↪️ " "Пересылка" "выключена"
    fi
    has_tty || return 0
    ask to "Куда пересылать (адреса через запятую; off — выключить; Enter — не менять)" ""
    [[ -n "$to" ]] || return 0
    if [[ "$to" != "off" ]]; then
      ask keep "Оставлять копию в ящике $addr? (y/n)" "y"
      if [[ "$keep" =~ ^[nNнН] ]]; then mode=move; else mode=copy; fi
    fi
  fi
  case "$mode" in copy) keep=true ;; move) keep=false ;; *) die "Режим — copy (с копией) или move (без копии)." ;; esac
  if [[ "$to" != "off" ]]; then
    to="${to//[[:space:]]/}"
    local -a addrs=()
    IFS=',' read -r -a addrs <<<"${to,,}"
    for a in "${addrs[@]}"; do
      [[ -n "$a" ]] || continue
      valid_email "$a" || die "Некорректный адрес: $a"
      [[ "$a" != "$addr" ]] || die "Пересылка в тот же ящик зациклит почту."
      list=$(jq -c --arg a "$a" '. + {($a): true}' <<<"$list")
    done
    [[ "$list" != "{}" ]] || die "Не указан адрес для пересылки."
  fi
  # Сначала новое правило, затем удаление старого: при ошибке прежняя пересылка остаётся
  if [[ "$list" != "{}" ]]; then
    jm "$(jq -cn --arg acc "$id" --arg n "$FWD_RULE" --argjson l "$list" --argjson k "$keep" \
        '[["x:MailRule/set", {accountId: $acc, create: {f: {name: $n, actions: {redirect: {addresses: $l, keepCopy: $k}}}}}, "0"]]')" >/dev/null \
      || die "Stalwart не сохранил пересылку (не больше 5 адресов; после обновления js-mail выполните js-mail update)."
  fi
  if jq -e 'length > 0' >/dev/null <<<"$cur"; then
    jm "$(jq -cn --arg acc "$id" --argjson old "$cur" '[["x:MailRule/set", {accountId: $acc, destroy: [$old[].id]}, "0"]]')" >/dev/null \
      || die "Stalwart не удалил прежнее правило пересылки."
  fi
  if [[ "$to" == "off" ]]; then
    ok "Пересылка с $addr выключена."
  else
    ok "Письма на $addr пересылаются: $(jq -r 'keys | join(", ")' <<<"$list")$([[ $keep == true ]] && printf ' (копия остаётся в ящике)')"
    note "Выключить: js-mail mailbox forward $addr off"
  fi
}

# mb_vacation АДРЕС on|off|status [текст] [до ГГГГ-ММ-ДД]
mb_vacation() {
  local addr="${1:-}" act="${2:-}" text="${3:-}" till="${4:-}" id v subj="${VACATION_SUBJECT:-}" upd
  mb_ask_addr addr "js-mail mailbox vacation <ящик> on \"текст\" [до ГГГГ-ММ-ДД] | off | status"
  mb_need_stalwart
  id=$(mb_find "$addr")
  v=$(jm "$(jq -cn --arg a "$id" '[["VacationResponse/get", {accountId: $a}, "0"]]')" | jr 0 | jq -c '.list[0] // {}') \
    || die "Stalwart не вернул настройки автоответа."
  if [[ -z "$act" || "$act" == "status" ]]; then
    if jq -e '.isEnabled == true' >/dev/null <<<"$v"; then
      kv "🏖️ " "Автоответ" "включён$(jq -r 'if .toDate then " до " + (.toDate | .[0:10]) else "" end' <<<"$v")"
      note "Тема: $(jq -r '.subject // "(как у письма)"' <<<"$v")"
      jq -r '.textBody // ""' <<<"$v" | sed 's/^/      /'
    else
      kv "🏖️ " "Автоответ" "выключен"
    fi
    [[ -z "$act" ]] && has_tty || return 0
    ask act "on — включить, off — выключить, Enter — не менять" ""
    [[ -n "$act" ]] || return 0
  fi
  case "$act" in
    off)
      jm "$(jq -cn --arg a "$id" '[["VacationResponse/set", {accountId: $a, update: {singleton: {isEnabled: false}}}, "0"]]')" >/dev/null \
        || die "Stalwart не выключил автоответ."
      ok "Автоответ $addr выключен." ;;
    on)
      if [[ -z "$text" ]]; then
        has_tty || die "Укажите текст автоответа."
        ask subj "Тема ответа" "${subj:-Автоответ}"
        ask text "Текст (например: Я в отпуске до 10 января, по срочным вопросам — info@$MAIL_DOMAIN)"
        ask till "Действует до (ГГГГ-ММ-ДД; Enter — пока не выключите)" ""
      fi
      [[ -n "$text" ]] || die "Пустой текст автоответа."
      local to_date=null
      if [[ -n "$till" ]]; then
        [[ "$till" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && to_date=$(date -u -d "$till 23:59:59" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null) \
          || die "Дата — в формате ГГГГ-ММ-ДД."
        (( $(date -d "$till 23:59:59" +%s) > $(date +%s) )) || die "Дата $till уже прошла."
        to_date="\"$to_date\""
      fi
      upd=$(jq -cn --arg s "${subj:-Автоответ}" --arg t "$text" --argjson d "$to_date" \
        '{isEnabled: true, fromDate: null, toDate: $d, subject: $s, textBody: $t}')
      jm "$(jq -cn --arg a "$id" --argjson u "$upd" '[["VacationResponse/set", {accountId: $a, update: {singleton: $u}}, "0"]]')" >/dev/null \
        || die "Stalwart не включил автоответ."
      ok "Автоответ $addr включён${till:+ до $till}. Одному отправителю он уходит не чаще раза в неделю."
      note "Выключить: js-mail mailbox vacation $addr off" ;;
    *) die "Действие — on, off или status." ;;
  esac
}

# ----------------------------------------------------------------------------
# Спам: что попало в «Спам», доверенные отправители
# ----------------------------------------------------------------------------
# id папки по роли (junk, inbox)
jm_role_box() {
  jm "$(jq -cn --arg a "$1" --arg r "$2" '[["Mailbox/query", {accountId: $a, filter: {role: $r}}, "0"]]')" \
    | jr 0 | jq -r '.ids[0] // empty'
}

# «адрес<TAB>id» всех ящиков или одного
spam_accounts() {
  local who="$1"
  if [[ -n "$who" && "$who" != "all" ]]; then
    who=$(mb_addr "$who")
    printf '%s\t%s\n' "$who" "$(mb_find "$who")"
  else
    st_cli query account --fields id,emailAddress --json 2>/dev/null \
      | jq -r 'select(.emailAddress != null) | [.emailAddress, .id] | @tsv' | sort
  fi
}

spam_list() {
  local who="${1:-}" hours="${2:-24}" addr id junk since out n total=0
  [[ "$hours" =~ ^[0-9]+$ && "$hours" -gt 0 ]] || die "Период — число часов."
  mb_need_stalwart
  since=$(date -u -d "-$hours hours" +%Y-%m-%dT%H:%M:%SZ)
  hdr "🗑️  СПАМ ЗА $hours Ч"
  while IFS=$'\t' read -r addr id; do
    [[ -n "$id" ]] || continue
    junk=$(jm_role_box "$id" junk) || continue
    [[ -n "$junk" ]] || continue
    out=$(jm "$(jq -cn --arg a "$id" --arg j "$junk" --arg s "$since" '[
        ["Email/query", {accountId: $a, filter: {inMailbox: $j, after: $s}, sort: [{property: "receivedAt", isAscending: false}], limit: 50}, "0"],
        ["Email/get", {accountId: $a, "#ids": {resultOf: "0", name: "Email/query", path: "/ids"}, properties: ["from", "subject", "receivedAt"]}, "1"]]')" | jr 1) \
      || { warn "$addr: не удалось прочитать папку «Спам»."; continue; }
    n=$(jq '.list | length' <<<"$out")
    (( n > 0 )) || continue
    total=$(( total + n ))
    printf '   📮 %s%s%s — %s\n' "$C_V" "$addr" "$C_0" "$n"
    jq -r '.list[] | [.receivedAt, ((.from // [])[0].email // "?"), ((.subject // "(без темы)") | .[0:60])] | @tsv' <<<"$out" \
      | while IFS=$'\t' read -r t f s; do
          printf '      %s  %-32s %s\n' "$(date -d "$t" '+%d.%m %H:%M')" "$f" "$s"
        done
  done < <(spam_accounts "$who")
  if (( total == 0 )); then ok "В папках «Спам» нет писем за $hours ч."; return 0; fi
  note "Письмо не спам? js-mail spam allow <ящик> <отправитель или @домен> — отправитель станет"
  note "доверенным, а его письма из «Спама» вернутся во «Входящие»."
}

# spam_allow ЯЩИК|all ОТПРАВИТЕЛЬ|@домен
spam_allow() {
  local who="${1:-}" snd="${2:-}" addr id cur junk inbox found moved
  if [[ -z "$who" ]]; then has_tty || die "Использование: js-mail spam allow <ящик|all> <адрес|@домен>"; ask who "Для какого ящика (all — для всех)" "all"; fi
  if [[ -z "$snd" ]]; then has_tty || die "Укажите отправителя."; ask snd "Отправитель (адрес или @домен)"; fi
  snd="${snd,,}"
  [[ "$snd" =~ ^@[^@[:space:]]+\.[^@[:space:]]+$ ]] || valid_email "$snd" || die "Укажите адрес или @домен: $snd"
  mb_need_stalwart
  while IFS=$'\t' read -r addr id; do
    [[ -n "$id" ]] || continue
    cur=$(jm "$(jq -cn --arg a "$id" '[["x:SafeSender/get", {accountId: $a}, "0"]]')" | jr 0) \
      || { warn "$addr: не удалось прочитать доверенных отправителей."; continue; }
    if ! jq -e --arg s "$snd" 'any(.list[]; (.address | ascii_downcase) == $s)' >/dev/null <<<"$cur"; then
      jm "$(jq -cn --arg a "$id" --arg s "$snd" '[["x:SafeSender/set", {accountId: $a, create: {s: {address: $s}}}, "0"]]')" >/dev/null \
        || { warn "$addr: Stalwart не добавил доверенного отправителя."; continue; }
    fi
    moved=0
    junk=$(jm_role_box "$id" junk || true)
    inbox=$(jm_role_box "$id" inbox || true)
    if [[ -n "$junk" && -n "$inbox" ]]; then
      found=$(jm "$(jq -cn --arg a "$id" --arg j "$junk" --arg s "$snd" \
          '[["Email/query", {accountId: $a, filter: {inMailbox: $j, from: $s}, limit: 500}, "0"]]')" | jr 0 | jq -c '.ids // []' || echo '[]')
      moved=$(jq 'length' <<<"$found")
      if (( moved > 0 )); then
        jm "$(jq -cn --arg a "$id" --arg i "$inbox" --argjson ids "$found" \
            '[["Email/set", {accountId: $a, update: ([$ids[] | {(.): {mailboxIds: {($i): true}}}] | add)}, "0"]]')" >/dev/null \
          || { warn "$addr: не удалось вернуть письма во «Входящие»."; moved=0; }
      fi
    fi
    if (( moved > 0 )); then
      ok "$addr: $snd — доверенный отправитель, во «Входящие» возвращено писем: $moved."
    else
      ok "$addr: $snd — доверенный отправитель."
    fi
  done < <(spam_accounts "$who")
}

spam_allowed() {
  local who="${1:-}" addr id l any=0
  mb_need_stalwart
  hdr "✅ ДОВЕРЕННЫЕ ОТПРАВИТЕЛИ"
  while IFS=$'\t' read -r addr id; do
    [[ -n "$id" ]] || continue
    l=$(jm "$(jq -cn --arg a "$id" '[["x:SafeSender/get", {accountId: $a}, "0"]]')" | jr 0 | jq -r '[.list[].address] | join(", ")' || true)
    [[ -n "$l" ]] || continue
    any=1
    printf '   📮 %s%s%s: %s\n' "$C_V" "$addr" "$C_0" "$l"
  done < <(spam_accounts "$who")
  if (( any )); then note "Убрать: js-mail spam disallow <ящик|all> <отправитель>"
  else note "Доверенных отправителей нет. Добавить: js-mail spam allow <ящик|all> <адрес|@домен>"; fi
}

spam_disallow() {
  local who="${1:-}" snd="${2,,}" addr id ids
  [[ -n "$who" && -n "$snd" ]] || die "Использование: js-mail spam disallow <ящик|all> <адрес|@домен>"
  mb_need_stalwart
  while IFS=$'\t' read -r addr id; do
    [[ -n "$id" ]] || continue
    ids=$(jm "$(jq -cn --arg a "$id" '[["x:SafeSender/get", {accountId: $a}, "0"]]')" | jr 0 \
      | jq -c --arg s "$snd" '[.list[] | select((.address | ascii_downcase) == $s) | .id]') || continue
    [[ "$ids" != "[]" ]] || continue
    jm "$(jq -cn --arg a "$id" --argjson d "$ids" '[["x:SafeSender/set", {accountId: $a, destroy: $d}, "0"]]')" >/dev/null \
      && ok "$addr: $snd больше не доверенный."
  done < <(spam_accounts "$who")
}

do_spam() (
  local sub="${1:-list}"
  [[ -n "$MAIL_DOMAIN" ]] || die "Сначала выполните установку."
  shift || true
  case "$sub" in
    list|ls)  spam_list "$@" ;;
    allow)    spam_allow "$@" ;;
    allowed)  spam_allowed "$@" ;;
    disallow) spam_disallow "$@" ;;
    help|-h)  note "js-mail spam [ящик|all] [часов] | allow <ящик|all> <адрес|@домен> | allowed | disallow <ящик|all> <адрес>" ;;
    [0-9]*)   spam_list "" "$sub" ;;
    *)        spam_list "$sub" "$@" ;;
  esac
)

# ----------------------------------------------------------------------------
# Журнал писем из логов Stalwart: принято, отклонено (и почему), спам, доставка
# ----------------------------------------------------------------------------
# maillog_parse АДРЕС|"" ФАЙЛ — читает журнал Stalwart (файл дважды), печатает «время<TAB>значок<TAB>текст»
maillog_parse() {
  awk -v who="${1,,}" '
    function fld(k,   r) {
      if (match(L, " " k " = \"[^\"]*\"")) { r = substr(L, RSTART, RLENGTH); sub(/^[^"]*"/, "", r); sub(/"$/, "", r); return r }
      if (match(L, " " k " = \\[[^]]*\\]")) { r = substr(L, RSTART, RLENGTH); sub(/^[^[]*\[/, "", r); sub(/\]$/, "", r); gsub(/"/, "", r); gsub(/,/, ", ", r); return r }
      if (match(L, " " k " = [^,]*")) { r = substr(L, RSTART, RLENGTH); sub(/^[^=]*= /, "", r); return r }
      return ""
    }
    function ev(   r) {
      if (match(L, /\([a-z0-9-]+\.[a-z0-9.-]+\) /)) { r = substr(L, RSTART + 1, RLENGTH - 3); return r }
      return ""
    }
    function desc(   r) { r = L; sub(/^[^ ]+ [A-Z]+ /, "", r); sub(/ \([a-z0-9-]+\.[a-z0-9.-]+\) .*$/, "", r); return r }
    function ip() { r0 = fld("remoteIp"); return (r0 == "" ? "" : " [" r0 "]") }
    { L = $0 }
    # Первый проход: сеансы и письма, где встречается адрес
    NR == FNR {
      if (who == "" || index(tolower(L), "\"" who "\"") == 0) next
      s = fld("remoteIp") ":" fld("remotePort"); if (s != ":") sess[s] = 1
      q = fld("queueId"); if (q != "") qid[q] = 1
      next
    }
    {
      e = ev(); if (e == "") next
      if (who != "") {
        s = fld("remoteIp") ":" fld("remotePort"); q = fld("queueId")
        if (!((s != ":" && s in sess) || (q != "" && q in qid))) next
      }
      t = $1; ln = fld("listenerId")
      if (e == "queue.message-queued")                 out = "📥\tпринято: " fld("from") " → " fld("to") ip()
      else if (e == "queue.authenticated-message-queued") out = "📤\tотправлено: " fld("from") " → " fld("to")
      else if (e == "queue.autogenerated-queued")      out = "↪️\tпересылка/автоответ/уведомление: " fld("from") " → " fld("to")
      else if (e == "message-ingest.ham")              out = "✅\tво «Входящие»: " fld("from") " → " fld("to")
      else if (e == "message-ingest.spam")             out = "🗑️\tв «Спам»: " fld("from") " → " fld("to")
      else if (e ~ /^message-ingest\./)                out = "⚠️\t" desc() ": " fld("from") " → " fld("to")
      else if (e == "delivery.delivered")              out = "✅\tдоставлено на " fld("hostname") ": " fld("to") " (" fld("code") ")"
      else if (e ~ /^delivery\./ && e ~ /fail|error|refus|reject|timeout|expired|unavailable|dsn/) out = "⏳\t" desc() ": " fld("to") " — " fld("details")
      else if (e == "smtp.mailbox-does-not-exist")     out = "⛔\tотклонено — нет такого ящика: " fld("to") ip()
      else if (e ~ /^smtp\./ && e !~ /^smtp\.(ehlo|mail-from|rcpt-to|(spf|dkim|dmarc|arc|iprev)[a-z-]*|starttls|connection-start|connection-end|helo|data|quit|noop|rset|auth|vrfy|expn|lhlo|request-body|raw-input|raw-output|command)$/ \
               && (ln == "smtp" || who != "") && e ~ /reject|denied|block|dnsbl|rate|greylist|not-allowed|too-many|invalid|fail|spam|limit|loop|relay|unsupported|mismatch|exceed/)
                                                       out = "⛔\t" desc() ": " fld("from") fld("to") fld("reason") ip()
      else if (e ~ /^security\./ && (ln == "smtp" || ln == "submissions" || ln == "submission")) out = "🚫\t" desc() ip()
      else next
      print t "\t" out
    }' "$2" "$2"
}

do_maillog() (
  local who="${1:-}" hours="${2:-}" tmp rows n
  [[ -n "$MAIL_DOMAIN" ]] || die "Сначала выполните установку."
  container_running stalwart-mail || die "Stalwart не запущен."
  if [[ "$who" =~ ^[0-9]+$ ]]; then hours="$who"; who=""; fi
  if [[ -z "$who" ]] && has_tty && [[ -z "$hours" ]]; then
    ask who "Адрес (Enter — все письма)" ""
  fi
  [[ -z "$who" ]] || who=$(mb_addr "$who")
  hours="${hours:-24}"
  [[ "$hours" =~ ^[0-9]+$ && "$hours" -gt 0 ]] || die "Период — число часов."
  tmp=$(mktemp)
  trap 'rm -f "$tmp"' EXIT
  docker logs --since "${hours}h" stalwart-mail >"$tmp" 2>&1 || true
  rows=$(maillog_parse "$who" "$tmp" | tail -n "${MAILLOG_LINES:-60}")
  hdr "📜 ЖУРНАЛ ПИСЕМ${who:+ · $who} · $hours ч"
  if [[ -z "$rows" ]]; then
    note "Событий нет${who:+ для $who}."
  else
    n=$(wc -l <<<"$rows")
    paste <(cut -f1 <<<"$rows" | date -f - '+%d.%m %H:%M:%S' 2>/dev/null) <(cut -f2- <<<"$rows") \
      | while IFS=$'\t' read -r t ic tx; do printf '   %s%s%s  %s %s\n' "$C_D" "$t" "$C_0" "$ic" "$tx"; done
    (( n < ${MAILLOG_LINES:-60} )) || note "Показаны последние ${MAILLOG_LINES:-60} событий (больше: MAILLOG_LINES=200 js-mail maillog ...)."
  fi
  note "📥 принято · ✅ доставлено · 🗑️ спам · ⛔ отклонено · ⏳ не доставлено (повтор) · ↪️ пересылка/автоответ"
  if [[ -n "$who" ]]; then
    note "Письмо не пришло, а в журнале его нет? Отправитель не дошёл до сервера: проверьте MX-запись"
    note "(js-mail dns), проброс порта 25 на роутере (js-mail ports) и попросите отправителя повторить."
  fi
)

# Письма, попавшие в «Спам»: «messageId<TAB>отправитель», копии (пересылка, несколько получателей) — один раз
spam_msgs() {
  grep -F '(message-ingest.spam)' "$1" | sed -n 's/.* from = "\([^"]*\)".* messageId = "\([^"]*\)".*/\2\t\1/p' | sort -u -t$'\t' -k1,1
}

# mail_stats ЧАСОВ — «принято<TAB>отправлено<TAB>спам<TAB>отклонено<TAB>журнал_с<TAB>топ спама»
# Журнал контейнера ограничен 30 МБ: если он короче периода, «журнал_с» — его начало.
mail_stats() {
  local tmp hours="${1:-168}" first from=""
  container_running stalwart-mail || return 1
  tmp=$(mktemp)
  docker logs --since "${hours}h" stalwart-mail >"$tmp" 2>&1 || true
  first=$(head -n 1 "$tmp" | cut -d' ' -f1)
  if [[ -n "$first" ]] && (( $(date -d "$first" +%s 2>/dev/null || date +%s) > $(date +%s) - hours * 3600 + 7200 )); then
    from=$(date -d "$first" '+%d.%m %H:%M' 2>/dev/null || true)
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$(grep -F '(queue.message-queued)' "$tmp" | grep -cF 'listenerId = "smtp"')" \
    "$(grep -cF '(queue.authenticated-message-queued)' "$tmp")" \
    "$(spam_msgs "$tmp" | wc -l)" \
    "$(maillog_parse "" "$tmp" | grep -c '⛔')" \
    "$from" \
    "$(spam_msgs "$tmp" | cut -f2 | sort | uniq -c | sort -rn | head -n 3 \
       | awk '{ printf "%s%s (%s)", (NR > 1 ? ", " : ""), $2, $1 }')"
  rm -f "$tmp"
}

# Последнее письмо, принятое на порт 25 с внешнего (не частного) адреса: «unix-время IP» или пусто
last_inbound_external() {
  docker logs --since "${1:-168}h" stalwart-mail 2>&1 \
    | grep -F '(queue.message-queued)' | grep -F 'listenerId = "smtp"' \
    | grep -vE 'remoteIp = (127\.|10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|::1|f[cd]|fe80)' \
    | tail -n 1 | sed -nE 's/^([^ ]+) .*remoteIp = ([^,]+),.*/\1 \2/p' \
    | while read -r t a; do printf '%s %s\n' "$(date -d "$t" +%s 2>/dev/null || echo 0)" "$a"; done
}

# ----------------------------------------------------------------------------
# Пользователи Nextcloud для ящиков (веб-почта подключается по email и паролю)
# ----------------------------------------------------------------------------
# uid пользователей Nextcloud, у которых указан этот email
nc_users_by_email() {
  nc_occ user:list --info --output=json 2>/dev/null \
    | jq -r --arg e "${1,,}" 'to_entries[] | select((.value.email // "" | ascii_downcase) == $e) | .key' 2>/dev/null || true
}

nc_occ_pass() {
  local pass="$1"
  shift
  OC_PASS="$pass" docker exec -e OC_PASS --user www-data nextcloud-aio-nextcloud php occ "$@"
}

nc_user_add() {
  local addr="$1" name="$2" pass="$3" out
  nc_ready || return 0
  if [[ -n "$(nc_users_by_email "$addr")" ]] || nc_occ user:info "$addr" >/dev/null 2>&1; then
    note "Пользователь Nextcloud с адресом $addr уже есть — его не трогаю."
    return 0
  fi
  if ! out=$(nc_occ_pass "$pass" user:add --password-from-env --display-name="${name:-$addr}" "$addr" 2>&1); then
    warn "Nextcloud не создал пользователя $addr: $(tail -n 2 <<<"$out" | tr '\n' ' ')"
    note "Частая причина — политика паролей Nextcloud. Создайте пользователя в Nextcloud вручную с email $addr."
    return 0
  fi
  nc_occ user:setting "$addr" settings email "$addr" >/dev/null 2>&1 || warn "Nextcloud: не удалось указать email у $addr."
  ok "Nextcloud: пользователь $addr создан — тот же пароль, почта откроется в приложении «Почта»."
}

nc_user_passwd() {
  local addr="$1" pass="$2" u out
  nc_ready || return 0
  while read -r u; do
    [[ -n "$u" ]] || continue
    if out=$(nc_occ_pass "$pass" user:resetpassword --password-from-env "$u" 2>&1); then
      ok "Nextcloud: пароль пользователя $u тоже изменён (веб-почта продолжит работать)."
    else
      warn "Nextcloud не сменил пароль $u: $(tail -n 2 <<<"$out" | tr '\n' ' ')"
    fi
  done < <(nc_users_by_email "$addr")
}

nc_user_del() {
  local addr="$1" u
  nc_ready || return 0
  while read -r u; do
    [[ -n "$u" ]] || continue
    if [[ "${MB_DEL_NC:-}" == "1" ]] || confirm "Удалить и пользователя Nextcloud «$u» вместе с его файлами?"; then
      nc_occ user:delete "$u" >/dev/null 2>&1 && ok "Nextcloud: пользователь $u удалён." || warn "Nextcloud не удалил $u."
    else
      note "Пользователь Nextcloud «$u» оставлен (его файлы сохранены)."
    fi
  done < <(nc_users_by_email "$addr")
}

# ---- Пароли приложений -------------------------------------------------------
# Отдельный пароль для каждой почтовой программы: потерянный телефон отключается
# одним паролем, основной пароль ящика менять не нужно.
ap_list_json() {
  jm "$(jq -cn --arg a "$1" '[["x:AppPassword/query", {accountId: $a}, "0"],
      ["x:AppPassword/get", {accountId: $a, "#ids": {resultOf: "0", name: "x:AppPassword/query", path: "/ids"}}, "1"]]')" \
    | jr 1 | jq -c '.list | sort_by(.createdAt)'
}

ap_show() {
  local addr="$1" list="$2"
  if jq -e 'length == 0' >/dev/null <<<"$list"; then
    kv "🔑" "Пароли приложений" "нет — программы входят с основным паролем ящика"
    return 0
  fi
  printf '   %s🔑 Пароли приложений %s%s\n' "$C_B" "$addr" "$C_0"
  jq -r 'to_entries[] | "\(.key + 1)\t\(.value.description // "без названия")\t\(.value.createdAt // "" | .[8:10] + "." + .[5:7] + "." + .[0:4])"' <<<"$list" \
    | while IFS=$'\t' read -r n d c; do
        printf '   %3s) %s%*s %sсоздан %s%s\n' "$n" "$d" "$(( ${#d} < 32 ? 32 - ${#d} : 0 ))" '' "$C_D" "$c" "$C_0"
      done
}

# mb_apppass АДРЕС [list | add [название] | del <номер>]
mb_apppass() {
  local addr="${1:-}" act="${2:-}" arg="${3:-}" id list out sec pid n
  mb_ask_addr addr "js-mail mailbox apppass <ящик> [list | add <название> | del <номер>]"
  mb_need_stalwart
  id=$(mb_find "$addr")
  list=$(ap_list_json "$id") || die "Stalwart не вернул пароли приложений."
  if [[ -z "$act" ]]; then
    ap_show "$addr" "$list"
    has_tty || return 0
    ask act "a — добавить пароль, d — удалить, Enter — назад" ""
    case "$act" in a|A|ф|Ф) act=add ;; d|D|в|В) act=del ;; *) return 0 ;; esac
  fi
  case "$act" in
    list|ls) ap_show "$addr" "$list" ;;
    add|new)
      if [[ -z "$arg" ]]; then
        has_tty || die "Укажите название: js-mail mailbox apppass $addr add \"Телефон\""
        ask arg "Для какой программы или устройства (например, Телефон Ивана)" "Почтовая программа"
      fi
      out=$(jm "$(jq -cn --arg a "$id" --arg d "$arg" '[["x:AppPassword/set", {accountId: $a, create: {p: {description: $d}}}, "0"]]')") \
        || die "Stalwart не создал пароль (у ящика не больше 5 паролей приложений; лишние удалите)."
      sec=$(jq -r '.methodResponses[0][1].created.p.secret // empty' <<<"$out")
      [[ -n "$sec" ]] || die "Stalwart не вернул пароль."
      ok "Пароль приложения «$arg» для $addr создан."
      kv "👤" "Логин" "$addr"
      kv "🔐" "Пароль" "$sec"
      note "Он показывается только сейчас: вставьте его в программу вместо основного пароля ящика."
      note "IMAP $MAIL_HOSTNAME:993 SSL/TLS · SMTP $MAIL_HOSTNAME:465 SSL/TLS"
      note "Отключить устройство: js-mail mailbox apppass $addr del <номер> — основной пароль менять не нужно." ;;
    del|rm|delete)
      if [[ -z "$arg" ]]; then
        ap_show "$addr" "$list"
        jq -e 'length > 0' >/dev/null <<<"$list" || return 0
        has_tty || die "Укажите номер: js-mail mailbox apppass $addr del <номер>"
        ask arg "Номер пароля для удаления (Enter — отмена)" ""
        [[ -n "$arg" ]] || return 0
      fi
      [[ "$arg" =~ ^[0-9]+$ ]] || die "Номер — цифра из списка: js-mail mailbox apppass $addr"
      n=$(jq 'length' <<<"$list")
      (( arg >= 1 && arg <= n )) || die "Нет пароля с номером $arg (всего: $n)."
      pid=$(jq -r --argjson i "$(( arg - 1 ))" '.[$i].id' <<<"$list")
      jm "$(jq -cn --arg a "$id" --arg p "$pid" '[["x:AppPassword/set", {accountId: $a, destroy: [$p]}, "0"]]')" >/dev/null \
        || die "Stalwart не удалил пароль."
      ok "Пароль «$(jq -r --argjson i "$(( arg - 1 ))" '.[$i].description // ""' <<<"$list")» удалён: с ним больше не войти." ;;
    *) die "Использование: js-mail mailbox apppass <ящик> [list | add <название> | del <номер>]" ;;
  esac
}

# ---- Заполнение ящиков ---------------------------------------------------------
QUOTA_WARN_PCT=90
QUOTA_STATE="$BASE_DIR/quota-warned"

# Ящики с квотой: «адрес<TAB>id<TAB>занято<TAB>квота»
mb_quota_usage() {
  st_cli query account --fields id,emailAddress,usedDiskQuota,quotas --json 2>/dev/null \
    | jq -r 'select((.quotas.maxDiskQuota // 0) > 0)
        | [(.emailAddress // ""), .id, (.usedDiskQuota // 0), .quotas.maxDiskQuota] | map(tostring) | join("\t")' 2>/dev/null
}

# mail_to_inbox ID_ЯЩИКА АДРЕС ТЕМА ТЕКСТ — служебное письмо прямо во «Входящие»
# (без SMTP: доходит, даже если исходящая почта не работает)
mail_to_inbox() {
  local box
  box=$(jm_role_box "$1" inbox 2>/dev/null) || return 1
  [[ -n "$box" ]] || return 1
  jm "$(jq -cn --arg a "$1" --arg b "$box" --arg to "$2" --arg f "postmaster@${2#*@}" --arg s "$3" --arg t "$4" '
    [["Email/set", {accountId: $a, create: {m: {mailboxIds: {($b): true}, keywords: {},
       from: [{name: "JS Mail", email: $f}], to: [{email: $to}], subject: $s,
       bodyValues: {t: {value: $t}}, textBody: [{partId: "t", type: "text/plain"}]}}}, "0"]]')" >/dev/null 2>&1
}

# quota_notify_owner АДРЕС ID ЗАНЯТО КВОТА ПРОЦЕНТ — письмо владельцу при 90% и 98%
# (по одному разу; после очистки ниже 85% счётчик сбрасывается)
quota_notify_owner() {
  local a="$1" id="$2" u="$3" t="$4" p="$5" lv=0 was=0 text
  if (( p >= 98 )); then lv=98; elif (( p >= QUOTA_WARN_PCT )); then lv=$QUOTA_WARN_PCT; fi
  if [[ -r "$QUOTA_STATE" ]]; then was=$(awk -v a="$a" '$1 == a { print $2 }' "$QUOTA_STATE"); fi
  was="${was:-0}"
  if (( lv == 0 )); then
    if (( was > 0 && p < 85 )); then
      awk -v a="$a" '$1 != a' "$QUOTA_STATE" >"$QUOTA_STATE.tmp" && mv "$QUOTA_STATE.tmp" "$QUOTA_STATE"
    fi
    return 0
  fi
  (( lv > was )) || return 0
  text="Здравствуйте!

Ваш почтовый ящик $a заполнен на $p%: занято $(human_bytes "$u") из $(human_bytes "$t").
Когда место закончится, новые письма перестанут приходить: отправители получат отказ.

Что сделать:
• удалите ненужные письма, особенно с большими вложениями;
• очистите папки «Корзина» и «Спам»;
• или попросите администратора увеличить размер ящика.

— JS Mail, $MAIL_HOSTNAME"
  if mail_to_inbox "$id" "$a" "⚠️ Почтовый ящик заполнен на $p%" "$text"; then
    { [[ -r "$QUOTA_STATE" ]] && awk -v a="$a" '$1 != a' "$QUOTA_STATE"; printf '%s %s\n' "$a" "$lv"; } >"$QUOTA_STATE.tmp"
    mv "$QUOTA_STATE.tmp" "$QUOTA_STATE"
  fi
}

do_mailbox() (
  local sub="${1:-list}"
  [[ -n "$MAIL_DOMAIN" ]] || die "Сначала выполните установку."
  shift || true
  case "$sub" in
    list|ls)        mb_list ;;
    add|create)     mb_add "$@" ;;
    passwd|password) mb_passwd "$@" ;;
    del|delete|rm|remove) mb_del "$@" ;;
    alias)          mb_alias "$@" ;;
    quota)          mb_quota "$@" ;;
    forward|fwd)    mb_forward "$@" ;;
    vacation|away)  mb_vacation "$@" ;;
    apppass|app)    mb_apppass "$@" ;;
    send)           mb_send "$@" ;;
    copy|cp)        mb_copy "$@" ;;
    rename|move|mv) mb_rename "$@" ;;
    *) die "Использование: js-mail mailbox list | add <адрес> [имя] | passwd <адрес> | alias <адрес> add|del <псевдоним> | quota <адрес> <ГБ> | forward <адрес> <куда>|off | vacation <адрес> on|off | apppass <адрес> [add|del] | send <адрес> on|off | copy <откуда> <куда> [--move] [--merge] | rename <адрес> <новый адрес|@домен> | del <адрес>" ;;
  esac
)

mailbox_submenu() {
  local c
  SUBMENU_BACK=0
  local h="${C_D}" z="${C_0}" pend
  pend=$(req_count)
  if (( pend > 0 )); then pend="  ${C_Y}⏳ заявок: $pend${z}"; else pend=""; fi
  printf '\n📮 Почтовые ящики\n'
  printf '%s  ── Ящики ─────────────────────────────%s\n' "$h" "$z"
  printf '  1) 📋 Список ящиков\n  2) ➕ Создать ящик\n  3) 🔐 Сменить пароль\n'
  printf '  4) 🏷️  Псевдонимы (добавить / удалить)\n  5) 📏 Квота\n'
  printf ' 16) 🔀 Сменить адрес или домен ящика\n 12) ➖ Удалить ящик\n'
  printf '%s  ── Письма ────────────────────────────%s\n' "$h" "$z"
  printf '  6) ↪️  Пересылка\n  7) 🏖️  Автоответ (отпуск)\n 10) 📜 Журнал писем ящика\n'
  printf ' 15) 📦 Скопировать письма в другой ящик\n'
  printf '%s  ── Спам и безопасность ───────────────%s\n' "$h" "$z"
  printf '  8) 🗑️  Спам за сутки\n  9) ✅ Не спам: доверенный отправитель\n'
  printf ' 11) 🔑 Пароли приложений (для телефона, Outlook…)\n'
  printf ' 13) ⛔ Запретить / разрешить отправку\n 14) 🚨 Порог подозрительной рассылки\n'
  printf '%s  ── Через MAX ─────────────────────────%s\n' "$h" "$z"
  printf ' 17) 🙋 Регистрация пользователей, приглашения%s\n' "$pend"
  printf '\n  0) ↩️  Назад\n'
  read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
  case "$c" in
    1) run_action do_mailbox list ;;
    2) run_action do_mailbox add ;;
    3) run_action do_mailbox passwd ;;
    4) run_action do_mailbox alias ;;
    5) run_action do_mailbox quota ;;
    6) run_action do_mailbox forward ;;
    7) run_action do_mailbox vacation ;;
    8) run_action do_spam list ;;
    9) run_action do_spam allow ;;
    10) run_action do_maillog ;;
    11) run_action do_mailbox apppass ;;
    12) run_action do_mailbox del ;;
    13) run_action do_mailbox send ;;
    14) run_action do_send_limit ;;
    15) run_action do_mailbox copy ;;
    16) run_action do_mailbox rename ;;
    17) selfreg_submenu; SUBMENU_BACK=0 ;;
    *) SUBMENU_BACK=1 ;;
  esac
}

# ============================================================================
# Тест доставки: письмо с временного ящика, слежение за очередью, отчёт SPF/DKIM/DMARC
# ============================================================================
TEST_VERIFIER="check-auth@verifier.port25.com"
TEST_USER="js-mail-test"

# mail_curl URL ЛОГИН ПАРОЛЬ [аргументы curl] — к своему Stalwart через 127.0.0.1
# (сертификат выписан на имя сервера, поэтому --resolve; -k — если сертификат ещё самоподписанный)
mail_curl() {
  local url="$1" user="$2" pass="$3" port
  shift 3
  port="${url#*://*:}"; port="${port%%/*}"
  curl -sS -k -m 60 --resolve "$MAIL_HOSTNAME:$port:127.0.0.1" --url "$url" \
    -K <(printf 'user = %s\n' "$(curl_cfg_q "$user:$pass")") "$@"
}

# UID писем во «Входящих»
mail_uids() {
  mail_curl "imaps://$MAIL_HOSTNAME:993/INBOX" "$1" "$2" -X 'UID SEARCH ALL' 2>/dev/null \
    | tr -d '\r' | sed -n 's/^\* SEARCH//p' | tr -s ' ' '\n' | grep -E '^[0-9]+$' || true
}

# ---- Проверка доставки в Россию: Яндекс и Mail.ru ----------------------------
# Сервер разговаривает с их почтовыми серверами до DATA (письмо не отправляется) и
# проверяет записи DNS, на которые они смотрят: PTR, SPF, DKIM, DMARC.
smtp_read() { # FD → «код текст» (многострочный ответ склеивается)
  local fd="$1" line="" all=""
  while IFS= read -r -t 20 line <&"$fd"; do
    line="${line%$'\r'}"; all+="${line:4} "
    [[ "${line:3:1}" == "-" ]] || break
  done
  if [[ "$line" =~ ^[0-9]{3} ]]; then printf '%s %s\n' "${line:0:3}" "${all% }"; else echo "000 нет ответа"; fi
}
smtp_probe() { # MX HELO ОТ КОМУ → строки «шаг код текст»; код 0 — сервер готов принять письмо
  local fd r step rc=0
  timeout 12 bash -c ': <>"/dev/tcp/$1/25"' _ "$1" 2>/dev/null || { echo "conn 000 порт 25 не отвечает"; return 1; }
  { exec {fd}<>"/dev/tcp/$1/25"; } 2>/dev/null || { echo "conn 000 не удалось подключиться к порту 25"; return 1; }
  r=$(smtp_read "$fd"); echo "conn $r"
  if [[ "$r" == 220* ]]; then
    for step in "EHLO $2" "MAIL FROM:<$3>" "RCPT TO:<$4>"; do
      printf '%s\r\n' "$step" >&"$fd"
      r=$(smtp_read "$fd"); echo "${step%% *} $r"
      [[ "$r" == 2* ]] || { rc=1; break; }
    done
    { printf 'QUIT\r\n' >&"$fd"; } 2>/dev/null; smtp_read "$fd" >/dev/null
  else rc=1; fi
  exec {fd}>&-
  return "$rc"
}
do_test_ru() {
  local dom="${1:-}" ip ptr res dk p bad=0 name mxd rcpt out step code txt
  dns_init
  [[ -n "$dom" ]] || dom=$(mail_domains | head -n 1)
  [[ -n "$dom" ]] || die "Нет почтовых доменов"
  ip=$(public_ip)
  hdr "🇷🇺 ДОСТАВКА В ЯНДЕКС И MAIL.RU"
  echo " Сервер $MAIL_HOSTNAME · IP $ip · домен $dom"
  echo
  echo " Записи DNS, которые проверяют Яндекс и Mail.ru:"
  ptr=$(dnsq +short -x "$ip" 2>/dev/null | head -n 1 | sed 's/\.$//')
  if relay_configured; then ok "PTR не важен: письма уходят через релей $RELAY_HOST"
  elif [[ "${ptr,,}" == "${MAIL_HOSTNAME,,}" ]]; then ok "PTR: $ip → $ptr"
  elif [[ -n "$ptr" ]]; then warn "PTR: $ip → $ptr, а нужно $MAIL_HOSTNAME — попросите провайдера поменять"; bad=1
  else warn "PTR для $ip нет — Mail.ru и Яндекс часто отклоняют такие письма; PTR настраивает провайдер"; bad=1; fi
  if ! relay_configured && ! grep -qxF "$ip" <<<"$(dnsq +short A "$MAIL_HOSTNAME" 2>/dev/null)"; then
    warn "$MAIL_HOSTNAME не указывает на $ip — имя в приветствии (EHLO) не совпадёт с IP"; bad=1
  fi
  res=$(dnsq +short TXT "$dom" 2>/dev/null | sed 's/" "//g; s/"//g' | grep -i 'v=spf1' | head -n 1)
  if [[ -z "$res" ]]; then warn "SPF для $dom нет — письма попадут в спам"; bad=1
  elif [[ "$res" == *"+all"* ]]; then warn "SPF $dom разрешает отправку всем (+all) — замените на -all"; bad=1
  else ok "SPF: $res"; fi
  dk=$(zone_records "$DNS_DIR/$dom.zone" 2>/dev/null | awk -F'\t' '$1 ~ /\._domainkey\./ {print $1}' | head -n 1)
  if [[ -z "$dk" ]]; then note "DKIM: не знаю селектор — js-mail dns покажет записи"
  elif grep -q 'DKIM1' <<<"$(dnsq +short TXT "$dk" 2>/dev/null)"; then ok "DKIM: $dk опубликован"
  else warn "DKIM: нет записи $dk — без подписи Яндекс и Mail.ru не доверяют письмам"; bad=1; fi
  res=$(dnsq +short TXT "_dmarc.$dom" 2>/dev/null | sed 's/" "//g; s/"//g' | grep -i 'v=DMARC1' | head -n 1)
  if [[ -z "$res" ]]; then warn "DMARC для $dom нет — Mail.ru без него чаще кладёт письма в спам"; bad=1
  else
    p=$(sed -n 's/.*[; ]p=\([a-z]*\).*/\1/p' <<<" $res")
    ok "DMARC: p=${p:-?}"
  fi
  echo
  if relay_configured; then
    note "Письма уходят через релей $RELAY_HOST — Яндекс и Mail.ru видят его IP, а не этот сервер."
    note "Прямой разговор с их серверами пропускаю."
  else
    for name in yandex.ru mail.ru; do
      mxd=$(dnsq +short MX "$name" 2>/dev/null | sort -n | awk '{print $2; exit}' | sed 's/\.$//')
      [[ -n "$mxd" ]] || { [[ "$name" == yandex.ru ]] && mxd=mx.yandex.ru || mxd=mxs.mail.ru; }
      rcpt="postmaster@$name"
      echo " $(if [[ "$name" == yandex.ru ]]; then echo Яндекс; else echo Mail.ru; fi) ($mxd):"
      if out=$(smtp_probe "$mxd" "$MAIL_HOSTNAME" "postmaster@$dom" "$rcpt"); then
        ok "сервер готов принять письмо (EHLO, MAIL FROM, RCPT — 250)"
      else
        read -r step code txt < <(tail -n 1 <<<"$out")
        case "$step:$code" in
          conn:000) bad=1; warn "нет соединения с портом 25 — похоже, провайдер закрыл исходящий порт 25; подключите SMTP-релей (js-mail relay)" ;;
          conn:*)   bad=1; warn "сервер отказал сразу при подключении ($code): ${txt:0:220}" ;;
          EHLO:*)   bad=1; warn "не принял приветствие $MAIL_HOSTNAME ($code): ${txt:0:220}" ;;
          MAIL:*)   bad=1; warn "отказал отправителю — вероятно, IP или домен в чёрном списке ($code): ${txt:0:220}" ;;
          RCPT:*)   if [[ "$txt" =~ [Ss]pam|[Bb]lock|[Rr]eject|[Pp]olicy|blacklist ]]; then bad=1; warn "отказал получателю ($code): ${txt:0:220}"
                    else ok "отправителя принял; получатель $rcpt отклонён ($code) — для проверки это не важно"; fi ;;
          *)        bad=1; warn "ошибка ($code): ${txt:0:220}" ;;
        esac
      fi
    done
  fi
  echo
  if (( bad )); then warn "Есть замечания — письма в Яндекс и Mail.ru могут не доходить или попадать в спам."; return 1; fi
  ok "Яндекс и Mail.ru готовы принимать письма с этого сервера."
}

do_test_send() (
  local to="${1:-}" verifier=0 addr did old id="" pass tmp out q st last="" i gone=0 uid body
  [[ -n "$MAIL_HOSTNAME" ]] || die "Сначала выполните установку."
  mb_need_stalwart
  if [[ -z "$to" ]] && has_tty; then
    note "Письмо уйдёт с временного ящика $TEST_USER@$MAIL_DOMAIN (он удалится после проверки)."
    note "Enter — автопроверка: письмо уйдёт в сервис port25.com, он пришлёт отчёт о SPF, DKIM и спаме."
    ask to "Или адрес получателя (ваш Gmail, Яндекс…)" ""
  fi
  if [[ -z "$to" ]]; then to="$TEST_VERIFIER"; verifier=1; fi
  [[ "$to" =~ ^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$ ]] || die "Некорректный адрес: $to"
  addr="$TEST_USER@$MAIL_DOMAIN"
  did=$(st_domain_id "$MAIL_DOMAIN")
  [[ -n "$did" ]] || die "Домена $MAIL_DOMAIN нет в Stalwart."
  old=$(mb_resolve "$addr")
  if [[ -n "$old" ]]; then st_cli delete account --ids "$old" >/dev/null 2>&1 || true; fi
  pass=$(gen_password)
  tmp=$(mktemp)
  trap 'rm -f "$tmp"; if [[ -n "$id" ]]; then st_cli delete account --ids "$id" >/dev/null 2>&1 || true; fi' EXIT
  st_cli create account --field '@type=User' --field name="$TEST_USER" --field domainId="$did" \
    --field 'description=js-mail: тест доставки (удаляется автоматически)' \
    --field "credentials=$(jq -cn --arg p "$pass" '{"0": {"@type": "Password", secret: $p}}')" >/dev/null 2>&1 \
    || die "Не удалось создать временный ящик $addr."
  id=$(mb_resolve "$addr")
  [[ -n "$id" ]] || die "Временный ящик не найден после создания."

  {
    printf 'Date: %s\r\n' "$(LC_ALL=C date -R)"
    printf 'From: js-mail <%s>\r\n' "$addr"
    printf 'To: <%s>\r\n' "$to"
    printf 'Subject: =?UTF-8?B?%s?= (%s)\r\n' "$(printf '%s' 'js-mail: проверка доставки' | base64 -w0)" "$MAIL_HOSTNAME"
    printf 'Message-ID: <js-mail-test.%s.%s@%s>\r\n' "$(date +%s)" "$RANDOM" "$MAIL_HOSTNAME"
    printf 'MIME-Version: 1.0\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Transfer-Encoding: 8bit\r\n\r\n'
    printf 'Тестовое письмо js-mail %s с сервера %s.\r\n\r\n' "$JS_VERSION" "$MAIL_HOSTNAME"
    printf 'Если вы его видите, отправка почты работает.\r\n'
    printf 'Gmail: «⋮» → «Показать оригинал» — SPF, DKIM и DMARC должны быть PASS.\r\n'
    printf 'Яндекс: «⋯» → «Свойства письма» — строки spf=pass, dkim=pass, dmarc=pass.\r\n'
  } >"$tmp"

  # Пробные письма прошлых тестов, застрявшие в очереди, мешают следить за новым — убираем их
  for i in $(st_cli query queuedmessage --where returnPath="$addr" --fields id --json 2>/dev/null | jq -r '.id // empty' 2>/dev/null); do
    [[ "$i" =~ ^[A-Za-z0-9]+$ ]] && st_cli delete queuedmessage --ids "$i" >/dev/null 2>&1
  done
  step "✉️  Отправка: $addr → $to"
  out=$(mail_curl "smtps://$MAIL_HOSTNAME:465" "$addr" "$pass" --mail-from "$addr" --mail-rcpt "$to" --upload-file "$tmp" 2>&1) \
    || die "Сервер не принял письмо: $out"
  ok "Stalwart принял письмо (вход по паролю и порт 465 работают)."
  if relay_configured; then log "Отправка идёт через релей $RELAY_HOST:$RELAY_PORT."; fi

  log "Слежу за очередью отправки (до 3 минут)..."
  for i in $(seq 1 36); do
    q=$(st_cli query queuedmessage --where returnPath="$addr" --fields id,recipients --json 2>/dev/null || true)
    if [[ -z "$q" ]]; then gone=1; break; fi
    st=$(jq -r '.recipients | to_entries[0].value.status | "\(.["@type"] // "?")\t\(.errorMessage // .responseMessage // .reason // "")"' <<<"$q" 2>/dev/null | head -n 1)
    if [[ "$st" != "$last" && "${st%%$'\t'*}" != "Scheduled" ]]; then
      if [[ "${st#*$'\t'}" =~ [Cc]ertificate|TLS ]]; then
        note "У сервера получателя неисправный сертификат TLS — Stalwart повторит отправку без его проверки."
      else
        warn "Попытка не удалась: ${st#*$'\t'}"
      fi
      last="$st"
    fi
    sleep 5
  done
  if [[ $gone -eq 0 ]]; then
    err "За 3 минуты письмо не ушло — оно остаётся в очереди, Stalwart будет повторять попытки."
    [[ -n "$last" ]] && err "Последняя ошибка: ${last#*$'\t'}"
    if [[ "$last" =~ DNS\ resolution|lookup\ error ]] && [[ -n "$(docker_dns_stale)" ]]; then
      note "У почты нет DNS: Docker запустился раньше, чем сеть выдала DNS. Исправление: js-mail health"
      note "(перезапустит контейнеры), затем письмо из очереди уйдёт само."
    elif [[ "$last" =~ DNS\ resolution|lookup\ error ]]; then
      note "Почта не смогла найти сервер получателя в DNS. Проверьте домен получателя и DNS сервера: js-mail health."
    elif relay_configured; then
      note "Проверьте релей: js-mail relay test, и что домен $MAIL_DOMAIN подтверждён в сервисе релея."
    else
      note "Частые причины: провайдер закрыл исходящий порт 25 (js-mail health, раздел «Порты»)"
      note "или получатель отклоняет письма без PTR. Решение — SMTP-релей: js-mail relay setup"
    fi
    exit 1
  fi
  ok "Письмо ушло из очереди."

  # Отказ (bounce) приходит во «Входящие» временного ящика почти сразу
  sleep 5
  uid=$(mail_uids "$addr" "$pass" | head -n 1)
  if [[ -n "$uid" && $verifier -eq 0 ]]; then
    body=$(mail_curl "imaps://$MAIL_HOSTNAME:993/INBOX/;UID=$uid" "$addr" "$pass" 2>/dev/null || true)
    err "Сервер получателя вернул письмо (отказ):"
    grep -aiE '^(Subject:|Diagnostic-Code:|Status:)|[45][0-9][0-9][ -][0-9]\.[0-9]' <<<"$body" | head -n 8 | sed 's/^/   /'
    exit 1
  fi
  if [[ $verifier -eq 0 ]]; then
    ok "Сервер получателя принял письмо. Проверьте ящик $to (и папку «Спам»)."
    note "В заголовках письма SPF, DKIM и DMARC должны быть PASS."
    return 0
  fi

  log "Жду отчёт от port25.com (до 3 минут)..."
  for i in $(seq 1 18); do
    uid=$(mail_uids "$addr" "$pass" | tail -n 1)
    [[ -n "$uid" ]] && break
    sleep 10
  done
  if [[ -z "$uid" ]]; then
    warn "Отчёт не пришёл. Письмо ушло, но проверьте приём почты (порт 25 из интернета, MX — js-mail dns)"
    warn "или отправьте тест на свой адрес: js-mail test-send ваш@gmail.com"
    exit 1
  fi
  body=$(mail_curl "imaps://$MAIL_HOSTNAME:993/INBOX/;UID=$uid" "$addr" "$pass" 2>/dev/null || true)
  hdr "📋 ОТЧЁТ PORT25.COM"
  local line res name icon fails=0
  while IFS= read -r line; do
    line="${line%$'\r'}"
    name="${line%%check:*}"; name="${name//\"/}"; name="${name%"${name##*[![:space:]]}"}"
    res="${line##*check:}"; res="${res//[[:space:]]/}"
    case "$res" in
      pass|ham|none|neutral) icon="✅" ;;
      *) icon="❌"; fails=$((fails + 1)) ;;
    esac
    printf '   %s %-14s %s\n' "$icon" "$name" "$res"
  done < <(grep -aE '^[A-Za-z"]+[A-Za-z" ]* check: +[a-z]+' <<<"$body" | head -n 8)
  ok "Ответ пришёл — значит, и приём почты из интернета работает."
  if (( fails > 0 )); then
    warn "Есть непройденные проверки:"
    note "  SPF fail — нет/неверная SPF-запись (js-mail dns); при релее — нет include сервиса."
    note "  DKIM fail — нет DKIM-записи (js-mail dns). iprev fail — нет PTR (провайдер) → релей."
    note "  SpamAssassin spam — подробности в отчёте; обычно из-за PTR или домена без истории."
    exit 1
  fi
  ok "Все проверки пройдены 🎉"
)

# ============================================================================
# Память и виртуализация
# ============================================================================
check_memory() {
  local mem_mb
  mem_mb=$(awk '/^MemTotal:/{printf "%d", $2/1024}' /proc/meminfo)
  if (( mem_mb < 3500 )); then
    warn "RAM ${mem_mb} МБ. Для почты и Nextcloud рекомендуется от 4 ГБ."
    warn "  В мастере AIO отключите офисный пакет (Collabora/OnlyOffice), ClamAV, Fulltextsearch"
    warn "  и Talk Recording — каждый требует около 1 ГБ."
  else
    ok "RAM ${mem_mb} МБ."
  fi
}

# Виртуальная машина KVM (Proxmox и др.): агент для корректного выключения и показа IP
setup_guest_agent() {
  local virt dev=/dev/virtio-ports/org.qemu.guest_agent.0
  virt=$(systemd-detect-virt 2>/dev/null || true)
  [[ "$virt" == "kvm" || "$virt" == "qemu" ]] || return 0
  step "Гостевой агент QEMU ($virt)"
  # Без канала агента служба до 90 секунд ждёт устройство (и при установке пакета тоже),
  # поэтому без него ничего не ставим, а только подсказываем
  if [[ ! -e "$dev" ]]; then
    warn "В ВМ нет канала гостевого агента — пропускаю. Чтобы Proxmox видел IP и корректно выключал ВМ:"
    warn "  ВМ → Options → QEMU Guest Agent → Use QEMU Guest Agent, затем выключите и включите ВМ"
    warn "  и повторите «js-mail install» (или: apt install qemu-guest-agent)."
    return 0
  fi
  if ! dpkg -s qemu-guest-agent >/dev/null 2>&1; then
    timeout 300 apt-get install -y qemu-guest-agent >/dev/null 2>&1 || { warn "Не удалось установить qemu-guest-agent."; return 0; }
  fi
  if timeout 30 systemctl start qemu-guest-agent >/dev/null 2>&1; then
    ok "qemu-guest-agent работает."
  else
    warn "qemu-guest-agent не запустился: journalctl -u qemu-guest-agent"
  fi
}

# ============================================================================
# Диагностика
# ============================================================================
do_health() (
  local cron_mode="${1:-}"
  local -a keys=() problems=()
  set +e
  set +o pipefail

  # На экране раздел копится и выводится целиком: если всё в порядке — одной строкой
  # (--full — все проверки). Пока раздел проверяется, крутится индикатор.
  local full=0 h_title="" h_ok=0 h_iss=0 h_gap=1
  local -a h_lines=() warns=()
  [[ "$cron_mode" == "--full" || "${HEALTH_FULL:-0}" == "1" ]] && { full=1; cron_mode=""; }
  quiet() { [[ "$cron_mode" == "--cron" || "${HEALTH_QUIET:-0}" == "1" ]]; }
  hflush() {
    [[ -n "$h_title" ]] || return 0
    spin_stop
    if (( h_iss == 0 && full == 0 && h_ok > 0 )); then
      h_gap=0
      if (( h_ok == 1 )); then
        printf ' %s✔%s %s%s%s %s· %s%s\n' "$C_G" "$C_0" "$C_B" "$h_title" "$C_0" "$C_D" "${h_lines[0]#*$'\t'}" "$C_0"
      else
        printf ' %s✔%s %s%s%s %s· в порядке: %d из %d%s\n' "$C_G" "$C_0" "$C_B" "$h_title" "$C_0" "$C_D" "$h_ok" "$h_ok" "$C_0"
      fi
    else
      (( h_gap )) || printf '\n'
      printf ' %s%s%s\n' "$C_B" "$h_title" "$C_0"
      h_gap=1
      local l
      for l in "${h_lines[@]}"; do
        case "${l%%$'\t'*}" in
          ok)   printf '   %s✔%s %s\n' "$C_G" "$C_0" "${l#*$'\t'}" ;;
          bad)  printf '   %s✖%s %s\n' "$C_R" "$C_0" "${l#*$'\t'}" ;;
          warn) printf '   %s⚠%s %s\n' "$C_Y" "$C_0" "${l#*$'\t'}" ;;
          *)    printf '     %s%s%s\n' "$C_D" "${l#*$'\t'}" "$C_0" ;;
        esac
      done
      printf '\n'
    fi
    h_lines=(); h_title=""; h_ok=0; h_iss=0
  }
  good() { quiet && return 0; h_lines+=("ok"$'\t'"$*"); h_ok=$(( h_ok + 1 )); }
  bad() { # bad ключ сообщение
    keys+=("$1"); problems+=("$2")
    quiet && return 0
    h_lines+=("bad"$'\t'"$2"); h_iss=$(( h_iss + 1 ))
  }
  warn() {
    if quiet; then return 0; fi
    if [[ -z "$h_title" ]]; then printf ' %s⚠%s %s\n' "$C_Y" "$C_0" "$*" >&2; return 0; fi
    h_lines+=("warn"$'\t'"$*"); h_iss=$(( h_iss + 1 )); warns+=("$*")
  }
  note() {
    quiet && return 0
    if [[ -z "$h_title" ]]; then printf '   %s%s%s\n' "$C_D" "$*" "$C_0"; return 0; fi
    h_lines+=("note"$'\t'"$*")
  }
  section() {
    [[ -z "${HEALTH_STEP:-}" ]] || printf '%s' "$1" >"$HEALTH_STEP" 2>/dev/null || true
    quiet && return 0
    hflush
    h_title="$1"
    spin_start "проверяю: ${1#* }…"
  }
  trap 'spin_stop' EXIT
  if ! quiet; then printf '\n %s🩺 Проверка здоровья%s %s· %s%s\n\n' "$C_B" "$C_0" "$C_D" "$MAIL_HOSTNAME" "$C_0"; fi

  [[ -n "$MAIL_HOSTNAME" ]] || die "Сначала выполните установку."
  local ip c hq="-"
  ip=$(public_ip)

  section "📦 Контейнеры и службы"
  for c in npm stalwart-mail nextcloud-aio-mastercontainer; do
    if container_running "$c"; then good "$c работает"; else bad "c-$c" "Контейнер $c не работает"; fi
  done
  local dnsfix
  if [[ -n "$(docker_dns_stale)" ]]; then
    dnsfix=$(docker_dns_fix)
    if [[ -n "$(docker_dns_stale)" ]]; then
      bad "c-dns" "У контейнеров нет DNS — почта не находит серверы получателей: $(docker_dns_stale | paste -sd' ' | sed 's/ /, /g')"
    else
      good "DNS в контейнерах восстановлен — перезапущены: ${dnsfix// /, }"
      quiet && notify "$(mx_msg "🛠" "DNS в контейнерах восстановлен" "Docker запустился раньше, чем сеть выдала DNS, и почта не находила серверы получателей." "Перезапущены: ${dnsfix// /, }." "Письма из очереди уйдут сами.")" 2>/dev/null
    fi
  else
    good "DNS в контейнерах работает"
    # DNS уже в порядке, а письма ждут повтора из-за прошлой ошибки DNS — отправить сейчас
    if container_running stalwart-mail && host_dns_ready && docker exec stalwart-mail getent hosts gmail.com >/dev/null 2>&1; then
      local qs; qs=$(st_queue_dns_stuck)
      if (( ${qs:-0} > 0 )); then
        st_queue_retry >/dev/null 2>&1
        good "Письма, ждавшие из-за прошлой ошибки DNS, отправлены повторно: $qs"
      fi
    fi
  fi
  if docker inspect nextcloud-aio-apache >/dev/null 2>&1; then
    if container_running nextcloud-aio-apache; then good "Nextcloud работает"; else bad c-nc "Nextcloud остановлен"; fi
  fi
  if systemctl is-active --quiet fail2ban; then good "fail2ban активен"; else bad f2b "fail2ban не работает"; fi
  if max_configured && [[ ! -f "$BOT_OFF" ]]; then
    if bot_active; then good "Бот MAX работает"; else bad bot "Бот MAX (кнопки) не работает — js-mail bot on"; fi
    if [[ "${MAX_HOOK:-0}" == "1" ]]; then
      if [[ -f "$HOOK_DOWN" ]]; then warn "Webhook MAX не работает ($(<"$HOOK_DOWN")) — бот работает опросом"
      else good "Webhook MAX работает"; fi
    fi
  fi
  if web_on; then
    if ! web_selftest && [[ "$cron_mode" == "--cron" ]]; then web_sync >/dev/null 2>&1 || true; fi
    if web_selftest && systemctl is-active --quiet js-mail-web.path; then good "Веб-панель работает"
    else warn "Веб-панель $(web_url) не открывается — js-mail web status"; fi
  fi

  section "🛡️  Безопасность"
  if docker_firewall_active; then
    good "Порты Docker закрыты, кроме нужных"
  else
    bad dfw "Нет защиты портов Docker (выполните js-mail update)"
  fi
  local b11
  b11=$(aio_apache_binding)
  if [[ "$b11" == "0.0.0.0" ]]; then
    bad p11000 "Nextcloud открыт напрямую на порту 11000 (выполните js-mail install)"
  elif [[ -n "$b11" ]]; then
    good "Порт 11000 Nextcloud доступен только локально"
  fi
  if [[ -n "$STALWART_API_KEY" ]]; then good "Stalwart: API-ключ автоматизации есть"; else bad stkey "Stalwart: нет API-ключа (выполните js-mail update)"; fi
  if container_running stalwart-mail && st_has_auth; then
    local nblocked
    nblocked=$(st_cli query blockedip --fields id --json 2>/dev/null | grep -c . || true)
    good "Stalwart: заблокировано IP за подбор паролей и сканирование: ${nblocked:-0} (js-mail unban)"
  fi
  if [[ -f "$AIO_READY_FLAG" ]]; then
    if fail2ban-client status js-mail-nextcloud >/dev/null 2>&1; then good "Fail2ban защищает вход в Nextcloud"; else bad f2bnc "Нет защиты входа в Nextcloud (выполните js-mail update)"; fi
  fi

  section "🧠 Ресурсы"
  local disk mem
  disk=$(df --output=pcent / | tail -n 1 | tr -dc '0-9')
  if (( disk < 90 )); then good "Диск занят на ${disk}%"; else bad disk "Диск заполнен на ${disk}%"; fi
  mem=$(awk '/^MemAvailable:/{a=$2} /^MemTotal:/{t=$2} END{printf "%d", (t-a)*100/t}' /proc/meminfo)
  if (( mem < 95 )); then good "RAM занята на ${mem}%"; else bad ram "RAM занята на ${mem}%"; fi
  local dleft
  disk_history_add
  dleft=$(disk_days_left)
  if [[ -n "$dleft" ]]; then
    if (( dleft < 14 )); then bad diskfc "Диск заполнится примерно через $dleft дн. (по росту за последние дни)"
    elif (( dleft < 45 )); then warn "Диск заполнится примерно через $dleft дн."
    else good "Диска хватит надолго (по росту: ~$dleft дн.)"; fi
  fi
  local rbw
  if rbw=$(reboot_needed); then
    bad reboot "Нужна перезагрузка: $rbw — js-mail reboot (или ночью сама: js-mail autoupdate reboot on)"
  else
    good "Перезагрузка не требуется"
  fi

  section "🌍 DNS"
  local d res
  dns_init
  if [[ "$DNS_LIVE" == "system" ]]; then
    warn "Публичные DNS (${DNS_SERVERS// /, }) не отвечают с сервера — проверка через системный DNS."
  else
    good "DNS-проверки идут через $DNS_LIVE"
  fi
  for d in "$NC_DOMAIN" "$MAIL_HOSTNAME" "$NPM_DOMAIN"; do
    res=$(dnsq +short A "$d" || true)
    if grep -qxF "$ip" <<<"$res"; then good "A $d → $ip"; else bad "a-$d" "A-запись $d не указывает на $ip"; fi
  done
  local md dk
  while read -r md; do
    res=$(dnsq +short MX "$md" || true)
    if grep -qiF "$MAIL_HOSTNAME." <<<"$res"; then good "MX $md настроен"; else bad "mx-$md" "MX $md не указывает на $MAIL_HOSTNAME (js-mail dns)"; fi
    res=$(dnsq +short TXT "$md" || true)
    if ! grep -q 'v=spf1' <<<"$res"; then
      bad "spf-$md" "Нет SPF-записи для $md"
    elif [[ -n "$RELAY_SPF" ]] && ! grep -qF "include:$RELAY_SPF" <<<"$res"; then
      bad "spf-$md" "В SPF $md нет include:$RELAY_SPF для релея — письма через релей попадут в спам (js-mail dns)"
    else
      good "SPF $md есть"
    fi
    res=$(dnsq +short TXT "_dmarc.$md" || true)
    if grep -q 'v=DMARC1' <<<"$res"; then good "DMARC $md есть"; else bad "dmarc-$md" "Нет DMARC-записи для $md"; fi
    dk=$(zone_records "$DNS_DIR/$md.zone" | awk -F'\t' '$1 ~ /\._domainkey\./ {print $1}' | head -n 1)
    if [[ -n "$dk" ]]; then
      res=$(dnsq +short TXT "$dk" || true)
      if grep -q 'DKIM1' <<<"$res"; then good "DKIM $md опубликован"; else bad "dkim-$md" "Нет DKIM-записи $dk (js-mail dns)"; fi
    fi
  done < <(mail_domains)
  res=$(dnsq +short -x "$ip" || true)
  if grep -qiF "$MAIL_HOSTNAME." <<<"$res"; then
    good "PTR настроен"
  elif relay_configured; then
    good "PTR не настроен, но не нужен: письма уходят через релей $RELAY_HOST"
  else
    bad ptr "PTR для $ip не равен $MAIL_HOSTNAME (настраивается у хостера/провайдера; без PTR — js-mail relay)"
  fi
  res=$(dnsq +short AAAA "$MAIL_HOSTNAME" || true)
  if [[ -n "$res" ]]; then
    bad aaaa "У $MAIL_HOSTNAME есть AAAA-запись — удалите её: почта по IPv6 теряет IP отправителя"
  else
    good "AAAA для $MAIL_HOSTNAME нет (почта только по IPv4)"
  fi

  section "🚫 Спам-листы (DNSBL)"
  if [[ "$ip" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
    local rev bl
    rev="${BASH_REMATCH[4]}.${BASH_REMATCH[3]}.${BASH_REMATCH[2]}.${BASH_REMATCH[1]}"
    for bl in zen.spamhaus.org b.barracudacentral.org bl.spamcop.net psbl.surriel.com dnsbl.dronebl.org; do
      if ! res=$(dig +short +time=3 +tries=2 A "$rev.$bl" 2>/dev/null); then
        [[ "$cron_mode" == "--cron" ]] || warn "$bl: DNS не ответил, проверка пропущена"
        continue
      fi
      if grep -q '^127\.255\.255\.' <<<"$res"; then
        [[ "$cron_mode" == "--cron" ]] || warn "$bl: запрос отклонён (публичный DNS-резолвер), проверьте вручную"
      elif grep -q '^127\.' <<<"$res"; then
        bad "bl-$bl" "IP $ip в спам-листе $bl"
      else
        good "$bl: чисто"
      fi
    done
  fi

  section "🏠 Сеть"
  if behind_nat; then good "Сервер за роутером: внутренний IP $(local_ipv4), внешний $ip (js-mail ports)"; fi
  if ping -4 -c 1 -W 2 -s 1200 1.1.1.1 >/dev/null 2>&1; then
    if ping -4 -c 1 -W 2 -M "do" -s 1472 1.1.1.1 >/dev/null 2>&1; then
      good "MTU 1500: большие пакеты проходят"
    else
      bad mtu "Большие пакеты не проходят (MTU < 1500) — включите на роутере MSS clamping (README, «Решение проблем»)"
    fi
  fi
  if behind_nat; then
    local hp
    hp=$(curl -4 -sk -m 6 -o /dev/null -w '%{http_code}' --resolve "$NPM_DOMAIN:443:$ip" "https://$NPM_DOMAIN/" 2>/dev/null || true)
    if [[ "$hp" == "000" || -z "$hp" ]]; then
      [[ "$cron_mode" == "--cron" ]] || warn "Из локальной сети (Wi-Fi) сайты и почта по домену не работают — нет hairpin NAT на роутере; снаружи всё работает. Как настроить: js-mail ports"
    else
      good "Hairpin NAT работает: сайты открываются по домену и из локальной сети"
    fi
  fi

  section "📬 Почтовая очередь"
  if container_running stalwart-mail && st_has_auth; then
    local q qn qold qerr
    q=$(st_cli query queuedmessage --fields id,createdAt,recipients --json 2>/dev/null || true)
    qn=$(grep -c . <<<"$q" || true)
    qold=$(jq -r 'select((now - (.createdAt | fromdateiso8601)) > 7200) | .id' <<<"$q" 2>/dev/null | grep -c . || true)
    qerr=$(jq -r '.recipients | to_entries[] | select(.value.status["@type"] != "Scheduled")
        | "\(.key): \(.value.status.errorMessage // .value.status.reason // (.value.status | del(.["@type"]) | tostring))"' <<<"$q" 2>/dev/null | head -n 3 | cut -c1-160 || true)
    if (( ${qold:-0} > 0 )); then
      bad queue "В очереди $qold писем ждут отправки дольше 2 часов${qerr:+: $(head -n 1 <<<"$qerr")}"
    elif (( ${qn:-0} > 50 )); then
      bad queue "В очереди $qn писем"
    else
      good "Очередь отправки: писем — ${qn:-0}"
    fi
    hq="${qn:-0}"
    if [[ -n "$qerr" && "$cron_mode" != "--cron" ]]; then
      while read -r l; do note "$l"; done <<<"$qerr"
    fi
  fi

  section "📮 Ящики"
  if container_running stalwart-mail && st_has_auth; then
    local qa qid qu qt qp qmax=0 qcnt=0
    while IFS=$'\t' read -r qa qid qu qt; do
      [[ -n "$qa" && "$qt" =~ ^[0-9]+$ && "$qu" =~ ^[0-9]+$ ]] || continue
      (( qt > 0 )) || continue
      qcnt=$(( qcnt + 1 )); qp=$(( qu * 100 / qt ))
      (( qp > qmax )) && qmax=$qp
      if (( qp >= QUOTA_WARN_PCT )); then
        bad "quota-$qa" "Ящик $qa заполнен на ${qp}% ($(human_bytes "$qu") из $(human_bytes "$qt")) — владельцу отправлено письмо; увеличить: js-mail mailbox quota $qa <ГБ>"
      fi
      [[ "$cron_mode" == "--cron" ]] && quota_notify_owner "$qa" "$qid" "$qu" "$qt" "$qp"
    done < <(mb_quota_usage)
    local pmiss soff
    pmiss=$(postmaster_missing | paste -sd' ' - || true)
    if [[ -n "$pmiss" ]]; then
      if [[ "$cron_mode" == "--cron" ]]; then postmaster_ensure >/dev/null 2>&1 || true; pmiss=$(postmaster_missing | paste -sd' ' - || true); fi
      [[ -z "$pmiss" ]] || warn "Нет адреса postmaster@ для: $pmiss — отчёты DMARC не приходят (создайте ящик в домене)"
    fi
    soff=$(st_cli query account --fields emailAddress,permissions --json 2>/dev/null \
      | jq -r 'select(.permissions["@type"] == "Merge" and (.permissions.disabledPermissions.emailSend // false)) | .emailAddress' 2>/dev/null | paste -sd' ' - || true)
    [[ -z "$soff" ]] || warn "Отправка запрещена: $soff — разрешить: js-mail mailbox send <ящик> on"
    if (( qcnt == 0 )); then
      good "Квоты ящиков не заданы (js-mail mailbox quota)"
    elif (( qmax < QUOTA_WARN_PCT )); then
      good "Ящиков с квотой: $qcnt, самый заполненный — на ${qmax}%"
    fi
  fi

  # Еженедельный тест доставки (воскресенье 06:10): письмо в port25.com и проверка SPF/DKIM/DMARC
  local dts=0 dst=""
  [[ -r "$BASE_DIR/deltest" ]] && read -r dts dst <"$BASE_DIR/deltest"
  if [[ "$dst" == "FAIL" ]]; then
    bad deltest "Тест доставки $(when "$dts") не пройден — js-mail test-send"
  elif [[ "$dst" == "OK" ]]; then
    good "Тест доставки $(when "$dts"): SPF, DKIM, DMARC в порядке"
  fi

  section "🔌 Порты"
  local port listening
  listening=$(ss -H -ltn | awk '{print $4}')
  for port in 25 80 443 465 587 993 4190 8080; do
    if grep -qE "[:.]${port}\$" <<<"$listening"; then good "порт $port слушается"; else bad "p-$port" "Порт $port не слушается"; fi
  done
  if relay_configured; then
    if nc -zw5 "$RELAY_HOST" "$RELAY_PORT" 2>/dev/null; then
      good "Исходящая почта — через релей $RELAY_HOST:$RELAY_PORT (доступен)"
    else
      bad relay "SMTP-релей $RELAY_HOST:$RELAY_PORT недоступен — письма копятся в очереди"
    fi
  else
    local p25
    p25=$(port25_status)
    case "$p25" in
      open) good "Исходящий порт 25 открыт (письма уходят напрямую)" ;;
      intercepted*) bad out25 "Исходящий порт 25 перехватывает провайдер (${p25#intercepted }) — нужен релей: js-mail relay" ;;
      *) bad out25 "Исходящий порт 25 закрыт — письма наружу не уйдут. Откройте его у провайдера или настройте релей: js-mail relay" ;;
    esac
  fi
  # Входящая почта: письмо извне на порт 25 доказывает, что MX, DNS и проброс порта работают.
  # Только подсказка, не сбой: на тихом ящике писем может не быть и при исправной настройке.
  if [[ "$cron_mode" != "--cron" ]] && container_running stalwart-mail; then
    local inb up_s started
    inb=$(last_inbound_external 168 || true)
    if [[ -n "$inb" ]]; then
      good "Входящий порт 25: последнее письмо извне $(ago "${inb%% *}") (с ${inb#* })"
    else
      started=$(docker inspect -f '{{.State.StartedAt}}' stalwart-mail 2>/dev/null || true)
      up_s=$(( $(date +%s) - $(date -d "${started:-now}" +%s 2>/dev/null || date +%s) ))
      if (( up_s > 3 * 86400 )); then
        warn "За 7 дней ни одного письма извне на порт 25 — возможно, входящая почта не доходит."
      else
        note "Писем извне на порт 25 с запуска Stalwart ещё не было."
      fi
      note "Проверить входящую: js-mail test-send (ответ port25.com приходит входящим письмом) · журнал: js-mail maillog"
    fi
  fi

  section "🔐 SSL-сертификаты"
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

  # MTA-STS: если запись опубликована, политика должна открываться по HTTPS и id — совпадать.
  # Автонастройка: когда DNS уже указывает сюда, а сертификата нет — выпускаем (не чаще раза в 6 часов).
  if container_running stalwart-mail && st_has_auth; then
    local md mid mwant need_certs=0 cl_try=0
    st_export_dns >/dev/null 2>&1 || true
    while read -r md; do
      [[ -n "$md" ]] || continue
      mid=$(mtasts_dns_id "$md")
      if [[ -n "$mid" ]]; then
        mwant=$(mtasts_want_id "$md")
        if ! mtasts_policy_works "$md"; then
          bad "mtasts-$md" "MTA-STS $md: политика не открывается по https://mta-sts.$md — js-mail clients certs"
          need_certs=1
        elif [[ -n "$mwant" && "$mid" != "$mwant" ]]; then
          bad "mtasts-id-$md" "MTA-STS $md: в DNS старый id — обновите TXT _mta-sts (js-mail clients)"
        else
          good "MTA-STS $md в порядке ($(mtasts_mode))"
        fi
      fi
      local an
      for an in autoconfig autodiscover; do
        if domain_points_here "$an.$md"; then
          if { [[ $an == autoconfig ]] && autoconfig_works "$md"; } || { [[ $an == autodiscover ]] && autodiscover_works "$md"; }; then
            good "Автонастройка $an.$md работает"
          else
            [[ "$cron_mode" == "--cron" ]] || warn "Автонастройка $an.$md: DNS есть, HTTPS нет — js-mail clients certs"
            need_certs=1
          fi
        fi
      done
    done < <(mail_domains)
    if (( need_certs )) && [[ "$cron_mode" == "--cron" ]]; then
      [[ -r "$BASE_DIR/clients-certs-try" ]] && cl_try=$(<"$BASE_DIR/clients-certs-try")
      if (( $(date +%s) - ${cl_try:-0} > 6 * 3600 )); then
        date +%s >"$BASE_DIR/clients-certs-try"
        if npm_authenticate >/dev/null 2>&1; then
          while read -r md; do npm_mail_domain_hosts "$md" || true; done < <(mail_domains)
        fi
      fi
    fi
  fi

  section "🗒️  Логи"
  local logs_b unl jsz
  logs_b=$(find /var/lib/docker/containers -name '*-json.log*' -type f -printf '%s\n' 2>/dev/null | awk '{ s += $1 } END { printf "%d", s }')
  unl=$(docker ps -q 2>/dev/null | xargs -r docker inspect -f '{{.Name}} {{.HostConfig.LogConfig.Type}} {{index .HostConfig.LogConfig.Config "max-size"}}' 2>/dev/null \
    | awk '$2 == "json-file" && $3 == "" { sub(/^\//, "", $1); print $1 }' | paste -sd' ' - || true)
  if (( ${logs_b:-0} > 2147483648 )); then
    bad logs "Логи контейнеров занимают $(human_bytes "$logs_b")"
  else
    good "Логи контейнеров: $(human_bytes "${logs_b:-0}")"
  fi
  if [[ -n "$unl" ]]; then
    [[ "$cron_mode" == "--cron" ]] || warn "Без ограничения размера лога (созданы до настройки Docker): $unl — пересоздайте их (js-mail update)."
  fi
  jsz=$(journalctl --disk-usage 2>/dev/null | grep -oE '[0-9.]+[KMGT]?B?' | head -n 1 || true)
  [[ -n "$jsz" ]] && good "Журнал systemd: $jsz (лимит 500 МБ)"

  section "💾 Бэкапы"
  if s3_configured; then
    local last=0 cts=0 cstatus=""
    [[ -r "$BASE_DIR/last-backup" ]] && last=$(<"$BASE_DIR/last-backup")
    if (( $(date +%s) - last < 2 * 86400 )); then good "Бэкап свежий"; else bad backup "Нет успешного бэкапа за последние 48 часов"; fi
    [[ -r "$BACKUP_CHECK_STATE" ]] && read -r cts cstatus <"$BACKUP_CHECK_STATE"
    if [[ -z "$cstatus" ]]; then
      [[ "$cron_mode" == "--cron" ]] || warn "Проверка бэкапов ещё не выполнялась (js-mail backup-check)."
    elif [[ "$cstatus" != "OK" ]]; then
      bad bcheck "Последняя проверка бэкапов не пройдена (js-mail backup-check)"
    elif (( $(date +%s) - cts > 8 * 86400 )); then
      bad bcheck "Бэкапы не проверялись больше 8 дней"
    else
      good "Проверка бэкапов пройдена $(date -d "@$cts" '+%d.%m')"
    fi
  else
    [[ "$cron_mode" == "--cron" ]] || warn "Бэкапы не настроены."
  fi

  printf '%s %s %s\t%s\n' "$(date +%s)" "${#problems[@]}" "$hq" "${problems[0]:-}" >"$HEALTH_LAST" 2>/dev/null || true
  printf '%s\n' "${problems[@]}" >"$BASE_DIR/health-problems" 2>/dev/null || true
  printf '%s\n' "${keys[@]}" >"$BASE_DIR/health-keys" 2>/dev/null || true
  local text
  text=$(printf '• %s\n' "${problems[@]}")
  if [[ "$cron_mode" == "--cron" ]]; then
    ( digest_flush ) >/dev/null 2>&1 || true
    monitor_ping "${#problems[@]}" "$text"
    boot_check "${#problems[@]}"
    bounce_scan
    login_scan
    mail_stats_scan
    check_ip_change
    aio_post_deploy >/dev/null 2>&1 || true
    # О новой версии js-mail сообщаем один раз
    local newv told=""
    refresh_latest_version
    newv=$(newer_version)
    [[ -r "$BASE_DIR/latest-notified" ]] && told=$(<"$BASE_DIR/latest-notified")
    local cu cu_told=""
    refresh_container_updates
    cu=$(container_updates)
    [[ -r "$BASE_DIR/updates-notified" ]] && cu_told=$(<"$BASE_DIR/updates-notified")
    if [[ -n "$cu" && "$cu" != "$cu_told" ]] \
       && max_info "$(mx_msg "📦" "Доступны обновления" "$(h "$(cu_lines | sed 's/^/🆕 /')")" "" "▶️ Установить: <code>js-mail update</code> (пункт 13 меню)")" \
            "$(kb "$(kb_row "🔄 Обновить контейнеры|ask:update")")"; then
      echo "$cu" >"$BASE_DIR/updates-notified"
    elif [[ -z "$cu" ]]; then
      rm -f "$BASE_DIR/updates-notified"
    fi
    local -a whatsnew=()
    if [[ -n "$newv" && "$newv" != "$told" && -r "$LATEST_CHANGELOG" ]]; then
      mapfile -t whatsnew < <(changelog_since "$JS_VERSION" "$LATEST_CHANGELOG" | grep '^- ' | head -n 10 \
        | sed -e 's/`//g' -e 's/^- //' | while IFS= read -r l; do printf '• %s\n' "$(h "$l")"; done)
      if [[ ${#whatsnew[@]} -gt 0 ]]; then whatsnew=("" "<b>Что нового:</b>" "${whatsnew[@]}"); fi
    fi
    if [[ -n "$newv" && "$newv" != "$told" ]] \
       && max_send "$(mx_msg "🆕" "Вышла новая версия JS Mail" "🏷️ <b>$newv</b> (у вас $JS_VERSION)" "${whatsnew[@]}" "" "▶️ Обновить: <code>js-mail self-update</code> (пункт 14 меню)")" \
            "$(kb "$(kb_row "⚡ Обновить JS Mail|ask:selfupdate")")"; then
      echo "$newv" >"$BASE_DIR/latest-notified"
    fi
    # Сообщаем при изменении списка проблем и напоминаем раз в сутки
    local sig prev="" prev_ts=0 now
    now=$(date +%s)
    sig=$(printf '%s\n' "${keys[@]}" | sha256sum | cut -d' ' -f1)
    [[ -r "$HEALTH_STATE" ]] && read -r prev prev_ts <"$HEALTH_STATE"
    if [[ ${#problems[@]} -gt 0 ]]; then
      printf '%s проблем: %s\n%s\n' "$(date -Is)" "${#problems[@]}" "$text"
      if [[ "$sig" != "$prev" ]] || (( now - prev_ts >= 86400 )); then
        local -a hb=("🩺 Проверить снова|health" "📋 Меню|menu")
        [[ " ${keys[*]} " == *" reboot "* ]] && hb=("🔁 Перезагрузить|ask:reboot" "${hb[@]}")
        [[ " ${keys[*]} " == *" deltest "* ]] && hb=("✉️ Тест доставки|job:testsend" "${hb[@]}")
        if max_send "$(mx_msg "⚠️" "Найдены проблемы: ${#problems[@]}" "$(h "$text")" "" "🩺 Подробно: <code>js-mail health</code>")" \
           "$(kb_grid "${hb[@]}")"; then echo "$sig $now" >"$HEALTH_STATE"; fi
      fi
    elif [[ -n "$prev" ]]; then
      max_info "$(mx_msg "✅" "Все проблемы устранены" "🎉 Сервер снова в полном порядке")"
      rm -f "$HEALTH_STATE"
    fi
  elif ! quiet; then
    hflush
    health_card
  fi
  [[ ${#problems[@]} -eq 0 ]]
)

# Итоговая карточка проверки здоровья: проблемы и чем их исправить
health_hint() {
  local k="$1" m="$2"
  [[ "$m" != *"js-mail "* ]] || return 0
  case "$k" in
    a-*|mx-*|spf-*|dmarc-*|dkim-*|aaaa) echo "js-mail dns — какие записи создать у регистратора" ;;
    ssl-*)   echo "js-mail sync-certs; если не помогло — проверьте A-записи (js-mail dns)" ;;
    c-*|p-*) echo "js-mail update (перезапустит контейнеры)" ;;
    f2b*)    echo "systemctl restart fail2ban" ;;
    backup)  echo "js-mail backup" ;;
    bcheck)  echo "js-mail backup-check" ;;
    queue)   echo "js-mail maillog — почему письма не уходят" ;;
    bl-*)    echo "проверьте IP на сайте спам-листа и запросите удаление" ;;
    disk|logs) echo "освободите место: docker system df, du -sh /var/log" ;;
    ram)     echo "добавьте памяти ВМ или swap" ;;
    mtu)     echo "проверьте MTU на роутере" ;;
    *) ;;
  esac
}

health_card() {
  local i n=${#problems[@]} w=${#warns[@]} hint prev=""
  (( h_gap )) || printf '\n'
  if (( n == 0 )); then
    printf ' %s┌──────────────────────────────────────────────────────────────────┐%s\n' "$C_G" "$C_0"
    printf ' %s│%s %s🎉 Проблем не найдено%s%s\e[69G%s│%s\n' "$C_G" "$C_0" "$C_G$C_B" "$C_0" "$( (( w > 0 )) && printf ' · предупреждений: %d' "$w")" "$C_G" "$C_0"
    printf ' %s└──────────────────────────────────────────────────────────────────┘%s\n' "$C_G" "$C_0"
    return 0
  fi
  printf ' %s┌──────────────────────────────────────────────────────────────────┐%s\n' "$C_R" "$C_0"
  printf ' %s│%s %s✖ Проблем: %d%s%s\e[69G%s│%s\n' "$C_R" "$C_0" "$C_R$C_B" "$n" "$C_0" "$( (( w > 0 )) && printf '  ⚠ предупреждений: %d' "$w")" "$C_R" "$C_0"
  printf ' %s└──────────────────────────────────────────────────────────────────┘%s\n' "$C_R" "$C_0"
  for (( i = 0; i < n; i++ )); do
    printf '  %s%2d.%s %s\n' "$C_R" "$(( i + 1 ))" "$C_0" "${problems[i]}"
    hint=$(health_hint "${keys[i]}" "${problems[i]}")
    if [[ -n "$hint" && "$hint" != "$prev" ]]; then printf '      %s→ %s%s\n' "$C_C" "$hint" "$C_0"; fi
    prev="$hint"
  done
  printf '\n   %sВсе проверки подробно: js-mail health --full%s\n' "$C_D" "$C_0"
}

# ============================================================================
# Меню
# ============================================================================
dot() { if "$@" >/dev/null 2>&1; then printf '\e[32m●\e[0m'; else printf '\e[31m●\e[0m'; fi; }

# Правая граница ставится позиционированием курсора — ширина эмодзи не важна
row() { printf '║%s\e[68G║\n' "${1:-}"; }
bar() { printf '%s══════════════════════════════════════════════════════════════════%s\n' "$1" "$2"; }

configured_word() { if "$@"; then echo "Настроен"; else echo "Не настроен"; fi; }
onoff() { if "$@"; then printf '\e[32m●\e[0m'; else printf '\e[2m○\e[0m'; fi; }
monitor_configured() { [[ -n "$MONITOR_URL" ]]; }

# --- Проверка новой версии js-mail -----------------------------------------
# В файле LATEST_STATE хранится "время_проверки версия"; меню читает его мгновенно,
# а свежую версию узнаёт фоновый процесс не чаще раза в час. Рядом — CHANGELOG.md той же версии.
LATEST_CHANGELOG="$BASE_DIR/latest-changelog.md"
version_gt() {
  [[ "$1" != "$2" && "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n 1)" == "$1" ]]
}

refresh_latest_version() {
  local v tmp url
  [[ "$GITHUB_REPO_URL" != *"<USER>"* ]] || return 0
  url=$(script_fresh_url)
  v=$(curl -fsSL -m 8 "$url" 2>/dev/null | sed -n 's/^JS_VERSION="\([0-9][0-9.]*\)".*/\1/p' | head -n 1 || true)
  [[ -n "$v" ]] || return 0
  if [[ "$url" == */install.sh ]] && version_gt "$v" "$JS_VERSION"; then
    tmp=$(mktemp "$BASE_DIR/.chl.XXXXXX") || return 0
    if curl -fsSL -m 8 "${url%/*}/CHANGELOG.md" -o "$tmp" 2>/dev/null; then mv -f "$tmp" "$LATEST_CHANGELOG"; else rm -f "$tmp"; fi
  fi
  tmp=$(mktemp "$BASE_DIR/.latest.XXXXXX") || return 0
  printf '%s %s\n' "$(date +%s)" "$v" >"$tmp"
  mv -f "$tmp" "$LATEST_STATE"
}

# Версия на GitHub, если она новее установленной (иначе пусто)
newer_version() {
  local ts=0 v="" maxage="${1:-3600}"
  if [[ ! -e "$LATEST_STATE" ]]; then refresh_latest_version; fi
  if [[ -r "$LATEST_STATE" ]]; then read -r ts v <"$LATEST_STATE" || true; fi
  if (( $(date +%s) - ${ts:-0} > maxage )); then
    ( trap '' HUP; refresh_latest_version ) >/dev/null 2>&1 </dev/null &
    disown 2>/dev/null || true
  fi
  if [[ -n "$v" ]] && version_gt "$v" "$JS_VERSION"; then printf '%s' "$v"; fi
}

# --- Новые версии контейнеров -------------------------------------------------
# Сравниваем дайджест образа в реестре с локальным, ничего не скачивая.
# Результат — в UPDATES_STATE: "время_проверки Имя1,Имя2" (пусто — всё актуально).
UPDATES_STATE="$BASE_DIR/updates-available"

# image_has_update ОБРАЗ: 0 — есть новее, 1 — актуален, 2 — не удалось проверить
image_has_update() {
  local img="$1" remote digests
  remote=$(timeout 30 docker buildx imagetools inspect --format '{{.Manifest.Digest}}' "$img" 2>/dev/null) || return 2
  [[ "$remote" == sha256:* ]] || return 2
  digests=$(docker image inspect -f '{{range .RepoDigests}}{{.}} {{end}}' "$img" 2>/dev/null) || return 2
  [[ " $digests" == *"@$remote"* ]] && return 1
  return 0
}

UPDATES_VERS="$BASE_DIR/updates-versions"

# Последний выпуск на GitHub (без «v»)
gh_latest() {
  curl -fsS -m 10 -H 'Accept: application/vnd.github+json' "https://api.github.com/repos/$1/releases/latest" 2>/dev/null \
    | jq -r '.tag_name // empty' 2>/dev/null | sed 's/^v//'
}

# image_versions ИМЯ ОБРАЗ → «СЕЙЧАС<TAB>ВЫШЛА<TAB>ДАТА_СБОРКИ<TAB>ДОП» (пустые поля — «-»)
image_versions() {
  local name="$1" img="$2" cfg arch cur="" new="" bd="" ncv=""
  arch=$(dpkg --print-architecture 2>/dev/null || echo amd64)
  cfg=$(timeout 40 docker buildx imagetools inspect --format '{{json .Image}}' "$img" 2>/dev/null \
    | jq -c --arg a "linux/$arch" 'if has($a) then .[$a] elif .config then . else (to_entries[0].value // {}) end' 2>/dev/null) || cfg='{}'
  bd=$(jq -r '.created // empty' <<<"$cfg" 2>/dev/null | cut -c1-10)
  [[ -z "$bd" ]] || bd=$(date -d "$bd" +%d.%m 2>/dev/null || echo "")
  case "$name" in
    Stalwart*)
      cur=$(docker exec stalwart-mail stalwart --version 2>/dev/null | grep -oE '[0-9]+(\.[0-9]+)+' | head -n 1)
      new=$(gh_latest stalwartlabs/stalwart)
      # Образ закреплён на старшей версии (тег v1): выпуск другой старшей версии сюда не придёт
      [[ -z "$cur" || -z "$new" || "${cur%%.*}" == "${new%%.*}" ]] || new="" ;;
    Nginx*)
      cur=$(docker image inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$img" 2>/dev/null | sed -n 's/^NPM_BUILD_VERSION=//p')
      new=$(jq -r '.config.Env[]? | select(startswith("NPM_BUILD_VERSION=")) | sub("^NPM_BUILD_VERSION="; "")' <<<"$cfg" 2>/dev/null) ;;
    Nextcloud*)
      cur=$(docker exec nextcloud-aio-mastercontainer cat /var/www/docker-aio/php/templates/includes/aio-version.twig 2>/dev/null | tr -dc '0-9.')
      new=$(gh_latest nextcloud/all-in-one)
      ncv=$(docker exec nextcloud-aio-nextcloud sed -n "s/.*OC_VersionString = '\([^']*\)'.*/\1/p" /var/www/html/version.php 2>/dev/null | head -n 1) ;;
  esac
  printf '%s\t%s\t%s\t%s\n' "${cur:--}" "${new:--}" "${bd:--}" "${ncv:--}"
}

refresh_container_updates() {
  local pair name img rc out="" tmp vers=""
  command -v docker >/dev/null 2>&1 || return 0
  for pair in "Stalwart (почта)|$STALWART_IMAGE" "Nginx Proxy Manager|$NPM_IMAGE" "Nextcloud AIO|$AIO_IMAGE"; do
    name="${pair%%|*}"; img="${pair#*|}"
    docker image inspect "$img" >/dev/null 2>&1 || continue
    rc=0; image_has_update "$img" || rc=$?
    if [[ $rc -eq 0 ]]; then out+="$name,"; vers+="$name"$'\t'"$(image_versions "$name" "$img")"$'\n'; fi
  done
  printf '%s' "$vers" >"$UPDATES_VERS.tmp" 2>/dev/null && mv -f "$UPDATES_VERS.tmp" "$UPDATES_VERS"
  tmp=$(mktemp "$BASE_DIR/.updates.XXXXXX") || return 0
  printf '%s %s\n' "$(date +%s)" "${out%,}" >"$tmp"
  mv -f "$tmp" "$UPDATES_STATE"
}

# cu_lines [short] — по строке на контейнер: «Nextcloud AIO: 15.2.0 → 15.3.0 (сейчас Nextcloud 32.0.3)»;
# short — коротко для меню: «AIO 15.2.0→15.3.0»
cu_lines() {
  local cu name l cur new bd ncv out
  cu=$(container_updates)
  [[ -n "$cu" ]] || return 0
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    l=$(awk -F'\t' -v n="$name" '$1 == n' "$UPDATES_VERS" 2>/dev/null | head -n 1)
    IFS=$'\t' read -r _ cur new bd ncv <<<"$l"
    [[ "$cur" != "-" ]] || cur=""; [[ "$new" != "-" ]] || new=""; [[ "$bd" != "-" ]] || bd=""; [[ "$ncv" != "-" ]] || ncv=""
    if [[ "${1:-}" == "short" ]]; then
      name="${name//Stalwart (почта)/Stalwart}"; name="${name//Nginx Proxy Manager/NPM}"; name="${name//Nextcloud AIO/AIO}"
      if [[ -n "$cur" && -n "$new" && "$cur" != "$new" ]]; then out="$name $cur→$new"
      elif [[ -n "$bd" ]]; then out="$name ${cur:+$cur }сборка $bd"
      else out="$name"; fi
    else
      if [[ -n "$cur" && -n "$new" && "$cur" != "$new" ]]; then out="$name: $cur → $new"
      elif [[ -n "$cur" ]]; then out="$name $cur: новая сборка${bd:+ от $bd}"
      else out="$name: новая версия${bd:+ от $bd}"; fi
      [[ -z "$ncv" ]] || out+=" (сейчас Nextcloud $ncv)"
    fi
    printf '%s\n' "$out"
  done < <(tr ',' '\n' <<<"$cu")
}

# Список контейнеров с доступным обновлением через запятую (пусто — всё актуально);
# устаревшие данные обновляются в фоне не чаще раза в 6 часов
container_updates() {
  local ts=0 list=""
  if [[ -r "$UPDATES_STATE" ]]; then read -r ts list <"$UPDATES_STATE" || true; fi
  if (( $(date +%s) - ${ts:-0} > 21600 )); then
    ( trap '' HUP; refresh_container_updates ) >/dev/null 2>&1 </dev/null &
    disown 2>/dev/null || true
  fi
  printf '%s' "$list"
}
max_configured() { [[ -n "$MAX_BOT_TOKEN" && -n "$MAX_CHAT_ID" ]]; }

# Две колонки пунктов: вторая начинается с 37-й позиции (позиционированием курсора)
# Цвета меню. Значки красятся цветом раздела: в терминалах без цветных эмодзи
# (консоль Proxmox, PuTTY) они рисуются одноцветными символами и так становятся цветными.
M_MAIL=""; M_STAT=""; M_NET=""; M_BAK=""; M_UPD=""; M_SRV=""; M_RED=""
if [[ -n "$C_0" ]]; then
  M_MAIL=$'\e[94m'; M_STAT=$'\e[92m'; M_NET=$'\e[96m'; M_BAK=$'\e[95m'; M_UPD=$'\e[93m'; M_SRV=$'\e[37m'; M_RED=$'\e[91m'
fi
# ic ЦВЕТ ЗНАЧОК
ic() { printf '%s%s%s' "$1" "$2" "$C_0"; }
# mi ЦВЕТ НОМЕР ЗНАЧОК ТЕКСТ — пункт меню
mi() { printf '%s%3s)%s %s %s' "$C_B$1" "$2" "$C_0" "$(ic "$1" "$3")" "$4"; }
row2() { printf '║   %s\e[38G%s\e[68G║\n' "$1" "${2:-}"; }
# sec ЦВЕТ ЗАГОЛОВОК
sec() { row "  $1▌$C_0 $C_B$1$2$C_0"; }

# «5 мин назад», «3 ч назад»
ago() {
  local d=$(( $(date +%s) - ${1:-0} ))
  if (( d < 90 )); then echo "только что"
  elif (( d < 3600 )); then echo "$(( d / 60 )) мин назад"
  elif (( d < 172800 )); then echo "$(( d / 3600 )) ч назад"
  else echo "$(( d / 86400 )) дн. назад"; fi
}

# «сегодня 03:30», «вчера 03:30», «14.12 03:30»
when() {
  local t="$1"
  if [[ "$(date -d "@$t" +%F)" == "$(date +%F)" ]]; then date -d "@$t" '+сегодня %H:%M'
  elif [[ "$(date -d "@$t" +%F)" == "$(date -d yesterday +%F)" ]]; then date -d "@$t" '+вчера %H:%M'
  else date -d "@$t" '+%d.%m %H:%M'; fi
}

# health_cats — проблемы последней проверки по группам: «DNS 3 · SSL 2 · очередь 1»
health_cats() {
  local k c
  local -A n=()
  local -a order=(DNS SSL службы доставка бэкапы ресурсы ящики прочее)
  [[ -s "$BASE_DIR/health-keys" ]] || return 0
  while IFS= read -r k; do
    [[ -n "$k" ]] || continue
    case "$k" in
      a-*|mx-*|spf-*|dmarc-*|dkim-*|ptr|aaaa|mtasts*) c=DNS ;;
      ssl-*) c=SSL ;;
      queue|relay|deltest|out|bl-*|mtu) c=доставка ;;
      backup|bcheck) c=бэкапы ;;
      disk|diskfc|ram|logs) c=ресурсы ;;
      quota-*) c=ящики ;;
      c|c-*|p|p-*|f|bot|stkey|dfw|reboot|web*) c=службы ;;
      *) c=прочее ;;
    esac
    n[$c]=$(( ${n[$c]:-0} + 1 ))
  done <"$BASE_DIR/health-keys"
  local out=""
  for c in "${order[@]}"; do [[ -n "${n[$c]:-}" ]] && out+="${out:+ · }$c ${n[$c]}"; done
  printf '%s' "$out"
}

draw_dashboard() {
  local mem disk newv cupd="" pub lip="" st=""
  load_env
  newv=$(newer_version 900)
  if command -v docker >/dev/null 2>&1 && [[ -n "$MAIL_DOMAIN" ]]; then cupd=$(container_updates); fi
  public_ip >/dev/null
  PUBLIC_IP_CACHE=$(public_ip)
  pub="$PUBLIC_IP_CACHE"
  if behind_nat; then lip=$(local_ipv4); fi
  mem=$(awk '/^MemAvailable:/{a=$2} /^MemTotal:/{t=$2}
    END{printf "%.1f / %.1f ГБ (%d%%)", (t-a)/1048576, t/1048576, (t-a)*100/t}' /proc/meminfo)
  disk=$(df -k / | awk 'NR==2{printf "%.0f / %.0f ГБ (%s)", $3/1048576, $2/1048576, $5}')

  clear 2>/dev/null || printf '\033c'
  local vcol="$C_D"
  [[ -n "$newv" ]] && vcol="$C_Y$C_B"
  bar "╔" "╗"
  printf '║   %s %sJS Mail%s · %s\e[57G%sv%s%s\e[68G║\n' "$(ic "$M_UPD" "🚀")" "$C_B" "$C_0" "${MAIL_HOSTNAME:-почта и облако на Debian 13}" "$vcol" "$JS_VERSION" "$C_0"
  bar "╠" "╣"
  if [[ -n "$MAIL_DOMAIN" ]]; then
    row "  $(ic "$M_NET" "☁️ ") $NC_DOMAIN   $(ic "$M_MAIL" "✉️ ") $MAIL_HOSTNAME"
  else
    row "  ${C_Y}⚙️  Сервер ещё не установлен — выберите пункт 16${C_0}"
  fi
  row "  $(ic "$M_NET" "🌍") ${C_D}IP:${C_0} $C_V$pub$C_0${lip:+  ${C_D}→ 🏠${C_0} $lip}"
  row "  $(ic "$M_BAK" "🧠") ${C_D}RAM:${C_0} $mem    $(ic "$M_BAK" "💽") ${C_D}Диск:${C_0} $disk"
  row "  $(ic "$M_MAIL" "📦") NPM $(dot container_running npm)  Stalwart $(dot container_running stalwart-mail)  Nextcloud $(dot container_running nextcloud-aio-mastercontainer)  Fail2ban $(dot systemctl is-active --quiet fail2ban)"

  if [[ -n "$MAIL_DOMAIN" ]]; then
    # Итог последней проверки (cron каждые 30 минут)
    local hts=0 hn="" hq="" hfirst="" stale=""
    if [[ -r "$HEALTH_LAST" ]]; then IFS=$' \t' read -r hts hn hq hfirst <"$HEALTH_LAST" || true; fi
    if [[ -z "$hn" ]]; then
      row "  $(ic "$M_STAT" "🩺") Проверка ещё не выполнялась — пункт 5"
    elif health_before_boot "$hts"; then
      row "  $(ic "$M_STAT" "🩺") После перезагрузки ещё не проверялось ${C_D}· сама через пару минут или пункт 5${C_0}"
    else
      (( $(date +%s) - hts > 7200 )) && stale=" ${C_Y}(давно)${C_0}"
      if (( hn == 0 )); then
        row "  $(ic "$M_STAT" "🩺") ${C_G}Проблем нет${C_0} ${C_D}· проверка $(ago "$hts")${C_0}$stale"
      else
        local hc; hc=$(health_cats)
        if [[ -n "$hc" ]]; then
          row "  $(ic "$M_RED" "🩺") ${C_R}Проблем: $hn${C_0} — $hc ${C_D}· пункт 5${C_0}"
        else
          row "  $(ic "$M_RED" "🩺") ${C_R}Проблем: $hn${C_0} — ${hfirst:0:34}$( (( ${#hfirst} > 34 )) && echo "…") · пункт 5"
        fi
      fi
    fi
    # Бэкап, сертификат, очередь
    local last=0 cts=0 cst="" days bi
    bi=$(ic "$M_BAK" "💾")
    if s3_configured; then
      [[ -r "$BASE_DIR/last-backup" ]] && last=$(<"$BASE_DIR/last-backup")
      [[ -r "$BACKUP_CHECK_STATE" ]] && read -r cts cst <"$BACKUP_CHECK_STATE"
      if (( last > 0 )); then
        st="$bi Бэкап: $(when "$last")"
        if (( $(date +%s) - last > 172800 )); then st="$bi ${C_R}Бэкап: $(when "$last")${C_0}"; fi
        if [[ "$cst" == "OK" ]]; then st+=" ${C_G}✔${C_0}"; elif [[ -n "$cst" ]]; then st+=" ${C_R}проверка ✗${C_0}"; fi
      else
        st="$bi ${C_Y}Бэкапов ещё не было${C_0}"
      fi
    else
      st="$bi ${C_Y}Бэкапы не настроены${C_0}"
    fi
    days=$(mail_cert_days)
    if [[ -n "$days" ]]; then
      if (( days < 14 )); then st+="  $(ic "$M_RED" "🔐") ${C_R}SSL: $days дн.${C_0}"; else st+="  $(ic "$M_STAT" "🔐") SSL: $days дн."; fi
    fi
    if [[ "$hq" =~ ^[0-9]+$ ]]; then
      if (( hq > 0 )); then st+="  $(ic "$M_UPD" "📬") ${C_Y}Очередь: $hq${C_0}"; else st+="  $(ic "$M_MAIL" "📬") Очередь: 0"; fi
    fi
    row "  $st"
  fi
  row "  $(ic "$M_NET" "📤") Релей $(onoff relay_configured)  $(ic "$M_NET" "🔄") DNS reg.ru $(onoff ddns_configured)  $(ic "$M_NET" "🛰️ ") Монитор $(onoff monitor_configured)  $(ic "$M_UPD" "🔔") MAX $(onoff max_configured)"
  if max_configured; then
    local mun mrq mrl
    mun=$(mu_count); mrq=$(req_count)
    mrl="  $(ic "$M_UPD" "🙋") Бот MAX $(onoff bot_active)  ${C_D}людей:${C_0} $mun"
    if (( mrq > 0 )); then mrl+="  ${C_Y}⏳ заявок: $mrq${C_0} ${C_D}(1→17→8)${C_0}"; fi
    mrl+="  $(ic "$M_NET" "🌐") Панель $(onoff web_on)"
    row "$mrl"
  fi
  if [[ -n "$MAIL_DOMAIN" ]] && container_running nextcloud-aio-mastercontainer && ! aio_deployed; then
    local aio_pass
    aio_pass=$(aio_passphrase)
    row "  ☁️  ${C_Y}Nextcloud не запущен${C_0} → мастер AIO: $(aio_master_url)"
    if [[ -n "$aio_pass" ]]; then row "  🔐 Пароль-фраза: ${C_V}${aio_pass}${C_0}"; fi
  fi
  # Версия JS Mail — всегда: последняя или доступна новая
  local lts=0
  [[ -r "$LATEST_STATE" ]] && read -r lts _ <"$LATEST_STATE" 2>/dev/null
  if [[ -n "$newv" ]]; then
    row "  $(ic "$M_UPD" "⚡") ${C_Y}${C_B}Вышла JS Mail $newv${C_0}${C_Y} (у вас $JS_VERSION) → пункт 14 или «s»${C_0}"
  elif (( ${lts:-0} > 0 )); then
    row "  $(ic "$M_UPD" "⚡") JS Mail ${C_G}v$JS_VERSION — последняя версия${C_0} ${C_D}· проверено $(ago "$lts")${C_0}"
  else
    row "  $(ic "$M_UPD" "⚡") JS Mail v$JS_VERSION ${C_D}· проверяю, есть ли новая версия…${C_0}"
  fi
  if [[ -n "$cupd" ]]; then
    local c
    c=$(cu_lines short | paste -sd',' - | sed 's/,/, /g')
    row "  $(ic "$M_UPD" "📦") ${C_Y}Обновления: ${c:-$cupd} → пункт 13${C_0}"
  fi

  local s13="" s14="" t14="Обновить JS Mail"
  [[ -n "$cupd" ]] && s13=" $C_Y★$C_0"
  [[ -n "$newv" ]] && { s14=" $C_Y★$C_0"; t14="${C_Y}${C_B}Обновить до $newv${C_0}"; }
  bar "╠" "╣"
  sec "$M_MAIL" "ПОЧТА"
  row2 "$(mi "$M_MAIL" 1 "📮" "Почтовые ящики")" "$(mi "$M_MAIL" 2 "🌐" "Почтовые домены")"
  row2 "$(mi "$M_MAIL" 3 "📥" "Перенос старой почты")" "$(mi "$M_MAIL" 4 "✉️ " "Тест доставки")"
  sec "$M_STAT" "СОСТОЯНИЕ"
  row2 "$(mi "$M_STAT" 5 "🩺" "Проверка здоровья")" "$(mi "$M_STAT" 6 "🔑" "Адреса, пароли, DNS")"
  row2 "$(mi "$M_STAT" 7 "🔓" "Разблокировать IP")" "$(mi "$M_STAT" 8 "📊" "Сводки и отчёты")"
  sec "$M_NET" "СЕТЬ И УВЕДОМЛЕНИЯ"
  row "   $(mi "$M_NET" 9 "📡" "Релей, DNS reg.ru, мониторинг, порты роутера")"
  row "   $(mi "$M_NET" 10 "🔔" "Оповещения в MAX (настройка, пример сообщения)")"
  sec "$M_BAK" "БЭКАПЫ"
  row2 "$(mi "$M_BAK" 11 "💾" "Бэкапы в S3")" "$(mi "$M_BAK" 12 "♻️ " "Восстановить из бэкапа")"
  sec "$M_UPD" "ОБНОВЛЕНИЯ"
  row2 "$(mi "$M_UPD" 13 "🔄" "Обновить контейнеры$s13")" "$(mi "$M_UPD" 14 "⚡" "$t14$s14")"
  local au="${C_D}вручную${C_0}"
  if autoupdate_has script; then au="${C_G}●${C_0}"; fi
  if autoupdate_has containers; then au="${C_G}● всё${C_0}"; fi
  row2 "$(mi "$M_UPD" 15 "↩️ " "Откатить контейнеры")" "$(mi "$M_UPD" 17 "🤖" "Автообновление $au")"
  sec "$M_SRV" "СЕРВЕР"
  if [[ -n "$MAIL_DOMAIN" ]]; then
    row2 "$(mi "$M_SRV" 16 "🚀" "Применить настройки")" "$(mi "$M_SRV" 18 "☁️ " "Nextcloud")"
  else
    row "   $(mi "$M_SRV" 16 "🚀" "${C_G}Установить: NPM + Nextcloud + Stalwart + Fail2ban${C_0}")"
  fi
  row2 "$(mi "$M_RED" 99 "🗑️ " "Удалить JS Mail")" "$(mi "$M_SRV" 0 "🚪" "Выход")"
  bar "╚" "╝"
  printf '  %sКлавиши: m — ящики · h — здоровье · i — пароли · u — контейнеры · s — JS Mail%s\n' "$C_D" "$C_0"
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
    printf '  3) 🔍 Проверить целостность бэкапов (и пробное восстановление)\n'
    printf '  0) ↩️  Назад в главное меню\n'
    read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
    case "$c" in
      1) run_action do_backup_setup; return 0 ;;
      2) run_action do_backup; return 0 ;;
      3) run_action do_backup_check; return 0 ;;
      0) SUBMENU_BACK=1; return 0 ;;
      *) warn "Нет такого пункта." ;;
    esac
  done
}

# Есть ли действующий сертификат для mail. (нужен для webhook)
mail_cert_ok() { curl -sS -m 8 -o /dev/null --resolve "$MAIL_HOSTNAME:443:127.0.0.1" "https://$MAIL_HOSTNAME/" 2>/dev/null; }

bot_settings_menu() {
  local c next="" id nm i cert=""
  local -a ids=()
  while true; do
    load_env
    next=""
    printf '\n%s🤖 Бот MAX — что нужно для работы%s\n' "$C_B" "$C_0"
    if max_configured; then
      ok "1. MAX подключён: оповещения приходят в чат $MAX_CHAT_ID"
    else
      err "1. MAX не подключён"
      next="создайте бота в MAX и подключите его: пункт 10 → 1 (инструкция — README, «Настройка оповещений в MAX»)"
    fi
    if bot_active; then ok "2. Служба бота работает (кнопки, недоставленные и новые письма)"
    elif [[ -f "$BOT_OFF" ]]; then err "2. Бот выключен"; [[ -n "$next" ]] || next="включите бота: пункт 1"
    else err "2. Служба бота не запущена"; [[ -n "$next" ]] || next="запустите бота: пункт 1"; fi
    if [[ -n "$MAX_ADMINS" ]]; then
      for id in $MAX_ADMINS; do nm=$(bot_people_name "$id"); ok "3. Администратор: ${nm:-без имени} ($id)"; done
    else
      err "3. Администратора нет — кнопки никому не доступны"
      [[ -n "$next" ]] || next="откройте бота в MAX и напишите ему «меню» из чата $MAX_CHAT_ID — вы станете администратором. Не получается (чат — группа)? Пункт 2 — код"
    fi
    if [[ "${MAX_HOOK:-0}" == "1" ]]; then
      if [[ -f "$HOOK_DOWN" ]]; then err "4. Webhook не работает: $(<"$HOOK_DOWN") — бот работает опросом, включится сам"
      else ok "4. Webhook включён: нажатия приходят мгновенно"; fi
    else
      [[ -n "$cert" ]] || { if mail_cert_ok; then cert=1; else cert=0; fi; }
      if (( cert )); then
        printf ' %s○%s 4. Webhook выключен (по желанию): сертификат %s есть — можно включить, пункт 3\n' "$C_D" "$C_0" "$MAIL_HOSTNAME"
      else
        printf ' %s○%s 4. Webhook выключен (по желанию): сначала нужен сертификат Let'"'"'s Encrypt для %s\n' "$C_D" "$C_0" "$MAIL_HOSTNAME"
      fi
    fi
    if web_on; then
      if web_selftest; then ok "5. Веб-панель: $(web_url)$([[ "${WEB_MAXAPP:-0}" == 1 ]] && echo " · мини-приложение MAX")"
      else err "5. Веб-панель не открывается: $(web_url) — пункт 7 (выключить и включить)"; fi
    else
      printf ' %s○%s 5. Веб-панель выключена (по желанию): пункт 7\n' "$C_D" "$C_0"
    fi
    if [[ -n "$next" ]]; then
      printf '\n %s👉 Сейчас нужно:%s %s\n' "$C_Y" "$C_0" "$next"
    else
      printf '\n %s✅ Всё готово:%s напишите боту в MAX «меню» — появится панель с кнопками.\n' "$C_G" "$C_0"
    fi
    printf '\n'
    kv "🔔" "Получатели" "основной чат${MAX_CHATS:+ и ещё $(wc -w <<<"$MAX_CHATS")}"
    kv "🌙" "Тихие часы" "${MAX_QUIET:-выключены}"
    kv "📩" "Новые письма" "${MAX_WATCH:-ни из одного ящика}"
    printf '\n'
    if bot_active; then printf '  1) ⏸️  Выключить бота (оповещения останутся, кнопок не будет)\n'
    else printf '  1) ▶️  Запустить бота\n'; fi
    printf '  2) 👑 Стать администратором по коду\n'
    if [[ "${MAX_HOOK:-0}" == "1" ]]; then printf '  3) 📡 Выключить webhook (вернуть опрос)\n'
    else printf '  3) ⚡ Включить webhook (кнопки срабатывают мгновенно)\n'; fi
    printf '  4) 🌙 Тихие часы\n'
    printf '  5) 📩 Новые письма в MAX: добавить или убрать ящик\n'
    printf '  6) 👥 Убрать администратора или получателя\n'
    if web_on; then printf '  7) 🌐 Выключить веб-панель\n'; else printf '  7) 🌐 Включить веб-панель (и мини-приложение MAX)\n'; fi
    if web_on; then
      if [[ "${WEB_MAXAPP:-0}" == 1 ]]; then printf '  8) 📱 Кнопка «Панель»: открывать в браузере\n'
      else printf '  8) 📱 Мини-приложение MAX подключено в business.max.ru — открывать внутри MAX\n'; fi
    fi
    printf '  0) ↩️  Назад\n'
    read -r -p "Выбор: " c </dev/tty || return 0
    case "$c" in
      1) if bot_active; then run_action do_bot off; else run_action do_bot on; fi ;;
      2) run_action do_bot claim ;;
      3) if [[ "${MAX_HOOK:-0}" == "1" ]]; then run_action do_bot webhook off; else run_action do_bot webhook on; fi ;;
      4) run_action do_notify_quiet ;;
      5) run_action do_notify_mail list
         read -r -p "Адрес ящика (уже есть в списке — уберу, нет — добавлю), Enter — назад: " c </dev/tty || c=""
         if [[ -n "$c" ]]; then
           if [[ " $MAX_WATCH " == *" $(mb_addr "$c") "* ]]; then run_action do_notify_mail del "$c"; else run_action do_notify_mail add "$c"; fi
         fi ;;
      6) ids=(); i=0
         for id in $MAX_ADMINS $MAX_CHATS; do
           i=$(( i + 1 )); ids+=("$id"); nm=$(bot_people_name "$id")
           printf '  %d) %s %s (%s)\n' "$i" "$([[ " $MAX_ADMINS " == *" $id "* ]] && echo "👑" || echo "🔔")" "${nm:-без имени}" "$id"
         done
         if (( i == 0 )); then note "Никого нет: администраторы и получатели появятся, когда напишут боту."
         else
           read -r -p "Номер (Enter — назад): " c </dev/tty || c=""
           if [[ "$c" =~ ^[0-9]+$ ]] && (( c >= 1 && c <= i )); then run_action do_bot remove "${ids[c-1]}"; fi
         fi ;;
      7) if web_on; then run_action do_web off; else run_action do_web on; fi ;;
      8) if web_on; then
           if [[ "${WEB_MAXAPP:-0}" == 1 ]]; then run_action do_web maxapp off
           else
             note "В business.max.ru → Чат-боты → ваш бот → ⋮ → Настройки укажите адрес мини-приложения:"
             note "$(web_url)"
             confirm "Адрес указан?" && run_action do_web maxapp on
           fi
         fi ;;
      *) return 0 ;;
    esac
  done
}

notify_submenu() {
  local c
  SUBMENU_BACK=0
  printf '\n🔔 Оповещения в MAX\n'
  printf '  1) ⚙️  Подключить бота (токен, chat_id)\n  2) 🧪 Отправить пример сообщения\n'
  printf '  3) 📏 Ширина сообщений (длина линии под заголовком)\n'
  local bs
  if ! max_configured; then bs="не подключён — сначала пункт 1"
  elif ! bot_active; then bs="⚠ не запущен"
  elif [[ -z "$MAX_ADMINS" ]]; then bs="⚠ нет администратора"
  else bs="работает$([[ "${MAX_HOOK:-0}" == "1" ]] && echo ", webhook")"; fi
  printf '  4) 🤖 Бот с кнопками и его настройки: %s\n' "$bs"
  printf '  0) ↩️  Назад\n'
  read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
  case "$c" in
    1) run_action do_notify_setup ;;
    2) run_action do_notify_test ;;
    3) run_action do_notify_width ;;
    4) bot_settings_menu; SUBMENU_BACK=1 ;;
    *) SUBMENU_BACK=1 ;;
  esac
}

# ============================================================================
# Автонастройка почтовых программ и MTA-STS
# ============================================================================
# self_https ИМЯ ПУТЬ [аргументы curl] — запрос к своему NPM по имени, с проверкой сертификата
self_https() {
  local host="$1" path="$2"
  shift 2
  curl -sS -m 15 --resolve "$host:443:127.0.0.1" "https://$host$path" "$@" 2>/dev/null
}

autoconfig_works() {
  grep -q '<incomingServer' <<<"$(self_https "autoconfig.$1" "/mail/config-v1.1.xml?emailaddress=test@$1")"
}

autodiscover_works() {
  local r
  r=$(self_https "autodiscover.$1" /autodiscover/autodiscover.xml -H 'Content-Type: text/xml' --data \
    "<?xml version=\"1.0\"?><Autodiscover xmlns=\"http://schemas.microsoft.com/exchange/autodiscover/outlook/requestschema/2006\"><Request><EMailAddress>test@$1</EMailAddress><AcceptableResponseSchema>http://schemas.microsoft.com/exchange/autodiscover/outlook/responseschema/2006a</AcceptableResponseSchema></Request></Autodiscover>")
  grep -q '<Server>' <<<"$r"
}

mtasts_policy_works() { grep -q '^version: STSv1' <<<"$(self_https "mta-sts.$1" /.well-known/mta-sts.txt)"; }

# id политики MTA-STS: из зоны Stalwart (каким должен быть) и из DNS (какой опубликован)
mtasts_want_id() {
  [[ -r "$DNS_DIR/$1.zone" ]] || return 0
  sed -n 's/^_mta-sts\.[^[:space:]]*[[:space:]].*"v=STSv1; *id=\([0-9A-Za-z]*\)".*/\1/p' "$DNS_DIR/$1.zone" | head -n 1
}
mtasts_dns_id() {
  dnsq +short TXT "_mta-sts.$1" 2>/dev/null | tr -d '"' | sed -n 's/.*v=STSv1; *id=\([0-9A-Za-z]*\).*/\1/p' | head -n 1
}
mtasts_mode() { st_cli get mtasts --json 2>/dev/null | jq -r '.mode // "testing"' 2>/dev/null || echo testing; }

# Имя записи относительно зоны регистратора
dns_rel() {
  local n="$1" z
  z=$(dns_zone_of "$n")
  if [[ "$n" == "$z" ]]; then printf '@'; else printf '%s' "${n%."$z"}"; fi
}

clients_status() {
  local d st ok_cnt=0 total=0 want got mode
  local -a todo=()
  dns_init
  st_export_dns
  hdr "🪄 АВТОНАСТРОЙКА ПРОГРАММ И MTA-STS"
  note "Автонастройка: в Thunderbird, Outlook, «Почте» iPhone и Android достаточно ввести адрес и пароль —"
  note "серверы и порты программа найдёт сама. MTA-STS запрещает другим серверам передавать вам почту"
  note "без шифрования; отчёты TLS (TLS-RPT) присылают Gmail, Mail.ru и др., если шифрование не удалось."
  while read -r d; do
    printf '\n   %s📌 %s%s\n' "$C_B" "$d" "$C_0"
    # имя<TAB>что проверяем<TAB>тип записи<TAB>значение
    local line name what t v good
    for line in \
      "autoconfig.$d"$'\t'"Thunderbird, «Почта» Android"$'\t'CNAME$'\t'"$MAIL_HOSTNAME" \
      "autodiscover.$d"$'\t'"Outlook"$'\t'CNAME$'\t'"$MAIL_HOSTNAME" \
      "_imaps._tcp.$d"$'\t'"iPhone, Mac и др. (SRV IMAP)"$'\t'SRV$'\t'"0 1 993 $MAIL_HOSTNAME" \
      "_submissions._tcp.$d"$'\t'"iPhone, Mac и др. (SRV SMTP)"$'\t'SRV$'\t'"0 1 465 $MAIL_HOSTNAME" \
      "mta-sts.$d"$'\t'"MTA-STS: сайт политики"$'\t'CNAME$'\t'"$MAIL_HOSTNAME" \
      "_mta-sts.$d"$'\t'"MTA-STS: запись"$'\t'TXT$'\t'"v=STSv1; id=$(mtasts_want_id "$d")" \
      "_smtp._tls.$d"$'\t'"Отчёты TLS (TLS-RPT)"$'\t'TXT$'\t'"v=TLSRPTv1; rua=mailto:postmaster@$d"; do
      IFS=$'\t' read -r name what t v <<<"$line"
      total=$(( total + 1 )); good=0; st=""
      case "$name" in
        autoconfig.*|autodiscover.*|mta-sts.*)
          if domain_points_here "$name"; then
            case "$name" in
              autoconfig.*) autoconfig_works "$d" && good=1 ;;
              autodiscover.*) autodiscover_works "$d" && good=1 ;;
              mta-sts.*) mtasts_policy_works "$d" && good=1 ;;
            esac
            (( good )) || st="DNS есть, но нет HTTPS → js-mail clients certs"
          fi ;;
        _mta-sts.*)
          want="${v##*id=}"; got=$(mtasts_dns_id "$d")
          if [[ -n "$got" && "$got" == "$want" ]]; then good=1
          elif [[ -n "$got" ]]; then st="в DNS старый id=$got — замените значение"; fi ;;
        _smtp._tls.*) dns_present TXT "$name" "v=TLSRPTv1" && good=1 ;;
        *) dns_present SRV "$name" "$MAIL_HOSTNAME" && good=1 ;;
      esac
      if (( good )); then
        ok_cnt=$(( ok_cnt + 1 ))
        printf '   %s✔%s %s\n' "$C_G" "$C_0" "$what"
      else
        printf '   %s✖%s %s%s\n' "$C_R" "$C_0" "$what" "${st:+ ${C_Y}— $st${C_0}}"
        [[ -n "$st" && "$st" == DNS* ]] || todo+=("$(dns_zone_of "$name")"$'\t'"$t"$'\t'"$(dns_rel "$name")"$'\t'"$v")
      fi
    done
  done < <(mail_domains)

  mode=$(mtasts_mode)
  printf '\n'
  case "$mode" in
    enforce) kv "🔒" "MTA-STS" "строгий режим (enforce): без шифрования почту вам не передадут" ;;
    testing) kv "🧪" "MTA-STS" "режим проверки (testing): ошибки только в отчётах, почта доставляется"
             note "Когда всё ✔ и прошла неделя без отчётов об ошибках: js-mail clients mta-sts enforce" ;;
    *)       kv "⏸️ " "MTA-STS" "выключен ($mode)" ;;
  esac

  if [[ ${#todo[@]} -gt 0 ]]; then
    printf '\n   %sДобавьте у регистратора домена (панель → DNS → «Добавить запись»):%s\n' "$C_B" "$C_0"
    printf '   %sТип    Имя                        Значение%s\n' "$C_D" "$C_0"
    local z cur=""
    for line in "${todo[@]}"; do
      IFS=$'\t' read -r z t name v <<<"$line"
      [[ "$z" == "$cur" ]] || { printf '   %s📌 зона %s%s\n' "$C_D" "$z" "$C_0"; cur="$z"; }
      printf '   %-6s %-26s %s%s%s\n' "$t" "$name" "$C_V" "$v" "$C_0"
    done
    note "У SRV приоритет 0, вес 1 и порт (993 или 465) вводятся в отдельные поля, цель — $MAIL_HOSTNAME."
    note "Если запись с таким именем уже есть (TXT _mta-sts), замените её значение, а не добавляйте вторую."
    note "Через 5–60 минут после добавления выполните: js-mail clients certs — выпустит сертификаты и проверит."
    note "Ночная проверка здоровья тоже сама выпустит сертификаты, когда записи появятся."
  else
    printf '\n'
    ok "Всё настроено: $ok_cnt из $total."
  fi
}

# Выпуск сертификатов для autoconfig/autodiscover/mta-sts (после появления DNS)
clients_certs() {
  local d
  npm_authenticate || die "NPM: не удалось войти под $ADMIN_EMAIL (пароль меняли в веб-интерфейсе?)."
  while read -r d; do npm_mail_domain_hosts "$d"; done < <(mail_domains)
}

# mtasts_set enforce|testing
mtasts_set() {
  local m="${1:-}" d bad=0 want
  case "$m" in
    enforce|testing) ;;
    *) die "Использование: js-mail clients mta-sts enforce|testing" ;;
  esac
  if [[ "$(mtasts_mode)" == "$m" ]]; then ok "MTA-STS уже в режиме $m."; return 0; fi
  if [[ "$m" == "enforce" ]]; then
    while read -r d; do
      if [[ -z "$(mtasts_dns_id "$d")" ]] || ! mtasts_policy_works "$d"; then
        err "MTA-STS для $d не настроен (нет записи _mta-sts или https://mta-sts.$d не отвечает)."
        bad=1
      fi
    done < <(mail_domains)
    (( bad == 0 )) || die "Сначала настройте записи: js-mail clients"
    danger "СТРОГИЙ РЕЖИМ MTA-STS" \
      "Серверы Gmail, Mail.ru и др. перестанут передавать вам почту, если" \
      "сертификат $MAIL_HOSTNAME истечёт или окажется неверным." \
      "Проверка здоровья предупреждает об этом за 14 дней."
    if has_tty; then confirm "Включить строгий режим?" || { log "Отменено."; return 0; }; fi
  fi
  st_cli update mtasts --field mode="$m" >/dev/null || die "Stalwart не сохранил режим MTA-STS."
  st_reload || true
  sleep 1
  st_export_dns
  ok "MTA-STS: режим $m."
  warn "Политика изменилась — обновите у регистратора TXT-запись _mta-sts, иначе другие серверы её не перечитают:"
  while read -r d; do
    want=$(mtasts_want_id "$d")
    printf '   TXT  %-24s %sv=STSv1; id=%s%s\n' "$(dns_rel "_mta-sts.$d")" "$C_V" "$want" "$C_0"
  done < <(mail_domains)
  note "Проверить: js-mail clients"
}

do_clients() (
  local sub="${1:-status}" arg="${2:-}"
  [[ -n "$MAIL_HOSTNAME" ]] || die "Сначала выполните установку."
  mb_need_stalwart
  case "$sub" in
    status) clients_status ;;
    certs|fix) clients_certs; clients_status ;;
    mta-sts|mtasts) mtasts_set "$arg" ;;
    *) die "Использование: js-mail clients [status | certs | mta-sts enforce|testing]" ;;
  esac
)

delivery_submenu() {
  local c
  SUBMENU_BACK=0
  printf '\n📡 Доставка и сеть\n'
  printf '  1) 📤 SMTP-релей: настроить (порт 25 закрыт / нет PTR)\n'
  printf '  2) 📤 SMTP-релей: состояние и проверка входа\n'
  printf '  3) 📤 SMTP-релей: отключить\n'
  printf '  4) 🔄 Автообновление DNS в reg.ru: настроить\n'
  printf '  5) 🔄 Автообновление DNS: обновить сейчас / отключить\n'
  printf '  6) 🛰️  Внешний мониторинг (healthchecks.io / Uptime Kuma)\n'
  printf '  7) 🧰 Порты и проброс на роутере\n'
  printf '  8) 🪄 Автонастройка почтовых программ и MTA-STS\n'
  printf '  0) ↩️  Назад\n'
  read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
  case "$c" in
    1) run_action do_relay setup ;;
    2) run_action do_relay status; if relay_configured; then run_action do_relay test; fi ;;
    3) run_action do_relay off ;;
    4) run_action do_ddns setup ;;
    5) run_action do_ddns status
       if ddns_configured; then
         read -r -p "r — обновить сейчас, off — отключить, Enter — назад: " c </dev/tty || c=""
         case "$c" in r|R) run_action do_ddns run ;; off) run_action do_ddns off ;; esac
       fi ;;
    6) run_action do_monitor setup ;;
    7) run_action do_ports ;;
    8) run_action do_clients status ;;
    *) SUBMENU_BACK=1 ;;
  esac
}

menu() {
  has_tty || die "Меню требует терминала. Команды: js-mail help"
  local choice
  while true; do
    draw_dashboard
    read -r -p "Выберите пункт: " choice </dev/tty || exit 0
    case "$choice" in
      1|m|M) mailbox_submenu; if [[ $SUBMENU_BACK -eq 1 ]]; then continue; fi ;;
      2) domain_submenu; if [[ $SUBMENU_BACK -eq 1 ]]; then continue; fi ;;
      3) run_action do_migrate ;;
      4) run_action do_test_send ;;
      5|h|H) run_action do_health ;;
      6|i|I) run_action do_info ;;
      7) run_action do_unban ;;
      8) reports_submenu; if [[ $SUBMENU_BACK -eq 1 ]]; then continue; fi ;;
      18|n|N) nextcloud_submenu; if [[ $SUBMENU_BACK -eq 1 ]]; then continue; fi ;;
      9) delivery_submenu; if [[ $SUBMENU_BACK -eq 1 ]]; then continue; fi ;;
      10) notify_submenu; if [[ $SUBMENU_BACK -eq 1 ]]; then continue; fi ;;
      11) backup_submenu; if [[ $SUBMENU_BACK -eq 1 ]]; then continue; fi ;;
      12) run_action do_restore ;;
      13|u|U) run_action do_update ;;
      14|s|S) run_action do_self_update
          if [[ $ACTION_RC -eq 0 ]]; then pause; plain_filter_off; exec "$SELF_PATH"; fi ;;
      15) run_action do_rollback ;;
      17) autoupdate_submenu; if [[ $SUBMENU_BACK -eq 1 ]]; then continue; fi ;;
      16) run_action do_install ;;
      99) run_action do_uninstall
          if [[ ! -e "$LINK_PATH" ]]; then exit 0; fi ;;
      0|q|Q) printf 'До встречи!\n'; exit 0 ;;
      "") continue ;;
      *) warn "Нет такого пункта." ;;
    esac
    pause
  done
}

do_theme() (
  case "${1:-}" in
    auto|plain|color)
      printf '%s\n' "$1" >"$BASE_DIR/theme"
      case "$1" in
        auto)  ok "Оформление: авто — в текстовой консоли (TERM=linux) без эмодзи, иначе цветное." ;;
        plain) ok "Оформление: простое, без эмодзи." ;;
        color) ok "Оформление: цветное с эмодзи." ;;
      esac ;;
    "") note "Сейчас: $(cat "$BASE_DIR/theme" 2>/dev/null || echo auto) (TERM=${TERM:-?}). Сменить: js-mail theme auto|plain|color" ;;
    *) die "Использование: js-mail theme auto|plain|color" ;;
  esac
)

usage() {
  cat <<EOF
js-mail $JS_VERSION — управление почтой и облаком

Использование: sudo js-mail [команда]
  (без команды)    интерактивное меню
  install          полная установка
  info             адреса, пароли, DNS-записи
  dns              только таблица DNS-записей с проверкой
  ports [mikrotik] какие порты (TCP/UDP) открыть на роутере; mikrotik — готовые команды (hairpin NAT)
  domain list|add|remove <домен>   почтовые домены
  webmail          подключить веб-почту в Nextcloud (приложение «Почта»)
  report           сводка (ящики, диск, бэкапы, SSL, проблемы) — в MAX и на экран
  report month [ГГГГ-ММ]   отчёт за месяц: письма, спам, рост ящиков и диска, атаки
  dmarc [дней]     отчёты DMARC: кто отправлял письма от имени ваших доменов
  send-limit [N|off]   порог «подозрительной рассылки»: писем в час с одного ящика (по умолчанию 100)
  nextcloud [status | passwd|disable|enable <польз.> | apps [update]]   пользователи и приложения Nextcloud
  unban [IP]       снять блокировку IP (Stalwart и Fail2ban)
  mailbox list|add|passwd|alias|quota|forward|vacation|apppass|send|del ...   почтовые ящики
                   (alias <ящик> add|del <псевдоним>, quota <ящик> <ГБ>,
                    copy <откуда> <куда> [--move] [--merge] | status, rename <ящик> <новый адрес|@домен>,
                    forward <ящик> <куда>|off [copy|move], vacation <ящик> on "текст" [ГГГГ-ММ-ДД]|off)
  maillog [ящик] [часов]   журнал писем: принято, отклонено и почему, спам, доставка
  spam [ящик] [часов]      что попало в «Спам» (по умолчанию за сутки, все ящики)
  spam allow <ящик|all> <адрес|@домен>   не спам: доверять отправителю, вернуть его письма
  test-send [адрес]  тестовое письмо: очередь, отказы, отчёт SPF/DKIM (без адреса — port25.com)
  test-ru [домен]    доставка в Яндекс и Mail.ru: разговор с их серверами без отправки письма, PTR, SPF, DKIM, DMARC
  relay setup|status|test|off   SMTP-релей для исходящей почты (порт 25 закрыт / нет PTR)
  ddns setup|run|status|off     автообновление A-записей в reg.ru при смене IP
  monitor setup|<URL>|test|off  внешний мониторинг (healthchecks.io, Uptime Kuma)
  notify-setup [токен]  настройка оповещений MAX
  notify-test      пример оформленного сообщения в MAX
  backup-setup     настройка S3 и расписания
  backup           бэкап в S3 прямо сейчас
  backup-check     проверка целостности бэкапов и пробное восстановление
  restore          восстановление из S3
  migrate [status|stop]   перенос писем (imapsync) в фоне; ход переноса; остановить
  update [--no-backup]  бэкап, затем обновление контейнеров и сертификатов (с автооткатом)
  rollback         вернуть NPM и Stalwart к версиям до последнего update
  self-update      обновление самого js-mail
  autoupdate on|off|status | containers on|off | reboot on|off   автообновление: JS Mail ночью, контейнеры по воскресеньям, перезагрузка
  notify-width [N]        ширина сообщений MAX: длина линии под заголовком (0 — без линии)
  notify-quiet [23-8|off] тихие часы: несрочные сообщения MAX без звука
  notify-mail list|add|del <ящик>   сообщать в MAX о новых письмах ящика
  bot on|off|status|claim|remove <id>   бот MAX с кнопками (только администраторам)
  selfreg open|on|off|status | quota <ГБ> | domains <домены>   ящики через бота MAX: сразу / по заявке / закрыто
  invite [list] | add [домен] [человек] [дней] | del <код>   приглашения: ящик через бота сразу
  users [list] | requests | approve|reject <id> | unlink <адрес|id>   пользователи MAX, заявки на ящики
  web on|off|status|link|maxapp on|off   веб-панель и мини-приложение MAX
  reboot [--yes]          перезагрузить сервер (с сообщением в MAX до и после)
  clients [certs | mta-sts enforce|testing]   автонастройка почтовых программ и MTA-STS: проверка и записи DNS
  sync-certs       передать SSL-сертификат из NPM в Stalwart
  ssl [renew [домен]]  сертификаты Let's Encrypt: сроки; продлить сейчас
  health [--full|--cron]  диагностика (--full — все проверки, а не только итоги разделов)
  theme auto|plain|color   оформление: plain — без эмодзи (для текстовой консоли)
  uninstall        удаление js-mail (с сохранением данных или полностью)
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
  ensure_self_installed "$@"
  post_update_check "$cmd"
  theme_detect
  plain_filter_on
  case "$cmd" in
    menu)         menu ;;
    install)      do_install ;;
    info)         do_info ;;
    dns)          do_dns ;;
    ports)        do_ports "${2:-}" ;;
    domain)       do_domain "${2:-list}" "${3:-}" ;;
    webmail)      do_webmail ;;
    report)       if [[ "${2:-}" == "month" ]]; then report_month "${3:-}"; else do_report; fi ;;
    dmarc)        do_dmarc "${2:-7}" ;;
    send-limit)   do_send_limit "${2:-}" ;;
    nextcloud|nc) shift; do_nextcloud "$@" ;;
    unban)        do_unban "${2:-}" ;;
    notify-setup) do_notify_setup "${2:-}" ;;
    notify-test)  do_notify_test ;;
    notify-width) do_notify_width "${2:-}" ;;
    notify-quiet) do_notify_quiet "${2:-}" ;;
    notify-mail)  do_notify_mail "${2:-list}" "${3:-}" ;;
    bot)          shift; do_bot "$@" ;;
    selfreg)      shift; do_selfreg "$@" ;;
    invite)       shift; do_invite "$@" ;;
    users)        shift; do_users "$@" ;;
    web)          shift; do_web "$@" ;;
    copy-run)     mb_copy_run "${2:-}" ;;
    mailbox|mb)   shift; do_mailbox "$@" ;;
    test-send)    if [[ "${2:-}" == "--auto" ]]; then delivery_autotest; else do_test_send "${2:-}"; fi ;;
    test-ru)      do_test_ru "${2:-}" ;;
    maillog|log)  do_maillog "${2:-}" "${3:-}" ;;
    spam)         shift; do_spam "$@" ;;
    relay)        do_relay "${2:-status}" ;;
    ddns)         do_ddns "${2:-status}" ;;
    monitor)      do_monitor "${2:-status}" ;;
    backup-setup) do_backup_setup ;;
    backup)       do_backup ;;
    backup-check) do_backup_check ;;
    restore)      do_restore ;;
    migrate)      case "${2:-}" in
                    status) migrate_status ;;
                    stop)   migrate_stop ;;
                    *)      do_migrate ;;
                  esac ;;
    migrate-run)  do_migrate_run "${2:-}" ;;
    update)       do_update "${2:-}" ;;
    rollback)     do_rollback ;;
    uninstall)    do_uninstall ;;
    self-update)  do_self_update ;;
    post-update)  do_post_update ;;
    sync-certs)   cmd_sync_certs ;;
    ssl)          cmd_ssl "${2:-list}" "${3:-}" ;;
    theme)        do_theme "${2:-}" ;;
    autoupdate)   do_autoupdate "${2:-status}" "${3:-}" ;;
    reboot)       do_reboot "${2:-}" ;;
    clients)      do_clients "${2:-status}" "${3:-}" ;;
    health)       do_health "${2:-}" ;;
    *)            usage; return 1 ;;
  esac
}

main "$@" </dev/null
exit $?
}
