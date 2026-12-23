// Спільні позначки укриттів: подивитися, що бачать усі, і прибрати хибну точку.
//
//   node tools/site/shared_shelters.mjs list
//   node tools/site/shared_shelters.mjs remove 50.4501 30.5234
//
// Потрібні ті самі змінні, що й у Vercel: KV_REST_API_URL, KV_REST_API_TOKEN,
// SHELTERS_SECRET. Прибрану точку нові позначки вже не повернуть.
import { fromEnv } from "../../site/api/_shelters.mjs";

const [cmd, lat, lon] = process.argv.slice(2);
const store = fromEnv();
if (!store) throw new Error("немає KV_REST_API_URL, KV_REST_API_TOKEN або SHELTERS_SECRET");
if (cmd === "list") {
  for (const [a, b, n, day] of await store.list()) console.log(`${a} ${b}  людей: ${n}, востаннє ${day}`);
} else if (cmd === "remove" && Number.isFinite(+lat) && Number.isFinite(+lon) && lat && lon) {
  console.log(`прибрано точок: ${await store.remove(+lat, +lon)}`);
} else {
  console.error("list | remove <широта> <довгота>");
  process.exitCode = 1;
}
