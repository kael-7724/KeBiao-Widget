import { num, inNet, big, inNet6 } from './ip.js';
import { ZH, EN, NAME } from './names.js';
const UA = 'ipcheck/1.0 (+https://kkpcenluv.fun; kael@kkpcenluv.fun)';
const pct = n => Math.max(0, Math.min(1, n / 100));
class Say extends Error {}                       // 可以直接给人看的错误
// 把对方报错的原话记进日志，key 和长串字符先抹掉
export const clean = t => String(t).replace(/[A-Za-z0-9_\-]{16,}/g, '***').replace(/\s+/g, ' ').slice(0, 300);
const note = async (url, r, t) => console.error('refused', new URL(url).hostname, r.status, clean(t ?? await r.text().catch(() => '')));
async function get(url, init = {}) {
  const r = await fetch(url, { ...init, headers: { 'User-Agent': UA, Accept: 'application/json', ...init.headers }, signal: AbortSignal.timeout(5000) });
  if (!r.ok) await note(url, r);
  if (r.status === 429) throw new Say('今天的查询额度用完了');
  if (r.status === 401 || r.status === 403) throw new Say(init.keyed ? 'key 无效或没有权限' : '对方拒绝了请求');
  if (r.status === 402) throw new Say('套餐额度用完了');
  if (!r.ok) throw new Say(`对方返回 ${r.status}`);
  const t = await r.text();
  try { return JSON.parse(t); } catch { console.error('not json', new URL(url).hostname, r.status, r.headers.get('content-type'), clean(t)); throw new Say('对方返回的内容看不懂'); }
}
const yes = (o, m) => Object.entries(m).filter(([k]) => o?.[k]).map(([, v]) => v).join('、');

/* ---------- 定时下载的名单，存在 KV ---------- */
export const LISTS = {
  ipsum: { url: 'https://raw.githubusercontent.com/stamparm/ipsum/master/ipsum.txt', min: 2e5, must: 'IPsum' },
  tor: { url: 'https://check.torproject.org/torbulkexitlist', min: 2000 },
  feodo: { url: 'https://feodotracker.abuse.ch/downloads/ipblocklist.json', min: 2, must: '[' },
  cins: { url: 'https://cinsscore.com/list/ci-badguys.txt', min: 2e4 },
  et: { url: 'https://rules.emergingthreats.net/fwrules/emerging-Block-IPs.txt', min: 5000, must: 'Emerging Threats' },
  drop4: { url: 'https://www.spamhaus.org/drop/drop_v4.json', min: 2e4, must: '"cidr"' },
  drop6: { url: 'https://www.spamhaus.org/drop/drop_v6.json', min: 500, must: '"cidr"' },
  asndrop: { url: 'https://www.spamhaus.org/drop/asndrop.json', min: 5000, must: '"asn"' },
  dshield: { url: 'https://feeds.dshield.org/block.txt', min: 500, must: 'DShield' },
};
export async function refresh(env, id) {
  const l = LISTS[id];
  const r = await fetch(l.url, { headers: { 'User-Agent': UA }, signal: AbortSignal.timeout(25000) });
  if (!r.ok) throw new Say(`名单下载失败（${r.status}）`);
  let body = await r.arrayBuffer(), b = Buffer.from(body);
  // 下载到错误页或半截文件时，保留上一份
  if (b.length < l.min || (l.must ? !b.subarray(0, 4000).includes(l.must) : !/^\s*\d+\.\d+\.\d+\.\d+/.test(b.subarray(0, 40).toString()))) throw new Say('名单内容不对');
  // IPsum 按命中份数从多到少排，只出现在 1 份里的占大头、误报也多，整段截掉
  if (id === 'ipsum') { const i = b.indexOf('\t1\n'); if (i > 0) { b = b.subarray(0, b.lastIndexOf('\n', i) + 1); body = new Uint8Array(b).buffer; } }
  const at = Date.now();
  await env.KV.put('list:' + id, body, { metadata: { at } });
  return { b, at };
}
async function list(env, id) {
  const { value, metadata } = await env.KV.getWithMetadata('list:' + id, { type: 'arrayBuffer', cacheTtl: 1800 });
  const l = value ? { b: Buffer.from(value), at: metadata?.at || 0 } : await refresh(env, id);
  l.old = Date.now() - l.at > 36 * 36e5 ? `，名单已 ${Math.floor((Date.now() - l.at) / 864e5)} 天没更新` : '';
  return l;
}
// 在原始文本里直接找整行开头的 IP，不逐行解析，省 CPU
function find(b, ip, ends = '\r\n\t ') {
  for (let i = b.indexOf(ip); i >= 0; i = b.indexOf(ip, i + 1)) {
    const e = i + ip.length;
    if ((i === 0 || b[i - 1] === 10) && (e >= b.length || ends.includes(String.fromCharCode(b[e])))) return e;
  }
  return -1;
}

