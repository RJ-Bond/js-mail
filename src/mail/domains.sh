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


# DNSSEC и BIMI — по желанию, на доставку не влияют. ДОМЕН → {dnssec: on|nods|off, bimi, dmarc}
#   on — зона подписана и регистратор передал DS; nods — подписи есть, а DS у регистратора нет (защита не действует)
dns_extra() {
  local d="$1" z sec=off bimi dmarc
  z=$(dns_zone_of "$d")
  if [[ -n "$(dnsq +short DS "$z" 2>/dev/null | grep -E '^[0-9]+ ' | head -n 1)" ]]; then sec=on
  elif [[ -n "$(dnsq +short DNSKEY "$z" 2>/dev/null | grep -E '^[0-9]+ ' | head -n 1)" ]]; then sec=nods; fi
  bimi=$(dnsq +short TXT "default._bimi.$d" 2>/dev/null | sed 's/" "//g; s/"//g' | grep -i 'v=BIMI1' | head -n 1 | cut -c1-400 || true)
  dmarc=$(dnsq +short TXT "_dmarc.$d" 2>/dev/null | sed 's/" "//g; s/"//g' | grep -i 'v=DMARC1' | head -n 1 \
    | sed -n 's/.*[; ]p=\([a-z]*\).*/\1/Ip' | tr 'A-Z' 'a-z' || true)
  jq -cn --arg s "$sec" --arg b "$bimi" --arg m "$dmarc" --arg l "$(bimi_url "$d")" '{dnssec: $s, bimi: $b, dmarc: $m, logo: $l}'
}
# Логотип домена для BIMI: SVG лежит рядом с мини-приложением и открывается без входа
BIMI_DIR="$BASE_DIR/hook/app/bimi"
bimi_url() { [[ ! -s "$BIMI_DIR/$1.svg" ]] || printf 'https://%s/js-mail-app/bimi/%s.svg' "$MAIL_HOSTNAME" "$1"; }
# Картинка, которую примут почтовые службы (SVG Tiny PS): до 32 КБ, без скриптов, растра, анимации и внешних ссылок.
# Печатает, что не так; пусто — годится
bimi_problem() { # ФАЙЛ
  local sz root
  sz=$(stat -c %s "$1" 2>/dev/null || echo 0)
  (( sz >= 60 )) || { echo "Файл пустой"; return; }
  (( sz <= 32768 )) || { echo "Логотип больше 32 КБ — упростите его"; return; }
  root=$(tr '\n\r\t' '   ' <"$1" | grep -oiE '<svg[^>]*>' | head -n 1)
  [[ "$root" == *'version="1.2"'* && "$root" == *'baseProfile="tiny-ps"'* ]] || { echo "Это не SVG Tiny PS"; return; }
  grep -qi '<title>' "$1" || { echo "В логотипе нет названия (title)"; return; }
  if grep -qiE '<!(doctype|entity)|<[[:space:]]*(script|image|foreignobject|animate|set|iframe|a|audio|video)[^a-z]|[[:space:]]on[a-z]+[[:space:]]*=|javascript:|data:|@import|href[[:space:]]*=[[:space:]]*.[^#]|url\([[:space:]]*[^#[:space:]]' < <(tr '\n\r\t' '   ' <"$1"); then
    echo "В логотипе есть то, что почтовые службы не принимают: картинки, скрипты, анимация или внешние ссылки"; fi
}
# Панель: {dom, op: set|del, svg}
web_bimi() {
  local d op t p
  d=$(jq -r '.dom // "" | tostring | ascii_downcase' <<<"$1"); op=$(jq -r '.op // ""' <<<"$1")
  valid_domain "$d" && is_mail_domain "$d" || { werr "Домен $d ещё не подключён к почте"; return; }
  case "$op" in
    del) rm -f "$BIMI_DIR/$d.svg"; jq -cn '{ok: true, message: "Логотип убран. Удалите и запись default._bimi у регистратора"}' ;;
    set)
      t=$(mktemp) || { werr "Нет места на сервере"; return; }
      jq -r '.svg // "" | tostring' <<<"$1" >"$t"
      p=$(bimi_problem "$t"); [[ -z "$p" ]] || { rm -f "$t"; werr "$p"; return; }
      mkdir -p "$BIMI_DIR"; chmod 755 "$BIMI_DIR"; mv -f "$t" "$BIMI_DIR/$d.svg"; chmod 644 "$BIMI_DIR/$d.svg"
      jq -cn --arg u "$(bimi_url "$d")" '{ok: true, url: $u, message: "Логотип загружен — добавьте запись в DNS"}' ;;
    *) werr "Неизвестное действие" ;;
  esac
}

