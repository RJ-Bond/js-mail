# Смена ключей подписи DKIM.
# Stalwart подписывает письма «активными» ключами, а записи DNS у регистратора правятся вручную,
# поэтому смена идёт в два шага, без единого письма с неподтверждённой подписью:
#   1) новые ключи RSA и Ed25519 создаются «ожидающими» — ими ещё не подписывают, их записи видны в экране DNS;
#   2) когда записи появились в DNS — новые ключи становятся активными, старые «уходят» (ещё неделю остаются
#      в DNS: письма, отправленные до смены, проверяются по ним), потом js-mail удаляет их сам.
# Раз в год (ключу больше 365 дней) — напоминание в MAX.
DKIM_STATE="$BASE_DIR/dkim-rotate"   # строки: домен<TAB>время переключения (epoch)<TAB>время напоминания (epoch)
DKIM_KEEP_DAYS=7

# То же, что st_cli, но тело запроса читается со стандартного ввода: приватный ключ не попадает в список процессов
st_cli_in() {
  if [[ -n "$STALWART_API_KEY" ]]; then
    STALWART_URL="http://stalwart-mail:8080" STALWART_TOKEN="$STALWART_API_KEY" \
      docker run --rm -i --network proxy-net -e STALWART_URL -e STALWART_TOKEN "$STALWART_CLI_IMAGE" "$@"
  else
    STALWART_URL="http://stalwart-mail:8080" STALWART_USER="$STALWART_ADMIN_USER" STALWART_PASSWORD="$STALWART_INIT_PASS" \
      docker run --rm -i --network proxy-net -e STALWART_URL -e STALWART_USER -e STALWART_PASSWORD "$STALWART_CLI_IMAGE" "$@"
  fi
}

# ID_ДОМЕНА → строки id<TAB>селектор<TAB>стадия<TAB>алгоритм (rsa|ed25519)
dkim_keys() {
  st_cli query dkimsignature --where domainId="$1" --json 2>/dev/null \
    | jq -r '[.id, .selector, .stage, (.["@type"] | if test("Rsa") then "rsa" else "ed25519" end)] | @tsv' 2>/dev/null
}

# Дата ключа: из селектора (v1-rsa-20261217, jsm-rsa-20261221) — 8 цифр подряд
dkim_sel_epoch() {
  local s
  s=$(grep -oE '(19|20)[0-9]{6}' <<<"$1" | tail -n 1)
  [[ -n "$s" ]] && date -d "$s" +%s 2>/dev/null
}

dkim_state_get() { # ДОМЕН ПОЛЕ(2|3)
  [[ -s "$DKIM_STATE" ]] || return 0
  awk -F'\t' -v d="$1" -v f="$2" '$1 == d { print $f; exit }' "$DKIM_STATE"
}
dkim_state_set() { # ДОМЕН ПОЛЕ(2|3) ЗНАЧЕНИЕ
  local t="$DKIM_STATE.$$"
  { [[ -s "$DKIM_STATE" ]] && awk -F'\t' -v d="$1" '$1 != d' "$DKIM_STATE"
    awk -v d="$1" -v f="$2" -v v="$3" -v a="$(dkim_state_get "$1" 2)" -v b="$(dkim_state_get "$1" 3)" \
      'BEGIN { if (f == 2) a = v; else b = v; print d "\t" a "\t" b }'
  } >"$t" && mv -f "$t" "$DKIM_STATE"
  chmod 600 "$DKIM_STATE" 2>/dev/null || true
}

# Записи ключа в зоне Stalwart: СЕЛЕКТОР ДОМЕН → имя<TAB>значение
dkim_zone_rec() {
  zone_records "$DNS_DIR/$2.zone" | awk -F'\t' -v n="$1._domainkey.$2" '$1 == n && $2 == "TXT" { print $1 "\t" $3; exit }'
}
# Опубликован ли ключ в DNS
dkim_in_dns() { # СЕЛЕКТОР ДОМЕН
  local r n v
  r=$(dkim_zone_rec "$1" "$2"); [[ -n "$r" ]] || return 1
  IFS=$'\t' read -r n v <<<"$r"
  dns_present TXT "$n" "$(dns_expect TXT "$v")"
}

