// ---------- Шрифт, своё фото на фоне, вложения в списке писем и живые мелочи
const FONTS = { serif: "С засечками", round: "Округлый" };
const fontHtml = () => [["", "Обычный", "привычный"]].concat([["serif", FONTS.serif, "для долгого чтения"], ["round", FONTS.round, "мягче и дружелюбнее"]]).map((x) => '<button type="button" class="f-' + (x[0] || "std") + ((PREF.font || "") === x[0] ? " on" : "") + '" data-fnt="' + x[0] + '" aria-pressed="' + ((PREF.font || "") === x[0]) + '"><b>Аа</b><span>' + x[1] + "<small>" + x[2] + "</small></span></button>").join("");

// Своё фото: уменьшенная копия — только на этом устройстве, на сервер не уходит
const BGPK = "jsm_bgp";
let BGPH;
const bgPhoto = () => { if (BGPH === undefined) { try { BGPH = JSON.parse(sget(LS, BGPK) || "null"); } catch (x) { BGPH = null; } if (!BGPH || !/^data:image\/jpeg;base64,/.test(BGPH.u || "")) BGPH = null; } return BGPH; };
// Насколько приглушить: чем сильнее фото спорит с темой по яркости, тем плотнее слой — текст читается всегда
function bgDim(lum) { const d = Math.abs((isDark() ? 0.07 : 0.96) - lum); return Math.max(0.55, Math.min(0.95, 0.64 + 0.3 * d + ({ "-": -0.08, "+": 0.1 }[PREF.bgd] || 0))); }
function bgOwn(el) {
  const p = bgPhoto(); if (!p) return;
  if (!el.firstChild) { el.innerHTML = "<i></i><b></b>"; el.firstChild.style.backgroundImage = 'url("' + p.u + '")'; }
  el.lastChild.style.opacity = bgDim(p.l).toFixed(2);
}
const bgOwnTile = () => { const p = bgPhoto(), on = effBg() === "own"; return '<button type="button" class="' + (on ? "on" : "") + '" id="bgown" aria-pressed="' + on + '"><i class="skp bgp b-pick">' + (p ? '<img alt="" src="' + p.u + '">' : ic("img")) + "</i><span>" + BGN.own + "</span></button>"; };
const bgOwnOpts = () => '<input type="file" id="bgf" accept="image/*" hidden>' + (effBg() !== "own" ? "" : '<div class="bgoo">' + segPref("Фото на фоне", "bgd", PREF.bgd || "", [["-", "Ярче"], ["", "Обычно"], ["+", "Спокойнее"]]) +
  '<div class="btns"><button type="button" class="sec" id="bgch">' + ic("img") + 'Другое фото</button><button type="button" class="sec" id="bgrm">' + ic("x") + 'Убрать</button></div><div class="muted">Фото хранится только на этом устройстве.</div></div>');
function bgPack(f) {
  return new Promise((ok, no) => {
    if (f.size > 30 * 1048576) return no(new Error("Фото больше 30 МБ"));
    const u = URL.createObjectURL(f), im = new Image();
    im.onerror = () => { URL.revokeObjectURL(u); no(new Error("Не получилось открыть фото")); };
    im.onload = () => {
      URL.revokeObjectURL(u);
      const draw = (mx) => { const k = Math.min(1, mx / Math.max(im.naturalWidth, im.naturalHeight)), c = document.createElement("canvas"); c.width = Math.max(1, Math.round(im.naturalWidth * k)); c.height = Math.max(1, Math.round(im.naturalHeight * k)); const x = c.getContext("2d"); x.fillStyle = "#fff"; x.fillRect(0, 0, c.width, c.height); x.drawImage(im, 0, 0, c.width, c.height); return c; };
      const s = draw(32), d = s.getContext("2d").getImageData(0, 0, s.width, s.height).data; let l = 0;
      for (let i = 0; i < d.length; i += 4) l += (0.2126 * d[i] + 0.7152 * d[i + 1] + 0.0722 * d[i + 2]) / 255;
      l /= d.length / 4;
      for (const [mx, q] of [[1600, 0.72], [1280, 0.66], [960, 0.6]]) { const v = draw(mx).toDataURL("image/jpeg", q); if (v.length < 700000) return ok({ u: v, l: Math.round(l * 100) / 100 }); }
      no(new Error("Фото слишком подробное — возьмите другое"));
    };
    im.src = u;
  });
}
function bgOwnBind(M, set) {
  const F = M.querySelector("#bgf"), B = M.querySelector("#bgown"); if (!F || !B) return;
  // Прежний фон на экране — с другим фото: слой пересоздаём
  const drop = () => { const el = $("#bgd"); if (el) el.remove(); };
  B.onclick = () => { if (bgPhoto() && effBg() !== "own") set("bg", "own"); else F.click(); };
  F.onchange = async () => {
    const f = F.files[0]; F.value = ""; if (!f) return;
    try {
      const p = await bgPack(f);
      try { localStorage.setItem(BGPK, JSON.stringify(p)); } catch (x) { throw new Error("На устройстве не хватило места для фото"); }
      BGPH = p; drop(); set("bg", "own");
    } catch (x) { fail(x); }
  };
  if (M.querySelector("#bgch")) M.querySelector("#bgch").onclick = () => F.click();
  if (M.querySelector("#bgrm")) M.querySelector("#bgrm").onclick = () => { try { localStorage.removeItem(BGPK); } catch (x) { /* нет хранилища */ } BGPH = null; drop(); set("bg", ""); };
}

