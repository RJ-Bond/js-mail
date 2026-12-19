# ============================================================================
# Копирование писем между своими ящиками (JMAP Email/copy, внутри сервера)
# ============================================================================
COPY_DIR="$BASE_DIR/copy"

# Папки ящика: «id<TAB>роль<TAB>путь» (путь — «Родитель/Папка»)
mb_folders() {
  jm "$(jq -cn --arg a "$1" '[["Mailbox/get", {accountId: $a, properties: ["name", "parentId", "role"]}, "0"]]')" \
    | jq -r '.methodResponses[0][1].list as $l | ($l | map({(.id): .}) | add // {}) as $m
      | def path(x): if (x.parentId // null) != null and $m[x.parentId] then path($m[x.parentId]) + "/" + x.name else x.name end;
      $l[] | [.id, (.role // "-"), path(.)] | join("\t")'
}

# copy_box ЯЩИК ПУТЬ — папка в ящике-получателе (создаётся при необходимости); id в COPY_ID.
# Уже известные папки — в COPY_BOXES (в формате mb_folders)
copy_box() {
  local acc="$1" path="$2" id parent="" cur="" part r
  local -a parts=()
  COPY_ID=""
  IFS='/' read -ra parts <<<"$path"
  for part in "${parts[@]}"; do
    [[ -n "$part" ]] || continue
    cur="${cur:+$cur/}$part"
    id=$(awk -F'\t' -v p="$cur" '$3 == p { print $1; exit }' <<<"$COPY_BOXES")
    if [[ -z "$id" ]]; then
      r=$(jm "$(jq -cn --arg a "$acc" --arg n "$part" --arg p "$parent" \
        '[["Mailbox/set", {accountId: $a, create: {n: {name: $n, parentId: (if $p == "" then null else $p end)}}}, "0"]]')") || return 1
      id=$(jq -r '.methodResponses[0][1].created.n.id // empty' <<<"$r")
      [[ -n "$id" ]] || return 1
      COPY_BOXES+=$'\n'"$id"$'\t'"-"$'\t'"$cur"
    fi
    parent="$id"
  done
  COPY_ID="$parent"
  [[ -n "$COPY_ID" ]]
}

# copy_folder ОТКУДА КУДА ПАПКА_ИСТОЧНИКА ПАПКА_ПОЛУЧАТЕЛЯ copy|move — пачками по 50;
# счётчики в CP_DONE, CP_DUP, CP_FAIL. Письмо, которое уже есть у получателя (тот же
# Message-ID), Stalwart не дублирует — поэтому повторный запуск безопасен.
copy_folder() {
  local fid="$1" tid="$2" sb="$3" tb="$4" mode="$5" pos=0 r ids cnt cr made dk dn nf mv=false
  [[ "$mode" == "move" ]] && mv=true
  while true; do
    r=$(jm "$(jq -cn --arg a "$fid" --arg b "$sb" --argjson p "$pos" \
      '[["Email/query", {accountId: $a, filter: {inMailbox: $b}, sort: [{property: "receivedAt", isAscending: true}], position: $p, limit: 50}, "0"]]')") || { CP_FAIL=$(( CP_FAIL + 1 )); return 1; }
    ids=$(jq -c '.methodResponses[0][1].ids // []' <<<"$r")
    cnt=$(jq 'length' <<<"$ids")
    (( cnt > 0 )) || break
    # Уже скопированные раньше (учёт в CP_STATE): у писем без Message-ID Stalwart дубли не узнаёт
    local seen=0 x
    if [[ "$mv" != true && -n "${CP_STATE:-}" ]]; then
      local -a cpkeep=()
      while read -r x; do
        if [[ -n "${CP_SEEN[$x]:-}" ]]; then seen=$(( seen + 1 )); else cpkeep+=("$x"); fi
      done < <(jq -r '.[]' <<<"$ids")
      CP_DUP=$(( CP_DUP + seen ))
      if (( ${#cpkeep[@]} == 0 )); then pos=$(( pos + cnt )); continue; fi
      ids=$(printf '%s\n' "${cpkeep[@]}" | jq -Rsc 'split("\n") | map(select(length > 0))')
    fi
    cr=$(jq -c --arg b "$tb" '[to_entries[] | {key: ("c\(.key)"), value: {id: .value, mailboxIds: {($b): true}}}] | from_entries' <<<"$ids")
    r=$(st_jmap "$(jq -cn --argjson u "$JMAP_USING" --arg f "$fid" --arg a "$tid" --argjson c "$cr" --argjson mv "$mv" \
      '{using: $u, methodCalls: [["Email/copy", {fromAccountId: $f, accountId: $a, create: $c, onSuccessDestroyOriginal: $mv}, "0"]]}')" 2>&1) || r='{}'
    made=$(jq '[.methodResponses[]? | select(.[0] == "Email/copy") | .[1].created // {} | length] | add // 0' <<<"$r" 2>/dev/null || echo 0)
    dk=$(jq -c '[.methodResponses[]? | select(.[0] == "Email/copy") | .[1].notCreated // {} | to_entries[] | select(.value.type == "alreadyExists") | .key | ltrimstr("c") | tonumber]' <<<"$r" 2>/dev/null || echo '[]')
    dn=$(jq 'length' <<<"$dk")
    nf=$(( cnt - seen - made - dn )); (( nf >= 0 )) || nf=0
    if [[ "$mv" != true && -n "${CP_STATE:-}" ]]; then
      while read -r x; do [[ -n "$x" ]] && { CP_SEEN[$x]=1; echo "$x" >>"$CP_STATE"; }; done < <(jq -r --argjson ids "$ids" \
        '[.methodResponses[]? | select(.[0] == "Email/copy") | .[1] | ((.created // {} | keys[]), (.notCreated // {} | to_entries[] | select(.value.type == "alreadyExists") | .key)) | ltrimstr("c") | tonumber | $ids[.]] | .[]' <<<"$r" 2>/dev/null)
    fi
    CP_DONE=$(( CP_DONE + made )); CP_DUP=$(( CP_DUP + dn )); CP_FAIL=$(( CP_FAIL + nf ))
    if [[ "$mv" == true ]]; then
      # Уже лежащие у получателя письма при переносе тоже убираем из источника
      if (( dn > 0 )); then
        jm "$(jq -cn --arg a "$fid" --argjson ids "$ids" --argjson k "$dk" '[["Email/set", {accountId: $a, destroy: [$k[] as $i | $ids[$i]]}, "0"]]')" >/dev/null 2>&1 || true
      fi
      pos=$(( pos + nf ))
    else
      pos=$(( pos + cnt ))
    fi
    printf '  …%s: скопировано %s, уже были %s, ошибок %s\n' "$(date +%H:%M:%S)" "$CP_DONE" "$CP_DUP" "$CP_FAIL"
    copy_tick
  done
}

# copy_tick — ход копирования: файл ЗАДАНИЕ.prog и, раз в 10 секунд, правка сообщения «⏳ Копирую…» в MAX
copy_tick() {
  local n=$(( CP_DONE + CP_DUP + CP_FAIL )) t=${CP_TOTAL:-0} p=0 now
  (( t > 0 )) && { p=$(( n * 100 / t )); (( p <= 100 )) || p=100; }
  [[ -z "${CP_JOB:-}" ]] || printf '%s\t%s\n' "$n" "$t" >"$CP_JOB.prog" 2>/dev/null || true
  [[ -n "${C_CHAT:-}" && -n "${C_MID:-}" ]] || return 0
  now=$(date +%s)
  (( now - ${CP_TICK:-0} >= 10 )) || return 0
  CP_TICK=$now
  local verb="Копирую"; [[ "${C_MODE:-}" == "move" ]] && verb="Переношу"
  local body
  body=$(jq -cn --arg t "$(mx_msg "⏳" "$verb письма… $( (( t > 0 )) && echo "$p%")" \
      "📤 $(h "$(nolink "$C_FROM")") → 📮 $(h "$(nolink "$C_TO")")" \
      "$( (( t > 0 )) && echo "$(tbar "$n" "$t" 10 p) $n из $t" || echo "Обработано: $n")" \
      "✉️ Новых: $CP_DONE · уже были: $CP_DUP$( (( CP_FAIL > 0 )) && echo " · ошибок: $CP_FAIL")" \
      "Когда закончится, это сообщение обновится.")" '{text: $t, format: "html", attachments: []}')
  bot_api PUT "/messages?message_id=$(jq -rn --arg m "$C_MID" '$m | @uri')" "$body" >/dev/null 2>&1 || true
}

# Фоновое задание (js-mail copy-run ЗАДАНИЕ): настройки в ЗАДАНИЕ.env
mb_copy_run() (
  local job="$1" fid tid src id role path tb rc=0 t0
  [[ -f "$job.env" ]] || die "Нет задания $job"
  local C_FROM="" C_TO="" C_MODE=copy C_DEST="" C_ALL=0 C_CHAT="" C_MID=""
  # shellcheck disable=SC1090
  . "$job.env"
  echo "$BASHPID" >"$job.pid"
  exec >>"$job.log" 2>&1
  t0=$(date +%s)
  printf '=== %s: %s → %s (%s%s)\n' "$(date '+%d.%m.%Y %H:%M:%S')" "$C_FROM" "$C_TO" "$C_MODE" "${C_DEST:+, в папку «$C_DEST»}"
  CP_DONE=0; CP_DUP=0; CP_FAIL=0; COPY_BOXES=""; CP_TOTAL=0; CP_JOB=""; CP_TICK=0
  fid=$(mb_resolve "$C_FROM"); tid=$(mb_resolve "$C_TO")
  # Учёт скопированного для пары ящиков и папки назначения: повтор не создаёт дублей
  declare -gA CP_SEEN=()
  CP_STATE="$COPY_DIR/seen-$(printf '%s' "$fid>$tid>$C_DEST" | sha256sum | cut -c1-16)"
  if [[ -r "$CP_STATE" ]]; then local x; while read -r x; do [[ -n "$x" ]] && CP_SEEN[$x]=1; done <"$CP_STATE"; fi
  if [[ -z "$fid" || -z "$tid" ]]; then
    echo "Ящика нет: $C_FROM или $C_TO"; rc=1
  else
    src=$(mb_folders "$fid" | sort -t$'\t' -k3) || rc=1
    COPY_BOXES=$(mb_folders "$tid") || rc=1
    # Сколько писем всего — для хода копирования в процентах
    CP_TOTAL=$(jm "$(jq -cn --arg a "$fid" '[["Mailbox/get", {accountId: $a, properties: ["role", "totalEmails"]}, "0"]]')" 2>/dev/null \
      | jq --arg all "$C_ALL" '[.methodResponses[0][1].list[] | select($all == "1" or ((.role // "") | IN("trash", "junk") | not)) | .totalEmails // 0] | add // 0' 2>/dev/null || echo 0)
    CP_JOB="$job"; CP_TICK=$(date +%s)
    copy_tick
  fi
  if (( rc == 0 )); then
    while IFS=$'\t' read -r id role path; do
      [[ -n "$id" ]] || continue
      if [[ "$C_ALL" != "1" && ( "$role" == "trash" || "$role" == "junk" ) ]]; then echo "Пропускаю «$path»"; continue; fi
      tb=""
      if [[ -z "$C_DEST" ]]; then
        [[ "$role" == "-" ]] || tb=$(awk -F'\t' -v r="$role" '$2 == r { print $1; exit }' <<<"$COPY_BOXES")
        if [[ -z "$tb" ]] && copy_box "$tid" "$path"; then tb="$COPY_ID"; fi
      elif copy_box "$tid" "$C_DEST/$path"; then tb="$COPY_ID"; fi
      if [[ -z "$tb" ]]; then echo "Не удалось создать папку для «$path»"; CP_FAIL=$(( CP_FAIL + 1 )); continue; fi
      echo "«$path»:"
      copy_folder "$fid" "$tid" "$id" "$tb" "$C_MODE" || true
    done <<<"$src"
  fi
  (( CP_FAIL == 0 )) || rc=1
  printf '%s\t%s\t%s\t%s\t%s\n' "$(date +%s)" "$rc" "$CP_DONE" "$CP_DUP" "$CP_FAIL" >"$job.done"
  rm -f "$job.pid" "$job.env" "$job.prog"
  printf '=== итог: скопировано %s, уже были %s, ошибок %s\n' "$CP_DONE" "$CP_DUP" "$CP_FAIL"
  local verb="Письма скопированы" icon="📦" took
  [[ "$C_MODE" == "move" ]] && verb="Письма перенесены"
  (( rc == 0 )) || { verb="$verb с ошибками"; icon="⚠️"; }
  took=$(( $(date +%s) - t0 ))
  local -a L=("📤 $(h "$C_FROM") → 📮 $(h "$C_TO")$([[ -n "$C_DEST" ]] && printf ' (папка «%s»)' "$(h "$C_DEST")")"
    "✉️ $( [[ "$C_MODE" == "move" ]] && echo Перенесено || echo Скопировано): <b>$CP_DONE</b> · уже были: $CP_DUP$( (( CP_FAIL > 0 )) && echo " · ошибок: $CP_FAIL")")
  (( took < 60 )) || L+=("⏱ Заняло $(dur "$took")")
  (( rc == 0 )) || L+=("📄 <code>$(h "$job.log")</code>" "Повторный запуск докопирует остальное без дублей.")
  if [[ -n "$C_CHAT" ]]; then
    bot_done "$C_CHAT" "$C_MID" "$(mx_msg "$icon" "$verb" "${L[@]}")" "$(kb "$(kb_row "📮 $C_TO|e/mb:$C_TO" "🏠 Панель|menu")")"
  elif (( rc == 0 )); then
    notify_info "$(mx_msg "$icon" "$verb" "${L[@]}")" "" full
  else
    notify "$(mx_msg "$icon" "$verb" "${L[@]}")"
  fi
  find "$COPY_DIR" -maxdepth 1 -name '*.info' -printf '%f\n' 2>/dev/null | sort -r | tail -n +11 \
    | while read -r f; do rm -f "$COPY_DIR/${f%.info}".*; done
)

copy_running() {
  local p
  for p in "$COPY_DIR"/*.pid; do
    [[ -r "$p" ]] && kill -0 "$(cat "$p")" 2>/dev/null && return 0
  done
  return 1
}

# mb_copy_start ОТКУДА КУДА copy|move ПАПКА(пусто — в те же папки) ВСЕ(0|1) [ЧАТ MID]
mb_copy_start() {
  local job
  copy_running && { echo "уже идёт другое копирование — дождитесь его окончания (js-mail mailbox copy status)"; return 1; }
  mkdir -p "$COPY_DIR"; chmod 700 "$COPY_DIR"
  job="$COPY_DIR/$(date +%Y%m%d-%H%M%S)"
  { printf 'C_FROM=%q\nC_TO=%q\nC_MODE=%q\nC_DEST=%q\nC_ALL=%q\n' "$1" "$2" "$3" "$4" "$5"
    printf 'C_CHAT=%q\nC_MID=%q\n' "${6:-}" "${7:-}"; } >"$job.env"
  printf '%s\t%s\t%s\t%s\t%s\n' "$(date +%s)" "$1" "$2" "$3" "${4:--}" >"$job.info"
  if command -v systemd-run >/dev/null 2>&1 \
     && systemd-run --quiet --collect --unit "js-mail-copy-${job##*/}" ${JS_MAX_API:+--setenv=JS_MAX_API="$JS_MAX_API"} \
          "$LINK_PATH" copy-run "$job" >/dev/null 2>&1; then
    :
  else
    setsid "$LINK_PATH" copy-run "$job" </dev/null >/dev/null 2>&1 &
  fi
  printf '%s' "$job"
}

copy_status() {
  local f base ts fr to mode dest dts rc cdone dup fail prog
  hdr "📦 КОПИРОВАНИЕ ПИСЕМ МЕЖДУ ЯЩИКАМИ"
  if ! compgen -G "$COPY_DIR/*.info" >/dev/null; then note "Копирований ещё не было: js-mail mailbox copy <откуда> <куда>"; return 0; fi
  while read -r f; do
    base="${f%.info}"
    IFS=$'\t' read -r ts fr to mode dest <"$f"
    printf '   %s%s%s → %s%s%s  %s(%s%s, %s)%s\n' "$C_V" "$fr" "$C_0" "$C_V" "$to" "$C_0" "$C_D" \
      "$([[ "$mode" == move ]] && echo перенос || echo копия)" "$([[ "$dest" != "-" ]] && echo " в «$dest»")" "$(date -d "@$ts" '+%d.%m %H:%M')" "$C_0"
    if [[ -f "$base.done" ]]; then
      IFS=$'\t' read -r dts rc cdone dup fail <"$base.done"
      if [[ "$rc" == "0" ]]; then note "   ✅ $(date -d "@$dts" '+%d.%m %H:%M'): готово $cdone, уже были $dup"
      else note "   ⚠️  $(date -d "@$dts" '+%d.%m %H:%M'): готово $cdone, уже были $dup, ошибок $fail — журнал $base.log"; fi
    elif [[ -r "$base.pid" ]] && kill -0 "$(cat "$base.pid")" 2>/dev/null; then
      prog=$(grep -a '^  …' "$base.log" 2>/dev/null | tail -n 1 | sed 's/^  …[0-9:]*: //')
      local pn=0 pt=0
      [[ -r "$base.prog" ]] && IFS=$'\t' read -r pn pt <"$base.prog"
      if (( pt > 0 )); then
        note "   ⏳ $(tbar_txt "$pn" "$pt" 20) $pn из $pt ($(( pn * 100 / pt > 100 ? 100 : pn * 100 / pt ))%)${prog:+ · $prog}"
      else
        note "   ⏳ идёт${prog:+: $prog}"
      fi
    else
      note "   ❓ прервано — запустите ещё раз, дубли не появятся"
    fi
  done < <(find "$COPY_DIR" -maxdepth 1 -name '*.info' | sort -r | head -n 5)
}

# js-mail mailbox copy <откуда> <куда> [--move] [--merge] [--all] [--into=Папка] | status
mb_copy() {
  local from="${1:-}" to="${2:-}" mode=copy merge=0 all=0 dest="" a job c
  if [[ "$from" == "status" ]]; then copy_status; return 0; fi
  shift 2 2>/dev/null || shift $#
  for a in "$@"; do
    case "$a" in
      --move) mode=move ;; --merge) merge=1 ;; --all) all=1 ;;
      --into=*) dest="${a#--into=}" ;;
      *) die "Использование: js-mail mailbox copy <откуда> <куда> [--move] [--merge] [--all] [--into=Папка] | status" ;;
    esac
  done
  mb_need_stalwart
  if [[ -z "$from" || -z "$to" ]]; then
    has_tty || die "Использование: js-mail mailbox copy <откуда> <куда> [--move] [--merge]"
    note "Письма копируются внутри сервера, пароли ящиков не нужны. Повторный запуск не создаёт дублей."
    [[ -n "$from" ]] || ask from "Из какого ящика"
    [[ -n "$to" ]] || ask to "В какой ящик"
    printf '  1) 📁 Копия в отдельную папку «Из %s»\n  2) 🔀 Копия в те же папки (Входящие → Входящие…)\n  3) 📦 Перенести: в те же папки, из старого ящика удалить\n' "$(mb_addr "$from")"
    ask c "Как копировать" "1"
    case "$c" in 2) merge=1 ;; 3) merge=1; mode=move ;; 1) ;; *) die "Неверный выбор." ;; esac
    confirm "Копировать и «Корзину» со «Спамом»?" && all=1
  fi
  from=$(mb_addr "$from"); to=$(mb_addr "$to")
  [[ "$from" != "$to" ]] || die "Это один и тот же ящик."
  mb_find "$from" >/dev/null; mb_find "$to" >/dev/null
  (( merge )) || [[ -n "$dest" ]] || dest="Из $from"
  (( merge )) && dest=""
  [[ "$dest" != */* ]] || die "Имя папки без «/»."
  if [[ "$mode" == "move" && "${ASSUME_YES:-0}" != "1" ]] && has_tty; then
    confirm "Перенести письма $from → $to? Из $from они будут удалены." || { log "Отменено."; return 0; }
  fi
  job=$(mb_copy_start "$from" "$to" "$mode" "$dest" "$all") || die "$job"
  ok "$([[ "$mode" == move ]] && echo Перенос || echo Копирование) $from → $to${dest:+ (в папку «$dest»)} запущено в фоне."
  note "Ход: js-mail mailbox copy status · журнал: $job.log"
  if max_configured; then note "Когда закончится, придёт сообщение в MAX."; fi
}

