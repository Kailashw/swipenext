import assert from 'node:assert/strict';
import { test } from 'node:test';

import {
  bookTarget,
  BOOKS_WAIT_MS,
  handle,
  RATE_LIMIT,
  RATE_WINDOW_MS,
  RateLimiter,
  upstreamUrl,
} from '../src/worker.js';

const KEY = 'test-key-0123456789abcdef';
const env = { TMDB_API_KEY: KEY };
const base = 'https://swipenext-proxy.example.workers.dev';

/** A stand-in for TMDB that records what it was asked. */
function fakeTmdb(status = 200, body = { results: [] }) {
  const calls = [];
  const fetchImpl = async (url, init) => {
    calls.push({ url, init });
    return new Response(JSON.stringify(body), { status });
  };
  return { calls, fetchImpl };
}

const get = (path, fetchImpl, e = env) =>
  handle(new Request(base + path), e, undefined, fetchImpl);

test('forwards a discover request and adds the key', async () => {
  const tmdb = fakeTmdb(200, { results: [{ id: 1 }] });
  const res = await get(
    '/tmdb/discover/movie?sort_by=popularity.desc&include_adult=false' +
      '&vote_count.gte=50&page=2&with_original_language=en%7Chi' +
      '&with_genres=18%7C28&without_genres=99&vote_average.gte=7.5' +
      '&primary_release_date.gte=2015-01-01',
    tmdb.fetchImpl,
  );
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), { results: [{ id: 1 }] });

  const sent = new URL(tmdb.calls[0].url);
  assert.equal(sent.origin + sent.pathname, 'https://api.themoviedb.org/3/discover/movie');
  assert.equal(sent.searchParams.get('api_key'), KEY);
  assert.equal(sent.searchParams.get('page'), '2');
  assert.equal(sent.searchParams.get('with_original_language'), 'en|hi');
  assert.equal(sent.searchParams.get('include_adult'), 'false');
  assert.equal(tmdb.calls[0].init.redirect, 'manual');
});

test('forwards title details for movies and series', async () => {
  for (const path of ['/tmdb/movie/27205', '/tmdb/tv/1399']) {
    const tmdb = fakeTmdb(200, { id: 1 });
    const res = await get(`${path}?append_to_response=credits,keywords`, tmdb.fetchImpl);
    assert.equal(res.status, 200, path);
    assert.ok(tmdb.calls[0].url.startsWith(`https://api.themoviedb.org/3${path.slice(5)}?`));
  }
});

test('adult titles stay excluded even when the caller leaves the flag out', async () => {
  const tmdb = fakeTmdb();
  await get('/tmdb/discover/tv?page=1', tmdb.fetchImpl);
  assert.equal(new URL(tmdb.calls[0].url).searchParams.get('include_adult'), 'false');
});

test('refuses everything outside the four endpoints and their parameters', async () => {
  const bad = [
    '/',
    '/tmdb',
    '/tmdb/account',
    '/tmdb/authentication/token/new',
    '/tmdb/discover/person',
    '/tmdb/movie/27205/reviews',
    '/tmdb/movie/27205/watch',
    '/tmdb/movie/27205/watch/providers/extra',
    '/tmdb/movie/27205/watch/providers?watch_region=IN',
    '/tmdb/watch/providers/movie',
    '/tmdb/movie/abc',
    '/tmdb/movie/0',
    '/tmdb/movie/12345678901',
    '/tmdb/search/movie?query=x',
    '/tmdb/discover/movie/../../account',
    '/tmdb/discover/movie?include_adult=true',
    '/tmdb/discover/movie?page=0',
    '/tmdb/discover/movie?page=501',
    '/tmdb/discover/movie?page=1&page=2',
    '/tmdb/discover/movie?api_key=mine',
    '/tmdb/discover/movie?sort_by=revenue.desc',
    '/tmdb/discover/movie?with_genres=18;drop',
    '/tmdb/discover/movie?with_original_language=EN',
    '/tmdb/discover/movie?first_air_date.gte=2015-01-01',
    '/tmdb/discover/tv?primary_release_date.gte=2015-01-01',
    '/tmdb/discover/movie?primary_release_date.gte=2015-06-01',
    '/tmdb/discover/movie?vote_average.gte=11',
    '/tmdb/discover/movie?with_keywords=1',
    '/tmdb/movie/27205?append_to_response=account_states',
    '/tmdb/movie/27205?language=en',
    '/3/discover/movie',
  ];
  for (const path of bad) {
    const tmdb = fakeTmdb();
    const res = await get(path, tmdb.fetchImpl);
    assert.equal(res.status, 400, path);
    assert.equal(tmdb.calls.length, 0, path);
  }
});

