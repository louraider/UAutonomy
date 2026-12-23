// node --test tools/site/tests/*.test.mjs
// З REDIS_PORT тести йдуть на справжньому Redis замість підміни в пам'яті
// (база очищується, тож лише на тимчасовому сервері).
import assert from "node:assert/strict";
import net from "node:net";
import { readFileSync } from "node:fs";
import { test, beforeEach, after } from "node:test";
import { regions } from "../../../site/api/_regions.mjs";
import { allowedArea, KEEP_DAYS, network, parseVote, sharedShelters } from "../../../site/api/_shelters.mjs";
import { GET, POST } from "../../../site/api/shelters.mjs";

/// Лише команди, які потрібні _shelters.mjs.
function memory() {
  const hashes = new Map(), geo = new Map(), counters = new Map();
  const h = (map, k) => map.get(k) || map.set(k, new Map()).get(k);
  const dist = (a, b) => {
    const r = Math.PI / 180;
    const x = (b[0] - a[0]) * r * Math.cos(((a[1] + b[1]) / 2) * r), y = (b[1] - a[1]) * r;
    return Math.hypot(x, y) * 6372797;
  };
  const run = ([cmd, key, ...a]) => {
    switch (cmd) {
      case "INCR": counters.set(key, (counters.get(key) || 0) + 1); return counters.get(key);
      case "EXPIRE": return 1;
      case "HSET": h(hashes, key).set(a[0], a[1]); return 1;
      case "HDEL": return a.filter((f) => h(hashes, key).delete(f)).length;
      case "HGETALL": return [...h(hashes, key)].flat();
      case "DEL": return hashes.delete(key) ? 1 : 0;
      case "GEOADD": h(geo, key).set(a[2], [a[0], a[1]]); return 1;
      case "ZREM": return h(geo, key).delete(a[0]) ? 1 : 0;
      case "GEOSEARCH": {
        const [, lon, lat, , radius, , , , count] = a;
        return [...h(geo, key)].map(([id, p]) => [id, dist([lon, lat], p)])
          .filter((x) => x[1] <= radius).sort((x, y) => x[1] - y[1]).slice(0, count).map((x) => x[0]);
      }
      default: throw new Error(cmd);
    }
  };
  return { exec: async (cmds) => cmds.map(run), flush: async () => { hashes.clear(); geo.clear(); counters.clear(); }, close() {} };
}

/// Мінімальний клієнт справжнього Redis.
function real(port) {
  const sock = net.connect(port, "127.0.0.1");
  let buf = "", waiting = null;
  const line = (i) => { const e = buf.indexOf("\r\n", i); if (e < 0) throw null; return [buf.slice(i, e), e + 2]; };
  function parse(i) {
    const [l, n] = line(i), v = l.slice(1);
    if (l[0] === "+") return [v, n];
    if (l[0] === "-") throw new Error(v);
    if (l[0] === ":") return [Number(v), n];
    if (l[0] === "$") { const len = Number(v); if (len < 0) return [null, n]; if (buf.length < n + len + 2) throw null; return [buf.slice(n, n + len), n + len + 2]; }
    const out = []; let at = n;
    for (let k = 0; k < Number(v); k++) { const [x, m] = parse(at); out.push(x); at = m; }
    return [out, at];
  }
  sock.on("data", (d) => {
    buf += d;
    if (!waiting) return;
    try {
      const out = []; let at = 0;
      for (let k = 0; k < waiting.n; k++) { const [x, m] = parse(at); out.push(x); at = m; }
      buf = ""; const w = waiting; waiting = null; w.ok(out);
    } catch (e) { if (e) { const w = waiting; waiting = null; w.bad(e); } }
  });
  const exec = (cmds) => new Promise((ok, bad) => {
    waiting = { n: cmds.length, ok, bad };
    sock.write(cmds.map((c) => `*${c.length}\r\n` + c.map((x) => `$${Buffer.byteLength(String(x))}\r\n${x}\r\n`).join("")).join(""));
  });
  return { exec, flush: () => exec([["FLUSHDB"]]), close: () => sock.end() };
}

const db = process.env.REDIS_PORT ? real(Number(process.env.REDIS_PORT)) : memory();
let clock;
const s = sharedShelters({ exec: db.exec, secret: "тест", now: () => clock });
const DAY = 864e5;
beforeEach(async () => { clock = Date.UTC(2026, 11, 23, 12); await db.flush(); });
after(() => db.close());

const KYIV = { lat: 50.4501, lon: 30.5234 };
const mark = (n, vote = "open", p = KYIV, ip = `10.0.0.${n}`) =>
  s.vote({ device: String(n).padStart(32, "0"), vote, ...p }, ip);

test("точка з'являється після третьої людини, не раніше", async () => {
  await mark(1); await mark(2);
  assert.deepEqual(await s.list(), []);
  await mark(3);
  assert.deepEqual(await s.list(), [[50.4501, 30.5234, 3, "2026-12-23"]]);
});

test("одна людина чи одна мережа тричі — це один голос", async () => {
  await mark(1); await mark(1); await mark(1);
  assert.deepEqual(await s.list(), []);
  for (const n of [2, 3, 4, 5]) await mark(n, "open", KYIV, "10.0.0.1");
  assert.deepEqual(await s.list(), []);
});

