# ---- Оформление писем от JS Mail ------------------------------------------------
# Коды подтверждения, приветствие, поздравление, заполнение ящика, письма администратора уходят
# двумя частями: обычный текст (как раньше) и HTML — логотип и название, значок, крупный заголовок,
# код, кнопка; тёмная тема — по настройке устройства (где почтовая программа её поддерживает). Вёрстка таблицами и стилями в строке: так письмо одинаково выглядит в Gmail,
# Яндексе, Mail.ru, Outlook и на телефоне. Картинки — с сайта почты (assets/app/mail-*.jpg);
# если их нет или сайт выключен, письмо без картинки, но с той же полосой.
letter_img() { # ВИД → адрес картинки-шапки или пусто
  local f
  web_on 2>/dev/null || return 0
  for f in "mail-$1.jpg" mail-hero.jpg; do
    [[ -s "$HOOK_DIR/app/img/$f" ]] && { printf 'https://%s/js-mail-app/img/%s' "$MAIL_HOSTNAME" "$f"; return 0; }
  done
}
# Свой бренд (web/brand.sh): логотип, название, цвет значка и кнопки
letter_brand() { # → {n, c, l}: название, цвет, адрес логотипа
  local a c="" l=""
  a=$(brand_get acc)
  case "$a" in violet) c="#7c3aed" ;; blue) c="#2563eb" ;; teal) c="#0f766e" ;; green) c="#047857" ;; amber) c="#b45309" ;; orange) c="#c2410c" ;;
    red) c="#be123c" ;; pink) c="#be185d" ;; indigo) c="#4338ca" ;; graphite) c="#334155" ;; esac
  local own=false
  if web_on 2>/dev/null; then
    if brand_logo_on; then own=true; l="https://$MAIL_HOSTNAME/js-mail-app/img/icon-192.png?b=$(brand_get v)"
    elif [[ -s "$HOOK_DIR/app/img/icon-192.png" ]]; then l="https://$MAIL_HOSTNAME/js-mail-app/img/icon-192.png"; fi
  fi
  jq -cn --arg n "$(brand_get name)" --arg c "$c" --arg l "$l" --argjson o "$own" '{n: $n, c: $c, l: $l, own: $o}'
}
# letter_body ВИД ТЕМА ТЕКСТ [КНОПКА ССЫЛКА [КНОПКА2 ССЫЛКА2]] → JSON для Email/set: {bodyValues, textBody, htmlBody}
# Текст — как обычное письмо: абзацы через пустую строку, «1. …» — список, «Код…: 123456» — крупный код
letter_body() {
  local kind="$1" subj="$2" text="$3" btn="${4:-}" url="${5:-}" btn2="${6:-}" url2="${7:-}" dom
  dom="${MAIL_DOMAIN:-${MAIL_HOSTNAME#mail.}}"
  jq -cn --arg k "$kind" --arg s "$subj" --arg t "$text" --arg img "$(letter_img "$kind")" --arg dom "$dom" --arg host "${MAIL_HOSTNAME:-}" \
    --arg btn "$btn" --arg url "$url" --arg btn2 "$btn2" --arg url2 "$url2" --argjson br "$(letter_brand)" '
    def esc: gsub("&"; "&amp;") | gsub("<"; "&lt;") | gsub(">"; "&gt;") | gsub("\""; "&quot;");
    def clr: if $br.c != "" then $br.c else "#4f46e5" end;
    def links: gsub("(?<u>https://[^\\s<]+[^\\s<.,;:!?)])"; "<a href=\"\(.u)\" style=\"color:\(clr)\">\(.u)</a>");
    def ic: {code: "🔐", welcome: "👋", bday: "🎂", quota: "💽", note: "📮", login: "🔐", test: "📬"}[.] // "✉️";
    def band: if $br.c != "" and (. == "code" or . == "welcome" or . == "note") then $br.c else {code: "#4f46e5", welcome: "#4f46e5", bday: "#db2777", quota: "#b45309", note: "#4f46e5", login: "#be123c", test: "#0f766e"}[.] // clr end;
    def para:
      if test("^(Код[^:\\n]{0,40}): *[0-9A-Za-z-]{4,12}$") then
        capture("^(?<l>[^:]+): *(?<c>.+)$") | "<p style=\"margin:18px 0 6px;color:#6b7085;font-size:13px;text-transform:uppercase;letter-spacing:.06em\">\(.l | esc)</p>" +
          "<div class=\"jx\" style=\"display:inline-block;padding:16px 26px;border-radius:16px;background:#f3f4fa;border:1px solid #e6e8f2;font:700 30px/1 ui-monospace,Menlo,Consolas,monospace;letter-spacing:.28em;color:#151826\">\(.c | esc)</div>"
      elif (split("\n") | length > 1 and all(test("^(?!\\s*([0-9]+[.)]|[-•]) )[^:\\n]{1,24}: \\S"))) then
        "<table role=\"presentation\" class=\"jx\" cellpadding=\"0\" cellspacing=\"0\" style=\"margin:14px 0;width:100%;border-collapse:separate;border-spacing:0;background:#f7f7fc;border:1px solid #ececf6;border-radius:12px\">" +
          (split("\n") | map(capture("^(?<k>[^:]+): (?<v>.*)$") | "<tr><td class=\"jk\" style=\"width:1%;padding:8px 18px 8px 14px;color:#6b7085;font-size:13px;white-space:nowrap;vertical-align:top\">\(.k | esc)</td><td style=\"padding:8px 14px 8px 0;color:#151826;font-size:14px;font-weight:600;word-break:break-all\">\(.v | esc)</td></tr>") | join("")) + "</table>"
      elif (split("\n") | length > 1 and all(test("^\\s*([0-9]+[.)]|[-•]) "))) then
        (if test("^\\s*[-•]") then "ul" else "ol" end) as $tg | "<\($tg) style=\"margin:12px 0;padding-left:22px;color:#151826\">" + (split("\n") | map("<li style=\"margin:6px 0\">" + (sub("^\\s*([0-9]+[.)]|[-•]) "; "") | esc | links) + "</li>") | join("")) + "</\($tg)>"
      else "<p style=\"margin:12px 0;color:#151826\">" + (esc | links | gsub("\n"; "<br>")) + "</p>" end;
    ($t | split("\n\n") | map(select(test("\\S")))) as $p
    | ($p[0] // "" | test("^(Здравствуйте|Добрый|Привет)")) as $hi
    | (if $hi then $p[0] else "" end) as $g | (if $hi then $p[1:] else $p end) as $rest
    | "<!DOCTYPE html><html lang=\"ru\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><meta name=\"color-scheme\" content=\"light dark\"><meta name=\"supported-color-schemes\" content=\"light dark\"><style>:root{color-scheme:light dark}@media (prefers-color-scheme:dark){.j2{background:#2a1520!important;color:#fda4af!important;border-color:#7f1d35!important}.jq{background:#2b3040!important}.ji{background:#ffffff14!important}.jb{background:#0f1117!important}.jc{background:#181b26!important;border-color:#2a2f3f!important}.jt,.jt p,.jt td,.jt ol,.jt li{color:#eceef5!important}.jm,.jm a,.jt .jk{color:#a3a9bb!important}.jx{background:#232838!important;border-color:#343b50!important;color:#ffffff!important}.jl{border-color:#2a2f3f!important}}@media (max-width:480px){.jp{padding-left:20px!important;padding-right:20px!important}}</style><title>\($s | esc)</title></head>" +
      "<body class=\"jb\" style=\"margin:0;padding:0;background:#f4f4fb\"><div style=\"display:none;max-height:0;overflow:hidden\">\(($rest[0] // $g) | .[0:140] | esc)</div>" +
      "<table role=\"presentation\" width=\"100%\" cellpadding=\"0\" cellspacing=\"0\" class=\"jb\" style=\"background:#f4f4fb\"><tr><td align=\"center\" style=\"padding:24px 12px\">" +
      "<table role=\"presentation\" class=\"jc\" width=\"600\" cellpadding=\"0\" cellspacing=\"0\" style=\"width:100%;max-width:600px;background:#ffffff;border-radius:18px;overflow:hidden;border:1px solid #e6e7f0;font:16px/1.55 -apple-system,BlinkMacSystemFont,\u0027Segoe UI\u0027,Roboto,Arial,sans-serif\">" +
      "<tr><td class=\"jt jp\" style=\"padding:24px 32px 0\">" + (if $br.l != "" then "<img src=\"\($br.l | esc)\" width=\"36\" height=\"36\" alt=\"\" style=\"display:inline-block;width:36px;height:36px;border:0;vertical-align:middle;margin-right:11px\">" else "" end) +
      "<span class=\"jt\" style=\"font-size:16px;font-weight:700;color:#151826;vertical-align:middle\">\(if $br.n != "" then $br.n else "Почта " + $dom end | esc)</span></td></tr>" +
      # Картинка — только в приветствии и поздравлении: в письме с кодом главное — код
      (if $img != "" and $br.n == "" and $br.own != true and ($k == "welcome" or $k == "bday") then "<tr><td class=\"jp\" style=\"padding:20px 32px 0;line-height:0\"><img src=\"\($img | esc)\" width=\"536\" alt=\"\" style=\"display:block;width:100%;height:auto;border:0;border-radius:16px\"></td></tr>" else "" end) +
      "<tr><td class=\"jt jp\" style=\"padding:22px 32px 0\"><table role=\"presentation\" cellpadding=\"0\" cellspacing=\"0\"><tr><td style=\"width:46px;padding-right:14px;vertical-align:middle\"><div class=\"ji\" style=\"width:46px;height:46px;border-radius:14px;background:\($k | band)1f;font-size:22px;line-height:46px;text-align:center\">\($k | ic)</div></td><td style=\"vertical-align:middle\">" +
      "<h1 class=\"jt\" style=\"margin:0;font-size:23px;line-height:1.25;letter-spacing:-.02em;font-weight:800;color:#151826\">\($s | sub("^[^A-Za-zА-Яа-яЁё0-9«]+"; "") | esc)</h1></td></tr></table></td></tr>" +
      "<tr><td class=\"jt jp\" style=\"padding:14px 32px 12px\">" + (if $g != "" then "<p style=\"margin:0 0 4px;font-size:16px;font-weight:600;color:#151826\">\($g | esc)</p>" else "" end) +
      (if $k == "quota" then ([$rest[] | capture("\\((?<p>[0-9]{1,3})%\\)").p | tonumber][0] // null | if . then ([., 100] | min) as $pc | "<table role=\"presentation\" class=\"jq\" width=\"100%\" cellpadding=\"0\" cellspacing=\"0\" style=\"margin:10px 0 4px;background:#eceef6;border-radius:6px\"><tr><td style=\"width:\($pc)%;height:10px;line-height:10px;font-size:0;background:\(if $pc >= 90 then "#be123c" else "#b45309" end);border-radius:6px\">&nbsp;</td><td style=\"font-size:0;line-height:10px\">&nbsp;</td></tr></table>" else "" end) else "" end) +
      ($rest | map(para) | join("")) +
      (if $btn != "" and ($url | startswith("https://")) then "<p style=\"margin:22px 0 8px\"><a href=\"\($url | esc)\" style=\"display:inline-block;background:\(clr);color:#ffffff;text-decoration:none;font-weight:700;padding:14px 26px;border-radius:14px\">\($btn | esc)</a>" +
        (if $btn2 != "" and ($url2 | startswith("https://")) then "<a class=\"j2\" href=\"\($url2 | esc)\" style=\"display:inline-block;margin-left:10px;background:#ffffff;color:#be123c;border:1px solid #fecdd3;text-decoration:none;font-weight:600;padding:13px 22px;border-radius:14px\">\($btn2 | esc)</a>" else "" end) + "</p>" else "" end) +
      "</td></tr><tr><td class=\"jm jl jp\" style=\"padding:18px 32px 24px;border-top:1px solid #eeeef5;color:#6b7085;font-size:12px;line-height:1.5\">\(if $br.n != "" then $br.n else "Почта " + $dom end | esc)" +
      (if $host != "" then " · <a href=\"https://\($host | esc)/\" style=\"color:#6b7085\">\($host | esc)</a>" else "" end) +
      (if $k == "note" then "" else "<br>Это письмо отправлено автоматически — отвечать на него не нужно." end) + "</td></tr></table></td></tr></table></body></html>"
    | {bodyValues: {t: {value: $t}, h: {value: .}}, textBody: [{partId: "t", type: "text/plain"}], htmlBody: [{partId: "h", type: "text/html"}]}'
}
