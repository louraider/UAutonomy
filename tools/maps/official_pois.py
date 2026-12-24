#!/usr/bin/env python3
"""Офіційні відкриті дані про укриття і пункти незламності -> один компактний JSON.

    python3 tools/maps/official_pois.py tools/maps/official/sources.json \
        tools/maps/official/pois-official.json [--cache DIR]

Джерела описані в sources.json (лише ліцензії з правом поширення: CC BY, CC0,
ODbL). Кожне джерело завантажується з повторами й тайм-аутом; якщо воно не
відповідає чи зламане, про це пишемо і йдемо далі. Збій джерела не ламає збірку.
XLSX читається, лише якщо встановлено openpyxl (інакше пропускаємо з поясненням).

--cache DIR зберігає кожну відповідь на диск і бере її звідти при наступному
запуску (для налагодження без мережі).

Записи без координат, але з адресою (у Луцьку, Тернополі, Полтаві, Ужгороді
громади публікують лише адреси), можна прив'язати до карти за адресами з
OpenStreetMap:

    --unlocated FILE   записати адреси без координат (для geocode_osm.py)
    --geocode FILE     узяти координати з результату geocode_osm.py
    --keep-from FILE   попередній pois-official.json: джерело, яке втратило
                       понад 10 % укриттів, лишити таким, як у ньому
    --only ID          оновити у вихідному файлі лише одне джерело
    --fix-snapshot     лише виправити точки-заглушки в готовому файлі, без мережі:
                       official_pois.py --fix-snapshot pois-official.json --geocode FILE

Беремо лише точний збіг населеного пункту, вулиці й номера будинку; такий
запис отримує примітку «місце за адресою з OpenStreetMap».

Формат виходу:
    {"v": 1, "generated": "YYYY-MM-DD",
     "sources": [{"id", "title", "publisher", "url", "license"}, ...],
     "items": [[lon, lat, category, name, kind, address, hours, phone, note, source], ...]}
category - "shelter" або "resilience". Порожні поля - "". Координати - 6 знаків.

Персональні дані не потрапляють у вихід ніколи: responsiblePersonName,
телефони і будь-які ПІБ не читаються; поле організації береться лише тоді,
коли воно схоже на установу, а не на людину.
"""
import csv
import datetime
import hashlib
import io
import json
import math
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from html.parser import HTMLParser
from xml.etree import ElementTree

OFFICIAL_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "official")
UA = "uautonomy-maps-importer/1 (+https://github.com/louraider/UAutonomy)"
TIMEOUT = 90
RETRIES = 3
MAX_BYTES = 80 * 1024 * 1024

# Рамка України: усе поза нею - помилка в даних.
LAT_MIN, LAT_MAX = 44.0, 52.5
LON_MIN, LON_MAX = 22.0, 40.3

CATEGORY_ORDER = ["shelter", "resilience"]

EMPTY = {"", "null", "none", "<null>", "nan", "-", "—", "–", "n/a", "н/д", "немає даних"}
YES = ("так", "є", "наявн", "в наявн", "обладн", "yes", "true", "пандус")


# ---------- дрібні помічники ----------

def clean(v):
    """Значення клітинки -> охайний рядок ("" для null, None, '-')."""
    if v is None:
        return ""
    if isinstance(v, float):
        v = repr(v) if v != int(v) else str(int(v))
    s = str(v).replace("\\r\\n", " ").replace("\\n", " ").replace("\xad", "").replace("\u200b", "")
    s = re.sub(r"\s+", " ", s).strip().replace('""', '"')
    if len(s) > 1 and s[0] == s[-1] == '"' and '"' not in s[1:-1]:
        s = s[1:-1].strip()
    return "" if s.lower() in EMPTY else s


def norm_key(k):
    """Назва стовпця для порівняння: без регістру, пробілів і BOM."""
    k = str(k or "").replace("﻿", "").lower()
    k = re.sub(r"\s+", "", k)
    return k.replace("adress", "address")


def is_yes(v):
    s = clean(v).lower()
    if not s or s.startswith(("ні", "відсутн", "відустн", "немає", "no", "false")):
        return False
    return s.startswith(YES) or s == "1"


NUM = re.compile(r"-?\d+(?:[.,]\d+)?")


def to_float(v):
    """'50,4501' і '50.4501' -> 50.4501; текст, null і порожнє -> None."""
    if isinstance(v, (int, float)) and not isinstance(v, bool):
        return float(v)
    s = clean(v).replace(" ", "")
    if not s:
        return None
    if "," in s and "." not in s and s.count(",") == 1:
        s = s.replace(",", ".")
    try:
        return float(s)
    except ValueError:
        return None


def split_pair(v):
    """'50.45, 30.52' або '50,45 30,52' -> (50.45, 30.52)."""
    nums = NUM.findall(clean(v))
    if len(nums) != 2:
        return None, None
    return to_float(nums[0]), to_float(nums[1])


def in_ukraine(lat, lon):
    return LAT_MIN <= lat <= LAT_MAX and LON_MIN <= lon <= LON_MAX


def fix_coords(lat, lon):
    """Перевірка за рамкою України; переставляє широту й довготу, якщо це
    виправляє точку. Повертає (lon, lat) з 6 знаками або None."""
    if lat is None or lon is None:
        return None
    if not in_ukraine(lat, lon):
        if in_ukraine(lon, lat):
            lat, lon = lon, lat
        else:
            return None
    return round(lon, 6), round(lat, 6)


PHONE = re.compile(r"(?:\+?38)?[\s(]*0\d{2}[\s)\-]*\d{2,3}[\s\-]*\d{2}[\s\-]*\d{2,3}")


def strip_phones(s):
    return re.sub(r"\s{2,}", " ", PHONE.sub("", s)).strip(" ,;:")


UPPER = "А-ЯІЇЄҐ"
LOWER = "а-яіїєґ'’ʼ\\-"
PERSON = [
    # Іваненко І.І. / І.І. Іваненко
    re.compile(rf"[{UPPER}][{LOWER}]+\s+[{UPPER}]\.\s*[{UPPER}]\."),
    re.compile(rf"[{UPPER}]\.\s*[{UPPER}]\.\s*[{UPPER}][{LOWER}]+"),
    # Прізвище Ім'я По-батькові
    re.compile(rf"[{UPPER}][{LOWER}]+\s+[{UPPER}][{LOWER}]+\s+[{UPPER}][{LOWER}]+"
               r"(?:ович|евич|йович|івна|ївна|овна|ич)\b"),
    # ІВАНЕНКО ПЕТРО ІВАНОВИЧ
    re.compile(r"[А-ЯІЇЄҐ'’]{2,}(?:ОВИЧ|ЕВИЧ|ЙОВИЧ|ІВНА|ЇВНА|ОВНА)\b"),
    re.compile(r"\bФОП\b|фізична\s+особа|\bФО\b|громадян", re.IGNORECASE),
]
ORG = re.compile(
    r"\b(?:КП|ЛКП|ЛМКП|КНП|КЗ|ДП|ПП|АТ|ПАТ|ПрАТ|ТОВ|ТзОВ|ОСББ|ЖБК|ГО|ЖЕД|ЖЕК|ШЕУ|"
    r"ЗДО|ДНЗ|ЗЗСО|НВК|ЗОШ|ФДМУ|КМДА|ДСНС|ОДА|РДА|ПЦУ|ПТУ)\b"
    r"|рад[аиі]\b|управлін|департамент|відділ|заклад|ліце|гімназ|школ|садок|коледж|"
    r"університет|інститут|академі|училищ|лікарн|поліклін|центр|підприємств|компані|"
    r"товариств|кооператив|адміністрац|комітет|служб|метрополітен|об.єднанн|фонд|"
    r"церкв|храм|парафі|монастир|бібліотек|клуб|палац|музей|театр|стадіон|"
    r"комунальн|державн|міськ|сільськ|селищн|обласн|районн|"
    r"[\"«“„]", re.IGNORECASE)


