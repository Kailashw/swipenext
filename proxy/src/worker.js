// SwipeNext catalogue proxy (Cloudflare Worker).
//
// The app calls this instead of TMDB, and this adds the TMDB key, which is
// stored as a Worker secret and never leaves Cloudflare. It is not a general
// relay: it forwards a few read-only TMDB endpoints, with only the parameters
// the app uses, each checked against a strict pattern.
//
// It also serves the Books deck from Open Library (see the /books routes
// further down). Open Library needs no key but is slow, so those answers are
// kept in a KV store and repeat requests are served from the copy.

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

// ── Books (Open Library) ───────────────────────────────────────────────────

const OPEN_LIBRARY = 'https://openlibrary.org';
const OPEN_LIBRARY_COVERS = 'https://covers.openlibrary.org';

/** How long the app is kept waiting before it is told to try again. */
export const BOOKS_WAIT_MS = 7000;
/** How long Open Library is given to answer, in the background if need be. */
const BOOKS_UPSTREAM_TIMEOUT_MS = 25000;
const MAX_COVER_BYTES = 2 * 1024 * 1024;

const DAY = 86400;
const SEARCH_CACHE_SECONDS = DAY;
const WORK_CACHE_SECONDS = 7 * DAY;
const COVER_CACHE_SECONDS = 30 * DAY;

/** The only subjects a search may name: what the app sends → Open Library's. */
export const BOOK_SUBJECTS = {
  fiction: 'fiction',
  fantasy: 'fantasy',
  science_fiction: 'science fiction',
  mystery: 'mystery',
  thriller: 'thriller',
  romance: 'romance',
  historical_fiction: 'historical fiction',
  horror: 'horror',
  biography: 'biography',
  history: 'history',
  science: 'science',
  self_help: 'self-help',
  business: 'business',
  poetry: 'poetry',
  young_adult: 'young adult fiction',
};

const BOOK_FIELDS =
  'key,title,author_name,cover_i,first_publish_year,subject,' +
  'ratings_average,ratings_count,number_of_pages_median,language';

/** Sorted, de-duplicated items of a comma list, or null if any fails [ok]. */
function checkedList(value, ok, max) {
  const items = [...new Set(value.split(','))].sort();
  if (items.length === 0 || items.length > max || !items.every(ok)) return null;
  return items;
}

// One subject per search: Open Library answers a search across several
// subjects slowly or not at all, and single-subject pages are shared by far
// more callers. The app asks for each picked genre and mixes the results.

/**
 * Works out which Open Library address a /books request stands for, or
 * returns null when it is not one this proxy serves. The caller never
 * supplies any part of the search text: it picks from fixed lists.
 */
export function bookTarget(requestUrl) {
  const url = new URL(requestUrl);
  const params = [...url.searchParams];
  const names = params.map(([name]) => name);
  if (new Set(names).size !== names.length) return null;
  const value = (name) => url.searchParams.get(name);

  if (url.pathname === '/books/search') {
    if (names.some((n) => !['subject', 'languages', 'min_year', 'page'].includes(n))) {
      return null;
    }
    const subject = value('subject') ?? '';
    if (!Object.hasOwn(BOOK_SUBJECTS, subject)) return null;
    let query = `subject:"${BOOK_SUBJECTS[subject]}"`;

    if (value('languages') !== null) {
      const languages = checkedList(value('languages'), (l) => /^[a-z]{3}$/.test(l), 10);
      if (!languages) return null;
      query += ` language:(${languages.join(' OR ')})`;
    }
    if (value('min_year') !== null) {
      if (!/^(?:1[5-9]|20)\d{2}$/.test(value('min_year'))) return null;
      query += ` first_publish_year:[${value('min_year')} TO *]`;
    }
    const page = value('page') ?? '1';
    if (!/^[1-9]\d?$/.test(page) || +page > 50) return null;

    const out = new URL(`${OPEN_LIBRARY}/search.json`);
    out.searchParams.set('q', query);
    out.searchParams.set('fields', BOOK_FIELDS);
    out.searchParams.set('limit', '20');
    out.searchParams.set('page', page);
    out.searchParams.set('sort', 'readinglog');
    return { kind: 'search', url: out.toString(), ttl: SEARCH_CACHE_SECONDS };
  }

  if (params.length > 0) return null;

  const work = /^\/books\/work\/(OL[1-9]\d{0,11}W)$/.exec(url.pathname);
  if (work) {
    return { kind: 'work', url: `${OPEN_LIBRARY}/works/${work[1]}.json`, ttl: WORK_CACHE_SECONDS };
  }

  const cover = /^\/books\/cover\/([1-9]\d{0,11})$/.exec(url.pathname);
  if (cover) {
    return {
      kind: 'cover',
      // default=false: a missing cover is a 404, not a blank picture.
      url: `${OPEN_LIBRARY_COVERS}/b/id/${cover[1]}-L.jpg?default=false`,
      ttl: COVER_CACHE_SECONDS,
    };
  }
  return null;
}

const text = (value, max) =>
  typeof value === 'string' && value.trim() ? value.trim().slice(0, max) : undefined;
const strings = (value, count, max) =>
  Array.isArray(value)
    ? value.filter((v) => typeof v === 'string').slice(0, count).map((v) => v.slice(0, max))
    : [];
const number = (value) => (typeof value === 'number' && Number.isFinite(value) ? value : undefined);

