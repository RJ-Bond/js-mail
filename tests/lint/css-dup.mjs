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
// Голое «.x{display:none}» прячет всё с этим классом. Если тот же класс оформлен в другом файле, это, скорее всего,
// чужой блок: так «.cmp» из меню админки спрятал форму письма и компактный список. Осознанные случаи — в HIDE_OK
const HIDE_OK = new Set(["hx", "upd", "sbh", "stp", "fab", "authx", "sbgh", "tc"]);
const parts = readFileSync(new URL("app.css", APP), "utf8").split("\n").filter((l) => l.startsWith("@@include ")).map((l) => l.slice(10).trim()), all = [];
for (const f of parts) for (const m of readFileSync(new URL(f, APP), "utf8").replace(/\/\*[\s\S]*?\*\//g, "").matchAll(/([^{}]+)\{([^{}]*)\}/g)) for (const s of m[1].split(",")) all.push({ f, s: s.trim(), b: m[2] });
for (const r of all) {
  const m = /^\.([a-z][\w-]*)$/i.exec(r.s); if (!m || HIDE_OK.has(m[1]) || val(r.b, "display") !== "none") continue;
  const re = new RegExp("\\." + m[1] + "(?![\\w-])"), o = [...new Set(all.filter((x) => x.f !== r.f && re.test(x.s)).map((x) => x.f))];
  if (o.length) { bad++; console.log("  ." + m[1] + ": " + r.f + " прячет его целиком (display:none), а оформлен он в " + o.join(", ")); }
}
process.exit(bad ? 1 : 0);