/* ---------- 32 个来源 ----------
   scarce：次数少的来源，同一个 IP 的结果长期保存，IP 没变就不再查；其他来源 10 分钟内重复查才用缓存
   group：risk 代理与信誉，list 黑名单，geo 归属地，route 路由与注册
   run 返回：say 说明；anon 匿名程度 0–1 与 kind；abuse 滥用程度 0–1；list 名单权重 0–1；net 类型；cc 国家；info 基本资料 */
const KIND = { tor: 1, proxy: 1, any: .9, vpn: .8, relay: .5 };
const NET = { isp: 'residential', hosting: 'hosting', cdn: 'hosting', business: 'business', banking: 'business', government: 'business', education: 'education', edu: 'education' };
// 国家名 → 国家码：认不出就不参与比对
const ccOf = (name, lang) => (lang === 'en' ? EN : ZH)[name];
// 港澳台按通行的地区码和名称显示
function region(a) { a = a.filter((x, i) => x && !(i && /^[臺台][灣湾]/.test(x)  && /^(台湾|臺灣)/.test(a[0]))); const k = a[0] === '中国' && /^(台湾|香港|澳门)/.exec(a[1] || '')?.[0]; return k ? [k, ...a.slice(2)] : a; }
const anon = (kind, conf = 1) => kind ? { kind, anon: KIND[kind] * conf } : { anon: 0 };

const ip2l = c => c.memo('ip2l', () => get(`https://api.ip2location.io/?ip=${c.ip}${c.key ? `&key=${encodeURIComponent(c.key)}` : ''}`, { keyed: !!c.key }));
const RIPE = 'https://stat.ripe.net/data/', APP = 'sourceapp=kkpcenluv-ipcheck&resource=';
const route = c => c.memo('route', async () => { const { data: n } = await get(`${RIPE}network-info/data.json?${APP}${encodeURIComponent(c.ip)}`); return { as: n?.asns?.[0], prefix: n?.prefix }; });
const words = (...a) => [...new Set(a)].filter(Boolean).join(' ') || '没有收录';
const DNSBL = { 'bl.spamcop.net': 'SpamCop', 'dnsbl.dronebl.org': 'DroneBL', 'psbl.surriel.com': 'PSBL', 'bl.blocklist.de': 'blocklist.de', 'bl.mailspike.net': 'Mailspike', 'dnsbl-1.uceprotect.net': 'UCEPROTECT' };

// 离线国家库，按 IP 开头切成小文件，见 tools/build_cc.py
async function country({ ip, v, env }, dir) {
  const n = v === 4 ? num(ip) : big(ip) >> 64n, r = await env.ASSETS.fetch(`https://assets.local/${dir}/${v === 4 ? `4-${n >>> 24}` : `6-${(n >> 48n).toString(16)}`}.bin`);
  if (r.status === 404) return;
  if (!r.ok) throw new Say('归属地文件读取失败');
  const a = await r.arrayBuffer(), c = new DataView(a).getUint32(0, true), h = new Uint32Array(a, 4, c), l = v === 6 && new Uint32Array(a, 4 + c * 4, c);
  const at = i => v === 4 ? h[i] : BigInt(h[i]) << 32n | BigInt(l[i]);
  let lo = 0, hi = c - 1; while (lo < hi) { const m = (lo + hi + 1) >> 1; if (at(m) <= n) lo = m; else hi = m - 1; }
  const cc = String.fromCharCode(...new Uint8Array(a, 4 + c * (v === 4 ? 4 : 8) + lo * 2, 2));
  return /^[A-Z]{2}$/.test(cc) ? cc : undefined;
}
const zhName = cc => NAME[cc] || cc;

