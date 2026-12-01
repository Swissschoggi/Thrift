import { createClient } from "jsr:@supabase/supabase-js@2";

Deno.serve(async (req: Request) => {
  const requestURL = new URL(req.url);
  const code = requestURL.searchParams.get("code");
  const state = requestURL.searchParams.get("state");
  const oauthError = requestURL.searchParams.get("error");

  if (oauthError) return htmlPage("Pinterest cancelled", "You can return to Thrift.", 400);
  if (!code || !state) return htmlPage("Missing code", "Pinterest did not return a code.", 400);

  const url = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const clientId = Deno.env.get("PINTEREST_CLIENT_ID");
  const clientSecret = Deno.env.get("PINTEREST_CLIENT_SECRET");
  const redirectURI = Deno.env.get("PINTEREST_REDIRECT_URI");

  if (!url || !serviceRoleKey || !clientId || !clientSecret || !redirectURI) {
    return htmlPage("Pinterest is not configured", "Add the Pinterest secrets first.", 500);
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
    return htmlPage("Link expired", "Start the Pinterest connection again from Thrift.", 400);
  }
  if (new Date(stateRow.expires_at).getTime() < Date.now()) {
    await admin.from("pinterest_oauth_states").delete().eq("state", state);
    return htmlPage("Link expired", "Start the Pinterest connection again from Thrift.", 400);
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
    return htmlPage("Pinterest connection failed", text, 502);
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

  if (saveError) return htmlPage("Could not save Pinterest", saveError.message, 500);

  return htmlPage("Pinterest connected", "Returning to Thrift…", 200, true);
});

function escapeHTML(value: string): string {
  return value.replace(/[&<>"']/g, (character) => {
    switch (character) {
      case "&": return "&amp;";
      case "<": return "&lt;";
      case ">": return "&gt;";
      case '"': return "&quot;";
      default: return "&#39;";
    }
  });
}

function htmlPage(title: string, message: string, status: number, connected = false): Response {
  const safeTitle = escapeHTML(title);
  const safeMessage = escapeHTML(message);
  const redirect = connected
    ? '<meta http-equiv="refresh" content="0;url=thrift://pinterest/connected">'
    : "";
  const link = connected
    ? '<p><a href="thrift://pinterest/connected">Open Thrift</a></p>'
    : "";

  return new Response(
    `<!doctype html><html><head><meta charset="utf-8">${redirect}<title>${safeTitle}</title></head>
<body style="font-family:-apple-system,BlinkMacSystemFont,sans-serif;background:#f6f1e9;color:#3a2a1f;padding:48px;text-align:center;">
<div style="max-width:520px;margin:0 auto;background:#fffdf9;border:1px solid #e6dccd;border-radius:20px;padding:32px;">
<div style="font-size:24px;font-weight:800;color:#8a5636;margin-bottom:16px;">Thrift</div>
<h1 style="font-size:20px;">${safeTitle}</h1><p style="color:#5d4a3c;">${safeMessage}</p>${link}</div></body></html>`,
    {
      status,
      headers: { "Content-Type": "text/html; charset=utf-8" },
    },
  );
}
