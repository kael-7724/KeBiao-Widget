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
async function one(src, addr, env, full, saved, memo) {
  const base = { id: src.id, name: src.name, group: src.group }, key = full && src.key ? env[src.key] : '';
  if (addr.v === 6 && src.v4only) return { ...base, state: 'skip', v6: true, say: '只有 IPv4 数据' };
  if (src.key && !key && !src.keyless) return env[src.key] ? { ...base, state: 'locked', say: '登录后可用' } : { ...base, state: 'nokey', say: '还没填 key' };
  const old = saved[src.id]; if (old && old.exp > Date.now() && old.keyed === !!key) return old.r;
  try {
    const r = { ...base, state: 'ok', ...await src.run({ ...addr, key, env, memo }) };
    if (src.ttl) { saved[src.id] = { r, keyed: !!key, exp: Date.now() + src.ttl * 36e5 }; saved.dirty = true; }
    return r;
  } catch (e) {
    // 不外传原始报错：里面可能有带 key 的网址
    if (!(e instanceof Say) && e.name !== 'TimeoutError') console.error(src.id, e.name);
    // 没有自己的 key 时走的是共用额度，经常被别人用完
    if (src.keyless && !key) return { ...base, state: src.key in env && env[src.key] ? 'locked' : 'nokey', say: '共用的免费额度用完了' };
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

export default {
  async fetch(req, env, ctx) {
    const u = new URL(req.url), who = req.headers.get('CF-Connecting-IP') || '127.0.0.1';
    if (u.pathname === '/api/login' && req.method === 'POST') return login(req, env, who);
    if (u.pathname === '/api/logout' && req.method === 'POST') return json({ ok: true }, 200, { 'Set-Cookie': 's=; Path=/; Max-Age=0; HttpOnly; Secure; SameSite=Strict' });
    const full = await authed(req, env);
    if (u.pathname === '/api/me') return json({ ip: parse(who)?.ip || '', login: full, password: !!env.SITE_PASSWORD, keys: SOURCES.filter(x => x.key && env[x.key]).map(x => x.id) });
    if (u.pathname !== '/api/check' || req.method !== 'GET') return json({ error: '没有这个地址' }, 404);
    const addr = parse(u.searchParams.get('ip'));
    if (!addr) return json({ error: '这不是有效的 IP 地址' }, 400);
    if (isPrivate(addr)) return json({ error: '这是内网或保留地址，没有纯净度可查' }, 400);
    if (!full && env.CHECK_RL && !(await env.CHECK_RL.limit({ key: who })).success) return json({ error: '查得太频繁，一分钟后再来' }, 429);
    // 一个 IP 的结果存成一份，每家按各自的时限过期
    const ck = new Request(`https://ipcheck.internal/v6/${full ? 'k' : 'f'}/${encodeURIComponent(addr.ip)}`);
    const saved = full && u.searchParams.has('fresh') ? {} : await caches.default.match(ck).then(r => r ? r.json() : {});
    const m = {}, memo = (k, f) => m[k] ||= f();   // 同一次查询里共用的请求只发一遍
    const rs = await Promise.all(SOURCES.map(s => one(s, addr, env, full, saved, memo)));
    if (saved.dirty) { delete saved.dirty; ctx.waitUntil(caches.default.put(ck, Response.json(saved, { headers: { 'Cache-Control': 'public, max-age=86400' } }))); }
    const sc = score(rs);
    return json({ ip: addr.ip, at: Date.now(), login: full, ...sc, profile: profile(rs, sc.cc), sources: rs.map(({ info, ...r }) => r) });
  },
  async scheduled(_, env) {   // 每 3 小时更新名单
    const r = await Promise.allSettled(Object.keys(LISTS).map(id => refresh(env, id)));
    r.forEach((x, i) => x.status === 'rejected' && console.error('list', Object.keys(LISTS)[i], x.reason?.message));
  },
};
