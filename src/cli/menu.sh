# ============================================================================
# Меню
# ============================================================================
dot() { if "$@" >/dev/null 2>&1; then printf '\e[32m●\e[0m'; else printf '\e[31m●\e[0m'; fi; }

# Правая граница ставится позиционированием курсора — ширина эмодзи не важна
row() { printf '║%s\e[68G║\n' "${1:-}"; }
bar() { printf '%s══════════════════════════════════════════════════════════════════%s\n' "$1" "$2"; }

configured_word() { if "$@"; then echo "Настроен"; else echo "Не настроен"; fi; }
onoff() { if "$@"; then printf '\e[32m●\e[0m'; else printf '\e[2m○\e[0m'; fi; }
monitor_configured() { [[ -n "$MONITOR_URL" ]]; }

# --- Проверка новой версии js-mail -----------------------------------------
# В файле LATEST_STATE хранится "время_проверки версия"; меню читает его мгновенно,
# а свежую версию узнаёт фоновый процесс не чаще раза в час. Рядом — CHANGELOG.md той же версии.
LATEST_CHANGELOG="$BASE_DIR/latest-changelog.md"
version_gt() {
  [[ "$1" != "$2" && "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n 1)" == "$1" ]]
}

# CHANGELOG.md рядом со скриптом на GitHub
fetch_changelog() { # АДРЕС_СКРИПТА
  local tmp
  [[ "$1" == */install.sh ]] || return 0
  tmp=$(mktemp "$BASE_DIR/.chl.XXXXXX") || return 1
  if curl -fsSL -m 8 "${1%/*}/CHANGELOG.md" -o "$tmp" 2>/dev/null; then mv -f "$tmp" "$LATEST_CHANGELOG"; else rm -f "$tmp"; fi
}

refresh_latest_version() {
  local v tmp url
  [[ "$GITHUB_REPO_URL" != *"<USER>"* ]] || return 0
  url=$(script_fresh_url)
  v=$(curl -fsSL -m 8 "$url" 2>/dev/null | sed -n 's/^JS_VERSION="\([0-9][0-9.]*\)".*/\1/p' | head -n 1 || true)
  [[ -n "$v" ]] || return 0
  if [[ "$url" == */install.sh ]] && version_gt "$v" "$JS_VERSION"; then
    fetch_changelog "$url" || return 0
  fi
  tmp=$(mktemp "$BASE_DIR/.latest.XXXXXX") || return 0
  printf '%s %s\n' "$(date +%s)" "$v" >"$tmp"
  mv -f "$tmp" "$LATEST_STATE"
}

# Версия на GitHub, если она новее установленной (иначе пусто)
newer_version() {
  local ts=0 v="" maxage="${1:-3600}"
  if [[ ! -e "$LATEST_STATE" ]]; then refresh_latest_version; fi
  if [[ -r "$LATEST_STATE" ]]; then read -r ts v <"$LATEST_STATE" || true; fi
  if (( $(date +%s) - ${ts:-0} > maxage )); then
    ( trap '' HUP; refresh_latest_version ) >/dev/null 2>&1 </dev/null &
    disown 2>/dev/null || true
  fi
  if [[ -n "$v" ]] && version_gt "$v" "$JS_VERSION"; then printf '%s' "$v"; fi
}

# --- Новые версии контейнеров -------------------------------------------------
# Сравниваем дайджест образа в реестре с локальным, ничего не скачивая.
# Результат — в UPDATES_STATE: "время_проверки Имя1,Имя2" (пусто — всё актуально).
UPDATES_STATE="$BASE_DIR/updates-available"

# image_has_update ОБРАЗ: 0 — есть новее, 1 — актуален, 2 — не удалось проверить
image_has_update() {
  local img="$1" remote digests
  remote=$(timeout 30 docker buildx imagetools inspect --format '{{.Manifest.Digest}}' "$img" 2>/dev/null) || return 2
  [[ "$remote" == sha256:* ]] || return 2
  digests=$(docker image inspect -f '{{range .RepoDigests}}{{.}} {{end}}' "$img" 2>/dev/null) || return 2
  [[ " $digests" == *"@$remote"* ]] && return 1
  return 0
}

UPDATES_VERS="$BASE_DIR/updates-versions"

# Последний выпуск на GitHub (без «v»)
gh_latest() {
  curl -fsS -m 10 -H 'Accept: application/vnd.github+json' "https://api.github.com/repos/$1/releases/latest" 2>/dev/null \
    | jq -r '.tag_name // empty' 2>/dev/null | sed 's/^v//'
}

