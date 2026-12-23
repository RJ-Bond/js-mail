# ============================================================================
# Установка и сведения
# ============================================================================
valid_domain() { [[ "$1" =~ ^([A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,}$ ]]; }

# Пароль администратора с повторным вводом. Пусто — сгенерировать;
# при повторной установке Enter оставляет прежний пароль.
ask_admin_password() {
  local old="$ADMIN_PASSWORD" p1 p2 hint
  if [[ -n "$old" ]]; then hint="(Enter — оставить прежний)"; else hint="(пусто — сгенерировать)"; fi
  while true; do
    read -r -s -p "Пароль администратора, от 8 символов $hint: " p1 </dev/tty || die "Ввод прерван."
    printf '\n' >/dev/tty
    if [[ -z "$p1" ]]; then
      ADMIN_PASSWORD="$old"
      if [[ -z "$old" ]]; then log "Пароль будет сгенерирован и показан в конце установки."; fi
      return 0
    fi
    if [[ ${#p1} -lt 8 ]]; then
      warn "Пароль короче 8 символов, попробуйте ещё раз."
      continue
    fi
    read -r -s -p "Повторите пароль: " p2 </dev/tty || die "Ввод прерван."
    printf '\n' >/dev/tty
    if [[ "$p1" == "$p2" ]]; then
      # Прежний пароль запоминаем: им js-mail войдёт в NPM и сменит пароль там тоже
      if [[ -n "$old" && "$p1" != "$old" ]]; then ADMIN_PASSWORD_PREV="$old"; fi
      ADMIN_PASSWORD="$p1"
      ok "Пароль принят."
      return 0
    fi
    warn "Пароли не совпадают, попробуйте ещё раз."
  done
}

# Прежние почтовые домены: из прошлой установки и из логина администратора Stalwart
previous_domains() {
  local d
  for d in "$PREV_MAIL_DOMAIN" "${INSTALLED_MAIL_DOMAIN:-}" "${STALWART_ADMIN_USER#*@}"; do
    [[ -n "$d" && "$d" == *.* && "$d" != "$MAIL_DOMAIN" ]] && printf '%s\n' "$d"
  done | sort -u
}

# При смене почтового домена имена вида mail.<старый домен> переводятся на новый,
# если их не задали явно через переменные окружения
retarget_names() {
  local old var val
  while read -r old; do
    [[ -n "$old" ]] || continue
    for var in NC_DOMAIN MAIL_HOSTNAME NPM_DOMAIN; do
      [[ -z "${ENV_OVERRIDE[$var]:-}" ]] || continue
      val="${!var}"
      if [[ "$val" == *".$old" && "${val%".$old"}" != *.* ]]; then
        printf -v "$var" '%s' "${val%".$old"}.$MAIL_DOMAIN"
      fi
    done
  done < <(previous_domains)
}

# Домен, на котором Nextcloud AIO уже развёрнут (пусто, если ещё нет)
aio_configured_domain() {
  command -v docker >/dev/null 2>&1 && container_running nextcloud-aio-mastercontainer || return 0
  docker exec nextcloud-aio-mastercontainer cat /mnt/docker-aio-config/data/configuration.json 2>/dev/null \
    | jq -r '.domain // empty' 2>/dev/null || true
}

collect_install_params() {
  local d
  # Домен прошлой установки берём из файла: переменная окружения уже могла его заменить
  INSTALLED_MAIL_DOMAIN=$(sed -n 's/^MAIL_DOMAIN=//p' "$CLUSTER_ENV" 2>/dev/null | head -n 1 || true)
  if [[ -z "${ENV_OVERRIDE[NC_DOMAIN]:-}" || -z "${ENV_OVERRIDE[MAIL_DOMAIN]:-}" ]] && has_tty; then
    ask MAIL_DOMAIN "Почтовый домен (то, что после @), например example.com" "$MAIL_DOMAIN"
    MAIL_DOMAIN="${MAIL_DOMAIN,,}"
    retarget_names
    ask_webmail
    if wm_rc; then
      ask NC_DOMAIN "Домен веб-почты Roundcube" "${NC_DOMAIN:-webmail.$MAIL_DOMAIN}"
    else
      ask NC_DOMAIN "Домен Nextcloud" "${NC_DOMAIN:-cloud.$MAIL_DOMAIN}"
    fi
    ask MAIL_HOSTNAME "Имя почтового сервера" "${MAIL_HOSTNAME:-mail.$MAIL_DOMAIN}"
    ask NPM_DOMAIN "Домен панели Nginx Proxy Manager" "${NPM_DOMAIN:-npm.$MAIL_DOMAIN}"
    ask ADMIN_EMAIL "Email администратора" "${ADMIN_EMAIL:-admin@$MAIL_DOMAIN}"
    ask_admin_password
  fi
  [[ -n "$WEBMAIL" ]] || ask_webmail
  [[ -n "$MAIL_DOMAIN" && -n "$NC_DOMAIN" ]] || die "Задайте MAIL_DOMAIN и NC_DOMAIN."
  MAIL_DOMAIN="${MAIL_DOMAIN,,}"
  retarget_names
  if [[ -n "$INSTALLED_MAIL_DOMAIN" && "$INSTALLED_MAIL_DOMAIN" != "$MAIL_DOMAIN" ]]; then
    PREV_MAIL_DOMAIN="$INSTALLED_MAIL_DOMAIN"
    log "Почтовый домен меняется: $INSTALLED_MAIL_DOMAIN → $MAIL_DOMAIN"
  fi
  # Удалённый из списка основной домен не должен остаться среди дополнительных
  EXTRA_DOMAINS=$(mail_domains | tail -n +2 | paste -sd' ' - || true)
  local aio_dom
  aio_dom=$(wm_rc || aio_configured_domain)
  if [[ -n "$aio_dom" && "$aio_dom" != "${NC_DOMAIN,,}" ]]; then
    warn "Nextcloud уже развёрнут на домене $aio_dom, а вы указали ${NC_DOMAIN,,}."
    warn "  Сам Nextcloud AIO про новый домен не узнает — см. docs/faq.md, «Смена домена»."
  fi
  MAIL_HOSTNAME="${MAIL_HOSTNAME:-mail.$MAIL_DOMAIN}"
  NPM_DOMAIN="${NPM_DOMAIN:-npm.$MAIL_DOMAIN}"
  ADMIN_EMAIL="${ADMIN_EMAIL:-admin@$MAIL_DOMAIN}"
  MAIL_DOMAIN="${MAIL_DOMAIN,,}"; MAIL_HOSTNAME="${MAIL_HOSTNAME,,}"
  NC_DOMAIN="${NC_DOMAIN,,}"; NPM_DOMAIN="${NPM_DOMAIN,,}"
  for d in "$MAIL_DOMAIN" "$MAIL_HOSTNAME" "$NC_DOMAIN" "$NPM_DOMAIN"; do
    valid_domain "$d" || die "Некорректный домен: $d (кириллические домены указывайте в punycode)."
  done
  [[ "$NC_DOMAIN" != "$MAIL_HOSTNAME" && "$NC_DOMAIN" != "$NPM_DOMAIN" && "$MAIL_HOSTNAME" != "$NPM_DOMAIN" ]] \
    || die "Домены веб-почты, почтового сервера и NPM должны различаться."
  [[ "$ADMIN_EMAIL" == *@*.* ]] || die "Некорректный ADMIN_EMAIL."
  if [[ -z "$ADMIN_PASSWORD" ]]; then ADMIN_PASSWORD=$(gen_password); fi
  [[ ${#ADMIN_PASSWORD} -ge 8 ]] || die "Пароль администратора должен быть не короче 8 символов."
}

# Веб-почта: Nextcloud (облако целиком, от 4 ГБ памяти) или Roundcube (только почта, ~100 МБ).
# Уже развёрнутую не меняем: переход — командой «js-mail webmail».
ask_webmail() {
  local mem_mb c def=1
  if [[ -z "$WEBMAIL" ]]; then
    if [[ -f "$AIO_DIR/compose.yaml" ]] || docker inspect nextcloud-aio-mastercontainer >/dev/null 2>&1; then WEBMAIL=nextcloud
    elif [[ -f "$RC_DIR/compose.yaml" ]]; then WEBMAIL=roundcube; fi
  fi
  [[ -z "$WEBMAIL" ]] || return 0
  mem_mb=$(awk '/^MemTotal:/{printf "%d", $2/1024}' /proc/meminfo)
  (( mem_mb >= 3500 )) || def=2
  if has_tty; then
    printf '\n%sВеб-почта%s (RAM сервера: %s МБ)\n' "$C_B" "$C_0" "$mem_mb"
    printf '  1) ☁️  Nextcloud — облако: файлы, календари, контакты и почта (нужно от 4 ГБ RAM)\n'
    printf '  2) ✉️  Roundcube — только веб-почта, лёгкая (около 100 МБ RAM)\n'
    read -r -p "Выбор [$def]: " c </dev/tty || c=""
    [[ -n "$c" ]] || c=$def
  else
    c=$def
  fi
  if [[ "$c" == 2 ]]; then WEBMAIL=roundcube; else WEBMAIL=nextcloud; fi
}

# Свободное место (ГБ) в разделе, где Docker хранит данные
free_space_gb() {
  local dir=/var/lib/docker
  [[ -d "$dir" ]] || dir=/var/lib
  df -BG --output=avail "$dir" | tail -n 1 | tr -dc '0-9'
}

check_disk_space() {
  local free
  free=$(free_space_gb)
  if (( free < 10 )); then
    [[ "${FORCE_LOW_DISK:-0}" == "1" ]] \
      || die "Свободно ${free} ГБ, нужно минимум 10 ГБ (рекомендуется 25+). Обход: FORCE_LOW_DISK=1"
    warn "Свободно всего ${free} ГБ — продолжаю по FORCE_LOW_DISK=1."
  elif (( free < 25 )); then
    warn "Свободно ${free} ГБ. Для почты и файлов Nextcloud рекомендуется от 25 ГБ."
  else
    ok "Свободно ${free} ГБ."
  fi
}

# Глобальный IPv6 на сервере: контейнеры работают по IPv4, поэтому для mail-хоста
# нельзя заводить AAAA (входящая почта по IPv6 потеряла бы IP отправителя)
server_ipv6() {
  ip -6 addr show scope global 2>/dev/null | awk '/inet6/{sub(/\/.*/,"",$2); print $2; exit}' || true
}

check_ipv6() {
  local v6
  v6=$(server_ipv6)
  if [[ -n "$v6" ]]; then
    warn "У сервера есть IPv6 ($v6). Почта будет работать только по IPv4:"
    warn "  не создавайте AAAA-запись для $MAIL_HOSTNAME; исходящие письма уходят по IPv4 (PTR для IPv6 не нужен)."
  fi
}

do_install() (
  require_debian13
  # Старые версии ставили Nextcloud на 0.0.0.0:11000 — переводим на localhost
  if [[ -z "${ENV_OVERRIDE[APACHE_IP_BINDING]:-}" && "$APACHE_IP_BINDING" == "0.0.0.0" ]]; then
    APACHE_IP_BINDING="127.0.0.1"
  fi
  collect_install_params
  save_cluster
  # Шагов обычно 17; +1 за роутером, +1 в ВМ KVM (гостевой агент)
  local nsteps=17
  if behind_nat; then nsteps=$(( nsteps + 1 )); fi
  case "$(systemd-detect-virt 2>/dev/null || true)" in kvm|qemu) nsteps=$(( nsteps + 1 )) ;; esac
  steps_begin "$nsteps"
  step "Проверка места на диске и памяти"
  check_disk_space
  check_memory

  # Полный журнал установки (без экрана с паролями в конце)
  touch "$INSTALL_LOG"
  chmod 600 "$INSTALL_LOG"
  printf '\n===== %s js-mail %s install =====\n' "$(date -Is)" "$JS_VERSION" >>"$INSTALL_LOG"
  exec 3>&1 4>&2
  exec > >(tee -a "$INSTALL_LOG") 2>&1

  export DEBIAN_FRONTEND=noninteractive
  prepare_system
  acquire_lock
  setup_docker
  check_ports_free
  setup_firewall
  if behind_nat; then
    step "Сервер за роутером"
    warn "Внешний IP $(public_ip) не назначен серверу — нужен проброс портов на роутере:"
    print_ports_table
  fi
  ensure_networks
  check_ipv6
  # AIO стартует после NPM и Stalwart; NPM разрешает имена контейнеров в момент запроса
  setup_stalwart
  setup_npm
  if wm_rc; then setup_roundcube; else setup_aio; fi
  step "Синхронизация SSL-сертификата в Stalwart"
  do_sync_certs
  if wm_rc; then :; elif [[ -f "$AIO_READY_FLAG" ]]; then nc_webmail_setup || true; else aio_post_deploy || true; fi
  steps_end "Установка завершена"
  log "Журнал установки: $INSTALL_LOG"

  exec 1>&3 2>&4 3>&- 4>&-
  sleep 0.2
  do_info
  notify "$(mx_msg "✅" "Установка завершена" "$(if wm_rc; then echo "✉️ Веб-почта"; else echo "☁️ Облако"; fi): $(h "https://$NC_DOMAIN")" "📮 Почта: $(h "$MAIL_HOSTNAME")" "" "🔑 Адреса и пароли: <code>js-mail info</code>")"
)

# ----------------------------------------------------------------------------
# Оформление экранов
# ----------------------------------------------------------------------------
C_D=""; C_V=""
if [[ -t 1 ]]; then C_D=$'\e[2m'; C_V=$'\e[1;32m'; fi

# Заголовок раздела: ━━━ 🔑 ТЕКСТ ━━━━━━
hdr() {
  printf '\n%s━━━ %s %s%s\n' "$C_B$C_C" "$1" "$(printf '━%.0s' $(seq 1 $((52 - ${#1}))))" "$C_0"
}
# Строка «иконка подпись значение»
# (ширину считаем в символах: printf %-Ns считает байты и сбивает кириллицу)
kv() {
  local label="$2" pad
  pad=$(( 13 - ${#label} )); (( pad < 1 )) && pad=1
  printf '   %s %s%s%*s%s%s%s%s\n' "$1" "$C_D" "$label" "$pad" "" "$C_0" "$C_V" "$3" "$C_0"
}
note() { printf '   %s%s%s\n' "$C_D" "$*" "$C_0"; }

# ----------------------------------------------------------------------------
# DNS-шпаргалка
# ----------------------------------------------------------------------------
# Зона из Stalwart → строки "имя<TAB>тип<TAB>значение": многострочные записи
# склеиваются, части TXT в кавычках объединяются в одну строку.
zone_records() {
  [[ -s "$1" ]] || return 0
  awk '
    function flush() {
      if (buf == "") return
      n = split(buf, f, /[ \t]+/)
      name = f[1]; type = f[3]; val = ""
      for (i = 4; i <= n; i++) val = val (i > 4 ? " " : "") f[i]
      gsub(/[()]/, "", val)
      if (type == "TXT") { gsub(/"[ \t]*"/, "", val); gsub(/"/, "", val) }
      gsub(/^[ \t]+|[ \t]+$/, "", val)
      sub(/\.$/, "", name)
      print tolower(name) "\t" type "\t" val
      buf = ""
    }
    {
      line = $0
      if (depth > 0) { buf = buf " " line } else { flush(); buf = line }
      depth += gsub(/\(/, "(", line) - gsub(/\)/, ")", line)
      if (depth <= 0) { depth = 0; flush() }
    }
    END { flush() }
  ' "$1"
}

# dns_present ТИП ИМЯ ОЖИДАЕМОЕ — есть ли в публичном DNS запись с таким содержимым
dns_present() {
  local t="$1" n="$2" e="$3" r
  if [[ "$t" == "PTR" ]]; then
    r=$(dnsq +short -x "$n" || true)
  else
    r=$(dnsq +short "$t" "$n" || true)
  fi
  r=$(sed 's/" "//g; s/"//g' <<<"$r")
  [[ -n "$r" ]] && grep -qiF -- "$e" <<<"$r"
}

# Что искать в ответе DNS: для известных TXT — только тег (у вас может быть свой SPF/DMARC)
dns_expect() {
  local t="$1" v="$2"
  case "$t:$v" in
    TXT:v=spf1*include:*) v="${v#*include:}"; echo "include:${v%% *}" ;;
    TXT:v=spf1*)     echo "v=spf1" ;;
    TXT:v=DMARC1*)   echo "v=DMARC1" ;;
    TXT:v=TLSRPTv1*) echo "v=TLSRPTv1" ;;
    TXT:v=STSv1*)    echo "v=STSv1" ;;
    TXT:*)           echo "${v: -30}" ;;
    MX:*|SRV:*|CNAME:*) echo "${v##* }" ;;
    *)               echo "$v" ;;
  esac
}

# Домен у регистратора по виду имени (если спросить DNS не получилось)
zone_guess() {
  local n="$1" two
  two=$(awk -F. 'NF >= 2 { print $(NF-1) "." $NF }' <<<"$n")
  case "$two" in
    com.ru|net.ru|org.ru|pp.ru|msk.ru|spb.ru|msk.su|spb.su|com.ua|kiev.ua|org.ua|com.kz|org.kz|\
    com.by|co.uk|org.uk|com.tr|com.au|com.br|co.il|co.jp|com.cn)
      awk -F. 'NF >= 3 { print $(NF-2) "." $(NF-1) "." $NF; next } { print }' <<<"$n" ;;
    *) printf '%s\n' "${two:-$n}" ;;
  esac
}

declare -A DNS_ZONE_CACHE=()
# Зона DNS (домен у регистратора), в которой редактируются записи этого имени
dns_zone_of() {
  local n="$1" z
  if [[ -z "${DNS_ZONE_CACHE[$n]:-}" ]]; then
    z=$(dnsq +noall +answer +authority SOA "$n" \
      | awk '$4 == "SOA" { print $1; exit }' || true)
    z="${z%.}"; z="${z,,}"
    if [[ "$z" != *.* || ( "$n" != "$z" && "$n" != *".$z" ) ]]; then z=$(zone_guess "$n"); fi
    DNS_ZONE_CACHE[$n]="$z"
  fi
  printf '%s' "${DNS_ZONE_CACHE[$n]}"
}

# dns_add обязательна(1/0) тип полное_имя значение — запись в общий список
dns_add() {
  local req="$1" t="$2" n="$3" v="$4" z best=""
  for z in "${DNS_ZONES[@]}"; do
    if [[ "$n" == "$z" || "$n" == *".$z" ]] && (( ${#z} > ${#best} )); then best="$z"; fi
  done
  [[ -n "$best" ]] || { best=$(zone_guess "$n"); DNS_ZONES+=("$best"); }
  # MX у домена может быть два (основной и резервный) — различаются значением
  local key="$t $n"; [[ "$t" != MX ]] || key+=" $v"
  [[ -z "${DNS_SEEN[$key]:-}" ]] || return 0
  DNS_SEEN[$key]=1
  DNS_ROWS+=("$req"$'\t'"$best"$'\t'"$n"$'\t'"$t"$'\t'"$v")
}

# Строка таблицы: статус, тип, имя относительно зоны, значение и отдельные поля
dns_show() {
  local req="$1" zone="$2" n="$3" t="$4" v="$5" icon rel val hint="" pad p w port
  if dns_present "$t" "$n" "$(dns_expect "$t" "$v")"; then
    icon="✅"; DNS_OK=$((DNS_OK + 1))
  elif [[ "$req" == "1" ]]; then
    icon="❌"; DNS_MISSING=$((DNS_MISSING + 1))
  else
    icon="⬜"
  fi
  if [[ "$n" == "$zone" ]]; then rel="@"; else rel="${n%".$zone"}"; fi
  val="$v"
  case "$t" in
    MX)    read -r p val <<<"$v"; hint="приоритет $p" ;;
    SRV)   read -r p w port val <<<"$v"; hint="приоритет $p · вес $w · порт $port" ;;
  esac
  val="${val%.}"
  pad=$(( 30 - ${#rel} ))
  if (( pad >= 1 && ${#val} + ${#hint} <= 52 )); then
    printf '   %s  %-5s %s%*s %s%s%s%s\n' "$icon" "$t" "$rel" "$pad" "" "$C_V" "$val" "$C_0" \
      "${hint:+   $C_D$hint$C_0}"
  else
    printf '   %s  %-5s %s%s\n' "$icon" "$t" "$rel" "${hint:+   $C_D$hint$C_0}"
    printf '          %s%s%s\n' "$C_V" "$val" "$C_0"
  fi
  # Файл зоны в формате BIND — для панелей с импортом
  case "$t" in
    TXT) printf '%s.\t3600\tIN\tTXT\t"%s"\n' "$n" "$v" ;;
    *)   printf '%s.\t3600\tIN\t%s\t%s\n' "$n" "$t" "$v" ;;
  esac >>"$DNS_DIR/import-$zone.zone.tmp"
}

# Записи одного почтового домена — в общий список (dns_add): MX, SPF, DMARC, DKIM и по желанию SRV/CNAME/TXT
dns_domain_rows() {
  local d="$1" r name type val
  local -a recs=()
  dns_add 1 MX "$d" "10 $MAIL_HOSTNAME."
  [[ -z "${BACKUP_MX:-}" ]] || dns_add 1 MX "$d" "20 $BACKUP_MX."
  dns_add 1 TXT "$d" "$(spf_value)"
  dns_add 1 TXT "_dmarc.$d" "v=DMARC1; p=quarantine; rua=mailto:postmaster@$d"
  mapfile -t recs < <(zone_records "$DNS_DIR/$d.zone")
  for r in "${recs[@]}"; do
    IFS=$'\t' read -r name type val <<<"$r"
    if [[ "$name" == *._domainkey.* && "$type" == "TXT" ]]; then dns_add 1 TXT "$name" "$val"; fi
  done
  for r in "${recs[@]}"; do
    IFS=$'\t' read -r name type val <<<"$r"
    case "$type:$name" in
      TLSA:*|SRV:_pop3s.*|*:*._domainkey.*|TXT:_dmarc.*|MX:*) continue ;;
      TXT:"$d") continue ;;
      SRV:*|CNAME:*|TXT:*) dns_add 0 "$type" "$name" "$val" ;;
    esac
  done
}

print_dns_table() {
  local ip d n z r name type val zone req t v f p
  local -a recs=()
  ip=$(public_ip)
  dns_init
  DNS_OK=0; DNS_MISSING=0
  DNS_ROWS=(); DNS_ZONES=()
  declare -gA DNS_SEEN=()
  mkdir -p "$DNS_DIR"
  chmod 700 "$DNS_DIR"
  rm -f "$DNS_DIR"/import-*.zone "$DNS_DIR"/import-*.zone.tmp

  # Зоны у регистратора: основной домен первым
  for n in $(mail_domains) "$NC_DOMAIN" "$MAIL_HOSTNAME" "$NPM_DOMAIN"; do
    z=$(dns_zone_of "$n")
    [[ " ${DNS_ZONES[*]} " == *" $z "* ]] || DNS_ZONES+=("$z")
  done

  dns_add 1 A "$NC_DOMAIN" "$ip"
  dns_add 1 A "$MAIL_HOSTNAME" "$ip"
  dns_add 1 A "$NPM_DOMAIN" "$ip"
  while read -r d; do dns_domain_rows "$d"; done < <(mail_domains)

  hdr "🌍 DNS-ЗАПИСИ"
  note "Как вносить: панель регистратора домена → «DNS» / «Управление зоной» → «Добавить запись»."
  note " • Имя (хост, поддомен) — как в таблице; @ — сам домен. Домен к имени дописывать не нужно."
  note " • Значение — целиком, без кавычек; точка в конце не нужна (если панель требует — поставьте)."
  note " • У MX и SRV приоритет, вес и порт вводятся в отдельные поля. TTL — любой."
  note "Статус: ✅ уже работает   ❌ нужно добавить   ⬜ по желанию (пока нет)"
  if [[ "$DNS_LIVE" == "system" ]]; then
    note "Проверка через системный DNS (публичные DNS с сервера недоступны); новые записи видны через 5–60 минут."
  else
    note "Проверка через $DNS_LIVE; новые записи становятся видны через 5–60 минут."
  fi

  local has_opt has_any row
  for zone in "${DNS_ZONES[@]}"; do
    has_opt=0; has_any=0
    for row in "${DNS_ROWS[@]}"; do
      IFS=$'\t' read -r req z n t v <<<"$row"
      [[ "$z" == "$zone" ]] || continue
      has_any=1
      if [[ "$req" == "0" ]]; then has_opt=1; fi
    done
    [[ $has_any -eq 1 ]] || continue
    printf '\n   %s📌 Домен %s%s %s— записи вносятся у регистратора этого домена%s\n' \
      "$C_B" "$zone" "$C_0" "$C_D" "$C_0"
    printf '   %s    Тип   Имя                            Значение%s\n' "$C_D" "$C_0"
    for row in "${DNS_ROWS[@]}"; do
      IFS=$'\t' read -r req z n t v <<<"$row"
      [[ "$z" == "$zone" && "$req" == "1" ]] && dns_show "$req" "$z" "$n" "$t" "$v"
    done
    if [[ $has_opt -eq 1 ]]; then
      printf '   %s   🪄 по желанию: автонастройка почтовых программ, MTA-STS, отчёты%s\n' "$C_D" "$C_0"
      for row in "${DNS_ROWS[@]}"; do
        IFS=$'\t' read -r req z n t v <<<"$row"
        [[ "$z" == "$zone" && "$req" == "0" ]] && dns_show "$req" "$z" "$n" "$t" "$v"
      done
    fi
  done

  local ptr_icon="❌" nat=0
  behind_nat && nat=1
  if [[ $nat -eq 1 ]]; then
    printf '\n   %s🏠 У интернет-провайдера (владельца IP %s)%s %s— не у регистратора!%s\n' "$C_B" "$ip" "$C_0" "$C_D" "$C_0"
  else
    printf '\n   %s🏢 У хостинг-провайдера сервера%s %s— не у регистратора!%s\n' "$C_B" "$C_0" "$C_D" "$C_0"
  fi
  if dns_present PTR "$ip" "$MAIL_HOSTNAME."; then ptr_icon="✅"; else DNS_MISSING=$((DNS_MISSING + 1)); fi
  printf '   %s  PTR   %s  →  %s%s%s\n' "$ptr_icon" "$ip" "$C_V" "$MAIL_HOSTNAME" "$C_0"
  if [[ $nat -eq 1 ]]; then
    note "     Обратную запись для вашего IP делает интернет-провайдер: напишите в поддержку"
    note "     «Прошу настроить PTR (обратную DNS-запись) для IP $ip на имя $MAIL_HOSTNAME»."
    note "     Нужен статический («белый») IP; часто это услуга для юрлиц и ИП."
    note "     Если провайдер отказывает — отправляйте почту через SMTP-релей (docs/admin.md, «Домашний сервер»)."
  else
    note "     Обратная запись (rDNS): в панели VPS («PTR», «rDNS», «Обратная зона») или через поддержку."
  fi
  note "     Без неё Gmail, Mail.ru и Яндекс отправляют письма в спам или отклоняют их."
  if [[ $nat -eq 1 && "$(hairpin_state)" == no ]]; then
    printf '\n   %s🔁 На роутере — hairpin NAT%s\n' "$C_B" "$C_0"
    note "     Из домашней сети (Wi-Fi) сайты и почта по домену пока не открываются — снаружи всё работает."
    note "     Включите на роутере «NAT loopback» / «Hairpin NAT». MikroTik (Winbox → New Terminal):"
    printf '%s%s%s\n' "$C_V" "$(mikrotik_hairpin)" "$C_0"
    note "     Все команды для MikroTik: js-mail ports mikrotik. Проверить потом: js-mail health"
  fi

  for f in "$DNS_DIR"/import-*.zone.tmp; do
    [[ -e "$f" ]] || continue
    mv -f "$f" "${f%.tmp}"
    chmod 600 "${f%.tmp}"
  done
  printf '\n'
  note "⛔ Не создавайте AAAA-запись для $MAIL_HOSTNAME: почта работает только по IPv4."
  note "ℹ️  Записи TLSA (DANE) не нужны: ключ сертификата меняется при каждом продлении."
  printf '\n   %s🛡  По желанию: DNSSEC и логотип BIMI%s\n' "$C_B" "$C_0"
  local ex sec bimi pol
  while read -r d; do
    ex=$(dns_extra "$d" 2>/dev/null) || continue
    sec=$(jq -r .dnssec <<<"$ex"); bimi=$(jq -r .bimi <<<"$ex"); pol=$(jq -r .dmarc <<<"$ex")
    case "$sec" in
      on)   printf '   ✅ %-22s DNSSEC включён — ответы DNS подписаны, подменить их нельзя\n' "$d" ;;
      nods) printf '   %s⚠️  %-22s зона подписана, но регистратор не получил DS-запись — DNSSEC не действует%s\n' "$C_Y" "$d" "$C_0" ;;
      *)    printf '   ⬜ %-22s DNSSEC выключен — включается у регистратора/DNS-хостинга одной настройкой\n' "$d" ;;
    esac
    if [[ -n "$bimi" ]]; then printf '   ✅ %-22s BIMI: %s\n' "$d" "$bimi"
    elif [[ "$pol" == quarantine || "$pol" == reject ]]; then printf '   ⬜ %-22s BIMI нет — логотип: TXT default._bimi  v=BIMI1; l=https://…/logo.svg\n' "$d"
    else printf '   ⬜ %-22s BIMI нет — сначала DMARC с p=quarantine или p=reject\n' "$d"; fi
  done < <(mail_domains)
  note "📄 Файлы для импорта зоны (формат BIND): $DNS_DIR/import-<домен>.zone"
  note "🔁 Проверить снова: js-mail dns"
  if (( DNS_MISSING > 0 )); then
    printf '\n   %s⚠️  Не хватает обязательных записей: %d%s\n' "$C_Y" "$DNS_MISSING" "$C_0"
  else
    printf '\n   %s🎉 Все обязательные записи на месте%s\n' "$C_G" "$C_0"
  fi
}

