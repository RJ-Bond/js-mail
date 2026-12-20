// ---------- «Мой ящик»: приветствие, действия в строках писем, «Ждут ответа», место по папкам, живое обновление
const WDN = ["воскресенье", "понедельник", "вторник", "среда", "четверг", "пятница", "суббота"];
function hello(first) {
  const hr = new Date().getHours();
  return (hr < 5 ? "Доброй ночи" : hr < 12 ? "Доброе утро" : hr < 18 ? "Добрый день" : "Добрый вечер") + (first ? ", " + first : "") + "!";
}
function todayStr() { const d = new Date(), w = WDN[d.getDay()]; return w[0].toUpperCase() + w.slice(1) + ", " + d.getDate() + " " + MONG[d.getMonth()]; }
// Ответить прямо из списка: письмо загружается и открывается ответ с цитатой
async function quickReply(id) {
  const m = await call("mymail", { id: id });
  const body = (m.text && /\S/.test(m.text) ? m.text : html2text(m.html || "")) || "", sj = m.subj || "";
  compose({ to: m.rt || m.fe, re: id, subj: (/^(re|ответ)[:.]/i.test(sj) ? "" : "Re: ") + sj,
    text: "\n\n" + fmtDT(m.ts) + ", " + (m.from || "") + " пишет:\n" + body.split("\n").slice(0, 300).map((l) => "> " + l).join("\n") });
}
// Кнопки при наведении на письмо: «Ответить», «Прочитано», «В архив», «Удалить»; нажатие на строку
// открывает письмо панелью справа, строка остаётся подсвеченной
function rowActs(root, f, reload) {
  if (PREVIEW) return;
  const arch = f && f.folders ? (f.folders.find((x) => frole(x) === "archive") || {}).id : "";
  root.querySelectorAll(".ml[data-mid]").forEach((r) => {
    if (r.querySelector(".mha")) return;
    const id = r.dataset.mid;
    r.insertAdjacentHTML("beforeend", '<span class="mha"><button class="sec ib" data-q="re" title="Ответить" aria-label="Ответить">' + ic("reply") + '</button><button class="sec ib" data-q="rd" title="' + (r.classList.contains("new") ? "Прочитано" : "Непрочитанным") + '" aria-label="Прочитано">' + ic(r.classList.contains("new") ? "ok" : "mail") + "</button>" +
      (arch ? '<button class="sec ib" data-q="ar" title="В архив" aria-label="В архив">' + ic("pkg") + "</button>" : "") + '<button class="sec ib dz" data-q="del" title="Удалить" aria-label="Удалить">' + ic("trash") + "</button></span>");
    const bar = r.querySelector(".mha");
    bar.addEventListener("pointerdown", (ev) => ev.stopPropagation());
    bar.addEventListener("contextmenu", (ev) => ev.stopPropagation());
    bar.querySelectorAll("[data-q]").forEach((b) => (b.onclick = async (ev) => {
      ev.stopPropagation(); hap("s");
      const q = b.dataset.q;
      try {
        if (q === "re") return await quickReply(id);
        if (q === "rd") {
          const nw = r.classList.contains("new");
          await call("mymailact", { id: id, op: nw ? "read" : "unread" });
          r.classList.toggle("new", !nw); setUnread(UNREAD + (nw ? -1 : 1));
          b.innerHTML = ic(nw ? "mail" : "ok"); b.title = nw ? "Непрочитанным" : "Прочитано";
          return;
        }
        const res = await call("mymailact", q === "ar" ? { id: id, op: "move", to: arch } : { id: id, op: "del" });
        if (r.classList.contains("new")) setUnread(UNREAD - 1);
        rowOut(r);
        toast(q === "ar" ? "В архиве" : res.message || "Удалено", false, async () => {
          await call("mymailact", q === "ar" ? { id: id, op: "move", to: (f.folders.find((x) => frole(x) === "inbox") || {}).id } : { id: id, op: "restore" });
          if (reload) reload();
        });
      } catch (x) { fail(x); }
    }));
    r.addEventListener("click", () => { if (!r.isConnected) return; root.querySelectorAll(".ml.sel").forEach((x) => x.classList.remove("sel")); r.classList.add("sel"); }, true);
  });
}
// Ждут ответа: письма людей за 2–14 дней без вашего ответа
function waitHtml(list) {
  if (!list || !list.length) return "";
  return '<div class="card feed" id="mywait"><h2><span>' + ic("reply") + ' Ждут ответа <span class="pill warn">' + list.length + '</span></span></h2><div class="muted wsub">Письма от людей за две недели, на которые вы не ответили</div>' + list.map((x) => mailRow(x, false)).join("") + "</div>";
}
// Место по папкам: полоса из долей и подписи; корзину и спам можно очистить одной кнопкой
const SPC = ["var(--in)", "var(--out)", "var(--acc2)", "var(--spam)", "var(--acc)", "#ec4899"];
function spaceBar(sp, d, f) {
  const L = (sp && sp.list) || [], tot = L.reduce((a, x) => a + x.size, 0);
  if (!tot) return "";
  const col = (x, i) => (frole(x) === "trash" ? "var(--mute)" : frole(x) === "junk" ? "var(--bad)" : SPC[i % SPC.length]);
  const top = L.slice(0, 5), rest = L.slice(5).reduce((a, x) => a + x.size, 0);
  const segs = top.map((x, i) => ({ n: fnm(x), s: x.size, c: col(x, i), id: x.id, est: x.est })).concat(rest ? [{ n: "Другие папки", s: rest, c: "var(--line)" }] : []);
  const tj = L.filter((x) => ["trash", "junk"].includes(frole(x))), tjs = tj.reduce((a, x) => a + x.size, 0);
  return '<div class="spb">' + segs.map((x) => '<i style="width:' + Math.max(1.5, (x.s / tot) * 100).toFixed(1) + "%;background:" + x.c + '" title="' + e(x.n) + ": " + e(fmtB(x.s)) + '"></i>').join("") + "</div>" +
    '<div class="spl">' + segs.map((x) => '<div class="spi"' + (x.id ? ' data-fid="' + e(x.id) + '"' : "") + '><i style="background:' + x.c + '"></i><span>' + e(x.n) + "</span><b>" + (x.est ? "≈" : "") + e(fmtB(x.s)) + "</b><em>" + Math.round((x.s / tot) * 100) + "%</em></div>").join("") + "</div>" +
    (tjs >= 1048576 ? '<div class="btns"><button class="sec" id="spcl">' + ic("trash") + "Очистить корзину и спам · " + e(fmtB(tjs)) + "</button></div>" : "");
}
// Каждые 30 секунд, пока открыт «Мой ящик»: новые письма появляются сами
function myLive(render) {
  clearInterval(myLive.t);
  if (PREVIEW) return;
  myLive.t = setInterval(async () => {
    if (TAB !== "my" || !$("#myfeed")) return clearInterval(myLive.t);
    if (document.hidden || document.querySelector(".modal, .page")) return;
    try { render(await call0("my_more")); } catch (x) { /* в следующий раз */ }
  }, 30000);
}