# ДОМЕН [КЛЮЧИ из dkim_keys] → JSON {keys: [{sel, st, alg, day, dns}], pend, ready, age, since, till}
dkim_status_json() {
  local d="$1" id dks="${2-}" out='[]' k sel st alg e dns pend=0 ready=1 age=0 since till=0 now
  if [[ -z "$dks" ]]; then
    id=$(st_domain_id "$d"); [[ -n "$id" ]] || { jq -cn '{keys: []}'; return 0; }
    dks=$(dkim_keys "$id")
  fi
  now=$(date +%s)
  while IFS=$'\t' read -r k sel st alg; do
    [[ -n "$k" ]] || continue
    e=$(dkim_sel_epoch "$sel" || true)
    dns=""
    if [[ "$st" == pending ]]; then
      pend=1
      if dkim_in_dns "$sel" "$d"; then dns=1; else dns=0; ready=0; fi
    fi
    [[ "$st" == active && -n "$e" ]] && (( (now - e) / 86400 > age )) && age=$(( (now - e) / 86400 ))
    out=$(jq -c --arg s "$sel" --arg t "$st" --arg a "$alg" --arg e "${e:-0}" --arg n "$dns" \
      '. + [{sel: $s, st: $t, alg: $a, day: ($e | tonumber), dns: (if $n == "" then null else $n == "1" end)}]' <<<"$out")
  done <<<"$dks"
  (( pend )) || ready=0
  since=$(dkim_state_get "$d" 2)
  if [[ -n "$since" ]] && grep -q $'\tretiring\t' <<<"$dks"; then till=$(( since + DKIM_KEEP_DAYS * 86400 )); fi
  jq -cn --argjson k "$out" --argjson p "$pend" --argjson r "$ready" --argjson a "$age" --arg s "${since:-0}" --argjson t "$till" \
    '{keys: $k, pend: ($p == 1), ready: ($r == 1), age: $a, since: ($s | tonumber), till: $t}'
}

# Шаг 1: новые ключи RSA и Ed25519 «ожидают» публикации в DNS. Ошибка — текстом в stdout
dkim_new() {
  local d="$1" id day t typ k sel
  id=$(st_domain_id "$d"); [[ -n "$id" ]] || { echo "Домена $d нет в Stalwart"; return 1; }
  local ks; ks=$(dkim_keys "$id")
  if grep -q $'\tpending\t' <<<"$ks"; then return 0; fi
  if grep -q $'\tretiring\t' <<<"$ks"; then
    echo "Прошлая смена ещё не закончилась: старый ключ удалится через неделю после переключения"; return 1
  fi
  day=$(date +%Y%m%d)
  for t in rsa ed25519; do
    sel="jsm-$t-$day"
    if [[ "$t" == rsa ]]; then typ=Dkim1RsaSha256; k=$(openssl genrsa 2048 2>/dev/null)
    else typ=Dkim1Ed25519Sha256; k=$(openssl genpkey -algorithm ed25519 2>/dev/null); fi
    [[ "$k" == *"PRIVATE KEY"* ]] || { echo "openssl не создал ключ $t"; dkim_cancel "$d" >/dev/null; return 1; }
    if ! printf '%s' "$k" | jq -Rs --arg i "$id" --arg s "$sel" '{domainId: $i, selector: $s, stage: "pending", privateKey: {"@type": "Text", secret: .}}' \
        | st_cli_in create "dkimsignature/$typ" --stdin >/dev/null 2>&1; then
      k=""; echo "Stalwart не принял новый ключ $t"; dkim_cancel "$d" >/dev/null; return 1
    fi
    k=""
  done
  st_export_dns >/dev/null 2>&1 || true
}