# image_versions ИМЯ ОБРАЗ → «СЕЙЧАС<TAB>ВЫШЛА<TAB>ДАТА_СБОРКИ<TAB>ДОП» (пустые поля — «-»)
image_versions() {
  local name="$1" img="$2" cfg arch cur="" new="" bd="" ncv=""
  arch=$(dpkg --print-architecture 2>/dev/null || echo amd64)
  cfg=$(timeout 40 docker buildx imagetools inspect --format '{{json .Image}}' "$img" 2>/dev/null \
    | jq -c --arg a "linux/$arch" 'if has($a) then .[$a] elif .config then . else (to_entries[0].value // {}) end' 2>/dev/null) || cfg='{}'
  bd=$(jq -r '.created // empty' <<<"$cfg" 2>/dev/null | cut -c1-10)
  [[ -z "$bd" ]] || bd=$(date -d "$bd" +%d.%m 2>/dev/null || echo "")
  case "$name" in
    Stalwart*)
      cur=$(docker exec stalwart-mail stalwart --version 2>/dev/null | grep -oE '[0-9]+(\.[0-9]+)+' | head -n 1)
      new=$(gh_latest stalwartlabs/stalwart)
      # Образ закреплён на старшей версии (тег v1): выпуск другой старшей версии сюда не придёт
      [[ -z "$cur" || -z "$new" || "${cur%%.*}" == "${new%%.*}" ]] || new="" ;;
    Nginx*)
      cur=$(docker image inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$img" 2>/dev/null | sed -n 's/^NPM_BUILD_VERSION=//p')
      new=$(jq -r '.config.Env[]? | select(startswith("NPM_BUILD_VERSION=")) | sub("^NPM_BUILD_VERSION="; "")' <<<"$cfg" 2>/dev/null) ;;
    Roundcube*)
      cur=$(docker exec "$RC_NAME" grep -oE "RCMAIL_VERSION', '[0-9.]+" /var/www/html/program/include/iniset.php 2>/dev/null | grep -oE '[0-9]+(\.[0-9]+)+' | head -n 1)
      new=$(gh_latest roundcube/roundcubemail) ;;
    Nextcloud*)
      cur=$(docker exec nextcloud-aio-mastercontainer cat /var/www/docker-aio/php/templates/includes/aio-version.twig 2>/dev/null | tr -dc '0-9.')
      new=$(gh_latest nextcloud/all-in-one)
      ncv=$(docker exec nextcloud-aio-nextcloud sed -n "s/.*OC_VersionString = '\([^']*\)'.*/\1/p" /var/www/html/version.php 2>/dev/null | head -n 1) ;;
  esac
  printf '%s\t%s\t%s\t%s\n' "${cur:--}" "${new:--}" "${bd:--}" "${ncv:--}"
}

refresh_container_updates() {
  local pair name img rc out="" tmp vers=""
  command -v docker >/dev/null 2>&1 || return 0
  local wpair="Nextcloud AIO|$AIO_IMAGE"
  wm_rc && wpair="Roundcube|$RC_IMAGE"
  for pair in "Stalwart (почта)|$STALWART_IMAGE" "Nginx Proxy Manager|$NPM_IMAGE" "$wpair"; do
    name="${pair%%|*}"; img="${pair#*|}"
    docker image inspect "$img" >/dev/null 2>&1 || continue
    rc=0; image_has_update "$img" || rc=$?
    if [[ $rc -eq 0 ]]; then out+="$name,"; vers+="$name"$'\t'"$(image_versions "$name" "$img")"$'\n'; fi
  done
  printf '%s' "$vers" >"$UPDATES_VERS.tmp" 2>/dev/null && mv -f "$UPDATES_VERS.tmp" "$UPDATES_VERS"
  tmp=$(mktemp "$BASE_DIR/.updates.XXXXXX") || return 0
  printf '%s %s\n' "$(date +%s)" "${out%,}" >"$tmp"
  mv -f "$tmp" "$UPDATES_STATE"
}

