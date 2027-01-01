// ---------- «Ваш бренд»: логотип, название и цвет почты — с живым предпросмотром
// Цвет логотипа → ближайший из наших наборов: у них проверен контраст текста и кнопок
const BRHUE = [["red", 350], ["orange", 18], ["amber", 38], ["green", 140], ["teal", 178], ["blue", 214], ["indigo", 242], ["violet", 266], ["pink", 326]];
// Работаем с уменьшенной копией: на телефоне большая картинка занимала бы сотни мегабайт
const BRMAX = 900;
const brCanvas = (w, h) => { const c = document.createElement("canvas"); c.width = w; c.height = h || w; return c; };
function brRead(f) {
  return new Promise((ok, no) => {
    if (!f) return no(new Error("Выберите картинку"));
    if (f.size > 12 * 1048576) return no(new Error("Картинка больше 12 МБ"));
    const u = URL.createObjectURL(f), im = new Image();
    im.onerror = () => { URL.revokeObjectURL(u); no(new Error("Не получилось открыть картинку — подойдут PNG, SVG, JPEG и WebP")); };
    im.onload = () => {
      try {
        const w = im.naturalWidth || 512, h = im.naturalHeight || 512, svg = /svg/.test(f.type), k = svg ? BRMAX / Math.max(w, h) : Math.min(1, BRMAX / Math.max(w, h));
        const c = brCanvas(Math.max(1, Math.round(w * k)), Math.max(1, Math.round(h * k)));
        const x = c.getContext("2d", { willReadFrequently: true }); x.imageSmoothingQuality = "high"; x.drawImage(im, 0, 0, c.width, c.height);
        ok(c);
      } catch (x) { no(new Error("Не получилось открыть картинку — подойдут PNG, SVG, JPEG и WebP")); } finally { URL.revokeObjectURL(u); }
    };
    im.src = u;
  });
}
// Прозрачна ли картинка и какого цвета её края; одноцветный фон можно убрать
function brScan(c) {
  const w = c.width, h = c.height, d = c.getContext("2d").getImageData(0, 0, w, h).data, at = (x, y) => { const i = (y * w + x) * 4; return [d[i], d[i + 1], d[i + 2], d[i + 3]]; };
  const q = [at(0, 0), at(w - 1, 0), at(0, h - 1), at(w - 1, h - 1)], a = q[0];
  const opaque = q.every((p) => p[3] > 250), flat = opaque && q.every((p) => Math.abs(p[0] - a[0]) + Math.abs(p[1] - a[1]) + Math.abs(p[2] - a[2]) < 30);
  return { opaque, flat, bg: a, light: flat && Math.min(a[0], a[1], a[2]) > 225 };
}
// Фон — от краёв внутрь: белое внутри самого логотипа остаётся
function brCut(src, bg) {
  const w = src.width, h = src.height, c = brCanvas(w, h), x = c.getContext("2d", { willReadFrequently: true }); x.drawImage(src, 0, 0);
  const im = x.getImageData(0, 0, w, h), d = im.data, seen = new Uint8Array(w * h), st = [];
  const dist = (i) => Math.abs(d[i * 4] - bg[0]) + Math.abs(d[i * 4 + 1] - bg[1]) + Math.abs(d[i * 4 + 2] - bg[2]);
  const put = (i) => { if (!seen[i]) { seen[i] = 1; st.push(i); } };
  for (let i = 0; i < w; i++) { put(i); put((h - 1) * w + i); }
  for (let i = 0; i < h; i++) { put(i * w); put(i * w + w - 1); }
  while (st.length) {
    const i = st.pop(), k = dist(i), px = i % w;
    // Край логотипа сглажен: чем ближе пиксель к фону, тем он прозрачнее
    if (k > 54) { d[i * 4 + 3] = Math.min(d[i * 4 + 3], Math.round(Math.min(1, k / 200) * 255)); continue; }
    d[i * 4 + 3] = 0;
    if (px > 0) put(i - 1);
    if (px < w - 1) put(i + 1);
    if (i >= w) put(i - w);
    if (i < w * (h - 1)) put(i + w);
  }
  x.putImageData(im, 0, 0);
  return c;
}
// Пустые поля вокруг логотипа обрезаем: иначе в маленьком значке он почти не виден
function brTrim(c) {
  const w = c.width, h = c.height, d = c.getContext("2d").getImageData(0, 0, w, h).data;
  let x0 = w, y0 = h, x1 = -1, y1 = -1;
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) if (d[(y * w + x) * 4 + 3] > 12) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
  if (x1 < 0) return null;
  const o = brCanvas(x1 - x0 + 1, y1 - y0 + 1); o.getContext("2d").drawImage(c, -x0, -y0);
  return o;
}
function brHue(c) {
  const k = Math.min(1, 96 / Math.max(c.width, c.height)), s = brCanvas(Math.max(1, Math.round(c.width * k)), Math.max(1, Math.round(c.height * k))), x = s.getContext("2d");
  x.drawImage(c, 0, 0, s.width, s.height);
  const d = x.getImageData(0, 0, s.width, s.height).data, H = new Array(36).fill(0); let all = 0, col = 0;
  for (let i = 0; i < d.length; i += 4) {
    const a = d[i + 3] / 255, r = d[i], g = d[i + 1], b = d[i + 2], mx = Math.max(r, g, b), mn = Math.min(r, g, b), df = mx - mn; if (a < 0.4 || mn > 238) continue;
    all += a; if (df < 45) continue;
    let q = mx === r ? ((g - b) / df) % 6 : mx === g ? (b - r) / df + 2 : (r - g) / df + 4; q = (q * 60 + 360) % 360;
    H[Math.floor(q / 10) % 36] += (a * df) / 255; col += a;
  }
  if (!all) return "";
  if (col / all < 0.06) return "graphite";
  const S = H.map((v, i) => v + 0.6 * (H[(i + 1) % 36] + H[(i + 35) % 36])), h = S.indexOf(Math.max(...S)) * 10 + 5, df = (a, b) => Math.min(Math.abs(a - b), 360 - Math.abs(a - b));
  return BRHUE.slice().sort((a, b) => df(a[1], h) - df(b[1], h))[0][0];
}
// Квадрат нужного размера. plate — подложка ("" — без неё), pad — поля вокруг логотипа, round — скруглить углы
function brDraw(src, size, plate, pad, round) {
  const c = brCanvas(size), x = c.getContext("2d"), r = round ? size * 0.225 : 0; x.imageSmoothingQuality = "high";
  x.beginPath();
  if (r) { x.moveTo(r, 0); x.arcTo(size, 0, size, size, r); x.arcTo(size, size, 0, size, r); x.arcTo(0, size, 0, 0, r); x.arcTo(0, 0, size, 0, r); x.closePath(); } else x.rect(0, 0, size, size);
  if (plate) { x.fillStyle = plate; x.fill(); }
  if (plate || !pad) x.clip();
  const box = size * (1 - 2 * pad), k = Math.min(box / src.width, box / src.height), w = src.width * k, h = src.height * k;
  x.drawImage(src, (size - w) / 2, (size - h) / 2, w, h);
  return c;
}
function brPics(o) {
  const col = "rgb(" + o.bg.slice(0, 3).join(",") + ")", full = o.whole && Math.abs(o.c.width / o.c.height - 1) < 0.12, plate = o.whole ? col : o.plate;
  const sq = full ? (() => { const s = Math.min(o.c.width, o.c.height), q = brCanvas(s); q.getContext("2d").drawImage(o.c, (s - o.c.width) / 2, (s - o.c.height) / 2); return q; })() : o.c;
  const pad = full ? 0 : plate ? 0.14 : 0.01, solid = plate || "#ffffff";
  return { logo: brDraw(sq, 192, plate, pad, full || !!plate), "icon-192": brDraw(sq, 192, plate, pad, full || !!plate), "icon-512": brDraw(sq, 512, plate, pad, full || !!plate),
    "icon-mask": brDraw(sq, 512, solid, full ? 0.1 : 0.21, false), "icon-apple": brDraw(sq, 180, solid, full ? 0 : 0.15, false) };
}
const brBlob = (c) => new Promise((ok, no) => c.toBlob((b) => (b ? ok(b) : no(new Error("Не получилось подготовить логотип"))), "image/png"));
const brUp = (b, n) => new Promise((ok, no) => { const it = { name: n }; upFile(b, it, () => { if (it.st === "ok") ok(it.f); else if (it.st === "err") no(new Error("Логотип не загрузился: " + it.err)); }); });
// Новый вид — сразу, без перезагрузки страницы
function brandLive(b, src) {
  for (const k of ["name", "acc", "logo"]) BRAND[k] = (b && b[k]) || "";
  if (src) document.querySelectorAll("#hd .logo, #splogo, link[rel=icon]").forEach((x) => { if (x.tagName === "LINK") x.href = src; else x.src = src; });
  tabUnread.t0 = appName(); tabUnread(UNREAD || 0);
  applyPrefs(); setTabs(ownTabs()); setBadge(ME.requests || 0); setUnread(UNREAD || 0);
  markTab(markTab.t || TAB, true);
}
function brStage(host, dom) {
  const lg = '<img class="bzl" alt="">', nm = '<span class="bzn"></span>';
  return '<div class="bzsw" id="bzsw"><i></i><i></i></div>' +
    '<div class="bzsh"><span class="bzsp">' + ic("eye") + 'Так увидят пользователи</span><div class="bztt" role="radiogroup" aria-label="Тема предпросмотра"><button type="button" role="radio" data-bzt="l" title="Светлая тема" aria-label="Светлая тема">' + ic("sun") + '</button><button type="button" role="radio" data-bzt="d" title="Тёмная тема" aria-label="Тёмная тема">' + ic("moon") + "</button></div></div>" +
    '<div class="bzvs" data-noswipe aria-hidden="true">' +
    '<div class="bzw"><div class="bzwb"><i></i><i></i><i></i><span class="bzwt">' + lg + nm + '</span></div><div class="bzwu">' + ic("lock") + e(host) + '</div><div class="bzwi">' + lg + '<b class="bzn"></b><small>Войдите в свой почтовый ящик</small><span class="bzf0">' + ic("mail") + "ivan@" + e(dom) + '</span><span class="bzf0">' + ic("lock") + '••••••••••</span><span class="bzbt">Войти</span></div></div>' +
    '<div class="bzp"><div class="bzps"><div class="bzpt"><span>9:41</span><i></i></div><div class="bzpn">' + lg + '<div><b>Анна Петрова</b><small>Встреча в четверг</small></div><em>сейчас</em></div><div class="bzpg"><span><i></i><u></u></span><span><i></i><u></u></span><span><i></i><u></u></span><span class="me">' + lg + '<u class="bzn"></u></span><span><i></i><u></u></span><span><i></i><u></u></span></div></div></div>' +
    '<div class="bzm"><div class="bzmh">' + lg + '<b class="bzn"></b></div><div class="bzmb">Код подтверждения</div><div class="bzmt"><p>Здравствуйте! Вот код для входа:</p><b>482 915</b><span class="bzbt">Открыть почту</span><small class="bzn"></small></div></div></div>';
}
async function vBrand() {
  const T = TAB, r = await call("adm_brand");
  if (TAB !== T) return;
  const b0 = r.brand || { name: "", acc: "", logo: false }, on = !!r.brand, dflt = "Почта " + (r.dom || "");
  // pic — выбранная картинка; logo: keep — как сейчас, "" — обычный значок, new — загрузить pic
  const S = { name: b0.name || "", acc: b0.acc || "violet", logo: b0.logo ? "keep" : "", pic: null, src: "", file: "", tone: isDark() ? "d" : "l", hue: "" };
  const cur = ($("#hd .logo") || {}).src || "img/icon-192.png", std = b0.logo ? "img/std-192.png" : cur;
  $("#main").innerHTML = '<div class="bzg"><div class="bzs" id="bzs">' + brStage(r.host, r.dom || r.host) + "</div>" +
    '<div class="bzc"><div class="card bzk"><h2>' + ic("img") + ' Логотип</h2><div class="bzd" id="bzd"><button type="button" class="bzdp" id="bzpk" aria-label="Выбрать логотип"><img alt="" id="bzpi"><span>' + ic("up") + '</span></button><div class="bzdt"><b id="bzdn"></b><small id="bzds"></small><div class="btns"><button type="button" id="bzup">' + ic("up") + '<span></span></button><button type="button" class="sec" id="bzx">' + ic("x") + "Убрать</button></div></div></div>" +
    '<div id="bzo"></div><input type="file" id="bzf" accept="image/png,image/svg+xml,image/jpeg,image/webp" hidden></div>' +
    '<div class="card bzk"><h2>' + ic("pen") + ' Название</h2><div class="bzin"><input id="bznm" maxlength="30" autocomplete="off" placeholder="' + e(dflt) + '" value="' + e(S.name) + '" aria-label="Название почты"><span id="bznc"></span></div><div class="muted bzh" id="bznh"></div></div>' +
    '<div class="card bzk"><h2>' + ic("brand") + ' Цвет · <span class="acn" id="bzcn"></span></h2><div class="accs bzcs">' + Object.keys(ACC).filter((k) => k !== "xmas").map((k) => '<button type="button" data-bc="' + k + '" aria-label="Цвет: ' + ACCN[k] + '" title="' + ACCN[k] + '" style="background:linear-gradient(135deg,' + ACC[k][0] + "," + ACC[k][1] + " 60%," + ACC[k][2] + ')"></button>').join("") + '</div><div id="bzch"></div><div class="muted bzh">Кнопки, ссылки и письма. Кто выбрал свой цвет в профиле, останется с ним.</div></div>' +
    '<div class="bzsv"><button type="button" class="big" id="bzgo">' + ic("check") + '<span>Сохранить</span></button>' + (on ? '<button type="button" class="sec big" id="bzrs">' + ic("refresh") + "Вернуть обычный вид</button>" : "") + "</div>" +
    '<div class="card bzk bzw0"><h2>' + ic("eye") + ' Где появится</h2><div class="bzwl">' + [["globe", "Сайт и вкладка браузера"], ["lock", "Страница входа"], ["phone", "Значок на телефоне"], ["bell", "Уведомления браузера"], ["mail", "Письма с кодами и приветствием"], ["key", "Google Authenticator и другие"]].concat(r.wm === "rc" ? [["in", "Веб-почта Roundcube"]] : []).map((x) => "<span>" + ic(x[0]) + x[1] + "</span>").join("") + '</div><div class="muted bzh">Имя и фото бота меняются в самом MAX. ' + (r.wm === "rc" ? "" : "В Nextcloud своё оформление: «Параметры администрирования» → «Оформление». ") + "Установленный значок на телефоне сменится, если добавить его заново.</div></div></div></div>";
  const M = $("#main"), q = (s) => M.querySelector(s);
  const dirty = () => S.name.trim() !== (b0.name || "") || S.acc !== (b0.acc || "violet") || (S.logo === "new" || (S.logo === "") === !!b0.logo);
  const draw = () => {
    const img = S.logo === "new" ? S.src : S.logo === "keep" ? cur : std, own = S.logo !== "", nm = S.name.trim();
    M.querySelectorAll(".bzl, #bzpi").forEach((x) => { if (x.getAttribute("src") !== img) x.src = img; });
    M.querySelectorAll(".bzn").forEach((x) => (x.textContent = nm || dflt));
    const st = q("#bzs"), X = ACCX[S.acc] || ["#7c3aed", "#a78bfa", "#7c3aed"], a = ACC[S.acc];
    st.style.setProperty("--b1", X[0]); st.style.setProperty("--b2", a[1]); st.style.setProperty("--b3", a[2]);
    st.dataset.t = S.tone; M.querySelectorAll("[data-bzt]").forEach((x) => { x.classList.toggle("on", x.dataset.bzt === S.tone); x.setAttribute("aria-checked", x.dataset.bzt === S.tone); });
    q("#bzdn").textContent = S.logo === "new" ? S.file : own ? "Ваш логотип" : "Обычный значок";
    q("#bzds").textContent = own ? "Значки всех размеров готовы" : "PNG, SVG, JPEG или WebP. Лучше квадратный, от 512 точек";
    q("#bzup span").textContent = own ? "Заменить" : "Загрузить"; q("#bzx").hidden = !own;
    q("#bznc").textContent = [...S.name].length + " / 30";
    q("#bznh").textContent = nm.length > 12 ? "Под значком на телефоне поместится около 12 знаков — остальное скроется." : nm ? "Коротко — поместится и под значком на телефоне." : "Не заполнено — будет «" + dflt + "».";
    q("#bzcn").textContent = ACCN[S.acc];
    M.querySelectorAll("[data-bc]").forEach((x) => { const y = x.dataset.bc === S.acc; x.classList.toggle("on", y); x.innerHTML = y ? ic("check") : ""; x.setAttribute("aria-pressed", y); });
    const hc = q("#bzch"); hc.innerHTML = S.hue && S.hue !== S.acc ? '<button type="button" class="sec bzhu">' + ic("zap") + "<span>Как в логотипе: </span><b>" + ACCN[S.hue] + "</b></button>" : "";
    if (hc.firstChild) hc.firstChild.onclick = () => { S.acc = S.hue; hap("s"); draw(); };
    const go1 = q("#bzgo"); go1.disabled = !dirty();
    opts();
  };
  // Настройки картинки — только когда выбрана новая: убрать фон и подложка
  const opts = () => {
    const el = q("#bzo"), p = S.pic; if (S.logo !== "new" || !p) { el.innerHTML = ""; return; }
    const wideL = p.o.c.width / p.o.c.height > 2.2;
    el.innerHTML = (p.scan.flat ? '<div class="tgs bzt1">' + tgl("bzcut", "Убрать фон картинки", "останется только сам логотип", p.cut) + "</div>" : "") +
      (p.o.whole ? "" : '<div class="lbl">Подложка значка</div><div class="seg fit" id="bzpl">' + [["#ffffff", "Белая"], ["acc", "В цвет почты"], ["#111827", "Тёмная"], ["", "Без неё"]].map((x) => '<button type="button" class="' + (p.plate === x[0] ? "on" : "") + '" data-pl="' + x[0] + '">' + x[1] + "</button>").join("") + "</div>" + (p.plate === "" ? '<div class="muted bzh">Без подложки проверьте, что логотип виден и в светлой, и в тёмной теме.</div>' : "")) +
      (wideL ? '<div class="bzwn">' + ic("eye") + "<span>Логотип широкий, в квадратном значке он мелкий. Лучше загрузить только знак, без надписи: название и так стоит рядом.</span></div>" : "");
    if (el.querySelector("[data-tg=bzcut]")) el.querySelector("[data-tg=bzcut]").onchange = (ev) => { p.cut = ev.target.checked; make(); draw(); };
    el.querySelectorAll("[data-pl]").forEach((x) => (x.onclick = () => { p.plate = x.dataset.pl; hap("s"); make(); draw(); }));
  };
  const make = () => {
    const p = S.pic, cut = p.scan.flat && p.cut, t = brTrim(cut ? brCut(p.raw, p.scan.bg) : p.raw);
    if (!t) throw new Error("Картинка пустая");
    p.o = { c: t, bg: p.scan.bg, whole: p.scan.opaque && !cut, plate: p.plate === "acc" ? (ACCX[S.acc] || ["#7c3aed"])[0] : p.plate };
    p.pics = brPics(p.o); S.src = p.pics.logo.toDataURL("image/png"); S.hue = brHue(t);
  };
  const take = async (f) => {
    try {
      const raw = await brRead(f), scan = brScan(raw), was = [S.pic, S.src, S.hue];
      S.pic = { raw, scan, cut: scan.light, plate: "#ffffff" };
      try { make(); } catch (x) { [S.pic, S.src, S.hue] = was; throw x; }
      S.logo = "new"; S.file = f.name || "Новый логотип";
      // Цвет ещё не выбирали — сразу подбираем под логотип
      if (S.acc === "violet" && !b0.acc && S.hue) S.acc = S.hue;
      hap("n", "success"); draw();
    } catch (x) { fail(x); }
  };
  const F = q("#bzf"), D = q("#bzd");
  q("#bzup").onclick = q("#bzpk").onclick = () => F.click();
  F.onchange = () => { const f = F.files[0]; F.value = ""; if (f) take(f); };
  D.addEventListener("dragover", (ev) => { if ([...ev.dataTransfer.types].includes("Files")) { ev.preventDefault(); D.classList.add("drop"); } });
  D.addEventListener("dragleave", (ev) => { if (!D.contains(ev.relatedTarget)) D.classList.remove("drop"); });
  D.addEventListener("drop", (ev) => { ev.preventDefault(); D.classList.remove("drop"); if (ev.dataTransfer.files[0]) take(ev.dataTransfer.files[0]); });
  q("#bzx").onclick = () => { S.logo = ""; S.pic = null; S.hue = ""; hap("s"); draw(); };
  q("#bznm").oninput = (ev) => { S.name = ev.target.value; draw(); };
  M.querySelectorAll("[data-bc]").forEach((x) => (x.onclick = () => { S.acc = x.dataset.bc; hap("s"); if (S.pic && S.pic.plate === "acc") make(); draw(); }));
  M.querySelectorAll("[data-bzt]").forEach((x) => (x.onclick = () => { S.tone = x.dataset.bzt; hap("s"); draw(); }));
  q("#bzgo").onclick = async () => {
    const B = q("#bzgo"); B.disabled = true; B.querySelector("span").textContent = "Сохраняю…";
    try {
      let logo = S.logo;
      if (logo === "new") { logo = {}; for (const k of Object.keys(S.pic.pics)) logo[k] = await brUp(await brBlob(S.pic.pics[k]), k + ".png"); }
      const z = await call("adm_brand", { op: "set", name: S.name.trim(), acc: S.acc === "violet" ? "" : S.acc, logo: logo });
      brandLive(z.brand, S.logo === "new" ? S.src : S.logo === "keep" ? "" : std);
      doneFx("Готово", (z.brand && z.brand.name) || dflt); if (TAB === T) vBrand().catch(fail);
    } catch (x) { fail(x); B.querySelector("span").textContent = "Сохранить"; draw(); }
  };
  if (q("#bzrs")) q("#bzrs").onclick = async () => {
    if (!(await ask("Вернуть обычный вид? Ваш логотип, название и цвет удалятся с сервера."))) return;
    try { const z = await call("adm_brand", { op: "reset" }); brandLive(z.brand, std); toast(z.message); if (TAB === T) vBrand().catch(fail); } catch (x) { fail(x); }
  };
  draw();
}
