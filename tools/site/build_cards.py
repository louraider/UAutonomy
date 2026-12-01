#!/usr/bin/env python3
"""Сторінки карток для сайту: /kartky і /kartky/<slug>.

Текст береться з content/cards/*.json, тобто той самий, що й у застосунку.
На сайт ідуть лише картки з CARDS нижче: немедичні, без позначки
review_required. Медичні й мінні картки додаємо після рецензії фахівця.

Окремо не запускається: його викликає tools/site/build_seo.py, який також
додає ці сторінки в sitemap.xml і llms-full.txt.
"""
import html
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
BASE = "https://uautonomy.app"

# id картки → адреса сторінки. Порядок тут = порядок на сторінці /kartky.
CARDS = {
    "civil_protection": [
        ("cp-signals", "syhnaly-tryvohy"),
        ("cp-air-raid-home", "povitriana-tryvoha-vdoma"),
        ("cp-two-walls", "pravylo-dvokh-stin"),
        ("cp-shelling-outdoors", "obstril-na-vulytsi"),
        ("cp-shelter", "ukryttia"),
        ("cp-go-bag", "tryvozhnyi-riukzak"),
        ("cp-evacuation", "evakuatsiia"),
    ],
    "household": [
        ("hh-water-stock", "zapas-vody"),
        ("hh-heating-safety", "obihriv-bez-svitla"),
        ("hh-generator", "henerator"),
    ],
}

SECTIONS = {
    "civil_protection": "Тривога, укриття, евакуація",
    "household": "Блекаут: вода, тепло, генератор",
}

MONTHS = ["січня", "лютого", "березня", "квітня", "травня", "червня", "липня",
          "серпня", "вересня", "жовтня", "листопада", "грудня"]


def e(s: str) -> str:
    return html.escape(s, quote=False)


def a(s: str) -> str:
    return html.escape(s, quote=True)


def human_date(iso: str) -> str:
    y, m, d = iso.split("-")
    return f"{int(d)} {MONTHS[int(m) - 1]} {y}"


def load():
    sources = {s["id"]: s for s in json.loads((ROOT / "content/sources.json").read_text(encoding="utf-8"))}
    cards = {}
    for cat in CARDS:
        for c in json.loads((ROOT / f"content/cards/{cat}.json").read_text(encoding="utf-8")):
            cards[c["id"]] = c
    out = []
    for cat, items in CARDS.items():
        for cid, slug in items:
            c = cards.get(cid)
            if c is None:
                raise SystemExit(f"build_cards: картки {cid} немає в content/cards/{cat}.json")
            if c.get("review_required"):
                raise SystemExit(f"build_cards: {cid} чекає на рецензію ({c['review_required']}), на сайт не можна")
            out.append({"cat": cat, "slug": slug, "card": c,
                        "sources": [sources[s] for s in c.get("source_ids", []) if s in sources]})
    return out


HEAD = """<!doctype html>
<html lang="uk">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>{title}</title>
<meta name="description" content="{desc}">
<link rel="canonical" href="{url}">
<meta property="og:title" content="{og_title}">
<meta property="og:description" content="{desc}">
<meta property="og:url" content="{url}">
<meta property="og:type" content="article">
<meta property="og:locale" content="uk_UA">
<meta property="og:image" content="https://uautonomy.app/og.png">
<meta property="og:site_name" content="Автономія">
<meta name="theme-color" content="#1F4FD1">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<link rel="stylesheet" href="/style.css">
<script src="/ga.js"></script>
{jsonld}
</head>
<body>
<!-- Згенеровано tools/site/build_seo.py з content/cards/. Не правте вручну. -->
<a class="skip" href="#main">До змісту</a>
<header class="doc-top">
  <div class="wrap top">
    <a class="brand" href="/"><img src="/mark-on-blue.svg" alt=""><span>автономія</span></a>
  </div>
</header>
<main id="main" class="wrap doc">
"""

FOOT = """</main>
<footer>
  <div class="wrap">
    <a class="brand" href="/"><img src="/favicon.svg" alt="">автономія</a>
    <a href="/kartky">Усі картки</a>
    <a href="/kalkuliator">Калькулятор зарядної станції</a>
    <a href="/ukryttia-poruch">Укриття поруч</a>
    <a href="https://t.me/uatonomy">Telegram-канал</a>
    <a href="/pidtrymaty">Підтримати</a>
    <a href="/privacy">Приватність</a>
    <a href="/terms">Умови використання</a>
  </div>
</footer>
</body>
</html>
"""

CTA = """<aside class="cta">
  <p><strong>Ця картка є в застосунку «Автономія» і працює без інтернету та світла.</strong> Там же офлайн-карти вашої області, Вікіпедія і ШІ-помічник українською. Безкоштовно, без реклами. Нові картки й поради перед відключеннями — у <a href=\"https://t.me/uatonomy\">Telegram-каналі</a>.</p>
  <p class="cta-links"><a class="dl primary" href="/android">Завантажити для Android</a> <a class="dl ghost" href="/windows">Для Windows</a></p>
</aside>
"""


def script_ld(data) -> str:
    body = json.dumps(data, ensure_ascii=False, indent=1).replace("</", "<\\/")
    return f'<script type="application/ld+json">\n{body}\n</script>'


