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
      # Приглашение по ссылке сайта ?inv=КОД: домен, сколько мест и до когда
      k=$(jq -r '.inv // ""' <<<"$args"); l=""
      [[ -z "$k" ]] || l=$(inv_valid "$k") || l=""
      jq -cn --arg h "$MAIL_HOSTNAME" --arg m "$(reg_mode)" --arg w "$REG_WEB" --arg d "$REG_DOMAINS" --arg bu "$(bot_username 2>/dev/null)" --arg q "$REG_QUOTA" --arg iv "$l" --arg md "$(mail_domains | tr '\n' ' ')" --arg wn "$(winter_get)" \
        '{host: $h, wint: $wn, mdoms: ($md | split(" ") | map(select(length > 0))), mode: $m, web: ($w == "1"), domains: ($d | split(" ") | map(select(. != ""))), max: ($bu != ""), bot: (if $bu != "" then "https://max.ru/" + $bu else "" end), quota: ($q | tonumber? // 0),
          inv: (if $iv == "" then null else ($iv | split("\t") | (.[1] | split(" ") | map(select(. as $x | ($md | split(" ") | index($x)) != null))) as $ds | if ($ds | length) == 0 then null else {dom: $ds[0], doms: $ds, left: (.[2] | tonumber? // 0), exp: (.[3] | tonumber? // 0)} end) end)}' ;;
    wlogin)
      a=$(jq -r '.addr // "" | ascii_downcase | gsub("^\\s+|\\s+$"; "")' <<<"$args"); p=$(jq -r '.pass // ""' <<<"$args")
      # После 5 неудач за час с одного IP — пауза; ответ говорит, сколько секунд ждать
      if (( $(link_fails "ip:$ip") >= 5 || $(link_fails) >= 30 )); then
        l=$(awk -v t=$(( $(date +%s) - 3600 )) -v u="ip:$ip" '$1 >= t && $2 == u { if (!m || $1 < m) m = $1 } END { print m + 0 }' "$LINK_FAILS" 2>/dev/null)
        (( l > 0 )) && l=$(( l + 3600 - $(date +%s) )) || l=3600
        jq -cn --argjson w "$(( l < 60 ? 60 : l ))" '{error: "Слишком много неудачных попыток — вход на время закрыт", wait: $w}'; return
      fi
      if ! valid_email "$a" || [[ -z "$(mb_resolve "$a")" ]] || ! mb_pass_ok "$a" "$p"; then
        link_fail_add "ip:$ip" "$a"
        # Это чей-то второй (привязанный) ящик — подскажем войти основным адресом; чей он, не говорим
        l=false; [[ -r "$BOX_LINKS" ]] && awk -F'\t' -v b="$a" '$2 == b {f = 1} END {exit !f}' "$BOX_LINKS" 2>/dev/null && l=true
        jq -cn --argjson l "$(( 5 - $(link_fails "ip:$ip") ))" --argjson k "$l" '{error: "Неверный адрес или пароль", left: (if $l < 0 then 0 else $l end)} + (if $k then {lnk: true} else {} end)'; return
      fi
      # Второй фактор: пароль верный — просим код из приложения; неверный код считается неудачей
      if totp_on "$a"; then
        c=$(jq -r '.code // ""' <<<"$args")
        [[ -n "$c" ]] || { jq -cn '{need2fa: true}'; return; }
        totp_verify "$a" "$c" || { link_fail_add "ip:$ip" "$a"; jq -cn --argjson l "$(( 5 - $(link_fails "ip:$ip") ))" '{error: "Код не подошёл", need2fa: true, left: (if $l < 0 then 0 else $l end)}'; return; }
      fi
      n=$(mu_line_addr "$a" 2>/dev/null | cut -f4 | sed 's/^-$//')
      printf '%s %s %s\n' "$(date -Is)" "$ip" "$a" >>"$BASE_DIR/web-logins.log"
      # Администратору — вход на сутки, остальным — 30 дней (или до закрытия браузера)
      jq -cn --arg b "$a" --arg n "$n" --arg r "$(jq -r '.rem // true' <<<"$args")" --argjson t "$(if box_is_admin "$a"; then echo "$ADM_WEB_TTL"; else echo 0; fi)" \
        '{wl: ({b: $b, n: $n, rem: ($r != "false")} + (if $t > 0 then {ttl: $t} else {} end))}' ;;
    wregcheck)
      a=$(jq -r '.login // "" | ascii_downcase | gsub("^\\s+|\\s+$"; "")' <<<"$args"); a="${a%%@*}"
      c=$(jq -r '.dom // "" | ascii_downcase' <<<"$args")
      [[ -n "$a" ]] || { jq -cn '{ok: false, msg: ""}'; return; }
      k=$(jq -r '.inv // ""' <<<"$args"); f=""; [[ -z "$k" ]] || f=$(inv_doms "$k") || f=""
      [[ " $REG_DOMAINS " == *" $c "* || ( -n "$f" && " $f " == *" $c "* ) ]] || { jq -cn '{ok: false, msg: "В этом домене ящики не выдаются"}'; return; }
      l=$(reg_problem "$a" "$c")
      # Занято — подскажем свободные похожие
      jq -cn --arg m "${l^}" --arg a "$a@$c" --arg s "$( [[ -z "$l" ]] || reg_alt "$a" "$c" | paste -sd' ' -)" '{ok: ($m == ""), msg: $m, addr: $a, sug: ($s | split(" ") | map(select(. != "")))}' ;;
    wreg)
      # По приглашению (?inv=КОД) — даже если открытая регистрация выключена, но только в его доменах
      k=$(jq -r '.inv // ""' <<<"$args"); f=""
      if [[ -n "$k" ]]; then f=$(inv_doms "$k") || f=""; [[ -n "$f" ]] || { werr "Приглашение больше не действует — попросите новое"; return; }
      else [[ "$(reg_mode)" == open && "$REG_WEB" == "1" ]] || { werr "Регистрация на сайте сейчас закрыта"; return; }; fi
      [[ -z "$(jq -r '.hp // ""' <<<"$args")" ]] || { werr "Не получилось — попробуйте ещё раз"; return; }
      (( $(jq -r '.t // 0 | tonumber? // 0' <<<"$args") >= 4000 )) || { werr "Слишком быстро — проверьте данные и нажмите ещё раз"; return; }
      a=$(jq -r '.login // "" | ascii_downcase | gsub("^\\s+|\\s+$"; "")' <<<"$args"); a="${a%%@*}"
      c=$(jq -r '.dom // "" | ascii_downcase' <<<"$args")
      n=$(jq -r '.name // "" | gsub("[\\t\\r\\n|]"; " ") | gsub("^\\s+|\\s+$"; "") | .[0:60]' <<<"$args")
      p=$(jq -r '.pass // ""' <<<"$args")
      if [[ -n "$f" ]]; then [[ " $f " == *" $c "* ]] || { werr "По этому приглашению ящик создаётся только в $(inv_doms_txt "$f")"; return; }
      else [[ " $REG_DOMAINS " == *" $c "* ]] || { werr "В домене $c ящики не выдаются"; return; }; fi
      l=$(reg_problem "$a" "$c"); [[ -z "$l" ]] || { werr "${l^}"; return; }
      (( ${#p} >= 10 && ${#p} <= 100 )) || { werr "Пароль — от 10 до 100 символов"; return; }
      [[ "${p,,}" != *"${a,,}"* ]] || { werr "Пароль не должен содержать имя ящика"; return; }
      ! pass_pwned "$p" >/dev/null || { werr "Этот пароль есть в базах утечек — его подбирают первым. Придумайте другой"; return; }
      [[ -n "${n// /}" ]] || { werr "Укажите имя — оно будет в ваших письмах"; return; }
      l=$(grep -c "^$(date +%F) web $ip " "$BASE_DIR/reg-open.log" 2>/dev/null) || true
      (( ${l:-0} < 3 )) || { werr "С вашего адреса сегодня уже создано 3 ящика — попробуйте завтра"; return; }
      [[ -n "$f" ]] || (( $(reg_open_today) < REG_OPEN_DAY_MAX )) || { werr "Сегодня ящиков больше не выдаём — попробуйте завтра"; return; }
      l=$(domq_check "$c" "$(domq_def "$c" 2>/dev/null)" 2>/dev/null) || { werr "В домене $c сейчас нет места для новых ящиков — напишите администратору"; return; }
      l=$(MB_PASSWORD="$p" MB_QUOTA_GB="$(domq_def "$c" 2>/dev/null)" ASSUME_YES=1 mb_add "$a@$c" "$n" </dev/null 2>&1) \
        || { werr "Ящик не создан: $(bot_out 2 <<<"$l" | sed 's/^[[:space:]]*[✖✔›]*[[:space:]]*//' | tr '\n' ' ')"; return; }
      printf '%s web %s %s\n' "$(date +%F)" "$ip" "$a@$c" >>"$BASE_DIR/reg-open.log"
      [[ -z "$f" ]] || inv_use "$k"
      reg_prof "$a@$c" "$args"
      notify_info "$(mx_msg "🆕" "Ящик через сайт" "📮 $(h "$(nolink "$a@$c")") · 👤 $(h "$n")" "🌐 IP: <code>$(h "$ip")</code>" "${f:+🎟 по приглашению <code>$(h "$k")</code>}")"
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
            jq -cn --arg u "$l" --arg n "$n" --argjson t "$(if [[ " $MAX_ADMINS " == *" $l "* ]]; then echo "$ADM_WEB_TTL"; else echo 0; fi)" \
              '{wl: ({u: $u, n: $n} + (if $t > 0 then {ttl: $t} else {} end))}' ;;
        no) rm -f "$f"; werr "Вход отклонён в MAX" ;;
        *)  jq -cn '{wait: true}' ;;
      esac ;;
    wforgot|wreset) web_forgot "$act" "$ip" "$args" ;;
    # «Это я / Это не я» из письма о входе с нового места — по одноразовой ссылке, без входа
    wlc)
      (( $(link_fails "ip:$ip") < 10 )) || { werr "Слишком много попыток — подождите час"; return; }
      c=$(jq -r '.c // "" | tostring' <<<"$args")
      if ! lc_line "$c" >/dev/null; then link_fail_add "ip:$ip" "lc"; werr "Ссылка устарела — она действует 14 дней"; return; fi
      lc_answer "$c" "$(jq -r '.v // "get" | tostring' <<<"$args")" "" "$ip" ;;
    *) werr "Неизвестное действие" ;;
  esac
}
# Дата рождения и пол из формы регистрации (необязательные), дата регистрации
reg_prof() { # АДРЕС ARGS
  local b s
  b=$(jq -r '.bday // ""' <<<"$2"); bday_ok "$b" || b=""
  s=$(jq -r '.sex // ""' <<<"$2"); [[ "$s" =~ ^(m|f)$ ]] || s=""
  prof_set "$1" 2 "$b" 3 "$s" 10 "$([[ -n "$b$s" ]] && echo 1)" 11 "$(date +%s)"
}

