const $ = s => document.querySelector(s);
const el = (t, x, c) => { const e = document.createElement(t); if (x != null) e.textContent = x; if (c) e.className = c; return e; };
const NS = 'http://www.w3.org/2000/svg';
const svg = (t, a, x) => { const e = document.createElementNS(NS, t); for (const k in a) e.setAttribute(k, a[k]); if (x != null) e.textContent = x; return e; };
// 去哪里拿 key，填到哪个变量
const KEYS = {
  proxycheck: ['PROXYCHECK_KEY', 'https://proxycheck.io/dashboard'], ip2proxy: ['IP2LOCATION_KEY', 'https://www.ip2location.io/sign-up'],
  abuseipdb: ['ABUSEIPDB_KEY', 'https://www.abuseipdb.com/register'], ipqs: ['IPQS_KEY', 'https://www.ipqualityscore.com/create-account'],
  ipregistry: ['IPREGISTRY_KEY', 'https://dashboard.ipregistry.co/signup'], urlhaus: ['ABUSECH_KEY', 'https://auth.abuse.ch/'],
  scamalytics: ['SCAMALYTICS_KEY', 'https://scamalytics.com/ip/api/signup?monthly_api_calls=5000'], ip2location: ['IP2LOCATION_KEY', 'https://www.ip2location.io/sign-up'],
  ipapiis: ['IPAPIIS_KEY', 'https://ipapi.is/app/signup'], maxmind: ['MAXMIND_KEY', 'https://www.maxmind.com/en/geolite2/signup'],
  ipinfo: ['IPINFO_TOKEN', 'https://ipinfo.io/signup'], radar: ['RADAR_TOKEN', 'https://dash.cloudflare.com/profile/api-tokens'],
  ipdata: ['IPDATA_KEY', 'https://ipdata.co/sign-up.html'], spur: ['SPUR_TOKEN', 'https://spur.us/pricing'],
};
let me = {}, last = null, busy = 0;

const store = { get: () => { try { return JSON.parse(localStorage.recent) || []; } catch { return []; } }, set: v => { try { localStorage.recent = JSON.stringify(v); } catch {} } };
function recent(add) {
  let l = store.get(); if (!Array.isArray(l)) l = [];
  if (add) store.set(l = [add, ...l.filter(x => x !== add)].slice(0, 5));
  $('#recent').replaceChildren(...l.filter(x => x !== me.ip).map(ip => { const b = el('button', ip, 'plain'); b.type = 'button'; b.onclick = () => go(ip); return b; }));
}

/* 分数线：从 100 出发，每一项掉多少就往下走多少 */
function trace(d, state) {
  const f = $('#trace'), s = f.querySelector('svg'), W = f.clientWidth, H = f.clientHeight, big = $('#big');
  const small = W < 560, right = small ? 112 : Math.min(270, W * .27), top = 26, bottom = H - 54, x1 = W - right - 18;
  const y = v => top + (100 - v) / 100 * (bottom - top);
  const steps = d ? [...d.steps.map(t => ({ name: small ? { anon: '匿名', abuse: '滥用', lists: '名单', net: '类型', route: '路由' }[t.id] : t.name, cut: t.cut }))] : [];
  if (d?.cap && d.score != null) steps.push({ name: '封顶', to: d.score });
  s.replaceChildren(...[100, 75, 50, 25, 0].map(v => svg('line', { class: 'g', x1: 0, x2: x1, y1: y(v), y2: y(v) })));
  const w = x1 / Math.max(1, steps.length); let v = 100, p = `M4 ${y(100)}`;
  steps.forEach((t, i) => {
    const x = Math.max(4, i * w + w * .18), n = Math.max(0, t.to ?? v - t.cut), drop = Math.round((v - n) * 10) / 10;
    p += `H${x}`; if (drop > 0) p += `V${y(n)}`;
    s.append(svg('text', { x: x - 2, y: H - 26 }, t.name), svg('text', { x: x - 2, y: H - 6, class: drop ? 'n' : '' }, drop ? `−${drop}` : '0'));
    v = n;
  });
  const line = svg('path', { class: 'l', d: p + `H${x1}` }); s.append(line);
  const len = line.getTotalLength(); line.style.setProperty('--len', len); line.style.strokeDasharray = len;
  f.className = state; big.style.width = right + 'px';
  if (!d) return;
  big.children[0].textContent = d.score ?? '?'; big.children[1].textContent = d.grade;
  const h = big.offsetHeight / 2; big.style.top = Math.max(h, Math.min(H - h, d.score == null ? H / 2 : y(d.score) + 14)) + 'px';
}

// 这两家不给 Cloudflare 查：ipwho.is 改由浏览器自己问，B 站给个链接自己打开看
async function rescue(s, t, ip) {
  if (s.id === 'bilibili') { const a = el('a', '自己打开看'); a.href = `https://api.live.bilibili.com/ip_service/v1/ip_service/get_ip_addr?ip=${encodeURIComponent(ip)}`; a.target = '_blank'; a.rel = 'noreferrer'; t.append('，', a); }
  if (s.id !== 'ipwhois') return;
  const j = await fetch(`https://ipwho.is/${encodeURIComponent(ip)}`).then(r => r.json()).catch(() => null);
  if (j?.success) { t.textContent = [j.country, j.region, j.city].filter(Boolean).join(' ') + '（你的浏览器直接查的，不计分）'; t.parentNode.className = ''; }
}

