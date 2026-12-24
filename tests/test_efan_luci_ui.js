"use strict";

const assert = require("assert");
const fs = require("fs");
const path = require("path");
const vm = require("vm");

const templatePath = path.join(
  __dirname,
  "../luci-app-openclash/luasrc/view/openclash/efan_login.htm"
);
const template = fs.readFileSync(templatePath, "utf8");
const packageMakefile = fs.readFileSync(path.join(
  __dirname,
  "../luci-app-openclash/Makefile"
), "utf8");
const settings = fs.readFileSync(path.join(
  __dirname,
  "../luci-app-openclash/luasrc/model/cbi/openclash/settings.lua"
), "utf8");
const watchdog = fs.readFileSync(path.join(
  __dirname,
  "../luci-app-openclash/root/usr/share/openclash/openclash_watchdog.sh"
), "utf8");
const initScript = fs.readFileSync(path.join(
  __dirname,
  "../luci-app-openclash/root/etc/init.d/openclash"
), "utf8");
const updater = fs.readFileSync(path.join(
  __dirname,
  "../luci-app-openclash/root/usr/share/openclash/openclash_efan_update.sh"
), "utf8");
const chinesePo = fs.readFileSync(path.join(
  __dirname,
  "../luci-app-openclash/po/zh-cn/openclash.zh-cn.po"
), "utf8");

assert(settings.includes('Flag, "efan_auto_update"'), "Efan auto-update switch is missing");
assert(packageMakefile.includes('+ruby-gems +ruby-base64'), "Efan runtime must load packaged Ruby gems");
assert(settings.includes('ListValue, "efan_update_week_time"'), "Efan weekly schedule is missing");
assert(settings.includes('ListValue, "efan_update_day_time"'), "Efan daily hour is missing");
assert(settings.includes('DummyValue, "_efan_last_update"'), "Efan last-update display is missing");
assert(!settings.includes('"efan_update_interval"'), "legacy minute interval is still visible");
assert(initScript.includes('add_config_cron "efan_auto_update" "efan_update_day_time" "efan_update_week_time" "/usr/share/openclash/openclash_efan_update.sh" 3 1'), "Efan cron must default to Monday at 03:00");
assert(updater.includes('job_start') && updater.includes('job_lock "$LOCK_FILE" -n') && updater.includes('job_done "$restart"'), "Efan must participate in coordinated restarts");
assert(!watchdog.includes('EFAN_UPDATE_INT'), "watchdog still contains the legacy minute scheduler");
assert(updater.includes('refresh-all'), "Efan updater does not refresh remembered accounts");
assert(updater.includes('efan_last_update_time'), "Efan updater does not save its last successful update");
assert(updater.includes('efan_last_update_status'), "Efan updater does not save its last status");
assert(chinesePo.includes('msgid "Efan Account"\nmsgstr "Efan 账号"'), "Efan tab has no Chinese translation");
assert(chinesePo.includes('msgid "Refresh all services"\nmsgstr "更新全部服务"'), "Efan refresh button has no Chinese translation");
assert(chinesePo.includes('msgid "Last Automatic Update"\nmsgstr "上次自动更新"'), "Efan last-update label has no Chinese translation");
assert(template.includes('id="efan-login-button"'), "Efan login button missing");
assert(template.includes('translate_js?f=efan_login'), "Efan script not loaded");
const scriptPath = path.join(__dirname, "../luci-app-openclash/root/www/luci-static/resources/openclash/js/efan_login.js");
const script = fs.readFileSync(scriptPath, "utf8")
  .replace(/<%=url\(.*?"efan_(\w+)"\)%>/g, "/$1")
  .replace(/<%:([\s\S]*?)%>/g, "$1");

class Element {
  constructor(tagName) {
    this.tagName = tagName;
    this.dataset = {};
    this.children = [];
    this.value = "";
    this.validity = { valid: true };
    this.textContent = "";
  }

  addEventListener(event, callback) { this[event] = callback; }
  setAttribute(key, value) { this[key] = value; }
  appendChild(item) { this.children.push(item); }
  replaceChildren() { this.children = []; }
  insertRow() {
    const row = new Element();
    this.appendChild(row);
    return row;
  }
  insertCell() { return this.insertRow(); }
  querySelector() { return new Element(); }
  focus() { this.focused = true; }
}

const elements = Object.fromEntries(Array.from(template.matchAll(/id="(efan-[\w-]+)"/g), m => [m[1], new Element()]));
const field = name => elements["efan-" + name];
const body = new Element();
field("services").tBodies = [body];
field("password").type = "password";
const requests = [];
let confirmed = false;
const context = {
  document: {
    getElementById: id => elements[id],
    createElement: tag => new Element(tag)
  },
  setTimeout, clearTimeout, URLSearchParams, AbortController,
  ocConfirm: async () => confirmed,
  ocSetBtnBusy: (btn, busy) => { btn.disabled = busy; },
  fetch: (url, options) => new Promise(resolve => requests.push({ url, options, resolve }))
};

async function respond(action, data, status = 200) {
  const request = requests.shift();
  assert(request, "missing request for " + action);
  assert.equal(request.url, "/" + action);
  assert.equal(request.options.method, "POST");
  request.resolve({ ok: status === 200, status, json: async () => data });
  await new Promise(resolve => setImmediate(resolve));
}

