#!/usr/bin/env python3
"""Опис випуску з CHANGELOG.md: лише те, чого не було в попередньому випуску.

    python3 tools/release/notes.py [попередній-тег]

Номер збірки відомий лише в CI, тож у CHANGELOG.md немає номерів: пункти
згруповано за датами, а скрипт бере ті, яких немає у файлі на попередньому
тегу. Без тегу або без файла на ньому бере найновіший розділ.
"""
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]


def sections(text):
    """[(заголовок, [пункти])], продовження пункту приєднується до нього."""
    out = []
    for line in text.splitlines():
        if line.startswith("## "):
            out.append((line[3:].strip(), []))
        elif out and line.startswith("- "):
            out[-1][1].append(line[2:].strip())
        elif out and out[-1][1] and line.startswith("  "):
            out[-1][1][-1] += " " + line.strip()
    return out


def new_items(now, before):
    cur = sections(now)
    if before is None:
        return cur[0][1] if cur else []
    old = {i for _, items in sections(before) for i in items}
    return [i for _, items in cur for i in items if i not in old]


def at_tag(tag):
    r = subprocess.run(["git", "show", f"{tag}:CHANGELOG.md"], cwd=ROOT, capture_output=True)
    return r.stdout.decode("utf-8") if r.returncode == 0 else None


def main():
    tag = sys.argv[1] if len(sys.argv) > 1 else ""
    now = (ROOT / "CHANGELOG.md").read_text(encoding="utf-8")
    items = new_items(now, at_tag(tag) if tag else None)
    if not items:
        print("::warning::у CHANGELOG.md немає нових пунктів", file=sys.stderr)
        items = ["Дрібні виправлення."]
    print("\n".join(f"- {i}" for i in items))


if __name__ == "__main__":
    main()