function show(d) {
  last = d; $('#result').hidden = false; trace(d, 'go');
  const why = d.score == null ? '能用的来源太少，这次不打分。先把下面几家接上，再查就有分了。'
    : d.cap ? `按扣分算是 ${d.raw} 分，但因为「${d.cap.why}」，最高只能给 ${d.cap.n} 分。`
    : d.score >= 90 ? '几乎没有扣分，各家都觉得它没问题。' : '';
  $('#verdict').textContent = `${why}可信度${d.confidence}，${d.total} 个来源里有 ${d.used} 个给了结果。`;
  $('#steps').replaceChildren(...d.steps.map(s => { const r = el('div', null, s.cut ? '' : 'zero'); r.append(el('dt', s.name), el('dd', s.why), el('dd', s.cut ? `−${s.cut}` : '0')); return r; }));
  const p = d.profile;
  $('#profile').replaceChildren(...[['位置', p.place], ['运营商', p.org], ['IP 归属', d.native == null ? '' : d.native ? '原生 IP' : '广播 IP'], ['自治系统', [p.asn, p.prefix].filter(Boolean).join('，')], ['主机名', p.host]].filter(x => x[1]).map(([k, v]) => { const r = el('div'); r.append(el('dt', k), el('dd', v)); return r; }));
  const off = d.sources.filter(s => s.state === 'nokey' || s.state === 'locked');
  $('#sources').replaceChildren(...[['risk', '代理与信誉'], ['list', '黑名单'], ['route', '路由与注册'], ['geo', '归属地']].flatMap(([g, title]) => {
    const l = d.sources.filter(s => s.group === g && !off.includes(s)); if (!l.length) return [];
    const u = el('ul'); u.append(...l.map(s => { const r = el('li', null, s.state === 'ok' ? '' : 'dim'); const t = el('span', s.say); r.append(el('b', s.name), t); if (s.state === 'error') rescue(s, t, d.ip); return r; }));
    const x = el('section'); x.append(el('h3', title), u); return [x];
  }));
  const o = $('#off'); o.replaceChildren();
  const nokey = off.filter(s => s.state === 'nokey'), locked = off.filter(s => s.state === 'locked');
  if (nokey.length) {
    const c = el('a', 'Worker 设置'), q = el('p', '点名字去注册，拿到 key 后到 '), u = el('ul');
    c.href = 'https://dash.cloudflare.com/?to=/:account/workers/services/view/ipcheck/production/settings'; c.target = '_blank'; c.rel = 'noreferrer';
    q.append(c, ' 新建右边这个名字的变量，类型选 Secret。');
    u.append(...nokey.map(s => { const r = el('li'), a = el('a', s.name), n = el('b'); a.href = KEYS[s.id][1]; a.target = '_blank'; a.rel = 'noreferrer'; n.append(a); r.append(n, el('span', KEYS[s.id][0])); return r; }));
    o.append(el('h2', '还没接上'), q, u);
  }
  if (locked.length) o.append(el('p', `${locked.map(s => s.name).join('、')} ${me.password ? '要登录后才会查' : '已填 key，但还没设访问密码（SITE_PASSWORD），所以没有启用'}。`));
  $('#again').hidden = !d.login;
}

async function go(ip, fresh) {
  ip = ip.trim(); if (!ip) return $('#ip').focus();
  const id = ++busy; $('#ip').value = ip; $('#msg').textContent = '正在问 32 个来源';
  $('#result').hidden = false; trace(null, 'wait');
  for (const s of ['#steps', '#profile', '#sources', '#off', '#verdict']) $(s).replaceChildren();
  document.querySelector('.bar').hidden = true;
  try {
    const r = await fetch(`/api/check?ip=${encodeURIComponent(ip)}${fresh ? '&fresh' : ''}`), d = await r.json();
    if (id !== busy) return;
    if (!r.ok) throw d.error;
    $('#msg').textContent = ''; document.querySelector('.bar').hidden = false; $('#ip').value = d.ip;
    history.replaceState(null, '', '#' + d.ip); document.title = `${d.ip} ${d.score ?? ''} ${d.grade}`; recent(d.ip); show(d);
  } catch (e) { if (id !== busy) return; last = null; $('#result').hidden = true; $('#msg').textContent = typeof e === 'string' ? e : '没连上服务器，检查网络后再查一次'; }
}

async function who() {
  me = await fetch('/api/me').then(r => r.json()).catch(() => ({}));
  const m = $('#mine'); m.hidden = !me.ip; m.textContent = `查我现在的 IP：${me.ip}`;
  const a = $('#auth'); a.hidden = !me.password; a.textContent = me.login ? '退出登录' : '登录'; recent();
}
$('#form').onsubmit = e => { e.preventDefault(); go($('#ip').value); };
$('#mine').onclick = () => go(me.ip);
$('#again').onclick = () => last && go(last.ip, true);
$('#auth').onclick = async () => { if (!me.login) return $('#dlg').showModal(); await fetch('/api/logout', { method: 'POST' }); location.reload(); };
$('#cancel').onclick = () => $('#dlg').close();
$('#login').onsubmit = async e => {
  e.preventDefault();
  const r = await fetch('/api/login', { method: 'POST', body: JSON.stringify({ password: $('#pw').value }) }).catch(() => null);
  if (!r?.ok) return void ($('#dlgmsg').textContent = r ? (await r.json().catch(() => ({}))).error || '登录失败' : '没连上服务器');
  $('#dlg').close(); $('#pw').value = ''; await who(); if (last) go(last.ip);
};
let t; addEventListener('resize', () => { clearTimeout(t); t = setTimeout(() => last && trace(last, ''), 120); });
addEventListener('hashchange', () => go(decodeURIComponent(location.hash.slice(1))));
await who();
if (location.hash.length > 1) go(decodeURIComponent(location.hash.slice(1))); else $('#ip').focus();
