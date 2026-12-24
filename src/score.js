// 评分：满分 100，五项依次扣分，最后按「封顶」规则收口。纯函数，不联网。
export const MAX = { anon: 35, abuse: 25, lists: 20, net: 10, route: 10 };
export const GRADES = [[90, '纯净'], [75, '良好'], [50, '一般'], [25, '较差'], [0, '高危']];
export const grade = s => GRADES.find(([m]) => s >= m)[1];

// 一半看最严重的那一家，一半看各家平均：单家误报扣得轻，多家一致才重扣
const blend = v => v.length ? (Math.max(...v) + v.reduce((a, b) => a + b, 0) / v.length) / 2 : 0;
const NET = { residential: ['家庭宽带', 0], mobile: ['移动网络', 0], education: ['教育网', 3], business: ['企业网络', 3], hosting: ['机房', 10] };
const none = l => l.length > 1 ? `${l.length} 家都` : `${l[0].name} `;
const names = l => l.map(s => s.name).join('、');

export function score(results) {
  const ok = results.filter(r => r.state === 'ok');
  const has = k => ok.filter(r => r[k] !== undefined && r[k] !== null);
  const steps = [];

  // 1 匿名：anon 是 0–1 的程度；只会「报有」的源（Tor 名单等）没命中时不参与平均
  const anon = has('anon'), hot = anon.filter(r => r.anon >= .4);
  const kind = k => anon.filter(r => r.kind === k);
  const tor = kind('tor'), proxy = kind('proxy'), vpn = [...kind('vpn'), ...kind('relay')], any = kind('any');
  steps.push({ id: 'anon', name: '匿名代理', max: MAX.anon, cut: MAX.anon * blend(anon.map(r => r.anon)),
    why: !anon.length ? '没有可用数据' : !hot.length ? `${none(anon)}没发现代理或 VPN`
      : [tor.length && `Tor：${names(tor)}`, proxy.length && `代理：${names(proxy)}`, vpn.length && `VPN 或中继：${names(vpn)}`, any.length && `代理或 VPN：${names(any)}`].filter(Boolean).join('；') });

  // 2 滥用记录
  const abuse = has('abuse'), bad = abuse.filter(r => r.abuse >= .2);
  steps.push({ id: 'abuse', name: '滥用记录', max: MAX.abuse, cut: MAX.abuse * blend(abuse.map(r => r.abuse)),
    why: !abuse.length ? '没有可用数据' : bad.length ? `${names(bad)} 有不良记录` : `${none(abuse)}没有明显的不良记录` });

  // 3 黑名单：彼此独立累加，命中越多越接近扣满
  const lists = has('list'), hit = lists.filter(r => r.list > 0);
  steps.push({ id: 'lists', name: '黑名单', max: MAX.lists, cut: MAX.lists * (1 - hit.reduce((p, r) => p * (1 - r.list), 1)),
    why: !lists.length ? '名单只收 IPv4，没法查' : hit.length ? `命中 ${names(hit)}` : lists.length > 1 ? `${lists.length} 份名单都没有它` : `${names(lists)} 的名单里没有它` });

  // 4 网络类型：多数票，平票取更差的
  const votes = {};
  for (const r of has('net')) votes[r.net] = (votes[r.net] || 0) + 1;
  const net = Object.keys(votes).sort((a, b) => votes[b] - votes[a] || NET[b][1] - NET[a][1])[0];
  steps.push({ id: 'net', name: '网络类型', max: MAX.net, cut: net ? NET[net][1] : 2, why: net ? NET[net][0] : '判断不出类型' });

  // 5 路由与归属：原生 IP = 登记国家和实际位置一致
  const rpki = ok.find(r => r.rpki)?.rpki, seen = ok.find(r => r.seen !== undefined)?.seen;
  const cc = {}; for (const r of has('cc')) (cc[r.cc] ||= []).push(r);
  const rank = Object.entries(cc).sort((a, b) => b[1].length - a[1].length), all = has('cc').length, top = rank[0]?.[0];
  const split = all >= 3 && rank[0][1].length / all < .75;
  const reg = ok.find(r => r.id === 'rir' && r.reg)?.reg || ok.find(r => r.reg)?.reg;
  const native = reg && top && !split ? reg === top : null;
  steps.push({ id: 'route', name: '路由归属', max: MAX.route, cut: ({ invalid: 3, unknown: 1 }[rpki] || 0) + (split ? 2 : 0) + (native === false ? 3 : 0) + (seen < .5 ? 2 : 0),
    why: [native ? '原生 IP' : native === false ? `广播 IP，登记在 ${reg}，实际在 ${top}` : '',
      { valid: '路由签名有效', invalid: '路由签名不符', unknown: '路由没有签名' }[rpki] || '路由签名未查到',
      seen < .5 ? '多数观测点看不到这条路由' : '',
      split ? `各家对国家的判断不一致（${rank.map(([k, v]) => `${k} ${v.length} 家`).join('，')}）` : ''].filter(Boolean).join('；') });

  const raw = Math.max(0, 100 - steps.reduce((a, s) => a + s.cut, 0));

  // 封顶：有硬伤时，别项再干净也不能高分
  const by = id => ok.find(r => r.id === id) || {};
  const caps = [];
  const cap = (n, why) => caps.push({ n, why });
  if (by('tor').list || tor.length >= 2) cap(10, 'Tor 出口');
  if (by('feodo').online) cap(10, '正在运行的僵尸网络控制端');
  if (proxy.length >= 2) cap(35, '至少两家认定是代理');
  if (by('urlhaus').online) cap(40, '正在传播恶意软件');
  if (by('abuseipdb').abuse >= .75) cap(40, 'AbuseIPDB 滥用分达到 75');
  if (by('ipsum').level >= 5) cap(40, `出现在 ${by('ipsum').level} 份黑名单里`);
  if (hot.length >= 2) cap(50, '至少两家认定是匿名网络');
  if (net === 'hosting') cap(70, '机房 IP');
  if (hot.length === 1) cap(74, '有一家认定是匿名网络');
  if (by('spamhaus').drop) cap(20, '所在网段在 Spamhaus DROP 名单里');
  if (by('feodo').list) cap(40, '当过僵尸网络控制端');
  if (hit.length >= 3) cap(50, `命中 ${hit.length} 份黑名单`);

  // 可信度：看有几家能判断匿名、几家有滥用数据；三家核心信誉库都缺时只能算低，也不给高分
  const core = ['abuseipdb', 'ipqs', 'scamalytics'].some(x => by(x).abuse !== undefined), n = Math.min(anon.length, abuse.length);
  const confidence = !core || !lists.length || n < 2 ? '低' : n >= 4 ? '高' : '中';
  if (!core) cap(85, 'AbuseIPDB、IPQS、Scamalytics 都没有数据');
  const c = caps.sort((a, b) => a.n - b.n)[0];
  const limited = c && raw > c.n ? c : null;

  // 匿名和滥用是核心，任一项完全没数据就不给分；名单只有 IPv4 版，查 IPv6 时允许缺。
  // 例外：已经有硬伤（封顶 50 或更低），坏消息足够下结论，照样给分
  const v6 = results.some(x => x.v6);
  const enough = c?.n <= 50 || anon.length > 0 && abuse.length > 0 && (v6 || lists.length >= 3);
  return {
    enough, score: enough ? Math.round(limited ? limited.n : raw) : null,
    grade: enough ? grade(Math.round(limited ? limited.n : raw)) : '数据不足',
    raw: Math.round(raw), cap: limited, cc: top, native, net: net ? NET[net][0] : '',
    confidence, used: ok.length, total: results.length,
    steps: steps.map(s => ({ ...s, cut: Math.round(s.cut * 10) / 10 })),
  };
}