test('only GET is allowed', async () => {
  for (const method of ['POST', 'PUT', 'DELETE', 'PATCH', 'OPTIONS']) {
    const tmdb = fakeTmdb();
    const res = await handle(
      new Request(`${base}/tmdb/movie/1`, { method }),
      env,
      undefined,
      tmdb.fetchImpl,
    );
    assert.equal(res.status, 405, method);
    assert.equal(tmdb.calls.length, 0, method);
  }
});

test('the key never appears in a response', async () => {
  const cases = [
    () => fakeTmdb(200, { results: [] }),
    () => fakeTmdb(401, { status_message: `Invalid API key: ${KEY}` }),
    () => fakeTmdb(404, { status_message: 'not found' }),
    () => fakeTmdb(429, {}),
    () => fakeTmdb(500, { error: KEY }),
    () => ({
      calls: [],
      fetchImpl: async (url) => {
        throw new Error(`connect failed for ${url}`);
      },
    }),
    () => ({ calls: [], fetchImpl: async () => new Response('<html>not json</html>') }),
  ];
  const expected = [200, 502, 404, 429, 502, 502, 502];
  for (const [i, make] of cases.entries()) {
    const res = await get('/tmdb/movie/27205', make().fetchImpl);
    assert.equal(res.status, expected[i], `case ${i}`);
    const text = await res.text();
    assert.ok(!text.includes(KEY), `case ${i} body`);
    for (const [, value] of res.headers) assert.ok(!value.includes(KEY), `case ${i} header`);
  }
});

test('without a configured key nothing is forwarded', async () => {
  for (const e of [{}, { TMDB_API_KEY: '  ' }, null]) {
    const tmdb = fakeTmdb();
    const res = await get('/tmdb/movie/1', tmdb.fetchImpl, e);
    assert.equal(res.status, 503);
    assert.equal(tmdb.calls.length, 0);
  }
});

test('the cache key does not contain the key', () => {
  const target = upstreamUrl(`${base}/tmdb/discover/movie?page=3&with_genres=18`, KEY);
  assert.ok(target.url.includes(KEY));
  assert.ok(!target.cacheKey.includes(KEY));
  // Parameter order does not create separate cache entries.
  const other = upstreamUrl(`${base}/tmdb/discover/movie?with_genres=18&page=3`, KEY);
  assert.equal(other.cacheKey, target.cacheKey);
});

test('plain http is refused', async () => {
  const tmdb = fakeTmdb();
  const res = await handle(
    new Request('http://swipenext-proxy.example.workers.dev/tmdb/movie/27205'),
    env,
    undefined,
    tmdb.fetchImpl,
  );
  assert.equal(res.status, 400);
  assert.equal(tmdb.calls.length, 0);
});

test('the built-in fetch is used when none is passed in', async () => {
  const real = globalThis.fetch;
  const calls = [];
  // Fails the way the Workers runtime does when fetch loses its receiver.
  globalThis.fetch = function (url) {
    if (this !== undefined && this !== globalThis) throw new TypeError('Illegal invocation');
    calls.push(String(url));
    return Promise.resolve(new Response('{"id":1}'));
  };
  try {
    const res = await handle(new Request(`${base}/tmdb/movie/27205`), env, undefined);
    assert.equal(res.status, 200);
    assert.equal(calls.length, 1);
  } finally {
    globalThis.fetch = real;
  }
});

