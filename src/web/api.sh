# ---- Обработка запросов панели ----------------------------------------------------
# Запросы, которые только читают, идут параллельно (до 4 сразу): страница при открытии шлёт
# несколько, и по одному они складывались в 10–15 секунд. Остальные — по одному, после читающих.
WEB_RO=" multi me my myboxes mylogmap my_more myrules mysubs myspace mywebsess myshared mysigtpl mymails mymatts mymail myfolders myprof mycontacts mysched myatt news dash adm_health adm_events adm_logins boxes box box_more adm_slow adm_domdns adm_trace adm_stats adm_audit adm_report adm_whatsnew adm_jobst adm_qr pre:winfo pre:wregcheck "
# Ошибки обработчика — в журнал с номером запроса и действием: «время #номер действие: текст».
# Так строку вроде «jq: invalid JSON…» сразу видно, от какого запроса она.
web_errlog() { # НОМЕР ДЕЙСТВИЕ ФАЙЛ_STDERR
  [[ -s "$3" ]] || return 0
  # Строки журнала запросов (начинаются со времени) — как есть, остальное (ошибки команд) — с номером
  awk -v t="$(date -Is)" -v p="#$1 $2: " '/^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T/ {print; next} {print t " " p $0}' "$3" >>"$WEB_LOG"
}
# Время ответа каждого запроса: «unix-время<TAB>действие<TAB>мс» — для «Сервер → Скорость панели»
WEB_TIMES="$BASE_DIR/web-times.log"
web_one() { # ИМЯ ЗАПРОС ДЕЙСТВИЕ
  local out er act rid t0 ms
  er=$(mktemp 2>/dev/null) || er=/dev/null
  t0=${EPOCHREALTIME/[.,]/}
  out=$( (web_api "$2") 2>>"$er" ) || true
  ms=$(( (${EPOCHREALTIME/[.,]/} - t0) / 1000 ))
  act="${3:-?}"
  printf '%s\t%s\t%s\n' "${EPOCHSECONDS:-$(date +%s)}" "$act" "$ms" >>"$WEB_TIMES" 2>/dev/null || true
  rid="${1%.json}"; rid="${rid: -6}"
  [[ "$er" == /dev/null ]] || { web_errlog "$rid" "$act" "$er"; rm -f "$er"; }
  # Пустой или испорченный ответ: человеку — что не получилось и номер для администратора, в журнал — отметка
  if ! jq -e 'type == "object"' >/dev/null 2>&1 <<<"$out"; then
    printf '%s #%s %s: пустой или испорченный ответ\n' "$(date -Is)" "$rid" "$act" >>"$WEB_LOG"
    out=$(jq -cn --arg a "${act#pre:}" --arg r "$rid" '{error: "Сервер не смог выполнить запрос — попробуйте ещё раз. Если повторится, сообщите администратору код \($r)", rid: $r, act: $a}')
  fi
  # Сначала ответ человеку, потом журнал действий
  printf '%s' "$out" >"$HOOK_DIR/resp/$1.tmp" && mv "$HOOK_DIR/resp/$1.tmp" "$HOOK_DIR/resp/$1"
  [[ "$act" != adm_* ]] || adm_log_req "$2" "$out" 2>/dev/null || true
}
# Ждём только свои запросы: «wait» без номеров ждал бы и inotifywait службы (он не кончается никогда)
web_handle() {
  local f id q act n=0 p
  local -a pids=() run=()
  exec 7>"$BASE_DIR/web.lock"
  flock -n 7 || return 0
  export MB_RES_CACHE=1
  mkdir -p "$HOOK_DIR/resp"
  while (( n < 500 )); do
    if ! compgen -G "$HOOK_DIR/req/*.json" >/dev/null; then
      # Новых запросов нет, но читающие ещё выполняются: ждём и их, и новые запросы. Раньше новый запрос
      # стоял, пока не закончится самый долгий из начатых («Обзор» держал открытие письма)
      run=()
      for p in "${pids[@]}"; do kill -0 "$p" 2>/dev/null && run+=("$p"); done
      pids=("${run[@]}")
      (( ${#pids[@]} > 0 )) || break
      if [[ -n "${IW_PID:-}" ]] && kill -0 "$IW_PID" 2>/dev/null; then read -r -t 0.05 _ <&"${IW[0]}" || true; else sleep 0.03; fi
      continue
    fi
    for f in "$HOOK_DIR"/req/*.json; do
      [[ -f "$f" ]] || continue
      n=$(( n + 1 ))
      id="${f##*/}"; q=$(<"$f"); rm -f "$f"
      act=$(jq -r 'if (.pre // "") != "" then "pre:" + (.pre | tostring) else (.action // "me" | tostring) end' <<<"$q" 2>/dev/null) || act=""
      if [[ -n "$act" && "$WEB_RO" == *" $act "* ]]; then
        while :; do
          run=()
          for p in "${pids[@]}"; do kill -0 "$p" 2>/dev/null && run+=("$p"); done
          pids=("${run[@]}")
          (( ${#pids[@]} >= 4 )) || break
          wait -n "${pids[@]}" 2>/dev/null || sleep 0.02
        done
        web_one "$id" "$q" "$act" 7>&- &
        pids+=("$!")
      else
        (( ${#pids[@]} == 0 )) || wait "${pids[@]}" 2>/dev/null
        pids=()
        # Без блокировки у потомков: долгая фоновая работа действия иначе держала бы её и останавливала службу
        web_one "$id" "$q" "$act" 7>&-
      fi
    done
  done
  (( ${#pids[@]} == 0 )) || wait "${pids[@]}" 2>/dev/null
  # Журнал времени — последние ~10 тысяч запросов
  if [[ -f "$WEB_TIMES" ]] && (( $(wc -l <"$WEB_TIMES") > 20000 )); then tail -n 10000 "$WEB_TIMES" >"$WEB_TIMES.tmp" && mv "$WEB_TIMES.tmp" "$WEB_TIMES"; fi
  exec 7>&-
}

# Постоянный обработчик (служба js-mail-web): ждёт файлы запросов через inotify и выполняет сразу.
# Настройки перечитываются перед каждым пакетом — изменения из меню и бота видны без перезапуска.
# Дата и время силами самого bash: запуск программы date — 2–3 мс, а на один экран их выходило 65.
# Умеет только то, что служба спрашивает постоянно; остальное отдаёт настоящей date
web_date() {
  local u=0 t="" f="" a x y m
  a=("$@")
  while (( $# )); do
    case "$1" in
      -u) u=1 ;;
      -Is) f="I" ;;
      -d) shift
        if [[ "${1:-}" =~ ^@([0-9]{1,11})$ ]]; then t="${BASH_REMATCH[1]}"
        elif [[ "${1:-}" =~ ^([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})(\.[0-9]+)?Z$ ]]; then
          # Дни от 1970 года по григорианскому календарю (год считаем с марта)
          y=$(( 10#${BASH_REMATCH[1]} )) m=$(( 10#${BASH_REMATCH[2]} ))
          (( m > 2 )) || { m=$(( m + 12 )); y=$(( y - 1 )); }
          t=$(( (365 * y + y / 4 - y / 100 + y / 400 + (153 * (m - 3) + 2) / 5 + 10#${BASH_REMATCH[3]} - 719469) * 86400
            + 10#${BASH_REMATCH[4]} * 3600 + 10#${BASH_REMATCH[5]} * 60 + 10#${BASH_REMATCH[6]} ))
        elif (( u )) && [[ "${1:-}" =~ ^([+-])([0-9]{1,4})\ day$ ]]; then t=$(( EPOCHSECONDS + ${BASH_REMATCH[1]}1 * 10#${BASH_REMATCH[2]} * 86400 ))
        else command date "${a[@]}"; return; fi ;;
      +*) f="${1#+}" ;;
      *) command date "${a[@]}"; return ;;
    esac
    shift
  done
  # Без формата, с наносекундами, названиями дней и месяцев (они зависят от языка) — настоящей date
  if [[ -z "$f" || "$f" == *%[NaAbBcxXprhP:]* ]]; then command date "${a[@]}"; return; fi
  : "${t:=$EPOCHSECONDS}"
  if [[ "$f" == I ]]; then
    if (( u )); then TZ=UTC0 printf '%(%FT%T)T+00:00\n' "$t"; else printf -v x '%(%FT%T%z)T' "$t"; printf '%s:%s\n' "${x:0:-2}" "${x: -2}"; fi
  elif [[ "$f" == %s ]]; then printf '%s\n' "$t"
  elif (( u )); then TZ=UTC0 printf "%($f)T\n" "$t"
  else printf "%($f)T\n" "$t"; fi
}
web_serve() {
  local ev
  date() { web_date "$@"; }
  mkdir -p "$HOOK_DIR/req" "$HOOK_DIR/resp"
  if command -v inotifywait >/dev/null 2>&1; then
    coproc IW { exec inotifywait -mq -e moved_to -e close_write --format x "$HOOK_DIR/req" 2>/dev/null; }
  fi
  log "Обработчик запросов панели запущен$([[ -n "${IW_PID:-}" ]] && echo " (inotify)" || echo " (опрос папки)")"
  while :; do
    load_env >/dev/null 2>&1 || true
    web_handle
    if [[ -n "${IW_PID:-}" ]] && kill -0 "$IW_PID" 2>/dev/null; then
      # Событие — новый запрос; остальные события пачки выбираем: web_handle и так возьмёт все файлы
      read -r -t 60 ev <&"${IW[0]}" || true
      while read -r -t 0 <&"${IW[0]}" && read -r -t 1 ev <&"${IW[0]}"; do :; done
    else
      sleep 0.1
    fi
  done
}

# Скорость панели за сутки: медиана и 95-й процентиль по всем запросам и самые медленные действия
web_slow() {
  local since=$(( ${EPOCHSECONDS:-$(date +%s)} - 86400 ))
  [[ -s "$WEB_TIMES" ]] || { jq -cn '{n: 0, top: []}'; return; }
  awk -F'\t' -v s="$since" '$1 >= s && $3 ~ /^[0-9]+$/ { print $2 "\t" $3 }' "$WEB_TIMES" | jq -Rsc '
    def pct(p): sort | .[((length - 1) * p | floor)];
    [split("\n")[] | select(length > 0) | split("\t") | {a: .[0], ms: (.[1] | tonumber)}] as $all
    | if ($all | length) == 0 then {n: 0, top: []} else
      {n: ($all | length), p50: ([$all[].ms] | pct(0.5)), p95: ([$all[].ms] | pct(0.95)),
       top: ($all | group_by(.a) | map({a: .[0].a, n: length, p50: ([.[].ms] | pct(0.5)), p95: ([.[].ms] | pct(0.95)), max: ([.[].ms] | max)})
             | sort_by(-.p95) | .[:8])} end'
}

werr() { jq -cn --arg e "$1" '{error: $e}'; }

# Кэш ответов на секунды: папки (15 с) и общие ящики (60 с). Любое изменяющее действие с ящиком
# стирает его кэш, поэтому после своих правок человек сразу видит новое.
WCACHE="$BASE_DIR/cache/web"
wc_get() { # ЯЩИК ИМЯ СЕКУНД
  local f="$WCACHE/${1,,}/$2" t
  [[ -s "$f" ]] || return 1
  t=$(stat -c %Y "$f" 2>/dev/null) || return 1
  (( ${EPOCHSECONDS:-$(date +%s)} - t < $3 )) || return 1
  cat "$f"
}
wc_put() { # ЯЩИК ИМЯ ← stdin (ответ с ошибкой не запоминаем)
  local d="$WCACHE/${1,,}" v
  v=$(cat); printf '%s' "$v"
  [[ "$v" == \{* && "$v" != *'"error"'* ]] || return 0
  mkdir -p "$d" && printf '%s' "$v" >"$d/$2.$$" && mv -f "$d/$2.$$" "$d/$2"
}
wc_drop() { [[ -n "${1:-}" ]] && rm -rf "${WCACHE:?}/${1,,}" 2>/dev/null; return 0; }

# Журнал действий администратора из панели: что изменили, кто и когда (только успешные изменения).
# Строка: ВРЕМЯ<TAB>КТО<TAB>ДЕЙСТВИЕ<TAB>ПОДРОБНОСТИ
ADM_LOG="$BASE_DIR/admin-actions.log"
# Зимний режим мини-приложения для всех: "" — сам под Новый год, on, off
winter_get() { local v=""; read -r v 2>/dev/null <"$BASE_DIR/winter" || true; [[ "$v" == on || "$v" == off ]] || v=""; printf '%s' "$v"; }
adm_log_req() { # ЗАПРОС ОТВЕТ
  local act args who what det
  act=$(jq -r '.action // ""' <<<"$1")
  [[ "$act" == adm_* ]] || return 0
  [[ " adm_users adm_health adm_events adm_report adm_jobst adm_qr adm_botwait adm_domdns adm_trace adm_stats adm_slow adm_audit adm_logins adm_whatsnew adm_notif adm_net adm_sendlog " != *" $act "* ]] || return 0
  jq -e '(.error // "") == ""' >/dev/null 2>&1 <<<"$2" || return 0
  args=$(jq -c '.args // {}' <<<"$1")
  what=$(jq -r --arg a "$act" '.op // "" | tostring | if . == "" or . == "list" then "" else . end' <<<"$args")
  [[ "$act" != adm_news || ( -n "$what" && " img log " != *" $what "* ) ]] || return 0
  [[ "$act" != adm_mb || " info logins " != *" $what "* ]] || return 0
  # Просмотр (без op, st, get) — не действие
  [[ ! "$act" =~ ^adm_(monitor|status|shared|sigtpl|brand|queue|ips|restore|dadm|tpl|webhost|av)$ || ! "$what" =~ ^(st|get|status|snaps)?$ ]] || return 0
  det=$(jq -r '[.addr, .a, .domain, .dom, .mode, .act, .t, .code, .cont, .member, .op] | map(select(. != null and . != "") | tostring) | join(" · ") | .[0:120]' <<<"$args")
  who=$(jq -r '(.name // "") as $n | (.wbox // "") as $w | if $n != "" then $n elif $w != "" then $w else "MAX " + (.uid // "?" | tostring) end' <<<"$1")
  ( umask 077; printf '%s\t%s\t%s\t%s\n' "$(date +%s)" "${who//$'\t'/ }" "$act${what:+:$what}" "${det//$'\t'/ }" >>"$ADM_LOG" )
  # Храним последние 2000 строк
  if (( $(wc -l <"$ADM_LOG") > 2500 )); then tail -n 2000 "$ADM_LOG" >"$ADM_LOG.t" && mv -f "$ADM_LOG.t" "$ADM_LOG"; fi
  adm_critical_notify "$who" "$act${what:+:$what}" "$det" 2>/dev/null || true
}
# Критичные правки в панели — сразу сообщением в MAX: если вход в панель украден, это сигнал раньше, чем заметят последствия.
# Не больше шести сообщений за 10 минут (импорт или удаление списком — одна тревога, а не лавина)
ADM_CRIT=" adm_dadm:set adm_dadm:del adm_ips:allow adm_webhost:set adm_webhost:off adm_userdel adm_mb:del adm_bulk:del adm_restore:start adm_dkim:activate "
adm_critical_notify() { # КТО ДЕЙСТВИЕ ПОДРОБНОСТИ
  local f="$BASE_DIR/adm-notify" now n
  [[ "$ADM_CRIT" == *" $2 "* ]] || return 0
  now=$(date +%s)
  n=$(awk -v t=$(( now - 600 )) '$1 >= t' "$f" 2>/dev/null | wc -l)
  (( n < 6 )) || return 0
  { awk -v t=$(( now - 600 )) '$1 >= t' "$f" 2>/dev/null; echo "$now"; } >"$f.tmp" && mv -f "$f.tmp" "$f"
  notify "$(mx_msg "🛡" "Изменение в панели" "👤 $(h "$1")" "⚙️ $(h "$(adm_log_text "$2")")${3:+ · $(h "$3")}" "" \
    "Если это не вы — смените пароль администратора и проверьте «Защиту».")" >/dev/null 2>&1 || true
}
adm_log_text() { # ДЕЙСТВИЕ → по-русски
  case "$1" in
    adm_boxadd) echo "создан ящик" ;; adm_pass) echo "сменён пароль ящика" ;; adm_send) echo "изменена отправка" ;;
    adm_webhost:set) echo "подключён свой адрес панели" ;; adm_webhost:off) echo "убран свой адрес панели" ;;
    adm_mb:pmust) echo "запрошена смена пароля ящика" ;; adm_mb:del) echo "удалён ящик" ;; adm_mb:link) echo "ящик привязан к профилю" ;; adm_mb:unlink) echo "отвязан ящик" ;; adm_mb:quota) echo "изменён размер ящика" ;; adm_mb:*) echo "изменён ящик (${1#adm_mb:})" ;;
    adm_regok) echo "одобрена заявка" ;; adm_regno) echo "отклонена заявка" ;; adm_regmode|adm_regtoggle) echo "изменена регистрация" ;;
    adm_regweb) echo "переключена регистрация на сайте" ;; adm_winter) echo "переключён зимний режим" ;; adm_regquota) echo "изменён размер нового ящика" ;;
    adm_news:sched) echo "запланирована новость" ;; adm_news:unsched) echo "отменена запланированная новость" ;; adm_news:add) echo "опубликована новость" ;; adm_news:edit) echo "изменена новость" ;; adm_news:del) echo "удалена новость" ;; adm_news:*) echo "новость: ${1#adm_news:}" ;; adm_invadd) echo "создано приглашение" ;; adm_invdel) echo "удалено приглашение" ;;
    adm_linkme) echo "привязан свой ящик" ;; adm_unlink) echo "отвязан пользователь MAX" ;; adm_userdel) echo "удалён пользователь MAX вместе с ящиками" ;; adm_job) echo "запущена задача" ;;
    adm_bot) echo "действие в боте" ;; adm_restart) echo "перезапущен контейнер" ;; adm_shared) echo "изменён общий ящик" ;; adm_sigtpl) echo "изменён шаблон подписи" ;; adm_monitor) echo "настроен сторож" ;; adm_status) echo "изменена страница состояния" ;; adm_domq) echo "изменены размеры ящиков домена" ;; adm_queue:retry) echo "повторена отправка из очереди" ;; adm_queue:del) echo "убрано письмо из очереди" ;;
    adm_mua*) echo "указана почтовая программа" ;;
    adm_ips:unban) echo "разблокирован IP" ;; adm_ips:block) echo "заблокирован IP" ;; adm_ips:allow) echo "добавлен свой IP" ;; adm_ips:unallow) echo "убран свой IP" ;;
    adm_restore:start) echo "восстановлен ящик из бэкапа" ;; adm_bulk:del) echo "удалены ящики списком" ;; adm_bulk:msg) echo "отправлено письмо ящикам" ;; adm_bulk:import) echo "созданы ящики из CSV" ;;
    adm_dadm:set) echo "назначен помощник" ;; adm_dadm:del) echo "снят помощник" ;; adm_tpl:save) echo "сохранён шаблон ящика" ;; adm_tpl:del) echo "удалён шаблон ящика" ;;
    adm_brand:set) echo "изменён бренд: название, логотип, цвет" ;; adm_brand:reset) echo "возвращён обычный вид почты" ;;
    adm_bimi:set) echo "загружен логотип домена" ;; adm_bimi:del) echo "убран логотип домена" ;;
    adm_dkim:new) echo "подготовлены новые ключи DKIM" ;; adm_dkim:activate) echo "подпись DKIM переключена на новые ключи" ;; adm_dkim:cancel) echo "отменена смена ключей DKIM" ;; adm_av:on) echo "включён антивирус" ;; adm_av:off) echo "выключен антивирус" ;;
    *) echo "${1#adm_}" ;;
  esac
}

