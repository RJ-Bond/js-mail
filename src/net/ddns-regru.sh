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

