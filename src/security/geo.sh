# ---- База адресов: страна, провайдер, VPN и дата-центры ------------------------------------
# Файлы лежат на сервере, поиск — локальный: адреса пользователей никуда не отправляются. Обновление раз в сутки:
#   country.mmdb, asn.mmdb — github.com/sapics/ip-location-db (user-country, origin-asn; PDDL, общественное достояние)
#   vpn.bin, dc.bin        — собираются из списков github.com/X4BNet/lists_vpn (только IPv4)
# Нет базы или Python — страна по DNS Team Cymru, провайдер по обратному DNS, как раньше.
GEO_DIR="$BASE_DIR/geo"
GEO_URL="https://github.com/sapics/ip-location-db/releases/download"
GEO_VPN_URL="https://raw.githubusercontent.com/X4BNet/lists_vpn/main/output"
# Чтение MMDB без сторонних пакетов. Команды: lookup ПАПКА IP… | build СПИСОК ФАЙЛ | date ФАЙЛ
GEO_PY=$(cat <<'PY'
import sys, os, mmap, struct, ipaddress
class DB:
    M = b"\xab\xcd\xefMaxMind.com"
    def __init__(s, path):
        with open(path, "rb") as f: s.b = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ)
        i = s.b.rfind(s.M)
        if i < 0: raise ValueError("not mmdb")
        s.base = i + len(s.M)
        m = s.dec(s.base, 0)[0]
        s.meta, s.n, s.rs, s.v = m, m["node_count"], m["record_size"], m["ip_version"]
        if s.rs not in (24, 28, 32): raise ValueError("record size")
        s.base = s.n * s.rs // 4 + 16
        s.v4 = 0
        if s.v == 6:
            for _ in range(96):
                if s.v4 < s.n: s.v4 = s.rec(s.v4, 0)
    def rec(s, n, bit):
        z = s.rs // 4; o = n * z
        if s.rs == 24: o += bit * 3; return int.from_bytes(s.b[o:o + 3], "big")
        if s.rs == 32: o += bit * 4; return int.from_bytes(s.b[o:o + 4], "big")
        x = s.b[o:o + 7]
        return (((x[3] >> 4) << 24) | int.from_bytes(x[0:3], "big")) if bit == 0 else (((x[3] & 15) << 24) | int.from_bytes(x[4:7], "big"))
    def dec(s, o, d):
        if d > 24: raise ValueError("depth")
        c = s.b[o]; o += 1; t = c >> 5
        if t == 1:
            k = (c >> 3) & 3; p = c & 7
            if k == 3: p = int.from_bytes(s.b[o:o + 4], "big")
            else: p = ((p << 8 * (k + 1)) | int.from_bytes(s.b[o:o + k + 1], "big")) + (0, 2048, 526336)[k]
            return s.dec(s.base + p, d + 1)[0], o + k + 1
        if t == 0: t = 7 + s.b[o]; o += 1
        z = c & 31
        if z > 28:
            k = z - 28; z = int.from_bytes(s.b[o:o + k], "big") + (0, 29, 285, 65821)[k]; o += k
        if t == 7:
            r = {}
            for _ in range(z):
                k, o = s.dec(o, d + 1); r[k], o = s.dec(o, d + 1)
            return r, o
        if t == 11:
            r = []
            for _ in range(z):
                v, o = s.dec(o, d + 1); r.append(v)
            return r, o
        if t == 14: return bool(z), o
        x = s.b[o:o + z]; o += z
        if t == 2: return x.decode("utf-8", "replace"), o
        if t in (5, 6, 8, 9, 10): return int.from_bytes(x, "big"), o
        return None, o
    def get(s, ip):
        n, w = (s.v4 if s.v == 6 else 0, 32) if ip.version == 4 else (0, 128)
        if ip.version == 6 and s.v == 4: return {}
        a = int(ip)
        for i in range(w - 1, -1, -1):
            if n >= s.n: break
            n = s.rec(n, (a >> i) & 1)
        if n <= s.n: return {}
        r = s.dec(s.base + n - s.n - 16, 0)[0]
        return r if isinstance(r, dict) else {}
def opn(p):
    try: return DB(p)
    except Exception: return None
def inside(p, ip):
    try:
        with open(p, "rb") as f: b = f.read()
    except OSError: return False
    a, l, h = int(ip), 0, len(b) // 8
    while l < h:
        m = (l + h) // 2
        if struct.unpack_from("!I", b, m * 8)[0] <= a: l = m + 1
        else: h = m
    return l > 0 and a <= struct.unpack_from("!I", b, l * 8 - 4)[0]
c = sys.argv[1]
if c == "lookup":
    d = sys.argv[2]; C = opn(os.path.join(d, "country.mmdb")); A = opn(os.path.join(d, "asn.mmdb"))
    for q in sys.argv[3:]:
        try: ip = ipaddress.ip_address(q)
        except ValueError: continue
        if ip.version == 6 and ip.ipv4_mapped: ip = ip.ipv4_mapped
        cc = org = k = ""; n = 0
        try: cc = str((C.get(ip).get("country") or {}).get("iso_code") or "") if C else ""
        except Exception: pass
        try:
            r = A.get(ip) if A else {}
            n = int(r.get("autonomous_system_number") or 0); org = " ".join(str(r.get("autonomous_system_organization") or "").split())[:80]
        except Exception: pass
        if ip.version == 4: k = "vpn" if inside(os.path.join(d, "vpn.bin"), ip) else "dc" if inside(os.path.join(d, "dc.bin"), ip) else ""
        if not (len(cc) == 2 and cc.isascii() and cc.isalpha()): cc = ""
        print("\t".join((q, cc.upper() or "-", str(n or "-"), k or "-", org or "-")))
