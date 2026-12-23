// Спільні позначки укриттів: правила й робота зі сховищем (Redis).
//
// Точку бачать усі, щойно її позначили люди з трьох різних мереж. Номер
// пристрою легко підробити, тому рахуємо мережі (IPv4 або IPv6 /48): родина
// за одним Wi-Fi дає один голос, а щоб підробити укриття самому, треба три
// різні з'єднання. Це ускладнює підробку, але не робить її неможливою.
//
// У сховищі немає ні номера пристрою, ні IP-адреси: лише HMAC із секретом,
// окремий для кожної точки, тож позначки однієї людини не пов'язати між собою.

import { createHmac } from "node:crypto";
import { regions } from "./_regions.mjs";

/// Скільки різних мереж потрібно, щоб точку побачили всі.
export const NEED = 3;
/// Позначки ближчі за це (метри) вважаємо тим самим укриттям.
export const RADIUS = 40;
/// Скільки днів чинна позначка: старе підтвердження вже нічого не каже.
export const KEEP_DAYS = 180;
const MAX_PER_DEVICE = 30;
const MAX_PER_NET = 60;

/// Тут точок від людей не приймаємо й не показуємо: Дія не показує укриттів
/// Донецької, Луганської, Запорізької й Херсонської областей з міркувань
/// безпеки. Крим окупований.
export const CLOSED = ["donetska", "luhanska", "zaporizka", "khersonska", "krym"];

const VOTES = new Set(["open", "closed", "none"]);
const GEO = "sh:geo", BLOCKED = "sh:blocked", PUB = "sh:pub";
const marksKey = (pid) => `sh:m:${pid}`;

function inRing(ring, lon, lat) {
  let inside = false;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const [xi, yi] = ring[i], [xj, yj] = ring[j];
    if (yi > lat !== yj > lat && lon < ((xj - xi) * (lat - yi)) / (yj - yi) + xi) inside = !inside;
  }
  return inside;
}

export function allowedArea(lat, lon) {
  const at = Object.keys(regions).filter((id) => regions[id].some((ring) => inRing(ring, lon, lat)));
  return at.length > 0 && !at.some((id) => CLOSED.includes(id));
}

/// Перевіряє тіло запиту. `null`, якщо воно хибне.
export function parseVote(body) {
  const { v, device, lat, lon, vote } = body && typeof body === "object" ? body : {};
  if (v !== 1 || !VOTES.has(vote)) return null;
  if (typeof device !== "string" || !/^[0-9a-f]{32}$/.test(device)) return null;
  if (!Number.isFinite(lat) || !Number.isFinite(lon) || Math.abs(lat) > 85 || Math.abs(lon) > 180) return null;
  // 5 знаків після коми — близько метра.
  return { device, vote, lat: Number(lat.toFixed(5)), lon: Number(lon.toFixed(5)) };
}

/// Мережа за адресою: IPv4 повністю, IPv6 до /48.
export function network(ip) {
  const s = String(ip || "").trim().toLowerCase().replace(/^::ffff:(?=\d+\.)/, "");
  if (!s.includes(":")) return s;
  const [head, tail] = s.split("::");
  const a = head ? head.split(":") : [];
  const b = tail ? tail.split(":") : [];
  const full = s.includes("::") ? [...a, ...Array(Math.max(0, 8 - a.length - b.length)).fill("0"), ...b] : a;
  return full.slice(0, 3).map((x) => x.replace(/^0+(?=.)/, "")).join(":");
}

const median = (xs) => [...xs].sort((a, b) => a - b)[Math.floor(xs.length / 2)];

/// Підсумок позначок точки: де вона і в які дні її востаннє підтверджували
/// чи заперечували, по одному запису на мережу.
export function summarize(marks) {
  const latest = new Map();
  for (const m of marks) {
    const old = latest.get(m.net);
    if (!old || m.day > old.day) latest.set(m.net, m);
  }
  const all = [...latest.values()];
  const open = all.filter((m) => m.vote === "open");
  if (!open.length) return null;
  return {
    lat: median(open.map((m) => m.lat)),
    lon: median(open.map((m) => m.lon)),
    open: open.map((m) => m.day).sort((a, b) => a - b),
    closed: all.filter((m) => m.vote === "closed").map((m) => m.day),
  };
}

/// Що показати всім про точку сьогодні, або `null`. Один голос «зачинено»
/// проти трьох точку не ховає, два вже ховають.
export function visible(sum, today) {
  if (!sum) return null;
  const fresh = (days) => days.filter((d) => today - d <= KEEP_DAYS);
  const open = fresh(sum.open), closed = fresh(sum.closed);
  if (open.length < NEED || closed.length * 2 > open.length) return null;
  return [sum.lat, sum.lon, open.length, new Date(open.at(-1) * 864e5).toISOString().slice(0, 10)];
}

