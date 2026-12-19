# ============================================================================
# Docker и UFW
# ============================================================================
# DNS для контейнеров. Docker запоминает DNS из /etc/resolv.conf в момент запуска контейнера.
# Если при загрузке Docker стартовал раньше, чем DHCP выдал DNS (интерфейс «allow-hotplug»
# не задерживает загрузку), контейнеры получают 127.0.0.1, где никто не отвечает, — почта
# не находит серверы получателей («DNS resolution error … Server Failure»), пока контейнер
# не перезапустят. Поэтому Docker ждёт DNS при загрузке, а проверка здоровья лечит застрявшие.
host_dns_ready() { awk '$1 == "nameserver" && $2 !~ /^(127\.0\.0\.1|::1)$/ { f = 1 } END { exit !f }' /etc/resolv.conf 2>/dev/null; }

docker_dns_guard() {
  local sc=/usr/local/sbin/js-mail-wait-dns dd=/etc/systemd/system/docker.service.d new
  new=$(cat <<'EOF'
#!/bin/sh
# js-mail: Docker ждёт DNS от DHCP (до 90 с), иначе контейнеры останутся без DNS до перезапуска
i=0
while [ $i -lt 90 ]; do
  awk '$1 == "nameserver" && $2 !~ /^(127\.0\.0\.1|::1)$/ { f = 1 } END { exit !f }' /etc/resolv.conf 2>/dev/null && exit 0
  sleep 1; i=$((i + 1))
done
echo "js-mail: DNS за 90 с не появился, Docker запускается без него" >&2
exit 0
EOF
)
  [[ "$(cat "$sc" 2>/dev/null)" == "$new" ]] || { printf '%s\n' "$new" >"$sc"; chmod 755 "$sc"; }
  mkdir -p "$dd"
  new=$'[Unit]\nAfter=network-online.target\n\n[Service]\nExecStartPre=-'"$sc"
  if [[ "$(cat "$dd/js-mail-dns.conf" 2>/dev/null)" != "$new" ]]; then
    printf '%s\n' "$new" >"$dd/js-mail-dns.conf"
    systemctl daemon-reload >/dev/null 2>&1 || true
  fi
}

# Работающие контейнеры, у которых DNS застрял на 127.0.0.1 / ::1 (а у сервера DNS уже есть)
docker_dns_stale() {
  host_dns_ready || return 0
  local c f
  for c in $(docker ps --format '{{.Names}}' 2>/dev/null); do
    f=$(docker inspect -f '{{.ResolvConfPath}}' "$c" 2>/dev/null) || continue
    [[ -r "$f" ]] && grep -q '^nameserver 127\.0\.0\.11' "$f" || continue
    grep -qE '^# ExtServers: \[host\((127\.0\.0\.1|::1)\)( host\((127\.0\.0\.1|::1)\))*\]' "$f" && echo "$c"
  done
}

