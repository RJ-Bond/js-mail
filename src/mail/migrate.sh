# ============================================================================
# Перенос почты (imapsync)
# ============================================================================
do_migrate() (
  container_running stalwart-mail || die "Stalwart не запущен — сначала выполните установку."
  local choice host1 user1 pass1 user2 pass2
  local -a extra=()
  cat <<'EOF'

Откуда переносим почту?
  1) Яндекс   (imap.yandex.ru)
  2) Mail.ru  (imap.mail.ru)
  3) Gmail    (imap.gmail.com)
  4) Другой IMAP-сервер
  0) Назад

Нужен «пароль приложения», а не обычный пароль; IMAP в настройках ящика должен быть включён.
EOF
  ask choice "Выбор" "1"
  case "$choice" in
    1) host1="imap.yandex.ru" ;;
    2) host1="imap.mail.ru" ;;
    3) host1="imap.gmail.com"
       # «Вся почта» дублирует остальные папки Gmail
       extra+=(--exclude 'All Mail|&BBIEQQRP- &BD8EPgRHBEIEMA-') ;;
    4) ask host1 "IMAP-сервер источника" ;;
    0) exit 0 ;;
    *) die "Неверный выбор." ;;
  esac
  ask user1 "Старый адрес (логин)"
  ask_secret pass1 "Пароль приложения старого ящика"
  printf 'Новый ящик должен быть уже создан в https://%s/admin\n' "$MAIL_HOSTNAME"
  ask user2 "Новый адрес на вашем сервере" "${user1%@*}@$MAIL_DOMAIN"
  ask_secret pass2 "Пароль нового ящика"
  [[ -n "$host1" && -n "$user1" && -n "$pass1" && -n "$user2" && -n "$pass2" ]] || die "Заполнены не все поля."
  note "«Корзину» и «Спам» обычно не переносят; к тому же Mail.ru часто не отдаёт письма из «Корзины»."
  confirm "Переносить «Корзину» и «Спам»?" || extra+=(--exclude "$MIGRATE_SKIP_RE")

  export IMAPSYNC_PASSWORD1="$pass1" IMAPSYNC_PASSWORD2="$pass2"
  local -a base=(docker run --rm --network proxy-net -e IMAPSYNC_PASSWORD1 -e IMAPSYNC_PASSWORD2
    "$IMAPSYNC_IMAGE" imapsync
    --host1 "$host1" --port1 993 --ssl1 --user1 "$user1"
    --host2 stalwart-mail --port2 993 --ssl2 --user2 "$user2" --nolog --noreleasecheck)

  if [[ "$pass1" == "$pass2" ]]; then
    warn "Пароли старого и нового ящика совпадают. Обычно это ошибка: для старого нужен пароль приложения"
    warn "(Яндекс, Mail.ru, Gmail), для нового — пароль ящика на вашем сервере (js-mail mailbox passwd $user2)."
  fi
  log "Проверка входа в оба ящика..."
  local login_out
  if ! login_out=$("${base[@]}" --justlogin </dev/null 2>&1); then
    printf '%s\n' "$login_out" >>/var/log/imapsync.log
    if grep -q 'Host1 failure' <<<"$login_out"; then
      err "Старый ящик $user1 ($host1) не принял логин или пароль."
      note "Нужен пароль приложения, а не обычный, и включённый доступ по IMAP в настройках старой почты."
    fi
    if grep -q 'Host2 failure' <<<"$login_out"; then
      err "Новый ящик $user2 на вашем сервере не принял логин или пароль."
      note "Это пароль ящика в Stalwart (как в почтовой программе). Задать новый: js-mail mailbox passwd $user2"
      note "Нет такого ящика? Создайте: js-mail mailbox add $user2"
    fi
    die "Не удалось войти. Подробности: tail -n 40 /var/log/imapsync.log"
  fi
  printf '%s\n' "$login_out" >>/var/log/imapsync.log
  ok "Вход успешен."

  # Перенос идёт в фоне: обрыв SSH или закрытие консоли его не прерывают
  local job pid
  job="$MIGRATE_DIR/$(date +%Y%m%d-%H%M%S)"
  mkdir -p "$MIGRATE_DIR"
  chmod 700 "$MIGRATE_DIR"
  ( umask 077
    { printf 'M_HOST1=%q\nM_USER1=%q\nM_USER2=%q\n' "$host1" "$user1" "$user2"
      printf 'IMAPSYNC_PASSWORD1=%q\nIMAPSYNC_PASSWORD2=%q\n' "$pass1" "$pass2"
      printf 'M_EXTRA=(%s)\n' "$( ((${#extra[@]})) && printf '%q ' "${extra[@]}")"
    } >"$job.env"
    printf '%s\t%s\t%s\t%s\n' "$(date +%s)" "$user1" "$host1" "$user2" >"$job.info" )
  setsid "$SELF_PATH" migrate-run "$job" </dev/null >/dev/null 2>&1 &
  pid=$!
  ok "Перенос $user1 → $user2 запущен в фоне — SSH можно закрыть."
  note "Ход переноса: js-mail migrate status · журнал: $job.log"
  if max_configured; then note "Когда перенос закончится, придёт сообщение в MAX."; fi
  note "Повторный перенос докачает только новые письма."
  if has_tty && confirm "Показать ход переноса сейчас? (Ctrl+C — выйти, перенос продолжится)"; then
    for _ in 1 2 3 4 5; do [[ -f "$job.log" ]] && break; sleep 1; done
    trap ':' INT
    tail -n 5 -f "$job.log" --pid="$pid" 2>/dev/null || true
    trap - INT
    printf '\n'
    migrate_status 1
  fi
)