# Бот: человек открыл ссылку «Войти через MAX» с сайта
bot_wl_ask() { # ЧАТ КОД
  local f="$WL_DIR/$2" st ts ip
  if [[ ! -r "$f" ]] || ! read -r st ts ip <"$f" || [[ "$st" != wait ]] || (( $(date +%s) - ts > 600 )); then
    bot_send "$1" "$(mx_msg "⌛" "Ссылка для входа устарела" "Откройте сайт и нажмите «Войти через MAX» ещё раз.")"; return 0
  fi
  bot_send "$1" "$(mx_msg "🔐" "Вход на сайт почты" "Кто-то — возможно, вы — входит на сайт почты через MAX." "${ip:+🌐 IP: <code>$(h "$ip")</code>}" "" \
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
  local act="$1" uid="$2" nm="$3" args="$4" l d login dom name pend="" pk="" code="" iv=""
  reg_load
  d="${REG_DOMAINS:-$MAIL_DOMAIN}"
  # Пришёл по приглашению — его домены, и ящик сразу, как в боте и на сайте (администратор на просмотре — без него)
  if ! jq -e '.pv == true' >/dev/null 2>&1 <<<"$args" && code=$(bot_inv_code "u$uid") && l=$(inv_doms "$code"); then
    d="$l"; iv=$(inv_valid "$code" | cut -f3,4)
  else code=""; fi
  login=$(jq -r '.login // "" | ascii_downcase | gsub("^\\s+|\\s+$"; "")' <<<"$args"); login="${login%%@*}"
  dom=$(jq -r '.dom // "" | ascii_downcase' <<<"$args")
  case "$act" in
    regmeta)
      if ! jq -e '.pv == true' >/dev/null 2>&1 <<<"$args" && l=$(req_of_uid "$uid"); then pk=$(cut -f2 <<<"$l"); pend=$(cut -f5 <<<"$l"); fi
      jq -cn --arg m "$( [[ -n "$code" ]] && echo open || reg_mode)" --arg iv "$iv" --arg d "$d" --arg q "$REG_QUOTA" --arg p "$pend" --arg pk "$pk" --arg n "$nm" \
        --arg s "$(reg_suggest "$nm" "${d%% *}" | paste -sd' ' -)" --arg nc "$(wm_ready && echo 1)" \
        '{mode: $m, domains: ($d | split(" ") | map(select(. != ""))), quota: ($q | tonumber? // 0), pend: $p, pkind: $pk, name: $n,
          inv: (if $iv == "" then null else ($iv | split("\t") | {left: (.[0] | tonumber? // 0), exp: (.[1] | tonumber? // 0)}) end),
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
      reg_apply "$uid" "u$uid" "$login" "$dom" "$name" "$code" || { werr "$RA_MSG"; return; }
      reg_prof "$RA_ADDR" "$args"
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
# Что вписать для подтверждения необратимого действия
web_typed_word() { # ДЕЙСТВИЕ АРГУМЕНТ
  case "$1" in
    mbdel|userdel) printf '%s' "${2,,}" ;; mbren) printf '%s' "${2%%/*}" ;;
    rollback) echo "ОТКАТ" ;; reboot) echo "ПЕРЕЗАГРУЗКА" ;; wmrc) echo "ROUNDCUBE" ;; wmnc) echo "NEXTCLOUD" ;;
  esac
}
web_typed_ok() { # ДЕЙСТВИЕ АРГУМЕНТ ВПИСАНО
  local w t
  w=$(web_typed_word "$1" "$2"); t=$(sed 's/^[[:space:]]*//; s/[[:space:]]*$//' <<<"$3")
  [[ -n "$w" && "${t^^}" == "${w^^}" ]]
}
web_bot() { # {p: кнопка, typed: подтверждение}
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
  # Необратимое — только если администратор вписал адрес или слово (защита от случайного нажатия)
  if [[ "$k" =~ ^do:[0-9]+:(mbdel|mbren|rollback|reboot|wmrc|wmnc)(:(.*))?$ ]]; then
    web_typed_ok "${BASH_REMATCH[1]}" "${BASH_REMATCH[3]}" "$(jq -r '.typed // ""' <<<"$1")" || { werr "Для подтверждения впишите: $(web_typed_word "${BASH_REMATCH[1]}" "${BASH_REMATCH[3]}")"; return; }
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
    flag) kw=$(jq -c '. + {"$flagged": true}' <<<"$kw"); msg="Отмечено как важное" ;;
    unflag) kw=$(jq -c 'del(."$flagged")' <<<"$kw"); msg="Отметка снята" ;;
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
  [[ "$3" != spam && "$3" != notspam ]] || spam_train "$id" "$( [[ "$3" == spam ]] && echo true || echo false)" "[\"$2\"]"
  echo "$msg"
}