def looks_like_person(s):
    return any(p.search(s) for p in PERSON)


def org_name(v):
    """Назва організації або "", якщо це може бути людина."""
    # «… РАДИ (ЄДРПОУ: 04054613); номер телефону…; юридична адреса…» -> назва.
    s = strip_phones(re.split(r"\(?\s*ЄДРПОУ|;|номер телефону", clean(v))[0].strip())
    if not s or "@" in s or looks_like_person(s) or not ORG.search(s):
        return ""
    return s


# ---------- типи споруд ----------

def normalize_kind(raw, default="Укриття"):
    s = clean(raw).lower()
    if not s:
        return default
    if "метро" in s:
        return "Станція метро"
    if "незламн" in s or "дснс" in s:
        return "Пункт незламності"
    if "обігр" in s:
        return "Пункт обігріву"
    if "подвійн" in s or re.search(r"\bспп\b", s):
        return "Споруда подвійного призначення"
    if "швидкоспоруд" in s:
        return "Швидкоспоруджувана захисна споруда"
    if "сховищ" in s or re.search(r"\bсх\b", s):
        return "Сховище"
    if re.search(r"проти\w*ра?д|протиад|\bпру\b", s):
        return "Протирадіаційне укриття"
    if "найпр" in s or re.search(r"\bну\b", s) or "мобільн" in s:
        return "Найпростіше укриття"
    return default


# ---------- читання файлів ----------

def decode(data):
    for enc in ("utf-8-sig", "cp1251"):
        try:
            return data.decode(enc)
        except UnicodeDecodeError:
            pass
    return data.decode("utf-8", "replace")


def read_csv(data):
    text = decode(data)
    first = next((ln for ln in text.splitlines() if ln.strip()), "")
    delim = max(",;\t|", key=first.count)
    rows = list(csv.reader(io.StringIO(text), delimiter=delim))
    return rows_to_dicts(rows)


HEADER_HINTS = {"lat", "lon", "long", "latitude", "longitude", "type", "address",
                "addressthoroughfare", "addresspostname", "shelterlat", "uid", "id",
                # Полтава: заголовок українською під назвою таблиці.
                "№з/п", "адресарозташування", "місткість", "формавласності",
                # Полтавська ОВА (HTML) і Київська ОВА (XLSX).
                "населенийпункт", "адреса", "названаселеногопункту", "видспоруди"}


def rows_to_dicts(rows):
    """Знаходить рядок заголовка (у XLSX буває не першим) і повертає словники."""
    head = 0
    for i, r in enumerate(rows[:15]):
        keys = {norm_key(c) for c in r if c is not None}
        if len(keys & HEADER_HINTS) >= 2:
            head = i
            break
    if not rows:
        return []
    header = [str(c) if c is not None else "" for c in rows[head]]
    out = []
    for r in rows[head + 1:]:
        if not any(clean(c) for c in r):
            continue
        out.append({header[j]: r[j] for j in range(min(len(header), len(r))) if header[j]})
    return out


def read_json(data):
    text = decode(data).strip()
    try:
        doc = json.loads(text)
    except json.JSONDecodeError:
        doc = json.loads("[" + text.rstrip(",") + "]")  # об'єкти без [ ]
    if isinstance(doc, dict):
        if doc.get("type") == "FeatureCollection":
            return geojson_rows(doc)
        lists = [v for v in doc.values() if isinstance(v, list) and v and isinstance(v[0], dict)]
        doc = lists[0] if lists else []
    return [r for r in doc if isinstance(r, dict)]


def geojson_rows(doc):
    out = []
    for f in doc.get("features") or []:
        p = dict(f.get("properties") or {})
        g = f.get("geometry") or {}
        if g.get("type") == "Point" and len(g.get("coordinates") or []) >= 2:
            p["__geom_lon"], p["__geom_lat"] = g["coordinates"][:2]
        out.append(p)
    return out


def read_kml(data):
    """Публічна мапа Google My Maps (kml?mid=…&forcekml=1) -> словники.

    Стовпці: поля ExtendedData, а також kml_folder, kml_name, kml_desc і
    kml_address. Межі громад та інші полігони без точки й адреси пропускаємо.
    """
    root = ElementTree.fromstring(data)
    out = []

    def tag(e):
        return e.tag.rsplit("}", 1)[-1]

    def walk(node, folder):
        for ch in node:
            t = tag(ch)
            if t == "Folder":
                name = next((c.text for c in ch if tag(c) == "name"), "")
                walk(ch, clean(name))
            elif t == "Document":
                walk(ch, folder)
            elif t == "Placemark":
                row, area = {"kml_folder": folder}, False
                for c in ch:
                    ct = tag(c)
                    if ct in ("name", "address"):
                        row["kml_" + ct] = clean(c.text)
                    elif ct == "description":
                        row["kml_desc"] = clean(re.sub(r"<[^>]+>", " ", c.text or ""))
                    elif ct == "ExtendedData":
                        for d in c:
                            row[d.get("name") or ""] = clean("".join(d.itertext()))
                    elif ct == "Point":
                        xy = "".join(c.itertext()).split(",")
                        if len(xy) >= 2:
                            row["__geom_lon"], row["__geom_lat"] = xy[0].strip(), xy[1].strip()
                    elif ct in ("Polygon", "LineString", "MultiGeometry"):
                        area = True
                if not area:
                    out.append(row)

    walk(root, "")
    return out


def read_xlsx(data):
    try:
        import openpyxl
    except ImportError:
        raise SkipFile("XLSX: немає openpyxl (pip install openpyxl), файл пропущено")
    wb = openpyxl.load_workbook(io.BytesIO(data), read_only=True, data_only=True)
    ws = wb.worksheets[0]
    rows = [list(r) for r in ws.iter_rows(values_only=True)]
    wb.close()
    return rows_to_dicts(rows)


