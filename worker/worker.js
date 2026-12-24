// 课表 AI 收件箱：截图 → DeepSeek 识别日程 → 存成「待确认」→ 课表 App 拉取确认
//
// 绑定 / 变量（在 Cloudflare 后台设置）：
//   KV 命名空间绑定：INBOX
//   密钥：DEEPSEEK_API_KEY   DeepSeek 的 API Key
//   密钥：ACCESS_TOKEN       自己定的口令，快捷指令和 App 都要带上
//   变量（可选）：DEEPSEEK_MODEL，默认 deepseek-flash
//
// 接口（都要带 Authorization: Bearer <ACCESS_TOKEN>，或 ?token=<ACCESS_TOKEN>）：
//   POST /ingest          body 直接是图片（快捷指令「获取 URL 内容」→ 请求体选「文件」）
//                         也可以是 JSON {image: base64, text?: "补充说明"} 或纯文本
//                         返回一段给人看的文字（快捷指令拿来发通知）
//   GET  /inbox           待确认列表 JSON
//   POST /inbox/:id/done  确认或忽略后删除
//   POST /context         App 上传当前课表（课程名、节次时间），让识别更准

//
// /relay/… 是另一个功能（文稿中转站），见 relay.js

import { relay, RelayStore } from "./relay.js";
export { RelayStore };

const TZ = "Asia/Shanghai";

export default {
  async fetch(req, env) {
    const url = new URL(req.url);
    // 文稿中转站用自己的密钥，不走下面课表的口令
    if (url.pathname === "/relay" || url.pathname.startsWith("/relay/")) return relay(req, env, url);
    const cors = {
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Headers": "Authorization, Content-Type",
      "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    };
    if (req.method === "OPTIONS") return new Response(null, { headers: cors });
    if (url.pathname === "/" || url.pathname === "/health") {
      return text("课表收件箱在线 ✓", 200, cors);
    }

    const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "") || url.searchParams.get("token");
    if (!env.ACCESS_TOKEN || token !== env.ACCESS_TOKEN) return text("口令不对", 401, cors);

    try {
      if (url.pathname === "/ingest" && req.method === "POST") return await ingest(req, env, url, cors);
      if (url.pathname === "/inbox" && req.method === "GET") return await inbox(env, cors);
      const m = url.pathname.match(/^\/inbox\/([\w-]+)\/done$/);
      if (m && req.method === "POST") {
        await env.INBOX.delete("item:" + m[1]);
        return json({ ok: true }, 200, cors);
      }
      if (url.pathname === "/context" && req.method === "POST") {
        const body = await req.text();
        await env.INBOX.put("context", body.slice(0, 60000));
        return json({ ok: true }, 200, cors);
      }
      return text("没有这个接口", 404, cors);
    } catch (e) {
      return text("出错了：" + (e && e.message ? e.message : String(e)), 500, cors);
    }
  },
};

// ---------- 收截图 → 识别 ----------

async function ingest(req, env, url, cors) {
  const type = req.headers.get("Content-Type") || "";
  let imageB64 = null, mime = "image/jpeg", extra = url.searchParams.get("text") || "";

  if (type.includes("application/json")) {
    const j = await req.json();
    if (j.image) { imageB64 = String(j.image).replace(/^data:[^,]+,/, ""); mime = j.mime || mime; }
    if (j.text) extra = j.text;
  } else if (type.startsWith("text/")) {
    extra = await req.text();
  } else {
    const buf = await req.arrayBuffer();
    if (buf.byteLength > 0) {
      imageB64 = toBase64(buf);
      mime = type.startsWith("image/") ? type.split(";")[0] : sniffMime(buf);
    }
  }
  if (!imageB64 && !extra) return text("没有收到图片或文字", 400, cors);

  const context = (await env.INBOX.get("context")) || "";
  const result = await askDeepSeek(env, imageB64, mime, extra, context);
  const ops = Array.isArray(result.ops) ? result.ops.filter(o => o && o.op) : [];
  if (!ops.length) return text("这张图里没找到需要安排的日程", 200, cors);

  const id = Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 7);
  const item = { id, created: new Date().toISOString(), note: result.note || "", summary: result.summary || [], ops };
  await env.INBOX.put("item:" + id, JSON.stringify(item), { expirationTtl: 60 * 60 * 24 * 30 });

  const lines = (item.summary.length ? item.summary : ops.map(o => `${o.op} ${o.name || ""} ${o.date || ""}`)).slice(0, 6);
  return text(`识别到 ${ops.length} 条，打开课表确认：\n` + lines.join("\n"), 200, cors);
}

async function inbox(env, cors) {
  const list = await env.INBOX.list({ prefix: "item:" });
  const items = [];
  for (const k of list.keys) {
    const v = await env.INBOX.get(k.name);
    if (v) items.push(JSON.parse(v));
  }
  items.sort((a, b) => a.created.localeCompare(b.created));
  return json({ items }, 200, cors);
}

// ---------- DeepSeek ----------

function today() {
  const f = new Intl.DateTimeFormat("zh-CN", { timeZone: TZ, year: "numeric", month: "2-digit", day: "2-digit", weekday: "long" });
  const p = Object.fromEntries(f.formatToParts(new Date()).map(x => [x.type, x.value]));
  return `${p.year}-${p.month}-${p.day}（${p.weekday}）`;
}

