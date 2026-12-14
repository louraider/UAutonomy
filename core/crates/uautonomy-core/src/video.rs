//! Відео з пакетів вмісту.
//!
//! Пакет з відео — звичайний пакет `content` з файлом `videos.json` і самими
//! роликами (MP4) та субтитрами (WebVTT) поруч. Ролики прив'язуються до
//! карток через `card_ids`: картка показує кнопку «Відео», а сам ролик
//! лише ілюструє кроки, які вже є в картці текстом.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

use crate::pack::is_safe_rel_path;

/// Запис у `videos.json`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Video {
    pub id: String,
    pub title: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub title_en: Option<String>,
    #[serde(default)]
    pub description: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub description_en: Option<String>,
    /// Шлях до ролика всередині пакета.
    pub file: String,
    /// Субтитри WebVTT за мовою: `{"uk": "videos/x.uk.vtt"}`.
    #[serde(default)]
    pub subtitles: BTreeMap<String, String>,
    #[serde(default)]
    pub duration_s: u32,
    /// Картки, до яких ролик показується.
    #[serde(default)]
    pub card_ids: Vec<String>,
    /// Автор і ліцензія оригіналу: їх видно під роликом.
    pub author: String,
    pub license: String,
    /// Сторінка оригіналу.
    pub source_url: String,
    /// Що змінено відносно оригіналу (CC BY вимагає це вказати).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub changes: Option<String>,
}

/// Ролик зі встановленого пакета з абсолютними шляхами до файлів.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InstalledVideo {
    pub pack_id: String,
    pub video: Video,
    pub file: PathBuf,
    pub subtitles: BTreeMap<String, PathBuf>,
}

/// Розбирає `videos.json` і перевіряє, що всі шляхи безпечні й ведуть на
/// файли пакета (`files` — шляхи з маніфесту).
pub fn parse(
    json: &str,
    pack_id: &str,
    dir: &Path,
    files: &[&str],
) -> Result<Vec<InstalledVideo>, crate::Error> {
    let list: Vec<Video> = serde_json::from_str(json)?;
    let known = |p: &str| is_safe_rel_path(p) && files.contains(&p);
    let mut out = Vec::new();
    for v in list {
        if v.id.is_empty() || v.title.trim().is_empty() {
            return Err(crate::Error::Invalid("відео без id або назви".into()));
        }
        if !known(&v.file) {
            return Err(crate::Error::Invalid(format!(
                "відео {}: файла {} немає в пакеті",
                v.id, v.file
            )));
        }
        let mut subs = BTreeMap::new();
        for (lang, p) in &v.subtitles {
            if !known(p) {
                return Err(crate::Error::Invalid(format!(
                    "відео {}: субтитрів {p} немає в пакеті",
                    v.id
                )));
            }
            subs.insert(lang.clone(), dir.join(p));
        }
        out.push(InstalledVideo {
            pack_id: pack_id.to_string(),
            file: dir.join(&v.file),
            subtitles: subs,
            video: v,
        });
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    const JSON: &str = r#"[{"id":"tq","title":"Джгут","file":"videos/tq.mp4",
        "subtitles":{"uk":"videos/tq.uk.vtt"},"duration_s":34,"card_ids":["fa-bleeding"],
        "author":"Dctrzl","license":"CC-BY-2.0","source_url":"https://commons.wikimedia.org/wiki/File:X.webm"}]"#;

    #[test]
    fn parses_and_resolves_paths() {
        let v = parse(
            JSON,
            "video-first-aid",
            Path::new("/p"),
            &["videos/tq.mp4", "videos/tq.uk.vtt"],
        )
        .unwrap();
        assert_eq!(v.len(), 1);
        assert_eq!(v[0].file, Path::new("/p/videos/tq.mp4"));
        assert_eq!(v[0].subtitles["uk"], Path::new("/p/videos/tq.uk.vtt"));
        assert_eq!(v[0].video.card_ids, ["fa-bleeding"]);
    }

    #[test]
    fn rejects_files_outside_pack() {
        assert!(parse(JSON, "p", Path::new("/p"), &["videos/tq.mp4"]).is_err());
        let evil = JSON.replace("videos/tq.mp4", "../../etc/passwd");
        assert!(parse(
            &evil,
            "p",
            Path::new("/p"),
            &["../../etc/passwd", "videos/tq.uk.vtt"]
        )
        .is_err());
    }
}