test('a redirect from upstream is not followed', async () => {
  const fetchImpl = async () =>
    new Response(null, { status: 302, headers: { location: 'https://elsewhere.example/' } });
  const res = await get('/tmdb/movie/27205', fetchImpl);
  assert.equal(res.status, 502);
});

test('forwards where-to-watch lookups for movies and series', async () => {
  for (const path of ['/tmdb/movie/27205/watch/providers', '/tmdb/tv/1399/watch/providers']) {
    const tmdb = fakeTmdb(200, { results: {} });
    const res = await get(path, tmdb.fetchImpl);
    assert.equal(res.status, 200, path);
    const sent = new URL(tmdb.calls[0].url);
    assert.equal(sent.pathname, `/3${path.slice(5)}`);
    assert.equal(sent.searchParams.get('api_key'), KEY);
  }
});

/** A stand-in for the Durable Object namespace: one counter per name. */
function fakeLimiters() {
  const byName = new Map();
  return {
    names: byName,
    idFromName: (name) => name,
    get: (name) => {
      if (!byName.has(name)) byName.set(name, new RateLimiter());
      return byName.get(name);
    },
  };
}

const from = (ip, path = '/tmdb/movie/603') =>
  new Request(base + path, { headers: { 'cf-connecting-ip': ip } });

test('refuses a caller over the rate limit, without calling TMDB', async () => {
  const tmdb = fakeTmdb();
  const limited = { ...env, LIMITER: fakeLimiters() };
  let last;
  for (let i = 0; i < RATE_LIMIT + 1; i++) {
    last = await handle(from('203.0.113.7'), limited, undefined, tmdb.fetchImpl);
  }
  assert.equal(last.status, 429);
  assert.equal(last.headers.get('retry-after'), '60');
  assert.equal(tmdb.calls.length, RATE_LIMIT);

  // Someone else is not affected.
  const other = await handle(from('203.0.113.8'), limited, undefined, tmdb.fetchImpl);
  assert.equal(other.status, 200);
});

test('lets a limited caller back in after a minute', () => {
  const counter = new RateLimiter();
  const t0 = 1_000_000;
  for (let i = 0; i < RATE_LIMIT; i++) assert.equal(counter.allow(t0), true);
  assert.equal(counter.allow(t0 + 1), false);
  assert.equal(counter.allow(t0 + RATE_WINDOW_MS), true);
});

test('does not count a refused request against the rate limit', async () => {
  const limiters = fakeLimiters();
  const res = await handle(
    from('192.0.2.9', '/tmdb/search/movie?query=x'),
    { ...env, LIMITER: limiters },
    undefined,
    fakeTmdb().fetchImpl,
  );
  assert.equal(res.status, 400);
  assert.equal(limiters.names.size, 0);
});

test('still serves when the rate limiter cannot be reached', async () => {
  const broken = {
    ...env,
    LIMITER: { idFromName: (n) => n, get: () => ({ fetch: async () => { throw new Error('down'); } }) },
  };
  const res = await handle(from('192.0.2.10'), broken, undefined, fakeTmdb().fetchImpl);
  assert.equal(res.status, 200);
});

// ── Books ──────────────────────────────────────────────────────────────────

test('builds the Open Library search from fixed lists only', async () => {
  const library = fakeTmdb(200, {
    numFound: 1,
    docs: [
      {
        key: '/works/OL82563W',
        title: 'A Book',
        author_name: ['A', 'B', 'C', 'D'],
        cover_i: 15155833,
        first_publish_year: 1997,
        subject: Array.from({ length: 200 }, (_, i) => `s${i}`),
        ratings_average: 4.2,
        ratings_count: 1133,
        number_of_pages_median: 302,
        language: ['eng'],
        ia: ['dropped'],
      },
      'not a book',
    ],
  });
  const res = await get(
    '/books/search?subject=science_fiction&languages=hin,eng&min_year=2000&page=3',
    library.fetchImpl,
    {},
  );
  assert.equal(res.status, 200);
  const doc = (await res.json()).docs[0];
  assert.equal(doc.key, '/works/OL82563W');
  assert.deepEqual(doc.author_name, ['A', 'B', 'C']);
  assert.equal(doc.subject.length, 60);
  assert.equal(doc.ia, undefined);
  assert.equal(res.headers.get('cache-control'), 'public, max-age=86400');

  const sent = new URL(library.calls[0].url);
  assert.equal(sent.origin + sent.pathname, 'https://openlibrary.org/search.json');
  assert.equal(
    sent.searchParams.get('q'),
    'subject:"science fiction" language:(eng OR hin) first_publish_year:[2000 TO *]',
  );
  assert.equal(sent.searchParams.get('page'), '3');
  assert.equal(sent.searchParams.get('limit'), '20');
  assert.equal(library.calls[0].init.redirect, 'manual');
  assert.equal(sent.searchParams.get('api_key'), null);
});

