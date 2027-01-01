// ---------- Пользователи: заявки, приглашения, пользователи MAX (администратор)
const fmtD = (ts) => { const d = new Date(ts * 1000); return String(d.getDate()).padStart(2, "0") + "." + String(d.getMonth() + 1).padStart(2, "0") + "." + d.getFullYear(); };
let PTAB = "";
async function vPeople() {
  const d = await call("adm_users");
  setBadge(d.requests.length);
  const touch = "ontouchstart" in window;
  const RM = { open: ["Открытая", "Любой, кто найдёт бота в MAX, сразу получает ящик — один на человека, не больше " + d.reg.dmax + " в сутки" + (d.reg.mode === "open" ? " (сегодня: " + d.reg.today + ")" : "") + ". Привязка уже существующего ящика — всё равно по вашему подтверждению."],
    req: ["По заявкам", "Человек просит ящик в боте, вы создаёте или отклоняете — здесь и на «Обзоре»."], off: ["Закрыта", "Ящики через бота — только по приглашениям."] };
  const mode = d.reg.mode || (d.reg.on ? "req" : "off");
  // Вкладки внутри страницы: заявки, приглашения, пользователи MAX, новости, регистрация
  const PT = [["req", "userp", "Заявки", d.requests.length], ["inv", "ticket", "Приглашения", d.invites.length], ["users", "user", "Пользователи", d.users.length + (d.others || []).length], ["reg", "sliders", "Регистрация", 0]];
  if (!PT.some((x) => x[0] === PTAB)) PTAB = d.requests.length ? "req" : "users";
  let h = '<div class="seg ptabs" role="tablist">' + PT.map((x) => '<button role="tab" data-pt="' + x[0] + '" class="' + (x[0] === PTAB ? "on" : "") + '">' + ic(x[1]) + "<span>" + x[2] + "</span>" + (x[3] ? ' <span class="cnt' + (x[0] === "req" ? " bad" : "") + '">' + x[3] + "</span>" : "") + "</button>").join("") + "</div>";
  const sec = (k, html) => '<div class="ptp" data-pp="' + k + '"' + (k === PTAB ? "" : " hidden") + ">" + html + "</div>";
  h += '<div class="ppg" data-p="' + PTAB + '"><div class="ppm1">';
  h += sec("reg", '<div class="card"><h2>Регистрация через бота</h2><div class="seg" style="margin-bottom:8px">' + ["open", "req", "off"].map((k) => '<button class="' + (k === mode ? "on" : "") + '" data-rm="' + k + '">' + RM[k][0] + "</button>").join("") + "</div>" +
    regSteps(mode, d) +
    '<div class="muted"' + (mode === "open" ? ' style="color:var(--warn)"' : "") + ">" + e(RM[mode][1]) + "</div>" +
    '<div class="row tap" id="rwrow"><span class="k">Регистрация на сайте' + (d.reg.url ? '<div class="muted" style="font-size:12px">' + e(d.reg.url) + "</div>" : "") + '</span><span class="v"><span class="swv' + (d.reg.web ? " on" : "") + '" role="switch" aria-checked="' + !!d.reg.web + '"><i></i></span></span></div>' +
    '<div class="row"><span class="k">Домены</span><span class="v">' + e(d.reg.domains.join(", ")) + "</span></div>" +
    '<div class="row tap" id="rqrow"><span class="k">Размер нового ящика</span><span class="v">' + qLabel(d.reg.quota) + " " + ic("chev", "chev") + "</span></div></div>");
  let rh = '<div class="card"><h2>Заявки' + (d.requests.length ? ": " + d.requests.length : "") + '</h2><div class="list rqs">';
  if (!d.requests.length) rh += empty("userp", "Заявок нет", mode === "req" ? "Когда кто-то попросит ящик в боте, заявка появится здесь и на «Обзоре»." : "Сейчас регистрация «" + RM[mode][0].toLowerCase() + "» — заявки приходят только в режиме «По заявкам» и при привязке своего ящика.");
  for (const r of d.requests)
    rh += '<div class="rq rqc">' + '<div class="t"><div class="rqt">' + avatar(r.name, r.addr) + '<div class="rqn"><b>' + e(r.name || "без имени") + '</b><span class="muted">' + ic("clock") + ago(r.ts) + '</span></div><span class="pill' + (r.kind === "link" ? "" : " ok") + '">' + (r.kind === "link" ? "привязка" : "новый ящик") + "</span></div>" +
      '<div class="rqa">' + ic(r.kind === "link" ? "link" : "mail") + "<span>" + (r.addr ? e(r.addr) : '<span class="muted">адрес выберете при создании</span>') + "</span></div>" +
      '<div class="act"><button data-ok="' + e(r.id) + '" data-k="' + e(r.kind) + '" data-n="' + e(r.name || "") + '" data-a="' + e(r.addr) + '">' + ic("ok") + (r.kind === "link" ? "Привязать" : "Создать") + '</button><button class="sec" data-no="' + e(r.id) + '">' + ic("x") + "Отклонить</button></div></div></div>";
  if (d.requests.length) rh += '</div><div class="muted rqh">' + ic("help") + "Создать — ящик появится сразу, человеку придёт сообщение. Отклонить — заявка удалится.";
  h += sec("req", rh + "</div></div>" + peopleMore(d));
  let ih = d.invites.length ? '<div class="invs">' + d.invites.map(invCard).join("") + "</div>" : '<div class="card">' + empty("ticket", "Приглашений нет", "По приглашению ящик создаётся сразу, без вашего подтверждения. Создайте первое ниже.") + "</div>";
  ih += '<div class="card"><h2>' + ic("plus") + ' Новое приглашение</h2><div id="invform">' + invForm(d.domains) + "</div>" +
    '<div class="btns"><button id="ia">' + ic("ticket") + "Создать приглашение</button></div></div>" +
    '<div class="iv2">' + tipCard("Как работает приглашение", [["share", "Отправьте ссылку или QR-код", "в чат, на бумаге, на экране"], ["user", "Человек придумает адрес и пароль", "домен — из отмеченных вами"], ["check", "Ящик готов сразу", "подтверждать заявку не нужно"]]) + peopleMore(d) + "</div>";
  h += sec("inv", ih);
  // Все, у кого есть ящик: привязанные к MAX, с сайта и созданные вручную
  const OT = d.others || [], SRC = { web: ["globe", "с сайта", "Зарегистрирован на сайте, без MAX"], bot: ["zap", "через бота", "Ящик получен через бота, сейчас к MAX не привязан"], adm: ["pen", "создан вручную", "Ящик создал администратор"] };
  const uinf = (u) => (u.bday ? ' · <span class="nw">🎂 ' + e(fmtBday(u.bday).replace(/ \d{4}$/, "")) + "</span>" : "") + (u.sex ? ' · <span class="nw">' + SEXN[u.sex] + "</span>" : "");
  let uh = '<div class="card"><div class="chead"><h2>Пользователи' + (d.users.length + OT.length ? hcnt(d.users.length + OT.length) : "") + "</h2>" + (touch && d.users.length && hintOn("ussw") ? '<span class="muted">← смахните строку</span>' : "") + '</div><div class="list">';
  if (!d.users.length && !OT.length) uh += empty("user", "Пока никого", "Пользователи появятся здесь, когда получат ящик: через бота, на сайте или от вас.");
  for (const u of d.users)
    uh += '<div class="swr"><div class="swa"><button class="sa1" data-ul="' + e(u.uid) + '" data-un="' + e(u.name || u.addr) + '">' + ic("x") + 'Отвязать</button><button class="sa2 sdel" data-ud="' + e(u.uid) + '" data-un="' + e(u.name || u.addr) + '" data-ua="' + e(u.addr) + '">' + ic("trash") + "Удалить</button></div>" +
      '<div class="li swc" data-uu="' + e(u.uid) + '" data-un="' + e(u.name || u.addr) + '" data-ua="' + e(u.addr) + '">' + avatar(u.name, u.addr, u.ph) + '<div class="t"><div class="a">' + e(u.name || "без имени") + " " + MXI(u.name) + (u.watch ? ' <span class="pill">уведомления</span>' : "") + '</div><div class="muted">' + e(u.addr) + " · с " + fmtD(u.ts) + uinf(u) + "</div></div>" + ic("chev", "chev") + "</div></div>";
  for (const u of OT) { const k = SRC[u.src] || SRC.adm;
    uh += '<div class="swr"><div class="li" data-ob="' + e(u.addr) + '">' + avatar(u.name, u.addr, u.ph) + '<div class="t"><div class="a">' + e(u.name || u.addr.split("@")[0]) + ' <span class="lnkc ' + (u.src === "web" ? "webc" : "") + '" title="' + k[2] + '">' + ic(k[0]) + k[1] + '</span></div><div class="muted">' + e(u.addr) + (u.ts ? " · с " + fmtD(u.ts) : "") + uinf(u) + "</div></div>" + ic("chev", "chev") + "</div></div>"; }
  uh += "</div>" + (d.svcn ? '<div class="muted uhn">Служебные ящики (' + d.svcn + ") не показаны — они во вкладке «Ящики».</div>" : "");
  h += sec("users", uh + "</div>") + '</div><aside class="ppa">' + peopleInv(d) + "</aside></div>";
  $("#main").innerHTML = h;
  invQrs($("#main"));
  $("#main").querySelectorAll("[data-ptgo]").forEach((b) => (b.onclick = () => { const t = $('#main [data-pt="' + b.dataset.ptgo + '"]'); if (t) t.click(); window.scrollTo(0, 0); }));
  $("#main").querySelectorAll("[data-pt]").forEach((b) => (b.onclick = () => {
    PTAB = b.dataset.pt; hap("s"); $("#main .ppg").dataset.p = PTAB;
    $("#main").querySelectorAll("[data-pt]").forEach((x) => x.classList.toggle("on", x === b));
    $("#main").querySelectorAll("[data-pp]").forEach((x) => (x.hidden = x.dataset.pp !== PTAB));
  }));
  const M = $("#main"), busy = async (b, fn) => { b.disabled = true; try { await fn(); } catch (x) { fail(x); b.disabled = false; } };
  const unlink = async (uid, name) => { if ((await ask("Отвязать " + name + " от MAX? Сам ящик останется."))) call("adm_unlink", { uid: uid }).then(() => { toast("Отвязано"); vPeople(); }, fail); };
  M.querySelectorAll("[data-ob]").forEach((b) => (b.onclick = () => { hap("s"); boxSheet(b.dataset.ob); }));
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
  M.querySelectorAll("[data-sh]").forEach((b) => (b.onclick = () => share("Почтовый ящик: откройте ссылку в MAX, бот создаст ящик.", b.dataset.sh)));
  M.querySelectorAll("[data-del]").forEach((b) => (b.onclick = async () => { if ((await ask("Удалить приглашение? Ссылка перестанет работать."))) busy(b, async () => { await call("adm_invdel", { code: b.dataset.del }); toast("Приглашение удалено"); vPeople(); }); }));
  M.querySelectorAll("[data-ul]").forEach((b) => (b.onclick = () => unlink(b.dataset.ul, b.dataset.un)));
  // Удаление пользователя: его ящик и все привязанные к нему ящики удаляются безвозвратно; подтверждение — вписать адрес
  const userDel = async (uid, name, addr) => {
    hap("w");
    const ty = await askTyped("Удалить " + name + "?", "Безвозвратно удалятся пользователь и все его ящики со всеми письмами, папками, календарями и контактами. Вернуть можно только из резервной копии сервера.", addr, "Удалить");
    if (ty === null) return;
    try { const z = await call("adm_userdel", { uid: uid, typed: ty }); hap("s"); toast("Удалено ящиков: " + (z.deleted || 0)); vPeople(); } catch (x) { fail(x); }
  };
  M.querySelectorAll("[data-ud]").forEach((b) => (b.onclick = () => userDel(b.dataset.ud, b.dataset.un, b.dataset.ua)));
  M.querySelectorAll("[data-qr]").forEach((b) => (b.onclick = () => qrSheet(b.dataset.qr)));
  M.querySelectorAll("[data-uu]").forEach((x) => (x.onclick = () => {
    if (x.dataset.open) return swClose(x);
    const m = sheet('<div style="display:flex;gap:12px;align-items:center">' + avatar(x.dataset.un, x.dataset.ua) + '<div style="min-width:0"><h3 style="margin:0">' + e(x.dataset.un) + '</h3><div class="muted">' + e(x.dataset.ua) + '</div></div></div><p class="muted">Ящик привязан к MAX: человек управляет им через бота. Отвязка не удаляет ящик.</p><div class="btns"><button class="danger" id="uu">' + ic("x") + 'Отвязать от MAX</button><button class="danger" id="ud">' + ic("trash") + "Удалить с ящиками</button></div>");
    m.querySelector("#ud").onclick = () => { m.close(); userDel(x.dataset.uu, x.dataset.un, x.dataset.ua); };
    m.querySelector("#uu").onclick = () => { m.close(); unlink(x.dataset.uu, x.dataset.un); };
  }));
  const ivVal = invFormBind($("#invform"));
  $("#ia").onclick = () => busy($("#ia"), async () => {
    const r = await call("adm_invadd", ivVal());
    invCreated(r);
    vPeople();
  });
  bindSwipe(M);
}
let UNREAD = 0;
function setUnread(n) { UNREAD = Math.max(0, Number(n) || 0); setBadge(UNREAD, document.querySelector('.tabs button[data-t="mail"]') ? "mail" : "my", "acc"); tabUnread(UNREAD); }
// Непрочитанные ящика входа (приходят с профилем): число у «Почты» — выбранного ящика, остальные ящики — точкой
function setMeUnread(n) {
  accLoad();
  if (!MYACC) return setUnread(n);
  setUnread(UNREAD || (BC.of("accnt") || {})[MYACC] || 0); setOther(n);
}
let OTHR = 0;
function setOther(n) {
  if (n !== undefined) OTHR = Math.max(0, Number(n) || 0);
  const b = document.querySelector('.tabs button[data-t="mail"]'); if (!b) return;
  let d = b.querySelector(".mdot");
  if (!OTHR) { if (d) d.remove(); return; }
  if (!d) { d = document.createElement("em"); d.className = "mdot"; b.querySelector(".tn").after(d); }
  d.title = "В других ящиках непрочитанных: " + OTHR;
}
// Сайт в браузере: число непрочитанных в заголовке вкладки и кружок на значке
function tabUnread(n) {
  if (INMAX() || PREVIEW) return;
  const t0 = tabUnread.t0 || (tabUnread.t0 = document.title.replace(/^\(\d+\+?\)\s*/, ""));
  document.title = (n ? "(" + (n > 99 ? "99+" : n) + ") " : "") + t0;
  const ln = document.querySelector('link[rel="icon"]'); if (!ln) return;
  if (!tabUnread.h0) tabUnread.h0 = ln.href;
  if (!n) { ln.href = tabUnread.h0; return; }
  const im = tabUnread.im || (tabUnread.im = new Image());
  const draw = () => {
    try {
      const c = document.createElement("canvas"); c.width = c.height = 64;
      const x = c.getContext("2d"); x.drawImage(im, 0, 0, 64, 64);
      const s = n > 99 ? "99" : String(n), r = s.length > 1 ? 19 : 16;
      x.fillStyle = "#ef4444"; x.beginPath(); x.arc(64 - r, r, r, 0, Math.PI * 2); x.fill();
      x.fillStyle = "#fff"; x.font = "bold " + (s.length > 1 ? 22 : 26) + "px sans-serif"; x.textAlign = "center"; x.textBaseline = "middle"; x.fillText(s, 64 - r, r + 1);
      ln.href = c.toDataURL("image/png");
    } catch (y) { /* значок без кружка */ }
  };
  if (im.complete && im.naturalWidth) draw(); else { im.onload = draw; if (!im.src) im.src = tabUnread.h0; }
}
// Значок: без класса — красный (сбой), warn — жёлтый, acc — фирменный (обычное: письма, заявки), info — серый
function setBadge(n, t, cls) {
  if (cls === undefined && !t) cls = "acc";
  const b = document.querySelector('.tabs button[data-t="' + (t || "people") + '"]') || (t ? null : document.querySelector('.tabs button[data-t="adm"]')) || (t === "my" ? document.querySelector('.tabs button[data-t="mine"]') : null); if (!b) return;
  let i = b.querySelector(".badge");
  if (!n) { if (i) i.remove(); return; }
  if (!i) { i = document.createElement("i"); b.appendChild(i); }
  i.className = "badge" + (cls ? " " + cls : "") + (i.classList.contains("bump") ? " bump" : "");
  if (i.textContent !== String(n > 99 ? "99+" : n)) { i.textContent = n > 99 ? "99+" : n; i.classList.remove("bump"); void i.offsetWidth; i.classList.add("bump"); }
}