JQ_WEBH='def webh: (.args | if type == "object" then . else {} end) as $a
  | def s: tostring | gsub("[\\r\\n\u001f]"; " ");
    [(.uid // "" | s), (.name // "" | s), (.action // "me" | s), (.pre // "" | s), (.ip // "" | s | sub("^::ffff:"; "")),
     (.wbox // "" | s | ascii_downcase), (.iat // 0 | tonumber? // 0 | floor | tostring), ($a.acc // "" | s | ascii_downcase), ($a | tojson)];'
web_api() { # ЗАПРОС [ПОЛЯ]
  local q="$1" uid nm act args role=none box out rc=0 a np x
  # Все поля запроса — одним вызовом jq (раньше их было десять на каждый запрос). Из пачки они приходят
  # уже разобранными — вторым аргументом, через \x1f
  local -a H=()
  if [[ -n "${2:-}" ]]; then IFS=$'\x1f' read -r -a H <<<"$2"
  else mapfile -t H < <(jq -r "$JQ_WEBH"'webh[]' <<<"$q"); fi
  uid="${H[0]:-}"; nm="${H[1]:-}"; act="${H[2]:-}"; args="${H[8]:-{\}}"
  # Несколько читающих запросов одним (первый экран): каждый — как отдельный, параллельно
  if [[ "$act" == multi ]]; then
    local mt i n sub
    local -a ML=()
    mt=$(mktemp -d) || { werr "Нет места на сервере"; return; }
    # Строки по три: действие, готовый запрос, его поля
    mapfile -t ML < <(jq -r "$JQ_WEBH"'(.args.list // [] | if type == "array" then .[:6] else [] end)[] as $x
      | ($x | if type == "object" then . else {} end) as $x | ($x.action // "" | tostring | gsub("[\\r\\n]"; " ")),
        (del(.pre) | .action = ($x.action // "" | tostring) | .args = ($x.args // {}) | tojson, (webh | join("\u001f")))' <<<"$q")
    n=$(( ${#ML[@]} / 3 ))
    # Номер ящика человека узнаём один раз — его возьмут все запросы пачки
    a="${H[5]:-}"; [[ -n "$a" ]] || a=$(mu_addr "$uid" 2>/dev/null); [[ -z "$a" ]] || mb_resolve "$a" >/dev/null 2>&1 || true
    for (( i = 0; i < n; i++ )); do
      a="${ML[i * 3]}"; sub="${ML[i * 3 + 1]}"; x="${ML[i * 3 + 2]}"
      if [[ -n "$a" && "$a" != multi && "$WEB_RO" == *" $a "* && "$a" != pre:* ]]; then
        ( web_api "$sub" "$x" ) >"$mt/$i" &
      else
        werr "Неизвестное действие" >"$mt/$i"
      fi
    done
    wait
    # Ответы целые — складываем одним проходом; испорченный среди них — проверяем каждый
    local -a MF=(); for (( i = 0; i < n; i++ )); do MF+=("$mt/$i"); done
    if (( n == 0 )); then echo '{"res":[]}'
    elif ! jq -cs --argjson n "$n" 'if length == $n and all(.[]; type == "object") then {res: .} else error("не все") end' "${MF[@]}" 2>/dev/null; then
      for sub in "${MF[@]}"; do out=$(jq -c 'if type == "object" then . else error("нет") end' "$sub" 2>/dev/null) && [[ -n "$out" && "$out" != *$'\n'* ]] || out='{"error":"Сервер не смог выполнить запрос — попробуйте ещё раз"}'
        printf '%s\n' "$out"; done | jq -cs '{res: .}'
    fi
    rm -rf "$mt"; return
  fi
  # До входа: сайт без MAX
  if [[ -n "${H[3]:-}" ]]; then
    printf '%s pre %s\n' "$(date -Is)" "${H[3]}" >&2
    web_pre "${H[3]}" "$(jq -r '.ip // ""' <<<"$q")" "$args"; return
  fi
  # Вход на сайте паролем ящика: действует, пока пароль не сменили
  local wbox wiat WEB_WBOX="" WEB_RIP=""
  WEB_RIP="${H[4]:-}"; [[ "$WEB_RIP" =~ ^[0-9A-Fa-f:.]{2,45}$ ]] || WEB_RIP=""
  wbox="${H[5]:-}"; wiat="${H[6]:-0}"
  if [[ -n "$wbox" ]]; then
    valid_email "$wbox" && [[ -n "$(mb_resolve "$wbox")" ]] || { werr auth; return; }
    web_sess_ok "$wbox" "$wiat" || { werr auth; return; }
    WEB_WBOX="$wbox"
    uid="w$(printf '%s' "$wbox" | md5sum | cut -c1-12)"
    # Ящик, который администратор привязал к себе в MAX («Это мой ящик»): по его паролю — та же
    # учётная запись, с панелью сервера
    x=$(mu_line_addr "$wbox" 2>/dev/null | cut -f1)
    if [[ "$x" =~ ^[0-9]+$ && " $MAX_ADMINS " == *" $x "* ]]; then uid="$x"; role="admin"; fi
    [[ -n "$nm" ]] || nm=$(mu_line_addr "$wbox" 2>/dev/null | cut -f4 | sed 's/^-$//')
  fi
  [[ "$uid" =~ ^[0-9]+$ || -n "$wbox" ]] || { werr auth; return; }
  [[ -z "$wbox" && " $MAX_ADMINS " == *" $uid "* ]] && role="admin"
  # Вход администратора на сайте через MAX — тоже не дольше суток (в самом MAX сессия своя, без iat)
  if [[ -z "$wbox" && "$role" == admin ]]; then
    (( wiat == 0 || $(date +%s) - wiat <= ADM_WEB_TTL )) || { werr auth; return; }
  fi
  if [[ -n "$wbox" ]]; then box="$wbox"; else box=$(mu_addr "$uid" 2>/dev/null || true); fi
  [[ -z "$box" ]] || mb_resolve "$box" >/dev/null 2>&1 || true   # дальше — из памяти, без поиска в файле
  if [[ -n "$box" && -z "$(mb_resolve "$box")" ]]; then box=""; fi
  [[ "$role" == "none" && -n "$box" ]] && role=user
  # Помощник администратора: ящики своих доменов
  local WEB_DOMS=""
  if [[ "$role" == user ]]; then WEB_DOMS=$(dadm_doms "$box"); [[ -z "$WEB_DOMS" ]] || role=dadmin; fi
  # Чьи новости и отметки в них — всегда основного ящика, даже если открыт привязанный
  local own="$box" nwho; nwho="${box:-$uid}"; nwho="${nwho,,}"
  # Общий ящик (info@, sales@): письма читает и разбирает любой участник
  x="${H[7]:-}"
  if [[ -n "$x" && -n "$box" && "$x" != "${box,,}" ]]; then
    # Сводка ящика («Мой ящик» в переключателе) — только для своих привязанных, не для общих
    if [[ "$act" =~ ^(mymails|mymatts|mymail|mymailact|mybulk|myfolders|myfolder|myatt|mysend|mydraft)$ ]] && { sh_is_member "$box" "$x" || bl_is "$box" "$x"; }; then :
    elif [[ "$act" =~ ^(my|my_more|myspace|myclean)$ ]] && bl_is "$box" "$x"; then :
    else werr "Нет доступа к ящику $x"; return; fi
    box="$x"
  fi
  printf '%s %s %s %s\n' "$(date -Is)" "$uid" "$role" "$act" >&2
  # Администратор потребовал новый пароль: вошедший на сайт может только сменить его
  if [[ -n "$wbox" && "$role" != admin && ! "$act" =~ ^(me|mypass|mywebout)$ ]] && pass_must "$wbox"; then werr "Сначала смените пароль"; return; fi
  # Изменяющее действие — кэш этого ящика (и ящика входа) больше не верен
  if [[ "$WEB_RO" != *" $act "* && "$act" != newsact ]]; then
    wc_drop "$box"; [[ -z "$wbox" ]] || wc_drop "$wbox"
    # Администратор меняет чужие ящики и общие ящики — весь кэш
    [[ "$act" != adm_* ]] || rm -rf "${WCACHE:?}" 2>/dev/null || true
  fi
  [[ -z "$nm" ]] || [[ -n "$(bot_people_name "$uid")" ]] || [[ "$role" != "admin" ]] || bot_people_set "$uid" admin "$nm"
  [[ -n "$nm" ]] || nm=$(bot_people_name "$uid")
  [[ -n "$nm" ]] || nm=$(mu_line "$uid" 2>/dev/null | cut -f4 | sed 's/^-$//')
  case "$act" in
    me)
      [[ -z "$box" ]] || seen_mark "$box" "$(if [[ -n "$wbox" ]]; then echo web; else echo app; fi)" 2>/dev/null || true
      local ncu=""
      wm_ready_c && ncu="https://$NC_DOMAIN"
      local mrq=0
      [[ "$role" == "admin" ]] && mrq=$(req_count)
      local mun=0 mid mdn="" mdk=0
      if [[ -n "$box" ]] && mid=$(mb_resolve "$box") && [[ -n "$mid" ]]; then
        out=$(rd_call <<<"{\"op\":\"me\",\"id\":\"$mid\"}") || out=$(jm "[[\"Mailbox/get\",{\"accountId\":\"$mid\",\"properties\":[\"role\",\"unreadEmails\"]},\"0\"],[\"x:Account/get\",{\"ids\":[\"$mid\"]},\"1\"]]" 2>/dev/null \
          | jq -r '.methodResponses as $m | ([$m[0][1].list[] | select(.role == "inbox") | .unreadEmails][0] // 0),
              ($m[1][1].list[0] | select(type == "object" and has("name")) | .description // "" | gsub("[\\r\\n]"; " ")), "."' 2>/dev/null) || out=""
        # Строки: непрочитанные, имя ящика (может быть пустым), точка. Учётной записи в ответе нет — имя спросим отдельно
        mun="${out%%$'\n'*}"; if [[ "$out" == *$'\n'*$'\n.' ]]; then mdk=1; mdn="${out#*$'\n'}"; mdn="${mdn%$'\n.'}"; fi
      fi
      local onb="" prof='null' ph mf=""
      grep -qxF -- "$uid" "$BASE_DIR/onboarded" 2>/dev/null && onb=1
      if [[ -n "$box" ]]; then
        # Фото из MAX: скачиваем в фоне (замок обработчика ребёнку не нужен)
        ph=""; [[ "$q" != *'"photo"'* ]] || ph=$(jq -r '.photo // ""' <<<"$q")
        [[ -z "$ph" || -n "$wbox" ]] || ( exec 7>&-; prof_photo "$box" "$ph" ) >/dev/null 2>&1 &
        prof=$(prof_json "$box" "$( if (( mdk )); then printf '%s' "$mdn"; else prof_dn "$box"; fi )")
      elif [[ "$role" == "admin" && -z "$wbox" ]]; then
        # Администратор без ящика: фото из MAX хранится под его uid — для бокового меню
        ph=""; [[ "$q" != *'"photo"'* ]] || ph=$(jq -r '.photo // ""' <<<"$q")
        [[ -z "$ph" ]] || ( exec 7>&-; prof_photo "max:$uid" "$ph" ) >/dev/null 2>&1 &
        mf=$(prof_f "max:$uid" 8)
        [[ -n "$mf" && -s "$AV_DIR/$mf" ]] || mf=""
      fi
      jq -cn --arg wn "$(winter_get)" --argjson pf "$prof" --arg r "$role" --arg n "$nm" --arg h "$MAIL_HOSTNAME" --arg v "$JS_VERSION" --arg b "$box" --arg nc "$ncu" --arg wm "${WEBMAIL:-nextcloud}" --argjson rq "${mrq:-0}" --arg un "${mun:-0}" --arg w "${wbox:+1}" --arg ob "$onb" --arg mf "$mf" --arg dd "$WEB_DOMS" --argjson mt "$(maint_json 2>/dev/null || echo null)" --arg pm "$( [[ -n "$box" ]] && pass_must "$box" && echo 1)" --arg md "$(mail_domains | tr '\n' ' ')" \
        --argjson phs "$( [[ -n "$box" ]] && prof_photos || echo '{}')" \
        '{role: $r, wint: $wn, name: $n, host: $h, version: $v, box: $b, nc: $nc, wm: (if $wm == "roundcube" then "rc" else "nc" end), requests: $rq, unread: ($un | tonumber? // 0), web: ($w == "1"), onb: ($ob == "1"), prof: $pf, phs: $phs, mph: (if $mf == "" then "" else "av/" + $mf end), doms: ($dd | split(" ") | map(select(length > 0))), mdoms: ($md | split(" ") | map(select(length > 0))), mt: $mt, pmust: ($pm == "1")}'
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
  # Просмотр «как пользователь»: администратор смотрит профиль чужого ящика (только чтение)
  if [[ "$role" == admin && "$act" =~ ^(myprof|mystats)$ ]] && jq -e '(.addr // "") != ""' >/dev/null 2>&1 <<<"$args"; then
    a=$(jq -r '.addr | ascii_downcase' <<<"$args")
    valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
    web_profile "$act" "$a" "" "" '{}'; return
  fi
  if [[ -n "$wbox" && "$act" =~ ^(mywatch|mywprefs)$ ]]; then werr "Уведомления приходят в MAX — войдите через MAX, чтобы их включить"; return; fi
  case "$act" in
    dash|boxes|box|box_more|adm_qr|adm_pass|adm_send|adm_job|adm_jobst|adm_webhost|adm_boxadd|adm_users|adm_regok|adm_regno|adm_regquota|adm_regtoggle|adm_regmode|adm_regweb|adm_winter|adm_news|adm_invadd|adm_linkme|adm_invdel|adm_unlink|adm_userdel|adm_health|adm_events|adm_report|adm_mb|adm_bot|adm_botwait|adm_restart|adm_shared|adm_sigtpl|adm_monitor|adm_status|adm_domq|adm_domdns|adm_dkim|adm_av|adm_queue|adm_trace|adm_ips|adm_restore|adm_logins|adm_mua|adm_whatsnew|adm_stats|adm_slow|adm_bulk|adm_audit|adm_notif|adm_dadm|adm_tpl|adm_net|adm_sendlog|adm_bimi|adm_brand)
      [[ "$role" == "admin" ]] || dadm_ok "$act" "$args" || { werr "Только для администратора"; return; } ;;
    my|my_more|myconn|mypass|myapp|myvac|myfwd|mywatch|mysig|profile|mymails|mymatts|mymail|mymailact|myfolders|myclean|myappdel|mynotme|myask|mychat|myonb|mywprefs|myqr|myquotareq|mysend|mydraft|myrules|myrule|mybulk|mysnooze|myfpref|mybook|mysubs|myspace|myatt|myfolder|mylogoutall|my2fa|mywebsess|mywebout|mywebkill|mylogmap|myshared|mylinks|myboxes|mylc|mysigtpl|mywelcome|mycontacts|mysched|myschedx|myimport|myprof|myprofset|myname|myrec|myphoto|mystats) [[ -n "$box" ]] || { werr "Ящик не привязан"; return; } ;;
    news|newsact) ;;
    *) werr "Неизвестное действие"; return ;;
  esac
  case "$act" in
    dash) web_dash ;;
    news) news_feed "$nwho" "$own" | jq -c '{news: .}' ;;
    newsact) web_newsact "$nwho" "$own" "$args" ;;
    adm_news) web_news "$args" "$(if [[ -n "$wbox" ]]; then echo "b:$wbox"; else echo "$uid"; fi)" ;;
    boxes) if [[ "$role" == dadmin ]]; then web_boxes | dadm_filter; else web_boxes; fi ;;
    adm_queue) web_queue "$args" ;;
    adm_trace) web_trace "$args" ;;
    adm_sendlog) web_sendlog "$args" ;;
    adm_ips) web_ips "$args" ;;
    adm_net) web_net "$args" ;;
    adm_restore) web_restore "$args" ;;
    adm_logins) web_logins "$args" ;;
    adm_mua) web_mua "$args" ;;
    adm_whatsnew) web_whatsnew ;;
    adm_stats) web_stats "$args" ;;
    adm_slow) web_slow ;;
    adm_bulk) WEB_SELF="$box" web_admbulk "$args" ;;
    adm_audit) web_audit "$args" ;;
    adm_notif) web_notif "$args" "$uid" ;;
    adm_dadm) web_dadm "$args" ;;
    adm_tpl) web_tpl "$args" ;;
    box)
      a=$(jq -r '.addr // ""' <<<"$args"); a="${a,,}"
      valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
      jq -cn --argjson b "$(web_box "$a" full)" '{box: $b}' ;;
    my) jq -cn --argjson b "$(web_box "$box")" --argjson wp "$(wp_json "$uid")" --argjson ask "$(ask_unread "$uid")" --argjson nw "$(news_feed "$nwho" "$own" top)" '{box: ($b + {wp: $wp, ask: $ask, news: $nw.n, newsun: $nw.un})}' ;;
    mymails)
      web_mails_rd "$box" "$args" && return
      a=$(jq -r '.pos // 0 | tonumber? // 0 | floor | if . < 0 then 0 else . end' <<<"$args")
      web_mails "$box" "$a" "$(jq -r '.box // ""' <<<"$args")" "$(jq -r '.q // "" | tostring | gsub("[[:cntrl:]]"; " ") | .[0:100]' <<<"$args")" "$(jq -c '.f // {} | if type == "object" then . else {} end' <<<"$args")" ;;
    mymatts) web_mail_atts "$box" "$args" ;;
    mymail) web_mail "$box" "$(jq -r '.id // ""' <<<"$args")" ;;
    mymailact)
      a=$(jq -r '.op // ""' <<<"$args")
      [[ "$a" =~ ^(unread|read|flag|unflag|spam|notspam|restore|del|move)$ ]] || { werr "Неизвестное действие"; return; }
      out=$(mb_mail_act "$box" "$(jq -r '.id // ""' <<<"$args")" "$a" "$(jq -r '.to // ""' <<<"$args")" 2>&1) || { werr "$(bot_out 1 <<<"$out" | sed 's/^[[:space:]]*✖[[:space:]]*//; s/[[:space:]]*$//')"; return; }
      jq -cn --arg m "$out" --arg op "$a" '{ok: true, message: $m, gone: ($op | IN("spam", "notspam", "restore", "del", "move"))}' ;;
    myfolders) wc_get "$box" folders 15 || web_folders "$box" | wc_put "$box" folders ;;
    myclean)
      a=$(jq -r '.role // ""' <<<"$args")
      [[ "$a" == trash || "$a" == junk ]] || { werr "Очистить можно корзину или спам"; return; }
      out=$(mb_clean "$box" "$a" 2>&1) || { werr "$(bot_out 1 <<<"$out" | sed 's/^[[:space:]]*✖[[:space:]]*//; s/[[:space:]]*$//')"; return; }
      jq -cn --arg n "$out" '{ok: true, n: ($n | tonumber? // 0)}' ;;
    mysend)
      local sf="$BASE_DIR/send-$uid" now
      now=$(date +%s)
      if [[ -r "$sf" ]] && (( $(awk -v t=$(( now - 3600 )) '$1 > t' "$sf" | wc -l) >= 40 )); then werr "Слишком много писем за час — подождите немного"; return; fi
      MS_NAME="$nm" MS_UID="$uid" MS_OWN="$(jq -r 'if (.wbox // "") != "" then "b:" + (.wbox | ascii_downcase) else (.uid // "" | tostring) end' <<<"$q")" \
        mb_mail_send "$box" "$args" || { werr "$MS_ERR"; return; }
      # Письмо из черновика: черновик больше не нужен
      a=$(jq -r '.did // ""' <<<"$args"); [[ -z "$a" ]] || draft_drop "$(mb_resolve "$box")" "$a"
      # Файлы с устройства ушли с письмом — с сервера их можно убрать
      while read -r a; do [[ "$a" =~ ^[a-f0-9]{32}$ ]] && rm -f "$HOOK_DIR/up/$a" "$HOOK_DIR/up/$a.meta"; done < <(jq -r '.up // [] | .[]?.f // empty' <<<"$args")
      { [[ -r "$sf" ]] && awk -v t=$(( now - 3600 )) '$1 > t' "$sf"; echo "$now"; } >"$sf.tmp" && mv -f "$sf.tmp" "$sf"
      if [[ -n "$MS_SCHED" ]]; then jq -cn --arg i "$MS_SCHED" --argjson at "$(jq -r '.at | floor' <<<"$args")" '{ok: true, sched: $i, at: $at}'
      else jq -cn '{ok: true, message: "Письмо отправлено"}'; fi ;;
    mydraft) MS_OWN="$(jq -r 'if (.wbox // "") != "" then "b:" + (.wbox | ascii_downcase) else (.uid // "" | tostring) end' <<<"$q")" web_draft "$box" "$args" ;;
    myrules) web_rules "$box" ;;
    mybulk) web_bulk "$box" "$args" ;;
    mysnooze) web_snooze "$box" "$args" ;;
    myfpref) web_fpref "$box" "$args" ;;
    mybook) web_book "$box" "$args" ;;
    mysubs) web_subs "$box" ;;
    myspace) web_myspace "$box" ;;
    my2fa|mywebsess|mywebout|mywebkill) web_secure "$act" "$box" "$args" ;;
    mylc)
      if [[ "$(jq -r '.op // "list"' <<<"$args")" == list ]]; then jq -cn --argjson l "$(lc_pending "$box")" '{list: $l}'
      else lc_answer "$(jq -r '.c // "" | tostring' <<<"$args")" "$(jq -r '.op | tostring' <<<"$args")" "$box" "$(jq -r '.ip // ""' <<<"$q")"; fi ;;
    myboxes) web_myboxes "$box" "$role" ;;
    mylogmap) wc_get "$box" logmap 600 || web_logmap "$box" | wc_put "$box" logmap ;;
    mylinks) web_links "$box" "$args" "$(jq -r 'if (.wbox // "") != "" then "b:" + (.wbox | ascii_downcase) else (.uid // "" | tostring) end' <<<"$q")" "$role" ;;
    myshared) wc_get "$box" shared 60 || jq -cn --argjson l "$(jq -cn --argjson s "$(sh_member_of "$box")" --argjson o "$(bl_json "$box")" '$o + $s')" --argjson al "$(mb_alias_addrs "$(mb_resolve "$box")" | jq -R . | jq -sc .)" '{list: $l, al: $al}' | wc_put "$box" shared ;;
    myrule) web_rule "$box" "$args" ;;
    mycontacts)
      mb_contacts "$box" 2>/dev/null || jq -cn '{list: [], sig: ""}' ;;
    mysched)
      jq -cn --argjson l "$(sched_list "$box")" '{list: $l}' ;;
    myschedx)
      local sx sl
      sx=$(jq -r '.id // ""' <<<"$args"); [[ "$sx" =~ ^[0-9a-f]{1,16}$ ]] || { werr "Нет такого письма"; return; }
      sl=$(sched_take "$sx" "${box,,}") || { werr "Письмо уже отправлено или отменено"; return; }
      if [[ "$(jq -r '.op // ""' <<<"$args")" == now ]]; then
        local src=0; sched_send "$sl" || src=$?
        if (( src == 2 )); then sched_add "$sl"; werr "Почтовый сервер не ответил — письмо уйдёт по расписанию"; return; fi
        (( src == 0 )) || { werr "Не отправилось: $MS_ERR"; return; }
        jq -cn '{ok: true, message: "Письмо отправлено"}'
      else
        jq -cn '{ok: true, message: "Отправка отменена — письмо осталось в «Черновиках»"}'
      fi ;;
    myimport)
      if [[ "$(jq -r '.op // "status"' <<<"$args")" == start ]]; then
        local mf="$BASE_DIR/import-$uid"
        if [[ -r "$mf" ]] && (( $(awk -v t=$(( $(date +%s) - 3600 )) '$1 > t' "$mf" | wc -l) >= 5 )); then werr "Слишком много попыток — подождите час"; return; fi
        echo "$(date +%s)" >>"$mf"
        migrate_web_start "$box" "$uid" "$args" || { werr "$MS_ERR"; return; }
        sleep 1
      fi
      jq -cn --argjson s "$(migrate_web_status "$box")" '{imp: $s}' ;;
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
      [[ "$a" =~ ^(add|ren|del|read|clear|info|back|auto)$ ]] || { werr "Неизвестное действие"; return; }
      if [[ "$a" == info ]]; then web_folder_info "$box" "$(jq -r '.id // ""' <<<"$args")"; return; fi
      if [[ "$a" == back ]]; then web_folder_back "$box" "$args"; return; fi
      if [[ "$a" == auto ]]; then
        x=$(jq -r '.days // 0 | tonumber? // 0 | floor' <<<"$args")
        [[ "$x" =~ ^(0|7|14|30|60|90)$ ]] || { werr "Выберите 7, 14, 30, 60 или 90 дней"; return; }
        ac_set "$box" "$x"
        jq -cn --argjson d "$x" '{ok: true, auto: $d, message: (if $d > 0 then "Письма старше \($d) дн. в «Корзине» и «Спаме» будут удаляться сами" else "Автоочистка выключена" end)}'
        return
      fi
      if [[ "$a" == read || "$a" == clear ]]; then web_folder_bulk "$box" "$a" "$(jq -r '.id // ""' <<<"$args")"; return; fi
      if [[ "$a" == add && -n "$(jq -r '.parent // ""' <<<"$args")" ]]; then web_subfolder "$box" "$(jq -r '.parent' <<<"$args")" "$(jq -r '.name // ""' <<<"$args")"; return; fi
      mb_folder "$box" "$a" "$(jq -r '.id // ""' <<<"$args")" "$(jq -r '.name // ""' <<<"$args")" || { werr "$MS_ERR"; return; }
      jq -cn --arg op "$a" '{ok: true, message: ({add: "Папка создана", ren: "Папка переименована", del: "Папка удалена"}[$op])}' ;;
    mylogoutall)
      local aid apps
      aid=$(mb_resolve "$box")
      np=$(gen_password)
      out=$(MB_PASSWORD="$np" mb_passwd "$box" 2>&1) || { werr "Пароль не изменён: $(bot_out 2 <<<"$out" | tr '\n' ' ')"; return; }
      apps=$(jm "$(jq -cn --arg i "$aid" '[["x:AppPassword/query", {accountId: $i}, "0"]]')" 2>/dev/null | jq -c '.methodResponses[0][1].ids // []') || apps='[]'
      [[ "$apps" == "[]" ]] || jm "$(jq -cn --arg i "$aid" --argjson l "$apps" '[["x:AppPassword/set", {accountId: $i, destroy: $l}, "0"]]')" >/dev/null 2>&1 || true
      jq -cn --arg p "$np" --argjson n "$(jq 'length' <<<"$apps")" --arg b "$box" --arg w "$WEB_WBOX" '{ok: true, password: $p, apps: $n} + (if $w == $b then {wl: {b: $b}} else {} end)' ;;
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
    myonb)
      grep -qxF -- "$uid" "$BASE_DIR/onboarded" 2>/dev/null || echo "$uid" >>"$BASE_DIR/onboarded"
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
      local wsd="" wpp=""
      IFS=$'\x1f' read -r _ _ _ _ wsd wpp _ < <(tsv_get "$WP_FILE" 1 "$uid" 2>/dev/null | tr '\t' '\037'; echo) || true
      wsd=$(jq -r --arg o "$wsd" 'if has("sd") then (if .sd then "1" else "0" end) else $o end' <<<"$args")
      # Только письма от людей: без рассылок и автоматических писем (List-Unsubscribe, List-Id, Precedence)
      wpp=$(jq -r --arg o "$wpp" 'if has("ppl") then (if .ppl then "1" else "0" end) else $o end' <<<"$args")
      tsv_set "$WP_FILE" "$uid"$'\t'"$wq"$'\t'"$wp"$'\t'"$wf"$'\t'"$wsd"$'\t'"$wpp"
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
    my_more) web_box_more "$box" own ;;
    myconn) web_myconn "$box" "$args" ;;
    box_more)
      a=$(jq -r '.addr // ""' <<<"$args"); a="${a,,}"
      valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
      web_box_more "$a" | jq -c --argjson m "$(mua_load "$a" 2>/dev/null || echo '{}')" --arg a "${a,,}" 'if type == "object" and (has("error") | not) then .mua = ($m[$a] // {}) else . end' ;;
    adm_qr)
      a=$(jq -r '.text // ""' <<<"$args")
      [[ "$a" =~ ^https://max\.ru/[A-Za-z0-9_]+\?start=[A-Za-z0-9]+$ ]] || { werr "QR-код делается только для ссылок-приглашений"; return; }
      command -v qrencode >/dev/null || { werr "Нет программы qrencode — на сервере: sudo apt install qrencode"; return; }
      jq -cn --arg s "$(qrencode -t SVG -m 1 -l M --rle -o - "$a" 2>/dev/null)" '{svg: $s}' ;;
    adm_pass|mypass)
      a="$box"; [[ "$act" == "adm_pass" ]] && a=$(jq -r '.addr // ""' <<<"$args")
      a="${a,,}"; valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
      # Свой пароль (те же правила, что при регистрации) или случайный
      np=$(jq -r '.pass // "" | if type == "string" then . else "" end' <<<"$args")
      if [[ -n "$np" ]]; then
        (( ${#np} >= 10 && ${#np} <= 100 )) || { werr "Пароль — от 10 до 100 символов"; return; }
        [[ "${np,,}" != *"${a%%@*}"* ]] || { werr "Пароль не должен содержать имя ящика"; return; }
        [[ "$np" != *[[:cntrl:]]* ]] || { werr "В пароле есть недопустимые символы"; return; }
        ! pass_pwned "$np" >/dev/null || { werr "Этот пароль есть в базах утечек — его подбирают первым. Придумайте другой"; return; }
        if [[ "$act" == mypass ]] && pass_must "$a" && mb_pass_ok "$a" "$np"; then werr "Это прежний пароль — придумайте новый"; return; fi
      else np=$(gen_password); fi
      # Временный пароль от администратора требование сменить его не снимает
      x=0; [[ "$act" != adm_pass ]] || ! pass_must "$a" || x=1
      out=$(MB_PASSWORD="$np" mb_passwd "$a" 2>&1) || { werr "Пароль не изменён: $(bot_out 3 <<<"$out" | tr '\n' ' ')"; return; }
      (( x == 0 )) || pass_must_set "$a" 1
      jq -cn --arg p "$np" '{ok: true, password: $p}' ;;
    adm_send)
      a=$(jq -r '.addr // ""' <<<"$args"); a="${a,,}"
      valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
      out=$(mb_send "$a" "$(jq -r 'if .on then "on" else "off" end' <<<"$args")" 2>&1) || { werr "$(bot_out 3 <<<"$out" | tr '\n' ' ')"; return; }
      jq -cn '{ok: true}' ;;
    adm_jobst) jq -cn --argjson j "$(web_jobst)" '{job: $j}' ;;
    adm_restart)
      # Только свои контейнеры JS Mail: чужие контейнеры на сервере панель не трогает
      a=$(jq -r '.cont // "" | tostring' <<<"$args")
      jsm_own_cont "$a" && [[ "$a" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]*$ ]] || { werr "Этот контейнер не относится к JS Mail — перезапустите его сами"; return; }
      rc=0; jsm_restart_cont "$a" || rc=$?
      case "$rc" in
        0) jq -cn --arg n "$a" '{ok: true, message: "Контейнер \($n) запущен"}' ;;
        3) werr "Контейнера $a нет на сервере" ;;
        *) werr "Контейнер $a не запустился — посмотрите журнал: docker logs $a" ;;
      esac ;;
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
      out=$(MB_PASSWORD="$np" MB_QUOTA_GB="$bq" MB_UNALIAS="$(jq -r 'if .unalias then 1 else 0 end' <<<"$args")" ASSUME_YES=1 mb_add "$bl@$bd" "$bn" </dev/null 2>&1) || { werr "$(bot_out 2 <<<"$out" | sed 's/^[[:space:]]*[✖✔›]*[[:space:]]*//' | tr '\n' ' ' | sed 's/ *$//')"; return; }
      # Шаблон отдела: подпись и общие ящики
      x=$(jq -r '.tpl // "" | tostring' <<<"$args"); [[ ! "$x" =~ ^[0-9a-f]{8}$ ]] || tpl_apply "$x" "$bl@$bd" >/dev/null 2>&1 || true
      # «Это мой ящик»: сразу привязать к профилю администратора
      x=""
      if [[ "$(jq -r '.mine // false' <<<"$args")" == true && -n "$box" && "$bl@$bd" != "${box,,}" ]] && (( $(bl_list "$box" | wc -l) < 5 )); then bl_set "$box" "$bl@$bd" add; x="${box,,}"; fi
      jq -cn --arg a "$bl@$bd" --arg p "$np" --arg x "$x" '{ok: true, addr: $a, password: $p, lnk: $x}' ;;
    adm_job)
      a=$(jq -r '.job // ""' <<<"$args")
      if job_busy; then werr "Уже выполняется другая операция — дождитесь её окончания"; return; fi
      case "$a" in
        wmrc|wmnc)
          web_typed_ok "$a" "" "$(jq -r '.typed // ""' <<<"$args")" || { werr "Для подтверждения впишите: $(web_typed_word "$a" "")"; return; }
          if [[ "$a" == wmrc ]] && wm_rc && [[ -f "$RC_DIR/compose.yaml" ]]; then werr "Веб-почта уже Roundcube"; return; fi
          if [[ "$a" == wmnc ]] && ! wm_rc && [[ -f "$AIO_DIR/compose.yaml" ]]; then werr "Веб-почта уже Nextcloud"; return; fi
          container_running npm && npm_authenticate || { werr "$(npm_auth_hint)"; return; }
          jq -cn --arg a "$a" --arg t "$(date +%s)" '{act: $a, t0: ($t | tonumber), state: "queued"}' >"$BASE_DIR/job-state" 2>/dev/null || true
          : >"$BASE_DIR/job-step" 2>/dev/null || true
          bot_spawn "$MAX_CHAT_ID" "$a"
          jq -cn --arg a "$a" '{message: (if $a == "wmrc" then "Перехожу на Roundcube — итог придёт и в MAX" else "Перехожу на Nextcloud — итог придёт и в MAX" end), track: true}' ;;
        selfrollback)
          [[ -s "$SELF_PATH.bak" ]] || { werr "Прежней версии нет"; return; }
          jq -cn --arg t "$(date +%s)" '{act: "selfrollback", t0: ($t | tonumber), state: "queued"}' >"$BASE_DIR/job-state" 2>/dev/null || true
          : >"$BASE_DIR/job-step" 2>/dev/null || true
          bot_spawn "$MAX_CHAT_ID" selfrollback
          jq -cn '{message: "Возвращаю прежнюю версию JS Mail", track: true}' ;;
        update|selfupdate)
          jq -cn --arg a "$a" --arg t "$(date +%s)" '{act: $a, t0: ($t | tonumber), state: "queued"}' >"$BASE_DIR/job-state" 2>/dev/null || true
          : >"$BASE_DIR/job-step" 2>/dev/null || true
          bot_spawn "$MAX_CHAT_ID" "$a"
          jq -cn --arg a "$a" '{message: (if $a == "update" then "Обновление запущено" else "Обновляю JS Mail" end), track: true}' ;;
        osupd)
          jq -cn --arg t "$(date +%s)" '{act: "osupd", t0: ($t | tonumber), state: "queued"}' >"$BASE_DIR/job-state" 2>/dev/null || true
          : >"$BASE_DIR/job-step" 2>/dev/null || true
          bot_spawn "$MAX_CHAT_ID" osupd
          jq -cn '{message: "Обновляю Debian — почта не останавливается", track: true}' ;;
        reboot)
          web_typed_ok reboot "" "$(jq -r '.typed // ""' <<<"$args")" || { werr "Для подтверждения впишите: ПЕРЕЗАГРУЗКА"; return; }
          bot_spawn "$MAX_CHAT_ID" reboot
          jq -cn '{message: "Сервер перезагружается — вернётся через 1–3 минуты"}' ;;
        health)   bot_spawn "$MAX_CHAT_ID" health; jq -cn '{message: "Проверка запущена — итог придёт в MAX через минуту"}' ;;
        testsend) bot_spawn "$MAX_CHAT_ID" testsend; jq -cn '{message: "Проверяю доставку в Яндекс, Mail.ru и Gmail — итог придёт в MAX"}' ;;
        sendto)
          local bd
          x=$(jq -r '.to // "" | ascii_downcase' <<<"$args"); bd=$(jq -r '.dom // "" | ascii_downcase' <<<"$args")
          valid_email "$x" || { werr "Это не похоже на адрес"; return; }
          [[ -z "$bd" || "$bd" == all ]] || is_mail_domain "$bd" || { werr "Нет такого домена"; return; }
          [[ "$bd" == all ]] && bd=""
          bot_spawn "$MAX_CHAT_ID" sendto "$x${bd:+ $bd}"
          jq -cn --arg t "$x" --arg d "$bd" --arg n "$(mail_domains | wc -l)" '{message: ("Отправляю на \($t) " + (if $d != "" then "с \($d)" elif ($n | tonumber) > 1 then "с каждого домена" else "" end) + " — итог придёт в MAX")}' ;;
        testru)   bot_spawn "$MAX_CHAT_ID" testru; jq -cn '{message: "Проверяю Яндекс, Mail.ru и Gmail — итог придёт в MAX"}' ;;
        synccerts) bot_spawn "$MAX_CHAT_ID" synccerts; jq -cn '{message: "Передаю сертификаты в почту — итог придёт в MAX"}' ;;
        backup)   s3_configured || { werr "Бэкапы не настроены"; return; }
                  bot_spawn "$MAX_CHAT_ID" backup; jq -cn '{message: "Бэкап запущен — итог придёт в MAX"}' ;;
        *) werr "Неизвестное действие" ;;
      esac ;;
    adm_users) web_users ;;
    adm_health) web_health ;;
    adm_events) web_events ;;
    adm_report)
      a=$(jq -r '.m // ""' <<<"$args"); [[ -z "$a" || "$a" =~ ^[0-9]{4}-[0-9]{2}$ ]] || { werr "Неверный месяц"; return; }
      [[ -n "$a" ]] || a=$(date -d "$(date +%Y-%m-15) -1 month" +%Y-%m)
      jq -cn --arg t "$(REPORT_TEXT=1 report_month "$a" 2>/dev/null)" --arg m "$a" --arg c "$(date +%Y-%m)" '{text: $t, m: $m, cur: $c}' ;;
    adm_webhost) web_adm_host "$args" ;;
    adm_mb)
      # Администратор привязывает ящик к своему профилю (или отвязывает от чьего-то) — без пароля:
      # он и так может сменить пароль любого ящика
      case "$(jq -r '.op // ""' <<<"$args")" in
        link|unlink)
          a=$(jq -r '.addr // "" | ascii_downcase' <<<"$args")
          valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
          if [[ "$(jq -r '.op' <<<"$args")" == link ]]; then
            [[ -n "$box" ]] || { werr "Сначала нужен свой ящик: «Это мой ящик» в карточке ящика"; return; }
            [[ "$a" != "${box,,}" ]] || { werr "Это ваш основной ящик"; return; }
            [[ -z "$(sh_gid "$a")" ]] || { werr "Это общий ящик — участников добавляют в «Общие ящики»"; return; }
            bl_is "$box" "$a" || (( $(bl_list "$box" | wc -l) < 5 )) || { werr "Привязать можно не больше 5 ящиков"; return; }
            bl_set "$box" "$a" add
            jq -cn --arg a "$a" --arg o "${box,,}" '{ok: true, lnk: $o, message: "\($a) привязан к вашему профилю — переключайтесь в «Почте»"}'
          else
            x=$(awk -F'\t' -v b="$a" '$2 == b {print $1; exit}' "$BOX_LINKS" 2>/dev/null)
            [[ -n "$x" ]] || { werr "Ящик ни к кому не привязан"; return; }
            bl_set "$x" "$a" del
            jq -cn --arg a "$a" --arg o "$x" '{ok: true, lnk: "", message: "\($a) отвязан от \($o)"}'
          fi
          return ;;
      esac
      if [[ "$(jq -r '.op // ""' <<<"$args")" == del && "$(jq -r '.addr // "" | ascii_downcase' <<<"$args")" == "${box,,}" && -n "$box" ]]; then
        werr "Это ваш собственный ящик — его удаляют из консоли: js-mail mailbox del"; return
      fi
      web_mb "$args" ;;
    adm_bot) web_bot "$args" ;;
    adm_shared) web_shared "$args" ;;
    adm_sigtpl) web_sigtpl "$args" ;;
    adm_brand) web_brand "$args" "$(if [[ -n "$wbox" ]]; then echo "b:${wbox,,}"; else echo "$uid"; fi)" ;;
    adm_monitor) web_monitor "$args" ;;
    adm_status) web_status "$args" ;;
    adm_domq) web_domq "$args" ;;
    adm_dkim) web_dkim "$args" ;;
    adm_av) web_av "$args" ;;
    adm_bimi) web_bimi "$args" ;;
    adm_domdns) web_domdns "$args" ;;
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
    adm_winter)
      a=$(jq -r '.mode // ""' <<<"$args")
      case "$a" in
        on|off) printf '%s\n' "$a" >"$BASE_DIR/winter" || { werr "Не удалось сохранить"; return; } ;;
        auto) rm -f "$BASE_DIR/winter" ;;
        *) werr "Неизвестный режим"; return ;;
      esac
      jq -cn --arg w "$(winter_get)" '{ok: true, wint: $w}' ;;
    adm_regmode)
      reg_load; reg_mode_set "$(jq -r '.mode // ""' <<<"$args")" || { werr "Неизвестный режим"; return; }
      jq -cn --arg m "$(reg_mode)" '{ok: true, mode: $m}' ;;
    adm_linkme)
      # «Это мой ящик»: администратор привязывает ящик к своему MAX — открывается почта, панель — по «Админке»
      [[ -z "$wbox" && "$uid" =~ ^[0-9]+$ ]] || { werr "Привязать ящик можно только при входе через MAX"; return; }
      a=$(jq -r '.addr // "" | ascii_downcase' <<<"$args")
      valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
      local lu
      lu=$(mu_line_addr "$a" 2>/dev/null | cut -f1) || lu=""
      [[ -z "$lu" || "$lu" == "$uid" ]] || { werr "Ящик уже привязан к другому человеку в MAX — сначала отвяжите его во вкладке «Люди»"; return; }
      mu_set "$uid" "u$uid" "$a" "${nm:-$(mu_line_addr "$a" 2>/dev/null | cut -f4)}" 0
      notify_info "$(mx_msg "🔗" "Администратор привязал свой ящик" "📮 $(h "$(nolink "$a")") · 👤 $(h "${nm:-$uid}")")" >/dev/null 2>&1 || true
      jq -cn --arg a "$a" '{ok: true, box: $a}' ;;
    adm_invadd)
      # domains — один или несколько: человек сам выберет при регистрации; domain — из старой открытой панели
      a=$(jq -r 'if (.domains | type) == "array" then .domains[:50] | map(strings) | join(",") else .domain // "" end' <<<"$args")
      [[ "${a,,}" != all ]] || a=""
      a=$(inv_doms_in "$a") || { werr "$([[ -n "$a" ]] && echo "Нет такого домена: $a" || echo "Выберите домен")"; return; }
      local ivn ivd
      ivn=$(jq -r '.n // 10 | tonumber? // 10 | floor' <<<"$args"); ivd=$(jq -r '.days // 7 | tonumber? // 7 | floor' <<<"$args")
      (( ivn >= 1 && ivn <= 500 && ivd >= 1 && ivd <= 90 )) || { werr "Человек: 1–500, дней: 1–90"; return; }
      a=$(inv_new "$a" "$ivn" "$ivd")
      jq -cn --arg c "$a" --arg l "$(inv_link "$a")" --arg w "$(web_url)?inv=$a" '{ok: true, code: $c, link: $l, web: $w}' ;;
    adm_invdel)
      a=$(jq -r '.code // ""' <<<"$args")
      [[ "$a" =~ ^j[0-9a-f]{10}$ ]] || { werr "Нет такого приглашения"; return; }
      tsv_del "$INV_FILE" 1 "$a"; jq -cn '{ok: true}' ;;
    adm_unlink)
      a=$(jq -r '.uid // "" | tostring' <<<"$args")
      [[ "$a" =~ ^[0-9]+$ ]] && mu_line "$a" >/dev/null || { werr "Нет такого пользователя"; return; }
      tsv_del "$MU_FILE" 1 "$a"; jq -cn '{ok: true}' ;;
    adm_userdel)
      # Пользователь MAX удаляется вместе со всеми ящиками: основным и привязанными к нему. Подтверждение — вписать адрес
      local ul ub bx nd=0 nf=0 fe=""
      local -a bxs=()
      a=$(jq -r '.uid // "" | tostring' <<<"$args")
      [[ "$a" =~ ^[0-9]+$ ]] && ul=$(mu_line "$a") || { werr "Нет такого пользователя"; return; }
      ub=$(cut -f3 <<<"$ul")
      web_typed_ok userdel "$ub" "$(jq -r '.typed // "" | tostring | gsub("\\s"; "")' <<<"$args")" || { werr "Для подтверждения впишите адрес $ub"; return; }
      mapfile -t bxs < <(printf '%s\n' "$ub"; bl_list "$ub")
      # Сначала проверки, потом удаление: служебный администратор Stalwart и свой ящик не трогаем, и ничего не удаляется наполовину
      for bx in "${bxs[@]}"; do
        [[ -n "$bx" ]] || continue
        [[ "${bx,,}" != "${STALWART_ADMIN_USER,,}" ]] || { werr "Среди ящиков пользователя — служебный администратор Stalwart ($bx), его удалять нельзя. Такого пользователя можно только отвязать"; return; }
        [[ -z "$box" || "${bx,,}" != "${box,,}" ]] || { werr "Это ящик, под которым вы вошли, — удалить его здесь нельзя"; return; }
        [[ -z "$(sh_gid "$bx")" ]] || { werr "$bx — общий ящик: удалите его в разделе «Общие ящики»"; return; }
      done
      for bx in "${bxs[@]}"; do
        [[ -n "$bx" && -n "$(mb_resolve "$bx")" ]] || continue
        if out=$(ASSUME_YES=1 mb_del "$bx" </dev/null 2>&1); then nd=$((nd + 1)); web_epoch_set "$bx" 2>/dev/null || true
        else nf=$((nf + 1)); fe="$bx: $(bot_out 3 <<<"$out" | tr '\n' ' ')"; fi
      done
      (( nf == 0 )) || { werr "Удалено ящиков: $nd, не удалось: $nf ($fe). Пользователь остался — повторите удаление"; return; }
      tsv_del "$MU_FILE" 1 "$a"; bl_forget "$ub" 2>/dev/null || true
      jq -cn --argjson n "$nd" '{ok: true, deleted: $n}' ;;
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
      out=$(sig_save "$box" "$a" "$(jq -r '.logo // "keep"' <<<"$args")") || { werr "$out"; return; }
      jq -cn '{ok: true}' ;;
    mysigtpl) jq -cn --argjson t "$(sig_tpl_for "$box" "$nm")" '{tpl: $t}' ;;
    mywatch)
      a=$(mu_line "$uid" | cut -f5)
      mu_field_set "$uid" 5 "$([[ "$a" == "1" ]] && echo 0 || echo 1)"
      jq -cn '{ok: true}' ;;
    myprof|myprofset|myname|myrec|myphoto|mystats) web_profile "$act" "$box" "$uid" "$nm" "$args" ;;
    profile)
      a=$(profile_link "$box" "$nm") || { werr "Не удалось создать профиль: у ящика уже 5 паролей приложений?"; return; }
      jq -cn --arg u "$a" '{url: $u}' ;;
  esac
}

