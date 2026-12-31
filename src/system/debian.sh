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
    cron procps iproute2 iptables util-linux sudo wget qrencode inotify-tools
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
  if [[ -f "$AIO_READY_FLAG" ]] && ! wm_rc; then setup_nextcloud_fail2ban || true; fi
  if wm_rc; then setup_roundcube_fail2ban || true; fi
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
# Каждый шаг сам по себе: сбой одного не мешает остальным, а в конце видно, какие не удались
do_post_update() {
  local pfails=()
  # Roundcube: папка настроек должна открываться www-data (раньше её могла закрыть фоновая задача)
  if [[ -d "$RC_DIR/config" ]]; then chown root:33 "$RC_DIR/config" 2>/dev/null || true; chmod 750 "$RC_DIR/config" 2>/dev/null || true; fi
  data_migrate >/dev/null 2>&1 || pfails+=("перенос данных")
  setup_logrotate >/dev/null 2>&1 || true
  docker_dns_guard >/dev/null 2>&1 || true
  ( setup_cron_jobs ) || pfails+=("задания cron и служба бота")
  if container_running stalwart-mail; then
    ( st_alt_port ) >/dev/null 2>&1 || pfails+=("запасной порт отправки")
    ( st_spam_threshold ) >/dev/null 2>&1 || true
    ( postmaster_ensure ) >/dev/null 2>&1 || pfails+=("адрес postmaster")
  fi
  # Постоянный обработчик запросов панели ждёт их через inotify (без него — опрос папки 10 раз в секунду)
  command -v inotifywait >/dev/null 2>&1 || timeout 300 apt-get install -y inotify-tools >/dev/null 2>&1 || true
  web_sync >/dev/null 2>&1 || pfails+=("файлы мини-приложения")
  web_autoenable >/dev/null 2>&1 || true
  npm_hsts_all >/dev/null 2>&1 || true
  # QR-коды приглашений в панели
  command -v qrencode >/dev/null 2>&1 || timeout 300 apt-get install -y qrencode >/dev/null 2>&1 || true
  # Итог обновления придёт в MAX сам, когда службы поднимутся (см. post_update_notice)
  post_update_mark "$(IFS=,; printf '%s' "${pfails[*]}" | sed 's/,/, /g')"
  if (( ${#pfails[@]} )); then
    local f; for f in "${pfails[@]}"; do warn "Не обновилось: $f"; done
    return 1
  fi
  return 0
}

setup_cron_jobs() {
  cat >/etc/cron.d/js-mail <<'EOF'
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
*/30 * * * * root /usr/local/bin/js-mail health --cron >> /var/log/js-mail-health.log 2>&1
*/5 * * * * root /usr/local/bin/js-mail status-page --cron >/dev/null 2>&1
*/5 * * * * root /usr/local/bin/js-mail sys-watch >> /var/log/js-mail-health.log 2>&1
*/5 * * * * root /usr/local/bin/js-mail web-watch >> /var/log/js-mail-health.log 2>&1
@reboot root sleep 240; /usr/local/bin/js-mail health --cron >> /var/log/js-mail-health.log 2>&1
17 4 * * * root /usr/local/bin/js-mail sync-certs >> /var/log/js-mail-certs.log 2>&1
40 3 * * * root /usr/local/bin/js-mail mail-autoclean >> /var/log/js-mail-report.log 2>&1
50 3 * * * root /usr/local/bin/js-mail dkim cron >> /var/log/js-mail-report.log 2>&1
20 5 3 * * root /usr/local/bin/js-mail restore-drill --cron >> /var/log/js-mail-backup.log 2>&1
0 9 * * 1 root /usr/local/bin/js-mail report >> /var/log/js-mail-report.log 2>&1
10 6 * * * root /usr/local/bin/js-mail test-send --auto >> /var/log/js-mail-testsend.log 2>&1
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
  "TCP|2465|0|отправка почты через VPN (SSL/TLS, запасной)"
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

# Hairpin NAT: открываются ли сайты и почта по домену из локальной сети сервера.
# Печатает ok или no; сервер не за роутером — ничего (проверять нечего).
hairpin_state() {
  behind_nat || return 0
  local ip hp
  ip=$(public_ip)
  hp=$(curl -4 -sk -m 6 -o /dev/null -w '%{http_code}' --resolve "$NPM_DOMAIN:443:$ip" "https://$NPM_DOMAIN/" 2>/dev/null || true)
  if [[ -n "$hp" && "$hp" != "000" ]]; then echo ok; else echo no; fi
}
# Команды hairpin для MikroTik без оформления (для панели и бота): две строки или пусто
mikrotik_hairpin() {
  local pub lip lan tcp
  pub=$(public_ip); lip=$(local_ipv4); lan=$(local_subnet); tcp=$(public_tcp_ports | tr ' ' ',')
  [[ -n "$lip" && -n "$lan" && "$pub" =~ ^[0-9.]+$ ]] || return 0
  printf '/ip firewall nat add chain=dstnat src-address=%s dst-address=%s protocol=tcp dst-port=%s action=dst-nat to-addresses=%s comment="js-mail hairpin"\n' "$lan" "$pub" "$tcp" "$lip"
  printf '/ip firewall nat add chain=srcnat src-address=%s dst-address=%s protocol=tcp dst-port=%s action=masquerade comment="js-mail hairpin"\n' "$lan" "$lip" "$tcp"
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
  printf '%s%s%s\n' "$C_V" "$(mikrotik_hairpin)" "$C_0"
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

