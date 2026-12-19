# ============================================================================
# Nextcloud All-in-One
# ============================================================================
write_aio_compose() {
  mkdir -p "$AIO_DIR"
  cat >"$AIO_DIR/compose.yaml" <<EOF
name: nextcloud-aio
services:
  nextcloud-aio-mastercontainer:
    image: ${AIO_IMAGE}
    init: true
    restart: always
    container_name: nextcloud-aio-mastercontainer
    volumes:
      - nextcloud_aio_mastercontainer:/mnt/docker-aio-config
      - /var/run/docker.sock:/var/run/docker.sock:ro
    ports:
      - "8080:8080"
    environment:
      APACHE_PORT: "11000"
      APACHE_IP_BINDING: "${APACHE_IP_BINDING}"
      SKIP_DOMAIN_VALIDATION: "true"
    networks:
      - nextcloud-aio
volumes:
  nextcloud_aio_mastercontainer:
    name: nextcloud_aio_mastercontainer
networks:
  nextcloud-aio:
    external: true
EOF
  chmod 600 "$AIO_DIR/compose.yaml"
}

# Порт 11000 контейнера Apache, опубликованный на хосте ("0.0.0.0", "127.0.0.1" или пусто)
aio_apache_binding() {
  docker inspect nextcloud-aio-apache -f '{{range $p, $b := .HostConfig.PortBindings}}{{range $b}}{{.HostIP}} {{end}}{{end}}' 2>/dev/null \
    | awk '{print $1}' || true
}

setup_aio() {
  step "Nextcloud All-in-One"
  write_aio_compose
  compose "$AIO_DIR" up -d
  # Контейнеры Nextcloud создаёт сам AIO; привязка порта меняется только при их пересоздании
  local current
  current=$(aio_apache_binding)
  if aio_deployed && [[ -n "$current" && "${current:-0.0.0.0}" != "$APACHE_IP_BINDING" ]]; then
    log "Nextcloud: перевожу порт 11000 на $APACHE_IP_BINDING (контейнеры перезапустятся, около минуты)..."
    sleep 15
    if aio_script --env STOP_CONTAINERS=1 && aio_script --env STOP_CONTAINERS=0 --env START_CONTAINERS=1; then
      current=$(aio_apache_binding)
    fi
    if [[ "$current" == "$APACHE_IP_BINDING" ]]; then
      ok "Порт 11000 Nextcloud теперь доступен только с $APACHE_IP_BINDING."
    else
      warn "Порт 11000 всё ещё на ${current:-?}: в мастере AIO (https://$(public_ip):8080) нажмите «Stop containers», затем «Start containers»."
    fi
  fi
}