# Отменить смену: удалить ожидающие ключи
dkim_cancel() {
  local d="$1" id ids
  id=$(st_domain_id "$d"); [[ -n "$id" ]] || return 0
  ids=$(dkim_keys "$id" | awk -F'\t' '$3 == "pending" { print $1 }' | paste -sd, -)
  [[ -z "$ids" ]] || st_cli delete dkimsignature --ids "$ids" >/dev/null 2>&1 || { echo "Stalwart не удалил новые ключи"; return 1; }
  st_export_dns >/dev/null 2>&1 || true
}

# Шаг 2: записи новых ключей в DNS — переключить подпись. FORCE=1 — не проверять DNS
dkim_activate() {
  local d="$1" force="${2:-0}" id dks k sel st alg miss="" new_alg=""
  id=$(st_domain_id "$d"); [[ -n "$id" ]] || { echo "Домена $d нет в Stalwart"; return 1; }
  dks=$(dkim_keys "$id")
  grep -q $'\tpending\t' <<<"$dks" || { echo "Нет новых ключей — сначала подготовьте их"; return 1; }
  [[ -s "$DNS_DIR/$d.zone" ]] || st_export_dns >/dev/null 2>&1 || true
  while IFS=$'\t' read -r k sel st alg; do
    [[ "$st" == pending ]] || continue
    new_alg+=" $alg "
    [[ "$force" == 1 ]] || dkim_in_dns "$sel" "$d" || miss+="${miss:+, }$sel._domainkey"
  done <<<"$dks"
  [[ -z "$miss" ]] || { echo "В DNS ещё нет записей: $miss. Добавьте их у регистратора и подождите 5–60 минут"; return 1; }
  # Сначала включаем новые (подпись не прерывается), потом убираем старые того же алгоритма
  while IFS=$'\t' read -r k sel st alg; do
    [[ "$st" == pending ]] || continue
    st_cli update dkimsignature "$k" --field stage=active >/dev/null 2>&1 || { echo "Stalwart не включил ключ $sel"; return 1; }
  done <<<"$dks"
  while IFS=$'\t' read -r k sel st alg; do
    [[ "$st" == active && "$new_alg" == *" $alg "* ]] || continue
    st_cli update dkimsignature "$k" --field stage=retiring >/dev/null 2>&1 || echo "Stalwart не перевёл старый ключ $sel в «уходящие»" >&2
  done <<<"$dks"
  dkim_state_set "$d" 2 "$(date +%s)"
  st_reload >/dev/null 2>&1 || true
  st_export_dns >/dev/null 2>&1 || true
}

# Раз в сутки: удалить старые ключи через неделю после смены, напомнить о смене раз в год
dkim_cron() {
  local d id dks k sel st alg since now ids names e age last
  st_has_auth && container_running stalwart-mail || return 0
  now=$(date +%s)
  while read -r d; do
    id=$(st_domain_id "$d"); [[ -n "$id" ]] || continue
    dks=$(dkim_keys "$id"); [[ -n "$dks" ]] || continue
    since=$(dkim_state_get "$d" 2)
    if grep -q $'\tretiring\t' <<<"$dks" && [[ -n "$since" ]] && (( now - since >= DKIM_KEEP_DAYS * 86400 )); then
      ids=$(awk -F'\t' '$3 == "retiring" { print $1 }' <<<"$dks" | paste -sd, -)
      names=$(awk -F'\t' '$3 == "retiring" { print $2 "._domainkey" }' <<<"$dks" | paste -sd' ' -)
      if st_cli delete dkimsignature --ids "$ids" >/dev/null 2>&1; then
        st_export_dns >/dev/null 2>&1 || true
        printf '%s DKIM %s: старые ключи удалены (%s)\n' "$(date -Is)" "$d" "$names"
        notify_info "$(mx_msg "🔑" "DKIM $(nolink "$d"): смена ключей закончена" \
          "Старые ключи больше не используются." "Удалите у регистратора TXT-записи: $names")"
      fi
    fi
    # Напоминание: активному ключу больше года, не чаще раза в 30 дней
    age=0
    while IFS=$'\t' read -r k sel st alg; do
      [[ "$st" == active ]] || continue
      e=$(dkim_sel_epoch "$sel" || true); [[ -n "$e" ]] || continue
      (( (now - e) / 86400 > age )) && age=$(( (now - e) / 86400 ))
    done <<<"$dks"
    last=$(dkim_state_get "$d" 3)
    if (( age >= 365 )) && ! grep -q $'\tpending\t' <<<"$dks" && { [[ -z "$last" ]] || (( now - last >= 30 * 86400 )); }; then
      dkim_state_set "$d" 3 "$now"
      notify_info "$(mx_msg "🔑" "DKIM $(nolink "$d"): ключу подписи $age дн." \
        "Ключи подписи писем принято менять раз в год." "Мини-приложение → Домены → DNS → «Сменить ключ» или: sudo js-mail dkim new $d")"
    fi
  done < <(mail_domains)
}

