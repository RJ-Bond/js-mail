# ============================================================================
# Внешний мониторинг: сигнал «я жив» в healthchecks.io / Uptime Kuma каждые 30 минут
# ============================================================================
# monitor_ping ЧИСЛО_ПРОБЛЕМ [ТЕКСТ]
monitor_ping() {
  [[ -n "$MONITOR_URL" ]] || return 0
  local n="${1:-0}" msg="${2:-}" url="$MONITOR_URL" state=up
  if (( n == 0 )); then msg="OK"; else state=down; fi
  if [[ "$url" == */api/push/* ]]; then
    # Uptime Kuma (Push-монитор)
    url="${url%%\?*}?status=$state&msg=$(jq -rn --arg m "${msg:0:200}" '$m | @uri')&ping="
    curl -fsS -m 15 --retry 2 -o /dev/null "$url" 2>/dev/null
  else
    # healthchecks.io и совместимые: /fail — «есть проблемы», тело запроса попадает в журнал
    if [[ "$state" == "down" ]]; then url="${url%/}/fail"; fi
    curl -fsS -m 15 --retry 2 -o /dev/null --data-raw "${msg:0:10000}" "$url" 2>/dev/null
  fi
  local rc=$?
  printf '%s %s %s\n' "$(date +%s)" "$rc" "$state" >"$BASE_DIR/monitor-last" 2>/dev/null || true
  return "$rc"
}
# Панель: {op: st|set|test|off, url}
web_monitor() {
  local op u l
  op=$(jq -r '.op // "st"' <<<"$1")
  case "$op" in
    st) l=$(cat "$BASE_DIR/monitor-last" 2>/dev/null)
        jq -cn --arg u "$MONITOR_URL" --arg l "$l" '{on: ($u != ""), host: ($u | capture("^https?://(?<h>[^/]+)").h? // ""),
          kind: (if ($u | test("/api/push/")) then "kuma" elif $u != "" then "hc" else "" end),
          last: ($l | split(" ") | if length >= 2 then {ts: (.[0] | tonumber? // 0), ok: (.[1] == "0"), state: (.[2] // "up")} else null end)}' ;;
    set) u=$(jq -r '.url // "" | gsub("\\s"; "")' <<<"$1")
         [[ "$u" =~ ^https://[^[:space:]\"\'\<\>]{8,300}$ ]] || { werr "Нужен адрес вида https://hc-ping.com/…"; return; }
         MONITOR_URL="$u"
         monitor_ping 0 || { werr "Сервис не ответил — проверьте адрес. Ничего не сохранено"; return; }
         save_notify
         jq -cn '{ok: true, message: "Сторож включён: первый сигнал ушёл"}' ;;
    test) [[ -n "$MONITOR_URL" ]] || { werr "Сторож не настроен"; return; }
          monitor_ping 0 && jq -cn '{ok: true, message: "Сигнал отправлен"}' || werr "Сервис не ответил" ;;
    off) MONITOR_URL=""; save_notify; rm -f "$BASE_DIR/monitor-last"
         jq -cn '{ok: true, message: "Сторож выключен — удалите проверку и в самом сервисе"}' ;;
    *) werr "Неизвестное действие" ;;
  esac
}

do_monitor() (
  local arg="${1:-}" url=""
  case "$arg" in
    off)
      MONITOR_URL=""; save_notify
      ok "Внешний мониторинг отключён."
      note "Удалите проверку и в самом сервисе, иначе он сообщит, что сервер пропал."
      return 0 ;;
    test)
      [[ -n "$MONITOR_URL" ]] || die "Мониторинг не настроен: js-mail monitor setup"
      if monitor_ping 0; then ok "Сигнал отправлен: $MONITOR_URL"; else die "Сервис мониторинга не ответил."; fi
      return 0 ;;
    status)
      if [[ -n "$MONITOR_URL" ]]; then ok "Сигнал «я жив» уходит каждые 30 минут: $MONITOR_URL"; else log "Внешний мониторинг не настроен: js-mail monitor setup"; fi
      return 0 ;;
    ""|setup)
      hdr "🛰️  ВНЕШНИЙ МОНИТОРИНГ"
      printf '   %sЗачем:%s если пропадёт свет, интернет или зависнет сервер, он сам ничего сообщить\n' "$C_B" "$C_0"
      printf '   не сможет — и MAX промолчит. Поэтому сервер каждые 30 минут отправляет сигнал «я жив»\n'
      printf '   во внешний сервис. Нет сигнала час — сервис сам пришлёт вам письмо (или в Telegram).\n'
      printf '   Когда js-mail health находит проблемы, сервис тоже узнаёт об этом.\n\n'
      printf '   %sВариант 1. healthchecks.io — бесплатно, 5 минут%s\n' "$C_B" "$C_0"
      printf '   1) Откройте %shttps://healthchecks.io%s → «Sign Up», войдите по ссылке из письма.\n' "$C_V" "$C_0"
      printf '   2) Нажмите «Add Check». Откроется новая проверка.\n'
      printf '   3) Справа «Change Schedule…»: Period — %s30 minutes%s, Grace Time — %s30 minutes%s → «Save».\n' "$C_V" "$C_0" "$C_V" "$C_0"
      printf '      (Название можно сменить кнопкой с карандашом, например «JS Mail %s».)\n' "$MAIL_HOSTNAME"
      printf '   4) Скопируйте адрес «Ping URL» вида %shttps://hc-ping.com/1a2b3c4d-…%s\n' "$C_V" "$C_0"
      printf '   5) Вставьте его ниже. Сервер сразу отправит первый сигнал, и проверка станет зелёной (up).\n'
      printf '   6) Оповещения на email уже включены. Telegram и другие — в разделе «Integrations».\n\n'
      printf '   %sВариант 2. Свой Uptime Kuma%s\n' "$C_B" "$C_0"
      printf '   «Add New Monitor» → тип «Push» → Heartbeat Interval %s1800%s → скопируйте «Push URL» → «Save».\n\n' "$C_V" "$C_0"
      has_tty || die "Укажите адрес: js-mail monitor <Ping URL>"
      ask url "Ping URL" "$MONITOR_URL" ;;
    *) url="$arg" ;;
  esac
  [[ "$url" =~ ^https?://[^[:space:]]+$ ]] || die "Нужен адрес вида https://hc-ping.com/…"
  MONITOR_URL="$url"
  monitor_ping 0 || die "Сервис не ответил на $MONITOR_URL — проверьте адрес. Настройки не сохранены."
  save_notify
  ok "Мониторинг включён: первый сигнал отправлен, дальше — каждые 30 минут (вместе с js-mail health)."
  note "Откройте сервис: проверка должна стать зелёной (up). Проверить ещё раз: js-mail monitor test"
  note "Чтобы убедиться, что оповещение придёт, можно временно выключить сервер больше чем на час."
)