test('the same search in another order is the same stored answer', () => {
  assert.equal(
    bookTarget(`${base}/books/search?subject=fantasy&languages=eng,hin`).url,
    bookTarget(`${base}/books/search?languages=hin,eng,hin&subject=fantasy&page=1`).url,
  );
});

test('refuses book requests outside the three routes and their parameters', async () => {
  const bad = [
    '/books/search',
    '/books/search?subject=',
    '/books/search?subject=cooking',
    '/books/search?subject=fantasy,romance',
    '/books/search?genres=fantasy',
    '/books/search?subject=fantasy&q=anything',
    '/books/search?subject=fantasy&subject=romance',
    '/books/search?subject=fantasy%22%20OR%20title%3A%22x',
    '/books/search?subject=fantasy&languages=en',
    '/books/search?subject=fantasy&languages=eng%20OR%20x',
    '/books/search?subject=fantasy&min_year=20000',
    '/books/search?subject=fantasy&min_year=2000%20TO%20*%5D%20x',
    '/books/search?subject=fantasy&page=0',
    '/books/search?subject=fantasy&page=51',
    '/books/work/OL82563M',
    '/books/work/OL82563W.json',
    '/books/work/OL82563W?x=1',
    '/books/work/..%2Fauthors%2FOL1A',
    '/books/cover/0',
    '/books/cover/12-S',
    '/books/cover/12?default=true',
    '/books/authors/OL1A',
    '/books/',
  ];
  for (const path of bad) {
    const library = fakeTmdb();
    const res = await get(path, library.fetchImpl, {});
    assert.equal(res.status, 400, path);
    assert.equal(library.calls.length, 0, path);
  }
});

test('returns only the description of a work', async () => {
  for (const description of ['Plain text.', { type: '/type/text', value: 'Plain text.' }]) {
    const library = fakeTmdb(200, { description, covers: [1], subjects: ['x'] });
    const res = await get('/books/work/OL82563W', library.fetchImpl, {});
    assert.equal(res.status, 200);
    assert.deepEqual(await res.json(), { description: 'Plain text.' });
    assert.equal(library.calls[0].url, 'https://openlibrary.org/works/OL82563W.json');
  }
  const none = fakeTmdb(200, { title: 'No description' });
  assert.deepEqual(await (await get('/books/work/OL1W', none.fetchImpl, {})).json(), {
    description: '',
  });
});

test('serves a cover picture and nothing that is not a picture', async () => {
  const calls = [];
  const picture = (type, bytes) => async (url, init) => {
    calls.push({ url, init });
    return new Response(bytes, { status: 200, headers: { 'content-type': type } });
  };

  const ok = await get('/books/cover/15155833', picture('image/jpeg', new Uint8Array([1, 2, 3])), {});
  assert.equal(ok.status, 200);
  assert.equal(ok.headers.get('content-type'), 'image/jpeg');
  assert.equal((await ok.arrayBuffer()).byteLength, 3);
  assert.equal(calls[0].url, 'https://covers.openlibrary.org/b/id/15155833-L.jpg?default=false');

  const html = await get('/books/cover/1', picture('text/html', '<html>'), {});
  assert.equal(html.status, 502);
  const svg = await get('/books/cover/1', picture('image/svg+xml', '<svg/>'), {});
  assert.equal(svg.status, 502);
  const empty = await get('/books/cover/1', picture('image/jpeg', new Uint8Array()), {});
  assert.equal(empty.status, 502);
  const huge = await get(
    '/books/cover/1',
    picture('image/jpeg', new Uint8Array(2 * 1024 * 1024 + 1)),
    {},
  );
  assert.equal(huge.status, 502);

  const missing = await get('/books/cover/2', async () => new Response('', { status: 404 }), {});
  assert.equal(missing.status, 404);
});

