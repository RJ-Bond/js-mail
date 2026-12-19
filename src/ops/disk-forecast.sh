# ---- Прогноз заполнения диска ------------------------------------------------
DISK_HISTORY="$BASE_DIR/disk-history"
# Раз в сутки: «время занято_КБ»; хранится 60 записей
disk_history_add() {
  local last=0 used
  [[ -r "$DISK_HISTORY" ]] && last=$(tail -n 1 "$DISK_HISTORY" | cut -d' ' -f1)
  (( $(date +%s) - ${last:-0} >= 72000 )) || return 0
  used=$(df -k --output=used / | tail -n 1 | tr -dc '0-9')
  [[ -n "$used" ]] || return 0
  { [[ -r "$DISK_HISTORY" ]] && tail -n 59 "$DISK_HISTORY"; printf '%s %s\n' "$(date +%s)" "$used"; } >"$DISK_HISTORY.tmp"
  mv "$DISK_HISTORY.tmp" "$DISK_HISTORY"
}
# Через сколько дней кончится место при нынешнем росте (пусто — данных мало или не растёт)
disk_days_left() {
  local avail now used
  [[ -r "$DISK_HISTORY" ]] || return 0
  avail=$(df -k --output=avail / | tail -n 1 | tr -dc '0-9')
  used=$(df -k --output=used / | tail -n 1 | tr -dc '0-9')
  now=$(date +%s)
  # Самая старая запись не старше 30 дней и не моложе 3 дней
  awk -v now="$now" -v used="$used" -v avail="$avail" '
    now - $1 <= 30 * 86400 && now - $1 >= 3 * 86400 && !t0 { t0 = $1; u0 = $2 }
    END {
      if (!t0) exit
      rate = (used - u0) / ((now - t0) / 86400)
      if (rate <= 0) exit
      printf "%d", avail / rate
    }' "$DISK_HISTORY"
}

