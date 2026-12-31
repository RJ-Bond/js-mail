# ---- Большие файлы ссылкой: вложение, которое не помещается в письмо, лежит на сервере ограниченный срок --------
# Файлы принимает и отдаёт hook.js: hook/big/<код> и <код>.json {o: владелец, n: имя, t: тип, s: размер, ts, exp};
# <код>.dl — по байту на каждое скачивание. Просроченные удаляет он же. В бэкап папка не входит (CACHEDIR.TAG)
# HOOK_DIR задаётся позже (bot/webhook.sh), поэтому путь — от BASE_DIR
BIG_DIR="$BASE_DIR/hook/big"
BIG_DAYS=14
big_mb() { local m; m=$(jq -r '.mb // empty' "$BIG_DIR/conf.json" 2>/dev/null); [[ "$m" =~ ^[0-9]{1,5}$ ]] || m=1024; printf '%s' "$m"; }
# Удалить один файл с описанием и счётчиком; код — ровно 40 шестнадцатеричных знаков, иначе ничего не делаем
big_rm() { # КОД
  [[ "${1:-}" =~ ^[a-f0-9]{40}$ ]] || return 1
  rm -f "${BIG_DIR:?}/${1:?}" "${BIG_DIR:?}/${1:?}.json" "${BIG_DIR:?}/${1:?}.dl"
}
# Все файлы: одной строкой JSON каждый, с кодом и числом скачиваний
big_all() {
  local f id
  for f in "$BIG_DIR"/*.json; do
    id="${f##*/}"; id="${id%.json}"
    [[ "$id" =~ ^[a-f0-9]{40}$ && -e "$BIG_DIR/$id" ]] || continue
    jq -c --arg i "$id" --arg d "$(stat -c %s "$BIG_DIR/$id.dl" 2>/dev/null || echo 0)" '. + {id: $i, dl: ($d | tonumber)}' "$f" 2>/dev/null || true
  done
}
# Владелец: файл загружен этим ящиком на сайте («b:ящик») или этим пользователем MAX (uid)
web_big() { # ARGS{op: list|del, id} ЯЩИК UID
  local id
  case "$(jq -r '.op // "list"' <<<"$1")" in
    list)
      big_all | jq -sc --arg b "b:${2,,}" --arg u "$3" --argjson n "$(date +%s)" --argjson d "$BIG_DAYS" --argjson mb "$(big_mb)" \
        '{list: ([.[] | select((.o == $b or .o == $u) and .exp > $n) | {id, n, s, ts, exp, dl}] | sort_by(-.ts)), days: $d, mb: $mb}' ;;
    del)
      id=$(jq -r '.id // ""' <<<"$1"); [[ "$id" =~ ^[a-f0-9]{40}$ ]] || { werr "Нет такого файла"; return; }
      jq -e --arg b "b:${2,,}" --arg u "$3" '.o == $b or .o == $u' "$BIG_DIR/$id.json" >/dev/null 2>&1 || { werr "Файл уже удалён"; return; }
      big_rm "$id"
      jq -cn '{ok: true, message: "Файл удалён — ссылка больше не работает"}' ;;
    *) werr "Неизвестное действие" ;;
  esac
}
# Письмо со ссылками ушло (или уйдёт в срок AT): хранить файлы полный срок с этого момента
big_extend() { # ARGS_ПИСЬМА ЯЩИК UID ВРЕМЯ(0 — сейчас)
  local id t f x
  [[ "$1" == */js-mail-app/d/* ]] || return 0
  t=$(date +%s); [[ ! "${4:-0}" =~ ^[0-9]+$ ]] || (( ${4:-0} <= t )) || t="$4"
  t=$(( t + BIG_DAYS * 86400 ))
  while read -r id; do
    f="$BIG_DIR/$id.json"; [[ -s "$f" ]] || continue
    x=$(jq -c --arg b "b:${2,,}" --arg u "$3" --argjson t "$t" 'select(.o == $b or .o == $u) | .exp = ([.exp, $t] | max)' "$f" 2>/dev/null) || continue
    [[ -z "$x" ]] || { ( umask 077; printf '%s\n' "$x" >"$f.tmp" ) && mv -f "$f.tmp" "$f"; }
  done < <(grep -oE '/js-mail-app/d/[a-f0-9]{40}' <<<"$1" | sed 's|.*/||' | sort -u | head -n 20)
}
# Ящик удалён — его файлы тоже
big_drop() { # ЯЩИК
  local id
  while read -r id; do big_rm "$id" || true; done < <(big_all | jq -r --arg b "b:${1,,}" 'select(.o == $b) | .id')
}
# Админка: предел размера файла (0 — выключено) и сколько занято
web_adm_big() { # ARGS{op: st|set, mb}
  local m
  if [[ "$(jq -r '.op // "st"' <<<"$1")" == set ]]; then
    m=$(jq -r '.mb // "" | tostring' <<<"$1"); [[ "$m" =~ ^(0|200|500|1024|2048)$ ]] || { werr "Выберите размер из списка"; return; }
    mkdir -p "$BIG_DIR"; jq -cn --argjson m "$m" --argjson d "$BIG_DAYS" '{mb: $m, days: $d}' >"$BIG_DIR/conf.json.tmp" && mv -f "$BIG_DIR/conf.json.tmp" "$BIG_DIR/conf.json"
  fi
  big_all | jq -sc --argjson m "$(big_mb)" --argjson d "$BIG_DAYS" '{ok: true, message: "Сохранено", mb: $m, days: $d, n: length, s: ([.[].s] | add // 0)}'
}
