// ---------- Регистрация: свой ящик прямо в мини-приложении
async function vReg() {
  const M = $("#main");
  M.innerHTML = SK.card(4);
  let r;
  const isPv = !!(PREVIEW && PREVIEW.reg), PA = isPv ? { pv: true } : {};
  try { r = await call("regmeta", PA); } catch (x) { M.innerHTML = errBox(x.message); if ($("#rt")) $("#rt").onclick = vReg; return; }
  if (isPv) {
    const real = r.mode;
    PREVIEW.mode = PREVIEW.mode || real;
    if (PREVIEW.mode === "pend") { r.pend = "ivan.petrov@" + (r.domains[0] || "example.ru"); r.pkind = "new"; } else r.mode = PREVIEW.mode;
    r.realMode = real;
  }
  const first = (ME.name || "").split(" ")[0];
  let dom = r.domains[0] || "";
  const open = r.mode === "open";
  let h = isPv ? '<div class="card"><div class="lbl" style="margin-top:0">Показать экран, когда регистрация…</div><div class="seg" id="pvm">' +
    [["open", "открыта"], ["req", "по заявкам"], ["off", "закрыта"], ["pend", "заявка ждёт"]].map(([k, t]) => '<button data-pm="' + k + '" class="' + (k === PREVIEW.mode ? "on" : "") + '">' + t + (k === r.realMode ? " •" : "") + "</button>").join("") +
    '</div><div class="muted" style="margin-top:8px">• — так сейчас настроено. Это просмотр: проверка адреса работает, а создать ящик или отправить заявку отсюда нельзя.</div></div>' : "";
  h += '<div class="hero rghero"><div class="rgic">' + ic("mail") + '</div><div class="a">' + (first ? "Здравствуйте, " + e(first) + "!" : "Добро пожаловать!") + '</div><div class="h">Почта ' + r.domains.map((d) => "@" + e(d)).join(", ") + " — ящик за минуту</div></div>";
  if (r.pend) {
    h += '<div class="card st-warn"><div class="status"><span class="ic">…</span><div><b>' + (r.pkind === "link" ? "Запрос на привязку отправлен" : "Заявка отправлена") + '</b><div class="muted">' + e(r.pend) + "</div></div></div>" +
      '<div class="muted" style="margin-top:10px">Администратор уже получил её. Как только одобрит — логин и пароль придут в бот MAX, а здесь откроется ваш ящик.</div><div class="btns"><button class="sec" id="rr">' + ic("refresh") + "Проверить</button></div></div>";
  } else if (r.mode === "off") {
    h += '<div class="card">' + empty("lock", "Ящики выдаются по приглашению", "Попросите у администратора ссылку-приглашение: по ней ящик создастся сразу, без ожидания.") + "</div>";
  } else {
    if (r.inv) h += '<div class="invb">' + ic("ticket") + "<div><b>Вас пригласили в почту " + invDomsH({ domains: r.domains }) + "</b><small>" + (r.domains.length > 1 ? "Выберите домен ниже · ящик создастся" : "Ящик создастся") + " сразу, без ожидания · мест: " + r.inv.left + " · до " + fmtD(r.inv.exp).slice(0, 5) + "</small></div></div>";
    h += '<div class="card rgf"><div class="rsteps"><span class="on">1</span><i></i><span>2</span><i></i><span>3</span></div><h2>Новый почтовый ящик</h2>' +
      (r.domains.length > 1 ? '<div class="lbl">Домен</div><div class="seg" id="rd">' + r.domains.map((d, i) => '<button data-d="' + e(d) + '" class="' + (i ? "" : "on") + '">@' + e(d) + "</button>").join("") + "</div>" : "") +
      '<div class="lbl">Адрес</div><label class="rgin"><input id="rl" autocomplete="off" autocapitalize="off" autocorrect="off" spellcheck="false" maxlength="40" placeholder="ivan.petrov"><span class="rdom">@' + e(dom) + "</span></label>" +
      '<div class="rst" id="rst"></div><div class="chips" id="rsg"></div>' +
      '<div class="lbl">Как подписывать письма</div><input id="rn" maxlength="60" value="' + e(r.name || "") + '" placeholder="Имя и фамилия">' +
      '<div class="rgpv" id="rpv"></div>' + regAbout() +
      '<div class="rgnote">' + (open ? ic("zap") + "<span>Ящик создастся сразу — логин и пароль покажу здесь и пришлю в бот</span>" : ic("clock") + "<span>Заявку подтвердит администратор — ответ придёт в бот MAX</span>") + "</div>" +
      (r.quota ? '<div class="rgnote">' + ic("disk") + "<span>Размер ящика — " + r.quota + " ГБ</span></div>" : "") +
      '<div class="btns"><button class="big" id="rgo" disabled>' + (open ? ic("check") + "Создать ящик" : ic("send") + "Отправить заявку") + "</button></div></div>";
  }
  if (!r.pend) h += '<div class="card"><div class="li" id="rlk">' + '<span class="tic">' + ic("userp") + '</span><div class="t"><div class="a">У меня уже есть ящик</div><div class="muted">привязать его к MAX — подтвердит администратор</div></div>' + ic("chev", "chev") + "</div></div>";
  M.innerHTML = h;
  if (isPv) M.querySelectorAll("[data-pm]").forEach((b) => (b.onclick = () => { PREVIEW.mode = b.dataset.pm; hap("s"); vReg(); }));
  if ($("#rr")) $("#rr").onclick = async () => { if (isPv) return vReg(); ME = await call("me"); if (ME.role !== "none") boot(); else vReg(); };
  if ($("#rlk")) $("#rlk").onclick = regLink;
  const L = $("#rl");
  if (!L) return;
  const N = $("#rn"), st = $("#rst"), go2 = $("#rgo"), sg = $("#rsg");
  let ok = false, tm = 0, seq = 0;
  const pv = () => { const a = (L.value || "имя") + "@" + dom, nm = N.value.trim() || a; $("#rpv").innerHTML = '<span class="muted">Так увидят ваши письма:</span><div class="rgfrom">' + avatar(nm, a) + '<div style="min-width:0"><b>' + e(nm) + '</b><div class="muted">' + e(a) + "</div></div></div>"; };
  const steps = (n) => document.querySelectorAll(".rsteps span").forEach((x, i) => x.classList.toggle("on", i < n));
  const chk = () => {
    const v = L.value; ok = false; go2.disabled = true; pv();
    if (!v) { st.className = "rst"; st.textContent = ""; steps(1); return; }
    st.className = "rst wait"; st.textContent = "Проверяю…";
    clearTimeout(tm);
    const my = ++seq;
    tm = setTimeout(async () => {
      try {
        const c = await call("regcheck", Object.assign({ login: v, dom: dom }, PA));
        if (my !== seq) return;
        ok = c.ok; go2.disabled = !ok;
        st.className = "rst " + (ok ? "ok" : "bad"); st.innerHTML = ic(ok ? "check" : "x") + "<span></span>"; st.lastChild.textContent = ok ? c.addr + " свободен" : c.msg;
        steps(ok ? 2 : 1); if (ok) hap("s");
      } catch (x) { if (my === seq) { st.className = "rst bad"; st.textContent = x.message; } }
    }, 450);
  };
  const sugs = (list) => {
    sg.innerHTML = list.length ? '<span class="muted">Свободны:</span>' + list.map((x) => '<button class="chip" data-s="' + e(x) + '">' + e(x) + "</button>").join("") : "";
    sg.querySelectorAll("[data-s]").forEach((b) => (b.onclick = () => { L.value = b.dataset.s; hap("s"); chk(); }));
  };
  sugs(r.sug || []);
  L.addEventListener("input", () => { const c = L.value.toLowerCase().replace(/\s+/g, "").replace(/@.*$/, ""); if (c !== L.value) L.value = c; chk(); });
  N.addEventListener("input", pv);
  if ($("#rd")) $("#rd").querySelectorAll("[data-d]").forEach((b) => (b.onclick = async () => {
    dom = b.dataset.d; $(".rdom").textContent = "@" + dom; hap("s");
    $("#rd").querySelectorAll("[data-d]").forEach((x) => x.classList.toggle("on", x === b));
    chk();
    try { sugs((await call("regsug", Object.assign({ dom: dom }, PA))).sug); } catch (x) { sugs([]); }
  }));
  pv();
  regAboutBind(M);
  go2.onclick = async () => {
    if (!ok) return;
    go2.disabled = true;
    try {
      const res = await call("regdo", Object.assign({ login: L.value, dom: dom, name: N.value.trim() }, regAboutVal(M)));
      steps(3);
      if (res.st === "new") regDone(res, !!r.nc); else { toast("Заявка отправлена"); vReg(); }
    } catch (x) { fail(x); go2.disabled = false; chk(); }
  };
}
// «О себе» в форме регистрации: дата рождения и пол, необязательно
const regAbout = () => '<details class="rgab"><summary>' + ic("gift") + 'О себе — необязательно</summary><div class="muted">Дата рождения — бот поздравит вас в этот день. Видите вы и администратор.</div>' +
  '<div class="lbl">Дата рождения</div>' + bdayIn("rgb", "") + '<div class="lbl">Пол</div>' + sexSeg("", "rgs") + "</details>";
