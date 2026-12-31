// Passes locked contact cards between the phones of one crew. A Cloudflare Worker with a D1 database.
// It gets a code for each duty (the slot) and a locked card (the box). It never gets a name, a crew number, a phone number or a key.

const CODE = /^[0-9a-f]{64}$/;
/// Every card is filled up to the same length before it is locked, so its size says nothing.
const BOX = /^[A-Za-z0-9+/]{720}$/;
const DAY = 86400, MOST_CARDS = 150, MOST_IN_A_SLOT = 60, MOST_BYTES = 200_000;

const answer = (status, body = {}) => new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json", "cache-control": "no-store" } });

/// The phone's own secret is not kept, only its fingerprint. With it a phone replaces or removes its own cards, and nobody else's.
async function fingerprint(secret) {
  const bytes = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(secret)));
  return [...bytes].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

/// Puts a phone's cards in place of all it left before. An empty list removes everything.
async function keep({ owner, cards }, db, now) {
  if (!CODE.test(owner) || !Array.isArray(cards) || cards.length > MOST_CARDS) return answer(400);
  const good = cards.every((card) => card && CODE.test(card.slot) && BOX.test(card.box) && Number.isInteger(card.until) && card.until > now && card.until < now + 62 * DAY);
  if (!good || new Set(cards.map((card) => card.slot)).size !== cards.length) return answer(400);
  const who = await fingerprint(owner);
  // Both or neither.
  await db.batch([
    db.prepare("DELETE FROM cards WHERE owner = ?1").bind(who),
    db.prepare(`INSERT INTO cards (slot, owner, until, box)
      SELECT json_extract(value, '$.slot'), ?1, json_extract(value, '$.until'), json_extract(value, '$.box') FROM json_each(?2)
      WHERE (SELECT COUNT(*) FROM cards WHERE slot = json_extract(value, '$.slot')) < ?3`).bind(who, JSON.stringify(cards), MOST_IN_A_SLOT),
  ]);
  return answer(200);
}

/// The boxes left in these slots. Only a phone that knows a duty's whole crew list can name its slot.
async function look({ slots }, db, now) {
  if (!Array.isArray(slots) || slots.length > MOST_CARDS || !slots.every((slot) => CODE.test(slot))) return answer(400);
  const { results } = await db.prepare("SELECT slot, box FROM cards WHERE until > ?2 AND slot IN (SELECT value FROM json_each(?1))").bind(JSON.stringify(slots), now).all();
  const cards = {};
  for (const { slot, box } of results) (cards[slot] ??= []).push(box);
  return answer(200, { cards });
}

export default {
  async fetch(request, env) {
    const job = { "/keep": keep, "/look": look }[new URL(request.url).pathname];
    if (!job) return answer(404);
    if (request.method !== "POST") return answer(405);
    // Counts the calls of one address for a minute, and keeps no list of addresses.
    if (env.LIMIT && !(await env.LIMIT.limit({ key: request.headers.get("cf-connecting-ip") ?? "" })).success) return answer(429);
    const text = await request.text();
    if (text.length > MOST_BYTES) return answer(413);
    let body;
    try { body = JSON.parse(text); } catch { return answer(400); }
    if (!body || typeof body !== "object") return answer(400);
    return job(body, env.DB, Math.floor(Date.now() / 1000));
  },

  /// Once an hour: cards whose duty is over are erased.
  async scheduled(_, env) {
    await env.DB.prepare("DELETE FROM cards WHERE until <= ?1").bind(Math.floor(Date.now() / 1000)).run();
  },
};
