// SwipeNext catalogue proxy (Cloudflare Worker).
//
// The app calls this instead of TMDB, and this adds the TMDB key, which is
// stored as a Worker secret and never leaves Cloudflare. It is not a general
// relay: it forwards a few read-only TMDB endpoints, with only the parameters
// the app uses, each checked against a strict pattern.

const TMDB = 'https://api.themoviedb.org/3';
const TIMEOUT_MS = 8000;
const CACHE_SECONDS = 3600;

const ID_LIST = /^\d{1,6}(?:[,|]\d{1,6}){0,19}$/;
const LANGUAGES = /^[a-z]{2}(?:\|[a-z]{2}){0,39}$/;
const YEAR_START = /^(?:19|20)\d{2}-01-01$/;

/** Allowed parameters for the discover endpoints. */
const DISCOVER_PARAMS = {
  sort_by: (v) => v === 'popularity.desc',
  include_adult: (v) => v === 'false',
  'vote_count.gte': (v) => /^\d{1,5}$/.test(v),
  page: (v) => /^\d{1,3}$/.test(v) && +v >= 1 && +v <= 500,
  with_original_language: (v) => LANGUAGES.test(v),
  with_genres: (v) => ID_LIST.test(v),
  without_genres: (v) => ID_LIST.test(v),
  'vote_average.gte': (v) => /^\d(?:\.\d)?$|^10(?:\.0)?$/.test(v),
};

const ROUTES = [
  {
    pattern: /^\/tmdb\/discover\/movie$/,
    params: { ...DISCOVER_PARAMS, 'primary_release_date.gte': (v) => YEAR_START.test(v) },
  },
  {
    pattern: /^\/tmdb\/discover\/tv$/,
    params: { ...DISCOVER_PARAMS, 'first_air_date.gte': (v) => YEAR_START.test(v) },
  },
  {
    pattern: /^\/tmdb\/(?:movie|tv)\/[1-9]\d{0,8}$/,
    params: { append_to_response: (v) => v === 'credits,keywords' },
  },
  {
    // Where a title can be watched, by country. Takes no parameters.
    pattern: /^\/tmdb\/(?:movie|tv)\/[1-9]\d{0,8}\/watch\/providers$/,
    params: {},
  },
];

function json(status, body, extra = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'x-content-type-options': 'nosniff',
      'cache-control': 'no-store',
      ...extra,
    },
  });
}

/**
 * Builds the TMDB address for a request, or returns null when the request is
 * not one this proxy serves. Adult titles are always excluded, whatever the
 * caller sent.
 */
export function upstreamUrl(requestUrl, apiKey) {
  const url = new URL(requestUrl);
  const route = ROUTES.find((r) => r.pattern.test(url.pathname));
  if (!route) return null;

  const out = new URL(TMDB + url.pathname.slice('/tmdb'.length));
  const seen = new Set();
  for (const [name, value] of url.searchParams) {
    const check = route.params[name];
    if (!check || seen.has(name) || !check(value)) return null;
    seen.add(name);
    out.searchParams.set(name, value);
  }
  out.searchParams.sort();
  if (url.pathname.startsWith('/tmdb/discover/')) {
    out.searchParams.set('include_adult', 'false');
  }
  // Added last, and never part of the cache key below.
  const cacheKey = out.toString();
  out.searchParams.set('api_key', apiKey);
  return { url: out.toString(), cacheKey };
}

/** Most requests one IP address may send in [RATE_WINDOW_MS]. */
export const RATE_LIMIT = 300;
export const RATE_WINDOW_MS = 60_000;

/**
 * Counts the requests of one IP address (a Durable Object, one per address).
 *
 * A Worker's own memory cannot do this: Cloudflare runs each request wherever
 * it likes, and a counter kept in the Worker starts from zero almost every
 * time. A Durable Object is a single place all those requests reach. The
 * count lives in memory only; if the object is put to sleep the caller simply
 * starts a new minute.
 */
