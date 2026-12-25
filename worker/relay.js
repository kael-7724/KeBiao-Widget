// Muse 投递站：Muse 大约每小时投一次「节点」数据，课表 App 和小组件来取最新的一份。
//
// 密钥：
//   RELAY_WRITE_TOKEN   给 Muse，只能投（至少 24 位；没设就拒绝）
//   ACCESS_TOKEN        课表 App 的口令（和 AI 收件箱同一个），用来取
// 请求头：Authorization: Bearer <密钥>
//
//   POST /relay/nodes   Muse 投递，整份替换上一次的
//     {"labels":["评分 1","评分 2"],                              ← 两个评分的名称，可省略
//      "rows":[{"no":1, "ip":"203.0.113.7", "place":"日本 东京", "a":82, "b":35}, …]}
//     ip 可以是一个字符串，也可以是数组；a、b 没有值时写 null
//   GET  /relay/nodes   App 来取：上面这些 + updated（毫秒时间戳）
//   GET  /relay/        说明页

import { DurableObject } from "cloudflare:workers";

const MAX_BODY = 256 * 1024;
const MAX_ROWS = 50;

const enc = new TextEncoder();

class Refuse extends Error {
  constructor(status, message) { super(message); this.status = status; }
}

// ---------- 存储（强一致：投完马上就能取到） ----------

export class RelayStore extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    ctx.blockConcurrencyWhile(async () => {
      this.sql.exec("CREATE TABLE IF NOT EXISTS boards (id INTEGER PRIMARY KEY, body TEXT NOT NULL)");
    });
  }
  put(board) { this.sql.exec("INSERT INTO boards (id, body) VALUES (1, ?) ON CONFLICT (id) DO UPDATE SET body = excluded.body", JSON.stringify(board)); }
  get() { const r = this.sql.exec("SELECT body FROM boards WHERE id = 1").toArray()[0]; return r ? JSON.parse(r.body) : null; }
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
  if (path !== "nodes" || !["GET", "POST"].includes(req.method)) throw new Refuse(404, "没有这个接口，投递请用 POST /relay/nodes");
  const store = env.RELAY.get(env.RELAY.idFromName("main"));

  if (req.method === "GET") {
    await authorize(req, env.ACCESS_TOKEN, "ACCESS_TOKEN", 1);
    const board = await store.get();
    if (!board) throw new Refuse(404, "Muse 还没有投过数据");
    return json({ ok: true, ...board });
  }

  await authorize(req, writeToken(env).value, "RELAY_WRITE_TOKEN", 24);
  let body;
  try { body = JSON.parse(await readBody(req)); } catch (e) { if (e instanceof Refuse) throw e; throw new Refuse(400, "请求内容不是合法的 JSON"); }
  const board = clean(body);
  await store.put(board);
  return json({ ok: true, rows: board.rows.length, updated: new Date(board.updated).toISOString() });
}

/** 检查格式。错误信息写清楚哪一组、哪一项不对，Muse 看了能自己改 */
function clean(b) {
  if (!b || typeof b !== "object" || !Array.isArray(b.rows)) throw new Refuse(400, "缺少 rows 数组");
  if (!b.rows.length || b.rows.length > MAX_ROWS) throw new Refuse(400, `rows 要有 1 到 ${MAX_ROWS} 组`);
  const seen = new Set();
  const rows = b.rows.map((r, i) => {
    const at = `第 ${i + 1} 组`;
    if (!r || typeof r !== "object") throw new Refuse(400, `${at}不是对象`);
    const no = str(r.no, 12, `${at}的 no（编号）`).replace(/\s*号$/, "");
    if (seen.has(no)) throw new Refuse(400, `${at}的编号 ${no} 重复了`);
    seen.add(no);
    const ips = (Array.isArray(r.ip) ? r.ip : [r.ip]).flatMap(x => str(x, 400, `${at}的 ip`).split(/[\s,，、]+/)).filter(Boolean);
    if (!ips.length || ips.length > 20) throw new Refuse(400, `${at}的 ip 要有 1 到 20 个`);
    for (const ip of ips) if (!/^[0-9a-fA-F:.*xX]{3,45}(\/\d{1,3})?$/.test(ip)) throw new Refuse(400, `${at}的 ip「${ip.slice(0, 50)}」不像 IP 地址`);
    return { no, ips, place: str(r.place, 40, `${at}的 place（位置）`), a: num(r.a, `${at}的 a`), b: num(r.b, `${at}的 b`) };
  });
  const pair = (v, max) => [0, 1].map(i => Array.isArray(v) && typeof v[i] === "string" ? v[i].trim().slice(0, max) : "");
  return { updated: Date.now(), labels: pair(b.labels, 8).map((x, i) => x || `评分 ${i + 1}`), units: pair(b.units, 5), rows };
}
function str(v, max, label) {
  const s = typeof v === "number" ? String(v) : typeof v === "string" ? v.trim() : "";
  if (!s || s.length > max || /[\u0000-\u001f]/.test(s)) throw new Refuse(400, `${label}要写 1 到 ${max} 个字`);
  return s;
}
function num(v, label) {
  if (v === null || v === undefined) return null;
  const n = typeof v === "number" ? v : typeof v === "string" && /^\s*-?\d+(\.\d+)?\s*$/.test(v) ? Number(v) : NaN;
  if (!Number.isFinite(n)) throw new Refuse(400, `${label}（评分）要写纯数字，不带单位或「/100」，没有值就写 null`);
  return n;
}