class _Tables(HTMLParser):
    """Усі таблиці сторінки: [[рядок з клітинок], ...]."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.tables, self.cell = [], None

    def handle_starttag(self, tag, attrs):
        if tag == "table":
            self.tables.append([])
        elif tag == "tr" and self.tables:
            self.tables[-1].append([])
        elif tag in ("td", "th") and self.tables and self.tables[-1]:
            self.cell = []
        elif tag == "br" and self.cell is not None:
            self.cell.append(" ")

    def handle_endtag(self, tag):
        if tag in ("td", "th") and self.cell is not None:
            self.tables[-1][-1].append(clean("".join(self.cell)))
            self.cell = None

    def handle_data(self, data):
        if self.cell is not None:
            self.cell.append(data)


def read_html(data):
    """Таблиці сторінки, у заголовку яких є знайомі стовпці (Полтавська ОВА)."""
    p = _Tables()
    p.feed(decode(data))
    out = []
    for rows in p.tables:
        rows = [r for r in rows if any(r)]
        if rows and len({norm_key(c) for c in rows[0]} & HEADER_HINTS) >= 2:
            out += rows_to_dicts(rows)
    if not out:
        raise SkipFile("HTML-сторінка без таблиці укриттів (мертве посилання?)")
    return out


# Заголовки таблиць у PDF у кожної громади свої («Адреса розташування споруди
# для укриття (вулиця, № будинку)»), тому впізнаємо стовпець за початком назви.
PDF_COLUMNS = [("тип", "Тип"), ("адрес", "Адреса"), ("місткіст", "Місткість"),
               ("назвабаланс", "Балансоутримувач"), ("площ", "Площа"),
               ("обліковий", "Обліковий номер")]


def pdf_header(row):
    out = {}
    for j, c in enumerate(row):
        for start, name in PDF_COLUMNS:
            if norm_key(clean(c)).startswith(start) and name not in out.values():
                out[j] = name
    return out if {"Тип", "Адреса"} <= set(out.values()) else None


def pdf_table_rows(tables):
    """Рядки таблиць PDF -> словники. Таблиця тягнеться через сторінки: заголовок
    пам'ятаємо, а рядок без типу дописуємо до адреси попереднього."""
    out, head, width, last = [], None, 0, None
    for rows in tables:
        for r in rows:
            h = pdf_header(r)
            if h:
                head, width, last = h, len(r), None
                continue
            if not head or len(r) != width:
                continue
            row = {name: clean(r[j]) for j, name in head.items()}
            if row["Тип"] and row["Адреса"]:
                if not row["Адреса"].isdigit():  # рядок «1 2 3 4 5» під заголовком
                    last = row
                    out.append(row)
            elif row["Адреса"] and last:
                last["Адреса"] += " " + row["Адреса"]
    return out


def pdf_list_rows(text):
    """Нумерований список адрес без таблиці (Шостка). Рядок з самою лише назвою
    виду («Протирадіаційні укриття») задає вид для наступних адрес."""
    out, kind, buf, num = [], "", None, 0
    for line in text.splitlines() + ["0"]:
        s = clean(line)
        m = re.fullmatch(r"(\d{1,3})\.?", s)
        if m:
            if buf:
                out.append({"Тип": kind, "Адреса": " ".join(buf)})
            num, buf = int(m.group(1)), []
        elif s and not re.search(r"\d|\bвул", s) and normalize_kind(s, ""):
            if buf:
                out.append({"Тип": kind, "Адреса": " ".join(buf)})
            kind, buf = s, None
        elif s and buf is not None:
            buf.append(s)
    return out


def read_pdf(data):
    try:
        import pymupdf
    except ImportError:
        raise SkipFile("PDF: немає pymupdf (pip install pymupdf), файл пропущено")
    with pymupdf.open(stream=data, filetype="pdf") as doc:
        rows = pdf_table_rows(t.extract() for page in doc for t in page.find_tables().tables)
        return rows or pdf_list_rows("\n".join(page.get_text() for page in doc))


class SkipFile(Exception):
    pass


def parse_file(data, fmt="", url=""):
    """Байти ресурсу -> список словників. Формат за вмістом, потім за назвою."""
    head = data[:512].lstrip(b"\xef\xbb\xbf \r\n\t")
    hint = (fmt + " " + url).lower()
    if head.startswith(b"PK"):
        return read_xlsx(data)
    if head.startswith(b"\xd0\xcf\x11\xe0"):
        raise SkipFile("старий бінарний XLS не підтримується")
    if b"<kml" in head.lower():
        return read_kml(data)
    if head.startswith(b"%PDF"):
        return read_pdf(data)
    if head[:1] in (b"<",) and b"html" in head.lower():
        return read_html(data)
    if head[:1] in (b"[", b"{") or "json" in hint:
        return read_json(data)
    return read_csv(data)


# ---------- адреси без координат ----------

# Координати з OSM за ключем address_key; None - без прив'язки за адресою.
GEO = None
# Сюди normalize складає адреси без координат, якщо це список.
UNLOCATED = None
GEO_NOTE = "місце за адресою з OpenStreetMap"

STREET_TYPES = (
    "вулиця", "вул", "проспект", "просп", "пр-т", "пр", "бульвар", "бульв", "бул",
    "провулок", "пров", "пров-к", "площа", "пл", "майдан", "узвіз", "шосе",
    "набережна", "наб", "тупик", "проїзд", "алея", "в'їзд", "лінія", "квартал",
    "мікрорайон", "мкр", "м-н", "тракт", "спуск", "провул", "б-р", "пр-кт", "мкрн", "кв-л",
    "узв", "прос", "шоссе", "увіз",
)
_TYPE_RE = re.compile(
    r"(?<![\w'])(" + "|".join(re.escape(t) for t in sorted(STREET_TYPES, key=len, reverse=True))
    + r")(?![\w'])\.?", re.IGNORECASE)
_SETTLEMENT_RE = re.compile(
    r"^\s*(м\.|місто(?!\w)|смт\.?(?!\w)|селище міського типу|селище(?!\w)|с-ще\.?|с\.|село(?!\w))\s*", re.IGNORECASE)
_LAT2CYR = str.maketrans("aceiopxyk", "асеіорхук")


def norm_text(s):
    s = clean(s).lower().replace("’", "'").replace("ʼ", "'").replace("`", "'")
    s = s.replace("ё", "е")
    return s


def norm_settlement(s):
    s = _SETTLEMENT_RE.sub("", norm_text(s))
    return re.sub(r"[^\w']+", " ", s).strip()


# Різні вулиці з однією назвою («проспект Волі» і «вулиця Волі») розрізняємо
# за типом; написання типу зводимо до одного.
_TYPE_CANON = {
    "вулиця": "вул", "вул": "вул", "проспект": "просп", "просп": "просп", "пр-т": "просп",
    "пр": "просп", "бульвар": "бул", "бульв": "бул", "бул": "бул", "провулок": "пров",
    "пров": "пров", "пров-к": "пров", "площа": "пл", "пл": "пл", "майдан": "майдан",
    "узвіз": "узвіз", "шосе": "шосе", "набережна": "наб", "наб": "наб", "тупик": "тупик",
    "проїзд": "проїзд", "алея": "алея", "в'їзд": "в'їзд", "лінія": "лінія",
    "квартал": "квартал", "мікрорайон": "мкр", "мкр": "мкр", "м-н": "мкр",
    "тракт": "тракт", "спуск": "спуск", "провул": "пров", "б-р": "бул", "пр-кт": "просп",
    "мкрн": "мкр", "кв-л": "квартал", "узв": "узвіз",
    "прос": "просп", "шоссе": "шосе", "увіз": "узвіз",
}


def split_type(s):
    """(тип, назва без типу). «вул. Садовий бульвар» - це бульвар, а у «вул.
    Набережна» слово «набережна» - сама назва."""
    s = norm_text(s)
    types = [_TYPE_CANON[m.group(1)] for m in _TYPE_RE.finditer(s)]
    name = re.sub(r"\bімені\b|\bім\.", " ", _TYPE_RE.sub(" ", s))
    name = " ".join(re.sub(r"[^\w']+", " ", name).split())
    other = [x for x in types if x != "вул"]
    if not name and "вул" in types and other:
        word = next(m.group(1) for m in _TYPE_RE.finditer(s) if _TYPE_CANON[m.group(1)] != "вул")
        return "вул", word
    return (other or types or [""])[0], name


def street_type(s, hint=""):
    """Тип вулиці одним словом («вул», «просп»…) або ""."""
    return split_type(s)[0] or split_type(hint)[0]


def norm_street(s):
    """«вул. Т.Шевченка», «вулиця Тараса Шевченка» -> «шевченка» і повна форма."""
    return split_type(s)[1]


