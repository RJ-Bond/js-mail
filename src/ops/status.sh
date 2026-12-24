# ---- Публичная страница состояния ---------------------------------------------
# https://<почтовый хост>/js-mail-app/status — без входа: работает ли почта сейчас, идут ли работы,
# доступность за 30 дней и последние сбои. Каждые 5 минут (cron: js-mail status-page --cron) сервер
# проверяет приём, отправку, чтение почты и веб-почту и пишет status.json рядом с мини-приложением.
# На странице только то, что и так видно снаружи: никаких адресов, IP и текстов ошибок.
STATUS_JSON="$BASE_DIR/hook/app/status.json"
STATUS_OFF="$BASE_DIR/status-off"          # администратор скрыл страницу
STATUS_MAINT="$BASE_DIR/status-maint"      # «Идут работы»: время<TAB>текст
MAINT_PLAN="$BASE_DIR/maint-plan"          # плановые работы: начало<TAB>конец<TAB>текст
STATUS_HIST="$BASE_DIR/status-hist"        # замеры: время 0|1 (1 — что-то не работало), 30 дней
STATUS_EV="$BASE_DIR/status-events"        # смены состояния: время<TAB>ok|down|maint<TAB>что

status_port() { timeout 3 bash -c "exec 3<>/dev/tcp/127.0.0.1/$1" 2>/dev/null; }
# Проверка служб: строки «ключ<TAB>название<TAB>0|1»
status_probe() {
  local st=0
  container_running stalwart-mail || st=1
  printf 'in\tПриём писем\t%s\n' "$( ((st == 0)) && status_port 25 && echo 1 || echo 0)"
  printf 'out\tОтправка писем\t%s\n' "$( ((st == 0)) && { status_port 465 || status_port 587; } && echo 1 || echo 0)"
  printf 'imap\tПочта в программах и на телефоне\t%s\n' "$( ((st == 0)) && status_port 993 && echo 1 || echo 0)"
  # Веб-почта — если она есть: Roundcube или установленный Nextcloud
  local wc=""
  if wm_rc; then wc="$RC_NAME"; elif docker inspect nextcloud-aio-apache >/dev/null 2>&1; then wc=nextcloud-aio-apache; fi
  [[ -z "$wc" ]] || printf 'web\tВеб-почта\t%s\n' "$(container_running "$wc" && echo 1 || echo 0)"
}
# Работы для мини-приложения: идут сейчас или начнутся в ближайшие трое суток → {on, a, b, t} или null
maint_json() {
  local now a="" b=0 t=""
  now=$(date +%s)
  if [[ -r "$STATUS_MAINT" ]]; then
    IFS=$'\t' read -r a t <"$STATUS_MAINT" || true
    jq -cn --arg a "$a" --arg t "$t" '{on: true, a: ($a | tonumber? // 0), b: 0, t: $t}'; return
  fi
  [[ -r "$MAINT_PLAN" ]] && { IFS=$'\t' read -r a b t <"$MAINT_PLAN" || true; }
  if [[ "$a" =~ ^[0-9]+$ && "$b" =~ ^[0-9]+$ ]] && (( b > now && a - now <= 259200 )); then
    jq -cn --argjson a "$a" --argjson b "$b" --arg t "$t" --argjson n "$now" '{on: ($n >= $a), a: $a, b: $b, t: $t}'
  else echo null; fi
}
# В подоболочке без set -e: первые запуски (ещё нет истории) не должны обрывать команду
status_write() (
  set +e +o pipefail
  local now probe bad="" state note="" mt="" prev up30 ev pa="" pb="" pt="" plan=null
  [[ -f "$STATUS_OFF" ]] && { rm -f "$STATUS_JSON"; return 0; }
  [[ -d "${STATUS_JSON%/*}" ]] || return 0
  now=$(date +%s)
  probe=$(status_probe)
  bad=$(awk -F'\t' '$3 == "0" { printf "%s%s", (n++ ? ", " : ""), $2 }' <<<"$probe")
  [[ -r "$STATUS_MAINT" ]] && IFS=$'\t' read -r mt note <"$STATUS_MAINT"
  # Плановые работы: в своё время включаются сами и сами заканчиваются
  [[ -r "$MAINT_PLAN" ]] && IFS=$'\t' read -r pa pb pt <"$MAINT_PLAN"
  if [[ "$pa" =~ ^[0-9]+$ && "$pb" =~ ^[0-9]+$ ]]; then
    if (( now >= pb )); then rm -f "$MAINT_PLAN"
    elif (( now >= pa )); then [[ -n "$mt" ]] || { mt="$pa"; note="$pt"; }
    else plan=$(jq -cn --argjson a "$pa" --argjson b "$pb" --arg t "$pt" '{a: $a, b: $b, t: $t}'); fi
  fi
  if [[ -f "$BASE_DIR/moving" ]]; then state=maint; note="${note:-Переезд на новый сервер}"
  elif [[ -n "$mt" ]]; then state=maint
  elif [[ -n "$bad" ]]; then state=down
  else state=ok; fi
  # История: замер раз в 5 минут, 30 дней; работы не считаются сбоем
  { tail -n 8700 "$STATUS_HIST" 2>/dev/null; printf '%s %s\n' "$now" "$([[ "$state" == down ]] && echo 1 || echo 0)"; } >"$STATUS_HIST.tmp" && mv -f "$STATUS_HIST.tmp" "$STATUS_HIST"
  up30=$(awk -v t="$(( now - 30 * 86400 ))" '$1 >= t { n++; b += $2 } END { if (n) printf "%.2f", 100 - b * 100 / n; else print "100" }' "$STATUS_HIST")
  prev=$(tail -n 1 "$STATUS_EV" 2>/dev/null | cut -f2)
  if [[ "$state" != "${prev:-ok}" ]] || [[ ! -s "$STATUS_EV" && "$state" != ok ]]; then
    printf '%s\t%s\t%s\n' "$now" "$state" "$([[ "$state" == down ]] && printf '%s' "$bad" || printf '%s' "$note")" >>"$STATUS_EV"
    tail -n 200 "$STATUS_EV" >"$STATUS_EV.tmp" && mv -f "$STATUS_EV.tmp" "$STATUS_EV"
  fi
  ev=$(awk -F'\t' -v OFS='\t' '{ print $1, $2, $3 }' "$STATUS_EV" 2>/dev/null | tail -n 20 | jq -R -s -c 'split("\n") | map(select(length > 0) | split("\t") | {ts: (.[0] | tonumber), st: .[1], t: (.[2] // "")}) | reverse')
  jq -cn --argjson ts "$now" --arg st "$state" --arg note "$note" --argjson mt "${mt:-0}" --arg dom "${MAIL_DOMAIN:-}" --argjson up "$up30" \
    --argjson ev "${ev:-[]}" --arg p "$probe" --argjson hist "$(status_days)" --argjson plan "$plan" \
    '{ts: $ts, plan: $plan, state: $st, note: $note, since: $mt, domain: $dom, up30: $up, events: $ev, days: $hist,
      svc: ($p | split("\n") | map(select(length > 0) | split("\t") | {k: .[0], n: .[1], ok: (.[2] == "1")}))}' >"$STATUS_JSON.tmp" \
    && chmod 644 "$STATUS_JSON.tmp" && mv -f "$STATUS_JSON.tmp" "$STATUS_JSON"
)
# Полоса за 30 дней: по дню — доля минут со сбоем (−1 — нет замеров)
status_days() {
  local now; now=$(date +%s)
  awk -v now="$now" 'BEGIN { for (i = 0; i < 30; i++) { n[i] = 0; b[i] = 0 } }
    { d = int((now - $1) / 86400); if (d >= 0 && d < 30) { n[d]++; b[d] += $2 } }
    END { printf "["; for (i = 29; i >= 0; i--) { printf "%s%s", (i < 29 ? "," : ""), (n[i] ? sprintf("%.3f", b[i] / n[i]) : "-1") } printf "]" }' "$STATUS_HIST" 2>/dev/null || echo '[]'
}

