// Deletes the caller's account. Safe to call again after any partial failure.
const url = Deno.env.get("SUPABASE_URL")!;
const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const admin = { apikey: key, Authorization: `Bearer ${key}` };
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
    return reply(gone ? 204 : 401);
  }
  if (!user.id) return reply(401);

  // Profile first: that ends all access, including for tokens issued earlier.
  const profile = await fetch(`${url}/rest/v1/profiles?id=eq.${user.id}`, { method: "DELETE", headers: admin });
  if (!profile.ok) return reply(500);

  const account = await fetch(`${url}/auth/v1/admin/users/${user.id}`, { method: "DELETE", headers: admin });
  return reply(account.ok || account.status === 404 ? 204 : 500);
});
