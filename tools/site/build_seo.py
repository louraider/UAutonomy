#!/usr/bin/env python3
"""Збирає SEO- і GEO-частини сайту uautonomy.app з одного джерела.

Що робить:
- вставляє розділ «Питання й відповіді» і JSON-LD у site/index.html
  (між позначками <!-- faq:start -->…<!-- faq:end --> та
  <!-- jsonld:start -->…<!-- jsonld:end -->);
- пише site/sitemap.xml;
- пише site/llms-full.txt: увесь видимий текст сайту одним файлом для ШІ-агентів;
- збирає сторінки карток site/kartky/ з content/cards/ (див. build_cards.py).

Змінили картку в content/cards/? Запустіть цей скрипт знову.

Правте FAQ і PAGES тут, потім запустіть `python3 tools/site/build_seo.py`.
`--check` нічого не пише і падає, якщо файли на сайті відстали (так робить CI).
"""
import html
import json
import pathlib
import re
import sys
from html.parser import HTMLParser

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import build_cards  # noqa: E402
import build_shelters  # noqa: E402
import build_terms  # noqa: E402
import footer  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parents[2]
SITE = ROOT / "site"
BASE = "https://uautonomy.app"

# Сторінки, які мають бути в пошуку. Шлях → файл.
PAGES = [
    ("/", "index.html"),
    ("/privacy", "privacy.html"),
    ("/terms", "terms.html"),
    ("/code-signing", "code-signing.html"),
    ("/kalkuliator", "kalkuliator.html"),
    ("/pidtrymaty", "pidtrymaty.html"),
    ("/pamiatka", "pamiatka.html"),
    ("/rivni-tryvohy", "rivni-tryvohy.html"),
    ("/dlia-zakladiv", "dlia-zakladiv.html"),
    ("/kartky-v-kysheniu", "kartky-v-kysheniu.html"),
    ("/orhanizatsiiam", "orhanizatsiiam.html"),
    ("/en", "en/index.html"),
    ("/en/privacy", "en/privacy.html"),
    ("/en/terms", "en/terms.html"),
    ("/en/code-signing", "en/code-signing.html"),
    ("/en/calculator", "en/calculator.html"),
    ("/en/support", "en/support.html"),
    ("/en/leaflet", "en/leaflet.html"),
    ("/en/alert-levels", "en/alert-levels.html"),
    ("/en/for-businesses", "en/for-businesses.html"),
    ("/en/pocket-cards", "en/pocket-cards.html"),
    ("/en/organisations", "en/organisations.html"),
]

# Кожна відповідь має бути зрозумілою без решти сторінки: її цитують пошук і ШІ.
# Лише перевірені факти; медичні застереження не послаблювати.
FAQ = [
    (
        "Чи «Автономія» справді безкоштовна?",
        "Так. Застосунок, карти, енциклопедії й ШІ-помічник безкоштовні, без реклами "
        "і без облікових записів. Анонімну статистику застосунок надсилає лише за вашою згодою, "
        "її можна вимкнути в налаштуваннях.",
    ),
    (
        "Чи працює застосунок без інтернету і світла?",
        "Так. Термінові картки доступні одразу після встановлення. Карти областей, "
        "енциклопедії й модель ШІ треба один раз завантажити, поки є інтернет, "
        "у вкладці «Пакети». Після цього все працює без мережі на заряді телефона чи ноутбука.",
    ),
    (
        "На яких пристроях працює «Автономія»?",
        "На телефонах Android (64-бітних, приблизно з 2017 року; для старих 32-бітних є "
        "окремий APK без ШІ-помічника) і на комп'ютерах з Windows 10 і 11. "
        "Версії для iPhone ще немає. Поки що iPhone може відкрити карти в браузері "
        "через «Обмін» з телефона чи ПК в тій самій мережі Wi-Fi.",
    ),
    (
        "Скільки місця займає застосунок?",
        "Сам застосунок невеликий. Найбільше місця займають пакети, які ви обираєте самі: "
        "карта своєї області, Вікіпедія, модель ШІ. Розмір кожного пакета видно перед "
        "завантаженням, тож можна взяти лише потрібне.",
    ),
    (
        "Як працює ШІ-помічник без інтернету?",
        "Мовна модель працює просто на пристрої: на телефоні Gemma 4 E2B, на комп'ютері "
        "Gemma 4 E4B або українська MamayLM 12B, залежно від потужності. Помічник "
        "відповідає українською за матеріалами бібліотеки і показує джерело. "
        "ШІ може помилятися; на медичні питання він показує картки.",
    ),
    (
        "Звідки медичні картки і чи їх перевірив лікар?",
        "Медичні картки складено за Наказом МОЗ №441 з дослівними цитатами. Жодну ще "
        "не перевірив лікар, а картки з мінної безпеки ще не перевірив сапер, і застосунок "
        "це прямо показує. «Автономія» не замінює лікаря, рятувальників чи офіційні "
        "сповіщення. У небезпеці телефонуйте 112.",
    ),
    (
        "Чи безпечно встановлювати APK з сайту?",
        "APK і інсталятор для Windows збирає відкритий CI на GitHub з відкритого коду "
        "(Apache-2.0). Контрольні суми SHA-256 опубліковано на uautonomy.app/sha256. "
        "Кожен пакет із вмістом підписано ключем проєкту, і застосунок не прийме "
        "підмінений файл.",
    ),
    (
        "Як передати застосунок і карти іншим без інтернету?",
        "Увімкніть «Обмін»: ваш телефон чи ПК роздає застосунок і пакети через локальний "
        "Wi-Fi, а інший пристрій заходить за QR-кодом. Так можна підготувати рідних чи "
        "сусідів, коли мобільний інтернет не працює.",
    ),
]

