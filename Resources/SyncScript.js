// 在已登录的正方教务页面里执行，一次取回课表、节次、考试、成绩、通知、学业进度。
// 只取显示需要的字段；学号、身份证号等个人信息不取。
// 注意：正方的网页改写了 Array.prototype.filter / some 等方法，这里只用 for 循环、map、forEach；
// App 里也是放在隔离的 content world 执行的。
// 学期代码：3 = 第 1 学期，12 = 第 2 学期
const m = location.pathname.match(/^(\/[^/]*jwglxt)/);
const base = m ? m[1] : "/jwglxt";
const out = { ok: false, errors: [] };

async function raw(url, body) {
  const ctl = new AbortController();
  const timer = setTimeout(() => ctl.abort(), 20000);
  try {
    const r = await fetch(base + url, {
      method: body ? "POST" : "GET", credentials: "same-origin", signal: ctl.signal,
      headers: body ? { "Content-Type": "application/x-www-form-urlencoded;charset=UTF-8", "X-Requested-With": "XMLHttpRequest" } : {},
      body: body ? new URLSearchParams(body).toString() : undefined
    });
    return await r.text();
  } finally { clearTimeout(timer); }
}
async function json(url, body) {
  const t = await raw(url, body);
  const j = JSON.parse(t);
  if (typeof j === "string") throw new Error(j);
  return j;
}
function page(n) {
  return { "_search": "false", "nd": String(Date.now()), "queryModel.showCount": String(n), "queryModel.currentPage": "1",
           "queryModel.sortName": "", "queryModel.sortOrder": "asc", "time": "0" };
}
const s = v => (v === null || v === undefined) ? "" : String(v).trim();
const pick = (o, keys) => { const r = {}; keys.forEach(k => { const v = s(o[k]); if (v) r[k] = v; }); return r; };
async function part(name, f) { try { await f(); } catch (e) { out.errors.push(name); } }

// 学期：按日期算出的当前学期 + 教务系统当前选中的学期 + 下一个学期（有课才保留）
const n = new Date(), mo = n.getMonth() + 1, yr = n.getFullYear();
const cur = mo >= 8 ? [yr, 3] : mo === 1 ? [yr - 1, 3] : [yr - 1, 12];
const nextOf = t => t[1] === 3 ? [t[0], 12] : [t[0] + 1, 3];
const cands = [cur, nextOf(cur)];
await part("学期", async () => {
  const d = new DOMParser().parseFromString(await raw("/kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151&layout=default"), "text/html");
  const sel = id => { const o = d.querySelector("#" + id + " option[selected]"); return o ? +o.value : 0; };
  const t = [sel("xnm"), sel("xqm")];
  let known = !t[0] || !t[1];
  for (const c of cands) if (c[0] === t[0] && c[1] === t[1]) known = true;
  if (!known) cands.push(t);
});

// 课表 + 实践课 + 第 1 周的日期（连课表接口都打不开，就当作没登录）
let campus = "", reached = false;
out.terms = [];
for (const [x, q] of cands) {
  const xnm = String(x), xqm = String(q);
  let kb;
  try {
    kb = await json("/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151", { xnm: xnm, xqm: xqm, kzlx: "ck", xsdm: "" });
    if (!Array.isArray(kb.kbList)) throw new Error("no kbList");
    reached = true;
  } catch (e) { if (!reached) break; out.errors.push(xnm + "-" + xqm + " 课表"); continue; }
  if (!kb.kbList.length && !(kb.sjkList || []).length) continue;
  const T = { xnm: xnm, xqm: xqm, sundayFirst: s(kb.qsxqj) === "7" };
  T.kbList = kb.kbList.map(o => pick(o, ["kcmc", "xm", "cdmc", "xqmc", "xqj", "jcs", "jc", "zcd", "xf", "khfsmc", "kcxz", "kcxszc", "zxs"]));
  T.sjkList = (kb.sjkList || []).map(o => pick(o, ["kcmc", "jsxm", "qsjsz", "xf"]));
  if (!campus && kb.kbList.length) campus = s(kb.kbList[0].xqh_id);
  await part("周次", async () => {
    const r = await json("/kbcx/xskbcxMobile_cxXsKb.html?gnmkdm=N2154", { xnm: xnm, xqm: xqm, zs: "1", kblx: "1", doType: "app", xh: "" });
    for (const d of (r.rqazcList || [])) if (s(d.xqj) === "1") T.week1Monday = s(d.rq);
    if (!T.week1Monday) throw new Error("no date");
  });
  out.terms.push(T);
}
if (!reached) return JSON.stringify({ ok: false, errors: ["没有登录，或者学校的地址不一样"] });
out.ok = true;
const curX = { xnm: String(cur[0]), xqm: String(cur[1]) };

