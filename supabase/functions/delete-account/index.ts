// Deletes the caller's account. Safe to call again after any partial failure.
const url = Deno.env.get("SUPABASE_URL")!;
// The new secret key where there is one; the legacy service_role key is being retired.
const secret = JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}").default;
const key: string = secret ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
// A secret key is not a JWT, so it goes on `apikey` alone.
const admin: Record<string, string> = secret ? { apikey: key } : { apikey: key, Authorization: `Bearer ${key}` };
const reply = (status: number) => new Response(null, { status });

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return reply(405);

  // The auth server, not the request, says who is calling.
  const who = await fetch(`${url}/auth/v1/user`, {
    headers: { apikey: key, Authorization: req.headers.get("Authorization") ?? "" },
  });
  const user = await who.json().catch(() => ({}));
  if (!who.ok) {
    // already deleted by an earlier call whose answer was lost
    const gone = user.error_code === "user_not_found" || user.code === "user_not_found";
    // 401 makes the app treat the session as over, which a busy or broken auth server has not said.
    const down = who.status === 429 || who.status >= 500;
    return reply(gone ? 204 : down ? 503 : 401);
  }
  if (!user.id) return reply(401);

  // Profile first: that ends all access, including for tokens issued earlier.
  const profile = await fetch(`${url}/rest/v1/profiles?id=eq.${user.id}`, { method: "DELETE", headers: admin });
  if (!profile.ok) return reply(500);

  // The ban is on this user. Deleting it would let the same address sign up again.
  if (Date.parse(user.banned_until) > Date.now()) return reply(204);

  const account = await fetch(`${url}/auth/v1/admin/users/${user.id}`, { method: "DELETE", headers: admin });
  return reply(account.ok || account.status === 404 ? 204 : 500);
});