# Те саме англійською для /en. Тримайте відповіді в парі з українськими.
FAQ_EN = [
    (
        "Is Autonomy really free?",
        "Yes. The app, maps, encyclopedias and AI assistant are free, with no ads and no accounts. "
        "The app sends anonymous statistics only with your consent, and you can turn them off in the settings.",
    ),
    (
        "Does the app work without the internet or power?",
        "Yes. The emergency cards are available straight after installation. Regional maps, encyclopedias "
        "and the AI model need to be downloaded once, while you have the internet, in the Downloads tab. "
        "After that everything works offline on your phone or laptop battery.",
    ),
    (
        "Is the app in English?",
        "Yes. The interface, all the cards, the AI assistant, reading aloud and the terms of use are in "
        "English and Ukrainian. The app picks the language of your phone or computer, and you can switch it "
        "in Settings. Street names on the maps are in English where OpenStreetMap has them, otherwise in "
        "Ukrainian; shelter addresses come from Ukrainian community data and stay in Ukrainian.",
    ),
    (
        "Which devices does Autonomy run on?",
        "Android phones (64-bit, roughly 2017 or newer; for old 32-bit phones there is a separate APK without "
        "the AI assistant) and computers with Windows 10 and 11. There is no iPhone version yet. For now an "
        "iPhone can open the maps in its browser through Share from a phone or PC on the same Wi-Fi network.",
    ),
    (
        "How much space does the app take?",
        "The app itself is small. Most of the space goes to the packs you choose yourself: the map of your "
        "region, Wikipedia, the AI model. The size of each pack is shown before you download it, so you can "
        "take only what you need.",
    ),
    (
        "How does the AI assistant work without the internet?",
        "The language model runs on the device itself: Gemma 4 E2B on a phone, Gemma 4 E4B or the Ukrainian "
        "MamayLM 12B on a computer, depending on its power. The assistant answers in English or Ukrainian "
        "from the library and shows the source. AI can make mistakes; for medical questions it shows the cards.",
    ),
    (
        "Where do the medical cards come from, and has a doctor checked them?",
        "The medical cards follow Ukraine's Ministry of Health Order No. 441 and quote it word for word. No "
        "doctor has checked them yet, and no deminer has checked the mine safety cards, and the app says so "
        "plainly. The English cards are translated from Ukrainian; if they differ, the Ukrainian original "
        "applies. Autonomy does not replace doctors, rescuers or official alerts. In danger, call 112.",
    ),
    (
        "Is it safe to install the APK from the website?",
        "The APK and the Windows installer are built by open CI on GitHub from open source code (Apache-2.0). "
        "SHA-256 checksums are published at uautonomy.app/sha256. Every content pack is signed with the "
        "project key, and the app rejects a tampered file.",
    ),
    (
        "How do I pass the app and maps to others without the internet?",
        "Turn on Share: your phone or PC gives out the app and packs over local Wi-Fi, and the other device "
        "connects by scanning a QR code. This way you can prepare family or neighbours when mobile internet "
        "is down.",
    ),
]

