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
# Списки заблокированных и своих IP Stalwart держит в памяти: без перечитывания удалённый бан
# продолжает действовать (соединения отклоняются), а новый — не сразу
st_bl_reload() {
  st_cli create action --field '@type=ReloadBlockedIps' >/dev/null 2>&1 || true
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
      if [[ -n "$BACKUP_MX" ]]; then save_relay; else rm -f "$RELAY_ENV"; fi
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


# ---- Резервный MX: второй сервер, который принимает почту, пока этот недоступен ----------------
# js-mail сам второй сервер не поднимает: это услуга хостера или сервиса (backup MX), либо свой
# второй сервер. Здесь — его имя: запись MX 20 в таблицах DNS, проверка в health и в «Домены и DNS».
# Резервный MX хранит письма и передаёт их сюда, когда этот сервер снова отвечает.
bmx_port25() { timeout 6 bash -c "exec 3<>/dev/tcp/$1/25" 2>/dev/null; }
do_backup_mx() (
  local v="${1:-status}" d miss=""
  [[ -n "$MAIL_HOSTNAME" ]] || die "Сначала выполните установку."
  case "$v" in
    status)
      hdr "📮 РЕЗЕРВНЫЙ MX"
      if [[ -z "$BACKUP_MX" ]]; then
        note "Не задан: пока сервер недоступен, отправители держат письма у себя и повторяют до 5 дней."
        note "Резервный MX (услуга хостера, сервиса или свой второй сервер) примет почту за это время."
        note "Задать: js-mail backup-mx mx2.example.ru"
        return 0
      fi
      kv "📮" "Резервный MX" "$BACKUP_MX (приоритет 20)"
      if bmx_port25 "$BACKUP_MX"; then ok "Порт 25 на $BACKUP_MX отвечает"; else warn "Порт 25 на $BACKUP_MX не отвечает (или исходящий порт 25 закрыт у провайдера)"; fi
      while read -r d; do
        if grep -qixF "$BACKUP_MX" <<<"$(dnsq +short MX "$d" 2>/dev/null | awk '{print $2}' | sed 's/\.$//')"; then ok "$d: MX 20 $BACKUP_MX есть"
        else warn "$d: нет записи MX 20 $BACKUP_MX — добавьте у регистратора"; miss=1; fi
      done < <(mail_domains)
      note "Резервный MX должен принимать почту для ваших доменов и передавать её на $MAIL_HOSTNAME."
      [[ -z "$miss" ]] ;;
    off|none|-)
      BACKUP_MX=""; save_relay; ok "Резервный MX убран. Удалите записи MX 20 у регистратора." ;;
    *)
      v="${v,,}"; v="${v%.}"
      valid_domain "$v" || die "Некорректное имя сервера: $v"
      [[ "$v" != "${MAIL_HOSTNAME,,}" ]] || die "Это имя этого сервера — нужен другой"
      BACKUP_MX="$v"; save_relay
      ok "Резервный MX: $v. Добавьте у регистратора каждому домену запись MX с приоритетом 20:"
      while read -r d; do printf '   %-28s MX 20 %s%s%s\n' "$d" "$C_V" "$v" "$C_0"; done < <(mail_domains)
      note "Проверить: js-mail backup-mx" ;;
  esac
)