# cu_lines [short] — по строке на контейнер: «Nextcloud AIO: 15.2.0 → 15.3.0 (сейчас Nextcloud 32.0.3)»;
# short — коротко для меню: «AIO 15.2.0→15.3.0»
cu_lines() {
  local cu name l cur new bd ncv out
  cu=$(container_updates)
  [[ -n "$cu" ]] || return 0
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    l=$(awk -F'\t' -v n="$name" '$1 == n' "$UPDATES_VERS" 2>/dev/null | head -n 1)
    IFS=$'\t' read -r _ cur new bd ncv <<<"$l"
    [[ "$cur" != "-" ]] || cur=""; [[ "$new" != "-" ]] || new=""; [[ "$bd" != "-" ]] || bd=""; [[ "$ncv" != "-" ]] || ncv=""
    if [[ "${1:-}" == "short" ]]; then
      name="${name//Stalwart (почта)/Stalwart}"; name="${name//Nginx Proxy Manager/NPM}"; name="${name//Nextcloud AIO/AIO}"
      if [[ -n "$cur" && -n "$new" && "$cur" != "$new" ]]; then out="$name $cur→$new"
      elif [[ -n "$bd" ]]; then out="$name ${cur:+$cur }сборка $bd"
      else out="$name"; fi
    else
      if [[ -n "$cur" && -n "$new" && "$cur" != "$new" ]]; then out="$name: $cur → $new"
      elif [[ -n "$cur" ]]; then out="$name $cur: новая сборка${bd:+ от $bd}"
      else out="$name: новая версия${bd:+ от $bd}"; fi
      [[ -z "$ncv" ]] || out+=" (сейчас Nextcloud $ncv)"
    fi
    printf '%s\n' "$out"
  done < <(tr ',' '\n' <<<"$cu")
}

# Список контейнеров с доступным обновлением через запятую (пусто — всё актуально);
# устаревшие данные обновляются в фоне не чаще раза в 6 часов
container_updates() {
  local ts=0 list=""
  if [[ -r "$UPDATES_STATE" ]]; then read -r ts list <"$UPDATES_STATE" || true; fi
  if (( $(date +%s) - ${ts:-0} > 21600 )); then
    ( trap '' HUP; refresh_container_updates ) >/dev/null 2>&1 </dev/null &
    disown 2>/dev/null || true
  fi
  printf '%s' "$list"
}
max_configured() { [[ -n "$MAX_BOT_TOKEN" && -n "$MAX_CHAT_ID" ]]; }

# Две колонки пунктов: вторая начинается с 37-й позиции (позиционированием курсора)
# Цвета меню. Значки красятся цветом раздела: в терминалах без цветных эмодзи
# (консоль Proxmox, PuTTY) они рисуются одноцветными символами и так становятся цветными.
M_MAIL=""; M_STAT=""; M_NET=""; M_BAK=""; M_UPD=""; M_SRV=""; M_RED=""
if [[ -n "$C_0" ]]; then
  M_MAIL=$'\e[94m'; M_STAT=$'\e[92m'; M_NET=$'\e[96m'; M_BAK=$'\e[95m'; M_UPD=$'\e[93m'; M_SRV=$'\e[37m'; M_RED=$'\e[91m'
fi
# ic ЦВЕТ ЗНАЧОК
ic() { printf '%s%s%s' "$1" "$2" "$C_0"; }
# mi ЦВЕТ НОМЕР ЗНАЧОК ТЕКСТ — пункт меню
mi() { printf '%s%3s)%s %s %s' "$C_B$1" "$2" "$C_0" "$(ic "$1" "$3")" "$4"; }
row2() { printf '║   %s\e[38G%s\e[68G║\n' "$1" "${2:-}"; }
# sec ЦВЕТ ЗАГОЛОВОК
sec() { row "  $1▌$C_0 $C_B$1$2$C_0"; }

# «5 мин назад», «3 ч назад»
ago() {
  local d=$(( $(date +%s) - ${1:-0} ))
  if (( d < 90 )); then echo "только что"
  elif (( d < 3600 )); then echo "$(( d / 60 )) мин назад"
  elif (( d < 172800 )); then echo "$(( d / 3600 )) ч назад"
  else echo "$(( d / 86400 )) дн. назад"; fi
}

# «сегодня 03:30», «вчера 03:30», «14.12 03:30»
when() {
  local t="$1"
  if [[ "$(date -d "@$t" +%F)" == "$(date +%F)" ]]; then date -d "@$t" '+сегодня %H:%M'
  elif [[ "$(date -d "@$t" +%F)" == "$(date -d yesterday +%F)" ]]; then date -d "@$t" '+вчера %H:%M'
  else date -d "@$t" '+%d.%m %H:%M'; fi
}

