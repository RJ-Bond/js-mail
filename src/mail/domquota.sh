# ---- Квоты доменов ---------------------------------------------------------------
# У каждого домена: размер новых ящиков (ГБ, пусто — общий из «Размер новых ящиков») и лимит —
# сколько всего ГБ можно раздать ящикам домена (0 — без лимита). При лимите каждый ящик домена
# должен иметь размер: «без ограничения» не даётся, а ящик без размера считается по занятому.
DOMQ_FILE="$BASE_DIR/domain-quota"   # домен<TAB>размер_нового<TAB>лимит (ГБ)
DOMQ_GB=1073741824

# Всегда код 0 (нет файла — пусто): зовётся в конвейерах под set -e -o pipefail
domq_line() { [[ -r "$DOMQ_FILE" ]] || return 0; awk -F'\t' -v d="${1,,}" '$1 == d { print; exit }' "$DOMQ_FILE"; }
# Размер нового ящика в домене, ГБ (0 — без ограничения)
domq_def() {
  local l v
  l=$(domq_line "$1"); v=$(cut -f2 <<<"$l")
  if [[ "$v" =~ ^[0-9]+$ ]]; then echo "$v"; else reg_load 2>/dev/null; echo "${REG_QUOTA:-0}"; fi
}
domq_lim() { local v; v=$(domq_line "$1" | cut -f3); [[ "$v" =~ ^[0-9]+$ ]] && echo "$v" || echo 0; }
domq_set() { # ДОМЕН РАЗМЕР_НОВОГО(""|ГБ) ЛИМИТ(ГБ)
  local d="${1,,}"
  [[ -z "$2" || "$2" =~ ^[0-9]+$ ]] && [[ "$3" =~ ^[0-9]+$ ]] || return 1
  if [[ -z "$2" && "$3" == 0 ]]; then tsv_del "$DOMQ_FILE" 1 "$d"; else tsv_set "$DOMQ_FILE" "$d"$'\t'"$2"$'\t'"$3"; fi
  chmod 600 "$DOMQ_FILE" 2>/dev/null || true
}
# Раздано ящикам домена, байт (без ЯЩИКА-исключения): размер, а у ящика без размера — занятое
domq_alloc() { # ДОМЕН [КРОМЕ_АДРЕСА]
  st_cli query account --fields 'emailAddress,@type,quotas,usedDiskQuota' --json 2>/dev/null \
    | jq -rs --arg d "@${1,,}" --arg x "${2,,}" '[.[] | select((.emailAddress // "" | ascii_downcase | endswith($d)) and (.emailAddress | ascii_downcase) != $x and ."@type" != "Group")
        | if (.quotas.maxDiskQuota // 0) > 0 then .quotas.maxDiskQuota else (.usedDiskQuota // 0) end] | add // 0'
}
# Хватит ли лимита домена на ящик размером ГБ: 0 — да; иначе печатает, почему нет
domq_check() { # ДОМЕН ГБ [АДРЕС_ЯЩИКА_КОТОРЫЙ_МЕНЯЕТСЯ]
  local lim al free
  lim=$(domq_lim "$1"); (( lim > 0 )) || return 0
  if (( ${2:-0} == 0 )); then echo "У домена $1 лимит $lim ГБ — ящику нужен размер (без ограничения нельзя)"; return 1; fi
  al=$(domq_alloc "$1" "${3:-}"); [[ "$al" =~ ^[0-9]+$ ]] || al=0
  if (( al + $2 * DOMQ_GB > lim * DOMQ_GB )); then
    free=$(( (lim * DOMQ_GB - al) / DOMQ_GB )); (( free < 0 )) && free=0
    echo "Лимит домена $1 — $lim ГБ: роздано $(human_bytes "$al"), свободно $free ГБ"
    return 1
  fi
}
# Для панели: {домен: {def, lim}} (роздано страница считает сама по списку ящиков)
domq_cfg_json() {
  [[ -r "$DOMQ_FILE" ]] || { echo '{}'; return; }
  jq -Rn '[inputs | split("\t") | select(length >= 3) | {(.[0]): {def: (.[1] | tonumber? // null), lim: (.[2] | tonumber? // 0)}}] | add // {}' <"$DOMQ_FILE"
}
# Админка: размер новых ящиков и лимит домена
web_domq() { # ARGS{dom, def(null|ГБ), lim(ГБ)}
  local d def lim al
  d=$(jq -r '.dom // "" | ascii_downcase' <<<"$1")
  is_mail_domain "$d" || { werr "Нет такого домена"; return; }
  def=$(jq -r 'if .def == null or .def == "" then "" else (.def | tonumber? // -1 | floor | tostring) end' <<<"$1")
  lim=$(jq -r '.lim // 0 | tonumber? // -1 | floor | tostring' <<<"$1")
  [[ -z "$def" || ( "$def" =~ ^[0-9]+$ && def -le 10000 ) ]] || { werr "Размер — целое число ГБ"; return; }
  [[ "$lim" =~ ^[0-9]+$ ]] && (( lim <= 100000 )) || { werr "Лимит — целое число ГБ"; return; }
  if (( lim > 0 )); then
    [[ "$def" != "0" ]] || { werr "При лимите домена у новых ящиков должен быть размер"; return; }
    al=$(domq_alloc "$d"); [[ "$al" =~ ^[0-9]+$ ]] || al=0
    (( al <= lim * DOMQ_GB )) || { werr "Ящикам домена уже роздано $(human_bytes "$al") — лимит не меньше $(( (al + DOMQ_GB - 1) / DOMQ_GB )) ГБ"; return; }
  fi
  domq_set "$d" "$def" "$lim" || { werr "Не удалось сохранить"; return; }
  jq -cn --arg d "$d" '{ok: true, message: ("Сохранено для @" + $d)}'
}