def street_variants(s):
    """Повна назва і без ініціалів: «р кириченко» -> також «кириченко»."""
    full = norm_street(s)
    if not full:
        return []
    words = full.split()
    short = " ".join(w for w in words if len(w) > 1)
    out = [full]
    if short and short != full:
        out.append(short)
    if len(words) > 1:
        out.append(words[-1])  # «тараса шевченка» -> «шевченка»
    return list(dict.fromkeys(out))


_ORDINAL = re.compile(r"\b(\d+) (?:[аяйеє]|ша|га|тя|та|ма|ий|ше|ге|тє|те|ме|ої|ї|го)\b")


def canon_street(s):
    """Тип і назва без різнобою в написанні, але без жодних скорочень.

    «28-ї бригади» і «28 бригади», «7-а» і «7-ма Пересипська», «Старопорто-
    Франківська» і «Старопортофранківська», «вул. Фонтанська дорога» і
    «Фонтанська дорога» - ті самі вулиці.
    """
    t, name = split_type(re.sub(r"(?<=[^\W\d_]{3})[-‑–](?=[^\W\d_]{3})", "", clean(s)))
    name = _ORDINAL.sub(r"\1", name)
    if t == "вул" and re.search(r"\w (дорога|плато)$", name):
        t = ""
    return f"{t} {name}".strip()


def norm_house(h):
    h = norm_text(h).translate(_LAT2CYR).replace("\\", "/")
    h = re.sub(r"^(буд\.?|будинок|№)[\s,]*", "", h)
    h = re.sub(r"[\s,]+(корп|під'їзд|прим|секц|п\.).*$|\(.*$", "", h)
    h = re.sub(r"[\s\"«»]+", "", h)
    h = re.sub(r"(?<=\d)[-,]?([а-яіїєґ]?),?к\.?(?=\d+$)", r"\1к", h)  # «29,к.1», «12-а,к.1» -> «29к1», «12ак1»
    h = re.sub(r"(?<=\d)[-,](?=[а-яіїєґ](?:$|/))", "", h)  # «12-а», «12, а» -> «12а»
    h = re.sub(r"^(\d+)/([а-яіїєґ])$", r"\1\2", h)  # «61/а» -> «61а»
    return h if re.match(r"^\d", h) else ""


def is_street_type(s):
    return bool(s) and not _TYPE_RE.sub("", norm_text(s)).strip(" .")


_ADDR_NOISE = re.compile(
    r"^\s*\d{5}(?!\d)[\s,]*"                      # поштовий індекс
    r"|[А-ЯІЇЄҐ][\w'’\-]*(?:ська|цька|зька)\s+(?:область|обл\.)[\s,]*"
    r"|[А-ЯІЇЄҐ][\w'’\-]*(?:ський|цький|зький)\s+район[\s,]+"
    r"|[А-ЯІЇЄҐ][\w'’\-]*(?:ська|цька|зька)\s+ТГ[\s,]*")
_CAP = r"[А-ЯІЇЄҐ][\w'’`\-]*"
# Скорочення лише малими літерами: «С.» і «М.» - ініціали у назвах вулиць.
_ADDR_SETTLEMENT = re.compile(
    rf"(?<![\w/.])(?:м\.|місто\s|смт\.?|селище(?:\s+міського\s+типу)?\s|с-ще\.?|[сc]\.|село\s)"
    rf"\s*{_CAP}(?:\s+(?!(?:Вул|Вулиця|Пров|Провулок|Просп|Проспект|Пр|Бул|Бульв|Бульвар|Пл|Площа|Майдан|Шосе|Узвіз|Наб|Набережна)\b){_CAP}){{0,2}}")
_ADDR_HOUSE = re.compile(
    r"[\s,]+(?:(?:буд(?:инок|\.)?|№)[\s,]*)?"
    r"(?P<house>\d+(?:\s*-?\s*[^\W\d_](?![\w'’\-]))?(?:\s*[/\\]\s*\d+(?:\s*-?\s*[^\W\d_](?![\w'’\-]))?|/[^\W\d_](?![\w'’\-]))*)"
    r"(?P<tail>\s*(?:$|[,;(].*$|\s(?:корп|під|прим|секц|літ).*$))", re.IGNORECASE)


def tidy_address(s):
    """Без індексу, області, району й «… ТГ»; «вул..» -> «вул.»."""
    s = _ADDR_NOISE.sub("", strip_phones(clean(s)))
    return re.sub(r"\.{2,}", ".", s).strip(" ,;")


def split_address(text):
    """Адреса одним рядком -> (населений пункт, вулиця, будинок, хвіст).

    «Дніпропетровська область м. Дніпро вул. Прапорна, буд. 23» ->
    («м. Дніпро», «вул. Прапорна», «23», ""). Чого немає - "".
    """
    s, settlement = tidy_address(text), ""
    m = _ADDR_SETTLEMENT.search(s)
    if m:
        settlement = m.group(0).strip()
        # Перед населеним пунктом буває назва закладу, після - адреса.
        s = s[m.end():].strip(" ,") or s[:m.start()].strip(" ,")
    m = _ADDR_HOUSE.search(" " + s)
    if not m:
        return settlement, s, "", ""
    street = (" " + s)[:m.start()].strip(" ,").split(",")[-1].strip()
    return settlement, street, m.group("house").strip(), m.group("tail").strip(" ,;")


def row_settlement(row, cols):
    """Населений пункт з типом, якщо тип в окремому стовпці («село» + «Жуки»)."""
    s = row.get(cols.get("settlement")).strip(" ,")
    kind = row.get(cols.get("settlement_type")).strip('" ').lower().replace("c", "с")
    if not kind or not s:
        return s
    if s.strip('" ').lower().replace("c", "с") == kind:
        return ""  # Миргородський район: у стовпці назви знову «село»
    return s if _SETTLEMENT_RE.match(norm_text(s)) or kind == "місто" else f"{kind} {s}"


_VILLAGE = re.compile(r"^\s*(с\.|c\.|село\s)", re.IGNORECASE)
_PAREN = re.compile(r"\(([^)]*)\)?")


def address_parts(row, cols, city=""):
    """(населений пункт, вулиця з типом, будинок) як у джерелі або ("", "", "")."""
    settlement = row_settlement(row, cols) or city
    street, stype = "", row.get(cols.get("street_type"))
    for name in cols.get("street") or []:
        v = row.get([name])
        if v and is_street_type(v):  # у Луцьку addressThoroughfare - «вулиця»
            stype = stype or v
        elif v:
            street = v
            break
    if street and stype and not street_type(street):
        street = f"{stype} {street}"
    house = row.get(cols.get("house"))
    if not (street and house):
        found, st, h, _ = split_address(row.get(cols.get("address")))
        if st and h:
            street, house, settlement = st, h, found or settlement
    return settlement, street, house


def address_keys(settlement, street, house, area=""):
    """Ключі від точного до загальнішого; тип вулиці - перед назвою, якщо відомий.

    Село ключів не має: у geocode_osm.py є лише міста й селища, і «с. Калинівка»
    не має знайтися в однойменному місті. «Героїв Крут (Герцена)» - дві назви
    однієї вулиці, пробуємо обидві. area - область джерела: Миколаїв є і в
    Миколаївській, і у Львівській, тож назву міста доповнюємо областю.
    """
    s, h = norm_settlement(settlement), norm_house(house)
    if not (s and h) or _VILLAGE.match(clean(settlement)):
        return []
    if area:
        s = f"{s} ({area.lower()})"
    t = street_type(street)
    names = [_PAREN.sub(" ", street)]
    names += [x for x in _PAREN.findall(street) if re.match(rf"\s*[{UPPER}]", x)]
    out = []
    for name in names:
        nt = street_type(name) or t
        prefix = f"{nt} " if nt else ""
        out += [f"{s}|{prefix}{v}|{h}" for v in street_variants(name)]
        # Канонічний запис - після давніших ключів, щоб вони лишалися чинними.
        if street_variants(name):
            out.append(f"{s}|{canon_street(name if street_type(name) else f'{nt} {name}')}|{h}")
    return list(dict.fromkeys(out))