elif c == "build":
    R = []
    with open(sys.argv[2]) as f:
        for l in f:
            l = l.split("#")[0].strip()
            if l:
                n = ipaddress.ip_network(l, strict=False)
                if n.version == 4 and n.prefixlen >= 8: R.append((int(n[0]), int(n[-1])))
    if len(R) < 1000: sys.exit("too short")
    R.sort(); O = [list(R[0])]
    for a, b in R[1:]:
        if a <= O[-1][1] + 1: O[-1][1] = max(O[-1][1], b)
        else: O.append([a, b])
    with open(sys.argv[3], "wb") as f:
        for a, b in O: f.write(struct.pack("!II", a, b))
elif c == "date": print(int(DB(sys.argv[2]).meta["build_epoch"]))
PY
)
geo_py() { command -v python3 >/dev/null 2>&1 && timeout 20 python3 -I -c "$GEO_PY" "$@"; }
geo_on() { [[ -s "$GEO_DIR/country.mmdb" && -s "$GEO_DIR/asn.mmdb" ]] && command -v python3 >/dev/null 2>&1; }
# IP… → строки «IP \t страна \t номер сети \t vpn|dc \t провайдер»; неизвестное — «-»
geo_lookup() { (( $# )) && geo_on || return 0; geo_py lookup "$GEO_DIR" "$@" 2>/dev/null || true; }
geo_hint() { # IP → пояснение для сообщений бота
  case "$(geo_lookup "$1" | cut -f4)" in vpn) echo "🛡 Это адрес VPN" ;; dc) echo "🛡 Адрес дата-центра: скорее всего VPN или чужой сервер" ;; esac
}
geo_get() { # ИМЯ ФАЙЛ — скачать базу и сверить контрольную сумму
  local want
  curl -fsSL --proto =https --proto-redir =https --connect-timeout 10 -m 180 --max-filesize 41943040 -o "$2" "$GEO_URL/latest/$1" || return 1
  want=$(curl -fsSL --proto =https --proto-redir =https --connect-timeout 10 -m 30 --max-filesize 4096 "$GEO_URL/checksum/$1.sha256" | grep -oiE '\b[0-9a-f]{64}\b' | head -n 1) || return 1
  [[ -n "$want" && "$(sha256sum "$2" | cut -d' ' -f1)" == "${want,,}" ]]
}
geo_update() { # не чаще раза в сутки; не вышло — повтор через 3 часа, прежняя база остаётся
  local t now try ok k first=0
  command -v python3 >/dev/null 2>&1 || return 0
  now=$(date +%s)
  ok=$(stat -c %Y "$GEO_DIR/ok" 2>/dev/null || echo 0); try=$(stat -c %Y "$GEO_DIR/try" 2>/dev/null || echo 0)
  (( now - ok >= 86400 && now - try >= 10800 )) || return 0
  mkdir -p "$GEO_DIR" && chmod 700 "$GEO_DIR" || return 0
  (
    flock -n 7 || exit 0
    touch "$GEO_DIR/try"
    # Нужно около 60 МБ на время обновления
    (( $(df -Pk "$GEO_DIR" | awk 'NR == 2 { print $4 }') > 204800 )) || exit 0
    t=$(mktemp -d "$GEO_DIR/new.XXXXXX") || exit 0
    trap 'rm -rf "$t"' EXIT
    geo_get user-country.mmdb "$t/country.mmdb" && geo_get origin-asn.mmdb "$t/asn.mmdb" || exit 0
    # Проверка настоящим поиском: битую или пустую базу не ставим
    [[ "$(geo_py lookup "$t" 8.8.8.8 2>/dev/null | cut -f2,3)" == US$'\t'15169 ]] || exit 0
    geo_on || first=1
    mv -f "$t/country.mmdb" "$t/asn.mmdb" "$GEO_DIR/"
    for k in vpn:vpn datacenter:dc; do
      curl -fsSL --proto =https --connect-timeout 10 -m 60 --max-filesize 10485760 -o "$t/l" "$GEO_VPN_URL/${k%:*}/ipv4.txt" \
        && geo_py build "$t/l" "$t/${k#*:}.bin" 2>/dev/null && mv -f "$t/${k#*:}.bin" "$GEO_DIR/" || true
    done
    touch "$GEO_DIR/ok"
    # Первая установка: страны и провайдеры из старых источников забыть, знакомые страны ящиков собрать заново (login_scan)
    if (( first )); then : >"$GEO_DIR/rebase"; rm -f "$BASE_DIR/ip-org" "$BASE_DIR/ip-cc"; fi
  ) 7>"$GEO_DIR/lock" || true
  return 0
}
geo_rebase() { # знакомые страны — по новой базе, без тревог: cc_new_for соберёт их по сетям, откуда уже входили
  [[ -e "$GEO_DIR/rebase" ]] || return 0
  if [[ -s "$KNOWN_LOGINS" ]]; then
    awk '$0 !~ / cc:[A-Z][A-Z]$/' "$KNOWN_LOGINS" >"$KNOWN_LOGINS.tmp" && chmod 600 "$KNOWN_LOGINS.tmp" && mv -f "$KNOWN_LOGINS.tmp" "$KNOWN_LOGINS" || return 0
  fi
  rm -f "$GEO_DIR/rebase"
}
