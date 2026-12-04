import { createClient } from "jsr:@supabase/supabase-js@2";

const SHORT_LINK_USER_AGENT = "Mozilla/5.0";
const LIST_USER_AGENT =
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";
const MAX_REDIRECTS = 5;
const MAX_IMPORT_PLACES = 500;
const FETCH_TIMEOUT_MS = 20_000;
const OSM_MATCH_RADIUS_METERS = 150;
const OSM_MAX_SPAN_DEGREES = 0.5;

const OVERPASS_ENDPOINTS = [
  "https://overpass.private.coffee/api/interpreter",
  "https://overpass.kumi.systems/api/interpreter",
  "https://overpass-api.de/api/interpreter",
];

const GOOGLE_HOST_PATTERN = /(^|\.)google\.[a-z]{2,}(\.[a-z]{2})?$/i;

function isGoogleMapsHost(hostname: string): boolean {
  const host = hostname.toLowerCase();
  return host === "maps.app.goo.gl" || GOOGLE_HOST_PATTERN.test(host);
}

type ImportErrorCode =
  | "invalid_request"
  | "invalid_url"
  | "not_a_list"
  | "list_unavailable"
  | "rate_limited"
  | "empty_list"
  | "list_truncated"
  | "parse_failed"
  | "upstream_error"
  | "unauthorized"
  | "server_error";

class ImportError extends Error {
  readonly code: ImportErrorCode;
  readonly status: number;
  readonly details?: Record<string, unknown>;

  constructor(
    code: ImportErrorCode,
    message: string,
    status: number,
    details?: Record<string, unknown>,
  ) {
    super(message);
    this.code = code;
    this.status = status;
    this.details = details;
  }
}

interface ParsedPlace {
  name: string;
  address: string | null;
  latitude: number;
  longitude: number;
  googlePlaceID: string | null;
  googleCID: string | null;
  sourceIndex: number;
  autoImportEligible: boolean;
  osmType: string | null;
}

interface ParsedList {
  id: string;
  title: string;
}

Deno.serve(async (req: Request) => {
  try {
    if (req.method !== "POST") {
      return jsonError("invalid_request", "Method not allowed.", 405);
    }

    await requireUser(req);

    let body: unknown;
    try {
      body = await req.json();
    } catch {
      throw new ImportError("invalid_request", "Request body must be JSON.", 400);
    }

    if (!body || typeof body !== "object" || Array.isArray(body)) {
      throw new ImportError("invalid_request", "Request body must be an object.", 400);
    }

    const rawURL = (body as Record<string, unknown>).url;
    if (typeof rawURL !== "string" || rawURL.trim().length === 0) {
      throw new ImportError("invalid_request", "A Google Maps list URL is required.", 400);
    }
    if (rawURL.length > 2_048) {
      throw new ImportError("invalid_url", "That URL is too long.", 400);
    }

    const inputURL = parseInputURL(rawURL.trim());
    const cookieJar = new Map<string, string>();
    const resolved = await resolveList(inputURL, cookieJar);
    const places = await fetchListPlaces(resolved, cookieJar);

    return json({
      list: {
        id: resolved.listID,
        title: places.title,
      },
      places: places.places,
      count: places.places.length,
    }, 200);
  } catch (error) {
    if (error instanceof ImportError) {
      return jsonError(error.code, error.message, error.status, error.details);
    }

    console.error("google-maps-list failed", error);
    return jsonError(
      "server_error",
      "The import service could not read that Google Maps list.",
      500,
    );
  }
});

async function requireUser(req: Request): Promise<void> {
  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    throw new ImportError("unauthorized", "Sign in to import a Google Maps list.", 401);
  }

  const supabaseURL = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!supabaseURL || !anonKey) {
    throw new ImportError("server_error", "The import service is not configured.", 500);
  }

  const caller = createClient(supabaseURL, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data, error } = await caller.auth.getUser();
  if (error || !data.user) {
    throw new ImportError("unauthorized", "Invalid session.", 401);
  }
}