# Мини-приложение: записи домена. {dom, op}: "" — прошлый результат сразу, старше 10 минут обновляется в фоне;
# peek — прошлый без обновления (страница домена следом сама спросит now); now — проверить заново
web_domdns() {
  local d op f key age
  d=$(jq -r '.dom // "" | tostring | ascii_downcase' <<<"$1"); op=$(jq -r '.op // "" | tostring' <<<"$1")
  valid_domain "$d" && is_mail_domain "$d" || { werr "Домен $d ещё не подключён к почте"; return; }
  f="$BASE_DIR/cache/dns/$d.json"
  # Сменились настройки, от которых зависят сами записи, — прошлый результат не годится
  key="$JS_VERSION|$MAIL_DOMAIN|$MAIL_HOSTNAME|$NC_DOMAIN|$NPM_DOMAIN|${BACKUP_MX:-}|$(spf_value)"
  if [[ "$op" != now && -s "$f" && "$(cat "$f.key" 2>/dev/null)" == "$key" ]]; then
    age=$(( $(date +%s) - $(stat -c %Y "$f" 2>/dev/null || echo 0) ))
    if (( age >= 0 && age < 86400 )); then
      jq -c --argjson a "$age" '. + {age: $a}' "$f" 2>/dev/null && {
        if (( age >= 600 )) && [[ "$op" != peek ]]; then
          ( exec 7>&-; flock -n 8 && domdns_calc "$d" "$f" "$key" ) 8>"$f.lock" </dev/null >/dev/null 2>&1 &
        fi
        return 0
      }
    fi
  fi
  domdns_calc "$d" "$f" "$key"
}
# Мини-приложение: DNS-записи домена с проверкой — что вписать у регистратора и что уже работает.
# ДОМЕН → {dom, zone, rows:[{req, t, n, full, v, pr, w, port, st: ok|miss|diff, cur}], ok, need, ns, dns}
domdns_calc() { # ДОМЕН ФАЙЛ_КЭША КЛЮЧ
  local d="$1" cf="$2" key="$3" nores=0 res DNS_MEMO="" x ip row req z n t v rel st cur exp p w port val zone out='[]' ns ok=0 need=0 own=0 cut c1 v1
  local -a pq=()
  DNS_MEMO=$(mktemp -d) || DNS_MEMO=""
  dns_init
  [[ -s "$DNS_DIR/$d.zone" ]] || st_export_dns >/dev/null 2>&1 || true
  DNS_ROWS=(); DNS_ZONES=(); declare -gA DNS_SEEN=()
  zone=$(dns_zone_of "$d"); DNS_ZONES+=("$zone")
  # Основной домен: ещё адреса сервера (почта, веб-почта, панель NPM) и обратная запись IP
  if [[ "$d" == "$MAIL_DOMAIN" ]]; then
    own=1; ip=$(public_ip)
    for n in "$MAIL_HOSTNAME" "$NC_DOMAIN" "$NPM_DOMAIN"; do [[ -z "$n" ]] || dns_add 1 A "$n" "$ip"; done
  fi
  dns_domain_rows "$d"
  # Все запросы к DNS — разом: по одному они складывались в секунды, а с неответившим сервером — в десятки секунд
  declare -A pseen=()
  for row in "${DNS_ROWS[@]}"; do
    IFS=$'\t' read -r _ _ n t _ <<<"$row"
    x="+short $t $n"; [[ -z "${pseen[$x]:-}" ]] || continue
    pseen[$x]=1; pq+=("$x")
  done
  (( ! own )) || pq+=("+short -x $ip")
  nores=${#pq[@]}
  for x in "+short NS $zone" "+short DS $zone" "+short DNSKEY $zone" "+short TXT default._bimi.$d" "+short TXT _dmarc.$d"; do
    [[ -n "${pseen[$x]:-}" ]] || pq+=("$x")
  done
  dns_prefetch "${pq[@]}"
  # Сколько записей проверить не вышло (не ответил ни один DNS-сервер): «не ответил» — не то же, что «записи нет»
  local i un=0
  for (( i = 0; i < nores; i++ )); do x="${pq[i]}"; [[ ! -f "$DNS_MEMO/${x//[^A-Za-z0-9._+-]/_}.x" ]] || un=$(( un + 1 )); done
  # Ключи DKIM: новые («ожидают») и уходящие помечаем; уходящие — не обязательны
  local dkk="" dk did; did=$(st_domain_id "$d" 2>/dev/null || true)
  [[ -z "$did" ]] || dkk=$(dkim_keys "$did" 2>/dev/null || true)
  for row in "${DNS_ROWS[@]}"; do
    IFS=$'\t' read -r req z n t v <<<"$row"
    dk=""
    if [[ "$n" == *._domainkey.* ]]; then
      dk=$(awk -F'\t' -v s="${n%%._domainkey.*}" '$2 == s { print $3; exit }' <<<"$dkk")
      [[ "$dk" != retiring && "$dk" != retired ]] || req=0
    fi
    exp=$(dns_expect "$t" "$v"); cur=""; cut=0
    if dns_present "$t" "$n" "$exp"; then st=ok
    else
      cur=$(dnsq +short "$t" "$n" 2>/dev/null | sed 's/" "//g; s/"//g; s/\.$//' || true)
      case "$t:$v" in
        TXT:v=spf1*)   cur=$(grep -i 'v=spf1' <<<"$cur" || true) ;;
        TXT:v=DMARC1*) cur=$(grep -i 'v=DMARC1' <<<"$cur" || true) ;;
        TXT:*)         cur=$(grep -iE 'v=|p=' <<<"$cur" || true) ;;
      esac
      # Регистратор обрезал длинную запись (часто DKIM на 255 символах): в DNS — начало нужного значения
      if [[ "$t" == TXT ]] && c1=$(head -n 1 <<<"$cur" | tr -d ' ') && [[ -n "$c1" ]] && v1=$(tr -d ' ' <<<"$v") \
        && (( ${#c1} < ${#v1} )) && [[ "${v1:0:${#c1}}" == "$c1" ]]; then cut=${#c1}; fi
      cur=$(head -n 4 <<<"$cur" | cut -c1-300)
      if [[ -n "$cur" ]]; then st="diff"; else st="miss"; fi
    fi
    if [[ "$st" == ok ]]; then ok=$(( ok + 1 )); elif [[ "$req" == 1 ]]; then need=$(( need + 1 )); fi
    if [[ "$n" == "$z" ]]; then rel="@"; else rel="${n%".$z"}"; fi
    p=""; w=""; port=""; val="$v"
    case "$t" in
      MX)  read -r p val <<<"$v" ;;
      SRV) read -r p w port val <<<"$v" ;;
    esac
    val="${val%.}"
    out=$(jq -c --arg r "$req" --arg z "$z" --arg n "$rel" --arg f "$n" --arg t "$t" --arg v "$val" --arg p "$p" --arg w "$w" --arg o "$port" --arg s "$st" --arg c "$cur" --argjson cu "$cut" --arg dk "$dk" \
      '. + [{req: ($r == "1"), zone: $z, n: $n, full: $f, t: $t, v: $v, pr: $p, w: $w, port: $o, st: $s, cur: $c, cut: $cu} + (if $dk == "" then {} else {dk: $dk} end)]' <<<"$out")
  done
  # PTR — у провайдера сервера, не у регистратора
  if (( own )); then
    if dns_present PTR "$ip" "$MAIL_HOSTNAME."; then st=ok; ok=$(( ok + 1 )); else st=miss; need=$(( need + 1 )); fi
    cur=$( [[ "$st" == ok ]] || dnsq +short -x "$ip" 2>/dev/null | sed 's/\.$//' | head -n 2 || true)
    [[ -z "$cur" || "$st" == ok ]] || st="diff"
    out=$(jq -c --arg ip "$ip" --arg h "$MAIL_HOSTNAME" --arg s "$st" --arg c "$cur" --arg nat "$(behind_nat && echo 1)" \
      '. + [{req: true, zone: "", n: $ip, full: $ip, t: "PTR", v: $h, pr: "", w: "", port: "", st: $s, cur: $c, ptr: true, nat: ($nat == "1")}]' <<<"$out")
  fi
  ns=$(dnsq +short NS "$zone" 2>/dev/null | sed 's/\.$//' | sort | head -n 4 || true)
  local ex; ex=$(dns_extra "$d" 2>/dev/null) && [[ -n "$ex" ]] || ex='{}'
  [[ -z "$dkk" ]] || ex=$(jq -c --argjson k "$(dkim_status_json "$d" "$dkk" 2>/dev/null || echo null)" '. + {dkim: $k}' <<<"$ex")
  [[ -z "$DNS_MEMO" ]] || rm -rf "$DNS_MEMO"
  res=$(jq -cn --argjson un "$un" --arg d "$d" --arg z "$zone" --argjson r "$out" --argjson ok "$ok" --argjson need "$need" --arg ns "$ns" --arg dl "${DNS_LIVE:-system}" --arg h "$MAIL_HOSTNAME" --argjson ex "$ex" \
    '{dom: $d, zone: $z, host: $h, rows: $r, ok: $ok, need: $need, ns: ($ns | split("\n") | map(select(. != ""))), dns: $dl, ex: $ex, un: $un, age: 0}')
  [[ "$res" == \{* ]] || { werr "Не удалось проверить записи — попробуйте ещё раз"; return; }
  # Неполную проверку не запоминаем: иначе сбой связи висел бы как «записей нет»
  if (( un == 0 )) && mkdir -p "${cf%/*}" 2>/dev/null; then
    printf '%s\n' "$res" >"$cf.$BASHPID" 2>/dev/null && printf '%s\n' "$key" >"$cf.key" && mv -f "$cf.$BASHPID" "$cf"
  fi
  printf '%s\n' "$res"
}
