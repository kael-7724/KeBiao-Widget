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
// 关注
const post = (path, key, o) => call("POST", path, key, typeof o === "string" ? o : JSON.stringify(o));
const item = (n, x = {}) => ({ title: "消息 " + n, summary: "摘要", url: "https://example.com/a/" + n, source: "示例", topic: "芯片", time: "2026-12-26 09:00", ...x });
const run = Date.now(); // 每次测试用不同的链接，重复跑也不会撞上
const U = n => `https://example.com/${run}/${n}`;
check((await post("/relay/interests", T, { topics: ["芯片", " 考研 ", "芯片"] })).j.topics.join() === "芯片,考研", "App 能存主题，去空格去重");
check((await post("/relay/interests", W, { topics: [] })).s === 401 && (await post("/relay/interests", R, { topics: [] })).s === 401, "Muse 和只读密钥改不了主题");
check((await call("GET", "/relay/interests", W)).j.topics.length === 2 && (await call("GET", "/relay/interests", R)).s === 401 && (await call("GET", "/relay/interests")).s === 401, "Muse 能读主题，只读密钥不能");
check((await post("/relay/feed", T, { items: [item(1)] })).s === 401 && (await post("/relay/feed", R, { items: [item(1)] })).s === 401 && (await post("/relay/feed", "", { items: [item(1)] })).s === 401, "只有 Muse 能投消息");
r = await post("/relay/feed", W, { items: [item(1, { url: U(1), summary: "第一行\n第二行" }), item(2, { url: U(2), time: null }), item(2, { url: U(2) }), { title: "只有标题 " + run }] });
check(r.j.ok && r.j.added === 3 && r.j.updated === 0, "投消息，同一批里重复的只算一条");
check((await call("GET", "/relay/feed", W)).s === 401 && (await call("GET", "/relay/feed", R)).s === 401, "消息只有 App 能取");
let f = (await call("GET", "/relay/feed", T)).j;
check(f.items[0].title === "消息 1" && f.items[1].title === "消息 2" && f.items[0].summary === "第一行 第二行" && f.items[0].time === Date.parse("2026-12-26T01:00:00Z") && f.items[1].time === null && f.items[2].url === "" && f.topics.length === 2 && Date.now() - f.updated < 9000, "取到的内容、顺序、时间都对，没写时区按北京时间");
const born = f.items[0].created, one = f.items[0].id;
r = await post("/relay/feed", W, { items: [item(9, { url: U(9) }), item("1 改", { url: U(1) + "/?utm_source=x#top" })] });
f = (await call("GET", "/relay/feed", T)).j;
check(r.j.added === 1 && r.j.updated === 1 && f.items[0].title === "消息 9" && f.items.find(x => x.id === one).title === "消息 1 改" && f.items.find(x => x.id === one).created === born, "再投是累加；同一链接更新原来那条，不会跳到最前");
check((await post(`/relay/feed/${one}/hide`, W, "")).s === 401 && (await post(`/relay/feed/${one}/hide`, T, "")).j.ok && (await post("/relay/feed/00000000000000000000/hide", T, "")).s === 404, "只有 App 能点不感兴趣");
r = await post("/relay/feed", W, { items: [item(1, { url: U(1) })] });
f = (await call("GET", "/relay/feed", T)).j;
check(r.j.skipped === 1 && !f.items.some(x => x.id === one), "不感兴趣的再投也不会回来");
r = (await call("GET", "/relay/interests", W)).j;
check(r.skip.includes("消息 1 改") && r.recent.some(x => x.url === U(9)) && !r.recent.some(x => x.title === "消息 1 改"), "Muse 能看到最近投过的和不感兴趣的");
r = await post("/relay/feed", W, { items: [item(20, { url: `https://twitter.com/a/status/${run}?s=20&t=abc` }), item(21, { url: `https://x.com/a/status/${run}` }), item(22, { url: `https://www.threads.net/@a/post/${run}?xmt=1` }), item(23, { url: `https://linux.do/t/topic/${run}/3` })] });
f = (await call("GET", "/relay/feed", T)).j;
check(r.j.added === 3 && [`https://x.com/a/status/${run}`, `https://www.threads.com/@a/post/${run}`, `https://linux.do/t/topic/${run}/3`].every((u, i) => f.items[i].url === u), "X、Threads 的网址统一写法，同一条帖子不重复");
const bad2 = async (x, w) => { const y = await post("/relay/feed", W, { items: [item(5), item(6, x)] }); return y.s === 400 && y.j.error.includes("第 2 条") && y.j.error.includes(w); };
check(await bad2({ title: "" }, "title") && await bad2({ url: "javascript:alert(1)" }, "http") && await bad2({ url: "https://a:b@example.com" }, "http") && await bad2({ url: "https://t.co/abc" }, "短链接") && await bad2({ time: "昨天" }, "time") && await bad2({ time: "2099-01-01" }, "未来") && await bad2({ summary: "长".repeat(601) }, "summary"), "哪一条哪一项不对会写清楚");
check(!(await call("GET", "/relay/feed", T)).j.items.some(x => x.url === "https://example.com/a/5"), "有一条不对就整批不收");
check((await post("/relay/feed", W, {})).s === 400 && (await post("/relay/feed", W, { items: [] })).s === 400 && (await post("/relay/feed", W, "{坏")).j.error.includes("JSON"), "缺 items、空的、坏 JSON 会说明");
for (let k = 0; k < 7; k++) await post("/relay/feed", W, { items: Array.from({ length: 50 }, (_, i) => item(i, { url: U(`m${k}-${i}`) })) });
f = (await call("GET", "/relay/feed", T)).j;
check(f.items.length === 300 && f.items[0].url === U("m6-0") && !f.items.some(x => x.url === U(9)), "最多留 300 条，旧的先删");
check((await call("GET", "/relay/nodes", T)).j.rows.length === 2, "投消息不影响节点");

r = await call("GET", "/relay/");
check(r.s === 200 && r.t.includes("已设置") && !r.t.includes(W) && !r.t.includes(T) && !r.t.includes(R), "说明页不泄露密钥");
console.log(bad ? `失败 ${bad} 项` : "全部通过"); process.exit(bad ? 1 : 0);