function parseInputURL(raw: string): URL {
  const withScheme = raw.includes("://") ? raw : `https://${raw}`;

  let url: URL;
  try {
    url = new URL(withScheme);
  } catch {
    throw new ImportError("invalid_url", "Enter a valid Google Maps list link.", 400);
  }

  if (url.protocol !== "https:" || url.username || url.password) {
    throw new ImportError("invalid_url", "Use a public https Google Maps list link.", 400);
  }

  if (!isGoogleMapsHost(url.hostname)) {
    throw new ImportError(
      "invalid_url",
      "That link is not a Google Maps list link.",
      400,
    );
  }

  return url;
}

interface ResolvedList {
  listID: string;
  token: string | null;
  listPageURL: string;
}

async function resolveList(
  inputURL: URL,
  cookieJar: Map<string, string>,
): Promise<ResolvedList> {
  const direct = listIdentity(inputURL);
  if (direct.listID) {
    return direct as ResolvedList;
  }

  const { finalURL } = await fetchWithCookies(
    inputURL,
    {
      method: "GET",
      headers: {
        "User-Agent": SHORT_LINK_USER_AGENT,
        "Accept": "text/html,application/xhtml+xml",
      },
    },
    cookieJar,
  );

  const resolved = listIdentity(finalURL);
  if (!resolved.listID) {
    throw new ImportError(
      "not_a_list",
      "That link does not point to a Google Maps list. Share the list itself, not a single place or map view.",
      422,
    );
  }

  return resolved as ResolvedList;
}

function listIdentity(fromURL: URL): Partial<ResolvedList> {
  const listIDMatch =
    fromURL.href.match(/!2s(-?[\w-]+)!/) ??
    fromURL.href.match(/\/placelists\/list\/(-?[\w-]+)/);
  const listID = listIDMatch?.[1] ?? null;
  if (!listID) return {};

  const tokenMatch =
    fromURL.href.match(/token%3D([\w-]+)/) ??
    fromURL.href.match(/[?&]token=([\w-]+)/);
  const token = tokenMatch?.[1] ?? null;

  const listPageURL = `https://www.google.com/maps/placelists/list/${listID}${
    token ? `?token=${token}` : ""
  }`;

  return { listID, token, listPageURL };
}

async function fetchListPlaces(
  resolved: ResolvedList,
  cookieJar: Map<string, string>,
): Promise<{ title: string; places: ParsedPlace[] }> {
  const session = crypto.randomUUID().replaceAll("-", "");
  const pb = `!2e2!3e2!4i${MAX_IMPORT_PLACES}!6m3!1s${session}!15i204459!28e2!13s${
    encodeURIComponent(resolved.listPageURL)
  }!16b1`;
  const query = new URLSearchParams({
    authuser: "0",
    hl: "en",
    gl: "in",
  }).toString();
  const apiURL = new URL(
    `https://www.google.com/maps/preview/entitylist/getlist?${query}&pb=${pb}`,
  );

  let response: Response;
  try {
    const result = await fetchWithCookies(
      apiURL,
      {
        method: "GET",
        headers: {
          "User-Agent": LIST_USER_AGENT,
          "Accept": "application/json,text/plain,*/*",
        },
      },
      cookieJar,
    );
    response = result.response;
  } catch (error) {
    if (error instanceof ImportError) throw error;
    throw new ImportError(
      "upstream_error",
      "Google Maps did not respond to the list request.",
      502,
    );
  }

  if (response.status === 429) {
    throw new ImportError(
      "rate_limited",
      "Google Maps is rate limiting list imports. Try again later.",
      429,
    );
  }

  if (!response.ok) {
    throw new ImportError(
      "list_unavailable",
      "That list is not publicly readable. Check that link sharing is enabled.",
      404,
      { googleStatus: response.status },
    );
  }

  let text = await response.text();
  if (text.startsWith(")]}'")) {
    text = text.slice(4).trimStart();
  }

  let data: unknown;
  try {
    data = JSON.parse(text);
  } catch {
    throw new ImportError(
      "parse_failed",
      "Google Maps returned an unexpected list format. Nothing was imported.",
      422,
    );
  }

  const root = Array.isArray(data) ? data[0] : null;
  if (!Array.isArray(root)) {
    throw new ImportError(
      "parse_failed",
      "Google Maps returned an unexpected list format. Nothing was imported.",
      422,
    );
  }

  const title = typeof root[4] === "string" && root[4].trim()
    ? root[4].trim()
    : "Google Maps list";
  const rawPlaces = root[8];

  if (!Array.isArray(rawPlaces)) {
    throw new ImportError(
      "parse_failed",
      "Google Maps did not return a place list. Nothing was imported.",
      422,
    );
  }

  if (rawPlaces.length === 0) {
    throw new ImportError(
      "empty_list",
      "That Google Maps list is empty. Nothing was imported.",
      422,
    );
  }

  const totalCount = typeof root[12] === "number" ? root[12] : null;
  if (
    (totalCount !== null && totalCount > rawPlaces.length) ||
    (totalCount === null && rawPlaces.length >= MAX_IMPORT_PLACES)
  ) {
    throw new ImportError(
      "list_truncated",
      "That list is too large to import safely in one pass. Nothing was imported.",
      422,
      {
        returned: rawPlaces.length,
        total: totalCount,
        limit: MAX_IMPORT_PLACES,
      },
    );
  }

  const places: ParsedPlace[] = [];
  for (let index = 0; index < rawPlaces.length; index += 1) {
    places.push(parsePlace(rawPlaces[index], index));
  }

  const enriched = await enrichWithOSM(places);
  return { title, places: enriched };
}