test("позначки за 20 м зливаються, за 200 м — ні", async () => {
  await mark(1); await mark(2, "open", { lat: 50.45028, lon: 30.5234 });
  await mark(3, "open", { lat: 50.4519, lon: 30.5234 });
  assert.deepEqual(await s.list(), []);
  await mark(4, "open", { lat: 50.45, lon: 30.5234 });
  assert.equal((await s.list()).length, 1);
  assert.equal((await s.list())[0][2], 3);
});

test("два голоси «зачинено» ховають точку, один ні", async () => {
  for (const n of [1, 2, 3]) await mark(n);
  await mark(4, "closed");
  assert.equal((await s.list()).length, 1);
  await mark(5, "closed");
  assert.deepEqual(await s.list(), []);
  await mark(6); await mark(7);
  assert.equal((await s.list())[0][2], 5);
});

test("«зачинено» без жодної позначки точки не створює", async () => {
  await mark(1, "closed");
  const [found] = await db.exec([["HGETALL", "sh:pub"]]);
  assert.deepEqual(found, []);
  for (const n of [2, 3, 4]) await mark(n);
  assert.equal((await s.list())[0][2], 3);
});

test("відкликана позначка зникає, точка теж", async () => {
  for (const n of [1, 2, 3]) await mark(n);
  await mark(2, "none");
  assert.deepEqual(await s.list(), []);
});

test("через пів року без підтверджень точка зникає сама", async () => {
  for (const n of [1, 2, 3]) await mark(n);
  clock += KEEP_DAYS * DAY;
  assert.equal((await s.list()).length, 1);
  clock += DAY;
  assert.deepEqual(await s.list(), []);
  // Нова позначка сама не воскрешає старі.
  await mark(4);
  assert.deepEqual(await s.list(), []);
});

test("області, де точок не показуємо, і чужі країни", async () => {
  assert.equal(allowedArea(50.45, 30.52), true); // Київ
  assert.equal(allowedArea(49.99, 36.23), true); // Харків
  assert.equal(allowedArea(46.48, 30.73), true); // Одеса
  assert.equal(allowedArea(47.84, 35.14), false); // Запоріжжя
  assert.equal(allowedArea(46.64, 32.62), false); // Херсон
  assert.equal(allowedArea(48.74, 37.58), false); // Краматорськ
  assert.equal(allowedArea(44.95, 34.1), false); // Сімферополь
  assert.equal(allowedArea(52.23, 21.01), false); // Варшава
  assert.equal(await mark(1, "open", { lat: 47.84, lon: 35.14 }), "area");
});

test("обмеження на кількість позначок за добу", async () => {
  let last;
  for (let i = 0; i < 31; i++) last = await mark(1, "open", { lat: 50.4 + i / 1000, lon: 30.5 });
  assert.equal(last, "limit");
  assert.equal(await mark(1, "none"), "ok");
  clock += DAY;
  assert.equal(await mark(1), "ok");
});

test("прибрану власником точку позначки не повертають", async () => {
  for (const n of [1, 2, 3]) await mark(n);
  assert.equal(await s.remove(KYIV.lat, KYIV.lon), 1);
  for (const n of [4, 5, 6]) await mark(n);
  assert.deepEqual(await s.list(), []);
});

test("у сховищі немає ні номера пристрою, ні IP", async () => {
  await mark(7, "open", KYIV, "203.0.113.77");
  const [pid] = (await db.exec([["GEOSEARCH", "sh:geo", "FROMLONLAT", KYIV.lon, KYIV.lat, "BYRADIUS", 40, "m", "ASC", "COUNT", 1]]))[0];
  const text = JSON.stringify(await db.exec([["HGETALL", `sh:m:${pid}`]]));
  assert.ok(text.includes("open"));
  assert.ok(!text.includes("203.0.113") && !text.includes("0".repeat(20)));
});

test("мережа: IPv4 повністю, IPv6 до /48", () => {
  assert.equal(network("203.0.113.7"), "203.0.113.7");
  assert.equal(network("::ffff:203.0.113.7"), "203.0.113.7");
  assert.equal(network("2001:db8:12:34::1"), "2001:db8:12");
  assert.equal(network("2001:0db8:0012:ffff:1:2:3:4"), "2001:db8:12");
  assert.equal(network("2001:db8::1"), "2001:db8:0");
});

test("хибні запити відкидаються", () => {
  const ok = { v: 1, device: "a".repeat(32), lat: 50.450123, lon: 30.5, vote: "open" };
  assert.equal(parseVote(ok).lat, 50.45012);
  for (const bad of [null, [], { ...ok, v: 2 }, { ...ok, device: "x" }, { ...ok, lat: "50" }, { ...ok, lon: NaN }, { ...ok, vote: "yes" }]) {
    assert.equal(parseVote(bad), null);
  }
});

test("без змінних у Vercel нічого не приймається", async () => {
  assert.equal((await GET()).status, 503);
  const res = await POST(new Request("https://x/api/shelters", { method: "POST", body: "{}" }));
  assert.equal(res.status, 503);
});

test("обриси областей збігаються із застосунком", () => {
  assert.deepEqual(regions, JSON.parse(readFileSync(new URL("../../../app/assets/maps/ukraine_regions.json", import.meta.url), "utf8")));
});
