// 本地测试：npx wrangler dev 之后运行  node relay.test.mjs http://localhost:8799 <写密钥> <读密钥> <课表口令>
const [base, W, R, T] = process.argv.slice(2);
let bad = 0;
const check = (ok, name) => { console.log((ok ? "✓ " : "✗ ") + name); if (!ok) bad++; };
const call = async (method, path, key, body, headers = {}) => {
  const r = await fetch(base + path, { method, body, headers: { ...(key ? { Authorization: "Bearer " + key } : {}), ...headers } });
  const t = await r.text(); let j = null; try { j = JSON.parse(t); } catch {}
  return { s: r.status, t, j, h: r.headers };
};
const put = (o, key = W) => call("POST", "/relay/put", key, JSON.stringify(o), { "Content-Type": "application/json" });

for (const d of (await call("GET", "/relay/list", R)).j.docs) await call("DELETE", "/relay/docs/" + encodeURIComponent(d.name), W);
check((await call("GET", "/relay/latest", R)).s === 404, "空的时候 latest 返回 404");
const start = (await call("GET", "/relay/new", R)).j;
check(start.docs.length === 0, "空的时候 new 返回空列表");

check((await put({ name: "a", content: "x" }, "")).s === 401, "没带密钥放不进");
check((await put({ name: "a", content: "x" }, R)).s === 401, "读密钥不能放");
check((await call("GET", "/relay/latest", W)).s === 401, "写密钥不能读");
check((await call("GET", "/relay/latest", T)).s === 401, "课表口令不能读文稿");
check((await call("GET", "/inbox", W)).s === 401 && (await call("GET", "/inbox", R)).s === 401, "中转站的两把密钥都碰不到课表");
check((await call("GET", "/inbox", T)).s === 200, "课表收件箱照常工作");

let r = await put({ name: "日报/周一", content: "# 第一版\n中文 😀" });
check(r.j.ok && r.j.saved[0].changed, "放一篇");
const c1 = (await call("GET", "/relay/new", R)).j.cursor;
r = await call("GET", "/relay/latest", R);
check(r.j.doc.content === "# 第一版\n中文 😀" && r.j.doc.name === "日报/周一", "马上就能取到，中文和表情不乱码");
check((await put({ name: "日报/周一", content: "# 第一版\n中文 😀" })).j.saved[0].changed === false, "重复放同样内容不产生新版本");
check((await call("GET", "/relay/new?after=" + c1, R)).j.docs.length === 0, "没有更新时 new 返回空");
await put({ docs: [{ name: "日报/周一", content: "第二版" }, { name: "b", content: "B" }] });
r = await call("GET", "/relay/new?after=" + c1, R);
check(r.j.docs.map(d => d.content).join() === "第二版,B" && r.j.cursor > c1, "new 只给上次之后更新的");
const e = encodeURIComponent("日报/周一");
r = await call("GET", "/relay/docs/" + e, R);
check(r.j.doc.content === "第二版" && r.j.doc.versions.length === 2, "按名字取");
check((await call("GET", `/relay/docs/${e}?version=${r.j.doc.versions[1]}&format=text`, R)).t.startsWith("# 第一版"), "能取旧版本，也能只取正文");
check((await call("PUT", "/relay/docs/raw.md", W, "直接放正文", { "Content-Type": "text/markdown" })).j.saved[0].changed
  && (await call("GET", "/relay/latest?format=text", R)).t === "直接放正文", "PUT 直接放正文");
for (let i = 0; i < 14; i++) await put({ name: "多版本", content: "v" + i });
check((await call("GET", "/relay/docs/" + encodeURIComponent("多版本"), R)).j.doc.versions.length === 10, "每篇最多留 10 个版本");
const n = (await call("GET", "/relay/list", R)).j.docs;
check(n.length === 4 && n.every(d => !("content" in d)), "目录不带正文");

await Promise.all(Array.from({ length: 12 }, (_, i) => put({ name: "并发" + i, content: "c" + i })));
check((await call("GET", "/relay/list", R)).j.docs.length === 16, "同时放 12 篇不丢");
const big = "x".repeat(1000 * 1000), before = (await call("GET", "/relay/new", R)).j.cursor;
for (let i = 0; i < 6; i++) await put({ name: "大" + i, content: i + big });
let cur = before, got = [], pages = 0, m;
do { m = (await call("GET", "/relay/new?after=" + cur, R)).j; got.push(...m.docs.map(d => d.name)); cur = m.cursor; pages++; } while (m.more && pages < 9);
check(got.length === 6 && pages > 1, `内容多时自动分页，不漏（${pages} 页）`);

check((await put({ name: "太大", content: "x".repeat(1024 * 1024 + 1) })).s === 413, "超过 1 MB 被拒");
check((await call("PUT", "/relay/docs/huge", W, "x".repeat(9 * 1024 * 1024))).s === 413, "超大请求被拒");
check((await put({ name: "", content: "x" })).s === 400 && (await put({ name: "x" })).s === 400 && (await put({ docs: [] })).s === 400, "缺名字、缺正文、空批次被拒");
check((await put({ docs: [{ name: "好的", content: "1" }, { name: "坏的", content: "" }] })).s === 400
  && (await call("GET", "/relay/docs/" + encodeURIComponent("好的"), R)).s === 404, "一批里有一篇不对，就整批不存");
check((await call("POST", "/relay/put", W, "{坏")).s === 400 && (await call("PUT", "/relay/docs/bin", W, new Uint8Array([0xff, 0xfe, 0]))).s === 400, "坏 JSON、二进制文件被拒");
check((await call("GET", "/relay/new?after=abc", R)).s === 400 && (await call("GET", "/relay/docs/%E0%A4", R)).s === 400, "参数不对时说明原因");
check((await call("DELETE", "/relay/docs/b", W)).j.deleted && (await call("GET", "/relay/docs/b", R)).s === 404, "能删除");
r = await call("GET", "/relay/");
check(r.s === 200 && r.t.includes("已设置") && !r.t.includes(W) && !r.t.includes(R), "说明页能打开，不会泄露密钥");
for (const d of (await call("GET", "/relay/list", R)).j.docs) await call("DELETE", "/relay/docs/" + encodeURIComponent(d.name), W);
console.log(bad ? `失败 ${bad} 项` : "全部通过"); process.exit(bad ? 1 : 0);
