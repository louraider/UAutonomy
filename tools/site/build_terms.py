#!/usr/bin/env python3
"""Збирає site/terms.html і site/en/terms.html з app/assets/legal/terms_uk.md
і terms_en.md.

Один текст умов для застосунку і сайту: правте Markdown, потім запустіть
`python3 tools/site/build_terms.py`. Редакцію беремо з app/lib/legal/terms.dart.
"""
import html
import pathlib
import re

from footer import doc_header, footer, head_lang

GEMMA_LINKS = {
    "uk": 'Повні тексти англійською: <a href="https://ai.google.dev/gemma/terms">Gemma Terms of Use</a>, '
          '<a href="https://ai.google.dev/gemma/prohibited_use_policy">Gemma Prohibited Use Policy</a>',
    "en": 'Full texts: <a href="https://ai.google.dev/gemma/terms">Gemma Terms of Use</a>, '
          '<a href="https://ai.google.dev/gemma/prohibited_use_policy">Gemma Prohibited Use Policy</a>',
}

ROOT = pathlib.Path(__file__).resolve().parents[2]
DART = ROOT / "app/lib/legal/terms.dart"
LANGS = {
    "uk": (ROOT / "app/assets/legal/terms_uk.md", ROOT / "site/terms.html", "/terms"),
    "en": (ROOT / "app/assets/legal/terms_en.md", ROOT / "site/en/terms.html", "/en/terms"),
}

LINKS = {
    "ai.google.dev/gemma/terms": "https://ai.google.dev/gemma/terms",
    "ai.google.dev/gemma/prohibited_use_policy": "https://ai.google.dev/gemma/prohibited_use_policy",
    "github.com/louraider/UAutonomy/issues": "https://github.com/louraider/UAutonomy/issues",
    "uautonomy.app/en/terms": "https://uautonomy.app/en/terms",
    "uautonomy.app/en/privacy": "/en/privacy",
    "uautonomy.app/terms": "https://uautonomy.app/terms",
    "uautonomy.app/privacy": "/privacy",
}


def inline(s: str) -> str:
    s = html.escape(s, quote=False)
    s = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", s)
    for text, url in LINKS.items():
        s = re.sub(rf"(?<![\w/.]){re.escape(text)}(?![\w/])", f'<a href="{url}">{text}</a>', s)
    return s


def body(md: str) -> str:
    out, para, items = [], [], []

    def flush():
        if para:
            out.append(f"<p>{inline(' '.join(para))}</p>")
            para.clear()
        if items:
            out.append("<ul>\n" + "\n".join(f"  <li>{inline(i)}</li>" for i in items) + "\n</ul>")
            items.clear()

    for raw in md.splitlines():
        line = raw.strip()
        if not line:
            flush()
            continue
        m = re.match(r"^(#{1,3})\s+(.*)$", line)
        if m:
            flush()
            lvl = len(m.group(1))
            out.append(f"<h{lvl}>{inline(m.group(2))}</h{lvl}>")
        elif line.startswith("- "):
            if para:
                flush()
            items.append(line[2:])
        else:
            if items:
                flush()
            para.append(line)
    flush()
    return "\n".join(out)


def render(lang: str) -> tuple:
    """(файл, вміст) сторінки умов потрібною мовою."""
    md, out, path = LANGS[lang]
    version = re.search(r"termsVersion = '([^']+)'", DART.read_text()).group(1)
    t = TEXT[lang]
    page = (TEMPLATE.replace("{{VERSION}}", version).replace("{{BODY}}", body(md.read_text()))
            .replace("{{FOOTER}}", footer(GEMMA_LINKS[lang], current=path))
            .replace("{{HEADER}}", doc_header(path)).replace("{{LANG}}", head_lang(path))
            .replace("{{SRC}}", md.name))
    for k, v in t.items():
        page = page.replace("{{" + k + "}}", v)
    return out, page


def build() -> dict:
    return dict(render(lang) for lang in LANGS)


def main():
    for out, page in build().items():
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(page)
        print(f"{out.relative_to(ROOT)}: оновлено")


TEXT = {
    "uk": {"HTML_LANG": "uk", "TITLE": "Умови використання · Автономія",
           "DESC": "Умови використання застосунку «Автономія»: медичне застереження, обмеження використання "
                   "моделей ШІ (Gemma), ліцензії і дані.",
           "URL": "https://uautonomy.app/terms", "SKIP": "До змісту"},
    "en": {"HTML_LANG": "en", "TITLE": "Terms of use · Autonomy",
           "DESC": "Terms of use of the Autonomy app: medical disclaimer, restrictions on the use of AI models "
                   "(Gemma), licences and data.",
           "URL": "https://uautonomy.app/en/terms", "SKIP": "Skip to content"},
}


TEMPLATE = """<!doctype html>
<!-- Згенеровано tools/site/build_terms.py з app/assets/legal/{{SRC}}. Не правте вручну. -->
<html lang="{{HTML_LANG}}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>{{TITLE}}</title>
<meta name="description" content="{{DESC}}">
<link rel="canonical" href="{{URL}}">
<meta name="theme-color" content="#1F4FD1">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<link rel="stylesheet" href="/style.css">
{{LANG}}
<script src="/ga.js"></script>
</head>
<body>
<a class="skip" href="#main">{{SKIP}}</a>
{{HEADER}}
<main id="main" class="wrap doc" data-terms-version="{{VERSION}}">
{{BODY}}
</main>
{{FOOTER}}
</body>
</html>
"""

if __name__ == "__main__":
    main()
