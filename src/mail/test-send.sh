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
  local dom="${1:-}" ip ptr res dk p bad=0 soft=0 name mxd rcpt out step code txt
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
  elif [[ -n "$ptr" ]]; then warn "PTR: $ip → $ptr, а нужно $MAIL_HOSTNAME — попросите провайдера поменять"; soft=1
  else warn "PTR для $ip нет — Mail.ru и Яндекс часто кладут такие письма в спам; PTR настраивает провайдер"; soft=1; fi
  if ! relay_configured && ! grep -qxF "$ip" <<<"$(dnsq +short A "$MAIL_HOSTNAME" 2>/dev/null)"; then
    warn "$MAIL_HOSTNAME не указывает на $ip — имя в приветствии (EHLO) не совпадёт с IP"; soft=1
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
  if [[ -z "$res" ]]; then warn "DMARC для $dom нет — Mail.ru без него чаще кладёт письма в спам"; soft=1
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
  if (( bad )); then warn "Письма в Яндекс и Mail.ru могут не доходить или попадать в спам — исправьте то, что отмечено выше."; return 1; fi
  if (( soft )); then ok "Яндекс и Mail.ru готовы принимать письма; замечания выше влияют на попадание в спам."; return 0; fi
  ok "Яндекс и Mail.ru готовы принимать письма с этого сервера."
}

do_test_send() (
  local to="${1:-}" verifier=0 addr did old id="" pass tmp out q st last="" i gone=0 uid body
  [[ -n "$MAIL_HOSTNAME" ]] || die "Сначала выполните установку."
  mb_need_stalwart
  if [[ -z "$to" ]] && has_tty; then
    note "Enter — автопроверка: сервер поговорит с почтой Яндекса и Mail.ru (письмо не отправляется)"
    note "и проверит PTR, SPF, DKIM, DMARC. Или укажите свой адрес — придёт настоящее тестовое письмо"
    note "с временного ящика $TEST_USER@$MAIL_DOMAIN (он удалится после проверки)."
    ask to "Адрес получателя (Enter — Яндекс и Mail.ru)" ""
  fi
  if [[ -z "$to" ]]; then do_test_ru; return $?; fi
  if [[ "$to" == port25 ]]; then to="$TEST_VERIFIER"; verifier=1; fi
  [[ "$to" =~ ^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$ ]] || die "Некорректный адрес: $to"
  # Домен получателя подключён на этом сервере: письмо не уйдёт наружу, а ящика здесь нет
  if is_mail_domain "${to#*@}" && [[ -z "$(mb_resolve "${to,,}")" ]]; then
    local mx; mx=$(dns_init >/dev/null 2>&1; dnsq +short MX "${to#*@}" 2>/dev/null | awk '{print $NF}' | sed 's/\.$//' | head -n 1)
    if [[ -n "$mx" && "$mx" != "$MAIL_HOSTNAME" ]]; then
      die "Домен ${to#*@} подключён на этом сервере, но его почта — на $mx. Сервер считает адреса @${to#*@} своими и не отправляет их туда, а ящика ${to,,} здесь нет. Если почта домена остаётся на $mx — удалите домен отсюда: js-mail domain remove ${to#*@}"
    fi
    die "Ящика ${to,,} на этом сервере нет (домен ${to#*@} — здешний). Проверьте адрес или создайте ящик."
  fi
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