/** Only the fields the app reads, with long lists cut down. */
function trimSearch(data) {
  const docs = data && Array.isArray(data.docs) ? data.docs : [];
  return {
    docs: docs
      .filter((doc) => doc && typeof doc === 'object')
      .map((doc) => ({
        key: text(doc.key, 40),
        title: text(doc.title, 300),
        author_name: strings(doc.author_name, 3, 120),
        cover_i: number(doc.cover_i),
        first_publish_year: number(doc.first_publish_year),
        subject: strings(doc.subject, 60, 80),
        ratings_average: number(doc.ratings_average),
        ratings_count: number(doc.ratings_count),
        number_of_pages_median: number(doc.number_of_pages_median),
        language: strings(doc.language, 80, 3),
      })),
  };
}

function trimWork(data) {
  const raw = data && data.description;
  const description = typeof raw === 'string' ? raw : raw && raw.value;
  return { description: text(description, 4000) ?? '' };
}

/** A 200 answer for the app. [body] is JSON text or a picture's bytes. */
function bookResponse(body, type, ttl) {
  return new Response(body, {
    status: 200,
    headers: {
      'content-type': type,
      'x-content-type-options': 'nosniff',
      'cache-control': `public, max-age=${ttl}`,
    },
  });
}

const JSON_TYPE = 'application/json; charset=utf-8';
const PICTURE_TYPES = ['image/jpeg', 'image/png'];

/**
 * Fetches [target] from Open Library. Returns `{ body, type }` shaped for the
 * app, or `{ error }` holding the refusal to send instead.
 */
async function fetchBook(target, fetchImpl) {
  let upstream;
  try {
    upstream = await fetchImpl(target.url, {
      headers: {
        accept: target.kind === 'cover' ? 'image/jpeg' : 'application/json',
        'user-agent': 'SwipeNext-proxy',
      },
      // A cover is handed on to the Internet Archive's file servers by a
      // redirect. The address asked for is fixed above, so following it
      // cannot be steered by the caller. The JSON endpoints do not redirect.
      redirect: target.kind === 'cover' ? 'follow' : 'manual',
      signal: AbortSignal.timeout(BOOKS_UPSTREAM_TIMEOUT_MS),
    });
  } catch {
    return { error: json(502, { error: 'upstream_unreachable' }) };
  }
  if (upstream.status === 404) return { error: json(404, { error: 'not_found' }) };
  if (upstream.status === 429) return { error: json(429, { error: 'rate_limited' }) };
  const failed = { error: json(502, { error: 'upstream_error' }) };
  if (!upstream.ok) return failed;

  try {
    if (target.kind === 'cover') {
      const type = (upstream.headers.get('content-type') || '').split(';')[0].trim();
      if (!PICTURE_TYPES.includes(type)) return failed;
      const bytes = await upstream.arrayBuffer();
      if (bytes.byteLength === 0 || bytes.byteLength > MAX_COVER_BYTES) return failed;
      return { body: bytes, type };
    }
    const data = await upstream.json();
    return {
      body: JSON.stringify(target.kind === 'search' ? trimSearch(data) : trimWork(data)),
      type: JSON_TYPE,
    };
  } catch {
    return failed;
  }
}

/**
 * The stored copy of [target], or null. Answers are kept in a KV store
 * (`BOOKS`), which every Cloudflare location reads; without the binding
 * (tests, local runs) nothing is stored. The store must never be the reason
 * a book request fails, so its errors are only logged.
 */
async function readStored(store, target) {
  if (!store) return null;
  try {
    if (target.kind === 'cover') {
      const hit = await store.getWithMetadata(target.url, 'arrayBuffer');
      const type = hit && hit.metadata && hit.metadata.type;
      if (!hit || !hit.value || !PICTURE_TYPES.includes(type)) return null;
      return bookResponse(hit.value, type, target.ttl);
    }
    const body = await store.get(target.url);
    return typeof body === 'string' ? bookResponse(body, JSON_TYPE, target.ttl) : null;
  } catch (error) {
    console.warn('book store read failed:', error && error.message);
    return null;
  }
}

async function writeStored(store, target, result) {
  if (!store) return;
  try {
    await store.put(target.url, result.body, {
      expirationTtl: target.ttl,
      metadata: { type: result.type },
    });
  } catch (error) {
    console.warn('book store write failed:', error && error.message);
  }
}

/**
 * Serves a /books request from the stored copy, or from Open Library.
 *
 * Open Library can take longer than the app is willing to wait. When it
 * does, the app is told to try again shortly and the request carries on in
 * the background, so the answer is stored by the time the app comes back.
 */
async function handleBooks(request, env, ctx, fetchImpl) {
  let target;
  try {
    target = bookTarget(request.url);
  } catch {
    target = null;
  }
  if (!target) return json(400, { error: 'bad_request' });

  if (!(await withinRateLimit(request, env))) {
    return json(429, { error: 'rate_limited' }, { 'retry-after': '60' });
  }

  const store = env && env.BOOKS && typeof env.BOOKS.get === 'function' ? env.BOOKS : null;
  const hit = await readStored(store, target);
  if (hit) return hit;

  const loading = (async () => {
    const result = await fetchBook(target, fetchImpl);
    if (result.error) return result.error;
    await writeStored(store, target, result);
    return bookResponse(result.body, result.type, target.ttl);
  })();
  if (ctx && ctx.waitUntil) ctx.waitUntil(loading);

  let timer;
  const waited = new Promise((resolve) => {
    timer = setTimeout(() => resolve(null), BOOKS_WAIT_MS);
  });
  const first = await Promise.race([loading, waited]);
  clearTimeout(timer);
  return first ?? json(504, { error: 'warming_up' }, { 'retry-after': '10' });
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
  // Books need no key, so they work even before the TMDB key is set.
  if (new URL(request.url).pathname.startsWith('/books/')) {
    return handleBooks(request, env, ctx, fetchImpl);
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
