"""Спільний підвал українських сторінок сайту.

Раніше кожна сторінка мала свій набір посилань (від 2 до 12), і сайт
виглядав зібраним з різних частин. Генератори (build_cards, build_terms,
build_shelters) беруть підвал звідси, а статичні сторінки оновлює
`python3 tools/site/footer.py`.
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
    if _SITE_FOOTER.search(html):
        new = _SITE_FOOTER.sub(lambda _: footer(), html, count=1)
    else:
        new = html.replace("</body>", footer() + "\n</body>", 1)
    if new != html:
        path.write_text(new, encoding="utf-8")
        return True
    return False


if __name__ == "__main__":
    for name in STATIC:
        changed = apply(ROOT / "site" / name)
        print(f"{name}: {'оновлено' if changed else 'без змін'}")