# health_cats — проблемы последней проверки по группам: «DNS 3 · SSL 2 · очередь 1»
health_cats() {
  local k c
  local -A n=()
  local -a order=(DNS SSL службы доставка бэкапы ресурсы ящики прочее)
  [[ -s "$BASE_DIR/health-keys" ]] || return 0
  while IFS= read -r k; do
    [[ -n "$k" ]] || continue
    case "$k" in
      a-*|mx-*|spf-*|dmarc-*|dkim-*|ptr|aaaa|mtasts*) c=DNS ;;
      ssl-*) c=SSL ;;
      queue|relay|deltest|out|bl-*|mtu) c=доставка ;;
      backup|bcheck) c=бэкапы ;;
      disk|diskfc|ram|logs) c=ресурсы ;;
      quota-*) c=ящики ;;
      c|c-*|p|p-*|f|bot|stkey|dfw|reboot|web*) c=службы ;;
      *) c=прочее ;;
    esac
    n[$c]=$(( ${n[$c]:-0} + 1 ))
  done <"$BASE_DIR/health-keys"
  local out=""
  for c in "${order[@]}"; do [[ -n "${n[$c]:-}" ]] && out+="${out:+ · }$c ${n[$c]}"; done
  printf '%s' "$out"
}

draw_dashboard() {
  local mem disk newv cupd="" pub lip="" st=""
  load_env
  newv=$(newer_version 900)
  if command -v docker >/dev/null 2>&1 && [[ -n "$MAIL_DOMAIN" ]]; then cupd=$(container_updates); fi
  public_ip >/dev/null
  PUBLIC_IP_CACHE=$(public_ip)
  pub="$PUBLIC_IP_CACHE"
  if behind_nat; then lip=$(local_ipv4); fi
  mem=$(awk '/^MemAvailable:/{a=$2} /^MemTotal:/{t=$2}
    END{printf "%.1f / %.1f ГБ (%d%%)", (t-a)/1048576, t/1048576, (t-a)*100/t}' /proc/meminfo)
  disk=$(df -k / | awk 'NR==2{printf "%.0f / %.0f ГБ (%s)", $3/1048576, $2/1048576, $5}')

  clear 2>/dev/null || printf '\033c'
  local vcol="$C_D"
  [[ -n "$newv" ]] && vcol="$C_Y$C_B"
  bar "╔" "╗"
  printf '║   %s %sJS Mail%s · %s\e[57G%sv%s%s\e[68G║\n' "$(ic "$M_UPD" "🚀")" "$C_B" "$C_0" "${MAIL_HOSTNAME:-почта и облако на Debian 13}" "$vcol" "$JS_VERSION" "$C_0"
  bar "╠" "╣"
  if [[ -n "$MAIL_DOMAIN" ]]; then
    row "  $(ic "$M_NET" "☁️ ") $NC_DOMAIN   $(ic "$M_MAIL" "✉️ ") $MAIL_HOSTNAME"
  else
    row "  ${C_Y}⚙️  Сервер ещё не установлен — выберите пункт 16${C_0}"
  fi
  row "  $(ic "$M_NET" "🌍") ${C_D}IP:${C_0} $C_V$pub$C_0${lip:+  ${C_D}→ 🏠${C_0} $lip}"
  row "  $(ic "$M_BAK" "🧠") ${C_D}RAM:${C_0} $mem    $(ic "$M_BAK" "💽") ${C_D}Диск:${C_0} $disk"
  row "  $(ic "$M_MAIL" "📦") NPM $(dot container_running npm)  Stalwart $(dot container_running stalwart-mail)  $(web_label) $(dot container_running "$(web_cont)")  Fail2ban $(dot systemctl is-active --quiet fail2ban)"

  if [[ -n "$MAIL_DOMAIN" ]]; then
    # Итог последней проверки (cron каждые 30 минут)
    local hts=0 hn="" hq="" hfirst="" stale=""
    if [[ -r "$HEALTH_LAST" ]]; then IFS=$' \t' read -r hts hn hq hfirst <"$HEALTH_LAST" || true; fi
    if [[ -z "$hn" ]]; then
      row "  $(ic "$M_STAT" "🩺") Проверка ещё не выполнялась — пункт 5"
    elif health_before_boot "$hts"; then
      row "  $(ic "$M_STAT" "🩺") После перезагрузки ещё не проверялось ${C_D}· сама через пару минут или пункт 5${C_0}"
    else
      (( $(date +%s) - hts > 7200 )) && stale=" ${C_Y}(давно)${C_0}"
      if (( hn == 0 )); then
        row "  $(ic "$M_STAT" "🩺") ${C_G}Проблем нет${C_0} ${C_D}· проверка $(ago "$hts")${C_0}$stale"
      else
        local hc; hc=$(health_cats)
        if [[ -n "$hc" ]]; then
          row "  $(ic "$M_RED" "🩺") ${C_R}Проблем: $hn${C_0} — $hc ${C_D}· пункт 5${C_0}"
        else
          row "  $(ic "$M_RED" "🩺") ${C_R}Проблем: $hn${C_0} — ${hfirst:0:34}$( (( ${#hfirst} > 34 )) && echo "…") · пункт 5"
        fi
      fi
    fi
    # Бэкап, сертификат, очередь
    local last=0 cts=0 cst="" days bi
    bi=$(ic "$M_BAK" "💾")
    if s3_configured; then
      [[ -r "$BASE_DIR/last-backup" ]] && last=$(<"$BASE_DIR/last-backup")
      [[ -r "$BACKUP_CHECK_STATE" ]] && read -r cts cst <"$BACKUP_CHECK_STATE"
      if (( last > 0 )); then
        st="$bi Бэкап: $(when "$last")"
        if (( $(date +%s) - last > 172800 )); then st="$bi ${C_R}Бэкап: $(when "$last")${C_0}"; fi
        if [[ "$cst" == "OK" ]]; then st+=" ${C_G}✔${C_0}"; elif [[ -n "$cst" ]]; then st+=" ${C_R}проверка ✗${C_0}"; fi
      else
        st="$bi ${C_Y}Бэкапов ещё не было${C_0}"
      fi
    else
      st="$bi ${C_Y}Бэкапы не настроены${C_0}"
    fi
    days=$(mail_cert_days)
    if [[ -n "$days" ]]; then
      if (( days < 14 )); then st+="  $(ic "$M_RED" "🔐") ${C_R}SSL: $days дн.${C_0}"; else st+="  $(ic "$M_STAT" "🔐") SSL: $days дн."; fi
    fi
    if [[ "$hq" =~ ^[0-9]+$ ]]; then
      if (( hq > 0 )); then st+="  $(ic "$M_UPD" "📬") ${C_Y}Очередь: $hq${C_0}"; else st+="  $(ic "$M_MAIL" "📬") Очередь: 0"; fi
    fi
    row "  $st"
  fi
  row "  $(ic "$M_NET" "📤") Релей $(onoff relay_configured)  $(ic "$M_NET" "🔄") DNS reg.ru $(onoff ddns_configured)  $(ic "$M_NET" "🛰️ ") Монитор $(onoff monitor_configured)  $(ic "$M_UPD" "🔔") MAX $(onoff max_configured)"
  if max_configured; then
    local mun mrq mrl
    mun=$(mu_count); mrq=$(req_count)
    mrl="  $(ic "$M_UPD" "🙋") Бот MAX $(onoff bot_active)  ${C_D}людей:${C_0} $mun"
    if (( mrq > 0 )); then mrl+="  ${C_Y}⏳ заявок: $mrq${C_0} ${C_D}(1→17→8)${C_0}"; fi
    mrl+="  $(ic "$M_NET" "🌐") Панель $(onoff web_on)"
    row "$mrl"
  fi
  if [[ -n "$MAIL_DOMAIN" ]] && ! wm_rc && container_running nextcloud-aio-mastercontainer && ! aio_deployed; then
    local aio_pass
    aio_pass=$(aio_passphrase)
    row "  ☁️  ${C_Y}Nextcloud не запущен${C_0} → мастер AIO: $(aio_master_url)"
    if [[ -n "$aio_pass" ]]; then row "  🔐 Пароль-фраза: ${C_V}${aio_pass}${C_0}"; fi
  fi
  # Версия JS Mail — всегда: последняя или доступна новая
  local lts=0
  [[ -r "$LATEST_STATE" ]] && read -r lts _ <"$LATEST_STATE" 2>/dev/null
  if [[ -n "$newv" ]]; then
    row "  $(ic "$M_UPD" "⚡") ${C_Y}${C_B}Вышла JS Mail $newv${C_0}${C_Y} (у вас $JS_VERSION) → пункт 14 или «s»${C_0}"
  elif (( ${lts:-0} > 0 )); then
    row "  $(ic "$M_UPD" "⚡") JS Mail ${C_G}v$JS_VERSION — последняя версия${C_0} ${C_D}· проверено $(ago "$lts")${C_0}"
  else
    row "  $(ic "$M_UPD" "⚡") JS Mail v$JS_VERSION ${C_D}· проверяю, есть ли новая версия…${C_0}"
  fi
  if [[ -n "$cupd" ]]; then
    local c
    c=$(cu_lines short | paste -sd',' - | sed 's/,/, /g')
    row "  $(ic "$M_UPD" "📦") ${C_Y}Обновления: ${c:-$cupd} → пункт 13${C_0}"
  fi

  local s13="" s14="" t14="Обновить JS Mail"
  [[ -n "$cupd" ]] && s13=" $C_Y★$C_0"
  [[ -n "$newv" ]] && { s14=" $C_Y★$C_0"; t14="${C_Y}${C_B}Обновить до $newv${C_0}"; }
  bar "╠" "╣"
  sec "$M_MAIL" "ПОЧТА"
  row2 "$(mi "$M_MAIL" 1 "📮" "Почтовые ящики")" "$(mi "$M_MAIL" 2 "🌐" "Почтовые домены")"
  row2 "$(mi "$M_MAIL" 3 "📥" "Перенос старой почты")" "$(mi "$M_MAIL" 4 "✉️ " "Тест доставки")"
  sec "$M_STAT" "СОСТОЯНИЕ"
  row2 "$(mi "$M_STAT" 5 "🩺" "Проверка здоровья")" "$(mi "$M_STAT" 6 "🔑" "Адреса, пароли, DNS")"
  row2 "$(mi "$M_STAT" 7 "🔓" "Разблокировать IP")" "$(mi "$M_STAT" 8 "📊" "Сводки и отчёты")"
  sec "$M_NET" "СЕТЬ И УВЕДОМЛЕНИЯ"
  row "   $(mi "$M_NET" 9 "📡" "Релей, DNS reg.ru, мониторинг, порты роутера")"
  row "   $(mi "$M_NET" 10 "🔔" "Оповещения в MAX (настройка, пример сообщения)")"
  sec "$M_BAK" "БЭКАПЫ"
  row2 "$(mi "$M_BAK" 11 "💾" "Бэкапы в S3")" "$(mi "$M_BAK" 12 "♻️ " "Восстановить из бэкапа")"
  sec "$M_UPD" "ОБНОВЛЕНИЯ"
  row2 "$(mi "$M_UPD" 13 "🔄" "Обновить контейнеры$s13")" "$(mi "$M_UPD" 14 "⚡" "$t14$s14")"
  local au="${C_D}вручную${C_0}"
  if autoupdate_has script; then au="${C_G}●${C_0}"; fi
  if autoupdate_has containers; then au="${C_G}● всё${C_0}"; fi
  row2 "$(mi "$M_UPD" 15 "↩️ " "Откатить контейнеры")" "$(mi "$M_UPD" 17 "🤖" "Автообновление $au")"
  sec "$M_SRV" "СЕРВЕР"
  if [[ -n "$MAIL_DOMAIN" ]]; then
    row2 "$(mi "$M_SRV" 16 "🚀" "Применить настройки")" "$(mi "$M_SRV" 18 "$(if wm_rc; then echo "✉️ "; else echo "☁️ "; fi)" "$(web_label)")"
  else
    row "   $(mi "$M_SRV" 16 "🚀" "${C_G}Установить: NPM + Nextcloud + Stalwart + Fail2ban${C_0}")"
  fi
  row2 "$(mi "$M_RED" 99 "🗑️ " "Удалить JS Mail")" "$(mi "$M_SRV" 0 "🚪" "Выход")"
  bar "╚" "╝"
  printf '  %sКлавиши: m — ящики · h — здоровье · i — пароли · u — контейнеры · s — JS Mail%s\n' "$C_D" "$C_0"
}

# Ошибка внутри действия не должна закрывать меню. Код возврата — в ACTION_RC.
# Важно: не вызывать через "||" или "if" — bash отключил бы set -e внутри действия.
ACTION_RC=0
run_action() {
  set +e
  ( set -e; "$@" )
  ACTION_RC=$?
  set -e
  load_env
}

# SUBMENU_BACK=1, если пользователь вернулся назад без действия
SUBMENU_BACK=0
backup_submenu() {
  local c
  SUBMENU_BACK=0
  while true; do
    printf '\n💾 Бэкапы в S3\n'
    printf '  1) ⚙️  Настроить S3-хранилище и ночное расписание (cron)\n'
    printf '  2) ▶️  Запустить зашифрованный бэкап прямо сейчас\n'
    printf '  3) 🔍 Проверить целостность бэкапов (и пробное восстановление)\n'
    printf '  0) ↩️  Назад в главное меню\n'
    read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
    case "$c" in
      1) run_action do_backup_setup; return 0 ;;
      2) run_action do_backup; return 0 ;;
      3) run_action do_backup_check; return 0 ;;
      0) SUBMENU_BACK=1; return 0 ;;
      *) warn "Нет такого пункта." ;;
    esac
  done
}

