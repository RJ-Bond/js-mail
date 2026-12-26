# ============================================================================
# Stalwart Mail Server
# ============================================================================
# Запасной порт можно открыть: он свободен или уже наш. Занятый порт не трогаем — иначе почта не запустится
st_alt_free() {
  local who
  who=$(docker ps --filter "publish=$SMTP_ALT_PORT" --format '{{.Names}}' 2>/dev/null) || return 1
  [[ "$who" != stalwart-mail ]] || return 0
  [[ -z "$who" && -z "$(ss -H -ltn "sport = :$SMTP_ALT_PORT" 2>/dev/null)" ]]
}
write_stalwart_compose() {
  local recovery="${1:-}" extra="" altp=""
  [[ "${2:-}" == noalt ]] || ! st_alt_free || altp=$'\n'"      - \"$SMTP_ALT_PORT:465\""
  if [[ -n "$recovery" ]]; then
    extra="      STALWART_RECOVERY_ADMIN: $(yaml_q "admin:$recovery")"
  fi
  cat >"$STALWART_DIR/compose.yaml" <<EOF
services:
  stalwart:
    image: ${STALWART_IMAGE}
    container_name: stalwart-mail
    hostname: ${MAIL_HOSTNAME}
    restart: unless-stopped
    environment:
      STALWART_PUBLIC_URL: "https://${MAIL_HOSTNAME}"
${extra}
    ports:
      - "25:25"
      - "465:465"${altp}
      - "587:587"
      - "993:993"
      - "4190:4190"
    volumes:
      - ./etc:/etc/stalwart
      - ./data:/var/lib/stalwart
      - ./certs:/etc/stalwart/certs:ro
    networks:
      proxy-net: {}
      nextcloud-aio:
        # Nextcloud (веб-почта) подключается к почте по этому имени напрямую, без выхода в интернет
        aliases:
          - ${MAIL_HOSTNAME}
networks:
  proxy-net:
    external: true
  nextcloud-aio:
    external: true
EOF
  chmod 600 "$STALWART_DIR/compose.yaml"
}

# Сервер установлен до появления запасного порта: открываем его один раз (почта перезапускается, это секунды).
# Не запустилась с новым портом — возвращаем как было
st_alt_port() {
  [[ -f "$STALWART_DIR/compose.yaml" ]] && ! grep -qF "\"$SMTP_ALT_PORT:465\"" "$STALWART_DIR/compose.yaml" || return 0
  st_alt_free || return 0
  write_stalwart_compose ""
  if ! compose "$STALWART_DIR" up -d >/dev/null 2>&1 || ! stalwart_wait soft; then
    write_stalwart_compose "" noalt
    compose "$STALWART_DIR" up -d >/dev/null 2>&1; stalwart_wait soft
    return 1
  fi
  setup_docker_firewall >/dev/null 2>&1 || true
}