def swap_name(street):
    """«Петлюри Симона» -> «Симона Петлюри» (Київська ОВА пише прізвище першим)."""
    words = street.split()
    return f"{words[1]} {words[0]}" if len(words) == 2 and not split_type(street)[0] else ""


def house_with_block(text, house):
    """«вул. Івана Франка, 40, корп. 1» -> «40к1»: так корпус записано в OSM."""
    m = re.match(r"корп(?:ус|\.)?\s*(\d+|[^\W\d_]\d?)\b", split_address(text)[3], re.IGNORECASE)
    return f"{house}к{m.group(1)}" if m else house


def geocode_row(row, cols, src):
    """Координати за адресою (lon, lat) або None; без GEO нічого не шукаємо."""
    settlement, street, house = address_parts(row, cols, src.get("city", ""))
    if src.get("blocks"):
        house = house_with_block(row.get(cols.get("address")), house)
    area = src.get("area", "")
    keys = address_keys(settlement, street, house, area)
    if src.get("surname_first") and swap_name(street):
        keys = list(dict.fromkeys(keys + address_keys(settlement, swap_name(street), house, area)))
    new_name = (src.get("renamed") or {}).get(re.sub(r"^м\.\s*", "", clean(settlement)))
    if new_name:  # місто перейменували, а в наборі стара назва
        keys += address_keys(new_name, street, house, area)
    for wrong, right in (src.get("street_names") or {}).items():
        if wrong in street:  # у джерелі вулицю записано інакше, ніж в OSM
            keys += address_keys(settlement, street.replace(wrong, right), house, area)
    if not keys:
        return None
    if GEO:
        for k in keys:
            if k in GEO:
                return tuple(GEO[k])
    if UNLOCATED is not None:
        UNLOCATED.append(keys)
    return None


# ---------- нормалізація одного запису ----------

class Row:
    """Доступ до стовпців за списком назв без урахування регістру."""

    def __init__(self, d):
        self.d = {norm_key(k): v for k, v in d.items()}

    def get(self, names):
        if isinstance(names, str):
            names = [names]
        for n in names or []:
            v = clean(self.d.get(norm_key(n)))
            if v:
                return v
        return ""

    def raw(self, names):
        for n in names or []:
            k = norm_key(n)
            if k in self.d and clean(self.d[k]):
                return self.d[k]
        return None


def row_coords(row, cols):
    if "__geom_lon" in row.d and "__geom_lat" in row.d:
        lon, lat = to_float(row.d["__geom_lon"]), to_float(row.d["__geom_lat"])
        p = fix_coords(lat, lon)
        if p:
            return p
    lat, lon = to_float(row.raw(cols.get("lat"))), to_float(row.raw(cols.get("lon")))
    if lat is None or lon is None:
        pair = row.get(cols.get("latlon"))
        if pair:
            lat, lon = split_pair(pair)
    return fix_coords(lat, lon)


def one_line_address(text, city=""):
    """Адреса одним рядком у звичному порядку: вулиця, будинок, місто."""
    s = tidy_address(text)
    settlement, street, house, tail = split_address(s)
    if street and house and not tail:
        place = re.sub(r"^м\.\s*|^місто\s+", "", settlement)
        return ", ".join(x for x in (street, house, place or city) if x)
    known = settlement or city.lower() in s.lower() or not street_type(s)
    return s if known or not s else f"{s}, {city}"


def street_address(row, cols, city="", tidy=False):
    full = strip_phones(row.get(cols.get("address")))
    if tidy and full:
        full = one_line_address(full, "" if row.get(cols.get("settlement")) else city)
    street = row.get(cols.get("street"))
    stype = row.get(cols.get("street_type"))
    if street and stype and stype.lower() not in street.lower():
        if stype.lower() in ("вулиця", "вул", "вул."):
            stype = "вул."
        street = f"{stype} {street}"
    house = row.get(cols.get("house"))
    if tidy:
        house = re.sub(r"^буд[.,\s]*", "", house)
    bld = row.get(cols.get("building"))
    if bld:
        house = f"{house}, корп. {bld}" if house else f"корп. {bld}"
    parts = [full] if full and not street else [p for p in (street, house) if p]
    s = ", ".join(parts)
    settlement = row_settlement(row, cols)
    if tidy:
        settlement = re.sub(r"^м\.\s*", "", settlement)
    if settlement and settlement != city and settlement.lower() not in s.lower():
        s = f"{s}, {settlement}" if s else settlement
    return s


EDU = re.compile(r"освітнього\s+процесу", re.IGNORECASE)


def hours_and_notes(text):
    """Текст про режим роботи -> (години, примітка)."""
    s = strip_phones(clean(text))
    if not s:
        return "", ""
    if EDU.search(s):
        return "", "лише для учасників освітнього процесу"
    if re.fullmatch(r"(цілодобов\w*|24/7|24\s*год\w*)\W*", s, re.IGNORECASE):
        return "цілодобово", ""
    if looks_like_person(s):
        return "", ""
    return s, ""