/** 找 Muse 的密钥。名字大小写不同、前后多了空格也认；找不到时说出最可能的原因（绝不显示值，也不显示像密钥的名字） */
function writeToken(env) {
  const vars = Object.keys(env).filter(k => typeof env[k] === "string");
  const key = vars.find(k => k.trim().toUpperCase().replace(/-/g, "_") === "RELAY_WRITE_TOKEN");
  if (key) {
    const value = env[key].trim();
    return value.length >= 24 ? { value, why: "" } : { value: "", why: value ? `找到了，但只有 ${value.length} 位，至少要 24 位` : "名字有了，但值是空的" };
  }
  if (vars.some(k => /^[0-9a-f]{64}$/i.test(k.trim()))) return { value: "", why: "密钥填到「名字」那一栏了，请删掉，重新生成一把" };
  const near = vars.find(k => /^[a-z_ -]{1,40}$/i.test(k) && /relay|write/i.test(k));
  if (near) return { value: "", why: `找到一个名字相近的「${near}」，请改成 RELAY_WRITE_TOKEN` };
  return { value: "", why: "这个 Worker 里没有叫这个名字的变量。请检查是不是加在 kebiao-inbox 里、是不是加到了 Build（构建）里的变量、最后有没有点 Deploy" };
}

async function authorize(req, expected, label, min) {
  if (!expected || expected.trim().length < min) throw new Refuse(503, `还没有设置 ${label}` + (min > 1 ? `（至少 ${min} 位）` : ""));
  const given = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "").trim();
  // 先算摘要再做定时安全比较，避免从响应时间猜出密钥
  const [a, b] = await Promise.all([given, expected.trim()].map(s => crypto.subtle.digest("SHA-256", enc.encode(s))));
  if (!crypto.subtle.timingSafeEqual(a, b)) throw new Refuse(401, "密钥不对");
}

/** 边读边数，超过上限就停 */
async function readBody(req) {
  if (!req.body) return "";
  const chunks = [];
  let n = 0;
  for await (const c of req.body) {
    n += c.byteLength;
    if (n > MAX_BODY) throw new Refuse(413, "内容太大");
    chunks.push(c);
  }
  return new TextDecoder().decode(await new Blob(chunks).arrayBuffer());
}

const HEADERS = { "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff" };
function json(o, status = 200) {
  return new Response(JSON.stringify(o), { status, headers: { ...HEADERS, "Content-Type": "application/json; charset=utf-8" } });
}

// ---------- 说明页：看配置好了没有、生成密钥、复制给 Muse 的话 ----------

