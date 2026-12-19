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

# tlsrpt_json ДНЕЙ — сводка отчётов TLS (TLS-RPT), которые прислали Gmail, Microsoft и др.
tlsrpt_json() {
  local since
  since=$(date -u -d "-${1:-14} days" +%Y-%m-%dT%H:%M:%SZ)
  jm "$(jq -cn '[["x:TlsExternalReport/query", {}, "0"],
    ["x:TlsExternalReport/get", {"#ids": {resultOf: "0", name: "x:TlsExternalReport/query", path: "/ids"}, properties: ["receivedAt", "from", "report"]}, "1"]]')" 2>/dev/null \
  | jq -c --arg s "$since" '
      def g(a; b): (.[a] // .[b]);
      def arr: if type == "object" then [.[]] elif type == "array" then . else [] end;
      [.methodResponses[1][1].list[]? | select((.receivedAt // "") >= $s)] as $r
      | [$r[] | .report | (g("policies"; "policies") | arr)[]] as $p
      | {reports: ($r | length), orgs: ($r | map(.report | g("organizationName"; "organization-name") // "?") | unique),
         ok: ([$p[] | (g("summary"; "summary") // {}) | g("totalSuccessfulSessionCount"; "total-successful-session-count") // 0] | add // 0),
         fail: ([$p[] | (g("summary"; "summary") // {}) | g("totalFailureSessionCount"; "total-failure-session-count") // 0] | add // 0),
         why: ([$p[] | (g("failureDetails"; "failure-details") | arr)[] | {t: (g("resultType"; "result-type") // "?" | tostring), n: (g("failedSessionCount"; "failed-session-count") // 0)}]
               | group_by(.t) | map({t: .[0].t, n: (map(.n) | add)}) | sort_by(-.n) | .[0:4])}'
}
# Понятные названия ошибок TLS-RPT
tls_why() {
  case "$1" in
    certificate-expired) echo "сертификат истёк" ;; certificate-host-mismatch) echo "сертификат не на то имя" ;;
    certificate-not-trusted|validation-failure) echo "сертификату не доверяют" ;;
    starttls-not-supported) echo "сервер не предложил шифрование" ;;
    sts-policy-fetch-error|sts-policy-invalid|sts-webpki-invalid) echo "политика MTA-STS не открылась" ;;
    *) printf '%s' "$1" ;;
  esac
}
# Все домены готовы к строгому режиму: запись _mta-sts с нужным id и политика по https
mtasts_ready() {
  local d want got
  while read -r d; do
    [[ -n "$d" ]] || continue
    want=$(mtasts_want_id "$d"); got=$(mtasts_dns_id "$d")
    [[ -n "$got" && "$got" == "$want" ]] && mtasts_policy_works "$d" || return 1
  done < <(mail_domains)
}
bot_screen_mtasts() {
  local d want got mode j BOT_HDR=net n
  local -a L=() R=()
  dns_init; st_export_dns >/dev/null 2>&1 || true
  mode=$(mtasts_mode)
  case "$mode" in
    enforce) L+=("🔒 Режим: <b>строгий</b> — без шифрования почту вам не передадут") ;;
    testing) L+=("🧪 Режим: <b>проверка</b> — ошибки шифрования только попадают в отчёты") ;;
    *)       L+=("⏸ Режим: выключен") ;;
  esac
  L+=("")
  while read -r d; do
    [[ -n "$d" ]] || continue
    want=$(mtasts_want_id "$d"); got=$(mtasts_dns_id "$d")
    if [[ -z "$got" ]]; then L+=("🔴 $(h "$(nolink "$d")") — нет TXT-записи _mta-sts")
    elif [[ "$got" != "$want" ]]; then L+=("🟡 $(h "$(nolink "$d")") — в DNS старый id, обновите TXT _mta-sts: <code>v=STSv1; id=$(h "$want")</code>")
    elif ! mtasts_policy_works "$d"; then L+=("🔴 $(h "$(nolink "$d")") — политика не открывается по https://mta-sts․$(h "$(nolink "$d")")")
    else L+=("✅ $(h "$(nolink "$d")") — запись и политика в порядке"); fi
  done < <(mail_domains)
  if j=$(tlsrpt_json 14) && [[ -n "$j" ]]; then
    L+=("")
    if [[ "$(jq -r .reports <<<"$j")" == "0" ]]; then
      L+=("📭 Отчётов TLS за 14 дней нет. Их присылают Gmail, Microsoft, Mail.ru — на postmaster@ваш-домен.")
    else
      local rn ro rk
      rn=$(jq -r .reports <<<"$j"); ro=$(jq -r '.orgs | join(", ")' <<<"$j"); rk=$(jq -r .ok <<<"$j")
      L+=("📨 Отчётов TLS за 14 дней: <b>$rn</b> от $(h "$ro")")
      L+=("✅ Защищённых соединений: <b>$rk</b>")
      n=$(jq -r .fail <<<"$j")
      if [[ "$n" == "0" ]]; then L+=("❌ Ошибок шифрования: 0")
      else
        L+=("❌ Ошибок шифрования: <b>$n</b>")
        while IFS=$'\t' read -r d got; do L+=("• $(h "$(tls_why "$d")") — $got"); done < <(jq -r '.why[] | [.t, (.n | tostring)] | @tsv' <<<"$j")
      fi
    fi
  fi
  if [[ "$mode" == testing ]]; then
    if mtasts_ready; then
      L+=("" "Всё готово к строгому режиму. Включайте, если неделю не было ошибок шифрования.")
      R+=("$(kb_row "🔒 Включить строгий режим|e/ask:mtaenf")")
    else
      L+=("" "Сначала настройте записи у регистратора — их покажет «Автонастройка».")
    fi
  elif [[ "$mode" == enforce ]]; then
    R+=("$(kb_row "🧪 Вернуть режим проверки|e/ask:mtatest")")
  fi
  scr "$(mx_msg "🔒" "MTA-STS — шифрование входящей почты" "${L[@]}")" "$(kb "${R[@]}" "$(kb_row "🪄 Автонастройка|job:clients" "📊 DMARC|e/dmarc")" "$(nav_row mtasts)")"
}
# Раз в неделю (вместе с DMARC): подсказать строгий режим или предупредить об ошибках
mtasts_advise() {
  local mode j f="$BASE_DIR/mtasts-advised" n
  mode=$(mtasts_mode)
  j=$(tlsrpt_json 14) || return 0
  [[ -n "$j" ]] || return 0
  n=$(jq -r '.fail // 0' <<<"$j")
  if [[ "$mode" == enforce ]] && (( n > 0 )); then
    notify "$(mx_msg "⚠️" "MTA-STS: $n соединений без шифрования" \
      "Серверы $(h "$(jq -r '.orgs | join(", ")' <<<"$j")") не смогли передать почту по защищённому каналу." \
      "$(jq -r '.why[] | "• " + .t + " — " + (.n | tostring)' <<<"$j" | while IFS= read -r l; do printf '%s\n' "$(h "$l")"; done)" \
      "В строгом режиме такие письма не доставляются. Чаще всего виноват сертификат $(h "$(nolink "$MAIL_HOSTNAME")").")" \
      "$(kb "$(kb_row "🔒 MTA-STS|mtasts" "🔐 SSL|ssl")")"
    return 0
  fi
  [[ "$mode" == testing ]] || return 0
  (( n == 0 )) && [[ "$(jq -r .reports <<<"$j")" != "0" ]] || return 0
  [[ -f "$f" ]] && (( $(date +%s) - $(stat -c %Y "$f") < 30 * 86400 )) && return 0
  mtasts_ready || return 0
  touch "$f"
  notify_info "$(mx_msg "🔒" "Можно включить строгий MTA-STS" \
    "За 2 недели $(h "$(jq -r '.orgs | join(", ")' <<<"$j")") передали вам почту по защищённому каналу <b>$(jq -r .ok <<<"$j")</b> раз и ни разу не столкнулись с ошибкой." \
    "Строгий режим запретит передавать вашу почту без шифрования — её нельзя будет подслушать по дороге.")" \
    "$(kb "$(kb_row "🔒 Включить|ask:mtaenf" "🔍 Подробнее|mtasts")")"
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

