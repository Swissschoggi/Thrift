import { createClient } from "jsr:@supabase/supabase-js@2";

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") {
    return json({ error: "Method not allowed" }, 405);
  }

  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return json({ error: "Missing bearer token" }, 401);
  }

  const supabaseURL = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

  if (!supabaseURL || !anonKey || !serviceRoleKey) {
    return json({ error: "Server is not configured" }, 500);
  }

  const caller = createClient(supabaseURL, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data, error } = await caller.auth.getUser();
  if (error || !data.user) {
    return json({ error: "Invalid session" }, 401);
  }

  const admin = createClient(supabaseURL, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: photos } = await admin
    .from("shop_photos")
    .select("storage_path")
    .eq("user_id", data.user.id);

  const { data: wishlistPhotos } = await admin
    .from("wishlist_items")
    .select("photo_path")
    .eq("user_id", data.user.id)
    .not("photo_path", "is", null);

  const storagePaths = [
    ...(photos ?? []).map((photo: { storage_path: string }) => photo.storage_path),
    ...(wishlistPhotos ?? []).map((item: { photo_path: string | null }) => item.photo_path),
  ].filter((path): path is string => Boolean(path));

  if (storagePaths.length) {
    await admin.storage.from("shop-photos").remove(storagePaths);
  }

  const { error: deleteError } = await admin.auth.admin.deleteUser(data.user.id);
  if (deleteError) {
    return json({ error: deleteError.message }, 500);
  }

  return json({ ok: true }, 200);
});

function json(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      Connection: "keep-alive",
    },
  });
}
