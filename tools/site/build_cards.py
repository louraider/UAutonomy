#!/usr/bin/env python3
"""Сторінки карток для сайту: /kartky, /kartky/<slug> і англійські
/en/cards, /en/cards/<slug>.

Текст береться з content/cards/*.json, тобто той самий, що й у застосунку,
англійський — з content/translations/en/cards.json (його звіряє з
українським build_base_pack.py). На сайт ідуть лише картки з CARDS нижче:
немедичні, без позначки review_required. Медичні й мінні картки є лише в
застосунку.

Окремо не запускається: його викликає tools/site/build_seo.py, який також
додає ці сторінки в sitemap.xml і llms-full.txt.
"""
import html
import json
import pathlib

import footer
from footer import doc_header, head_lang

ROOT = pathlib.Path(__file__).resolve().parents[2]
BASE = "https://uautonomy.app"

# id картки → адреса сторінки українською й англійською. Порядок тут =
# порядок на сторінці /kartky.
CARDS = {
    "civil_protection": [
        ("cp-signals", "syhnaly-tryvohy", "alert-signals"),
        ("cp-air-raid-home", "povitriana-tryvoha-vdoma", "air-raid-alert-at-home"),
        ("cp-two-walls", "pravylo-dvokh-stin", "rule-of-two-walls"),
        ("cp-shelling-outdoors", "obstril-na-vulytsi", "shelling-outdoors"),
        ("cp-shelter", "ukryttia", "shelter"),
        ("cp-go-bag", "tryvozhnyi-riukzak", "emergency-bag"),
        ("cp-evacuation", "evakuatsiia", "evacuation"),
    ],
    "household": [
        ("hh-water-stock", "zapas-vody", "water-supply"),
        ("hh-heating-safety", "obihriv-bez-svitla", "heating-without-power"),
        ("hh-generator", "henerator", "generator"),
    ],
}

# Тексти сторінок двома мовами.
T = {
    "uk": {
        "sections": {
            "civil_protection": "Тривога, укриття, евакуація",
            "household": "Блекаут: вода, тепло, генератор",
        },
        "home": "/",
        "list": "/kartky",
        "site": "Автономія",
        "cards": "Картки",
        "crumbs": "Шлях",
        "skip": "До змісту",
        "what": "Що робити",
        "attention": "Увага.",
        "source": "Джерело",
        "note_editor": "Картку склала редакція «Автономії» за цими матеріалами",
        "note_checked": "Картку перевірив фахівець",
        "updated": "Оновлено",
        "note_tail": "Вона не замінює офіційних сповіщень і рятувальників. У небезпеці телефонуйте 112.",
        "title_suffix": " · Автономія",
        "index_name": "Картки «що робити зараз»",
        "index_desc": "Що робити під час повітряної тривоги, обстрілу, евакуації і блекауту: короткі покрокові картки "
                      "за матеріалами ДСНС і МОЗ. Ті самі картки працюють офлайн у застосунку «Автономія».",
        "index_lead": "Короткі покрокові інструкції на випадок тривоги, обстрілу, евакуації і відключень світла. "
                      "Ті самі картки є в застосунку «Автономія» і відкриваються без інтернету.",
        "index_memo": "Головне з цих карток на одній сторінці A4: <a href=\"/pamiatka\">пам'ятка для друку</a>.",
        "index_note": "Картки першої допомоги й мінної безпеки є в застосунку «Автономія». Їх склала редакція за "
                      "офіційними джерелами, лікар і сапер їх не перевіряли, і застосунок це показує.",
        "cta": """<aside class="cta">
  <p><strong>Ця картка є в застосунку «Автономія» і працює без інтернету та світла.</strong> Там же офлайн-карти вашої області, Вікіпедія і ШІ-помічник українською. Безкоштовно, без реклами. Нові картки й поради перед відключеннями — у <a href="https://t.me/uatonomy">Telegram-каналі</a>.</p>
  <p class="cta-links"><a class="dl primary" href="/android">Завантажити для Android</a> <a class="dl ghost" href="/store">Для Windows</a></p>
</aside>
""",
        "cta_many": ("Ця картка є", "Ці картки є", "і працює без", "і працюють без"),
        "locale": "uk_UA",
        "months": ["січня", "лютого", "березня", "квітня", "травня", "червня", "липня",
                   "серпня", "вересня", "жовтня", "листопада", "грудня"],
    },
    "en": {
        "sections": {
            "civil_protection": "Air raid alerts, shelters, evacuation",
            "household": "Blackout: water, heat, generator",
        },
        "home": "/en",
        "list": "/en/cards",
        "site": "Autonomy",
        "cards": "Cards",
        "crumbs": "Breadcrumbs",
        "skip": "Skip to content",
        "what": "What to do",
        "attention": "Warning.",
        "source": "Source",
        "note_editor": "The Autonomy editors wrote this card from these materials (in Ukrainian) and translated it",
        "note_checked": "A specialist has checked this card. It is translated from Ukrainian",
        "updated": "Updated",
        "note_tail": "If the translation differs from the Ukrainian original, the original applies. The card does not "
                     "replace official alerts and rescuers. In danger, call 112.",
        "title_suffix": " · Autonomy",
        "index_name": "“What to do now” cards",
        "index_desc": "What to do during an air raid alert, shelling, an evacuation or a blackout in Ukraine: short "
                      "step-by-step cards based on the State Emergency Service and the Ministry of Health. The same "
                      "cards work offline in the Autonomy app.",
        "index_lead": "Short step-by-step instructions for air raid alerts, shelling, evacuation and power cuts in "
                      "Ukraine. The same cards are in the Autonomy app and open without the internet.",
        "index_memo": "The essentials of these cards on one A4 page: <a href=\"/en/leaflet\">printable leaflet</a>.",
        "index_note": "The first aid and mine safety cards are in the Autonomy app. The editors wrote them from "
                      "official sources; a doctor or a deminer has not checked them, and the app says so.",
        "cta": """<aside class="cta">
  <p><strong>This card is in the Autonomy app and works without the internet or power.</strong> The app also has offline maps of your region, encyclopedias and an AI assistant. Free, no ads.</p>
  <p class="cta-links"><a class="dl primary" href="/android">Download for Android</a> <a class="dl ghost" href="/en/store">For Windows</a></p>
</aside>
""",
        "cta_many": ("This card is", "These cards are", "and works without", "and work without"),
        "locale": "en_GB",
        "months": ["January", "February", "March", "April", "May", "June", "July", "August",
                   "September", "October", "November", "December"],
    },
}