// Вложения прямо в строке письма: имена приходят вторым запросом, место под них уже оставлено — строки не прыгают.
// Письмо не меняется, поэтому каждое спрашиваем один раз
const ATTC = {};
const chipsH = (L) => (L ? L.slice(0, 2).map((a) => '<button type="button" class="mlc k' + (extK(a.n) || (/^image\//.test(a.t) ? "img" : "x")) + '" data-mc="' + a.i + '" title="' + e(a.n) + " · " + fmtB(a.z) + '"><i>' + e((extOf(a.n) || "файл").slice(0, 4).toUpperCase()) + "</i><span>" + e(a.n.replace(/\.[a-z0-9]{1,5}$/i, "")) + "</span></button>").join("") + (L.length > 2 ? '<em>+' + (L.length - 2) + "</em>" : "") : '<u></u>');
function attChips(box) {
  const R = [...box.querySelectorAll(".mlat:not([data-ok])")].map((x) => [x, x.closest("[data-mid]").dataset.mid]);
  const fill = (x, id) => {
    const L = ATTC[id]; x.dataset.ok = "1"; if (!L || !L.length) return x.remove();
    x.innerHTML = chipsH(L);
    x.querySelectorAll("[data-mc]").forEach((b) => {
      const a = L.find((y) => y.i === Number(b.dataset.mc));
      b.onclick = async (ev) => {
        ev.stopPropagation(); ev.preventDefault(); if (b.classList.contains("busy")) return;
        // Идёт выбор писем — нажатие выбирает письмо, а не открывает файл
        if (box.classList.contains("selm")) return b.closest("[data-mid]").querySelector(".avw").click();
        hap("s"); b.classList.add("busy");
        try { const u = (await call("myatt", { id: id, n: a.i })).url, o = { name: a.n, type: a.t, size: a.z }; if (canView(o)) attView(u, o); else await saveFile(u, a.n); } catch (x2) { fail(x2); } finally { b.classList.remove("busy"); }
      };
    });
  };
  const need = [];
  for (const [x, id] of R) if (ATTC[id]) fill(x, id); else need.push([x, id]);
  if (!need.length) return;
  call0("mymatts", { ids: [...new Set(need.map((y) => y[1]))].slice(0, 25) }).then((r) => {
    for (const [x, id] of need) { ATTC[id] = (r.m && r.m[id]) || []; if (x.isConnected) fill(x, id); }
  }).catch(() => need.forEach(([x]) => x.remove()));
}

// Цвет отправителя — тот же, что у его кружка
const avTone = (a) => { const x = /<([^>]+)>/.exec(a || ""); return avHash((x ? x[1] : a || "?").trim())[1]; };
// Звёздочка «вспыхивает», самолётик улетает — если анимация не выключена
function starFx(b) { if (RMO()) return; b.classList.remove("pop"); void b.offsetWidth; b.classList.add("pop"); setTimeout(() => b.classList.remove("pop"), 700); }
function sendFx() {
  if (RMO()) return;
  const d = document.createElement("div"); d.className = "sndfx"; d.setAttribute("aria-hidden", "true"); d.innerHTML = "<i></i>" + ic("send");
  document.body.appendChild(d); setTimeout(() => d.remove(), 1300);
}

// Окно письма на компьютере: в углу поверх почты (можно читать и листать), свёрнутое полоской или во весь размер
const CWB = [["min", "cmin", "Свернуть окно"], ["dock", "cdock", "Письмо в углу"], ["", "cmax", "Во весь размер"]];
// Открыто письмо справа — окно встаёт над списком, чтобы его не закрыть; перетащили сами — не трогаем
function cwPlace() {
  const m = document.querySelector(".pgd.cwin"), rd = $("#mread"), l = $("#mlist"); if (!m || m.style.left) return;
  const on = !!(rd && rd.dataset.mid && l); m.classList.toggle("cwl", on); if (!on) return;
  const x = l.getBoundingClientRect().left; m.style.setProperty("--cwx", Math.round(x) + "px"); m.style.setProperty("--cww", Math.round(Math.max(430, Math.min(560, rd.getBoundingClientRect().left - x - 8))) + "px");
}
function cwInit(m) {
  if (!m.classList.contains("cwin")) return;
  const hd = m.querySelector(".pghd"), ttl = hd.querySelector("b"), t0 = ttl.textContent;
  const set = (k) => {
    const free = k === "dock" || k === "min", i = BACK.indexOf(m.close);
    m.dataset.cw = k; m.classList.toggle("page", !free); m.classList.toggle("pgd", free); m.setAttribute("aria-modal", String(!free));
    if (m.bg) m.bg.hidden = free;
    // Свободное окно не держит страницу: «Назад», Esc и переходы по разделам относятся к почте под ним
    if (free && i >= 0) BACK.splice(i, 1); else if (!free && i < 0) BACK.push(m.close);
    syncBack(); document.body.classList.toggle("noscroll", !!document.querySelector(".page"));
    if (!free) { m.style.left = m.style.top = ""; } else cwPlace();
    const sj = m.querySelector("#csj"); ttl.textContent = k === "min" && sj && sj.value.trim() ? sj.value.trim() : t0;
    hd.querySelectorAll("[data-cw]").forEach((b) => (b.hidden = b.dataset.cw === k));
  };
  hd.querySelector(".pgx").insertAdjacentHTML("beforebegin", CWB.map((b) => '<button type="button" class="ib cwb" data-cw="' + b[0] + '" title="' + b[2] + '" aria-label="' + b[2] + '">' + ic(b[1]) + "</button>").join(""));
  hd.querySelectorAll("[data-cw]").forEach((b) => (b.onclick = (ev) => { ev.stopPropagation(); hap("s"); const k = b.dataset.cw; if (k !== "min") sset(LS, "jsm_cw", k || "c"); set(k); }));
  // Полоску разворачивает нажатие, окно в углу перетаскивается за шапку
  hd.addEventListener("pointerdown", (ev) => {
    if (ev.button || ev.target.closest("button") || !m.classList.contains("pgd")) return;
    const r = m.getBoundingClientRect(), dx = ev.clientX - r.left, dy = ev.clientY - r.top; let mv = false;
    const go1 = (e2) => { if (!mv && Math.abs(e2.clientX - ev.clientX) + Math.abs(e2.clientY - ev.clientY) < 5) return; mv = true; if (m.dataset.cw !== "dock") return; m.classList.remove("cwl"); m.style.left = Math.max(8, Math.min(innerWidth - r.width - 8, e2.clientX - dx)) + "px"; m.style.top = Math.max(8, Math.min(innerHeight - 60, e2.clientY - dy)) + "px"; };
    const up = () => { document.removeEventListener("pointermove", go1); document.removeEventListener("pointerup", up); if (!mv && m.dataset.cw === "min") set("dock"); };
    document.addEventListener("pointermove", go1); document.addEventListener("pointerup", up); ev.preventDefault();
  });
  // Esc, пока пишут в окне, закрывает его — остальное уйдёт в «Черновики»
  m.addEventListener("keydown", (ev) => { if (ev.key === "Escape" && m.classList.contains("pgd")) { ev.stopPropagation(); m.close(); } });
  set(window.innerWidth >= 1100 && sget(LS, "jsm_cw") !== "c" ? "dock" : "");
}
// Вид списка писем: маленькие образцы вместо слов
const densHtml = () => [["2", "Просторный", "две строки текста"], ["", "Обычный", "строка текста"], ["1", "Компактный", "больше писем на экране"]].map((x) => '<button type="button" class="d' + (x[0] || "0") + ((PREF.dense || "") === x[0] ? " on" : "") + '" data-dn="' + x[0] + '" aria-pressed="' + ((PREF.dense || "") === x[0]) + '"><i class="dns" aria-hidden="true">' + "<u><s></s><em></em></u>".repeat(x[0] === "1" ? 4 : x[0] === "2" ? 2 : 3) + "</i><span>" + x[1] + "<small>" + x[2] + "</small></span></button>").join("");
