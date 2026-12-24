// 文稿中转站：Muse 定期放文稿，别的程序不定期来取最新的。和课表收件箱共用一个 Worker，但密钥和存储都是分开的。
//
// 密钥（在 Cloudflare 后台设成「密钥」，至少 24 位；没设就拒绝所有请求）：
//   RELAY_WRITE_TOKEN   只能放、删，不能读   → 给 Muse
//   RELAY_READ_TOKEN    只能读               → 给来取的程序
// 请求头：Authorization: Bearer <密钥>
//
// 放（写密钥）
//   POST   /relay/put           JSON {name, content, type?}，或一次多篇 {docs:[{name, content}, …]}（最多 20 篇）
//   PUT    /relay/docs/<名字>    正文直接就是文稿
//   DELETE /relay/docs/<名字>
// 取（读密钥）
//   GET /relay/latest           最近更新的一篇，带全文
//   GET /relay/new?after=<cursor>  上次取过之后更新的所有文稿，带全文；下次把返回的 cursor 带上。不带 after = 全部
//   GET /relay/list             目录，不带正文
//   GET /relay/docs/<名字>       某一篇；?version=<seq> 取旧版本
//   latest 和 docs 加 ?format=text 时只返回正文
//
// 同名 = 更新；内容没变不会产生新版本。每篇留最近 10 个版本；90 天没更新的文稿自动删除。

import { DurableObject } from "cloudflare:workers";

const MAX_DOC = 1024 * 1024;          // 单篇 1 MB
const MAX_BODY = 8 * 1024 * 1024;     // 一次请求
const MAX_BATCH = 20;
const KEEP_VERSIONS = 10;
const KEEP_DAYS = 90;
const PAGE_BYTES = 4 * 1024 * 1024;   // /new 一次最多返回这么多正文，超出就分页

const enc = new TextEncoder();
const size = s => enc.encode(s).byteLength;

class Refuse extends Error {
  constructor(status, message) { super(message); this.status = status; }
}

// ---------- 存储（强一致：写完马上就能读到最新的） ----------

export class RelayStore extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    ctx.blockConcurrencyWhile(async () => {
      this.sql.exec(`CREATE TABLE IF NOT EXISTS versions (
        seq INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, type TEXT NOT NULL,
        content TEXT NOT NULL, bytes INTEGER NOT NULL, updated INTEGER NOT NULL)`);
      this.sql.exec("CREATE INDEX IF NOT EXISTS by_name ON versions (name, seq)");
    });
  }

  put(docs, now = Date.now()) {
    return this.ctx.storage.transactionSync(() => {
      const saved = docs.map(d => {
        const last = this.sql.exec("SELECT seq, type, content FROM versions WHERE name = ? ORDER BY seq DESC LIMIT 1", d.name).toArray()[0];
        if (last && last.content === d.content && last.type === d.type) {
          this.sql.exec("UPDATE versions SET updated = ? WHERE seq = ?", now, last.seq);
          return { name: d.name, seq: last.seq, bytes: d.bytes, changed: false };
        }
        const { seq } = this.sql.exec("INSERT INTO versions (name, type, content, bytes, updated) VALUES (?, ?, ?, ?, ?) RETURNING seq",
          d.name, d.type, d.content, d.bytes, now).one();
        this.sql.exec(`DELETE FROM versions WHERE name = ?1 AND seq NOT IN
          (SELECT seq FROM versions WHERE name = ?1 ORDER BY seq DESC LIMIT ${KEEP_VERSIONS})`, d.name);
        return { name: d.name, seq, bytes: d.bytes, changed: true };
      });
      this.sql.exec("DELETE FROM versions WHERE name IN (SELECT name FROM versions GROUP BY name HAVING MAX(updated) < ?)",
        now - KEEP_DAYS * 86400000);
      return saved;
    });
  }

  remove(name) { return this.sql.exec("DELETE FROM versions WHERE name = ?", name).rowsWritten > 0; }

  latest() { return this.sql.exec("SELECT * FROM versions ORDER BY seq DESC LIMIT 1").toArray()[0] || null; }

  get(name, version) {
    const row = version
      ? this.sql.exec("SELECT * FROM versions WHERE name = ? AND seq = ?", name, version).toArray()[0]
      : this.sql.exec("SELECT * FROM versions WHERE name = ? ORDER BY seq DESC LIMIT 1", name).toArray()[0];
    if (!row) return null;
    const versions = this.sql.exec("SELECT seq FROM versions WHERE name = ? ORDER BY seq DESC", name).toArray().map(r => r.seq);
    return { ...row, versions };
  }

  list() {
    return this.sql.exec(`SELECT name, type, bytes, updated, seq FROM versions
      WHERE seq IN (SELECT MAX(seq) FROM versions GROUP BY name) ORDER BY seq DESC`).toArray();
  }

  /** after 之后更新过的文稿，每篇只给最新版 */
  since(after) {
    const docs = [];
    let total = 0, more = false;
    for (const row of this.sql.exec(`SELECT * FROM versions WHERE seq > ?
      AND seq IN (SELECT MAX(seq) FROM versions GROUP BY name) ORDER BY seq`, after)) {
      if (docs.length && total + row.bytes > PAGE_BYTES) { more = true; break; }
      docs.push(row); total += row.bytes;
    }
    return { docs, more, cursor: docs.length ? docs[docs.length - 1].seq : after };
  }
}

