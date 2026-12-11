#!/usr/bin/env python3
"""Сторінка /ukryttia-poruch: найближчі укриття й пункти незламності.

Дані беремо з tools/maps/official/pois-official.json (ті самі, що й у
картах застосунку, див. tools/maps/official/README.md). Скрипт пише:
- site/ukryttia-poruch.html: сторінку з поясненням, покриттям і атрибуцією
  кожного джерела (CC BY 4.0 цього вимагає);
- site/data/ukryttia.json: стислий список точок для пошуку в браузері.

Геолокація лишається в браузері: сторінка завантажує весь список і
рахує відстань сама, координати нікуди не надсилає.

Окремо не запускається: його викликає tools/site/build_seo.py.
"""
import collections
import html
import json
import pathlib

from footer import doc_header, footer

ROOT = pathlib.Path(__file__).resolve().parents[2]
BASE = "https://uautonomy.app"
DATA = ROOT / "tools/maps/official/pois-official.json"

MONTHS = ["січня", "лютого", "березня", "квітня", "травня", "червня", "липня",
          "серпня", "вересня", "жовтня", "листопада", "грудня"]


def e(s: str) -> str:
    return html.escape(s, quote=False)


def a(s: str) -> str:
    return html.escape(s, quote=True)


def human_date(iso: str) -> str:
    y, m, d = iso.split("-")
    return f"{int(d)} {MONTHS[int(m) - 1]} {y}"


def compact(d) -> str:
    """[lat, lon, kind, назва, адреса, години, примітка, джерело] без порожніх хвостів."""
    src_ids = [s["id"] for s in d["sources"]]
    kinds = sorted({i[4] for i in d["items"]})
    items = []
    for lon, lat, _cat, name, kind, addr, hours, _phone, note, src in d["items"]:
        items.append([round(lat, 5), round(lon, 5), kinds.index(kind), name, addr, hours, note,
                      src_ids.index(src)])
    out = {"generated": d["generated"], "kinds": kinds,
           "sources": [s["publisher"] for s in d["sources"]], "items": items}
    return json.dumps(out, ensure_ascii=False, separators=(",", ":")) + "\n"


