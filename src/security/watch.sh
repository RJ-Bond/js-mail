# ============================================================================
# Сторож сервера: что изменилось без ведома администратора
# ============================================================================
# Раз в 5 минут (cron) сравнивает с прошлым разом то, что взломщик меняет первым делом: пользователей системы и их пароли,
# права sudo, ключи SSH, задания cron и службы; и смотрит входы по SSH с незнакомых сетей. Новое — одним сообщением в MAX.
# Первый запуск только запоминает, как есть. Сами пароли и ключи не хранятся — лишь отпечатки.
SYSW_DIR="$BASE_DIR/sys-watch"
SYSW_LOG="$SYSW_DIR/log"      # время \t вид \t текст — для «Проверки безопасности»
SYSW_SSH="$SYSW_DIR/ssh"      # пользователь \t сеть — откуда уже входили

# Свои файлы (js-mail-*) меняются при обновлениях: в них следим только за чужими строками
sysw_own() { [[ "${1##*/}" == js-mail* ]]; }
sysw_foreign() { # ФАЙЛ — строки, которых js-mail не пишет: команды мимо наших программ
  # Перенаправление в журнал — не команда: убираем, чтобы «&» и «;» в остатке значили именно вторую команду
  sed -nE '/^(Exec[A-Za-z]*=|[*@0-9])/ { s#[[:space:]]*>>?[[:space:]]*(/var/log/js-mail-[a-z]+\.log|/dev/null)([[:space:]]+2>&1)?[[:space:]]*$##; p }' "$1" 2>/dev/null \
    | grep -vE '^Exec[A-Za-z]*=[-+!@]*((/usr/bin/flock|/usr/bin/env|/usr/bin/bash|/bin/bash) )?(-n [^ ]+ )?(/usr/local/s?bin/js-mail|/opt/js-mail/|/usr/bin/docker )[^;&|`$]*$' \
    | grep -vE '^[*@0-9][^a-z]*(reboot )?root (sleep [0-9]+; )?/usr/local/bin/js-mail [^;&|`$]*$' || true
}
sysw_hash() { sha256sum | cut -c1-16; }
sysw_snapshot() { # → «вид \t имя \t отпечаток», по строке на объект
  local u _ uid home sh f n l h
  while IFS=: read -r u _ uid _ _ home sh; do
    if [[ "$uid" == 0 || ! "$sh" =~ (nologin|false|sync)$ ]]; then printf 'user\t%s\t%s:%s\n' "$u" "$uid" "$sh"; fi
    # Ключи — и у служебных пользователей: туда их и прячут
    for f in "$home/.ssh/authorized_keys" "$home/.ssh/authorized_keys2" "/etc/ssh/authorized_keys/$u"; do
      [[ -s "$f" ]] || continue
      while IFS= read -r l; do
        [[ -n "$l" ]] && printf 'key\t%s\t%s\n' "$u" "$l"
      done < <(ssh-keygen -lf "$f" 2>/dev/null | awk '{ c = ""; for (i = 3; i < NF; i++) c = c (c == "" ? "" : " ") $i; print $2 " " c }')
    done
  done </etc/passwd
  awk -F: '$2 !~ /^[!*]/ { print $1 "\t" $2 }' /etc/shadow 2>/dev/null \
    | while IFS=$'\t' read -r u h; do printf 'pass\t%s\t%s\n' "$u" "$(printf '%s' "$h" | sysw_hash)"; done
  for n in sudo wheel docker; do
    getent group "$n" 2>/dev/null | cut -d: -f4 | tr ',' '\n' | while IFS= read -r u; do [[ -z "$u" ]] || printf 'group\t%s\t%s\n' "$u" "$n"; done
  done
  while IFS= read -r f; do
    [[ -f "$f" && ! -L "$f" ]] || continue
    if sysw_own "$f"; then
      l=$(sysw_foreign "$f")
      [[ -n "$l" ]] || continue
      h=$(sysw_hash <<<"$l")
    else h=$(sysw_hash <"$f"); fi
    case "$f" in
      /etc/sudoers*) n=sudoers ;; /etc/ssh/*) n=sshd ;; /etc/systemd/*) n=unit ;; *) n=cron ;;
    esac
    printf '%s\t%s\t%s\n' "$n" "$f" "$h"
  done < <(compgen -G '/etc/sudoers'; compgen -G '/etc/sudoers.d/*'; compgen -G '/etc/ssh/sshd_config'; compgen -G '/etc/ssh/sshd_config.d/*'
           compgen -G '/etc/systemd/system/*.service'; compgen -G '/etc/systemd/system/*.timer'; compgen -G '/etc/systemd/system/*.d/*.conf'
           compgen -G '/etc/crontab'; compgen -G '/etc/cron.*/*'; compgen -G '/var/spool/cron/crontabs/*')
}
# Файл изменил сам Debian при обновлении: он из пакета и совпадает с тем, что в пакете
sysw_pkg_ok() {
  local p m
  p=$(dpkg -S "$1" 2>/dev/null | head -n 1); p="${p%%: *}"; p="${p%%,*}"
  [[ -n "$p" ]] || return 1
  m=$(md5sum <"$1" 2>/dev/null | cut -d' ' -f1)
  dpkg-query -W -f='${Conffiles}\n' "$p" 2>/dev/null | awk -v f="$1" -v m="$m" '$1 == f && $2 == m { ok = 1 } END { exit !ok }'
}
sysw_text() { # +|- ВИД ИМЯ ЗНАЧЕНИЕ ИЗМЕНИЛОСЬ(1) → по-русски; пусто — не сообщать
  local s="$1" k="$2" n="$3" v="$4" ch="${5:-}"
  case "$s$k" in
    +user) if [[ -n "$ch" ]]; then echo "Изменён пользователь системы $n (номер и оболочка: $v)"
           elif [[ "$v" == 0:* ]]; then echo "Новый пользователь с полными правами root: $n"; else echo "Новый пользователь системы: $n"; fi ;;
    -user) [[ -n "$ch" ]] || echo "Удалён пользователь системы: $n" ;;
    +pass) if [[ -n "$ch" ]]; then echo "Сменён пароль пользователя $n"; else echo "Пользователю $n задан пароль"; fi ;;
    +key)  echo "Новый ключ SSH у $n: ${v#* } (${v%% *})" ;;
    -key)  echo "Удалён ключ SSH у $n: ${v#* }" ;;
    +group) echo "$n теперь в группе $v — это права администратора" ;;
    -group) echo "$n больше не в группе $v" ;;
    +sudoers) echo "$( [[ -n "$ch" ]] && echo "Изменены" || echo "Новые") права sudo: $n" ;;
    +sshd) echo "$( [[ -n "$ch" ]] && echo "Изменены" || echo "Новые") настройки SSH: $n" ;;
    +unit) echo "$( [[ -n "$ch" ]] && echo "Изменена" || echo "Новая") служба: $n" ;;
    +cron) echo "$( [[ -n "$ch" ]] && echo "Изменено" || echo "Новое") задание по расписанию: $n" ;;
    -sudoers|-cron|-unit|-sshd) [[ -n "$ch" ]] || echo "Удалён файл: $n" ;;
  esac
}
# Входы по SSH с незнакомой сети: строки «пользователь \t сеть \t IP \t способ \t время»
sysw_ssh_new() { # С_КАКОГО_ВРЕМЕНИ
  journalctl -t sshd -t sshd-session --since "@$1" -o short-unix --no-pager 2>/dev/null \
    | awk '/: Accepted / { for (i = 1; i <= NF; i++) if ($i == "Accepted") { print $(i + 3) "\t" $(i + 5) "\t" $(i + 1) "\t" int($1); break } }' \
    | while IFS=$'\t' read -r u ip how ts; do
        [[ "$ip" =~ ^[0-9A-Fa-f:.]+$ ]] || continue
        printf '%s\t%s\t%s\t%s\t%s\n' "$u" "$(ip_net "$ip")" "$ip" "$how" "$ts"
      done
}
do_sys_watch() (
  set +e +o pipefail
  local now first=0 since s k n v ch t u net ip how ts cc org
  local -a L=()
  mkdir -p "$SYSW_DIR"; chmod 700 "$SYSW_DIR"; umask 077
  exec 9>"$SYSW_DIR/lock"; flock -n 9 || return 0
  now=$(date +%s)
  sysw_snapshot | LC_ALL=C sort -u >"$SYSW_DIR/new"
  [[ -s "$SYSW_DIR/new" ]] || return 0
  [[ -s "$SYSW_DIR/state" ]] || first=1
  if (( first )); then
    sysw_ssh_new $(( now - 30 * 86400 )) | cut -f1,2 | sort -u >"$SYSW_SSH"
  else
    while IFS=$'\t' read -r s k n v; do
      ch=""
      # Одна и та же строка и пропала, и появилась — это изменение, а не новый объект
      if [[ "$k" != key && "$k" != group ]]; then
        if [[ "$s" == + ]]; then grep -q "^$k"$'\t'"$n"$'\t' < <(LC_ALL=C comm -23 "$SYSW_DIR/state" "$SYSW_DIR/new" | grep -F "$k"$'\t'"$n"$'\t') && ch=1
        else grep -qF "$k"$'\t'"$n"$'\t' "$SYSW_DIR/new" && ch=1; fi
      fi
      [[ "$s" != + || "$n" != /* ]] || ! sysw_pkg_ok "$n" || continue
      # Файл убрал сам Debian вместе с пакетом или js-mail — не тревога
      [[ "$s" != - || "$k" != unit ]] || continue
      t=$(sysw_text "$s" "$k" "$n" "$v" "$ch")
      [[ -n "$t" ]] || continue
      L+=("$t"); printf '%s\t%s\t%s\n' "$now" "$k" "$t" >>"$SYSW_LOG"
    done < <(LC_ALL=C comm -13 "$SYSW_DIR/state" "$SYSW_DIR/new" | sed 's/^/+\t/'; LC_ALL=C comm -23 "$SYSW_DIR/state" "$SYSW_DIR/new" | sed 's/^/-\t/')
    since=$(cat "$SYSW_DIR/ssh-since" 2>/dev/null); [[ "$since" =~ ^[0-9]+$ ]] || since=$(( now - 3600 ))
    while IFS=$'\t' read -r u net ip how ts; do
      ! grep -qxF -- "$u"$'\t'"$net" "$SYSW_SSH" 2>/dev/null || continue
      printf '%s\t%s\n' "$u" "$net" >>"$SYSW_SSH"
      cc=""; org=""
      if ! ip_private "$ip"; then cc=$(ip_country "$ip"); org=$(ip_org "$ip"); fi
      t="Вход по SSH с нового адреса: $u · $ip$(ip_private "$ip" && echo " · локальная сеть")${cc:+ · $(cc_name "$cc")}${org:+ · $org} · $( [[ "$how" == publickey ]] && echo "по ключу" || echo "по паролю") в $(date -d "@$ts" +%H:%M)"
      L+=("$t"); printf '%s\tssh\t%s\n' "$ts" "$t" >>"$SYSW_LOG"
    done < <(sysw_ssh_new "$since")
  fi
  echo "$now" >"$SYSW_DIR/ssh-since"
  mv -f "$SYSW_DIR/new" "$SYSW_DIR/state"
  if [[ -s "$SYSW_LOG" ]] && (( $(wc -l <"$SYSW_LOG") > 400 )); then tail -n 300 "$SYSW_LOG" >"$SYSW_LOG.t" && mv -f "$SYSW_LOG.t" "$SYSW_LOG"; fi
  (( ${#L[@]} )) || return 0
  local -a M=()
  for t in "${L[@]:0:8}"; do M+=("▫️ $(h "$t")"); done
  (( ${#L[@]} <= 8 )) || M+=("…и ещё $(( ${#L[@]} - 8 ))")
  notify "$(mx_msg "🚨" "Изменения на сервере" "${M[@]}" "" "Это вы или ваш администратор — ничего делать не нужно. Если нет — смените пароли и ключи SSH, проверьте «Защиту».")" \
    "$(kb "$(kb_row "🛡 Защита|sec:guard" "🏠 Панель|menu")")"
)

# ---- Тихая кража писем ---------------------------------------------------------
# Украв пароль, взломщик ставит в ящике пересылку на свой адрес или правило, которое прячет письма (например, из банка).
# Пароль потом сменят, а правило останется. Раз в полчаса смотрим правила всех ящиков, кем бы они ни были созданы:
# панелью, веб-почтой или почтовой программой. Новое опасное — в MAX администратору и владельцу.
MRULE_STATE="$BASE_DIR/mail-rules-seen"   # ящик \t отпечаток
MRULE_JSON="$BASE_DIR/mail-rules.json"    # [{a, k: fwd|hide|sieve, to, keep, name}] — для «Проверки безопасности»
# Опасные правила ящика: пересылка наружу, удаление, перенос в корзину или спам, «прочитано» с переносом
# shellcheck disable=SC2016  # переменные jq
JQ_MRULE='def risky($a; $doms; $mb; $pfx): (.name // "") as $n | (.actions // {}) as $x
    | (($x.redirect.addresses // {}) | keys | map(select((split("@") | last | ascii_downcase) as $d | $doms | index($d) | not))) as $ext
    | ([($x.moveTo // {}) | keys[] as $k | $mb[$k] // ""]) as $to
    | if (.isEnabled == false) then empty
      elif ($ext | length) > 0 then {a: $a, k: "fwd", to: ($ext | join(", ")), keep: ($x.redirect.keepCopy == true), name: $n}
      elif $n == ($pfx + " from block") then empty
      elif ($x.discard // false) == true or (($x.reject // null) != null and $x.reject != false) then {a: $a, k: "hide", to: "удаляет", name: $n}
      elif any($to[]; . == "trash" or . == "junk") then {a: $a, k: "hide", to: (if any($to[]; . == "trash") then "в корзину" else "в спам" end), name: $n}
      elif (($x.moveTo // {}) | length) > 0 and (($x.addKeywords // {})["$seen"] // false) then {a: $a, k: "hide", to: "прочитано и в папку", name: $n}
      else empty end;'
mrule_scan() { # → JSON-массив опасных правил всех ящиков; код 1 — сервер не ответил
  local acc doms out="" r q i JMAP_USING="$JMAP_USING"
  local -a ids=()
  acc=$(st_acc_list id,emailAddress,@type | jq -sc '[.[] | select(."@type" == "User" and (.emailAddress // "") != "") | {key: .id, value: (.emailAddress | ascii_downcase)}] | from_entries') || return 1
  mapfile -t ids < <(jq -r 'keys[]' <<<"$acc")
  (( ${#ids[@]} )) || return 1
  doms=$(mail_domains | tr '[:upper:]' '[:lower:]' | jq -Rsc 'split("\n") | map(select(length > 0))')
  JMAP_USING=$(jq -c '. + ["urn:ietf:params:jmap:sieve"] | unique' <<<"$JMAP_USING")
  # По четыре ящика в запросе (три вызова на ящик; больше 16 вызовов сервер не берёт)
  for (( i = 0; i < ${#ids[@]}; i += 4 )); do
    q=$(printf '%s\n' "${ids[@]:i:4}" | jq -Rc '[., inputs] | [.[] as $i | ["x:MailRule/get", {accountId: $i}, ($i + ":r")], ["Mailbox/get", {accountId: $i, properties: ["role"]}, ($i + ":m")], ["SieveScript/get", {accountId: $i}, ($i + ":s")]]')
    r=$(jm "$q" 2>/dev/null) || return 1
    out+=$(jq -c --argjson A "$acc" --argjson D "$doms" --arg p "$RULE_PFX" "$JQ_MRULE"'
      (reduce .methodResponses[] as $m ({}; .[$m[2]] = ($m[1].list // []))) as $R
      | [$R | keys[] | select(endswith(":r")) | rtrimstr(":r")][] as $i | $A[$i] as $a
      | ($R[$i + ":m"] | map({key: .id, value: (.role // "")}) | from_entries) as $mb
      | ($R[$i + ":r"][] | risky($a; $D; $mb; $p)),
        # Автоответчик Stalwart тоже хранит сценарием «vacation» — он не опасен
        ($R[$i + ":s"][] | select(.isActive == true and ((.name // "") | ascii_downcase | test("^vacation$") | not)) | {a: $a, k: "sieve", to: "", name: (.name // ""), b: (.blobId // "")})' <<<"$r")$'\n' || return 1
  done
  jq -sc 'unique | sort_by(.a, .k)' <<<"$out"
}
mrule_key() { jq -r '.[] | .a + "\t" + ([.k, .to, .name, (.keep | tostring), (.b // "")] | join("|") | gsub("[\n\t\u001f]"; " "))'; }
mrule_known() { # ЯЩИК — администратор сам настроил пересылку: запомнить без тревоги
  [[ -f "$MRULE_STATE" ]] || return 0
  local l; l=$(mrule_scan) || return 0
  mrule_key <<<"$l" | awk -F'\t' -v a="${1,,}" '$1 == a' >>"$MRULE_STATE"
}
mrule_watch() {
  local l first=0 a k to keep name t sig
  st_has_auth && container_running stalwart-mail || return 0
  l=$(mrule_scan) || return 0
  ( umask 077; printf '%s\n' "$l" >"$MRULE_JSON.tmp" ) && mv -f "$MRULE_JSON.tmp" "$MRULE_JSON"
  [[ -f "$MRULE_STATE" ]] || first=1
  ( umask 077; touch "$MRULE_STATE" )
  if (( ! first )); then
    local n=0 rest=""
    while IFS=$'\x1f' read -r a k to keep name sig; do
      [[ -n "$a" ]] && ! grep -qxF -- "$a"$'\t'"$sig" "$MRULE_STATE" || continue
      n=$(( n + 1 ))
      # Больше пяти сразу — остальные одним сообщением ниже
      if (( n > 5 )); then rest+="${rest:+, }$a"; continue; fi
      case "$k" in
        fwd)   t="↪️ Письма уходят на <b>$(h "$to")</b>$( [[ "$keep" == true ]] || echo " — в ящике они не остаются")" ;;
        hide)  t="🙈 Правило прячет письма ($(h "$to"))${name:+: $(h "$name")}" ;;
        *)     t="📜 Включён сценарий обработки писем${name:+: $(h "$name")}" ;;
      esac
      notify "$(mx_msg "🚨" "$( [[ "$k" == fwd ]] && echo "В ящике новая пересылка наружу" || echo "В ящике новое правило, скрывающее письма")" "📮 <b>$(h "$a")</b>" "$t" "" \
        "Так тихо крадут почту после взлома. Если пользователь этого не делал — уберите правило и смените пароль ящика.")" \
        "$(kb "$(kb_row "📮 Открыть ящик|mb:$a" "🔐 Новый пароль|ask:mbpass:$a")")"
      mu_tell "$a" "$(mx_msg "🔔" "$( [[ "$k" == fwd ]] && echo "Включена пересылка ваших писем" || echo "Новое правило в вашем ящике")" "📮 $(h "$(nolink "$a")")" "$t" "" \
        "Если это не вы — уберите правило в «Профиле» и сразу смените пароль.")"
    done < <(jq -r '.[] | [.a, .k, .to, (.keep | tostring), .name, ([.k, .to, .name, (.keep | tostring), (.b // "")] | join("|"))] | map(gsub("[\\n\\t\u001f]"; " ")) | join("\u001f")' <<<"$l")
    [[ -z "$rest" ]] || notify "$(mx_msg "🚨" "Новые пересылки и скрывающие правила ещё в ящиках: $(( n - 5 ))" "$(h "${rest:0:1500}")" "Список — в панели: «Защита» → «Проверка безопасности».")"
  fi
  mrule_key <<<"$l" | tr -d '\r' | ( umask 077; cat >"$MRULE_STATE" )
}
