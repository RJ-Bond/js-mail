# ============================================================================
# Самоустановка: /opt/js-mail/install.sh и команда js-mail
# ============================================================================
# Адрес скрипта, привязанный к последнему коммиту: raw.githubusercontent.com кэширует
# файл по ветке до 5 минут, а ссылка на конкретный коммит всегда свежая.
# Если API GitHub недоступен или адрес не с GitHub — возвращает адрес как есть.
script_fresh_url() {
  local url="$GITHUB_REPO_URL" owner repo branch path sha
  if [[ "$url" =~ ^https://raw\.githubusercontent\.com/([^/]+)/([^/]+)/([^/]+)/(.+)$ ]]; then
    owner="${BASH_REMATCH[1]}"; repo="${BASH_REMATCH[2]}"; branch="${BASH_REMATCH[3]}"; path="${BASH_REMATCH[4]}"
    sha=$(curl -fsSL -m 10 -H 'Accept: application/vnd.github.sha' \
      "https://api.github.com/repos/$owner/$repo/commits/$branch" 2>/dev/null || true)
    if [[ "$sha" =~ ^[0-9a-f]{40}$ ]]; then
      printf 'https://raw.githubusercontent.com/%s/%s/%s/%s' "$owner" "$repo" "$sha" "$path"
      return 0
    fi
  fi
  printf '%s' "$url"
}

# Подпись install.sh: ФАЙЛ ФАЙЛ_ПОДПИСИ(base64) — 0, если подписан одним из наших ключей
script_sig_ok() {
  local d k rc=1
  d=$(mktemp -d) || return 1
  if base64 -d "$2" >"$d/sig" 2>/dev/null && [[ "$(stat -c %s "$d/sig" 2>/dev/null)" == 64 ]]; then
    for k in $SIGN_PUBS; do
      printf -- '-----BEGIN PUBLIC KEY-----\n%s\n-----END PUBLIC KEY-----\n' "$k" >"$d/pub"
      if openssl pkeyutl -verify -pubin -inkey "$d/pub" -rawin -in "$1" -sigfile "$d/sig" >/dev/null 2>&1; then rc=0; break; fi
    done
  fi
  rm -rf "${d:?}"
  return "$rc"
}
# Скачанный скрипт — от автора? Проверяется для основного репозитория; у форка своего ключа нет — только предупреждение
script_sig_check() { # ФАЙЛ АДРЕС
  local s rc=0
  if [[ "$GITHUB_REPO_URL" != "$DEFAULT_REPO_URL" ]]; then
    warn "Скрипт берётся из своего репозитория (GITHUB_REPO_URL) — подпись не проверяется."; return 0
  fi
  s=$(mktemp) || return 1
  if ! curl -fsSL -m 30 "$2.sig" -o "$s" 2>/dev/null; then
    err "У этой версии нет подписи — ставить её нельзя. Возможно, она ещё публикуется: повторите через несколько минут."; rc=1
  elif ! script_sig_ok "$1" "$s"; then
    err "Подпись не подошла: файл изменён не автором JS Mail. Установка остановлена, у вас работает прежняя версия."; rc=1
  fi
  rm -f "$s"
  return "$rc"
}

DL_URL=""
download_script() {
  local dest="$1" url
  [[ "$GITHUB_REPO_URL" != *"<USER>"* ]] \
    || { err "GITHUB_REPO_URL не настроен: замените <USER> на ник GitHub (в скрипте или в $CLUSTER_ENV)."; return 1; }
  url=$(script_fresh_url)
  DL_URL="$url"
  curl -fsSL -m 60 "$url" -o "$dest" || { err "Не удалось скачать $url"; return 1; }
  grep -q '^# JS-MAIL-SCRIPT' "$dest" || { err "Скачанный файл не похож на js-mail."; return 1; }
  script_sig_check "$dest" "$url" || return 1
  bash -n "$dest" || { err "Скачанный скрипт содержит синтаксические ошибки."; return 1; }
}

ensure_self_installed() {
  local src="${BASH_SOURCE[0]:-}" tmp
  mkdir -p "$BASE_DIR"
  chmod 750 "$BASE_DIR"
  if [[ -n "$src" && -f "$src" ]] && grep -q '^# JS-MAIL-SCRIPT' "$src" 2>/dev/null; then
    if [[ "$(readlink -f "$src")" != "$(readlink -f "$SELF_PATH" 2>/dev/null || true)" ]]; then
      # Старая копия (например, ~/install.sh) не должна откатывать установленную новую версию
      local inst_v
      inst_v=$(sed -n 's/^JS_VERSION="\([0-9][0-9.]*\)".*/\1/p' "$SELF_PATH" 2>/dev/null | head -n 1 || true)
      if [[ -n "$inst_v" ]] && version_gt "$inst_v" "$JS_VERSION"; then
        warn "Запущена старая копия скрипта: $src (версия $JS_VERSION). Установлена $inst_v — запускаю её."
        note "Старый файл можно удалить: rm $src   Дальше запускайте просто: sudo js-mail"
        exec "$SELF_PATH" "$@"
      fi
      install -m 755 "$src" "$SELF_PATH"
    fi
  elif [[ ! -f "$SELF_PATH" ]]; then
    # Запуск через "curl | bash": своего файла нет — скачиваем копию из репозитория
    command -v curl >/dev/null || die "Не найден curl."
    tmp=$(mktemp)
    if download_script "$tmp"; then
      install -m 755 "$tmp" "$SELF_PATH"
      rm -f "$tmp"
    else
      rm -f "$tmp"
      die "Не удалось сохранить копию скрипта. Скачайте его файлом: curl -fsSLo install.sh <URL> && sudo bash install.sh"
    fi
  fi
  ln -sfn "$SELF_PATH" "$LINK_PATH"
}

