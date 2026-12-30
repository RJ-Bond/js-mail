# ============================================================================
# Nginx Proxy Manager
# ============================================================================
write_npm_compose() {
  local with_init="${1:-0}" env_block=""
  if [[ "$with_init" == "1" ]]; then
    env_block=$(printf '    environment:\n      INITIAL_ADMIN_EMAIL: %s\n      INITIAL_ADMIN_PASSWORD: %s' \
      "$(yaml_q "${ADMIN_EMAIL,,}")" "$(yaml_q "$ADMIN_PASSWORD")")
  fi
  mkdir -p "$NPM_DIR/data" "$NPM_DIR/letsencrypt"
  cat >"$NPM_DIR/compose.yaml" <<EOF
services:
  npm:
    image: ${NPM_IMAGE}
    container_name: npm
    restart: unless-stopped
${env_block}
    ports:
      - "80:80"
      - "443:443"
      - "127.0.0.1:81:81"
    volumes:
      - ./data:/data
      - ./letsencrypt:/etc/letsencrypt
    networks:
      - proxy-net
      - nextcloud-aio
networks:
  proxy-net:
    external: true
  nextcloud-aio:
    external: true
EOF
  chmod 600 "$NPM_DIR/compose.yaml"
}

NPM_TOKEN=""

# npm_wait [soft] — в режиме soft при таймауте возвращает 1 вместо выхода
npm_wait() {
  local i
  for i in $(seq 1 90); do
    if curl -fsS -m 3 "$NPM_API/" >/dev/null 2>&1; then return 0; fi
    sleep 2
  done
  [[ "${1:-}" == "soft" ]] && return 1
  die "Nginx Proxy Manager не ответил за 3 минуты: docker logs npm"
}

npm_login() {
  local email="$1" pass="$2" resp
  resp=$(jq -n --arg i "$email" --arg s "$pass" '{identity:$i,secret:$s}' \
    | curl -sS -m 20 -H 'Content-Type: application/json' --data @- "$NPM_API/tokens" 2>/dev/null || true)
  NPM_TOKEN=$(jq -r '.token // empty' <<<"$resp" 2>/dev/null || true)
  [[ -n "$NPM_TOKEN" ]]
}

# npm_api МЕТОД путь [JSON] — токен передаётся через stdin, чтобы не светиться в ps
npm_api() {
  local method="$1" path="$2" body="${3:-}" args=()
  args=(-sS -m 240 -X "$method" -H 'Content-Type: application/json')
  if [[ -n "$body" ]]; then args+=(--data "$body"); fi
  printf 'header = "Authorization: Bearer %s"\n' "$NPM_TOKEN" | curl -K - "${args[@]}" "$NPM_API$path"
}

# Почему js-mail не вошёл в NPM — одной строкой для ошибок (бот, CLI)
npm_auth_hint() {
  if ! container_running npm; then echo "контейнер NPM не запущен (js-mail health)"; return; fi
  echo "js-mail не может войти в Nginx Proxy Manager под $ADMIN_EMAIL — пароль или email меняли в веб-интерфейсе NPM или при повторной установке. Выполните на сервере: sudo js-mail npm-login"
}

# js-mail npm-login — запомнить текущие email и пароль администратора NPM (если их сменили в NPM)
do_npm_login() {
  local e p
  container_running npm || die "Контейнер NPM не запущен."
  if npm_authenticate; then ok "js-mail входит в NPM под $ADMIN_EMAIL — менять ничего не нужно."; return 0; fi
  has_tty || die "Нужен терминал: sudo js-mail npm-login"
  warn "js-mail не может войти в Nginx Proxy Manager под $ADMIN_EMAIL."
  note "Введите email и пароль, с которыми вы входите в веб-интерфейс NPM (https://$NPM_DOMAIN)."
  ask e "Email администратора NPM" "$ADMIN_EMAIL"
  read -r -s -p "Пароль NPM: " p </dev/tty || die "Ввод прерван."
  printf '\n' >/dev/tty
  npm_login "${e,,}" "$p" || die "NPM не принял этот email и пароль — проверьте и повторите."
  ADMIN_EMAIL="$e"; ADMIN_PASSWORD="$p"
  save_cluster
  ok "Готово: js-mail снова управляет NPM. Пароль показан в «js-mail info»."
}