FEATURES = [
    "Картки «що робити зараз»: кровотеча, опіки, повітряна тривога, мінна небезпека, блекаут, вода, тепло",
    "Офлайн-карти всіх областей України, Києва і Криму на основі OpenStreetMap",
    "Українська Вікіпедія та медична енциклопедія без інтернету",
    "ШІ-помічник українською, що працює на пристрої",
    "Обмін застосунком і пакетами через локальний Wi-Fi і QR-код",
    "Підписані пакети вмісту",
]


def faq_html(faq=FAQ) -> str:
    items = []
    for q, a in faq:
        items.append(
            "        <details>\n"
            f"          <summary><h3>{html.escape(q, quote=False)}</h3></summary>\n"
            f"          <p>{html.escape(a, quote=False)}</p>\n"
            "        </details>"
        )
    return "\n".join(items)


def jsonld_en() -> str:
    """JSON-LD англійської головної: застосунок і FAQ англійською."""
    data = {
        "@context": "https://schema.org",
        "@graph": [
            {"@type": "WebPage", "@id": f"{BASE}/en#page", "url": f"{BASE}/en", "inLanguage": "en",
             "name": "Autonomy: offline emergency guide for Ukraine", "isPartOf": {"@id": f"{BASE}/#site"},
             "about": {"@id": f"{BASE}/#app"}},
            {
                "@type": "FAQPage",
                "@id": f"{BASE}/en#faq",
                "inLanguage": "en",
                "mainEntity": [
                    {"@type": "Question", "name": q,
                     "acceptedAnswer": {"@type": "Answer", "text": a}}
                    for q, a in FAQ_EN
                ],
            },
        ],
    }
    body = json.dumps(data, ensure_ascii=False, indent=1).replace("</", "<\\/")
    return f'<script type="application/ld+json">\n{body}\n</script>'


def jsonld() -> str:
    org = {"@type": "Organization", "@id": f"{BASE}/#org", "name": "Автономія",
           "url": f"{BASE}/", "logo": f"{BASE}/apple-touch-icon.png",
           "sameAs": ["https://github.com/louraider/UAutonomy", "https://t.me/uatonomy"]}
    data = {
        "@context": "https://schema.org",
        "@graph": [
            org,
            {"@type": "WebSite", "@id": f"{BASE}/#site", "url": f"{BASE}/",
             "name": "Автономія", "inLanguage": "uk", "publisher": {"@id": f"{BASE}/#org"}},
            {
                "@type": "SoftwareApplication",
                "@id": f"{BASE}/#app",
                "name": "Автономія",
                "alternateName": "UAutonomy",
                "description": "Безкоштовна офлайн-бібліотека для українців: картки «що робити зараз», "
                               "офлайн-карти України, енциклопедії та ШІ-помічник українською. "
                               "Працює без інтернету і світла.",
                "url": f"{BASE}/",
                "applicationCategory": "ReferenceApplication",
                "operatingSystem": "Android, Windows 10, Windows 11",
                "inLanguage": ["uk", "en"],
                "isAccessibleForFree": True,
                "offers": {"@type": "Offer", "price": "0", "priceCurrency": "UAH"},
                "downloadUrl": [f"{BASE}/android", f"{BASE}/store", f"{BASE}/windows"],
                "license": "https://www.apache.org/licenses/LICENSE-2.0",
                "codeRepository": "https://github.com/louraider/UAutonomy",
                "featureList": FEATURES,
                "screenshot": f"{BASE}/og.png",
                "publisher": {"@id": f"{BASE}/#org"},
            },
            {
                "@type": "FAQPage",
                "@id": f"{BASE}/#faq",
                "mainEntity": [
                    {"@type": "Question", "name": q,
                     "acceptedAnswer": {"@type": "Answer", "text": a}}
                    for q, a in FAQ
                ],
            },
        ],
    }
    body = json.dumps(data, ensure_ascii=False, indent=1)
    # </script> усередині JSON зламав би сторінку.
    body = body.replace("</", "<\\/")
    return f'<script type="application/ld+json">\n{body}\n</script>'


def replace_between(text: str, name: str, content: str) -> str:
    start, end = f"<!-- {name}:start -->", f"<!-- {name}:end -->"
    pattern = re.compile(re.escape(start) + ".*?" + re.escape(end), re.S)
    if not pattern.search(text):
        sys.exit(f"немає позначок {start} / {end}")
    return pattern.sub(lambda m: f"{start}\n{content}\n{end}", text, count=1)


def sitemap() -> str:
    urls = "\n".join(
        f"  <url><loc>{BASE}{path}</loc></url>" for path, _ in PAGES
    )
    return (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
        f"{urls}\n</urlset>\n"
    )


