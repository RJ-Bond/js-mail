# ---- Отчёты DMARC: кто отправляет письма от имени ваших доменов ------------------
# dmarc_json ДНЕЙ — сводка отчётов, полученных за N дней
dmarc_json() {
  local since
  since=$(date -u -d "-${1:-7} days" +%Y-%m-%dT%H:%M:%SZ)
  jm "$(jq -cn '[["x:DmarcExternalReport/query", {}, "0"],
    ["x:DmarcExternalReport/get", {"#ids": {resultOf: "0", name: "x:DmarcExternalReport/query", path: "/ids"},
      properties: ["receivedAt", "from", "report"]}, "1"]]')" 2>/dev/null \
  | jq -c --arg s "$since" '
      def arr: if type == "object" then [.[]] elif type == "array" then . else [] end;
      [.methodResponses[1][1].list[]? | select((.receivedAt // "") >= $s)] as $r
      | [$r[] | .report as $p | ($p.records | arr)[] | {ip: (.sourceIp // "?"), n: (.count // 0),
          dom: (.headerFrom // ($p.policyDomain // "")), dkim: (.evaluatedDkim // "?"), spf: (.evaluatedSpf // "?"),
          ok: ((.evaluatedDkim == "pass") or (.evaluatedSpf == "pass"))}] as $rows
      | {reports: ($r | length), orgs: ($r | map(.report.orgName // "?") | unique),
         pass: ([$rows[] | select(.ok) | .n] | add // 0), passips: ([$rows[] | select(.ok) | .ip] | unique | length),
         fail: ([$rows[] | select(.ok | not) | .n] | add // 0),
         failips: ([$rows[] | select(.ok | not)] | group_by(.ip)
                   | map({ip: .[0].ip, n: (map(.n) | add), dom: .[0].dom, dkim: .[0].dkim, spf: .[0].spf}) | sort_by(-.n) | .[0:5])}'
}

# dmarc_lines ДНЕЙ — строки сводки (HTML для MAX); код 2 — есть письма, не прошедшие проверку
dmarc_lines() {
  local j days="${1:-7}" ip n dom dk sp ptr
  j=$(dmarc_json "$days") || return 1
  [[ -n "$j" ]] || return 1
  if [[ "$(jq -r .reports <<<"$j")" == "0" ]]; then
    printf '%s\n' "📭 За $days дн. отчётов не было." \
      "Их присылают Gmail, Mail.ru, Яндекс и др., получив ваши письма, — на postmaster@ваш-домен."
    return 0
  fi
  printf '%s\n' "📨 Отчётов: <b>$(jq -r .reports <<<"$j")</b> от $(h "$(jq -r '.orgs | join(", ")' <<<"$j")")"
  printf '%s\n' "✅ Прошли проверку: <b>$(jq -r .pass <<<"$j")</b> писем с $(jq -r .passips <<<"$j") сервер(ов)"
  if [[ "$(jq -r .fail <<<"$j")" == "0" ]]; then
    printf '%s\n' "❌ Не прошли: 0 — от вашего имени никто посторонний не отправлял"
    return 0
  fi
  printf '%s\n' "❌ Не прошли: <b>$(jq -r .fail <<<"$j")</b> писем:"
  while IFS=$'\x1f' read -r ip n dom dk sp; do
    ptr=$(dnsq +short -x "$ip" 2>/dev/null | head -n 1); ptr="${ptr%.}"
    printf '%s\n' "• <code>$(h "$ip")</code>${ptr:+ ($(h "$(nolink "$ptr")"))} — $n · $(h "$(nolink "$dom")") · SPF $( [[ $sp == pass ]] && echo ✔ || echo ✖) DKIM $( [[ $dk == pass ]] && echo ✔ || echo ✖)"
  done < <(jq -r '.failips[] | [.ip, (.n | tostring), .dom, .dkim, .spf] | join("\u001f")' <<<"$j")
  printf '%s\n' "" "Если это ваш сервис (сайт, рассылка, 1С) — добавьте его в SPF (js-mail dns)." \
    "Если нет — кто-то подделывает ваш адрес; DMARC отправляет такие письма в «Спам»."
  return 2
}

do_dmarc() (
  set +e
  local days="${1:-7}" cron="" out rc
  [[ "$days" == "--cron" ]] && { cron=1; days=7; }
  [[ "$days" =~ ^[0-9]+$ ]] || die "Использование: js-mail dmarc [дней]"
  container_running stalwart-mail && st_has_auth || die "Stalwart не запущен."
  postmaster_ensure
  out=$(dmarc_lines "$days"); rc=$?
  (( rc != 1 )) || die "Stalwart не вернул отчёты DMARC."
  if [[ -z "$cron" ]]; then
    hdr "📊 DMARC ЗА $days ДН."
    sed -e 's/<[^>]*>//g' -e 's/&lt;/</g; s/&gt;/>/g; s/&amp;/\&/g; s/․/./g' -e 's/^/   /' <<<"$out"
    note "Отчёты принимает адрес postmaster@домен (создаётся сам). Сводка в MAX — по понедельникам."
    return 0
  fi
  ( mtasts_advise ) || true
  grep -q '^📨' <<<"$out" || return 0
  if (( rc == 2 )); then
    notify "$(mx_msg "📊" "DMARC: есть чужие письма от вашего имени" "${out}")" "$(kb "$(kb_row "🌍 DNS-записи|job:dns" "🏠 Панель|menu")")"
  else
    notify_info "$(mx_msg "📊" "DMARC за неделю: всё в порядке" "$(sed -n 2p <<<"$out")" "$(sed -n 1p <<<"$out")")"
  fi
)