ADMIN_PASSWORD_PREV=""
npm_authenticate() {
  local uid
  if npm_login "${ADMIN_EMAIL,,}" "$ADMIN_PASSWORD"; then return 0; fi
  # Пароль сменили при повторной установке: входим прежним и меняем его в NPM
  if [[ -n "$ADMIN_PASSWORD_PREV" && "$ADMIN_PASSWORD_PREV" != "$ADMIN_PASSWORD" ]] && npm_login "${ADMIN_EMAIL,,}" "$ADMIN_PASSWORD_PREV"; then
    log "NPM: меняю пароль администратора на новый."
    uid=$(npm_api GET /users/me 2>/dev/null | jq -r '.id // 1' 2>/dev/null) || uid=1
    [[ "$uid" =~ ^[0-9]+$ ]] || uid=1
    npm_api PUT "/users/$uid/auth" "$(jq -n --arg c "$ADMIN_PASSWORD_PREV" --arg n "$ADMIN_PASSWORD" \
      '{type:"password",current:$c,secret:$n}')" >/dev/null 2>&1 || true
    if npm_login "${ADMIN_EMAIL,,}" "$ADMIN_PASSWORD"; then ADMIN_PASSWORD_PREV=""; return 0; fi
    # NPM не сменил пароль — оставляем прежний, чтобы js-mail не потерял доступ
    warn "NPM не принял новый пароль — js-mail продолжит входить прежним."
    ADMIN_PASSWORD="$ADMIN_PASSWORD_PREV"; ADMIN_PASSWORD_PREV=""
    save_cluster
    npm_login "${ADMIN_EMAIL,,}" "$ADMIN_PASSWORD" && return 0
  fi
  # Старые версии NPM создавали учётную запись admin@example.com / changeme
  if npm_login "admin@example.com" "changeme"; then
    log "NPM: меняю стандартные email и пароль."
    npm_api PUT /users/1 "$(jq -n --arg e "${ADMIN_EMAIL,,}" \
      '{email:$e,name:"Administrator",nickname:"Admin",is_disabled:false,roles:["admin"]}')" >/dev/null
    npm_api PUT /users/1/auth "$(jq -n --arg n "$ADMIN_PASSWORD" \
      '{type:"password",current:"changeme",secret:$n}')" >/dev/null
    npm_login "${ADMIN_EMAIL,,}" "$ADMIN_PASSWORD" && return 0
  fi
  return 1
}

# --- DNS-запросы ---------------------------------------------------------------
# Публичные DNS бывают недоступны с сервера (провайдер режет порт 53 или теряет пакеты),
# поэтому запрос идёт к первому ответившему: 1.1.1.1, 8.8.8.8, 77.88.8.8, затем системный.
# Таймаут никогда не считается «записи нет».
DNS_SERVERS="${DNS_SERVERS:-1.1.1.1 8.8.8.8 77.88.8.8}"
DNS_LIVE=""

# Выбирает работающий DNS-сервер (вызывать не в подоболочке, чтобы выбор запомнился)
dns_init() {
  local s
  [[ -z "$DNS_LIVE" ]] || return 0
  # Спрашиваем всех сразу и берём первого ответившего: недоступный сервер не задерживает остальных
  s=""
  read -r s < <(exec 7>&-; for s in $DNS_SERVERS; do
    { dig +short +time=2 +tries=2 NS . "@$s" >/dev/null 2>&1 && echo "$s" 2>/dev/null; } &
  done; wait) || true
  DNS_LIVE="${s:-system}"
}

# dnsq аргументы_dig... — ответ без служебных строк; код 1, если не ответил ни один сервер
# Задана папка DNS_MEMO — готовый ответ берётся оттуда (см. dns_prefetch)
DNS_MEMO=""
dnsq() {
  local s out k="" seen=" "
  if [[ -n "$DNS_MEMO" ]]; then
    k="$*"; k="$DNS_MEMO/${k//[^A-Za-z0-9._+-]/_}"
    if [[ -f "$k" ]]; then cat "$k"; return 0; fi
    [[ ! -f "$k.x" ]] || return 1
  fi
  for s in $DNS_LIVE $DNS_SERVERS system; do
    [[ "$seen" != *" $s "* ]] || continue
    seen+="$s "
    if [[ "$s" == "system" ]]; then
      out=$(dig +time=2 +tries=1 "$@" 2>/dev/null) || continue
    else
      out=$(dig +time=2 +tries=1 "$@" "@$s" 2>/dev/null) || continue
    fi
    out=$(grep -v '^;' <<<"$out" | sed '/^[[:space:]]*$/d' || true)
    [[ -z "$k" ]] || printf '%s' "${out:+$out$'\n'}" >"$k" 2>/dev/null || true
    [[ -z "$out" ]] || printf '%s\n' "$out"
    return 0
  done
  [[ -z "$k" ]] || : >"$k.x" 2>/dev/null || true
  return 1
}
# Все запросы экрана — одновременно (по 12), ответы — в DNS_MEMO: дальше dnsq отвечает из неё.
# На входе строки «аргументы dig», повторы пропускаются
dns_prefetch() {
  [[ -n "$DNS_MEMO" ]] || return 0
  ( exec 7>&- </dev/null
    n=0
    for l in "$@"; do
      read -r -a A <<<"$l"
      dnsq "${A[@]}" >/dev/null 2>&1 &
      n=$(( n + 1 )); (( n % 12 )) || wait
    done
    wait ) || true
}

