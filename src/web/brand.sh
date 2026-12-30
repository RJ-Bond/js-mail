# ---- Свой бренд: название почты, логотип и цвет -----------------------------------
# $HOOK_DIR/app/brand/brand.json: {name, acc, v, logo} и картинки PNG, которые готовит браузер администратора:
#   logo.png (192, прозрачный) — шапка, вход, меню; icon-192/512/mask/apple.png — значок приложения.
# Приёмник (hook.js) подставляет их прямо в страницу, описание приложения и уведомления: старое имя не мелькает.
BRAND_DIR="$BASE_DIR/hook/app/brand"
BRAND_ACC=" violet blue teal green amber orange red pink indigo graphite "
BRAND_PICS="logo icon-192 icon-512 icon-mask icon-apple"
brand_get() { # ПОЛЕ → значение или пусто
  [[ -s "$BRAND_DIR/brand.json" ]] || return 0
  jq -r --arg k "$1" '.[$k] // "" | tostring' "$BRAND_DIR/brand.json" 2>/dev/null || true
}
# Название для писем и второго фактора; не задано — $1
brand_name() { local n; n=$(brand_get name); printf '%s' "${n:-$1}"; }
brand_logo_on() { [[ -s "$BRAND_DIR/logo.png" && "$(brand_get logo)" == true ]]; }
# Название: одна строка до 30 знаков без угловых скобок, кавычек и управляющих символов
brand_name_clean() { jq -rn --arg n "$1" '$n | gsub("[\\p{Cc}\\p{Cf}<>\"\\\\]"; " ") | gsub("\\s+"; " ") | sub("^ "; "") | sub(" $"; "") | .[0:30] | sub(" $"; "")'; }
# Веб-почта Roundcube показывает то же название
brand_apply() {
  if wm_rc && [[ -f "$RC_DIR/config/js-mail.php" ]]; then rc_write_config >/dev/null 2>&1 || true; fi
}
# Картинка, загруженная браузером (hook/up), → проверенный PNG в папке $3. Ошибка — текстом и код 1
brand_pic_take() { # ВЛАДЕЛЕЦ ФАЙЛ ПАПКА ИМЯ
  local f="$HOOK_DIR/up/$2" h w want
  [[ "$2" =~ ^[a-f0-9]{32}$ && -s "$f" && -r "$f.meta" && "$(jq -r '.o // ""' "$f.meta" 2>/dev/null)" == "$1" ]] || { echo "Логотип не загрузился — выберите его ещё раз"; return 1; }
  # Первые 24 байта PNG: подпись, IHDR, ширина и высота
  h=$(head -c 24 "$f" | od -An -v -tx1 | tr -d ' \n')
  if [[ "${h:0:32}" != 89504e470d0a1a0a0000000d49484452 ]] || (( $(stat -c %s "$f") > 1048576 )); then echo "Логотип — картинка PNG до 1 МБ"; return 1; fi
  w=$(( 16#${h:32:8} )); want=512
  case "$4" in logo|icon-192) want=192 ;; icon-apple) want=180 ;; esac
  (( w == want && 16#${h:40:8} == want )) || { echo "У картинки неверный размер — выберите логотип ещё раз"; return 1; }
  mv -f "$f" "$3/$4.png" && chmod 644 "$3/$4.png" || { echo "Не удалось сохранить логотип"; return 1; }
  rm -f "$f.meta"
}
brand_json() { # СООБЩЕНИЕ → ответ панели
  local b
  b=$(jq -c . "$BRAND_DIR/brand.json" 2>/dev/null) || b=null
  jq -cn --argjson b "${b:-null}" --arg m "$1" --arg d "${MAIL_DOMAIN:-}" --arg h "$MAIL_HOSTNAME" --arg w "$(wm_rc && echo rc || echo nc)" \
    '{brand: $b, dom: $d, host: $h, wm: $w} + (if $m != "" then {ok: true, message: $m} else {} end)'
}
# Панель: {op: get} | {op: set, name, acc, logo: keep|""|{logo, icon-192, …: файлы из hook/up}} | {op: reset}
web_brand() { # АРГУМЕНТЫ ВЛАДЕЛЕЦ
  local op n a lt t p x has=false bad
  op=$(jq -r '.op // "get"' <<<"$1")
  case "$op" in
    get) brand_json "" ;;
    reset) rm -rf "$BRAND_DIR"; brand_apply; brand_json "Вернули обычный вид" ;;
    set)
      n=$(brand_name_clean "$(jq -r '.name // "" | tostring' <<<"$1")")
      a=$(jq -r '.acc // "" | tostring' <<<"$1"); [[ -n "$a" && "$BRAND_ACC" == *" $a "* ]] || a=""
      lt=$(jq -r '.logo | type' <<<"$1")
      mkdir -p "$HOOK_DIR/app"; t=$(mktemp -d "$HOOK_DIR/app/.brand.XXXXXX") || { werr "Не удалось сохранить"; return; }
      if [[ "$lt" == object ]]; then
        for p in $BRAND_PICS; do
          x=$(jq -r --arg p "$p" '.logo[$p] // "" | tostring' <<<"$1")
          bad=$(brand_pic_take "$2" "$x" "$t" "$p") || { rm -rf "$t"; werr "$bad"; return; }
        done
        has=true
      elif [[ "$(jq -r '.logo // ""' <<<"$1")" == keep ]] && brand_logo_on; then
        for p in $BRAND_PICS; do cp -f "$BRAND_DIR/$p.png" "$t/" 2>/dev/null || true; done
        has=true
      fi
      if [[ -z "$n$a" && "$has" == false ]]; then rm -rf "$t" "$BRAND_DIR"; brand_apply; brand_json "Вернули обычный вид"; return; fi
      # v — номер версии в адресах картинок: браузеры сразу берут новый значок
      jq -cn --arg n "$n" --arg a "$a" --argjson l "$has" --arg v "$(openssl rand -hex 4)" '{name: $n, acc: $a, logo: $l, v: $v}' >"$t/brand.json" \
        || { rm -rf "$t"; werr "Не удалось сохранить"; return; }
      chmod 755 "$t"; chmod 644 "$t"/*
      rm -rf "$BRAND_DIR.old"; [[ ! -d "$BRAND_DIR" ]] || mv -f "$BRAND_DIR" "$BRAND_DIR.old"
      mv -f "$t" "$BRAND_DIR" || { [[ ! -d "$BRAND_DIR.old" ]] || mv -f "$BRAND_DIR.old" "$BRAND_DIR"; rm -rf "$t"; werr "Не удалось сохранить"; return; }
      rm -rf "$BRAND_DIR.old"
      brand_apply; brand_json "Готово — новый вид уже у всех" ;;
    *) werr "Неизвестное действие" ;;
  esac
}
