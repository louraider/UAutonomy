"""Спільні шапка, підвал і перемикач мови сторінок сайту.

Раніше кожна сторінка мала свій набір посилань (від 2 до 12), і сайт
виглядав зібраним з різних частин. Генератори (build_cards, build_terms,
build_shelters) беруть шапку й підвал звідси, а статичні сторінки оновлює
`python3 tools/site/footer.py` (його викликає й build_seo.py, тож `--check`
у CI бачить застарілі сторінки).

Сайт двомовний: кожна українська сторінка має англійську пару в /en/...
([PAIRS]). У <head> кожної сторінки блок `lang:start…lang:end` з
hreflang-посиланнями на пару і /lang.js: той відкриває англійську версію
тим, у кого браузер не українською (і не російською чи білоруською), і
пам'ятає, якщо людина перемкнула мову сама.
"""

from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[2]
BASE = "https://uautonomy.app"

# Українська адреса → англійська. Картки додає build_cards (CARD_PAIRS).
PAIRS = {
    "/": "/en",
    "/privacy": "/en/privacy",
    "/terms": "/en/terms",
    "/code-signing": "/en/code-signing",
    "/kalkuliator": "/en/calculator",
    "/pidtrymaty": "/en/support",
    "/pamiatka": "/en/leaflet",
    "/rivni-tryvohy": "/en/alert-levels",
    "/dlia-zakladiv": "/en/for-businesses",
    "/kartky-v-kysheniu": "/en/pocket-cards",
    "/orhanizatsiiam": "/en/organisations",
    "/ukryttia-poruch": "/en/shelters-nearby",
    "/kartky": "/en/cards",
}
CARD_PAIRS: dict = {}


def pairs() -> dict:
    return {**PAIRS, **CARD_PAIRS}


def is_en(path: str) -> bool:
    return path == "/en" or path.startswith("/en/")


def counterpart(path: str) -> str:
    """Та сама сторінка іншою мовою; головна, якщо пари немає."""
    p = pairs()
    if is_en(path):
        back = {v: k for k, v in p.items()}
        return back.get(path, "/")
    return p.get(path, "/en")


def head_lang(path: str) -> str:
    """hreflang-посилання на обидві мовні версії і скрипт вибору мови."""
    uk, en = (counterpart(path), path) if is_en(path) else (path, counterpart(path))
    full = lambda p: BASE + ("/" if p == "/" else p)  # noqa: E731
    return "\n".join([
        "<!-- lang:start -->",
        f'<link rel="alternate" hreflang="uk" href="{full(uk)}">',
        f'<link rel="alternate" hreflang="en" href="{full(en)}">',
        f'<link rel="alternate" hreflang="x-default" href="{full(uk)}">',
        '<script src="/lang.js"></script>',
        "<!-- lang:end -->",
    ])


LINKS = [
    ("/kartky", "Картки"),
    ("/rivni-tryvohy", "Жовтий і червоний рівень тривоги"),
    ("/ukryttia-poruch", "Укриття й пункти незламності поруч"),
    ("/kalkuliator", "Калькулятор зарядної станції"),
    ("/pamiatka", "Пам'ятка для друку"),
    ("/kartky-v-kysheniu", "Картки в кишеню для родини"),
    ("/dlia-zakladiv", "Табличка про укриття для закладу"),
    ("/orhanizatsiiam", "Для громад і організацій"),
    ("/pidtrymaty", "Підтримати"),
    ("https://t.me/uatonomy", "Telegram-канал"),
    ("https://github.com/louraider/UAutonomy/issues", "Повідомити про помилку"),
    ("/terms", "Умови використання"),
    ("/privacy", "Приватність"),
    ("/code-signing", "Цифровий підпис (Code signing policy)"),
]

