// Пересилання вхідної пошти домену uautonomy.app на особисту скриньку.
//
// Resend приймає листи на будь-яку адресу @uautonomy.app і надсилає сюди
// вебхук `email.received`. Функція перевіряє підпис вебхука, бере повний
// лист через API Resend і пересилає його на FORWARD_TO із Reply-To
// відправника, щоб відповідь із Gmail ішла одразу людині.
//
// Змінні середовища у Vercel (проєкт `uautonomy`):
//   RESEND_API_KEY         ключ Resend (надсилання + читання вхідних)
//   RESEND_WEBHOOK_SECRET  секрет вебхука (whsec_...)
//   FORWARD_TO             куди пересилати, кілька адрес через кому
//   FORWARD_FROM           (необов'язково) від кого, типово support@uautonomy.app

import { createHmac, timingSafeEqual } from "node:crypto";

const API = "https://api.resend.com";
const DOMAIN = "uautonomy.app";
const MAX_ATTACH_BYTES = 20 * 1024 * 1024;
const TOLERANCE_SEC = 5 * 60;

export function verifySignature(secret, id, timestamp, body, signatureHeader, now = Date.now()) {
  if (!secret || !id || !timestamp || !signatureHeader) return false;
  const ts = Number(timestamp);
  if (!Number.isFinite(ts) || Math.abs(now / 1000 - ts) > TOLERANCE_SEC) return false;
  const key = Buffer.from(secret.replace(/^whsec_/, ""), "base64");
  const expected = createHmac("sha256", key).update(`${id}.${timestamp}.${body}`).digest();
  return signatureHeader.split(" ").some((part) => {
    const [version, sig] = part.split(",");
    if (version !== "v1" || !sig) return false;
    const got = Buffer.from(sig, "base64");
    return got.length === expected.length && timingSafeEqual(got, expected);
  });
}

function addressOf(value) {
  const s = String(value || "");
  const m = s.match(/<([^>]+)>/);
  return (m ? m[1] : s).trim().toLowerCase();
}

function escapeHtml(s) {
  return String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
}

async function resend(path, init = {}) {
  const res = await fetch(API + path, {
    ...init,
    headers: { Authorization: `Bearer ${process.env.RESEND_API_KEY}`, "Content-Type": "application/json", ...(init.headers || {}) },
  });
  const text = await res.text();
  let json;
  try { json = text ? JSON.parse(text) : {}; } catch { json = { raw: text }; }
  if (!res.ok) throw new Error(`Resend ${path} ${res.status}: ${text.slice(0, 300)}`);
  return json;
}

async function loadAttachments(emailId) {
  let list;
  try {
    list = await resend(`/emails/receiving/${emailId}/attachments`);
  } catch (e) {
    console.warn("attachments list failed", e.message);
    return { attachments: [], skipped: [] };
  }
  const items = Array.isArray(list?.data) ? list.data : [];
  const attachments = [];
  const skipped = [];
  let total = 0;
  for (const a of items) {
    const name = a.filename || "attachment";
    const size = Number(a.size) || 0;
    if (!a.download_url || total + size > MAX_ATTACH_BYTES) { skipped.push(name); continue; }
    try {
      const r = await fetch(a.download_url);
      if (!r.ok) throw new Error(String(r.status));
      const buf = Buffer.from(await r.arrayBuffer());
      total += buf.length;
      if (total > MAX_ATTACH_BYTES) { skipped.push(name); continue; }
      attachments.push({ filename: name, content: buf.toString("base64"), content_type: a.content_type || undefined });
    } catch (e) {
      console.warn("attachment download failed", name, e.message);
      skipped.push(name);
    }
  }
  return { attachments, skipped };
}

export async function POST(request) {
  const body = await request.text();
  const ok = verifySignature(
    process.env.RESEND_WEBHOOK_SECRET,
    request.headers.get("svix-id"),
    request.headers.get("svix-timestamp"),
    body,
    request.headers.get("svix-signature"),
  );
  if (!ok) return new Response("invalid signature", { status: 401 });

  let event;
  try { event = JSON.parse(body); } catch { return new Response("bad json", { status: 400 }); }
  if (event?.type !== "email.received") return new Response("ignored", { status: 200 });

  const emailId = event.data?.email_id;
  if (!emailId) return new Response("no email_id", { status: 400 });

  const forwardTo = String(process.env.FORWARD_TO || "").split(",").map((s) => s.trim()).filter(Boolean);
  if (!forwardTo.length) return new Response("FORWARD_TO not set", { status: 500 });

  const email = await resend(`/emails/receiving/${emailId}`);
  const sender = email.from || event.data.from || "";
  // Не пересилаємо власні листи, щоб не було петлі.
  if (addressOf(sender).endsWith("@" + DOMAIN)) return new Response("own domain, skipped", { status: 200 });

  const to = [].concat(email.to || event.data.to || []).join(", ");
  const subject = email.subject || event.data.subject || "(без теми)";
  const date = email.created_at || event.created_at || "";
  const { attachments, skipped } = await loadAttachments(emailId);

  const headerText = `Від: ${sender}\nКому: ${to}\nДата: ${date}\n` + (skipped.length ? `Не вклалися вкладення: ${skipped.join(", ")} (дивіться в Resend)\n` : "");
  const headerHtml = `<div style="font:13px sans-serif;color:#555;border-bottom:1px solid #ddd;padding-bottom:8px;margin-bottom:12px">` +
    `Від: ${escapeHtml(sender)}<br>Кому: ${escapeHtml(to)}<br>Дата: ${escapeHtml(date)}` +
    (skipped.length ? `<br>Не вклалися вкладення: ${escapeHtml(skipped.join(", "))} (дивіться в Resend)` : "") + `</div>`;

  const payload = {
    from: process.env.FORWARD_FROM || `Автономія <support@${DOMAIN}>`,
    to: forwardTo,
    reply_to: sender || undefined,
    subject: `[${to || DOMAIN}] ${subject}`.slice(0, 900),
    text: headerText + "\n" + (email.text || (email.html ? "" : "(лист без тексту)")),
    html: email.html ? headerHtml + email.html : undefined,
    attachments: attachments.length ? attachments : undefined,
  };

  await resend("/emails", { method: "POST", headers: { "Idempotency-Key": `fwd-${emailId}` }, body: JSON.stringify(payload) });
  return new Response("forwarded", { status: 200 });
}

export function GET() {
  return new Response("ok", { status: 200 });
}
