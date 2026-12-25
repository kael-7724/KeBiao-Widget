// 自动登录。mode = "probe"（看是不是登录页）或 "fill"（填好并点登录）
// 参数：mode, host, user, password。只在 https 的主页面、而且域名和保存时一致时才填。
// 有验证码、需要勾协议时只填账号密码，不点登录，留给用户自己完成。
const visible = e => !!e && e.getClientRects().length > 0 && getComputedStyle(e).visibility !== "hidden";
const first = list => { for (const q of list) for (const e of document.querySelectorAll(q)) if (visible(e)) return e; return null; };

function find() {
  // 正方：yhm / mm（mm 平时是 text，点进去才变 password）；广大统一认证：un / pd；其他学校按密码框推断
  const pass = first(["#mm", "#pd", "#password", "input[type=password]"]);
  if (!pass) return null;
  let user = first(["#yhm", "#un", "#username", "#userName", "input[name=username]"]);
  if (!user) {
    for (const e of document.querySelectorAll("input")) {
      if (e === pass) break;
      if (visible(e) && ["text", "tel", "email", "number", ""].includes(e.getAttribute("type") || "")) user = e;
    }
  }
  let button = first(["#dl", "#index_login_btn", "#login_submit", "button[type=submit]", "input[type=submit]"]);
  if (!button) {
    for (const e of document.querySelectorAll("button, a, input[type=button]")) {
      if (visible(e) && /^(登录|登陆|login|signin)$/i.test((e.value || e.textContent || "").replace(/\s+/g, ""))) { button = e; break; }
    }
  }
  return user && button ? { user, pass, button } : null;
}
function needsHuman() {
  for (const e of document.querySelectorAll("input")) {
    if (visible(e) && /yzm|captcha|verif|验证码/i.test([e.id, e.name, e.placeholder].join(" "))) return "这次要填验证码";
  }
  if (first(["#yzmDiv", "[id*=captcha i]", "[class*=captcha i]", "[class*=slider-verify i]"])) return "这次要通过验证";
  const on = document.querySelector("#userPolicyOn"), agree = document.querySelector("#agreePolicy");
  if (on && on.value === "1" && visible(agree) && !agree.checked) return "要先勾选用户协议";
  return "";
}
function tip() {
  const e = first(["#tips", "#errormsg", "#errmsg", "#msg"]);
  return e ? e.textContent.replace(/\s+/g, " ").trim().slice(0, 60) : "";
}
const answer = o => JSON.stringify(o);

if (location.protocol !== "https:" || location.host !== host || window.top !== window) return answer({ form: false, human: "", tip: "" });
let f = find();
if (mode === "probe" || !f) return answer({ form: !!f, human: f ? needsHuman() : "", tip: f ? tip() : "" });

// 正方要先取到加密用的公钥，早了会加密失败、白白浪费一次机会
if (document.querySelector("#mmsfjm") && document.querySelector("#mmsfjm").value !== "0") {
  for (let i = 0; i < 60; i++) {
    let got = false;
    for (const r of performance.getEntriesByType("resource")) if (r.name.indexOf("login_getPublicKey") >= 0 && r.responseEnd > 0) got = true;
    if (got) break;
    await new Promise(r => setTimeout(r, 100));
  }
  await new Promise(r => setTimeout(r, 250));
  f = find();
  if (!f) return answer({ form: false, human: "", tip: "" });
}
const set = (e, v) => { e.value = v; e.dispatchEvent(new Event("input", { bubbles: true })); e.dispatchEvent(new Event("change", { bubbles: true })); };
if (f.pass.type !== "password") f.pass.type = "password";
set(f.user, user); set(f.pass, password);
const human = needsHuman();
if (!human) f.button.click();
return answer({ form: true, human: human, tip: "" });