do_dns() {
  [[ -n "$MAIL_HOSTNAME" ]] || { warn "Данных нет — сначала выполните установку."; return 0; }
  st_export_dns_if_possible
  print_dns_table
}

do_info() {
  [[ -n "$MAIL_HOSTNAME" ]] || { warn "Данных нет — сначала выполните установку."; return 0; }
  local ip aio_pass="" deployed=0
  ip=$(public_ip)
  aio_pass=$(aio_passphrase)
  if command -v docker >/dev/null && aio_deployed; then deployed=1; fi
  st_export_dns_if_possible

  hdr "🔑 АДРЕСА И ДОСТУПЫ"

  if wm_rc; then
    printf '\n   %s✉️  Веб-почта Roundcube%s\n' "$C_B" "$C_0"
    kv "🌐" "Адрес" "https://$NC_DOMAIN"
    kv "👤" "Вход" "адрес и пароль почтового ящика"
    if ! container_running "$RC_NAME"; then note "     Сейчас не запущена — js-mail webmail"; fi
  else
  printf '\n   %s☁️  Nextcloud%s\n' "$C_B" "$C_0"
  kv "🌐" "Адрес" "https://$NC_DOMAIN"
  kv "🧭" "Мастер AIO" "$(aio_master_url)"
  if [[ -f "$AIO_READY_FLAG" ]]; then
    note "     (из интернета закрыт; из локальной сети — по адресу выше, с VPS — через туннель:"
    note "      ssh -L 8080:127.0.0.1:8080 root@$ip  →  https://localhost:8080)"
  elif behind_nat; then
    note "     (адрес для домашней сети; из интернета — https://$ip:8080, если порт 8080 проброшен)"
  fi
  if [[ $deployed -eq 1 ]]; then
    local nc_pass
    nc_pass=$(aio_nc_admin_password)
    kv "👤" "Логин" "admin"
    if [[ -n "$nc_pass" ]]; then
      kv "🔐" "Нач. пароль" "$nc_pass"
    else
      kv "🔐" "Нач. пароль" "— (показан в мастере AIO)"
    fi
    note "     Если пароль уже меняли или забыли — задать новый:"
    note "     docker exec -it --user www-data nextcloud-aio-nextcloud php occ user:resetpassword admin"
    kv "✉️ " "Веб-почта" "приложение «Почта» в Nextcloud (js-mail webmail — подробности)"
  fi
  note "     (браузер предупредит о самоподписанном сертификате — это нормально)"
  if [[ -n "$aio_pass" ]]; then kv "🔐" "Пароль-фраза" "$aio_pass"; fi
  if [[ $deployed -eq 0 ]]; then
    printf '   %s⏳ Nextcloud ещё не запущен (до этого %s отвечает 502). Следующий шаг:%s\n' "$C_Y" "$NC_DOMAIN" "$C_0"
    note "     1. Откройте мастер AIO по адресу выше и войдите по пароль-фразе."
    note "     2. Введите домен ${NC_DOMAIN} (без https://) и нажмите «Submit domain»."
    note "     3. Отметьте компоненты, нажмите «Download and start containers» и подождите 5–15 минут."
    note "     4. Мастер покажет пароль пользователя admin для входа в Nextcloud."
  fi

  fi

  printf '\n   %s📮 Почтовый сервер Stalwart%s\n' "$C_B" "$C_0"
  kv "🌐" "Админка" "https://$MAIL_HOSTNAME/admin"
  kv "👤" "Логин" "${STALWART_ADMIN_USER:-—}"
  kv "🔐" "Нач. пароль" "${STALWART_INIT_PASS:-—}"
  if [[ -n "$STALWART_API_KEY" ]]; then
    note "     Смените пароль в админке — автоматизация js-mail работает через API-ключ."
  fi

  printf '\n   %s🔀 Nginx Proxy Manager%s\n' "$C_B" "$C_0"
  kv "🌐" "Адрес" "https://$NPM_DOMAIN"
  kv "👤" "Логин" "$ADMIN_EMAIL"
  kv "🔐" "Пароль" "$ADMIN_PASSWORD"
  kv "🛟" "Без DNS" "ssh -L 8181:127.0.0.1:81 root@$ip  →  http://localhost:8181"

  printf '\n   %s📱 Почтовые программы (iPhone, Android, Outlook, Thunderbird)%s\n' "$C_B" "$C_0"
  kv "📥" "IMAP" "$MAIL_HOSTNAME · порт 993 · SSL/TLS"
  kv "📤" "SMTP" "$MAIL_HOSTNAME · порт 465 · SSL/TLS  (или 587 · STARTTLS)"
  kv "👤" "Логин" "полный адрес ящика, например ivan@$MAIL_DOMAIN"

  if [[ -n "$BACKUP_KEY" ]]; then
    printf '\n   %s💾 Бэкапы%s\n' "$C_B" "$C_0"
    kv "🗝️ " "Ключ" "$BACKUP_KEY"
    printf '   %s⚠️  Храните ключ ВНЕ сервера: без него восстановление невозможно.%s\n' "$C_Y" "$C_0"
  fi
  hdr "🔌 ПОРТЫ"
  print_ports_table
  print_dns_table
}

st_export_dns_if_possible() {
  if command -v docker >/dev/null && container_running stalwart-mail && st_has_auth; then
    st_export_dns || true
  fi
}