export const SOURCES = [
  { id: 'proxycheck', group: 'risk', name: 'ProxyCheck.io', key: 'PROXYCHECK_KEY', keyless: true, ttl: 6, async run({ ip, key }) {
    const j = await get(`https://proxycheck.io/v3/${ip}${key ? `?key=${encodeURIComponent(key)}` : ''}`, { keyed: !!key });
    const d = j[ip] || Object.entries(j).find(([k, v]) => /[.:]/.test(k) && v?.detections)?.[1];
    if (!d?.detections) console.error('refused proxycheck', clean(JSON.stringify([j.status, j.message])));
    if (!d?.detections) throw new Say(j.status === 'denied' ? '今天的查询额度用完了' : '没有返回结果');
    const x = d.detections, conf = x.anonymous ? pct(x.confidence ?? 100) : 1;
    const t = yes(x, { tor: 'Tor', proxy: '代理', vpn: 'VPN', compromised: '被入侵', scraper: '爬虫', hosting: '机房' });
    const attacks = d.attack_history && Object.keys(d.attack_history).length;
    const type = { Residential: 'residential', Wireless: 'mobile', Business: 'business', Hosting: 'hosting' }[d.network?.type];
    const l = d.location || {};
    return { say: `${t || '没有发现异常'}，风险 ${x.risk}${attacks ? '，有攻击记录' : ''}`,
      ...anon(x.tor ? 'tor' : x.proxy ? 'proxy' : x.vpn ? 'vpn' : x.anonymous && !x.compromised ? 'relay' : '', conf),
      abuse: x.compromised ? 1 : attacks ? .5 : x.scraper ? .4 : 0, net: x.hosting ? 'hosting' : type, cc: l.country_code,
      info: { asn: d.network?.asn, org: d.network?.provider || d.network?.organisation, host: d.network?.hostname, place: [l.country_name, l.region_name, l.city_name] } };
  } },
  { id: 'ip2proxy', group: 'risk', name: 'IP2Proxy', key: 'IP2LOCATION_KEY', keyless: true, ttl: 6, async run(c) {
    const j = await ip2l(c);
    if (j.is_proxy === undefined) throw new Say('没有返回代理信息');
    const p = j.proxy, dc = p?.is_data_center;
    // 免费版只说「是不是」，分不出代理还是 VPN；付费版只标了机房的不算匿名
    const k = p ? (p.is_tor ? 'tor' : p.is_public_proxy || p.is_web_proxy || p.is_residential_proxy ? 'proxy' : p.is_vpn ? 'vpn' : p.is_consumer_privacy_network ? 'relay' : j.is_proxy && !dc ? 'any' : '') : j.is_proxy ? 'any' : '';
    return { say: k ? { tor: 'Tor', proxy: '认定是代理', any: '认定是代理或 VPN', vpn: 'VPN', relay: '隐私中继' }[k] : '不是代理', ...anon(k), net: dc ? 'hosting' : undefined };
  } },
  { id: 'ipqs', scarce: true, group: 'risk', name: 'IPQualityScore', key: 'IPQS_KEY', ttl: 24, async run({ ip, key }) {
    const j = await get(`https://www.ipqualityscore.com/api/json/ip/${encodeURIComponent(key)}/${ip}?strictness=0&allow_public_access_points=true`, { keyed: true });
    if (!j.success) console.error('refused ipqs', clean(j.message));
    if (!j.success) throw new Say(/key/i.test(j.message) ? 'key 无效' : /exceed|quota|limit|credit/i.test(j.message) ? '查询额度用完了' : '没有返回结果');
    const k = j.tor ? 'tor' : j.vpn ? 'vpn' : j.proxy ? 'proxy' : '';
    const net = { Residential: 'residential', Mobile: 'mobile', Corporate: 'business', Education: 'education', 'Data Center': 'hosting' }[j.connection_type] || (j.mobile ? 'mobile' : undefined);
    return { say: `欺诈分 ${j.fraud_score}${k ? '，' + { tor: 'Tor', vpn: 'VPN', proxy: '代理' }[k] : ''}${j.recent_abuse ? '，近期有滥用' : ''}`,
      ...anon(k), abuse: Math.max(j.recent_abuse ? .6 : 0, pct((j.fraud_score - 25) / .75)), net, cc: j.country_code,
      info: { asn: j.ASN && 'AS' + j.ASN, org: j.ISP, host: j.host !== ip ? j.host : '', place: [j.country_code, j.region, j.city] } };
  } },
  { id: 'spur', group: 'risk', name: 'Spur', key: 'SPUR_TOKEN', ttl: 24, async run({ ip, key }) {
    const j = await get(`https://api.spur.us/v2/context/${ip}`, { keyed: true, headers: { Token: key } });
    const t = j.tunnels || [], px = j.client?.proxies || [], type = t.map(x => x.type);
    const k = type.includes('TOR') ? 'tor' : px.length || type.includes('PROXY') || (j.risks || []).includes('CALLBACK_PROXY') ? 'proxy' : t.length ? 'vpn' : '';
    return { say: [...t.map(x => `${x.type || '隧道'} ${x.operator || ''}`.trim()), ...px].slice(0, 4).join('、') || '没有发现隧道或代理', ...anon(k),
      net: { DATACENTER: 'hosting', MOBILE: 'mobile', RESIDENTIAL: 'residential', BUSINESS: 'business' }[j.infrastructure], cc: j.location?.country,
      info: { asn: j.as?.number && 'AS' + j.as.number, org: j.as?.organization } };
  } },
  { id: 'ipregistry', scarce: true, group: 'risk', name: 'ipregistry', key: 'IPREGISTRY_KEY', ttl: 24, async run({ ip, key }) {
    const j = await get(`https://api.ipregistry.co/${ip}`, { keyed: true, headers: { Authorization: 'ApiKey ' + key } });
    const s = j.security; if (!s) throw new Say('没有返回安全信息');
    const k = s.is_tor || s.is_tor_exit ? 'tor' : s.is_proxy ? 'proxy' : s.is_vpn ? 'vpn' : s.is_relay ? 'relay' : '';
    const l = j.location || {};
    return { say: yes(s, { is_tor: 'Tor', is_proxy: '代理', is_vpn: 'VPN', is_relay: '中继', is_attacker: '攻击来源', is_abuser: '滥用来源', is_cloud_provider: '机房' }) || '没有发现异常',
      ...anon(k), abuse: s.is_attacker ? .9 : s.is_abuser || s.is_threat ? .7 : 0,
      net: s.is_cloud_provider ? 'hosting' : { isp: 'residential', hosting: 'hosting', cdn: 'hosting', business: 'business', government: 'business', education: 'education' }[j.connection?.type], cc: l.country?.code,
      info: { asn: j.connection?.asn && 'AS' + j.connection.asn, org: j.connection?.organization, place: [l.country?.name, l.region?.name, l.city] } };
  } },
  { id: 'ipdata', group: 'risk', name: 'ipdata', key: 'IPDATA_KEY', ttl: 24, async run({ ip, key }) {
    const j = await get(`https://api.ipdata.co/${ip}?api-key=${encodeURIComponent(key)}`, { keyed: true });
    const t = j.threat, base = { cc: j.country_code, net: { hosting: 'hosting', cdn: 'hosting', business: 'business', edu: 'education', isp: undefined }[j.asn?.type],
      info: { asn: j.asn?.asn, org: j.asn?.name, place: [j.country_name, j.region, j.city] } };
    if (!t || t.is_tor === undefined) return { say: '只有归属地，当前套餐不含风险数据', ...base };
    const k = t.is_tor ? 'tor' : t.is_proxy ? 'proxy' : t.is_vpn ? 'vpn' : t.is_icloud_relay ? 'relay' : '';
    return { say: yes(t, { is_tor: 'Tor', is_proxy: '代理', is_vpn: 'VPN', is_icloud_relay: '中继', is_known_attacker: '攻击来源', is_known_abuser: '滥用来源', is_datacenter: '机房' }) || '没有发现异常',
      ...anon(k), abuse: t.is_known_attacker ? .9 : t.is_known_abuser ? .7 : 0, ...base, net: t.is_datacenter ? 'hosting' : base.net };
  } },
  { id: 'abuseipdb', group: 'risk', name: 'AbuseIPDB', key: 'ABUSEIPDB_KEY', ttl: 6, async run({ ip, key }) {
    const { data: d } = await get(`https://api.abuseipdb.com/api/v2/check?ipAddress=${encodeURIComponent(ip)}&maxAgeInDays=90`, { keyed: true, headers: { Key: key } });
    if (!d) throw new Say('没有返回结果');
    const u = d.usageType || '';
    return { say: `滥用分 ${d.abuseConfidenceScore}，90 天内被 ${d.numDistinctUsers} 人举报 ${d.totalReports} 次`, abuse: pct(d.abuseConfidenceScore), ...(d.isTor ? anon('tor') : {}),
      net: /Data Center|Content Delivery/.test(u) ? 'hosting' : /Mobile/.test(u) ? 'mobile' : /Fixed Line/.test(u) ? 'residential' : /University|School|Library/.test(u) ? 'education' : /Commercial|Organization|Government|Military/.test(u) ? 'business' : undefined,
      cc: d.countryCode, info: { org: d.isp, host: d.hostnames?.[0] } };
  } },
  // isc.sans.edu 的单 IP 接口不允许从 Cloudflare 访问，所以只用它公开下载的攻击榜
  { id: 'dshield', group: 'list', name: 'SANS DShield', v4only: true, async run({ ip, env }) {
    const l = await list(env, 'dshield'), n = num(ip);
    const top = l.b.toString('latin1').split('\n').some(r => { const [a, , m] = r.split('\t'); return m && /^\d/.test(a) && inNet(n, `${a}/${m}`); });
    return { say: (top ? '所在网段在近三天攻击榜前 20' : '所在网段不在攻击榜') + l.old, list: top ? .8 : 0 };
  } },
  { id: 'ipsum', group: 'list', name: 'IPsum', v4only: true, async run({ ip, env }) {
    const l = await list(env, 'ipsum'), e = find(l.b, ip, '\t');
    const level = e < 0 ? 0 : parseInt(l.b.subarray(e + 1, e + 5).toString(), 10) || 1;
    return { say: (level ? `出现在 ${level} 份公开黑名单里` : '没有同时出现在 2 份以上的公开黑名单里') + l.old, level, list: [0, .2, .4, .6, .75, .85][level] ?? 1 };
  } },
  { id: 'cins', group: 'list', name: 'CINS Army', v4only: true, async run({ ip, env }) {
    const l = await list(env, 'cins'), hit = find(l.b, ip) >= 0;
    return { say: (hit ? '在恶意 IP 名单里' : '不在名单里') + l.old, list: hit ? .7 : 0 };
  } },
  { id: 'et', group: 'list', name: 'Emerging Threats', v4only: true, async run({ ip, env }) {
    const l = await list(env, 'et'), n = num(ip);
    let hit = find(l.b, ip) >= 0 ? ip : '';
    if (!hit) for (const m of l.b.toString('latin1').matchAll(/^\d[\d.]+\/\d+/gm)) if (inNet(n, m[0])) { hit = m[0]; break; }
    return { say: (hit ? `命中 ${hit}` : '不在名单里') + l.old, list: hit ? .8 : 0 };
  } },
  { id: 'feodo', group: 'list', name: 'Feodo Tracker', v4only: true, async run({ ip, env }) {
    const l = await list(env, 'feodo'), d = JSON.parse(l.b.toString()).find(x => x.ip_address === ip), on = d?.status === 'online';
    return { say: (d ? `${d.malware} 僵尸网络控制端，${on ? '仍在线' : '已离线'}` : '不在名单里') + l.old, online: on, list: d ? on ? 1 : .6 : 0 };
  } },
  { id: 'urlhaus', group: 'list', name: 'URLhaus', key: 'ABUSECH_KEY', ttl: 6, async run({ ip, key }) {
    const j = await get('https://urlhaus-api.abuse.ch/v1/host/', { method: 'POST', body: new URLSearchParams({ host: ip }), keyed: true, headers: { 'Auth-Key': key } });
    if (j.query_status === 'no_results') return { say: '没有恶意网址记录', list: 0 };
    if (j.query_status !== 'ok') throw new Say('没有返回结果');
    const on = (j.urls || []).filter(u => u.url_status === 'online').length;
    return { say: `有 ${j.url_count} 个恶意网址，${on ? `${on} 个仍在线` : '都已下线'}`, online: on > 0, list: on ? 1 : .3 };
  } },
  { id: 'tor', group: 'list', name: 'Tor Project', v4only: true, async run({ ip, env }) {
    const l = await list(env, 'tor'), hit = find(l.b, ip) >= 0;
    return { say: (hit ? 'Tor 出口节点' : '不是 Tor 出口') + l.old, list: hit ? .8 : 0, ...(hit ? anon('tor') : {}) };
  } },
  { id: 'rpki', group: 'route', name: 'RPKI', ttl: 6, async run(c) {
    const { as, prefix } = await route(c); if (!as || !prefix) return { say: '这个地址没有在互联网上广播' };
    const { data: d } = await get(`${RIPE}rpki-validation/data.json?${APP}${as}&prefix=${encodeURIComponent(prefix)}`);
    const t = d?.status || '', rpki = t === 'valid' ? 'valid' : t.startsWith('invalid') ? 'invalid' : 'unknown';
    return { say: { valid: '签名有效', invalid: '签名不符', unknown: '没有签名' }[rpki], rpki };
  } },
  { id: 'ripestat', group: 'route', name: 'RIPEstat', ttl: 6, async run(c) {
    const { as, prefix } = await route(c); if (!as || !prefix) return { say: '这个地址没有在互联网上广播', seen: 0 };
    const { data: d } = await get(`${RIPE}routing-status/data.json?${APP}${encodeURIComponent(prefix)}`);
    const v = d?.visibility?.[c.v === 4 ? 'v4' : 'v6'], seen = v?.total_ris_peers ? v.ris_peers_seeing / v.total_ris_peers : undefined;
    return { say: seen === undefined ? `由 AS${as} 广播` : seen > .95 ? '全网可见' : `${Math.round(seen * 100)}% 的观测点可见`, seen, info: { asn: 'AS' + as, prefix } };
  } },
  // 五大注册局每天公布的分配表，经 RIPEstat 查询
  { id: 'rir', group: 'route', name: 'RIR', ttl: 24, async run({ ip }) {
    const q = x => get(`${RIPE}${x}/data.json?${APP}${encodeURIComponent(ip)}`).then(j => j.data), [c, w] = await Promise.all([q('rir-stats-country'), q('rir').catch(() => null)]);
    const l = c?.located_resources?.[0], reg = /^[A-Z]{2}$/.test(l?.location) && l.location !== 'EU' ? l.location : undefined;
    if (!l) return { say: '没有查到分配记录' };
    return { say: `${w?.rirs?.[0]?.rir || '注册局'}${reg ? `，登记国家 ${reg}` : ''}`, reg };
  } },
  { id: 'radar', group: 'route', name: 'Cloudflare Radar', key: 'RADAR_TOKEN', ttl: 24, async run({ ip, key }) {
    const h = { keyed: true, headers: { Authorization: 'Bearer ' + key } }, R = 'https://api.cloudflare.com/client/v4/radar/';
    const a = (await get(`${R}entities/asns/ip?ip=${encodeURIComponent(ip)}`, h)).result?.asn; if (!a) throw new Say('没有返回结果');
    const bot = +(await get(`${R}http/summary/bot_class?asn=${a.asn}&dateRange=7d`, h).catch(() => null))?.result?.summary_0?.bot;
    return { say: `${a.name || 'AS' + a.asn}${bot >= 0 ? `，整个网络近 7 天有 ${Math.round(bot)}% 是机器人流量` : ''}`, net: /HOSTING/.test(a.category || '') ? 'hosting' : undefined };
  } },
  { id: 'ip2location', group: 'geo', name: 'IP2Location', key: 'IP2LOCATION_KEY', keyless: true, ttl: 6, async run(c) {
    const j = await ip2l(c);
    return { say: words(j.country_name?.replace(' of America', ''), j.region_name, j.city_name), cc: j.country_code, info: { asn: j.asn && 'AS' + j.asn, org: j.as, place: [j.country_name, j.region_name, j.city_name] } };
  } },
  { id: 'maxmind', group: 'geo', name: 'MaxMind GeoLite2', key: 'MAXMIND_KEY', ttl: 24, async run({ ip, key }) {
    const j = await get(`https://geolite.info/geoip/v2.1/city/${encodeURIComponent(ip)}`, { keyed: true, headers: { Authorization: 'Basic ' + btoa(key) } });
    const n = x => x?.names?.['zh-CN'] || x?.names?.en, place = region([n(j.country), n(j.subdivisions?.[0]), n(j.city)]);
    return { say: words(...place), cc: j.country?.iso_code, info: { zh: place, asn: j.traits?.autonomous_system_number && 'AS' + j.traits.autonomous_system_number, org: j.traits?.autonomous_system_organization } };
  } },
  { id: 'dbip', group: 'geo', name: 'DB-IP', async run(c) { const cc = await country(c, 'dbip'); return { say: cc ? words(cc, zhName(cc)) : '没有收录', cc }; } },
  { id: 'iplocdb', group: 'geo', name: 'ip-location-db', async run(c) { const reg = await country(c, 'cc'); return { say: reg ? `登记国家 ${reg}` : '没有收录', reg }; } },
  { id: 'ipinfo', group: 'geo', name: 'IPinfo', key: 'IPINFO_TOKEN', keyless: true, ttl: 24, async run({ ip, key }) {
    const j = await get(key ? `https://api.ipinfo.io/lite/${encodeURIComponent(ip)}` : `https://ipinfo.io/${encodeURIComponent(ip)}/json`, key ? { keyed: true, headers: { Authorization: 'Bearer ' + key } } : {});
    const cc = j.country_code || j.country, [as, ...org] = (j.org || '').split(' ');
    return { say: key ? words(j.country, j.as_name) : words(cc, j.region, j.city), cc: /^[A-Z]{2}$/.test(cc) ? cc : undefined, info: { place: /^[A-Z]{2}$/.test(cc) ? [zhName(cc), j.region, j.city] : [], asn: j.asn || as, org: j.as_name || org.join(' '), host: j.hostname } };
  } },
  { id: 'ipwhois', group: 'geo', name: 'ipwho.is', ttl: 24, async run({ ip }) {
    const j = await get(`https://ipwho.is/${encodeURIComponent(ip)}`); if (!j.success) throw new Say(/limit/i.test(j.message || '') ? '共用的免费额度用完了' : '没有返回结果');
    return { say: words(j.country, j.region, j.city), cc: j.country_code, net: NET[j.connection?.type], info: { asn: j.connection?.asn && 'AS' + j.connection.asn, org: j.connection?.isp } };
  } },
  // 免费版只有 http；发出去的只有要查的 IP
  { id: 'ipapi', group: 'risk', name: 'IP-API', ttl: 12, async run({ ip }) {
    const j = await get(`http://ip-api.com/json/${encodeURIComponent(ip)}?lang=zh-CN&fields=status,message,country,countryCode,regionName,city,isp,as,reverse,mobile,proxy,hosting`);
    if (j.status !== 'success') throw new Say('没有返回结果');
    const zh = region([j.country, j.regionName, j.city]);
    return { say: yes(j, { proxy: '代理或 VPN', hosting: '机房', mobile: '移动网络' }) || '没有发现异常', ...anon(j.proxy ? 'any' : ''), net: j.hosting ? 'hosting' : j.mobile ? 'mobile' : undefined, cc: j.countryCode,
      info: { zh, asn: j.as?.split(' ')[0], org: j.isp, host: j.reverse } };
  } },
  { id: 'ipguide', group: 'geo', name: 'ip.guide', ttl: 24, async run({ ip }) {
    const j = await get(`https://ip.guide/${encodeURIComponent(ip)}`), a = j.network?.autonomous_system, l = j.location || {};
    return { say: words(l.country, l.city), cc: ccOf(l.country, 'en'), info: { asn: a?.asn && 'AS' + a.asn, org: a?.organization, prefix: j.network?.cidr } };
  } },
  { id: 'ipapiis', group: 'risk', name: 'ipapi.is', key: 'IPAPIIS_KEY', keyless: true, ttl: 24, async run({ ip, key }) {
    const j = await get(`https://api.ipapi.is/?q=${encodeURIComponent(ip)}`, key ? { keyed: true, headers: { Authorization: 'Bearer ' + key } } : {});
    const l = j.location || {}, base = { cc: l.country_code || ccOf(j.country, 'en'), info: { host: j.hostname } };
    if (j.is_vpn === undefined) return { say: '没填 key，只给归属地：' + words(j.country, j.region, j.city), need: true, ...base };
    return { say: yes(j, { is_tor: 'Tor', is_proxy: '代理', is_vpn: 'VPN', is_datacenter: '机房', is_abuser: '有滥用记录' }) || '没有发现异常',
      ...anon(j.is_tor ? 'tor' : j.is_proxy ? 'proxy' : j.is_vpn ? 'vpn' : ''), abuse: j.is_abuser ? .6 : 0, net: j.is_datacenter ? 'hosting' : j.is_mobile ? 'mobile' : NET[j.company?.type], ...base };
  } },
  { id: 'scamalytics', scarce: true, group: 'risk', name: 'Scamalytics', key: 'SCAMALYTICS_KEY', ttl: 24, async run({ ip, key }) {
    const [user, k] = key.split(':'); if (!k) throw new Say('key 要填成「用户名:key」');
    const j = await get(`https://api11.scamalytics.com/v3/${encodeURIComponent(user)}/?key=${encodeURIComponent(k)}&ip=${encodeURIComponent(ip)}`, { keyed: true });
    const d = j.scamalytics || j, n = +(d.scamalytics_score ?? NaN), p = d.scamalytics_proxy || {};
    if (Number.isNaN(n)) throw new Say(/limit|credit/i.test(JSON.stringify(d.error || d.status || '')) ? '查询额度用完了' : '没有返回分数');
    return { say: `欺诈分 ${n}${p.is_vpn ? '，VPN' : ''}${p.is_datacenter ? '，机房' : ''}`, ...anon(p.is_vpn ? 'vpn' : p.is_apple_icloud_private_relay ? 'relay' : ''), abuse: pct((n - 20) / .8), net: p.is_datacenter ? 'hosting' : undefined };
  } },
  { id: 'spamhaus', group: 'list', name: 'Spamhaus', async run(c) {
    const { ip, v, env } = c, [l, a, as] = await Promise.all([list(env, v === 4 ? 'drop4' : 'drop6'), list(env, 'asndrop'), route(c).then(x => x.as, () => null)]);
    const n = v === 4 ? num(ip) : big(ip); let hit = '';
    for (const m of l.b.toString('latin1').matchAll(/"cidr":"([^"]+)"/g)) if (v === 4 ? inNet(n, m[1]) : inNet6(n, m[1])) { hit = m[1]; break; }
    const bad = !!as && a.b.includes(`{"asn":${+as},`);
    return { say: (hit ? `${hit} 在 DROP 名单里，是犯罪团伙控制的网段` : bad ? `AS${as} 在 ASN-DROP 名单里` : '网段和运营商都不在 DROP 名单里') + l.old, drop: !!hit, list: hit ? 1 : bad ? .8 : 0 };
  } },
  { id: 'dnsbl', group: 'list', name: 'DNSBL', v4only: true, ttl: 6, async run({ ip }) {
    const q = ip.split('.').reverse().join('.'), hit = []; let ok = 0;
    await Promise.all(Object.entries(DNSBL).map(async ([zone, name]) => {
      const j = await get(`https://cloudflare-dns.com/dns-query?type=A&name=${q}.${zone}`, { headers: { Accept: 'application/dns-json' } }).catch(() => null);
      const a = (j?.Answer || []).filter(x => x.type === 1).map(x => x.data);
      // 127.255.x.x 是「拒绝回答」，不是命中
      if (!j || ![0, 3].includes(j.Status) || a.some(x => !x.startsWith('127.0.'))) return;
      ok++; if (a.length) hit.push(name);
    }));
    if (ok < 3) throw new Say('大部分列表没有回应');
    return { say: hit.length ? `${ok} 个列表里命中 ${hit.length} 个：${hit.join('、')}` : `${ok} 个列表都没有它`, list: 1 - .65 ** hit.length };
  } },
  { id: 'bilibili', group: 'geo', name: 'Bilibili', ttl: 24, async run({ ip }) {
    const { data: d } = await get(`https://api.live.bilibili.com/ip_service/v1/ip_service/get_ip_addr?ip=${encodeURIComponent(ip)}`).catch(e => { throw e.message?.includes('412') ? new Say('B 站不允许从 Cloudflare 查询') : e; });
    if (!d?.country) throw new Say('没有返回结果');
    const zh = region([d.country, d.province !== d.country && d.province, d.city]), cc = ccOf(zh[0], 'zh-CN');
    return { say: words(...zh), cc, info: cc ? { zh } : {} };
  } },
  { id: 'ip2region', group: 'geo', name: 'ip2region', v4only: true, async run({ ip, env }) {
    const r = await env.ASSETS.fetch(`https://assets.local/geo/${ip.split('.')[0]}.bin`);
    if (!r.ok) throw new Say('归属地文件读取失败');
    const a = await r.arrayBuffer(), c = new DataView(a).getUint32(0, true), n = num(ip);
    const s = new Uint32Array(a, 4, c), x = new Uint16Array(a, 4 + c * 4, c);
    let lo = 0, hi = c - 1; while (lo < hi) { const m = (lo + hi + 1) >> 1; if (s[m] <= n) lo = m; else hi = m - 1; }
    const [g, p, t, isp, cc] = new TextDecoder().decode(new Uint8Array(a, 4 + c * 6)).split('\n')[x[lo]].split('|');
    const zh = region([g, p, t]);
    return { say: words(...zh), cc: ccOf(zh[0], 'zh-CN') || (/^[A-Z]{2}$/.test(cc) ? cc : undefined), info: { zh, isp } };
  } },
];
export { Say };
