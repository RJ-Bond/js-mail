// Делает src/app/js/21-world.js — контуры стран для карты входов.
// Данные: Natural Earth 1:50m (общественное достояние) из пакета world-atlas.
// Запуск — в любой пустой папке:
//   npm i --ignore-scripts world-atlas@2 topojson-simplify@3 i18n-iso-countries@7
//   node <репозиторий>/tools/map.mjs .
// Карта — в проекции Меркатора, шов проходит по Берингову проливу, чтобы Россия была целой.
import { createRequire } from "node:module";
import { readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { resolve } from "node:path";
const req = createRequire(resolve(process.argv[2] || ".", "x.js"));
const { presimplify, simplify } = req("topojson-simplify"), iso = req("i18n-iso-countries");
const T = JSON.parse(readFileSync(req.resolve("world-atlas/countries-50m.json"), "utf8"));
const W = 12000, WEST = -169, TOL = 70, MINA = 220; // единиц на 360°; порог упрощения и площади острова
const CODE = { Kosovo: "XK", Somaliland: "SO", "N. Cyprus": "CY", "Indian Ocean Ter.": "CX", "Siachen Glacier": "IN" };
const my = (lat) => Math.log(Math.tan(Math.PI / 4 + (Math.max(-60, Math.min(83.7, lat)) * Math.PI) / 360));
const TOP = my(83.7), pr = ([lo, la]) => [(lo - WEST) / 360 * W, (TOP - my(la)) / (2 * Math.PI) * W];
const { scale: s, translate: t } = T.transform;
// 180-й меридиан проходим без скачка, а линию за швом переносим целиком: иначе остров на самом шве растянется через всю карту
const arcs = T.arcs.map((a) => { let x = 0, y = 0; const l = a.map((d) => { x += d[0]; y += d[1]; return [x * s[0] + t[0], y * s[1] + t[1]]; }); l.forEach((p, i) => { if (i) p[0] -= 360 * Math.round((p[0] - l[i - 1][0]) / 360); }); const o = l.some((p) => p[0] < WEST) ? 360 : 0; return l.map((p) => pr([p[0] + o, p[1]])); });
let topo = { type: "Topology", arcs, objects: { c: T.objects.countries } };
topo = simplify(presimplify(topo), TOL);
const A = topo.arcs.map((a) => a.map((p) => [Math.round(p[0]), Math.round(p[1])]).filter((p, i, l) => !i || p[0] !== l[i - 1][0] || p[1] !== l[i - 1][1]));
const ring = (r) => r.flatMap((i) => (i < 0 ? A[~i].slice().reverse() : A[i]));
const area = (r) => { const p = ring(r); let z = 0; p.forEach((q, i) => { const n = p[(i + 1) % p.length]; z += q[0] * n[1] - n[0] * q[1]; }); return Math.abs(z / 2); };
const C = new Map();
for (const g of T.objects.countries.geometries) {
  const cc = CODE[g.properties.name] || iso.numericToAlpha2(g.id);
  if (!cc) throw new Error("нет кода: " + g.properties.name);
  if (cc === "AQ") continue;
  const R = (g.type === "Polygon" ? [g.arcs] : g.arcs || []).flat().map((r) => [area(r), r]).sort((a, b) => b[0] - a[0]);
  const k = R.filter((x, i) => x[0] >= MINA || (!i && x[0] > 0)).map((x) => x[1]);
  if (k.length) C.set(cc, (C.get(cc) || []).concat(k));
}
// Числа: 0–59 — один знак, до 2075 — два; без кавычек, «$», «<», «&» и обратной черты
const AB = [...Array(92)].map((_, i) => String.fromCharCode(35 + i)).filter((c) => !"$&'<\\`".includes(c)).join("").slice(0, 84);
const zz = (n) => (n < 0 ? -2 * n - 1 : 2 * n), num = (n) => { if (n < 60) return AB[n]; n -= 60; if (n >= 2016) throw new Error("число " + n); return AB[60 + ((n / 84) | 0)] + AB[n % 84]; };
const abs = (n) => num((n / 60) | 0) + num(n % 60);
const id = new Map(), out = [];
const use = (i) => { if (!id.has(i)) { id.set(i, out.length); out.push(i); } return id.get(i); };
let cs = "", pts = 0;
for (const [cc, R] of C) cs += cc + num(R.length) + R.map((r) => num(r.length) + r.map((i) => num(zz(i < 0 ? ~use(~i) : use(i)))).join("")).join("");
let as = "";
for (const i of out) {
  const p = [A[i][0]];
  for (const q of A[i].slice(1)) { const o = p[p.length - 1], n = Math.ceil(Math.max(Math.abs(q[0] - o[0]), Math.abs(q[1] - o[1])) / 1000); for (let k = 1; k <= n; k++) p.push([Math.round(o[0] + ((q[0] - o[0]) * k) / n), Math.round(o[1] + ((q[1] - o[1]) * k) / n)]); }
  pts += p.length;
  as += num(p.length - 1) + abs(p[0][0]) + abs(p[0][1]) + p.slice(1).map((q, k) => num(zz(q[0] - p[k][0])) + num(zz(q[1] - p[k][1]))).join("");
}
const js = "// Контуры стран: Natural Earth 1:50m, общественное достояние. Файл делает tools/map.mjs — руками не править\n" +
  'const WAB = "' + AB + '", WCS = "' + cs + '",\n  WAS = "' + as + '";\n';
writeFileSync(fileURLToPath(new URL("../src/app/js/21-world.js", import.meta.url)), js);
console.log("стран " + C.size + ", линий " + out.length + ", точек " + pts + ", " + js.length + " байт");