MIGRATE_DIR="$BASE_DIR/migrate"

# Перенос из мини-приложения: последний перенос в этот ящик → JSON {st, n, t, moved, skipped, errs, from, ts, why}
migrate_web_status() { # АДРЕС
  local f base ts u1 h1 u2 dts rc mv sk er ed qn=0 qt=0
  f=$(grep -l -P "\t${1,,}\$" "$MIGRATE_DIR"/*.info 2>/dev/null | sort -r | head -n 1 || true)
  [[ -n "$f" ]] || { echo '{"st": "none"}'; return; }
  base="${f%.info}"
  IFS=$'\t' read -r ts u1 h1 u2 <"$f"
  if [[ -f "$base.done" ]]; then
    IFS=$'\t' read -r dts rc mv sk er ed <"$base.done"
    jq -cn --arg rc "$rc" --arg mv "$mv" --arg sk "$sk" --arg er "$er" --arg ed "$ed" --arg f "$u1" --arg ts "$dts" \
      '{st: (if $rc == "0" then "ok" elif $rc == "97" then "login" else "fail" end), moved: ($mv | tonumber? // 0), skipped: ($sk | tonumber? // 0),
        errs: ($er | tonumber? // 0), why: $ed, from: $f, ts: ($ts | tonumber? // 0)}'
  elif [[ -r "$base.pid" ]] && kill -0 "$(cat "$base.pid")" 2>/dev/null; then
    IFS=$'\t' read -r qn qt < <(migrate_prog "$base")
    jq -cn --arg n "$qn" --arg t "$qt" --arg f "$u1" --arg ts "$ts" '{st: "run", n: ($n | tonumber? // 0), t: ($t | tonumber? // 0), from: $f, ts: ($ts | tonumber? // 0)}'
  else
    jq -cn --arg f "$u1" --arg ts "$ts" '{st: "fail", why: "Перенос прервался — запустите ещё раз, дубли не появятся", from: $f, ts: ($ts | tonumber? // 0)}'
  fi
}
# Запуск переноса из мини-приложения: УЧЁТКА_НОВОГО UID ARGS(JSON: host, server, login, pass, all) → ошибка в MS_ERR
migrate_web_start() {
  local box="$1" uid="$2" args="$3" host srv login pass all acc r appid sec job chat="" ip st
  local -a extra=()
  MS_ERR=""
  container_running stalwart-mail || { MS_ERR="Почтовый сервер не запущен"; return 1; }
  host=$(jq -r '.host // ""' <<<"$args"); srv=$(jq -r '.server // "" | ascii_downcase | gsub("\\s"; "")' <<<"$args")
  login=$(jq -r '.login // "" | gsub("^\\s+|\\s+$"; "")' <<<"$args"); pass=$(jq -r '.pass // ""' <<<"$args"); all=$(jq -r 'if .all == true then "1" else "0" end' <<<"$args")
  case "$host" in
    yandex) srv="imap.yandex.ru" ;; mailru) srv="imap.mail.ru" ;;
    gmail)  srv="imap.gmail.com"; extra+=(--exclude 'All Mail|&BBIEQQRP- &BD8EPgRHBEIEMA-') ;;
    other)
      [[ "$srv" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ && ${#srv} -le 120 ]] || { MS_ERR="Укажите адрес IMAP-сервера, например imap.firma.ru"; return 1; }
      [[ "$srv" != "${MAIL_HOSTNAME,,}" ]] || { MS_ERR="Это ваш же сервер — для переноса между своими ящиками попросите администратора"; return 1; }
      ip=$(dnsq +short A "$srv" 2>/dev/null | grep -E '^[0-9.]+$' | head -n 1)
      [[ -n "$ip" ]] || { MS_ERR="Сервер $srv не найден"; return 1; }
      [[ ! "$ip" =~ ^(10\.|127\.|169\.254\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.|0\.) ]] \
        || { MS_ERR="Сервер $srv во внутренней сети — такой перенос делает администратор (js-mail migrate)"; return 1; } ;;
    *) MS_ERR="Выберите, откуда переносить"; return 1 ;;
  esac
  [[ -n "$login" && ${#login} -le 120 && "$login" != *[[:space:]]* ]] || { MS_ERR="Введите адрес старого ящика"; return 1; }
  [[ "$host" == other ]] || valid_email "$login" || { MS_ERR="Адрес старого ящика — целиком, например ivan@yandex.ru"; return 1; }
  [[ -n "$pass" && ${#pass} -le 200 ]] || { MS_ERR="Введите пароль приложения старого ящика"; return 1; }
  [[ "${login,,}" != "${box,,}" ]] || { MS_ERR="Это и есть ваш новый ящик"; return 1; }
  st=$(migrate_web_status "$box")
  [[ "$(jq -r .st <<<"$st")" != run ]] || { MS_ERR="Перенос уже идёт — дождитесь окончания"; return 1; }
  (( $(find "$MIGRATE_DIR" -maxdepth 1 -name '*.pid' 2>/dev/null | while read -r p; do kill -0 "$(cat "$p")" 2>/dev/null && echo; done | wc -l) < 2 )) \
    || { MS_ERR="Сейчас уже идут два переноса — попробуйте через полчаса"; return 1; }
  (( all == 1 )) || extra+=(--exclude "$MIGRATE_SKIP_RE")
  acc=$(mb_resolve "$box"); [[ -n "$acc" ]] || { MS_ERR="Ящика нет"; return 1; }
  r=$(jm "$(jq -cn --arg a "$acc" '[["x:AppPassword/set", {accountId: $a, create: {p: {description: "Перенос почты (временный)"}}}, "0"]]')" 2>/dev/null) \
    || { MS_ERR="Не удалось подготовить вход в новый ящик — у него уже 5 паролей приложений?"; return 1; }
  appid=$(jq -r '.methodResponses[0][1].created.p.id // empty' <<<"$r"); sec=$(jq -r '.methodResponses[0][1].created.p.secret // empty' <<<"$r")
  [[ -n "$appid" && -n "$sec" ]] || { MS_ERR="Не удалось подготовить вход в новый ящик"; return 1; }
  chat=$(mu_line "$uid" 2>/dev/null | cut -f2); [[ "$chat" =~ ^(-?[0-9]+|u[0-9]+)$ ]] || chat=""
  mkdir -p "$MIGRATE_DIR"; chmod 700 "$MIGRATE_DIR"
  job="$MIGRATE_DIR/$(date +%Y%m%d-%H%M%S)-$(head -c 2 /dev/urandom | od -An -tx1 | tr -d ' \n')"
  ( umask 077
    { printf 'M_HOST1=%q\nM_USER1=%q\nM_USER2=%q\n' "$srv" "$login" "${box,,}"
      printf 'IMAPSYNC_PASSWORD1=%q\nIMAPSYNC_PASSWORD2=%q\n' "$pass" "$sec"
      printf 'M_EXTRA=(%s)\n' "$( ((${#extra[@]})) && printf '%q ' "${extra[@]}")"
      printf 'M_CHAT=%q\nM_ACC=%q\nM_APPID=%q\nM_LOGIN=1\n' "$chat" "$acc" "$appid"
    } >"$job.env"
    printf '%s\t%s\t%s\t%s\n' "$(date +%s)" "$login" "$srv" "${box,,}" >"$job.info" )
  if ! { command -v systemd-run >/dev/null 2>&1 && systemd-run --quiet --collect --unit "js-mail-migrate-${job##*/}" \
        ${JS_MAX_API:+--setenv=JS_MAX_API="$JS_MAX_API"} "$LINK_PATH" migrate-run "$job" >/dev/null 2>&1; }; then
    setsid "$LINK_PATH" migrate-run "$job" </dev/null >/dev/null 2>&1 &
  fi
  return 0
}

