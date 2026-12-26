# ---- Быстрый читатель почты (контейнер js-mail-read) ---------------------------------
# Первый экран панели — это десяток запросов к Stalwart и разбор ответов. В bash на каждый шаг запускается программа,
# и экран собирался сотни миллисекунд; тот же разбор в одном работающем процессе Node — единицы.
# Права здесь прежние: кто и какой ящик может открыть, проверяет web_api, читатель получает готовый номер ящика.
#   • у контейнера нет сетевых портов — только unix-сокет в папке, доступной root;
#   • ключ Stalwart отдельный и только на чтение: изменить, удалить или отправить письмо им нельзя;
#   • не ответил — запрос выполняется прежним способом, человек этого не заметит.
# JS_READER=0 в окружении — не пользоваться читателем (так tests/web-api.sh сравнивает оба пути).
RD_NAME="js-mail-read"
RD_DIR="$BASE_DIR/reader"
RD_SOCK="$RD_DIR/sock/read.sock"
RD_UID=65534
RD_PERMS="authenticate impersonate jmapMailboxGet jmapEmailGet jmapEmailQuery jmapThreadGet jmapIdentityGet jmapVacationResponseGet jmapCalendarEventGet jmapCalendarEventQuery sysMailRuleGet sysAppPasswordGet sysAppPasswordQuery sysAccountGet sysAccountQuery sysDomainGet sysDomainQuery"
rd_on() { [[ "${JS_READER:-1}" != 0 ]] && web_on; }

rd_write_js() {
  cat >"$RD_DIR/reader.js.tmp" <<'RDEOF'
@@include ../reader/reader.js
RDEOF
  mv -f "$RD_DIR/reader.js.tmp" "$RD_DIR/reader.js"
}
# Ключ только на чтение; прежние ключи читателя удаляются. Чаще раза в час не пробуем
rd_key() {
  local r k old
  [[ -n "$STALWART_API_KEY" ]] || return 1
  [[ ! -e "$RD_DIR/key-try" ]] || (( $(date +%s) - $(stat -c %Y "$RD_DIR/key-try") >= 3600 )) || return 1
  touch "$RD_DIR/key-try"
  old=$(jm '[["x:ApiKey/get",{"ids":null},"0"]]' 2>/dev/null | jq -c '[.methodResponses[0][1].list[]? | select(.description == "js-mail reader") | .id]' 2>/dev/null) || old='[]'
  r=$(jm "$(jq -cn --arg p "$RD_PERMS" '[["x:ApiKey/set", {create: {r: {description: "js-mail reader", allowedIps: {"10.0.0.0/8": true, "172.16.0.0/12": true, "192.168.0.0/16": true},
        permissions: {"@type": "Replace", permissions: ($p | split(" ") | map({(.): true}) | add)}}}}, "0"]]')" 2>/dev/null) || return 1
  k=$(jq -r '.methodResponses[0][1].created.r.secret // empty' <<<"$r" 2>/dev/null)
  [[ "$k" =~ ^[A-Za-z0-9._=+/-]{20,200}$ ]] || return 1
  ( umask 077; printf '%s\n' "$k" >"$RD_DIR/key.tmp" ) && chown "0:$RD_UID" "$RD_DIR/key.tmp" && chmod 640 "$RD_DIR/key.tmp" && mv -f "$RD_DIR/key.tmp" "$RD_DIR/key" || return 1
  [[ "${old:-[]}" == '[]' ]] || jm "$(jq -cn --argjson o "$old" '[["x:ApiKey/set", {destroy: $o}, "0"]]')" >/dev/null 2>&1 || true
  printf '%s' "$RD_PERMS" >"$RD_DIR/key.perms"
  rm -f "$RD_DIR/key-try"
}
# Запрос читателю: тело — JSON на stdin; ответ — в stdout, код 1 — выполнять прежним способом.
# Не ответил вовсе — полминуты не спрашиваем: зависший читатель не должен задерживать каждый экран
rd_call() {
  local t=0
  [[ -S "$RD_SOCK" && "${JS_READER:-1}" != 0 ]] || return 1
  [[ -r "$RD_DIR/skip" ]] && read -r t <"$RD_DIR/skip"
  [[ "$t" =~ ^[0-9]+$ ]] && (( EPOCHSECONDS - t < 30 && EPOCHSECONDS >= t )) && return 1
  curl -q -sS -f -m 6 --connect-timeout 1 --unix-socket "$RD_SOCK" -H 'Content-Type: application/json' -H 'Expect:' --data-binary @- http://reader/ 2>/dev/null && return 0
  # 22 — читатель ответил отказом по этому запросу: он жив, остальные запросы ему по силам
  (( $? != 22 )) || return 1
  printf '%s\n' "$EPOCHSECONDS" >"$RD_DIR/skip" 2>/dev/null
  return 1
}
rd_ping() { rm -f "$RD_DIR/skip"; [[ "$(rd_call <<<'{"op":"ping"}')" == '{"ok":true}' ]]; }

# Контейнер запущен на текущем образе и с текущими настройками — иначе пересоздаётся
rd_container() {
  local want cfg tz i
  rd_on || { rd_remove; return 0; }
  want=$(docker image inspect -f '{{.Id}}' "$NPM_IMAGE" 2>/dev/null) || return 1
  mkdir -p "$RD_DIR/sock"; chown "0:$RD_UID" "$RD_DIR"; chmod 750 "$RD_DIR"; chown "$RD_UID:0" "$RD_DIR/sock"; chmod 700 "$RD_DIR/sock"
  rd_write_js; chmod 644 "$RD_DIR/reader.js"
  # Ключа нет или новой версии нужны другие права — новый ключ; не вышло — работаем с прежним
  [[ -s "$RD_DIR/key" && "$(cat "$RD_DIR/key.perms" 2>/dev/null)" == "$RD_PERMS" ]] || rd_key || [[ -s "$RD_DIR/key" ]] || return 1
  # Дни в «письмах за неделю» — по часам сервера
  tz=$(readlink -f /etc/localtime 2>/dev/null); tz="${tz#*/zoneinfo/}"; [[ "$tz" =~ ^[A-Za-z0-9_+/-]{1,60}$ ]] || tz=UTC
  cfg=$( { printf '%s\n' "$want" "$tz" 1; cat "$RD_DIR/reader.js"; } | sha256sum | cut -c1-16)
  if [[ "$(docker inspect -f '{{index .Config.Labels "js.cfg"}}' "$RD_NAME" 2>/dev/null)" != "$cfg" ]] || ! container_running "$RD_NAME"; then
    docker rm -f "$RD_NAME" >/dev/null 2>&1 || true
    docker run -d --name "$RD_NAME" --network proxy-net --restart unless-stopped --user "$RD_UID:$RD_UID" \
      --read-only --cap-drop ALL --security-opt no-new-privileges --pids-limit 64 --memory 160m \
      --log-opt max-size=1m --log-opt max-file=2 --label "js.cfg=$cfg" -e "TZ=$tz" \
      -v "$RD_DIR:/rd:ro" -v "$RD_DIR/sock:/rd/sock" --entrypoint node "$NPM_IMAGE" /rd/reader.js >/dev/null || return 1
  fi
  for i in 1 2 3 4 5 6; do rd_ping && return 0; sleep 0.5; done
  # Работает, но почту не читает — ключ отозван: делаем новый
  rd_key && { sleep 0.2; rd_ping; }
}
rd_remove() {
  docker rm -f "$RD_NAME" >/dev/null 2>&1 || true
  rm -f "$RD_SOCK"
}
