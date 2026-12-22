"""Спільні шапка й підвал українських сторінок сайту.

Раніше кожна сторінка мала свій набір посилань (від 2 до 12), і сайт
виглядав зібраним з різних частин. Генератори (build_cards, build_terms,
build_shelters) беруть підвал звідси, а статичні сторінки оновлює
`python3 tools/site/footer.py`. Те саме з шапкою внутрішніх сторінок (doc_header):
тепер у ній є меню, а не лише логотип.
"""

from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[2]

LINKS = [
    ("/kartky", "Картки"),
    ("/ukryttia-poruch", "Укриття й пункти незламності поруч"),
    ("/kalkuliator", "Калькулятор зарядної станції"),
    ("/pamiatka", "Пам'ятка для друку"),
    ("/orhanizatsiiam", "Для громад і організацій"),
    ("/pidtrymaty", "Підтримати"),
    ("https://t.me/uatonomy", "Telegram-канал"),
    ("https://github.com/louraider/UAutonomy/issues", "Повідомити про помилку"),
    ("/terms", "Умови використання"),
    ("/privacy", "Приватність"),
    ("/code-signing", "Цифровий підпис (Code signing policy)"),
    ("/en", "English"),
]


def footer(extra: str = "") -> str:
    """HTML підвалу; `extra` — додатковий рядок під назвою."""
    lines = [
        "<footer>",
        '  <div class="wrap">',
        '    <a class="brand" href="/"><img src="/favicon.svg" alt="">автономія</a>',
        "    <span>Безкоштовно, без реклами й облікових записів</span>",
    ]
    if extra:
        lines.append(f"    <span>{extra}</span>")
    lines += [f'    <a href="{href}">{text}</a>' for href, text in LINKS]
    lines += ["  </div>", "</footer>"]
    return "\n".join(lines)


# Меню в шапці внутрішніх сторінок. Раніше там був лише логотип, і з
# картки чи калькулятора не можна було перейти далі, не гортаючи до підвалу.
# Чотири пункти: стільки влазить на телефон без гортання вбік. «Завантажити»
# і англійська версія стоять окремо, поруч з логотипом.
NAV = [
    ("/ukryttia-poruch", "Укриття"),
    ("/kartky", "Картки"),
    ("/kalkuliator", "Калькулятор"),
    ("/pamiatka", "Пам'ятка"),
]


def menu(current: str = "") -> str:
    """Меню й кнопки шапки; однакові на головній і внутрішніх сторінках."""
    links = []
    for href, text in NAV:
        here = ' aria-current="page"' if current and (href == current or current.startswith(href + "/")) else ""
        links.append(f'<a href="{href}"{here}>{text}</a>')
    install = "#install" if current == "/" else "/#install"
    return "\n".join([
        '    <nav aria-label="Розділи">' + "".join(links) + "</nav>",
        f'    <div class="top-side"><a class="lang" href="/en" hreflang="en" lang="en" aria-label="English version">EN</a><a class="get" href="{install}">Завантажити</a></div>',
    ])


def doc_header(current: str = "") -> str:
    """Синя шапка внутрішньої сторінки; `current` — адреса цієї сторінки."""
    return "\n".join([
        '<header class="doc-top">',
        '  <div class="wrap top">',
        '    <a class="brand" href="/"><img src="/mark-on-blue.svg" alt=""><span>автономія</span></a>',
        menu(current),
        "  </div>",
        "</header>",
    ])


_DOC_HEADER = re.compile(r'<header class="doc-top">.*?</header>', re.S)


_HOME_MENU = re.compile(r'    <nav aria-label="Розділи">.*?</nav>(?:\s*<div class="top-side">.*?</div>)?', re.S)


# Підвал сторінки, а не підпис усередині пам'ятки (<footer class="memo-foot">).
_SITE_FOOTER = re.compile(r"<footer>\s*<div class=\"wrap\">.*?</footer>", re.S)

STATIC = [
    "index.html",
    "404.html",
    "code-signing.html",
    "kalkuliator.html",
    "orhanizatsiiam.html",
    "pamiatka.html",
    "pidtrymaty.html",
    "privacy.html",
]


def apply(path: Path) -> bool:
    html = path.read_text(encoding="utf-8")
    current = "/" + path.stem if path.stem not in ("index", "404") else ""
    if _DOC_HEADER.search(html):
        html_h = _DOC_HEADER.sub(lambda _: doc_header(current), html, count=1)
    elif path.stem == "index":
        html_h = _HOME_MENU.sub(lambda _: menu("/"), html, count=1)
    else:
        html_h = html
    original, html = html, html_h
    if _SITE_FOOTER.search(html):
        new = _SITE_FOOTER.sub(lambda _: footer(), html, count=1)
    else:
        new = html.replace("</body>", footer() + "\n</body>", 1)
    if new != original:
        path.write_text(new, encoding="utf-8")
        return True
    return False


if __name__ == "__main__":
    for name in STATIC:
        changed = apply(ROOT / "site" / name)
        print(f"{name}: {'оновлено' if changed else 'без змін'}")