// ---------- 接口 ----------

export async function relay(req, env, url) {
  try {
    return await route(req, env, url);
  } catch (e) {
    if (e instanceof Refuse) return json({ ok: false, error: e.message }, e.status);
    console.error(JSON.stringify({ message: "relay failed", error: e && e.message ? e.message : String(e) }));
    return json({ ok: false, error: "服务器出错了，稍后再试" }, 500);
  }
}

async function route(req, env, url) {
  if (req.method === "OPTIONS") return new Response(null, { headers: HEADERS });
  const path = url.pathname.replace(/^\/relay\/?/, "");
  if (path === "" && req.method === "GET") return page(env);

  const writing = req.method === "POST" || req.method === "PUT" || req.method === "DELETE";
  await authorize(req, writing ? env.RELAY_WRITE_TOKEN : env.RELAY_READ_TOKEN, writing ? "RELAY_WRITE_TOKEN" : "RELAY_READ_TOKEN");
  const store = env.RELAY.get(env.RELAY.idFromName("main"));

  if (path === "put" && req.method === "POST") {
    let body;
    try { body = JSON.parse(await readBody(req)); } catch (e) { if (e instanceof Refuse) throw e; throw new Refuse(400, "请求内容不是合法的 JSON"); }
    const list = body && Array.isArray(body.docs) ? body.docs : [body];
    if (!list.length || list.length > MAX_BATCH) throw new Refuse(400, `一次放 1 到 ${MAX_BATCH} 篇`);
    const docs = list.map(d => clean(d && d.name, d && d.content, d && d.type));
    if (new Set(docs.map(d => d.name)).size !== docs.length) throw new Refuse(400, "同一批里有重名的文稿");
    return json({ ok: true, saved: await store.put(docs) });
  }

  const m = path.match(/^docs\/(.+)$/);
  if (m) {
    const name = cleanName(decode(m[1]));
    if (req.method === "PUT") {
      const type = (req.headers.get("Content-Type") || "").split(";")[0].trim();
      const doc = clean(name, await readBody(req), type.startsWith("text/") || type === "application/json" ? type : undefined);
      return json({ ok: true, saved: await store.put([doc]) });
    }
    if (req.method === "DELETE") return json({ ok: true, deleted: await store.remove(name) });
    if (req.method === "GET") {
      const doc = await store.get(name, int(url.searchParams.get("version"), "version"));
      if (!doc) throw new Refuse(404, "没有这篇文稿");
      return send(doc, url);
    }
  }
  if (req.method === "GET") {
    if (path === "latest") {
      const doc = await store.latest();
      if (!doc) throw new Refuse(404, "还没有文稿");
      return send(doc, url);
    }
    if (path === "list") return json({ ok: true, docs: (await store.list()).map(view) });
    if (path === "new") {
      const r = await store.since(int(url.searchParams.get("after"), "after"));
      return json({ ok: true, docs: r.docs.map(view), cursor: r.cursor, more: r.more });
    }
  }
  throw new Refuse(404, "没有这个接口");
}

