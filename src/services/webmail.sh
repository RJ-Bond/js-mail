# ----------------------------------------------------------------------------
# Веб-почта: Nextcloud (по умолчанию) или лёгкий Roundcube (WEBMAIL=roundcube).
# Домен веб-почты в обоих случаях хранится в NC_DOMAIN.
# ----------------------------------------------------------------------------
wm_rc() { [[ "${WEBMAIL:-}" == roundcube ]]; }
web_cont() { if wm_rc; then printf '%s' "$RC_NAME"; else printf nextcloud-aio-mastercontainer; fi; }
web_label() { if wm_rc; then printf Roundcube; else printf Nextcloud; fi; }
# Веб-почта открывается (Roundcube запущен или Nextcloud установлен)
wm_ready() {
  if wm_rc; then command -v docker >/dev/null 2>&1 && container_running "$RC_NAME"; else nc_ready; fi
}
# То же для панели: ответ помним минуту, дальше обновляем в фоне (docker отвечает десятки мс, Nextcloud — до секунды)
wm_ready_c() {
  local f="$BASE_DIR/cache/wm-ready" t=0 v="" w="${WEBMAIL:-}"
  [[ -r "$f" ]] && IFS=' ' read -r t v _ <"$f"
  if [[ "$t" =~ ^[0-9]+$ && "$v" == [01]"$w" ]] && (( EPOCHSECONDS >= t && EPOCHSECONDS - t < 3600 )); then
    (( EPOCHSECONDS - t < 60 )) || ( flock -n 8 && wm_ready_put ) 8>"$f.lock" </dev/null >/dev/null 2>&1 &
    [[ "$v" == 1* ]]; return
  fi
  wm_ready_put
}
wm_ready_put() {
  local v=0; wm_ready && v=1
  mkdir -p "$BASE_DIR/cache"; printf '%s %s\n' "$EPOCHSECONDS" "$v${WEBMAIL:-}" >"$BASE_DIR/cache/wm-ready.$BASHPID" 2>/dev/null && mv -f "$BASE_DIR/cache/wm-ready.$BASHPID" "$BASE_DIR/cache/wm-ready"
  (( v ))
}
public_udp_ports() { if wm_rc; then return 0; fi; printf '%s' "$PUBLIC_UDP_PORTS"; }
# Строка-подсказка о веб-почте для писем и сообщений (пусто, если веб-почты нет)
wm_hint() {
  wm_ready || return 0
  if wm_rc; then printf 'Веб-почта: https://%s — тот же логин и пароль' "$NC_DOMAIN"
  else printf 'Веб-почта: https://%s — тот же логин и пароль, приложение «Почта»' "$NC_DOMAIN"; fi
}

write_rc_compose() {
  mkdir -p "$RC_DIR/db" "$RC_DIR/config" "$RC_DIR/logs"
  # Внутри контейнера Roundcube работает от www-data (uid 33)
  chown 33:33 "$RC_DIR/db" "$RC_DIR/logs"
  # Настройки (с ключом шифрования сессий) — читает только www-data; папку создаёт и фоновая
  # задача панели со строгой маской прав: без этого Roundcube не откроет js-mail.php и не
  # подключится к Stalwart («Неудачное соединение с IMAP сервером»)
  chown root:33 "$RC_DIR/config"; chmod 750 "$RC_DIR/config"
  touch "$RC_DIR/logs/errors.log" "$RC_DIR/logs/userlogins.log"
  chown 33:33 "$RC_DIR/logs/errors.log" "$RC_DIR/logs/userlogins.log"
  cat >"$RC_DIR/compose.yaml" <<EOF
name: roundcube
services:
  roundcube:
    image: ${RC_IMAGE}
    restart: always
    container_name: ${RC_NAME}
    mem_limit: 384m
    environment:
      ROUNDCUBEMAIL_DEFAULT_HOST: "ssl://stalwart-mail"
      ROUNDCUBEMAIL_DEFAULT_PORT: "993"
      ROUNDCUBEMAIL_SMTP_SERVER: "ssl://stalwart-mail"
      ROUNDCUBEMAIL_SMTP_PORT: "465"
      ROUNDCUBEMAIL_DB_TYPE: "sqlite"
      ROUNDCUBEMAIL_SKIN: "elastic"
      ROUNDCUBEMAIL_PLUGINS: "archive,zipdownload,managesieve,markasjunk"
      ROUNDCUBEMAIL_UPLOAD_MAX_FILESIZE: "25M"
    volumes:
      - ./db:/var/roundcube/db
      - ./config:/var/roundcube/config
      - ./logs:/var/roundcube/logs
    networks:
      - proxy-net
networks:
  proxy-net:
    external: true
EOF
  chmod 600 "$RC_DIR/compose.yaml"
}