def e(s: str) -> str:
    return html.escape(s, quote=False)


def a(s: str) -> str:
    return html.escape(s, quote=True)


def human_date(iso: str, lang: str = "uk") -> str:
    y, m, d = iso.split("-")
    return f"{int(d)} {T[lang]['months'][int(m) - 1]} {y}"


def load():
    sources = {s["id"]: s for s in json.loads((ROOT / "content/sources.json").read_text(encoding="utf-8"))}
    en = json.loads((ROOT / "content/translations/en/cards.json").read_text(encoding="utf-8"))
    cards = {}
    for cat in CARDS:
        for c in json.loads((ROOT / f"content/cards/{cat}.json").read_text(encoding="utf-8")):
            cards[c["id"]] = c
    out = []
    for cat, items in CARDS.items():
        for cid, slug, slug_en in items:
            c = cards.get(cid)
            if c is None:
                raise SystemExit(f"build_cards: картки {cid} немає в content/cards/{cat}.json")
            if c.get("review_required"):
                raise SystemExit(f"build_cards: {cid} чекає на рецензію ({c['review_required']}), на сайт не можна")
            t = en.get(cid)
            if t is None:
                raise SystemExit(f"build_cards: картки {cid} немає в content/translations/en/cards.json")
            footer.CARD_PAIRS[f"/kartky/{slug}"] = f"/en/cards/{slug_en}"
            out.append({"cat": cat, "slug": slug, "slug_en": slug_en, "card": c, "en": t,
                        "sources": [sources[s] for s in c.get("source_ids", []) if s in sources]})
    return out


HEAD = """<!doctype html>
<html lang="{lang}">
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
<meta property="og:locale" content="{locale}">
<meta property="og:image" content="https://uautonomy.app/og.png">
<meta property="og:site_name" content="{site}">
<meta name="theme-color" content="#1F4FD1">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<link rel="stylesheet" href="/style.css">
{lang_block}
<script src="/ga.js"></script>
{jsonld}
</head>
<body>
<!-- Згенеровано tools/site/build_seo.py з content/cards/. Не правте вручну. -->
<a class="skip" href="#main">{skip}</a>
{header}
<main id="main" class="wrap doc">
"""


def head(lang, path, title, og_title, desc, jsonld):
    t = T[lang]
    return HEAD.format(lang=lang, title=e(title), og_title=a(og_title), desc=a(desc), url=BASE + path,
                       locale=t["locale"], site=t["site"], lang_block=head_lang(path),
                       jsonld=jsonld, skip=t["skip"], header=doc_header(path))


def foot(path):
    return "</main>\n" + footer.footer(current=path) + "\n</body>\n</html>\n"


def script_ld(data) -> str:
    body = json.dumps(data, ensure_ascii=False, indent=1).replace("</", "<\\/")
    return f'<script type="application/ld+json">\n{body}\n</script>'


def text(item, lang):
    """Назва, підсумок, кроки й застереження картки потрібною мовою."""
    c = item["card"] if lang == "uk" else item["en"]
    return c["title"], c.get("summary") or item["card"]["summary"], c["steps"], c.get("warnings", [])


def page_path(item, lang):
    return f"/kartky/{item['slug']}" if lang == "uk" else f"/en/cards/{item['slug_en']}"


