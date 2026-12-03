#!/usr/bin/env python3
"""Збирає вшитий базовий пакет із теки content/.

Читає content/cards/*.json (масиви карток) і content/articles/**/*.md
та пише core/crates/uautonomy-core/assets/base/{cards,articles,sources}.json.
sources.json — короткі назви джерел за id: застосунок показує їх замість
внутрішніх ідентифікаторів (`moz-441` → «Наказ МОЗ № 441 (2022)»).
Ядро вбудовує ці файли в застосунок і хаб (include_str!).

    python3 tools/build_base_pack.py [--content content] [--check]
    python3 tools/build_base_pack.py --stamp-translations

--check: лише перевірити (для CI), нічого не писати.

Переклади карток лежать у content/translations/<мова>/cards.json і
потрапляють у картку полем `en`. Кожен переклад зберігає `uk_hash`: відбиток
українського тексту, з якого перекладали. Змінили українську картку —
збірка падає, доки не оновите переклад і не перепишете відбитки
(--stamp-translations). Так медична картка не розійдеться з перекладом.
"""
import argparse
import hashlib
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "core/crates/uautonomy-core/assets/base"
CATEGORIES = {"first_aid", "civil_protection", "mine_safety", "household", "communication"}
REQUIRED = ("id", "category", "title", "steps", "source")
# Мови перекладу: поле в картці → тека в content/translations.
LANGS = ("en",)


def uk_hash(card: dict) -> str:
    """Відбиток того, що перекладаємо: назва, підсумок, кроки, застереження."""
    src = [card["title"], card.get("summary"), card["steps"], card.get("warnings", [])]
    raw = json.dumps(src, ensure_ascii=False, separators=(",", ":"))
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()[:16]


def apply_translations(content: pathlib.Path, cards: list, stamp: bool, errors: list) -> None:
    by_id = {c["id"]: c for c in cards}
    for lang in LANGS:
        f = content / "translations" / lang / "cards.json"
        if not f.exists():
            continue
        tr = json.loads(f.read_text(encoding="utf-8"))
        for cid, t in tr.items():
            c = by_id.get(cid)
            where = f"translations/{lang}/cards.json: {cid}"
            if c is None:
                errors.append(f"{where}: такої картки немає")
                continue
            if len(t.get("steps", [])) != len(c["steps"]):
                errors.append(f"{where}: кроків {len(t.get('steps', []))}, в оригіналі {len(c['steps'])}")
            if len(t.get("warnings", [])) != len(c.get("warnings", [])):
                errors.append(f"{where}: застережень {len(t.get('warnings', []))}, в оригіналі {len(c.get('warnings', []))}")
            if not t.get("title"):
                errors.append(f"{where}: бракує title")
            h = uk_hash(c)
            if stamp:
                t["uk_hash"] = h
            elif t.get("uk_hash") != h:
                errors.append(
                    f"{where}: українську картку змінили після перекладу. Оновіть переклад "
                    "і запустіть tools/build_base_pack.py --stamp-translations"
                )
            c[lang] = {k: t[k] for k in ("title", "summary", "steps", "warnings", "tags") if k in t}
        if stamp:
            f.write_text(json.dumps(tr, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


def main() -> int:
    # Консоль Windows у CI — cp1252; друкуємо українською в UTF-8.
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser()
    ap.add_argument("--content", default=str(ROOT / "content"))
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--stamp-translations", action="store_true",
                    help="записати відбитки українського тексту в переклади (після їх оновлення)")
    a = ap.parse_args()
    content = pathlib.Path(a.content)
    errors = []
    cards, ids = [], set()
    for f in sorted((content / "cards").glob("*.json")):
        for c in json.loads(f.read_text(encoding="utf-8")):
            missing = [k for k in REQUIRED if k not in c]
            if missing:
                errors.append(f"{f.name}: {c.get('id')}: бракує {missing}")
                continue
            if c["category"] not in CATEGORIES:
                errors.append(f"{f.name}: {c['id']}: невідома категорія {c['category']}")
            if c["id"] in ids:
                errors.append(f"{f.name}: повторний id {c['id']}")
            ids.add(c["id"])
            cards.append(c)
    apply_translations(content, cards, a.stamp_translations, errors)
    articles = []
    for f in sorted((content / "articles").glob("**/*.md")):
        aid = f.stem
        if aid in ids:
            errors.append(f"{f}: id {aid} уже зайнятий карткою")
        articles.append([aid, f.read_text(encoding="utf-8")])
    sources = {}
    for s in json.loads((content / "sources.json").read_text(encoding="utf-8")):
        sources[s["id"]] = s.get("short") or s["title"]
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    if not cards:
        print("content/cards порожня: лишаю демонстраційні картки", file=sys.stderr)
        return 0
    translated = sum(1 for c in cards if "en" in c)
    print(f"{len(cards)} карток ({translated} з перекладом англійською), {len(articles)} статей")
    if not a.check:
        OUT.mkdir(parents=True, exist_ok=True)
        (OUT / "cards.json").write_text(json.dumps(cards, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
        (OUT / "articles.json").write_text(json.dumps(articles, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
        (OUT / "sources.json").write_text(json.dumps(sources, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