def normalize(rec, src):
    """Один запис джерела -> рядок items або None."""
    cols = src["_columns"]
    row = Row(rec)
    act = src.get("active")
    if act and clean(row.d.get(norm_key(act["column"]))) in act["drop"]:
        return None
    folders = src.get("folders")
    folder_kind, city = None, src.get("city", "")
    if folders is not None:
        folder_kind = folders.get(row.get("kml_folder"))
        if not folder_kind:
            return None
        if isinstance(folder_kind, dict):  # папка одного міста: в адресах його немає
            folder_kind, city = folder_kind["kind"], folder_kind["city"]
    places = src.get("settlement_map")
    if places and not row_settlement(row, cols):
        # «Гадяцька … громада», «місто» без назви -> Гадяч.
        key = row.get(cols.get("community")).split(" ")[0] + "|" + row.get(cols.get("settlement_type"))
        if key in places:
            row.d[norm_key(cols["settlement"][0])] = places[key]
    for col, bad in (src.get("drop") or {}).items():
        if re.search(bad, row.get([col]), re.IGNORECASE):
            return None
    p = row_coords(row, cols)
    if p and any([p[1], p[0]] == [lat, lon] and place in f"{row.get(cols.get('address'))} {row.get(cols.get('settlement'))}"
                 for lat, lon, place in src.get("bad_points", ())):
        p = None  # точка не у своєму селі (перевірено за OSM): шукаємо за адресою
    geo = False
    if not p:
        p = geocode_row(row, cols, src)
        if not p:
            return None
        geo = True
    lon, lat = p
    if src.get("area") and not in_area(lon, lat, src["area"]):
        REJECTED.append((src["id"], lon, lat, row.get(cols.get("address")) or row.get(cols.get("street"))))
        return None
    cat = src["category"]
    raw_type = row.get(cols.get("type"))
    kind = normalize_kind(raw_type, folder_kind or src.get("default_kind", "Укриття"))
    notes = []
    if cat == "shelter" and kind in ("Пункт незламності", "Пункт обігріву"):
        # Укриття, де також працює пункт: тип споруди з решти тексту.
        notes.append(kind.lower())
        rest = re.sub(r"пункт\w*\s+(незламн|обігр)\w*|дснс", "", raw_type, flags=re.IGNORECASE)
        kind = normalize_kind(rest, src.get("default_kind", "Укриття"))
    if cat == "resilience":
        rt = raw_type.lower()
        if "опорн" in rt:
            notes.append("опорний пункт")
        if "дснс" in rt:
            notes.append("ДСНС")
    sub = row.get(cols.get("subtype"))
    if sub:
        if re.search(r"пандус", sub, re.IGNORECASE):
            notes.append("доступно на візку")
        sub = re.sub(r"\s*\bз пандусом\b|\s+ОЗ\b", "", sub).strip()
        if normalize_kind(sub, "") == "Станція метро":
            kind = "Станція метро"
        elif sub and sub.lower() not in raw_type.lower() and sub.lower() != kind.lower():
            notes.insert(0, sub[:1].lower() + sub[1:])
    name = strip_phones(row.get(cols.get("name")))
    if name and src.get("skip_names") and re.search(src["skip_names"], name, re.IGNORECASE):
        name = ""
    if name and cat == "shelter" and normalize_kind(name, "") and "Пункт" not in normalize_kind(name, ""):
        kind, name = normalize_kind(name, ""), ""  # у полі назви - тип укриття
    if name and (name.lower() in src.get("generic_names", []) or looks_like_person(name)):
        if name.lower() in src.get("generic_names", []) and name.lower() != "житловий будинок":
            notes.insert(0, name.lower())
        name = ""
    cap = row.get(cols.get("capacity"))
    capn = to_float(cap)
    if capn and capn > 0:
        notes.append(f"місткість {int(capn)}")
    hours, h_note = hours_and_notes(row.get(cols.get("hours")))
    if is_yes(row.get(cols.get("allday"))):
        notes.append("цілодобово")
        if hours == "цілодобово":
            hours = ""
    if h_note:
        notes.append(h_note)
    remark = row.get(cols.get("remark"))
    if remark:
        _, r_note = hours_and_notes(remark)
        if r_note and r_note not in notes:
            notes.append(r_note)
    status = row.get(cols.get("status"))
    if status and "готов" in status.lower():
        notes.append(status.lower())
    ent = row.get(cols.get("entrance"))
    if ent:
        notes.append(f"під'їзди {ent}")
    if is_yes(row.get(cols.get("access"))) and "доступно на візку" not in notes:
        notes.append("доступно на візку")
    if is_yes(row.get(cols.get("generator"))):
        notes.append("є генератор")
    for col, label in (src.get("flags") or {}).items():
        if is_yes(row.get([col])):
            notes.append(label)
    org = org_name(row.get(cols.get("org")))
    if org and org != name:
        notes.append(org)
    extra = (src.get("folder_notes") or {}).get(row.get("kml_folder"))
    if extra and extra not in notes:
        notes.append(extra)
    surveyed = re.fullmatch(r"\d\d\.(\d\d\.\d{4})", row.get(cols.get("surveyed")))
    if surveyed:
        notes.append(f"обстежено {surveyed.group(1)}")
    if src.get("as_of"):
        notes.append(f"дані на {src['as_of']}")
    if geo:
        notes.append(GEO_NOTE)
    return [lon, lat, cat, name, kind, street_address(row, cols, city, bool(src.get("tidy"))),
            hours, "", "; ".join(notes)]


# Точки поза областю свого джерела: (джерело, lon, lat, адреса). Для логу.
REJECTED = []
_AREAS = None


def in_area(lon, lat, name):
    """Чи лежить точка в області (спрощені межі з OSM, official/oblasts.json)."""
    global _AREAS
    if _AREAS is None:
        with open(os.path.join(OFFICIAL_DIR, "oblasts.json"), encoding="utf-8") as fh:
            _AREAS = json.load(fh)["areas"]
    inside = False
    for ring in _AREAS[name]:  # парна кількість перетинів: зовні або в отворі
        x1, y1 = ring[-1]
        for x2, y2 in ring:
            if (y1 > lat) != (y2 > lat) and lon < (x2 - x1) * (lat - y1) / (y2 - y1) + x1:
                inside = not inside
            x1, y1 = x2, y2
    return inside


def normalize_records(records, src):
    out = []
    for rec in records:
        if not isinstance(rec, dict):
            continue
        it = normalize(rec, src)
        if it:
            out.append(it)
    return out


def dedupe(items):
    seen = set()
    out = []
    for it in items:
        key = (it[0], it[1], re.sub(r"\W+", "", it[5].lower()))
        if key in seen:
            continue
        seen.add(key)
        out.append(it)
    return out


# Обласні переліки повторюють набори громад. Той самий будинок у різних наборах
# має трохи різні точки, тож адресу порівнюємо в межах кілометра.
SAME_ADDRESS_M = 1000.0
SAME_KIND_M = 30.0


def meters(a, b):
    x = math.radians(b[0] - a[0]) * math.cos(math.radians((a[1] + b[1]) / 2))
    return 6371000.0 * math.hypot(x, math.radians(b[1] - a[1]))


class Known:
    """Уже зібрані укриття в сітці 0.02°, щоб швидко шукати повтори."""

    def __init__(self, items):
        self.cells = {}
        for it in items:
            if it[2] == "shelter":
                self.cells.setdefault(self.cell(it), []).append((it, self.address(it)))

    @staticmethod
    def cell(it):
        return int(it[0] / 0.02), int(it[1] / 0.02)

    @staticmethod
    def address(it):
        _, street, house, _ = split_address(it[5])
        names = [_PAREN.sub(" ", street), *_PAREN.findall(street)]
        return street_type(street), {v for n in names for v in street_variants(n)}, norm_house(house)

    def has(self, it):
        t, names, house = self.address(it)
        cx, cy = self.cell(it)
        for cell in [(cx + dx, cy + dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1)]:
            for old, (ot, onames, ohouse) in self.cells.get(cell, ()):
                d = meters(it, old)
                if d <= SAME_KIND_M and old[4] == it[4]:
                    return True
                if (d <= SAME_ADDRESS_M and house and house == ohouse and names & onames
                        and (not t or not ot or t == ot)):
                    return True
        return False


# Стільки різних вулиць в одній точці вже не збіг: громада вписала всім адресам
# координати центру міста (так було з 26 укриттями Білгорода-Дністровського).
PLACEHOLDER_STREETS = 4
CENTER_NOTE = "на карті показано центр міста, шукайте за адресою"
_ITEM_ADDR = re.compile(r"^(?P<street>[^,]+)(?:,\s*(?P<house>\d[^,]*))?(?:,.*)?,\s*(?P<set>[^,\d]+)$")


def fix_placeholders(items):
    """Записи з однаковою точкою-заглушкою. Повертає (items, знайдено, прибрано).

    Місце шукаємо за адресою в GEO. Не знайшли: укриття прибираємо, бо
    «Найближче укриття» повело б людину під час тривоги не туди; пункт
    незламності лишаємо з приміткою, що точка приблизна.
    """
    groups = {}
    for it in items:
        m = _ITEM_ADDR.match(it[5])
        if m:
            groups.setdefault((it[0], it[1], it[9]), []).append((it, m))
    bad = {}
    for g in groups.values():
        streets = {(norm_settlement(m["set"]), norm_text(m["street"])) for _, m in g}
        if len(streets) >= PLACEHOLDER_STREETS:
            bad.update((id(it), m) for it, m in g)
    out, found, dropped = [], 0, 0
    for it in items:
        m = bad.get(id(it))
        if m is None:
            out.append(it)
            continue
        keys = address_keys(m["set"], m["street"], m["house"] or "")
        p = next((GEO[k] for k in keys if GEO and k in GEO), None)
        if p:
            note, found = GEO_NOTE, found + 1
        elif it[2] == "shelter":
            dropped += 1
            if UNLOCATED is not None and keys:
                UNLOCATED.append(keys)
            continue
        else:
            note = CENTER_NOTE
        lon, lat = p or it[:2]
        notes = it[8] if note in it[8] else "; ".join(x for x in (it[8], note) if x)
        out.append([lon, lat, *it[2:8], notes, it[9]])
    return out, found, dropped


