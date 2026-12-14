#!/usr/bin/env python3
"""Пакет відео з відкритою ліцензією (Wikimedia Commons).

    python3 tools/packs/video_pack.py content/videos <тека-пакетів> <hub>

Для кожного запису з `content/videos/videos.json`:
1. качає оригінал з upload.wikimedia.org і звіряє SHA-256 із записаним
   (якщо файл на Commons замінили, збірка падає, а не тягне неперевірене);
2. перекодовує в MP4 H.264 до 480p з `+faststart`, щоб ролик грав на
   будь-якому телефоні й на Windows без додаткових кодеків;
3. кладе поруч субтитри WebVTT `<id>.<мова>.vtt`.

Результат: тека `<тека-пакетів>/video-first-aid/` з `videos.json`,
роликами, субтитрами і `CREDITS.md` (автор, ліцензія, оригінал, що
змінено), а `hub pack` пише manifest.json.
"""
import hashlib
import json
import shutil
import subprocess
import sys
import urllib.parse
import urllib.request
from datetime import date
from pathlib import Path

PACK_ID = "video-first-aid"
UA = {"User-Agent": "uautonomy-packs/1 (https://uautonomy.app)"}
LICENSES = {
    "CC-BY-2.0": "https://creativecommons.org/licenses/by/2.0/",
    "CC-BY-SA-4.0": "https://creativecommons.org/licenses/by-sa/4.0/",
}
CHANGES = "Перекодовано в MP4 (H.264, до 480p), додано субтитри українською та англійською."


def commons_urls(name: str) -> tuple[str, str]:
    """Пряма адреса файлу на upload.wikimedia.org і сторінка опису."""
    under = name.replace(" ", "_")
    h = hashlib.md5(under.encode()).hexdigest()
    q = urllib.parse.quote(under)
    return (
        f"https://upload.wikimedia.org/wikipedia/commons/{h[0]}/{h[:2]}/{q}",
        f"https://commons.wikimedia.org/wiki/File:{q}",
    )


def fetch(url: str, dst: Path) -> None:
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=300) as r, open(dst, "wb") as f:
        shutil.copyfileobj(r, f)


def sha256(p: Path) -> str:
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def duration(p: Path) -> int:
    out = subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(p)],
        check=True, capture_output=True, text=True,
    ).stdout
    return round(float(out.strip()))


def transcode(src: Path, dst: Path) -> None:
    subprocess.run(
        ["ffmpeg", "-y", "-loglevel", "error", "-i", str(src),
         "-map", "0:v:0", "-map", "0:a?",
         "-vf", "scale=-2:'min(480,ih)'",
         "-c:v", "libx264", "-profile:v", "main", "-preset", "slow", "-crf", "26",
         "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "64k",
         "-movflags", "+faststart", str(dst)],
        check=True,
    )


def check_vtt(p: Path) -> None:
    text = p.read_text(encoding="utf-8")
    if not text.startswith("WEBVTT") or "-->" not in text:
        sys.exit(f"{p}: не схоже на WebVTT")


def main() -> None:
    src_dir, out, hub = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
    entries = json.loads((src_dir / "videos.json").read_text(encoding="utf-8"))
    folder = out / PACK_ID
    if folder.exists():
        shutil.rmtree(folder)
    (folder / "videos").mkdir(parents=True)
    work = out.parent / "video-work"
    work.mkdir(parents=True, exist_ok=True)
    pack, credits, licenses = [], [], set()
    for e in entries:
        url, page = commons_urls(e["source_file"])
        orig = work / e["source_file"].replace(" ", "_")
        if not orig.exists() or sha256(orig) != e["source_sha256"]:
            fetch(url, orig)
        got = sha256(orig)
        if got != e["source_sha256"]:
            sys.exit(f"{e['id']}: SHA-256 оригіналу {got} не збігається з перевіреним {e['source_sha256']}")
        mp4 = folder / "videos" / f"{e['id']}.mp4"
        transcode(orig, mp4)
        subs = {}
        for vtt in sorted(src_dir.glob(f"{e['id']}.*.vtt")):
            lang = vtt.name[len(e["id"]) + 1:-len(".vtt")]
            check_vtt(vtt)
            shutil.copyfile(vtt, folder / "videos" / vtt.name)
            subs[lang] = f"videos/{vtt.name}"
        if "uk" not in subs:
            sys.exit(f"{e['id']}: немає субтитрів українською ({e['id']}.uk.vtt)")
        if e["license"] not in LICENSES:
            sys.exit(f"{e['id']}: невідома ліцензія {e['license']}")
        licenses.add(e["license"])
        item = {k: e[k] for k in ("id", "title", "title_en", "description", "description_en", "card_ids", "author", "license") if k in e}
        item.update({
            "file": f"videos/{e['id']}.mp4",
            "subtitles": subs,
            "duration_s": duration(mp4),
            "source_url": page,
            "changes": CHANGES,
        })
        pack.append(item)
        credits.append(
            f"- **{e['title']}** (`videos/{e['id']}.mp4`). Оригінал: [{e['source_file']}]({page}), "
            f"автор: {e['author']}, ліцензія [{e['license']}]({LICENSES[e['license']]}). {CHANGES}"
        )
        print(f"{e['id']}: {orig.stat().st_size / 1e6:.1f} МБ → {mp4.stat().st_size / 1e6:.1f} МБ", file=sys.stderr)
    (folder / "videos.json").write_text(json.dumps(pack, ensure_ascii=False, indent=1), encoding="utf-8")
    (folder / "CREDITS.md").write_text(
        "# Відео в цьому пакеті\n\n"
        "Ролики взято з Wikimedia Commons під вільними ліцензіями. Права лишаються за авторами. "
        "Субтитри написала команда «Автономії» і поширює на тих самих умовах, що й ролик.\n\n"
        + "\n".join(credits) + "\n",
        encoding="utf-8",
    )
    subprocess.run(
        [hub, "pack", str(folder), "--id", PACK_ID, "--kind", "content", "--tier", "pocket",
         "--title", "Відео: перша допомога",
         "--description", "Короткі ролики без звуку з субтитрами: турнікет, тиснуча пов'язка, поштовхи в живіт. "
                           "Відкриваються з карток. З Wikimedia Commons, вільні ліцензії, автори в CREDITS.md.",
         "--version", date.today().strftime("%Y.%m.%d"),
         "--license", " AND ".join(sorted(licenses))],
        check=True,
    )


if __name__ == "__main__":
    main()