async function enrichWithOSM(places: ParsedPlace[]): Promise<ParsedPlace[]> {
  if (places.length === 0) return places;

  const latitudes = places.map((place) => place.latitude);
  const longitudes = places.map((place) => place.longitude);
  const south = Math.min(...latitudes) - 0.01;
  const north = Math.max(...latitudes) + 0.01;
  const west = Math.min(...longitudes) - 0.01;
  const east = Math.max(...longitudes) + 0.01;

  if (north - south > OSM_MAX_SPAN_DEGREES || east - west > OSM_MAX_SPAN_DEGREES) {
    return places;
  }

  const query = `[out:json][timeout:25];
(
  nwr["shop"~"^(second_hand|charity|antiques|flea_market|consignment|vintage)$"](${south},${west},${north},${east});
  nwr["amenity"="marketplace"]["marketplace"="flea_market"](${south},${west},${north},${east});
  nwr["second_hand"="yes"](${south},${west},${north},${east});
);
out center tags;`;

  let elements: OverpassElement[];
  try {
    elements = await fetchOSM(query);
  } catch {
    return places;
  }

  const osmPlaces: OSMCandidate[] = elements.flatMap((element) => {
    const tags = element.tags ?? {};
    const name = tags.name ?? tags.operator ?? tags.brand ?? "";
    const latitude = element.lat ?? element.center?.lat;
    const longitude = element.lon ?? element.center?.lon;
    const normalizedName = normalizeName(name);

    if (!normalizedName || latitude == null || longitude == null) {
      return [];
    }

    const type = tags.shop ?? (tags.amenity === "marketplace" ? "flea_market" : null);
    return [{ normalizedName, tokens: nameTokens(normalizedName), latitude, longitude, type }];
  });

  return places.map((place) => {
    const normalizedName = normalizeName(place.name);
    const tokens = nameTokens(normalizedName);
    const match = osmPlaces.find((osm) =>
      namesMatch(normalizedName, tokens, osm) &&
      distanceMeters(place.latitude, place.longitude, osm.latitude, osm.longitude) <= OSM_MATCH_RADIUS_METERS
    );

    return {
      ...place,
      autoImportEligible: Boolean(match),
      osmType: match?.type ?? null,
    };
  });
}

interface OSMCandidate {
  normalizedName: string;
  tokens: Set<string>;
  latitude: number;
  longitude: number;
  type: string | null;
}

