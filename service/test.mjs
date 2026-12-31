// The service with a real SQLite database behind it, and the lock of Sources/CrewLock.swift done a second time. Run: node --test service/test.mjs
import assert from "node:assert/strict";
import { createCipheriv, createDecipheriv, createHmac, pbkdf2Sync, randomBytes } from "node:crypto";
import { readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
import { beforeEach, test } from "node:test";
import worker from "./worker.js";

/// D1's calls on Node's own SQLite.
function d1() {
  const db = new DatabaseSync(":memory:");
  db.exec(readFileSync(new URL("schema.sql", import.meta.url), "utf8"));
  const prepare = (sql, values = []) => ({
    bind: (...values) => prepare(sql, values),
    all: async () => ({ results: db.prepare(sql).all(...values) }),
    run: async () => db.prepare(sql).run(...values),
  });
  const batch = async (jobs) => {
    db.exec("BEGIN");
    try { for (const job of jobs) await job.run(); db.exec("COMMIT"); } catch (error) { db.exec("ROLLBACK"); throw error; }
  };
  return { prepare, batch, count: () => db.prepare("SELECT COUNT(*) AS n FROM cards").get().n, raw: db };
}

const now = Math.floor(Date.now() / 1000), day = 86400;
const code = () => randomBytes(32).toString("hex"), box = () => randomBytes(540).toString("base64");
let env;
beforeEach(() => { env = { DB: d1() }; });

async function call(path, body, method = "POST") {
  const request = new Request("https://service.test" + path, { method, body: method === "GET" ? undefined : typeof body === "string" ? body : JSON.stringify(body) });
  const answer = await worker.fetch(request, env);
  return { status: answer.status, ...(await answer.json()) };
}
const card = (slot, more = {}) => ({ slot, until: now + day, box: box(), ...more });

test("a card left by one phone is found by another, and only in its slot", async () => {
  const [mine, other] = [code(), code()], left = card(mine);
  assert.equal((await call("/keep", { owner: code(), cards: [left] })).status, 200);
  assert.deepEqual((await call("/look", { slots: [mine, other] })).cards, { [mine]: [left.box] });
  assert.deepEqual((await call("/look", { slots: [other] })).cards, {});
});

test("a phone replaces and removes its own cards, never those of another", async () => {
  const slot = code(), old = code(), [me, them] = [code(), code()], theirs = card(slot), second = card(slot);
  await call("/keep", { owner: me, cards: [card(slot), card(old)] });
  await call("/keep", { owner: them, cards: [theirs] });
  await call("/keep", { owner: me, cards: [second] });
  const found = (await call("/look", { slots: [slot, old] })).cards;
  assert.deepEqual(new Set(found[slot]), new Set([theirs.box, second.box]));
  assert.equal(found[old], undefined);
  await call("/keep", { owner: me, cards: [] });
  assert.deepEqual((await call("/look", { slots: [slot] })).cards, { [slot]: [theirs.box] });
});

test("the phone's secret is not in the database", async () => {
  const owner = code();
  await call("/keep", { owner, cards: [card(code())] });
  assert.ok(!JSON.stringify(env.DB.raw.prepare("SELECT * FROM cards").all()).includes(owner));
});

test("a card is gone when its time is over, and erased at the next cleaning", async () => {
  const slot = code();
  await call("/keep", { owner: code(), cards: [card(slot)] });
  env.DB.raw.exec(`UPDATE cards SET until = ${now - 1}`);
  assert.deepEqual((await call("/look", { slots: [slot] })).cards, {});
  assert.equal(env.DB.count(), 1);
  await worker.scheduled(null, env);
  assert.equal(env.DB.count(), 0);
});

test("anything else is refused and changes nothing", async () => {
  const owner = code(), slot = code();
  await call("/keep", { owner, cards: [card(slot)] });
  const bad = [
    { owner: "me", cards: [] }, { owner }, { owner, cards: "all" }, { owner, cards: [null] }, { owner, cards: [card("x")] },
    { owner, cards: [card(slot, { box: "+212600000001" })] }, { owner, cards: [card(slot, { until: now - 1 })] }, { owner, cards: [card(slot, { until: now + 70 * day })] },
    { owner, cards: [card(slot, { until: "1); DROP TABLE cards" })] }, { owner, cards: [card(slot), card(slot)] }, { owner, cards: Array.from({ length: 151 }, () => card(code())) },
  ];
  for (const body of bad) assert.equal((await call("/keep", body)).status, 400, JSON.stringify(body).slice(0, 80));
  for (const body of [{}, { slots: "x" }, { slots: ["' OR 1=1"] }, "not json", "null"]) assert.equal((await call("/look", body)).status, 400);
  assert.equal((await call("/look", "x".repeat(200_001))).status, 413);
  assert.equal((await call("/look", null, "GET")).status, 405);
  assert.equal((await call("/", {})).status, 404);
  assert.equal(env.DB.count(), 1);
});

test("a slot cannot be flooded", async () => {
  const slot = code();
  for (let n = 0; n < 65; n++) await call("/keep", { owner: code(), cards: [card(slot)] });
  assert.equal(env.DB.count(), 60);
});

test("a full roster fits in one call", async () => {
  const cards = Array.from({ length: 150 }, () => card(code()));
  assert.equal((await call("/keep", { owner: code(), cards })).status, 200);
  assert.equal(Object.keys((await call("/look", { slots: cards.map((one) => one.slot) })).cards).length, 150);
});

test("too many calls from one address are refused", async () => {
  env.LIMIT = { limit: async () => ({ success: false }) };
  assert.equal((await call("/look", { slots: [] })).status, 429);
});

// MARK: The lock. Tests/CrewTests.swift holds the same words and the same results.

export function lock(words) {
  const master = pbkdf2Sync(words, "Roster crew card 1", 200_000, 32, "sha256");
  const part = (name) => createHmac("sha256", master).update(name).digest();
  return { slot: part("slot").toString("hex"), key: part("key") };
}
function seal(text, { slot, key }, nonce) {
  const cipher = createCipheriv("aes-256-gcm", key, nonce);
  cipher.setAAD(Buffer.from(slot));
  return Buffer.concat([nonce, cipher.update(text.padEnd(512, " "), "utf8"), cipher.final(), cipher.getAuthTag()]).toString("base64");
}
function open(sealed, { slot, key }) {
  const all = Buffer.from(sealed, "base64"), cipher = createDecipheriv("aes-256-gcm", key, all.subarray(0, 12));
  cipher.setAAD(Buffer.from(slot));
  cipher.setAuthTag(all.subarray(-16));
  return Buffer.concat([cipher.update(all.subarray(12, -16)), cipher.final()]).toString("utf8").trimEnd();
}
const words = "AT 760-15DEC2026-CMN|4242 TESTEUR SAMI,7001 ALAMI YOUSSEF,7002 BENNIS NADIA,7003 TAZI KARIM,7004 FASSI LINA";
const said = '{"crew":"7001","email":"youssef@example.com","made":1797250000,"phone":"+212600000002","whatsApp":true}';

test("the lock gives the same result as in the app", () => {
  const made = lock(words), sealed = seal(said, made, Buffer.from("000102030405060708090a0b", "hex"));
  assert.equal(sealed.length, 720);
  assert.equal(open(sealed, made), said);
  const swift = readFileSync(new URL("../Tests/CrewTests.swift", import.meta.url), "utf8");
  for (const one of [words, made.slot, made.key.toString("hex"), sealed]) assert.ok(swift.includes(one), "Not in Tests/CrewTests.swift: " + one);
});

test("one other name in the crew list opens nothing", () => {
  const made = lock(words), other = lock(words.replace("7003", "7009"));
  assert.notEqual(made.slot, other.slot);
  assert.throws(() => open(seal(said, made, randomBytes(12)), other));
  assert.throws(() => open(seal(said, made, randomBytes(12)), { ...made, slot: other.slot }));
});