# Есть ли действующий сертификат для mail. (нужен для webhook)
mail_cert_ok() { curl -sS -m 8 -o /dev/null --resolve "$MAIL_HOSTNAME:443:127.0.0.1" "https://$MAIL_HOSTNAME/" 2>/dev/null; }

bot_settings_menu() {
  local c next="" id nm i cert=""
  local -a ids=()
  while true; do
    load_env
    next=""
    printf '\n%s🤖 Бот MAX — что нужно для работы%s\n' "$C_B" "$C_0"
    if max_configured; then
      ok "1. MAX подключён: оповещения приходят в чат $MAX_CHAT_ID"
    else
      err "1. MAX не подключён"
      next="создайте бота в MAX и подключите его: пункт 10 → 1 (инструкция — docs/admin.md, «Настройка оповещений в MAX»)"
    fi
    if bot_active; then ok "2. Служба бота работает (кнопки, недоставленные и новые письма)"
    elif [[ -f "$BOT_OFF" ]]; then err "2. Бот выключен"; [[ -n "$next" ]] || next="включите бота: пункт 1"
    else err "2. Служба бота не запущена"; [[ -n "$next" ]] || next="запустите бота: пункт 1"; fi
    if [[ -n "$MAX_ADMINS" ]]; then
      for id in $MAX_ADMINS; do nm=$(bot_people_name "$id"); ok "3. Администратор: ${nm:-без имени} ($id)"; done
    else
      err "3. Администратора нет — кнопки никому не доступны"
      [[ -n "$next" ]] || next="откройте бота в MAX и напишите ему «меню» из чата $MAX_CHAT_ID — вы станете администратором. Не получается (чат — группа)? Пункт 2 — код"
    fi
    if [[ "${MAX_HOOK:-0}" == "1" ]]; then
      if [[ -f "$HOOK_DOWN" ]]; then err "4. Webhook не работает: $(<"$HOOK_DOWN") — бот работает опросом, включится сам"
      else ok "4. Webhook включён: нажатия приходят мгновенно"; fi
    else
      [[ -n "$cert" ]] || { if mail_cert_ok; then cert=1; else cert=0; fi; }
      if (( cert )); then
        printf ' %s○%s 4. Webhook выключен (по желанию): сертификат %s есть — можно включить, пункт 3\n' "$C_D" "$C_0" "$MAIL_HOSTNAME"
      else
        printf ' %s○%s 4. Webhook выключен (по желанию): сначала нужен сертификат Let'"'"'s Encrypt для %s\n' "$C_D" "$C_0" "$MAIL_HOSTNAME"
      fi
    fi
    if web_on; then
      if web_selftest; then ok "5. Веб-панель: $(web_url)$([[ "${WEB_MAXAPP:-0}" == 1 ]] && echo " · мини-приложение MAX")"
      else err "5. Веб-панель не открывается: $(web_url) — пункт 7 (выключить и включить)"; fi
    else
      printf ' %s○%s 5. Веб-панель выключена (по желанию): пункт 7\n' "$C_D" "$C_0"
    fi
    if [[ -n "$next" ]]; then
      printf '\n %s👉 Сейчас нужно:%s %s\n' "$C_Y" "$C_0" "$next"
    else
      printf '\n %s✅ Всё готово:%s напишите боту в MAX «меню» — появится панель с кнопками.\n' "$C_G" "$C_0"
    fi
    printf '\n'
    kv "🔔" "Получатели" "основной чат${MAX_CHATS:+ и ещё $(wc -w <<<"$MAX_CHATS")}"
    kv "🌙" "Тихие часы" "${MAX_QUIET:-выключены}"
    kv "📩" "Новые письма" "${MAX_WATCH:-ни из одного ящика}"
    printf '\n'
    if bot_active; then printf '  1) ⏸️  Выключить бота (оповещения останутся, кнопок не будет)\n'
    else printf '  1) ▶️  Запустить бота\n'; fi
    printf '  2) 👑 Стать администратором по коду\n'
    if [[ "${MAX_HOOK:-0}" == "1" ]]; then printf '  3) 📡 Выключить webhook (вернуть опрос)\n'
    else printf '  3) ⚡ Включить webhook (кнопки срабатывают мгновенно)\n'; fi
    printf '  4) 🌙 Тихие часы\n'
    printf '  5) 📩 Новые письма в MAX: добавить или убрать ящик\n'
    printf '  6) 👥 Убрать администратора или получателя\n'
    if web_on; then printf '  7) 🌐 Выключить веб-панель\n'; else printf '  7) 🌐 Включить веб-панель (и мини-приложение MAX)\n'; fi
    if web_on; then
      if [[ "${WEB_MAXAPP:-0}" == 1 ]]; then printf '  8) 📱 Кнопка «Панель»: открывать в браузере\n'
      else printf '  8) 📱 Мини-приложение MAX подключено в business.max.ru — открывать внутри MAX\n'; fi
    fi
    printf '  0) ↩️  Назад\n'
    read -r -p "Выбор: " c </dev/tty || return 0
    case "$c" in
      1) if bot_active; then run_action do_bot off; else run_action do_bot on; fi ;;
      2) run_action do_bot claim ;;
      3) if [[ "${MAX_HOOK:-0}" == "1" ]]; then run_action do_bot webhook off; else run_action do_bot webhook on; fi ;;
      4) run_action do_notify_quiet ;;
      5) run_action do_notify_mail list
         read -r -p "Адрес ящика (уже есть в списке — уберу, нет — добавлю), Enter — назад: " c </dev/tty || c=""
         if [[ -n "$c" ]]; then
           if [[ " $MAX_WATCH " == *" $(mb_addr "$c") "* ]]; then run_action do_notify_mail del "$c"; else run_action do_notify_mail add "$c"; fi
         fi ;;
      6) ids=(); i=0
         for id in $MAX_ADMINS $MAX_CHATS; do
           i=$(( i + 1 )); ids+=("$id"); nm=$(bot_people_name "$id")
           printf '  %d) %s %s (%s)\n' "$i" "$([[ " $MAX_ADMINS " == *" $id "* ]] && echo "👑" || echo "🔔")" "${nm:-без имени}" "$id"
         done
         if (( i == 0 )); then note "Никого нет: администраторы и получатели появятся, когда напишут боту."
         else
           read -r -p "Номер (Enter — назад): " c </dev/tty || c=""
           if [[ "$c" =~ ^[0-9]+$ ]] && (( c >= 1 && c <= i )); then run_action do_bot remove "${ids[c-1]}"; fi
         fi ;;
      7) if web_on; then run_action do_web off; else run_action do_web on; fi ;;
      8) if web_on; then
           if [[ "${WEB_MAXAPP:-0}" == 1 ]]; then run_action do_web maxapp off
           else
             note "В business.max.ru → Чат-боты → ваш бот → ⋮ → Настройки укажите адрес мини-приложения:"
             note "$(web_url)"
             confirm "Адрес указан?" && run_action do_web maxapp on
           fi
         fi ;;
      *) return 0 ;;
    esac
  done
}

notify_submenu() {
  local c
  SUBMENU_BACK=0
  printf '\n🔔 Оповещения в MAX\n'
  printf '  1) ⚙️  Подключить бота (токен, chat_id)\n  2) 🧪 Отправить пример сообщения\n'
  printf '  3) 📏 Ширина сообщений (длина линии под заголовком)\n'
  local bs
  if ! max_configured; then bs="не подключён — сначала пункт 1"
  elif ! bot_active; then bs="⚠ не запущен"
  elif [[ -z "$MAX_ADMINS" ]]; then bs="⚠ нет администратора"
  else bs="работает$([[ "${MAX_HOOK:-0}" == "1" ]] && echo ", webhook")"; fi
  printf '  4) 🤖 Бот с кнопками и его настройки: %s\n' "$bs"
  printf '  0) ↩️  Назад\n'
  read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
  case "$c" in
    1) run_action do_notify_setup ;;
    2) run_action do_notify_test ;;
    3) run_action do_notify_width ;;
    4) bot_settings_menu; SUBMENU_BACK=1 ;;
    *) SUBMENU_BACK=1 ;;
  esac
}

