# ---- Автоматический тест доставки -------------------------------------------
# $BASE_DIR/deltest: КОГДА OK|FAIL [причина первой ошибки]
deltest_save() { # КОД_ВОЗВРАТА [ФАЙЛ ПРИЧИН]
  local why=""
  if (( $1 == 0 )); then echo "$(date +%s) OK" >"$BASE_DIR/deltest"; return 0; fi
  [[ ! -s "${2:-}" ]] || why=$(head -n 1 "$2" | tr '\t\r' '  ' | cut -c1-220)
  echo "$(date +%s) FAIL${why:+ $why}" >"$BASE_DIR/deltest"
}
# По воскресеньям, а пока последний тест не пройден — каждый день. Почта Яндекса, Mail.ru и Gmail иногда не отвечает
# или отказывает временно, поэтому провал — это три неудачи подряд с паузой в 10 минут
delivery_autotest() {
  local out rc=0 prev="" wf i wait="${JS_TEST_WAIT:-600}"
  [[ -r "$BASE_DIR/deltest" ]] && read -r _ prev _ <"$BASE_DIR/deltest"
  [[ "$(date +%u)" == 7 || "$prev" == "FAIL" || -n "${JS_TEST_NOW:-}" ]] || return 0
  printf '\n===== %s тест доставки =====\n' "$(date -Is)"
  wf=$(mktemp)
  for i in 1 2 3; do
    : >"$wf"; rc=0
    out=$(TEST_WHY="$wf" do_test_send 2>&1) || rc=$?
    strip_ansi <<<"$out"
    (( rc != 0 && i < 3 )) || break
    echo "Попытка $i не удалась — повтор через $wait с"; sleep "$wait"
  done
  deltest_save "$rc" "$wf"; rm -f "$wf"
  if (( rc == 0 )); then
    [[ "$prev" != "FAIL" ]] || notify_info "$(mx_msg "✅" "Тест доставки снова проходит" "📬 Яндекс, Mail.ru и Gmail принимают письма, SPF и DKIM в порядке")"
  elif [[ "$prev" != "FAIL" ]]; then
    notify "$(mx_msg "📭" "Тест доставки не пройден" "Три попытки подряд: почта Яндекса, Mail.ru и Gmail, PTR, SPF, DKIM, DMARC. Повторю завтра сам." "" \
      "$(pre "$(strip_ansi <<<"$out" | grep -v '^[[:space:]]*$' | tail -n 10 | cut -c1-160)")")" \
      "$(kb "$(kb_row "✉️ Повторить тест|job:testsend" "🌍 DNS-записи|job:dns")")"
  fi
  return 0
}
