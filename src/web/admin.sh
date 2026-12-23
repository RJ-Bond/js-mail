# ============================================================================
# Админка мини-приложения: очередь, «Где письмо?», блокировки IP, восстановление ящика из бэкапа,
# «Что нового» и откат JS Mail, статистика, действия над многими ящиками, журнал действий,
# уведомления (в приложении и пуш), помощники-администраторы домена, шаблоны ящиков
# ============================================================================
NOTIF_LOG="$BASE_DIR/notif.log"
DADM_FILE="$BASE_DIR/dom-admins"
BOX_TPL_FILE="$BASE_DIR/box-tpls.json"
BOX_RESTORE_STATE="$BASE_DIR/box-restore.json"

# ISO-время Stalwart → unix (дробные секунды отбрасываются)
# shellcheck disable=SC2016
JQ_TS='def ts: (. // "" | tostring | sub("\\.[0-9]+"; "") | fromdateiso8601? // 0);'

# ---- 1. Очередь отправки ------------------------------------------------------
web_queue() {
  local op id n
  op=$(jq -r '.op // "list"' <<<"$1"); id=$(jq -r '.id // "" | tostring' <<<"$1")
  case "$op" in
    list)
      st_cli query queuedmessage --fields id,createdAt,nextRetry,returnPath,size,recipients --json 2>/dev/null \
        | jq -sc "$JQ_TS"'[.[] | select(.id) | {id, ts: (.createdAt | ts), next: (.nextRetry | ts), from: (.returnPath // ""), size: (.size // 0),
            rc: [(.recipients // {}) | to_entries[] | {a: .key, st: (.value.status["@type"] // "?"),
              err: ((.value.status.errorMessage // .value.status.responseMessage // .value.status.reason // .value.status.details // "") | tostring | .[0:400]),
              n: (.value.retryNum // .value.retryCount // 0)}]}] | sort_by(-.ts) | .[0:200] | {list: .}' 2>/dev/null \
        || jq -cn '{list: []}' ;;
    retry)
      if [[ "$id" == all ]]; then n=$(st_queue_retry)
      else
        [[ "$id" =~ ^[A-Za-z0-9]{1,40}$ ]] || { werr "Нет такого письма"; return; }
        st_cli update queuedmessage "$id" --field "nextRetry=$(date -u +%Y-%m-%dT%H:%M:%SZ)" >/dev/null 2>&1 || { werr "Письмо уже ушло или удалено"; return; }
        n=1
      fi
      jq -cn --argjson n "${n:-0}" '{ok: true, message: (if $n == 0 then "Очередь пуста" else "Отправляю снова: \($n)" end)}' ;;
    del)
      [[ "$id" =~ ^[A-Za-z0-9]{1,40}$ ]] || { werr "Нет такого письма"; return; }
      st_cli delete queuedmessage --ids "$id" >/dev/null 2>&1 || { werr "Письмо уже ушло или удалено"; return; }
      jq -cn '{ok: true, message: "Письмо убрано из очереди — отправитель получит уведомление о недоставке"}' ;;
    *) werr "Неизвестное действие" ;;
  esac
}

# ---- 2. «Где письмо?» — журнал Stalwart по адресу за период ---------------------
web_trace() {
  local a h tmp rows
  a=$(jq -r '.q // "" | ascii_downcase | gsub("^\\s+|\\s+$"; "")' <<<"$1")
  h=$(jq -r '.h // 24 | tonumber? // 24 | floor' <<<"$1")
  [[ "$h" =~ ^(1|6|24|72|168)$ ]] || h=24
  valid_email "$a" || { werr "Укажите адрес целиком, например ivan@mail.ru"; return; }
  container_running stalwart-mail || { werr "Почтовый сервер не запущен"; return; }
  tmp=$(mktemp) || { werr "Нет места на сервере"; return; }
  docker logs --since "${h}h" stalwart-mail >"$tmp" 2>&1 || true
  rows=$(maillog_parse "$a" "$tmp" | tail -n 300)
  rm -f "$tmp"
  printf '%s\n' "$rows" | awk -F'\t' 'NF >= 3' \
    | while IFS=$'\t' read -r t ic tx; do printf '%s\t%s\t%s\n' "$(date -d "$t" +%s 2>/dev/null || echo 0)" "$ic" "$tx"; done \
    | jq -Rsc --arg a "$a" --argjson h "$h" '[split("\n")[] | select(length > 0) | split("\t") | {t: (.[0] | tonumber? // 0), ic: .[1], tx: .[2]}] | reverse | {q: $a, h: $h, list: .}'
}

# ---- 2а. Журнал отправки: кто, кому, когда, доставлено ли --------------------------
# Из журнала Stalwart: письма, отправленные ящиками сервера (вход по паролю), и что стало с каждым
# получателем — доставлено (на какой сервер), ждёт повтора (почему) или окончательный отказ.
sendlog_parse() { # ФАЙЛ_ЖУРНАЛА → «время<TAB>от<TAB>кому<TAB>ok|wait|fail<TAB>подробности»
  awk '
    function fld(k,   r) {
      if (match(L, " " k " = \"[^\"]*\"")) { r = substr(L, RSTART, RLENGTH); sub(/^[^"]*"/, "", r); sub(/"$/, "", r); return r }
      if (match(L, " " k " = \\[[^]]*\\]")) { r = substr(L, RSTART, RLENGTH); sub(/^[^[]*\[/, "", r); sub(/\]$/, "", r); gsub(/"/, "", r); gsub(/, */, ",", r); return r }
      if (match(L, " " k " = [^,]*")) { r = substr(L, RSTART, RLENGTH); sub(/^[^=]*= /, "", r); return r }
      return ""
    }
    function why() { r0 = fld("details"); if (r0 == "") r0 = fld("reason"); if (r0 == "") r0 = fld("causedBy"); return r0 }
    { L = $0 }
    / \(queue\.authenticated-message-queued\) / {
      q = fld("queueId"); f = fld("from"); n = split(fld("to"), T, ",")
      for (i = 1; i <= n; i++) { k = q SUBSEP tolower(T[i]); if (k in st) continue; ord[++N] = k; tm[k] = $1; fr[k] = f; rc[k] = T[i]; st[k] = "wait"; dt[k] = "" }
      next
    }
    / \(delivery\.[a-z-]+\) / {
      q = fld("queueId"); if (q == "") next
      e = L; sub(/^.* \(delivery\./, "", e); sub(/\) .*$/, "", e)
      n = split(fld("to"), T, ",")
      for (i = 1; i <= n; i++) {
        k = q SUBSEP tolower(T[i]); if (!(k in st) || st[k] == "ok" || st[k] == "fail") continue
        if (e == "delivered") { st[k] = "ok"; dt[k] = fld("hostname") }
        else if (e ~ /perm-fail|rejected/) { st[k] = "fail"; dt[k] = why() }
        else if (e ~ /fail|error|refus|timeout|expired|unavailable/) { dt[k] = why() }
      }
    }
    END { for (i = 1; i <= N; i++) { k = ord[i]; print tm[k] "\t" fr[k] "\t" rc[k] "\t" st[k] "\t" dt[k] } }' "$1"
}
web_sendlog() { # ARGS{h: 24|72|168, q: часть адреса}
  local h q tmp
  h=$(jq -r '.h // 24 | tonumber? // 24 | floor' <<<"$1"); [[ "$h" =~ ^(24|72|168)$ ]] || h=24
  q=$(jq -r '.q // "" | tostring | ascii_downcase | gsub("^\\s+|\\s+$"; "") | .[0:100]' <<<"$1")
  container_running stalwart-mail || { werr "Почтовый сервер не запущен"; return; }
  tmp=$(mktemp) || { werr "Нет места на сервере"; return; }
  docker logs --since "${h}h" stalwart-mail 2>&1 | grep -E ' \((queue\.authenticated-message-queued|delivery\.[a-z-]+)\) ' >"$tmp" || true
  sendlog_parse "$tmp" | grep -vF $'\t'"$TEST_USER@" \
    | while IFS=$'\t' read -r t f r s d; do printf '%s\t%s\t%s\t%s\t%s\n' "$(date -d "$t" +%s 2>/dev/null || echo 0)" "$f" "$r" "$s" "$d"; done \
    | jq -Rsc --arg q "$q" --argjson h "$h" '[split("\n")[] | select(length > 0) | split("\t") | {t: (.[0] | tonumber? // 0), f: .[1], r: .[2], st: .[3], d: (.[4] // "")}
        | select($q == "" or ((.f + " " + .r) | ascii_downcase | contains($q)))] | reverse | .[0:400] as $l
        | {h: $h, q: $q, list: $l, n: {ok: ([$l[] | select(.st == "ok")] | length), wait: ([$l[] | select(.st == "wait")] | length), fail: ([$l[] | select(.st == "fail")] | length)}}'
  rm -f "$tmp"
}

# ---- 3. Заблокированные и «свои» IP -------------------------------------------
# Свои адреса никогда не блокируются: в Stalwart (allowedip) и во всех джейлах Fail2ban
f2b_allow_write() {
  local ips
  ips=$(st_cli query allowedip --fields address,reason --json 2>/dev/null | jq -r 'select((.reason // "") | startswith("js-mail: свой")) | .address' 2>/dev/null | paste -sd' ' -)
  if [[ -n "$ips" ]]; then
    printf '# Создано js-mail: свои адреса (мини-приложение → Защита)\n[DEFAULT]\nignoreip = 127.0.0.1/8 ::1 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 %s\n' "$ips" >/etc/fail2ban/jail.d/js-mail-allow.local
  else rm -f /etc/fail2ban/jail.d/js-mail-allow.local; fi
  systemctl reload fail2ban >/dev/null 2>&1 || true
}
web_ips() {
  local op ip bl al f2b jail id rs out days
  op=$(jq -r '.op // "list"' <<<"$1"); ip=$(jq -r '.ip // "" | gsub("\\s"; "")' <<<"$1")
  case "$op" in
    list)
      bl=$(st_cli query blockedip --fields id,address,reason,createdAt,expiresAt --json 2>/dev/null \
        | jq -sc "$JQ_TS"'[.[] | select(.address) | {id, ip: .address, why: (.reason // "other"), ts: (.createdAt | ts), till: (.expiresAt | ts), src: "st"}]' 2>/dev/null) || bl='[]'
      al=$(st_cli query allowedip --fields id,address,reason,createdAt --json 2>/dev/null \
        | jq -sc "$JQ_TS"'[.[] | select(.address) | {id, ip: .address, note: (.reason // "" | sub("^js-mail: свой ?(— )?"; "")), ts: (.createdAt | ts), sys: ((.reason // "") == "js-mail: local network")}]' 2>/dev/null) || al='[]'
      f2b=""
      for jail in $(fail2ban-client status 2>/dev/null | sed -n 's/.*Jail list:[[:space:]]*//p' | tr ',' ' '); do
        for id in $(fail2ban-client status "$jail" 2>/dev/null | sed -n 's/.*Banned IP list:[[:space:]]*//p'); do f2b+="$id"$'\t'"$jail"$'\n'; done
      done
      f2b=$(printf '%s' "$f2b" | jq -Rsc '[split("\n")[] | select(length > 0) | split("\t") | {ip: .[0], why: ("f2b:" + .[1]), src: "f2b", ts: 0, till: 0}]')
      bl=$(jq -cn --argjson a "$bl" --argjson b "$f2b" '$a + $b')
      # Бан на портах почтовых программ без входов с этого IP — «почтовая программа подбирала настройки»
      rs=$( [[ -r "$SCAN_BANS" ]] && awk -F'\t' '$3 == "probe" { print $2 }' "$SCAN_BANS" | sort -u | jq -Rsc 'split("\n") | map(select(length > 0))') || rs='[]'
      bl=$(jq -c --argjson p "${rs:-[]}" 'map(if .why == "portScanning" and (.ip as $i | $p | index($i)) then .why = "clientProbe" else . end)' <<<"$bl")
      rs=""
      # shellcheck disable=SC2046
      ip_org_fill $(jq -r '.[0:40][] | .ip | sub("/.*"; "")' <<<"$bl") >/dev/null 2>&1 || true
      while IFS= read -r id; do
        [[ -n "$id" ]] || continue
        rs+="$id"$'\t'"$(ip_org_get "$id")"$'\n'
      done < <(jq -r '.[].ip | sub("/.*"; "")' <<<"$bl" | sort -u)
      jq -cn --argjson b "$bl" --argjson a "$al" --arg o "${rs:-}" \
        '($o | split("\n") | map(select(length > 0) | split("\t") | {(.[0]): .[1]}) | add // {}) as $org
         | {blocked: ($b | map(. + {org: ($org[.ip | sub("/.*"; "")] // "")}) | sort_by(-.ts)), allowed: $a}' ;;
    unban)
      [[ "$ip" =~ ^[0-9A-Fa-f:.]{2,45}(/[0-9]{1,3})?$ ]] || { werr "Это не похоже на IP"; return; }
      do_unban "$ip" >/dev/null 2>&1 || true
      jq -cn --arg i "$ip" '{ok: true, message: "\($i) разблокирован"}' ;;
    block)
      [[ "$ip" =~ ^[0-9A-Fa-f:.]{2,45}(/[0-9]{1,3})?$ ]] || { werr "Это не похоже на IP"; return; }
      ! ip_private "${ip%/*}" || { werr "Это адрес локальной сети — его блокировать нельзя"; return; }
      [[ "${ip%/*}" != "$(public_ip)" ]] || { werr "Это IP самого сервера"; return; }
      days=$(jq -r '.days // 30 | tonumber? // 30 | floor' <<<"$1"); (( days >= 1 && days <= 3650 )) || days=30
      out=$(st_cli create blockedip --field address="$ip" --field reason=manual --field expiresAt="$(date -u -d "+$days days" +%Y-%m-%dT%H:%M:%SZ)" 2>&1) \
        || { werr "Stalwart не заблокировал адрес: $(tail -n 1 <<<"$out" | cut -c1-160)"; return; }
      st_bl_reload
      web_epoch_set >/dev/null 2>&1 || true
      jq -cn --arg i "$ip" --argjson d "$days" '{ok: true, message: "\($i) заблокирован на \($d) дн."}' ;;
    allow)
      [[ "$ip" =~ ^[0-9A-Fa-f:.]{2,45}(/[0-9]{1,3})?$ ]] || { werr "Это не похоже на IP"; return; }
      id=$(jq -r '.note // "" | gsub("[\\t\\r\\n]"; " ") | .[0:60]' <<<"$1")
      st_cli query allowedip --fields address --json 2>/dev/null | jq -e --arg i "$ip" 'select(.address == $i)' >/dev/null 2>&1 \
        && { werr "$ip уже в списке своих"; return; }
      out=$(st_cli create allowedip --field address="$ip" --field "reason=js-mail: свой${id:+ — $id}" 2>&1) || { werr "Stalwart не добавил адрес: $(tail -n 1 <<<"$out" | cut -c1-160)"; return; }
      st_bl_reload
      do_unban "$ip" >/dev/null 2>&1 || true
      f2b_allow_write
      jq -cn --arg i "$ip" '{ok: true, message: "\($i) больше не блокируется"}' ;;
    unallow)
      id=$(jq -r '.id // "" | tostring' <<<"$1")
      [[ "$id" =~ ^[A-Za-z0-9]{1,40}$ ]] || { werr "Нет такой записи"; return; }
      st_cli get allowedip "$id" --json 2>/dev/null | jq -e '(.reason // "") == "js-mail: local network"' >/dev/null 2>&1 \
        && { werr "Локальная сеть остаётся в списке всегда"; return; }
      st_cli delete allowedip --ids "$id" >/dev/null 2>&1 || { werr "Запись уже удалена"; return; }
      st_bl_reload
      f2b_allow_write
      jq -cn '{ok: true, message: "Убрано из своих"}' ;;
    *) werr "Неизвестное действие" ;;
  esac
}

# ---- 4. Восстановление одного ящика из бэкапа ----------------------------------
# Почта в бэкапе — база Stalwart целиком. Снимок поднимается вторым, временным Stalwart в
# отдельной сети без выхода в интернет (ничего не отправит), письма ящика копируются в живой ящик
# в папку «Восстановлено ДД.ММ.ГГГГ» (imapsync), затем всё временное удаляется.
br_state() { # СОСТОЯНИЕ ТЕКСТ [ПЕРЕНЕСЕНО ВСЕГО]
  local o; o=$(jq -c '.' "$BOX_RESTORE_STATE" 2>/dev/null) || o='{}'
  jq -c --arg s "$1" --arg m "$2" --arg n "${3:-}" --arg t "${4:-}" --arg now "$(date +%s)" \
    '. + {st: $s, msg: $m, upd: ($now | tonumber)} + (if $n != "" then {n: ($n | tonumber? // 0), tot: ($t | tonumber? // 0)} else {} end)' <<<"$o" >"$BOX_RESTORE_STATE.tmp" \
    && mv -f "$BOX_RESTORE_STATE.tmp" "$BOX_RESTORE_STATE"
}
br_running() { [[ -r "$BOX_RESTORE_STATE" ]] && jq -e '.st == "run" and ((now - (.upd // 0)) < 1800)' "$BOX_RESTORE_STATE" >/dev/null 2>&1; }

# box_restore_dir КАТАЛОГ_STALWART АДРЕС ПАПКА — каталог с etc/ и data/ из снимка
box_restore_dir() {
  local src="$1" a="$2" dest="$3" net="js-mail-restore-net" cn="js-mail-restore" sy="js-mail-restore-sync"
  local rp i acc r appid sec tid rc=0 log n t tmpf fid
  tmpf="Restored-$(date +%s)"
  [[ -d "$src/data" && -d "$src/etc" ]] || { echo "В снимке нет данных почты"; return 1; }
  acc=$(mb_resolve "$a"); [[ -n "$acc" ]] || { echo "Ящика $a нет — создайте его, затем восстанавливайте"; return 1; }
  rp=$(gen_password)
  docker rm -f "$cn" "$sy" >/dev/null 2>&1 || true
  docker network inspect "$net" >/dev/null 2>&1 || docker network create --internal "$net" >/dev/null || { echo "Не удалось создать сеть"; return 1; }
  # Снимок мог быть сделан на другом IP/имени — хост и сертификаты берём живые
  docker run -d --name "$cn" --network "$net" --hostname "$MAIL_HOSTNAME" -e "STALWART_RECOVERY_ADMIN=admin:$rp" \
    -v "$src/etc:/etc/stalwart" -v "$src/data:/var/lib/stalwart" -v "$STALWART_DIR/certs:/etc/stalwart/certs:ro" \
    "$STALWART_IMAGE" >/dev/null 2>&1 || { echo "Не удалось запустить копию почты из снимка"; return 1; }
  br_state run "Запускаю почту из снимка"
  for i in $(seq 1 60); do
    [[ "$(docker exec "$cn" curl -s -m 3 -o /dev/null -w '%{http_code}' http://127.0.0.1:8080/healthz/live 2>/dev/null)" =~ ^[1-5] ]] && break
    sleep 3
  done
  # Пароль ящика во временной копии — случайный (в живом ящике ничего не меняется)
  tid=$(STALWART_URL="http://$cn:8080" STALWART_USER=admin STALWART_PASSWORD="$rp" docker run --rm -i --network "$net" -e STALWART_URL -e STALWART_USER -e STALWART_PASSWORD \
      "$STALWART_CLI_IMAGE" query account --fields id,emailAddress --json </dev/null 2>/dev/null | jq -r --arg a "${a,,}" 'select((.emailAddress // "" | ascii_downcase) == $a) | .id' | head -n 1)
  if [[ -z "$tid" ]]; then docker rm -f "$cn" >/dev/null 2>&1; echo "В этом снимке ящика $a ещё нет"; return 1; fi
  STALWART_URL="http://$cn:8080" STALWART_USER=admin STALWART_PASSWORD="$rp" docker run --rm -i --network "$net" -e STALWART_URL -e STALWART_USER -e STALWART_PASSWORD \
    "$STALWART_CLI_IMAGE" update account "$tid" --json "$(jq -cn --arg p "$rp" '{credentials: {"0": {"@type": "Password", secret: $p}}}')" </dev/null >/dev/null 2>&1 \
    || { docker rm -f "$cn" >/dev/null 2>&1; echo "Не удалось открыть ящик в снимке"; return 1; }
  r=$(jm "$(jq -cn --arg a "$acc" '[["x:AppPassword/set", {accountId: $a, create: {p: {description: "Восстановление из бэкапа (временный)"}}}, "0"]]')" 2>/dev/null) || r=""
  appid=$(jq -r '.methodResponses[0][1].created.p.id // empty' <<<"$r" 2>/dev/null); sec=$(jq -r '.methodResponses[0][1].created.p.secret // empty' <<<"$r" 2>/dev/null)
  if [[ -z "$appid" || -z "$sec" ]]; then docker rm -f "$cn" >/dev/null 2>&1; echo "Не удалось подготовить вход в ящик (у него уже 5 паролей приложений?)"; return 1; fi
  br_state run "Копирую письма"
  log=$(mktemp)
  IMAPSYNC_PASSWORD1="$rp" IMAPSYNC_PASSWORD2="$sec" docker create --name "$sy" --network "$net" -e IMAPSYNC_PASSWORD1 -e IMAPSYNC_PASSWORD2 "$IMAPSYNC_IMAGE" imapsync \
    --host1 "$cn" --port1 993 --ssl1 --user1 "${a,,}" --host2 stalwart-mail --port2 993 --ssl2 --user2 "${a,,}" \
    --nolog --noreleasecheck --automap --subfolder2 "$tmpf" --errorsmax 2000 >/dev/null 2>&1 \
    && docker network connect proxy-net "$sy" >/dev/null 2>&1 || rc=1
  if (( rc == 0 )); then
    ( while sleep 10; do
        n=$(docker logs "$sy" 2>&1 | grep -c ' copied to ' || true)
        t=$(docker logs "$sy" 2>&1 | sed -n 's/^Host1 Nb messages: *\([0-9]*\).*/\1/p' | head -n 1)
        br_state run "Копирую письма" "${n:-0}" "${t:-0}"
      done ) & local tp=$!
    docker start -a "$sy" >"$log" 2>&1 || rc=$?
    kill "$tp" 2>/dev/null; wait "$tp" 2>/dev/null
  fi
  jm "$(jq -cn --arg i "$acc" --arg p "$appid" '[["x:AppPassword/set", {accountId: $i, destroy: [$p]}, "0"]]')" >/dev/null 2>&1 || true
  docker rm -f "$sy" "$cn" >/dev/null 2>&1 || true
  docker network rm "$net" >/dev/null 2>&1 || true
  n=$(sed -n 's/^Messages transferred *: *\([0-9]*\).*/\1/p' "$log" | tail -n 1)
  t=$(grep -m 1 -iE 'failure|error' "$log" | cut -c1-200)
  rm -f "$log"
  if (( rc != 0 )) && [[ -z "$n" ]]; then echo "Копирование не удалось${t:+: $t}"; return 1; fi
  # imapsync портит имена с пробелами и кириллицей — папка создаётся латиницей и переименовывается
  fid=$(jm "$(jq -cn --arg a "$acc" '[["Mailbox/get", {accountId: $a, properties: ["name", "parentId"]}, "0"]]')" 2>/dev/null \
    | jq -r --arg n "$tmpf" '.methodResponses[0][1].list[] | select(.name == $n and (.parentId // null) == null) | .id' | head -n 1)
  [[ -z "$fid" ]] || jm "$(jq -cn --arg a "$acc" --arg i "$fid" --arg n "$dest" '[["Mailbox/set", {accountId: $a, update: {($i): {name: $n}}}, "0"]]')" >/dev/null 2>&1 || true
  echo "${n:-0}"
}
box_restore_run() (
  local a="$1" snap="$2" tmp dest need free n
  trap '[[ -z "${tmp:-}" ]] || rm -rf "$tmp"' EXIT
  dest="Восстановлено $(date +%d.%m.%Y)"
  br_state run "Читаю снимок"
  s3_configured || { br_state fail "Бэкапы не настроены"; exit 1; }
  need=$(du -sk "$STALWART_DIR/data" 2>/dev/null | cut -f1); free=$(df -k --output=avail /var/tmp | tail -n 1 | tr -dc '0-9')
  if (( ${need:-0} * 12 / 10 > ${free:-0} )); then br_state fail "Не хватает места на диске для временной копии почты (нужно ~$(( need * 12 / 10 / 1024 )) МБ)"; exit 1; fi
  tmp=$(mktemp -d /var/tmp/js-mail-restore.XXXXXX) || { br_state fail "Нет места на сервере"; exit 1; }
  if ! rs restore "$snap" --target "$tmp" --include "$STALWART_DIR/etc" --include "$STALWART_DIR/data" >/dev/null 2>&1; then
    br_state fail "Снимок $snap не прочитался — проверьте бэкапы"; exit 1
  fi
  if n=$(box_restore_dir "$tmp$STALWART_DIR" "$a" "$dest" 2>&1); then
    n=$(tail -n 1 <<<"$n")
    br_state ok "Готово: $n $(plural "$n" письмо письма писем) в папке «$dest»" "$n" "$n"
    mu_tell "$a" "$(mx_msg "♻️" "Письма восстановлены из бэкапа" "📁 Папка «$(h "$dest")» — $n $(plural "$n" письмо письма писем)")" 2>/dev/null || true
    notify_info "$(mx_msg "♻️" "Ящик восстановлен из бэкапа" "📮 $(h "$(nolink "$a")") · $n $(plural "$n" письмо письма писем) в «$(h "$dest")»")" || true
  else
    br_state fail "$(tail -n 1 <<<"$n")"; exit 1
  fi
)
web_restore() {
  local op a snap c="$BASE_DIR/snaps-cache.json"
  op=$(jq -r '.op // "status"' <<<"$1")
  case "$op" in
    snaps)
      s3_configured || { werr "Бэкапы не настроены"; return; }
      if [[ ! -s "$c" || -n "$(find "$c" -mmin +10 2>/dev/null)" ]]; then
        rs snapshots --json --tag js-mail 2>/dev/null | jq -c "$JQ_TS"'[.[] | {id: .short_id, ts: (.time | ts)}] | sort_by(-.ts) | .[0:60]' >"$c.tmp" 2>/dev/null \
          && mv -f "$c.tmp" "$c" || { rm -f "$c.tmp"; werr "Не удалось прочитать список бэкапов"; return; }
      fi
      jq -c '{list: .}' "$c" ;;
    start)
      a=$(jq -r '.addr // "" | ascii_downcase' <<<"$1"); snap=$(jq -r '.snap // ""' <<<"$1")
      valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
      [[ "$snap" =~ ^[0-9a-f]{8,64}$ ]] || { werr "Выберите снимок"; return; }
      [[ -z "$(sh_gid "$a")" ]] || { werr "Общие ящики так не восстанавливаются"; return; }
      ! br_running || { werr "Восстановление уже идёт — дождитесь окончания"; return; }
      job_busy && { werr "Сейчас идёт другая операция — дождитесь её окончания"; return; }
      jq -cn --arg a "$a" --arg s "$snap" --arg t "$(date +%s)" '{st: "run", addr: $a, snap: $s, t0: ($t | tonumber), upd: ($t | tonumber), msg: "Начинаю"}' >"$BOX_RESTORE_STATE"
      if ! { command -v systemd-run >/dev/null 2>&1 && systemd-run --quiet --collect --unit "js-mail-boxrestore-$(date +%s)" \
            ${JS_MAX_API:+--setenv=JS_MAX_API="$JS_MAX_API"} "$LINK_PATH" box-restore "$a" "$snap" >/dev/null 2>&1; }; then
        setsid "$LINK_PATH" box-restore "$a" "$snap" </dev/null >/dev/null 2>&1 &
      fi
      jq -cn '{ok: true, message: "Восстановление началось — займёт несколько минут"}' ;;
    status) jq -c '{st: .}' "$BOX_RESTORE_STATE" 2>/dev/null || jq -cn '{st: null}' ;;
    *) werr "Неизвестное действие" ;;
  esac
}

# ---- 5. Что нового и откат JS Mail ---------------------------------------------
do_self_rollback() (
  local bv
  [[ -s "$SELF_PATH.bak" ]] || die "Прежней версии нет — откатываться не к чему."
  bv=$(sed -n 's/^JS_VERSION="\([0-9][0-9.]*\)".*/\1/p' "$SELF_PATH.bak" | head -n 1)
  [[ -n "$bv" ]] || die "Файл прежней версии повреждён."
  [[ "$bv" != "$JS_VERSION" ]] || die "Прежняя версия совпадает с текущей ($JS_VERSION)."
  if has_tty && [[ "${ASSUME_YES:-0}" != "1" ]]; then confirm "Вернуть JS Mail $bv (сейчас $JS_VERSION)?" || die "Отменено."; fi
  cp -p "$SELF_PATH" "$SELF_PATH.rolled"
  install -m 755 "$SELF_PATH.bak" "$SELF_PATH.new" && mv -f "$SELF_PATH.new" "$SELF_PATH"
  mv -f "$SELF_PATH.rolled" "$SELF_PATH.bak"
  ln -sfn "$SELF_PATH" "$LINK_PATH"
  "$SELF_PATH" post-update </dev/null >/dev/null 2>&1 || warn "Часть донастройки не прошла — повторите: sudo js-mail post-update"
  ok "JS Mail возвращён к версии $bv. Новая версия сохранена как $SELF_PATH.bak — вернуть: js-mail self-rollback"
  if [[ -z "${INVOCATION_ID:-}" ]] && bot_active; then systemctl restart js-mail-bot 2>/dev/null || true; fi
)
web_whatsnew() {
  local nv bv notes="" rts=0
  nv=$(newer_version 2>/dev/null || true)
  if [[ -n "$nv" && -r "$LATEST_CHANGELOG" ]]; then notes=$(changelog_since "$JS_VERSION" "$LATEST_CHANGELOG"); fi
  bv=$(sed -n 's/^JS_VERSION="\([0-9][0-9.]*\)".*/\1/p' "$SELF_PATH.bak" 2>/dev/null | head -n 1)
  [[ -r "$BASE_DIR/rollback-ts" ]] && rts=$(<"$BASE_DIR/rollback-ts")
  jq -cn --arg c "$JS_VERSION" --arg n "$nv" --arg b "$bv" --arg t "$notes" --arg r "$rts" \
    '{cur: $c, newv: $n, bak: (if $b != "" and $b != $c then $b else "" end), rts: ($r | tonumber? // 0),
      notes: ($t | split("\n## ") | map(select(test("\\S")) | sub("^## "; "") | split("\n") | {v: .[0], items: [.[1:][] | select(startswith("- ")) | .[2:] | gsub("`"; "")]}) | map(select(.items | length > 0)))}'
}