domain_points_here() {
  local d="$1" ips
  if [[ "${FORCE_SSL:-0}" == "1" ]]; then return 0; fi
  dns_init
  ips=$(dnsq +short A "$d" || true)
  grep -qxF "$(public_ip)" <<<"$ips"
}

# npm_ensure_host домен хост порт advanced_config [optional]
# optional — запись DNS необязательная: если её нет, без предупреждения
npm_ensure_host() {
  local domain="$1" fhost="$2" fport="$3" adv="$4" optional="${5:-}"
  local hosts id cert_id resp certs payload
  payload=$(jq -n --arg d "$domain" --arg h "$fhost" --argjson p "$fport" --arg a "$adv" \
    '{domain_names:[$d],forward_scheme:"http",forward_host:$h,forward_port:$p,
      allow_websocket_upgrade:true,block_exploits:false,advanced_config:$a}')

  hosts=$(npm_api GET /nginx/proxy-hosts)
  id=$(jq -r --arg d "$domain" '[.[] | select(.domain_names | index($d))][0].id // empty' <<<"$hosts")
  if [[ -z "$id" ]]; then
    resp=$(npm_api POST /nginx/proxy-hosts "$payload")
    id=$(jq -r '.id // empty' <<<"$resp")
    [[ -n "$id" ]] || { warn "NPM: не удалось создать прокси-хост $domain: $resp"; return 0; }
    [[ -n "$optional" ]] || ok "NPM: прокси-хост $domain -> $fhost:$fport"
  else
    [[ -n "$optional" ]] || ok "NPM: прокси-хост $domain уже есть."
  fi

  cert_id=$(jq -r --arg d "$domain" '[.[] | select(.domain_names | index($d))][0].certificate_id // 0' <<<"$hosts")
  if [[ "${cert_id:-0}" != "0" ]]; then npm_hsts_host "$hosts" "$domain"; return 0; fi

  certs=$(npm_api GET /nginx/certificates)
  cert_id=$(jq -r --arg d "$domain" \
    '[.[] | select(.provider=="letsencrypt" and (.domain_names | index($d)))][0].id // empty' <<<"$certs")
  if [[ -z "$cert_id" ]]; then
    if ! domain_points_here "$domain"; then
      if [[ -n "$optional" ]]; then
        log "Автонастройка: $domain появится после добавления DNS-записи (js-mail info)."
      else
        warn "SSL для $domain пропущен: A-запись не указывает на $(public_ip). После настройки DNS повторите «js-mail install»."
      fi
      return 0
    fi
    log "Выпуск сертификата Let's Encrypt для $domain..."
    resp=$(npm_api POST /nginx/certificates "$(jq -n --arg d "$domain" \
      '{provider:"letsencrypt",domain_names:[$d],meta:{dns_challenge:false}}')" || true)
    cert_id=$(jq -r '.id // empty' <<<"$resp" 2>/dev/null || true)
    if [[ -z "$cert_id" ]]; then
      warn "Не удалось выпустить SSL для $domain: $(jq -r '.error.message // .' <<<"$resp" 2>/dev/null | tail -n 3 || true)"
      return 0
    fi
  fi
  resp=$(npm_api PUT "/nginx/proxy-hosts/$id" "$(jq --argjson c "$cert_id" \
    '. + {certificate_id:$c,ssl_forced:true,http2_support:true,hsts_enabled:true,hsts_subdomains:false}' <<<"$payload")")
  if [[ -n "$(jq -r '.id // empty' <<<"$resp" 2>/dev/null || true)" ]]; then
    ok "SSL для $domain подключён."
  else
    warn "NPM: не удалось подключить сертификат к $domain: $resp"
  fi
}

