// Спільні позначки укриттів для застосунку.
//
//   GET  /api/shelters  точки, які підтвердили люди з трьох різних мереж
//   POST /api/shelters  {v: 1, device, lat, lon, vote: "open"|"closed"|"none"}
//
// Вимкнено, доки у Vercel немає всіх змінних:
//   SHARED_SHELTERS=on                      вмикач
//   KV_REST_API_URL, KV_REST_API_TOKEN      Redis (Upstash)
//   SHELTERS_SECRET                         довгий випадковий рядок для HMAC
//
// Правила підрахунку й що саме зберігається: _shelters.mjs.

import { fromEnv, parseVote } from "./_shelters.mjs";

const json = (status, body, headers = {}) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store", ...headers } });

const store = () => (process.env.SHARED_SHELTERS === "on" ? fromEnv() : null);

export async function GET() {
  const s = store();
  if (!s) return json(503, { error: "off" });
  try {
    return json(200, { v: 1, items: await s.list() }, { "Cache-Control": "public, max-age=0, s-maxage=900" });
  } catch (e) {
    console.error("shelters list", e.message);
    return json(503, { error: "storage" });
  }
}

export async function POST(request) {
  const s = store();
  if (!s) return json(503, { error: "off" });
  const text = await request.text();
  let vote = null;
  try { vote = text.length <= 500 ? parseVote(JSON.parse(text)) : null; } catch { /* хибний JSON */ }
  if (!vote) return json(400, { error: "bad request" });
  // Цей заголовок ставить сам Vercel, клієнт його не підмінить.
  const ip = request.headers.get("x-real-ip");
  if (!ip) return json(400, { error: "no address" });
  try {
    const result = await s.vote(vote, ip);
    return json({ ok: 200, area: 422, limit: 429 }[result], result === "ok" ? { ok: true } : { error: result });
  } catch (e) {
    console.error("shelters vote", e.message);
    return json(503, { error: "storage" });
  }
}
