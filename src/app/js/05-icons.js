// ---------- Значки в одном стиле (линейные)
const IC = {
  cmin: '<path d="M5 18h14"/>', cmax: '<path d="M14 4h6v6M20 4l-7 7M10 20H4v-6M4 20l7-7"/>', cdock: '<rect x="3" y="4" width="18" height="16" rx="2.5"/><rect x="12" y="11.5" width="6" height="5.5" rx="1" fill="currentColor" stroke="none"/>',
  brand: '<path d="M12 3a9 9 0 1 0 0 18c1.5 0 2.2-1 2.2-2 0-1.4-1-1.7-1-2.8 0-1 .8-1.7 1.9-1.7H17a4 4 0 0 0 4-4C21 6.3 17 3 12 3z"/><path d="M7.5 12h.01M9.5 8h.01M14.5 7.5h.01"/>',
  nofmt: '<path d="M5 6V4h13v2M11.5 4 9 19M6.5 19h5"/><path d="m15.500 15 5 5m0-5-5 5"/>',
  cols: '<rect x="3" y="4" width="18" height="16" rx="2.5"/><path d="M10 4v16"/>',
  laptop: '<rect x="4" y="4.5" width="16" height="11" rx="2"/><path d="M2 19.5h20"/>',
  moon: '<path d="M20 14.5A8.5 8.5 0 0 1 9.5 4a8.5 8.5 0 1 0 10.5 10.5z"/>',
  auto: '<circle cx="12" cy="12" r="9"/><path d="M12 3v18" /><path d="M12 3a9 9 0 0 0 0 18z" fill="currentColor" stroke="none"/>',
  in: '<path d="M12 3v10m-4-4 4 4 4-4"/><path d="M3 14h4l2 3h6l2-3h4v5a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>',
  send: '<path d="M22 2 11 13"/><path d="M22 2 15 22l-4-9-9-4z"/>',
  spam: '<path d="M8 2h8l6 6v8l-6 6H8l-6-6V8z"/><path d="M12 8v4M12 16h.01"/>',
  disk: '<rect x="2" y="13" width="20" height="8" rx="2"/><path d="M5 13 7.5 4h9L19 13M6 17h.01M10 17h.01"/>',
  pin: '<path d="M12 21.5s7-6.2 7-11.5a7 7 0 0 0-14 0c0 5.300 7 11.500 7 11.500z"/><circle cx="12" cy="10" r="2.5"/>',
  clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
  news: '<path d="M3 11v2a1 1 0 0 0 1 1h2l6 4V6L6 10H4a1 1 0 0 0-1 1z"/><path d="M16 9a3 3 0 0 1 0 6M19 6a7 7 0 0 1 0 12"/>',
  lock: '<rect x="4" y="11" width="16" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>',
  key: '<circle cx="7.5" cy="15.5" r="4.5"/><path d="m10.7 12.3 9.3-9.3M17 6l3 3M15 8l2 2"/>',
  tag: '<path d="M3 12V4a1 1 0 0 1 1-1h8l9 9-9 9z"/><circle cx="7.5" cy="7.5" r="1.5"/>',
  fwd: '<path d="m15 4 5 5-5 5"/><path d="M20 9H9a5 5 0 0 0-5 5v6"/>',
  sun: '<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/>',
  gauge: '<path d="m12 14 4-4"/><path d="M3.5 18a10 10 0 1 1 17 0"/>',
  list: '<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>',
  copy: '<rect x="8" y="8" width="13" height="13" rx="2"/><path d="M16 8V5a2 2 0 0 0-2-2H5a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h3"/>',
  ban: '<circle cx="12" cy="12" r="9"/><path d="m5.6 5.6 12.8 12.8"/>',
  mail: '<rect x="2.5" y="4.5" width="19" height="15" rx="3"/><path d="m3.5 7 8.5 6.2L20.5 7"/>',
  star: '<path d="m12 3 2.7 5.6 6.1.9-4.4 4.3 1 6.1L12 17l-5.4 2.9 1-6.1-4.4-4.3 6.1-.9z"/>',
  help: '<circle cx="12" cy="12" r="9"/><path d="M9.5 9.2a2.6 2.6 0 0 1 5 .9c0 1.7-2.5 2.2-2.5 3.6"/><path d="M12 17h.01"/>',
  bell: '<path d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9"/><path d="M10.3 21a1.9 1.9 0 0 0 3.4 0"/>',
  phone: '<rect x="6" y="2.5" width="12" height="19" rx="3"/><path d="M11 18.5h2"/>',
  globe: '<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3a14 14 0 0 1 0 18M12 3a14 14 0 0 0 0 18"/>',
  server: '<rect x="3" y="3" width="18" height="7" rx="2"/><rect x="3" y="14" width="18" height="7" rx="2"/><path d="M7 6.5h.01M7 17.5h.01"/>',
  cloud: '<path d="M7 18a5 5 0 1 1 1-9.9A6 6 0 0 1 19.5 10 4 4 0 0 1 18 18z"/><path d="M12 12v6m-3-3 3-3 3 3"/>',
  cloudoff: '<path d="m3 3 18 18"/><path d="M8.6 6.4A6 6 0 0 1 19.5 10a4 4 0 0 1 1.4 7.2M16 18H7a5 5 0 0 1-1.7-9.7"/>',
  cpu: '<rect x="5" y="5" width="14" height="14" rx="2"/><rect x="9" y="9" width="6" height="6"/><path d="M9 2v3M15 2v3M9 19v3M15 19v3M2 9h3M2 15h3M19 9h3M19 15h3"/>',
  sliders: '<path d="M4 6h10M18 6h2M4 12h4M12 12h8M4 18h12"/><circle cx="16" cy="6" r="2"/><circle cx="10" cy="12" r="2"/><circle cx="18" cy="18" r="2"/>',
  check: '<circle cx="12" cy="12" r="9"/><path d="m8 12 3 3 5-6"/>',
  userp: '<circle cx="9" cy="8" r="4"/><path d="M2 21v-1a5 5 0 0 1 5-5h4a5 5 0 0 1 5 5v1M19 8v6M16 11h6"/>',
  user: '<circle cx="12" cy="8" r="4"/><path d="M4 21v-1a6 6 0 0 1 6-6h4a6 6 0 0 1 6 6v1"/>',
  refresh: '<path d="M21 12a9 9 0 1 1-3-6.7L21 8"/><path d="M21 3v5h-5"/>',
  search: '<circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/>',
  zap: '<path d="M13 2 4 14h7l-1 8 9-12h-7z"/>',
  pkg: '<path d="M21 8 12 3 3 8v8l9 5 9-5z"/><path d="m3 8 9 5 9-5M12 13v8"/>',
  shield: '<path d="M12 3 4 6v6c0 5 3.5 8 8 9 4.5-1 8-4 8-9V6z"/>',
  ticket: '<path d="M3 7a1 1 0 0 1 1-1h16a1 1 0 0 1 1 1v3a2 2 0 0 0 0 4v3a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1v-3a2 2 0 0 0 0-4z"/><path d="M14 6v12" stroke-dasharray="2 2"/>',
  chev: '<path d="m9 6 6 6-6 6"/>',
  x: '<path d="M6 6l12 12M18 6 6 18"/>',
  ok: '<path d="m5 12 5 5 9-10"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  share: '<path d="M12 3v13M7 8l5-5 5 5"/><path d="M5 14v5a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-5"/>',
  trash: '<path d="M3 6h18M8 6V4h8v2M6 6l1 14h10l1-14"/>',
  print: '<path d="M6 9V3h12v6"/><path d="M6 18H4a2 2 0 0 1-2-2v-5a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2h-2"/><path d="M6 14h12v7H6z"/>',
  link: '<path d="M10 13a5 5 0 0 0 7.5.5l3-3a5 5 0 0 0-7-7l-1.7 1.7"/><path d="M14 11a5 5 0 0 0-7.5-.5l-3 3a5 5 0 0 0 7 7l1.7-1.7"/>',
  qr: '<rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><path d="M14 14h3v3h-3zM20 14h1M14 20h1M17 17h4v4h-4"/>',
  eye: '<path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>',
  more: '<circle cx="5" cy="12" r="1"/><circle cx="12" cy="12" r="1"/><circle cx="19" cy="12" r="1"/>',
  pen: '<path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z"/>',
  up: '<path d="M12 19V5M5 12l7-7 7 7"/>',
  down: '<path d="M12 5v14M5 12l7 7 7-7"/>',
  reply: '<path d="M9 17 4 12l5-5"/><path d="M20 18v-2a4 4 0 0 0-4-4H4"/>',
  rall: '<path d="M7 17 2 12l5-5"/><path d="M12 17 7 12l5-5"/><path d="M22 18v-2a4 4 0 0 0-4-4H7"/>',
  folder: '<path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>',
  work: '<rect x="3" y="7" width="18" height="13" rx="2"/><path d="M8 7V5a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2M3 13h18"/>',
  home: '<path d="m3 11 9-7 9 7"/><path d="M5 10v10h14V10"/><path d="M10 20v-6h4v6"/>',
  cart: '<circle cx="9" cy="20" r="1.5"/><circle cx="18" cy="20" r="1.5"/><path d="M2 3h3l2.5 12h11.5L22 7H6.2"/>',
  card: '<rect x="2" y="5" width="20" height="14" rx="2"/><path d="M2 10h20M6 15h4"/>',
  heart: '<path d="M12 20s-7.5-4.6-9.3-9.2A5 5 0 0 1 12 6.6a5 5 0 0 1 9.3 4.2C19.5 15.4 12 20 12 20z"/>',
  img: '<rect x="3" y="4" width="18" height="16" rx="2"/><circle cx="9" cy="10" r="2"/><path d="m21 16-5-5-9 9"/>',
  grid: '<rect x="3" y="3" width="7.5" height="7.5" rx="2"/><rect x="13.5" y="3" width="7.5" height="7.5" rx="2"/><rect x="3" y="13.5" width="7.5" height="7.5" rx="2"/><rect x="13.5" y="13.5" width="7.5" height="7.5" rx="2"/>',
  sel: '<rect x="3" y="3" width="18" height="18" rx="4"/><path d="m8 12 3 3 5-6"/>',
  ul: '<path d="M9 6h12M9 12h12M9 18h12"/><circle cx="4" cy="6" r="1"/><circle cx="4" cy="12" r="1"/><circle cx="4" cy="18" r="1"/>',
  ol: '<path d="M10 6h11M10 12h11M10 18h11"/><path d="M4 4h1v4M3.5 8h2M3 14h2.5L3 17.5h3"/>',
  quote: '<path d="M4 17h4l2-4V7H4v6h3zM14 17h4l2-4V7h-6v6h3z"/>',
  cal: '<rect x="3" y="5" width="18" height="16" rx="3"/><path d="M3 10h18M8 3v4M16 3v4"/>',
  clip: '<path d="m21 11-8.5 8.5a5 5 0 0 1-7-7L14 4a3.5 3.5 0 0 1 5 5l-8.5 8.5a2 2 0 0 1-3-3L15 7"/>',
  logout: '<path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><path d="m16 17 5-5-5-5"/><path d="M21 12H9"/>',
  chart: '<path d="M4 20h16"/><rect x="6" y="11" width="3" height="6" rx="1"/><rect x="11" y="7" width="3" height="10" rx="1"/><rect x="16" y="4" width="3" height="13" rx="1"/>',
  gift: '<rect x="3" y="8" width="18" height="4" rx="1"/><path d="M12 8v13M19 12v7a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2v-7"/><path d="M7.5 8a2.5 2.5 0 0 1 0-5C11 3 12 8 12 8s1-5 4.5-5a2.5 2.5 0 0 1 0 5"/>',
};
const ic = (n, c) => '<svg class="ico' + (c ? " " + c : "") + '" viewBox="0 0 24 24" aria-hidden="true">' + (IC[n] || IC.more) + "</svg>";
// Значки событий и разделов проверки приходят с сервера эмодзи — показываем линейные
const EVI = { "🧑‍💼": "shield", "✉️": "mail", "👤": "user", "💾": "cloud", "📦": "pkg", "🔄": "refresh", "🔍": "search", "🔐": "lock", "🙋": "userp", "🛡": "shield", "🩺": "check", "⚡": "zap" };
const SECI = { dns: "globe", ssl: "lock", mail: "send", svc: "server", backup: "cloud", res: "cpu", boxes: "in", other: "sliders" };
const plural = (n, a, b, c) => { const m10 = n % 10, m100 = n % 100; return m10 === 1 && m100 !== 11 ? a : m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14) ? b : c; };
// Пустой экран с картинкой и действием
// Рисунки для пустых экранов: свои сцены вместо значка в кольцах
const ILG = '<defs><linearGradient id="ilg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="var(--acc)"/><stop offset="1" stop-color="var(--acc2)"/></linearGradient></defs>';
const ILSP = '<path class="ils" d="M128 22l2 6 6 2-6 2-2 6-2-6-6-2 6-2z"/><path class="ils s2" d="M30 30l1.5 4 4 1.5-4 1.5-1.5 4-1.5-4-4-1.5 4-1.5z"/><circle class="ils s3" cx="136" cy="74" r="2.5"/>';
const ILL = {
  mail: '<rect x="46" y="40" width="68" height="46" rx="8" fill="var(--card)" stroke="url(#ilg)" stroke-width="3"/><path d="M49 44l31 23 31-23" fill="none" stroke="url(#ilg)" stroke-width="3" stroke-linejoin="round"/><path class="ilf" d="M98 16l26-9-9 26-6-11z" fill="url(#ilg)"/><path d="M92 33c-6 4-12 5-18 3" fill="none" stroke="var(--acc2)" stroke-width="2" stroke-dasharray="3 4" stroke-linecap="round"/>',
  lock: '<path class="ilf" d="M80 18l28 11v20c0 19-12 31-28 37-16-6-28-18-28-37V29z" fill="url(#ilg)"/><path d="M68 52l8 8 17-18" fill="none" stroke="#fff" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/>',
  phone: '<rect class="ilf" x="62" y="16" width="36" height="70" rx="9" fill="var(--card)" stroke="url(#ilg)" stroke-width="3"/><rect x="68" y="25" width="24" height="44" rx="4" fill="url(#ilg)" opacity=".85"/><circle cx="80" cy="77" r="3" fill="var(--acc)"/><path d="M106 38a14 14 0 0 1 0 22M114 31a24 24 0 0 1 0 36" fill="none" stroke="var(--acc2)" stroke-width="3" stroke-linecap="round"/>',
  user: '<circle cx="64" cy="40" r="12" fill="var(--tint)" stroke="var(--acc)" stroke-width="2.5"/><path d="M42 82c0-14 10-22 22-22s22 8 22 22" fill="var(--tint)" stroke="var(--acc)" stroke-width="2.5"/><g class="ilf"><circle cx="94" cy="36" r="14" fill="url(#ilg)"/><path d="M68 84c0-16 12-26 26-26s26 10 26 26z" fill="url(#ilg)"/></g>',
  news: '<g class="ilf"><path d="M50 46h12l32-18v52L62 62H50a6 6 0 0 1-6-6V52a6 6 0 0 1 6-6z" fill="url(#ilg)"/><path d="M58 63l5 18h9l-4-18" fill="var(--acc)"/></g><path d="M104 44a12 12 0 0 1 0 16M112 36a22 22 0 0 1 0 32" fill="none" stroke="var(--acc2)" stroke-width="3" stroke-linecap="round"/>',
  chart: '<rect x="44" y="20" width="72" height="64" rx="10" fill="var(--card)" stroke="var(--line)" stroke-width="2"/><g class="ilf"><rect x="56" y="54" width="10" height="20" rx="3" fill="var(--acc)" opacity=".5"/><rect x="72" y="42" width="10" height="32" rx="3" fill="url(#ilg)"/><rect x="88" y="32" width="10" height="42" rx="3" fill="var(--acc2)"/></g>',
};
ILL.ticket = '<g class="ilf"><path d="M40 34h80v10a8 8 0 0 0 0 16v10H40V60a8 8 0 0 0 0-16z" fill="url(#ilg)"/><path d="M96 36v32" stroke="#fff" stroke-width="2.5" stroke-dasharray="4 4"/><path d="M54 48h28M54 56h20" stroke="#fff" stroke-width="4" stroke-linecap="round"/></g>';
ILL.calm = '<g class="ilf"><path d="M92 22a28 28 0 1 0 24 40 24 24 0 0 1-24-40z" fill="url(#ilg)"/></g><circle cx="58" cy="36" r="3" fill="var(--acc2)"/><circle cx="50" cy="62" r="2" fill="var(--acc)"/><path d="M118 30h10l-10 12h10" fill="none" stroke="var(--acc)" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/>';
ILL.shield = '<path class="ilf" d="M80 16l30 12v22c0 20-13 32-30 38-17-6-30-18-30-38V28z" fill="var(--card)" stroke="url(#ilg)" stroke-width="3"/><path d="M66 52h28M66 62h18M66 42h22" stroke="url(#ilg)" stroke-width="4" stroke-linecap="round"/>';
ILL.list = '<rect x="48" y="18" width="64" height="68" rx="10" fill="var(--card)" stroke="var(--line)" stroke-width="2"/><g class="ilf"><circle cx="62" cy="36" r="5" fill="url(#ilg)"/><circle cx="62" cy="52" r="5" fill="var(--acc2)" opacity=".7"/><circle cx="62" cy="68" r="5" fill="var(--acc)" opacity=".5"/></g><path d="M74 36h26M74 52h20M74 68h24" stroke="var(--line)" stroke-width="4" stroke-linecap="round"/>';
// Рисунки для пустых экранов, у которых нет своей картинки: облако (бэкапы), колокольчик, папка, ползунки (правила)
ILL.cloud = '<path class="ilf" d="M56 74a16 16 0 0 1 0-32 22 22 0 0 1 42-6 18 18 0 0 1 6 38z" fill="var(--card)" stroke="url(#ilg)" stroke-width="3" stroke-linejoin="round"/><path d="M80 66V48m-8 8 8-8 8 8" fill="none" stroke="url(#ilg)" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"/>';
ILL.bell = '<g class="ilf"><path d="M80 18a22 22 0 0 0-22 22v16l-8 12h60l-8-12V40a22 22 0 0 0-22-22z" fill="var(--card)" stroke="url(#ilg)" stroke-width="3" stroke-linejoin="round"/><path d="M72 74a8 8 0 0 0 16 0" fill="none" stroke="url(#ilg)" stroke-width="3" stroke-linecap="round"/></g><circle cx="102" cy="26" r="7" fill="var(--acc2)" opacity=".75"/>';
ILL.folder = '<path class="ilf" d="M46 34a6 6 0 0 1 6-6h18l7 8h31a6 6 0 0 1 6 6v34a6 6 0 0 1-6 6H52a6 6 0 0 1-6-6z" fill="var(--card)" stroke="url(#ilg)" stroke-width="3" stroke-linejoin="round"/><path d="M60 56h40M60 66h26" stroke="var(--line)" stroke-width="4" stroke-linecap="round"/>';
ILL.sliders = '<rect x="46" y="20" width="68" height="64" rx="12" fill="var(--card)" stroke="var(--line)" stroke-width="2"/><path d="M58 38h44M58 52h44M58 66h44" stroke="var(--line)" stroke-width="4" stroke-linecap="round"/><g class="ilf"><circle cx="90" cy="38" r="6" fill="url(#ilg)"/><circle cx="70" cy="52" r="6" fill="var(--acc2)"/><circle cx="84" cy="66" r="6" fill="var(--acc)" opacity=".7"/></g>';
ILL.snowman = '<path d="M30 88c20-7 80-7 100 0z" fill="var(--line)"/><g class="ilf"><circle cx="76" cy="70" r="20" fill="#f4f8ff" stroke="#b9c9e6" stroke-width="2"/><circle cx="76" cy="40" r="14" fill="#f4f8ff" stroke="#b9c9e6" stroke-width="2"/><path d="M64 31c4-14 18-18 27-6l4 7-31 2z" fill="#dc2626"/><path d="M62 33q14-6 33-1" stroke="#fff" stroke-width="5" stroke-linecap="round"/><circle cx="97" cy="33" r="4" fill="#fff" stroke="#b9c9e6"/><path d="M64 51q12 7 25 0l-1 6q-12 5-23 0z" fill="url(#ilg)"/><circle cx="71" cy="38" r="1.9" fill="#1e293b"/><circle cx="81" cy="38" r="1.9" fill="#1e293b"/><path d="M76 42l11 3-11 1z" fill="#f97316"/><path d="M57 64l-13-9M95 63l8-5" stroke="#8b5e3c" stroke-width="2.5" stroke-linecap="round"/><rect x="100" y="48" width="30" height="21" rx="4" fill="#fff" stroke="url(#ilg)" stroke-width="2.5"/><path d="M102 51l13 9 13-9" fill="none" stroke="url(#ilg)" stroke-width="2.5" stroke-linejoin="round"/></g><g fill="#a5b4fc"><circle cx="40" cy="26" r="2"/><circle cx="118" cy="22" r="2.4"/><circle cx="50" cy="44" r="1.6"/></g>';
const ILK = { in: "mail", mail: "mail", lock: "lock", check: "lock", phone: "phone", user: "user", userp: "user", ticket: "ticket", news: "news", gauge: "chart", clock: "calm", globe: "chart", shield: "shield", list: "list", search: "list", cloud: "cloud", bell: "bell", folder: "folder", sliders: "sliders" };
const illo = (k) => '<svg class="ill" viewBox="0 0 160 100" aria-hidden="true">' + ILG + '<ellipse cx="80" cy="54" rx="58" ry="40" fill="var(--tint)"/><ellipse class="ilsh" cx="80" cy="94" rx="34" ry="4" fill="var(--line)"/>' + ILL[k] + ILSP + "</svg>";
// Картинка из img/ (assets/app на сервере); пока её нет или не загрузилась — запасной рисунок
const pic = (k, alt) => '<span class="pic"><img src="img/' + k + '.webp" alt="" loading="lazy" data-hide>' + (alt || "") + "</span>";
// Зимой вместо обычных рисунков — снеговик с письмом; поиск, правила и статистика — как всегда
const ILKEEP = ["empty-search", "empty-rules", "empty-stats"];
const empty = (icn, title, text, btn, pk) => '<div class="empty">' + (festNY() && !ILKEEP.includes(pk) && icn !== "lock" ? illo("snowman") : pk ? pic(pk, ILK[icn] ? illo(ILK[icn]) : '<div class="eic">' + ic(icn) + "</div>") : ILK[icn] ? illo(ILK[icn]) : '<div class="eic">' + ic(icn) + "</div>") + "<b>" + e(title) + '</b><div class="muted">' + text + "</div>" + (btn ? '<div class="btns">' + btn + "</div>" : "") + "</div>";
// Ошибка загрузки с понятным объяснением
const errBox = (msg, auth) => '<div class="card errb">' + (auth ? '<div class="eic bad">' + ic("lock") + "</div>" : pic("offline", '<div class="eic bad">' + ic("cloudoff") + "</div>")) + "<b>" + (auth ? "Сессия закончилась" : "Не получилось загрузить") + '</b><div class="muted">' + e(msg) + '</div><div class="btns"><button id="rt">' + ic("refresh") + "Повторить</button></div></div>";
// Переключатель: подпись, пояснение (готовый HTML), значок
const tgl = (id, title, sub, on, icn) => '<label class="tg"><span class="tl">' + (icn ? '<span class="tic">' + ic(icn) + "</span>" : "") + '<span class="tt">' + title + (sub ? "<small>" + sub + "</small>" : "") + '</span></span><input type="checkbox" data-tg="' + id + '"' + (on ? " checked" : "") + "><i></i></label>";
function onTg(root, map) {
  root.querySelectorAll("[data-ed]").forEach((a) => a.addEventListener("click", (ev) => { ev.preventDefault(); ev.stopPropagation(); Promise.resolve(map["ed_" + a.dataset.ed]()).catch(fail); }));
  root.querySelectorAll("[data-tg]").forEach((inp) => (inp.onchange = async () => {
    const on = inp.checked; inp.disabled = true; hap("s");
    let keep = false;
    try { keep = (await map[inp.dataset.tg](on)) !== false; } catch (x) { fail(x); }
    if (!keep) inp.checked = !on;
    inp.disabled = false;
  }));
}
// Числа «досчитываются», если человек не просил меньше движения
// Числа в плитках: первый раз — от нуля, при обновлении — плавно от прежнего значения с короткой вспышкой ▲/▼
const PREVN = {};
function countUp(root) {
  const still = RMO();
  root.querySelectorAll("[data-n]").forEach((el, i) => {
    const to = Number(el.dataset.n), suf = el.dataset.s || "", key = (TAB || "") + ":" + i, from = PREVN[key];
    PREVN[key] = to;
    if (still || !isFinite(to)) return;
    if (from === undefined ? !(to > 1) : from === to) return;
    const a = from === undefined ? 0 : from, t0 = performance.now(), dur = from === undefined ? 750 : 600;
    const step = (t) => { const k = Math.min(1, (t - t0) / dur); el.textContent = Math.round(a + (to - a) * (1 - Math.pow(1 - k, 3))) + suf; if (k < 1) requestAnimationFrame(step); };
    el.textContent = a + suf; requestAnimationFrame(step);
    if (from !== undefined) { el.classList.remove("nup", "ndn"); void el.offsetWidth; el.classList.add(to > from ? "nup" : "ndn"); }
  });
}
// Плавно к карточке и подсветить её
function jump(el) { if (!el) return; el.scrollIntoView({ behavior: "smooth", block: "start" }); el.classList.remove("flash"); void el.offsetWidth; el.classList.add("flash"); hap("s"); }
// Свайп строки влево — быстрые действия
let SWOPEN = null;
function swClose(el) { el.style.transform = ""; delete el.dataset.open; if (SWOPEN === el) SWOPEN = null; }
function bindSwipe(root) {
  root.querySelectorAll(".swc").forEach((el) => {
    let x0 = 0, y0 = 0, dx = 0, mode = "", base = 0;
    const W0 = () => el.previousElementSibling.offsetWidth;
    el.addEventListener("touchstart", (ev) => { x0 = ev.touches[0].clientX; y0 = ev.touches[0].clientY; dx = 0; mode = ""; base = el.dataset.open ? -W0() : 0; el.style.transition = "none"; if (SWOPEN && SWOPEN !== el) swClose(SWOPEN); }, { passive: true });
    el.addEventListener("touchmove", (ev) => {
      const mx = ev.touches[0].clientX - x0, my = ev.touches[0].clientY - y0;
      if (!mode) mode = Math.abs(mx) > 8 && Math.abs(mx) > Math.abs(my) ? "x" : Math.abs(my) > 8 ? "y" : "";
      if (mode !== "x") return;
      dx = mx; el.style.transform = "translateX(" + Math.max(-W0() - 24, Math.min(0, base + dx)) + "px)";
    }, { passive: true });
    el.addEventListener("touchend", () => {
      el.style.transition = "";
      if (mode !== "x") return;
      if (base + dx < -W0() / 2) { el.style.transform = "translateX(" + -W0() + "px)"; el.dataset.open = "1"; SWOPEN = el; hap("s"); } else swClose(el);
    });
  });
}
// Оформление: тема и цвет; храним в браузере или в хранилище MAX на устройстве
const ACC = { violet: ["#6366f1", "#a855f7", "#ec4899"], blue: ["#2563eb", "#06b6d4", "#0ea5e9"], teal: ["#0d9488", "#06b6d4", "#22c55e"], green: ["#059669", "#22c55e", "#84cc16"],
  amber: ["#d97706", "#f59e0b", "#ef4444"], orange: ["#f97316", "#ef4444", "#f59e0b"], red: ["#e11d48", "#f97316", "#be123c"], pink: ["#ec4899", "#8b5cf6", "#f43f5e"],
  indigo: ["#4338ca", "#6366f1", "#0ea5e9"], graphite: ["#334155", "#64748b", "#0f172a"], xmas: ["#c81e3a", "#e0912f", "#15803d"] };
