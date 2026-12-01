import { createClient } from "jsr:@supabase/supabase-js@2";

Deno.serve(async (req: Request) => {
  const requestURL = new URL(req.url);
  const code = requestURL.searchParams.get("code");
  const state = requestURL.searchParams.get("state");
  const oauthError = requestURL.searchParams.get("error");

  if (oauthError) return redirectToApp("error", "Pinterest cancelled. You can try again from Thrift.");
  if (!code || !state) return redirectToApp("error", "Pinterest did not return a code.");

  const url = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const clientId = Deno.env.get("PINTEREST_CLIENT_ID");
  const clientSecret = Deno.env.get("PINTEREST_CLIENT_SECRET");
  const redirectURI = Deno.env.get("PINTEREST_REDIRECT_URI");

  if (!url || !serviceRoleKey || !clientId || !clientSecret || !redirectURI) {
    return redirectToApp("error", "Pinterest is not configured yet.");
  }

  const admin = createClient(url, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: stateRow, error: stateError } = await admin
    .from("pinterest_oauth_states")
    .select("user_id, expires_at")
    .eq("state", state)
    .maybeSingle();

  if (stateError || !stateRow) {
    return redirectToApp("error", "That Pinterest link expired. Start the connection again from Thrift.");
  }
  if (new Date(stateRow.expires_at).getTime() < Date.now()) {
    await admin.from("pinterest_oauth_states").delete().eq("state", state);
    return redirectToApp("error", "That Pinterest link expired. Start the connection again from Thrift.");
  }

  const basic = btoa(`${clientId}:${clientSecret}`);
  const tokenResponse = await fetch("https://api.pinterest.com/v5/oauth/token", {
    method: "POST",
    headers: {
      Authorization: `Basic ${basic}`,
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body: new URLSearchParams({
      grant_type: "authorization_code",
      code,
      redirect_uri: redirectURI,
    }),
  });

  if (!tokenResponse.ok) {
    const text = await tokenResponse.text();
    return redirectToApp("error", `Pinterest connection failed: ${text}`);
  }

  const token = await tokenResponse.json();
  const expiresAt = token.expires_in
    ? new Date(Date.now() + Number(token.expires_in) * 1000).toISOString()
    : null;

  const { error: saveError } = await admin.from("pinterest_accounts").upsert({
    user_id: stateRow.user_id,
    access_token: token.access_token,
    refresh_token: token.refresh_token ?? null,
    expires_at: expiresAt,
    scope: token.scope ?? null,
  });

  await admin.from("pinterest_oauth_states").delete().eq("state", state);

  if (saveError) return redirectToApp("error", `Could not save Pinterest: ${saveError.message}`);

  return redirectToApp("success");
});

function redirectToApp(status: "success" | "error", message?: string): Response {
  const url = new URL("https://thriftapp.info/pinterest-connected.html");
  url.searchParams.set("status", status);
  if (message) {
    url.searchParams.set("message", message);
  }

  return new Response(null, {
    status: 302,
    headers: {
      Location: url.toString(),
      "Cache-Control": "no-store",
    },
  });
}
