//! Локальний Wi-Fi-сервер: телефон, ПК чи хаб роздає бібліотеку іншим
//! пристроям у тій самій мережі (точка доступу телефона, домашній роутер).
//! Інші телефони відкривають адресу з QR-коду у браузері або в застосунку
//! «Автономія» й можуть завантажити пакети та сам застосунок (APK).
//!
//! Сервер лише читає: нічого не приймає й не змінює. Без TLS, бо працює
//! без інтернету в локальній мережі.
//!
//! Телефон чи ПК роздає з кодом сеансу: адреса в QR-коді має вигляд
//! `http://<ip>:<порт>/s/<код>/`, а без коду сервер нічого не віддає. Так
//! сусід у тій самій мережі не відкриє бібліотеку, просто перебравши адреси.
//! Браузер після першого входу запам'ятовує код у cookie, застосунок
//! передає його в шляху. Хаб для всіх охочих працює без коду.

use std::fs;
use std::io::{Read, Seek, SeekFrom, Write};
use std::net::IpAddr;
use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, RwLock};
use std::thread::JoinHandle;

use serde::Serialize;
use tiny_http::{Header, Method, Request, Response, ResponseBox, Server, StatusCode};

use crate::pack::{is_safe_id, is_safe_rel_path, Catalog, PackKind};
use crate::pmtiles::open_shared;
use crate::search::Library;
use crate::store::PackStore;
use crate::webmap::{self, MapInfo};

pub const DEFAULT_PORT: u16 = 8642;

/// Що роздає сервер.
pub struct ShareState {
    pub store: PackStore,
    pub library: Library,
    /// Теки з інсталяторами застосунку (APK, Windows-zip), що роздаються як `/app/<файл>`.
    pub app_files: Vec<PathBuf>,
    /// Назва пристрою для заголовка сторінки.
    pub device_name: String,
    /// Код сеансу, без якого сервер нічого не віддає. `None` — відкритий
    /// доступ (хаб).
    pub session: Option<String>,
}

/// Новий випадковий код сеансу: 8 знаків без схожих на вигляд (0/o, 1/l/i).
pub fn new_session_code() -> String {
    use std::collections::hash_map::RandomState;
    use std::hash::{BuildHasher, Hasher};
    const ABC: &[u8] = b"abcdefghjkmnpqrstuvwxyz23456789";
    // RandomState бере ключ із генератора випадкових чисел системи.
    let mut code = String::with_capacity(8);
    let mut n = 0u64;
    for i in 0..8u64 {
        if i % 4 == 0 {
            let mut h = RandomState::new().build_hasher();
            h.write_u64(i);
            h.write_u128(
                std::time::SystemTime::now()
                    .duration_since(std::time::UNIX_EPOCH)
                    .map(|d| d.as_nanos())
                    .unwrap_or_default(),
            );
            n = h.finish();
        }
        code.push(ABC[(n % ABC.len() as u64) as usize] as char);
        n /= ABC.len() as u64;
    }
    code
}

const SESSION_COOKIE: &str = "ua_s";

impl ShareState {
    pub fn new(store: PackStore, library: Library) -> Self {
        ShareState {
            store,
            library,
            app_files: Vec::new(),
            device_name: "Автономія".into(),
            session: None,
        }
    }

    /// Назва пристрою, яку варто показати людям, або `None`, якщо вона
    /// нічого не каже: Android та iOS повертають «localhost».
    pub fn device_label(&self) -> Option<&str> {
        let n = self.device_name.trim();
        let generic = n.is_empty() || n.eq_ignore_ascii_case("localhost") || n == "Автономія";
        (!generic).then_some(n)
    }
}

pub struct ShareServer {
    server: Arc<Server>,
    state: Arc<RwLock<ShareState>>,
    port: u16,
    workers: Vec<JoinHandle<()>>,
}

impl ShareServer {
    /// `port = 0` — будь-який вільний.
    pub fn start(state: Arc<RwLock<ShareState>>, port: u16) -> Result<ShareServer, crate::Error> {
        let server =
            Server::http(("0.0.0.0", port)).map_err(|e| crate::Error::Network(e.to_string()))?;
        let port = server
            .server_addr()
            .to_ip()
            .map(|a| a.port())
            .ok_or_else(|| crate::Error::Network("невідома адреса".into()))?;
        let server = Arc::new(server);
        let shared = state.clone();
        let sending = Arc::new(AtomicUsize::new(0));
        let workers = (0..4)
            .map(|_| {
                let s = server.clone();
                let st = state.clone();
                let sending = sending.clone();
                std::thread::spawn(move || {
                    for req in s.incoming_requests() {
                        handle(&st, &sending, req);
                    }
                })
            })
            .collect();
        Ok(ShareServer {
            server,
            state: shared,
            port,
            workers,
        })
    }

    pub fn port(&self) -> u16 {
        self.port
    }

    /// Адреси, які можна показати в QR-коді.
    pub fn urls(&self) -> Vec<String> {
        let prefix = session_prefix(self.state.read().unwrap().session.as_deref());
        local_ips()
            .into_iter()
            .map(|ip| format!("http://{ip}:{}/{prefix}", self.port))
            .collect()
    }

    /// Перестає приймати нові запити й одразу повертається. Файли, які хтось
    /// уже завантажує, досилаються у фоні: обірваний пакет довелося б
    /// завантажувати знову.
    pub fn stop(self) {
        for _ in &self.workers {
            self.server.unblock();
        }
        for w in self.workers {
            let _ = w.join();
        }
    }
}

/// IPv4-адреси локальної мережі, найімовірніша першою.
///
/// Першою йде адреса, через яку йде маршрут за замовчуванням (справжня
/// Wi-Fi чи Ethernet-мережа). Віртуальні адаптери (WSL, Hyper-V, VirtualBox,
/// VMware, Docker, VPN) — останніми: інший телефон до них не дістанеться.
pub fn local_ips() -> Vec<IpAddr> {
    let ifaces: Vec<(String, IpAddr)> = if_addrs::get_if_addrs()
        .unwrap_or_default()
        .into_iter()
        .filter(|i| !i.is_loopback())
        .map(|i| (i.name.clone(), i.ip()))
        .filter(|(_, ip)| ip.is_ipv4())
        .collect();
    rank_ips(ifaces, default_route_ip())
}

