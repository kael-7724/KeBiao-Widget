const $ = s => document.querySelector(s);
const el = (t, c, ...kids) => { const e = document.createElement(t); if (c) e.className = c; e.append(...kids.filter(k => k != null && k !== '')); return e; };
const icon = n => { const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg'), u = document.createElementNS('http://www.w3.org/2000/svg', 'use'); u.setAttribute('href', '#i-' + n); s.append(u); s.setAttribute('aria-hidden', 'true'); return s; };
const link = (href, ...kids) => Object.assign(el('a', '', ...kids), { href, target: '_blank', rel: 'noreferrer' });
const calm = matchMedia('(prefers-reduced-motion:reduce)');
const sleep = ms => new Promise(r => setTimeout(r, ms));

/* ---------- 批量 ---------- */
const V4 = /(?<!\d\.?)(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)(?!\.?\d)/g, V6 = /(?<![\w:.])(?=[\da-f:]*:[\da-f:]*:)[\da-f:]{3,39}(?![\w:])/gi;
const findIPs = t => [...new Set([...t.matchAll(V4)].map(m => m[0]).concat([...t.matchAll(V6)].map(m => m[0].toLowerCase()).filter(x => /[\da-f]/.test(x) && (x.includes('::') || x.split(':').length === 8))))];
let group = [], round = 0;
const check = async ip => {                                                // 查得太快被拦时，等一会儿再试
  for (let i = 0; ; i++) { const r = await fetch('/api/check?ip=' + encodeURIComponent(ip)).catch(() => null); if (r?.status === 429 && i < 6) { await sleep(12e3); continue; } const d = await r?.json().catch(() => null); return r?.ok && d ? d : { ip, fail: d?.error || '没连上' }; }
};
async function each(list, n, f) { const q = [...list]; await Promise.all(Array.from({ length: n }, async () => { while (q.length) await f(q.shift()); })); }
function item({ score, title, sub, tags = [], load, open }) {
  const r = el(open ? 'button' : 'div', 'item' + (load ? ' load' : ''), el('b', score == null ? 'none' : '', load ? '00' : score == null ? '?' : String(score)), el('div', '', el('strong', '', title), el('small', '', sub)), el('div', 'tags', ...tags.filter(Boolean).map(([t, hot]) => el('i', 'tag' + (hot ? ' hot' : ''), t))));
  r.querySelectorAll('i').forEach(i => i.style.fontStyle = 'normal'); if (open) r.onclick = open; return r;
}
const nat = d => d.native == null ? null : d.native ? ['原生'] : ['广播'];
// 重排时让每一行滑到新位置
function reorder(box, rows) {
  const old = new Map([...box.children].map(c => [c.dataset.k, c.getBoundingClientRect().top])); box.replaceChildren(...rows);
  if (!calm.matches) for (const c of rows) { const a = old.get(c.dataset.k); if (a != null) { const dy = a - c.getBoundingClientRect().top; if (Math.abs(dy) > 1) c.animate([{ transform: `translateY(${dy}px)` }, { transform: 'none' }], { duration: 420, easing: 'cubic-bezier(.3,.9,.3,1)' }); } }
}
async function batch(ips) {
  const id = ++round; ips = ips.slice(0, 50); turn++; group = ips.map(ip => ({ ip, load: true })); $('#ip').value = ''; $('#msg').textContent = '';
  const box = el('div'), note = el('p'), copy = el('button', 'round', icon('copy')); copy.setAttribute('aria-label', '复制结果'); copy.title = '复制结果';
  const draw = () => {
    const done = group.filter(x => !x.load); note.textContent = done.length < group.length ? `查到第 ${done.length + 1} 个，共 ${group.length} 个` : `${group.length} 个，按分数从高到低`;
    const sorted = [...group].sort((a, b) => !!a.load - !!b.load || (b.score ?? -1) - (a.score ?? -1)), order = sorted.map(x => x.ip);
    reorder(box, sorted.map(d => (d.load ? item({ load: true, title: d.ip, sub: '正在查' }) : d.fail ? item({ title: d.ip, sub: d.fail }) : item({ score: d.score, title: d.ip, sub: [d.grade, d.profile.place, d.profile.org].filter(Boolean).join('，'), tags: [d.net && [d.net, d.net === '机房'], nat(d)], open: () => go(d.ip) }))).map((r, i) => { r.dataset.k = order[i]; return r; }));
  };
  copy.onclick = async () => { try { await navigator.clipboard.writeText([...group].sort((a, b) => (b.score ?? -1) - (a.score ?? -1)).map(d => [d.ip, d.score ?? '-', d.grade || d.fail || '', d.net || '', d.profile?.place || ''].join('\t')).join('\n')); copy.replaceChildren(icon('ok')); setTimeout(() => copy.replaceChildren(icon('copy')), 1200); } catch {} };
  $('#list').replaceChildren(el('section', 'sheet', el('div', 'head', el('div', '', el('h2', '', '批量查询'), note), copy), box)); draw();
  if (location.hash !== '#list') history.pushState(null, '', '#list'); document.title = '批量查询'; await page('list'); scrollTo({ top: 0 });
  await each(ips, 3, async ip => { const d = await check(ip); if (id !== round) return; group[group.findIndex(x => x.ip === ip)] = { ...d, ip }; draw(); });
}

/* ---------- 节点 ---------- */
let subs = [];
async function api(p, o) { const r = await fetch('/api/' + p, o).catch(() => null), d = await r?.json().catch(() => null); if (!r?.ok) throw d?.error || '没连上服务器'; return d; }
const empty = (i, text, ...more) => el('div', 'empty', icon(i), el('p', '', text), ...more);
async function nodes() {
  turn++; document.title = '我的节点'; $('#ip').value = ''; $('#msg').textContent = ''; await ready; page('nodes'); const box = $('#nodes');
  if (!me.login) { const b = el('button', 'pill solid', me.password ? '登录' : '去设置访问密码'); b.onclick = () => $(me.password ? '#d-login' : '#d-key').showModal(); return box.replaceChildren(empty('node', me.password ? '登录后就能看到你的订阅和节点' : '订阅链接很私密，要先设好访问密码才能用', b)); }
  if (!box.children.length) box.replaceChildren(empty('node', '正在读取'));
  try { subs = (await api('subs')).subs; } catch (e) { return box.replaceChildren(empty('node', e)); }
  const add = el('button', 'pill solid', icon('plus'), '导入订阅'); add.onclick = () => $('#d-sub').showModal();
  if (!subs.length) return box.replaceChildren(empty('node', '导入机场的订阅链接，看看每个节点的出口 IP 干不干净', add));
  const cards = subs.map(s => el('section', 'sheet')); box.replaceChildren(...cards, el('div', 'empty foot', add)); box.lastChild.style.padding = '8px';
  await Promise.all(subs.map((s, i) => card(cards[i], s)));
}
async function card(box, s, fetchNow) {
  const { parseSub, usage } = await import('/nodes.js'); let d = { nodes: [] }, busy = false;
  const note = el('p'), rows = el('div'), again = el('button', 'round', icon('again')), bin = el('button', 'round', icon('bin'));
  again.title = '重新读取和查分'; bin.title = '删除订阅'; again.setAttribute('aria-label', again.title); bin.setAttribute('aria-label', bin.title);
  box.replaceChildren(el('div', 'head', el('div', '', el('h2', '', s.name), note), again, bin), rows);
  const draw = () => {
    const l = d.nodes, ok = l.filter(n => n.exit), left = usage(d.info);
    note.textContent = busy || [`${l.length} 个节点`, d.tested ? `${ok.length} 个能连上` : '等 App 测出口', left].filter(Boolean).join('，');
    reorder(rows, [...l].sort((a, b) => (b.score ?? (b.exit ? -1 : -2)) - (a.score ?? (a.exit ? -1 : -2))).map(n => {
      const moved = n.prev && n.prev !== n.exit && Date.now() - n.changed < 3 * 864e5;
      const r = item({ score: n.score, title: n.name, sub: n.exit ? [n.exit, n.place || n.loc].filter(Boolean).join('，') : n.err || `${n.type}，入口 ${n.server}`, tags: n.exit ? [moved && ['IP 变了', true], n.net && [n.net], n.native == null ? null : nat(n)] : [], open: n.exit && (() => go(n.exit)) }); r.dataset.k = n.key + n.name; return r;
    }));
  };
  const read = async () => {
    busy = '正在读取订阅'; draw(); const t = await api('sub-text?id=' + s.id), list = await parseSub(t.text), old = new Map(d.nodes.map(n => [n.name + n.type + n.server, n]));
    d = { ...d, info: t.info || d.info, nodes: list.map(n => ({ ...n, ...old.get(n.name + n.type + n.server) })) };
  };
  const score = async () => {                                              // 出口 IP 已知的，重新查一遍分
    const ips = [...new Set(d.nodes.map(n => n.exit).filter(Boolean))]; let k = 0;
    await each(ips, 3, async ip => { busy = `正在查分，${++k} / ${ips.length}`; draw(); const c = await check(ip); if (!c.fail) for (const n of d.nodes) if (n.exit === ip) Object.assign(n, { score: c.score ?? undefined, grade: c.grade, net: c.net || undefined, native: c.native ?? undefined, place: c.profile.place, org: c.profile.org }); });
  };
  const run = async () => {
    if (busy) return; again.classList.add('busy'); let bad = '';
    try { await read(); } catch (e) { bad = typeof e === 'string' ? e : '读取失败'; }
    try { await score(); if (d.nodes.length) await api('nodes?id=' + s.id, { method: 'PUT', body: JSON.stringify({ ...d, at: Date.now() }) }); } catch (e) { bad ||= typeof e === 'string' ? e : '保存失败'; }
    busy = false; again.classList.remove('busy'); draw(); if (bad) note.textContent = bad;
  };
  let sure; bin.onclick = async () => {                                     // 点两下才删
    if (!sure) { bin.classList.add('solid'); bin.style.background = 'var(--ink)'; note.textContent = '再点一下就删除'; sure = setTimeout(() => { sure = 0; bin.classList.remove('solid'); bin.style.background = ''; draw(); }, 3500); return; }
    clearTimeout(sure); try { await api('subs?id=' + s.id, { method: 'DELETE' }); nodes(); } catch (e) { note.textContent = e; }
  };
  again.onclick = run;
  try { d = await api('nodes?id=' + s.id); } catch {}
  draw(); if (fetchNow || !d.nodes.length) run();
}

/* 名字、变量名、注册地址；前五个最值得先弄 */
const KEYS = [
  ['abuseipdb', 'AbuseIPDB', 'ABUSEIPDB_KEY', 'https://www.abuseipdb.com/register'],
  ['proxycheck', 'ProxyCheck.io', 'PROXYCHECK_KEY', 'https://proxycheck.io/dashboard'],
  ['ipqs', 'IPQualityScore', 'IPQS_KEY', 'https://www.ipqualityscore.com/create-account'],
  ['ip2proxy', 'IP2Proxy 和 IP2Location', 'IP2LOCATION_KEY', 'https://www.ip2location.io/sign-up'],
  ['scamalytics', 'Scamalytics', 'SCAMALYTICS_KEY', 'https://scamalytics.com/ip/api/signup?monthly_api_calls=5000', '填成 用户名:key'],
  ['ipapiis', 'ipapi.is', 'IPAPIIS_KEY', 'https://ipapi.is/app/signup'],
  ['ipregistry', 'ipregistry', 'IPREGISTRY_KEY', 'https://dashboard.ipregistry.co/signup'],
  ['urlhaus', 'URLhaus', 'ABUSECH_KEY', 'https://auth.abuse.ch/'],
  ['maxmind', 'MaxMind GeoLite2', 'MAXMIND_KEY', 'https://www.maxmind.com/en/geolite2/signup', '填成 Account ID:License Key'],
  ['ipinfo', 'IPinfo', 'IPINFO_TOKEN', 'https://ipinfo.io/signup'],
  ['radar', 'Cloudflare Radar', 'RADAR_TOKEN', 'https://dash.cloudflare.com/profile/api-tokens', '权限只选 Radar 读取'],
  ['ipdata', 'ipdata', 'IPDATA_KEY', 'https://ipdata.co/sign-up.html', '免费版没有风险数据，可以不填'],
  ['spur', 'Spur', 'SPUR_TOKEN', 'https://spur.us/pricing', '没有免费 API，可以不填'],
];
let me = {}, last = null, turn = 0;

const store = { get() { try { const l = JSON.parse(localStorage.recent); return Array.isArray(l) ? l : []; } catch { return []; } }, set(v) { try { localStorage.recent = JSON.stringify(v); } catch {} } };
function quick() {
  const pill = (i, ip, label) => { const b = el('button', 'pill glass', icon(i), el('span', '', label || ip)); b.onclick = () => go(ip); return b; };
  $('#quick').replaceChildren(...me.ip ? [pill('pin', me.ip, '我的 IP')] : [], ...store.get().filter(x => x !== me.ip).slice(0, 4).map(ip => pill('past', ip)));
}
// 首页和结果页之间，logo 和输入框滑过去
let view = 'home';
function page(to) {
  if (view === to) return;
  view = to;
  const set = () => { document.body.classList.toggle('home', to === 'home'); for (const x of ['result', 'list', 'nodes']) $('#' + x).hidden = x !== to; };
  if (document.startViewTransition && !calm.matches) return document.startViewTransition(set).updateCallbackDone;
  set();
}

const NAME = { anon: '匿名代理', abuse: '滥用记录', lists: '黑名单', net: '网络类型', route: '路由归属', cap: '封顶' };
async function show(d, id) {
  last = d; $('#score').classList.remove('wait');
  const place = d.profile.place;
  $('#addr').replaceChildren(el('b', '', d.ip), place);
  $('#again').hidden = !d.login;
  const cuts = d.steps.map(s => ({ ...s }));
  if (d.cap && d.score != null) { const now = 100 - cuts.reduce((a, s) => a + s.cut, 0); cuts.push({ id: 'cap', cut: Math.round((now - d.score) * 10) / 10, why: `${d.cap.why}，最高 ${d.cap.n} 分` }); }

  $('#grade').textContent = d.grade;
  $('#verdict').textContent = d.score == null ? '能用的来源太少，这次先不打分。' : `可信度${d.confidence}，${d.total} 个来源里有 ${d.used} 个给了结果。`;
  if (d.score == null) { const b = el('button', 'pill solid', '接入更多来源'); b.style.marginTop = '16px'; b.style.height = '46px'; b.onclick = () => $('#d-key').showModal(); $('#verdict').append(b); }
  const m = $('#meter'), body = el('i'); m.replaceChildren(body); body.style.width = '100%';
  const seg = {};
  $('#steps').replaceChildren(...cuts.map(s => {
    const r = el('li', s.cut > 0 ? '' : 'zero', el('b', '', NAME[s.id]), el('span', '', s.why), el('em', '', s.cut > 0 ? `−${s.cut}` : '0'));
    r.onpointerenter = () => seg[s.id]?.classList.add('on'); r.onpointerleave = () => seg[s.id]?.classList.remove('on'); return r;
  }));
  facts(d); sources(d);

  // 从 100 开始，一项一项扣下来
  const n = $('#num'), unknown = d.score == null; let v = 100;
  n.textContent = unknown ? '?' : 100;
  for (const s of cuts.filter(s => s.cut > 0)) {
    const i = seg[s.id] = el('i'); m.append(i); i.offsetWidth;
    const to = Math.max(0, v - s.cut); i.style.width = Math.max(s.cut, 1.5) + '%'; body.style.width = to + '%';
    if (!unknown && !calm.matches) { const from = v, t0 = performance.now(); await new Promise(r => { const f = t => { const k = Math.min(1, (t - t0) / 260); if (id !== turn) return r(); n.textContent = Math.round(from + (to - from) * k); k < 1 ? requestAnimationFrame(f) : r(); }; requestAnimationFrame(f); }); await sleep(70); }
    if (id !== turn) return; v = to;
  }
  if (!unknown) n.textContent = d.score;
}
function facts(d) {
  const p = d.profile, l = [['归属', d.native == null ? '' : d.native ? '原生 IP' : '广播 IP'], ['类型', d.net], ['运营商', p.org], ['自治系统', p.asn], ['网段', p.prefix], ['主机名', p.host]].filter(x => x[1]);
  $('#facts').replaceChildren(...l.map(([k, v]) => el('div', '', el('dt', '', k), el('dd', '', v))));
}
const isBad = s => s.anon >= .4 || s.abuse >= .2 || s.list > 0 || s.rpki === 'invalid' || s.seen < .5;
function sources(d) {
  const groups = [['risk', '代理与信誉'], ['list', '黑名单'], ['route', '路由与注册'], ['geo', '归属地']];
  $('#sources').replaceChildren(...groups.flatMap(([g, title]) => {
    const all = d.sources.filter(s => s.group === g), ok = all.filter(s => s.state === 'ok'), bad = ok.filter(isBad);
    const value = g === 'route' || g === 'geo';                        // 这两组看的是内容，逐行列；另两组没问题的收成一排
    const rows = value ? ok : bad, chips = [...value ? [] : ok.filter(s => !isBad(s)), ...all.filter(s => s.state !== 'ok' && s.id !== 'spur')];
    if (!all.length) return [];
    const box = el('section', 'sheet', el('h3', '', title));
    for (const s of rows) {
      const name = s.id === 'dbip' ? link('https://db-ip.com', s.name) : s.name;
      const odd = g === 'geo' && s.cc && d.cc && s.cc !== d.cc;          // 跟多数家说的国家不一样
      box.append(el('div', 'row' + (isBad(s) ? ' bad' : odd ? ' odd' : ''), el('i', 'tick', icon(isBad(s) || odd ? 'bad' : 'ok')), el('b', '', name), el('span', '', s.say, s.kept ? el('span', 'kept', `，${new Date(s.kept).toLocaleDateString('zh-CN', { month: 'numeric', day: 'numeric' })} 查的`) : '')));
    }
    if (g === 'risk' && !ok.some(s => s.id === 'spur')) box.append(Object.assign(el('div', 'row', el('i', 'tick', icon('out')), el('b', '', 'Spur'), el('span', '', link(`https://spur.us/context/${encodeURIComponent(d.ip)}`, '去 Spur 看')))));
    if (chips.length) {
      const more = el('p', 'more'); more.hidden = true; let open = null;
      box.append(el('div', 'chips', ...chips.map(s => {
        const good = s.state === 'ok' && !s.need, c = el('button', 'chip' + (good ? '' : ' off'), good ? icon('ok') : '', s.name);
        c.setAttribute('aria-expanded', 'false');
        c.onclick = () => { open?.setAttribute('aria-expanded', 'false'); if (open === c) { open = null; more.hidden = true; return; } open = c; c.setAttribute('aria-expanded', 'true'); more.replaceChildren(...detail(s, d.ip)); more.hidden = true; more.offsetWidth; more.hidden = false; };
        if (s.id === 'ipwhois' && s.state === 'error') rescue(s, c, d.ip);
        return c;
      })), more);
    }
    return [box];
  }));
}
function detail(s, ip) {
  if (s.id === 'bilibili' && s.state === 'error') return [s.say + '，', link(`https://api.live.bilibili.com/ip_service/v1/ip_service/get_ip_addr?ip=${encodeURIComponent(ip)}`, '自己打开看')];
  if (s.state === 'locked') return [me.password ? '登录后可用' : '已经填了 key，设好访问密码并登录后才会启用'];
  if (s.state === 'nokey') return [s.say + '。点右上角的「更多」接入'];
  return [s.say + (s.kept ? `，${new Date(s.kept).toLocaleDateString('zh-CN', { month: 'numeric', day: 'numeric' })} 查的，IP 没变就不再花次数` : '')];
}
// ipwho.is 的共用额度用完时，由浏览器自己问，只显示不计分
async function rescue(s, c, ip) {
  const j = await fetch(`https://ipwho.is/${encodeURIComponent(ip)}`).then(r => r.json()).catch(() => null);
  if (j?.success) { s.say = [j.country, j.region, j.city].filter(Boolean).join(' ') + '（浏览器直接查的，不计分）'; s.state = 'ok'; c.classList.remove('off'); c.prepend(icon('ok')); }
}

async function go(ip, fresh) {
  ip = String(ip).trim(); if (!ip) return $('#ip').focus();
  const many = findIPs(ip); if (many.length > 1) return batch(many);
  const id = ++turn; $('#ip').value = ip; $('#ip').blur(); $('#msg').textContent = '';
  const from = view;
  $('#score').classList.add('wait'); $('#num').textContent = 100; $('#grade').textContent = '正在查'; $('#verdict').textContent = `正在问 32 个来源`; $('#addr').replaceChildren(el('b', '', ip)); $('#again').hidden = true;
  const b = el('i'); b.style.width = '100%'; $('#meter').replaceChildren(b); for (const s of ['#steps', '#facts', '#sources']) $(s).replaceChildren();
  $('.credit').hidden = true; await page('result'); scrollTo({ top: 0, behavior: 'smooth' });
  let d, err = '没连上服务器，检查网络后再查一次';
  try { const r = await fetch(`/api/check?ip=${encodeURIComponent(ip)}${fresh ? '&fresh' : ''}`); d = await r.json(); if (!r.ok) { err = d.error || err; d = null; } } catch { d = null; }
  if (id !== turn) return;
  if (!d) { last = null; await page(from === 'result' ? 'home' : from); $('#msg').textContent = err; return; }
  $('#ip').value = d.ip; if (location.hash.slice(1) !== d.ip) history.pushState(null, '', '#' + d.ip); document.title = `${d.score ?? ''} ${d.grade} ${d.ip}`.trim();
  store.set([d.ip, ...store.get().filter(x => x !== d.ip)].slice(0, 6)); quick(); $('.credit').hidden = false;
  show(d, id);
}
function goHome() { turn++; last = null; $('#ip').value = ''; $('#msg').textContent = ''; document.title = 'IP 纯净度'; quick(); page('home'); }

function keys() {
  const on = new Set(me.keys || []), row = ([id, name, v, url, tip]) => {
    const copy = el('button', 'round', icon('copy')); copy.setAttribute('aria-label', `复制 ${v}`);
    copy.onclick = async () => { try { await navigator.clipboard.writeText(v); copy.replaceChildren(icon('ok')); setTimeout(() => copy.replaceChildren(icon('copy')), 1200); } catch {} };
    const a = url ? link(url, icon('out')) : el('i'); if (url) { a.className = 'round'; a.setAttribute('aria-label', `去 ${name} 注册`); }
    const yes = id === 'password' ? me.password : on.has(id);
    return el('div', 'key', el('i', 'tick' + (yes ? ' yes' : ''), yes ? icon('ok') : ''), el('div', '', el('b', '', name), el('code', '', v), tip ? el('code', '', tip) : ''), copy, a);
  };
  $('#keys').replaceChildren(el('h3', '', '先弄这几个'), row(['password', '访问密码', 'SITE_PASSWORD', '', '自己想一个。不设的话，下面的 key 都不启用']), ...KEYS.slice(0, 5).map(row), el('h3', '', '有空再补'), ...KEYS.slice(5).map(row));
  $('#b-more i').hidden = !!me.password && KEYS.slice(0, 5).every(k => on.has(k[0]));
}
async function who() {
  me = await fetch('/api/me').then(r => r.json()).catch(() => ({})); quick(); keys();
  $('#b-user').hidden = !me.password; $('#b-user span').textContent = me.login ? '退出登录' : '登录';
}
for (const d of document.querySelectorAll('dialog')) {
  const x = el('button', 'round close', icon('x')); x.type = 'button'; x.setAttribute('aria-label', '关闭'); x.onclick = () => d.close(); (d.querySelector('form') || d).prepend(x);
  if (d.querySelector('form')) { x.style.position = 'absolute'; x.style.right = '26px'; x.style.top = '26px'; x.style.margin = 0; }
  d.onclick = e => { if (e.target === d) d.close(); };
}
$('#form').onsubmit = e => { e.preventDefault(); go($('#ip').value); };
$('#mark').onclick = e => { e.preventDefault(); if (location.hash) history.pushState(null, '', '/'); goHome(); };
$('#again').onclick = () => last && go(last.ip, true);
$('#b-key').onclick = () => $('#d-key').showModal();
$('#b-rule').onclick = () => $('#d-rule').showModal();
$('#b-user').onclick = async () => { if (!me.login) return $('#d-login').showModal(); await fetch('/api/logout', { method: 'POST' }); await who(); refresh(); };
const refresh = () => view === 'nodes' ? nodes() : view === 'result' && last && go(last.ip);
const menu = on => { $('#menu').hidden = !on; $('#b-more').setAttribute('aria-expanded', on); };
$('#b-more').onclick = e => { e.stopPropagation(); menu($('#menu').hidden); };
addEventListener('click', () => menu(false)); addEventListener('keydown', e => e.key === 'Escape' && menu(false));
$('#b-list').onclick = () => { $('#d-list').showModal(); $('#ips').focus(); };
$('#b-node').onclick = () => { if (location.hash !== '#nodes') history.pushState(null, '', '#nodes'); nodes(); };
$('#ip').onpaste = e => { const l = findIPs(e.clipboardData?.getData('text') || ''); if (l.length > 1) { e.preventDefault(); batch(l); } };
$('#ips').oninput = () => { const n = findIPs($('#ips').value).length; $('#many-go').textContent = n ? `查询 ${Math.min(n, 50)} 个` : '查询'; };
$('#many').onsubmit = e => { e.preventDefault(); const l = findIPs($('#ips').value); if (!l.length) return $('#ips').focus(); $('#d-list').close(); l.length > 1 ? batch(l) : go(l[0]); };
$('#addsub').onsubmit = async e => {
  e.preventDefault(); $('#submsg').textContent = '';
  try { await api('subs', { method: 'POST', body: JSON.stringify({ url: $('#suburl').value, name: $('#subname').value }) }); $('#d-sub').close(); $('#suburl').value = $('#subname').value = ''; nodes(); } catch (x) { $('#submsg').textContent = x; }
};
$('#login').onsubmit = async e => {
  e.preventDefault(); $('#loginmsg').textContent = '';
  const r = await fetch('/api/login', { method: 'POST', body: JSON.stringify({ password: $('#pw').value }) }).catch(() => null);
  if (!r?.ok) { $('#loginmsg').textContent = r ? (await r.json().catch(() => ({}))).error || '登录失败' : '没连上服务器'; $('#pw').select(); return; }
  $('#d-login').close(); $('#pw').value = ''; await who(); refresh();
};
const route = () => { const h = decodeURIComponent(location.hash.slice(1)); if (h === 'nodes') nodes(); else if (h === 'list') group.length ? page('list') : goHome(); else if (!h) goHome(); else if (last?.ip === h) page('result'); else go(h); };
addEventListener('popstate', route);
const ready = who(); if (location.hash.length > 1) route(); else if (matchMedia('(hover:hover)').matches) $('#ip').focus();
