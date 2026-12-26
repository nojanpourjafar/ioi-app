// The function alone, with the auth server faked: the local stack cannot be made to fail on demand.
// Run: node --test supabase/tests/api/delete_account.test.mjs (Node 22.18 or later, which reads TypeScript)
import assert from "node:assert/strict";
import { test } from "node:test";

let handle;
globalThis.Deno = { env: { get: (name) => (name === "SUPABASE_SECRET_KEYS" ? undefined : "x") }, serve: (f) => (handle = f) };
await import("../../functions/delete-account/index.ts");

async function answer(status, body = {}) {
  const calls = [];
  globalThis.fetch = async (url) => {
    calls.push(url);
    return new Response(JSON.stringify(body), { status });
  };
  const reply = await handle(new Request("http://localhost", { method: "POST" }));
  return [reply.status, calls.length];
}

test("an auth server that is down or busy is not a signed-out caller", async () => {
  for (const status of [429, 500, 503]) assert.deepEqual(await answer(status), [503, 1], `${status}`);
});

test("a refused token deletes nothing, and a deleted account is already done", async () => {
  assert.deepEqual(await answer(401), [401, 1]);
  assert.deepEqual(await answer(403, { error_code: "user_not_found" }), [204, 1]);
});

test("a banned account loses its profile but not its ban", async () => {
  const day = 86_400_000;
  const until = (ms) => ({ id: "u", banned_until: new Date(Date.now() + ms).toISOString() });
  assert.deepEqual(await answer(200, until(day)), [204, 2]);
  assert.deepEqual(await answer(200, until(-day)), [204, 3]);
  assert.deepEqual(await answer(200, { id: "u" }), [204, 3]);
});