/// Локальна адреса маршруту за замовчуванням. UDP `connect` нічого не
/// надсилає, лише вибирає інтерфейс; без мережі повертає `None`.
fn default_route_ip() -> Option<IpAddr> {
    let s = std::net::UdpSocket::bind("0.0.0.0:0").ok()?;
    s.connect("192.0.2.1:9").ok()?;
    let ip = s.local_addr().ok()?.ip();
    (!ip.is_unspecified() && !ip.is_loopback()).then_some(ip)
}

/// Тунелі VPN: навіть як маршрут за замовчуванням інший телефон до них не дістанеться.
fn is_vpn_iface(name: &str) -> bool {
    let n = name.to_lowercase();
    [
        "tailscale",
        "zerotier",
        "wireguard",
        "tun",
        "tap",
        "utun",
        "vpn",
    ]
    .iter()
    .any(|v| n.contains(v))
}

fn is_virtual_iface(name: &str) -> bool {
    let n = name.to_lowercase();
    // Hyper-V: «vEthernet (WSL…)» і «vEthernet (Default Switch)» — внутрішні
    // NAT-мережі, а зовнішній комутатор («vEthernet (New Virtual Switch)»)
    // місток на справжню мережеву карту: це і є адреса в локальній мережі.
    if n.starts_with("vethernet") {
        return n.contains("wsl") || n.contains("default switch") || is_vpn_iface(&n);
    }
    [
        "wsl",
        "hyper-v",
        "virtualbox",
        "vboxnet",
        "vmware",
        "vmnet",
        "docker",
        "br-",
        "veth",
        "virbr",
        "tailscale",
        "zerotier",
        "wireguard",
        "tun",
        "tap",
        "utun",
        "loopback",
        "npcap",
        "bluetooth",
    ]
    .iter()
    .any(|v| n.contains(v))
}

fn rank_ips(ifaces: Vec<(String, IpAddr)>, default: Option<IpAddr>) -> Vec<IpAddr> {
    let mut v: Vec<(u8, IpAddr)> = ifaces
        .into_iter()
        .filter_map(|(name, ip)| {
            let IpAddr::V4(v4) = ip else { return None };
            if v4.is_link_local() || v4.is_unspecified() {
                return None;
            }
            let o = v4.octets();
            let rank = if Some(ip) == default && !is_vpn_iface(&name) {
                0
            } else if is_virtual_iface(&name) {
                9
            } else if o[0] == 192 && o[1] == 168 {
                1
            } else if o[0] == 10 {
                2
            } else if v4.is_private() {
                3 // 172.16–31: часто віртуальні мережі
            } else {
                5
            };
            Some((rank, ip))
        })
        .collect();
    v.sort_by_key(|(r, _)| *r);
    // Внутрішні мережі (WSL, Hyper-V Default Switch, Docker) лише плутають
    // людину: показуємо їх, тільки коли справжньої мережі немає.
    if v.iter().any(|(r, _)| *r < 9) {
        v.retain(|(r, _)| *r < 9);
    }
    let mut out: Vec<IpAddr> = Vec::new();
    for (_, ip) in v {
        if !out.contains(&ip) {
            out.push(ip);
        }
    }
    out
}

/// Частина адреси з кодом сеансу: `s/<код>/` або нічого.
fn session_prefix(session: Option<&str>) -> String {
    session.map(|c| format!("s/{c}/")).unwrap_or_default()
}

/// Чи є в запиті cookie з кодом сеансу.
fn has_session_cookie(req: &Request, code: &str) -> bool {
    req.headers()
        .iter()
        .filter(|h| h.field.equiv("Cookie"))
        .flat_map(|h| h.value.as_str().split(';'))
        .filter_map(|kv| kv.trim().split_once('='))
        .any(|(k, v)| k == SESSION_COOKIE && v == code)
}

fn header(k: &str, v: &str) -> Header {
    Header::from_bytes(k.as_bytes(), v.as_bytes()).expect("коректний заголовок")
}

fn text(code: u16, mime: &str, body: String) -> ResponseBox {
    Response::from_string(body)
        .with_status_code(code)
        .with_header(header("Content-Type", mime))
        .boxed()
}

fn json<T: Serialize>(v: &T) -> ResponseBox {
    text(
        200,
        "application/json; charset=utf-8",
        serde_json::to_string(v).unwrap_or_else(|_| "null".into()),
    )
}

fn forbidden() -> ResponseBox {
    text(
        403,
        "text/html; charset=utf-8",
        page(
            "Потрібен код",
            "<p>Ця адреса працює лише з кодом. Відскануйте QR-код на екрані «Обмін» \
             ще раз або перепишіть адресу повністю, разом із частиною після «/s/».</p>",
        ),
    )
}

fn not_found() -> ResponseBox {
    text(404, "text/plain; charset=utf-8", "Не знайдено".into())
}

/// Відповідь, більшу за це, надсилаємо у власному потоці: повільний телефон
/// забирає її хвилинами. Менша вміщається в буфер сокета одразу.
const INLINE_BYTES: usize = 64 * 1024;

/// Скільки великих відповідей надсилаємо одночасно.
const MAX_SENDING: usize = 64;

/// Дописує до відповіді `Connection: close` одразу після рядка статусу:
/// `tiny_http` сам цього заголовка додати не дає.
struct ClosingWriter<W> {
    inner: W,
    status_line_sent: bool,
}

impl<W: Write> Write for ClosingWriter<W> {
    fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
        if self.status_line_sent {
            return self.inner.write(buf);
        }
        let Some(end) = buf.iter().position(|b| *b == b'\n') else {
            return self.inner.write(buf);
        };
        self.inner.write_all(&buf[..=end])?;
        self.inner.write_all(b"Connection: close\r\n")?;
        self.status_line_sent = true;
        Ok(end + 1)
    }

    fn flush(&mut self) -> std::io::Result<()> {
        self.inner.flush()
    }
}

/// Надсилає відповідь і просить закрити з'єднання. `tiny_http` не закриває
/// відкритих з'єднань, коли сервер вимикають. Браузер, який тримав таке
/// з'єднання, після нового ввімкнення слав у нього запит, а відповідати вже
/// не було кому.
fn respond(req: Request, resp: ResponseBox) {
    let version = req.http_version().clone();
    let headers = req.headers().to_vec();
    let head_only = *req.method() == Method::Head;
    let mut w = ClosingWriter {
        inner: req.into_writer(),
        status_line_sent: false,
    };
    // Інший бік міг уже піти: тоді надсилати нікому.
    let _ = resp.raw_print(&mut w, version, &headers, head_only, None);
    let _ = w.flush();
}

