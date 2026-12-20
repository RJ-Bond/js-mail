// ---------- Пользователи: заявки, приглашения, пользователи MAX (администратор)
const fmtD = (ts) => { const d = new Date(ts * 1000); return String(d.getDate()).padStart(2, "0") + "." + String(d.getMonth() + 1).padStart(2, "0") + "." + d.getFullYear(); };
async function vPeople() {
  const d = await call("adm_users");
  setBadge(d.requests.length);
  const touch = "ontouchstart" in window;
  const RM = { open: ["Открытая", "Любой, кто найдёт бота в MAX, сразу получает ящик — один на человека, не больше " + d.reg.dmax + " в сутки" + (d.reg.mode === "open" ? " (сегодня: " + d.reg.today + ")" : "") + ". Привязка уже существующего ящика — всё равно по вашему подтверждению."],
    req: ["По заявкам", "Человек просит ящик в боте, вы создаёте или отклоняете — здесь и на «Обзоре»."], off: ["Закрыта", "Ящики через бота — только по приглашениям."] };
  const mode = d.reg.mode || (d.reg.on ? "req" : "off");
  let h = '<div id="pnews"></div><div class="card"><h2>Регистрация через бота</h2><div class="seg" style="margin-bottom:8px">' + ["open", "req", "off"].map((k) => '<button class="' + (k === mode ? "on" : "") + '" data-rm="' + k + '">' + RM[k][0] + "</button>").join("") + "</div>" +
    '<div class="muted"' + (mode === "open" ? ' style="color:var(--warn)"' : "") + ">" + e(RM[mode][1]) + "</div>" +
    '<div class="row tap" id="rwrow"><span class="k">Регистрация на сайте' + (d.reg.url ? '<div class="muted" style="font-size:12px">' + e(d.reg.url) + "</div>" : "") + '</span><span class="v"><span class="swv' + (d.reg.web ? " on" : "") + '" role="switch" aria-checked="' + !!d.reg.web + '"><i></i></span></span></div>' +
    '<div class="row"><span class="k">Домены</span><span class="v">' + e(d.reg.domains.join(", ")) + "</span></div>" +
    '<div class="row tap" id="rqrow"><span class="k">Размер нового ящика</span><span class="v">' + qLabel(d.reg.quota) + " " + ic("chev", "chev") + "</span></div></div>";
  h += '<div class="card"><h2>Заявки' + (d.requests.length ? ": " + d.requests.length : "") + '</h2><div class="list">';
  if (!d.requests.length) h += empty("userp", "Заявок нет", "Когда кто-то попросит ящик в боте, заявка появится здесь и на «Обзоре».");
  for (const r of d.requests)
    h += '<div class="rq">' + avatar(r.name, r.addr) + '<div class="t"><b>' + e(r.name || "без имени") + '</b><div class="muted">' + (r.kind === "link" ? "привязать свой: " : "новый ящик: ") + e(r.addr) + " · " + ago(r.ts) + "</div>" +
      '<div class="act"><button data-ok="' + e(r.id) + '" data-k="' + e(r.kind) + '" data-n="' + e(r.name || "") + '" data-a="' + e(r.addr) + '">' + ic("ok") + (r.kind === "link" ? "Привязать" : "Создать") + '</button><button class="sec" data-no="' + e(r.id) + '">' + ic("x") + "Отклонить</button></div></div></div>";
  h += "</div></div>";
  h += '<div class="card"><h2>Приглашения</h2><div class="list">';
  if (!d.invites.length) h += empty("ticket", "Приглашений нет", "По приглашению ящик создаётся сразу, без вашего подтверждения. Создайте первое ниже.");
  for (const i of d.invites)
    h += '<div class="item" style="cursor:default"><div class="t"><span>@' + e(i.domain) + '</span><span class="muted">осталось ' + i.left + " · до " + fmtD(i.exp) + "</span></div>" +
      (i.link ? '<div class="link">' + e(i.link) + "</div>" : '<div class="muted">Код: <code>' + e(i.code) + "</code></div>") +
      '<div class="act iact">' + (i.link ? '<button data-cp="' + e(i.link) + '">' + ic("copy") + 'Копировать</button><button class="sec ib" data-sh="' + e(i.link) + '" title="Поделиться" aria-label="Поделиться">' + ic("share") + "</button>" : "") +
      (i.link ? '<button class="sec ib" data-qr="' + e(i.link) + '" title="QR-код" aria-label="QR-код">' + ic("qr") + "</button>" : "") + '<button class="sec ib dz" data-del="' + e(i.code) + '" title="Удалить" aria-label="Удалить">' + ic("trash") + "</button></div></div>";
  h += '</div><div class="form" id="invform"><div><label>Домен</label><select id="idom" data-t="Домен">' + d.domains.map((x) => "<option>" + e(x) + "</option>").join("") + "</select></div>" +
    '<div><label>Человек</label><input id="in" type="number" min="1" max="500" value="10"></div><div><label>Дней</label><input id="idy" type="number" min="1" max="90" value="7"></div></div>' +
    '<div class="btns"><button id="ia">' + ic("ticket") + "Создать приглашение</button></div></div>";
  h += '<div class="card"><div class="chead"><h2>Пользователи MAX' + (d.users.length ? ": " + d.users.length : "") + "</h2>" + (touch && d.users.length ? '<span class="muted">← смахните строку</span>' : "") + '</div><div class="list">';
  if (!d.users.length) h += empty("user", "Пока никого", "Люди появятся здесь, когда получат ящик через бота.");
  for (const u of d.users)
    h += '<div class="swr"><div class="swa"><button class="sa2" data-ul="' + e(u.uid) + '" data-un="' + e(u.name || u.addr) + '">' + ic("x") + "Отвязать</button></div>" +
      '<div class="li swc" data-uu="' + e(u.uid) + '" data-un="' + e(u.name || u.addr) + '" data-ua="' + e(u.addr) + '">' + avatar(u.name, u.addr, u.ph) + '<div class="t"><div class="a">' + e(u.name || "без имени") + " " + MXI(u.name) + (u.watch ? ' <span class="pill">уведомления</span>' : "") + '</div><div class="muted">' + e(u.addr) + " · с " + fmtD(u.ts) + (u.bday ? ' · <span class="nw">🎂 ' + e(fmtBday(u.bday).replace(/ \d{4}$/, "")) + "</span>" : "") + (u.sex ? ' · <span class="nw">' + SEXN[u.sex] + "</span>" : "") + "</div></div>" + ic("chev", "chev") + "</div></div>";
  h += "</div></div>";
  $("#main").innerHTML = h;
  newsAdmin($("#pnews"));
  const M = $("#main"), busy = async (b, fn) => { b.disabled = true; try { await fn(); } catch (x) { fail(x); b.disabled = false; } };
  const unlink = async (uid, name) => { if ((await ask("Отвязать " + name + " от MAX? Сам ящик останется."))) call("adm_unlink", { uid: uid }).then(() => { toast("Отвязано"); vPeople(); }, fail); };
  M.querySelectorAll("[data-rm]").forEach((b) => (b.onclick = async () => {
    const k = b.dataset.rm; if (k === mode) return;
    if (k === "open" && !(await ask("Открыть регистрацию для всех? Любой, кто найдёт бота в MAX, сможет сразу создать себе ящик."))) return;
    try { await call("adm_regmode", { mode: k }); hap("s"); toast(k === "open" ? "Открытая регистрация включена" : k === "req" ? "Регистрация по заявкам" : "Регистрация закрыта"); vPeople(); } catch (x) { fail(x); }
  }));
  M.querySelectorAll("[data-ok]").forEach((b) => (b.onclick = () => regApprove(b, vPeople)));
  if ($("#rwrow")) $("#rwrow").onclick = async () => {
    if (d.reg.web && !(await ask("Выключить регистрацию на сайте? Вход на сайт по паролю останется."))) return;
    if (!d.reg.web && !(await ask("Разрешить регистрацию на сайте? При открытой регистрации любой сможет создать ящик без MAX — не больше 3 с одного IP в сутки."))) return;
    try { const r = await call("adm_regweb"); hap("s"); toast(r.web ? "Регистрация на сайте включена" : "Регистрация на сайте выключена"); vPeople(); } catch (x) { fail(x); }
  };
  M.querySelector("#rqrow").onclick = () => {
    const m = sheet("<h3>" + ic("gauge") + ' Размер новых ящиков</h3><p class="muted">Такой размер получат ящики, созданные через бота: по заявке, приглашению или открытой регистрации. При одобрении заявки можно выбрать другой.</p><div id="rqq"></div><div class="btns"><button id="rqsv">Сохранить</button></div>');
    const qp = qPicker(m.querySelector("#rqq"), d.reg.quota || 0, null);
    m.querySelector("#rqsv").onclick = async () => { const q = qp.val(); if (!Number.isInteger(q)) return toast("Укажите размер в ГБ", true); try { const r = await call("adm_regquota", { gb: q }); m.close(); toast(r.message); vPeople(); } catch (x) { fail(x); } };
  };
  M.querySelectorAll("[data-no]").forEach((b) => (b.onclick = async () => { if ((await ask("Отклонить заявку? Человеку придёт сообщение."))) busy(b, async () => { await call("adm_regno", { id: b.dataset.no }); toast("Заявка отклонена"); vPeople(); }); }));
  M.querySelectorAll("[data-cp]").forEach((b) => (b.onclick = () => copyText(b.dataset.cp, "Ссылка скопирована")));
  M.querySelectorAll("[data-sh]").forEach((b) => (b.onclick = () => share("Почтовый ящик на " + ME.host + ": откройте ссылку в MAX, бот создаст ящик.", b.dataset.sh)));
  M.querySelectorAll("[data-del]").forEach((b) => (b.onclick = async () => { if ((await ask("Удалить приглашение? Ссылка перестанет работать."))) busy(b, async () => { await call("adm_invdel", { code: b.dataset.del }); toast("Приглашение удалено"); vPeople(); }); }));
  M.querySelectorAll("[data-ul]").forEach((b) => (b.onclick = () => unlink(b.dataset.ul, b.dataset.un)));
  M.querySelectorAll("[data-qr]").forEach((b) => (b.onclick = () => qrSheet(b.dataset.qr)));
  M.querySelectorAll("[data-uu]").forEach((x) => (x.onclick = () => {
    if (x.dataset.open) return swClose(x);
    const m = sheet('<div style="display:flex;gap:12px;align-items:center">' + avatar(x.dataset.un, x.dataset.ua) + '<div style="min-width:0"><h3 style="margin:0">' + e(x.dataset.un) + '</h3><div class="muted">' + e(x.dataset.ua) + '</div></div></div><p class="muted">Ящик привязан к MAX: человек управляет им через бота. Отвязка не удаляет ящик.</p><div class="btns"><button class="danger" id="uu">' + ic("x") + "Отвязать от MAX</button></div>");
    m.querySelector("#uu").onclick = () => { m.close(); unlink(x.dataset.uu, x.dataset.un); };
  }));
  $("#ia").onclick = () => busy($("#ia"), async () => {
    const r = await call("adm_invadd", { domain: $("#idom").value, n: Number($("#in").value), days: Number($("#idy").value) });
    invCreated(r);
    vPeople();
  });
  bindSwipe(M);
}
let UNREAD = 0;
function setUnread(n) { UNREAD = Math.max(0, Number(n) || 0); setBadge(UNREAD, document.querySelector('.tabs button[data-t="mail"]') ? "mail" : "my"); }
function setBadge(n, t) {
  const b = document.querySelector('.tabs button[data-t="' + (t || "people") + '"]') || (t ? null : document.querySelector('.tabs button[data-t="adm"]')) || (t === "my" ? document.querySelector('.tabs button[data-t="mine"]') : null); if (!b) return;
  let i = b.querySelector(".badge");
  if (!n) { if (i) i.remove(); return; }
  if (!i) { i = document.createElement("i"); i.className = "badge"; b.appendChild(i); }
  if (i.textContent !== String(n > 99 ? "99+" : n)) { i.textContent = n > 99 ? "99+" : n; i.classList.remove("bump"); void i.offsetWidth; i.classList.add("bump"); }
}