def card_page(item, siblings) -> str:
    c, slug = item["card"], item["slug"]
    url = f"{BASE}/kartky/{slug}"
    title = c["title"]
    ld = {
        "@context": "https://schema.org",
        "@graph": [
            {"@type": "HowTo", "name": title, "description": c["summary"], "inLanguage": "uk",
             "url": url, "dateModified": c["updated"],
             "step": [{"@type": "HowToStep", "position": i + 1, "text": s} for i, s in enumerate(c["steps"])],
             "publisher": {"@id": f"{BASE}/#org"}},
            {"@type": "BreadcrumbList", "itemListElement": [
                {"@type": "ListItem", "position": 1, "name": "Автономія", "item": f"{BASE}/"},
                {"@type": "ListItem", "position": 2, "name": "Картки", "item": f"{BASE}/kartky"},
                {"@type": "ListItem", "position": 3, "name": title, "item": url}]},
        ],
    }
    parts = [HEAD.format(title=e(f"{title} · Автономія"), og_title=a(title), desc=a(c["summary"]),
                         url=url, jsonld=script_ld(ld))]
    parts.append(f'<nav class="crumbs" aria-label="Шлях"><a href="/">Автономія</a> / <a href="/kartky">Картки</a></nav>\n')
    parts.append(f"<h1>{e(title)}</h1>\n<p class=\"lead-doc\">{e(c['summary'])}</p>\n")
    parts.append("<h2>Що робити</h2>\n<ol class=\"steps\">\n")
    parts += [f"  <li>{e(s)}</li>\n" for s in c["steps"]]
    parts.append("</ol>\n")
    if c.get("warnings"):
        parts.append('<div class="warn">\n')
        parts += [f"  <p><strong>Увага.</strong> {e(w)}</p>\n" for w in c["warnings"]]
        parts.append("</div>\n")
    parts.append(CTA)
    parts.append("<h2>Джерело</h2>\n")
    links = []
    for s in item["sources"]:
        name = e(s.get("short") or s["title"])
        links.append(f'<a href="{a(s["urls"][0])}">{name}</a>' if s.get("urls") else name)
    if links:
        parts.append(f"<p>{'; '.join(links)}.</p>\n")
    note = "Картку склала редакція «Автономії» за цими матеріалами" if not c.get("reviewed") else "Картку перевірив фахівець"
    parts.append(f"<p class=\"note\">{note}. Оновлено {human_date(c['updated'])}. "
                 "Вона не замінює офіційних сповіщень і рятувальників. У небезпеці телефонуйте 112.</p>\n")
    others = [s for s in siblings if s["slug"] != slug]
    if others:
        parts.append(f"<h2>{e(SECTIONS[item['cat']])}</h2>\n<ul class=\"related\">\n")
        parts += [f'  <li><a href="/kartky/{o["slug"]}">{e(o["card"]["title"])}</a></li>\n' for o in others]
        parts.append("</ul>\n")
    parts.append(FOOT)
    return "".join(parts)


def index_page(items) -> str:
    url = f"{BASE}/kartky"
    ld = {"@context": "https://schema.org", "@type": "CollectionPage", "name": "Картки «що робити зараз»",
          "url": url, "inLanguage": "uk",
          "hasPart": [{"@type": "HowTo", "name": i["card"]["title"], "url": f"{url}/{i['slug']}"} for i in items]}
    desc = ("Що робити під час повітряної тривоги, обстрілу, евакуації і блекауту: короткі покрокові картки "
            "за матеріалами ДСНС і МОЗ. Ті самі картки працюють офлайн у застосунку «Автономія».")
    parts = [HEAD.format(title="Картки «що робити зараз» · Автономія", og_title="Картки «що робити зараз»",
                         desc=a(desc), url=url, jsonld=script_ld(ld))]
    parts.append("<h1>Картки «що робити зараз»</h1>\n")
    parts.append("<p class=\"lead-doc\">Короткі покрокові інструкції на випадок тривоги, обстрілу, евакуації і "
                 "відключень світла. Ті самі картки є в застосунку «Автономія» і відкриваються без інтернету.</p>\n")
    for cat in CARDS:
        parts.append(f"<h2>{e(SECTIONS[cat])}</h2>\n<ul class=\"card-list\">\n")
        for i in [x for x in items if x["cat"] == cat]:
            parts.append(f'  <li><a href="/kartky/{i["slug"]}">{e(i["card"]["title"])}</a>'
                         f'<span>{e(i["card"]["summary"])}</span></li>\n')
        parts.append("</ul>\n")
    parts.append("<p>Головне з цих карток на одній сторінці A4: <a href=\"/pamiatka\">пам'ятка для друку</a>.</p>\n")
    parts.append("<p class=\"note\">Картки першої допомоги й мінної безпеки з'являться тут після перевірки лікарем "
                 "і сапером. У застосунку вони вже є з позначкою «ще не перевірено».</p>\n")
    parts.append(CTA.replace("Ця картка є", "Ці картки є"))
    parts.append(FOOT)
    return "".join(parts)


def build():
    """Повертає {шлях файлу: вміст} і список (адреса, файл) для sitemap."""
    items = load()
    files = {ROOT / "site/kartky/index.html": index_page(items)}
    pages = [("/kartky", "kartky/index.html")]
    for item in items:
        siblings = [x for x in items if x["cat"] == item["cat"]]
        files[ROOT / f"site/kartky/{item['slug']}.html"] = card_page(item, siblings)
        pages.append((f"/kartky/{item['slug']}", f"kartky/{item['slug']}.html"))
    return files, pages
