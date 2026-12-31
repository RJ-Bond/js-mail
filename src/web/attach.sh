# ---- Опасные вложения -------------------------------------------------------------
# Программа, скрипт, ярлык, документ с макросами, страница-ловушка, архив с паролем (антивирус в него не заглянет) или
# с программой внутри. Смотрим не только на имя: программа, переименованная в «счёт.pdf», тоже видна.
# Тот же список расширений — в мини-приложении (38-safe.js): там предупреждение видно сразу, здесь — решает сервер
ATT_EXE='exe|scr|com|pif|bat|cmd|msi|msix|msp|appx|js|jse|vbs|vbe|wsf|wsh|hta|ps1|psm1|jar|lnk|url|reg|cpl|dll|chm|apk|dmg|pkg|iso|img|vhd|vhdx|one|scf|sct|sh|run|deb|rpm'
ATT_MACRO='docm|dotm|xlsm|xltm|xlsb|xlam|pptm|potm|ppam|ppsm|sldm'
att_scan() { # ФАЙЛ ИМЯ → {k: exe|macro|page|enc|inner, n: [имена внутри]} или пусто
  local ext="${2##*.}" mg
  ext="${ext,,}"; ext="${ext//[^a-z0-9]/}"
  mg=$(head -c 4 "$1" | od -An -tx1 | tr -d ' \n')
  if [[ "$ext" =~ ^($ATT_EXE)$ || "$mg" == 4d5a* || "$mg" == 7f454c46 ]]; then
    jq -cn --argjson h "$( [[ "$ext" =~ ^($ATT_EXE)$ ]] && echo false || echo true)" '{k: "exe", n: [], hid: $h}'
  elif [[ "$ext" =~ ^($ATT_MACRO)$ ]]; then echo '{"k":"macro","n":[]}'
  elif [[ "$ext" =~ ^(html|htm|shtml|xhtml|svg|mht|mhtml)$ ]]; then echo '{"k":"page","n":[]}'
  elif [[ "$ext" =~ ^(zip|rar|7z)$ || "$mg" =~ ^(52617221|377abcaf)$ ]]; then
    ATT_BAD="\\.($ATT_EXE|$ATT_MACRO)\$" timeout 10 python3 -c "$ATT_PY" "$1" 2>/dev/null || true
  fi
}
read -r -d '' ATT_PY <<'PY' || true
import json, lzma, os, re, struct, sys, zipfile
f = sys.argv[1]
bad = re.compile(os.environ["ATT_BAD"], re.I)
AES = b"\x06\xf1\x07\x01"


def out(enc, names):
    n = [x.replace("\\", "/").rsplit("/", 1)[-1][:80] for x in names if bad.search(x)][:5]
    if enc:
        print(json.dumps({"k": "enc", "n": n}, ensure_ascii=False))
    elif n:
        print(json.dumps({"k": "inner", "n": n}, ensure_ascii=False))
    sys.exit(0)


def vint(b, p):
    r = s = 0
    while True:
        c = b[p]
        p += 1
        r |= (c & 127) << s
        s += 7
        if c < 128:
            return r, p


def rar5(b):
    p, enc, names = 8, False, []
    while p + 7 < len(b) and len(names) < 5000:
        size, q = vint(b, p + 4)
        end = q + size
        t, q = vint(b, q)
        fl, q = vint(b, q)
        ex = data = 0
        if fl & 1:
            ex, q = vint(b, q)
        if fl & 2:
            data, q = vint(b, q)
        if t == 4:
            return True, names
        if t == 5:
            break
        if t == 2:
            ff, q = vint(b, q)
            _, q = vint(b, q)
            _, q = vint(b, q)
            q += (4 if ff & 2 else 0) + (4 if ff & 4 else 0)
            _, q = vint(b, q)
            _, q = vint(b, q)
            n, q = vint(b, q)
            names.append(b[q:q + n].decode("utf-8", "replace"))
            q += n
            while ex and q < end:
                n, q = vint(b, q)
                k, _ = vint(b, q)
                enc = enc or k == 1
                q += n
        p = end + data
    return enc, names


def rar4(b):
    p, enc, names = 7, False, []
    while p + 7 <= len(b) and len(names) < 5000:
        t, fl, size = struct.unpack("<BHH", b[p + 2:p + 7])
        if size < 7:
            break
        if t == 0x73 and fl & 0x80:
            return True, names
        add = struct.unpack("<I", b[p + 7:p + 11])[0] if fl & 0x8000 or t == 0x74 else 0
        if t == 0x74:
            enc = enc or bool(fl & 4)
            n = struct.unpack("<H", b[p + 26:p + 28])[0]
            o = p + 32 + (8 if fl & 0x100 else 0)
            names.append(b[o:o + n].split(b"\0")[0].decode("utf-8", "replace"))
        if t == 0x7B:
            break
        p += size + add
    return enc, names


def sevenz(b):
    off, size = struct.unpack("<QQ", b[12:28])
    h = b[32 + off:32 + off + size]
    if AES in h:
        return True, []
    if h[:1] == b"\x17":
        # Оглавление сжато LZMA: свойства — 5 байт после кода 03 01 01, начало данных — в самом начале описания
        i = h.find(b"\x03\x01\x01\x05")
        if i < 0:
            return False, []
        pr = h[i + 4:i + 9]

        def num(p):
            c = h[p]
            p += 1
            m, v = 0x80, 0
            for k in range(8):
                if not c & m:
                    return v | ((c & (m - 1)) << (8 * k)), p
                v |= h[p] << (8 * k)
                p += 1
                m >>= 1
            return v, p
        pos, _ = num(2)
        j = h.find(b"\x0c", i)
        n, _ = num(j + 1)
        lc = pr[0]
        flt = {"id": lzma.FILTER_LZMA1, "dict_size": max(4096, struct.unpack("<I", pr[1:])[0]), "lc": lc % 9, "lp": lc // 9 % 5, "pb": lc // 45}
        h = lzma.LZMADecompressor(lzma.FORMAT_RAW, filters=[flt]).decompress(b[32 + pos:], n)
    return AES in h, re.findall(r"[^\0]{1,200}", h.decode("utf-16-le", "ignore")) + re.findall(r"[^\0]{1,200}", h[1:].decode("utf-16-le", "ignore"))


with open(f, "rb") as x:
    b = x.read()
try:
    if b[:8] == b"Rar!\x1a\x07\x01\x00":
        out(*rar5(b))
    if b[:7] == b"Rar!\x1a\x07\x00":
        out(*rar4(b))
    if b[:6] == b"7z\xbc\xaf\x27\x1c":
        out(*sevenz(b))
    z = zipfile.ZipFile(f).infolist()
    out(any(i.flag_bits & 1 for i in z), [i.filename for i in z])
except (IndexError, struct.error, zipfile.BadZipFile, lzma.LZMAError, ValueError, MemoryError):
    sys.exit(0)
PY
