// ---------- Письмо: адреса плашками
// Поле адресов (#cto, #ccc) остаётся хранилищем строки «Имя <адрес>, адрес»: её читают отправка и черновик.
// Видно вместо него — плашки и поле для следующего адреса. book() — контакты для подсказок и имён
const OKADR = /^[^@\s<>",;]+@[^@\s<>",;]+\.[^@\s<>",;.]{2,}$/;
// «Иванов, Иван» <i@x.ru>, b@y.ru → плашки; кусок без адреса остаётся плашкой с ошибкой, а не теряется
function adrParse(s) {
  const out = [];
  for (const p of String(s || "").match(/(?:"[^"]*"|[^,;\n"]|")+/g) || []) {
    const t = p.trim(); if (!t) continue;
    const L = mPeople(t);
    if (L.length) L.forEach((x) => out.push(x)); else out.push({ n: "", e: t });
  }
  return out;
}
const adrStr = (x) => (x.n ? x.n.replace(/[<>",;]/g, "").trim() + " <" + x.e + ">" : x.e);
function chipField(inp, book) {
  const w = document.createElement("div"); w.className = "adrs";
  const v = document.createElement("input");
  v.type = "text"; v.inputMode = "email"; v.autocomplete = "off"; v.autocapitalize = "off"; v.spellcheck = false; v.setAttribute("enterkeyhint", "next");
  v.setAttribute("aria-label", inp.dataset.lb || "");
  const ph = inp.placeholder;
  let C = adrParse(inp.value), sel = false;
  const sync = (quiet) => {
    inp.value = C.map(adrStr).concat(v.value.trim() ? [v.value.trim()] : []).join(", ");
    if (!quiet) inp.dispatchEvent(new Event("input"));
  };
  // Телефон: пока поле не трогают, плашки стоят в одну строку, остальные — «ещё 2»
  const fold = () => {
    const A = [...w.querySelectorAll(".adr")]; A.forEach((x) => (x.hidden = false));
    const o = w.querySelector(".adrm"); if (o) o.remove();
    w.classList.remove("one");
    if (wide() || A.length < 2 || w.contains(document.activeElement) || !w.clientWidth) return;
    if (A[A.length - 1].offsetTop === A[0].offsetTop) return;
    const b = document.createElement("button"); b.type = "button"; b.className = "adrm"; b.textContent = "ещё 1"; b.onclick = () => v.focus();
    w.insertBefore(b, v); w.classList.add("one");
    for (let n = 1; n < A.length; n++) { A[A.length - n].hidden = true; b.textContent = "ещё " + n; if (b.offsetTop < A[0].offsetTop + A[0].offsetHeight) break; }
  };
  const draw = () => {
    w.querySelectorAll(".adr").forEach((x) => x.remove());
    C.forEach((x, i) => {
      if (!x.n) { const c = book().find((y) => y.e.toLowerCase() === x.e.toLowerCase()); if (c && c.n) x.n = c.n; }
      const ok = OKADR.test(x.e), d = document.createElement("span"); d.className = "adr" + (ok ? "" : " bad") + (sel && i === C.length - 1 ? " sel" : "");
      d.title = ok ? adrStr(x) : "Проверьте адрес: " + x.e;
      d.innerHTML = (ok ? avatar(x.n || x.e, x.e) : '<span class="adx">!</span>') + '<button type="button" class="adt" data-noen>' + e(x.n || x.e) + '</button><button type="button" class="adr0" aria-label="Убрать" title="Убрать">' + ic("x") + "</button>";
      // Фокус остаётся в поле: иначе набранное превратилось бы в плашку раньше нажатия и кнопка исчезла бы из-под пальца
      d.onmousedown = (ev) => ev.preventDefault();
      d.querySelector(".adr0").onclick = (ev) => { ev.stopPropagation(); C.splice(i, 1); sel = false; hap("s"); draw(); sync(); v.focus(); };
      // Нажатие на плашку — поправить адрес
      d.querySelector(".adt").onclick = (ev) => { ev.stopPropagation(); add(); const j = C.indexOf(x); if (j < 0) return; C.splice(j, 1); v.value = adrStr(x); draw(); sync(); v.focus(); };
      w.insertBefore(d, v);
    });
    v.placeholder = C.length ? "" : ph;
    fold();
  };
  const put = (L) => { L.forEach((x) => { if (!C.some((y) => y.e.toLowerCase() === x.e.toLowerCase())) C.push(x); }); sel = false; draw(); sync(); };
  const add = () => { const t = v.value; if (!t.trim()) return false; v.value = ""; put(adrParse(t)); return true; };
  w.appendChild(v); inp.type = "hidden"; inp.after(w);
  w.addEventListener("click", (ev) => { if (ev.target === w) v.focus(); });
  acBind(v, book, { after: w.closest(".cf"), has: (a) => C.some((y) => y.e.toLowerCase() === a.toLowerCase()), pick: (c) => { v.value = ""; put([{ n: c.n || "", e: c.e }]); } });
  v.addEventListener("keydown", (ev) => {
    if (ev.defaultPrevented) return;
    if (ev.key === "Backspace" && !v.value && C.length) {
      // Первый Backspace выделяет последнюю плашку, второй — убирает
      ev.preventDefault(); if (sel) { C.pop(); sel = false; draw(); sync(); } else { sel = true; draw(); }
      return;
    }
    if (sel) { sel = false; draw(); }
    if (ev.key === "Enter" || ev.key === "," || ev.key === ";" || (ev.key === " " && OKADR.test(v.value.trim()))) { ev.preventDefault(); add(); }
  });
  // Телефон: запятая с экранной клавиатуры приходит вводом, а не клавишей
  v.addEventListener("input", () => { if (/[,;\n]\s*$/.test(v.value) && (v.value.match(/"/g) || []).length % 2 === 0) add(); else sync(); });
  v.addEventListener("paste", (ev) => { const t = ev.clipboardData && ev.clipboardData.getData("text"); if (t && mPeople(t).length) { ev.preventDefault(); v.value += t; add(); } });
  v.addEventListener("blur", () => { if (sel) { sel = false; draw(); } add(); setTimeout(fold, 0); });
  v.addEventListener("focus", fold);
  inp.focus = () => v.focus();
  draw(); sync(true); setTimeout(fold, 400);
  return { draw, bad: () => C.find((x) => !OKADR.test(x.e)) || null, commit: add };
}
