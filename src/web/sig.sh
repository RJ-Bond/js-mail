# ---- Подпись с логотипом и шаблоны подписи для домена ----
# Логотип — PNG до 60 КБ в $HOOK_DIR/app/sig/<хеш>.png, открывается по https://почта/js-mail-app/sig/…
# (получатели видят его как обычную картинку в подписи). Шаблон домена — $BASE_DIR/sig-tpl.json:
# {домен: {text, logo}}; в тексте {name} — имя владельца ящика, {addr} — адрес.
SIG_DIR="$BASE_DIR/hook/app/sig"
SIG_TPL="$BASE_DIR/sig-tpl.json"
# data:image/png;base64,… → адрес картинки (печатает URL)
sig_logo_put() { # DATA_URL
  local t f h
  # Длину проверяем отдельно: счётчик больше 32767 в регулярном выражении bash не понимает, и отказ был всегда
  (( ${#1} <= 90000 )) && [[ "$1" =~ ^data:image/png\;base64,([A-Za-z0-9+/]+=*)$ ]] || { echo "Логотип — картинка PNG до 60 КБ"; return 1; }
  t=$(mktemp) || return 1
  base64 -d <<<"${BASH_REMATCH[1]}" >"$t" 2>/dev/null || { rm -f "$t"; echo "Картинка повреждена"; return 1; }
  if [[ "$(head -c 8 "$t" | od -An -tx1 | tr -d ' \n')" != 89504e470d0a1a0a ]] || (( $(stat -c %s "$t") > 61440 )); then
    rm -f "$t"; echo "Логотип — картинка PNG до 60 КБ"; return 1
  fi
  h=$(sha256sum "$t" | cut -c1-24)
  mkdir -p "$SIG_DIR"; chmod 755 "$SIG_DIR"
  f="$SIG_DIR/$h.png"; mv -f "$t" "$f"; chmod 644 "$f"
  printf 'https://%s/js-mail-app/sig/%s.png' "$MAIL_HOSTNAME" "$h"
}
sig_logo_ok() { [[ "$1" =~ ^https://[^/\"\<\>]+/js-mail-app/sig/[a-f0-9]{24}\.png$ ]]; }
# HTML-подпись: текст и, если есть, логотип под ним
sig_html() { # ТЕКСТ ЛОГОТИП
  jq -rn --arg t "$1" --arg l "$2" '($t | @html | gsub("\n"; "<br>"))
    + (if $l != "" then (if $t != "" then "<br>" else "" end) + "<img src=\"" + ($l | @html) + "\" alt=\"\" style=\"max-height:80px;max-width:240px;border:0\">" else "" end)'
}
# Логотип из сохранённой HTML-подписи
sig_logo_of() { grep -o 'https://[^"]*/js-mail-app/sig/[a-f0-9]\{24\}\.png' <<<"$1" | head -n 1; }
# Сохранить подпись: ТЕКСТ, ЛОГОТИП: keep — оставить как есть, "" — убрать, data:… — новый
sig_save() { # АДРЕС ТЕКСТ ЛОГОТИП
  local a="$1" t="$2" l="$3" id r cur html set
  id=$(mb_resolve "$a"); [[ -n "$id" ]] || { echo "Ящика $a нет"; return 1; }
  r=$(jm "$(jq -cn --arg i "$id" '[["Identity/get", {accountId: $i}, "0"]]')") || { echo "Почтовый сервер не ответил"; return 1; }
  if [[ "$l" == keep ]]; then
    cur=$(jq -r --arg a "$a" '(.methodResponses[0][1].list // []) | ([.[] | select(.email == $a)] + .) | [.[].htmlSignature // "" | select(length > 0)][0] // ""' <<<"$r")
    l=$(sig_logo_of "$cur")
  elif [[ "$l" == data:* ]]; then
    l=$(sig_logo_put "$l") || { echo "$l"; return 1; }
  elif [[ -n "$l" ]] && ! sig_logo_ok "$l"; then
    echo "Неверный адрес логотипа"; return 1
  fi
  html=$(sig_html "$t" "$l")
  if jq -e '(.methodResponses[0][1].list // []) | length > 0' >/dev/null <<<"$r"; then
    set=$(jq -c --arg t "$t" --arg h "$html" '{update: ([.methodResponses[0][1].list[] | {key: .id, value: {textSignature: $t, htmlSignature: $h}}] | from_entries)}' <<<"$r")
  else
    set=$(jq -cn --arg a "$a" --arg t "$t" --arg h "$html" '{create: {n: {email: $a, name: "", textSignature: $t, htmlSignature: $h}}}')
  fi
  jm "$(jq -cn --arg i "$id" --argjson s "$set" '[["Identity/set", ({accountId: $i} + $s), "0"]]')" >/dev/null || { echo "Подпись не сохранилась"; return 1; }
}
sig_tpl_get() { # ДОМЕН → {text, logo} или {}
  jq -c --arg d "${1,,}" '.[$d] // {}' "$SIG_TPL" 2>/dev/null || echo '{}'
}
# Шаблон с подставленными именем и адресом
sig_tpl_for() { # АДРЕС ИМЯ
  sig_tpl_get "${1#*@}" | jq -c --arg a "$1" --arg n "$2" 'if .text then .text |= (gsub("\\{name\\}"; $n) | gsub("\\{addr\\}"; $a)) else . end'
}
# Панель: {op: get|set|apply, dom, text, logo}
web_sigtpl() {
  local op d t l cur n=0 a nm out
  op=$(jq -r '.op // "get"' <<<"$1"); d=$(jq -r '.dom // "" | ascii_downcase' <<<"$1")
  is_mail_domain "$d" || { werr "Домен $d не подключён"; return; }
  case "$op" in
    get) jq -cn --argjson t "$(sig_tpl_get "$d")" '{tpl: $t}' ;;
    set)
      t=$(jq -r '.text // "" | .[0:2000]' <<<"$1"); l=$(jq -r '.logo // "keep"' <<<"$1")
      if [[ "$l" == keep ]]; then l=$(sig_tpl_get "$d" | jq -r '.logo // ""')
      elif [[ "$l" == data:* ]]; then l=$(sig_logo_put "$l") || { werr "$l"; return; }
      elif [[ -n "$l" ]] && ! sig_logo_ok "$l"; then werr "Неверный адрес логотипа"; return; fi
      cur=$(cat "$SIG_TPL" 2>/dev/null) || cur='{}'
      jq -c --arg d "$d" --arg t "$t" --arg l "$l" 'if $t == "" and $l == "" then del(.[$d]) else .[$d] = {text: $t, logo: $l} end' <<<"${cur:-{\}}" >"$SIG_TPL.tmp" \
        && mv -f "$SIG_TPL.tmp" "$SIG_TPL" && chmod 600 "$SIG_TPL"
      jq -cn '{ok: true, message: "Шаблон подписи сохранён"}' ;;
    apply)
      # Всем ящикам домена — подпись по шаблону (имя — из описания ящика)
      cur=$(sig_tpl_get "$d"); [[ "$(jq -r '.text // ""' <<<"$cur")" != "" ]] || { werr "Сначала сохраните шаблон"; return; }
      l=$(jq -r '.logo // ""' <<<"$cur")
      while IFS=$'\t' read -r a nm; do
        [[ -n "$a" ]] || continue
        sig_save "$a" "$(sig_tpl_for "$a" "$nm" | jq -r '.text')" "$l" >/dev/null && n=$((n + 1))
      done < <(st_acc_list 'emailAddress,description,@type' \
        | jq -r --arg d "@$d" 'select(."@type" == "User" and ((.emailAddress // "") | ascii_downcase | endswith($d))) | [.emailAddress, (.description // "")] | @tsv')
      out="Подпись по шаблону — у $n $(plural_ru "$n" ящика ящиков ящиков)"
      jq -cn --arg m "$out" '{ok: true, message: $m}' ;;
    *) werr "Неизвестное действие" ;;
  esac
}
