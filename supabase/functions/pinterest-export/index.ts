import { createClient } from "jsr:@supabase/supabase-js@2";

const API = "https://api.pinterest.com";

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return json({ error: "Missing bearer token" }, 401);
  }

  const supabaseURL = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const clientId = Deno.env.get("PINTEREST_CLIENT_ID");
  const clientSecret = Deno.env.get("PINTEREST_CLIENT_SECRET");

  if (!supabaseURL || !anonKey || !serviceRoleKey) {
    return json({ error: "Server is not configured" }, 500);
  }

  const caller = createClient(supabaseURL, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: userData, error: userError } = await caller.auth.getUser();
  if (userError || !userData.user) return json({ error: "Invalid session" }, 401);

  const body = await req.json().catch(() => ({}));
  const name = String(body.name ?? "").trim();
  const description = String(body.description ?? "").trim();
  const photoIDs: string[] = Array.isArray(body.photoIDs) ? body.photoIDs : [];
  const isPublic = body.isPublic !== false;

  if (!name) return json({ error: "Board name is required" }, 400);
  if (photoIDs.length === 0) return json({ error: "No photos selected" }, 400);

  const admin = createClient(supabaseURL, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: account } = await admin
    .from("pinterest_accounts")
    .select("*")
    .eq("user_id", userData.user.id)
    .maybeSingle();

  if (!account) return json({ error: "Pinterest is not connected" }, 409);

  let accessToken: string = account.access_token;
  let refreshToken: string | null = account.refresh_token ?? null;

  if (account.expires_at && new Date(account.expires_at).getTime() - 5 * 60 * 1000 < Date.now()) {
    if (!refreshToken || !clientId || !clientSecret) {
      return json({ error: "Pinterest session expired. Reconnect Pinterest." }, 401);
    }

    const refreshed = await refreshPinterestToken(refreshToken, clientId, clientSecret);
    if (!refreshed) {
      return json({ error: "Pinterest session expired. Reconnect Pinterest." }, 401);
    }

    accessToken = refreshed.access_token;
    refreshToken = refreshed.refresh_token ?? refreshToken;

    await admin.from("pinterest_accounts").update({
      access_token: accessToken,
      refresh_token: refreshToken,
      expires_at: refreshed.expires_in
        ? new Date(Date.now() + Number(refreshed.expires_in) * 1000).toISOString()
        : null,
    }).eq("user_id", userData.user.id);
  }

  const { data: photos, error: photoError } = await admin
    .from("shop_photos")
    .select("id,caption,storage_path")
    .in("id", photoIDs);

  if (photoError || !photos?.length) {
    return json({ error: "Could not load those photos" }, 400);
  }

  let boardID: string | null = null;

  const boardsResponse = await pinterestFetch("/v5/boards?page_size=100", accessToken);
  if (boardsResponse.ok) {
    const boards = await boardsResponse.json();
    const existing = (boards.items ?? []).find((board: { name: string }) =>
      board.name.trim().toLowerCase() === name.toLowerCase()
    );
    boardID = existing?.id ?? null;
  }

  if (!boardID) {
    const createResponse = await pinterestFetch("/v5/boards", accessToken, "POST", {
      name,
      description,
      privacy: isPublic ? "PUBLIC" : "SECRET",
    });

    if (!createResponse.ok) {
      return json({ error: await createResponse.text() }, 502);
    }

    const created = await createResponse.json();
    boardID = created.id;
  }

  if (!boardID) return json({ error: "Could not create the Pinterest board" }, 502);

  let created = 0;
  let failed = 0;

  for (const photo of photos) {
    const imageURL = `${supabaseURL}/storage/v1/object/public/shop-photos/${photo.storage_path}`;
    const pinResponse = await pinterestFetch("/v5/pins", accessToken, "POST", {
      board_id: boardID,
      title: name,
      description: photo.caption ?? description,
      media_source: {
        source_type: "image_url",
        url: imageURL,
      },
    });

    if (pinResponse.ok) {
      created += 1;
    } else {
      failed += 1;
    }
  }

  return json({
    boardID,
    created,
    failed,
    total: photos.length,
  }, 200);
});

async function pinterestFetch(
  path: string,
  accessToken: string,
  method = "GET",
  body?: unknown,
): Promise<Response> {
  return await fetch(`${API}${path}`, {
    method,
    headers: {
      Authorization: `Bearer ${accessToken}`,
      "Content-Type": "application/json",
    },
    body: body ? JSON.stringify(body) : undefined,
  });
}

async function refreshPinterestToken(
  refreshToken: string,
  clientId: string,
  clientSecret: string,
): Promise<{ access_token: string; refresh_token?: string; expires_in?: number } | null> {
  const basic = btoa(`${clientId}:${clientSecret}`);
  const response = await fetch(`${API}/v5/oauth/token`, {
    method: "POST",
    headers: {
      Authorization: `Basic ${basic}`,
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body: new URLSearchParams({
      grant_type: "refresh_token",
      refresh_token: refreshToken,
    }),
  });

  if (!response.ok) return null;
  return await response.json();
}

function json(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", Connection: "keep-alive" },
  });
}
