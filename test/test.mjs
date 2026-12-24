import test from 'node:test'; import assert from 'node:assert/strict';
import { parse, isPrivate, inNet, num } from '../src/ip.js';
import { score } from '../src/score.js';
import { SOURCES } from '../src/sources.js';
test('ip', () => {
  assert.equal(parse('8.8.8.8').ip, '8.8.8.8'); assert.equal(parse(' ::ffff:1.2.3.4 ').ip, '1.2.3.4');
  assert.equal(parse('2606:4700:4700:0::1111').ip, '2606:4700:4700::1111');
  for (const x of ['1.2.3', '1.2.3.256', 'abc', '', 'fe80::1%eth0', '1.1.1.1/24']) assert.equal(parse(x), null, x);
  for (const x of ['10.1.1.1', '192.168.1.1', '172.31.0.1', '100.64.1.1', '224.0.0.1', '255.255.255.255', '::1', 'fd00::1', 'fe80::1']) assert(isPrivate(parse(x)), x);
  for (const x of ['172.32.0.1', '100.128.0.1', '223.5.5.5', '2606:4700::1']) assert(!isPrivate(parse(x)), x);
  assert(inNet(num('117.120.139.9'), '117.120.136.0/22')); assert(!inNet(num('117.120.140.0'), '117.120.136.0/22'));
});
const S = (id, o) => ({ id, name: id, state: 'ok', ...o });
const lists = ['ipsum', 'cins', 'et', 'feodo', 'tor'].map(i => S(i, { list: 0 })), good = S('rpki', { rpki: 'valid' });
const clean = net => [S('proxycheck', { anon: 0, abuse: 0, net, cc: 'US' }), S('ip2proxy', { anon: 0, cc: 'US' }), S('dshield', { abuse: 0 }), S('abuseipdb', { abuse: 0 }), ...lists, good];
test('score', () => {
  assert.equal(score(clean('residential')).score, 100);
  assert.equal(score(clean('hosting')).score, 70);
  const t = score([S('proxycheck', { anon: 1, kind: 'tor', abuse: 1 }), S('dshield', { abuse: 0 }), ...lists.filter(l => l.id != 'tor'), S('tor', { list: .8, anon: 1, kind: 'tor' }), good]);
  assert(t.score <= 10); assert.equal(t.grade, '高危');
  const v1 = score([...clean('residential'), S('x', { anon: .8, kind: 'vpn' })]); assert(v1.score <= 74 && v1.score >= 60, v1.score);
  const v2 = score([...clean('residential'), S('x', { anon: .8, kind: 'vpn' }), S('y', { anon: .8, kind: 'vpn' })]); assert(v2.score <= 50);
  assert.equal(score(clean('residential').filter(x => x.id != 'abuseipdb')).score, 85);
  assert.equal(score(clean('residential').map(x => x.id == 'feodo' ? { ...x, list: .6 } : x)).score, 40);
  const six = score([...clean('residential').filter(x => x.list === undefined), { id: 'ipsum', state: 'skip', v6: true }]); assert.equal(six.score, 100); assert.equal(six.confidence, '低');
  assert.equal(score(lists.map(x => x.id == 'ipsum' ? { ...x, level: 11, list: 1 } : x)).score, 40);
  const no = score(lists); assert.equal(no.score, null); assert.equal(no.grade, '数据不足');
  // 单调：多一条坏消息，分数不会变高
  const base = clean('residential'); let last = 100;
  for (const l of [.2, .5, .9]) { const s = score([...base, S('q', { abuse: l })]).score; assert(s <= last); last = s; }
});
const run = async (id, body, extra = {}) => { const old = fetch; let seen; globalThis.fetch = async (u, i) => { seen = [u, i]; return Response.json(body); };
  try { return [await SOURCES.find(s => s.id === id).run({ ip: '1.2.3.4', v: 4, key: 'K', env: {}, ...extra }), seen]; } finally { globalThis.fetch = old; } };
test('需要 key 的来源（按文档样例）', async () => {
  let [r, q] = await run('abuseipdb', { data: { abuseConfidenceScore: 100, usageType: 'Data Center/Web Hosting/Transit', isTor: true, totalReports: 9, numDistinctUsers: 3, countryCode: 'DE', isp: 'x', hostnames: [] } });
  assert.deepEqual([r.abuse, r.kind, r.net], [1, 'tor', 'hosting']); assert.equal(q[1].headers.Key, 'K');
  [r] = await run('ipqs', { success: true, fraud_score: 100, proxy: true, vpn: true, tor: false, connection_type: 'Premium required.', mobile: false, recent_abuse: false, country_code: 'US', ASN: 1, ISP: 'a', host: '1.2.3.4' });
  assert.deepEqual([r.abuse, r.kind, r.net], [1, 'vpn', undefined]);
  [r] = await run('ipqs', { success: true, fraud_score: 0, proxy: false }); assert.deepEqual([r.abuse, r.anon], [0, 0]);
  await assert.rejects(run('ipqs', { success: false, message: 'Invalid or unauthorized key.' }), /key 无效/);
  [r, q] = await run('spur', { as: { number: 9, organization: 'o' }, infrastructure: 'DATACENTER', client: { proxies: ['ABCPROXY_PROXY'] }, tunnels: [{ type: 'VPN', operator: 'PROTON_VPN' }], risks: ['TUNNEL'], location: { country: 'NL' } });
  assert.deepEqual([r.kind, r.net], ['proxy', 'hosting']); assert.equal(q[1].headers.Token, 'K');
  [r] = await run('ipregistry', { security: { is_vpn: true, is_abuser: true, is_cloud_provider: false }, connection: { asn: 1, type: 'isp', organization: 'o' }, location: { country: { code: 'US', name: 'U' }, region: { name: 'r' }, city: 'c' } });
  assert.deepEqual([r.kind, r.abuse, r.net], ['vpn', .7, 'residential']);
  [r] = await run('ipdata', { country_code: 'US', asn: { asn: 'AS1', type: 'hosting' } }); assert.deepEqual([r.anon, r.net], [undefined, 'hosting']);
  [r] = await run('urlhaus', { query_status: 'ok', url_count: '2', urls: [{ url_status: 'online' }, { url_status: 'offline' }] }); assert.deepEqual([r.list, r.online], [1, true]);
  [r] = await run('urlhaus', { query_status: 'no_results' }); assert.equal(r.list, 0);
  [r] = await run('ip2proxy', { is_proxy: true, country_code: 'US', proxy: { is_data_center: true } }); assert.deepEqual([r.anon, r.net], [0, 'hosting']);
});
