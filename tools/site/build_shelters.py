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

from footer import doc_header, footer, head_lang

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
            "Київ, Львів, Дніпро, Одеса, Вінниця, Черкаси та інші. Геолокація не покидає браузер.")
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
{head_lang("/ukryttia-poruch")}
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
<p class="lead-doc">Понад {len(d["items"]) // 1000} 000 адрес з відкритих даних громад. Пошук іде просто у вашому браузері, ваше місце ми не отримуємо.</p>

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

<p class="near-note">Ні координати, ні адреса не покидають браузер: список завантажується повністю, а шукає й рахує відстань сама сторінка. Знайдене показуємо й на карті OpenStreetMap: її плитки сторінка вантажить лише після пошуку.</p>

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
<p>Найповніші дані у Києві, Львові й Дніпрі, у Хмельницькій і Черкаській областях. В інших місцях громади часто публікують укриття без координат, і ми додаємо лише ті адреси, які вдалося точно знайти на карті. Для Харкова, Запоріжжя, Херсона, Сум і Чернігова відкритих даних, які можна додати, ми не знайшли. Якщо поруч з вами нічого немає, подивіться <a href="https://shelters.dsns.gov.ua/" rel="noopener">мапу укриттів ДСНС</a> або запитайте в місцевій раді.</p>
<p>Найбільше точок:</p>
<ul>
{top}
</ul>

<h2>Як ми збираємо дані</h2>
<p>Беремо лише набори й переліки громад та обласних адміністрацій, які дозволено поширювати: майже всі вони під CC BY 4.0, а перелік Одеси взято з розпорядження міської військової адміністрації. Якщо в переліку є тільки адреса, шукаємо точний збіг в OpenStreetMap, а решту пропускаємо. Записи з плутаними широтою й довготою виправляємо, точки поза Україною й порожні відкидаємо. Імен і телефонів відповідальних осіб не беремо. Скрипт і повний опис джерел відкриті: <a href="https://github.com/louraider/UAutonomy/tree/main/tools/maps/official">tools/maps/official</a>.</p>
<p>Помітили закрите укриття чи помилку в адресі? Найшвидше її виправить розпорядник даних, тобто ваша міська, селищна чи сільська рада. Нам теж можна написати в <a href="https://t.me/uatonomy">Telegram-канал</a>.</p>

<h2>Джерела</h2>
<p class="note">Ліцензія <a href="https://creativecommons.org/licenses/by/4.0/deed.uk">CC BY 4.0</a>, крім Одеси: її перелік є офіційним документом, який авторське право не охороняє. Ми скоротили набори до потрібних полів і виправили очевидні помилки координат.</p>
<details class="sources">
<summary>Усі {len(by_pub)} розпорядників даних</summary>
<p class="note">{attrib}.</p>
</details>
</main>
{footer(current="/ukryttia-poruch")}
<script src="/ukryttia-poshuk.js"></script>
<script src="/ukryttia-poruch.js"></script>
</body>
</html>
"""


KIND_EN = {
    "Найпростіше укриття": "Basic shelter", "Пункт обігріву": "Heating point",
    "Протирадіаційне укриття": "Anti-radiation shelter", "Споруда подвійного призначення": "Dual-use structure",
    "Сховище": "Blast shelter", "Пункт незламності": "Invincibility point", "Укриття": "Shelter",
    "Станція метро": "Metro station",
}
MONTHS_EN = ["January", "February", "March", "April", "May", "June", "July", "August", "September",
             "October", "November", "December"]


def page_en(d) -> str:
    """Англійська сторінка /en/shelters-nearby: ті самі дані, адреси українською."""
    srcs = {s["id"]: s for s in d["sources"]}
    by_pub = collections.Counter(srcs[i[9]]["publisher"] for i in d["items"])
    kinds = collections.Counter(i[4] for i in d["items"])
    shelters = sum(1 for i in d["items"] if i[2] == "shelter")
    points = len(d["items"]) - shelters
    y, m, dd = d["generated"].split("-")
    date = f"{int(dd)} {MONTHS_EN[int(m) - 1]} {y}"
    path = "/en/shelters-nearby"
    url = BASE + path
    desc = ("Find the nearest bomb shelters, invincibility points and heating points in Ukraine from open "
            "community data: Kyiv, Lviv, Dnipro, Odesa, Vinnytsia, Cherkasy and more. Your location stays in the browser.")
    ld = {"@context": "https://schema.org", "@type": "WebApplication",
          "name": "Shelters and invincibility points nearby", "url": url, "inLanguage": "en",
          "applicationCategory": "UtilitiesApplication", "operatingSystem": "Any browser",
          "isAccessibleForFree": True, "offers": {"@type": "Offer", "price": "0", "priceCurrency": "UAH"},
          "description": desc, "publisher": {"@id": f"{BASE}/#org"}}
    ld_s = json.dumps(ld, ensure_ascii=False, indent=1).replace("</", "<\\/")
    top = "\n".join(f"  <li>{e(p)}: {n}</li>" for p, n in by_pub.most_common(8))
    kinds_li = "\n".join(f"  <li>{e(KIND_EN.get(k, k))}: {n}</li>" for k, n in kinds.most_common())
    attrib = "; ".join(
        f'<a href="{a(s["url"])}">{e(s["publisher"])}</a>' for s in
        sorted(d["sources"], key=lambda s: (-by_pub[s["publisher"]], s["publisher"])))
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>Shelters and invincibility points nearby · Autonomy</title>
<meta name="description" content="{a(desc)}">
<link rel="canonical" href="{url}">
<meta property="og:title" content="Shelters and invincibility points nearby">
<meta property="og:description" content="{a(desc)}">
<meta property="og:url" content="{url}">
<meta property="og:type" content="website">
<meta property="og:locale" content="en_GB">
<meta property="og:image" content="https://uautonomy.app/og.png">
<meta property="og:site_name" content="Autonomy">
<meta name="theme-color" content="#1F4FD1">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<link rel="stylesheet" href="/style.css">
{head_lang(path)}
<script src="/ga.js"></script>
<script type="application/ld+json">
{ld_s}
</script>
</head>
<body>
<!-- Згенеровано tools/site/build_seo.py з tools/maps/official/pois-official.json. Не правте вручну. -->
<a class="skip" href="#main">Skip to content</a>
{doc_header(path)}
<main id="main" class="wrap doc">
<h1>Shelters and invincibility points nearby</h1>
<p class="lead-doc">Over {len(d["items"]) // 1000},000 addresses from open data published by Ukrainian communities. The search runs in your browser; we never receive your location.</p>

<div class="near">
  <p class="cta-links"><button type="button" class="dl primary" id="find">Find the nearest</button></p>
  <div class="near-search" role="search">
    <label for="near-q">Or search by address (addresses are in Ukrainian)</label>
    <div class="near-q-row">
      <input id="near-q" type="search" placeholder="For example: Lviv, Городоцька" autocomplete="off" enterkeyhint="search">
      <button type="button" class="dl ghost" id="near-go">Search</button>
    </div>
  </div>
  <fieldset class="near-filter">
    <legend>What to look for</legend>
    <label><input type="radio" name="cat" value="all" checked> Everything</label>
    <label><input type="radio" name="cat" value="shelter"> Shelters</label>
    <label><input type="radio" name="cat" value="resilience"> Invincibility and heating points</label>
  </fieldset>
  <p id="near-status" role="status" class="calc-hint"></p>
  <div id="near-map" class="near-map" hidden></div>
  <ol id="near-list" class="near-list"></ol>
</div>

<p class="near-note">Neither your coordinates nor the address you type leave the browser: the page downloads the whole list and does the search and distance maths itself. Results are also shown on an OpenStreetMap map; the page loads its tiles only after a search.</p>

<div class="warn">
  <p><strong>Warning.</strong> This is community data as of {date}. A shelter may be locked, renamed or out of use, and an invincibility point (a heated place with power and connectivity) only opens during power cuts. Find your nearest shelter in advance, before an alert. During shelling, do not run far: the <a href="/en/cards/rule-of-two-walls">rule of two walls</a> is safer than a dash down the street. In danger, call 112.</p>
</div>

<div class="cta">
  <p><strong>We add the same data to the offline maps in the Autonomy app.</strong> Download the map of your region in advance and it will work without the internet or power. Free, no ads.</p>
  <p class="cta-links"><a class="dl primary" href="/android">Download for Android</a> <a class="dl ghost" href="/en/store">For Windows</a></p>
</div>

<h2>What the data contains</h2>
<p>{len(d["items"])} points in total: {shelters} shelters and {points} invincibility and heating points from {len(by_pub)} data publishers.</p>
<ul>
{kinds_li}
</ul>
<p>The data is most complete in Kyiv, Lviv and Dnipro and in the Khmelnytskyi and Cherkasy regions. Elsewhere communities often publish shelters without coordinates, and we add only the addresses we could match exactly on the map. For Kharkiv, Zaporizhzhia, Kherson, Sumy and Chernihiv we found no open data we are able to add. If there is nothing near you, check the <a href="https://shelters.dsns.gov.ua/" rel="noopener">State Emergency Service shelter map</a> or ask the local council.</p>
<p>Publishers with the most points (names in Ukrainian):</p>
<ul>
{top}
</ul>

<h2>How we collect the data</h2>
<p>We only use datasets and lists from communities and regional administrations that may be redistributed: almost all of them are CC BY 4.0, and the Odesa list comes from an order of the city military administration. If a list has only addresses, we look for an exact match in OpenStreetMap and skip the rest. We fix records with swapped latitude and longitude, and drop points outside Ukraine and empty ones. We do not take the names or phone numbers of the people in charge. The script and a full description of the sources are open: <a href="https://github.com/louraider/UAutonomy/tree/main/tools/maps/official">tools/maps/official</a>.</p>
<p>Spotted a closed shelter or a wrong address? The data publisher, that is your city, town or village council, can fix it fastest. You can also <a href="https://github.com/louraider/UAutonomy/issues">report it to us</a>.</p>

<h2>Sources</h2>
<p class="note">Licence: <a href="https://creativecommons.org/licenses/by/4.0/">CC BY 4.0</a>, except Odesa: its list is an official document, which copyright does not cover. We cut the datasets down to the fields we need and fixed obvious coordinate errors.</p>
<details class="sources">
<summary>All {len(by_pub)} data publishers</summary>
<p class="note">{attrib}.</p>
</details>
</main>
{footer(current=path)}
<script src="/ukryttia-poshuk.js"></script>
<script src="/ukryttia-poruch.js"></script>
</body>
</html>
"""


def build():
    """Повертає {шлях файлу: вміст} і список (адреса, файл) для sitemap."""
    d = json.loads(DATA.read_text(encoding="utf-8"))
    files = {ROOT / "site/ukryttia-poruch.html": page(d),
             ROOT / "site/en/shelters-nearby.html": page_en(d),
             ROOT / "site/data/ukryttia.json": compact(d)}
    return files, [("/ukryttia-poruch", "ukryttia-poruch.html"),
                   ("/en/shelters-nearby", "en/shelters-nearby.html")]