const SYSTEM = (context) => `你是课表助手。用户会发来一张截图（聊天记录、通知、海报、课表、考试安排等）和/或一段文字。
从中找出所有需要写进日程的事项，转换成课表 App 的操作，输出 JSON。

今天是 ${today()}，时区 ${TZ}。「明天」「下周三」等相对日期按今天推算；没写年份按最近的将来补全。

只输出一个 JSON 对象：
{"note":"一句话概括这张图","summary":["给人看的中文说明，每条一行"],"ops":[...]}

先判断每个事项属于「课表」还是「日程」：
- 课表：上课性质的内容——学校课程、考研班/培训班的课、补课、考试（包括期末考、考研相关考试）。
- 日程：其余所有事——活动、讲座、会议、班会、社团、比赛、面试、聚会，以及只有截止时间的事（交作业、报名、缴费、提交材料），还有提醒类事项。

ops 里每一项是下面之一（date 一律 "yyyy-MM-dd"，time 一律 "HH:mm-HH:mm"）：
【课表】
- 有具体时间的课（考研班、培训课、补课等）：{"op":"addEvent","name":"…","date":"…","time":"…","location":"…","teacher":"…"}
- 考试：{"op":"addExam","name":"课程名","date":"…","time":"…","location":"…"}
- 学校课程临时停课：{"op":"cancel","date":"…","name":"课程名","start":节次}
- 学校课程临时调课：{"op":"move","date":"原日期","name":"课程名","start":原开始节,"toDate":"新日期","toStart":节,"toEnd":节,"location":"…"}
- 学校课程临时换教室：{"op":"room","date":"…","name":"课程名","location":"…"}
- 学校课程临时加课：{"op":"add","date":"…","name":"课程名","start":节,"end":节,"location":"…"}
【日程】
- 活动 / 会议 / 讲座等：{"op":"addAgenda","name":"…","date":"…","time":"HH:mm-HH:mm 或 HH:mm，全天事项省略","kind":"活动","location":"…","note":"…"}
- 截止类（只有截止时间）：{"op":"addAgenda","name":"…","date":"截止日期","time":"截止时刻 HH:mm，没写就省略","kind":"截止","note":"…"}
- 提醒类：{"op":"addAgenda","name":"…","date":"…","time":"…","kind":"提醒"}
summary 每条开头标明【课表】或【日程】。

规则：
- 涉及学校已有课程（见下方课表）时，name 必须和课表里的课程名一字不差，节次用课表的节次。
- 课表类事项只有结束时间不明时，按常识估计（考试 2 小时），并在 summary 里注明「结束时间为估计」；日程类不知道结束时间就只写开始时间。
- 没有明确日期或时间的事项不要输出（可以在 note 里提一句）。
- 截图里没有需要安排的日程，就输出 {"note":"…","summary":[],"ops":[]}。
- 不要编造截图里没有的信息；地点没写就不填。

${context ? "用户当前课表（课程名、星期、节次、节次时间）：\n" + context : ""}`;

async function askDeepSeek(env, imageB64, mime, extra, context) {
  const content = [];
  if (extra) content.push({ type: "text", text: "补充说明：" + extra });
  if (imageB64) content.push({ type: "image_url", image_url: { url: `data:${mime};base64,${imageB64}` } });
  if (!extra) content.push({ type: "text", text: "请识别这张截图里的日程。" });

  const r = await fetch("https://api.deepseek.com/chat/completions", {
    method: "POST",
    headers: { "Content-Type": "application/json", Authorization: "Bearer " + env.DEEPSEEK_API_KEY },
    body: JSON.stringify({
      model: env.DEEPSEEK_MODEL || "deepseek-flash",
      messages: [{ role: "system", content: SYSTEM(context) }, { role: "user", content }],
      response_format: { type: "json_object" },
      temperature: 0.1,
    }),
  });
  if (!r.ok) throw new Error(`DeepSeek ${r.status}: ${(await r.text()).slice(0, 300)}`);
  const data = await r.json();
  const raw = data.choices?.[0]?.message?.content || "{}";
  try {
    return JSON.parse(raw);
  } catch {
    const m = raw.match(/\{[\s\S]*\}/);
    return m ? JSON.parse(m[0]) : { ops: [] };
  }
}

// ---------- 工具 ----------

function toBase64(buf) {
  const bytes = new Uint8Array(buf);
  let s = "";
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
  return btoa(s);
}

function sniffMime(buf) {
  const b = new Uint8Array(buf.slice(0, 12));
  if (b[0] === 0x89 && b[1] === 0x50) return "image/png";
  if (b[0] === 0xff && b[1] === 0xd8) return "image/jpeg";
  if (b[0] === 0x52 && b[1] === 0x49 && b[8] === 0x57) return "image/webp";
  if (b[4] === 0x66 && b[5] === 0x74 && b[6] === 0x79 && b[7] === 0x70) return "image/heic";
  return "image/jpeg";
}

function text(s, status, headers) {
  return new Response(s, { status, headers: { ...headers, "Content-Type": "text/plain; charset=utf-8" } });
}
function json(o, status, headers) {
  return new Response(JSON.stringify(o), { status, headers: { ...headers, "Content-Type": "application/json; charset=utf-8" } });
}
