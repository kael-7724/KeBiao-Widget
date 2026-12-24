// 空闲教室。参数：mode = "options"（取校区、教学楼列表）或 "query"
// query 参数：campus, building, xnm, xqm, week, weekday, from, to（第几节到第几节）
const m = location.pathname.match(/^(\/[^/]*jwglxt)/);
const base = m ? m[1] : "/jwglxt";
const s = v => (v === null || v === undefined) ? "" : String(v).trim();
try {
  if (mode === "options") {
    const r = await fetch(base + "/cdjy/cdjy_cxKxcdlb.html?gnmkdm=N2155&layout=default", { credentials: "same-origin" });
    const d = new DOMParser().parseFromString(await r.text(), "text/html");
    const list = id => { const a = []; d.querySelectorAll("#" + id + " option").forEach(o => { if (o.value) a.push({ id: o.value, name: s(o.textContent) }); }); return a; };
    const campuses = list("xqh_id"), buildings = list("lh");
    if (!campuses.length) return JSON.stringify({ ok: false });
    return JSON.stringify({ ok: true, campuses: campuses, buildings: buildings });
  }
  let jcd = 0;
  for (let i = from; i <= to; i++) jcd += Math.pow(2, i - 1);
  const body = { fwzt: "cx", xqh_id: campus, xnm: xnm, xqm: xqm, cdlb_id: "", cdejlb_id: "", qszws: "", jszws: "", cdmc: "", lh: building,
    jyfs: "0", cdjylx: "", zcd: String(Math.pow(2, week - 1)), xqj: String(weekday), jcd: String(jcd),
    "_search": "false", nd: String(Date.now()), "queryModel.showCount": "3000", "queryModel.currentPage": "1",
    "queryModel.sortName": "cdbh", "queryModel.sortOrder": "asc", time: "1" };
  const r = await fetch(base + "/cdjy/cdjy_cxKxcdlb.html?doType=query&gnmkdm=N2155", { method: "POST", credentials: "same-origin",
    headers: { "Content-Type": "application/x-www-form-urlencoded;charset=UTF-8", "X-Requested-With": "XMLHttpRequest" },
    body: new URLSearchParams(body).toString() });
  const j = JSON.parse(await r.text());
  const rooms = [];
  for (const o of (j.items || [])) {
    const seats = parseInt(o.zws, 10) || 0;
    if (seats > 0) rooms.push({ name: s(o.cdmc), seats: seats, kind: s(o.cdlbmc), building: s(o.jxlmc) });
  }
  return JSON.stringify({ ok: true, rooms: rooms });
} catch (e) { return JSON.stringify({ ok: false }); }
