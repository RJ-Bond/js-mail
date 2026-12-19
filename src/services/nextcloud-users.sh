# ---- Nextcloud: пользователи, место, пароли, обновления приложений --------------
# nc_user_rows — uid, имя, email, включён, последний вход (разделитель \x1f: пустые поля не теряются)
nc_user_rows() {
  nc_occ user:list --info --output=json 2>/dev/null | jq -r 'to_entries[] | [.key, (.value.display_name // .key),
      (.value.email // ""), (if .value.enabled == false then "off" else "on" end), ((.value.last_seen // "")[0:10])] | join("\u001f")' 2>/dev/null
}
# nc_user_used UID — занято, байт
nc_user_used() { nc_occ user:info "$1" --output=json 2>/dev/null | jq -r '.storage.used // 0' 2>/dev/null; }
nc_app_updates() { nc_occ app:update --showonly 2>/dev/null | grep -v -e 'up-to-date' -e '^$' || true; }

nc_need() {
  container_running nextcloud-aio-nextcloud && nc_ready || die "Nextcloud не запущен (или ещё не установлен в мастере AIO)."
}

do_nextcloud() (
  local sub="${1:-status}" u p v w l out
  shift || true
  nc_need
  case "$sub" in
    status|users)
      hdr "☁️  NEXTCLOUD"
      v=$(nc_occ status --output=json 2>/dev/null | jq -r '.versionstring // "?"')
      kv "🏷️ " "Версия" "$v$(nc_occ status --output=json 2>/dev/null | jq -r 'if .maintenance then " · режим обслуживания!" else "" end')"
      out=$(nc_app_updates)
      kv "🧩" "Приложения" "$( [[ -n "$out" ]] && echo "есть обновления: $(wc -l <<<"$out") — js-mail nextcloud apps update" || echo "обновлены")"
      printf '\n'
      while IFS=$'\x1f' read -r u p v w l; do
        [[ -n "$u" ]] || continue
        printf '   %s %s%s%s  %s  %s%s\n' "$( [[ $w == on ]] && echo "👤" || echo "⛔")" "$C_V" "$u" "$C_0" "$p" \
          "${C_D}занято $(human_bytes "$(nc_user_used "$u")"), вход: ${l:-никогда}" "$C_0"
      done < <(nc_user_rows)
      note "Пароль: js-mail nextcloud passwd <пользователь> · отключить: js-mail nextcloud disable <пользователь>" ;;
    passwd)
      u="${1:-}"; [[ -n "$u" ]] || { has_tty || die "Использование: js-mail nextcloud passwd <пользователь>"; ask u "Пользователь Nextcloud"; }
      nc_occ user:info "$u" >/dev/null 2>&1 || die "Пользователя $u в Nextcloud нет."
      p="${NC_PASSWORD:-}"
      if [[ -z "$p" ]] && has_tty; then ask p "Новый пароль (Enter — сгенерировать)" ""; fi
      [[ -n "$p" ]] || p=$(gen_password)
      out=$(nc_occ_pass "$p" user:resetpassword --password-from-env "$u" 2>&1) || die "Nextcloud не сменил пароль: $(tail -n 2 <<<"$out" | tr '\n' ' ')"
      ok "Пароль пользователя $u в Nextcloud изменён."
      kv "🔐" "Пароль" "$p"
      [[ "$u" != *@* ]] || note "Пароль почтового ящика $u не меняется: js-mail mailbox passwd $u" ;;
    disable|enable)
      u="${1:-}"; [[ -n "$u" ]] || { has_tty || die "Использование: js-mail nextcloud $sub <пользователь>"; ask u "Пользователь Nextcloud"; }
      nc_occ "user:$sub" "$u" >/dev/null 2>&1 || die "Nextcloud не выполнил user:$sub $u."
      if [[ "$sub" == disable ]]; then ok "Пользователь $u отключён: войти в Nextcloud нельзя, файлы сохранены."; else ok "Пользователь $u включён."; fi ;;
    apps)
      if [[ "${1:-}" == "update" ]]; then
        out=$(nc_occ app:update --all 2>&1) || die "Обновление приложений не удалось: $(tail -n 3 <<<"$out" | tr '\n' ' ')"
        ok "Приложения Nextcloud обновлены."
        grep -i 'updated' <<<"$out" | sed 's/^/   /' || true
      else
        out=$(nc_app_updates)
        if [[ -n "$out" ]]; then sed 's/^/   /' <<<"$out"; note "Обновить: js-mail nextcloud apps update"
        else ok "Все приложения Nextcloud обновлены."; fi
      fi ;;
    *) die "Использование: js-mail nextcloud [status | passwd <пользователь> | disable|enable <пользователь> | apps [update]]" ;;
  esac
)

nextcloud_submenu() {
  local c
  SUBMENU_BACK=0
  printf '\n☁️  Nextcloud\n'
  printf '  1) 👥 Пользователи, место, версия\n  2) 🔐 Сменить пароль пользователю\n'
  printf '  3) ⛔ Отключить пользователя\n  4) ✅ Включить пользователя\n  5) 🧩 Обновить приложения\n'
  printf '  6) ✉️  Сменить на Roundcube — лёгкая веб-почта вместо облака\n  0) ↩️  Назад\n'
  read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
  case "$c" in
    1) run_action do_nextcloud status ;;
    2) run_action do_nextcloud passwd ;;
    3) run_action do_nextcloud disable ;;
    4) run_action do_nextcloud enable ;;
    5) run_action do_nextcloud apps update ;;
    6) run_action do_webmail roundcube ;;
    *) SUBMENU_BACK=1 ;;
  esac
}
# Пункт «Веб-почта», когда стоит Roundcube
roundcube_submenu() {
  local c
  SUBMENU_BACK=0
  printf '\n✉️  Веб-почта Roundcube\n'
  printf '  1) 📋 Состояние\n  2) ☁️  Сменить на Nextcloud — облако, файлы, календарь и почта\n  0) ↩️  Назад\n'
  read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
  case "$c" in
    1) run_action do_webmail status ;;
    2) run_action do_webmail nextcloud ;;
    *) SUBMENU_BACK=1 ;;
  esac
}

reports_submenu() {
  local c
  SUBMENU_BACK=0
  printf '\n📊 Сводки и отчёты\n'
  printf '  1) 📈 Сводка сейчас (и в MAX)\n  2) 📅 Отчёт за прошлый месяц\n  3) 📊 Отчёты DMARC за неделю\n  0) ↩️  Назад\n'
  read -r -p "Выбор: " c </dev/tty || { SUBMENU_BACK=1; return 0; }
  case "$c" in
    1) run_action do_report ;;
    2) run_action report_month ;;
    3) run_action do_dmarc 7 ;;
    *) SUBMENU_BACK=1 ;;
  esac
}

