// ---------- Админка: очередь, «Где письмо?», блокировки IP, восстановление ящика из бэкапа, «Что нового»,
// статистика, журнал действий, уведомления, массовые действия, помощники, шаблоны ящиков
const fmtTs = (t) => (t ? new Date(t * 1000).toLocaleString("ru-RU", { day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit" }) : "—");
// Отчёты в левом меню: [вкладка, значок, название]
const REP = [["r_stats", "chart", "Статистика"], ["r_trace", "search", "Где письмо?"], ["r_audit", "list", "Журнал действий"]];
let TRQ = "", HBN = null;

// Ответ чужого сервера — человеческими словами
function whyErr(s) {
  const t = String(s || "");
  const R = [
    [/5\.1\.1|user unknown|no such user|does not exist|mailbox unavailable|invalid recipient|recipient rejected|нет такого ящика/i, "Такого адреса у получателя нет — проверьте, как он написан"],
    [/5\.2\.2|quota|mailbox full|over quota|insufficient storage/i, "Ящик получателя переполнен — письмо примут, когда он освободит место"],
    [/dkim/i, "Не сошлась подпись DKIM — проверьте DKIM-записи в «Домены и DNS»"],
    [/spf/i, "Не прошла проверка SPF — проверьте SPF-запись домена"],
    [/dmarc/i, "Письмо не прошло DMARC: не сошлись SPF или DKIM"],
    [/ptr|reverse dns|rdns/i, "У IP сервера нет правильной PTR-записи — её настраивает провайдер"],
    [/spam|blocked|blacklist|block ?list|listed|reputation|policy|5\.7\.1/i, "Сервер получателя считает письмо спамом или IP сервера в чёрном списке"],
    [/greylist|try again later|temporar|4\d\d[ -]4\.\d\.\d/i, "Временный отказ — повторная попытка обычно проходит"],
    [/too many|rate limit|limit exceeded/i, "Слишком много писем подряд — получатель просит подождать"],
    [/timed? ?out|connection refused|could not connect|unreachable|connect error/i, "Сервер получателя не отвечает — Stalwart повторит попытку сам"],
    [/dns|resolve|lookup|nxdomain|no mx/i, "Домен получателя не найден в DNS — проверьте адрес"],
    [/tls|certificate/i, "Ошибка шифрования у сервера получателя — следующая попытка будет без проверки сертификата"],
  ];
  for (const [re, x] of R) if (re.test(t)) return x;
  return "";
}
const csvCell = (v) => { const s = String(v == null ? "" : v); return /[",;\n]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s; };
function csvSave(name, rows) {
  const b = new Blob(["\ufeff" + rows.map((r) => r.map(csvCell).join(";")).join("\r\n")], { type: "text/csv;charset=utf-8" }), u = URL.createObjectURL(b), a = document.createElement("a");
  a.href = u; a.download = name; document.body.appendChild(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(u), 60000);
}

// ---- Настройки: дополнительные карточки разделов ----
function cfgExtra(k, el, P) {
  P = P || {};
  if (!el) return;
  if (k === "c_mail") { const q = document.createElement("div"), b = document.createElement("div"); el.append(q, b); bigCard(b); return queueCard(q); }
  if (k === "c_guard") { const n = document.createElement("div"); el.appendChild(n); netCard(n, null, P.net); const a = document.createElement("div"); el.appendChild(a); avCard(a, P.av); const b = document.createElement("div"); el.appendChild(b); return ipsCard(b, P.ips); }
  if (k === "c_backup") return restoreCard(el, P.snaps);
  // «Обновления»: что нового в JS Mail и новости для пользователей; «Доступ»: адрес панели и помощники
  const sub = () => { const x = document.createElement("div"); el.appendChild(x); return x; };
  if (k === "c_upd") { newsCard($("#updl")); return newsAdmin(sub()); }
  if (k === "c_access") { { const z = document.createElement("div"); el.appendChild(z); recentActs(z, /^adm_(reg|inv|dadm|linkme|unlink|userdel|webhost|notif|mb:(link|unlink|pmust))/); } webHostCard(el.querySelector("[data-ap=adr]")); return dadmCard(el.querySelector("[data-ap=dad]")); }
}

// Свой адрес панели (mail.example.ru): DNS-запись с проверкой, подключение фоновой задачей
async function webHostCard(el) {
  let r; try { r = await call("adm_webhost"); } catch (x) { return; }
  const box = document.createElement("div"); el.appendChild(box);
  let pollT = 0, chkT = 0;
  const cp = (v, t) => '<button class="dcp" data-cp="' + e(v) + '" title="Скопировать ' + t + '" aria-label="Скопировать ' + t + '">' + ic("copy") + "</button>";
  const fld = (k, v, t) => '<div class="dfl"><span class="k">' + k + '</span><span class="v mono">' + e(v) + "</span>" + cp(v, t) + "</div>";
  const bindCp = () => box.querySelectorAll("[data-cp]").forEach((b) => (b.onclick = () => copyText(b.dataset.cp, "Скопировано")));
  const poll = () => {
    clearTimeout(pollT);
    pollT = setTimeout(async () => {
      if (!box.isConnected) return;
      try { r = await call0("adm_webhost"); } catch (x) { return poll(); }
      if (r.st && r.st.st === "run") return poll();
      if (r.st && r.st.st === "ok") { hap("n", "success"); doneFx(r.host ? "Адрес подключён" : "Свой адрес убран", r.host ? "https://" + r.host : r.app); }
      draw();
    }, 3000);
  };
  const dnsRow = (h, d) => {
    const s = !d ? ["", "", ""] : d.ok ? ["ok", "check", "Работает"] : d.cur ? ["warn", "x", "Стоит другое значение"] : ["bad", "plus", "Нужно добавить"];
    const zone = h.split(".").slice(1).join("."), name = h.split(".")[0];
    return '<div class="dnr whd s-' + (d ? (d.ok ? "ok" : d.cur ? "diff" : "miss") : "miss") + '"><div class="dnh"><span class="dtp">A</span><span class="dwh">адрес панели у регистратора ' + e(zone) + "</span>" +
      (d ? '<span class="dst ' + s[0] + '">' + ic(s[1]) + s[2] + "</span>" : '<span class="dst">' + ic("refresh", "spin") + "Проверяю</span>") + "</div>" +
      fld("Имя", name, "имя") + fld("Значение", r.ip || "IP сервера", "IP") +
      '<div class="muted dprh">Или CNAME: имя ' + e(name) + " → " + e(r.mh) + ". Запись появляется в интернете за 5–30 минут.</div>" +
      (d && d.cur && !d.ok ? '<div class="dcur">' + ic("x") + "<div><b>Сейчас в DNS:</b> " + e(d.cur) + " — замените на " + e(r.ip) + ".</div></div>" : "") + "</div>";
  };
  const draw = () => {
    const run = r.st && r.st.st === "run", fl = r.st && r.st.st === "fail" && r.st.h !== "off" ? r.st : null;
    if (run) {
      box.innerHTML = '<div class="card whc"><h2>' + ic("globe") + " Адрес панели</h2>" + '<div class="jp"><div class="jt"><span>' + (r.st.h === "off" ? "Убираю свой адрес" : "Подключаю " + e(r.st.h)) + '</span></div><div class="muted">Сайт в NPM и сертификат Let\'s Encrypt — до минуты. Итог придёт и в MAX.</div><div class="bar ind"><i style="width:30%"></i></div></div></div>';
      return poll();
    }
    if (r.host) {
      box.innerHTML = '<div class="card whc st-ok"><h2>' + ic("globe") + ' Адрес панели</h2><div class="whu"><span class="whi">' + ic("lock") + '</span><div class="t"><b>https://' + e(r.host) + '</b><small>Панель открывается с этого адреса, ссылки в письмах и в боте ведут сюда</small></div></div>' +
        '<div class="muted">Старый адрес тоже работает: ' + e(r.app) + "</div>" +
        '<div class="btns"><a class="btn" href="https://' + e(r.host) + '/" target="_blank" rel="noopener">' + ic("link") + 'Открыть</a><button class="sec" id="whcp">' + ic("copy") + 'Скопировать</button><button class="sec dng" id="whoff">' + ic("x") + "Убрать адрес</button></div></div>";
      box.querySelector("#whcp").onclick = () => copyText("https://" + r.host + "/", "Адрес скопирован");
      box.querySelector("#whoff").onclick = async () => {
        if (!(await dangerAsk({ title: "Убрать адрес https://" + r.host + "?", text: "Панель останется по адресу " + r.app + ". Сайт " + r.host + " в NPM удалится, DNS-запись можно будет удалить у регистратора.", ok: "Убрать адрес", ico: "globe" }))) return;
        try { const z = await call("adm_webhost", { op: "off" }); toast(z.message); r.st = { st: "run", h: "off" }; draw(); } catch (x) { fail(x); }
      };
      return;
    }
    const v0 = (r.st && r.st.h && r.st.h !== "off" ? r.st.h : "") || r.sug || "";
    box.innerHTML = '<div class="card whc"><h2>' + ic("globe") + ' Свой адрес панели</h2><p class="muted">Сейчас панель открывается по адресу ' + e(r.app) + ". Можно сделать короче и понятнее — например, <b>" + e(r.sug) + "</b>: без /js-mail-app/ в конце.</p>" +
      (fl ? '<div class="dcur">' + ic("x") + "<div><b>Не получилось подключить " + e(fl.h) + ":</b> " + e(fl.msg || "ошибка") + "</div></div>" : "") +
      '<div class="lbl">Адрес</div><div class="whin"><span class="muted">https://</span><input id="whh" type="text" inputmode="url" autocapitalize="off" spellcheck="false" placeholder="' + e(r.sug) + '" value="' + e(v0) + '"></div>' +
      '<div class="lbl">1. Добавьте у регистратора DNS-запись</div><div id="whd"></div>' +
      '<div class="lbl">2. Подключите</div><p class="muted">JS Mail создаст сайт в NPM, выпустит сертификат и переведёт на новый адрес все ссылки: в письмах, приглашениях и в боте. После перехода войти нужно будет один раз заново.</p>' +
      '<div class="btns"><button id="whgo">' + ic("check") + 'Подключить</button><button class="sec" id="whck">' + ic("refresh") + "Проверить DNS</button></div></div>";
    const I = box.querySelector("#whh"), D = box.querySelector("#whd");
    const hv = () => I.value.trim().toLowerCase().replace(/^https?:\/\//, "").replace(/\/.*$/, "");
    const check = async () => {
      const h = hv();
      if (!/^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$/.test(h)) { D.innerHTML = '<div class="muted">Впишите адрес, например ' + e(r.sug) + ".</div>"; return; }
      D.innerHTML = dnsRow(h, null); bindCp();
      try { const z = await call0("adm_webhost", { h: h }); if (hv() === h && D.isConnected) { D.innerHTML = dnsRow(h, z.dns); bindCp(); } } catch (x) { D.innerHTML = '<div class="muted">' + e(x.message) + "</div>"; }
    };
    I.addEventListener("input", () => { clearTimeout(chkT); chkT = setTimeout(check, 700); });
    box.querySelector("#whck").onclick = check;
    box.querySelector("#whgo").onclick = async (ev) => {
      const h = hv(), b = ev.currentTarget; b.disabled = true;
      try { const z = await call("adm_webhost", { op: "set", h: h }); toast(z.message); r.st = { st: "run", h: h }; draw(); }
      catch (x) { fail(x); b.disabled = false; }
    };
    check();
  };
  draw();
}

// 1. Очередь отправки
async function queueCard(el) {
  el.innerHTML = SK.card(2);
  let r; try { r = await call("adm_queue", {}); } catch (x) { el.innerHTML = ""; return; }
  const A = (r.list || []).filter((m) => m.auto), L = (r.list || []).filter((m) => !m.auto);
  // Письмо — одной строкой: кому, почему стоит и когда следующая попытка; остальное — по нажатию
  const nxt = (t) => { const x = new Date(t * 1000); return x.toDateString() === new Date().toDateString() ? hhmm(x) : fmtTs(t); };
  const row = (m) => { const er = m.rc.find((x) => x.err), w = er ? whyErr(er.err) || "Ошибка доставки" : "Ждёт отправки";
    return '<details class="qli' + (m.auto ? " qau" : "") + '"><summary><span class="tic" style="--c:var(' + (m.auto ? "--mute" : "--warn") + ')">' + ic(m.auto ? "server" : "clock") + '</span><div class="t"><div class="a">' + m.rc.map((x) => e(x.a)).join(", ") + '</div><div class="muted">' + e(w.split(" — ")[0]) + "</div></div>" +
      (m.next ? '<div class="qnx"><b>' + nxt(m.next) + "</b><small>повтор</small></div>" : "") + ic("chev", "chev") + '</summary><div class="qbd"><div class="muted">от ' + e(m.from || "—") + " · " + fmtB(m.size) + " · в очереди с " + fmtTs(m.ts) + "</div>" +
      m.rc.filter((x) => x.err).map((x) => '<div class="qerr"><b>' + e(whyErr(x.err) || "Ошибка доставки") + '</b><span class="muted">' + e(x.err) + "</span></div>").join("") +
      '<div class="act"><button class="sec" data-qr="' + e(m.id) + '">' + ic("refresh") + 'Отправить сейчас</button><button class="sec rdz" data-qd="' + e(m.id) + '">' + ic("trash") + "Убрать</button></div></div></details>"; };
  el.innerHTML = '<div class="card" id="qcard"><div class="chead c1"><h2>' + ic("send") + " <span>Очередь отправки</span>" + hcnt(L.length) + "</h2>" + (L.length > 1 ? '<button class="sec" id="qall" title="Отправить все сейчас">' + ic("refresh") + "Все сразу</button>" : "") + "</div>" +
    (L.length ? '<div class="list">' + L.map(row).join("") + "</div>" : '<div class="muted">Пусто — все письма ушли.</div>') +
    (A.length ? '<details class="qsv"><summary>' + ic("server") + '<span><b>Служебные отчёты: ' + A.length + "</b><small>на вашу почту не влияют</small></span>" + ic("chev", "chev") + '</summary><div class="muted">Сервер сам рассылает владельцам других доменов отчёты DMARC. Сейчас их серверы не отвечают: Stalwart попробует ещё несколько раз и удалит отчёты сам.</div><div class="list">' + A.map(row).join("") + '</div><button class="sec" id="qda">' + ic("trash") + "Удалить отчёты</button></details>" : "") +
    '<div class="btns"><button class="sec" id="qtr">' + ic("search") + "Где письмо? — поиск по журналу</button></div></div>";
  const again = () => queueCard(el);
  if (el.querySelector("#qall")) el.querySelector("#qall").onclick = () => call("adm_queue", { op: "retry", id: "all" }).then((x) => { toast(x.message); setTimeout(again, 2500); }, fail);
  el.querySelectorAll("[data-qr]").forEach((b) => (b.onclick = () => call("adm_queue", { op: "retry", id: b.dataset.qr }).then((x) => { toast(x.message); setTimeout(again, 2500); }, fail)));
  el.querySelectorAll("[data-qd]").forEach((b) => (b.onclick = async () => {
    if (!(await ask("Убрать письмо из очереди? Оно не будет отправлено, отправителю придёт уведомление о недоставке."))) return;
    call("adm_queue", { op: "del", id: b.dataset.qd }).then((x) => { toast(x.message); again(); }, fail);
  }));
  if (el.querySelector("#qda")) el.querySelector("#qda").onclick = async (ev) => {
    if (!(await ask("Удалить служебные отчёты из очереди? Письма людей останутся."))) return;
    ev.target.disabled = true; call("adm_queue", { op: "del", id: "auto" }).then((x) => { toast(x.message); again(); }, (x) => { fail(x); again(); });
  };
  el.querySelector("#qtr").onclick = () => go("r_trace");
}

// 2. «Где письмо?»
// События журнала → письма: по номеру в очереди, а без него — по адресам «от → кому»
const TRK = { "📥": "in", "📤": "out", "✅": "ok", "🗑️": "spam", "⛔": "bad", "🚫": "bad", "⏳": "wait", "↪️": "fwd", "⚠️": "warn" };
function trParse(x) {
  const m = /^[^:]*: (.*?) → (.*?)(?: \[([^\]]+)\])?$/.exec(x.tx || ""), k = TRK[x.ic] || "warn";
  const to = m ? m[2] : (/^доставлено на .*?: (\S+@\S+)/.exec(x.tx) || /: (\S+@[^\s,]+)/.exec(x.tx) || [])[1] || "";
  return { t: x.t, k: k, tx: x.tx, q: x.q || "", f: m ? m[1] : "", to: to.toLowerCase() };
}
function trChains(list) {
  const C = [];
  for (const x of list.slice().sort((a, b) => a.t - b.t).map(trParse)) {
    const start = ["in", "out", "fwd"].includes(x.k), has = (c) => c.ev.some((y) => y.q && y.q === x.q);
    // Номер очереди надёжнее всего; без него — последнее письмо тому же получателю (и от того же отправителя)
    const c = x.q && C.some(has) ? C.find(has) : start || x.k === "bad" || !x.to ? null
      : C.slice().reverse().find((y) => y.st && !(x.q && y.ev.some((z) => z.q)) && y.to.includes(x.to.split(", ")[0]) && (!x.f || !y.f || x.f.toLowerCase() === y.f.toLowerCase()));
    if (c) c.ev.push(x); else C.push({ st: start ? x.k : "", f: x.f, to: x.to, ev: [x] });
  }
  return C.reverse();
}
// Письмо цепочкой: принято → проверено → доставлено; чем закончилось — цветом и словами
function trCard(c) {
  const last = c.ev[c.ev.length - 1], fin = c.ev.slice().reverse().find((x) => ["ok", "spam", "bad", "wait", "warn"].includes(x.k));
  // 5xx и «окончательно» — отказ, остальное сервер ещё попробует доставить сам
  const no = fin && fin.k === "wait" && /(?:^|[^\d.])5\d\d(?:[ ,-]|$)|perm|expired|истек/i.test(fin.tx);
  const box = c.ev.some((x) => /^во «Входящие»/.test(x.tx)), sp = c.ev.some((x) => x.k === "spam"), k = fin ? fin.k : "";
  const END = { ok: ["ok", "check", box ? "Во «Входящих»" : "Доставлено"], spam: ["warn", "ban", "В «Спаме»"], bad: ["bad", "x", /^не отправлено/.test(last.tx) ? "Не отправлено" : "Отклонено"], wait: no ? ["bad", "x", "Не доставлено"] : ["warn", "clock", "Ждёт повтора"], warn: ["warn", "clock", "Не доставлено"], "": ["", "clock", "Ещё в пути"] }[k];
  const S = [];
  if (c.st === "in") S.push(["ok", "in", "Принято", c.ev[0].t], sp ? ["warn", "shield", "Похоже на спам"] : fin ? ["ok", "shield", "Проверено"] : ["", "shield", "Проверка"]);
  else if (c.st) S.push(["ok", c.st === "fwd" ? "share" : "send", c.st === "fwd" ? "Переслано" : "Отправлено", c.ev[0].t]);
  S.push(END.concat(fin ? fin.t : 0));
  const why = ["bad", "wait", "warn"].includes(k) ? whyErr(fin.tx) || fin.tx.replace(/^[^:]*: \S+ — /, "") : "";
  return '<div class="tch"><div class="tcw">' + (c.f ? "<b>" + e(c.f) + "</b>" + ic("chev") : "") + "<b>" + e(c.to || (c.st ? "" : last.tx)) + "</b></div>" +
    '<ol class="tcs">' + S.map((x) => '<li class="' + x[0] + '"><i>' + ic(x[1]) + "</i><span>" + x[2] + (x[3] ? "<small>" + fmtTs(x[3]) + "</small>" : "") + "</span></li>").join("") + "</ol>" +
    (why && why !== last.tx ? '<div class="tcy ' + (k === "bad" || no ? "bad" : "") + '">' + e(why) + "</div>" : "") +
    (c.st || c.to ? '<details class="tcd"><summary>Записи журнала: ' + c.ev.length + "</summary>" + c.ev.map((x) => "<div><small>" + fmtTs(x.t) + "</small>" + e(x.tx) + "</div>").join("") + "</details>" : "") + "</div>";
}
async function vTrace() {
  const M = $("#main"), H = [[1, "час"], [6, "6 часов"], [24, "сутки"], [72, "3 дня"], [168, "неделя"]];
  M.innerHTML = '<div class="card"><div class="muted">Что сервер делал с письмами от этого адреса и на него: принял, доставил, положил в спам, отклонил или не смог отправить — и почему.</div>' +
    '<div class="trq"><input id="tq" type="email" placeholder="ivan@mail.ru" autocapitalize="off" spellcheck="false" value="' + e(TRQ) + '"><select id="th" data-t="Период">' + H.map((x) => '<option value="' + x[0] + '"' + (x[0] === 24 ? " selected" : "") + ">за " + x[1] + "</option>").join("") + '</select><button id="tgo">' + ic("search") + "Найти</button></div></div>" + '<div id="tres"></div><div id="tslog"></div>';
  sendLogCard(M.querySelector("#tslog"));
  const q = M.querySelector("#tq"), out = M.querySelector("#tres");
  const run = async () => {
    const v = q.value.trim().toLowerCase();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(v)) return toast("Укажите адрес целиком", true);
    TRQ = v; out.innerHTML = SK.card(3);
    let r; try { r = await call("adm_trace", { q: v, h: Number(M.querySelector("#th").value) }); } catch (x) { out.innerHTML = ""; return fail(x); }
    if (!r.list.length) { out.innerHTML = '<div class="card">' + empty("search", "Писем не найдено", "За этот период сервер не видел писем от " + e(v) + " или на него. Если письмо должно было прийти — отправитель до сервера не дошёл: проверьте MX-запись домена и попросите отправить ещё раз.") + "</div>"; return; }
    const C = trChains(r.list);
    out.innerHTML = '<div class="card"><h2>Писем: ' + C.length + '</h2><div class="tcl">' + C.map(trCard).join("") + "</div></div>";
  };
  M.querySelector("#tgo").onclick = () => run().catch(fail);
  q.onkeydown = (ev) => { if (ev.key === "Enter") run().catch(fail); };
  if (TRQ) run().catch(fail); else setTimeout(() => q.focus(), 50);
}

// 2а. Журнал отправки: кто, кому, когда и что стало с письмом
async function sendLogCard(el, h, q) {
  h = h || 24; q = q || "";
  const P = [[24, "сутки"], [72, "3 дня"], [168, "неделя"]];
  if (!el.querySelector(".slg")) el.innerHTML = '<div class="card slg"><div class="chead"><h2>' + ic("send") + ' Журнал отправки</h2><select id="slh" data-t="Период">' + P.map((x) => '<option value="' + x[0] + '"' + (x[0] === h ? " selected" : "") + ">за " + x[1] + "</option>").join("") + "</select></div>" +
    '<div class="muted">Письма, которые отправили ящики сервера: кому, когда и дошли ли. Текст писем не показывается.</div><input id="slq" placeholder="Фильтр: адрес или домен" autocapitalize="off" spellcheck="false" value="' + e(q) + '"><div id="slb">' + '<div class="sk"></div>'.repeat(4) + "</div></div>";
  const B = el.querySelector("#slb");
  let r; try { r = await call0("adm_sendlog", { h: h, q: q }); } catch (x) { B.innerHTML = '<div class="muted">' + e(x.message || x) + "</div>"; return; }
  if (!el.isConnected) return;
  const ST = { ok: ["ok", "check", "доставлено"], wait: ["warn", "clock", "ждёт повтора"], fail: ["bad", "x", "не доставлено"] };
  B.innerHTML = !r.list.length ? empty("send", "Писем нет", q ? "За этот период нет писем, где встречается «" + e(q) + "»." : "За этот период ящики сервера ничего не отправляли.", "", q ? "empty-search" : "empty-inbox") :
    '<div class="slsum"><span class="pill ok">' + r.n.ok + " доставлено</span>" + (r.n.wait ? '<span class="pill warn">' + r.n.wait + " ждут повтора</span>" : "") + (r.n.fail ? '<span class="pill bad">' + r.n.fail + " не доставлено</span>" : "") + "</div>" +
    '<div class="list">' + r.list.map((x) => { const s = ST[x.st] || ST.wait;
      return '<div class="li sli" style="cursor:default"><span class="tic" style="--c:var(--' + s[0] + ')">' + ic(s[1]) + '</span><div class="t"><div class="a">' + e(x.r) + '</div><div class="muted">от ' + e(x.f) + " · " + fmtTs(x.t) + " · " + s[2] + (x.d ? (x.st === "ok" ? " на " : ": ") + e(x.d) : "") + "</div>" +
        (x.st !== "ok" && x.d && whyErr(x.d) ? '<div class="muted"><b>' + e(whyErr(x.d)) + "</b></div>" : "") + "</div></div>"; }).join("") + "</div>";
  moreRows(B.querySelector(".list"), 15);
  el.querySelector("#slh").onchange = (ev) => sendLogCard(el, Number(ev.target.value), el.querySelector("#slq").value.trim().toLowerCase());
  let tm; el.querySelector("#slq").oninput = (ev) => { clearTimeout(tm); tm = setTimeout(() => sendLogCard(el, Number(el.querySelector("#slh").value), ev.target.value.trim().toLowerCase()), 500); };
}

// 3. Заблокированные и свои IP
async function ipsCard(el, p) {
  el.innerHTML = SK.card(2);
  let r; try { r = await (p || call("adm_ips", {})); } catch (x) { el.innerHTML = ""; return; }
  const WHY = { authFailure: "подбор паролей", rcptToFailure: "перебор адресов", loitering: "висел на соединении", portScanning: "сканировал порты", clientProbe: "почтовая программа подбирала настройки?", manual: "вручную", other: "другое" };
  const why = (x) => (x.why.startsWith("f2b:") ? "Fail2ban · " + x.why.slice(4) : WHY[x.why] || x.why);
  const own = r.allowed.filter((x) => !x.sys);
  el.innerHTML = '<div class="card" id="ipcard"><div class="chead c1"><h2>' + ic("ban") + " <span>Блокировки IP</span>" + hcnt(r.blocked.length) + '</h2><button class="sec" id="ipb" title="Заблокировать IP">' + ic("plus") + "Добавить</button></div>" +
    (r.blocked.length ? '<div class="list">' + r.blocked.slice(0, 100).map((x) => '<div class="li' + (x.why === "clientProbe" ? " ipcp" : "") + '" style="cursor:default"><span class="tic" style="--c:var(--' + (x.why === "clientProbe" ? "warn" : "bad") + ')">' + ic(x.why === "clientProbe" ? "mail" : "ban") + '</span><div class="t"><div class="a">' + e(x.ip) + (x.org ? ' <span class="muted">· ' + e(x.org) + "</span>" : "") + '</div><div class="muted">' + e(why(x)) + (x.ts ? " · с " + fmtTs(x.ts) : "") + (x.till ? " · до " + fmtTs(x.till) : x.src === "st" ? " · бессрочно" : "") + "</div>" +
      // Бан на порту почтовой программы без входов с этого IP: подсказать, что это может быть свой
      (x.why === "clientProbe" ? '<div class="muted ipcph">Так бывает, когда Thunderbird подбирает настройки. Если это вы или ваш пользователь — разблокируйте и задайте настройки вручную.</div>' : "") +
      '</div><button class="sec ubb" data-ub="' + e(x.ip) + '" title="Разблокировать" aria-label="Разблокировать">' + ic("lock") + '<span>Разблокировать</span></button></div>').join("") + "</div>" : '<div class="muted">Сейчас никто не заблокирован.</div>') +
    '</div><div class="card"><div class="chead c1"><h2>' + ic("shield") + " <span>Свои IP</span>" + hcnt(own.length) + '</h2><button class="sec" id="ipa">' + ic("plus") + "Добавить</button></div>" +
    '<div class="muted" style="margin-bottom:6px">Никогда не блокируются: офис, дом, VPN. Если кто-то ошибётся с паролем, адрес не попадёт в блок. Локальная сеть уже в списке.</div>' +
    (own.length ? '<div class="list">' + own.map((x) => '<div class="li" style="cursor:default"><span class="tic" style="--c:var(--ok)">' + ic("shield") + '</span><div class="t"><div class="a">' + e(x.ip) + '</div><div class="muted">' + e(x.note || "без описания") + (x.ts ? " · добавлен " + fmtTs(x.ts) : "") + '</div></div><button class="sec ib rdz" data-ua="' + e(x.id) + '" title="Убрать" aria-label="Убрать">' + ic("x") + "</button></div>").join("") + "</div>" : "") + "</div>";
  const again = () => ipsCard(el);
  el.querySelectorAll("[data-ub]").forEach((b) => (b.onclick = () => call("adm_ips", { op: "unban", ip: b.dataset.ub }).then((x) => { toast(x.message); again(); }, fail)));
  el.querySelectorAll("[data-ua]").forEach((b) => (b.onclick = async () => { if (await ask("Убрать адрес из своих? После ошибок входа его снова смогут заблокировать.")) call("adm_ips", { op: "unallow", id: b.dataset.ua }).then((x) => { toast(x.message); again(); }, fail); }));
  const form = (title, txt, extra, fn) => {
    const m = sheet("<h3>" + title + '</h3><div class="muted">' + txt + '</div><div class="lbl">IP-адрес или сеть</div><input id="ipv" placeholder="203.0.113.7" autocapitalize="off" spellcheck="false">' + extra + '<div class="btns"><button id="ipgo">' + ic("check") + "Готово</button></div>");
    setTimeout(() => m.querySelector("#ipv").focus(), 50);
    m.querySelector("#ipgo").onclick = () => fn(m).then((x) => { m.close(); toast(x.message); again(); }, fail);
  };
  el.querySelector("#ipa").onclick = () => form(ic("shield") + " Свой IP", "Например, внешний адрес офиса. Свой текущий адрес можно узнать на 2ip.ru.", '<div class="lbl">Что это</div><input id="ipn" placeholder="Офис" maxlength="60">',
    (m) => call("adm_ips", { op: "allow", ip: m.querySelector("#ipv").value.trim(), note: m.querySelector("#ipn").value.trim() }));
  el.querySelector("#ipb").onclick = () => form(ic("ban") + " Заблокировать IP", "Адрес не сможет подключаться к почте: ни отправлять, ни входить.", '<div class="lbl">На сколько</div><select id="ipd" data-t="Срок"><option value="1">1 день</option><option value="7">неделю</option><option value="30" selected>месяц</option><option value="365">год</option></select>',
    (m) => call("adm_ips", { op: "block", ip: m.querySelector("#ipv").value.trim(), days: Number(m.querySelector("#ipd").value) }));
}

// 4. Восстановление ящика из бэкапа
// Антивирус ClamAV для вложений: включение фоном (скачать образ, загрузить базы), память, найденные вирусы
// Сеть и спам-листы: hairpin NAT (сервер за роутером) и спам-листы со ссылками на удаление
async function netCard(el, r, p) {
  if (!r) { el.innerHTML = SK.card(4); try { r = await (p || call0("adm_net", {})); } catch (x) { el.innerHTML = ""; return; } }
  if (!el.isConnected) return;
  const L = r.rbl || [], bad = L.filter((x) => x.st === "bad"), ipL = L.filter((x) => x.k === "ip"), domL = L.filter((x) => x.k === "dom");
  const st = (x) => (x.st === "ok" ? '<span class="pill ok">чисто</span>' : x.st === "bad" ? '<span class="pill bad">в списке</span>' : '<span class="pill" title="Публичный DNS не дал ответ — проверьте на сайте списка">не проверено</span>');
  const row = (x) => '<div class="nrb"><span class="t"><b>' + e(x.n) + "</b>" + (x.k === "dom" ? "<small>" + e(x.z) + "</small>" : "") + "</span>" + st(x) +
    (x.st !== "ok" && x.u ? '<a class="lnk" href="' + e(x.u) + '" target="_blank" rel="noopener">' + (x.st === "bad" ? "Удалить из списка" : "Проверить") + "</a>" : "") + "</div>";
  // Раскрыто только то, что требует внимания; чистые списки — одной строкой
  const ok = L.filter((x) => x.st === "ok"), part = (A, t) => { const B = A.filter((x) => x.st !== "ok"); return B.length ? '<div class="lbl">' + t + "</div>" + B.map(row).join("") : ""; };
  const cleanH = ok.length ? '<details class="spok nok"><summary>' + ic("check") + "<span>Чисто: " + ok.length + " из " + L.length + "</span>" + ic("chev", "chev") + "</summary>" + ok.map(row).join("") + "</details>" : "";
  const hp = r.nat ? r.hp : "";
  const pill = bad.length || hp === "no" ? '<span class="pill bad">' + ic("x") + "есть что исправить</span>" : L.length ? '<span class="pill ok">' + ic("check") + "в порядке</span>" : '<span class="pill">не проверено</span>';
  const hpH = !r.nat ? "" :
    '<div class="nhp ' + (hp === "no" ? "bad" : hp === "ok" ? "ok" : "") + '">' + ic(hp === "ok" ? "check" : hp === "no" ? "x" : "globe") + "<div><b>" +
    (hp === "ok" ? "Из домашней сети всё открывается" : hp === "no" ? "Из домашней сети сайты и почта по домену не открываются" : "Hairpin NAT ещё не проверялся") + '</b><div class="muted">' +
    (hp === "no" ? "Снаружи всё работает. Включите на роутере «NAT loopback» («Hairpin NAT»). Для MikroTik есть готовые команды: вставьте их в Winbox → New Terminal." : "Сервер за роутером: внешний IP " + e(r.ip) + ", внутренний " + e(r.lip) + ".") + "</div></div></div>" +
    (hp === "no" && r.mt ? '<details class="nmd"><summary>Показать команды для MikroTik</summary><pre class="nmt">' + e(r.mt) + '</pre><div class="btns"><button class="sec" id="nmtc">' + ic("copy") + "Скопировать команды</button></div></details>" : "");
  el.innerHTML = '<div class="card netc"><div class="avh"><h2>' + ic("globe") + " Сеть и спам-листы</h2>" + pill + "</div>" + hpH +
    part(ipL, "IP сервера " + e(r.ip)) + part(domL, "Домены (ссылки в письмах)") + cleanH +
    (bad.length ? '<div class="muted nhow">Как выбраться: найдите причину (взломанный ящик, рассылка без отписки), подайте заявку на сайте списка. Пока адрес в списке, отправляйте через SMTP-релей (js-mail relay).</div>' : "") +
    '<div class="muted">' + (r.rts ? "Проверено " + ago(r.rts) + " · повторяется каждые полчаса, при попадании в список придёт сообщение в MAX" : "Проверка ещё не выполнялась") + "</div>" +
    '<div class="btns"><button class="sec" id="nchk">' + ic("refresh") + "Проверить сейчас</button></div></div>";
  const c = el.querySelector("#nmtc"); if (c) c.onclick = () => copyText(r.mt, "Команды скопированы");
  el.querySelector("#nchk").onclick = async (ev) => {
    const b = ev.currentTarget; b.disabled = true; b.innerHTML = ic("refresh", "spin") + "Проверяю…";
    try { netCard(el, await call("adm_net", { op: "check" })); } catch (x) { fail(x); b.disabled = false; b.innerHTML = ic("refresh") + "Проверить сейчас"; }
  };
}

async function avCard(el, p) {
  el.innerHTML = SK.card(3);
  let r; try { r = await (p || call0("adm_av", { op: "status" })); } catch (x) { el.innerHTML = ""; return; }
  let pt = 0;
  const run = () => r.st && r.st.st === "run" && Date.now() / 1000 - (r.st.upd || 0) < 900;
  const draw = () => {
    if (!el.isConnected) return;
    const memOk = r.total >= r.needTotal && r.free >= r.need;
    let body, btn = "", pill;
    if (run()) {
      pill = '<span class="pill warn">' + ic("refresh", "spin") + "включается</span>";
      body = '<div class="muted">' + e(r.st.msg || "") + ". Почта работает как обычно.</div>";
    } else if (r.on) {
      pill = '<span class="pill ' + (r.run ? "ok" : "bad") + '">' + ic(r.run ? "check" : "x") + (r.run ? "проверяет письма" : "остановлен") + "</span>";
      body = '<div class="avk"><div><b>' + (r.found || 0) + '</b><span>' + plural(r.found || 0, "вирус отклонён", "вируса отклонено", "вирусов отклонено") + "</span></div>" +
        (r.mem ? "<div><b>" + (r.mem >= 1024 ? (r.mem / 1024).toFixed(1) + " ГБ" : r.mem + " МБ") + "</b><span>памяти</span></div>" : "") +
        (r.db ? "<div><b>" + fmtD(r.db) + "</b><span>базы сигнатур</span></div>" : "") + "</div>" +
        '<div class="muted">' + (r.run ? "Письма с вирусами отклоняются при приёме — отправитель получит отказ. Если антивирус не ответит, письмо примется без проверки." : "Письма сейчас принимаются без проверки. Включите заново или проверьте память сервера.") + "</div>";
      btn = (r.run ? "" : '<button id="avon">' + ic("refresh") + "Запустить заново</button>") + '<button class="sec" id="avoff">Выключить</button>';
    } else {
      pill = '<span class="pill">выключен</span>';
      body = '<div class="muted">ClamAV проверит вложения входящих писем и отклонит письма с вирусами. Базы сигнатур занимают около 1,1 ГБ памяти и обновляются сами.</div>' +
        '<div class="avm' + (memOk ? "" : " bad") + '">' + ic(memOk ? "check" : "x") + "<span>Память: всего " + (r.total / 1024).toFixed(1) + " ГБ, свободно " + (r.free / 1024).toFixed(1) + " ГБ" + (memOk ? " — хватает" : " — нужно от " + (r.needTotal / 1024).toFixed(0) + " ГБ всего и " + (r.need / 1024).toFixed(1) + " ГБ свободно") + "</span></div>";
      btn = '<button id="avon"' + (memOk ? "" : " disabled") + ">" + ic("shield") + "Включить антивирус</button>";
    }
    const err = r.st && r.st.st === "fail" && Date.now() / 1000 - (r.st.upd || 0) < 3600 ? '<div class="rsdone bad">' + ic("x") + "<span>" + e(r.st.msg || "") + "</span></div>" : "";
    el.innerHTML = '<div class="card avc"><div class="avh"><h2>' + ic("shield") + " Антивирус для вложений</h2>" + pill + "</div>" + err + body + (btn ? '<div class="btns">' + btn + "</div>" : "") + "</div>";
    const on = el.querySelector("#avon"), off = el.querySelector("#avoff");
    if (on) on.onclick = async () => {
      if (!r.on && !(await ask("Включить антивирус ClamAV? Займёт 1–3 минуты: скачается программа и загрузятся базы сигнатур (~1,1 ГБ памяти).", { ok: "Включить" }))) return;
      on.disabled = true;
      try { r = await call("adm_av", { op: "on" }); draw(); poll(); } catch (x) { fail(x); on.disabled = false; }
    };
    if (off) off.onclick = async () => {
      if (!(await ask("Выключить антивирус? Письма будут приниматься без проверки вложений, память освободится.", { ok: "Выключить", danger: true }))) return;
      off.disabled = true;
      try { r = await call("adm_av", { op: "off" }); toast("Антивирус выключен"); draw(); } catch (x) { fail(x); off.disabled = false; }
    };
  };
  const poll = () => {
    clearTimeout(pt);
    if (!run()) return;
    pt = setTimeout(async () => {
      if (!el.isConnected) return;
      try { r = await call0("adm_av", { op: "status" }); } catch (x) { return poll(); }
      if (!run() && r.on && r.run) { hap("n", "success"); toast("Антивирус включён"); }
      draw(); poll();
    }, 4000);
  };
  draw(); poll();
}
async function restoreCard(el, p) {
  el.innerHTML = '<div class="card" id="rsc"><h2>' + ic("cloud") + ' Вернуть письма одного ящика</h2><div class="muted">Письма ящика из выбранного бэкапа вернутся в папку «Восстановлено ДД.ММ.ГГГГ». Остальная почта и сам ящик не меняются — ничего не перезаписывается.</div><div id="rsb">' + SK.rows(1).replace(/^<div class="card">|<\/div>$/g, "") + "</div></div>";
  const b = el.querySelector("#rsb");
  const status = async () => {
    let s; try { s = (await call("adm_restore", { op: "status" })).st; } catch (x) { s = null; }
    if (s && s.st === "run" && Date.now() / 1000 - (s.upd || 0) < 1800) {
      b.innerHTML = '<div class="rsst">' + ic("refresh", "spin") + '<div><b>Восстанавливаю ' + e(s.addr) + "</b><div class=\"muted\">" + e(s.msg || "") + (s.tot ? " · " + s.n + " из " + s.tot : "") + "</div></div></div>";
      setTimeout(() => { if (document.body.contains(b)) status(); }, 5000);
      return true;
    }
    if (s && s.st !== "run" && Date.now() / 1000 - (s.upd || 0) < 3600) b.insertAdjacentHTML("afterbegin", '<div class="rsdone ' + (s.st === "ok" ? "ok" : "bad") + '">' + ic(s.st === "ok" ? "check" : "x") + "<span>" + e(s.addr || "") + ": " + e(s.msg || "") + "</span></div>");
    return false;
  };
  const form = async () => {
    let bx, sn;
    try { [bx, sn] = await Promise.all([call("boxes"), p || call("adm_restore", { op: "snaps" })]); } catch (x) { b.innerHTML = '<div class="muted" style="margin-top:8px">' + e(x.message) + "</div>"; return; }
    // Снимков нет — возвращать не из чего: карточку не показываем (когда был бэкап — видно выше)
    if (!sn.list.length) { el.innerHTML = ""; return; }
    b.insertAdjacentHTML("beforeend", '<div class="form rsf"><div><label>Ящик</label><input id="rsa" list="rsal" placeholder="ivan@' + e(bx.domains[0] || "") + '" autocapitalize="off" spellcheck="false"><datalist id="rsal">' + bx.boxes.map((x) => '<option value="' + e(x.a) + '">').join("") + "</datalist></div>" +
      '<div><label>Бэкап</label><select id="rss" data-t="Бэкап">' + sn.list.map((x) => '<option value="' + e(x.id) + '">' + fmtD(x.ts) + " " + new Date(x.ts * 1000).toLocaleTimeString("ru-RU", { hour: "2-digit", minute: "2-digit" }) + "</option>").join("") + "</select></div></div>" +
      '<div class="btns"><button id="rsgo">' + ic("cloud") + "Вернуть письма</button></div>");
    b.querySelector("#rsgo").onclick = async () => {
      const a = b.querySelector("#rsa").value.trim().toLowerCase(), sp = b.querySelector("#rss");
      if (!bx.boxes.some((x) => x.a === a)) return toast("Выберите ящик из списка", true);
      if (!(await ask("Вернуть письма " + a + " из бэкапа от " + sp.options[sp.selectedIndex].text + "? Займёт несколько минут; письма появятся в отдельной папке."))) return;
      try { const r = await call("adm_restore", { op: "start", addr: a, snap: sp.value }); toast(r.message); b.innerHTML = ""; status(); } catch (x) { fail(x); }
    };
  };
  b.innerHTML = "";
  if (!(await status())) form();
}

// 5. Что нового и откат
async function newsCard(el) {
  let r; try { r = await call("adm_whatsnew"); } catch (x) { return; }
  updList(el, DASHD, r);
}

// 6. Статистика
let STM = "";
let STT = "out";
async function vStats() {
  const r = await call("adm_stats", STM ? { m: STM } : {});
  const M = $("#main"), mn = (m) => { const [y, x] = m.split("-"); return ["январь", "февраль", "март", "апрель", "май", "июнь", "июль", "август", "сентябрь", "октябрь", "ноябрь", "декабрь"][Number(x) - 1] + " " + y; };
  const months = r.months.includes(r.m) ? r.months : [r.m].concat(r.months);
  // Рейтинги ящиков — одной карточкой: вкладка меняет, по чему считаем
  const TOPS = [["out", "Отправляют", r.out, "out"], ["in", "Получают", r.in, "in"], ["spam", "Спам", r.spam, "spam"], ["grow", "Растут", r.grow.filter((x) => x.d > 0).map((x) => ({ a: x.a, n: x.d })), "acc"]];
  const topL = (k) => { const x = TOPS.find((y) => y[0] === k), l = x[2], mx = Math.max(1, ...l.map((y) => y.n)); return l.length ? l.map((y) => '<div class="rpr">' + avatar("", y.a) + '<div class="rpm"><span class="rpa">' + e(y.a) + '</span><span class="rpb"><i style="width:' + Math.max(2, Math.round((y.n / mx) * 100)) + "%;background:var(--" + x[3] + ')"></i></span></div><b>' + (k === "grow" ? "+" + fmtB(y.n) : y.n) + "</b></div>").join("") : '<div class="muted">Пока нет данных.</div>'; };
  const t = r.tot, badUp = { spam: 1, ban: 1 };
  // Месяц ещё идёт: прошлый берём за столько же дней (в среднем), иначе в начале месяца всё «упало на 90%»
  const [sy, sm] = r.m.split("-").map(Number), dn = new Date(), cur = dn.getFullYear() === sy && dn.getMonth() + 1 === sm, nd0 = new Date(sy, sm - 1, 0).getDate(), part = cur ? Math.min(1, dn.getDate() / nd0) : 1;
  const pv = r.prev && Object.fromEntries(Object.entries(r.prev).map(([k, v]) => [k, Math.round(v * part)]));
  // Сравнение с прошлым месяцем: ▲/▼ в процентах; рост спама и блокировок — красным; меньше писем — не проблема, без цвета
  const cmp = (n, k) => { if (!pv || !pv[k]) return ""; const df = Math.round(((n - pv[k]) / pv[k]) * 100);
    if (!df) return '<em class="stc">столько же</em>';
    return '<em class="stc ' + (badUp[k] && df >= 20 ? "b" : "") + '" title="В прошлом месяце' + (cur ? " за столько же дней" : "") + ": " + pv[k] + '">' + (df > 0 ? "▲ " : "▼ ") + Math.abs(df) + "%</em>"; };
  let h = statSum(r, t, pv) + '<div class="card"><div class="chead"><h2>Итоги месяца</h2>' + (months.length > 1 ? '<select id="stm" data-t="Месяц">' + months.map((m) => '<option value="' + m + '"' + (m === r.m ? " selected" : "") + ">" + mn(m) + "</option>").join("") + "</select>" : '<span class="muted">' + mn(r.m) + "</span>") + "</div>" +
    '<div class="stt">' + [["in", "Принято", t.in, "in"], ["out", "Отправлено", t.out, "out"], ["spam", "Спам", t.spam, "spam"], ["warn", "Получателей", t.rcpt, "rcpt"], ["bad", "Блокировок", t.ban, "ban"]].map((x) => '<div style="--c:var(--' + x[0] + ')"><b>' + x[2] + "</b><span>" + x[1] + "</span>" + cmp(x[2], x[3]) + "</div>").join("") + "</div>" + (pv ? '<div class="muted stcn">' + (cur ? "Стрелки — к прошлому месяцу за столько же дней, в среднем" : "Стрелки — к прошлому месяцу") + "</div>" : "") + "</div>" + statMonth(r);
  if (!TOPS.some((x) => x[0] === STT)) STT = "out";
  h += '<div class="card rpc"><div class="chead"><h2>' + ic("user") + ' Самые активные ящики</h2></div><div class="mini rpt" role="tablist">' + TOPS.map((x) => '<button type="button" role="tab" data-st="' + x[0] + '" aria-selected="' + (x[0] === STT) + '" class="' + (x[0] === STT ? "on" : "") + '">' + x[1] + '</button>').join("") + '</div><div class="rpl" id="rpl">' + topL(STT) + "</div></div>";
  if (r.dom.length > 1) h += '<div class="card"><h2>По доменам — принято</h2>' + r.dom.map((x) => '<div class="li" style="cursor:default"><span class="tic">' + ic("globe") + '</span><div class="t"><div class="a">' + e(x.d) + "</div></div><b>" + x.in + "</b></div>").join("") + "</div>";
  M.innerHTML = h;
  bindFlow(M);
  M.querySelectorAll("[data-st]").forEach((b) => (b.onclick = () => { STT = b.dataset.st; hap("s"); M.querySelectorAll("[data-st]").forEach((y) => { y.classList.toggle("on", y === b); y.setAttribute("aria-selected", y === b); }); M.querySelector("#rpl").innerHTML = topL(STT); }));
  if (M.querySelector("#stm")) M.querySelector("#stm").onchange = (ev) => { STM = ev.target.value; vStats().catch(fail); };
}

// 9. Журнал действий
const auKind = (act, tx) => (/^(удал|убран|снят|отклон|отвяз|отмен)/.test(tx) || /:(del|off)$/.test(act) ? ["trash", "var(--bad)"]
  : /^adm_(ips|pass|mb:pmust|dkim|dadm|sec|unban)/.test(act) || /парол|IP|блокир/.test(tx) ? ["shield", "var(--warn)"]
  : /^(создан|одобрен|добавлен|назначен|привязан|подключён|загружен|ящик привязан)/.test(tx) ? ["plus", "var(--ok)"]
  : /^(обновл|перезапущен|восстановлен|запущен|возвращ)/.test(tx) ? ["refresh", "var(--acc2)"] : ["pen", "var(--acc)"]);
// Карточка-подсказка: [значок, что, пояснение]
const tipCard = (t, L) => '<div class="card tpc"><h2>' + ic("help") + " " + t + "</h2>" + L.map((x) => '<div class="tpr"><span class="tic">' + ic(x[0]) + "</span><div><b>" + x[1] + "</b><small>" + x[2] + "</small></div></div>").join("") + "</div>";
// Последние действия одного рода: для раздела «Доступ»
async function recentActs(el, re) {
  let r; try { r = await call0("adm_audit", { who: "", q: "", d: 90 }); } catch (x) { return; }
  const L = (r.list || []).filter((x) => re.test(x.act)).slice(0, 5); if (!L.length || !el.isConnected) return;
  el.innerHTML = '<div class="card"><div class="chead"><h2>' + ic("clock") + ' Последние изменения доступа</h2><button type="button" class="lnkb">Журнал' + ic("chev") + '</button></div><div class="list aul">' + L.map((x) => { const k = auKind(x.act, x.tx); return '<div class="li" style="cursor:default"><span class="auv" style="--c:' + k[1] + '">' + avatar(x.who, "") + "<i>" + ic(k[0]) + '</i></span><div class="t"><div class="a">' + e(x.tx.charAt(0).toUpperCase() + x.tx.slice(1)) + '</div><div class="muted">' + e(x.who) + '</div></div><span class="muted aut">' + ago(x.ts) + "</span></div>"; }).join("") + "</div></div>";
  el.querySelector(".lnkb").onclick = () => go("r_audit");
}
let AUF = { who: "", q: "", d: 30 };
async function vAudit() {
  const r = await call("adm_audit", AUF), M = $("#main");
  // Строки по дням; значок и цвет — по смыслу: создано, удалено, защита, остальное
  let g = "";
  const row = (x) => {
    // Служебное имя действия («quota», «unban») сервер пишет в подробности — в списке оно лишнее
    const op = x.act.split(":")[1], det = String(x.det || "").split(" · ").filter((p) => p && p !== op).join(" · ");
    const k = auKind(x.act, x.tx), dn = dayGrp(new Date(x.ts * 1000).toISOString()), t = new Date(x.ts * 1000);
    const day = /^(Сегодня|Вчера)$/.test(dn) ? dn : fmtDay(x.ts), hd = day !== g ? '<div class="mgrp">' + day + "</div>" : ""; g = day;
    return hd + '<div class="li" style="cursor:default"><span class="auv" style="--c:' + k[1] + '">' + avatar(x.who, "") + "<i>" + ic(k[0]) + '</i></span><div class="t"><div class="a">' + e(x.tx.charAt(0).toUpperCase() + x.tx.slice(1)) + '</div><div class="muted"><b class="auwn">' + e(x.who) + "</b>" + (det ? " · <span>" + e(det) + "</span>" : "") + '</div></div><span class="muted aut">' + hhmm(t) + "</span></div>";
  };
  // Людей немного — кружками, одно нажатие; много — списком
  const pp = r.who.length > 1 && r.who.length < 9;
  // Рядом с лентой — кто и чем занимался; на телефоне не показываем: там главное список
  const cn = (f) => Object.entries(r.list.reduce((a, x) => { const k = f(x); a[k] = (a[k] || 0) + 1; return a; }, {})).sort((a, b) => b[1] - a[1]).slice(0, 6);
  const sm = (i, t, A) => '<div class="card"><h2>' + ic(i) + " " + t + "</h2>" + A.map((x) => '<div class="crw"><span>' + e(x[0].charAt(0).toUpperCase() + x[0].slice(1)) + "</span><b>" + x[1] + '</b><i><u style="width:' + ((x[1] / A[0][1]) * 100).toFixed(1) + '%"></u></i></div>').join("") + "</div>";
  const aside = wide() && r.list.length ? '<aside class="auas">' + (r.who.length > 1 && !AUF.who ? sm("userp", "Кто", cn((x) => x.who)) : "") + sm("list", "Что делали", cn((x) => x.tx)) + tipCard("Что сюда попадает", [["pen", "Все действия в панели и в боте", "кто, что и когда изменил"], ["shield", "Пароли не записываются", "видно только, что пароль сменили"]]) + "</aside>" : "";
  M.innerHTML = (aside ? '<div class="ausp">' : "") + '<div class="card">' +
    '<div class="auf' + (AUF.q ? " sq" : "") + '">' + (pp ? "" : '<select id="auw" data-t="Кто"><option value="">' + (wide() ? "Все администраторы" : "Все") + '</option>' + r.who.map((w) => '<option' + (w === AUF.who ? " selected" : "") + ">" + e(w) + "</option>").join("") + '</select>') + '<select id="aud" data-t="Период">' + [[1, "сутки"], [7, "неделя"], [30, "месяц"], [365, "год"]].map((x) => '<option value="' + x[0] + '"' + (x[0] === AUF.d ? " selected" : "") + ">" + (wide() ? "за " : "") + x[1] + "</option>").join("") + '</select><input id="auq" type="search" placeholder="Что искать: ящик, действие…" value="' + e(AUF.q) + '"><button class="sec" id="auc" title="Скачать таблицей CSV">' + ic("down") + '<span>CSV</span></button><button class="sec ib" id="aus" title="Поиск" aria-label="Поиск">' + ic("search") + "</button></div>" +
    (pp ? '<div class="seg auc1" role="tablist" aria-label="Кто">' + [""].concat(r.who).map((w) => '<button type="button" role="tab" aria-selected="' + (w === AUF.who) + '" class="' + (w === AUF.who ? "on" : "") + '" data-aw="' + e(w) + '">' + (w ? avatar(w, "") : "") + "<span>" + (w ? e(w) : "Все") + "</span></button>").join("") + "</div>" : "") +
    (r.list.length ? '<div class="list aul">' + r.list.map(row).join("") + "</div>" : '<div class="muted">Ничего не найдено.</div>') + "</div>" + (aside ? aside + "</div>" : "");
  const re = () => vAudit().catch(fail);
  M.querySelectorAll("[data-aw]").forEach((b) => (b.onclick = () => { hap("s"); AUF.who = b.dataset.aw; re(); }));
  if (!pp) M.querySelector("#auw").onchange = (ev) => { AUF.who = ev.target.value; re(); };
  M.querySelector("#aud").onchange = (ev) => { AUF.d = Number(ev.target.value); re(); };
  M.querySelector("#aus").onclick = () => { const f = M.querySelector(".auf"), q = M.querySelector("#auq"); hap("s"); if (f.classList.toggle("sq")) q.focus(); else if (AUF.q) { AUF.q = ""; re(); } };
  let tm = 0; M.querySelector("#auq").oninput = (ev) => { clearTimeout(tm); tm = setTimeout(() => { AUF.q = ev.target.value.trim(); re().then(() => { const q = $("#auq"); if (q) { q.focus(); q.setSelectionRange(q.value.length, q.value.length); } }); }, 450); };
  M.querySelector("#auc").onclick = () => csvSave("js-mail-журнал.csv", [["Время", "Кто", "Действие", "Подробности"]].concat(r.list.map((x) => [new Date(x.ts * 1000).toLocaleString("ru-RU"), x.who, x.tx, x.det])));
}

// 10. Уведомления
let NOTU = 0, NOTD = null;
async function notifPoll() {
  if (!admMode()) return;
  try { NOTD = await call("adm_notif", { op: "list" }); NOTU = NOTD.unread || 0; } catch (x) { return; }
  if (HBN) hbell(HBN[0], HBN[1]); else hbell(0, "");
}
async function notifSheet() {
  hap("s");
  const m = sheet("<h3>" + ic("bell") + ' Уведомления</h3><div id="ntl">' + SK.rows(3).replace(/^<div class="card">|<\/div>$/g, "") + "</div>");
  let r; try { r = await call("adm_notif", { op: "list" }); } catch (x) { m.querySelector("#ntl").innerHTML = ""; return fail(x); }
  const pb = HBN && HBN[0] ? '<button class="li ntp" id="ntpb"><span class="tic" style="--c:var(--bad)">' + ic("ban") + '</span><div class="t"><div class="a">Проблемы сервера: ' + HBN[0] + '</div><div class="muted">Открыть проверку</div></div>' + ic("chev", "chev") + "</button>" : "";
  let push = "";
  if (pushOk()) {
    const on = await pushAdm().catch(() => false);
    push = '<div class="tgs">' + tgl("push", "Пуш на этом устройстве", "приходят, даже когда панель закрыта", on, "bell") + "</div>";
  }
  // Группы «Сегодня / Раньше»; значок по эмодзи заголовка, сам эмодзи убираем — без двойного значка
  const t0 = new Date(); t0.setHours(0, 0, 0, 0);
  const nrow = (x) => { const mm = /^([^\p{L}\p{N}]+)\s*/u.exec(x.h || ""), k = mm ? mm[1].trim().replace(/\uFE0F/g, "") : "", hh = mm ? x.h.slice(mm[0].length) : x.h;
    const c = x.lvl === "info" ? "ok" : x.lvl === "bad" ? "bad" : "warn";
    return '<div class="li ntn' + (x.ts > r.seen ? " new" : "") + '" style="cursor:default"><span class="tic" style="--c:var(--' + c + ')">' + ic(BTI[k] || (x.lvl === "info" ? "check" : "bell")) + '</span><div class="t"><div class="a">' + e(hh) + "</div>" + (x.t ? '<div class="muted">' + e(x.t).replace(/\n/g, " · ") + "</div>" : "") + "</div>" + '<span class="ntt">' + (x.ts >= t0.getTime() / 1000 ? hhmm(new Date(x.ts * 1000)) : fmtTs(x.ts)) + "</span></div>"; };
  const tod = r.list.filter((x) => x.ts >= t0.getTime() / 1000), old = r.list.filter((x) => x.ts < t0.getTime() / 1000), unr = r.list.filter((x) => x.ts > r.seen).length;
  const grp = (t, l) => (l.length ? '<div class="ntg">' + t + "</div>" + '<div class="list ntlist">' + l.map(nrow).join("") + "</div>" : "");
  m.querySelector("#ntl").innerHTML = pb + (r.list.length ? (unr ? '<div class="nthd"><span>Новых: <b>' + unr + '</b></span><button class="sec" id="ntrd">' + ic("check") + "Прочитать всё</button></div>" : "") + grp("Сегодня", tod) + grp("Раньше", old)
    : empty("bell", "Уведомлений пока нет", "Сюда приходит то же, что администратор получает в MAX: проблемы, бэкапы, обновления, входы с новых мест.", "", "empty-notif")) + push;
  if (m.querySelector("#ntpb")) m.querySelector("#ntpb").onclick = async () => { m.close(); if (TAB !== "dash") await go("dash"); const h = $("#hcard"); if (h) jump(h); };
  const t = m.querySelector('[data-tg="push"]');
  if (t) t.onchange = () => pushSub(t.checked).then(toast, (x) => { t.checked = !t.checked; fail(x); });
  const seen = () => call("adm_notif", { op: "seen" }).then(() => { NOTU = 0; if (HBN) hbell(HBN[0], HBN[1]); m.querySelectorAll(".ntn.new").forEach((x) => x.classList.remove("new")); const hd = m.querySelector(".nthd"); if (hd) hd.remove(); });
  if (m.querySelector("#ntrd")) m.querySelector("#ntrd").onclick = () => { hap("s"); seen().catch(fail); };
  // Сами помечаются прочитанными через 4 секунды просмотра — подсветка новых успевает попасться на глаза
  setTimeout(() => { if (m.isConnected && m.querySelector(".ntn.new")) seen().catch(() => null); }, 4000);
}

// 8. Массовые действия
function bulkExtra(M, sel) {
  const done = () => vBoxes();
  if (M.querySelector("#bmsg")) M.querySelector("#bmsg").onclick = () => {
    const list = sel(); if (!list.length) return;
    const m = sheet("<h3>" + ic("mail") + " Письмо в ящики</h3><div class=\"muted\">" + list.length + " " + plural(list.length, "ящик", "ящика", "ящиков") + ": " + list.slice(0, 4).map(e).join(", ") + (list.length > 4 ? " и др." : "") + '. Письмо появится во «Входящих» от имени JS Mail — без отправки через интернет.</div><div class="lbl">Тема</div><input id="bmt" maxlength="120" placeholder="Плановые работы в субботу"><div class="lbl">Текст</div><textarea id="bmx" rows="6" placeholder="Здравствуйте! …"></textarea>' +
      '<div class="tgs">' + tgl("max", "Продублировать в MAX", "тем, у кого ящик привязан к боту", false, "bell") + '</div><div class="btns"><button id="bmgo">' + ic("send") + "Отправить</button></div>");
    m.querySelector("#bmgo").onclick = () => call("adm_bulk", { op: "msg", list: list, subj: m.querySelector("#bmt").value, text: m.querySelector("#bmx").value, max: m.querySelector('[data-tg="max"]').checked }).then((r) => { m.close(); toast(r.message + (r.bad.length ? " · не вышло: " + r.bad.length : "")); }, fail);
  };
  if (M.querySelector("#bdelm")) M.querySelector("#bdelm").onclick = async () => {
    const list = sel().filter((a) => !(ME.box && ME.box.toLowerCase() === a.toLowerCase())); if (!list.length) return toast("Свой ящик так не удалить", true);
    hap("w");
    const ty = await askTyped("Удалить " + list.length + " " + plural(list.length, "ящик", "ящика", "ящиков") + "?", list.slice(0, 6).join(", ") + (list.length > 6 ? " и др." : "") + " — со всеми письмами, папками, календарями и контактами. Вернуть можно только из бэкапа.", "УДАЛИТЬ " + list.length, "Удалить навсегда");
    if (ty === null) return;
    call("adm_bulk", { op: "del", list: list, typed: ty }).then((r) => { toast(r.message + (r.bad.length ? " · пропущено: " + r.bad.join("; ") : ""), !r.n); done(); }, fail);
  };
}
function boxTools(el) {
  if (!el) return;
  el.innerHTML = '<div class="card cfgl"><span class="tic">' + ic("work") + '</span><div class="t"><b>Шаблоны ящиков</b><span class="muted">Отделы: размер, подпись и общие ящики сразу при создании</span></div><button class="sec" id="btpl">Настроить</button></div>';
  el.querySelector("#btpl").onclick = () => tplSheet();
}

// 12. Шаблоны ящиков
async function tplSheet() {
  const m = sheet("<h3>" + ic("work") + ' Шаблоны ящиков</h3><div id="tpb">' + SK.rows(2).replace(/^<div class="card">|<\/div>$/g, "") + "</div>");
  const draw = (r) => {
    m.querySelector("#tpb").innerHTML = '<div class="muted">Шаблон выбирается в «Новом ящике»: размер подставится, подпись и общие ящики настроятся сами.</div>' +
      (r.list.length ? '<div class="list">' + r.list.map((t) => '<div class="li" data-tp="' + e(t.id) + '"><span class="tic">' + ic("work") + '</span><div class="t"><div class="a">' + e(t.name) + '</div><div class="muted">' + [t.q !== null && t.q !== undefined ? (t.q ? t.q + " ГБ" : "без ограничения") : "", t.sig ? "подпись" : "", t.sh.length ? "общие: " + t.sh.map(e).join(", ") : ""].filter(Boolean).join(" · ") + "</div></div>" + ic("chev", "chev") + "</div>").join("") + "</div>" : "") +
      '<div class="btns"><button id="tpn">' + ic("plus") + "Новый шаблон</button></div>";
    m.querySelectorAll("[data-tp]").forEach((x) => (x.onclick = () => edit(r, r.list.find((t) => t.id === x.dataset.tp))));
    m.querySelector("#tpn").onclick = () => edit(r, { id: "", name: "", q: null, sig: "", sh: [] });
  };
  const edit = (r, t) => {
    const s = subSheet("<h3>" + (t.id ? "Шаблон" : "Новый шаблон") + '</h3><div class="lbl">Название</div><input id="tn" maxlength="40" placeholder="Бухгалтерия" value="' + e(t.name) + '">' +
      '<div class="lbl">Размер ящика</div><div id="tqp"></div>' +
      '<div class="lbl">Подпись</div><textarea id="ts" rows="4" placeholder="С уважением,\n{name}\nБухгалтерия · {addr}">' + e(t.sig) + '</textarea><div class="muted">{name} — имя владельца, {addr} — адрес ящика</div>' +
      (r.shared.length ? '<div class="lbl">Сразу открыть общие ящики</div><div class="tgs">' + r.shared.map((a) => tgl("sh:" + a, e(a), "", t.sh.includes(a), "userp")).join("") + "</div>" : "") +
      '<div class="btns"><button id="tsv">' + ic("check") + "Сохранить</button>" + (t.id ? '<button class="sec dng" id="tdl">' + ic("trash") + "Удалить</button>" : "") + "</div>", () => draw(r));
    const qp = qPicker(s.querySelector("#tqp"), t.q, null);
    s.querySelector("#tsv").onclick = () => call("adm_tpl", { op: "save", t: { id: t.id, name: s.querySelector("#tn").value.trim(), q: qp.val(), sig: s.querySelector("#ts").value, sh: [...s.querySelectorAll('[data-tg^="sh:"]')].filter((x) => x.checked).map((x) => x.dataset.tg.slice(3)) } })
      .then((x) => { toast("Шаблон сохранён"); s.close(); draw(x); }, fail);
    if (s.querySelector("#tdl")) s.querySelector("#tdl").onclick = async () => { if (await ask("Удалить шаблон «" + t.name + "»? Созданные ящики не изменятся.")) call("adm_tpl", { op: "del", id: t.id }).then((x) => { s.close(); draw(x); }, fail); };
  };
  try { draw(await call("adm_tpl", { op: "list" })); } catch (x) { fail(x); }
}
// Выбор шаблона в «Новом ящике»
async function tplPick(m, setQ) {
  const el = m.querySelector("#ntpl"); if (!el) return;
  let l = []; try { l = (await call("adm_tpl", { op: "list" })).list; } catch (x) { return; }
  if (!l.length) return;
  el.innerHTML = '<div class="lbl">Шаблон</div><select id="ntp" data-t="Шаблон"><option value="">Без шаблона</option>' + l.map((t) => '<option value="' + e(t.id) + '">' + e(t.name) + "</option>").join("") + "</select>";
  el.querySelector("#ntp").onchange = (ev) => { const t = l.find((x) => x.id === ev.target.value); if (t && t.q !== null && t.q !== undefined) setQ(t.q); };
}

// 11. Помощники администратора
async function dadmCard(el) {
  if (!el) return;
  let r; try { r = await call("adm_dadm", {}); } catch (x) { el.innerHTML = ""; return; }
  el.innerHTML = '<div class="card"><div class="chead"><h2>' + ic("shield") + ' Помощники администратора</h2><button class="sec" id="dan">' + ic("plus") + "Назначить</button></div>" +
    '<div class="muted">Помощник управляет ящиками только своих доменов: создаёт, меняет пароль и размер, удаляет. Настройки сервера, бэкапы и другие домены ему не видны. Входит своим ящиком — через MAX или на сайте.</div>' +
    (r.list.length ? '<div class="list">' + r.list.map((x) => '<div class="li" data-da="' + e(x.a) + '"><span class="tic">' + ic("user") + '</span><div class="t"><div class="a">' + e(x.a) + '</div><div class="muted">домены: ' + x.doms.map(e).join(", ") + "</div></div>" + ic("chev", "chev") + "</div>").join("") + "</div>" : "") + "</div>";
  const form = (a, doms) => {
    const m = sheet("<h3>" + ic("shield") + ' Помощник</h3><div class="lbl">Ящик помощника</div><input id="daa" type="email" placeholder="manager@' + e(r.domains[0] || "") + '" value="' + e(a || "") + '"' + (a ? " readonly" : "") + ' autocapitalize="off" spellcheck="false">' +
      '<div class="lbl">Какими доменами управляет</div><div class="tgs">' + r.domains.map((d) => tgl("d:" + d, e(d), "", (doms || []).includes(d), "globe")).join("") + "</div>" +
      '<div class="btns"><button id="dags">' + ic("check") + "Сохранить</button>" + (a ? '<button class="sec dng" id="dadl">Снять права</button>' : "") + "</div>");
    m.querySelector("#dags").onclick = () => call("adm_dadm", { op: "set", addr: m.querySelector("#daa").value.trim().toLowerCase(), doms: [...m.querySelectorAll('[data-tg^="d:"]')].filter((x) => x.checked).map((x) => x.dataset.tg.slice(2)) })
      .then(() => { m.close(); toast("Сохранено"); dadmCard(el); }, fail);
    if (m.querySelector("#dadl")) m.querySelector("#dadl").onclick = async () => { if (await ask("Снять права помощника с " + a + "? Ящик останется.")) call("adm_dadm", { op: "del", addr: a }).then(() => { m.close(); dadmCard(el); }, fail); };
  };
  el.querySelector("#dan").onclick = () => form("", []);
  el.querySelectorAll("[data-da]").forEach((x) => (x.onclick = () => { const it = r.list.find((y) => y.a === x.dataset.da); form(it.a, it.doms); }));
}
// Помощник: ящики своих доменов
async function vDboxes() {
  const d = await call("boxes"), M = $("#main");
  M.innerHTML = '<div class="card"><div class="chead"><h2>Ящики: ' + d.boxes.length + '</h2><button id="dbn">' + ic("plus") + "Новый ящик</button></div>" +
    '<div class="muted">Домены: ' + d.domains.map(e).join(", ") + "</div>" +
    (d.boxes.length ? '<div class="list">' + d.boxes.map((b) => '<div class="li" data-db="' + e(b.a) + '">' + avatar(b.name, b.a, b.ph) + '<div class="t"><div class="a">' + e(b.a) + (b.send ? "" : ' <span class="pill bad">не отправляет</span>') + '</div><div class="muted">' + (b.used ? fmtB(b.used) : "пусто") + (b.q > 0 ? " из " + fmtB(b.q) : "") + (b.name ? " · " + e(b.name) : "") + "</div></div>" + ic("chev", "chev") + "</div>").join("") + "</div>" : empty("in", "Ящиков пока нет", "Создайте первый — пароль покажется сразу.", "", "empty-boxes")) +
    "</div>";
  M.querySelector("#dbn").onclick = () => newBox().catch(fail);
  M.querySelectorAll("[data-db]").forEach((x) => (x.onclick = () => {
    const a = x.dataset.db, b = d.boxes.find((y) => y.a === a);
    const m = sheet("<h3>" + e(a) + '</h3><div class="list">' +
      '<button class="li" id="dbp"><span class="tic">' + ic("key") + '</span><div class="t"><div class="a">Новый пароль</div></div></button>' +
      '<button class="li" id="dbq"><span class="tic">' + ic("gauge") + '</span><div class="t"><div class="a">Размер ящика</div><div class="muted">' + fmtB(b.used) + (b.q > 0 ? " из " + fmtB(b.q) : "") + "</div></div></button>" +
      '<button class="li" id="dbs"><span class="tic">' + ic(b.send ? "ban" : "send") + '</span><div class="t"><div class="a">' + (b.send ? "Запретить отправку" : "Разрешить отправку") + "</div></div></button>" +
      '<button class="li" id="dbd"><span class="tic" style="--c:var(--bad)">' + ic("trash") + '</span><div class="t"><div class="a">Удалить ящик</div></div></button></div>');
    m.querySelector("#dbp").onclick = () => { m.close(); passSheet(a, false); };
    m.querySelector("#dbq").onclick = () => { m.close(); quotaQuick(a, b.used, b.q); };
    m.querySelector("#dbs").onclick = () => call("adm_send", { addr: a, on: !b.send }).then(() => { m.close(); toast("Готово"); vDboxes(); }, fail);
    m.querySelector("#dbd").onclick = () => { m.close(); boxDel(a, () => vDboxes()); };
  }));
}
