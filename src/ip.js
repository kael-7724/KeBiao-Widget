import { isIP } from 'node:net';
export function parse(raw) {
  let s = String(raw || '').trim().replace(/^\[|\]$/g, '');
  const m = /^::ffff:(\d+\.\d+\.\d+\.\d+)$/i.exec(s); if (m) s = m[1];
  const v = isIP(s);
  if (!v || s.includes('%')) return null;
  return { v, ip: v === 4 ? s : new URL(`http://[${s}]/`).hostname.slice(1, -1) };
}
export const num = ip => { let n = 0, p = 0; for (let i = 0; i < ip.length; i++) { const c = ip.charCodeAt(i); if (c === 46) { n = n * 256 + p; p = 0; } else p = p * 10 + c - 48; } return n * 256 + p; };
export const inNet = (n, cidr) => { const i = cidr.indexOf('/'), size = i < 0 ? 1 : 2 ** (32 - cidr.slice(i + 1)); return Math.floor(n / size) === Math.floor(num(i < 0 ? cidr : cidr.slice(0, i)) / size); };
const V4 = ['0.0.0.0/8', '10.0.0.0/8', '100.64.0.0/10', '127.0.0.0/8', '169.254.0.0/16', '172.16.0.0/12', '192.0.0.0/24', '192.0.2.0/24', '192.168.0.0/16', '198.18.0.0/15', '198.51.100.0/24', '203.0.113.0/24', '224.0.0.0/3'];
// IPv6 只有 2000::/3 是公网，2001:db8::/32 是文档用
export const isPrivate = ({ v, ip }) => v === 4 ? V4.some(c => inNet(num(ip), c)) : !/^[23][0-9a-f]{3}:/.test(ip) || /^2001:db8:/.test(ip);
// IPv6 → BigInt
export function big(ip) {
  const [a, b] = ip.split('::'), x = a ? a.split(':') : [], y = b ? b.split(':') : [];
  return [...x, ...Array(b === undefined ? 0 : 8 - x.length - y.length).fill('0'), ...y].reduce((n, h) => n << 16n | BigInt('0x' + h), 0n);
}
export const inNet6 = (n, cidr) => { const [a, b = 128] = cidr.split('/'), s = BigInt(128 - b); return n >> s === big(a) >> s; };
