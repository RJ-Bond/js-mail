# ============================================================================
# Данные JS Mail в $BASE_DIR: что где лежит, проверка формата, миграции между версиями
# ============================================================================
# Версия формата данных. Меняется, когда меняется формат файла: тогда добавляется data_mN,
# которая переводит старые данные в новый вид. Миграции идемпотентны и идут по порядку
# при js-mail post-update (то есть после каждого обновления), номер сохраняется в data-version.
DATA_VERSION=3
DATA_VER_FILE="$BASE_DIR/data-version"
# Реестр: ПЕРЕМЕННАЯ|формат|описание. Форматы: tsvN — строки с табуляцией, не меньше N колонок;
# json; env (КЛЮЧ=значение); log — журнал (проверяется только размер); dir — каталог
DATA_FILES=(
  "MU_FILE|tsv5|пользователи MAX и их ящики: uid, чат, адрес, имя, уведомления, время"
  "PROF_FILE|tsv1|профили ящиков: ДР, пол, пояс, запасной адрес, фото, дата создания"
  "INV_FILE|tsv6|приглашения: код, домены через пробел, осталось, до, создано, всего мест"
  "REG_REQ|tsv6|заявки на ящики"
  "PASS_TS|tsv2|когда менялся пароль ящика"
  "WEB_EPOCH|tsv2|«Выйти на сайте везде»: ящик, время"
  "WP_FILE|tsv1|настройки уведомлений о письмах"
  "BOT_PEOPLE|tsv2|люди в боте: uid, роль, имя"
  "BOT_LANG_FILE|tsv3|язык бота у пользователя: uid, чат, ru/en"
  "DOMQ_FILE|tsv3|квоты доменов: домен, размер нового ящика, лимит (ГБ)"
  "SEEN_FILE|tsv1|последние входы в ящики"
  "SIG_TPL|json|шаблоны подписи по доменам"
  "OS_UPD_CACHE|json|обновления Debian (кэш)"
  "NOTIFY_ENV|env|бот MAX, уведомления, мониторинг"
  "CLUSTER_ENV|env|домены, пароли служб"
  "BACKUP_ENV|env|S3 и ключ бэкапов (секреты)"
  "REG_ENV|env|регистрация ящиков"
  "SEND_LIMITS|tsv1|свой порог отправки ящиков (через пробел)"
  "ADM_LOG|log|журнал действий администратора"
  "TOTP_DIR|dir|второй фактор входа (секреты)"
  "STATS_DIR|dir|статистика почты"
)
# Секреты: только root
DATA_SECRET=(NOTIFY_ENV CLUSTER_ENV BACKUP_ENV HOOK_ENV DDNS_ENV RELAY_ENV PASS_TS MU_FILE PROF_FILE INV_FILE SIG_TPL WEB_EPOCH)

data_version() { local v; v=$(cat "$DATA_VER_FILE" 2>/dev/null); [[ "$v" =~ ^[0-9]+$ ]] && echo "$v" || echo 0; }

# 1: у приглашений шестая колонка — сколько мест было всего (для полосы «занято»)
data_m1() {
  [[ -s "$INV_FILE" ]] || return 0
  awk -F'\t' -v OFS='\t' 'NF == 5 { $6 = $3 } NF >= 1 { print }' "$INV_FILE" >"$INV_FILE.tmp" && mv -f "$INV_FILE.tmp" "$INV_FILE"
}
# 2: секреты — только root (старые версии создавали часть файлов с umask по умолчанию)
data_m2() {
  local v f
  for v in "${DATA_SECRET[@]}"; do f="${!v:-}"; [[ -n "$f" && -f "$f" ]] && chmod 600 "$f"; done
  [[ ! -d "$TOTP_DIR" ]] || { chmod 700 "$TOTP_DIR"; find "$TOTP_DIR" -type f -exec chmod 600 {} +; }
  return 0
}
# 3: журнал входов на сайт рос без предела — оставляем последние 20 000 строк
data_m3() {
  local f="$BASE_DIR/web-logins.log"
  [[ -f "$f" ]] && (( $(wc -l <"$f") > 20000 )) || return 0
  tail -n 20000 "$f" >"$f.tmp" && mv -f "$f.tmp" "$f" && chmod 600 "$f"
}
data_migrate() {
  local v i
  v=$(data_version)
  (( v < DATA_VERSION )) || return 0
  for (( i = v + 1; i <= DATA_VERSION; i++ )); do
    if "data_m$i"; then echo "$i" >"$DATA_VER_FILE"; log "Данные: миграция $i выполнена."
    else warn "Данные: миграция $i не прошла — повторится при следующем обновлении."; return 1; fi
  done
}
# Проверка: формат каждого файла из реестра. Печатает проблемы; код 1, если они есть
data_check() {
  local e v fmt desc f n bad=0 c
  for e in "${DATA_FILES[@]}"; do
    IFS='|' read -r v fmt desc <<<"$e"
    f="${!v:-}"; [[ -n "$f" && -e "$f" ]] || continue
    case "$fmt" in
      tsv*) n="${fmt#tsv}"
            c=$(awk -F'\t' -v n="$n" 'NF > 0 && NF < n { c++ } END { print c + 0 }' "$f" 2>/dev/null)
            (( c == 0 )) || { printf '%s: строк с неполными колонками — %s (%s)\n' "$f" "$c" "$desc"; bad=1; } ;;
      json) jq -e . "$f" >/dev/null 2>&1 || { printf '%s: повреждён JSON (%s)\n' "$f" "$desc"; bad=1; } ;;
      env)  c=$(grep -cvE '^([A-Z_][A-Z0-9_]*=.*|#.*|[[:space:]]*)$' "$f" 2>/dev/null || true)
            (( ${c:-0} == 0 )) || { printf '%s: непонятных строк — %s (%s)\n' "$f" "$c" "$desc"; bad=1; } ;;
      log)  (( $(stat -c %s "$f") < 52428800 )) || { printf '%s: больше 50 МБ (%s)\n' "$f" "$desc"; bad=1; } ;;
    esac
  done
  for v in "${DATA_SECRET[@]}"; do
    f="${!v:-}"; [[ -n "$f" && -f "$f" ]] || continue
    [[ "$(stat -c %a "$f")" == 600 ]] || { printf '%s: доступен не только root (права %s)\n' "$f" "$(stat -c %a "$f")"; bad=1; }
  done
  return "$bad"
}
do_data() (
  local out
  case "${1:-}" in
    ""|check)
      hdr "🗂  ДАННЫЕ JS MAIL"
      kv "📁" "Каталог" "$BASE_DIR"
      kv "🔢" "Версия формата" "$(data_version) (нужна $DATA_VERSION)"
      if out=$(data_check); then ok "Файлы в порядке."; else warn "Есть проблемы:"; sed 's/^/   • /' <<<"$out"; note "Исправить права и формат: js-mail data migrate"; return 1; fi ;;
    migrate)
      require_root
      [[ "${2:-}" == "--all" ]] && echo 0 >"$DATA_VER_FILE"
      data_migrate && data_m2 && ok "Данные приведены к версии $DATA_VERSION." ;;
    list)
      local e v fmt desc
      for e in "${DATA_FILES[@]}"; do IFS='|' read -r v fmt desc <<<"$e"; printf '  %-38s %-5s %s\n' "${!v:-?}" "$fmt" "$desc"; done ;;
    *) die "Использование: js-mail data [check] | list | migrate [--all]" ;;
  esac
)