await Promise.all([
  // 节次时间
  part("节次时间", async () => {
    const r = await json("/kbcx/xskbcx_cxRjc.html?gnmkdm=N2151", Object.assign({ xqh_id: campus || "1" }, curX));
    out.periods = r.map(o => pick(o, ["jcmc", "qssj", "jssj"]));
  }),
  // 考试：标准接口没有数据时，再试学校自定义的「【学生】考试信息查询」
  part("考试", async () => {
    out.exams = [];
    const keys = ["kcmc", "sjbh", "kssj", "ksdd", "cdmc", "ksxq", "cdxqmc", "ksmc", "jsxx", "zwh", "ksfs"];
    let custom = null;   // 学校自定义查询页的地址，只找一次
    const terms = out.terms.length ? out.terms : [curX];
    for (const t of terms) {
      const q = Object.assign({ xnm: t.xnm, xqm: t.xqm }, page(100));
      let items = [];
      try { items = (await json("/kwgl/kscx_cxXsksxxIndex.html?doType=query&gnmkdm=N358105",
        Object.assign({ ksmcdmb_id: "", kch: "", kc: "", ksrq: "" }, q))).items || []; } catch (e) {}
      if (!items.length) {
        if (custom === null) {
          custom = "";
          const menu = await raw("/xtgl/index_initMenu.html");
          const hit = menu.match(/clickMenu\('(\w+)','(\/design\/viewFunc[^']*)','[^']*考试信息[^']*'/);
          if (hit) {
            const html = await raw(hit[2] + "?gnmkdm=" + hit[1] + "&layout=default");
            const g = html.match(/func_widget_guid['"]?\s*[:=]\s*['"]?([0-9A-Fa-f]{32})/);
            if (g) custom = "/design/funcData_cxFuncDataList.html?func_widget_guid=" + g[1] + "&gnmkdm=" + hit[1];
          }
        }
        if (custom) items = (await json(custom, q)).items || [];
      }
      out.exams.push(...items.map(o => pick(o, keys)));
    }
  }),
  // 成绩（全部学期）
  part("成绩", async () => {
    const r = await json("/cjcx/cjcx_cxXsgrcj.html?doType=query&gnmkdm=N305005", Object.assign({ xnm: "", xqm: "" }, page(500)));
    out.grades = (r.items || []).map(o => pick(o, ["kcmc", "xnmmc", "xqmmc", "xf", "cj", "bfzcj", "jd", "kcxzmc", "kclbmc", "ksxz", "khfsmc"]));
  }),
  // 停课 / 调课 / 补课通知
  part("通知", async () => {
    const r = await json("/xtgl/index_cxDbsy.html?doType=query", Object.assign({ flag: "1" }, page(60)));
    out.notices = (r.items || []).map(o => pick(o, ["cjsj", "xxnr"]));
  }),
  // 学业进度（学校自己算的 GPA 和门数）
  part("学业进度", async () => {
    const d = new DOMParser().parseFromString(await raw("/xsxy/xsxyqk_cxXsxyqkIndex.html?gnmkdm=N105515&layout=default"), "text/html");
    d.querySelectorAll("script,style").forEach(e => e.remove());
    const t = d.body.textContent.replace(/\s+/g, " ");
    const num = re => { const x = t.match(re); return x ? x[1] : ""; };
    const p = { gpa: num(/GPA[）)]?\s*[：:]\s*([\d.]+)/), total: num(/计划总课程\s*(\d+)\s*门/), passed: num(/计划总课程\s*\d+\s*门\s*通过\s*(\d+)\s*门/),
                failed: num(/计划总课程.*?未通过\s*(\d+)\s*门/), left: num(/未修\s*(\d+)\s*门/), taking: num(/在读\s*(\d+)\s*门/) };
    if (!p.gpa && !p.total) throw new Error("empty");
    out.progress = p;
  })
]);
return JSON.stringify(out);