test('a slow Open Library answer is finished in the background', async (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  let release;
  const slow = () =>
    new Promise((resolve) => {
      release = () => resolve(new Response(JSON.stringify({ docs: [] }), { status: 200 }));
    });
  const kept = [];
  const ctx = { waitUntil: (promise) => kept.push(promise) };

  const pending = handle(new Request(`${base}/books/search?subject=fantasy`), {}, ctx, slow);
  // Let the request reach its wait, then run the clock past it.
  await new Promise((resolve) => setImmediate(resolve));
  t.mock.timers.tick(BOOKS_WAIT_MS);
  const res = await pending;
  assert.equal(res.status, 504);
  assert.deepEqual(await res.json(), { error: 'warming_up' });
  assert.equal(res.headers.get('retry-after'), '10');

  // The background request is still alive and completes.
  assert.equal(kept.length, 1);
  release();
  assert.equal((await kept[0]).status, 200);
});

test('book routes are rate limited and work without the TMDB key', async () => {
  const blocked = {
    LIMITER: {
      idFromName: (name) => name,
      get: () => ({ fetch: async () => new Response(null, { status: 429 }) }),
    },
  };
  const library = fakeTmdb(200, { docs: [] });
  const res = await get('/books/search?subject=fantasy', library.fetchImpl, blocked);
  assert.equal(res.status, 429);
  assert.equal(library.calls.length, 0);

  const open = await get('/books/search?subject=fantasy', library.fetchImpl, {});
  assert.equal(open.status, 200);
});

/** A stand-in for the KV store. */
function fakeStore() {
  const rows = new Map();
  return {
    rows,
    get: async (key) => (rows.has(key) ? rows.get(key).value : null),
    getWithMetadata: async (key) => rows.get(key) ?? { value: null, metadata: null },
    put: async (key, value, options) => {
      rows.set(key, { value, metadata: options.metadata, ttl: options.expirationTtl });
    },
  };
}

test('a stored book answer is served without asking Open Library again', async () => {
  const BOOKS = fakeStore();
  const library = fakeTmdb(200, { docs: [{ key: '/works/OL1W', title: 'T' }] });
  const first = await get('/books/search?subject=fantasy', library.fetchImpl, { BOOKS });
  const second = await get('/books/search?subject=fantasy', library.fetchImpl, { BOOKS });
  assert.equal(library.calls.length, 1);
  assert.deepEqual(await second.json(), await first.json());
  assert.equal([...BOOKS.rows.values()][0].ttl, 86400);

  const picture = async () =>
    new Response(new Uint8Array([9, 8, 7]), { status: 200, headers: { 'content-type': 'image/png' } });
  await get('/books/cover/5', picture, { BOOKS });
  const stored = await get('/books/cover/5', async () => assert.fail('asked again'), { BOOKS });
  assert.equal(stored.status, 200);
  assert.equal(stored.headers.get('content-type'), 'image/png');
  assert.deepEqual([...new Uint8Array(await stored.arrayBuffer())], [9, 8, 7]);
});

test('a failed answer is not stored, and a broken store does not block books', async () => {
  const BOOKS = fakeStore();
  await get('/books/search?subject=fantasy', fakeTmdb(503).fetchImpl, { BOOKS });
  assert.equal(BOOKS.rows.size, 0);

  const broken = {
    get: async () => {
      throw new Error('down');
    },
    getWithMetadata: async () => {
      throw new Error('down');
    },
    put: async () => {
      throw new Error('down');
    },
  };
  const library = fakeTmdb(200, { docs: [] });
  const res = await get('/books/search?subject=fantasy', library.fetchImpl, { BOOKS: broken });
  assert.equal(res.status, 200);
});