# Ход переноса из журнала imapsync: «перенесено<TAB>всего»
migrate_prog() {
  local n t
  n=$(grep -c ' copied to ' "$1.log" 2>/dev/null || true)
  t=$(sed -n 's/^Host1 Nb messages: *\([0-9]*\).*/\1/p' "$1.log" 2>/dev/null | head -n 1)
  printf '%s\t%s\n' "${n:-0}" "${t:-0}"
}
# Сообщение о ходе переноса пользователю в MAX
migrate_msg() { # ЗАГОЛОВОК [строки…] → текст
  local ttl="$1"; shift
  mx_msg "📥" "$ttl" "📤 $(h "$(nolink "$M_USER1")") → 📮 $(h "$(nolink "$M_USER2")")" "$@"
}
# Фоновое задание переноса (запускает do_migrate): пароли читаются из файла и сразу удаляются
do_migrate_run() (
  local job="$1" rc=0 moved skipped errs size id tpid="" lo=""
  local M_CHAT="" M_ACC="" M_APPID="" M_LOGIN=0 M_MID=""
  [[ -f "$job.env" ]] || die "Нет задания $job"
  # shellcheck disable=SC1090
  . "$job.env"
  rm -f "$job.env"
  export IMAPSYNC_PASSWORD1 IMAPSYNC_PASSWORD2
  printf '%s\n' "$BASHPID" >"$job.pid"
  id="js-mail-migrate-${job##*/}"
  # Временный пароль приложения нового ящика (перенос из мини-приложения) удаляется в конце
  migrate_cleanup() {
    [[ -n "$M_APPID" && -n "$M_ACC" ]] || return 0
    jm "$(jq -cn --arg i "$M_ACC" --arg p "$M_APPID" '[["x:AppPassword/set", {accountId: $i, destroy: [$p]}, "0"]]')" >/dev/null 2>&1 || true
    M_APPID=""
  }
  if [[ -n "$M_CHAT" ]]; then
    M_MID=$(bot_api POST "/messages?$(max_dest "$M_CHAT")&disable_link_preview=true" \
      "$(jq -cn --arg t "$(migrate_msg "Переношу почту…" "⏳ Проверяю вход в старый ящик" "Письма копируются — в старом ящике ничего не удаляется.")" '{text: $t, format: "html"}')" \
      | jq -r '.message.body.mid // empty' 2>/dev/null) || M_MID=""
  fi
  if [[ "$M_LOGIN" == "1" ]]; then
    lo=$(docker run --rm --network proxy-net -e IMAPSYNC_PASSWORD1 -e IMAPSYNC_PASSWORD2 "$IMAPSYNC_IMAGE" imapsync \
      --host1 "$M_HOST1" --port1 993 --ssl1 --user1 "$M_USER1" --host2 stalwart-mail --port2 993 --ssl2 --user2 "$M_USER2" \
      --nolog --noreleasecheck --justlogin </dev/null 2>&1) || rc=$?
    printf '%s\n' "$lo" >>"$job.log"
    if (( rc != 0 )); then
      migrate_cleanup
      local why="Не удалось подключиться к $M_HOST1."
      if grep -q 'Host1 failure' <<<"$lo"; then why="Старый ящик не принял логин или пароль. Нужен «пароль приложения» (не обычный пароль) и включённый доступ по IMAP в настройках старой почты."
      elif grep -q 'Host2 failure' <<<"$lo"; then why="Новый ящик не принял временный пароль — попробуйте ещё раз или напишите администратору."; fi
      printf '%s\t%s\t0\t0\t0\t%s\n' "$(date +%s)" 97 "$why" >"$job.done"
      rm -f "$job.pid"
      [[ -z "$M_CHAT" ]] || bot_done "$M_CHAT" "$M_MID" "$(migrate_msg "Перенос не начался" "❌ $(h "$why")")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")"
      exit 0
    fi
    rc=0
  fi
  # Ход переноса: раз в 20 секунд — в файл и в сообщение MAX
  ( while sleep 20; do
      migrate_prog "$job" >"$job.prog"
      [[ -n "$M_CHAT" && -n "$M_MID" ]] || continue
      IFS=$'\t' read -r pn pt <"$job.prog"
      bot_api PUT "/messages?message_id=$(jq -rn --arg m "$M_MID" '$m | @uri')" "$(jq -cn --arg t "$(migrate_msg "Переношу почту… $( (( pt > 0 )) && echo "$(( pn * 100 / pt > 100 ? 100 : pn * 100 / pt ))%")" \
        "$( (( pt > 0 )) && echo "$(tbar "$pn" "$pt" 10 p) $pn из $pt" || echo "Перенесено: $pn")" "Когда закончится, это сообщение обновится.")" '{text: $t, format: "html"}')" >/dev/null 2>&1 || true
    done ) &
  tpid=$!
  {
    printf '=== %s: %s (%s) → %s\n' "$(date '+%d.%m.%Y %H:%M:%S')" "$M_USER1" "$M_HOST1" "$M_USER2"
    docker run --rm --name "$id" --network proxy-net -e IMAPSYNC_PASSWORD1 -e IMAPSYNC_PASSWORD2 \
      "$IMAPSYNC_IMAGE" imapsync \
      --host1 "$M_HOST1" --port1 993 --ssl1 --user1 "$M_USER1" \
      --host2 stalwart-mail --port2 993 --ssl2 --user2 "$M_USER2" --nolog --noreleasecheck \
      --automap --addheader --errorsmax 2000 "${M_EXTRA[@]}" </dev/null 2>&1 || rc=$?
  } >>"$job.log"
  kill "$tpid" 2>/dev/null || true
  migrate_cleanup
  rm -f "$job.prog"
  cat "$job.log" >>/var/log/imapsync.log 2>/dev/null || true
  moved=$(sed -n 's/^Messages transferred *: *\([0-9]*\).*/\1/p' "$job.log" | tail -n 1)
  skipped=$(sed -n 's/^Messages skipped *: *\([0-9]*\).*/\1/p' "$job.log" | tail -n 1)
  size=$(sed -n 's/^Total bytes transferred *: *[0-9]* *(\(.*\))/\1/p' "$job.log" | tail -n 1)
  errs=$(sed -n 's/^Detected \([0-9]*\) errors.*/\1/p' "$job.log" | tail -n 1)
  local errdirs; errdirs=$(migrate_err_folders "$job.log")
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$(date +%s)" "$rc" "${moved:-0}" "${skipped:-0}" "${errs:-0}" "$errdirs" >"$job.done"
  rm -f "$job.pid"
  if [[ -n "$M_CHAT" ]]; then
    if [[ $rc -eq 0 ]]; then
      bot_done "$M_CHAT" "$M_MID" "$(migrate_msg "Почта перенесена" "✉️ Перенесено: <b>${moved:-0}</b>${size:+ ($(h "$size"))} · уже были: ${skipped:-0}" "" "Если в старый ящик ещё приходят письма — запустите перенос снова: докачаются только новые.")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")"
    else
      bot_done "$M_CHAT" "$M_MID" "$(migrate_msg "Перенос закончился с ошибками" "✉️ Перенесено: ${moved:-0} · уже были: ${skipped:-0} · ошибок: ${errs:-?}" \
        ${errdirs:+"❗ Старый сервер не отдал письма: $(h "$errdirs")"} "" "Запустите перенос ещё раз — докачается то, что не получилось.")" "$(kb "$(kb_row "📮 Мой ящик|u/home")")"
    fi
  fi
  if [[ $rc -eq 0 ]]; then
    notify_info "$(mx_msg "📥" "Почта перенесена" "✉️ $(h "$M_USER1") → $(h "$M_USER2"): <b>${moved:-0}</b>${size:+ ($(h "$size"))}, уже были ${skipped:-0}")"
  else
    notify "$(mx_msg "⚠️" "Перенос почты завершился с ошибками" "📤 $(h "$M_USER1") → 📮 $(h "$M_USER2")" \
      "✉️ Перенесено: ${moved:-0}, уже были: ${skipped:-0}, ошибок: ${errs:-?}" \
      ${errdirs:+"❗ Старый сервер не отдал письма: $(h "$errdirs")"} \
      "🔁 Повторный запуск докачает остальное" "📄 <code>$(h "$job.log")</code>")"
  fi
  # Храним журналы десяти последних переносов
  find "$MIGRATE_DIR" -maxdepth 1 -name '*.info' -printf '%f\n' 2>/dev/null | sort -r | tail -n +11 \
    | while read -r f; do rm -f "$MIGRATE_DIR/${f%.info}".*; done
)

