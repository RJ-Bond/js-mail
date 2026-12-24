# Новости: строки JSON {id, ts, t — заголовок, b — текст} и, если заданы: k — вид (upd, work, warn, fest), cv — обложка
# (эмодзи или картинка img/nw-…), pin — закреплена до (время), aud — кому: {d: [домены], u: [адреса]}, ver — версия
# для «Что нового». Нет aud — видят все. Итог рассылки — NEWS_ST: id, доставлено, ошибок, всего, готово.
# Кто открыл, нажал кнопку и какая реакция — NEWS_EV: id, v|c|r, ящик, значение, время (администратор видит только числа).
NEWS_FILE="$BASE_DIR/news"
NEWS_ST="$BASE_DIR/news-sent"
NEWS_EV="$BASE_DIR/news-ev"
# Общее для jq: события новостей и «видит ли новость человек с адресами $ad»
NEWS_JQ='def evs: split("\n") | map(split("\t") | select(length >= 4));
  def seen_by($ad): (.aud // null) as $a | $a == null or any($ad[]; . as $x | (($a.u // []) | index($x)) != null or (($a.d // []) | index($x | sub("^.*@"; ""))) != null);
  def rx: [.[] | select(.[1] == "r")[3]] | group_by(.) | map({key: .[0], value: length}) | from_entries;'
news_json() { # [N] — последние новости для администратора, новые первыми: итог рассылки, просмотры, реакции
  local st='{}'
  [[ -s "$NEWS_FILE" ]] || { echo '[]'; return; }
  [[ -r "$NEWS_ST" ]] && st=$(jq -Rn '[inputs | split("\t") | {(.[0]): {ok: (.[1] | tonumber? // 0), bad: (.[2] | tonumber? // 0), tot: (.[3] | tonumber? // 0), done: (.[4] == "1")}}] | add // {}' "$NEWS_ST" 2>/dev/null || echo '{}')
  tail -n "${1:-20}" "$NEWS_FILE" | jq -sc --argjson st "$st" --rawfile ev <(cat "$NEWS_EV" 2>/dev/null) "$NEWS_JQ"'
    ($ev | evs) as $e | reverse | map(.id as $i | [$e[] | select(.[0] == $i)] as $x
      | . + {sent: ($st[$i] // null), st: {v: ([$x[] | select(.[1] == "v")] | length), c: ([$x[] | select(.[1] == "c")] | length)}, rx: ($x | rx)})' 2>/dev/null || echo '[]'
}
# Адреса человека: свой ящик и привязанные к нему
news_addrs() { # ЯЩИК → JSON-список
  { [[ -z "$1" ]] || printf '%s\n' "${1,,}"; [[ -z "$1" || ! -r "${BOX_LINKS:-}" ]] || awk -F'\t' -v o="${1,,}" '$1 == o {print $2}' "$BOX_LINKS"; } | jq -Rnc '[inputs | select(. != "")]'
}
# Лента человека: только то, что ему показывают; чужая новость не уходит с сервера.
# top — одна для «Моего ящика»: закреплённая (пока срок не вышел) или последняя, и сколько не открыто за месяц
news_feed() { # КТО ЯЩИК [N|top]
  local top=false n="${3:-30}"
  [[ "$n" != top ]] || { top=true; n=30; }
  if [[ ! -s "$NEWS_FILE" ]]; then if [[ $top == true ]]; then echo '{"n":null,"un":0}'; else echo '[]'; fi; return; fi
  jq -sc --arg w "$1" --argjson n "$n" --argjson top "$top" --argjson ad "$(news_addrs "$2")" --argjson now "$(date +%s)" --rawfile ev <(cat "$NEWS_EV" 2>/dev/null) "$NEWS_JQ"'
    ($ev | evs) as $e | map(select(seen_by($ad))) | reverse | .[0:$n]
    | map(.id as $i | [$e[] | select(.[0] == $i)] as $x | del(.aud, .ver)
      | . + {rx: ($x | rx), my: ([$x[] | select(.[1] == "r" and .[2] == $w)[3]][0] // ""), seen: any($x[]; .[1] == "v" and .[2] == $w)}
      | if (.pin // 0) > $now then . else del(.pin) end)
    | if $top then {n: ((map(select(.pin))[0]) // .[0] // null), un: (map(select((.seen | not) and .ts > $now - 2592000)) | length)} else . end' "$NEWS_FILE" 2>/dev/null \
    || { if [[ $top == true ]]; then echo '{"n":null,"un":0}'; else echo '[]'; fi; }
}
news_ev() { # ID v|c|r КТО ЗНАЧЕНИЕ — одна отметка каждого вида на человека; r без значения — убрать реакцию
  touch "$NEWS_EV"; chmod 600 "$NEWS_EV"
  # Просмотр и нажатие помним первое: время не сдвигается от повторов
  if [[ "$2" != r ]] && awk -F'\t' -v i="$1" -v k="$2" -v w="$3" '$1 == i && $2 == k && $3 == w {f = 1} END {exit !f}' "$NEWS_EV"; then return 0; fi
  { awk -F'\t' -v i="$1" -v k="$2" -v w="$3" '!($1 == i && $2 == k && $3 == w)' "$NEWS_EV"
    [[ "$2" == r && -z "$4" ]] || printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "${4:-1}" "$(date +%s)"; } >"$NEWS_EV.ev" && mv -f "$NEWS_EV.ev" "$NEWS_EV" && chmod 600 "$NEWS_EV"
}
# Отметки удалённых новостей и ничьи картинки старше двух недель (они могли остаться в черновике)
news_prune() {
  local f
  if [[ -s "$NEWS_EV" ]]; then
    { jq -r '"+" + .id' "$NEWS_FILE" 2>/dev/null; cat "$NEWS_EV"; } | awk -F'\t' 'substr($0, 1, 1) == "+" {k[substr($0, 2)] = 1; next} $1 in k' >"$NEWS_EV.pr" && mv -f "$NEWS_EV.pr" "$NEWS_EV" && chmod 600 "$NEWS_EV"
  fi
  while read -r f; do
    grep -qsF -- "${f##*/}" "$NEWS_FILE" "$NEWS_LATER" || rm -f "$f"
  done < <(find "$HOOK_DIR/app/img" -maxdepth 1 -name 'nw-*' -mtime +14 2>/dev/null)
  return 0
}
# Поля новости из запроса: только известные значения. Пустой выбор «кому» — ошибка, а не «всем»
news_extra() { # ARGS → JSON
  jq -c --arg d "$(mail_domains | tr '\n' ' ')" --argjson now "$(date +%s)" '
    ($d | ascii_downcase | split(" ") | map(select(. != ""))) as $dm | (.aud // null) as $a
    | {k: (.k // "" | if IN("upd", "work", "warn", "fest") then . else "" end),
       cv: (.cv // "" | tostring | if test("^img/nw-[0-9a-f]{24}\\.(jpg|png)$") or (length <= 8 and (explode | all(. > 127))) then . else "" end),
       pin: (.pin // 0 | tonumber? // 0 | floor | if . > $now and . < $now + 31622400 then . else 0 end),
       ver: (.ver // "" | tostring | if test("^[0-9]+\\.[0-9]+\\.[0-9]+$") then . else "" end),
       aud: (if $a == null then null else
         {d: [$a.d // [] | .[]? | tostring | ascii_downcase | select(. as $x | $dm | index($x))] | unique,
          u: [$a.u // [] | .[]? | tostring | ascii_downcase | select(test("^[^@\\s]{1,64}@[^@\\s]{1,190}$"))] | unique | .[0:300]} end)}
    | if .aud != null and (.aud.d + .aud.u | length) == 0 then error("aud") else . end
    | with_entries(select(.value != "" and .value != 0 and .value != null))' <<<"$1" 2>/dev/null
}
news_add() { # ЗАГОЛОВОК ТЕКСТ [ПОЛЯ] → id
  local id x="${3:-}"
  [[ -n "$x" ]] || x='{}'
  id=$(head -c 6 /dev/urandom | od -An -tx1 | tr -d ' \n')
  touch "$NEWS_FILE"; chmod 600 "$NEWS_FILE"
  { tail -n 99 "$NEWS_FILE"; jq -cn --arg id "$id" --arg t "$1" --arg b "$2" --argjson x "$x" --argjson ts "$(date +%s)" '$x + {id: $id, ts: $ts, t: $t, b: $b}'; } >"$NEWS_FILE.tmp" \
    && mv -f "$NEWS_FILE.tmp" "$NEWS_FILE" && chmod 600 "$NEWS_FILE"
  news_prune
  echo "$id"
}
news_edit() { # ID ЗАГОЛОВОК ТЕКСТ [ПОЛЯ] — дата, версия, отметки и итог рассылки остаются
  local x="${4:-}"
  [[ -n "$x" ]] || x='{}'
  [[ -s "$NEWS_FILE" ]] && grep -qF "\"id\":\"$1\"" "$NEWS_FILE" || return 1
  jq -c --arg id "$1" --arg t "$2" --arg b "$3" --argjson x "$x" 'if .id == $id then (if .ver then {ver: .ver} else {} end) + $x + {id: .id, ts: .ts, t: $t, b: $b, ed: (now | floor)} else . end' "$NEWS_FILE" >"$NEWS_FILE.tmp" \
    && mv -f "$NEWS_FILE.tmp" "$NEWS_FILE" && chmod 600 "$NEWS_FILE"
}
# Картинка новости: загружена как вложение письма (hook/up), здесь проверяется и переезжает к картинкам приложения.
# Имя случайное — без ссылки из новости её не найти
news_img_take() { # ВЛАДЕЛЕЦ ФАЙЛ → img/nw-….jpg; ошибка — текстом и код 1
  local f="$HOOK_DIR/up/$2" sz ext n
  [[ "$2" =~ ^[a-f0-9]{32}$ && -s "$f" && -r "$f.meta" && "$(jq -r '.o // ""' "$f.meta" 2>/dev/null)" == "$1" ]] || { echo "Картинка не найдена — выберите её ещё раз"; return 1; }
  sz=$(stat -c %s "$f")
  case "$(head -c 4 "$f" | od -An -tx1 | tr -d ' \n')" in ffd8ff*) ext=jpg ;; 89504e47) ext=png ;; *) ext="" ;; esac
  if [[ -z "$ext" ]] || (( sz > 4194304 )); then rm -f "$f" "$f.meta"; echo "Подойдёт JPEG или PNG до 4 МБ"; return 1; fi
  n="nw-$(openssl rand -hex 12).$ext"
  mkdir -p "$HOOK_DIR/app/img"
  mv -f "$f" "$HOOK_DIR/app/img/$n" && chmod 644 "$HOOK_DIR/app/img/$n" && touch "$HOOK_DIR/app/img/$n" || { echo "Не удалось сохранить картинку"; return 1; }
  rm -f "$f.meta"
  echo "img/$n"
}
# Что нового по версиям — заготовка новости: последние разделы CHANGELOG не новее установленной версии
news_changes() {
  # Проверка обновлений скачивает его, только когда вышла версия новее; здесь нужен и раздел установленной
  if [[ "$GITHUB_REPO_URL" != *"<USER>"* ]] && ! grep -qsxF "## $JS_VERSION" "$LATEST_CHANGELOG"; then
    fetch_changelog "$(script_fresh_url)" >/dev/null 2>&1 || true
  fi
  changelog_since 0.0.0 "$LATEST_CHANGELOG" 2>/dev/null | jq -Rsc --arg c "$JS_VERSION" --arg l "$(jq -r '.ver // empty' "$NEWS_FILE" 2>/dev/null | sort -V | tail -n 1)" '
    def nv: split(".") | map(tonumber? // 0);
    {cur: $c, last: $l, vers: (("\n" + .) | split("\n## ") | map(split("\n") | {v: (.[0] // "" | sub("\\s.*$"; "")), items: [.[1:][] | select(startswith("- ")) | .[2:] | gsub("`"; "")]})
      | map(select(.items != [] and (.v | nv) <= ($c | nv))) | .[0:12])}'
}
# Разметка новости → HTML MAX: **жирный**, __курсив__, ~~зачёркнутый~~, `код`, [текст](https://…), «- » в начале строки — пункт списка,
# «## » — заголовок раздела, «> » — плашка, «---» — черта; картинки и кнопки [[Текст|куда]] уходят вложениями.
# Сначала экранируем, потом расставляем только свои теги — чужой HTML из текста не пройдёт
news_html() {
  h "$1" | sed -E -e '/^!\[[^]]*\]\([^)]*\)[[:space:]]*$/d' -e '/^\[\[[^]]*\]\][[:space:]]*$/d' -e '/^## /{s/\*\*//g;s/^## (.*)$/**\1**/}' -e 's/^-{3,}[[:space:]]*$/———/' -e 's/^&gt; ?/▎ /' \
    -e 's#\[([^]]+)\]\((https://[^) "]+)\)#<a href="\2">\1</a>#g' \
    -e 's#\*\*([^*]+)\*\*#<b>\1</b>#g' -e 's#__([^_]+)__#<i>\1</i>#g' -e 's#~~([^~]+)~~#<s>\1</s>#g' -e 's#`([^`]+)`#<code>\1</code>#g' \
    -e 's#^[-*] #• #' | cat -s | sed -e '/./,$!d'
}
news_msg() { # ЗАГОЛОВОК ТЕКСТ [ВИД] — сообщение MAX
  local ic="📣" l out="" cut=""
  case "${3:-}" in upd) ic="🆕" ;; work) ic="🛠" ;; warn) ic="⚠️" ;; fest) ic="🎉" ;; esac
  # MAX принимает до 4000 знаков: длинную новость обрезаем по строке, чтобы не разорвать разметку
  while IFS= read -r l; do
    if (( ${#out} + ${#l} > 3300 )); then cut=1; break; fi
    out+="${out:+$'\n'}$l"
  done < <(news_html "$2")
  if [[ -n "$cut" ]]; then mx_msg "$ic" "$1" "$out" "" "<i>Продолжение — в мини-приложении, «Мой ящик» → «Новости».</i>"
  else mx_msg "$ic" "$1" "$out" "" "<i>Все новости — в мини-приложении, «Мой ящик».</i>"; fi
}
# Кнопки под сообщением: кнопки новости (ссылка или раздел приложения), «Открыть» и «Мой ящик»
news_kb() { # ТЕКСТ [ID]
  local bu="" l t g re='^\[\[([^]|]+)\|([^]|[:space:]]+)\]\][[:space:]]*$'
  local -a R=() L=()
  if [[ "${WEB_MAXAPP:-0}" == "1" ]] && web_on; then bu=$(bot_username 2>/dev/null); fi
  while IFS= read -r l; do
    [[ "$l" =~ $re ]] || continue
    t="${BASH_REMATCH[1]:0:40}"; g="${BASH_REMATCH[2]:0:300}"
    if [[ "$g" == https://* ]]; then R+=("$(kb_row "$t|$g")")
    elif [[ -n "$bu" && "$g" =~ ^[a-z]{2,12}$ ]]; then R+=("$(kb_row "$t|https://max.ru/$bu?startapp=g_${2:-0}_$g")"); fi
    (( ${#R[@]} < 3 )) || break
  done <<<"$1"
  [[ -z "$bu" || -z "${2:-}" ]] || L+=("📣 Открыть|https://max.ru/$bu?startapp=n_$2")
  kb "${R[@]}" "$(kb_row "${L[@]}" "📮 Мой ящик|u/home")"
}
# Обложка-картинка или первая картинка из текста — к сообщению. КНОПКИ JSON_НОВОСТИ → вложения
news_att() {
  local f tok=""
  f=$(jq -r '((.cv // "" | select(startswith("img/"))), (.b | split("\n")[] | capture("^!\\[[^\\]]*\\]\\((?<u>img/nw-[0-9a-f]{24}\\.(jpg|png))\\)\\s*$").u))' <<<"$2" 2>/dev/null | head -n 1)
  [[ "$f" =~ ^img/nw-[0-9a-f]{24}\.(jpg|png)$ && -s "$HOOK_DIR/app/$f" ]] && tok=$(max_img_token "$HOOK_DIR/app/$f")
  if [[ -n "$tok" ]]; then jq -cn --arg t "$tok" --argjson k "$1" '[{type: "image", payload: {token: $t}}] + $k'; else printf '%s' "$1"; fi
}
# Чаты пользователей MAX, которым адресована новость (пусто — всем): AUD_JSON
news_chats() {
  local a="${1:-}"
  [[ -n "$a" ]] || a=null
  jq -rn --argjson a "$a" --rawfile m <(cat "$MU_FILE" 2>/dev/null) --rawfile l <(cat "${BOX_LINKS:-/dev/null}" 2>/dev/null) "$NEWS_JQ"'
    ($l | split("\n") | map(split("\t") | select(length >= 2))) as $L
    | $m | split("\n")[] | split("\t") | select(length >= 3 and (.[1] | test("^(-?[0-9]+|u[0-9]+)$"))) | . as $r
    | select({aud: $a} | seen_by([$r[2]] + [$L[] | select(.[0] == $r[2])[1]])) | $r[1]' 2>/dev/null | sort -u
}
news_get() { jq -c --arg id "$1" 'select(.id == $id)' "$NEWS_FILE" 2>/dev/null | tail -n 1; }
# Новость к назначенному времени: одна, {t, b, ts, silent} и поля новости; отправляет цикл бота
NEWS_LATER="$BASE_DIR/news-later"
news_later_json() { if [[ -s "$NEWS_LATER" ]]; then jq -c . "$NEWS_LATER" 2>/dev/null || echo null; else echo null; fi; }
news_later_tick() {
  [[ -s "$NEWS_LATER" ]] || return 0
  local l ts id
  l=$(cat "$NEWS_LATER"); ts=$(jq -r '.ts // 0' <<<"$l" 2>/dev/null); [[ "$ts" =~ ^[0-9]+$ ]] || ts=0
  (( ts <= $(date +%s) )) || return 0
  max_configured || return 0
  # Сначала убираем: сбой посередине не должен разослать дважды
  rm -f "$NEWS_LATER"
  if (( $(date +%s) - ts > 43200 )); then
    notify_info "$(mx_msg "📣" "Новость не разослана" "Сервер был выключен в назначенное время: $(h "$(jq -r '.t' <<<"$l")")" "" "Отправить её можно вручную: «Настройки» → «Обновления» → «Новости».")"
    return 0
  fi
  id=$(news_add "$(jq -r '.t' <<<"$l")" "$(jq -r '.b' <<<"$l")" "$(jq -c 'del(.t, .b, .ts, .silent)' <<<"$l")")
  news_spawn "$id" "$(jq -r 'if .silent then 1 else 0 end' <<<"$l")"
  printf '%s новость по расписанию: %s\n' "$(date -Is)" "$id"
}
news_del() { # ID
  [[ -s "$NEWS_FILE" ]] || return 1
  jq -c --arg id "$1" 'select(.id != $id)' "$NEWS_FILE" >"$NEWS_FILE.tmp" && mv -f "$NEWS_FILE.tmp" "$NEWS_FILE" && chmod 600 "$NEWS_FILE"
  [[ -r "$NEWS_ST" ]] && tsv_del "$NEWS_ST" 1 "$1"
  news_prune
  return 0
}
news_spawn() { # ID [1 — без звука] — рассылка в фоне, не мешает другим операциям бота
  tsv_set "$NEWS_ST" "$1"$'\t'0$'\t'0$'\t'"$(news_chats "$(news_get "$1" | jq -c '.aud // null')" | wc -l)"$'\t'0
  if command -v systemd-run >/dev/null 2>&1; then
    systemd-run --quiet --collect --unit "js-mail-news-$(date +%s%N)" ${JS_MAX_API:+--setenv=JS_MAX_API="$JS_MAX_API"} \
      --setenv=MAX_SILENT="${2:-0}" "$LINK_PATH" bot news "$1" >/dev/null 2>&1 && return 0
  fi
  MAX_SILENT="${2:-0}" setsid "$LINK_PATH" bot news "$1" >>"$BOT_LOG" 2>&1 </dev/null &
}
news_send() { # ID — разослать новость тем, у кого ящик привязан к MAX (и кому она адресована)
  local id="$1" l b msg att chat ok=0 bad=0 tot
  l=$(news_get "$id"); [[ -n "$l" ]] || return 1
  b=$(jq -r '.b' <<<"$l")
  msg=$(news_msg "$(jq -r '.t' <<<"$l")" "$b" "$(jq -r '.k // ""' <<<"$l")")
  att=$(news_att "$(news_kb "$b" "$id")" "$l")
  local -a chats=()
  mapfile -t chats < <(news_chats "$(jq -c '.aud // null' <<<"$l")")
  tot=${#chats[@]}
  tsv_set "$NEWS_ST" "$id"$'\t'0$'\t'0$'\t'"$tot"$'\t'0
  for chat in "${chats[@]}"; do
    if max_send_to "$chat" "$msg" "$att" >/dev/null 2>&1; then ok=$(( ok + 1 )); else bad=$(( bad + 1 )); fi
    (( (ok + bad) % 10 )) || tsv_set "$NEWS_ST" "$id"$'\t'"$ok"$'\t'"$bad"$'\t'"$tot"$'\t'0
    sleep 0.3
  done
  tsv_set "$NEWS_ST" "$id"$'\t'"$ok"$'\t'"$bad"$'\t'"$tot"$'\t'1
  printf '%s новость %s разослана: %s из %s, ошибок %s\n' "$(date -Is)" "$id" "$ok" "$tot" "$bad"
}
# Действия с новостями в панели
web_news() { # ARGS ВЛАДЕЛЕЦ_ЗАГРУЗОК
  local args="$1" op nt nb nid x out at
  op=$(jq -r '.op // "list"' <<<"$args")
  case "$op" in
    list) ;;
    log) news_changes || werr "Список изменений не загрузился"; return ;;
    img)
      if out=$(news_img_take "$2" "$(jq -r '.f // ""' <<<"$args")"); then jq -cn --arg i "$out" '{ok: true, img: $i}'; else werr "$out"; fi
      return ;;
    unsched) rm -f "$NEWS_LATER"; news_prune ;;
    add|edit|test|sched)
      nt=$(jq -r '.t // "" | .[0:120]' <<<"$args"); nb=$(jq -r '.b // "" | .[0:6000]' <<<"$args")
      nt="${nt#"${nt%%[![:space:]]*}"}"
      [[ -n "$nt" && -n "${nb//[[:space:]]/}" ]] || { werr "Нужны заголовок и текст"; return; }
      x=$(news_extra "$args") && [[ -n "$x" ]] || { werr "Выберите, кому показать новость"; return; }
      if [[ "$op" == test ]]; then
        max_configured || { werr "Бот MAX не подключён"; return; }
        max_send "$(news_msg "$nt" "$nb" "$(jq -r '.k // ""' <<<"$x")")" "$(news_att "$(news_kb "$nb")" "$(jq -c --arg b "$nb" '. + {b: $b}' <<<"$x")")" >/dev/null 2>&1 || { werr "MAX не принял сообщение — проверьте разметку"; return; }
        jq -cn '{ok: true, test: true}'; return
      fi
      if [[ "$op" == sched ]]; then
        max_configured || { werr "Бот MAX не подключён"; return; }
        at=$(jq -r '.at // 0 | floor' <<<"$args" 2>/dev/null)
        [[ "$at" =~ ^[0-9]{1,12}$ ]] && (( at > $(date +%s) + 30 && at < $(date +%s) + 60 * 86400 )) || { werr "Выберите время в ближайшие 60 дней"; return; }
        ( umask 077; jq -cn --arg t "$nt" --arg b "$nb" --argjson x "$x" --argjson ts "$at" --argjson s "$(jq '.silent == true' <<<"$args")" '$x + {t: $t, b: $b, ts: $ts, silent: $s}' >"$NEWS_LATER.tmp" ) && mv -f "$NEWS_LATER.tmp" "$NEWS_LATER" || { werr "Не удалось сохранить"; return; }
      else
        if [[ "$op" == edit ]]; then
          nid=$(jq -r '.id // ""' <<<"$args")
          [[ "$nid" =~ ^[0-9a-f]{12}$ ]] && news_edit "$nid" "$nt" "$nb" "$x" || { werr "Новость не найдена"; return; }
        else nid=$(news_add "$nt" "$nb" "$x"); fi
        if [[ "$(jq -r '.send // false' <<<"$args")" == "true" ]] && max_configured; then
          news_spawn "$nid" "$( [[ "$(jq -r '.silent // false' <<<"$args")" == "true" ]] && echo 1 || echo 0)"
        fi
      fi ;;
    del|send)
      nid=$(jq -r '.id // ""' <<<"$args")
      [[ "$nid" =~ ^[0-9a-f]{12}$ && -n "$(news_get "$nid")" ]] || { werr "Новость не найдена"; return; }
      if [[ "$op" == del ]]; then news_del "$nid"
      else max_configured || { werr "Бот MAX не подключён"; return; }; news_spawn "$nid"; fi ;;
    *) werr "Неизвестное действие"; return ;;
  esac
  # mx — пользователи MAX с адресами: сколько получат сообщение при выбранном «кому»
  jq -cn --argjson l "$(news_later_json)" --slurpfile n <(news_json 30) --arg b "$(max_configured && echo 1)" \
    --rawfile m <(cat "$MU_FILE" 2>/dev/null) --rawfile lk <(cat "${BOX_LINKS:-/dev/null}" 2>/dev/null) '
    ($lk | split("\n") | map(split("\t") | select(length >= 2))) as $L
    | [$m | split("\n")[] | split("\t") | select(length >= 3 and (.[1] | test("^(-?[0-9]+|u[0-9]+)$"))) | . as $r | {c: $r[1], a: ([$r[2]] + [$L[] | select(.[0] == $r[2])[1]])}] as $mx
    | {ok: true, later: $l, news: $n[0], bot: ($b == "1"), users: ($mx | map(.c) | unique | length), mx: ($mx | map(.a))}'
}
# Открыл новость, нажал кнопку, поставил реакцию: КТО ЯЩИК ARGS
web_newsact() {
  local id op v
  id=$(jq -r '.id // ""' <<<"$3"); op=$(jq -r '.op // ""' <<<"$3"); v=$(jq -r '.v // ""' <<<"$3")
  [[ "$id" =~ ^[0-9a-f]{12}$ && "$op" =~ ^[vcr]$ && "$v" =~ ^(up|heart|party)?$ ]] || { werr "Неизвестное действие"; return; }
  # Отметить можно только новость, которую человек видит
  jq -e --arg i "$id" 'any(.[]; .id == $i)' >/dev/null 2>&1 <<<"$(news_feed "$1" "$2" 100)" || { werr "Новость не найдена"; return; }
  [[ "$op" == r ]] || v=1
  news_ev "$id" "$op" "$1" "$v"
  news_ev "$id" v "$1" 1
  jq -c --arg i "$id" '[.[] | select(.id == $i)][0] | {ok: true, rx: .rx, my: .my}' <<<"$(news_feed "$1" "$2" 100)"
}

# Переписка пользователя с администратором: строки JSON {ts, f: u — пользователь | a — админ, t}
ASK_DIR="$BASE_DIR/asks"
ask_log() { # UID u|a ТЕКСТ [ЯЩИК ИМЯ]
  [[ "$1" =~ ^([0-9]+|w[0-9a-f]{12})$ ]] || return 1
  local f="$ASK_DIR/$1"
  mkdir -p "$ASK_DIR" && chmod 700 "$ASK_DIR"
  [[ -z "${4:-}" ]] || printf '%s\t%s\n' "$4" "${5:-}" >"$f.who"
  { [[ -r "$f" ]] && tail -n 49 "$f"; jq -cn --arg f "$2" --arg t "$3" --argjson ts "$(date +%s)" '{ts: $ts, f: $f, t: $t}'; } >"$f.tmp" && mv -f "$f.tmp" "$f"
}
ask_unread() { # UID → {n, t}: ответы админа, которые пользователь ещё не видел
  local f="$ASK_DIR/$1" seen=0
  [[ -r "$f" ]] || { echo '{"n":0,"t":null}'; return; }
  [[ -r "$f.seen" ]] && read -r seen <"$f.seen"
  jq -cs --argjson s "${seen:-0}" '[.[] | select(.f == "a" and .ts > $s)] | {n: length, t: (last.t // null)}' "$f" 2>/dev/null || echo '{"n":0,"t":null}'
}
# Письмо от postmaster во «Входящие»: АДРЕС ТЕМА ТЕКСТ
mb_note() {
  local id r inb
  id=$(mb_resolve "$1"); [[ -n "$id" ]] || return 1
  r=$(jm "$(jq -cn --arg i "$id" '[["Mailbox/get", {accountId: $i, properties: ["role"]}, "0"]]')" 2>/dev/null) || return 1
  inb=$(jq -r '[.methodResponses[0][1].list[] | select(.role == "inbox")][0].id // empty' <<<"$r")
  [[ -n "$inb" ]] || return 1
  r=$(jm "$(jq -cn --arg i "$id" --arg b "$inb" --arg a "$1" --arg d "${1#*@}" --arg s "$2" --arg ts "$(date -u +%FT%TZ)" --argjson lb "$(letter_body note "$2" "$3")" '
    [["Email/set", {accountId: $i, create: {n: ({mailboxIds: {($b): true}, keywords: {}, receivedAt: $ts,
       from: [{name: "Администратор \($d)", email: ("postmaster@" + $d)}], to: [{email: $a}], subject: $s} + $lb)}}, "0"]]')" 2>/dev/null) || return 1
  jq -e '.methodResponses[0][1].created.n' >/dev/null <<<"$r"
}

