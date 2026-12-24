const $ = s => document.querySelector(s);
const el = (t, c, ...kids) => { const e = document.createElement(t); if (c) e.className = c; e.append(...kids.filter(k => k != null && k !== '')); return e; };
const icon = n => { const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg'), u = document.createElementNS('http://www.w3.org/2000/svg', 'use'); u.setAttribute('href', '#i-' + n); s.append(u); s.setAttribute('aria-hidden', 'true'); return s; };
const link = (href, ...kids) => Object.assign(el('a', '', ...kids), { href, target: '_blank', rel: 'noreferrer' });
const calm = matchMedia('(prefers-reduced-motion:reduce)');
const sleep = ms => new Promise(r => setTimeout(r, ms));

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
function page(home) {
  if (document.body.classList.contains('home') === home) return;
  const set = () => { document.body.classList.toggle('home', home); $('#result').hidden = home; };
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
    const rows = value ? ok : bad, chips = [...value ? [] : ok.filter(s => !isBad(s)), ...all.filter(s => s.state !== 'ok')];
    if (!all.length) return [];
    const box = el('section', 'sheet', el('h3', '', title));
    for (const s of rows) {
      const name = s.id === 'dbip' ? link('https://db-ip.com', s.name) : s.name;
      const odd = g === 'geo' && s.cc && d.cc && s.cc !== d.cc;          // 跟多数家说的国家不一样
      box.append(el('div', 'row' + (isBad(s) ? ' bad' : odd ? ' odd' : ''), el('i', 'tick', icon(isBad(s) || odd ? 'bad' : 'ok')), el('b', '', name), el('span', '', s.say)));
    }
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
  if (s.state === 'nokey') return [s.say + '。点右上角的钥匙接入'];
  return [s.say];
}
// ipwho.is 的共用额度用完时，由浏览器自己问，只显示不计分
async function rescue(s, c, ip) {
  const j = await fetch(`https://ipwho.is/${encodeURIComponent(ip)}`).then(r => r.json()).catch(() => null);
  if (j?.success) { s.say = [j.country, j.region, j.city].filter(Boolean).join(' ') + '（浏览器直接查的，不计分）'; s.state = 'ok'; c.classList.remove('off'); c.prepend(icon('ok')); }
}

async function go(ip, fresh) {
  ip = String(ip).trim(); if (!ip) return $('#ip').focus();
  const id = ++turn; $('#ip').value = ip; $('#ip').blur(); $('#msg').textContent = '';
  const home = document.body.classList.contains('home');
  $('#score').classList.add('wait'); $('#num').textContent = 100; $('#grade').textContent = '正在查'; $('#verdict').textContent = `正在问 32 个来源`; $('#addr').replaceChildren(el('b', '', ip)); $('#again').hidden = true;
  const b = el('i'); b.style.width = '100%'; $('#meter').replaceChildren(b); for (const s of ['#steps', '#facts', '#sources']) $(s).replaceChildren();
  $('.credit').hidden = true; $('#result').hidden = false; await page(false); scrollTo({ top: 0, behavior: 'smooth' });
  let d, err = '没连上服务器，检查网络后再查一次';
  try { const r = await fetch(`/api/check?ip=${encodeURIComponent(ip)}${fresh ? '&fresh' : ''}`); d = await r.json(); if (!r.ok) { err = d.error || err; d = null; } } catch { d = null; }
  if (id !== turn) return;
  if (!d) { last = null; $('#result').hidden = true; if (home) await page(true); $('#msg').textContent = err; return; }
  $('#ip').value = d.ip; if (location.hash.slice(1) !== d.ip) history.pushState(null, '', '#' + d.ip); document.title = `${d.score ?? ''} ${d.grade} ${d.ip}`.trim();
  store.set([d.ip, ...store.get().filter(x => x !== d.ip)].slice(0, 6)); quick(); $('.credit').hidden = false;
  show(d, id);
}
function goHome() { turn++; last = null; $('#ip').value = ''; $('#msg').textContent = ''; document.title = 'IP 纯净度'; quick(); page(true); }

function keys() {
  const on = new Set(me.keys || []), row = ([id, name, v, url, tip]) => {
    const copy = el('button', 'round', icon('copy')); copy.setAttribute('aria-label', `复制 ${v}`);
    copy.onclick = async () => { try { await navigator.clipboard.writeText(v); copy.replaceChildren(icon('ok')); setTimeout(() => copy.replaceChildren(icon('copy')), 1200); } catch {} };
    const a = url ? link(url, icon('out')) : el('i'); if (url) { a.className = 'round'; a.setAttribute('aria-label', `去 ${name} 注册`); }
    const yes = id === 'password' ? me.password : on.has(id);
    return el('div', 'key', el('i', 'tick' + (yes ? ' yes' : ''), yes ? icon('ok') : ''), el('div', '', el('b', '', name), el('code', '', v), tip ? el('code', '', tip) : ''), copy, a);
  };
  $('#keys').replaceChildren(el('h3', '', '先弄这几个'), row(['password', '访问密码', 'SITE_PASSWORD', '', '自己想一个。不设的话，下面的 key 都不启用']), ...KEYS.slice(0, 5).map(row), el('h3', '', '有空再补'), ...KEYS.slice(5).map(row));
  $('#b-key i').hidden = !!me.password && KEYS.slice(0, 5).every(k => on.has(k[0]));
}
async function who() {
  me = await fetch('/api/me').then(r => r.json()).catch(() => ({})); quick(); keys();
  const u = $('#b-user'); u.hidden = !me.password; u.classList.toggle('solid', !!me.login); u.classList.toggle('glass', !me.login); u.title = me.login ? '退出登录' : '登录'; u.setAttribute('aria-label', u.title);
}
for (const d of document.querySelectorAll('dialog')) {
  const x = el('button', 'round close', icon('x')); x.type = 'button'; x.setAttribute('aria-label', '关闭'); x.onclick = () => d.close(); (d.querySelector('form') || d).prepend(x);
  if (d.id === 'd-login') { x.style.position = 'absolute'; x.style.right = '26px'; x.style.top = '26px'; x.style.margin = 0; }
  d.onclick = e => { if (e.target === d) d.close(); };
}
$('#form').onsubmit = e => { e.preventDefault(); go($('#ip').value); };
$('#mark').onclick = e => { e.preventDefault(); if (location.hash) history.pushState(null, '', '/'); goHome(); };
$('#again').onclick = () => last && go(last.ip, true);
$('#b-key').onclick = () => $('#d-key').showModal();
$('#b-rule').onclick = () => $('#d-rule').showModal();
$('#b-user').onclick = async () => { if (!me.login) return $('#d-login').showModal(); await fetch('/api/logout', { method: 'POST' }); await who(); if (last) go(last.ip); };
$('#login').onsubmit = async e => {
  e.preventDefault(); $('#loginmsg').textContent = '';
  const r = await fetch('/api/login', { method: 'POST', body: JSON.stringify({ password: $('#pw').value }) }).catch(() => null);
  if (!r?.ok) { $('#loginmsg').textContent = r ? (await r.json().catch(() => ({}))).error || '登录失败' : '没连上服务器'; $('#pw').select(); return; }
  $('#d-login').close(); $('#pw').value = ''; await who(); if (last) go(last.ip);
};
const route = () => { const h = decodeURIComponent(location.hash.slice(1)); h ? last?.ip !== h && go(h) : goHome(); };
addEventListener('popstate', route);
who(); if (location.hash.length > 1) route(); else if (matchMedia('(hover:hover)').matches) $('#ip').focus();