const plan = {
  created_at: 1734500000, expired_at: 1800000000, fetched_at: 1750000000,
  total_bytes: 8 * 1024 ** 3, used_bytes: 32 * 1024 ** 2, remaining_bytes: 8 * 1024 ** 3 - 32 * 1024 ** 2
};
const loggedIn = {
  status: "ok", session_state: "logged_in", email: "remembered@example.test", fetch_state: "ready",
  ready_count: 1, all_config_exists: true, all_config: "/etc/openclash/config/efan-test-all.yaml",
  services: [{ id: 7, name: "Test service", account_status: "Active", status: "updated", nodes: 3,
    next_due_date: "2030-01-01T00:00:00Z", plan, config: "/etc/openclash/config/efan-test-7.yaml" }]
};

function textOf(element) {
  return [element.textContent, ...element.children.map(textOf)].join(" ");
}

function findTag(element, tagName) {
  if (element.tagName === tagName) return element;
  for (const child of element.children) {
    const match = findTag(child, tagName);
    if (match) return match;
  }
}

async function test() {
  vm.runInNewContext(script, context, { filename: scriptPath });
  assert.equal(requests[0].options.body.get("email"), "");
  await respond("status", null, 403);
  assert.equal(field("retry").hidden, false);
  assert.match(field("message").textContent, /LuCI session expired/);
  field("retry").click();
  await respond("status", { status: "ok", session_state: "logged_in" });
  assert.equal(field("retry").hidden, false);
  assert.match(field("message").textContent, /invalid response/);
  field("retry").click();
  await respond("status", loggedIn);
  assert.equal(field("account-email").textContent, loggedIn.email);
  assert(field("login").hidden && !field("actions").hidden);
  assert.equal(body.children.length, 3);
  assert.equal(body.children[0].children[3].textContent, "efan-test-7.yaml");
  const details = body.children[1];
  assert.equal(details.children[0].colSpan, 4);
  assert.match(textOf(details), /Service created .*2024/);
  assert.match(textOf(details), /Expires .*2027/);
  assert.match(textOf(details), /Remaining traffic +7.97 GiB/);
  assert.match(textOf(details), /Total traffic 8 GiB/);
  assert.match(textOf(details), /Used this cycle 32 MiB/);
  assert.match(textOf(details), /Updated at .*2025/);
  const bar = findTag(details, "progress");
  assert(bar);
  assert.equal(bar.max, plan.total_bytes);
  assert.equal(bar.value, plan.remaining_bytes);
  assert.doesNotMatch(textOf(body.children[2]), /traffic/);

  field("refresh-button").click();
  field("refresh-button").click();
  assert.equal(requests.length, 1);
  assert(field("refresh-button").disabled && field("logout-button").disabled);
  assert.equal(requests[0].options.body.get("email"), loggedIn.email);
  await respond("refresh", { status: "error", error: "network_error" });
  assert(!field("refresh-button").disabled && !field("actions").hidden);
  assert.equal(body.children.length, 3);
  assert.match(textOf(body.children[1]), /7.97 GiB/);
  field("refresh-button").click();
  await respond("refresh", { ...loggedIn, fetch_state: "partial", failed_count: 1,
    services: [{ ...loggedIn.services[0], plan: { ...plan, remaining_bytes: 0, used_bytes: plan.total_bytes } },
      { id: 8, name: "Other", status: "error", error: "http_503", next_due_date: "2031-06-01T12:00:00+08:00" }] });
  assert.match(textOf(body.children[1]), /Remaining traffic +0 B/);
  assert.match(body.children[2].children[2].textContent, /503/);
  assert.match(textOf(body.children[3]), /Service created — Expires .*2031/);
  assert.match(textOf(body.children[3]), /Refresh all services to see traffic usage/);
  assert(!findTag(body.children[3], "progress"));
  field("refresh-button").click();
  await respond("refresh", { status: "error", session_state: "expired", error: "service_auth_invalid" });
  assert.equal(field("account-state").dataset.state, "expired");
  assert(!field("login").hidden && field("actions").hidden);
  assert.equal(field("email").value, loggedIn.email);
  field("login-button").click();
  assert(field("password").focused && !requests.length);
  field("password").value = "sample+&=";
  field("show-password").click();
  assert.equal(field("password").type, "text");
  let prevented = false;
  field("login").keydown({ key: "Enter", target: { tagName: "INPUT" }, preventDefault: () => { prevented = true; } });
  assert(prevented && field("login-button").disabled);
  assert.equal(requests[0].options.body.get("password"), "sample+&=");
  assert.equal(field("password").value, "");
  assert.equal(field("password").type, "password");
  await respond("login", loggedIn);
  await field("logout-button").click();
  assert.equal(requests.length, 0);
  confirmed = true;
  await field("logout-button").click();
  await respond("logout", { status: "ok", session_state: "logged_out" });
  assert(!field("login").hidden && field("actions").hidden);
  assert(field("services-wrap").hidden && !field("email").value);
  console.log("efan_luci_ui_tests: ok");
}

test().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
