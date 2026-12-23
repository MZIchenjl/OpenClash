"use strict";

const assert = require("assert");
const fs = require("fs");
const path = require("path");

const configModel = fs.readFileSync(path.join(
  __dirname,
  "../luci-app-openclash/luasrc/model/cbi/openclash/config.lua"
), "utf8");

const switchHandler = configModel.match(/if action == "switch" then([\s\S]*?)elseif action ==/);

assert(switchHandler, "配置管理页面缺少切换处理函数");

const body = switchHandler[1];
const saveAt = body.indexOf('fs.save_config_selection(uci, "/etc/openclash/config/" .. e[t].name, "1")');
const errorAt = body.indexOf('if not saved then return self:add_error');
const restartAt = body.indexOf('SYS.call("/etc/init.d/openclash restart');

assert(saveAt >= 0, "切换配置时应同时保存配置路径和启用状态");
assert(errorAt > saveAt, "校验或保存失败时应提前返回");
assert(restartAt > errorAt, "成功切换配置后应重启 OpenClash");

console.log("config_switch_tests: ok");