function page(env) {
  const { value, why } = writeToken(env);
  const row = (label, use, good) => `<li><b>${good ? "✓" : "○"}</b><span><code>${label}</code><br>${use}</span><em>${good ? "已设置" : "未设置"}</em></li>`;
  const html = `<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex"><title>Muse 投递站</title><style>
:root{--ink:#141413;--paper:#F4F2EC;--line:#14141326}@media(prefers-color-scheme:dark){:root{--ink:#F4F2EC;--paper:#141413;--line:#F4F2EC33}}
*{box-sizing:border-box}body{margin:0;background:var(--paper);color:var(--ink);font:16px/1.65 -apple-system,"PingFang SC","Microsoft YaHei",sans-serif}
main{max-width:640px;margin:0 auto;padding:40px 20px 80px}h1{font-size:32px;margin:0 0 4px}h2{font-size:19px;margin:40px 0 8px}p{margin:6px 0}
ul{list-style:none;padding:0;margin:12px 0}li{display:flex;gap:12px;align-items:center;padding:12px 0;border-bottom:1px solid var(--line)}li span{flex:1}em{font-style:normal;opacity:.6;font-size:14px}
code,pre,textarea,input{font:14px/1.55 ui-monospace,Menlo,Consolas,monospace}pre,textarea{width:100%;padding:14px;border:1px solid var(--line);border-radius:12px;background:transparent;color:inherit;white-space:pre-wrap;overflow-wrap:anywhere;margin:8px 0}
input{width:100%;padding:12px 14px;border:1px solid var(--line);border-radius:12px;background:transparent;color:inherit;font-size:16px}
button{font:600 15px/1 inherit;font-family:inherit;padding:13px 18px;border-radius:99px;border:1px solid var(--ink);background:var(--ink);color:var(--paper);cursor:pointer;margin:8px 8px 0 0}button.b{background:transparent;color:var(--ink)}
button:focus-visible,input:focus-visible{outline:2px solid var(--ink);outline-offset:2px}</style><main>
<h1>Muse 投递站</h1><p>Muse 每小时把节点数据投进来，课表 App 和小组件显示最新的一份。</p>
<h2>密钥</h2><ul>${row("RELAY_WRITE_TOKEN", "给 Muse，只能投，看不到你的课表", Boolean(value))}</ul>${why ? `<p><b>原因：</b>${why}。</p>` : ""}
<p>没设置的话：生成一把，填进 Cloudflare 后台。密钥只在你的浏览器里生成，不会发到任何地方。App 用它自己的口令来取，不需要另外的密钥。</p>
<button id="gen">生成一把密钥</button><pre id="key" hidden></pre>
<h2>发给 Muse 的话</h2><pre id="msg"></pre><button class="b" id="copy">复制</button>
</main>
<script>
const $=i=>document.getElementById(i),O=location.origin;
const copy=async(t,b)=>{const o=b.textContent;try{await navigator.clipboard.writeText(t);b.textContent="已复制"}catch{b.textContent="复制失败，请长按选择"}setTimeout(()=>b.textContent=o,1600)};
$("gen").onclick=()=>{const k=[...crypto.getRandomValues(new Uint8Array(32))].map(x=>x.toString(16).padStart(2,"0")).join("");$("key").hidden=false;$("key").textContent=k;copy(k,$("gen"))};
$("msg").textContent=\`帮我建一个自定义连接器，叫「课表投递」，然后每小时投递一次节点数据。

地址：POST \${O}/relay/nodes
请求头：Authorization: Bearer <密钥>，Content-Type: application/json
密钥请存进你的安全凭据里，不要写在代码或对话里，需要时向我要。

请求内容（每次都把 10 组全部发来，会整份替换上一次的）：
{"labels":["评分 1","评分 2"],
 "rows":[{"no":1,"ip":"203.0.113.7","place":"日本 东京","a":92,"b":85}]}

no 是几号，ip 是这一号的 IP 地址（有多个就写成数组），place 是位置，a 和 b 是两个评分，只写数字。
labels 是两个评分的名称，每个最多 8 个字；如果两个评分来自不同的网站，就写网站名，并且每次顺序保持一致。
a 或 b 没有值时写 null。只发真实查到的数据，不要编。

返回 "ok":true 才算成功。返回 400 时按 error 里的说明改好再发；其他错误隔一分钟重试，最多 3 次。
建好后先投一次，把返回结果给我看。\`;
$("copy").onclick=()=>copy($("msg").textContent,$("copy"));
</script></html>`;
  return new Response(html, { headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff", "Referrer-Policy": "no-referrer",
    "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'" } });
}