# stalwart_wait [soft]
stalwart_wait() {
  local i code
  for i in $(seq 1 90); do
    code=$(docker exec stalwart-mail curl -s -m 3 -o /dev/null -w '%{http_code}' \
      http://127.0.0.1:8080/healthz/live 2>/dev/null || true)
    if [[ -n "$code" && "$code" != "000" ]]; then return 0; fi
    sleep 2
  done
  [[ "${1:-}" == "soft" ]] && return 1
  die "Stalwart не ответил за 3 минуты: docker logs stalwart-mail"
}

# st_cli_as ЛОГИН ПАРОЛЬ аргументы... — пароль передаётся через окружение, а не аргументом
st_cli_as() {
  local user="$1" pass="$2"
  shift 2
  STALWART_URL="http://stalwart-mail:8080" STALWART_USER="$user" STALWART_PASSWORD="$pass" \
    docker run --rm -i --network proxy-net \
    -e STALWART_URL -e STALWART_USER -e STALWART_PASSWORD \
    "$STALWART_CLI_IMAGE" "$@" </dev/null
}

# Автоматизация работает через API-ключ: он не зависит от пароля администратора,
# который пользователь меняет в веб-интерфейсе. Пароль — только запасной путь.
st_cli() {
  if [[ -n "$STALWART_API_KEY" ]]; then
    STALWART_URL="http://stalwart-mail:8080" STALWART_TOKEN="$STALWART_API_KEY" \
      docker run --rm -i --network proxy-net -e STALWART_URL -e STALWART_TOKEN \
      "$STALWART_CLI_IMAGE" "$@" </dev/null
  else
    st_cli_as "$STALWART_ADMIN_USER" "$STALWART_INIT_PASS" "$@"
  fi
}

st_has_auth() { [[ -n "$STALWART_API_KEY" || -n "$STALWART_INIT_PASS" ]]; }

# Создаёт (или пересоздаёт) API-ключ для автоматизации.
# Ключ принимается только из частных сетей Docker: запросы из интернета идут через NPM
# с заголовком X-Forwarded-For и получают внешний IP, поэтому ключ снаружи не сработает.
st_ensure_api_key() {
  local out key old
  if [[ -n "$STALWART_API_KEY" ]] && st_cli query domain --fields id >/dev/null 2>&1; then return 0; fi
  if [[ -z "$STALWART_INIT_PASS" ]]; then
    warn "Stalwart: нет ни рабочего API-ключа, ни начального пароля — автоматизация недоступна."
    return 1
  fi
  out=$(st_cli_as "$STALWART_ADMIN_USER" "$STALWART_INIT_PASS" create apikey \
    --field 'description=js-mail automation' \
    --field 'allowedIps={"10.0.0.0/8":true,"172.16.0.0/12":true,"192.168.0.0/16":true}' 2>&1) || {
    warn "Stalwart: не удалось создать API-ключ (начальный пароль администратора уже изменён?)."
    return 1
  }
  key=$(sed -n 's/.*Secret: *\([^[:space:]]*\).*/\1/p' <<<"$out" | head -n 1)
  [[ -n "$key" ]] || { warn "Stalwart: ключ создан, но не прочитан: $out"; return 1; }
  # Удаляем прежние ключи js-mail, чтобы не копились
  old=$(st_cli_as "$STALWART_ADMIN_USER" "$STALWART_INIT_PASS" query apikey --fields id,description --json 2>/dev/null \
    | jq -r 'select(.description=="js-mail automation") | .id' 2>/dev/null || true)
  STALWART_API_KEY="$key"
  save_cluster
  local newid id
  newid=$(st_cli query apikey --fields id,description --json 2>/dev/null | jq -r 'select(.description=="js-mail automation") | .id' | sort | tail -n 1 || true)
  for id in $old; do
    if [[ "$id" != "$newid" ]]; then st_cli delete apikey --ids "$id" >/dev/null 2>&1 || true; fi
  done
  ok "Stalwart: создан API-ключ для автоматизации (пароль администратора теперь можно менять)."
}

st_bootstrap() {
  local tmp_pass out payload
  log "Первичная инициализация Stalwart..."
  tmp_pass=$(gen_password)
  write_stalwart_compose "$tmp_pass"
  compose "$STALWART_DIR" up -d --force-recreate
  stalwart_wait
  payload=$(jq -cn --arg h "$MAIL_HOSTNAME" --arg d "$MAIL_DOMAIN" \
    '{defaultHostname:$h,defaultDomain:$d,requestTlsCertificate:false,
      tracer:{"@type":"Stdout",enable:true,level:"info",ansi:false}}')
  out=$(st_cli_as admin "$tmp_pass" update bootstrap singleton --json "$payload" 2>&1) \
    || die "Инициализация Stalwart не удалась: $out"
  STALWART_ADMIN_USER=$(sed -n 's/.*username: *"\([^"]*\)".*/\1/p' <<<"$out")
  STALWART_INIT_PASS=$(sed -n 's/.*secret: *"\([^"]*\)".*/\1/p' <<<"$out")
  [[ -n "$STALWART_ADMIN_USER" && -n "$STALWART_INIT_PASS" ]] \
    || die "Не удалось получить пароль администратора Stalwart. Ответ: $out"
  save_cluster
  ok "Администратор Stalwart: $STALWART_ADMIN_USER"
}

# Порт 587 и корректная работа за прокси
st_configure() {
  local names proxy_subnet ips
  names=$(st_cli query networklistener --fields name --json) || { warn "Stalwart: нет доступа к API, настройка пропущена."; return 0; }
  if ! grep -q '"name":"submission"' <<<"$names"; then
    st_cli create networklistener --field name=submission --field protocol=smtp \
      --field 'bind={"[::]:587":true}' --field implicitTls=false --field useTls=true >/dev/null \
      || warn "Stalwart: не удалось добавить порт 587."
  fi
  st_cli update http --field clientIpSource=xForwardedFor >/dev/null \
    || warn "Stalwart: не удалось включить X-Forwarded-For."
  # Контейнеры живут в IPv4-сетях Docker, поэтому исходящая почта идёт только по IPv4.
  # Явно запрещаем попытки IPv6, чтобы не ждать таймаутов и не зависеть от PTR для IPv6.
  local route_id
  route_id=$(st_cli query mtaroute --json 2>/dev/null | jq -r 'select(.name=="mx") | .id' 2>/dev/null | head -n 1 || true)
  if [[ -n "$route_id" ]]; then
    st_cli update mtaroute "$route_id" --field ipLookupStrategy=v4Only >/dev/null \
      || warn "Stalwart: не удалось включить доставку только по IPv4."
  fi
  st_security
  # Пересылка на несколько адресов и автоответ одновременно (по умолчанию — 1 пересылка)
  # Спам-фильтр учится на переносах в «Спам» и обратно; на небольшом сервере 100 примеров
  # каждого вида (по умолчанию) набираются месяцами — начинаем обучение с 30
  st_spam_threshold
  { st_cli update sieveuserinterpreter --field maxRedirects=5 --field maxOutMessages=6 >/dev/null 2>&1 && st_reload; } \
    || warn "Stalwart: не удалось поднять лимит пересылок."
  st_relay_apply || true
  proxy_subnet=$(docker network inspect proxy-net -f '{{(index .IPAM.Config 0).Subnet}}' 2>/dev/null || true)
  if [[ -n "$proxy_subnet" ]]; then
    ips=$(st_cli query allowedip --fields address --json 2>/dev/null || true)
    if ! grep -qF "$proxy_subnet" <<<"$ips"; then
      if st_cli create allowedip --field address="$proxy_subnet" >/dev/null; then st_bl_reload
      else warn "Stalwart: не удалось добавить $proxy_subnet в разрешённые адреса."; fi
    fi
  fi
}

# Домены Stalwart: строки "id<TAB>имя"
# Список доменов почти не меняется: обработчик сайта (MB_RES_CACHE=1) берёт его из файла не старше минуты.
# Добавление и удаление домена файл сбрасывают.
ST_DOM_FILE="$BASE_DIR/st-domains.cache"
st_domains() {
  local out
  if [[ "${MB_RES_CACHE:-0}" == "1" && -s "$ST_DOM_FILE" ]] && (( $(date +%s) - $(stat -c %Y "$ST_DOM_FILE" 2>/dev/null || echo 0) < 60 )); then
    cat "$ST_DOM_FILE"; return 0
  fi
  out=$(st_list Domain id,name | jq -r '[.id, .name] | @tsv' 2>/dev/null)
  if [[ "${MB_RES_CACHE:-0}" == "1" && -n "$out" ]]; then printf '%s\n' "$out" >"$ST_DOM_FILE.$$" && mv -f "$ST_DOM_FILE.$$" "$ST_DOM_FILE"; fi
  [[ -z "$out" ]] || printf '%s\n' "$out"
}

st_domain_id() {
  st_domains | awk -F'\t' -v d="$1" '$2 == d { print $1; exit }'
}

# Создаёт домен, если его нет (Stalwart сразу генерирует ключи DKIM)
st_ensure_domain() {
  local id
  id=$(st_domain_id "$1")
  if [[ -z "$id" ]]; then
    rm -f "$ST_DOM_FILE"
    st_cli create domain --field name="$1" >/dev/null 2>&1 || { warn "Stalwart: не удалось добавить домен $1."; return 1; }
    id=$(st_domain_id "$1")
    [[ -n "$id" ]] || return 1
    ok "Stalwart: добавлен домен $1 (ключи DKIM созданы)." >&2
  fi
  printf '%s' "$id"
}

# Учётные записи домена: строки "id<TAB>адрес"
st_domain_accounts() {
  st_cli query account --where domainId="$1" --fields id,emailAddress --json 2>/dev/null \
    | jq -r '[.id, (.emailAddress // "")] | @tsv' 2>/dev/null
}

# Удаляет домен вместе с его ключами DKIM; домены с ящиками не удаляются
st_delete_domain() {
  local id="$1" ids
  rm -f "$ST_DOM_FILE"
  if [[ -n "$(st_domain_accounts "$id")" ]]; then return 2; fi
  ids=$(st_cli query dkimsignature --where domainId="$id" --fields id --json 2>/dev/null \
    | jq -r '.id' 2>/dev/null | paste -sd, - || true)
  ST_DEL_ERR=""
  if [[ -n "$ids" ]] && ! ST_DEL_ERR=$(st_cli delete dkimsignature --ids "$ids" 2>&1); then
    ST_DEL_ERR=$(grep -E '✗|Linked|error' <<<"$ST_DEL_ERR" | head -3 | tr '\n' ' '); return 1
  fi
  if ! ST_DEL_ERR=$(st_cli delete domain --ids "$id" 2>&1); then
    ST_DEL_ERR=$(grep -E '✗|Linked|error' <<<"$ST_DEL_ERR" | head -3 | tr '\n' ' '); return 1
  fi
  ST_DEL_ERR=""
}

# Приводит Stalwart в соответствие с настройками js-mail:
#  * все почтовые домены существуют, основной — MAIL_DOMAIN, имя сервера — MAIL_HOSTNAME;
#  * при смене домена администратор переезжает в новый домен, а пустой старый домен удаляется;
#  * домены, созданные в веб-интерфейсе Stalwart, попадают в EXTRA_DOMAINS.
# Возвращает 0, если что-то поменялось и нужен перезапуск Stalwart.
st_sync_domains() {
  local d id main_id="" settings changed=1 admin_dom admin_dom_id old_doms acc_id=""
  while read -r d; do
    id=$(st_ensure_domain "$d") || continue
    if [[ "$d" == "$MAIL_DOMAIN" ]]; then main_id="$id"; fi
  done < <(mail_domains)
  [[ -n "$main_id" ]] || { warn "Stalwart: домен $MAIL_DOMAIN недоступен."; return 1; }

  settings=$(st_cli get systemsettings --json 2>/dev/null) || return 1
  if [[ "$(jq -r '.defaultDomainId // empty' <<<"$settings")" != "$main_id" \
     || "$(jq -r '.defaultHostname // empty' <<<"$settings")" != "$MAIL_HOSTNAME" ]]; then
    if st_cli update systemsettings --field defaultDomainId="$main_id" \
         --field defaultHostname="$MAIL_HOSTNAME" >/dev/null 2>&1; then
      ok "Stalwart: основной домен $MAIL_DOMAIN, имя сервера $MAIL_HOSTNAME."
      changed=0
    else
      warn "Stalwart: не удалось сменить основной домен."
    fi
  fi

  # Администратор, созданный при установке, живёт в домене, который ввели тогда
  admin_dom="${STALWART_ADMIN_USER#*@}"
  [[ "$STALWART_ADMIN_USER" == *@* ]] || admin_dom=""
  old_doms=" $PREV_MAIL_DOMAIN "
  if [[ -n "$admin_dom" ]] && ! is_mail_domain "$admin_dom"; then
    old_doms+=" $admin_dom "
    admin_dom_id=$(st_domain_id "$admin_dom")
    if [[ -n "$admin_dom_id" ]]; then
      acc_id=$(st_domain_accounts "$admin_dom_id" \
        | awk -F'\t' -v a="$STALWART_ADMIN_USER" '$2 == a { print $1; exit }')
    fi
    if [[ -n "$acc_id" ]] && st_cli update account "$acc_id" --field domainId="$main_id" >/dev/null 2>&1; then
      STALWART_ADMIN_USER="${STALWART_ADMIN_USER%@*}@$MAIL_DOMAIN"
      save_cluster
      ok "Stalwart: администратор теперь $STALWART_ADMIN_USER"
      changed=0
    fi
  fi

  # Домены, о которых js-mail не знает
  local name rc
  while IFS=$'\t' read -r id name; do
    [[ -n "$name" ]] && ! is_mail_domain "$name" || continue
    if [[ "$old_doms" == *" $name "* ]]; then
      # Сразу после перезапуска Stalwart удаление иногда не проходит, а переезд администратора
      # Stalwart учитывает не сразу («Object is linked») — пробуем до полутора минут; не помогло за
      # полминуты — перезапускаем Stalwart (после перезапуска связи перечитываются) и пробуем дальше
      local i
      for i in $(seq 1 30); do
        rc=0; st_delete_domain "$id" || rc=$?
        [[ $rc -eq 1 ]] || break
        if [[ $i -eq 10 ]]; then
          [[ -z "$acc_id" ]] || st_cli update account "$acc_id" --field domainId="$main_id" >/dev/null 2>&1 || true
          docker restart stalwart-mail >/dev/null 2>&1 && stalwart_wait
        fi
        sleep 3
      done
      if [[ $rc -eq 1 ]]; then
        warn "Stalwart: старый домен $name удалить не удалось — он оставлен как дополнительный (js-mail domain del $name)."
        [[ -z "${ST_DEL_ERR:-}" ]] || log "Stalwart ответил: $ST_DEL_ERR"
      fi
      if [[ $rc -eq 0 ]]; then
        ok "Stalwart: удалён старый домен $name (ящиков в нём не было)."
        REMOVED_DOMAINS+=" $name"
        changed=0
        continue
      fi
      [[ $rc -eq 2 ]] && warn "Stalwart: в старом домене $name есть ящики — он оставлен как дополнительный."
    fi
    EXTRA_DOMAINS="${EXTRA_DOMAINS:+$EXTRA_DOMAINS }$name"
    log "Stalwart: домен $name добавлен в список дополнительных доменов js-mail."
  done < <(st_domains)
  PREV_MAIL_DOMAIN=""
  save_cluster
  return $changed
}

# Сохраняет DNS-зоны почтовых доменов (DKIM, SRV, MTA-STS…) в $DNS_DIR
st_export_dns() {
  local list d id zone f
  list=$(st_domains) || return 0
  [[ -n "$list" ]] || return 0
  mkdir -p "$DNS_DIR"
  chmod 700 "$DNS_DIR"
  rm -f "${LEGACY_DNS_FILES[@]}"
  # Зоны доменов, которых больше нет, удаляем — иначе в таблице всплывут старые ключи DKIM
  for f in "$DNS_DIR"/*.zone; do
    [[ -e "$f" ]] || continue
    d=$(basename "$f" .zone)
    [[ "$d" == import-* ]] && continue
    is_mail_domain "$d" || rm -f "$f"
  done
  while read -r d; do
    id=$(awk -F'\t' -v d="$d" '$2 == d { print $1; exit }' <<<"$list")
    [[ -n "$id" ]] || continue
    zone=$(st_cli get domain "$id" --json 2>/dev/null | jq -r '.dnsZoneFile // empty' || true)
    if [[ -n "$zone" ]]; then
      printf '%s\n' "$zone" >"$DNS_DIR/$d.zone"
      chmod 600 "$DNS_DIR/$d.zone"
    fi
  done < <(mail_domains)
}

setup_stalwart() {
  step "Stalwart Mail Server"
  mkdir -p "$STALWART_DIR/etc" "$STALWART_DIR/data" "$STALWART_DIR/certs"
  chown -R 2000:2000 "$STALWART_DIR/etc" "$STALWART_DIR/data" "$STALWART_DIR/certs"
  if [[ ! -s "$STALWART_DIR/etc/config.json" ]]; then
    st_bootstrap
  fi
  write_stalwart_compose ""
  compose "$STALWART_DIR" up -d --force-recreate
  stalwart_wait
  if st_has_auth && st_ensure_api_key; then
    st_configure
    st_sync_domains || true
    docker restart stalwart-mail >/dev/null
    stalwart_wait
    st_export_dns
  else
    warn "Нет доступа к API Stalwart — автонастройка пропущена."
  fi
}

# ----------------------------------------------------------------------------
# Синхронизация сертификата NPM -> Stalwart
# ----------------------------------------------------------------------------
# Подходит ли PEM-сертификат из stdin для указанного имени
cert_matches() {
  [[ "$(openssl x509 -noout -checkhost "$1" 2>/dev/null || true)" == *"does match"* ]]
}

# Каталог самого свежего сертификата, выпущенного для MAIL_HOSTNAME
find_mail_cert_dir() {
  local d end best="" best_end=0
  for d in "$NPM_DIR"/letsencrypt/live/*/; do
    [[ -f "${d}fullchain.pem" && -f "${d}privkey.pem" ]] || continue
    cert_matches "$MAIL_HOSTNAME" < "${d}fullchain.pem" || continue
    end=$(date -d "$(openssl x509 -in "${d}fullchain.pem" -noout -enddate | cut -d= -f2)" +%s)
    if (( end > best_end )); then best_end=$end; best="$d"; fi
  done
  printf '%s' "$best"
}

st_register_cert() {
  st_has_auth || return 1
  local list id
  list=$(st_cli query certificate --fields id,certificate,subjectAlternativeNames --json 2>/dev/null) || return 1
  # Объект, читающий файл из certs/, переиспользуем — даже если имя сервера сменилось
  id=$(jq -r 'select(.certificate.filePath? == "/etc/stalwart/certs/fullchain.pem") | .id' <<<"$list" 2>/dev/null | head -n 1 || true)
  if [[ -z "$id" ]]; then
    id=$(jq -r --arg h "$MAIL_HOSTNAME" 'select(.subjectAlternativeNames[$h]) | .id' <<<"$list" 2>/dev/null | head -n 1 || true)
  fi
  if [[ -z "$id" ]]; then
    st_cli create certificate \
      --field 'certificate={"@type":"File","filePath":"/etc/stalwart/certs/fullchain.pem"}' \
      --field 'privateKey={"@type":"File","filePath":"/etc/stalwart/certs/privkey.pem"}' >/dev/null || return 1
    list=$(st_cli query certificate --fields id,subjectAlternativeNames --json) || return 1
    id=$(jq -r --arg h "$MAIL_HOSTNAME" 'select(.subjectAlternativeNames[$h]) | .id' <<<"$list" | head -n 1)
  fi
  [[ -n "$id" ]] || return 1
  st_cli update systemsettings --field defaultCertificateId="$id" >/dev/null || return 1
}

do_sync_certs() {
  local src
  [[ -n "$MAIL_HOSTNAME" ]] || { warn "MAIL_HOSTNAME не задан — сначала выполните установку."; return 0; }
  src=$(find_mail_cert_dir)
  if [[ -z "$src" ]]; then
    warn "Сертификат для $MAIL_HOSTNAME в NPM ещё не выпущен."
    return 0
  fi
  mkdir -p "$STALWART_DIR/certs"
  if cmp -s "${src}fullchain.pem" "$STALWART_DIR/certs/fullchain.pem" \
     && cmp -s "${src}privkey.pem" "$STALWART_DIR/certs/privkey.pem" \
     && [[ -f "$STALWART_DIR/certs/.registered" ]]; then
    ok "Сертификат Stalwart актуален."
    return 0
  fi
  install -o 2000 -g 2000 -m 644 "${src}fullchain.pem" "$STALWART_DIR/certs/fullchain.pem"
  install -o 2000 -g 2000 -m 600 "${src}privkey.pem" "$STALWART_DIR/certs/privkey.pem"
  chown 2000:2000 "$STALWART_DIR/certs"
  if ! container_running stalwart-mail; then
    warn "Контейнер stalwart-mail не запущен; сертификат скопирован, но не применён."
    return 0
  fi
  if st_register_cert; then
    touch "$STALWART_DIR/certs/.registered"
  elif [[ ! -f "$STALWART_DIR/certs/.registered" ]]; then
    warn "Не удалось зарегистрировать сертификат в Stalwart (нет доступа к API)."
    warn "Добавьте его в веб-интерфейсе: файлы /etc/stalwart/certs/fullchain.pem и privkey.pem."
  fi
  docker restart stalwart-mail >/dev/null
  stalwart_wait
  ok "Сертификат $MAIL_HOSTNAME передан в Stalwart."
}

cmd_sync_certs() (
  acquire_lock
  do_sync_certs
)

# Сертификаты Let's Encrypt в NPM: id <TAB> домены <TAB> дней до окончания
ssl_list() {
  local certs id dn ex d
  npm_authenticate >/dev/null 2>&1 || return 1
  certs=$(npm_api GET /nginx/certificates 2>/dev/null) || return 1
  jq -e 'type == "array"' >/dev/null 2>&1 <<<"$certs" || return 1
  while IFS=$'\t' read -r id dn ex; do
    d=""
    [[ -n "$ex" ]] && d=$(( ($(date -d "$ex" +%s 2>/dev/null || date +%s) - $(date +%s)) / 86400 ))
    printf '%s\t%s\t%s\n' "$id" "$dn" "$d"
  done < <(jq -r '.[] | select(.provider == "letsencrypt") | [.id, (.domain_names | join(" ")), (.expires_on // "")] | @tsv' <<<"$certs")
}

# Продлить сертификат(ы) сейчас: ID, домен или all. NPM продлевает и сам за 30 дней до конца —
# кнопка нужна, если автопродление не прошло (порт 80, DNS) или сертификат уже истёк.
do_ssl_renew() {
  local want="${1:-all}" list id dn d resp n=0 bad=0
  [[ -n "$MAIL_HOSTNAME" ]] || die "Сначала выполните установку."
  container_running npm || die "Nginx Proxy Manager не запущен: docker start npm"
  list=$(ssl_list) || die "Nginx Proxy Manager не ответил (вход в его API не удался)."
  [[ -n "$list" ]] || die "Сертификатов Let's Encrypt пока нет — они выпускаются при установке (js-mail install)."
  while IFS=$'\t' read -r id dn d; do
    [[ "$want" == all || "$want" == "$id" || " $dn " == *" $want "* ]] || continue
    n=$((n + 1))
    step "🔐 $dn (осталось ${d:-?} дн.)"
    resp=$(npm_api POST "/nginx/certificates/$id/renew" 2>&1 || true)
    if jq -e '.id' >/dev/null 2>&1 <<<"$resp"; then
      ok "Продлён до $(jq -r '.expires_on // "?"' <<<"$resp" | cut -c1-10)"
    else
      bad=$((bad + 1))
      err "Не продлился: $(jq -r '.error.message // .' <<<"$resp" 2>/dev/null | tr -s '\n' ' ' | cut -c1-300)"
    fi
  done <<<"$list"
  (( n > 0 )) || die "Сертификат «$want» не найден: js-mail ssl"
  do_sync_certs
  if (( bad > 0 )); then
    warn "Let's Encrypt проверяет домен по HTTP: A-запись должна указывать на сервер, а порт 80 — быть открыт (js-mail health)."
    warn "Повторять часто не стоит: не больше 5 выпусков одного сертификата в неделю."
    return 1
  fi
}

cmd_ssl() (
  local l id dn d
  case "${1:-list}" in
    list)
      l=$(ssl_list) || die "Nginx Proxy Manager не ответил."
      [[ -n "$l" ]] || { note "Сертификатов Let's Encrypt пока нет."; return 0; }
      while IFS=$'\t' read -r id dn d; do printf '  %-4s %-45s %s\n' "$id" "$dn" "${d:+ещё $d дн.}"; done <<<"$l"
      note "Продлить: js-mail ssl renew [домен|all]" ;;
    renew) acquire_lock; do_ssl_renew "${2:-all}" ;;
    *) die "Использование: js-mail ssl [list | renew [домен|all]]" ;;
  esac
)