# ---- 6. Статистика за месяц -----------------------------------------------------
web_stats() {
  local mon pm f
  mon=$(jq -r '.m // ""' <<<"$1"); [[ "$mon" =~ ^[0-9]{4}-[0-9]{2}$ ]] || mon=$(date +%Y-%m)
  pm=$(date -d "$mon-15 -1 month" +%Y-%m 2>/dev/null)
  f="$STATS_DIR/$mon"
  jq -cn --arg m "$mon" \
    --arg s "$( [[ -r "$f" ]] && awk '{ s[$1] += $2 } END { for (k in s) print k "\t" s[k] }' "$f")" \
    --arg ps "$( [[ -r "$STATS_DIR/$pm" ]] && awk '$1 ~ /^(in|out|spam|rcpt|ban)$/ { s[$1] += $2 } END { for (k in s) print k "\t" s[k] }' "$STATS_DIR/$pm")" \
    --arg b0 "$(cat "$STATS_DIR/boxes-$pm" 2>/dev/null)" --arg b1 "$(cat "$STATS_DIR/boxes-$mon" 2>/dev/null)" \
    --arg cur "$(st_cli query account --fields emailAddress,usedDiskQuota --json 2>/dev/null | jq -r 'select(.emailAddress) | "\(.emailAddress)\t\(.usedDiskQuota // 0)"' 2>/dev/null)" \
    --arg ms "$(find "$STATS_DIR" -maxdepth 1 -name '20[0-9][0-9]-[0-9][0-9]' -printf '%f\n' 2>/dev/null | sort -r | head -n 12)" '
    def kv: split("\n") | map(select(length > 0) | split("\t") | {(.[0]): (.[1] | tonumber? // 0)}) | add // {};
    def top(p): to_entries | map(select(.key | startswith(p)) | {a: (.key | ltrimstr(p) | ascii_downcase), n: .value}) | sort_by(-.n);
    ($s | kv) as $k | ($b0 | kv) as $p | ($b1 | kv) as $q | ($cur | kv) as $c
    | (if ($p | length) > 0 then $p else $q end) as $base
    | {m: $m, months: ($ms | split("\n") | map(select(length > 0))),
       tot: {in: ($k.in // 0), out: ($k.out // 0), spam: ($k.spam // 0), rcpt: ($k.rcpt // 0), ban: ($k.ban // 0)},
       out: ($k | top("out:") | .[0:10]), in: ($k | top("in:") | .[0:10]), spam: ($k | top("spam:") | .[0:10]),
       dom: ([$k | top("in:")[] | {d: (.a | split("@")[1] // "?"), n}] | group_by(.d) | map({d: .[0].d, in: (map(.n) | add)}) | sort_by(-.in)),
       grow: ([$c | to_entries[] | {a: (.key | ascii_downcase), now: .value, was: ($base[.key] // null)} | select(.was != null) | . + {d: (.now - .was)}] | sort_by(-.d) | .[0:10]),
       since: (if ($p | length) > 0 then "1 \($m)" else "" end),
       days: ([$k | to_entries[] | select(.key | test("^day:[0-9]{2}:(in|out|spam)$")) | (.key | split(":")) as $x | {d: ($x[1] | tonumber), t: $x[2], n: .value}]
         | group_by(.d) | map({d: .[0].d, in: (map(select(.t == "in") | .n) | add // 0), out: (map(select(.t == "out") | .n) | add // 0), spam: (map(select(.t == "spam") | .n) | add // 0)})),
       prev: (($ps | kv) as $o | if ($o | length) > 0 then {in: ($o.in // 0), out: ($o.out // 0), spam: ($o.spam // 0), rcpt: ($o.rcpt // 0), ban: ($o.ban // 0)} else null end)}'
}

# ---- 8. Действия над многими ящиками ------------------------------------------------
web_admbulk() {
  local op list a n=0 skp=() out id s t res='[]' p q nm l d did
  op=$(jq -r '.op // ""' <<<"$1")
  case "$op" in
    del)
      list=$(jq -r '.list // [] | .[0:50][] | ascii_downcase' <<<"$1")
      n=$(grep -c . <<<"$list" || true)
      # Заглавные — и для кириллицы (ascii_upcase в jq её не трогает)
      [[ "$(jq -r '.typed // "" | tostring | gsub("\\s"; "") | explode | map(if . >= 1072 and . <= 1103 then . - 32 elif . == 1105 then 1025 elif . >= 97 and . <= 122 then . - 32 else . end) | implode' <<<"$1")" == "УДАЛИТЬ$n" ]] || { werr "Для подтверждения впишите: УДАЛИТЬ $n"; return; }
      n=0
      while IFS= read -r a; do
        [[ -n "$a" ]] || continue
        if ! valid_email "$a" || [[ -z "$(mb_resolve "$a")" ]]; then skp+=("$a: нет такого"); continue; fi
        if [[ "$a" == "${WEB_SELF,,}" ]]; then skp+=("$a: это ваш ящик"); continue; fi
        if [[ "$a" == "${STALWART_ADMIN_USER,,}" ]]; then skp+=("$a: служебный"); continue; fi
        if [[ -n "$(sh_gid "$a")" ]]; then skp+=("$a: общий ящик"); continue; fi
        if out=$(ASSUME_YES=1 mb_del "$a" </dev/null 2>&1); then n=$((n + 1)); web_epoch_set "$a" 2>/dev/null || true
        else skp+=("$a: $(bot_out 1 <<<"$out" | tr -d '\n' | cut -c1-80)"); fi
      done <<<"$list"
      jq -cn --argjson n "$n" --arg b "$(printf '%s\n' "${skp[@]}")" '{ok: true, n: $n, bad: ($b | split("\n") | map(select(length > 0))), message: "Удалено ящиков: \($n)"}' ;;
    msg)
      s=$(jq -r '.subj // "" | gsub("[\\r\\n]"; " ") | .[0:120]' <<<"$1"); t=$(jq -r '.text // "" | .[0:5000]' <<<"$1")
      [[ -n "${s// /}" && -n "${t//[[:space:]]/}" ]] || { werr "Нужны тема и текст"; return; }
      while IFS= read -r a; do
        [[ -n "$a" ]] && valid_email "$a" && id=$(mb_resolve "$a") && [[ -n "$id" ]] || continue
        if mail_to_inbox "$id" "$a" "$s" "$t" note; then n=$((n + 1)); else skp+=("$a"); fi
        [[ "$(jq -r '.max // false' <<<"$1")" != true ]] || mu_tell "$a" "$(mx_msg "📮" "$s" "$(h "${t:0:900}")")" 2>/dev/null || true
      done < <(jq -r '.list // [] | .[0:500][] | ascii_downcase' <<<"$1")
      jq -cn --argjson n "$n" --arg b "$(printf '%s\n' "${skp[@]}")" '{ok: true, n: $n, bad: ($b | split("\n") | map(select(length > 0))), message: "Письмо доставлено в ящики: \($n)"}' ;;
    import)
      (( $(jq '.rows // [] | length' <<<"$1") <= 200 )) || { werr "Не больше 200 ящиков за раз"; return; }
      while IFS=$'\t' read -r a nm q; do
        a="${a,,}"; l="${a%@*}"; d="${a#*@}"
        if ! valid_email "$a" || [[ ! "$l" =~ ^[a-z0-9]([a-z0-9._-]*[a-z0-9])?$ ]]; then res=$(jq -c --arg a "$a" '. + [{a: $a, err: "неверный адрес"}]' <<<"$res"); continue; fi
        if ! is_mail_domain "$d"; then res=$(jq -c --arg a "$a" '. + [{a: $a, err: "домен не подключён"}]' <<<"$res"); continue; fi
        if [[ -n "$(mb_resolve "$a")" ]] || addr_taken "$a"; then res=$(jq -c --arg a "$a" '. + [{a: $a, err: "уже есть"}]' <<<"$res"); continue; fi
        [[ "$q" =~ ^[0-9]{1,5}$ ]] || q=""
        if [[ -n "$WEB_DOMS" && " $WEB_DOMS " != *" $d "* ]]; then res=$(jq -c --arg a "$a" '. + [{a: $a, err: "не ваш домен"}]' <<<"$res"); continue; fi
        p=$(gen_password)
        if out=$(MB_PASSWORD="$p" MB_QUOTA_GB="${q:-$(domq_def "$d" 2>/dev/null)}" ASSUME_YES=1 mb_add "$a" "$nm" </dev/null 2>&1); then
          did=$(jq -r '.tpl // ""' <<<"$1"); [[ -z "$did" ]] || tpl_apply "$did" "$a" >/dev/null 2>&1 || true
          res=$(jq -c --arg a "$a" --arg p "$p" '. + [{a: $a, pass: $p}]' <<<"$res")
        else res=$(jq -c --arg a "$a" --arg e "$(bot_out 1 <<<"$out" | tr -d '\n' | sed 's/^[[:space:]]*[✖›]*[[:space:]]*//' | cut -c1-100)" '. + [{a: $a, err: $e}]' <<<"$res"); fi
      done < <(jq -r '.rows // [] | .[] | [(.a // "" | tostring | gsub("\\s"; "")), (.name // "" | tostring | gsub("[\\t\\r\\n]"; " ") | .[0:60]), (.q // "" | tostring)] | @tsv' <<<"$1")
      jq -cn --argjson r "$res" '{ok: true, res: $r, message: "Создано ящиков: \([$r[] | select(.pass)] | length)"}' ;;
    *) werr "Неизвестное действие" ;;
  esac
}

# ---- 9. Журнал действий администраторов -------------------------------------------
web_audit() {
  local w q d
  w=$(jq -r '.who // ""' <<<"$1"); q=$(jq -r '.q // "" | ascii_downcase' <<<"$1")
  d=$(jq -r '.d // 30 | tonumber? // 30 | floor' <<<"$1"); (( d >= 1 && d <= 3650 )) || d=30
  [[ -r "$ADM_LOG" ]] || { jq -cn '{list: [], who: []}'; return; }
  awk -F'\t' -v t=$(( $(date +%s) - d * 86400 )) '$1 >= t' "$ADM_LOG" | tail -n 3000 \
    | while IFS=$'\t' read -r ts who act det; do printf '%s\t%s\t%s\t%s\t%s\n' "$ts" "$who" "$act" "$(adm_log_text "$act")" "$det"; done \
    | jq -Rsc --arg w "$w" --arg q "$q" '[split("\n")[] | select(length > 0) | split("\t") | {ts: (.[0] | tonumber? // 0), who: .[1], act: .[2], tx: .[3], det: (.[4] // "")}] as $all
      | {who: ([$all[].who] | unique),
         list: ([$all[] | select(($w == "" or .who == $w) and ($q == "" or ((.tx + " " + .det + " " + .act) | ascii_downcase | contains($q))))] | reverse | .[0:500])}'
}

# ---- 10. Уведомления: лента в приложении и пуш в браузер --------------------------
# Всё, что уходит администратору в MAX (notify, notify_info), попадает и сюда
notif_add() { # ТЕКСТ_MAX(HTML) [info]
  local h t f
  [[ -n "${BASE_DIR:-}" && -d "$BASE_DIR" ]] || return 0
  t=$(sed -e 's/<[^>]*>//g' -e 's/&lt;/</g; s/&gt;/>/g; s/&amp;/\&/g' <<<"$1" | grep -v -e '^━' -e '^[[:space:]]*$')
  h=$(head -n 1 <<<"$t" | sed 's/ · .*$//'); t=$(tail -n +2 <<<"$t" | head -n 4)
  [[ -n "$h" ]] || return 0
  ( umask 077
    jq -cn --arg h "$h" --arg t "$t" --arg l "${2:-}" --arg ts "$(date +%s)" '{ts: ($ts | tonumber), h: $h, t: $t, lvl: (if $l == "info" then "info" else "warn" end)}' >>"$NOTIF_LOG" 2>/dev/null
    if (( $(wc -l <"$NOTIF_LOG") > 400 )); then tail -n 300 "$NOTIF_LOG" >"$NOTIF_LOG.t" && mv -f "$NOTIF_LOG.t" "$NOTIF_LOG"; fi
    # Пуш: веб-хук (Node) шифрует и отправляет подписанным браузерам
    if [[ -d "$HOOK_DIR/push-subs" ]] && compgen -G "$HOOK_DIR/push-subs/*.json" >/dev/null; then
      mkdir -p "$HOOK_DIR/push-out"
      f="$HOOK_DIR/push-out/$(date +%s%N)-$RANDOM.json"
      jq -cn --arg h "$h" --arg t "$(head -n 2 <<<"$t")" --arg s "mailto:postmaster@${MAIL_DOMAIN:-localhost}" '{title: $h, body: $t, url: "/js-mail-app/?v=notif", sub: $s}' >"$f.tmp" && mv -f "$f.tmp" "$f"
    fi ) >/dev/null 2>&1 || true
}
vapid_pub() { # → открытый ключ VAPID (base64url), ключ создаётся при первом обращении
  local k="$HOOK_DIR/vapid.pem"
  [[ -s "$k" ]] || ( umask 077; openssl ecparam -name prime256v1 -genkey -noout -out "$k" 2>/dev/null ) || return 1
  openssl ec -in "$k" -pubout -outform DER 2>/dev/null | tail -c 65 | base64 -w0 | tr '+/' '-_' | tr -d '='
}
web_notif() { # АРГУМЕНТЫ UID
  local op seen f="$BASE_DIR/notif-seen" ep h
  op=$(jq -r '.op // "list"' <<<"$1")
  case "$op" in
    list)
      seen=$(awk -F'\t' -v u="$2" '$1 == u { s = $2 } END { print s + 0 }' "$f" 2>/dev/null)
      jq -sc --argjson s "${seen:-0}" '{list: (reverse | .[0:100]), seen: $s, unread: ([.[] | select(.ts > $s)] | length)}' "$NOTIF_LOG" 2>/dev/null || jq -cn '{list: [], seen: 0, unread: 0}' ;;
    seen)
      { awk -F'\t' -v u="$2" '$1 != u' "$f" 2>/dev/null; printf '%s\t%s\n' "$2" "$(date +%s)"; } >"$f.t" && mv -f "$f.t" "$f"
      jq -cn '{ok: true}' ;;
    vapid) h=$(vapid_pub) && [[ -n "$h" ]] || { werr "Не удалось подготовить пуш-уведомления"; return; }; jq -cn --arg k "$h" '{key: $k}' ;;
    sub|unsub)
      ep=$(jq -r '.sub.endpoint // ""' <<<"$1")
      [[ "$ep" =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?/[^[:space:]]{1,900}$ ]] || { werr "Браузер не дал адрес для пуш-уведомлений"; return; }
      h=$(printf '%s' "$ep" | sha256sum | cut -c1-32)
      mkdir -p "$HOOK_DIR/push-subs"
      if [[ "$op" == sub ]]; then
        jq -c --arg u "$2" '{endpoint: .sub.endpoint, keys: {p256dh: (.sub.keys.p256dh // ""), auth: (.sub.keys.auth // "")}, uid: $u}' <<<"$1" >"$HOOK_DIR/push-subs/$h.json"
        jq -cn '{ok: true, message: "Пуш-уведомления включены на этом устройстве"}'
      else rm -f "$HOOK_DIR/push-subs/$h.json"; jq -cn '{ok: true, message: "Пуш-уведомления выключены"}'; fi ;;
    *) werr "Неизвестное действие" ;;
  esac
}

# ---- 11. Помощники: администратор домена ---------------------------------------------
# Файл: «ящик<TAB>домены через пробел». Помощник видит и меняет ящики только своих доменов
dadm_doms() { awk -F'\t' -v a="${1,,}" '$1 == a { print $2; exit }' "$DADM_FILE" 2>/dev/null; }
web_dadm() {
  local op a doms d
  op=$(jq -r '.op // "list"' <<<"$1"); a=$(jq -r '.addr // "" | ascii_downcase' <<<"$1")
  case "$op" in
    list) ;;
    set)
      valid_email "$a" && [[ -n "$(mb_resolve "$a")" ]] || { werr "Ящика нет"; return; }
      [[ -z "$(sh_gid "$a")" ]] || { werr "Общий ящик не может быть помощником"; return; }
      doms=""
      for d in $(jq -r '.doms // [] | .[] | ascii_downcase' <<<"$1"); do is_mail_domain "$d" && doms+="$d "; done
      [[ -n "$doms" ]] || { werr "Выберите хотя бы один домен"; return; }
      { awk -F'\t' -v a="$a" '$1 != a' "$DADM_FILE" 2>/dev/null; printf '%s\t%s\n' "$a" "${doms% }"; } >"$DADM_FILE.t" && mv -f "$DADM_FILE.t" "$DADM_FILE"
      chmod 600 "$DADM_FILE"
      mu_tell "$a" "$(mx_msg "🧑‍💼" "Вы — помощник администратора" "🌐 Домены: $(h "$(nolink "${doms% }")")" "В мини-приложении появилась вкладка «Ящики домена»: новые ящики, пароли, размер.")" 2>/dev/null || true ;;
    del)
      { awk -F'\t' -v a="$a" '$1 != a' "$DADM_FILE" 2>/dev/null; } >"$DADM_FILE.t" && mv -f "$DADM_FILE.t" "$DADM_FILE" ;;
    *) werr "Неизвестное действие"; return ;;
  esac
  jq -Rsc --argjson d "$(mail_domains | jq -Rsc 'split("\n") | map(select(length > 0))')" \
    '{list: [split("\n")[] | select(length > 0) | split("\t") | {a: .[0], doms: (.[1] // "" | split(" "))}], domains: $d, ok: true}' <"$( [[ -r "$DADM_FILE" ]] && echo "$DADM_FILE" || echo /dev/null)"
}

# Можно ли помощнику (роль dadmin, домены в WEB_DOMS) это действие — только над ящиками своих доменов
dadm_ok() { # ДЕЙСТВИЕ АРГУМЕНТЫ
  local a d op x
  [[ "${role:-}" == dadmin && -n "${WEB_DOMS:-}" ]] || return 1
  case "$1" in
    boxes|adm_tpl) [[ "$1" == boxes || "$(jq -r '.op // "list"' <<<"$2")" == list ]]; return ;;
    adm_boxadd) d=$(jq -r '.domain // "" | ascii_downcase' <<<"$2"); [[ " $WEB_DOMS " == *" $d "* ]]; return ;;
    adm_bulk) [[ "$(jq -r '.op // ""' <<<"$2")" == import ]]; return ;;
    box|adm_pass|adm_send) ;;
    adm_mb)
      op=$(jq -r '.op // ""' <<<"$2")
      [[ "$op" =~ ^(quota|alias_add|alias_del|fwd|vac|vac_get|log|del|apps|tfa_off|pmust|info|logins)$ ]] || return 1
      x=$(jq -r '.alias // "" | ascii_downcase' <<<"$2")
      [[ -z "$x" || " $WEB_DOMS " == *" ${x#*@} "* ]] || return 1 ;;
    *) return 1 ;;
  esac
  a=$(jq -r '.addr // "" | ascii_downcase' <<<"$2"); d="${a#*@}"
  [[ "$a" == ?*@?* && " $WEB_DOMS " == *" $d "* && "$a" != "${STALWART_ADMIN_USER,,}" ]] || return 1
  # Ящики администраторов сервера помощнику не трогать
  x=$(mu_line_addr "$a" 2>/dev/null | cut -f1)
  [[ ! "$x" =~ ^[0-9]+$ || " $MAX_ADMINS " != *" $x "* ]]
}
dadm_filter() { # ответ web_boxes → только ящики и домены помощника
  jq -c --arg d "$WEB_DOMS" '($d | split(" ")) as $D
    | .boxes |= map(select((.a | split("@")[1]) as $x | $D | index($x)))
    | .domains |= map(select(. as $x | $D | index($x)))
    | if .dq then .dq |= with_entries(select(.key as $x | $D | index($x))) else . end
    | del(.disk) | .dadm = true'
}

# ---- 12. Шаблоны ящиков (отделы) --------------------------------------------------------
# [{id, name, q (ГБ или null), sig (текст подписи с {name} {addr}), sh: [общие ящики]}]
tpl_list() { jq -c 'if type == "array" then . else [] end' "$BOX_TPL_FILE" 2>/dev/null || echo '[]'; }
tpl_apply() { # ID АДРЕС — подпись и общие ящики из шаблона
  local t a="$2" g nm sg
  t=$(tpl_list | jq -c --arg i "$1" '.[] | select(.id == $i)'); [[ -n "$t" ]] || return 1
  sg=$(jq -r '.sig // ""' <<<"$t")
  if [[ -n "$sg" ]]; then
    nm=$(st_cli get account "$(mb_resolve "$a")" --json 2>/dev/null | jq -r '.description // ""')
    sg="${sg//\{name\}/$nm}"; sg="${sg//\{addr\}/$a}"
    sig_save "$a" "$sg" keep >/dev/null 2>&1 || true
  fi
  while IFS= read -r g; do [[ -n "$g" ]] && sh_member "$g" "$a" add >/dev/null 2>&1; done < <(jq -r '.sh // [] | .[]' <<<"$t")
  return 0
}
web_tpl() {
  local op t id
  op=$(jq -r '.op // "list"' <<<"$1")
  case "$op" in
    list) ;;
    save)
      t=$(jq -c '{id: (.t.id // ""), name: (.t.name // "" | tostring | gsub("[\\t\\r\\n]"; " ") | .[0:40]), q: (.t.q | if type == "number" and . >= 0 and . <= 10000 then floor else null end),
        sig: (.t.sig // "" | tostring | .[0:2000]), sh: [.t.sh // [] | .[] | tostring | ascii_downcase] | .[0:10]}' <<<"$1") || { werr "Неверный шаблон"; return; }
      [[ -n "$(jq -r '.name' <<<"$t")" ]] || { werr "Назовите шаблон, например «Бухгалтерия»"; return; }
      id=$(jq -r '.id' <<<"$t"); [[ "$id" =~ ^[0-9a-f]{8}$ ]] || id=$(head -c 4 /dev/urandom | od -An -tx1 | tr -d ' \n')
      (( $(tpl_list | jq 'length') < 30 )) || tpl_list | jq -e --arg i "$id" 'any(.[]; .id == $i)' >/dev/null || { werr "Не больше 30 шаблонов"; return; }
      tpl_list | jq -c --argjson t "$(jq -c --arg i "$id" '.id = $i' <<<"$t")" '[.[] | select(.id != $t.id)] + [$t] | sort_by(.name)' >"$BOX_TPL_FILE.t" && mv -f "$BOX_TPL_FILE.t" "$BOX_TPL_FILE" ;;
    del)
      id=$(jq -r '.id // ""' <<<"$1")
      tpl_list | jq -c --arg i "$id" '[.[] | select(.id != $i)]' >"$BOX_TPL_FILE.t" && mv -f "$BOX_TPL_FILE.t" "$BOX_TPL_FILE" ;;
    *) werr "Неизвестное действие"; return ;;
  esac
  jq -cn --argjson l "$(tpl_list)" --argjson s "$(sh_groups_json | jq -c '[.[].a]')" '{ok: true, list: $l, shared: $s}'
}
