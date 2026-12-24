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
findtime = 10m
bantime  = 30m
bantime.increment  = true
bantime.multipliers = 1 48 336
bantime.maxtime = 1w
ignoreip = 127.0.0.0/8 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16
banaction = iptables-multiport
chain    = DOCKER-USER
port     = 80,443
protocol = tcp
EOF
  chmod 644 /etc/fail2ban/filter.d/js-mail-nextcloud.conf /etc/fail2ban/jail.d/js-mail-nextcloud.local
  f2b_db_keep
  if systemctl restart fail2ban; then
    ok "Fail2ban: защита входа в Nextcloud включена (5 ошибок за 10 минут → бан на 30 минут, повторы — сутки и неделя)."
  else
    warn "Fail2ban не перезапустился с правилом для Nextcloud — правило отключено."
    rm -f /etc/fail2ban/jail.d/js-mail-nextcloud.local
    systemctl restart fail2ban || true
  fi
}

# Ступенчатые баны Fail2ban (30 минут → сутки → неделя) считают прошлые баны по базе Fail2ban,
# а она по умолчанию хранит только сутки — продлеваем до восьми дней
f2b_db_keep() {
  mkdir -p /etc/fail2ban/fail2ban.d
  printf '# Создано js-mail: история банов нужна для ступенчатых сроков\n[Definition]\ndbpurgeage = 8d\n' >/etc/fail2ban/fail2ban.d/js-mail.local
  chmod 644 /etc/fail2ban/fail2ban.d/js-mail.local
}
# Уже установленные серверы: переписать правила Nextcloud и Roundcube на ступенчатые баны (один раз)
f2b_tiers_apply() {
  local st="$BASE_DIR/f2b-tiers-v" f n=0
  [[ -f "$st" ]] && return 0   # один раз: и после успеха, и после отказа (иначе перезагрузка шла бы каждую минуту)
  command -v fail2ban-client >/dev/null 2>&1 || return 0
  for f in /etc/fail2ban/jail.d/js-mail-nextcloud.local /etc/fail2ban/jail.d/js-mail-roundcube.local; do
    [[ -f "$f" ]] || continue
    n=$((n + 1))
    grep -q '^bantime.increment' "$f" && continue
    cp -f "$f" "$f.bak"
    sed -i -E 's/^findtime[[:space:]]*=.*/findtime = 10m/; s/^bantime[[:space:]]*=.*/bantime  = 30m\nbantime.increment  = true\nbantime.multipliers = 1 48 336\nbantime.maxtime = 1w/' "$f"
  done
  if (( n == 0 )); then echo 1 >"$st"; return 0; fi
  f2b_db_keep
  if fail2ban-client reload >/dev/null 2>&1; then
    rm -f /etc/fail2ban/jail.d/js-mail-*.local.bak
    echo 1 >"$st"
  else
    # Не принял (старая версия Fail2ban) — вернуть как было
    for f in /etc/fail2ban/jail.d/js-mail-*.local.bak; do [[ -f "$f" ]] && mv -f "$f" "${f%.bak}"; done
    rm -f /etc/fail2ban/fail2ban.d/js-mail.local
    fail2ban-client reload >/dev/null 2>&1 || systemctl restart fail2ban >/dev/null 2>&1 || true
    echo failed >"$st"
  fi
  return 0
}

# Встроенная защита Stalwart: бан IP после неудачных входов в IMAP/SMTP/админку
st_security() {
  local net ips
  st_cli update security \
    --field 'authBanRate={"count":5,"period":600000}' --field authBanPeriod=1800000 \
    --field scanBanPeriod=604800000 --field abuseBanPeriod=86400000 >/dev/null 2>&1 \
    || { warn "Stalwart: не удалось настроить защиту от подбора паролей."; return 0; }
  # Локальная сеть и сети Docker никогда не банятся (иначе за роутером можно забанить всю сеть)
  ips=$(st_cli query allowedip --fields address --json 2>/dev/null || true)
  for net in 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16; do
    if ! grep -qF "\"$net\"" <<<"$ips"; then
      st_cli create allowedip --field address="$net" --field 'reason=js-mail: local network' >/dev/null 2>&1 && st_bl_reload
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
      st_bl_reload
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

