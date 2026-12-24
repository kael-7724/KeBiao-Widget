import { parse, isPrivate } from './ip.js';
import { SOURCES, LISTS, refresh, Say } from './sources.js';
import { score } from './score.js';

const json = (d, status = 200, h = {}) => Response.json(d, { status, headers: { 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', ...h } });
const enc = new TextEncoder(), DAYS = 180;

/* ---------- 登录：密码是 Cloudflare 里的加密变量 SITE_PASSWORD ---------- */
async function sign(env, msg) {
  const k = await crypto.subtle.importKey('raw', enc.encode('ipcheck:' + env.SITE_PASSWORD), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return Buffer.from(await crypto.subtle.sign('HMAC', k, enc.encode(msg))).toString('hex');
}
const same = (a, b) => a.length === b.length && crypto.subtle.timingSafeEqual(enc.encode(a), enc.encode(b));
async function authed(req, env) {
  if (!env.SITE_PASSWORD) return false;
  const [exp, mac] = (/(?:^|;\s*)s=([^;]+)/.exec(req.headers.get('Cookie') || '')?.[1] || '').split('.');
  return !!mac && +exp > Date.now() && same(mac, await sign(env, exp));
}
async function login(req, env, who) {
  if (!env.SITE_PASSWORD) return json({ error: '还没有设置访问密码' }, 400);
  if (env.LOGIN_RL && !(await env.LOGIN_RL.limit({ key: who })).success) return json({ error: '试得太频繁，一分钟后再来' }, 429);
  const { password } = await req.json().catch(() => ({}));
  if (typeof password !== 'string' || !same(await sign(env, 'pw:' + password), await sign(env, 'pw:' + env.SITE_PASSWORD))) return json({ error: '密码不对' }, 401);
  const exp = String(Date.now() + DAYS * 864e5);
  return json({ ok: true }, 200, { 'Set-Cookie': `s=${exp}.${await sign(env, exp)}; Path=/; Max-Age=${DAYS * 86400}; HttpOnly; Secure; SameSite=Strict` });
}

/* ---------- 查询 ---------- */
const KEEP = 30 * 864e5, LIVE = 10 * 6e4;
const stop = id => new Request(`https://ipcheck.internal/stop/${id}`);
async function one(src, addr, env, full, saved, keep, fresh, memo) {
  const base = { id: src.id, name: src.name, group: src.group }, key = full && src.key ? env[src.key] : '';
  if (addr.v === 6 && src.v4only) return { ...base, state: 'skip', v6: true, say: '只有 IPv4 数据' };
  if (src.key && !key && !src.keyless) return env[src.key] ? { ...base, state: 'locked', say: '登录后可用' } : { ...base, state: 'nokey', say: '还没填 key' };
  if (src.scarce) {
    const k = keep[src.id]; if (k && !fresh && Date.now() - k.at < KEEP) return { ...k.r, kept: k.at };
    if (!fresh && await caches.default.match(stop(src.id))) return { ...base, state: 'error', say: '今天的额度用完了，下次查会自动补上' };
  } else { const old = saved[src.id]; if (old && old.exp > Date.now() && old.keyed === !!key) return old.r; }
  try {
    const r = { ...base, state: 'ok', ...await src.run({ ...addr, key, env, memo }) };
    if (src.scarce) { keep[src.id] = { r, at: Date.now() }; keep.dirty = true; } else if (src.ttl) { saved[src.id] = { r, keyed: !!key, exp: Date.now() + LIVE }; saved.dirty = true; }
    return r;
  } catch (e) {
    // 不外传原始报错：里面可能有带 key 的网址
    if (!(e instanceof Say) && e.name !== 'TimeoutError') console.error(src.id, e.name);
    // 没有自己的 key 时走的是共用额度，经常被别人用完
    if (src.keyless && !key) return { ...base, state: src.key in env && env[src.key] ? 'locked' : 'nokey', say: '共用的免费额度用完了' };
    // 额度用完后一小时内不再去碰
    if (src.scarce && e instanceof Say && /额度/.test(e.message)) await caches.default.put(stop(src.id), new Response('1', { headers: { 'Cache-Control': 'public, max-age=3600' } }));
    return { ...base, state: 'error', say: e instanceof Say ? e.message : e.name === 'TimeoutError' ? '对方超时没回应' : '连接失败' };
  }
}
function profile(rs, cc) {
  const by = Object.fromEntries(rs.filter(r => r.info).map(r => [r.id, r])), pick = (k, ids) => ids.map(x => by[x]?.info[k]).find(Boolean) || '';
  const all = ['ripestat', 'ipregistry', 'proxycheck', 'ip2location', 'ipinfo', 'ipapi', 'ipguide', 'ipwhois', 'ipqs', 'ipdata', 'spur', 'abuseipdb', 'maxmind', 'ipapiis'];
  // 位置只取跟多数家国家一致的来源，优先中文、优先写得细的
  const same = ['maxmind', 'ipapi', 'bilibili', 'ip2region', 'ipregistry', 'proxycheck', 'ip2location', 'ipqs', 'ipdata', 'ipinfo'].map(x => by[x]).filter(r => r && (!cc || r.cc === cc)).map(r => r.info.zh || r.info.place || []);
  const place = same.map(a => [...new Set(a.filter(Boolean))]).filter(a => a.length).sort((a, b) => b.length - a.length)[0] || [];
  return { place: place.join(' '), org: pick('org', ['proxycheck', ...all]), asn: pick('asn', all), host: pick('host', all), prefix: pick('prefix', ['ripestat', 'ipguide']) };
}

/* ---------- 订阅和节点：用访问密码加密后存 KV，换了密码旧数据就作废 ---------- */
async function box(env) {
  const h = await crypto.subtle.digest('SHA-256', enc.encode('vault:' + env.SITE_PASSWORD));
  return crypto.subtle.importKey('raw', h, 'AES-GCM', false, ['encrypt', 'decrypt']);
}
async function load(env, k, none) {
  const b = await env.KV.get('vault:' + k, 'arrayBuffer'); if (!b) return none;
  try { return JSON.parse(new TextDecoder().decode(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: b.slice(0, 12) }, await box(env), b.slice(12)))); } catch { return none; }
}
async function save(env, k, v) {
  const iv = crypto.getRandomValues(new Uint8Array(12)), c = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, await box(env), enc.encode(JSON.stringify(v))));
  const o = new Uint8Array(12 + c.length); o.set(iv); o.set(c, 12); await env.KV.put('vault:' + k, o.buffer);
}
const text = (v, n) => typeof v === 'string' ? v.trim().slice(0, n) : '';
function subURL(v) {
  try { const u = new URL(v), a = parse(u.hostname); return /^https?:$/.test(u.protocol) && (u.hostname.includes('.') || u.hostname.includes(':')) && !(a && isPrivate(a)) ? u.href : ''; } catch { return ''; }
}
async function vault(req, env, u) {
  const m = req.method, id = text(u.searchParams.get('id'), 40), subs = await load(env, 'subs', []);
  if (u.pathname === '/api/subs') {
    if (m === 'GET') return json({ subs });
    if (m === 'DELETE') { await save(env, 'subs', subs.filter(s => s.id !== id)); await env.KV.delete('vault:nodes:' + id); return json({ ok: true }); }
    if (m !== 'POST') return json({ error: '不支持' }, 405);
    const b = await req.json().catch(() => ({})), url = subURL(b.url); if (!url) return json({ error: '订阅链接要以 http 或 https 开头' }, 400);
    if (subs.length >= 20 && !subs.some(s => s.url === url)) return json({ error: '最多存 20 个订阅' }, 400);
    const old = subs.find(s => s.url === url), s = { id: old?.id || text(b.id, 40).replace(/[^\w-]/g, '') || crypto.randomUUID(), name: text(b.name, 40) || old?.name || new URL(url).hostname, url, at: old?.at || Date.now() };
    await save(env, 'subs', old ? subs.map(x => x === old ? s : x) : [...subs, s]); return json({ sub: s });
  }
  const sub = subs.find(s => s.id === id); if (!sub) return json({ error: '没有这个订阅' }, 404);
  if (u.pathname === '/api/sub-text') {
    // 很多机场按 User-Agent 决定给什么格式
    const r = await fetch(sub.url, { headers: { 'User-Agent': 'clash.meta' }, signal: AbortSignal.timeout(12000) }).catch(() => null);
    if (!r?.ok) return json({ error: r ? `机场返回 ${r.status}，可能不让 Cloudflare 访问。用 App 打开就行` : '机场没有回应' }, 502);
    const t = await r.text(); if (t.length > 4e6) return json({ error: '订阅内容太大' }, 502);
    return json({ text: t, info: text(r.headers.get('subscription-userinfo') || '', 300) });
  }
  if (m === 'GET') return json(await load(env, 'nodes:' + id, { nodes: [], at: 0 }));
  if (m !== 'PUT') return json({ error: '不支持' }, 405);
  const b = await req.json().catch(() => ({})); if (!Array.isArray(b.nodes)) return json({ error: '内容不对' }, 400);
  const num = v => Number.isFinite(v) ? v : undefined, ip = v => parse(v)?.ip;
  const nodes = b.nodes.slice(0, 1000).map(n => ({ key: text(n.key, 20), name: text(n.name, 120), type: text(n.type, 20), server: text(n.server, 120), exit: ip(n.exit), prev: ip(n.prev), changed: num(n.changed), loc: text(n.loc, 2), ms: num(n.ms), err: text(n.err, 40) || undefined,
    score: num(n.score), grade: text(n.grade, 8) || undefined, net: text(n.net, 8) || undefined, native: typeof n.native === 'boolean' ? n.native : undefined, place: text(n.place, 80) || undefined, org: text(n.org, 80) || undefined }));
  await save(env, 'nodes:' + id, { nodes, at: num(b.at) || Date.now(), tested: !!b.tested, info: text(b.info, 300) }); return json({ ok: true, count: nodes.length });
}