/// Готує відповідь під замком стану, а надсилає вже без нього: інакше одне
/// повільне завантаження тримало б бібліотеку, доки інший телефон не
/// забере весь файл, і встановлення пакетів та «Зупинити» чекали б.
fn handle(state: &RwLock<ShareState>, sending: &Arc<AtomicUsize>, req: Request) {
    let resp = {
        let st = state.read().unwrap();
        answer(&st, &req)
    };
    if resp.data_length().is_some_and(|n| n <= INLINE_BYTES) {
        respond(req, resp);
        return;
    }
    if sending.fetch_add(1, Ordering::SeqCst) >= MAX_SENDING {
        sending.fetch_sub(1, Ordering::SeqCst);
        respond(
            req,
            text(
                503,
                "text/plain; charset=utf-8",
                "Забагато завантажень одночасно. Спробуйте за хвилину.".into(),
            )
            .with_header(header("Retry-After", "60"))
            .boxed(),
        );
        return;
    }
    let sending = sending.clone();
    std::thread::spawn(move || {
        respond(req, resp);
        sending.fetch_sub(1, Ordering::SeqCst);
    });
}

fn answer(st: &ShareState, req: &Request) -> ResponseBox {
    if *req.method() != Method::Get && *req.method() != Method::Head {
        return text(405, "text/plain; charset=utf-8", "Лише читання".into());
    }
    let raw = req.url().to_string();
    let (path, query) = raw.split_once('?').unwrap_or((&raw, ""));
    let mut path = url_decode(path);
    if let Some(code) = st.session.as_deref() {
        let prefix = format!("/s/{code}");
        if let Some(rest) = path.strip_prefix(&prefix) {
            if !(rest.is_empty() || rest.starts_with('/')) {
                return forbidden();
            }
            let rest = if rest.is_empty() { "/" } else { rest };
            // Сторінки для браузера: запам'ятовуємо код у cookie й ведемо на
            // звичайну адресу, бо посилання на сторінках абсолютні.
            if rest == "/" || rest == "/map" || rest.starts_with("/card/") {
                let target = if query.is_empty() {
                    rest.to_string()
                } else {
                    format!("{rest}?{query}")
                };
                return Response::empty(StatusCode(302))
                    .with_header(header("Location", &target))
                    .with_header(header(
                        "Set-Cookie",
                        &format!("{SESSION_COOKIE}={code}; Path=/; HttpOnly; SameSite=Strict"),
                    ))
                    .boxed();
            }
            path = rest.to_string();
        } else if !has_session_cookie(req, code) {
            return forbidden();
        }
    }
    let segs: Vec<&str> = path.trim_start_matches('/').splitn(3, '/').collect();
    match segs.as_slice() {
        [""] => text(200, "text/html; charset=utf-8", index_html(st)),
        ["api", "search"] => {
            let q = query_param(query, "q").unwrap_or_default();
            json(&st.library.search(&q, 30))
        }
        // Пошук сторінки. Кризове повідомлення показує контакти допомоги, а
        // якщо людина вже порізала вени, то й картку про кровотечу, як і
        // застосунок. Пошук за словами дав би тут випадкові матеріали.
        ["api", "find"] => {
            let q = query_param(query, "q").unwrap_or_default();
            json(&match crate::rag::route(&st.library, &q) {
                crate::rag::Route::Cards {
                    topic: crate::rag::Topic::Crisis,
                    message,
                    card_ids,
                } => serde_json::json!({
                    "message": message,
                    "hits": card_ids
                        .iter()
                        .filter_map(|id| st.library.card_hit(id))
                        .collect::<Vec<_>>(),
                }),
                _ => serde_json::json!({
                    "message": null,
                    "hits": st.library.search(&q, 30),
                }),
            })
        }
        ["api", "info"] => json(&serde_json::json!({
            "app": "uautonomy",
            "core": crate::version(),
            "name": st.device_name,
            "packs": st.store.installed().len(),
        })),
        ["card", id] => match st.library.card(id) {
            Some(c) => text(200, "text/html; charset=utf-8", card_html(c)),
            None => not_found(),
        },
        ["article", id] => match st.library.doc(&format!("article:{id}")) {
            Some(d) => text(
                200,
                "text/html; charset=utf-8",
                page(
                    &d.title,
                    &format!(
                        "<pre class=md>{}</pre><p class=src>Джерело: {}</p>",
                        esc(&d.text),
                        esc(&d.source)
                    ),
                ),
            ),
            None => not_found(),
        },
        ["map"] => {
            let maps: Vec<MapInfo> = installed_maps(st).into_iter().map(|(m, _)| m).collect();
            text(200, "text/html; charset=utf-8", webmap::map_page(&maps))
        }
        ["map", "lib", name] => match webmap::asset(name) {
            Some((mime, data)) => Response::from_data(data)
                .with_header(header("Content-Type", mime))
                .with_header(header("Cache-Control", "max-age=604800"))
                .boxed(),
            None => not_found(),
        },
        ["map", "fonts", rest] => {
            let range = rest.rsplit('/').next().unwrap_or("");
            let range = range.strip_suffix(".pbf").unwrap_or(range);
            Response::from_data(webmap::glyphs(range))
                .with_header(header("Content-Type", "application/x-protobuf"))
                .with_header(header("Cache-Control", "max-age=604800"))
                .boxed()
        }
        ["map", "style", file] => {
            let region = file.strip_suffix(".json").unwrap_or(file);
            let origin = req
                .headers()
                .iter()
                .find(|h| h.field.equiv("Host"))
                .map(|h| format!("http://{}", h.value.as_str()))
                .unwrap_or_default();
            match installed_maps(st)
                .into_iter()
                .find(|(m, _)| m.region == region)
            {
                Some((m, _)) => text(
                    200,
                    "application/json; charset=utf-8",
                    webmap::style_json(&origin, &m),
                ),
                None => not_found(),
            }
        }
        ["map", "tiles", rest] => serve_tile(st, rest),
        // Укриття, пункти незламності тощо: pois.json поруч із `.pmtiles`.
        ["map", "pois", file] => {
            let region = file.strip_suffix(".json").unwrap_or(file);
            let pois = installed_maps(st)
                .into_iter()
                .find(|(m, _)| m.region == region)
                .and_then(|(_, p)| p.parent().map(|d| d.join("pois.json")))
                .filter(|p| p.is_file());
            match pois {
                Some(p) => serve_file(req, p, "application/json; charset=utf-8"),
                None => not_found(),
            }
        }
        ["zim", pack, rest] => serve_zim(st, pack, rest),
        ["zim", pack] => serve_zim(st, pack, ""),
        ["packs", "catalog.json"] => json(&Catalog {
            base_url: String::new(),
            packs: st.store.installed(),
        }),
        ["packs", id, rel] if is_safe_id(id) && is_safe_rel_path(rel) => {
            match st.store.file_path(id, rel) {
                Some(p) => serve_file(req, p, "application/octet-stream"),
                None => not_found(),
            }
        }
        ["app", name] if is_safe_rel_path(name) && !name.contains('/') => {
            match st
                .app_files
                .iter()
                .find(|p| p.file_name().is_some_and(|n| n == *name))
            {
                Some(p) => {
                    let mime = if name.ends_with(".apk") {
                        "application/vnd.android.package-archive"
                    } else {
                        "application/octet-stream"
                    };
                    serve_file(req, p.clone(), mime)
                }
                None => not_found(),
            }
        }
        _ => not_found(),
    }
}

