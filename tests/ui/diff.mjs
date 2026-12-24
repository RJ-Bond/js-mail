// Сравнение скриншотов с эталоном: tests/ui/out/*.png против каталога эталона (скриншоты прошлого
// удачного запуска main в CI). Экран, где изменилось больше порога пикселей, — ошибка, рядом
// кладётся картинка различий (*.diff.png). Так ловится экран, который «без ошибок JS», но пустой
// или разъехавшийся. Намеренная переделка экрана: [ui-new] в сообщении коммита (CI пропускает сравнение).
// node tests/ui/diff.mjs КАТАЛОГ_ЭТАЛОНА [порог_в_процентах=1]
// Нужны пакеты pngjs и pixelmatch (CI ставит: npm i --no-save pngjs pixelmatch).
import { readFileSync, writeFileSync, readdirSync, existsSync, mkdirSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { PNG } from "pngjs";
import pixelmatch from "pixelmatch";

const HERE = dirname(fileURLToPath(import.meta.url)), OUT = join(HERE, "out"), DIFF = join(HERE, "diff");
const base = process.argv[2], lim = Number(process.argv[3] || 1);
if (!base || !existsSync(base)) { console.log("Эталона нет — сравнение пропущено"); process.exit(0); }
mkdirSync(DIFF, { recursive: true });
let bad = 0, n = 0, fresh = 0;
for (const f of readdirSync(OUT).filter((x) => x.endsWith(".png") && !x.endsWith(".diff.png")).sort()) {
  const bf = join(base, f);
  if (!existsSync(bf)) { fresh++; continue; }
  const a = PNG.sync.read(readFileSync(join(OUT, f))), b = PNG.sync.read(readFileSync(bf));
  n++;
  if (a.width !== b.width || a.height !== b.height) { bad++; console.log(`✖ ${f}: размер ${b.width}×${b.height} → ${a.width}×${a.height}`); continue; }
  const d = new PNG({ width: a.width, height: a.height });
  const px = pixelmatch(a.data, b.data, d.data, a.width, a.height, { threshold: 0.12 });
  const pc = (px * 100) / (a.width * a.height);
  if (pc > lim) { bad++; writeFileSync(join(DIFF, f.replace(/\.png$/, ".diff.png")), PNG.sync.write(d)); console.log(`✖ ${f}: изменилось ${pc.toFixed(1)}% пикселей`); }
}
console.log(`Сравнено экранов: ${n}, новых: ${fresh}, отличаются: ${bad} (порог ${lim}%)`);
if (bad) console.log("Если экраны переделаны намеренно — добавьте [ui-new] в сообщение коммита. Различия: артефакты ui-diff-N.");
process.exit(bad ? 1 : 0);