# Админка: состояние страницы, «Идут работы», скрыть или показать
web_status() {
  local op note url pa pb msg=""
  op=$(jq -r '.op // "st"' <<<"$1")
  url="https://${MAIL_HOSTNAME}/js-mail-app/status"
  case "$op" in
    st) ;;
    maint) note=$(jq -r '.note // "" | gsub("[\\t\\n\\r]"; " ") | .[0:200]' <<<"$1")
           [[ -n "$note" ]] || note="Идут плановые работы"
           printf '%s\t%s\n' "$(date +%s)" "$note" >"$STATUS_MAINT" ;;
    maintoff) rm -f "$STATUS_MAINT" "$MAINT_PLAN" ;;
    plan)
      note=$(jq -r '.note // "" | gsub("[\\t\\n\\r]"; " ") | .[0:200]' <<<"$1"); [[ -n "${note// /}" ]] || note="Почта может быть недоступна"
      pa=$(jq -r '.at // 0 | tonumber? // 0 | floor' <<<"$1"); pb=$(jq -r '.till // 0 | tonumber? // 0 | floor' <<<"$1")
      (( pa > $(date +%s) - 300 && pa < $(date +%s) + 60 * 86400 )) || { werr "Начало работ — в будущем, не дальше двух месяцев"; return; }
      (( pb > pa && pb - pa <= 172800 )) || { werr "Работы длятся от минуты до двух суток"; return; }
      printf '%s\t%s\t%s\n' "$pa" "$pb" "$note" >"$MAINT_PLAN"; msg="Работы запланированы"
      if [[ "$(jq -r '.max // false' <<<"$1")" == true ]]; then
        max_configured || { werr "Работы запланированы, но бот MAX не подключён — сообщение не ушло"; return; }
        news_spawn "$(news_add "Плановые работы" "**Когда:** $(date -d "@$pa" '+%d.%m, %H:%M') — $(date -d "@$pb" "+$( [[ "$(date -d "@$pa" +%F)" == "$(date -d "@$pb" +%F)" ]] || printf '%%d.%%m, ')%H:%M")"$'\n\n'"$note"$'\n\n'"Письма не потеряются: они придут, когда всё заработает." "$(jq -cn --argjson p "$pb" '{k: "work", pin: $p}')")"
        msg="Работы запланированы, сообщение в MAX отправляется"
      fi ;;
    planoff) rm -f "$MAINT_PLAN"; msg="План отменён" ;;
    hide) : >"$STATUS_OFF" ;;
    show) rm -f "$STATUS_OFF" ;;
    *) werr "Неизвестное действие"; return ;;
  esac
  if [[ "$op" != st || ! -s "$STATUS_JSON" ]]; then status_write >/dev/null 2>&1 || true; fi
  jq -cn --arg u "$url" --argjson on "$([[ -f "$STATUS_OFF" ]] && echo false || echo true)" --slurpfile s <(cat "$STATUS_JSON" 2>/dev/null || echo null) \
    --argjson plan "$(IFS=$'\t'; read -r pa pb note < <(cat "$MAINT_PLAN" 2>/dev/null; echo); [[ -n "$pa" ]] && jq -cn --arg a "$pa" --arg b "$pb" --arg t "$note" '{a: ($a | tonumber), b: ($b | tonumber), t: $t}' || echo null)" \
    --arg msg "$(case "$op" in plan|planoff) echo "$msg" ;; maint) echo "На странице: идут работы" ;; maintoff) echo "Работы завершены" ;; hide) echo "Страница скрыта" ;; show) echo "Страница открыта" ;; esac)" \
    '{url: $u, on: $on, s: ($s[0] // null), plan: $plan} + (if $msg != "" then {message: $msg} else {} end)'
}

do_status_page() {
  case "${1:-}" in
    --cron) status_write ;;
    maint) shift; printf '%s\t%s\n' "$(date +%s)" "${*:-Идут плановые работы}" >"$STATUS_MAINT"; status_write; ok "На странице состояния: идут работы." ;;
    done|maintoff) rm -f "$STATUS_MAINT"; status_write; ok "Работы завершены." ;;
    off) : >"$STATUS_OFF"; status_write; ok "Страница состояния скрыта." ;;
    on) rm -f "$STATUS_OFF"; status_write; ok "Страница состояния открыта." ;;
    *) status_write
       if [[ -f "$STATUS_OFF" ]]; then log "Страница состояния скрыта: js-mail status-page on"
       else ok "Страница состояния: https://$MAIL_HOSTNAME/js-mail-app/status"; jq -r '"   " + .state + " · доступность за 30 дней " + (.up30 | tostring) + "%"' "$STATUS_JSON" 2>/dev/null; fi
       note "js-mail status-page maint «текст» — идут работы · done — завершены · off / on — скрыть / показать" ;;
  esac
}