def card_page(item, siblings, lang="uk") -> str:
    t = T[lang]
    c = item["card"]
    path = page_path(item, lang)
    url = BASE + path
    title, summary, steps, warnings = text(item, lang)
    ld = {
        "@context": "https://schema.org",
        "@graph": [
            {"@type": "HowTo", "name": title, "description": summary, "inLanguage": lang,
             "url": url, "dateModified": c["updated"],
             "step": [{"@type": "HowToStep", "position": i + 1, "text": s} for i, s in enumerate(steps)],
             "publisher": {"@id": f"{BASE}/#org"}},
            {"@type": "BreadcrumbList", "itemListElement": [
                {"@type": "ListItem", "position": 1, "name": t["site"], "item": BASE + ("/" if lang == "uk" else "/en")},
                {"@type": "ListItem", "position": 2, "name": t["cards"], "item": BASE + t["list"]},
                {"@type": "ListItem", "position": 3, "name": title, "item": url}]},
        ],
    }
    parts = [head(lang, path, title + t["title_suffix"], title, summary, script_ld(ld))]
    parts.append(f'<nav class="crumbs" aria-label="{t["crumbs"]}"><a href="{t["home"]}">{t["site"]}</a> / '
                 f'<a href="{t["list"]}">{t["cards"]}</a></nav>\n')
    parts.append(f"<h1>{e(title)}</h1>\n<p class=\"lead-doc\">{e(summary)}</p>\n")
    parts.append(f"<h2>{t['what']}</h2>\n<ol class=\"steps\">\n")
    parts += [f"  <li>{e(s)}</li>\n" for s in steps]
    parts.append("</ol>\n")
    if warnings:
        parts.append('<div class="warn">\n')
        parts += [f"  <p><strong>{t['attention']}</strong> {e(w)}</p>\n" for w in warnings]
        parts.append("</div>\n")
    parts.append(t["cta"])
    parts.append(f"<h2>{t['source']}</h2>\n")
    links = []
    for s in item["sources"]:
        name = e(s.get("short") or s["title"])
        links.append(f'<a href="{a(s["urls"][0])}">{name}</a>' if s.get("urls") else name)
    if links:
        parts.append(f"<p>{'; '.join(links)}.</p>\n")
    note = t["note_checked"] if c.get("reviewed") else t["note_editor"]
    parts.append(f"<p class=\"note\">{note}. {t['updated']} {human_date(c['updated'], lang)}. "
                 f"{t['note_tail']}</p>\n")
    others = [s for s in siblings if s["slug"] != item["slug"]]
    if others:
        parts.append(f"<h2>{e(t['sections'][item['cat']])}</h2>\n<ul class=\"related\">\n")
        parts += [f'  <li><a href="{page_path(o, lang)}">{e(text(o, lang)[0])}</a></li>\n' for o in others]
        parts.append("</ul>\n")
    parts.append(foot(path))
    return "".join(parts)


def index_page(items, lang="uk") -> str:
    t = T[lang]
    path = t["list"]
    url = BASE + path
    ld = {"@context": "https://schema.org", "@type": "CollectionPage", "name": t["index_name"],
          "url": url, "inLanguage": lang,
          "hasPart": [{"@type": "HowTo", "name": text(i, lang)[0], "url": BASE + page_path(i, lang)} for i in items]}
    parts = [head(lang, path, t["index_name"] + t["title_suffix"], t["index_name"], t["index_desc"],
                  script_ld(ld))]
    parts.append(f"<h1>{e(t['index_name'])}</h1>\n")
    parts.append(f"<p class=\"lead-doc\">{t['index_lead']}</p>\n")
    for cat in CARDS:
        parts.append(f"<h2>{e(t['sections'][cat])}</h2>\n<ul class=\"card-list\">\n")
        for i in [x for x in items if x["cat"] == cat]:
            title, summary, _, _ = text(i, lang)
            parts.append(f'  <li><a href="{page_path(i, lang)}">{e(title)}</a>'
                         f'<span>{e(summary)}</span></li>\n')
        parts.append("</ul>\n")
    parts.append(f"<p>{t['index_memo']}</p>\n")
    parts.append(f"<p class=\"note\">{t['index_note']}</p>\n")
    one, many, works, work = t["cta_many"]
    parts.append(t["cta"].replace(one, many).replace(works, work))
    parts.append(foot(path))
    return "".join(parts)


def build():
    """Повертає {шлях файлу: вміст} і список (адреса, файл) для sitemap."""
    items = load()
    files = {
        ROOT / "site/kartky/index.html": index_page(items),
        ROOT / "site/en/cards/index.html": index_page(items, "en"),
    }
    pages = [("/kartky", "kartky/index.html"), ("/en/cards", "en/cards/index.html")]
    for item in items:
        siblings = [x for x in items if x["cat"] == item["cat"]]
        files[ROOT / f"site/kartky/{item['slug']}.html"] = card_page(item, siblings)
        pages.append((f"/kartky/{item['slug']}", f"kartky/{item['slug']}.html"))
        files[ROOT / f"site/en/cards/{item['slug_en']}.html"] = card_page(item, siblings, "en")
        pages.append((f"/en/cards/{item['slug_en']}", f"en/cards/{item['slug_en']}.html"))
    return files, pages