def page(d) -> str:
    srcs = {s["id"]: s for s in d["sources"]}
    by_pub = collections.Counter(srcs[i[9]]["publisher"] for i in d["items"])
    kinds = collections.Counter(i[4] for i in d["items"])
    shelters = sum(1 for i in d["items"] if i[2] == "shelter")
    points = len(d["items"]) - shelters
    date = human_date(d["generated"])
    url = f"{BASE}/ukryttia-poruch"
    desc = ("Найближчі укриття, пункти незламності й обігріву за відкритими даними громад: "
            "Київ, Львів, Дніпро, Чернівецька область та інші. Геолокація не покидає браузер.")
    ld = {"@context": "https://schema.org", "@type": "WebApplication",
          "name": "Укриття й пункти незламності поруч", "url": url, "inLanguage": "uk",
          "applicationCategory": "UtilitiesApplication", "operatingSystem": "Будь-який браузер",
          "isAccessibleForFree": True, "offers": {"@type": "Offer", "price": "0", "priceCurrency": "UAH"},
          "description": desc, "publisher": {"@id": f"{BASE}/#org"}}
    ld_s = json.dumps(ld, ensure_ascii=False, indent=1).replace("</", "<\\/")
    top = "\n".join(f"  <li>{e(p)}: {n}</li>" for p, n in by_pub.most_common(8))
    kinds_li = "\n".join(f"  <li>{e(k)}: {n}</li>" for k, n in kinds.most_common())
    attrib = "; ".join(
        f'<a href="{a(s["url"])}">{e(s["publisher"])}</a>' for s in
        sorted(d["sources"], key=lambda s: (-by_pub[s["publisher"]], s["publisher"])))
    return f"""<!doctype html>
<html lang="uk">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>Укриття й пункти незламності поруч · Автономія</title>
<meta name="description" content="{a(desc)}">
<link rel="canonical" href="{url}">
<meta property="og:title" content="Укриття й пункти незламності поруч">
<meta property="og:description" content="{a(desc)}">
<meta property="og:url" content="{url}">
<meta property="og:type" content="website">
<meta property="og:locale" content="uk_UA">
<meta property="og:image" content="https://uautonomy.app/og.png">
<meta property="og:site_name" content="Автономія">
<meta name="theme-color" content="#1F4FD1">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<link rel="stylesheet" href="/style.css">
<script src="/ga.js"></script>
<script type="application/ld+json">
{ld_s}
</script>
</head>
<body>
<!-- Згенеровано tools/site/build_seo.py з tools/maps/official/pois-official.json. Не правте вручну. -->
<a class="skip" href="#main">До змісту</a>
{doc_header("/ukryttia-poruch")}
<main id="main" class="wrap doc">
<h1>Укриття й пункти незламності поруч</h1>
<p class="lead-doc">Натисніть кнопку, дозвольте браузеру визначити місце, і побачите найближчі укриття, пункти незламності й обігріву з відкритих даних громад. Або введіть місто й вулицю. Ні координати, ні адреса не покидають браузер: список завантажується повністю, а шукає й рахує відстань сама сторінка. Знайдене показуємо й на карті OpenStreetMap: її плитки сторінка вантажить лише після пошуку.</p>

<div class="near">
  <p class="cta-links"><button type="button" class="dl primary" id="find">Знайти найближчі</button></p>
  <div class="near-search" role="search">
    <label for="near-q">Або знайдіть за адресою</label>
    <div class="near-q-row">
      <input id="near-q" type="search" placeholder="Наприклад: Львів, Городоцька" autocomplete="off" enterkeyhint="search">
      <button type="button" class="dl ghost" id="near-go">Шукати</button>
    </div>
  </div>
  <fieldset class="near-filter">
    <legend>Що шукати</legend>
    <label><input type="radio" name="cat" value="all" checked> Усе</label>
    <label><input type="radio" name="cat" value="shelter"> Укриття</label>
    <label><input type="radio" name="cat" value="resilience"> Пункти незламності й обігріву</label>
  </fieldset>
  <p id="near-status" role="status" class="calc-hint"></p>
  <div id="near-map" class="near-map" hidden></div>
  <ol id="near-list" class="near-list"></ol>
</div>

<div class="warn">
  <p><strong>Увага.</strong> Це дані громад станом на {date}. Укриття може бути зачинене, перейменоване чи вже не діяти, а пункт незламності працює лише під час відключень. Розвідайте найближче укриття заздалегідь, поки немає тривоги. Під час обстрілу не біжіть далеко: <a href="/kartky/pravylo-dvokh-stin">правило двох стін</a> краще, ніж шлях вулицею. У небезпеці телефонуйте 112.</p>
</div>

<div class="cta">
  <p><strong>Ці самі дані ми додаємо в офлайн-карти застосунку «Автономія».</strong> Карту області можна завантажити заздалегідь, і вона працюватиме без інтернету та світла. Безкоштовно, без реклами.</p>
  <p class="cta-links"><a class="dl primary" href="/android">Завантажити для Android</a> <a class="dl ghost" href="/store">Для Windows</a></p>
</div>

<h2>Що є в даних</h2>
<p>Усього {len(d["items"])} точок: {shelters} укриттів і {points} пунктів незламності та обігріву від {len(by_pub)} розпорядників.</p>
<ul>
{kinds_li}
</ul>
<p>Найповніші дані у Києві, Львові й Дніпрі. Решта країни латками: громади публікують набори за постановою КМУ №835, але близько половини не заповнюють координат. Харків і Одеса машиночитаних наборів не публікують. Якщо поруч з вами нічого не знайшлося, це не означає, що укриттів немає: питайте в місцевій раді або дивіться сайт і соцмережі своєї громади.</p>
<p>Найбільше точок:</p>
<ul>
{top}
</ul>

<h2>Як ми збираємо дані</h2>
<p>Беремо лише відкриті набори з ліцензією, що дозволяє поширення: зараз усі вони під CC BY 4.0. Записи з плутаними широтою й довготою виправляємо, точки поза Україною й порожні відкидаємо. Імен і телефонів відповідальних осіб не беремо. Скрипт і повний опис джерел відкриті: <a href="https://github.com/louraider/UAutonomy/tree/main/tools/maps/official">tools/maps/official</a>.</p>
<p>Помітили закрите укриття чи помилку в адресі? Найшвидше її виправить розпорядник даних, тобто ваша міська, селищна чи сільська рада. Нам теж можна написати в <a href="https://t.me/uatonomy">Telegram-канал</a>.</p>

<h2>Джерела</h2>
<p class="note">Ліцензія <a href="https://creativecommons.org/licenses/by/4.0/deed.uk">CC BY 4.0</a>. Ми скоротили набори до потрібних полів і виправили очевидні помилки координат.</p>
<details class="sources">
<summary>Усі {len(by_pub)} розпорядників даних</summary>
<p class="note">{attrib}.</p>
</details>
</main>
{footer()}
<script src="/ukryttia-poruch.js"></script>
</body>
</html>
"""


def build():
    """Повертає {шлях файлу: вміст} і список (адреса, файл) для sitemap."""
    d = json.loads(DATA.read_text(encoding="utf-8"))
    files = {ROOT / "site/ukryttia-poruch.html": page(d),
             ROOT / "site/data/ukryttia.json": compact(d)}
    return files, [("/ukryttia-poruch", "ukryttia-poruch.html")]