LINKS_EN = [
    ("/en/cards", "Cards"),
    ("/en/alert-levels", "Yellow and red alert levels"),
    ("/en/shelters-nearby", "Shelters and invincibility points nearby"),
    ("/en/calculator", "Power station calculator"),
    ("/en/leaflet", "Printable leaflet"),
    ("/en/pocket-cards", "Pocket cards for your family"),
    ("/en/for-businesses", "Shelter sign for businesses"),
    ("/en/organisations", "For communities and organisations"),
    ("/en/support", "Support the project"),
    ("https://t.me/uatonomy", "Telegram channel (in Ukrainian)"),
    ("https://github.com/louraider/UAutonomy/issues", "Report a problem"),
    ("/en/terms", "Terms of use"),
    ("/en/privacy", "Privacy"),
    ("/en/code-signing", "Code signing policy"),
]


def footer(extra: str = "", current: str = "/") -> str:
    """HTML підвалу; `extra` — додатковий рядок під назвою, `current` —
    адреса сторінки (від неї залежать мова і посилання на іншу мову)."""
    en = is_en(current)
    other = counterpart(current)
    lines = [
        "<footer>",
        '  <div class="wrap">',
        f'    <a class="brand" href="{"/en" if en else "/"}"><img src="/favicon.svg" alt="">{"autonomy" if en else "автономія"}</a>',
        f'    <span>{"Free, no ads, no accounts" if en else "Безкоштовно, без реклами й облікових записів"}</span>',
    ]
    if extra:
        lines.append(f"    <span>{extra}</span>")
    lines += [f'    <a href="{href}">{text}</a>' for href, text in (LINKS_EN if en else LINKS)]
    if en:
        lines.append(f'    <a href="{other}" hreflang="uk" lang="uk" data-lang="uk">Українською</a>')
    else:
        lines.append(f'    <a href="{other}" hreflang="en" lang="en" data-lang="en">English</a>')
    lines += ["  </div>", "</footer>"]
    return "\n".join(lines)


# Меню в шапці внутрішніх сторінок. Раніше там був лише логотип, і з
# картки чи калькулятора не можна було перейти далі, не гортаючи до підвалу.
# Чотири пункти: стільки влазить на телефон без гортання вбік. «Завантажити»
# і перемикач мови стоять окремо, поруч з логотипом.
NAV = [
    ("/ukryttia-poruch", "Укриття"),
    ("/kartky", "Картки"),
    ("/kalkuliator", "Калькулятор"),
    ("/pamiatka", "Пам'ятка"),
]

NAV_EN = [
    ("/en/shelters-nearby", "Shelters"),
    ("/en/cards", "Cards"),
    ("/en/calculator", "Calculator"),
    ("/en/leaflet", "Leaflet"),
]


def menu(current: str = "") -> str:
    """Меню й кнопки шапки; однакові на головній і внутрішніх сторінках."""
    en = is_en(current)
    links = []
    for href, text in NAV_EN if en else NAV:
        here = ' aria-current="page"' if current and (href == current or current.startswith(href + "/")) else ""
        links.append(f'<a href="{href}"{here}>{text}</a>')
    home = "/en" if en else "/"
    install = "#install" if current == home else f"{'/en' if en else '/'}#install"
    other = counterpart(current or "/")
    if en:
        lang = f'<a class="lang" href="{other}" hreflang="uk" lang="uk" data-lang="uk" aria-label="Українська версія">УКР</a>'
        get = f'<a class="get" href="{install}">Download</a>'
        label = "Sections"
    else:
        lang = f'<a class="lang" href="{other}" hreflang="en" lang="en" data-lang="en" aria-label="English version">EN</a>'
        get = f'<a class="get" href="{install}">Завантажити</a>'
        label = "Розділи"
    return "\n".join([
        f'    <nav aria-label="{label}">' + "".join(links) + "</nav>",
        f'    <div class="top-side">{lang}{get}</div>',
    ])


