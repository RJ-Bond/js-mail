# ---- Нагрузка сервера: процессор, память, swap, температура --------------------
SYS_HISTORY="$BASE_DIR/sys-history"
# Загрузка процессора, %: два снимка /proc/stat с паузой (по умолчанию 0,4 с)
# Без аргумента — средняя загрузка с прошлого замера (раз в минуту его обновляет цикл бота): панель не ждёт 0,4 с на каждый «Обзор»
CPU_SNAP="$BASE_DIR/.cpu-snap"
cpu_snap_put() { printf '%s %s %s\n' "$EPOCHSECONDS" "$1" "$2" >"$CPU_SNAP.$BASHPID" 2>/dev/null && mv -f "$CPU_SNAP.$BASHPID" "$CPU_SNAP" 2>/dev/null; return 0; }
cpu_pct() {
  local a b ts tot idl last age p
  if [[ -z "${1:-}" ]] && read -r ts tot idl last 2>/dev/null <"$CPU_SNAP" && [[ "$ts" =~ ^[0-9]+$ && "$last" =~ ^[0-9]+$ ]]; then
    age=$(( EPOCHSECONDS - ts ))
    if (( age >= 0 && age < 3 )); then printf '%s' "$last"; return 0; fi
    if (( age >= 3 && age <= 180 )); then
      b=$(awk '/^cpu /{print $2+$3+$4+$5+$6+$7+$8+$9, $5+$6}' /proc/stat)
      p=$(awk -v a="$tot $idl" -v b="$b" 'BEGIN { split(a, x, " "); split(b, y, " "); t = y[1] - x[1]; i = y[2] - x[2]; printf "%d", (t > 0 && i >= 0 ? (t - i) * 100 / t + 0.5 : 0) }')
      cpu_snap_put "$b" "$p"; printf '%s' "$p"; return 0
    fi
  fi
  a=$(awk '/^cpu /{print $2+$3+$4+$5+$6+$7+$8+$9, $5+$6}' /proc/stat); sleep "${1:-0.4}"
  b=$(awk '/^cpu /{print $2+$3+$4+$5+$6+$7+$8+$9, $5+$6}' /proc/stat)
  p=$(awk -v a="$a" -v b="$b" 'BEGIN { split(a, x, " "); split(b, y, " "); t = y[1] - x[1]; i = y[2] - x[2]; printf "%d", (t > 0 ? (t - i) * 100 / t + 0.5 : 0) }')
  cpu_snap_put "$b" "$p"; printf '%s' "$p"
}
mem_pct() { awk '/^MemAvailable:/{a=$2} /^MemTotal:/{t=$2} END{printf "%d", (t > 0 ? (t-a)*100/t + 0.5 : 0)}' /proc/meminfo; }
# Самая горячая температура датчиков, °C (пусто — датчиков нет, как в большинстве виртуалок)
cpu_temp() {
  local f t m=""
  for f in /sys/class/thermal/thermal_zone*/temp /sys/class/hwmon/hwmon*/temp1_input; do
    [[ -r "$f" ]] || continue
    t=$(<"$f"); [[ "$t" =~ ^[0-9]+$ ]] || continue
    (( t > 1000 )) && t=$(( t / 1000 ))
    (( t > 0 && t < 130 )) || continue
    [[ -n "$m" ]] && (( m >= t )) || m=$t
  done
  printf '%s' "$m"
}
# Раз в 10 минут из цикла бота: «время процессор% память%», 144 записи — сутки
sys_history_add() {
  local last=0 c
  [[ -r "$SYS_HISTORY" ]] && last=$(tail -n 1 "$SYS_HISTORY" | cut -d' ' -f1)
  (( $(date +%s) - ${last:-0} >= 590 )) || return 0
  c=$(cpu_pct 1)
  { [[ -r "$SYS_HISTORY" ]] && tail -n 143 "$SYS_HISTORY"; printf '%s %s %s\n' "$(date +%s)" "$c" "$(mem_pct)"; } >"$SYS_HISTORY.tmp"
  mv "$SYS_HISTORY.tmp" "$SYS_HISTORY"
}
# Контейнер JS Mail (его можно перезапускать из панели); чужие контейнеры сервера не трогаем
jsm_own_cont() {
  case "$1" in
    npm|stalwart-mail|js-mail-*|nextcloud-aio-*|"$RC_NAME") return 0 ;;
    *) return 1 ;;
  esac
}
# Запустить или перезапустить свой контейнер: остановленный — start, работающий — restart
jsm_restart_cont() {
  jsm_own_cont "$1" && [[ "$1" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]*$ ]] || return 2
  docker inspect "$1" >/dev/null 2>&1 || return 3
  if container_running "$1"; then timeout 120 docker restart "$1" >/dev/null 2>&1; else timeout 120 docker start "$1" >/dev/null 2>&1; fi || return 1
  sleep 2; container_running "$1"
}
# JSON для «Обзора»: {cpu, load[3], cores, temp, swap{used,total}, cont{run,all,down[{n,own}]}, hist[[ts,cpu,mem]…]}
sys_json() {
  local l1 l5 l15 st sw cr ca
  read -r l1 l5 l15 _ </proc/loadavg
  sw=$(awk '/^SwapTotal:/{t=$2} /^SwapFree:/{f=$2} END{printf "%d %d", (t-f)*1024, t*1024}' /proc/meminfo)
  # Служебные контейнеры Nextcloud AIO запускаются ненадолго и сами останавливаются — их не считаем
  local cl
  cl=$(docker ps -a --format '{{.Names}} {{.State}}' 2>/dev/null | grep -Ev '^nextcloud-aio-(watchtower|domaincheck|borgbackup) (exited|created)$' || true)
  cr=$(grep -c ' running$' <<<"$cl" || true); ca=$(grep -c . <<<"$cl" || true)
  # Что остановлено: имя и можно ли перезапустить из панели (только свои контейнеры JS Mail)
  local dn
  dn=$(awk 'NF >= 2 && $2 != "running" { print $1 }' <<<"$cl" | head -n 20 | while read -r n; do
    if jsm_own_cont "$n"; then printf '%s\t1\n' "$n"; else printf '%s\t0\n' "$n"; fi; done \
    | jq -Rsc 'split("\n") | map(select(length > 0) | split("\t") | {n: .[0], own: (.[1] == "1")})')
  st=$( { [[ -r "$SYS_HISTORY" ]] && cat "$SYS_HISTORY"; } | awk 'NF == 3 { printf "[%d,%d,%d]\n", $1, $2, $3 }' | jq -sc .)
  jq -cn --arg c "$(cpu_pct)" --arg l1 "$l1" --arg l5 "$l5" --arg l15 "$l15" --arg n "$(nproc 2>/dev/null || echo 1)" --arg t "$(cpu_temp)" \
    --arg su "${sw% *}" --arg stt "${sw#* }" --arg cr "${cr:-0}" --arg ca "${ca:-0}" --argjson h "${st:-[]}" --argjson dn "${dn:-[]}" \
    '{cpu: ($c | tonumber? // 0), load: [$l1, $l5, $l15] | map(tonumber? // 0), cores: ($n | tonumber? // 1), temp: ($t | tonumber? // null),
      swap: {used: ($su | tonumber? // 0), total: ($stt | tonumber? // 0)}, cont: {run: ($cr | tonumber? // 0), all: ($ca | tonumber? // 0), down: $dn}, hist: $h}'
}
# Строка-график за сутки для бота: по квадрату на час (🟩 до 50% · 🟨 до 75% · 🟧 до 90% · 🟥 выше);
# КОЛОНКА 2 — процессор, 3 — память. Эмодзи, а не ▁▂▃: блоки в шрифте MAX сливаются в сплошную полосу
sys_spark() {
  [[ -r "$SYS_HISTORY" ]] || return 0
  awk -v c="${1:-2}" -v now="$(date +%s)" 'NF == 3 && now - $1 < 86400 { h = int((now - $1) / 3600); s[h] += $c; n[h]++ }
    END { o = ""; k = 0
      for (h = 23; h >= 0; h--) { if (!n[h]) continue; v = s[h] / n[h]
        o = o (v < 50 ? "🟩" : v < 75 ? "🟨" : v < 90 ? "🟧" : "🟥"); k++ }
      if (k >= 3) print o }' "$SYS_HISTORY"
}