# «Корзина» и «Спам» у разных почт: английские имена и русские в кодировке IMAP (UTF-7)
MIGRATE_SKIP_RE='(^|[/.])(Trash|Spam|Junk|Junk E-mail|Bulk Mail|Deleted|Deleted Items|Deleted Messages|&BBoEPgRABDcEOAQ9BDA-|&BCEEPwQwBDw-|&BCMENAQwBDsENQQ9BD0ESwQ1-|&BCMENAQwBDsEUQQ9BD0ESwQ1-)$'

# Имя папки IMAP (modified UTF-7: &BBoEPgRABDcEOAQ9BDA-) → «Корзина»
mutf7_dec() {
  local s="$1" out="" seg dec
  while [[ "$s" =~ ^([^\&]*)\&([^-]*)-(.*)$ ]]; do
    out+="${BASH_REMATCH[1]}"; seg="${BASH_REMATCH[2]}"; s="${BASH_REMATCH[3]}"
    if [[ -z "$seg" ]]; then out+="&"
    else dec=$(printf '+%s-' "${seg//,//}" | iconv -f UTF-7 -t UTF-8 2>/dev/null) || dec="&$seg-"; out+="$dec"; fi
  done
  printf '%s' "$out$s"
}

# В каких папках старый сервер не отдал письма: «Корзина — 50, Архив — 2»
migrate_err_folders() {
  local n f out=""
  while read -r n f; do
    [[ -n "$f" ]] || continue
    out+="${out:+, }$(mutf7_dec "$f") — $n"
  done < <(sed -n 's/^Err [0-9]*\/[0-9]*: - msg \(.*\)\/[0-9]* {[0-9]*}.*could not be fetched.*/\1/p' "$1" 2>/dev/null \
    | sort | uniq -c | sort -rn | head -n 4)
  printf '%s' "$out"
}

