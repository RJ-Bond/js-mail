// ---------- «Устройства и входы» профиля: карточки устройств, входы по провайдерам, рисунки устройств
// Рисунок устройства: phone | laptop | web (окно браузера) | mail
function devArt(k) {
  const s = 'fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"', f = 'fill="currentColor" opacity=".18"';
  const A = {
    phone: '<rect x="17" y="6" width="22" height="44" rx="6" ' + f + '/><rect x="17" y="6" width="22" height="44" rx="6" ' + s + '/><path d="M25 44h6" ' + s + '/><path d="M23 20h10v8H23zm0 0 5 4.5 5-4.5" ' + s + ' stroke-width="1.8"/>',
    laptop: '<rect x="11" y="12" width="34" height="24" rx="4" ' + f + '/><rect x="11" y="12" width="34" height="24" rx="4" ' + s + '/><path d="M5 42h46" ' + s + '/><path d="M21 19h14v10H21zm0 0 7 6 7-6" ' + s + ' stroke-width="1.8"/>',
    web: '<rect x="7" y="11" width="42" height="34" rx="6" ' + f + '/><rect x="7" y="11" width="42" height="34" rx="6" ' + s + '/><path d="M7 21h42M13 16h.1M18 16h.1M23 16h.1" ' + s + '/><path d="M20 27h16v11H20zm0 0 8 6 8-6" ' + s + ' stroke-width="1.8"/>',
  };
  A.mail = '<rect x="8" y="14" width="40" height="29" rx="6" ' + f + '/><rect x="8" y="14" width="40" height="29" rx="6" ' + s + '/><path d="m11 19 17 13 17-13" ' + s + "/>";
  return '<svg class="dva" viewBox="0 0 56 56" aria-hidden="true">' + (A[k] || A.phone) + "</svg>";
}
// Короткая строка и «?» — подробности открываются рядом
const hqRow = (t, more) => '<div class="hqr"><span>' + t + '</span><button type="button" class="hq" aria-expanded="false" aria-label="Подробнее" title="Подробнее">?</button><div class="hqt" hidden>' + more + "</div></div>";
document.addEventListener("click", (ev) => {
  const b = ev.target.closest && ev.target.closest(".hq"); if (!b) return;
  const t = b.parentNode.querySelector(".hqt"); hap("s"); t.hidden = !t.hidden; b.setAttribute("aria-expanded", String(!t.hidden));
});
// Откуда вошли: флаг, провайдер и давность
const dvFrom = (o) => (innerIp(o.ip) ? ic("home") + "внутренняя сеть" : (flagCc(o.cc) || flag(o.org) || ic("globe")) + e(o.org || "IP " + o.ip)) + " · " + ago(o.ts);
// Карточка: рисунок, название, строка о последнем входе, подпись и кнопка
const dvCard = (k, name, line, foot, btn, cls) => '<div class="dvc ' + (cls || "") + '">' + devArt(k) + '<div class="t"><b>' + name + '</b><span class="dvl">' + line + "</span>" + (foot ? "<small>" + foot + "</small>" : "") + "</div>" + (btn || "") + "</div>";
// «Мои устройства»: у каждого свой пароль; сайт в браузере добавится, когда ответит сервер
function devsHtml(x) {
  return '<div class="card" id="mydev"><h2>' + ic("phone") + ' Мои устройства</h2><div id="dvw" hidden><div class="lbl">Сайт в браузере</div><div class="dvg"></div></div>' + (x.apps.length ? '<div class="lbl">Телефоны и программы</div>' : "") + '<div class="dvg" id="dva1">' + x.apps.map((a) => dvCard(devIc(a.desc), e(a.desc || "без названия"), PREVIEW ? "" : '<i data-dv="' + e(a.id || "") + '"></i>', "свой пароль" + (a.ts ? " · с " + fmtD(isoTs(a.ts)) : ""),
    a.id ? '<button type="button" class="sec" data-ad="' + e(a.id) + '" data-an="' + e(a.desc || "без названия") + '" title="Удалить" aria-label="Удалить">' + ic("trash") + "</button>" : "")).join("") + "</div>" +
    (x.apps.length ? "" : '<p class="muted dvn">Отдельных паролей устройств нет — телефоны и программы входят паролем ящика. Со своим паролем потерянный телефон можно отключить, не меняя основной.</p>') +
    '<div class="dvm" id="dvm" hidden></div><div class="btns"><button class="sec" id="ma2"' + (x.apps.length >= 5 ? " disabled" : "") + ">" + ic("plus") + "Добавить устройство</button></div>" + (x.apps.length >= 5 ? '<div class="muted">Не больше 5 — удалите ненужные.</div>' : "") + "</div>";
}
async function devsLoad(M, again) {
  const C = M.querySelector("#mydev"); if (!C || PREVIEW) return;
  const [r, w] = await Promise.all([call0("mydevs").catch(() => null), call0("mywebsess").catch(() => null)]);
  if (!C.isConnected) return;
  C.querySelectorAll("[data-dv]").forEach((el) => {
    const o = r && r.apps && r.apps[el.dataset.dv];
    el.outerHTML = o ? dvFrom(o) : r ? "за 3 дня не входило" : "";
  });
  const L = ((w && w.list) || []).filter((l) => l.live || l.me);
  C.querySelector("#dvw").hidden = !L.length;
  C.querySelector("#dvw .dvg").insertAdjacentHTML("afterbegin", L.slice(0, 3).map((l) => dvCard("web", "Сайт почты" + (l.me ? ' <span class="pill ok">это вы</span>' : ""), dvFrom({ ip: l.ip, org: l.org, ts: isoTs(l.ts) }), "вход паролем в браузере",
    !l.me && l.t ? '<button type="button" class="sec" data-dwk="' + l.t + '" title="Завершить этот вход" aria-label="Завершить этот вход">' + ic("logout") + "</button>" : "", l.me ? "me" : "")).join(""));
  const m = (r && r.mua) || [], B = C.querySelector("#dvm");
  if (m.length) { B.innerHTML = '<span class="muted">Вы пишете из</span>' + m.map((y) => muaChip(y, "Последнее письмо из этой программы — " + ago(y.ts))).join(""); B.hidden = false; }
  C.querySelectorAll("[data-dwk]").forEach((b) => (b.onclick = async () => {
    if (!(await ask("Завершить этот вход на сайт? На том устройстве откроется страница входа. Пароль не меняется."))) return;
    try { toast((await call("mywebkill", { t: Number(b.dataset.dwk) })).message); again(); } catch (y) { fail(y); }
  }));
}
// Один вход строкой: чем, адрес, когда
const lgLine = (l) => '<div class="li dll"><span class="tic">' + ic(/sub/.test(l.via) ? "send" : /http/.test(l.via) ? "globe" : /sieve/.test(l.via) ? "sliders" : "mail") + '</span><div class="t"><div class="a">' + e(VIA[l.via] || l.via) + '</div><div class="muted">' + (innerIp(l.ip) ? "внутренний адрес " : "IP ") + e(l.ip) + " · " + ago(isoTs(l.ts)) + (l.n > 1 ? " · ×" + l.n : "") + "</div></div></div>";
const lgPlain = (L) => (L.length ? L.map(lgLine).join("") : empty("lock", "Входов не было", "За 3 дня в ящик никто не входил."));
// «Входы в ящик»: провайдеры за месяц, внутри — чем и когда входили за последние 3 дня
async function loginsLoad(C, L) {
  const hd = (r) => '<div class="chead"><h2>' + ic("lock") + " Входы в ящик</h2>" + r + "</div>";
  let r = null; if (!PREVIEW) try { r = await call0("mylogmap"); } catch (x) { /* покажем журнал за 3 дня */ }
  if (!C.isConnected) return;
  if (!r || !r.list.length) { C.innerHTML = hd('<span class="muted">за 3 дня</span>') + lgPlain(L); return moreRows(C, 3); }
  const seen = new Set(), row = (org, sub, last, D) => '<details class="dlg"' + (D.length ? "" : " data-no") + "><summary><span class=\"dlf\">" + (/^(локальная|внутренняя) сеть$/.test(org) ? ic("home") : flag(org) || ic("globe")) + '</span><span class="t"><b>' + e(org || "неизвестный провайдер") + "</b><small>" + sub + '</small></span><span class="dlt">' + ago(last) + "</span>" + ic("chev", "chev") + "</summary>" + (D.length ? D.map(lgLine).join("") : '<p class="muted">За последние 3 дня отсюда не входили.</p>') + "</details>";
  let h = r.list.map((x) => {
    const D = L.filter((l) => x.ips.includes(l.ip) || (x.org === "локальная сеть" && innerIp(l.ip))); D.forEach((l) => seen.add(l));
    return row(x.org, e(x.ips.slice(0, 2).join(", ")) + (x.n > 2 ? " и ещё " + (x.n - 2) : ""), Math.max(x.last, ...D.map((l) => isoTs(l.ts))), D);
  }).join("");
  // Адреса из журнала, которых нет в месячном списке: в основном сам сервер и веб-почта
  const R = L.filter((l) => !seen.has(l));
  if (R.length) h += row(R.every((l) => innerIp(l.ip)) ? "внутренняя сеть" : "другие адреса", e([...new Set(R.map((l) => l.ip))].slice(0, 2).join(", ")), Math.max(...R.map((l) => isoTs(l.ts))), R);
  C.innerHTML = hd('<span class="muted">за месяц · ' + r.n + " " + plural(r.n, "адрес", "адреса", "адресов") + "</span>") + '<div class="dls">' + h + '</div><div class="dlno"><span>Незнакомый провайдер или страна?</span><button type="button" class="sec" id="lgnm">Это не я</button></div>';
  C.querySelector("#lgnm").onclick = () => $("#nm").click();
}
