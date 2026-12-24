import test from 'node:test'; import assert from 'node:assert/strict';
crypto.subtle.timingSafeEqual ||= (a, b) => Buffer.compare(Buffer.from(a), Buffer.from(b)) === 0;
const store = new Map(); globalThis.caches = { default: { match: async r => store.get(r.url)?.clone(), put: async (r, v) => { store.set(r.url, v); } } };
const { default: app } = await import('../src/worker.js');
const kv = new Map(), hits = {}; let quota = false, subText = 'ss://x';
const env = { SITE_PASSWORD: 'pw', IPQS_KEY: 'k', ABUSEIPDB_KEY: 'k', ASSETS: { fetch: async () => new Response('', { status: 404 }) },
  KV: { get: async (k, t) => kv.has(k) ? t === 'json' ? JSON.parse(kv.get(k)) : kv.get(k) : null, put: async (k, v) => { kv.set(k, v); }, delete: async k => { kv.delete(k); }, getWithMetadata: async () => ({ value: new TextEncoder().encode('9.9.9.9\t2\n').buffer, metadata: { at: Date.now() } }) } };
globalThis.fetch = async (u, i) => { const h = new URL(u).hostname; hits[h] = (hits[h] || 0) + 1;
  if (h === 'www.ipqualityscore.com') return Response.json(quota ? { success: false, message: 'You have exceeded your request quota' } : { success: true, fraud_score: 10, country_code: 'US' });
  if (h === 'api.abuseipdb.com') return Response.json({ data: { abuseConfidenceScore: 0, numDistinctUsers: 0, totalReports: 0 } });
  if (h === 'sub.example.com') return new Response(subText, { headers: { 'subscription-userinfo': 'total=1' } });
  return new Response('x', { status: 500 }); };
const wait = []; const ctx = { waitUntil: p => wait.push(p) };
let cookie = ''; const call = async (p, o = {}) => { const r = await app.fetch(new Request('https://ip.kkpcenluv.fun' + p, { ...o, headers: { Cookie: cookie, ...o.headers } }), env, ctx); await Promise.all(wait.splice(0)); return r; };
const j = async (p, o) => (await call(p, o)).json(), ipqs = d => d.sources.find(s => s.id === 'ipqs');
test('没登录不能碰订阅，登录后可以', async () => {
  for (const p of ['/api/subs', '/api/nodes?id=x', '/api/sub-text?id=x']) assert.equal((await call(p)).status, 401);
  const r = await call('/api/login', { method: 'POST', body: '{"password":"pw"}' }); cookie = r.headers.get('set-cookie').split(';')[0]; assert.equal((await call('/api/subs')).status, 200);
});
test('贵的来源：同一个 IP 不重复查，便宜的过了 10 分钟就重查', async () => {
  assert.equal(ipqs(await j('/api/check?ip=8.8.8.8')).state, 'ok'); assert.equal(hits['www.ipqualityscore.com'], 1); assert.equal(hits['api.abuseipdb.com'], 1);
  store.clear();                                                                   // 相当于 10 分钟过去了
  const d = await j('/api/check?ip=8.8.8.8'); assert.equal(hits['www.ipqualityscore.com'], 1); assert(ipqs(d).kept > 0); assert.equal(ipqs(d).anon, 0); assert.equal(hits['api.abuseipdb.com'], 2);
  await j('/api/check?ip=8.8.4.4'); assert.equal(hits['www.ipqualityscore.com'], 2);  // 换了 IP 才查
  await j('/api/check?ip=8.8.8.8&fresh'); assert.equal(hits['www.ipqualityscore.com'], 3);
});
test('额度用完就停，不影响打分，之后自动补', async () => {
  quota = true; let d = await j('/api/check?ip=1.0.0.1'); assert.match(ipqs(d).say, /额度/); const n = hits['www.ipqualityscore.com'];
  d = await j('/api/check?ip=1.0.0.2'); assert.equal(hits['www.ipqualityscore.com'], n); assert.match(ipqs(d).say, /自动补上/);
  quota = false; store.clear(); assert.equal(ipqs(await j('/api/check?ip=1.0.0.1')).state, 'ok');
});
test('订阅：加密保存、去重、拒绝内网地址、节点读写', async () => {
  const post = b => call('/api/subs', { method: 'POST', body: JSON.stringify(b) });
  for (const u of ['ftp://a.com', 'http://127.0.0.1/x', 'http://[::1]/', 'http://localhost/', 'http://10.0.0.2/a', 'nope', '']) assert.equal((await post({ url: u })).status, 400, u);
  const { sub } = await (await post({ url: 'https://sub.example.com/abc?token=SECRET', name: '机场' })).json();
  assert.equal((await (await post({ url: 'https://sub.example.com/abc?token=SECRET' })).json()).sub.id, sub.id); assert.equal((await j('/api/subs')).subs.length, 1);
  assert(![...kv.values()].some(v => Buffer.from(typeof v === 'string' ? v : new Uint8Array(v)).includes('SECRET')));
  assert.deepEqual(await j('/api/sub-text?id=' + sub.id), { text: 'ss://x', info: 'total=1' });
  await call('/api/nodes?id=' + sub.id, { method: 'PUT', body: JSON.stringify({ tested: true, at: 5, nodes: [{ key: 'a', name: 'HK', exit: '1.2.3.4', prev: 'bad', score: 80, evil: 1, ms: 'x' }] }) });
  assert.deepEqual(await j('/api/nodes?id=' + sub.id), { nodes: [{ key: 'a', name: 'HK', type: '', server: '', exit: '1.2.3.4', loc: '', score: 80 }], at: 5, tested: true, info: '' });
  await call('/api/subs?id=' + sub.id, { method: 'DELETE' }); assert.equal((await call('/api/nodes?id=' + sub.id)).status, 404); assert.equal((await j('/api/subs')).subs.length, 0);
});
test('echo', async () => { assert.match(await (await call('/api/echo', { headers: { 'CF-Connecting-IP': '5.6.7.8', 'CF-IPCountry': 'HK' } })).text(), /^ip=5\.6\.7\.8\nloc=HK/); });