# migrate_status [N] — последние N переносов (по умолчанию 5)
migrate_status() {
  local n="${1:-5}" f base ts u1 h1 u2 pid st moved skipped errs rc dts prog edirs
  hdr "📥 ПЕРЕНОС ПОЧТЫ"
  if ! compgen -G "$MIGRATE_DIR/*.info" >/dev/null; then note "Переносов ещё не было: js-mail migrate"; return 0; fi
  while read -r f; do
    base="${f%.info}"
    IFS=$'\t' read -r ts u1 h1 u2 <"$f"
    printf '   %s%s%s → %s%s%s  %s(%s, %s)%s\n' "$C_V" "$u1" "$C_0" "$C_V" "$u2" "$C_0" "$C_D" "$h1" "$(date -d "@$ts" '+%d.%m %H:%M')" "$C_0"
    if [[ -f "$base.done" ]]; then
      edirs=""
      IFS=$'\t' read -r dts rc moved skipped errs edirs <"$base.done"
      if [[ "$rc" == "0" ]]; then st="✅ завершён"; else st="⚠️  завершён с ошибками ($errs)"; fi
      note "   $st $(date -d "@$dts" '+%d.%m %H:%M'): перенесено $moved, уже были $skipped"
      [[ -z "$edirs" ]] || note "   ❗ старый сервер не отдал письма: $edirs"
      if [[ "$rc" == "115" ]] && grep -q 'nb_errors/max_errors' "$base.log" 2>/dev/null; then
        note "   Перенос остановился после 50 ошибок — остальные папки не перенесены. Запустите ещё раз:"
        note "   с версии 1.13.3 ошибки в одной папке не останавливают перенос, «Корзину» и «Спам» можно пропустить."
      fi
    elif pid=$(cat "$base.pid" 2>/dev/null) && kill -0 "$pid" 2>/dev/null; then
      prog=$(grep -aoE '[0-9]+/[0-9]+ msgs left' "$base.log" 2>/dev/null | tail -n 1 || true)
      note "   ⏳ идёт${prog:+: осталось ${prog% msgs left} писем}. Журнал: tail -f $base.log"
      note "   Остановить: js-mail migrate stop"
    else
      note "   ❓ прерван (сервер перезагружался?) — запустите перенос ещё раз, он докачает остальное"
    fi
  done < <(find "$MIGRATE_DIR" -maxdepth 1 -name '*.info' | sort -r | head -n "$n")
}

migrate_stop() {
  local c
  c=$(docker ps --format '{{.Names}}' | grep '^js-mail-migrate-' || true)
  [[ -n "$c" ]] || { ok "Сейчас перенос не идёт."; return 0; }
  # shellcheck disable=SC2086
  docker stop $c >/dev/null && ok "Перенос остановлен. Повторный запуск продолжит с того же места."
}