def doc_header(current: str = "") -> str:
    """Синя шапка внутрішньої сторінки; `current` — адреса цієї сторінки."""
    en = is_en(current)
    return "\n".join([
        '<header class="doc-top">',
        '  <div class="wrap top">',
        f'    <a class="brand" href="{"/en" if en else "/"}"><img src="/mark-on-blue.svg" alt=""><span>{"autonomy" if en else "автономія"}</span></a>',
        menu(current),
        "  </div>",
        "</header>",
    ])


_DOC_HEADER = re.compile(r'<header class="doc-top">.*?</header>', re.S)


_HOME_MENU = re.compile(r'    <nav aria-label="(?:Розділи|Sections)">.*?</nav>(?:\s*<div class="top-side">.*?</div>)?', re.S)

_LANG = re.compile(r"<!-- lang:start -->.*?<!-- lang:end -->", re.S)

# Старі hreflang-рядки головної: тепер їх пише head_lang.
_OLD_HREFLANG = re.compile(r'<link rel="alternate" hreflang="[^"]+" href="[^"]+">\n')

# Підвал сторінки, а не підпис усередині пам'ятки (<footer class="memo-foot">).
_SITE_FOOTER = re.compile(r"<footer>\s*<div class=\"wrap\">.*?</footer>", re.S)

# Статичні сторінки: файл → адреса.
STATIC = {
    "index.html": "/",
    "404.html": "",
    "code-signing.html": "/code-signing",
    "kalkuliator.html": "/kalkuliator",
    "orhanizatsiiam.html": "/orhanizatsiiam",
    "pamiatka.html": "/pamiatka",
    "pidtrymaty.html": "/pidtrymaty",
    "privacy.html": "/privacy",
    "rivni-tryvohy.html": "/rivni-tryvohy",
    "dlia-zakladiv.html": "/dlia-zakladiv",
    "kartky-v-kysheniu.html": "/kartky-v-kysheniu",
    "en/index.html": "/en",
    "en/code-signing.html": "/en/code-signing",
    "en/calculator.html": "/en/calculator",
    "en/organisations.html": "/en/organisations",
    "en/leaflet.html": "/en/leaflet",
    "en/alert-levels.html": "/en/alert-levels",
    "en/for-businesses.html": "/en/for-businesses",
    "en/pocket-cards.html": "/en/pocket-cards",
    "en/support.html": "/en/support",
    "en/privacy.html": "/en/privacy",
}


def render(html: str, current: str) -> str:
    """Сторінка з актуальними шапкою, підвалом і блоком мови."""
    home = current in ("/", "/en")
    if _DOC_HEADER.search(html):
        html = _DOC_HEADER.sub(lambda _: doc_header(current), html, count=1)
    elif home:
        html = _HOME_MENU.sub(lambda _: menu(current), html, count=1)
    if _SITE_FOOTER.search(html):
        html = _SITE_FOOTER.sub(lambda _: footer(current=current or "/"), html, count=1)
    else:
        html = html.replace("</body>", footer(current=current or "/") + "\n</body>", 1)
    if current:  # 404 без пари: на неї не посилаються
        if not _LANG.search(html):
            html = _OLD_HREFLANG.sub("", html)
            html = html.replace('<script src="/ga.js"></script>',
                                "@@LANG@@\n" + '<script src="/ga.js"></script>', 1)
            html = html.replace("@@LANG@@", head_lang(current), 1)
        else:
            html = _LANG.sub(lambda _: head_lang(current), html, count=1)
    return html


def outputs() -> dict:
    """{шлях: новий вміст} для всіх статичних сторінок."""
    out = {}
    for name, current in STATIC.items():
        path = ROOT / "site" / name
        out[path] = render(path.read_text(encoding="utf-8"), current)
    return out


if __name__ == "__main__":
    import build_cards  # noqa: E402  (заповнює CARD_PAIRS)

    build_cards.load()
    for path, new in outputs().items():
        changed = path.read_text(encoding="utf-8") != new
        if changed:
            path.write_text(new, encoding="utf-8")
        print(f"{path.relative_to(ROOT / 'site')}: {'оновлено' if changed else 'без змін'}")
    sys.exit(0)