do_dkim() {
  local sub="${1:-status}" d="${2:-}" r
  if [[ "$sub" != cron && "$sub" != status ]]; then
    [[ -n "$d" ]] || die "Использование: js-mail dkim new|activate|cancel <домен>"
    is_mail_domain "$d" || die "Домен $d не подключён к почте"
  fi
  case "$sub" in
    status)
      local dd j
      for dd in ${d:-$(mail_domains)}; do
        j=$(dkim_status_json "$dd")
        printf '\n   %s🔑 %s%s — активному ключу %s дн.\n' "$C_B" "$dd" "$C_0" "$(jq -r .age <<<"$j")"
        jq -r '.keys[] | "      " + (if .st == "active" then "✅ подписывает " elif .st == "pending" then (if .dns then "🟡 новый, в DNS есть " else "⏳ новый, ждёт DNS " end) elif .st == "retiring" then "🗑  уходит       " else "   " + .st + " " end) + .sel + "._domainkey"' <<<"$j"
      done
      printf '\n'; note "Сменить ключи: js-mail dkim new <домен> → добавить записи в DNS → js-mail dkim activate <домен>" ;;
    new)
      acquire_lock
      r=$(dkim_new "$d") || die "$r"
      ok "Новые ключи созданы. Добавьте у регистратора TXT-записи:"
      local id sel rec n v
      id=$(st_domain_id "$d")
      while IFS=$'\t' read -r _ sel st _; do
        [[ "$st" == pending ]] || continue
        rec=$(dkim_zone_rec "$sel" "$d"); IFS=$'\t' read -r n v <<<"$rec"
        printf '   TXT  %s\n        %s%s%s\n' "$(dns_rel "$n")" "$C_V" "$v" "$C_0"
      done < <(dkim_keys "$id")
      note "Когда записи появятся в DNS (5–60 минут): js-mail dkim activate $d" ;;
    activate)
      acquire_lock
      r=$(dkim_activate "$d" "$([[ "${3:-}" == --force ]] && echo 1 || echo 0)") || die "$r"
      ok "Письма $d подписываются новыми ключами. Старые записи удалятся из Stalwart через $DKIM_KEEP_DAYS дней — тогда удалите их и у регистратора." ;;
    cancel)
      acquire_lock
      r=$(dkim_cancel "$d") || die "$r"
      ok "Смена ключей $d отменена, новые ключи удалены." ;;
    cron) dkim_cron ;;
    *) die "Использование: js-mail dkim [status [домен] | new <домен> | activate <домен> [--force] | cancel <домен>]" ;;
  esac
}

# Мини-приложение: ARGS{dom, op: new|activate|cancel}
web_dkim() {
  local d op r
  d=$(jq -r '.dom // "" | tostring | ascii_downcase' <<<"$1"); op=$(jq -r '.op // ""' <<<"$1")
  valid_domain "$d" && is_mail_domain "$d" || { werr "Домен $d не подключён к почте"; return; }
  case "$op" in
    new)      r=$(dkim_new "$d") || { werr "$r"; return; } ;;
    activate) r=$(dkim_activate "$d") || { werr "$r"; return; } ;;
    cancel)   r=$(dkim_cancel "$d") || { werr "$r"; return; } ;;
    *) werr "Неизвестное действие"; return ;;
  esac
  jq -cn --argjson k "$(dkim_status_json "$d")" '{ok: true, dk: $k}'
}