KEEP_SHARE = 0.9


def keep_lost(items, sources, old, replaced=()):
    """Джерело, що втратило понад 10 % укриттів, лишаємо з попереднього файлу.

    Записи, які нова збірка вже має в іншому джерелі (та сама точка й адреса),
    втратою не вважаємо. replaced - джерела, які ми самі замінили іншими.
    Повертає (items, sources, [(id, було, стало)]).
    """
    def shelters(rows):
        out = {}
        for it in rows:
            if it[2] == "shelter":
                out.setdefault(it[9], []).append(it)
        return out

    now, places, kept = shelters(items), {}, []
    for it in items:
        places.setdefault((it[0], it[1], norm_text(it[5])), set()).add(it[9])
    for sid, was in sorted(shelters(old["items"]).items()):
        rest = [it for it in was if not places.get((it[0], it[1], norm_text(it[5])), set()) - {sid}]
        if sid in replaced:
            continue
        have = len(now.get(sid, ()))
        if have >= KEEP_SHARE * len(rest):
            continue
        kept.append((sid, len(rest), have))
        items = [it for it in items if not (it[9] == sid and it[2] == "shelter")] + rest
        if not any(s["id"] == sid for s in sources):
            sources = sources + [s for s in old["sources"] if s["id"] == sid]
    return items, sorted(sources, key=lambda s: s["id"]), kept


def replace_source(old, sid, sources, items):
    """Попередній файл, у якому записи одного джерела замінено новими."""
    items = [it for it in old["items"] if it[9] != sid] + items
    sources = [s for s in old["sources"] if s["id"] != sid] + sources
    return sorted(sources, key=lambda s: s["id"]), sort_items(items)


def sort_items(items):
    items.sort(key=lambda x: (CATEGORY_ORDER.index(x[2]), x[1], x[0], x[5], x[3], x[9]))
    return items


# ---------- мережа ----------

class Fetcher:
    def __init__(self, cache=None):
        self.cache = cache
        if cache:
            os.makedirs(cache, exist_ok=True)

    def get(self, url):
        path = None
        if self.cache:
            path = os.path.join(self.cache, hashlib.sha1(url.encode()).hexdigest())
            if os.path.exists(path):
                with open(path, "rb") as fh:
                    return fh.read()
        err = None
        for attempt in range(RETRIES):
            try:
                req = urllib.request.Request(url, headers={"User-Agent": UA})
                with urllib.request.urlopen(req, timeout=TIMEOUT) as r:
                    data = r.read(MAX_BYTES + 1)
                if len(data) > MAX_BYTES:
                    raise IOError("файл завеликий")
                if path:
                    with open(path, "wb") as fh:
                        fh.write(data)
                return data
            except urllib.error.HTTPError as e:
                err = e
                if e.code in (400, 401, 403, 404, 410):
                    break  # повтор не допоможе
            except Exception as e:  # noqa: BLE001 - мережа ламається по-різному
                err = e
            time.sleep(2 * (attempt + 1))
        raise IOError(f"{type(err).__name__}: {err}")

    def json(self, url, **params):
        if params:
            url = url + ("&" if "?" in url else "?") + urllib.parse.urlencode(params)
        return json.loads(decode(self.get(url)))


# ---------- джерела ----------

def license_id(raw, allowed):
    return allowed.get(str(raw or "").strip().lower())


def fetch_arcgis(f, src, log):
    rows, offset, page = [], 0, 2000
    while True:
        doc = f.json(src["url"], where="1=1", outFields="*", returnGeometry="true",
                     outSR="4326", orderByFields="objectid", resultOffset=offset,
                     resultRecordCount=page, f="geojson")
        if "error" in doc:
            raise IOError(f"ArcGIS: {doc['error']}")
        got = geojson_rows(doc)
        rows += got
        if len(got) < page:
            return rows
        offset += page


RES_FORMATS = ("csv", "json", "geojson", "xlsx", "xls(x)", "excel (.xlsx)", "xls", "сsv")


def resource_ok(r, formats=()):
    fmt = (r.get("format") or "").strip().lower().lstrip(".")
    url = (r.get("url") or "").lower()
    if any(fmt == x or url.endswith("." + x) for x in formats):
        return True
    return fmt in RES_FORMATS or url.endswith((".csv", ".json", ".geojson", ".xlsx"))


def newest_first(resources):
    def stamp(r):
        return r.get("last_modified") or r.get("metadata_modified") or r.get("created") or ""
    order = list(enumerate(resources))
    order.sort(key=lambda p: (stamp(p[1]), p[0]), reverse=True)
    return [r for _, r in order]


def package_items(f, pkg, src, log, skip_hosts=()):
    """Найновіший ресурс пакета, у якому знайшлися координати."""
    for r in newest_first([r for r in pkg.get("resources") or []
                            if resource_ok(r, src.get("formats") or ())]):
        url = (r.get("url") or "").strip()
        host = urllib.parse.urlparse(url).hostname or ""
        if not url or host in skip_hosts:
            continue
        if re.search(r"schema|structure|структур", (r.get("name") or "") + url, re.IGNORECASE):
            continue
        try:
            recs = parse_file(f.get(url), r.get("format") or "", url)
        except SkipFile as e:
            log(f"    {url}: {e}")
            continue
        except Exception as e:  # noqa: BLE001
            log(f"    {url}: пропущено ({e})")
            continue
        items = normalize_records(recs, src)
        if items:
            return items, url
    return [], None


def ckan_search(f, src, allowed, log):
    """Пошук пакетів у CKAN -> [(пакет, items)], кожен пакет окремо."""
    pkgs, ids = [], set()
    pat = re.compile(src.get("title_pattern") or ".", re.IGNORECASE)
    lic_ok = {x.lower() for x in src.get("licenses") or []}
    for q in src["queries"]:
        start = 0
        while True:
            res = f.json(src["url"], q=q, rows=1000, start=start)["result"]
            for p in res["results"]:
                if p["id"] in ids:
                    continue
                ids.add(p["id"])
                pkgs.append(p)
            start += len(res["results"])
            if not res["results"] or start >= res["count"]:
                break
    out = []
    skip_hosts = set(src.get("skip_hosts") or [])
    skip_pk = set(src.get("skip_packages") or [])
    for p in sorted(pkgs, key=lambda p: p["name"]):
        if p["name"] in skip_pk or p["id"] in skip_pk or not pat.search(p.get("title") or ""):
            continue
        lic = (p.get("license_id") or "").lower()
        if lic not in lic_ok or not license_id(lic, allowed):
            continue
        res = [r for r in p.get("resources") or [] if resource_ok(r)]
        hosts = {urllib.parse.urlparse(r.get("url") or "").hostname for r in res}
        if res and hosts <= skip_hosts:
            continue
        items, url = package_items(f, p, src, log, skip_hosts)
        if items:
            out.append((p, items, url))
    return out