export class RateLimiter {
  constructor() {
    this.start = 0;
    this.count = 0;
  }

  async fetch() {
    return new Response(null, { status: this.allow(Date.now()) ? 204 : 429 });
  }

  allow(now) {
    if (now - this.start >= RATE_WINDOW_MS) {
      this.start = now;
      this.count = 0;
    }
    this.count += 1;
    return this.count <= RATE_LIMIT;
  }
}

/**
 * False when this caller has sent more than [RATE_LIMIT] requests in the
 * current minute.
 *
 * Counted per IP address, because the app sends nothing that identifies a
 * user. Several phones can share one address, so the limit is far above what
 * one person swiping needs: a few requests a minute, or 40 at once when
 * importing a shared list. Without the binding (tests, local runs), or if the
 * counter cannot be reached, the request is let through: the limiter must
 * never be the reason the app has no catalogue.
 */
async function withinRateLimit(request, env) {
  const limiters = env && env.LIMITER;
  if (!limiters || typeof limiters.idFromName !== 'function') return true;
  const ip = request.headers.get('cf-connecting-ip') || 'unknown';
  try {
    const counter = limiters.get(limiters.idFromName(ip));
    const verdict = await counter.fetch('https://limiter.internal/');
    return verdict.status !== 429;
  } catch (error) {
    // The message names no address and no key.
    console.warn('rate limiter unreachable:', error && error.message);
    return true;
  }
}

// Called through a wrapper: on Workers, `fetch` fails with "Illegal
// invocation" when it is passed around as a bare function.
const defaultFetch = (url, init) => fetch(url, init);

export async function handle(request, env, ctx, fetchImpl = defaultFetch) {
  // workers.dev also answers plain http. Nothing here is served that way.
  if (new URL(request.url).protocol !== 'https:') {
    return json(400, { error: 'https_required' });
  }
  if (request.method !== 'GET') {
    return json(405, { error: 'method_not_allowed' }, { allow: 'GET' });
  }
  const apiKey = env && typeof env.TMDB_API_KEY === 'string' ? env.TMDB_API_KEY.trim() : '';
  if (!apiKey) return json(503, { error: 'not_configured' });

  let target;
  try {
    target = upstreamUrl(request.url, apiKey);
  } catch {
    target = null;
  }
  if (!target) return json(400, { error: 'bad_request' });

  if (!(await withinRateLimit(request, env))) {
    return json(429, { error: 'rate_limited' }, { 'retry-after': '60' });
  }

  // Identical requests from different phones share one TMDB call per hour.
  const cache = globalThis.caches && globalThis.caches.default;
  const cacheRequest = new Request(target.cacheKey);
  if (cache) {
    const hit = await cache.match(cacheRequest);
    if (hit) return hit;
  }

  let upstream;
  try {
    upstream = await fetchImpl(target.url, {
      headers: { accept: 'application/json' },
      // Workers accepts only 'follow' and 'manual'. With 'manual' a redirect
      // comes back as a 3xx, which is refused below.
      redirect: 'manual',
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
  } catch {
    // Deliberately says nothing about the failed request: its address
    // contains the key.
    return json(502, { error: 'upstream_unreachable' });
  }

  if (upstream.status === 404) return json(404, { error: 'not_found' });
  if (upstream.status === 429) return json(429, { error: 'rate_limited' });
  if (!upstream.ok) return json(502, { error: 'upstream_error' });

  let body;
  try {
    body = JSON.stringify(await upstream.json());
  } catch {
    return json(502, { error: 'upstream_error' });
  }
  const response = new Response(body, {
    status: 200,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'x-content-type-options': 'nosniff',
      'cache-control': `public, max-age=${CACHE_SECONDS}`,
    },
  });
  if (cache && ctx && ctx.waitUntil) {
    ctx.waitUntil(cache.put(cacheRequest, response.clone()));
  }
  return response;
}

export default { fetch: (request, env, ctx) => handle(request, env, ctx) };