const ACCN = { violet: "фиолетовый", blue: "синий", teal: "бирюзовый", green: "зелёный", amber: "янтарный", orange: "оранжевый", red: "красный", pink: "розовый", indigo: "индиго", graphite: "графит", xmas: "новогодний" };
// Свой бренд (раздел «Ваш бренд»): приёмник вписывает его в страницу до загрузки
const BRAND = Object.assign({}, window.JSMB);
const appName = (std) => BRAND.name || std || "JS Mail";
let PREF = { theme: "", acc: "violet", fs: "", dense: "", onb: 0 };
const rgba = (h, o) => "rgba(" + parseInt(h.slice(1, 3), 16) + "," + parseInt(h.slice(3, 5), 16) + "," + parseInt(h.slice(5, 7), 16) + "," + o + ")";
function applyPrefs() {
  const r = document.documentElement;
  const hr = new Date().getHours(), th = PREF.theme === "time" ? (hr >= 20 || hr < 7 ? "dark" : "light") : PREF.theme;
  if (th) r.dataset.theme = th; else delete r.dataset.theme;
  r.classList.toggle("dense", PREF.dense === "1"); r.classList.toggle("roomy", PREF.dense === "2"); r.classList.toggle("admd", !!PREF.adn); r.classList.toggle("still", !!PREF.still);
  document.body.style.zoom = { l: "1.12", xl: "1.25" }[PREF.fs] || "";
  if (FONTS[PREF.font]) r.dataset.font = PREF.font; else delete r.dataset.font;
  for (const k of ["--acc", "--accb", "--acc2", "--acc3", "--tint", "--glow"]) r.style.removeProperty(k);
  const ak = effAcc(), a = ACC[ak] && ACC[ak].slice();
  const dk = th === "dark" || (!th && window.matchMedia && matchMedia("(prefers-color-scheme: dark)").matches);
  // Сам цвет кнопок тоже из набора: в тёмной теме они оставались фиолетовыми при любом выборе
  const at = ACCX[ak];
  if (a && at) { a[0] = at[dk ? 1 : 0]; r.style.setProperty("--accb", at[dk ? 2 : 0]); }
  if (a && ak !== "violet") { r.style.setProperty("--acc", a[0]); r.style.setProperty("--acc2", a[1]); r.style.setProperty("--acc3", a[2]); r.style.setProperty("--tint", rgba(a[0], 0.12)); r.style.setProperty("--glow", rgba(a[0], 0.45)); }
  applySkin(!!dk);
}
setInterval(() => { if (PREF.theme === "time") applyPrefs(); }, 600000);
const isDark = () => { const t = document.documentElement.dataset.theme; return t === "dark" || (!t && !!window.matchMedia && matchMedia("(prefers-color-scheme: dark)").matches); };
async function loadPrefs() {
  let v = sget(LS, "jsm_pref");
  if (!v && W && W.DeviceStorage && INMAX()) {
    try { const r = await Promise.race([Promise.resolve(W.DeviceStorage.getItem("jsm_pref")).catch(() => null), new Promise((ok) => setTimeout(ok, 800))]); v = r && typeof r === "object" ? r.value : r; } catch (x) { /* хранилища нет */ }
  }
  try { if (v) PREF = Object.assign(PREF, JSON.parse(v)); } catch (x) { /* испорчено — по умолчанию */ }
  applyPrefs();
}
function savePrefs() {
  const v = JSON.stringify(PREF);
  sset(LS, "jsm_pref", v);
  try { if (W && W.DeviceStorage) Promise.resolve(W.DeviceStorage.setItem("jsm_pref", v)).catch(() => {}); } catch (x) { /* хранилища нет */ }
  applyPrefs();
}
// Отдельный экран поверх вкладки (выезжает справа, «Назад» — системной кнопкой MAX или вверху)
// Меньше движения: просьба системы или «Анимация: выключена» в профиле
const RMO = () => !!PREF.still || !!(window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches);
// win — на компьютере окном по центру (новое письмо): то, что открыто под ним, остаётся на месте
function page(html, title, quiet, win) {
  win = !!win && wide();
  if (wide()) document.querySelectorAll(win ? ".page.cwin, .pgd.cwin" : ".page").forEach((p) => p.close && p.close(true));
  const m = document.createElement("div");
  m.className = "page" + (quiet ? "" : " pin") + (win ? " cwin" : "");
  let bg = null;
  if (win) { bg = document.createElement("div"); bg.className = "cwbg"; m.setAttribute("role", "dialog"); m.setAttribute("aria-modal", "true"); m.setAttribute("aria-label", title || ""); }
  // Компьютер: панель начинается под шапкой — поиск и кнопки шапки остаются видны
  if (wide()) { const hd = $("#hd"), b = hd && getComputedStyle(hd).display !== "none" ? Math.round(hd.getBoundingClientRect().bottom) : 0; document.documentElement.style.setProperty("--hdh", Math.max(0, b) + "px"); }
  m.innerHTML = win ? '<div class="pghd"><b>' + e(title || "") + '</b><button class="ib pgx" data-close aria-label="Закрыть" title="Закрыть">' + ic("x") + '</button></div><div class="pgc">' + html + "</div>" : '<div class="pghd"><button class="pgb" data-close>' + ic("chev", "back") + "Назад</button><b>" + e(title || "") + '</b></div><div class="pgc">' + html + "</div>";
  const close = (now) => {
    if (m.dataset.closing) return;
    m.dataset.closing = "1";
    const i = BACK.indexOf(close); if (i >= 0) BACK.splice(i, 1); syncBack();
    const fast = now === true || wide() || RMO();
    if (bg) bg.remove();
    // Уходящая страница больше не «.page»: проверки ниже и в onclose её не видят
    const st = m.scrollTop; m.className = fast ? "" : "pgout"; m.scrollTop = st;
    if (fast) m.remove(); else setTimeout(() => m.remove(), 230);
    const rest = [...document.querySelectorAll(".page")];
    document.body.classList.toggle("noscroll", rest.length > 0);
    document.body.classList.toggle("split", roomy() && rest.some((p) => !p.classList.contains("full") && !p.classList.contains("cwin")));
    if (m.onclose) m.onclose();
    if (!rest.length && TAB) markTab(TAB);
  };
  m.close = close; m.bg = bg;
  m.addEventListener("click", (ev) => { if (ev.target.closest("[data-close]")) close(); });
  if (bg) { document.body.appendChild(bg); bg.addEventListener("mousedown", (ev) => { ev.preventDefault(); close(); }); }
  document.body.appendChild(m); document.body.classList.add("noscroll"); if (!win) document.body.classList.toggle("split", roomy()); BACK.push(close); syncBack();
  return m;
}
// Страница-заглушка со скелетом, пока грузятся данные; gone() — её уже закрыли
function skPage(html, title) {
  const m = page(html, title);
  m.gone = () => !m.isConnected || !!m.dataset.closing;
  return m;
}
// Палец или мышь по графику: idxAt(x в единицах viewBox) → номер точки
function scrub(svg, idxAt, n, on) {
  if (!svg || !n) return;
  const vb = svg.viewBox.baseVal;
  const pick = (ev) => {
    const r = svg.getBoundingClientRect(); if (!r.width) return;
    const i = Math.max(0, Math.min(n - 1, idxAt(((ev.clientX - r.left) / r.width) * vb.width)));
    if (i !== svg._i) { svg._i = i; hap("s"); on(i); }
  };
  svg.addEventListener("pointerdown", (ev) => { svg._dn = true; pick(ev); });
  svg.addEventListener("pointermove", (ev) => { if (svg._dn || ev.pointerType === "mouse") pick(ev); });
  const up = () => { svg._dn = false; };
  svg.addEventListener("pointerup", up); svg.addEventListener("pointercancel", up); svg.addEventListener("pointerleave", up);
}
// Неделя по ящику: принято и отправлено рядом
function weekChart(days) {
  const W0 = 320, H = 100, n = days.length, bw = W0 / n, w = (bw - 12) / 2;
  const mx = niceMax(Math.max(1, ...days.map((x) => Math.max(x.in, x.out))));
  let h = '<svg class="scr" viewBox="0 0 ' + W0 + " " + (H + 16) + '" role="img" aria-label="Письма за неделю">';
  days.forEach((d, i) => {
    const x = i * bw, hi = (d.in / mx) * (H - 6), ho = (d.out / mx) * (H - 6);
    h += '<rect class="hl" data-i="' + i + '" x="' + x.toFixed(1) + '" y="0" width="' + bw.toFixed(1) + '" height="' + H + '" rx="8"/>' +
      '<rect x="' + (x + 5).toFixed(1) + '" y="' + (H - Math.max(hi, 1.5)).toFixed(1) + '" width="' + w.toFixed(1) + '" height="' + Math.max(hi, 1.5).toFixed(1) + '" rx="2.5" fill="var(--in)"/>' +
      '<rect x="' + (x + 7 + w).toFixed(1) + '" y="' + (H - Math.max(ho, 1.5)).toFixed(1) + '" width="' + w.toFixed(1) + '" height="' + Math.max(ho, 1.5).toFixed(1) + '" rx="2.5" fill="var(--out)"/>' +
      '<text x="' + (x + bw / 2).toFixed(1) + '" y="' + (H + 13) + '" font-size="9" text-anchor="middle" fill="var(--mute)">' + e(d.d) + "</text>";
  });
  return h + "</svg>";
}
const VIA = { app: "мини-приложение MAX", web: "сайт почты", imaps: "почта на устройстве (IMAP)", imap: "почта на устройстве (IMAP)", pop3s: "почта на устройстве (POP3)", submissions: "отправка писем", submission: "отправка писем", http: "веб-почта и облако", https: "веб-почта и облако", sieve: "фильтры и автоответ" };
const innerIp = (ip) => /^(10\.|172\.(1[6-9]|2\d|3[01])\.|192\.168\.|127\.|::1|fd)/.test(ip || "");
const isoTs = (t) => (Date.parse(t) || 0) / 1000;
// Подробности ящика: full — для администратора (неделя, входы, устройства), extra — кнопки под письмами
function moreHtml(d, full, extra) {
  let h = "";
  if (full) {
    const tin = d.days.reduce((a, x) => a + x.in, 0), tout = d.days.reduce((a, x) => a + x.out, 0);
    h += '<div class="card"><h2>Письма за неделю</h2>' + weekChart(d.days) + '<div class="legend"><span style="--c:var(--in)">принято</span><span style="--c:var(--out)">отправлено</span></div>' +
      '<div class="cd" data-wk>За 7 дней: принято <b>' + tin + "</b> · отправлено <b>" + tout + "</b> <span>· проведите по графику</span></div></div>";
  }
  h += '<div class="card"><h2>Последние письма</h2>' + (d.recent.length ? d.recent.map((x) => '<div class="ml' + (x.seen ? "" : " new") + '"><span class="md"></span><div class="t"><div class="mf"><span>' + e(x.from || "без отправителя") + '</span><span class="muted">' + ago(isoTs(x.ts)) + '</span></div><div class="ms">' + e(x.subj || "(без темы)") + "</div></div></div>").join("") : empty("in", "Писем пока нет", "Во «Входящих» пусто — новые письма появятся здесь.", "", "empty-inbox")) + (extra || "") + "</div>";
  if (full) {
    h += '<div class="card"><h2>Входы за 3 дня</h2>' + (d.logins.length ? d.logins.map((x) => '<div class="li" style="cursor:default"><span class="tic">' + ic(/sub/.test(x.via) ? "send" : /http/.test(x.via) ? "globe" : /sieve/.test(x.via) ? "sliders" : "mail") + '</span><div class="t"><div class="a">' + e(VIA[x.via] || x.via) + '</div><div class="muted">' + (innerIp(x.ip) ? "внутренний адрес " : "IP ") + e(x.ip) + " · " + ago(isoTs(x.ts)) + (x.n > 1 ? " · ×" + x.n : "") + "</div></div></div>").join("") : empty("lock", "Входов не было", "За 3 дня в ящик никто не входил.")) + "</div>";
    h += '<div class="card"><h2>Устройства</h2>' + (d.apps.length ? d.apps.map((x) => '<div class="li" style="cursor:default"><span class="tic">' + ic("phone") + '</span><div class="t"><div class="a">' + e(x.desc || "без названия") + '</div><div class="muted">пароль приложения' + (x.ts ? " · с " + fmtD(isoTs(x.ts)) : "") + "</div></div></div>").join("") : empty("phone", "Отдельных паролей нет", "Все устройства входят основным паролем. Свой пароль у телефона пригодится, если он потеряется.")) + "</div>";
  }
  return h;
}
function bindMore(el, d) {
  const svg = el.querySelector("svg.scr"), cd = el.querySelector("[data-wk]");
  if (!svg || !cd) return;
  const bw = 320 / d.days.length;
  scrub(svg, (x) => Math.floor(x / bw), d.days.length, (i) => {
    svg.querySelectorAll(".hl").forEach((r) => r.classList.toggle("on", Number(r.dataset.i) === i));
    const x = d.days[i]; cd.innerHTML = "<b>" + e(x.d) + "</b>: принято <b>" + x.in + "</b> · отправлено <b>" + x.out + "</b>";
  });
}
// Знакомство для нового пользователя: три экрана
function onboard(save) {
  // Знакомство — только при первом входе: отметка на сервере (хранилище в MAX бывает недоступно)
  if (save) { PREF.onb = 1; savePrefs(); ME.onb = true; call0("myonb").catch(() => null); }
  // [значок, два маленьких рядом, заголовок, текст, кнопка-действие, что она делает]
  const S = [["mail", "in", "disk", "Это ваш почтовый ящик", "Сколько места занято, сколько писем не прочитано, кто написал последним — всё на первом экране.", "", null],
    ["phone", "lock", "laptop", "Подключите телефон", "Во вкладке «Подключение» — по шагам для iPhone, Android и компьютера. Для телефона лучше отдельный пароль: если он потеряется, отключите только его.", "Открыть настройку", () => go("setup")],
    ["bell", "mail", "zap", "Новые письма — в MAX", "Бот пришлёт уведомление о каждом письме: от кого, тема и начало текста.", "Включить уведомления",
      async () => { const b = (await call("my")).box; if (!b.watch) await call("mywatch"); toast("Новые письма будут приходить в MAX"); if (TAB === "my") vMy(); }],
    ["pen", "reply", "clip", "Пишите письма прямо здесь", "Новое письмо, ответ, пересылка, вложения и папки — не выходя из MAX.", "Написать письмо", () => compose()]];
  if (ME && ME.web) S.splice(2, 1);
  let k = 0;
  const m = document.createElement("div"); m.className = "onb";
  const done = () => { m.remove(); if (save) { PREF.onb = 1; savePrefs(); } };
  const draw = () => {
    const x = S[k];
    m.innerHTML = '<button class="onsk" id="osk">Пропустить</button><div class="onc"><div class="onill"><div class="eic big">' + ic(x[0]) + '</div><i class="b1">' + ic(x[1]) + '</i><i class="b2">' + ic(x[2]) + "</i></div><h2>" + x[3] + '</h2><p class="muted">' + x[4] + '</p><div class="dots">' +
      S.map((_, i) => "<i" + (i === k ? ' class="on"' : "") + "></i>").join("") + '</div><button class="wide" id="onx">' + (k < S.length - 1 ? "Далее" : "Готово") + "</button>" +
      (x[5] && !PREVIEW ? '<button class="act2" id="ona">' + x[5] + "</button>" : "") + "</div>";
    m.querySelector("#osk").onclick = done;
    m.querySelector("#onx").onclick = () => { hap("s"); if (k < S.length - 1) { k++; draw(); } else done(); };
    const a = m.querySelector("#ona");
    if (a) a.onclick = () => { hap("s"); done(); Promise.resolve().then(x[6]).catch(fail); };
  };
  draw(); document.body.appendChild(m);
}
// QR-код ссылки-приглашения
async function qrSheet(link) {
  let r;
  try { r = await call("adm_qr", { text: link }); } catch (x) { return fail(x); }
  const svg = String(r.svg || ""), i = svg.indexOf("<svg");
  const m = sheet("<h3>" + ic("qr") + " QR-код приглашения</h3><p class=\"muted\">Пользователь наводит камеру телефона — откроется бот MAX, и ящик создастся сразу. Можно распечатать или показать с экрана.</p>" +
    '<div class="qr">' + (i >= 0 ? svg.slice(i) : "") + '</div><div class="link" style="text-align:center">' + e(link) + '</div><div class="btns"><button id="c1">' + ic("copy") + 'Копировать ссылку</button><button class="sec" id="s1">' + ic("share") + "Поделиться</button></div>");
  m.querySelector("#c1").onclick = () => copyText(link, "Ссылка скопирована");
  m.querySelector("#s1").onclick = () => share("Почтовый ящик: откройте ссылку в MAX, бот создаст ящик.", link);
}
const dur = (sec) => { sec = Math.max(0, Math.floor(sec)); const d = Math.floor(sec / 86400), hh = Math.floor((sec % 86400) / 3600), mm = Math.floor((sec % 3600) / 60); return d ? d + " дн." + (hh ? " " + hh + " ч" : "") : hh ? hh + " ч " + mm + " мин" : mm + " мин"; };
// Полоска хода для действий, которые идут дольше секунды
const QUIET = ["newsact", "adm_users", "myqr", "myconn", "reglinkchk", "regmeta", "regcheck", "regsug", "me", "dash", "adm_health", "adm_events", "boxes", "adm_users", "my", "box", "adm_jobst", "my_more", "box_more", "myfolders", "mymails"];
const BUSYTXT = { adm_regok: "Создаю ящик…", adm_pass: "Меняю пароль…", mypass: "Меняю пароль…", myapp: "Создаю пароль для телефона…", adm_invadd: "Создаю приглашение…", adm_send: "Сохраняю…", profile: "Готовлю профиль…", adm_boxadd: "Создаю ящик…", mysig: "Сохраняю подпись…", adm_regmode: "Сохраняю…", mymail: "Открываю письмо…", mymailact: "Секунду…", regdo: "Создаю ящик…", reglink: "Проверяю…", myclean: "Удаляю письма…", myappdel: "Отключаю устройство…", mynotme: "Меняю пароль…", myask: "Отправляю…", myqr: "Готовлю QR-код…", mywprefs: "Сохраняю…", myschedx: "Секунду…" };
const JOBTXT = { health: "Запускаю проверку…", testsend: "Проверяю Яндекс, Mail.ru и Gmail…", testru: "Проверяю Яндекс, Mail.ru и Gmail…", backup: "Запускаю бэкап…", synccerts: "Передаю сертификаты…", sslrenew: "Продлеваю сертификат…", update: "Запускаю обновление…", selfupdate: "Запускаю обновление JS Mail…" };
let BUSYN = 0;
function busyOn(action, args) {
  if (QUIET.includes(action)) return null;
  const txt = action === "adm_job" ? JOBTXT[args.job] : action === "adm_mb" ? ({ copy: "Запускаю копирование…", app_add: "Создаю пароль…", log: "Читаю журнал…", sig: "Сохраняю подпись…", del: "Удаляю ящик…", folders: "" }[args.op] || "Секунду…") : BUSYTXT[action];
  const st = { shown: false };
  st.tm = setTimeout(() => {
    st.shown = true; BUSYN++;
    let b = $("#busy"); if (!b) { b = document.createElement("div"); b.id = "busy"; document.body.appendChild(b); }
    b.innerHTML = "<span>" + e(txt || "Секунду…") + "</span><i></i>"; b.classList.add("on");
  }, 600);
  return st;
}
function busyOff(st) { if (!st) return; clearTimeout(st.tm); if (st.shown && --BUSYN <= 0) { BUSYN = 0; const b = $("#busy"); if (b) b.classList.remove("on"); } }
// «Потяните вниз, чтобы обновить»
(function () {
  // В MAX (Android) система забирает жест у страницы и шлёт touchcancel — поэтому тянем сами:
  // touchmove не пассивный и гасит прокрутку, пока тянем вниз от самого верха; отмена = отпускание
  let y0 = null, dy = 0, busy = false, pg = null, buzz = false;
  const ind = document.createElement("div"); ind.id = "ptr";
  ind.innerHTML = '<span class="pi">' + ic("refresh") + '</span><span class="pt">Потяните, чтобы обновить</span>'; document.body.appendChild(ind);
  const pi = ind.querySelector(".pi"), pt = ind.querySelector(".pt");
  const top = () => { const a = document.querySelectorAll(".page"); return a.length ? a[a.length - 1] : null; };
  const scTop = () => (pg ? pg.scrollTop : Math.max(window.scrollY, document.documentElement.scrollTop, document.body.scrollTop));
  const hide = () => { ind.classList.remove("on", "spin", "ready"); ind.style.transform = ""; };
  document.addEventListener("touchstart", (ev) => {
    if (busy || ev.touches.length > 1) { y0 = null; return; }
    pg = BACK.length ? top() : null;
    const ok = pg ? !!pg.refresh && !document.querySelector(".modal") : !BACK.length && TAB && !document.querySelector(".modal");
    y0 = ok && scTop() <= 0 ? ev.touches[0].clientY : null; dy = 0; buzz = false;
  }, { passive: true });
  document.addEventListener("touchmove", (ev) => {
    if (y0 === null) return;
    dy = ev.touches[0].clientY - y0;
    if (dy <= 0 || scTop() > 0) { if (dy < -10) y0 = null; hide(); return; }
    if (ev.cancelable) ev.preventDefault();
    const k = Math.min(dy, 140) * 0.6;
    ind.classList.add("on"); ind.classList.toggle("ready", dy > 80);
    ind.style.transform = "translate(-50%," + (k - 64) + "px)";
    pi.style.transform = "rotate(" + Math.round(dy * 2.4) + "deg)";
    pt.textContent = dy > 80 ? "Отпустите — обновлю" : "Потяните, чтобы обновить";
    if (dy > 80 && !buzz) { buzz = true; hap("s"); }
  }, { passive: false });
  const end = () => {
    if (y0 === null) return;
    const go2 = dy > 80; y0 = null;
    if (!go2) return hide();
    busy = true; hap("i", "medium");
    ind.classList.add("spin"); ind.style.transform = "translate(-50%,14px)"; pi.style.transform = ""; pt.textContent = "Обновляю…";
    Promise.resolve().then(() => (pg ? pg.refresh() : go(TAB))).catch(() => {}).finally(() => setTimeout(() => { busy = false; hide(); }, 350));
  };
  document.addEventListener("touchend", end);
  document.addEventListener("touchcancel", end);
  // «Обновлено в …» внизу экрана — по нажатию тоже обновляет
  document.addEventListener("click", (ev) => { const u = ev.target.closest(".upd"); if (u && TAB && !busy) { hap("s"); u.classList.add("spin"); go(TAB); } });
})();
// Смахнуть влево-вправо — соседняя вкладка
(function () {
  let x0 = null, y0 = 0, t0 = 0;
  const skip = (el) => !!el.closest(".seg,.swc,svg,input,textarea,select,.chips,.accs,.modal,.page,.tabs,.mcard,.tiles,[data-noswipe]");
  document.addEventListener("touchstart", (ev) => {
    const t = ev.touches[0];
    x0 = BACK.length || !TAB || ev.touches.length > 1 || wide() || t.clientX < 24 || t.clientX > window.innerWidth - 24 || skip(ev.target) ? null : t.clientX;
    y0 = t.clientY; t0 = Date.now();
  }, { passive: true });
  document.addEventListener("touchend", (ev) => {
    if (x0 === null) return;
    const t = ev.changedTouches[0], dx = t.clientX - x0, dy = t.clientY - y0; x0 = null;
    if (Date.now() - t0 > 700 || Math.abs(dx) < 70 || Math.abs(dy) > Math.abs(dx) * 0.6) return;
    const order = [...document.querySelectorAll(".tabs button[data-t]")].filter((b) => b.offsetParent).map((b) => b.dataset.t).filter((x) => VIEWS[x] && VIEWS[x][2]), i = order.indexOf(TAB) + (dx < 0 ? 1 : -1);
    if (i >= 0 && i < order.length) { hap("s"); go(order[i]); }
  }, { passive: true });
})();
// Нижняя шторка с кнопкой назад к предыдущей
function subSheet(html, back) {
  const m = sheet(html);
  if (back) { const b = document.createElement("button"); b.className = "sec"; b.textContent = "← Назад"; b.onclick = () => { m.close(); back(); }; m.querySelector(".sheet > .btns:last-child").prepend(b); }
  return m;
}
