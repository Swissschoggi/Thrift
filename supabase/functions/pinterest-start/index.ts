import { createClient } from "jsr:@supabase/supabase-js@2";

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return json({ error: "Missing bearer token" }, 401);
  }

  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const clientId = Deno.env.get("PINTEREST_CLIENT_ID");
  const redirectURI = Deno.env.get("PINTEREST_REDIRECT_URI");

  if (!url || !anonKey || !serviceRoleKey) {
    return json({ error: "Server is not configured" }, 500);
  }
  if (!clientId || !redirectURI) {
    return json({ error: "Pinterest is not configured" }, 500);
  }

  const caller = createClient(url, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data, error } = await caller.auth.getUser();
  if (error || !data.user) return json({ error: "Invalid session" }, 401);

  const state = crypto.randomUUID();
  const expiresAt = new Date(Date.now() + 10 * 60 * 1000).toISOString();

  const admin = createClient(url, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { error: stateError } = await admin
    .from("pinterest_oauth_states")
    .insert({ state, user_id: data.user.id, expires_at: expiresAt });

  if (stateError) return json({ error: stateError.message }, 500);

  const oauth = new URL("https://www.pinterest.com/oauth/");
  oauth.searchParams.set("client_id", clientId);
  oauth.searchParams.set("redirect_uri", redirectURI);
  oauth.searchParams.set("response_type", "code");
  oauth.searchParams.set(
    "scope",
    "boards:read,boards:write,pins:write",
  );
  oauth.searchParams.set("state", state);

  return json({ url: oauth.toString() }, 200);
});

function json(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", Connection: "keep-alive" },
  });
}