const pairs = (flat) => {
  const out = [];
  for (let i = 0; i + 1 < (flat || []).length; i += 2) out.push([flat[i], flat[i + 1]]);
  return out;
};

const near = (key, p, count) => ["GEOSEARCH", key, "FROMLONLAT", p.lon, p.lat, "BYRADIUS", RADIUS, "m", "ASC", "COUNT", count];

/// [exec] виконує кілька команд Redis і повертає їхні відповіді по порядку.
export function sharedShelters({ exec, secret, now = Date.now }) {
  const hash = (...parts) => createHmac("sha256", secret).update(parts.join("|")).digest("base64url").slice(0, 22);
  const today = () => Math.floor(now() / 864e5);

  async function limited(device, net) {
    const day = today();
    const keys = [`sh:rl:${hash("rl", day, "d", device)}`, `sh:rl:${hash("rl", day, "n", net)}`];
    const [d, , n] = await exec(keys.flatMap((k) => [["INCR", k], ["EXPIRE", k, 86400]]));
    return d > MAX_PER_DEVICE || n > MAX_PER_NET;
  }

  async function refresh(pid) {
    const [flat] = await exec([["HGETALL", marksKey(pid)]]);
    const day = today();
    const marks = [], old = [];
    for (const [who, text] of pairs(flat)) {
      const m = JSON.parse(text);
      if (day - m.day > KEEP_DAYS) old.push(who);
      else marks.push(m);
    }
    const sum = summarize(marks);
    await exec([
      ...(old.length ? [["HDEL", marksKey(pid), ...old]] : []),
      visible(sum, day) ? ["HSET", PUB, pid, JSON.stringify(sum)] : ["HDEL", PUB, pid],
      // Без жодної позначки точки більше немає.
      ...(marks.length ? [] : [["ZREM", GEO, pid], ["DEL", marksKey(pid)]]),
    ]);
  }

  return {
    /// "ok" | "area" | "limit"
    async vote({ device, vote, lat, lon }, ip) {
      const net = network(ip);
      // Відкликати свою позначку можна завжди.
      if (vote !== "none") {
        if (!allowedArea(lat, lon)) return "area";
        if (await limited(device, net)) return "limit";
      }
      const p = { lat, lon };
      const [found, blocked] = await exec([near(GEO, p, 10), near(BLOCKED, p, 1)]);
      let pid = found[0];
      const touched = new Set();
      // Одна людина — одна позначка на місце: прибираємо попередню.
      const drop = found.map((id) => ["HDEL", marksKey(id), hash("who", id, device)]);
      if (drop.length) {
        const gone = await exec(drop);
        found.forEach((id, i) => gone[i] && touched.add(id));
      }
      // Точку, яку прибрав власник проєкту, позначками не повернути.
      if (vote !== "none" && !blocked.length && (pid || vote === "open")) {
        const cmds = [];
        if (!pid) {
          pid = hash("pid", lat, lon);
          cmds.push(["GEOADD", GEO, lon, lat, pid]);
        }
        const mark = { vote, lat, lon, day: today(), net: hash("net", pid, net) };
        cmds.push(["HSET", marksKey(pid), hash("who", pid, device), JSON.stringify(mark)]);
        cmds.push(["EXPIRE", marksKey(pid), (KEEP_DAYS + 1) * 86400]);
        await exec(cmds);
        touched.add(pid);
      }
      for (const id of touched) await refresh(id);
      return "ok";
    },

    async list() {
      const [flat] = await exec([["HGETALL", PUB]]);
      const day = today();
      return pairs(flat).map(([, text]) => visible(JSON.parse(text), day)).filter(Boolean);
    },

    /// Для власника проєкту: прибрати точку назавжди.
    async remove(lat, lon) {
      const p = { lat, lon };
      const [found] = await exec([near(GEO, p, 10)]);
      await exec([
        ["GEOADD", BLOCKED, lon, lat, hash("pid", lat, lon)],
        ...found.flatMap((id) => [["DEL", marksKey(id)], ["HDEL", PUB, id], ["ZREM", GEO, id]]),
      ]);
      return found.length;
    },
  };
}

/// Redis через REST (Upstash): пачка команд одним запитом.
export function restExec(url, token) {
  return async (commands) => {
    const res = await fetch(`${url.replace(/\/$/, "")}/pipeline`, {
      method: "POST",
      headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
      body: JSON.stringify(commands),
    });
    if (!res.ok) throw new Error(`redis ${res.status}`);
    return (await res.json()).map((r) => {
      if (r.error) throw new Error(`redis: ${r.error}`);
      return r.result;
    });
  };
}

/// Сховище зі змінних середовища або `null`, якщо їх не задано.
export function fromEnv(env = process.env) {
  const url = env.KV_REST_API_URL, token = env.KV_REST_API_TOKEN, secret = env.SHELTERS_SECRET;
  return url && token && secret ? sharedShelters({ exec: restExec(url, token), secret }) : null;
}
