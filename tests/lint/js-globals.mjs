// Имена верхнего уровня мини-приложения: все части src/app/js/ живут в одной области видимости.
// Повтор const/let ловит проверка синтаксиса, а эти ошибки проходят молча:
//  — две функции с одним именем в разных частях: работает последняя, первая просто пропадает;
//  — function или var с именем свойства окна браузера (open, close, name, status…): подменяет его
//    для всего приложения.
//   node tests/lint/js-globals.mjs
import { readFileSync } from "node:fs";
const APP = new URL("../../src/app/", import.meta.url);
const parts = readFileSync(new URL("app.js", APP), "utf8").split("\n").filter((l) => l.startsWith("@@include ")).map((l) => l.slice(10).trim());
// Свойства window, которые легко занять случайно
const WIN = new Set(["open", "close", "name", "status", "top", "parent", "length", "event", "history", "location", "print", "find", "stop",
  "focus", "blur", "scroll", "origin", "self", "frames", "opener", "closed", "screen", "alert", "confirm", "prompt", "fetch", "navigator",
  "document", "performance", "crypto", "caches", "external", "menubar", "toolbar", "postMessage", "requestAnimationFrame", "setTimeout"]);
const seen = new Map(); // имя -> [{part, line, kind}]
for (const p of parts) {
  readFileSync(new URL(p, APP), "utf8").split("\n").forEach((l, i) => {
    // Только верхний уровень: объявление с начала строки
    const m = /^(?:async\s+)?function\s*\*?\s*([A-Za-z_$][\w$]*)/.exec(l) || /^(const|let|var|class)\s+([A-Za-z_$][\w$]*)/.exec(l);
    if (!m) return;
    const kind = m[2] ? m[1] : "function", nm = m[2] || m[1];
    if (!seen.has(nm)) seen.set(nm, []);
    seen.get(nm).push({ part: p, line: i + 1, kind });
  });
}
const bad = [];
for (const [nm, L] of seen) {
  const fn = L.filter((x) => x.kind === "function" || x.kind === "var");
  if (fn.length > 1) bad.push(nm + ": объявлено " + fn.length + " раза — " + fn.map((x) => x.part + ":" + x.line).join(", ") + " (работает последнее)");
  if (WIN.has(nm) && L.some((x) => x.kind === "function" || x.kind === "var")) bad.push(nm + ": занимает свойство окна браузера — " + L.map((x) => x.part + ":" + x.line).join(", "));
}
if (bad.length) { console.log("Имена верхнего уровня:\n  " + bad.join("\n  ")); process.exit(1); }
console.log("имён верхнего уровня: " + seen.size + ", повторов и занятых свойств окна нет");
