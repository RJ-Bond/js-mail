# ============================================================================
# Проверка безопасности сервера: что не так и кнопка «Исправить»
# ============================================================================
# Только чтение; исправляет sec_fix по ключу пункта. Уровни: ok, warn (стоит сделать), bad (опасно).
# Группы: srv — сервер, acc — вход и доступ, mail — почта, bak — бэкапы и обновления
SEC_CACHE="$BASE_DIR/sec-audit.json"

sec_secret_files() { # файлы с паролями и ключами, доступные посторонним пользователям системы
  local -a d=()
  local x
  for x in "$BASE_DIR" "$STALWART_DIR/etc" "$NPM_DIR/data" "$RC_DIR/config"; do [[ ! -d "$x" ]] || d+=("$x"); done
  (( ${#d[@]} )) || return 0
  # Открыт сам файл и все папки над ним: закрытая папка уже не пускает
  find "${d[@]}" -maxdepth 2 -type f \( -name '*.env' -o -name '*.key' -o -name '*.pem' -o -name 'config.json' -o -name 'database.sqlite' -o -name 'compose.yaml' \) -perm /o+r 2>/dev/null \
    | while IFS= read -r x; do
        local p="${x%/*}" open=1
        while [[ -n "$p" ]]; do [[ -n "$(find "$p" -maxdepth 0 -perm -o+x 2>/dev/null)" ]] || { open=0; break; }; p="${p%/*}"; done
        (( ! open )) || printf '%s\n' "$x"
      done | head -n 20
}
sec_ports() { # порты, открытые программами не из JS Mail: «порт программа»
  local want
  want=" $(ssh_ports) $(public_tcp_ports) $(public_udp_ports) 22 68 546 $PUBLIC_CONTAINER_PORTS "
  ss -Hltunp 2>/dev/null | awk '{
      a = $5; p = a; sub(/.*:/, "", p); sub(/:[^:]*$/, "", a)
      if (a ~ /^(127\.|\[::1\]|\[fe80)/ || a ~ /%lo$/) next
      n = "?"; if (match($0, /\(\("[^"]+"/)) n = substr($0, RSTART + 3, RLENGTH - 4)
      print p " " n }' | sort -un | while read -r p n; do
    [[ "$want" != *" $p "* ]] || continue
    # Порт контейнера: снаружи его закрывает js-mail-docker-fw
    if [[ "$n" == docker-proxy ]]; then ! docker_firewall_active || continue; n=$(docker ps --filter "publish=$p" --format '{{.Names}}' 2>/dev/null | head -n 1); n="${n:-Docker}"; fi
    printf '%s %s\n' "$p" "$n"
  done
}
sec_run() { # → {ts, items: [{k, g, st, t, d, fix, go}]}
  local out="" x n l sshd pr pa u a
  local -a adm=() no2=()
  si() { # КЛЮЧ ГРУППА УРОВЕНЬ ЗАГОЛОВОК ПОЯСНЕНИЕ [fix] [экран]
    printf -v x '%s\037%s\037%s\037%s\037%s\037%s\037%s' "$1" "$2" "$3" "$4" "${5//$'\n'/ }" "${6:-}" "${7:-}"; out+="$x"$'\n'
  }
  # --- Сервер
  l=$(sec_ports)
  if command -v ufw >/dev/null 2>&1 && grep -q '^Status: active' < <(LC_ALL=C ufw status 2>/dev/null); then si fw srv ok "Брандмауэр включён" "Снаружи открыты только нужные порты."
  else si fw srv bad "Брандмауэр выключен" "Снаружи доступны все программы сервера. Исправление откроет порты почты и SSH и закроет остальные${l:+, в том числе: $(awk '{ printf "%s%s (%s)", (NR > 1 ? ", " : ""), $1, $2 }' <<<"$l")}." fix; fi
  if docker_firewall_active; then si dfw srv ok "Порты контейнеров закрыты" "К контейнерам снаружи доступны только порты почты и сайтов."
  else si dfw srv bad "Порты контейнеров не закрыты" "Docker открывает порты в обход брандмауэра. Исправление вернёт защиту." fix; fi
  if [[ -z "$l" ]]; then si ports srv ok "Лишних открытых портов нет" "Все порты, которые слушает сервер, нужны почте."
  else si ports srv warn "Есть посторонние программы с открытыми портами: $(grep -c . <<<"$l")" "$(awk '{ printf "%s%s (%s)", (NR > 1 ? ", " : ""), $1, $2 }' <<<"$l"). Не нужны — остановите их. Ставили сами — всё в порядке."; fi
  if systemctl is-active --quiet fail2ban 2>/dev/null && fail2ban-client status sshd >/dev/null 2>&1; then si f2b srv ok "Подбор пароля SSH блокируется" "Fail2ban закрывает доступ после пяти ошибок."
  else si f2b srv bad "Подбор пароля SSH не блокируется" "Fail2ban не работает или не следит за SSH." fix; fi
  sshd=$(sshd -T 2>/dev/null | tr '[:upper:]' '[:lower:]')
  if [[ -n "$sshd" ]]; then
    pr=$(awk '$1 == "permitrootlogin" { print $2; exit }' <<<"$sshd"); pa=$(awk '$1 == "passwordauthentication" { print $2; exit }' <<<"$sshd")
    if [[ "$(awk '$1 == "permitemptypasswords" { print $2; exit }' <<<"$sshd")" == yes ]]; then si sshe srv bad "SSH пускает без пароля" "Разрешён вход пользователей с пустым паролем (PermitEmptyPasswords yes)." fix; fi
    if [[ "$pr" == yes && "$pa" == yes ]]; then
      if sec_other_login; then si sshr srv warn "root входит по SSH с паролем" "Имя root знают все, остаётся подобрать пароль. Исправление запретит root вход по паролю: заходите своим пользователем и выполняйте su или sudo, вход root по ключу останется." fix
      else si sshr srv warn "root входит по SSH с паролем" "Имя root знают все, остаётся подобрать пароль. Сначала заведите на сервере своего пользователя с паролем: adduser ИМЯ, затем usermod -aG sudo ИМЯ."; fi
    else si sshr srv ok "root по паролю через SSH не входит" "Для входа нужен другой пользователь или ключ."; fi
  fi
  u=$(awk -F: '$3 == 0 && $1 != "root" { print $1 }' /etc/passwd | paste -sd, -)
  if [[ -n "$u" ]]; then si uid0 srv bad "Есть второй root: $u" "Пользователь с номером 0 имеет полные права. Если вы его не создавали — сервер взломан."; else si uid0 srv ok "Полные права только у root" "Других пользователей с номером 0 нет."; fi
  u=$(awk -F: '$2 == "" { print $1 }' /etc/shadow 2>/dev/null | paste -sd, -)
  [[ -z "$u" ]] || si nopw srv bad "Пользователи без пароля: $u" "Войти может кто угодно. Задайте пароль: passwd ИМЯ."
  l=$(sec_secret_files)
  if [[ -z "$l" ]]; then si perm srv ok "Файлы с паролями закрыты" "Их читает только root."
  else si perm srv bad "Файлы с паролями доступны всем: $(grep -c . <<<"$l")" "$(head -n 3 <<<"$l" | paste -sd, - | sed 's/,/, /g'). Исправление оставит доступ владельцу и группе." fix; fi
  # --- Обновления
  if [[ "$(systemctl is-enabled unattended-upgrades 2>/dev/null)" == enabled && "$(apt-config dump APT::Periodic::Unattended-Upgrade 2>/dev/null)" == *'"1"'* ]]; then si auto bak ok "Debian ставит исправления сам" "Обновления безопасности приходят каждую ночь."
  else si auto bak warn "Автообновления Debian выключены" "Исправления безопасности не ставятся сами." fix; fi
  n=$(jq -r '.sec // 0' "$OS_UPD_CACHE" 2>/dev/null); [[ "$n" =~ ^[0-9]+$ ]] || n=0
  if (( n > 0 )); then si osupd bak warn "Ждут исправления безопасности: $n" "Обычно ставятся ночью; можно сейчас — почта не останавливается." fix; else si osupd bak ok "Исправления безопасности стоят" "Обновлений безопасности для Debian нет."; fi
  l=$(newer_version 2>/dev/null || true)
  if [[ -n "$l" ]]; then si jsm bak warn "Вышла JS Mail $l" "У вас $JS_VERSION. Обновление ставится, только если подпись автора верна." "" c_upd; else si jsm bak ok "JS Mail свежая" "Версия $JS_VERSION. Обновления проверяются по подписи автора."; fi
  # --- Бэкапы
  if ! s3_configured; then si bak bak bad "Бэкапов нет" "После поломки диска или взлома письма не вернуть. Настройте хранилище: js-mail backup-setup." "" c_backup
  else
    x=$(cat "$BASE_DIR/last-backup" 2>/dev/null); [[ "$x" =~ ^[0-9]+$ ]] || x=0
    if (( $(date +%s) - x < 2 * 86400 )); then si bak bak ok "Бэкап свежий" "Последний — $(date -d "@$x" '+%d.%m %H:%M')."; else si bak bak bad "Бэкап давно не делался" "Последний — $( (( x )) && date -d "@$x" '+%d.%m.%Y' || echo "неизвестно когда")." "" c_backup; fi
    n=$(block_days)
    if (( n > 0 )) && [[ "$(jq -r '.st // ""' "$BLOCK_STATE" 2>/dev/null)" == fail ]]; then si lock bak bad "Копии не защищены от удаления" "Защита включена, но не продлилась: $(jq -r '.msg // ""' "$BLOCK_STATE" 2>/dev/null)" "" c_backup
    elif (( n > 0 )); then si lock bak ok "Бэкапы нельзя стереть" "Копии защищены на $n $(plural "$n" день дня дней), даже если сервер взломают."
    else si lock bak warn "Бэкапы можно стереть с сервера" "Взломщик удалит и почту, и копии. Включите защиту копий в «Бэкапах»." "" c_backup; fi
  fi
  # --- Вход и доступ
  for u in $MAX_ADMINS; do
    a=$(mu_addr "$u" 2>/dev/null) || a=""
    [[ -n "$a" ]] || continue
    adm+=("$a"); totp_on "$a" || no2+=("$a")
  done
  if (( ${#adm[@]} == 0 )); then si adm2 acc warn "У администратора нет своего ящика" "Второй фактор включается в профиле ящика — привяжите себе ящик в разделе «Ящики»." "" boxes
  elif (( ${#no2[@]} )); then si adm2 acc bad "Администраторы без второго фактора: ${#no2[@]}" "$(printf '%s, ' "${no2[@]}" | sed 's/, $//'). Один украденный пароль откроет всю почту. Включается в «Профиле»." "" prof
  else si adm2 acc ok "У администраторов включён второй фактор" "Опасные действия в панели тоже просят код из приложения."; fi
  l=$(cut -f1 "$DADM_FILE" 2>/dev/null | sort -u)
  if [[ -n "$l" ]]; then
    n=0; x=""
    while IFS= read -r a; do [[ -n "$a" ]] || continue; totp_on "$a" || { n=$(( n + 1 )); x+="${x:+, }$a"; }; done <<<"$l"
    if (( n )); then si dadm acc warn "Помощники без второго фактора: $n" "$x. Попросите включить его в «Профиле»." "" c_access; else si dadm acc ok "У помощников включён второй фактор" ""; fi
  fi
  n=0; x=""
  if [[ -s "$SYSW_LOG" ]]; then n=$(awk -F'\t' -v t=$(( $(date +%s) - 7 * 86400 )) '$1 >= t' "$SYSW_LOG" | wc -l); fi
  if (( n )); then si chg acc warn "Изменения на сервере за неделю: $n" "Новые пользователи, ключи, задания, входы по SSH. Посмотрите, ваши ли они." "" changes
  elif [[ -s "$SYSW_DIR/state" ]]; then si chg acc ok "Сервер под наблюдением" "Новые пользователи, ключи SSH, задания и входы с незнакомых адресов сразу придут в MAX."; fi
  # --- Почта
  if [[ -r "$MRULE_JSON" ]]; then
    n=$(jq 'length' "$MRULE_JSON" 2>/dev/null); [[ "$n" =~ ^[0-9]+$ ]] || n=0
    if (( n )); then si fwd mail warn "Правил, уводящих или прячущих письма: $n" "Проверьте, что их поставили сами владельцы ящиков." "" rules; else si fwd mail ok "Письма никуда не уходят тайно" "Нет пересылок наружу и правил, которые прячут письма."; fi
  fi
  if [[ "$(att_mode)" == block ]]; then si att mail ok "Опасные вложения запрещены" "Программы и скрипты из писем в панели не открываются."; else si att mail ok "Об опасных вложениях предупреждаем" "Перед программой, скриптом или архивом с паролем панель спросит ещё раз."; fi
  printf '%s' "$out" | jq -Rnc --arg t "$(date +%s)" --arg am "$(att_mode)" '{ts: ($t | tonumber), att: $am, items: [inputs | split("\u001f") | {k: .[0], g: .[1], st: .[2], t: .[3], d: .[4], fix: (.[5] == "fix"), go: .[6]}]}'
}
# Есть ли кому войти по SSH, кроме root: обычный пользователь с паролем или ключом
sec_other_login() {
  local u h
  while IFS=: read -r u _ _ _ _ h _; do
    [[ -s "$h/.ssh/authorized_keys" ]] && return 0
    awk -F: -v u="$u" '$1 == u && $2 !~ /^[!*]/ && $2 != "" { f = 1 } END { exit !f }' /etc/shadow && return 0
  done < <(awk -F: '$3 >= 1000 && $3 < 65000 && $7 !~ /(nologin|false)$/' /etc/passwd)
  return 1
}
sec_sshd_set() { # ПАРАМЕТР ЗНАЧЕНИЕ — своим файлом; настройки не прошли проверку — вернуть как было
  local f=/etc/ssh/sshd_config.d/00-js-mail.conf old=""
  mkdir -p /etc/ssh/sshd_config.d
  # Свой файл читается, только если основной его подключает
  grep -qiE '^[[:space:]]*Include[[:space:]].*sshd_config\.d' /etc/ssh/sshd_config || { echo "в /etc/ssh/sshd_config нет строки Include — измените $1 в нём сами"; return 1; }
  [[ ! -f "$f" ]] || old=$(<"$f")
  { echo "# Создано js-mail"; grep -viE "^(#|$1[[:space:]])" <<<"$old" | grep . || true; echo "$1 $2"; } >"$f.tmp" && mv -f "$f.tmp" "$f"; chmod 644 "$f"
  if ! sshd -t 2>/dev/null; then
    if [[ -n "$old" ]]; then printf '%s\n' "$old" >"$f"; else rm -f "$f"; fi
    echo "SSH не принял настройку — оставлено как было"; return 1
  fi
  systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || { echo "настройка записана, но SSH не перечитал её: systemctl reload ssh"; return 1; }
}
sec_fix() { # КЛЮЧ — текст итога в stdout, код 1 — не вышло
  local out l f
  case "$1" in
    fw)   # Сначала разрешаем SSH и почту, потом включаем: иначе можно отрезать себя от сервера
          command -v ufw >/dev/null 2>&1 || apt_install ufw >/dev/null 2>&1 || { echo "Не удалось поставить ufw"; return 1; }
          ( setup_firewall ) >/dev/null 2>&1
          grep -q '^Status: active' < <(LC_ALL=C ufw status 2>/dev/null) || { echo "ufw не включился"; return 1; }
          echo "Брандмауэр включён" ;;
    dfw)  ( setup_docker_firewall ) >/dev/null 2>&1; docker_firewall_active || { echo "Правила не применились: journalctl -u js-mail-docker-fw"; return 1; }; echo "Порты контейнеров закрыты" ;;
    f2b)  ( setup_fail2ban ) >/dev/null 2>&1; sleep 2; fail2ban-client status sshd >/dev/null 2>&1 || { echo "Fail2ban не запустился: journalctl -u fail2ban"; return 1; }; echo "Fail2ban следит за SSH" ;;
    sshe) out=$(sec_sshd_set PermitEmptyPasswords no) || { echo "$out"; return 1; }; echo "Вход без пароля запрещён" ;;
    sshr) sec_other_login || { echo "Сначала заведите пользователя, которым будете входить"; return 1; }
          out=$(sec_sshd_set PermitRootLogin prohibit-password) || { echo "$out"; return 1; }
          echo "root больше не входит по паролю. Входите своим пользователем, затем su" ;;
    perm) l=$(sec_secret_files); while IFS= read -r f; do [[ -z "$f" ]] || chmod o-rwx "$f"; done <<<"$l"
          [[ -z "$(sec_secret_files)" ]] || { echo "Права изменились не у всех файлов"; return 1; }; echo "Файлы с паролями закрыты" ;;
    auto) ( setup_auto_updates ) >/dev/null 2>&1; systemctl enable unattended-upgrades >/dev/null 2>&1; echo "Автообновления Debian включены" ;;
    *) echo "Этот пункт исправляется вручную"; return 1 ;;
  esac
}

# Опасные вложения в панели: warn — предупреждать (обычно), block — не открывать
att_mode() { local v=""; read -r v 2>/dev/null <"$BASE_DIR/att-mode" || true; [[ "$v" == block ]] || v=warn; printf '%s' "$v"; }

# Панель: {op: status|fix|att|changes|rules|lock_on|lock_off, …}
web_sec() {
  local op k out d
  op=$(jq -r '.op // "status"' <<<"$1")
  case "$op" in
    status) # проверка идёт секунду-другую — две минуты отдаём готовое
      if [[ "$(jq -r '.force // false' <<<"$1")" == true || ! -s "$SEC_CACHE" || -n "$(find "$SEC_CACHE" -mmin +2 2>/dev/null)" ]]; then
        out=$(sec_run 2>/dev/null)
        jq -e '.items | length > 5' >/dev/null 2>&1 <<<"$out" || { werr "Проверка не удалась — подробности: js-mail security"; return; }
        ( umask 077; printf '%s\n' "$out" >"$SEC_CACHE.tmp" ) && mv -f "$SEC_CACHE.tmp" "$SEC_CACHE"
      fi
      cat "$SEC_CACHE" ;;
    fix)
      k=$(jq -r '.k // ""' <<<"$1"); [[ "$k" =~ ^[a-z0-9]{2,8}$ ]] || { werr "Неизвестный пункт"; return; }
      rm -f "$SEC_CACHE"
      out=$(sec_fix "$k" 2>/dev/null) || { werr "$(tail -n 1 <<<"$out")"; return; }
      jq -cn --arg m "$(tail -n 1 <<<"$out")" '{ok: true, message: $m}' ;;
    att)
      k=$(jq -r '.mode // ""' <<<"$1"); [[ "$k" == warn || "$k" == block ]] || { werr "Неизвестный режим"; return; }
      printf '%s\n' "$k" >"$BASE_DIR/att-mode"; rm -f "$SEC_CACHE"
      jq -cn --arg k "$k" '{ok: true, message: (if $k == "block" then "Опасные вложения больше не открываются" else "Перед опасным вложением будет предупреждение" end)}' ;;
    changes)
      { [[ -s "$SYSW_LOG" ]] && tail -n 100 "$SYSW_LOG"; } | jq -Rnc '[inputs | split("\t") | {ts: (.[0] | tonumber? // 0), k: .[1], t: .[2]}] | reverse | {list: .}' ;;
    rules) jq -c '{list: .}' "$MRULE_JSON" 2>/dev/null || jq -cn '{list: []}' ;;
    lock)
      s3_configured || { jq -cn '{conf: false}'; return; }
      jq -cn --arg d "$(block_days)" --argjson s "$(cat "$BLOCK_STATE" 2>/dev/null || echo null)" '{conf: true, days: ($d | tonumber), last: $s}' ;;
    lock_on)
      s3_configured || { werr "Сначала настройте бэкапы"; return; }
      d=$(jq -r '.days // 30 | tostring' <<<"$1"); [[ "$d" =~ ^(14|30|60|90)$ ]] || { werr "Срок — 14, 30, 60 или 90 дней"; return; }
      out=$(block_on "$d") || { werr "Не включилось: $out"; return; }
      rm -f "$SEC_CACHE"
      # Продление обходит все файлы копий — в фоне, панель не ждёт
      setsid "$LINK_PATH" backup-lock status </dev/null >/dev/null 2>&1 &
      jq -cn --arg d "$d" '{ok: true, message: "Защита включена: копии за \($d) дн. стереть нельзя"}' ;;
    lock_off)
      ( do_backup_lock off ) >/dev/null 2>&1; rm -f "$SEC_CACHE"
      jq -cn '{ok: true, message: "Защита больше не продлевается. Уже поставленные запреты закончатся сами"}' ;;
    *) werr "Неизвестное действие" ;;
  esac
}
do_security() { # js-mail security [fix КЛЮЧ]
  require_root
  local out
  if [[ "${1:-}" == fix ]]; then
    out=$(sec_fix "${2:-}") || die "$(tail -n 1 <<<"$out")"; rm -f "$SEC_CACHE"; ok "$(tail -n 1 <<<"$out")"; return 0
  fi
  log "Проверяю безопасность…"
  out=$(set +e +o pipefail; sec_run)
  local k st t d fx
  while IFS=$'\x1f' read -r k st t d fx; do
    case "$st" in ok) printf '   %s✔%s %s\n' "$C_G" "$C_0" "$t" ;; warn) printf '   %s⚠%s %s\n' "$C_Y" "$C_0" "$t" ;; *) printf '   %s✖%s %s\n' "$C_R" "$C_0" "$t" ;; esac
    if [[ "$st" != ok ]]; then note "  $d"; [[ "$fx" != true || "$k" == osupd ]] || note "  Исправить: js-mail security fix $k"; fi
  done < <(jq -r '.items[] | [.k, .st, .t, .d, (.fix | tostring)] | join("\u001f")' <<<"$out")
}