# Недоставки: письма от MAILER-DAEMON и им подобных — понятным языком
DSN_SUBJ_RE='undeliver|failed to deliver|delivery status notification|delivery (has )?fail|mail delivery failed|returned mail|returned to sender|delay in message delivery|delayed mail|недостав|не доставлен'
dsn_is() { # АДРЕС_ОТПРАВИТЕЛЯ ТЕМА
  [[ "${1,,}" == mailer-daemon@* ]] && return 0
  [[ "${2,,}" =~ $DSN_SUBJ_RE ]]
}
dsn_info() { # СВОЙ_АДРЕС ТЕМА ТЕКСТ → {why, rcpt:[…], line, temp}
  local own="${1,,}" s="${2,,}" t="${3:0:20000}" why temp=false rc line kind=other osj
  if [[ "$s" =~ delay|задерж|warning ]] || grep -qiE 'still (trying|attempting)|will (retry|continue to (try|attempt))|temporary (problem|failure)|временн' <<<"$t"; then
    temp=true; kind=temp; why="Письмо пока не доставлено — сервер ещё пытается. Если не получится, придёт ещё одно сообщение"
  elif grep -qiE 'no mx record|failed to lookup|nxdomain|host or domain name not found|domain (name )?not found|unrouteable|no such domain' <<<"$t"; then
    kind=domain; why="Нет такого домена — проверьте часть адреса после @"
  elif grep -qiE '5\.1\.[0-9]|user unknown|unknown user|no such (user|mailbox|recipient)|does ?n.t exist|not exist|recipient address rejected|mailbox unavailable|mailbox not found|invalid (recipient|mailbox)|address rejected|not found|нет такого|не существует' <<<"$t"; then
    kind=user; why="У получателя нет такого адреса — проверьте написание"
  elif grep -qiE '5\.2\.2|4\.2\.2|quota|mailbox (is )?full|insufficient storage|переполнен' <<<"$t"; then
    kind=full; why="Ящик получателя переполнен — попробуйте позже или свяжитесь с ним иначе"
  elif grep -qiE '5\.3\.4|too (large|big)|size limit|exceeds.*size|message size' <<<"$t"; then
    kind=big; why="Письмо слишком большое для получателя — уменьшите вложения или отправьте ссылкой"
  elif grep -qiE '5\.7\.[0-9]|spam|block(ed|list)|black ?list|policy|spf|dkim|dmarc|reputation|refused|denied' <<<"$t"; then
    kind=spam; why="Сервер получателя отклонил письмо как подозрительное. Сообщите администратору — он проверит настройки сервера"
  elif grep -qiE 'timed? ?out|connection refused|could not connect|unreachable|network' <<<"$t"; then
    kind=down; why="Сервер получателя не отвечает — попробуйте позже"
  else
    why="Сервер получателя не принял письмо"
  fi
  rc=$(grep -oiE '[a-z0-9._%+=-]+@[a-z0-9.-]+\.[a-z]{2,}' <<<"$t" | tr 'A-Z' 'a-z' | awk -v o="$own" '$0 != o && $0 !~ /^(mailer-daemon|postmaster)@/ && !s[$0]++ && n++ < 3' || true)
  line=$(grep -m1 -iE 'code [45][0-9][0-9]|[45][0-9][0-9][ -][45]\.[0-9]|failed to lookup|rejected|said:' <<<"$t" | tr -s ' \t' ' ' | cut -c1-300 || true)
  # Тема исходного письма — если сервер вложил его заголовки в отчёт
  osj=$(grep -m1 -iE '^Subject: ' <<<"$t" | sed -E 's/^[Ss]ubject: *//' | tr -d '\r' | cut -c1-250 || true)
  [[ "$osj" != *"=?"* ]] || osj=""
  jq -cn --arg w "$why" --arg r "$rc" --arg l "$line" --argjson tp "$temp" --arg k "$kind" --arg sj "$osj" '{why: $w, rcpt: ($r | split("\n") | map(select(. != ""))), line: $l, temp: $tp, kind: $k, subj: $sj}'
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
  local q="" pv=1 fr="" sd="" pp=""
  local l; l=$(tsv_get "$WP_FILE" 1 "$1" 2>/dev/null) || l=""
  IFS=$'\x1f' read -r _ q pv fr sd pp _ <<<"${l//$'\t'/$'\x1f'}" || true
  jq -cn --arg q "$q" --arg p "${pv:-1}" --arg f "$fr" --arg s "$sd" --arg pp "$pp" '{quiet: $q, prev: ($p != "0"), from: $f, sd: ($s != "0"), ppl: ($pp == "1")}'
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
  acc=$(st_acc_list 'emailAddress,usedDiskQuota,quotas,description,permissions,@type' || true)
  users=$( { [[ -r "$MU_FILE" ]] && awk -F'\t' '{ print $3 "\t" $4 }' "$MU_FILE"; } | jq -Rn '[inputs | split("\t") | {(.[0]): .[1]}] | add // {}')
  # Привязанный ящик → чей он (основной ящик владельца)
  local lk; lk=$( { [[ -r "$BOX_LINKS" ]] && awk -F'\t' '{ print $2 "\t" $1 }' "$BOX_LINKS"; } | jq -Rn '[inputs | split("\t") | {(.[0]): .[1]}] | add // {}')
  jq -sc --argjson gh "$(boxes_hist_json)" --argjson u "$users" --argjson lk "${lk:-{\}}" --argjson d "${doms:-[]}" --arg rq "$REG_QUOTA" --argjson s "$(seen_all)" --argjson ph "$(prof_photos)" --argjson dq "$(domq_cfg_json 2>/dev/null || echo '{}')" \
    --argjson du "$(df -k --output=used / | tail -n 1 | tr -dc '0-9')" --argjson dt "$(df -k --output=size / | tail -n 1 | tr -dc '0-9')" \
    "$JQ_SEEN"'{domains: $d, quota: ($rq | tonumber? // 0), dq: $dq, disk: {used: ($du * 1024), total: ($dt * 1024)}, boxes: [.[] | select(.emailAddress and ."@type" != "Group") | {a: .emailAddress, name: (.description // ""), ph: ($ph[.emailAddress] // ""),
      used: (.usedDiskQuota // 0), q: (.quotas.maxDiskQuota // 0), user: ($u[.emailAddress] // ""), seen: seen($s; .emailAddress),
      send: ((.permissions["@type"] == "Merge" and (.permissions.disabledPermissions.emailSend // false)) | not),
      lnk: ($lk[.emailAddress | ascii_downcase] // ""), gh: ($gh[.emailAddress | ascii_downcase] // [])}] | sort_by(.a)}' <<<"$acc"
}

# Вкладка «Пользователи»: настройки регистрации, заявки, пользователи MAX, приглашения
web_users() {
  local doms invs reqs users bu
  reg_load; req_prune; inv_prune 2>/dev/null || true
  bu=$(bot_username 2>/dev/null || true)
  doms=$(mail_domains | jq -Rsc 'split("\n") | map(select(length > 0))')
  reqs=$( { [[ -r "$REG_REQ" ]] && cat "$REG_REQ"; } | jq -Rsc 'split("\n") | map(select(length > 0) | split("\t")
      | {id: .[0], kind: .[1], uid: .[2], addr: .[4], name: .[5], ts: (.[6] | tonumber? // 0)})')
  local pf
  pf=$( { [[ -r "$PROF_FILE" ]] && awk -F'\t' '{ print $1 "\t" $2 "\t" $3 }' "$PROF_FILE"; } | jq -Rn '[inputs | split("\t") | {(.[0]): {bday: .[1], sex: .[2]}}] | add // {}')
  users=$( { [[ -r "$MU_FILE" ]] && cat "$MU_FILE"; } | jq -Rsc --argjson pf "$pf" --argjson ph "$(prof_photos)" 'split("\n") | map(select(length > 0) | split("\t")
      | {uid: .[0], addr: .[2], name: (if .[3] == "-" then "" else .[3] end), watch: (.[4] == "1"), ts: (.[5] | tonumber? // 0),
         bday: ($pf[.[2]].bday // ""), sex: ($pf[.[2]].sex // ""), ph: ($ph[.[2]] // "")})')
  # Ящики без привязки к MAX: сам зарегистрировался на сайте (web), через бота, но сейчас отвязан (bot) или создан вручную (adm).
  # Не показываем: общие, вторые ящики того же человека, служебные имена (postmaster, info…) — их число отдельно
  local oth
  oth=$(st_acc_list 'emailAddress,description,createdAt,@type' 2>/dev/null | jq -sc --argjson u "${users:-[]}" --argjson pf "${pf:-{\}}" --argjson ph "$(prof_photos)" --arg sys "${STALWART_ADMIN_USER,,}" --arg rs "${REG_RESERVED_BASE,,}" \
    --arg rg "$(cat "$BASE_DIR/reg-open.log" 2>/dev/null)" --arg lk "$( [[ -r "$BOX_LINKS" ]] && cut -f2 "$BOX_LINKS")" '
    ([$u[].addr | ascii_downcase] + [$sys] + ($lk | ascii_downcase | split("\n"))) as $skip
    | ([$rg | split("\n")[] | split(" ") | select(.[1] == "web" and length > 3) | {(.[3] | ascii_downcase): "web"}] | add // {}) as $web
    | ([$rg | split("\n")[] | split(" ") | select(.[1] != "web" and length == 3) | {(.[2] | ascii_downcase): "bot"}] | add // {}) as $bot
    | [.[] | select(.emailAddress and ."@type" != "Group") | .emailAddress as $a | ($a | ascii_downcase) as $l | select($skip | index($l) | not)
        | {addr: $a, name: (.description // ""), src: ($web[$l] // $bot[$l] // "adm"), ts: (.createdAt // "" | sub("\\.[0-9]+"; "") | fromdateiso8601? // 0),
           bday: ($pf[$a].bday // ""), sex: ($pf[$a].sex // ""), ph: ($ph[$a] // "")}]
    | map(select(.src == "adm" and ((.addr | split("@")[0] | ascii_downcase) as $n | $rs | split(" ") | index($n)))) as $svc
    | {l: ((. - $svc) | sort_by(-.ts)), n: ($svc | length)}' 2>/dev/null) || oth=""
  invs=$( { [[ -r "$INV_FILE" ]] && cat "$INV_FILE"; } | jq -Rsc --arg bu "$bu" --arg wu "$(web_url)" 'split("\n") | map(select(length > 0) | split("\t")
      | {code: .[0], domain: (.[1] | split(" ")[0]), domains: (.[1] | split(" ")), left: (.[2] | tonumber? // 0), exp: (.[3] | tonumber? // 0), ts: (.[4] | tonumber? // 0), n: (.[5] | tonumber? // null),
         link: (if $bu != "" then "https://max.ru/\($bu)?start=\(.[0])" else "" end), web: ($wu + "?inv=" + .[0])})')
  jq -cn --arg on "$REG_ON" --arg mode "$(reg_mode)" --arg today "$(reg_open_today)" --arg dmax "$REG_OPEN_DAY_MAX" --arg rd "$REG_DOMAINS" --arg q "$REG_QUOTA" --argjson d "${doms:-[]}" \
    --argjson r "${reqs:-[]}" --argjson u "${users:-[]}" --argjson i "${invs:-[]}" --argjson o "${oth:-null}" --arg bot "$bu" \
    --arg web "$REG_WEB" --arg url "$(web_url 2>/dev/null)" \
    '{reg: {on: ($on == "1"), web: ($web == "1"), url: $url, mode: $mode, today: ($today | tonumber? // 0), dmax: ($dmax | tonumber? // 0), domains: ($rd | split(" ") | map(select(length > 0))), quota: ($q | tonumber? // 0)},
      domains: $d, requests: $r, users: $u, others: ($o.l // []), svcn: ($o.n // 0), invites: $i, bot: $bot}'
}

# Что занимает диск: почта, облако, Docker, логи. du на больших дисках небыстрый — считаем в фоне
disk_parts_calc() {
  local m c d dc l
  m=$(du -sbx "$STALWART_DIR" 2>/dev/null | cut -f1)
  c=$(du -sbx /var/lib/docker/volumes/nextcloud_aio_nextcloud_data 2>/dev/null | cut -f1)
  d=$(du -sbx /var/lib/docker 2>/dev/null | cut -f1)
  dc=$(du -sbx /var/lib/docker/containers 2>/dev/null | cut -f1)
  l=$(du -sbx /var/log 2>/dev/null | cut -f1)
  jq -cn --argjson m "${m:-0}" --argjson c "${c:-0}" --argjson d "${d:-0}" --argjson dc "${dc:-0}" --argjson l "${l:-0}" --argjson ts "$(date +%s)" \
    '{mail: $m, cloud: $c, docker: ([$d - $c - $dc, 0] | max), logs: ($l + $dc), ts: $ts}'
}
disk_parts() {
  local f="$BASE_DIR/disk-parts.json"
  if { [[ ! -s "$f" ]] || (( $(date +%s) - $(stat -c %Y "$f") > 21600 )); } \
    && { [[ ! -e "$f.run" ]] || (( $(date +%s) - $(stat -c %Y "$f.run") > 3600 )); }; then
    touch "$f.run"
    ( nice -n 19 ionice -c3 bash -c "$(declare -f disk_parts_calc); STALWART_DIR='$STALWART_DIR' disk_parts_calc" >"$f.tmp" 2>/dev/null \
        && [[ -s "$f.tmp" ]] && mv -f "$f.tmp" "$f"; rm -f "$f.run" "$f.tmp" ) </dev/null >/dev/null 2>&1 &
  fi
  if [[ -s "$f" ]]; then cat "$f"; else echo null; fi
}

# Безопасность за сутки для «Обзора». Кэш 5 минут: журналы Docker читаются небыстро.
# Готовое — сразу, устаревшее обновляется в фоне: панель не ждёт. ФАЙЛ СРОК_СЕК ФУНКЦИЯ (печатает JSON и кладёт его в файл)
swr_json() {
  local f="$1" age
  [[ -s "$f" ]] || { "$3"; return; }
  age=$(( $(date +%s) - $(stat -c %Y "$f" 2>/dev/null || echo 0) ))
  if (( age >= 86400 )); then "$3"; return; fi
  cat "$f"
  (( age >= $2 )) || return 0
  ( flock -n 8 && "$3" ) 8>"$f.lock" </dev/null >/dev/null 2>&1 &
}
sec_json() { swr_json "$BASE_DIR/sec-cache.json" 300 sec_calc; }
sec_calc() {
  local f="$BASE_DIR/sec-cache.json" since lg ban fail ok ips blk nl now wk i d noon
  now=$(date +%s)
  since=$(date -d '-24 hours' '+%Y-%m-%d %H:%M:%S')
  ban=$( { cat /var/log/fail2ban.log.1 /var/log/fail2ban.log 2>/dev/null; } | awk -v s="$since" '/ Ban / { if ($1 " " substr($2, 1, 8) >= s) n++ } END { print n + 0 }')
  lg=$(docker logs --since 24h stalwart-mail 2>&1 | grep -F -e '(auth.failed)' -e '(auth.success)' | grep -vF 'API key' || true)
  fail=$(grep -cF '(auth.failed)' <<<"$lg" || true)
  ok=$(grep -F '(auth.success)' <<<"$lg" | sed -n 's/.*remoteIp = \([0-9A-Fa-f:.]*\).*/\1/p' | while read -r x; do ip_private "$x" || echo "$x"; done)
  ips=$(sort -u <<<"$ok" | grep -c . || true)
  blk=$(bot_blocked_ips 2>/dev/null | grep -c . || true)
  nl=$( { [[ -r "$BASE_DIR/new-logins.log" ]] && awk -F'\t' -v t=$(( now - 86400 )) '$1 > t' "$BASE_DIR/new-logins.log"; } \
    | tail -n 5 | jq -Rsc 'split("\n") | map(select(length > 0) | split("\t") | {ts: (.[0] | tonumber? // 0), a: .[1], ip: .[2], org: (.[3] // "")}) | reverse')
  # Блокировки по дням за неделю: Fail2ban и сам почтовый сервер вместе
  noon=$(date -d 'today 12:00' +%s)
  wk=$( {
      for (( i = 6; i >= 0; i-- )); do printf '= %(%Y-%m-%d)T\n' "$(( noon - i * 86400 ))"; done
      cat /var/log/fail2ban.log.1 /var/log/fail2ban.log 2>/dev/null | awk '/ Ban / { print $1, 1 }' || true
      for i in 1 0; do
        ym_ago "$i"; d="$YM"
        [[ -r "$STATS_DIR/$d" ]] && awk -v m="$d" '$1 ~ /^day:[0-9][0-9]:ban$/ { print m "-" substr($1, 5, 2), $2 }' "$STATS_DIR/$d" || true
      done
    } | awk '$1 == "=" { D[++n] = $2; next } { v[$1] += $2 }
        END { printf "["; for (i = 1; i <= n; i++) printf "%s{\"d\":\"%s\",\"n\":%d}", (i > 1 ? "," : ""), substr(D[i], 9, 2) "." substr(D[i], 6, 2), v[D[i]]; print "]" }')
  jq -cn --argjson b "${ban:-0}" --argjson w "${wk:-[]}" --argjson f "${fail:-0}" --argjson l "$(grep -c . <<<"$ok" || true)" --argjson i "${ips:-0}" --argjson k "${blk:-0}" --argjson n "${nl:-[]}" \
    '{ban: $b, fail: $f, logins: $l, ips: $i, blocked: $k, newl: $n, days: $w}' | tee "$f.tmp" && mv -f "$f.tmp" "$f"
}

# Работа служб по часам для полоски «неделя» в «Службах»: ЧАС ИМЯ 1|0, хранится 8 дней
SVC_HIST="$BASE_DIR/svc-hist"
svc_tick() {
  local h c n ok out=""
  h=$(( $(date +%s) / 3600 * 3600 ))
  [[ -r "$SVC_HIST" ]] && [[ "$(tail -n 1 "$SVC_HIST" | cut -f1)" == "$h" ]] && return 0
  for c in npm stalwart-mail "$(web_cont)"; do
    case "$c" in npm) n="NPM" ;; stalwart-mail) n="Почта" ;; *) n="$(web_label)" ;; esac
    if container_running "$c"; then ok=1; else ok=0; fi
    out+="$h"$'\t'"$n"$'\t'"$ok"$'\n'
  done
  for c in fail2ban js-mail-bot; do
    n="Fail2ban"; [[ "$c" == js-mail-bot ]] && n="Бот MAX"
    if systemctl is-active --quiet "$c"; then ok=1; else ok=0; fi
    out+="$h"$'\t'"$n"$'\t'"$ok"$'\n'
  done
  { [[ -r "$SVC_HIST" ]] && awk -F'\t' -v t=$(( h - 8 * 86400 )) '$1 >= t' "$SVC_HIST"; printf '%s' "$out"; } >"$SVC_HIST.tmp" && mv -f "$SVC_HIST.tmp" "$SVC_HIST"
}
# {ИМЯ: [7 чисел — доля часов в работе по дням, старые первыми; null — данных нет]}
svc_week() {
  [[ -s "$SVC_HIST" ]] || { echo '{}'; return; }
  local d0; d0=$(date -d "$(date +%F) -6 day" +%s)
  awk -F'\t' -v d0="$d0" '$1 >= d0 { i = int(($1 - d0) / 86400); if (i > 6) i = 6; k = $2 SUBSEP i; n[k]++; o[k] += $3; s[$2] = 1 }
    END { for (x in s) { printf "%s", x; for (i = 0; i < 7; i++) { k = x SUBSEP i; printf "\t%s", (k in n) ? sprintf("%.2f", o[k] / n[k]) : "null" } print "" } }' "$SVC_HIST" \
    | jq -Rn '[inputs | split("\t") | {(.[0]): (.[1:] | map(fromjson))}] | add // {}'
}

# Паспорт сервера для «Обзора»: версии, внешний IP, система. Запоминается на 6 часов
srv_passport() { swr_json "$BASE_DIR/passport.json" 21600 passport_calc; }
passport_calc() {
  local f="$BASE_DIR/passport.json" stv ip os k
  stv=$(timeout 10 docker exec stalwart-mail stalwart --version 2>/dev/null | grep -oE '[0-9]+(\.[0-9]+)+' | head -n 1)
  ip=$(public_ip 2>/dev/null); [[ "$ip" != unknown ]] || ip=""
  os=$( (. /etc/os-release 2>/dev/null && printf '%s' "${PRETTY_NAME:-}") )
  k=$(uname -r 2>/dev/null)
  jq -cn --arg s "$stv" --arg i "$ip" --arg o "$os" --arg k "$k" '{stv: $s, ip: $i, os: $o, kern: $k}' | tee "$f.tmp" && mv -f "$f.tmp" "$f"
}

web_dash() {
  local c n ok svcs="" hts=0 hn="" hq="" stale=false probs="[]" q days="" hrs="" dl last=0 newv up mon dh
  local since rs si
  # Долгое (Docker, очередь) — одновременно с остальным
  local fsys fq
  exec {fsys}< <(sys_json 2>/dev/null || echo null)
  exec {fq}< <(st_queue_people)
  # Все контейнеры — одним вопросом к Docker: каждый отдельный стоит около 40 мс
  local wbc ins
  wbc=$(web_cont)
  ins=$(docker inspect -f '{{.Name}}|{{.State.Running}}|{{.State.StartedAt}}|{{.RestartCount}}' npm stalwart-mail "$wbc" 2>/dev/null || true)
  for c in npm stalwart-mail "$wbc"; do
    case "$c" in npm) n="NPM" ;; stalwart-mail) n="Почта" ;; *) n="$(web_label)" ;; esac
    ok=false; since=0; rs=0
    IFS='|' read -r _ ok si rs < <(grep -F "/$c|" <<<"$ins") || { ok=false; si=""; rs=0; }
    [[ "$ok" == true ]] || ok=false
    [[ -z "$si" ]] || since=$(date -d "$si" +%s 2>/dev/null || echo 0)
    svcs+="$n"$'\t'"$ok"$'\t'"$since"$'\t'"$rs"$'\n'
  done
  # Обе службы — одним вызовом systemctl; ответ — блоками, порядок свой
  ins=$(systemctl show -p Id -p ActiveState -p ActiveEnterTimestamp -p NRestarts fail2ban js-mail-bot 2>/dev/null \
    | awk -F= '$1 == "" { if (id != "") print id "|" st "|" ts "|" nr; id = st = ts = nr = ""; next } { v = substr($0, length($1) + 2) }
        $1 == "Id" { id = v } $1 == "ActiveState" { st = v } $1 == "ActiveEnterTimestamp" { ts = v } $1 == "NRestarts" { nr = v }
        END { if (id != "") print id "|" st "|" ts "|" nr }' || true)
  for c in fail2ban js-mail-bot; do
    ok=""; since=0; rs=0
    IFS='|' read -r _ ok si rs < <(grep -F "$c.service|" <<<"$ins") || { ok=""; si=""; rs=0; }
    if [[ "$ok" == active ]]; then ok=true; else ok=false; fi
    [[ -z "$si" ]] || since=$(date -d "$si" +%s 2>/dev/null || echo 0)
    n="Fail2ban"; [[ "$c" == js-mail-bot ]] && n="Бот MAX"
    svcs+="$n"$'\t'"$ok"$'\t'"$since"$'\t'"$rs"$'\n'
  done
  [[ -r "$HEALTH_LAST" ]] && IFS=$' \t' read -r hts hn hq _ <"$HEALTH_LAST"
  if [[ -n "$hn" ]] && health_before_boot "$hts"; then stale=true; fi
  [[ -r "$BASE_DIR/health-problems" ]] && probs=$(head -n 15 "$BASE_DIR/health-problems" | jq -Rn '[inputs | select(length > 0)]')
  q=$(cat <&"$fq"); exec {fq}<&-
  local sysj; sysj=$(cat <&"$fsys"); exec {fsys}<&-
  dl=$(disk_days_left)
  [[ -r "$BASE_DIR/last-backup" ]] && last=$(<"$BASE_DIR/last-backup")
  newv=$(newer_version 2>/dev/null || true)
  up=$(awk '{ s = int($1); d = int(s / 86400); hr = int(s % 86400 / 3600); m = int(s % 3600 / 60)
    if (d > 0) printf "%d дн. %d ч", d, hr; else if (hr > 0) printf "%d ч %d мин", hr, m; else printf "%d мин", m }' /proc/uptime)
  days=$(web_mail_days); hrs=$(web_mail_hours)
  printf -v mon '%(%Y-%m)T' -1
  local mi=0 mo=0 ms=0 mb=0 mt=0 ma=0 mk mv du=0 dt=0
  read -r mi mo ms mb < <(awk '{ s[$1] += $2 } END { printf "%d %d %d %d\n", s["in"], s["out"], s["spam"], s["ban"] }' "$STATS_DIR/$mon" 2>/dev/null || echo "0 0 0 0") || true
  while read -r mk mv _; do case "$mk" in MemTotal:) mt="$mv" ;; MemAvailable:) ma="$mv"; break ;; esac; done </proc/meminfo
  read -r du dt < <(df -k --output=used,size / | tail -n 1) || true
  dh=$( { [[ -r "$DISK_HISTORY" ]] && cat "$DISK_HISTORY"; } | awk 'NF == 2 { printf "[%d,%d]\n", $1, $2 * 1024 }' | jq -sc .)
  jq -n --arg s "$svcs" \
    --argjson mu "$(( (mt - ma) * 1024 ))" --argjson mt "$(( mt * 1024 ))" --argjson du "${du:-0}" --argjson dt "${dt:-0}" \
    --arg dl "$dl" --arg hts "$hts" --arg hn "$hn" --argjson st "$stale" --argjson p "$probs" --argjson q "${q:-0}" \
    --arg hc "$(health_cats)" --argjson rq "$(req_count)" --argjson mun "$(mu_count)" \
    --argjson bc "$(s3_configured && echo true || echo false)" --arg bl "$last" --arg ssl "$(mail_cert_days)" \
    --arg v "$JS_VERSION" --arg nv "$newv" --arg up "$up" --argjson days "${days:-[]}" --argjson hrs "${hrs:-null}" --arg bt "$BACKUP_TIME" --arg bk "$BACKUP_KEEP $BACKUP_KEEP_WEEKLY $BACKUP_KEEP_MONTHLY" --arg bw "$(s3_configured && restic_repo | sed 's#^s3:https\{0,1\}://##; s#/restic$##')" --arg bch "$(cat "$BACKUP_CHECK_STATE" 2>/dev/null)" --argjson dh "${dh:-[]}" \
    --argjson upd "$(web_updates)" --argjson job "$(web_jobst)" --argjson sys "${sysj:-null}" \
    --argjson sec "$(sec_json 2>/dev/null || echo null)" --argjson dp "$(disk_parts 2>/dev/null || echo null)" --arg lu "$(cat "$BASE_DIR/last-update" 2>/dev/null)" --arg ls "$(stat -c %Y "$SELF_PATH" 2>/dev/null)" \
    --argjson mi "${mi:-0}" --argjson mo "${mo:-0}" --argjson ms "${ms:-0}" --argjson mb "${mb:-0}" \
    --arg wm "${WEBMAIL:-nextcloud}" --arg wu "${NC_DOMAIN:+https://$NC_DOMAIN}" --arg md "$MAIL_DOMAIN" --argjson wk "$(svc_week 2>/dev/null || echo '{}')" --argjson pp "$(srv_passport 2>/dev/null || echo null)" --arg mon "${MONITOR_URL:+1}" --arg stp "$( [[ -f "$STATUS_OFF" ]] && echo off || jq -r '.state // ""' "$STATUS_JSON" 2>/dev/null)" --argjson os "$(os_upd_json 2>/dev/null || echo null)" \
    '{services: [$s | split("\n")[] | select(length > 0) | split("\t") | {n: .[0], ok: (.[1] == "true"), since: (.[2] | tonumber? // 0), rs: (.[3] | tonumber? // 0)} | . + {wk: ($wk[.n] // null)}], mem: {used: $mu, total: $mt}, disk: {used: ($du * 1024), total: ($dt * 1024), days: ($dl | tonumber? // null)},
      health: {ts: ($hts | tonumber? // 0), n: ($hn | tonumber? // null), stale: $st, problems: $p, cats: $hc}, queue: $q,
      people: {requests: $rq, users: $mun},
      backup: {conf: $bc, last: ($bl | tonumber? // 0), time: $bt, keep: ($bk | split(" ") | map(tonumber? // 0)), place: $bw,
        chk: ($bch | split(" ") | if length > 1 then {ts: (.[0] | tonumber? // 0), ok: (.[1] == "OK")} else null end)}, ssl: ($ssl | tonumber? // null), version: $v, newv: $nv, uptime: $up,
      mail: {days: $days, hours: $hrs, month: {in: $mi, out: $mo, spam: $ms, ban: $mb}}, diskh: $dh, upd: $upd, job: $job, sys: $sys,
      sec: $sec, dparts: $dp, lupd: {cont: ($lu | tonumber? // 0), self: ($ls | tonumber? // 0)},
      pass: $pp, mon: ($mon == "1"), stp: $stp, os: $os, wm: {rc: ($wm == "roundcube"), label: (if $wm == "roundcube" then "Roundcube" else "Nextcloud" end), url: $wu, md: $md}}'
}

# Месяц СКОЛЬКО назад → YM (ГГГГ-ММ)
ym_ago() {
  local y m
  printf -v y '%(%Y)T' -1; printf -v m '%(%-m)T' -1
  m=$(( y * 12 + m - 1 - $1 )); printf -v YM '%04d-%02d' "$(( m / 12 ))" "$(( m % 12 + 1 ))"
}
# Письма по дням за 30 дней (счётчики day:ДД:вид в файлах статистики)
web_mail_days() {
  local i d noon
  printf -v noon '%(%-H * 3600 + %-M * 60 + %-S)T' -1; noon=$(( EPOCHSECONDS - (noon) + 43200 ))
  {
    for (( i = 29; i >= 0; i-- )); do printf '= %(%Y-%m-%d)T\n' "$(( noon - i * 86400 ))"; done
    for i in 1 0; do
      ym_ago "$i"; d="$YM"
      [[ -r "$STATS_DIR/$d" ]] && awk -v m="$d" '$1 ~ /^day:/ { split($1, k, ":"); print m "-" k[2], k[3], $2 }' "$STATS_DIR/$d"
    done
  } | awk '$1 == "=" { D[++n] = $2; next } { v[$1 " " $2] += $3 }
      END { printf "["; for (i = 1; i <= n; i++) { d = D[i]; printf "%s{\"d\":\"%s\",\"in\":%d,\"out\":%d,\"spam\":%d}", (i > 1 ? "," : ""), substr(d, 9, 2) "." substr(d, 6, 2), v[d " in"], v[d " out"], v[d " spam"] } print "]" }'
}

# Письма по часам за последние сутки (счётчики hr:ДД:ЧЧ:вид); null — почасового учёта ещё не было
web_mail_hours() {
  local i d now
  now=$(date +%s)
  {
    for (( i = 23; i >= 0; i-- )); do printf '= %(%Y-%m-%d:%H)T\n' "$(( now - i * 3600 ))"; done
    for i in 1 0; do
      ym_ago "$i"; d="$YM"
      [[ -r "$STATS_DIR/$d" ]] && awk -v m="$d" '$1 ~ /^hr:/ { split($1, k, ":"); print m "-" k[2] ":" k[3], k[4], $2 }' "$STATS_DIR/$d" || true
    done
  } | awk '$1 == "=" { D[++n] = $2; next } { v[$1 " " $2] += $3; any = 1 }
      END { if (!any) { print "null"; exit } printf "["; for (i = 1; i <= n; i++) { d = D[i]; printf "%s{\"d\":\"%s:00\",\"in\":%d,\"out\":%d,\"spam\":%d}", (i > 1 ? "," : ""), substr(d, 12, 2), v[d " in"], v[d " out"], v[d " spam"] } print "]" }'
}

do_web() (
  local sub="${1:-status}" err
  case "$sub" in
    handle) web_handle ;;
    serve) web_serve ;;
    on)
      log "Включаю веб-панель: $(web_url)"
      if ! err=$(web_enable); then web_disable; die "Панель не включена: $err"; fi
      WEB_ON=1; save_notify
      ok "Веб-панель работает: $(web_url)"
      note "Вход — только через бота: кнопка «📊 Панель» в MAX (одноразовая ссылка на 10 минут)."
      note "Мини-приложение внутри MAX: в business.max.ru → Чат-боты → ваш бот → Настройки укажите"
      note "адрес $(web_app_url), затем: js-mail web maxapp on" ;;
    off)
      web_disable; WEB_ON=0; WEB_MAXAPP=0; save_notify
      ok "Веб-панель выключена." ;;
    maxapp)
      case "${2:-}" in
        on)  web_on || die "Сначала включите панель: js-mail web on"
             WEB_MAXAPP=1; save_notify
             ok "Кнопка «📊 Панель» в боте теперь открывает мини-приложение внутри MAX."
             note "Если MAX ответит, что приложения нет, — проверьте адрес $(web_app_url) в настройках бота на business.max.ru." ;;
        off) WEB_MAXAPP=0; save_notify; ok "Кнопка «📊 Панель» открывает панель в браузере по одноразовой ссылке." ;;
        *) die "Использование: js-mail web maxapp on|off" ;;
      esac ;;
    2fa)
      # js-mail web 2fa АДРЕС [off] — состояние второго фактора или сброс (потерян телефон)
      local a="${2,,}"; valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || die "Использование: js-mail web 2fa АДРЕС [off]"
      if [[ "${3:-}" == off ]]; then totp_off "$a"; web_epoch_set "$a"; ok "Второй фактор у $a выключен, входы на сайте завершены."
      elif totp_on "$a"; then ok "Второй фактор у $a включён, резервных кодов: $(totp_left "$a")."
      else note "Второй фактор у $a не включён."; fi ;;
    host)
      # js-mail web host [ДОМЕН|off] — свой адрес панели, например mail.example.ru
      if [[ -z "${2:-}" ]]; then
        kv "🌐" "Адрес панели" "$(web_url)"
        [[ -z "$WEB_HOST" ]] || kv "↪️ " "Тоже работает" "$(web_app_url)"
        [[ -n "$WEB_HOST" ]] || note "Свой адрес: js-mail web host mail.ваш-домен — нужна A-запись на $(public_ip) или CNAME на $MAIL_HOSTNAME"
        return 0
      fi
      require_root
      log "Подключаю адрес панели ${2,,}…"
      web_host_job "$2" || die "Адрес не подключён"
      ok "Готово" ;;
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
      if web_selftest; then ok "Панель работает: $(web_app_url)"; else warn "$(web_app_url) не открывается (сертификат, NPM или контейнер $HOOK_NAME)"; fi
      if rd_on; then if rd_ping; then ok "Быстрый читатель почты работает."; else note "Быстрый читатель почты не отвечает — панель читает почту обычным способом. Исправить: js-mail web on"; fi; fi
      if [[ -n "$WEB_HOST" ]]; then if web_host_test "$WEB_HOST"; then ok "Свой адрес: https://$WEB_HOST"; else warn "https://$WEB_HOST не открывается — js-mail web host $WEB_HOST"; fi; fi
      if web_svc_ok; then ok "Служба запросов работает"; else warn "Служба js-mail-web.path не запущена — js-mail web on"; fi
      local stuck
      stuck=$(find "$HOOK_DIR/req" -name '*.json' -mmin +1 2>/dev/null | wc -l)
      (( stuck == 0 )) || warn "Запросов ждут обработки больше минуты: $stuck — смотрите журнал $WEB_LOG"
      if [[ -s "$WEB_LOG" ]]; then
        note "Последние запросы ($WEB_LOG):"
        tail -n 5 "$WEB_LOG" | cut -c1-150 | sed 's/^/     /'
      fi
      [[ -n "$MAX_BOT_TOKEN" ]] || warn "Нет токена бота — вход из мини-приложения не проверить"
      kv "📱" "В MAX" "$([[ "${WEB_MAXAPP:-0}" == "1" ]] && echo "мини-приложение" || echo "ссылка в браузер (мини-приложение: js-mail web maxapp on)")" ;;
    *) die "Использование: js-mail web on|off|status|host [домен|off]|link [id]|maxapp on|off" ;;
  esac
)