# HSTS: браузер ходит на хосты JS Mail только по HTTPS (без поддоменов — чужие сайты не трогаем)
npm_hsts_host() { # СПИСОК_ХОСТОВ ДОМЕН
  local id
  id=$(jq -r --arg d "$2" '[.[] | select((.domain_names | index($d)) and (.certificate_id // 0) != 0 and (.hsts_enabled | not))][0].id // empty' <<<"$1" 2>/dev/null)
  [[ -n "$id" ]] || return 0
  npm_api PUT "/nginx/proxy-hosts/$id" '{"hsts_enabled":true,"hsts_subdomains":false}' >/dev/null 2>&1 && log "NPM: HSTS для $2 включён." || true
}
npm_hsts_all() {
  container_running npm && npm_authenticate >/dev/null 2>&1 || return 0
  local hosts d h
  hosts=$(npm_api GET /nginx/proxy-hosts 2>/dev/null) || return 0
  for d in "$MAIL_HOSTNAME" "$NPM_DOMAIN" "${NC_DOMAIN:-}"; do [[ -z "$d" ]] || npm_hsts_host "$hosts" "$d"; done
  while read -r d; do
    [[ -z "$d" ]] || for h in mta-sts autoconfig autodiscover ua-auto-config; do npm_hsts_host "$hosts" "$h.$d"; done
  done < <(mail_domains 2>/dev/null)
}
setup_npm() {
  step "Nginx Proxy Manager"
  local first=0
  if [[ ! -f "$NPM_DIR/data/database.sqlite" ]]; then first=1; fi
  write_npm_compose "$first"
  compose "$NPM_DIR" up -d
  npm_wait
  if ! npm_authenticate; then
    warn "$(npm_auth_hint). Прокси-хосты не настраиваются."
    write_npm_compose 0
    return 0
  fi
  if [[ $first -eq 1 ]]; then
    # Убираем пароль из compose.yaml и из логов контейнера
    write_npm_compose 0
    compose "$NPM_DIR" up -d --force-recreate
    npm_wait
    npm_authenticate || die "NPM: не удалось повторно войти."
  fi

  npm_webmail_host
  npm_ensure_host "$MAIL_HOSTNAME" stalwart-mail 8080 ""
  npm_ensure_host "$NPM_DOMAIN" npm 81 ""

  local d
  while read -r d; do npm_mail_domain_hosts "$d"; done < <(mail_domains)
  for d in $REMOVED_DOMAINS; do npm_cleanup_domain "$d"; done
  REMOVED_DOMAINS=""
}

# Автонастройка почтовых программ (Thunderbird, Outlook) и политика MTA-STS:
# Stalwart сам отдаёт эти файлы, нужны только HTTPS-хосты
npm_mail_domain_hosts() {
  local h
  for h in mta-sts autoconfig autodiscover ua-auto-config; do
    npm_ensure_host "$h.$1" stalwart-mail 8080 "" optional
  done
}

# Удаляет прокси-хосты js-mail для домена, который больше не используется
# (только те, что ведут в контейнеры js-mail; чужие хосты не трогаем)
npm_cleanup_domain() {
  local old="$1" hosts id name
  [[ -n "$old" && -n "${NPM_TOKEN:-}" ]] || return 0
  hosts=$(npm_api GET /nginx/proxy-hosts 2>/dev/null) || return 0
  while IFS=$'\t' read -r id name; do
    [[ -n "$id" ]] || continue
    npm_api DELETE "/nginx/proxy-hosts/$id" >/dev/null 2>&1 \
      && ok "NPM: удалён прокси-хост старого домена $name" \
      || warn "NPM: не удалось удалить прокси-хост $name"
  done < <(jq -r --arg o "$old" --arg k " $NC_DOMAIN $MAIL_HOSTNAME $NPM_DOMAIN " '.[]
      | select(.forward_host == "stalwart-mail" or .forward_host == "nextcloud-aio-apache" or .forward_host == "js-mail-roundcube" or .forward_host == "npm")
      | select(any(.domain_names[]; . == $o or endswith("." + $o)))
      | select(all(.domain_names[]; . as $n | ($k | contains(" " + $n + " ")) | not))
      | [.id, (.domain_names | join(","))] | @tsv' <<<"$hosts" 2>/dev/null || true)
}

