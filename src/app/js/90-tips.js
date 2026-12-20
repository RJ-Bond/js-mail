})();
// Подсказки при наведении в стиле приложения вместо серых системных (только мышь)
(() => {
  if (!window.matchMedia || !matchMedia("(hover:hover) and (pointer:fine)").matches) return;
  let tip = null, cur = null, tmr = 0;
  const hide = () => { clearTimeout(tmr); cur = null; if (tip) tip.classList.remove("on"); };
  const show = (el) => {
    const t = el.dataset.tip;
    if (!t || !el.isConnected) return;
    if (!tip) { tip = document.createElement("div"); tip.className = "tipx"; tip.setAttribute("role", "tooltip"); document.body.appendChild(tip); }
    tip.textContent = t;
    tip.className = "tipx";
    const r = el.getBoundingClientRect(), side = !!el.closest("#tabs");
    tip.style.left = "0px"; tip.style.top = "0px";
    const w = tip.offsetWidth, h = tip.offsetHeight, vw = innerWidth, vh = innerHeight;
    let x, y, cls;
    if (side) { x = r.right + 10; y = r.top + r.height / 2 - h / 2; cls = "r"; }
    else { x = r.left + r.width / 2 - w / 2; y = r.bottom + 8; cls = "b"; if (y + h > vh - 6) { y = r.top - h - 8; cls = "t"; } }
    x = Math.max(6, Math.min(vw - w - 6, x)); y = Math.max(6, y);
    tip.style.left = x + "px"; tip.style.top = y + "px";
    tip.style.setProperty("--ax", Math.max(10, Math.min(w - 10, r.left + r.width / 2 - x)) + "px");
    tip.classList.add(cls, "on");
  };
  document.addEventListener("mouseover", (ev) => {
    const el = ev.target.closest && ev.target.closest("[title],[data-tip]");
    if (el === cur) return;
    hide();
    if (!el || el.closest("svg") && !el.matches("svg")) return;
    // Свежий title (его могли поменять в коде) — в data-tip, системная подсказка не появляется
    if (el.hasAttribute("title")) { const t = el.getAttribute("title"); el.removeAttribute("title"); if (t) el.dataset.tip = t; }
    // Вкладка в развёрнутой колонке и так подписана — подсказка не нужна
    if (el.closest("#tabs") && !document.body.classList.contains("sbc") && el.querySelector(".tn")) return;
    cur = el;
    tmr = setTimeout(() => show(el), 350);
  });
  document.addEventListener("mousedown", hide, true);
  window.addEventListener("scroll", hide, { passive: true, capture: true });
})();
