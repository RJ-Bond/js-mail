# ============================================================================
# Память и виртуализация
# ============================================================================
check_memory() {
  local mem_mb
  mem_mb=$(awk '/^MemTotal:/{printf "%d", $2/1024}' /proc/meminfo)
  if wm_rc; then
    if (( mem_mb < 1500 )); then warn "RAM ${mem_mb} МБ. Для почты с Roundcube рекомендуется от 2 ГБ."; else ok "RAM ${mem_mb} МБ."; fi
  elif (( mem_mb < 3500 )); then
    warn "RAM ${mem_mb} МБ. Для почты и Nextcloud рекомендуется от 4 ГБ."
    warn "  Лёгкая веб-почта вместо Nextcloud: js-mail webmail roundcube"
    warn "  В мастере AIO отключите офисный пакет (Collabora/OnlyOffice), ClamAV, Fulltextsearch"
    warn "  и Talk Recording — каждый требует около 1 ГБ."
  else
    ok "RAM ${mem_mb} МБ."
  fi
}

# Виртуальная машина KVM (Proxmox и др.): агент для корректного выключения и показа IP
setup_guest_agent() {
  local virt dev=/dev/virtio-ports/org.qemu.guest_agent.0
  virt=$(systemd-detect-virt 2>/dev/null || true)
  [[ "$virt" == "kvm" || "$virt" == "qemu" ]] || return 0
  step "Гостевой агент QEMU ($virt)"
  # Без канала агента служба до 90 секунд ждёт устройство (и при установке пакета тоже),
  # поэтому без него ничего не ставим, а только подсказываем
  if [[ ! -e "$dev" ]]; then
    warn "В ВМ нет канала гостевого агента — пропускаю. Чтобы Proxmox видел IP и корректно выключал ВМ:"
    warn "  ВМ → Options → QEMU Guest Agent → Use QEMU Guest Agent, затем выключите и включите ВМ"
    warn "  и повторите «js-mail install» (или: apt install qemu-guest-agent)."
    return 0
  fi
  if ! dpkg -s qemu-guest-agent >/dev/null 2>&1; then
    timeout 300 apt-get install -y qemu-guest-agent >/dev/null 2>&1 || { warn "Не удалось установить qemu-guest-agent."; return 0; }
  fi
  if timeout 30 systemctl start qemu-guest-agent >/dev/null 2>&1; then
    ok "qemu-guest-agent работает."
  else
    warn "qemu-guest-agent не запустился: journalctl -u qemu-guest-agent"
  fi
}