# Карточка ящика для панели (JSON); full — с полями для администратора
web_box() {
  local a="$1" id acc="" info user="" ul
  local bsf
  id=$(mb_resolve "$a")
  local w="" doms un="" tot="" lts="" lfrom="" pts sigl bi="" shtml=""
  local rb="" cnt=""
  if [[ -n "$id" ]] && rb=$(rd_call <<<"{\"op\":\"box\",\"id\":\"$id\",\"a\":\"$a\",\"rule\":\"$FWD_RULE\"}"); then
    { IFS= read -r acc; IFS= read -r bi; IFS= read -r sigl; IFS= read -r cnt; } <<<"$rb"
  else
    # Счётчики «Входящих» считаются, пока идёт остальное; учётная запись — тем же запросом, что правила и подписи
    exec {bsf}< <(box_stats "$id"; echo)
    info=$(jm "$(jq -cn --arg i "$id" '[["x:MailRule/get", {accountId: $i}, "0"], ["VacationResponse/get", {accountId: $i}, "1"],
        ["x:AppPassword/query", {accountId: $i}, "2"], ["Identity/get", {accountId: $i}, "3"], ["x:Account/get", {ids: [$i]}, "4"]]')" 2>/dev/null || echo '{}')
    { IFS= read -r acc; IFS= read -r shtml; IFS= read -r bi; } < <(jq -r --arg n "$FWD_RULE" --arg a "$a" '(.methodResponses // []) as $m
      | (($m[3][1].list // []) | ([.[] | select(.email == $a)] + .)) as $ids
      | (($m[4][1].list // [])[0] | if type == "object" and has("name") then tojson else "" end),
        ([$ids[].htmlSignature // "" | select(length > 0)][0] // "" | gsub("[\\r\\n]"; " ")),
        ({fw: ([$m[0][1].list[]? | select(.name == $n) | .actions.redirect.addresses | keys[]] | join(", ")),
          vac: ($m[1][1].list[0].isEnabled // false), vt: ($m[1][1].list[0].textBody // "" | sub("\n+$"; "")), n: ($m[2][1].ids | length),
          sig: ([$ids[].textSignature // "" | select(length > 0)][0] // "" | sub("\n+$"; ""))} | tojson)' <<<"$info" 2>/dev/null) || true
    [[ "$bi" == \{* ]] || bi='{}'
    [[ -n "$acc" ]] || acc=$(st_acc_get "$id" || echo '{}')
    sigl=""; [[ "$shtml" != */js-mail-app/sig/* ]] || sigl=$(sig_logo_of "$shtml")
    IFS= read -r cnt <&"$bsf" || true
    exec {bsf}<&-
  fi
  IFS=$'\t' read -r un tot lts lfrom <<<"$cnt" || true
  if ul=$(mu_line_addr "$a"); then user=$(tsv_col 4 "$ul"); w=$(tsv_col 5 "$ul"); fi
  doms=$(st_domains)
  local sf=/dev/null lk=""; [[ ! -r "$SEEN_FILE" ]] || sf="$SEEN_FILE"
  lk=$(tsv_get "$BOX_LINKS" 2 "$a") && lk="${lk%%$'\t'*}"
  pts=$(pass_ts_get "$a")
  jq -cn --argjson gh "$( [[ -n "${2:-}" ]] && boxes_hist_json || echo '{}')" --arg pm "$(pass_must "$a" && echo 1)" --arg pts "${pts:-0}" --arg a "$a" --argjson acc "$acc" --argjson bi "$bi" --arg sigl "$sigl" --arg slim "$(send_limit_box "$a")" --arg slg "$(send_limit)" --argjson tfa "$(totp_on "$a" && echo true || echo false)" \
    --arg u "$user" --arg w "$w" --arg full "${2:-}" --arg dt "$doms" --arg lk "$lk" \
    --arg rw "$(awk -v b="${a,,}" '$2 == "web" && tolower($4) == b {print 1; exit}' "$BASE_DIR/reg-open.log" 2>/dev/null)" \
    --arg un "$un" --arg tot "$tot" --arg lts "$lts" --arg lfrom "$lfrom" --rawfile st "$sf" "$JQ_SEEN$JQ_SEENS"'
    ($st | seens) as $s | ([$dt | split("\n")[] | select(length > 0) | split("\t") | {(.[0]): .[1]}] | add // {}) as $d |
    {a: $a, seen: seen($s; $a), name: ($acc.description // ""), used: ($acc.usedDiskQuota // 0), q: ($acc.quotas.maxDiskQuota // 0),
     fw: ($bi.fw // ""), vac: {on: ($bi.vac // false), text: ($bi.vt // "")}, napp: ($bi.n // 0), watch: ($w == "1"),
     unread: ($un | tonumber? // null), total: ($tot | tonumber? // null), last: ($lts | tonumber? // 0), lfrom: $lfrom, sig: ($bi.sig // ""), sigl: $sigl, slim: ($slim | tonumber? // null), slg: ($slg | tonumber? // 100), tfa: $tfa,
     pts: ($pts | tonumber? // 0), doms: [$d[]], lnk: $lk, rw: ($rw == "1")}
    + (if $full != "" then {user: $u, pmust: ($pm == "1"), gh: ($gh[$a | ascii_downcase] // []), vac: ($bi.vac // false),
         send: (($acc.permissions["@type"] == "Merge" and ($acc.permissions.disabledPermissions.emailSend // false)) | not),
         aliases: ([$acc.aliases // {} | .[] | .name + "@" + ($d[.domainId] // "?")] | join(", "))} else {} end)'
}

# Подробности ящика для панели: письма по дням за неделю, 5 последних писем, входы за 3 дня, пароли приложений
# Последние входы ящика (журнал Stalwart за 3 дня, кэш на минуту для всех ящиков): JSON [{ts, ip, via, n}]
auth72_load() { # журнал входов за 3 дня, не старше минуты: удачные — auth72.cache, неудачные — auth72f.cache
  local lf="$BASE_DIR/auth72.cache" ff="$BASE_DIR/auth72f.cache" age
  # Разбор журнала Docker — сотни мс: «Мой ящик» показывает запомненный (не старше часа), а новый готовится в фоне
  if [[ "${A72_BG:-0}" == 1 && -s "$lf" && -e "$ff" ]]; then
    age=$(( $(date +%s) - $(stat -c %Y "$lf" 2>/dev/null || echo 0) ))
    if (( age >= 0 && age < 3600 )); then
      (( age < 60 )) || ( flock -n 8 && A72_BG=0 auth72_load ) 8>"$lf.lock" </dev/null >/dev/null 2>&1 &
      return 0
    fi
  fi
  [[ ! -s "$lf" || ! -e "$ff" ]] || (( $(date +%s) - $(stat -c %Y "$lf" 2>/dev/null || echo 0) >= 60 )) || return 0
  # Вид события — до первой кавычки: дальше идёт имя, которое мог придумать подбирающий пароль
  ( umask 077; : >"$lf.$$"; : >"$ff.$$"
    docker logs --since 72h stalwart-mail 2>&1 | grep -F -e '(auth.success)' -e '(auth.failed)' | grep -vF 'API key' \
      | awk -v a="$lf.$$" -v b="$ff.$$" '{ q = index($0, "\""); h = q ? substr($0, 1, q) : $0
          if (index(h, "(auth.success)")) print > a; else if (index(h, "(auth.failed)")) print > b }'
    mv -f "$ff.$$" "$ff"; mv -f "$lf.$$" "$lf" ) || true
}
# «Входы»: последний вход каждого ящика с каждого адреса и способа — со страной, провайдером и отметкой «новое место»;
# fails — неудачные попытки по адресам: сколько, чем и какие имена пробовали (real — такой ящик есть).
# inn — изнутри сервера (веб-почта, сама панель), me — адрес, с которого сейчас открыта панель, bl — адрес уже заблокирован
web_logins() { # {"d": 1|3}
  local rows fr nl ip cc o info="" k d since bl ac hr
  local -a ips=() pids=()
  d=$(jq -r '.d // 1 | tonumber? // 1' <<<"${1:-{\}}" 2>/dev/null) || d=1
  [[ "$d" == 3 ]] || d=1
  since=$(date -u -d "-$(( d * 24 )) hours" +%Y-%m-%dT%H:%M:%S)
  auth72_load
  # Имена в кавычках задаёт входящий — номера и адрес берём из строки без них
  rows=$(awk -v s="$since" '$1 >= s {
        a = ""; ip = ""; l = ""; u = ""; p = ""; app = index($0, "\"Authenticated with app password\"")
        if (match($0, /accountName = "[^"]*"/)) a = tolower(substr($0, RSTART + 15, RLENGTH - 16))
        if (match($0, /listenerId = "[^"]*"/)) l = substr($0, RSTART + 14, RLENGTH - 15)
        q = $0; gsub(/"([^"\\]|\\.)*"/, "\"\"", q)
        if (match(q, /remoteIp = [0-9A-Fa-f:.]+/)) ip = substr(q, RSTART + 11, RLENGTH - 11)
        if (match(q, /accountId = [0-9]+/)) u = substr(q, RSTART + 12, RLENGTH - 12)
        if (app && match(q, /, id = [0-9]+/)) p = substr(q, RSTART + 7, RLENGTH - 7)
        if (a == "") next
        k = a "\t" ip "\t" l "\t" (u == "" ? "-" : u) "\t" (p == "" ? "-" : p); if ($1 > T[k]) T[k] = $1; n[k]++
      } END { for (k in T) print substr(T[k], 1, 19) "Z\t" k "\t" n[k] }' "$BASE_DIR/auth72.cache" 2>/dev/null | sort -r | head -n 200) || true
  # Строка: время \t IP \t протокол \t попыток \t разных имён \t до пяти имён через \x1f (чаще всего — первыми не упорядочиваем: по появлению)
  fr=$(awk -v s="$since" '$1 >= s {
        a = ""; ip = ""; l = ""
        q = $0; gsub(/"([^"\\]|\\.)*"/, "\"\"", q)
        if (match(q, /remoteIp = [0-9A-Fa-f:.]+/)) ip = substr(q, RSTART + 11, RLENGTH - 11)
        if (ip == "") next
        if (match($0, /listenerId = "[^"]*"/)) l = substr($0, RSTART + 14, RLENGTH - 15)
        if (match($0, /(accountName|login|username) = "[^"]*"/)) { a = substr($0, RSTART, RLENGTH); sub(/^[a-zA-Z]+ = "/, "", a); sub(/"$/, "", a); gsub(/[[:cntrl:]]/, " ", a); a = tolower(substr(a, 1, 64)) }
        if ($1 > T[ip]) { T[ip] = $1; L[ip] = l } n[ip]++
        if (a != "" && !((ip, a) in S)) { S[ip, a] = 1; if (++c[ip] <= 5) A[ip] = A[ip] (A[ip] == "" ? "" : "\037") a }
      } END { for (ip in T) print substr(T[ip], 1, 19) "Z\t" ip "\t" L[ip] "\t" n[ip] "\t" (c[ip] + 0) "\t" A[ip] }' "$BASE_DIR/auth72f.cache" 2>/dev/null | sort -r | head -n 60) || true
  # По часам: удачные и неудачные входы снаружи (внутренние обращения самого сервера не считаем)
  hr=$(awk -v s="$since" -v b="$BASE_DIR/auth72f.cache" '$1 >= s {
        ip = ""; q = $0; gsub(/"([^"\\]|\\.)*"/, "\"\"", q)
        if (match(q, /remoteIp = [0-9A-Fa-f:.]+/)) ip = substr(q, RSTART + 11, RLENGTH - 11)
        if (ip == "" || ip ~ /^(10|127)\.|^192\.168\.|^172\.(1[6-9]|2[0-9]|3[01])\.|^::1$|^[fF][cCdD]/) next
        h = substr($1, 1, 13); H[h] = 1; if (FILENAME == b) f[h]++; else o[h]++
      } END { for (h in H) print h ":00:00Z\t" (o[h] + 0) "\t" (f[h] + 0) }' "$BASE_DIR/auth72.cache" "$BASE_DIR/auth72f.cache" 2>/dev/null | sort) || true
  mapfile -t ips < <( { cut -f3 <<<"$rows"; cut -f2 <<<"$fr" | head -n 30; } | awk 'NF && !s[$0]++' | while read -r ip; do ip_private "$ip" || echo "$ip"; done | head -n 60)
  if (( ${#ips[@]} )); then
    local geo; geo=$(geo_lookup "${ips[@]}")
    ip_org_fill "${ips[@]}" || true
    if [[ -z "$geo" ]]; then
      for ip in "${ips[@]}"; do ( ip_country "$ip" ) </dev/null >/dev/null 2>&1 & pids+=("$!"); done
      ( sleep 5; kill "${pids[@]}" ) </dev/null >/dev/null 2>&1 & k=$!
      wait "${pids[@]}" 2>/dev/null || true; kill "$k" 2>/dev/null || true; wait "$k" 2>/dev/null || true
    fi
    for ip in "${ips[@]}"; do
      if [[ -n "$geo" ]]; then
        IFS=$'\t' read -r _ cc _ k o < <(awk -F'\t' -v ip="$ip" '$1 == ip { print; exit }' <<<"$geo") || true
        [[ "$cc" != - ]] || cc=""; [[ "$k" != - ]] || k=""; [[ -n "$o" && "$o" != - ]] || o=$(ip_org_get "$ip" || true)
      else
        k=""; cc=$(awk -F'\t' -v n="$(ip_net "$ip")" '$1 == n { c = $2 } END { print c }' "$IP_CC_CACHE" 2>/dev/null || true); o=$(ip_org_get "$ip" || true)
      fi
      info+="$ip"$'\t'"$cc"$'\t'"$([[ -z "$cc" ]] || cc_name "$cc")"$'\t'"$o"$'\t'"$k"$'\n'
    done
  fi
  nl=$( { [[ -r "$BASE_DIR/new-logins.log" ]] && awk -F'\t' -v t=$(( $(date +%s) - d * 86400 )) '$1 > t { print tolower($2) " " $3 }' "$BASE_DIR/new-logins.log"; } || true)
  bl=$( { st_list BlockedIp address | jq -r '.address // empty'; for k in $(fail2ban-client status 2>/dev/null | sed -n 's/.*Jail list:[[:space:]]*//p' | tr ',' ' '); do
      fail2ban-client status "$k" 2>/dev/null | sed -n 's/.*Banned IP list:[[:space:]]*//p' | tr ' ' '\n'; done; } 2>/dev/null || true)
  local al ap='[]' gd=0
  al=$(st_acc_list id,emailAddress 2>/dev/null | jq -c '{id, a: (.emailAddress // "" | ascii_downcase)}' 2>/dev/null | jq -sc . 2>/dev/null) || al='[]'
  [[ -n "$al" ]] || al='[]'
  ac=$(jq -r '.[].a | select(. != "")' <<<"$al" 2>/dev/null || true)
  # В журнале номера, в JMAP — те же номера буквами. Пароль приложения: по номеру узнаём название, которое ему дали
  rows=$(jq -rRn --argjson al "$al" "$JQ_STID"' ($al | map({key: .id, value: .a}) | from_entries) as $M
    | inputs | split("\t") | if (.[1] | contains("@")) or (.[3] | startswith("http")) or .[4] == "-" then . else .[1] = ($M[.[4] | tonumber | stid] // .[1] | if . == "" then "?" else . end) end | @tsv' <<<"$rows" 2>/dev/null) || true
  if grep -q '[0-9]' < <(cut -f6 <<<"$rows"); then
    ap=$(jm "$(jq -cRn "$JQ_STID"' [inputs | split("\t") | select(.[5] != "-" and .[4] != "-") | .[4] | tonumber | stid] | unique | .[:12] | to_entries
      | map(["x:AppPassword/query", {accountId: .value}, "q\(.key)"], ["x:AppPassword/get", {accountId: .value, "#ids": {resultOf: "q\(.key)", name: "x:AppPassword/query", path: "/ids"}}, "g\(.key)"])' <<<"$rows")" 2>/dev/null \
      | jq -c '[.methodResponses[] | select(.[0] == "x:AppPassword/get") | .[1] | .accountId as $u | .list[] | {key: "\($u) \(.id)", value: ((.description // "") | .[:60])}]' 2>/dev/null) || ap='[]'
    [[ -n "$ap" ]] || ap='[]'
  fi
  ! geo_on || gd=$(stat -c %Y "$GEO_DIR/ok" 2>/dev/null || echo 0)
  local -a ad=(); local mu
  mapfile -t ad < <(cut -f2 <<<"$rows" | awk '/@/ && !s[$0]++' | head -n 60)
  mu='{}'; (( ${#ad[@]} == 0 )) || mu=$(mua_load "${ad[@]}" 2>/dev/null) || mu='{}'
  # Списки — через файлы дескрипторов: длинный журнал не поместится в аргументы
  jq -n --argjson d "$d" --argjson gd "$gd" --argjson ap "$ap" --rawfile r <(printf '%s' "$rows") --rawfile fr <(printf '%s' "$fr") --rawfile i <(printf '%s' "$info") --arg nl "$nl" \
    --argjson mu "${mu:-{\}}" --rawfile bl <(printf '%s' "$bl") --rawfile ac <(printf '%s' "$ac") --arg me "${WEB_RIP:-}" --arg hr "$hr" -c "$JQ_STID"'
    def tab: split("\n") | map(select(length > 0) | split("\t"));
    def set: split("\n") | map(select(length > 0) | {key: ., value: true}) | from_entries;
    ($i | tab | map({key: .[0], value: ({cc: .[1], cn: .[2], org: .[3]} + (if (.[4] // "") != "" then {k: .[4]} else {} end))}) | from_entries) as $I | ($ap | from_entries) as $P
    | ($nl | set) as $N | ($bl | set) as $B | ($ac | set) as $M
    | ($M | keys | map({key: split("@")[0], value: true}) | from_entries) as $U
    | def where($ip): ($I[$ip] // (if ($ip | test("^(10|127)\\.|^192\\.168\\.|^172\\.(1[6-9]|2[0-9]|3[01])\\.|^::1$|^f[cd]"; "i")) then {inn: true} else {} end))
        + (if $B[$ip] then {bl: true} else {} end) + (if $me != "" and $ip == $me then {me: true} else {} end);
    {d: $d, geo: $gd, mua: $mu, hrs: ($hr | tab | map([(.[0] | fromdateiso8601? // 0), (.[1] | tonumber? // 0), (.[2] | tonumber? // 0)])),
     list: ($r | tab | map({ts: (.[0] | fromdateiso8601? // 0), a: .[1], ip: .[2], via: .[3], n: (.[6] | tonumber? // 1)} + (if .[5] != "-" then {pw: ($P["\(.[4] | tonumber | stid) \(.[5] | tonumber | stid)"] // "")} else {} end)
        + where(.[2]) + (if $N["\(.[1]) \(.[2])"] then {nw: true} else {} end))),
     fails: ($fr | tab | map({ts: (.[0] | fromdateiso8601? // 0), ip: .[1], via: .[2], n: (.[3] | tonumber? // 1), an: (.[4] | tonumber? // 0),
        who: ((.[5] // "") | split("\u001f") | map(select(length > 0) | {a: ., real: (($M[.] // $U[.]) == true)}))} + where(.[1])))}'
}
# Чем пишут: почтовая программа по служебной строке (X-Mailer, User-Agent) последних писем в «Отправленных».
# Из писем берём только технические заголовки (ещё Message-ID и Content-Type: по ним видны программы без подписи) и дату — ни темы, ни адресатов, ни текста. Stalwart в журнал программу не пишет
# (название из IMAP ID он принимает, но не выводит). Строку мог вписать кто угодно: незнакомую чистим и укорачиваем.
# Программа, которая только читает почту и ничего не отправляла, так не видна. Команду IMAP ID Stalwart отмечает (событие
# imap.id), но без содержимого; содержимое есть лишь в «сыром» журнале вместе с паролями и письмами — его не включаем.
# Хранится только итог: название, система, дата; обновляется раз в 6 часов
JQ_MUA='def clean: gsub("[^\\p{L}\\p{N} .!&+_-]"; " ") | gsub("\\s+"; " ") | sub("^ "; "") | .[:32] | sub(" $"; "");
  def os: if test("iphone|ipad|\\bios\\b"; "i") then (if test("ipad"; "i") then "iPad" else "iPhone" end) elif test("android"; "i") then "Android"
    elif test("windows|win32|win64"; "i") then "Windows" elif test("macintosh|mac ?os|macoutlook"; "i") then "Mac" elif test("linux|x11"; "i") then "Linux" else "" end;
  def mua: . as $s | (first(
      ["iphone mail|ipad mail|apple mail", "Apple Mail", ""], ["k-9", "K-9 Mail", "phone"], ["thunderbird for android", "Thunderbird", "phone"], ["thunderbird", "Thunderbird", "pc"], ["betterbird", "Betterbird", "pc"],
      ["macoutlook|outlook", "Outlook", ""], ["windows ?mail|windowslivemail|live mail", "Почта Windows", "pc"], ["em_?client|em client", "eM Client", "pc"], ["the bat", "The Bat!", "pc"],
      ["fairemail", "FairEmail", "phone"], ["aqua ?_?mail", "Aqua Mail", "phone"], ["bluemail|blue mail", "BlueMail", "phone"], ["mymail|my\\.com", "myMail", "phone"], ["samsung", "Samsung Email", "phone"], ["\\bspark\\b|readdle", "Spark", ""],
      ["airmail", "Airmail", ""], ["mailbird", "Mailbird", "pc"], ["mailspring", "Mailspring", "pc"], ["postbox", "Postbox", "pc"], ["evolution", "Evolution", "pc"], ["kmail|kontact", "KMail", "pc"], ["geary", "Geary", "pc"], ["claws|sylpheed", "Claws Mail", "pc"], ["\\bmutt", "Mutt", "pc"],
      ["mail\\.ru mailer|mail\\.ru", "Почта Mail", ""], ["yamail|yandex", "Яндекс Почта", ""], ["^gmail", "Gmail", ""], ["androidmail", "Почта Android", "phone"], ["roundcube", "Roundcube", "web"], ["nextcloud", "Nextcloud", "web"], ["snappymail|rainloop", "SnappyMail", "web"]
      | . as $p | select($s | test($p[0]; "i"))) // null) as $k
    | ($s | os) as $o0
    | (if $k == null then {n: ($s | sub("^\\s+"; "") | sub("[/(\\[].*$"; "") | clean), k: ""} else {n: $k[1], k: $k[2]} end) as $r
    # Apple Mail без «iPhone» и Outlook для Mac — компьютер
    | (if $o0 != "" then $o0 elif $r.n == "Apple Mail" then "Mac" elif $r.n == "Почта Windows" or $r.n == "The Bat!" then "Windows" elif $r.k == "phone" and ($r.n == "K-9 Mail" or $r.n == "FairEmail" or $r.n == "Aqua Mail") then "Android" else "" end) as $o
    | {n: $r.n, os: (if $r.k == "web" then "" else $o end), k: (if $r.k != "" then $r.k elif ($o | test("iPhone|iPad|Android")) then "phone" elif $o != "" then "pc" else "" end)};'
JQ_MARK='def mark: ((.messageId // [])[0] // "" | ascii_downcase) as $m | (.["header:Content-Type:asRaw"] // "" | ascii_downcase) as $c
    | if ($m | endswith("@mail.gmail.com")) then "Gmail" elif ($c | contains("samsung.android.email")) then "Samsung Email Android"
      elif ($m | endswith("@email.android.com")) or ($c | contains("com.android.email")) then "AndroidMail Android" elif ($c | contains("boundary=\"apple-mail")) or ($c | contains("boundary=apple-mail")) then "Apple Mail"
      elif ($m | test("@[a-z0-9.-]*outlook\\.com$")) then "Outlook" else "" end;'
# Номер объекта Stalwart (в журнале — число) → его запись в JMAP
JQ_STID='def stid: if . < 32 then "abcdefghijklmnopqrstuvwxyz792013"[.:. + 1] else ((. / 32 | floor) | stid) + (. % 32 | stid) end;'
# Программа, указанная администратором: {"адрес": {n, os, k}}
MUA_SET="$BASE_DIR/mua-set.json"
web_mua() { # {"addr": АДРЕС, "n": НАЗВАНИЕ или "" — убрать, "os": СИСТЕМА}
  local a n mua_os cur
  a=$(jq -r '.addr // "" | tostring | ascii_downcase' <<<"$1"); n=$(jq -r '.n // "" | tostring | gsub("[[:cntrl:]<>]"; " ") | gsub("\\s+"; " ") | sub("^ "; "") | .[:32] | sub(" $"; "")' <<<"$1"); mua_os=$(jq -r '.os // "" | tostring' <<<"$1")
  valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
  [[ "$mua_os" =~ ^(iPhone|iPad|Android|Windows|Mac|Linux)?$ ]] || { werr "Неизвестное устройство"; return; }
  cur=$(jq -c 'if type == "object" then . else {} end' "$MUA_SET" 2>/dev/null) || cur='{}'
  cur=$(jq -c --arg a "$a" --arg n "$n" --arg os "$mua_os" 'if $n == "" then del(.[$a]) else .[$a] = {n: $n, os: $os, k: (if ($os | test("iPhone|iPad|Android")) then "phone" elif $os != "" then "pc" else "" end)} end' <<<"${cur:-{\}}") || { werr "Не получилось сохранить"; return; }
  ( umask 077; printf '%s\n' "$cur" >"$MUA_SET.$BASHPID" && mv -f "$MUA_SET.$BASHPID" "$MUA_SET" ) || { werr "Не получилось сохранить"; return; }
  jq -cn --arg m "$([[ -n "$n" ]] && echo "Программа указана" || echo "Убрали, определяем сами")" '{ok: true, message: $m}'
}
mua_load() { # АДРЕС… → {"адрес": {l: [{n, os, k: phone|pc|web|"", ts}], c: просмотрено писем, set: {n, os, k}}}
  local f="$BASE_DIR/cache/mua3.json" now cur ids a id s r l c mua_hand new='{}'
  now=$(date +%s)
  cur=$(jq -c 'if type == "object" then . else {} end' "$f" 2>/dev/null) || cur='{}'
  [[ -n "$cur" ]] || cur='{}'
  # Найденные обновляем раз в 6 часов; где не нашли — через 2 минуты: человек отправил письмо и ждёт, что программа появится
  # Устаревшие — не больше 12 ящиков за раз, остальные дойдут в следующий раз
  local -a todo=()
  mapfile -t todo < <(printf '%s\n' "$@" | jq -Rr --argjson c "$cur" --argjson n "$now" 'ascii_downcase | select(test("^[^@\\s]+@[^@\\s]+$")) | select((($c[.].t // 0) + (if ($c[.].l // [] | length) == 0 then 120 else 21600 end)) < $n)' | awk '!s[$0]++' | head -n 12)
  if (( ${#todo[@]} )); then
    ids=$(st_acc_list id,emailAddress 2>/dev/null | jq -r '[(.emailAddress // "" | ascii_downcase), .id] | @tsv' 2>/dev/null) || ids=""
    for a in "${todo[@]}"; do
      id=$(awk -F'\t' -v a="$a" '$1 == a { print $2; exit }' <<<"$ids")
      [[ -n "$id" ]] || continue
      # Где искать: «Отправленные» (и такие же папки, созданные программой), «Черновики» и письма от самого ящика в остальных папках.
      # Кроме «Входящих» и «Спама»: туда чужой может прислать письмо с вашим адресом в «От»
      s=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["role", "name"]}, "0"]]')" 2>/dev/null | jq -c --arg a "$a" '.methodResponses[0][1].list
        | (map(select(.role == "sent" or .role == "drafts" or (.name // "" | test("^(sent|sent items|sent messages|sent mail|drafts|отправленные|исходящие|черновики)$"; "i"))) | {inMailbox: .id}) | .[:8]) as $in
        | {operator: "OR", conditions: ($in + [{operator: "AND", conditions: [{from: $a}, {inMailboxOtherThan: map(select(.role == "inbox" or .role == "junk") | .id)}]}])}' 2>/dev/null) || continue
      l='[]'; c=0
      [[ -n "$s" ]] || continue
        r=$(jm "$(jq -cn --arg i "$id" --argjson s "$s" '[["Email/query", {accountId: $i, filter: $s, sort: [{property: "receivedAt", isAscending: false}], limit: 60}, "0"],
            ["Email/get", {accountId: $i, "#ids": {resultOf: "0", name: "Email/query", path: "/ids"}, properties: ["receivedAt", "messageId", "header:X-Mailer:asText", "header:User-Agent:asText", "header:Content-Type:asRaw"]}, "1"]]')" 2>/dev/null) || continue
        c=$(jq '[.methodResponses[1][1].list[]?] | length' <<<"$r" 2>/dev/null) || c=0
        l=$(jq -c "$JQ_MUA$JQ_MARK"' [.methodResponses[1][1].list[]? | ((.["header:X-Mailer:asText"] // "") as $x | if ($x | test("\\S")) then $x elif (.["header:User-Agent:asText"] // "" | test("\\S")) then .["header:User-Agent:asText"] else mark end | .[:200]) as $h
              | select($h | test("\\S")) | (.receivedAt // "" | sub("\\.[0-9]+"; "") | fromdateiso8601? // 0) as $t | ($h | mua) + {ts: $t} | select(.n != "")]
            | group_by([.n, .os]) | map(max_by(.ts)) | sort_by(-.ts) | .[:3]' <<<"$r" 2>/dev/null) || continue
      new=$(jq -c --arg a "$a" --argjson t "$now" --argjson l "${l:-[]}" --argjson c "${c:-0}" '.[$a] = {t: $t, l: $l, c: $c}' <<<"$new")
    done
    if [[ "$new" != '{}' ]]; then
      cur=$(jq -cn --argjson c "$cur" --argjson n "$new" --argjson t "$now" '$c + $n | with_entries(select(.value.t > $t - 2592000))')
      ( umask 077; mkdir -p "$BASE_DIR/cache"; printf '%s\n' "$cur" >"$f.$BASHPID" && mv -f "$f.$BASHPID" "$f" ) 2>/dev/null || true
    fi
  fi
  mua_hand=$(jq -c 'if type == "object" then . else {} end' "$MUA_SET" 2>/dev/null) || mua_hand='{}'
  printf '%s\n' "$@" | jq -Rnc --argjson c "$cur" --argjson s "${mua_hand:-{\}}" '[inputs | ascii_downcase | select(length > 0) | {key: ., value: (({l: ($c[.].l // [])} + (if $c[.] then {c: ($c[.].c // 0)} else {} end)) + (if $s[.] then {set: $s[.]} else {} end))}] | from_entries'
}
box_logins() { # АДРЕС [ЗА СКОЛЬКО, например 20m — свежий журнал без кэша]
  local a="$1" lg src
  local lf="$BASE_DIR/auth72.cache"
  if [[ -n "${2:-}" ]]; then
    src=$(docker logs --since "$2" stalwart-mail 2>&1 | grep -F '(auth.success)' | grep -vF 'API key' || true)
  else
    auth72_load
    src=$(cat "$lf" 2>/dev/null || true)
  fi
  lg=$(printf '%s\n' "$src" \
    | awk -v a="$a" -v n="${a%@*}" '{
        an = ""; ip = ""; l = ""
        if (match($0, /accountName = "[^"]*"/)) an = tolower(substr($0, RSTART + 15, RLENGTH - 16))
        if (an != a && an != n) next
        if (match($0, /remoteIp = [0-9A-Fa-f:.]+/)) ip = substr($0, RSTART + 11, RLENGTH - 11)
        if (match($0, /listenerId = "[^"]*"/)) l = substr($0, RSTART + 14, RLENGTH - 15)
        k = ip " " l; last[k] = $1; c[k]++; I[k] = ip; L[k] = l
      } END { for (k in last) print last[k] "\t" I[k] "\t" L[k] "\t" c[k] }' | sort -r | head -n 8 \
    | jq -Rsc 'split("\n") | map(select(length > 0) | split("\t") | {ts: .[0], ip: .[1], via: .[2], n: (.[3] | tonumber? // 1)})')
  printf '%s\n' "${lg:-[]}"
}
# «Подключение»: подключилась ли почтовая программа (входы за 20 минут) и не заблокирован ли IP,
# с которого пользователь открыл панель (обычно тот же, что у его программы). Снять блокировку
# своего IP может сам владелец ящика: он уже вошёл, значит пароль знает
web_myconn() { # АДРЕС ARGS
  local a="$1" ip="$WEB_RIP" op bl=false jail
  op=$(jq -r '.op // "poll"' <<<"$2")
  case "$op" in
    poll) jq -cn --argjson l "$(box_logins "$a" 20m)" '{logins: $l}' ;;
    ip|unblock)
      [[ -n "$ip" ]] || { jq -cn '{ip: "", blocked: false}'; return; }
      if ip_private "$ip"; then jq -cn --arg i "$ip" '{ip: $i, blocked: false, local: true}'; return; fi
      st_list BlockedIp address | jq -e --arg i "$ip" 'select(.address == $i or (.address | startswith($i + "/")))' >/dev/null 2>&1 && bl=true
      for jail in $(fail2ban-client status 2>/dev/null | sed -n 's/.*Jail list:[[:space:]]*//p' | tr ',' ' '); do
        grep -qwF -- "$ip" < <(fail2ban-client status "$jail" 2>/dev/null | sed -n 's/.*Banned IP list:[[:space:]]*//p') && bl=true
      done
      if [[ "$op" == unblock && "$bl" == true ]]; then
        do_unban "$ip" >/dev/null 2>&1 || true
        printf '%s\t%s\t%s\n' "$(date +%s)" "$ip" "$a" >>"$BASE_DIR/self-unban.log"
        jq -cn --arg i "$ip" '{ip: $i, blocked: false, ok: true, message: "Блокировка снята — попробуйте подключиться ещё раз"}'
      else jq -cn --arg i "$ip" --argjson b "$bl" '{ip: $i, blocked: $b}'; fi ;;
    *) werr "Неизвестное действие" ;;
  esac
}
# «Скоро» на «Моём ящике»: ближайшая неделя календаря почтового сервера, до 5 событий
web_agenda() { # ID_ЯЩИКА
  local JMAP_USING="${JMAP_USING%]},\"urn:ietf:params:jmap:calendars\"]" r
  r=$(jm "$(jq -cn --arg i "$1" --arg a "$(date -u +%FT%T)" --arg b "$(date -u -d '+7 day' +%FT%T)" '[
      ["CalendarEvent/query", {accountId: $i, filter: {after: $a, before: $b}, timeZone: "Etc/UTC", expandRecurrences: true, sort: [{property: "start", isAscending: true}], limit: 12}, "q"],
      ["CalendarEvent/get", {accountId: $i, "#ids": {resultOf: "q", name: "CalendarEvent/query", path: "/ids"}, properties: ["title", "start", "timeZone", "showWithoutTime", "utcStart", "utcEnd", "locations", "status"]}, "g"]]')" 2>/dev/null) || r='{}'
  # Без часового пояса (весь день, «плавающее» время) — как записано, иначе — по UTC
  jq -c '[(.methodResponses // [])[1][1].list[]? | select((.status // "") != "cancelled")
    | {t: (.title // "" | .[0:120]), s: (if (.timeZone // "") == "" then .start else .utcStart end), e: (if (.timeZone // "") == "" then (.utcEnd // "" | rtrimstr("Z")) else .utcEnd end),
       ad: (.showWithoutTime // false), l: ([.locations // {} | .[] | .name // empty][0] // "" | .[0:80])}] | sort_by(.s) | .[0:5]' <<<"$r" 2>/dev/null || echo '[]'
}
# Последние вложения «Входящих» за месяц, до 4: без картинок из подписей, приглашений и ключей
web_last_att() { # ID_ЯЩИКА ID_ВХОДЯЩИХ
  local r
  r=$(jm "$(jq -cn --arg i "$1" --arg in "$2" --arg a "$(date -u -d '-30 day' +%FT%TZ)" '[
      ["Email/query", {accountId: $i, filter: {inMailbox: $in, hasAttachment: true, after: $a}, sort: [{property: "receivedAt", isAscending: false}], limit: 12}, "q"],
      ["Email/get", {accountId: $i, "#ids": {resultOf: "q", name: "Email/query", path: "/ids"}, properties: ["from", "receivedAt", "attachments"]}, "g"]]')" 2>/dev/null) || r='{}'
  jq -c '[[(.methodResponses // [])[1][1].list[]?] | sort_by(.receivedAt) | reverse | .[] | . as $m | .attachments[]?
    | (.name // "") as $n | (.size // 0) as $z
    | select($n != "" and (.disposition // "attachment") == "attachment" and ($n | test("\\.(ics|asc|sig|p7s|p7m)$"; "i") | not) and (((.type // "") | startswith("image/")) and $z < 20480 | not))
    | {id: $m.id, n: ($n | .[0:120]), z: $z, ts: ($m.receivedAt // ""), from: (($m.from // [])[0] // {} | if (.name // "") != "" then .name else (.email // "") end)}] | .[0:4]' <<<"$r" 2>/dev/null || echo '[]'
}
web_box_more() { # АДРЕС [own — сам пользователь: ещё календарь и вложения]
  local a="$1" id r inb="" snt="" days="" i t0 lg apps="" x1 x2 x3
  id=$(mb_resolve "$a")
  [[ -n "$id" ]] || { werr "Ящика нет"; return; }
  if [[ "${2:-}" == own ]]; then
    lg=$(A72_BG=1 box_logins "$a"); [[ "$lg" == \[* ]] || lg='[]'
    rd_call <<<"{\"op\":\"more\",\"id\":\"$id\",\"a\":\"${a,,}\",\"logins\":$lg}" && return 0
  fi
  r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["role"]}, "0"],
      ["x:AppPassword/query", {accountId: $i}, "1"],
      ["x:AppPassword/get", {accountId: $i, "#ids": {resultOf: "1", name: "x:AppPassword/query", path: "/ids"}}, "2"]]')" 2>/dev/null) || r='{}'
  { IFS= read -r inb; IFS= read -r snt; IFS= read -r apps; } < <(jq -r '(.methodResponses // []) as $m
    | def box($r): [$m[0][1].list[]? | select(.role == $r)][0].id // "";
      box("inbox"), box("sent"), ([$m[2][1].list[]? | {id: .id, desc: (.description // ""), ts: (.createdAt // "")}] | sort_by(.ts) | tojson)' <<<"$r" 2>/dev/null) || true
  [[ -n "$apps" ]] || apps='[]'
  # Границы суток — по часам сервера
  printf -v i '%(%F)T' -1
  while read -r t0; do
    printf -v x1 '%(%d.%m)T' "$t0"; TZ=UTC0 printf -v x2 '%(%FT%TZ)T' "$t0"; TZ=UTC0 printf -v x3 '%(%FT%TZ)T' "$(( t0 + 86400 ))"
    days+="$x1"$'\t'"$x2"$'\t'"$x3"$'\n'
  done < <(for t0 in 6 5 4 3 2 1 0; do echo "$i -$t0 day"; done | command date -f - +%s)
  days=$(jq -Rsc 'split("\n") | map(select(length > 0) | split("\t"))' <<<"$days")
  # Календарь и вложения — одновременно с остальным; администратору в чужом ящике их не показываем
  local xd='' cal='[]' atts='[]' p1='' p2=''
  if [[ "${2:-}" == own && -n "$inb" ]]; then
    xd=$(mktemp -d); web_agenda "$id" >"$xd/c" & p1=$!
    web_last_att "$id" "$inb" >"$xd/a" & p2=$!
  fi
  # «Ждут ответа»: письма людям во «Входящих» за 2–14 дней, на которые не ответили (без рассылок и автописем)
  local wa wb w
  wa=$(date -u -d '-14 day' +%FT%TZ); wb=$(date -u -d '-2 day' +%FT%TZ)
  # Отдельным запросом (в одном Stalwart принимает не больше 16 вызовов) и одновременно с основным
  w='{}'; local wfd=""
  [[ -n "$inb" ]] && exec {wfd}< <(jm "$(jq -cn --arg i "$id" --arg in "$inb" --arg wa "$wa" --arg wb "$wb" '
      [["Email/query", {accountId: $i, filter: {inMailbox: $in, notKeyword: "$answered", after: $wa, before: $wb}, sort: [{property: "receivedAt", isAscending: false}], limit: 60}, "wq"],
       ["Email/get", {accountId: $i, "#ids": {resultOf: "wq", name: "Email/query", path: "/ids"}, properties: ["from", "subject", "receivedAt", "keywords",
         "header:List-Unsubscribe:asURLs", "header:List-Id:asText", "header:Auto-Submitted:asText", "header:Precedence:asText"]}, "wg"],
       # Непрочитанные от людей: рассылки отсеиваем сами — отбор по заголовкам Stalwart не применяет и считает всё подряд
       ["Email/query", {accountId: $i, filter: {inMailbox: $in, notKeyword: "$seen"}, sort: [{property: "receivedAt", isAscending: false}], limit: 500}, "pq"],
       ["Email/get", {accountId: $i, "#ids": {resultOf: "pq", name: "Email/query", path: "/ids"}, properties: ["header:List-Unsubscribe:asURLs", "header:List-Id:asText", "header:Precedence:asText"]}, "pg"]]')" 2>/dev/null)
  [[ -n "$inb" ]] && r=$(jm "$(jq -cn --arg i "$id" --arg in "$inb" --arg sn "$snt" --argjson d "$days" '
      [($d | to_entries[] | .key as $k | .value as $v
        | ["Email/query", {accountId: $i, filter: {inMailbox: $in, after: $v[1], before: $v[2]}, calculateTotal: true, limit: 1}, "i\($k)"],
          (if $sn != "" then ["Email/query", {accountId: $i, filter: {inMailbox: $sn, after: $v[1], before: $v[2]}, calculateTotal: true, limit: 1}, "o\($k)"] else empty end)),
       ["Email/query", {accountId: $i, filter: {inMailbox: $in}, sort: [{property: "receivedAt", isAscending: false}], limit: 25}, "rq"],
       ["Email/get", {accountId: $i, "#ids": {resultOf: "rq", name: "Email/query", path: "/ids"}, properties: ["from", "subject", "receivedAt", "keywords", "preview",
         "header:List-Unsubscribe:asURLs", "header:List-Id:asText", "header:Precedence:asText"]}, "rg"]]')" 2>/dev/null) || r='{}'
  [[ -n "$inb" ]] || r='{}'
  # Входы: имя входа — адрес целиком или его часть до @; служебные входы по ключу API не считаем.
  # Журнал Stalwart за 3 дня — десятки тысяч строк: входы из него запоминаются на минуту для всех ящиков
  lg=$(box_logins "$a")
  if [[ -n "$wfd" ]]; then IFS= read -r -d '' w <&"$wfd" || true; exec {wfd}<&-; [[ "$w" == \{* ]] || w='{}'; fi
  if [[ -n "$xd" ]]; then wait "$p1" "$p2"; cal=$(<"$xd/c"); atts=$(<"$xd/a"); rm -rf "$xd"; fi
  jq -cn --argjson cal "${cal:-[]}" --argjson atts "${atts:-[]}" --argjson r "$r" --argjson d "$days" --argjson l "${lg:-[]}" --argjson ap "${apps:-[]}" --arg me "${a,,}" --argjson w "$w" "$JQ_BULK"'
    ($r.methodResponses // []) as $m
    | {days: [$d | to_entries[] | .key as $k | {d: .value[0],
         in: ([$m[] | select(.[2] == "i\($k)")][0][1].total // 0), out: ([$m[] | select(.[2] == "o\($k)")][0][1].total // 0)}],
       recent: ([([$m[] | select(.[2] == "rg")][0][1].list // [])[]
         | {id: .id, from: ((.from // [])[0] // {} | if (.name // "") != "" then .name else (.email // "") end), fe: ((.from // [])[0].email // "" | ascii_downcase), subj: (.subject // ""),
            ts: (.receivedAt // ""), seen: ((.keywords // {})["$seen"] // false),
            # Рассылка (магазины, сервисы): на «Мой ящик» они сворачиваются в одну строку
            bulk: isbulk, prev: ((.preview // "") | .[0:140])}] | sort_by(.ts) | reverse),
       ppl: ([($w.methodResponses // [])[] | select(.[2] == "pg")][0][1].list // null | if . == null then null else map(select(isbulk | not)) | length end),
       wait: ([([($w.methodResponses // [])[] | select(.[2] == "wg")][0][1].list // [])[]
         | ((.from // [])[0] // {}) as $f | ($f.email // "" | ascii_downcase) as $fe
         | select($fe != "" and $fe != $me and ($fe | test("(^|[.+_-])(no-?reply|donotreply|do-not-reply|mailer-daemon|postmaster|notifications?|newsletter|news|info|support|robot|bounce)[@.+_-]|@(noreply|bounce|news)\\."; "i") | not))
         | select(((.["header:List-Unsubscribe:asURLs"] // []) | length) == 0 and (.["header:List-Id:asText"] // "") == "")
         | select(((.["header:Auto-Submitted:asText"] // "no") | ascii_downcase | ltrimstr(" ")) == "no")
         | select((.["header:Precedence:asText"] // "" | ascii_downcase | test("bulk|list|junk|auto")) | not)
         | {id: .id, from: (if ($f.name // "") != "" then $f.name else $fe end), fe: $fe, subj: (.subject // ""), ts: (.receivedAt // ""), seen: ((.keywords // {})["$seen"] // false)}] | .[:5]),
       logins: $l, apps: $ap, cal: $cal, atts: $atts}'
}

