// 在浏览器里读订阅，只取名字、协议和入口地址，用来先列出来；真正连节点由 App 做
const FAKE = /剩余|流量[:：]|到期|过期|套餐|官网|网址|重置|订阅|公告|客服|群组|频道|expire|traffic|remaining|website|telegram/i;
const b64 = s => { try { return new TextDecoder().decode(Uint8Array.from(atob(s.replace(/\s/g, '').replace(/-/g, '+').replace(/_/g, '/')), c => c.charCodeAt(0))); } catch { return ''; } };
function fromLink(line) {
  const m = /^([a-z0-9]+):\/\/(.+)$/i.exec(line.trim()); if (!m) return;
  const type = { shadowsocks: 'ss', hy2: 'hysteria2' }[m[1].toLowerCase()] || m[1].toLowerCase();
  if (!/^(ss|ssr|vmess|vless|trojan|hysteria2?|tuic|anytls|socks5?|snell|mieru|wireguard)$/.test(type)) return;
  if (type === 'vmess' && !m[2].includes('@')) { try { const j = JSON.parse(b64(m[2])); return { name: j.ps, type, server: j.add }; } catch { return; } }
  if (type === 'ssr') { const t = b64(m[2]), n = /[?&]remarks=([^&]*)/.exec(t); return { name: n ? b64(n[1]) : '', type, server: t.split(':')[0] }; }
  const [body, tag = ''] = m[2].split('#'), plain = body.includes('@') ? body : b64(body.split('?')[0]) || body;
  let name = tag; try { name = decodeURIComponent(tag); } catch {}
  return { name, type, server: /@(\[[^\]]+\]|[^:/?]+)/.exec(plain)?.[1] || '' };
}
export async function parseSub(text) {
  text = text.replace(/^\ufeff/, '').trim(); let list = [];
  if (/(^|\n)proxies:/.test(text)) { try { list = (await import('/yaml.js')).load(text, { json: true })?.proxies || []; } catch { throw '配置文件的格式有问题'; } }
  if (!list.length) list = (/:\/\//.test(text) ? text : b64(text)).split(/\r?\n/).map(fromLink);
  const seen = new Set();
  list = list.filter(n => n?.server && n.type && !FAKE.test(n.name || '')).map((n, i) => ({ name: String(n.name || n.server), type: String(n.type), server: String(n.server), key: '' + i })).filter(n => { const k = n.name + n.type + n.server; return !seen.has(k) && seen.add(k); });
  if (!list.length) throw '里面没有找到节点';
  return list;
}
export function usage(info) {
  const v = Object.fromEntries(String(info || '').split(';').map(x => x.trim().split('=').map(y => y.trim())).filter(x => x[1]).map(([k, x]) => [k.toLowerCase(), +x])), out = [];
  if (v.total > 0) out.push(`剩 ${Math.max(0, (v.total - (v.upload || 0) - (v.download || 0)) / 2 ** 30).toFixed(0)} GB`);
  if (v.expire > 0) out.push(new Date(v.expire * 1000).toLocaleDateString('zh-CN') + ' 到期');
  return out.join('，');
}
