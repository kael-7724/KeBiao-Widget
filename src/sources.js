import { num, inNet } from './ip.js';
const UA = 'ipcheck/1.0 (+https://kkpcenluv.fun; kael@kkpcenluv.fun)';
const pct = n => Math.max(0, Math.min(1, n / 100));
class Say extends Error {}                       // 可以直接给人看的错误
async function get(url, init = {}) {
  const r = await fetch(url, { ...init, headers: { 'User-Agent': UA, Accept: 'application/json', ...init.headers }, signal: AbortSignal.timeout(9000) });
  if (r.status === 429) throw new Say('今天的查询额度用完了');
  if (r.status === 401 || r.status === 403) throw new Say(init.keyed ? 'key 无效或没有权限' : '对方拒绝了请求');
  if (r.status === 402) throw new Say('套餐额度用完了');
  if (!r.ok) throw new Say(`对方返回 ${r.status}`);
  const t = await r.text();
  try { return JSON.parse(t); } catch { console.error('not json', new URL(url).hostname, r.status, r.headers.get('content-type'), t.slice(0, 300)); throw new Say('对方返回的内容看不懂'); }
}
const yes = (o, m) => Object.entries(m).filter(([k]) => o?.[k]).map(([, v]) => v).join('、');

/* ---------- 定时下载的名单，存在 KV ---------- */
export const LISTS = {
  ipsum: { url: 'https://raw.githubusercontent.com/stamparm/ipsum/master/ipsum.txt', min: 2e5, must: 'IPsum' },
  tor: { url: 'https://check.torproject.org/torbulkexitlist', min: 2000 },
  feodo: { url: 'https://feodotracker.abuse.ch/downloads/ipblocklist.json', min: 2, must: '[' },
  cins: { url: 'https://cinsscore.com/list/ci-badguys.txt', min: 2e4 },
  et: { url: 'https://rules.emergingthreats.net/fwrules/emerging-Block-IPs.txt', min: 5000, must: 'Emerging Threats' },
  dshield: { url: 'https://feeds.dshield.org/block.txt', min: 500, must: 'DShield' },
};
export async function refresh(env, id) {
  const l = LISTS[id];
  const r = await fetch(l.url, { headers: { 'User-Agent': UA }, signal: AbortSignal.timeout(25000) });
  if (!r.ok) throw new Say(`名单下载失败（${r.status}）`);
  const body = await r.arrayBuffer(), b = Buffer.from(body);
  // 下载到错误页或半截文件时，保留上一份
  if (b.length < l.min || (l.must ? !b.subarray(0, 4000).includes(l.must) : !/^\s*\d+\.\d+\.\d+\.\d+/.test(b.subarray(0, 40).toString()))) throw new Say('名单内容不对');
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

/* ---------- 16 个来源 ----------
   run 返回：say 说明；anon 匿名程度 0–1 与 kind；abuse 滥用程度 0–1；list 名单权重 0–1；net 类型；cc 国家；info 基本资料 */
const KIND = { tor: 1, proxy: 1, vpn: .8, relay: .5 };
const anon = (kind, conf = 1) => kind ? { kind, anon: KIND[kind] * conf } : { anon: 0 };

export const SOURCES = [
  { id: 'proxycheck', name: 'ProxyCheck.io', key: 'PROXYCHECK_KEY', keyless: true, ttl: 6, async run({ ip, key }) {
    const j = await get(`https://proxycheck.io/v3/${ip}${key ? `?key=${encodeURIComponent(key)}` : ''}`, { keyed: !!key });
    const d = j[ip] || Object.entries(j).find(([k, v]) => /[.:]/.test(k) && v?.detections)?.[1];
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
  { id: 'ip2proxy', name: 'IP2Proxy', key: 'IP2LOCATION_KEY', keyless: true, ttl: 6, async run({ ip, key }) {
    const j = await get(`https://api.ip2location.io/?ip=${ip}${key ? `&key=${encodeURIComponent(key)}` : ''}`, { keyed: !!key });
    if (j.is_proxy === undefined) throw new Say('没有返回代理信息');
    const p = j.proxy, dc = p?.is_data_center;
    // 只标了「机房」的不算匿名
    const k = p ? (p.is_tor ? 'tor' : p.is_public_proxy || p.is_web_proxy || p.is_residential_proxy ? 'proxy' : p.is_vpn ? 'vpn' : p.is_consumer_privacy_network ? 'relay' : j.is_proxy && !dc ? 'proxy' : '') : j.is_proxy ? 'proxy' : '';
    return { say: k ? { tor: 'Tor', proxy: '认定是代理', vpn: 'VPN', relay: '隐私中继' }[k] : '不是代理', ...anon(k), net: dc ? 'hosting' : undefined, cc: j.country_code,
      info: { asn: j.asn && 'AS' + j.asn, org: j.as, place: [j.country_name, j.region_name, j.city_name] } };
  } },
  { id: 'ipqs', name: 'IPQualityScore', key: 'IPQS_KEY', ttl: 24, async run({ ip, key }) {
    const j = await get(`https://www.ipqualityscore.com/api/json/ip/${encodeURIComponent(key)}/${ip}?strictness=0&allow_public_access_points=true`, { keyed: true });
    if (!j.success) throw new Say(/key/i.test(j.message) ? 'key 无效' : /exceed|quota|limit|credit/i.test(j.message) ? '查询额度用完了' : '没有返回结果');
    const k = j.tor ? 'tor' : j.vpn ? 'vpn' : j.proxy ? 'proxy' : '';
    const net = { Residential: 'residential', Mobile: 'mobile', Corporate: 'business', Education: 'education', 'Data Center': 'hosting' }[j.connection_type] || (j.mobile ? 'mobile' : undefined);
    return { say: `欺诈分 ${j.fraud_score}${k ? '，' + { tor: 'Tor', vpn: 'VPN', proxy: '代理' }[k] : ''}${j.recent_abuse ? '，近期有滥用' : ''}`,
      ...anon(k), abuse: Math.max(j.recent_abuse ? .6 : 0, pct((j.fraud_score - 25) / .75)), net, cc: j.country_code,
      info: { asn: j.ASN && 'AS' + j.ASN, org: j.ISP, host: j.host !== ip ? j.host : '', place: [j.country_code, j.region, j.city] } };
  } },
  { id: 'spur', name: 'Spur', key: 'SPUR_TOKEN', ttl: 24, async run({ ip, key }) {
    const j = await get(`https://api.spur.us/v2/context/${ip}`, { keyed: true, headers: { Token: key } });
    const t = j.tunnels || [], px = j.client?.proxies || [], type = t.map(x => x.type);
    const k = type.includes('TOR') ? 'tor' : px.length || type.includes('PROXY') || (j.risks || []).includes('CALLBACK_PROXY') ? 'proxy' : t.length ? 'vpn' : '';
    return { say: [...t.map(x => `${x.type || '隧道'} ${x.operator || ''}`.trim()), ...px].slice(0, 4).join('、') || '没有发现隧道或代理', ...anon(k),
      net: { DATACENTER: 'hosting', MOBILE: 'mobile', RESIDENTIAL: 'residential', BUSINESS: 'business' }[j.infrastructure], cc: j.location?.country,
      info: { asn: j.as?.number && 'AS' + j.as.number, org: j.as?.organization } };
  } },
  { id: 'ipregistry', name: 'ipregistry', key: 'IPREGISTRY_KEY', ttl: 24, async run({ ip, key }) {
    const j = await get(`https://api.ipregistry.co/${ip}`, { keyed: true, headers: { Authorization: 'ApiKey ' + key } });
    const s = j.security; if (!s) throw new Say('没有返回安全信息');
    const k = s.is_tor || s.is_tor_exit ? 'tor' : s.is_proxy ? 'proxy' : s.is_vpn ? 'vpn' : s.is_relay ? 'relay' : '';
    const l = j.location || {};
    return { say: yes(s, { is_tor: 'Tor', is_proxy: '代理', is_vpn: 'VPN', is_relay: '中继', is_attacker: '攻击来源', is_abuser: '滥用来源', is_cloud_provider: '机房' }) || '没有发现异常',
      ...anon(k), abuse: s.is_attacker ? .9 : s.is_abuser || s.is_threat ? .7 : 0,
      net: s.is_cloud_provider ? 'hosting' : { isp: 'residential', hosting: 'hosting', cdn: 'hosting', business: 'business', government: 'business', education: 'education' }[j.connection?.type], cc: l.country?.code,
      info: { asn: j.connection?.asn && 'AS' + j.connection.asn, org: j.connection?.organization, place: [l.country?.name, l.region?.name, l.city] } };
  } },
  { id: 'ipdata', name: 'ipdata', key: 'IPDATA_KEY', ttl: 24, async run({ ip, key }) {
    const j = await get(`https://api.ipdata.co/${ip}?api-key=${encodeURIComponent(key)}`, { keyed: true });
    const t = j.threat, base = { cc: j.country_code, net: { hosting: 'hosting', cdn: 'hosting', business: 'business', edu: 'education', isp: undefined }[j.asn?.type],
      info: { asn: j.asn?.asn, org: j.asn?.name, place: [j.country_name, j.region, j.city] } };
    if (!t || t.is_tor === undefined) return { say: '只有归属地，当前套餐不含风险数据', ...base };
    const k = t.is_tor ? 'tor' : t.is_proxy ? 'proxy' : t.is_vpn ? 'vpn' : t.is_icloud_relay ? 'relay' : '';
    return { say: yes(t, { is_tor: 'Tor', is_proxy: '代理', is_vpn: 'VPN', is_icloud_relay: '中继', is_known_attacker: '攻击来源', is_known_abuser: '滥用来源', is_datacenter: '机房' }) || '没有发现异常',
      ...anon(k), abuse: t.is_known_attacker ? .9 : t.is_known_abuser ? .7 : 0, ...base, net: t.is_datacenter ? 'hosting' : base.net };
  } },
  { id: 'abuseipdb', name: 'AbuseIPDB', key: 'ABUSEIPDB_KEY', ttl: 6, async run({ ip, key }) {
    const { data: d } = await get(`https://api.abuseipdb.com/api/v2/check?ipAddress=${encodeURIComponent(ip)}&maxAgeInDays=90`, { keyed: true, headers: { Key: key } });
    if (!d) throw new Say('没有返回结果');
    const u = d.usageType || '';
    return { say: `滥用分 ${d.abuseConfidenceScore}，90 天内被 ${d.numDistinctUsers} 人举报 ${d.totalReports} 次`, abuse: pct(d.abuseConfidenceScore), ...(d.isTor ? anon('tor') : {}),
      net: /Data Center|Content Delivery/.test(u) ? 'hosting' : /Mobile/.test(u) ? 'mobile' : /Fixed Line/.test(u) ? 'residential' : /University|School|Library/.test(u) ? 'education' : /Commercial|Organization|Government|Military/.test(u) ? 'business' : undefined,
      cc: d.countryCode, info: { org: d.isp, host: d.hostnames?.[0] } };
  } },
  { id: 'dshield', name: 'SANS DShield', ttl: 6, async run({ ip, v, env }) {
    // 单个 IP 的接口查不到时，至少还有网段攻击榜
    const [j, l] = await Promise.all([get(`https://isc.sans.edu/api/ip/${ip}?json`).catch(e => { if (v === 6) throw e; return null; }), v === 4 ? list(env, 'dshield') : null]);
    const d = j?.ip || {}, targets = +d.attacks || 0, fresh = d.maxdate && Date.now() - Date.parse(d.maxdate) < 30 * 864e5;
    const n = v === 4 && num(ip), top = l && l.b.toString('latin1').split('\n').some(r => { const [a, , m] = r.split('\t'); return m && /^\d/.test(a) && inNet(n, `${a}/${m}`); });
    const abuse = targets ? Math.min(1, Math.log10(1 + targets) / 3) * (fresh ? 1 : .4) : 0;
    const rank = top ? '所在网段在攻击榜前 20' : '';
    if (!j) return { say: `${rank || '所在网段不在攻击榜前 20'}，单个 IP 的记录没查到`, list: top ? .8 : 0, partial: true };
    return { say: [targets ? `攻击过 ${targets} 个目标，最近一次 ${d.maxdate}` : '没有攻击记录', rank].filter(Boolean).join('，'), abuse, ...(l ? { list: top ? .8 : 0 } : {}) };
  } },
  { id: 'ipsum', name: 'IPsum', list: true, async run({ ip, env }) {
    const l = await list(env, 'ipsum'), e = find(l.b, ip, '\t');
    const level = e < 0 ? 0 : parseInt(l.b.subarray(e + 1, e + 5).toString(), 10) || 1;
    return { say: (level ? `出现在 ${level} 份公开黑名单里` : '不在名单里') + l.old, level, list: [0, .2, .4, .6, .75, .85][level] ?? 1 };
  } },
  { id: 'cins', name: 'CINS Army', list: true, async run({ ip, env }) {
    const l = await list(env, 'cins'), hit = find(l.b, ip) >= 0;
    return { say: (hit ? '在恶意 IP 名单里' : '不在名单里') + l.old, list: hit ? .7 : 0 };
  } },
  { id: 'et', name: 'Emerging Threats', list: true, async run({ ip, env }) {
    const l = await list(env, 'et'), n = num(ip);
    const hit = l.b.toString('latin1').split('\n').find(r => /^\d/.test(r) && inNet(n, r.trim()));
    return { say: (hit ? `命中 ${hit.trim()}` : '不在名单里') + l.old, list: hit ? .8 : 0 };
  } },
  { id: 'feodo', name: 'Feodo Tracker', list: true, async run({ ip, env }) {
    const l = await list(env, 'feodo'), d = JSON.parse(l.b.toString()).find(x => x.ip_address === ip), on = d?.status === 'online';
    return { say: (d ? `${d.malware} 僵尸网络控制端，${on ? '仍在线' : '已离线'}` : '不在名单里') + l.old, online: on, list: d ? on ? 1 : .6 : 0 };
  } },
  { id: 'urlhaus', name: 'URLhaus', key: 'ABUSECH_KEY', ttl: 6, async run({ ip, key }) {
    const j = await get('https://urlhaus-api.abuse.ch/v1/host/', { method: 'POST', body: new URLSearchParams({ host: ip }), keyed: true, headers: { 'Auth-Key': key } });
    if (j.query_status === 'no_results') return { say: '没有恶意网址记录', list: 0 };
    if (j.query_status !== 'ok') throw new Say('没有返回结果');
    const on = (j.urls || []).filter(u => u.url_status === 'online').length;
    return { say: `有 ${j.url_count} 个恶意网址，${on ? `${on} 个仍在线` : '都已下线'}`, online: on > 0, list: on ? 1 : .3 };
  } },
  { id: 'tor', name: 'Tor Project', list: true, async run({ ip, env }) {
    const l = await list(env, 'tor'), hit = find(l.b, ip) >= 0;
    return { say: (hit ? 'Tor 出口节点' : '不是 Tor 出口') + l.old, list: hit ? .8 : 0, ...(hit ? anon('tor') : {}) };
  } },
  { id: 'rpki', name: 'RPKI', ttl: 6, async run({ ip }) {
    const q = 'sourceapp=kkpcenluv-ipcheck&resource=';
    const { data: n } = await get(`https://stat.ripe.net/data/network-info/data.json?${q}${encodeURIComponent(ip)}`);
    const as = n?.asns?.[0]; if (!as || !n.prefix) return { say: '这个地址没有在互联网上广播', rpki: 'unknown' };
    const { data: d } = await get(`https://stat.ripe.net/data/rpki-validation/data.json?${q}${as}&prefix=${encodeURIComponent(n.prefix)}`);
    const s = d?.status || '', rpki = s === 'valid' ? 'valid' : s.startsWith('invalid') ? 'invalid' : 'unknown';
    return { say: `${n.prefix} 由 AS${as} 广播，${{ valid: '签名有效', invalid: '签名不符', unknown: '没有签名' }[rpki]}`, rpki, info: { asn: 'AS' + as, prefix: n.prefix } };
  } },
  { id: 'ip2region', name: 'ip2region', list: true, async run({ ip, env }) {
    const r = await env.ASSETS.fetch(`https://assets.local/geo/${ip.split('.')[0]}.bin`);
    if (!r.ok) throw new Say('归属地文件读取失败');
    const a = await r.arrayBuffer(), c = new DataView(a).getUint32(0, true), n = num(ip);
    const s = new Uint32Array(a, 4, c), x = new Uint16Array(a, 4 + c * 4, c);
    let lo = 0, hi = c - 1; while (lo < hi) { const m = (lo + hi + 1) >> 1; if (s[m] <= n) lo = m; else hi = m - 1; }
    let [g, p, t, isp, cc] = new TextDecoder().decode(new Uint8Array(a, 4 + c * 6)).split('\n')[x[lo]].split('|');
    // 港澳台：按国际通行的地区码比对，地名直接写地区
    const hmt = { 台湾: 'TW', 香港: 'HK', 澳门: 'MO' }[p?.slice(0, 2)];
    if (g === '中国' && hmt) { g = p.slice(0, 2); p = ''; cc = hmt; }
    return { say: [...new Set([g, p, t, isp])].filter(Boolean).join(' ') || '没有收录', cc: /^[A-Z]{2}$/.test(cc) ? cc : undefined, info: { zh: [g, p, t].filter(Boolean), isp } };
  } },
];
export { Say };