export default {
  async fetch(req, env, ctx) {
    const u = new URL(req.url), who = req.headers.get('CF-Connecting-IP') || '127.0.0.1';
    if (u.pathname === '/api/login' && req.method === 'POST') return login(req, env, who);
    if (u.pathname === '/api/logout' && req.method === 'POST') return json({ ok: true }, 200, { 'Set-Cookie': 's=; Path=/; Max-Age=0; HttpOnly; Secure; SameSite=Strict' });
    const full = await authed(req, env);
    if (u.pathname === '/api/me') return json({ ip: parse(who)?.ip || '', login: full, password: !!env.SITE_PASSWORD, keys: SOURCES.filter(x => x.key && env[x.key]).map(x => x.id) });
    if (u.pathname === '/api/echo') return new Response(`ip=${who}\nloc=${req.headers.get('CF-IPCountry') || ''}\n`, { headers: { 'Cache-Control': 'no-store' } });
    if (/^\/api\/(subs|sub-text|nodes)$/.test(u.pathname)) return full ? vault(req, env, u) : json({ error: env.SITE_PASSWORD ? '先登录' : '先在 Worker 设置里设好访问密码 SITE_PASSWORD' }, 401);
    if (u.pathname !== '/api/check' || req.method !== 'GET') return json({ error: '没有这个地址' }, 404);
    const addr = parse(u.searchParams.get('ip'));
    if (!addr) return json({ error: '这不是有效的 IP 地址' }, 400);
    if (isPrivate(addr)) return json({ error: '这是内网或保留地址，没有纯净度可查' }, 400);
    if (!full && env.CHECK_RL && !(await env.CHECK_RL.limit({ key: who })).success) return json({ error: '查得太频繁，一分钟后再来' }, 429);
    // 一个 IP 的结果存成一份，每家按各自的时限过期
    const ck = new Request(`https://ipcheck.internal/v7/${full ? 'k' : 'f'}/${encodeURIComponent(addr.ip)}`);
    const fresh = full && u.searchParams.has('fresh'), kk = 'keep:' + addr.ip;
    const [saved, keep] = await Promise.all([fresh ? {} : caches.default.match(ck).then(r => r ? r.json() : {}), full ? env.KV.get(kk, 'json').then(x => x || {}) : {}]);
    const m = {}, memo = (k, f) => m[k] ||= f();   // 同一次查询里共用的请求只发一遍
    const rs = await Promise.all(SOURCES.map(s => one(s, addr, env, full, saved, keep, fresh, memo)));
    if (keep.dirty) { delete keep.dirty; ctx.waitUntil(env.KV.put(kk, JSON.stringify(keep), { expirationTtl: 60 * 86400 })); }
    if (saved.dirty) { delete saved.dirty; ctx.waitUntil(caches.default.put(ck, Response.json(saved, { headers: { 'Cache-Control': 'public, max-age=600' } }))); }
    const sc = score(rs);
    return json({ ip: addr.ip, at: Date.now(), login: full, ...sc, profile: profile(rs, sc.cc), sources: rs.map(({ info, ...r }) => r) });
  },
  async scheduled(_, env) {   // 每 3 小时更新名单
    const r = await Promise.allSettled(Object.keys(LISTS).map(id => refresh(env, id)));
    r.forEach((x, i) => x.status === 'rejected' && console.error('list', Object.keys(LISTS)[i], x.reason?.message));
  },
};