async function authorize(req, expected, label) {
  if (!expected || expected.length < 24) throw new Refuse(503, `还没有设置 ${label}（至少 24 位）`);
  const given = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "").trim();
  // 先算摘要再做定时安全比较，避免从响应时间猜出密钥
  const [a, b] = await Promise.all([given, expected.trim()].map(s => crypto.subtle.digest("SHA-256", enc.encode(s))));
  if (!crypto.subtle.timingSafeEqual(a, b)) throw new Refuse(401, "密钥不对");
}

/** 边读边数，超过上限就停，不会把超大的内容全读进内存 */
async function readBody(req) {
  if (!req.body) return "";
  const chunks = [];
  let n = 0;
  for await (const c of req.body) {
    n += c.byteLength;
    if (n > MAX_BODY) throw new Refuse(413, "内容太大，一次最多 8 MB");
    chunks.push(c);
  }
  try { return new TextDecoder("utf-8", { fatal: true }).decode(await new Blob(chunks).arrayBuffer()); }
  catch { throw new Refuse(400, "只收 UTF-8 文本"); }
}

function cleanName(v) {
  const name = typeof v === "string" ? v.trim() : "";
  if (!name || name.length > 200 || /[\u0000-\u001f]/.test(name)) throw new Refuse(400, "name 要写 1 到 200 个字");
  return name;
}
function clean(name, content, type) {
  name = cleanName(name);
  if (typeof content !== "string" || !content.trim()) throw new Refuse(400, `「${name}」没有正文`);
  const bytes = size(content);
  if (bytes > MAX_DOC) throw new Refuse(413, `「${name}」超过 1 MB`);
  return { name, content, bytes, type: typeof type === "string" && type && type.length <= 100 ? type : "text/markdown" };
}
function decode(s) { try { return decodeURIComponent(s); } catch { throw new Refuse(400, "名字的网址编码不对"); } }
function int(v, label) {
  if (v === null || v === "") return 0;
  if (!/^\d{1,15}$/.test(v)) throw new Refuse(400, `${label} 要写数字`);
  return Number(v);
}
function view(d) { return { ...d, updated: new Date(d.updated).toISOString() }; }

const HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "Authorization, Content-Type",
  "Access-Control-Allow-Methods": "GET, POST, PUT, DELETE, OPTIONS",
  "Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff",
};
function json(o, status = 200) {
  return new Response(JSON.stringify(o), { status, headers: { ...HEADERS, "Content-Type": "application/json; charset=utf-8" } });
}
function send(doc, url) {
  if (url.searchParams.get("format") !== "text") return json({ ok: true, doc: view(doc) });
  return new Response(doc.content, { headers: { ...HEADERS, "Content-Type": "text/plain; charset=utf-8", "X-Doc-Seq": String(doc.seq) } });
}

// ---------- 说明页：看配置好了没有、生成密钥、复制给 Muse 的话、看最新文稿 ----------