# Перезапускает контейнеры с застрявшим DNS; печатает имена перезапущенных.
# Письма, которые копились в очереди, пока DNS не работал, отправляются сразу, а не через сутки.
docker_dns_fix() {
  local c out=()
  for c in $(docker_dns_stale); do
    docker restart -t 30 "$c" >/dev/null 2>&1 && out+=("$c")
  done
  if (( ${#out[@]} )); then
    [[ " ${out[*]} " != *" stalwart-mail "* ]] || sleep 10
    st_queue_retry >/dev/null 2>&1 || true
    echo "${out[*]}"
  fi
  return 0
}

# Повторить отправку всей очереди сейчас; печатает, сколько писем. Stalwart после неудач
# откладывает повтор всё дальше (до суток и больше) — после починки сети ждать незачем.
st_queue_retry() {
  local id n=0 now
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  for id in $(st_cli query queuedmessage --fields id --json 2>/dev/null | jq -r '.id // empty' 2>/dev/null); do
    [[ "$id" =~ ^[A-Za-z0-9]+$ ]] || continue
    st_cli update queuedmessage "$id" --field "nextRetry=$now" >/dev/null 2>&1 && n=$(( n + 1 ))
  done
  echo "$n"
}
# Сколько писем в очереди ждут из-за ошибки DNS
st_queue_dns_stuck() {
  st_cli query queuedmessage --fields id,recipients --json 2>/dev/null \
    | jq -r 'select([.recipients[]?.status.errorType // ""] | index("dnsError")) | .id' 2>/dev/null | grep -c . || true
}

setup_docker() {
  step "Docker Engine и Compose V2"
  local daemon=/etc/docker/daemon.json changed=0 tmp
  mkdir -p /etc/docker
  if [[ ! -s "$daemon" ]]; then
    printf '%s\n' '{' '  "log-driver": "json-file",' '  "log-opts": { "max-size": "10m", "max-file": "3" }' '}' >"$daemon"
    changed=1
  elif ! jq -e 'has("log-driver")' "$daemon" >/dev/null 2>&1; then
    tmp=$(mktemp)
    jq '. + {"log-driver":"json-file","log-opts":{"max-size":"10m","max-file":"3"}}' "$daemon" >"$tmp" \
      || die "$daemon повреждён — исправьте JSON."
    cat "$tmp" >"$daemon"
    rm -f "$tmp"
    changed=1
  fi
  chmod 644 "$daemon"

  if ! command -v docker >/dev/null || ! docker compose version >/dev/null 2>&1; then
    # Официальный репозиторий Docker для Debian
    install -m 755 -d /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
    chmod a+r /etc/apt/keyrings/docker.asc
    cat >/etc/apt/sources.list.d/docker.sources <<EOF
Types: deb
URIs: https://download.docker.com/linux/debian
Suites: $(. /etc/os-release && echo "$VERSION_CODENAME")
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
    chmod 644 /etc/apt/sources.list.d/docker.sources
    apt-get update
    apt_install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    changed=0
  fi
  systemctl enable docker >/dev/null 2>&1 || true
  docker_dns_guard
  if [[ $changed -eq 1 ]]; then systemctl restart docker; else systemctl start docker; fi
  docker info >/dev/null 2>&1 || die "Docker не запустился: journalctl -u docker"
}

setup_firewall() {
  step "UFW"
  local p
  for p in $(ssh_ports) 22 $(public_tcp_ports); do
    ufw allow "${p}/tcp" >/dev/null || warn "ufw: не удалось открыть порт $p"
  done
  for p in $(public_udp_ports); do
    ufw allow "${p}/udp" >/dev/null || warn "ufw: не удалось открыть порт $p/udp"
  done
  ufw --force enable >/dev/null || warn "Не удалось включить ufw."
  setup_docker_firewall
}

# Docker публикует порты в обход UFW. Цепочка JS-MAIL-DOCKER в DOCKER-USER
# пропускает к контейнерам снаружи только нужные порты; systemd-юнит
# восстанавливает правила после перезапуска Docker и перезагрузки.
setup_docker_firewall() {
  step "Защита портов Docker"
  cat >"$FW_SCRIPT" <<EOF
#!/bin/sh
# Создано js-mail. Разрешает внешний доступ к контейнерам только на порты: TCP $(public_tcp_ports); UDP $(public_udp_ports)
set -e
CHAIN=JS-MAIL-DOCKER
if [ "\${1:-}" = "stop" ]; then
  iptables -D DOCKER-USER -j \$CHAIN 2>/dev/null || true
  iptables -F \$CHAIN 2>/dev/null || true
  iptables -X \$CHAIN 2>/dev/null || true
  exit 0
fi
iptables -N DOCKER-USER 2>/dev/null || true
iptables -N \$CHAIN 2>/dev/null || true
iptables -F \$CHAIN
iptables -A \$CHAIN -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN
for net in 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 127.0.0.0/8; do
  iptables -A \$CHAIN -s "\$net" -j RETURN
done
for port in $(public_tcp_ports); do
  iptables -A \$CHAIN -p tcp -m conntrack --ctorigdstport "\$port" --ctdir ORIGINAL -j RETURN
done
for port in $(public_udp_ports); do
  iptables -A \$CHAIN -p udp -m conntrack --ctorigdstport "\$port" --ctdir ORIGINAL -j RETURN
done
iptables -A \$CHAIN -o docker0 -j DROP
iptables -A \$CHAIN -o br-+ -j DROP
iptables -C DOCKER-USER -j \$CHAIN 2>/dev/null || iptables -I DOCKER-USER 1 -j \$CHAIN
EOF
  chmod 755 "$FW_SCRIPT"
  cat >"$FW_UNIT" <<EOF
[Unit]
Description=js-mail: firewall rules for Docker published ports
After=docker.service
PartOf=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=$FW_SCRIPT
ExecStop=$FW_SCRIPT stop

[Install]
WantedBy=docker.service
EOF
  chmod 644 "$FW_UNIT"
  systemctl daemon-reload
  systemctl enable js-mail-docker-fw.service >/dev/null 2>&1 || true
  if systemctl restart js-mail-docker-fw.service; then
    local tcp
    tcp=$(public_tcp_ports)
    local udp; udp=$(public_udp_ports)
    ok "Снаружи к контейнерам открыты только порты: TCP ${tcp// /, }${udp:+; UDP ${udp// /, }}."
  else
    warn "Не удалось применить правила для портов Docker: journalctl -u js-mail-docker-fw"
  fi
}

docker_firewall_active() {
  iptables -C DOCKER-USER -j JS-MAIL-DOCKER >/dev/null 2>&1
}

ensure_networks() {
  local n
  for n in proxy-net nextcloud-aio; do
    docker network inspect "$n" >/dev/null 2>&1 || docker network create "$n" >/dev/null
  done
}

check_ports_free() {
  local p busy
  for p in 80 443 25 465 587 993; do
    busy=$(ss -H -ltnp "sport = :$p" 2>/dev/null | grep -v docker-proxy || true)
    [[ -z "$busy" ]] || die "Порт $p занят другой программой: $busy"
  done
}

