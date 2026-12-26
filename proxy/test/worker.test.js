import assert from 'node:assert/strict';
import { test } from 'node:test';

import {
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