interface OverpassElement {
  lat?: number;
  lon?: number;
  center?: { lat: number; lon: number };
  tags?: Record<string, string>;
}

async function fetchOSM(query: string): Promise<OverpassElement[]> {
  const body = `data=${encodeURIComponent(query)}`;
  let lastError: unknown;

  for (const endpoint of OVERPASS_ENDPOINTS) {
    try {
      const response = await fetch(endpoint, {
        method: "POST",
        headers: {
          "Content-Type": "application/x-www-form-urlencoded; charset=utf-8",
          "Accept": "application/json",
          "User-Agent": "Thrift/1.0 (iOS Google Maps list import)",
        },
        body,
        signal: AbortSignal.timeout(FETCH_TIMEOUT_MS),
      });

      if (!response.ok) {
        lastError = new Error(`Overpass ${response.status}`);
        continue;
      }

      const data = await response.json();
      if (!Array.isArray(data?.elements)) {
        lastError = new Error("Overpass returned an unexpected shape");
        continue;
      }

      return data.elements as OverpassElement[];
    } catch (error) {
      lastError = error;
    }
  }

  throw lastError ?? new Error("Overpass request failed");
}

function normalizeName(value: string): string {
  return value
    .normalize("NFKD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, " ")
    .trim();
}

const NAME_STOP_WORDS = new Set([
  "the", "and", "of", "store", "shop", "thrift", "charity", "second", "hand",
  "secondhand", "inc", "ltd", "llc", "co", "company", "gmbh", "boutique",
]);

function nameTokens(normalizedName: string): Set<string> {
  return new Set(
    normalizedName
      .split(" ")
      .filter((token) => token.length >= 3 && !NAME_STOP_WORDS.has(token)),
  );
}

function namesMatch(
  normalizedName: string,
  tokens: Set<string>,
  osm: OSMCandidate,
): boolean {
  if (normalizedName === osm.normalizedName) return true;
  if (tokens.size === 0 || osm.tokens.size === 0) return false;

  const [smaller, larger] = tokens.size <= osm.tokens.size
    ? [tokens, osm.tokens]
    : [osm.tokens, tokens];

  return Array.from(smaller).every((token) => larger.has(token));
}

function distanceMeters(
  latitudeA: number,
  longitudeA: number,
  latitudeB: number,
  longitudeB: number,
): number {
  const earthRadius = 6_371_000;
  const toRadians = (value: number) => value * Math.PI / 180;
  const deltaLatitude = toRadians(latitudeB - latitudeA);
  const deltaLongitude = toRadians(longitudeB - longitudeA);
  const a = Math.sin(deltaLatitude / 2) ** 2
    + Math.cos(toRadians(latitudeA))
    * Math.cos(toRadians(latitudeB))
    * Math.sin(deltaLongitude / 2) ** 2;
  return earthRadius * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

function parsePlace(raw: unknown, sourceIndex: number): ParsedPlace {
  if (!Array.isArray(raw)) {
    throw invalidPlace(sourceIndex, "Place entry was not an array.");
  }

  const info = raw[1];
  const rawName = raw[2];
  if (!Array.isArray(info)) {
    throw invalidPlace(sourceIndex, "Place details were missing.");
  }
  if (typeof rawName !== "string" || rawName.trim().length === 0) {
    throw invalidPlace(sourceIndex, "Place name was missing.");
  }

  const name = rawName.trim();
  const rawAddress = info[4];
  const address = typeof rawAddress === "string" && rawAddress.trim().length
    ? rawAddress.trim()
    : null;

  const latlng = info[5];
  if (!Array.isArray(latlng) || latlng.length < 4) {
    throw invalidPlace(sourceIndex, "Place coordinates were missing.");
  }

  const latitude = latlng[2];
  const longitude = latlng[3];
  if (
    typeof latitude !== "number" ||
    typeof longitude !== "number" ||
    !Number.isFinite(latitude) ||
    !Number.isFinite(longitude) ||
    latitude < -90 ||
    latitude > 90 ||
    longitude < -180 ||
    longitude > 180 ||
    (latitude === 0 && longitude === 0)
  ) {
    throw invalidPlace(sourceIndex, "Place coordinates were invalid.");
  }

  const rawCID = info[6];
  const googleCID = Array.isArray(rawCID) && rawCID.length >= 2
    ? `${String(rawCID[0])}:${String(rawCID[1])}`
    : null;

  const rawPlaceID = info[7];
  const googlePlaceID = typeof rawPlaceID === "string" && rawPlaceID.trim().length
    ? rawPlaceID.trim()
    : null;

  return {
    name,
    address,
    latitude,
    longitude,
    googlePlaceID,
    googleCID,
    sourceIndex,
    autoImportEligible: false,
    osmType: null,
  };
}

function invalidPlace(sourceIndex: number, reason: string): ImportError {
  return new ImportError(
    "parse_failed",
    "Google Maps returned a place that could not be validated. Nothing was imported.",
    422,
    { sourceIndex, reason },
  );
}

async function fetchWithCookies(
  url: URL,
  init: RequestInit,
  cookieJar: Map<string, string>,
): Promise<{ response: Response; finalURL: URL }> {
  let current = url;
  let method = init.method ?? "GET";

  for (let redirect = 0; redirect <= MAX_REDIRECTS; redirect += 1) {
    const headers = new Headers(init.headers);
    if (cookieJar.size > 0) {
      headers.set("Cookie", cookieHeader(cookieJar));
    }

    let response: Response;
    try {
      response = await fetch(current, {
        ...init,
        method,
        headers,
        redirect: "manual",
        signal: AbortSignal.timeout(FETCH_TIMEOUT_MS),
      });
    } catch (error) {
      if (error instanceof ImportError) throw error;
      throw new ImportError(
        "upstream_error",
        "Could not reach Google Maps. Try again.",
        502,
      );
    }

    storeCookies(response.headers, cookieJar);

    if (!isRedirect(response.status)) {
      return { response, finalURL: current };
    }

    const location = response.headers.get("location");
    if (!location) {
      throw new ImportError(
        "list_unavailable",
        "Google Maps returned an incomplete redirect.",
        404,
      );
    }

    const next = new URL(location, current);
    if (next.protocol !== "https:" || !isGoogleMapsHost(next.hostname)) {
      throw new ImportError(
        "list_unavailable",
        "That link redirected away from Google Maps.",
        422,
      );
    }

    if (response.status === 303 || (method !== "GET" && response.status !== 307 && response.status !== 308)) {
      method = "GET";
    }
    current = next;
  }

  throw new ImportError(
    "upstream_error",
    "Google Maps returned too many redirects.",
    502,
  );
}

function isRedirect(status: number): boolean {
  return status === 301 || status === 302 || status === 303 || status === 307 || status === 308;
}

function cookieHeader(cookieJar: Map<string, string>): string {
  return Array.from(cookieJar.entries())
    .map(([name, value]) => `${name}=${value}`)
    .join("; ");
}

function storeCookies(headers: Headers, cookieJar: Map<string, string>): void {
  const getSetCookie = (headers as Headers & { getSetCookie?: () => string[] })
    .getSetCookie;
  const setCookies = typeof getSetCookie === "function"
    ? getSetCookie.call(headers)
    : [];

  if (setCookies.length === 0) {
    const single = headers.get("set-cookie");
    if (single) setCookies.push(single);
  }

  for (const cookie of setCookies) {
    const pair = cookie.split(";", 1)[0];
    const separator = pair.indexOf("=");
    if (separator <= 0) continue;
    cookieJar.set(pair.slice(0, separator), pair.slice(separator + 1));
  }
}

function json(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
      "Connection": "keep-alive",
    },
  });
}

function jsonError(
  code: ImportErrorCode,
  message: string,
  status: number,
  details?: Record<string, unknown>,
): Response {
  return json({
    error: {
      code,
      message,
      ...(details ? { details } : {}),
    },
  }, status);
}