class TextOf(HTMLParser):
    """Видимий текст <main> сторінки, з абзацами, заголовками і посиланнями Markdown."""

    BLOCKS = {"p", "li", "h1", "h2", "h3", "summary", "div", "section", "ol", "ul", "details"}
    SKIP = {"script", "style", "svg", "nav"}

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.out, self.buf, self.skip, self.inside, self.prefix = [], [], 0, 0, ""
        self._href = None

    def flush(self):
        line = re.sub(r"\s+", " ", "".join(self.buf)).strip()
        if line:
            self.out.append(self.prefix + line)
        self.buf, self.prefix = [], ""

    def handle_starttag(self, tag, attrs):
        if tag in self.SKIP:
            self.skip += 1
        if tag == "main":
            self.inside += 1
        if tag in self.BLOCKS:
            self.flush()
            self.prefix = {"h1": "# ", "h2": "## ", "h3": "### ", "li": "- "}.get(tag, "")
        if tag == "a" and self.inside and not self.skip:
            href = dict(attrs).get("href", "")
            if href.startswith("/") and not href.startswith("//"):
                href = BASE + href
            self.buf.append("[")
            self._href = href

    def handle_endtag(self, tag):
        if tag == "a" and self.inside and not self.skip and self._href is not None:
            self.buf.append(f"]({self._href})")
            self._href = None
        if tag in self.BLOCKS:
            self.flush()
        if tag in self.SKIP:
            self.skip -= 1
        if tag == "main":
            self.flush()
            self.inside -= 1

    def handle_data(self, data):
        if self.inside and not self.skip:
            self.buf.append(data)


def page_text(source: str) -> str:
    parser = TextOf()
    parser.feed(source)
    parser.flush()
    return "\n\n".join(parser.out)


def llms_full(index_html: str, generated: dict) -> str:
    title = re.search(r"<title>(.*?)</title>", index_html).group(1)
    desc = html.unescape(re.search(r'<meta name="description" content="(.*?)">', index_html).group(1))
    parts = [f"# {html.unescape(title)}", f"> {desc}",
             "Цей файл зібрано автоматично з тексту сторінок uautonomy.app "
             "(tools/site/build_seo.py). Короткий опис: " + BASE + "/llms.txt"]
    for path, name in PAGES:
        if name == "index.html":
            text = index_html
        elif SITE / name in generated:
            text = generated[SITE / name]
        else:
            text = (SITE / name).read_text(encoding="utf-8")
        parts.append(f"---\n\nСторінка: {BASE}{path}\n\n{page_text(text)}")
    return "\n\n".join(parts) + "\n"


def main() -> None:
    check = "--check" in sys.argv[1:]
    index_path = SITE / "index.html"
    index = index_path.read_text(encoding="utf-8")
    new_index = replace_between(index, "faq", faq_html())
    new_index = replace_between(new_index, "jsonld", jsonld())
    en_path = SITE / "en/index.html"
    en_index = replace_between(en_path.read_text(encoding="utf-8"), "faq", faq_html(FAQ_EN))
    en_index = replace_between(en_index, "jsonld", jsonld_en())
    card_files, card_pages = build_cards.build()
    PAGES.extend(card_pages)
    shelter_files, shelter_pages = build_shelters.build()
    PAGES.extend(shelter_pages)
    terms_files = build_terms.build()
    outputs = dict(card_files)
    outputs.update(shelter_files)
    outputs.update(terms_files)
    # Статичні сторінки: спільні шапка, підвал і блок мови (footer.py).
    fresh = {index_path: new_index, en_path: en_index}
    for name, current in footer.STATIC.items():
        path = SITE / name
        text = fresh.get(path) or path.read_text(encoding="utf-8")
        outputs[path] = footer.render(text, current)
    new_index = outputs[index_path]
    card_files = {**card_files, **shelter_files, **terms_files, en_path: outputs[en_path]}
    outputs[SITE / "sitemap.xml"] = sitemap()
    outputs[SITE / "llms-full.txt"] = llms_full(new_index, card_files)
    stale = []
    for path, content in outputs.items():
        current = path.read_text(encoding="utf-8") if path.exists() else None
        if current != content:
            stale.append(path.relative_to(ROOT))
            if not check:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(content, encoding="utf-8")
    if check and stale:
        sys.exit("Застарілі файли сайту: " + ", ".join(map(str, stale))
                 + ". Запустіть python3 tools/site/build_seo.py")
    print("оновлено: " + ", ".join(map(str, stale)) if stale else "усе актуальне")


if __name__ == "__main__":
    main()
