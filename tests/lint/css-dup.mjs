// Повторы CSS-классов: один и тот же класс объявлен отдельным правилом в разных местах app.css
// с разной раскладкой (display / position / grid / flex). Так уже ломались экраны: имя .bst
// взяли для плиток, и текст бота разъехался колонками. Переопределения с тем же значением — не ошибка.
import { readFileSync } from "node:fs";
// app.css — список частей (@@include css/…): склеиваем, как build.sh
const APP = new URL("../../src/app/", import.meta.url);
const css = readFileSync(new URL("app.css", APP), "utf8").split("\n").filter((l) => l.startsWith("@@include ")).map((l) => readFileSync(new URL(l.slice(10).trim(), APP), "utf8")).join("").replace(/\/\*[\s\S]*?\*\//g, "");
const KEYS = ["display", "position", "grid-template-columns", "flex-direction"];
const rules = [];
// Разбор по скобкам: запоминаем, внутри какого @media/@container правило (разные размеры — не конфликт)
let i = 0, media = "", depth = 0, mediaDepth = -1, line = 1;
while (i < css.length) {
  const open = css.indexOf("{", i), close = css.indexOf("}", i);
  if (open < 0 && close < 0) break;
  if (close >= 0 && (open < 0 || close < open)) { depth--; if (depth === mediaDepth) { media = ""; mediaDepth = -1; } i = close + 1; continue; }
  const sel = css.slice(i, open).trim();
  line += (css.slice(i, open).match(/\n/g) || []).length;
  if (sel.startsWith("@")) { if (/^@(media|supports|container)/.test(sel)) { media = sel; mediaDepth = depth; } depth++; i = open + 1; continue; }
  const end = css.indexOf("}", open), body = css.slice(open + 1, end);
  for (const s of sel.split(",").map((x) => x.trim())) if (/^\.[a-z][\w-]*$/i.test(s)) rules.push({ c: s, media, body, line });
  line += (css.slice(open, end).match(/\n/g) || []).length;
  i = end + 1;
}
const val = (b, k) => { const m = new RegExp("(?:^|;)\\s*" + k + "\\s*:\\s*([^;!]+)").exec(b); return m ? m[1].trim() : null; };
const by = {};
for (const r of rules) (by[r.c + "|" + r.media] = by[r.c + "|" + r.media] || []).push(r);
let bad = 0;
for (const [k, list] of Object.entries(by)) {
  if (list.length < 2) continue;
  for (const p of KEYS) {
    const vs = [...new Set(list.map((r) => val(r.body, p)).filter(Boolean))];
    if (vs.length > 1) { bad++; console.log("  " + k.split("|")[0] + (list[0].media ? " в " + list[0].media : "") + ": " + p + " = " + vs.join(" / ") + " (строки " + list.map((r) => r.line).join(", ") + ")"); }
  }
}
process.exit(bad ? 1 : 0);