/// Встановлені карти областей: опис і шлях до `.pmtiles`.
fn installed_maps(st: &ShareState) -> Vec<(MapInfo, PathBuf)> {
    let mut out = Vec::new();
    for p in st.store.installed() {
        if p.kind != PackKind::Map {
            continue;
        }
        let Some(region) = p.region.clone() else {
            continue;
        };
        let Some(path) = p
            .files
            .iter()
            .find(|f| f.path.ends_with(".pmtiles"))
            .and_then(|f| st.store.file_path(&p.id, &f.path))
        else {
            continue;
        };
        let Ok(pm) = open_shared(&path) else {
            continue;
        };
        let h = &pm.header;
        let known = crate::regions::REGIONS.iter().find(|r| r.id == region);
        let title = known
            .map(|r| r.title.to_string())
            .unwrap_or_else(|| p.title.clone());
        // tilemaker не записує межі в заголовок PMTiles (нулі): беремо
        // межі області, інакше MapLibre не запитує жодного тайла.
        let bounds = match known {
            Some(r) if !h.has_bounds() => r.bbox,
            _ => h.bounds,
        };
        out.push((
            MapInfo {
                region,
                title,
                min_zoom: h.min_zoom,
                max_zoom: h.max_zoom,
                bounds,
            },
            path,
        ));
    }
    out.sort_by(|a, b| a.0.title.cmp(&b.0.title));
    out
}

/// `/map/tiles/<область>/<z>/<x>/<y>.pbf` → векторний тайл (MVT).
fn serve_tile(st: &ShareState, rest: &str) -> ResponseBox {
    let parts: Vec<&str> = rest.split('/').collect();
    let [region, z, x, y] = parts.as_slice() else {
        return not_found();
    };
    let y = y.strip_suffix(".pbf").unwrap_or(y);
    let (Ok(z), Ok(x), Ok(y)) = (z.parse::<u8>(), x.parse::<u32>(), y.parse::<u32>()) else {
        return not_found();
    };
    // Швидкий шлях: пакет `map-<область>`; інакше — перебір усіх карт.
    let direct = st.store.get(&format!("map-{region}")).and_then(|p| {
        let f = p.files.iter().find(|f| f.path.ends_with(".pmtiles"))?;
        st.store.file_path(&p.id, &f.path)
    });
    let Some(path) = direct.or_else(|| {
        installed_maps(st)
            .into_iter()
            .find(|(m, _)| m.region == *region)
            .map(|(_, p)| p)
    }) else {
        return not_found();
    };
    let Ok(pm) = open_shared(&path) else {
        return not_found();
    };
    match pm.tile(z, x, y) {
        Ok(Some(data)) => Response::from_data(data)
            .with_header(header("Content-Type", "application/x-protobuf"))
            .with_header(header("Cache-Control", "max-age=86400"))
            .boxed(),
        // Тайла немає (за межами області): порожня відповідь, не помилка.
        Ok(None) => Response::empty(204).boxed(),
        Err(_) => not_found(),
    }
}

fn serve_zim(st: &ShareState, pack: &str, rest: &str) -> ResponseBox {
    let Some(zim) = st.library.zim(pack) else {
        return not_found();
    };
    let entry = if rest.is_empty() {
        zim.main_page()
    } else {
        zim.get(rest)
    };
    let Some(e) = entry else {
        return not_found();
    };
    if rest.is_empty() {
        let target = format!("/zim/{pack}/{}", url_encode_path(&e.path()));
        return Response::empty(302)
            .with_header(header("Location", &target))
            .boxed();
    }
    match zim.content(&e) {
        Ok((mime, data)) => Response::from_data(data)
            .with_header(header("Content-Type", &mime))
            .with_header(header("Cache-Control", "max-age=86400"))
            .boxed(),
        Err(_) => not_found(),
    }
}

/// Віддає файл з підтримкою `Range`, щоб інший телефон міг докачувати.
fn serve_file(req: &Request, path: PathBuf, mime: &str) -> ResponseBox {
    let Ok(mut f) = fs::File::open(&path) else {
        return not_found();
    };
    let size = f.metadata().map(|m| m.len()).unwrap_or(0);
    let range = req
        .headers()
        .iter()
        .find(|h| h.field.equiv("Range"))
        .and_then(|h| parse_range(h.value.as_str(), size));
    let base = vec![
        header("Content-Type", mime),
        header("Accept-Ranges", "bytes"),
    ];
    match range {
        Some((start, end)) => {
            if f.seek(SeekFrom::Start(start)).is_err() {
                return not_found();
            }
            let len = end - start + 1;
            let mut headers = base;
            headers.push(header(
                "Content-Range",
                &format!("bytes {start}-{end}/{size}"),
            ));
            Response::new(
                StatusCode(206),
                headers,
                f.take(len),
                Some(len as usize),
                None,
            )
            .boxed()
        }
        None => Response::new(StatusCode(200), base, f, Some(size as usize), None).boxed(),
    }
}

/// `bytes=N-` або `bytes=N-M` → (початок, кінець включно).
fn parse_range(v: &str, size: u64) -> Option<(u64, u64)> {
    let r = v.trim().strip_prefix("bytes=")?;
    let (a, b) = r.split_once('-')?;
    let start: u64 = a.trim().parse().ok()?;
    let end: u64 = if b.trim().is_empty() {
        size.checked_sub(1)?
    } else {
        b.trim().parse::<u64>().ok()?.min(size.checked_sub(1)?)
    };
    (start <= end).then_some((start, end))
}

fn query_param(q: &str, key: &str) -> Option<String> {
    q.split('&').find_map(|kv| {
        let (k, v) = kv.split_once('=')?;
        (k == key).then(|| url_decode(&v.replace('+', " ")))
    })
}