# Свои настройки Roundcube: русский язык, вход по имени без домена, фильтры (ManageSieve),
# сертификат Stalwart выписан на почтовый домен, поэтому внутри сети Docker не сверяем имя
rc_write_config() {
  local f="$RC_DIR/config/js-mail.php" key="" pn
  pn=$(brand_name "Почта ${MAIL_DOMAIN}"); pn="${pn//\\/}"; pn="${pn//\'/’}"
  [[ -f "$f" ]] && key=$(sed -n "s/^\$config\['des_key'\] = '\([^']*\)';/\1/p" "$f" | head -n 1)
  [[ ${#key} -eq 24 ]] || key=$(head -c 64 /dev/urandom | tr -dc 'A-Za-z0-9' | head -c 24)
  cat >"$f.tmp" <<EOF
<?php
// Создано js-mail — изменения перезапишутся при обновлении
\$config['des_key'] = '${key}';
\$config['product_name'] = '${pn}';
\$config['imap_host'] = 'ssl://stalwart-mail:993';
\$config['smtp_host'] = 'ssl://stalwart-mail:465';
\$config['smtp_user'] = '%u';
\$config['smtp_pass'] = '%p';
\$config['language'] = 'ru_RU';
\$config['username_domain'] = '${MAIL_DOMAIN}';
\$config['login_lc'] = 2;
\$config['imap_conn_options'] = ['ssl' => ['verify_peer' => false, 'verify_peer_name' => false]];
\$config['smtp_conn_options'] = ['ssl' => ['verify_peer' => false, 'verify_peer_name' => false]];
\$config['managesieve_host'] = 'tls://stalwart-mail';
\$config['managesieve_port'] = 4190;
\$config['managesieve_conn_options'] = ['ssl' => ['verify_peer' => false, 'verify_peer_name' => false]];
\$config['managesieve_vacation'] = 1;
\$config['use_https'] = true;
\$config['log_driver'] = 'file';
\$config['log_dir'] = '/var/roundcube/logs';
\$config['log_logins'] = true;
\$config['enable_installer'] = false;
\$config['session_lifetime'] = 60;
EOF
  mv -f "$f.tmp" "$f"
  chown 33:33 "$f"; chmod 640 "$f"
}

# rc_deploy [pull] — запустить (или обновить) контейнер Roundcube
rc_deploy() {
  write_rc_compose
  rc_write_config
  if [[ "${1:-}" == pull ]]; then compose "$RC_DIR" pull || warn "Не удалось скачать новый образ Roundcube."; fi
  compose "$RC_DIR" up -d || { warn "Roundcube не запустился: docker logs $RC_NAME"; return 1; }
  ok "Roundcube запущен: https://$NC_DOMAIN"
  setup_roundcube_fail2ban || true
}

setup_roundcube() {
  step "✉️  Roundcube (веб-почта)"
  rc_deploy
}

# Неудачные входы в Roundcube (userlogins.log) → бан в DOCKER-USER. Настоящий IP Roundcube
# пишет в скобках из заголовков NPM: «from 172.18.0.2 (X-Real-IP: 1.2.3.4,X-Forwarded-For: …)»
setup_roundcube_fail2ban() {
  command -v fail2ban-client >/dev/null 2>&1 || return 0
  [[ -f "$RC_DIR/logs/userlogins.log" ]] || return 0
  cat >/etc/fail2ban/filter.d/js-mail-roundcube.conf <<'EOF'
# Создано js-mail
[Definition]
failregex = Failed login for .+ from \S+\s*\(X-Real-IP: <HOST>[,)]
            Failed login for .+ from \S+\s*\(X-Forwarded-For: <HOST>[,)]
            Failed login for .+ from <HOST> in session
datepattern = ^\[%%d-%%b-%%Y %%H:%%M:%%S(?: %%z)?\]
EOF
  cat >/etc/fail2ban/jail.d/js-mail-roundcube.local <<EOF
# Создано js-mail
[js-mail-roundcube]
enabled  = true
backend  = auto
logpath  = $RC_DIR/logs/userlogins.log
filter   = js-mail-roundcube
maxretry = 5
findtime = 10m
bantime  = 30m
bantime.increment  = true
bantime.multipliers = 1 48 336
bantime.maxtime = 1w
ignoreip = 127.0.0.0/8 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16
banaction = iptables-multiport
chain    = DOCKER-USER
port     = 80,443
protocol = tcp
EOF
  chmod 644 /etc/fail2ban/filter.d/js-mail-roundcube.conf /etc/fail2ban/jail.d/js-mail-roundcube.local
  f2b_db_keep
  if systemctl restart fail2ban; then
    ok "Fail2ban: защита входа в Roundcube включена (5 ошибок за 10 минут → бан на 30 минут, повторы — сутки и неделя)."
  else
    warn "Fail2ban не перезапустился с правилом для Roundcube — правило отключено."
    rm -f /etc/fail2ban/jail.d/js-mail-roundcube.local
    systemctl restart fail2ban || true
  fi
}

# Прокси-хост веб-почты: Nextcloud (без ограничения размера, долгие загрузки) или Roundcube
npm_webmail_host() {
  if wm_rc; then
    npm_ensure_host "$NC_DOMAIN" "$RC_NAME" 80 $'client_max_body_size 40m;'
  else
    npm_ensure_host "$NC_DOMAIN" nextcloud-aio-apache 11000 $'client_max_body_size 0;\nproxy_read_timeout 3600s;\nproxy_send_timeout 3600s;\nsend_timeout 3600s;'
  fi
}

# Удаляет прокси-хост NPM домена (только если он ведёт в веб-почту js-mail)
npm_drop_webmail_host() {
  local d="$1" hosts id
  [[ -n "$d" && -n "${NPM_TOKEN:-}" ]] || return 0
  hosts=$(npm_api GET /nginx/proxy-hosts 2>/dev/null) || return 0
  id=$(jq -r --arg d "$d" '[.[] | select((.domain_names | index($d)) and (.forward_host == "nextcloud-aio-apache" or .forward_host == "js-mail-roundcube"))][0].id // empty' <<<"$hosts")
  [[ -z "$id" ]] || npm_api DELETE "/nginx/proxy-hosts/$id" >/dev/null 2>&1 || true
}

webmail_status() {
  local st="🔴 не запущена"
  wm_ready && st="🟢 работает"
  printf '\n   %s✉️  Веб-почта: %s%s\n' "$C_B" "$(web_label)" "$C_0"
  kv "🌐" "Адрес" "https://$NC_DOMAIN"
  kv "📶" "Состояние" "$st"
  if wm_rc; then
    note "     Вход — адрес и пароль ящика. Перейти на Nextcloud: js-mail webmail nextcloud"
  else
    note "     Лёгкая веб-почта вместо Nextcloud (экономит 2–3 ГБ памяти): js-mail webmail roundcube"
  fi
}

# webmail_switch roundcube|nextcloud [домен] — сменить веб-почту
webmail_switch() {
  local to="$1" dom="${2:-}" old="$NC_DOMAIN" def wipe=0 v
  local -a children=()
  if [[ "$to" == roundcube ]] && wm_rc && [[ -f "$RC_DIR/compose.yaml" ]]; then
    ok "Веб-почта уже Roundcube."; webmail_status; return 0
  fi
  if [[ "$to" == nextcloud ]] && ! wm_rc && [[ -f "$AIO_DIR/compose.yaml" ]]; then
    ok "Веб-почта уже Nextcloud."; webmail_status; return 0
  fi
  container_running stalwart-mail || die "Stalwart не запущен — сначала js-mail install."
  container_running npm && npm_authenticate || die "Прокси-хост веб-почты не настроить: $(npm_auth_hint)"
  if [[ "$to" == roundcube ]]; then def="webmail.$MAIL_DOMAIN"; else def="cloud.$MAIL_DOMAIN"; fi
  if [[ -z "$dom" ]]; then
    dom="$def"
    if has_tty; then ask dom "Домен веб-почты" "$def"; fi
  fi
  dom="${dom,,}"
  valid_domain "$dom" || die "Некорректный домен: $dom"
  [[ "$dom" != "$MAIL_HOSTNAME" && "$dom" != "$NPM_DOMAIN" ]] || die "Домен веб-почты должен отличаться от $MAIL_HOSTNAME и $NPM_DOMAIN."
  if [[ "${ASSUME_YES:-0}" != "1" ]]; then
    if [[ "$to" == roundcube ]]; then
      danger "ПЕРЕХОД НА ROUNDCUBE" "Nextcloud будет остановлен: облако, файлы, календари и контакты" \
        "в нём станут недоступны. Почта не пострадает — она хранится в Stalwart." \
        "Данные Nextcloud можно сохранить и вернуться: js-mail webmail nextcloud"
    else
      danger "ПЕРЕХОД НА NEXTCLOUD" "Roundcube будет остановлен. Nextcloud требует от 4 ГБ памяти" \
        "и настраивается в мастере AIO (адрес покажет js-mail info)."
    fi
    confirm "Сменить веб-почту на $([[ "$to" == roundcube ]] && echo Roundcube || echo Nextcloud) ($dom)?" || return 0
  fi
  if s3_configured && [[ "${NO_BACKUP:-0}" != "1" ]]; then
    log "Бэкап перед сменой веб-почты..."
    ( do_backup ) || { warn "Бэкап не удался."; [[ "${ASSUME_YES:-0}" == "1" ]] || confirm "Продолжить без бэкапа?" || return 1; }
  fi
  acquire_lock

  if [[ "$to" == roundcube ]]; then
    if has_tty && [[ "${ASSUME_YES:-0}" != "1" ]] && [[ -n "$(docker volume ls -q --filter name=nextcloud_aio 2>/dev/null)" ]]; then
      confirm "Удалить данные Nextcloud (файлы, база) и освободить место? Иначе они сохранятся для возврата." && wipe=1
    fi
    log "Остановка Nextcloud..."
    if [[ -f "$AIO_DIR/compose.yaml" ]]; then compose "$AIO_DIR" down || true; fi
    mapfile -t children < <(docker ps -a --format '{{.Names}}' | grep '^nextcloud-aio-' || true)
    if [[ ${#children[@]} -gt 0 ]]; then docker rm -f "${children[@]}" >/dev/null; fi
    rm -f /etc/fail2ban/jail.d/js-mail-nextcloud.local
    if [[ $wipe -eq 1 ]]; then
      for v in $(docker volume ls -q --filter name=nextcloud_aio 2>/dev/null); do docker volume rm -f "$v" >/dev/null || true; done
      rm -rf "$AIO_DIR"; rm -f "$AIO_READY_FLAG"
      docker rmi "$AIO_IMAGE" >/dev/null 2>&1 || true
      ok "Данные Nextcloud удалены."
    elif [[ -f "$AIO_DIR/compose.yaml" ]]; then
      # Сохранённый Nextcloud не должен запускаться при восстановлении и обновлении
      mv -f "$AIO_DIR/compose.yaml" "$AIO_DIR/compose.yaml.off"
      ok "Данные Nextcloud сохранены (тома nextcloud_aio_*)."
    fi
    WEBMAIL=roundcube
  else
    log "Остановка Roundcube..."
    if [[ -f "$RC_DIR/compose.yaml" ]]; then
      compose "$RC_DIR" down || true
      mv -f "$RC_DIR/compose.yaml" "$RC_DIR/compose.yaml.off"
    fi
    rm -f /etc/fail2ban/jail.d/js-mail-roundcube.local
    if [[ -f "$AIO_DIR/compose.yaml.off" ]]; then mv -f "$AIO_DIR/compose.yaml.off" "$AIO_DIR/compose.yaml"; fi
    WEBMAIL=nextcloud
  fi
  npm_drop_webmail_host "$old"
  NC_DOMAIN="$dom"
  save_cluster
  ensure_networks
  if wm_rc; then
    rc_deploy || true
  else
    setup_aio
    ufw allow 8080/tcp >/dev/null 2>&1 || true
    ufw allow 3478/udp >/dev/null 2>&1 || true
  fi
  npm_webmail_host
  if wm_rc; then ufw delete allow 8080/tcp >/dev/null 2>&1 || true; ufw delete allow 3478/udp >/dev/null 2>&1 || true; fi
  setup_docker_firewall >/dev/null || warn "Не удалось обновить правила портов Docker."
  systemctl restart fail2ban >/dev/null 2>&1 || true
  if ! domain_points_here "$dom"; then
    warn "Добавьте у регистратора A-запись: $dom → $(public_ip), затем выполните: js-mail install"
  fi
  if wm_rc; then
    ok "Готово: веб-почта Roundcube — https://$dom (вход адресом и паролем ящика)."
    notify "$(mx_msg "✉️" "Веб-почта: Roundcube" "🌐 $(h "https://$dom")" "Вход — адрес и пароль ящика.")"
  else
    ok "Nextcloud запускается. Дальше — мастер AIO: $(aio_master_url) (подробности: js-mail info)."
    notify "$(mx_msg "☁️" "Веб-почта: Nextcloud" "🌐 $(h "https://$dom")" "Завершите настройку в мастере AIO: <code>js-mail info</code>")"
  fi
}

# Есть ли уже контейнеры самого Nextcloud (создаются из веб-интерфейса AIO)
aio_deployed() { docker inspect nextcloud-aio-nextcloud >/dev/null 2>&1; }

# Пароль-фраза для входа в мастер AIO (пусто, если мастер ещё не запущен)
aio_passphrase() {
  command -v docker >/dev/null 2>&1 && container_running nextcloud-aio-mastercontainer || return 0
  docker exec nextcloud-aio-mastercontainer cat /mnt/docker-aio-config/data/configuration.json 2>/dev/null \
    | jq -r '.password // empty' 2>/dev/null || true
}

# Начальный пароль пользователя admin в Nextcloud (его создаёт мастер AIO)
aio_nc_admin_password() {
  local p=""
  command -v docker >/dev/null 2>&1 || return 0
  if container_running nextcloud-aio-mastercontainer; then
    p=$(docker exec nextcloud-aio-mastercontainer cat /mnt/docker-aio-config/data/configuration.json 2>/dev/null \
      | jq -r '.secrets.NEXTCLOUD_PASSWORD // empty' 2>/dev/null || true)
  fi
  # Запасной путь: AIO передаёт пароль контейнеру Nextcloud в переменной ADMIN_PASSWORD
  if [[ -z "$p" ]] && docker inspect nextcloud-aio-nextcloud >/dev/null 2>&1; then
    p=$(docker inspect nextcloud-aio-nextcloud -f '{{range .Config.Env}}{{println .}}{{end}}' 2>/dev/null \
      | sed -n 's/^ADMIN_PASSWORD=//p' | head -n 1 || true)
  fi
  printf '%s' "$p"
}

# Адрес мастера AIO: за роутером — по внутреннему IP (из домашней сети)
aio_master_url() {
  local lip
  if behind_nat; then
    lip=$(local_ipv4)
    printf 'https://%s:8080' "${lip:-$(public_ip)}"
  else
    printf 'https://%s:8080' "$(public_ip)"
  fi
}

aio_script() {
  docker exec --env DAILY_BACKUP=0 --env CHECK_BACKUP=0 "$@" nextcloud-aio-mastercontainer /daily-backup.sh
}

aio_child_containers() {
  docker ps --format '{{.Names}}' | grep '^nextcloud-aio-' | grep -v '^nextcloud-aio-mastercontainer$' || true
}

