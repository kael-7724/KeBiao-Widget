// 本地测试：npx wrangler dev 之后运行  node relay.test.mjs http://localhost:8799 <Muse 密钥> <课表口令> <只读密钥>
const [base, W, T, R] = process.argv.slice(2);
let bad = 0;
const check = (ok, name) => { console.log((ok ? "✓ " : "✗ ") + name); if (!ok) bad++; };
const call = async (method, path, key, body) => {
  const r = await fetch(base + path, { method, body, headers: key ? { Authorization: "Bearer " + key } : {} });
  const t = await r.text(); let j = null; try { j = JSON.parse(t); } catch {}
  return { s: r.status, t, j };
};
const put = (o, key = W) => call("POST", "/relay/nodes", key, typeof o === "string" ? o : JSON.stringify(o));
const row = (no, x = {}) => ({ no, ip: `203.0.113.${no}`, place: "日本 东京", a: 80 + no, b: no, ...x });
const ten = Array.from({ length: 10 }, (_, i) => row(i + 1));

if (process.env.EMPTY) check((await call("GET", "/relay/nodes", T)).s === 404, "没投过时返回 404");
check((await put({ rows: ten }, "")).s === 401 && (await put({ rows: ten }, T)).s === 401, "没密钥、用课表口令都投不进");
check((await call("GET", "/relay/nodes", W)).s === 401 && (await call("GET", "/relay/nodes")).s === 401, "Muse 的密钥取不了");
check((await call("GET", "/inbox", W)).s === 401 && (await call("GET", "/inbox", T)).s === 200, "Muse 的密钥碰不到课表，课表收件箱照常");
let r = await put({ labels: ["来源甲", ""], rows: ten });
check(r.j.ok && r.j.rows === 10, "投 10 组");
r = await call("GET", "/relay/nodes", T);
check(r.j.rows.length === 10 && r.j.rows[0].place === "日本 东京" && r.j.rows[0].a === 81 && r.j.labels.join() === "来源甲,评分 2" && Math.abs(Date.now() - r.j.updated) < 9000, "马上能取到，内容一致");
await put({ rows: [row("3号", { ip: ["203.0.113.3", "2001:db8::1"], a: "82.5", b: null }), row(4, { ip: "203.0.113.4, 203.0.113.5" })] });
r = (await call("GET", "/relay/nodes", T)).j;
check(r.rows.length === 2 && r.rows[0].no === "3" && r.rows[0].ips.length === 2 && r.rows[0].a === 82.5 && r.rows[0].b === null && r.rows[1].ips.length === 2, "新的整份替换旧的；「3号」、多个 IP、空值都认");
const why = async (o, w) => { const x = await put(o); return x.s === 400 && x.j.error.includes(w); };
check(await why("{坏", "JSON") && await why({}, "rows") && await why({ rows: [] }, "1 到") && await why({ rows: Array(51).fill(row(1)) }, "1 到"), "坏 JSON、缺 rows、组数不对会说明");
check(await why({ rows: [row(1), row(1)] }, "第 2 组") && await why({ rows: [row(1, { ip: "<script>" })] }, "不像 IP") && await why({ rows: [row(1, { place: "" })] }, "位置") && await why({ rows: [row(1, { a: "82/100" })] }, "纯数字"), "哪一组哪一项不对会写清楚");
check((await put(JSON.stringify({ rows: ten, x: "x".repeat(300000) }))).s === 413, "太大被拒");
check((await call("GET", "/relay/nodes", T)).j.rows.length === 2, "投错了不影响上一份");
check((await call("POST", "/relay/put", W, "{}")).j.error.includes("/relay/nodes"), "旧地址会提示新地址");
r = await call("GET", "/relay/nodes", R);
check(r.s === 200 && r.j.rows.length === 2 && r.j.updated > 0, "只读密钥能读节点");
check((await call("GET", "/inbox", R)).s === 401 && (await call("POST", "/context", R, "x")).s === 401, "只读密钥碰不到课表");
check((await put({ rows: ten }, R)).s === 401, "只读密钥不能投");
r = await call("GET", "/relay/nodes?format=csv", R);
check(r.t.split("\n")[0] === "no,ip,place,评分 1,评分 2" && r.t.split("\n")[1] === "3,203.0.113.3 2001:db8::1,日本 东京,82.5,", "CSV 格式");
{ const o = await fetch(base + "/relay/nodes", { method: "OPTIONS", headers: { Origin: "https://a.example", "Access-Control-Request-Headers": "authorization" } }); check(o.ok && o.headers.get("access-control-allow-headers").includes("Authorization"), "网页程序也能跨站读"); }
r = await call("GET", "/relay/");
check(r.s === 200 && r.t.includes("已设置") && !r.t.includes(W) && !r.t.includes(T) && !r.t.includes(R), "说明页不泄露密钥");
console.log(bad ? `失败 ${bad} 项` : "全部通过"); process.exit(bad ? 1 : 0);
