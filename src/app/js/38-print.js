// ---------- Печать письма и сохранение в PDF: отдельная чистая страница в скрытой рамке — без меню и кнопок.
// В PDF сохраняет сам браузер: в окне печати — «Сохранить как PDF»
async function mailPrint(m, body, imgs, at) {
  if (INMAX()) return toast("В MAX печати нет — откройте почту на сайте", true);
  // Картинки внутри письма приходят временными ссылками — через десять минут берём свежие
  let cids = m.cids || {};
  if (Object.keys(cids).length && Date.now() - at > 600e3)
    try {
      cids = (await call("mymail", { id: m.id0 })).cids || {};
    } catch (x) {
      /* напечатаем без них */
    }
  const html = m.html && /\S/.test(m.html) ? m.html : '<div style="white-space:pre-wrap">' + linkify(body || "") + "</div>",
    tr = (t) => (LANG === "en" ? enTr(t) : t),
    row = (k, v) => (v ? "<tr><td>" + tr(k) + "</td><td>" + e(v) + "</td></tr>" : ""),
    A = m.att || [],
    c = mailClean(html, imgs, cids, false).html,
    head =
      '<style>@page{margin:15mm}.jsmp{border-bottom:1px solid #bbb;margin:0 0 16px;padding:0 0 12px;font:13px/1.45 Segoe UI,Roboto,Arial,sans-serif;color:#222}.jsmp h1{font-size:20px;line-height:1.3;margin:0 0 10px;color:#111}' +
      ".jsmp table{border-collapse:collapse}.jsmp td{padding:1px 14px 1px 0;vertical-align:top;color:#222}.jsmp td:first-child{color:#666;white-space:nowrap}</style>" +
      '<div class="jsmp"><h1>' +
      e(m.subj || tr("(без темы)")) +
      "</h1><table>" +
      row("От", m.from) +
      row("Кому", m.to) +
      row("Копия", m.cc) +
      row("Дата", fmtFull(m.ts)) +
      row("Вложения", A.map((a) => a.name + " (" + fmtB(a.size) + ")").join(", ")) +
      "</table></div>";
  const f = document.createElement("iframe"),
    old = document.title;
  f.className = "prf";
  f.setAttribute("aria-hidden", "true");
  // Скрипты письма не выполняются: разрешено только окно печати
  f.setAttribute("sandbox", "allow-same-origin allow-modals");
  f.setAttribute("referrerpolicy", "no-referrer");
  f.srcdoc = c.replace("</head><body>", () => "</head><body>" + head);
  document.querySelectorAll("iframe.prf").forEach((x) => x.remove());
  await new Promise((ok) => {
    // Ждём картинки, но не дольше шести секунд
    f.onload = ok;
    setTimeout(ok, 6000);
    document.body.appendChild(f);
  });
  // Имя файла PDF браузер берёт из заголовка страницы
  document.title = (m.subj || "Письмо").replace(/[\\/:*?"<>|]+/g, " ").slice(0, 80);
  const back = () => {
    document.title = old;
  };
  f.contentWindow.addEventListener("afterprint", back);
  setTimeout(back, 60000);
  f.contentWindow.focus();
  f.contentWindow.print();
}
// Ctrl+P при открытом письме печатает письмо, а не экран с меню
document.addEventListener("keydown", (ev) => {
  if (!(ev.ctrlKey || ev.metaKey) || ev.shiftKey || ev.altKey || ev.code !== "KeyP" || INMAX() || document.querySelector(".modal, .cwin")) return;
  const p = [...document.querySelectorAll(".page, #mread")].reverse().find((x) => x.mprint && (x.id !== "mread" || x.dataset.mid));
  if (!p) return;
  ev.preventDefault();
  p.mprint();
});
Object.assign(EN, { "Печать или PDF": "Print or PDF", "В MAX печати нет — откройте почту на сайте": "Printing is not available in MAX: open your mail on the website", Вложения: "Attachments" });