def run_source(f, src, allowed, log):
    """-> список (опис джерела для виходу, items)."""
    kind = src["kind"]
    base = {k: src[k] for k in ("id", "title", "publisher")}
    base["url"] = src.get("page") or src["url"]
    base["license"] = src["license"]
    if kind == "arcgis":
        return [(base, normalize_records(fetch_arcgis(f, src, log), src))]
    if src.get("file"):
        # Таблиця лежить у репозиторії поруч із sources.json (Одеса: сайт з
        # переліком пускає лише через перевірку браузера).
        with open(os.path.join(OFFICIAL_DIR, src["file"]), "rb") as fh:
            return [(base, normalize_records(parse_file(fh.read(), "", src["file"]), src))]
    if kind == "file":
        # Полтавська ОВА: перелік розкладено по сторінках районів.
        recs = [r for u in src.get("urls") or [src["url"]] for r in parse_file(f.get(u), "", u)]
        return [(base, normalize_records(recs, src))]
    if kind == "ckan-package":
        pkg = f.json(src["url"])["result"]
        lic = license_id(pkg.get("license_id"), allowed)
        if not lic:
            raise IOError(f"ліцензія пакета {pkg.get('license_id')!r} не з дозволених")
        base["license"] = lic
        items, _ = package_items(f, pkg, src, log)
        return [(base, items)]
    if kind == "ckan-search":
        out = []
        for p, items, url in ckan_search(f, src, allowed, log):
            org = (p.get("organization") or {}).get("title") or src["publisher"]
            out.append(({
                "id": f"{src['id']}:{p['name']}",
                "title": clean(p.get("title")),
                "publisher": clean(org),
                "url": src["page_base"] + p["name"],
                "license": license_id(p.get("license_id"), allowed),
            }, items))
        return out
    raise ValueError(f"невідомий kind {kind!r}")


def prepare(cfg):
    for src in cfg["sources"]:
        cols = src.get("columns", "standard")
        src["_columns"] = cfg["standard_columns"] if cols == "standard" else cols
    return cfg


def build(cfg, fetcher, log=print):
    allowed = {k.lower(): v for k, v in cfg["licenses_allowed"].items()}
    prepare(cfg)
    REJECTED.clear()
    sources, items, report = [], [], []
    for src in cfg["sources"]:
        log(f"{src['id']}: {src['title']}")
        try:
            parts = run_source(fetcher, src, allowed, log)
        except Exception as e:  # noqa: BLE001 - джерело падає, збірка ні
            log(f"  ПРОПУЩЕНО: {type(e).__name__}: {e}")
            report.append((src["id"], None))
            continue
        n = 0
        if src.get("skip_known"):
            known = Known(items)
            fresh = [(meta, [it for it in its if not known.has(it)]) for meta, its in parts]
            again = sum(len(its) for _, its in parts) - sum(len(its) for _, its in fresh)
            parts = fresh
            log(f"  уже є в інших наборах: {again}")
        for meta, its in parts:
            if not its:
                continue
            sources.append(meta)
            for it in its:
                items.append(it + [meta["id"]])
            n += len(its)
        log(f"  записів з координатами: {n}" + (f" (пакетів: {len(parts)})" if len(parts) > 1 else ""))
        report.append((src["id"], n))
    before = len(items)
    items = dedupe(items)
    unique = len(items)
    items, found, dropped = fix_placeholders(items)
    if found or dropped:
        log(f"точки-заглушки: {found} знайдено за адресою, {dropped} укриттів прибрано")
    for sid, lon, lat, addr in REJECTED:
        log(f"поза областю, відкинуто: {sid} {lat},{lon} {addr}")
    used = {it[9] for it in items}
    sources = sorted([s for s in sources if s["id"] in used], key=lambda s: s["id"])
    return sources, sort_items(items), report, before - unique


def opt(args, name):
    if name not in args:
        return None
    i = args.index(name)
    v = args[i + 1]
    del args[i:i + 2]
    return v


def main(argv):
    global GEO, UNLOCATED
    args = argv[1:]
    cache = opt(args, "--cache")
    unlocated = opt(args, "--unlocated")
    geocode = opt(args, "--geocode")
    keep_from = opt(args, "--keep-from")
    only = opt(args, "--only")
    if geocode:
        with open(geocode, encoding="utf-8") as fh:
            GEO = json.load(fh)["addresses"]
    if unlocated:
        UNLOCATED = []
    snapshot = "--fix-snapshot" in args
    if snapshot:
        args.remove("--fix-snapshot")
    if snapshot and len(args) == 1:
        with open(args[0], encoding="utf-8") as fh:
            doc = json.load(fh)
        doc["items"], found, dropped = fix_placeholders(doc["items"])
        used = {it[9] for it in doc["items"]}
        doc["sources"] = [s for s in doc["sources"] if s["id"] in used]
        sort_items(doc["items"])
        with open(args[0], "w", encoding="utf-8", newline="\n") as fh:
            json.dump(doc, fh, ensure_ascii=False, separators=(",", ":"))
            fh.write("\n")
        if unlocated:
            with open(unlocated, "w", encoding="utf-8", newline="\n") as fh:
                json.dump(sorted({tuple(k) for k in UNLOCATED}), fh, ensure_ascii=False, indent=0)
        print(f"{args[0]}: {found} знайдено за адресою, {dropped} укриттів прибрано, усього {len(doc['items'])}")
        return 0
    if len(args) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    with open(args[0], encoding="utf-8") as fh:
        cfg = json.load(fh)
    if only:
        cfg["sources"] = [s for s in cfg["sources"] if s["id"] == only]
    sources, items, report, dupes = build(cfg, Fetcher(cache))
    if only:
        with open(args[1], encoding="utf-8") as fh:
            sources, items = replace_source(json.load(fh), only, sources, items)
    if keep_from:
        replaced = {f"{s['id']}:{p}" for s in cfg["sources"] for p in s.get("skip_packages", ())}
        with open(keep_from, encoding="utf-8") as fh:
            items, sources, kept = keep_lost(items, sources, json.load(fh), replaced)
        sort_items(items)
        for sid, was, now in kept:
            print(f"лишаємо попередні записи: {sid} (було {was}, стало {now})")
    doc = {"v": 1, "generated": datetime.date.today().isoformat(),
           "sources": sources, "items": items}
    with open(args[1], "w", encoding="utf-8", newline="\n") as fh:
        json.dump(doc, fh, ensure_ascii=False, separators=(",", ":"))
        fh.write("\n")
    per = {}
    for it in items:
        sid = it[9].split(":")[0]
        per[sid] = per.get(sid, 0) + 1
    lines = [f"{sid}: {per.get(sid, 0)}" + (" (джерело недоступне)" if n is None else "")
             for sid, n in report]
    print(f"\n{args[1]}: усього {len(items)} (дублів прибрано {dupes})")
    for ln in lines:
        print("  " + ln)
    if unlocated:
        with open(unlocated, "w", encoding="utf-8", newline="\n") as fh:
            json.dump(sorted({tuple(k) for k in UNLOCATED}), fh, ensure_ascii=False, indent=0)
        print(f"  адрес без координат: {len(UNLOCATED)} -> {unlocated}")
    geo_n = sum(1 for it in items if GEO_NOTE in it[8])
    if geo_n:
        print(f"  з них за адресою з OSM: {geo_n}")
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as fh:
            fh.write(f"- офіційні укриття: {len(items)} ({', '.join(lines)})\n")
    return 0 if items else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