const regAboutBind = (M) => segPick(M, "#rgs", "data-sx");
const regAboutVal = (M) => { const b = M.querySelector("#rgb"); return b ? { bday: bdayVal(M, "rgb"), sex: segVal(M, "#rgs", "sx") } : {}; };
// Ящик создан: праздник, пароль один раз, дальше — настройка
function regDone(res, nc) {
  const M = $("#main");
  M.innerHTML = '<div class="card rgok"><div class="cft">' + Array.from({ length: 26 }, (_, i) => '<i style="left:' + ((i * 37) % 100) + "%;animation-delay:" + ((i % 7) * 0.09).toFixed(2) + "s;background:hsl(" + ((i * 47) % 360) + ',80%,60%)"></i>').join("") + "</div>" +
    '<div class="eic big">' + ic("check") + '</div><h2>Ящик готов!</h2><div class="big">' + e(res.addr) + "</div>" +
    '<div class="cp" data-c="' + e(res.addr) + '"><div style="min-width:0"><div class="k">Логин</div><div class="v mono">' + e(res.addr) + "</div></div>" + ic("copy") + "</div>" +
    '<div class="cp" data-c="' + e(res.password) + '"><div style="min-width:0"><div class="k">Пароль — показывается один раз</div><div class="v mono">' + e(res.password) + "</div></div>" + ic("copy") + "</div>" +
    '<div class="muted" style="margin:10px 2px 0">Логин и пароль также отправлены вам в бот MAX. Сохраните пароль в надёжном месте.' + (nc ? " С ним же входите в веб-почту." : "") + "</div>" +
    '<div class="btns"><button class="big" id="rgn">' + ic("chev") + "Перейти в ящик</button></div></div>";
  hap("n", "success");
  M.querySelectorAll("[data-c]").forEach((x) => (x.onclick = () => copyText(x.dataset.c, "Скопировано")));
  $("#rgn").onclick = async () => { try { ME = await call("me"); } catch (x) { return fail(x); } boot(); if (ME.box) setTimeout(() => go("setup"), 50); };
}
function regLink() {
  const m = sheet("<h3>" + ic("userp") + ' Привязать свой ящик</h3><p class="muted">Ящик на этом сервере, который у вас уже есть. Введите его пароль — так видно, что ящик ваш. Один ящик привязывается только к одному человеку.</p>' +
    '<div class="lbl">Адрес</div><input id="lka" type="email" autocapitalize="off" autocomplete="username" placeholder="ivan@' + e((ME.mdoms || [])[0] || ME.host.replace(/^mail\./, "")) + '"><div class="rst" id="lkst"></div>' +
    '<div class="lbl">Пароль от ящика</div><input id="lkp" type="password" autocomplete="current-password" placeholder="пароль"><div class="btns"><button class="big" id="lks" disabled>' + ic("ok") + "Привязать</button></div>" +
    '<div class="muted" style="margin-top:12px;text-align:center"><a href="#" id="lkr">Не помню пароль — попросить администратора</a></div>');
  const A = m.querySelector("#lka"), P = m.querySelector("#lkp"), B = m.querySelector("#lks"), st = m.querySelector("#lkst");
  let ok = false, seq = 0, tm = 0;
  const upd = () => { B.disabled = !(ok && P.value); };
  const chk = async () => {
    const v = A.value.trim().toLowerCase(), my = ++seq;
    ok = false; upd();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(v)) { st.className = "rst"; st.textContent = ""; return; }
    st.className = "rst wait"; st.textContent = "Проверяю…";
    try {
      const r = await call("reglinkchk", { addr: v });
      if (my !== seq) return;
      ok = r.ok; st.className = "rst " + (r.ok ? "ok" : "bad"); st.innerHTML = r.ok ? ic("check") + "Ящик найден — введите его пароль" : ic("x") + e(r.msg); upd();
    } catch (x) { if (my === seq) { st.className = "rst bad"; st.textContent = x.message; } }
  };
  A.oninput = () => { clearTimeout(tm); tm = setTimeout(chk, 450); };
  P.oninput = upd;
  P.onkeydown = (ev) => { if (ev.key === "Enter" && !B.disabled) B.click(); };
  B.onclick = async () => {
    B.disabled = true;
    try {
      const r = await call("reglink", { addr: A.value.trim(), pass: P.value });
      P.value = ""; m.close(); hap("n", "success"); toast("Ящик " + r.addr + " привязан");
      ME = await call("me"); boot(); if (ME.box) setTimeout(() => go("my"), 50);
    } catch (x) { P.value = ""; fail(x); upd(); P.focus(); }
  };
  m.querySelector("#lkr").onclick = async (ev) => {
    ev.preventDefault();
    if (!ok) return toast("Сначала введите адрес ящика", true);
    try { await call("reglink", { addr: A.value.trim() }); m.close(); toast("Запрос отправлен — ответ придёт в бот"); vReg(); } catch (x) { fail(x); }
  };
  setTimeout(() => A.focus(), 300);
}
// Администратор со своим ящиком видит почту как все, а панель сервера — по кнопке «Админка»
let MODE = sget(SS, "jsm_mode");
const admMode = () => ME && ME.role === "admin" && !PREVIEW && (!ME.box || MODE === "adm");
function ownTabs() {
  if (admMode()) return ["dash", "events", "logins", "boxes", "people", "c_more", ME.box ? "mine" : "setup"];
  const tabs = ME.box ? ["my", "mail", "prof", "setup"] : ["setup"];
  if (ME.role === "dadmin" && ME.box) tabs.splice(2, 0, "dboxes");
  if (ME.role === "admin") tabs.push("adm");
  return tabs;
}
function setMode(m) {
  MODE = m; sset(SS, "jsm_mode", m); hap("s");
  $("#ttl").textContent = admMode() ? "Панель сервера" : appName();
  const tabs = ownTabs();
  setTabs(tabs); hdrX(); fab(admMode());
  setBadge(ME.requests || 0); setUnread(UNREAD || (MYACC ? 0 : ME.unread) || 0);
  go(tabs[0]);
}
// Боковое меню на компьютере: логотип, разделы со счётчиками, кто вошёл и версия внизу
// "1" — свернул сам, "0" — развернул сам, пусто — решает ширина окна: до 1100 px меню значками
let SBC = sget(LS, "jsm_sbc") || "";
const sbRail = () => SBC === "1" || (SBC !== "0" && window.innerWidth < 1100);
// В «Почте» папки раскрываются под её пунктом: меню остаётся развёрнутым, пока его не свернули сами или окно не узкое
let SBM = sget(LS, "jsm_sbm"), SBMP = null;
const sbInMail = () => !!SBMP && SBMP.isConnected;
function sbApply() { const n = sbInMail() && SBM ? SBM === "1" : sbRail(); if (document.body.classList.contains("sbc") === n) return; document.body.classList.toggle("sbc", n); setTimeout(() => posInd(true), 260); }
function sbToggle() {
  const n = !document.body.classList.contains("sbc");
  if (sbInMail()) { SBM = n ? "1" : "0"; sset(LS, "jsm_sbm", SBM); } else { SBC = n ? "1" : "0"; sset(LS, "jsm_sbc", SBC); }
  sbApply();
}
// Страница почты открылась или закрылась (m — null)
function sbMail(m) { SBMP = m; sbFolders(); sbApply(); }
// Папки открытой «Почты» — под её пунктом в меню; пункта нет (админка) или окно узкое — в самой странице, колонкой
function sbFolders() {
  const m = sbInMail() ? SBMP : null, w = m && m.sbm;
  document.querySelectorAll("#tabs .sbm").forEach((x) => { if (x !== w) x.remove(); });
  if (!w) return;
  const b = wide() ? document.querySelector('#tabs button[data-t="mail"]') : null, m3 = m.querySelector(".m3");
  m3.classList.toggle("one", !!b);
  w.firstChild.className = b ? "" : "seg";
  if (b) { if (b.nextElementSibling !== w) b.after(w); } else if (w.parentNode !== m3.firstChild) m3.firstChild.appendChild(w);
}
sbApply();
// Группы меню на компьютере сворачиваются по заголовку; выбранный пункт остаётся виден
// Пока человек не выбрал сам, «Настройки» и «Отчёты» свёрнуты: меню помещается на экран без прокрутки
let SBG = { cfg: true, rep: true }; try { SBG = Object.assign(SBG, JSON.parse(sget(LS, "jsm_sbg") || "{}")); } catch (x) { /* испорчено — по умолчанию */ }
const sbGroup = (g, title, inner) => '<div class="sbg' + (SBG[g] ? " cl" : "") + '" data-g="' + g + '"><button type="button" class="sbl sbgh" data-sg="' + g + '" aria-expanded="' + (SBG[g] ? "false" : "true") + '">' + "<span>" + e(title) + '</span><em class="sgn" hidden></em>' + ic("chev", "sgc") + "</button>" + inner + "</div>";
// Короткие подписи нижнего меню на телефоне
const TABSH = { setup: "Устройства", people: "Люди" };
const tabBtn = (t, icon) => '<button data-t="' + t + '"' + (["adm", "mine"].includes(t) ? ' class="sbx"' : "") + ' title="' + e(VIEWS[t][1]) + '"><b>' + (icon ? ic(icon) : '<svg viewBox="0 0 24 24" aria-hidden="true">' + ICO[t] + "</svg>") + '</b><span class="tn">' + (t === "c_more" ? '<span class="cmw">Все настройки</span><span class="cmn">Ещё</span>' : TABSH[t] ? '<span class="cmw">' + VIEWS[t][1] + '</span><span class="cmn">' + TABSH[t] + "</span>" : VIEWS[t][1]) + '</span><em class="tc" hidden></em></button>';
function setTabs(tabs) {
  const nav = $("#tabs"), logo = ($("#hd .logo") || {}).src || "";
  const adm = admMode(), nm = (PREVIEW ? PREVIEW.name || PREVIEW.a : ME.name) || ME.box || "Администратор";
  nav.innerHTML = '<div class="sbh">' + (logo ? '<span class="hatw"><img alt="" src="' + logo + '"></span>' : "") + '<div><b>' + e(appName()) + '</b><span>' + e(domsTxt(ME.mdoms)) + "</span></div></div>" +
    '<i class="tabind"></i>' + sbGroup("srv", adm ? "Сервер" : "Моя почта", tabs.filter((t) => !["adm", "mine", "c_more"].includes(t) && !(adm && t === "setup")).map((t) => tabBtn(t)).join("")) +
    (adm ? sbGroup("cfg", "Настройки", CFGM.map((c) => tabBtn(c[0], c[1])).join("")) + tabBtn("c_more", "more") + sbGroup("rep", "Отчёты", REP.map((r) => tabBtn(r[0], r[1])).join("")) : "") +
    tabs.filter((t) => ["adm", "mine"].includes(t) || (adm && t === "setup")).map((t) => tabBtn(t)).join("") +
    '<div class="sbf"><div class="sbu">' + avatar(nm, PREVIEW ? PREVIEW.a : ME.box || "", PREVIEW ? "" : (ME.prof && ME.prof.photo) || ME.mph || "", PREVIEW ? null : ME.prof && ME.prof.avc) + '<div><b>' + e(nm) + "</b><span>" + (ME.role === "admin" ? "Админ · " : "") + "v" + e(ME.version || "") + '</span></div>' + (ME.web && !PREVIEW ? '<button class="sbo" id="sbo" title="Выйти" aria-label="Выйти">' + ic("logout") + "</button>" : "") + '</div><button class="sbt" id="sbt" title="Свернуть меню">' + ic("chev") + "<span>Свернуть</span></button></div>";
  nav.hidden = false;
  nav.querySelectorAll("button[data-t]").forEach((b) => (b.onclick = () => { const t = b.dataset.t; if (t === "adm") return setMode("adm"); if (t === "mine") return setMode(""); if (t === "mail") return mailsPage(); if (t !== TAB || document.querySelector(".page")) go(t); }));
  if ($("#sbo")) $("#sbo").onclick = (ev) => { ev.stopPropagation(); webLogout(); };
  const su = nav.querySelector(".sbu"); if (su && !PREVIEW) { su.classList.add("sbuc"); su.title = "Мои ящики, профиль, выход"; su.onclick = () => { hap("s"); acctMenu(); }; }
  nav.querySelectorAll("[data-sg]").forEach((b) => (b.onclick = () => {
    const g = b.dataset.sg, box = b.parentNode; SBG[g] = !SBG[g]; sset(LS, "jsm_sbg", JSON.stringify(SBG));
    box.classList.toggle("cl", !!SBG[g]); b.setAttribute("aria-expanded", SBG[g] ? "false" : "true"); hap("s"); setTimeout(() => posInd(true), 30);
  }));
  $("#sbt").onclick = () => { sbToggle(); };
  sbFolders(); setOther();
  for (const k in CNT) setCnt(k, CNT[k]);
  if (adm) cfgBadges();
  FIRST = tabs[0];
}
// Серые счётчики в боковом меню: ящиков, людей
const CNT = {};
function setCnt(t, n) {
  CNT[t] = n;
  const c = document.querySelector('.tabs button[data-t="' + t + '"] .tc'); if (!c) return;
  c.hidden = !n; c.textContent = n > 999 ? "999+" : String(n || "");
}
function previewStart(addr, name) {
  PREVIEW = { a: addr, name: name || "" };
  const pv = $("#pvb");
  pv.innerHTML = ic("eye") + "<span>Как видит <b>" + e(addr) + '</b></span><button id="pvx">Выйти</button>';
  pv.hidden = false;
  $("#pvx").onclick = previewStop;
  $("#ttl").textContent = appName();
  $("#sub").textContent = domsTxt(ME.mdoms) || ME.host || "";
  setTabs(["my", "prof", "setup"]); hdrX();
  fab(false);
  hap("n", "success");
  go("my");
  onboard(false);
}
// Экран регистрации глазами человека, у которого ещё нет ящика
function previewReg() {
  PREVIEW = { a: "", name: "", reg: true };
  const pv = $("#pvb");
  pv.innerHTML = ic("eye") + '<span>Как видит <b>новый пользователь</b></span><button id="pvx">Выйти</button>';
  pv.hidden = false;
  $("#pvx").onclick = previewStop;
  $("#ttl").textContent = appName();
  $("#sub").textContent = domsTxt(ME.mdoms);
  $("#tabs").hidden = true;
  fab(false);
  hap("n", "success");
  scrollTo(0, 0);
  vReg();
}
function previewStop() {
  PREVIEW = null;
  $("#pvb").hidden = true;
  $("#tabs").hidden = false;
  $("#ttl").textContent = admMode() ? "Панель сервера" : appName();
  $("#sub").textContent = domsTxt(ME.mdoms) || ME.host || "";
  hdrX();
  setTabs(ownTabs());
  setBadge(ME.requests || 0);
  fab(admMode());
  go(FIRST);
}
async function pickPreview() {
  let list;
  try { list = (await call("boxes")).boxes; } catch (x) { return fail(x); }
  if (!list.length) return toast("Ящиков пока нет", true);
  const m = sheet("<h3>" + ic("eye") + " Чьими глазами посмотреть?</h3><div class=\"list\">" + list.map((b) => '<div class="li" data-pa="' + e(b.a) + '" data-pn="' + e(b.user || b.name || "") + '">' + avatar(b.name, b.a) + '<div class="t"><div class="a">' + e(b.a) + '</div><div class="muted">' + e(b.user || b.name || "") + "</div></div>" + ic("chev", "chev") + "</div>").join("") + "</div>");
  m.querySelectorAll("[data-pa]").forEach((x) => (x.onclick = () => { m.close(); previewStart(x.dataset.pa, x.dataset.pn); }));
}
start();