pub fn url_decode(s: &str) -> String {
    let b = s.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'%' && i + 2 < b.len() {
            let hex = |c: u8| (c as char).to_digit(16);
            if let (Some(h), Some(l)) = (hex(b[i + 1]), hex(b[i + 2])) {
                out.push((h * 16 + l) as u8);
                i += 3;
                continue;
            }
        }
        out.push(b[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

pub fn url_encode(s: &str) -> String {
    let mut out = String::new();
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || b"-_.~".contains(&b) {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

fn url_encode_path(s: &str) -> String {
    s.split('/').map(url_encode).collect::<Vec<_>>().join("/")
}

fn esc(s: &str) -> String {
    s.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
}

const CSS: &str = "body{font-family:system-ui,sans-serif;max-width:720px;margin:0 auto;padding:12px;line-height:1.45;background:#fff;color:#111}\
@media(prefers-color-scheme:dark){body{background:#111;color:#eee}a{color:#8cf}}\
input{width:100%;font-size:18px;padding:10px;box-sizing:border-box}\
.warn{background:#fff3cd;color:#5c4400;padding:8px;border-radius:6px}.src{color:#888;font-size:14px}\
.help{border:2px solid currentColor;border-radius:6px;padding:12px;font-size:18px}\
li{margin:6px 0}.hit{padding:8px 0;border-bottom:1px solid #8884}pre.md{white-space:pre-wrap;font-family:inherit}";

fn page(title: &str, body: &str) -> String {
    format!(
        "<!doctype html><html lang=uk><head><meta charset=utf-8><meta name=viewport content='width=device-width,initial-scale=1'>\
<title>{t}</title><style>{CSS}</style></head><body><p><a href='/'>← Автономія</a></p><h1>{t}</h1>{body}\
<p class=warn>У небезпеці телефонуйте 112. Неперевірені фахівцем матеріали позначені.</p></body></html>",
        t = esc(title)
    )
}

fn card_html(c: &crate::Card) -> String {
    let mut b = String::new();
    if !c.reviewed {
        b.push_str("<p class=warn>Ще не перевірено фахівцем.</p>");
    }
    if let Some(s) = &c.summary {
        b.push_str(&format!("<p>{}</p>", esc(s)));
    }
    b.push_str("<ol>");
    for s in &c.steps {
        b.push_str(&format!("<li>{}</li>", esc(s)));
    }
    b.push_str("</ol>");
    if !c.warnings.is_empty() {
        b.push_str("<h3>Чого не робити</h3><ul>");
        for w in &c.warnings {
            b.push_str(&format!("<li>{}</li>", esc(w)));
        }
        b.push_str("</ul>");
    }
    b.push_str(&format!("<p class=src>Джерело: {}</p>", esc(&c.source)));
    page(&c.title, &b)
}

fn index_html(st: &ShareState) -> String {
    let mut cards = String::new();
    for cat in crate::Category::ALL {
        let items: Vec<_> = st
            .library
            .cards()
            .iter()
            .filter(|c| c.category == cat)
            .collect();
        if items.is_empty() {
            continue;
        }
        cards.push_str(&format!("<h3>{}</h3><ul>", cat.title_uk()));
        for c in items {
            cards.push_str(&format!(
                "<li><a href='/card/{}'>{}</a></li>",
                url_encode(&c.id),
                esc(&c.title)
            ));
        }
        cards.push_str("</ul>");
    }
    let mut zims = String::new();
    for (pack, z) in st.library.zims() {
        let title = z.metadata("Title").unwrap_or_else(|| pack.to_string());
        zims.push_str(&format!(
            "<li><a href='/zim/{}'>{}</a></li>",
            url_encode(pack),
            esc(&title)
        ));
    }
    let mut packs = String::new();
    for p in st.store.installed() {
        packs.push_str(&format!(
            "<li>{} — {:.1} МБ</li>",
            esc(&p.title),
            p.size_bytes() as f64 / 1_048_576.0
        ));
    }
    let mut apps = String::new();
    for f in &st.app_files {
        if let Some(n) = f.file_name() {
            let n = n.to_string_lossy();
            apps.push_str(&format!(
                "<li><a href='/app/{}'>{}</a>{}</li>",
                url_encode(&n),
                esc(&n),
                apk_hint(&n)
            ));
        }
    }
    let script = "<script>const q=document.getElementById('q'),r=document.getElementById('r');let t;\
q.oninput=()=>{clearTimeout(t);t=setTimeout(async()=>{if(!q.value.trim()){r.innerHTML='';return}\
const v=q.value,d=await (await fetch('/api/find?q='+encodeURIComponent(v))).json();if(v!==q.value)return;\
let p=null;if(d.message){p=document.createElement('p');p.className='help';p.textContent=d.message;\
p.innerHTML=p.innerHTML.replace(/\\b(7333|103|112)\\b/g,\"<a href='tel:$1'>$1</a>\")}\
const hits=d.hits.map(h=>{const href=h.kind==='card'?'/card/'+encodeURIComponent(h.key.slice(5)):h.kind==='article'?'/article/'+encodeURIComponent(h.key.slice(8)):'/zim/'+h.key.slice(4).split('/').map(encodeURIComponent).join('/');\
const e=s=>s.replace(/[&<>]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]));\
return `<div class=hit><a href='${href}'>${e(h.title)}</a><br><small>${e(h.snippet||'')}</small> <span class=src>${e(h.source)}${h.reviewed?'':' · не перевірено'}</span></div>`}).join('');\
r.innerHTML=hits||(p?'':'<p>Нічого не знайдено</p>');if(p)r.prepend(p)},200)}</script>";
    format!(
        "<!doctype html><html lang=uk><head><meta charset=utf-8><meta name=viewport content='width=device-width,initial-scale=1'>\
<title>Автономія</title><style>{CSS}</style></head><body><h1>Автономія</h1><p>{origin}. Працює без інтернету.</p>\
<p class=warn>У небезпеці телефонуйте 112. Неперевірені фахівцем матеріали позначені.</p>\
<input id=q placeholder='Пошук: кровотеча, вода, укриття…' autofocus><div id=r></div>{maps_h}\
<h2>Термінові картки</h2>{cards}{zim_h}{apps_h}<h2>Пакети на цьому пристрої</h2><ul>{packs}</ul>\
<p class=src>Щоб завантажити пакети в застосунок «Автономія», відкрийте в ньому вкладку «Пакети», вставте цю адресу в поле «Адреса каталогу або іншого пристрою» і натисніть стрілку.</p>{script}</body></html>",
        origin = match st.device_label() {
            Some(n) => format!("Офлайн-бібліотека з пристрою «{}»", esc(n)),
            None => "Офлайн-бібліотека «Автономії»".to_string(),
        },
        maps_h = if st.store.installed().iter().any(|p| p.kind == PackKind::Map) {
            "<p><a href='/map'><b>Офлайн-карти</b></a></p>"
        } else {
            ""
        },
        zim_h = if zims.is_empty() { String::new() } else { format!("<h2>Довідники</h2><ul>{zims}</ul>") },
        apps_h = if apps.is_empty() { String::new() } else { format!("<h2>Встановити застосунок</h2><ul>{apps}</ul>") },
    )
}

/// APK збирається окремо під кожну архітектуру процесора, і телефон
/// роздає той, що встановлено на ньому. Підказуємо за назвою файлу, чи
/// підійде він іншому телефону.
fn apk_hint(name: &str) -> &'static str {
    if name.contains("arm64-v8a") {
        " <small>— для більшості телефонів (64-біт ARM, приблизно з 2017 року)</small>"
    } else if name.contains("armeabi-v7a") {
        " <small>— для старих 32-бітних телефонів; на нових може не встановитися</small>"
    } else if name.contains("x86_64") {
        " <small>— для Chromebook та емуляторів (x86_64), на звичайний телефон не встановиться</small>"
    } else {
        ""
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::card::{Card, Category};

    fn get(url: &str, range: Option<&str>) -> (u16, Vec<u8>) {
        let agent: ureq::Agent = ureq::Agent::config_builder()
            .http_status_as_error(false)
            .build()
            .into();
        let mut r = agent.get(url);
        if let Some(v) = range {
            r = r.header("Range", v);
        }
        let mut resp = r.call().unwrap();
        let code = resp.status().as_u16();
        (code, resp.body_mut().read_to_vec().unwrap())
    }

    #[test]
    fn serves_library() {
        let t = tempfile::tempdir().unwrap();
        let store = crate::store::tests::test_store(t.path());
        let src = t.path().join("src");
        crate::store::tests::sample_pack(&src, "pocket");
        store.install_from_dir(&src, &mut |_, _| {}).unwrap();
        let lib = Library::new(vec![
            Card::simple("c1", Category::FirstAid, "Опік <b>", &["Охолодіть"], "т"),
            Card::simple(
                "fa-bleeding",
                Category::FirstAid,
                "Сильна кровотеча",
                &["Притисніть"],
                "т",
            ),
        ]);
        let state = Arc::new(RwLock::new(ShareState::new(store, lib)));
        let s = ShareServer::start(state, 0).unwrap();
        let base = format!("http://127.0.0.1:{}", s.port());

        let (c, body) = get(&format!("{base}/"), None);
        assert_eq!(c, 200);
        let html = String::from_utf8(body).unwrap();
        assert!(html.contains("Опік &lt;b&gt;"));
        let (_, body) = get(
            &format!("{base}/api/search?q=%D0%BE%D0%BF%D1%96%D0%BA"),
            None,
        );
        assert!(String::from_utf8(body).unwrap().contains("card:c1"));
        // Сторінка шукає через /api/find: звичайний запит дає картки, а
        // кризовий лише контакти допомоги.
        assert!(html.contains("/api/find?q="));
        let find = |q: &str| -> serde_json::Value {
            let (c, body) = get(&format!("{base}/api/find?q={}", url_encode(q)), None);
            assert_eq!(c, 200);
            serde_json::from_slice(&body).unwrap()
        };
        let v = find("опік");
        assert!(v["message"].is_null());
        assert_eq!(v["hits"][0]["key"], "card:c1");
        for q in ["хочу умереть", "не хочу жити", "хочу померти"] {
            let v = find(q);
            assert!(v["message"].as_str().unwrap().contains("7333"), "{q}");
            assert_eq!(v["hits"].as_array().unwrap().len(), 0, "{q}");
        }
        // Людина вже порізала вени: і лінія підтримки, і що робити з кров'ю.
        let v = find("перерізала вени");
        assert!(v["message"].as_str().unwrap().contains("7333"));
        assert_eq!(v["hits"][0]["key"], "card:fa-bleeding");
        assert_eq!(v["hits"].as_array().unwrap().len(), 1);
        let (c, _) = get(&format!("{base}/card/c1"), None);
        assert_eq!(c, 200);
        let (c, body) = get(
            &format!("{base}/packs/pocket/cards.json"),
            Some("bytes=2-5"),
        );
        assert_eq!(c, 206);
        assert_eq!(body.len(), 4);
        let (c, _) = get(&format!("{base}/packs/pocket/..%2F..%2Fetc"), None);
        assert_eq!(c, 404);
        let (c, _) = get(&format!("{base}/packs/pocket/manifest.json"), None);
        assert_eq!(c, 200);
        s.stop();
    }

    /// Браузер тримає з'єднання відкритим. Після «Зупинити» й нового
    /// ввімкнення його перший запит ішов у вже вимкнений сервер, і відповіді
    /// не було, доки браузер не здавався.
    #[test]
    fn kept_connection_does_not_hang_after_restart() {
        use std::io::{BufRead, BufReader, Write};
        use std::net::TcpStream;
        use std::time::Duration;

        fn ask(c: &mut TcpStream) -> std::io::Result<Vec<String>> {
            c.write_all(b"GET /api/search?q=x HTTP/1.1\r\nHost: x\r\n\r\n")?;
            let mut r = BufReader::new(c);
            let mut head = Vec::new();
            loop {
                let mut line = String::new();
                if r.read_line(&mut line)? == 0 {
                    return Err(std::io::ErrorKind::UnexpectedEof.into());
                }
                if line.trim().is_empty() {
                    break;
                }
                head.push(line.trim().to_string());
            }
            let len = head
                .iter()
                .find_map(|h| h.strip_prefix("Content-Length: ")?.parse().ok())
                .unwrap_or(0);
            r.read_exact(&mut vec![0; len])?;
            Ok(head)
        }

        let t = tempfile::tempdir().unwrap();
        let store = crate::store::tests::test_store(t.path());
        let state = Arc::new(RwLock::new(ShareState::new(
            store,
            Library::new(Vec::new()),
        )));
        let s = ShareServer::start(state.clone(), 0).unwrap();
        let mut c = TcpStream::connect(("127.0.0.1", s.port())).unwrap();
        c.set_read_timeout(Some(Duration::from_secs(3))).unwrap();
        let head = ask(&mut c).unwrap();
        assert_eq!(head[0], "HTTP/1.1 200 OK");
        // Без цього заголовка запит після нового ввімкнення висів без відповіді.
        let closes = head.iter().any(|h| h == "Connection: close");
        s.stop();
        assert!(
            closes,
            "браузер може надіслати наступний запит у старе з'єднання"
        );
    }

    #[test]
    fn slow_downloads_block_nobody() {
        use std::io::Write;
        use std::sync::mpsc::channel;
        use std::time::Duration;

        /// Виконує `f` в окремому потоці й чекає щонайбільше 5 секунд.
        fn quick<T: Send + 'static>(what: &str, f: impl FnOnce() -> T + Send + 'static) -> T {
            let (tx, rx) = channel();
            std::thread::spawn(move || tx.send(f()));
            rx.recv_timeout(Duration::from_secs(5))
                .unwrap_or_else(|_| panic!("заблоковано: {what}"))
        }

        let t = tempfile::tempdir().unwrap();
        let store = crate::store::tests::test_store(t.path());
        let big = t.path().join("big.bin");
        let size = 64u64 << 20;
        fs::File::create(&big).unwrap().set_len(size).unwrap();
        let mut st = ShareState::new(store, Library::new(Vec::new()));
        st.app_files = vec![big];
        let state = Arc::new(RwLock::new(st));
        let s = ShareServer::start(state.clone(), 0).unwrap();
        let port = s.port();
        // Шість телефонів почали завантажувати файл і не забирають його.
        let mut slow: Vec<_> = (0..6)
            .map(|_| {
                quick("завантаження", move || {
                    let mut c = std::net::TcpStream::connect(("127.0.0.1", port)).unwrap();
                    c.write_all(
                        b"GET /app/big.bin HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n",
                    )
                    .unwrap();
                    let mut b = [0u8; 12];
                    c.read_exact(&mut b).unwrap();
                    assert_eq!(&b, b"HTTP/1.1 200");
                    c
                })
            })
            .collect();

        let st = state.clone();
        quick("встановлення пакета", move || {
            drop(st.write().unwrap())
        });
        let (code, _) = quick("ще один телефон", move || {
            get(&format!("http://127.0.0.1:{port}/api/info"), None)
        });
        assert_eq!(code, 200);
        quick("зупинка", move || s.stop());

        // Почате завантаження доходить до кінця й після зупинки.
        let mut c = slow.pop().unwrap();
        drop(slow);
        let got = quick("кінець файлу", move || {
            let mut n = 0u64;
            let mut buf = vec![0u8; 1 << 20];
            loop {
                match c.read(&mut buf).unwrap() {
                    0 => return n,
                    k => n += k as u64,
                }
            }
        });
        assert!(got >= size, "{got}");
    }

    #[test]
    fn session_code_guards_everything() {
        let t = tempfile::tempdir().unwrap();
        let store = crate::store::tests::test_store(t.path());
        let src = t.path().join("src");
        crate::store::tests::sample_pack(&src, "pocket");
        store.install_from_dir(&src, &mut |_, _| {}).unwrap();
        let mut st = ShareState::new(store, Library::new(Vec::new()));
        let code = new_session_code();
        assert_eq!(code.len(), 8);
        assert_ne!(code, new_session_code());
        st.session = Some(code.clone());
        let s = ShareServer::start(Arc::new(RwLock::new(st)), 0).unwrap();
        let base = format!("http://127.0.0.1:{}", s.port());
        assert!(s.urls().iter().all(|u| u.ends_with(&format!("/s/{code}/"))));

        // Без коду нічого: ні сторінки, ні каталогу, ні файлів.
        for p in [
            "/",
            "/packs/catalog.json",
            "/packs/pocket/manifest.json",
            "/api/info",
        ] {
            assert_eq!(get(&format!("{base}{p}"), None).0, 403, "{p}");
        }
        assert_eq!(get(&format!("{base}/s/wrongcode/"), None).0, 403);
        assert_eq!(get(&format!("{base}/s/{code}x/"), None).0, 403);
        // Застосунок: код у шляху, каталог і файли пакета поруч із ним.
        let cat =
            crate::download::fetch_catalog(&format!("{base}/s/{code}/packs/catalog.json")).unwrap();
        assert_eq!(cat.base_url, format!("{base}/s/{code}/packs"));
        let trust = crate::sign::Trust::default();
        let err =
            crate::download::fetch_catalog_checked(&format!("{base}/packs/catalog.json"), &trust)
                .unwrap_err()
                .to_string();
        assert!(err.contains("/s/"), "{err}");
        let (c, _) = get(&format!("{base}/s/{code}/packs/pocket/manifest.json"), None);
        assert_eq!(c, 200);
        // Браузер: перший вхід ставить cookie, далі звичайні адреси.
        let agent: ureq::Agent = ureq::Agent::config_builder()
            .http_status_as_error(false)
            .max_redirects(0)
            .build()
            .into();
        let resp = agent.get(&format!("{base}/s/{code}/")).call().unwrap();
        assert_eq!(resp.status().as_u16(), 302);
        let cookie = resp.headers().get("Set-Cookie").unwrap().to_str().unwrap();
        assert!(cookie.starts_with(&format!("ua_s={code};")), "{cookie}");
        let resp = agent
            .get(&format!("{base}/api/info"))
            .header("Cookie", &format!("ua_s={code}"))
            .call()
            .unwrap();
        assert_eq!(resp.status().as_u16(), 200);
        s.stop();
    }

    #[test]
    fn generic_host_names_are_not_shown_as_device() {
        let t = tempfile::tempdir().unwrap();
        let store = crate::store::tests::test_store(t.path());
        let mut st = ShareState::new(store, Library::new(Vec::new()));
        // Android і iOS віддають «localhost» замість назви пристрою.
        for generic in ["localhost", "", "  ", "LOCALHOST"] {
            st.device_name = generic.into();
            let html = index_html(&st);
            assert!(!html.contains("з пристрою"), "{generic:?}");
            assert!(html.contains("Офлайн-бібліотека «Автономії»"));
        }
        st.device_name = "Ноутбук-Олі".into();
        assert!(index_html(&st).contains("з пристрою «Ноутбук-Олі»"));
    }

    #[test]
    fn serves_map_for_browsers() {
        let t = tempfile::tempdir().unwrap();
        let store = crate::store::tests::test_store(&t.path().join("store"));
        let src = t.path().join("map-kyiv");
        fs::create_dir_all(&src).unwrap();
        let tile = b"\x1a\x00mvt".to_vec();
        fs::write(
            src.join("kyiv.pmtiles"),
            crate::pmtiles::write_test_pmtiles(&[((10, 598, 345), tile.clone())], true),
        )
        .unwrap();
        let pois = r#"{"v":1,"items":[[30.5,50.45,"shelter","Укриття 1"]]}"#;
        fs::write(src.join("pois.json"), pois).unwrap();
        let m = crate::store::manifest_for_dir(
            &src,
            crate::PackManifest {
                id: "map-kyiv".into(),
                tier: crate::PackTier::Family,
                kind: PackKind::Map,
                title: "Карта: Київ".into(),
                description: String::new(),
                version: "1".into(),
                files: vec![],
                content_license: "ODbL-1.0".into(),
                region: Some("kyiv".into()),
                model_id: None,
                signature: None,
            },
        )
        .unwrap();
        fs::write(src.join("manifest.json"), m.to_json()).unwrap();
        crate::store::tests::sign_dir(&src, 1000);
        store.install_from_dir(&src, &mut |_, _| {}).unwrap();
        let state = Arc::new(RwLock::new(ShareState::new(store, Library::new(vec![]))));
        let s = ShareServer::start(state, 0).unwrap();
        let base = format!("http://127.0.0.1:{}", s.port());

        let (_, body) = get(&format!("{base}/"), None);
        assert!(String::from_utf8(body).unwrap().contains("/map"));
        let (c, body) = get(&format!("{base}/map"), None);
        assert_eq!(c, 200);
        assert!(String::from_utf8(body).unwrap().contains("value='kyiv'"));
        let (c, body) = get(&format!("{base}/map/style/kyiv.json"), None);
        assert_eq!(c, 200);
        let style: serde_json::Value = serde_json::from_slice(&body).unwrap();
        assert!(style["sources"]["omt"]["tiles"][0]
            .as_str()
            .unwrap()
            .starts_with("http://127.0.0.1:"));
        let (c, body) = get(&format!("{base}/map/tiles/kyiv/10/598/345.pbf"), None);
        assert_eq!((c, body), (200, tile));
        let (c, _) = get(&format!("{base}/map/tiles/kyiv/10/1/1.pbf"), None);
        assert_eq!(c, 204);
        let (c, _) = get(&format!("{base}/map/tiles/lvivska/10/1/1.pbf"), None);
        assert_eq!(c, 404);
        let (c, body) = get(
            &format!("{base}/map/fonts/Noto%20Sans%20Regular/1024-1279.pbf"),
            None,
        );
        assert_eq!(c, 200);
        assert!(body.len() > 10_000);
        let (c, body) = get(&format!("{base}/map/lib/maplibre-gl.js"), None);
        assert_eq!(c, 200);
        assert!(body.len() > 500_000);
        // Укриття й інші місця для карти в браузері іншого телефона.
        let (c, body) = get(&format!("{base}/map/pois/kyiv.json"), None);
        assert_eq!(c, 200);
        assert_eq!(String::from_utf8(body).unwrap(), pois);
        let (c, _) = get(&format!("{base}/map/pois/lvivska.json"), None);
        assert_eq!(c, 404);
        let (_, body) = get(&format!("{base}/map"), None);
        assert!(String::from_utf8(body).unwrap().contains("/map/pois/"));
        s.stop();
    }

    #[test]
    fn apk_hint_by_abi() {
        assert!(apk_hint("avtonomiia-arm64-v8a.apk").contains("більшості"));
        assert!(apk_hint("avtonomiia-armeabi-v7a.apk").contains("32-біт"));
        assert!(apk_hint("avtonomiia-x86_64.apk").contains("Chromebook"));
        assert_eq!(apk_hint("avtonomiia.apk"), "");
    }

    #[test]
    fn ranges_and_encoding() {
        assert_eq!(parse_range("bytes=0-", 10), Some((0, 9)));
        assert_eq!(parse_range("bytes=5-100", 10), Some((5, 9)));
        assert_eq!(parse_range("bytes=11-", 10), None);
        assert_eq!(url_decode(&url_encode("Вода й сіль/1")), "Вода й сіль/1");
        assert_eq!(query_param("a=1&q=%D0%B2+x", "q").as_deref(), Some("в x"));
    }

    #[test]
    fn lan_ip_beats_virtual_adapter() {
        let ip = |s: &str| s.parse::<IpAddr>().unwrap();
        let ifaces = vec![
            (
                "vEthernet (WSL (Hyper-V firewall))".to_string(),
                ip("172.26.192.1"),
            ),
            ("Ethernet".to_string(), ip("10.10.10.32")),
            ("Ethernet 2".to_string(), ip("169.254.10.1")),
        ];
        assert_eq!(rank_ips(ifaces.clone(), None), vec![ip("10.10.10.32")]);
        assert_eq!(
            rank_ips(ifaces, Some(ip("10.10.10.32")))[0],
            ip("10.10.10.32")
        );
        let hotspot = vec![
            ("wlan0".to_string(), ip("172.20.10.2")),
            ("ap0".to_string(), ip("192.168.43.1")),
        ];
        assert_eq!(rank_ips(hotspot, None)[0], ip("192.168.43.1"));
    }

    /// ПК Іллі: справжня мережа на зовнішньому комутаторі Hyper-V.
    #[test]
    fn hyperv_external_switch_is_lan() {
        let ip = |s: &str| s.parse::<IpAddr>().unwrap();
        let ifaces = vec![
            ("vEthernet (WSL)".to_string(), ip("192.168.0.1")),
            ("vEthernet (Default Switch)".to_string(), ip("172.26.192.1")),
            (
                "vEthernet (New Virtual Switch)".to_string(),
                ip("10.10.10.32"),
            ),
        ];
        assert_eq!(rank_ips(ifaces.clone(), None), vec![ip("10.10.10.32")]);
        assert_eq!(
            rank_ips(ifaces, Some(ip("10.10.10.32")))[0],
            ip("10.10.10.32")
        );
        // Лише WSL: краще показати її, ніж нічого.
        let only = vec![("vEthernet (WSL)".to_string(), ip("192.168.0.1"))];
        assert_eq!(rank_ips(only, None), vec![ip("192.168.0.1")]);
        // VPN як маршрут за замовчуванням не стає першою адресою.
        let vpn = vec![
            ("WireGuard Tunnel".to_string(), ip("10.8.0.2")),
            ("Wi-Fi".to_string(), ip("192.168.1.20")),
        ];
        assert_eq!(rank_ips(vpn, Some(ip("10.8.0.2")))[0], ip("192.168.1.20"));
    }
}