function page(env) {
  const ok = t => Boolean(t && t.length >= 24);
  const row = (label, use, good) => `<li><b>${good ? "✓" : "○"}</b><span><code>${label}</code><br>${use}</span><em>${good ? "已设置" : "未设置"}</em></li>`;
  const html = `<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex"><title>文稿中转站</title><style>
:root{--ink:#141413;--paper:#F4F2EC;--line:#14141326}@media(prefers-color-scheme:dark){:root{--ink:#F4F2EC;--paper:#141413;--line:#F4F2EC33}}
*{box-sizing:border-box}body{margin:0;background:var(--paper);color:var(--ink);font:16px/1.65 -apple-system,"PingFang SC","Microsoft YaHei",sans-serif}
main{max-width:640px;margin:0 auto;padding:40px 20px 80px}h1{font-size:32px;margin:0 0 4px}h2{font-size:19px;margin:40px 0 8px}p{margin:6px 0}
ul{list-style:none;padding:0;margin:12px 0}li{display:flex;gap:12px;align-items:center;padding:12px 0;border-bottom:1px solid var(--line)}li span{flex:1}em{font-style:normal;opacity:.6;font-size:14px}
code,pre,textarea,input{font:14px/1.55 ui-monospace,Menlo,Consolas,monospace}pre,textarea{width:100%;padding:14px;border:1px solid var(--line);border-radius:12px;background:transparent;color:inherit;white-space:pre-wrap;overflow-wrap:anywhere;margin:8px 0}
input{width:100%;padding:12px 14px;border:1px solid var(--line);border-radius:12px;background:transparent;color:inherit;font-size:16px}
button{font:600 15px/1 inherit;font-family:inherit;padding:13px 18px;border-radius:99px;border:1px solid var(--ink);background:var(--ink);color:var(--paper);cursor:pointer;margin:8px 8px 0 0}button.b{background:transparent;color:var(--ink)}
button:focus-visible,input:focus-visible{outline:2px solid var(--ink);outline-offset:2px}</style><main>
<h1>文稿中转站</h1><p>Muse 把文稿放进来，别的程序来取最新的。</p>
<h2>密钥</h2><ul>${row("RELAY_WRITE_TOKEN", "给 Muse，只能放", ok(env.RELAY_WRITE_TOKEN))}${row("RELAY_READ_TOKEN", "给来取的程序，只能读", ok(env.RELAY_READ_TOKEN))}</ul>
<p>没设置的话：点两次生成两把不同的，分别填进 Cloudflare 后台。密钥只在你的浏览器里生成，不会发到任何地方。</p>
<button id="gen">生成一把密钥</button><pre id="key" hidden></pre>
<h2>发给 Muse 的话</h2><pre id="msg"></pre><button class="b" id="copy">复制</button>
<h2>看最新文稿</h2><input id="tok" type="password" autocomplete="off" placeholder="读密钥" aria-label="读密钥"><button id="show">查看</button><pre id="out" hidden></pre></main>
<script>
const $=i=>document.getElementById(i),O=location.origin;
const copy=async(t,b)=>{const o=b.textContent;try{await navigator.clipboard.writeText(t);b.textContent="已复制"}catch{b.textContent="复制失败，请长按选择"}setTimeout(()=>b.textContent=o,1600)};
$("gen").onclick=()=>{const k=[...crypto.getRandomValues(new Uint8Array(32))].map(x=>x.toString(16).padStart(2,"0")).join("");$("key").hidden=false;$("key").textContent=k;copy(k,$("gen"))};
$("msg").textContent=\`帮我建一个自定义连接器，叫「文稿中转站」，用来存文稿。
地址：POST \${O}/relay/put
请求头：Authorization: Bearer <写密钥>，Content-Type: application/json
写密钥请存进你的安全凭据里，不要写在代码或对话里，需要时向我要。
请求内容：{"name":"文稿名","content":"全文，Markdown"}
一次放多篇：{"docs":[{"name":"…","content":"…"}]}，最多 20 篇，每篇不超过 1 MB。
名字相同就是更新那一篇。返回 "ok":true 才算成功；失败就隔一分钟重试，最多 3 次，还不行就告诉我。
建好后先放一篇名为「测试」的文稿，把返回结果给我看。\`;
$("copy").onclick=()=>copy($("msg").textContent,$("copy"));
$("show").onclick=async()=>{const o=$("out");o.hidden=false;o.textContent="读取中…";try{const r=await fetch("/relay/latest",{headers:{Authorization:"Bearer "+$("tok").value.trim()}}),j=await r.json();
o.textContent=j.ok?j.doc.name+"\\n"+new Date(j.doc.updated).toLocaleString("zh-CN")+"\\n\\n"+j.doc.content:j.error}catch{o.textContent="网络出错，请重试"}};
</script></html>`;
  return new Response(html, { headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff", "Referrer-Policy": "no-referrer",
    "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'" } });
}
