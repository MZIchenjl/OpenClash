# Efan x365 / OpenClash 端到端验收

## 2026-12-23 新域名与 LuCI 复验

在 OpenWrt 25.12.5（`rockchip/armv8`、`aarch64_generic`）ARM64 Docker 容器内验证。镜像基于 0.47.156 APK，覆盖当前工作树的 `0.48.025-x365-v1`，使用 Ruby 3.4.13 和 `alpha-gce165c78-x365-v1`。验收内核与提交 `6cddff92` 的源码树一致。本轮覆盖 LuCI、OpenClash 和 Mihomo 的运行流程，实机和 SDK 发行包安装未测。

| 验证步骤 | 结果 |
|---|---|
| 通过 LuCI 登录并获取服务 | `api.efanapp.com` 上的 `POST /v1/login` 和 `GET /v1/app?flag=wassvpn` 均返回 HTTP 200。真实账号 1 个服务、121 个可见 x365 节点 |
| 分别加载单服务和汇总配置 | 两份配置都通过 `mihomo -t`，首条规则均为 `DOMAIN,api.efanapp.com,DIRECT`。OpenClash 切换并加载后各有 121 个 x365 节点 |
| 选择节点和收发流量 | 抽测第 1、61、121 个节点，HTTP 和 HTTPS 均返回 204。两份配置均通过 SOCKS5 的同一 UDP 关联连续收到两次 DNS 回包 |
| 运行中更新和重建容器 | 开启路由器自身代理时刷新成功。保留卷重建容器后恢复登录，账号缓存和原始 YAML 的哈希一致 |
| 自动更新 | 页面选择每天 04:00 并应用，确认 crontab 条目，手动执行该任务后记录成功 |
| 账号交互 | 回车登录、密码显示切换、阻止重复刷新、取消退出和确认退出均通过。浏览器检查覆盖桌面、320–390 px 手机宽度和深色主题 |
| 缓存和退出 | 账号 JSON、两份 YAML 权限为 `0600`，登录密码未落盘。退出后账号缓存为 0，两份 YAML 哈希一致，代理仍返回 204。结束后删除专用测试卷 |

按 [Docker 构建步骤](../docker/openwrt-arm64/README.md) 启动容器并运行 `./smoke-test.sh`，9 项检查全部通过。用 LuCI 的“Efan 账号”和“配置管理”复验上表。以下检查从 OpenClash 仓库根目录运行，多服务部分失败、401/403、超时、并发退出和备份损坏由本地测试模拟。

```sh
ruby tests/test_openclash_efan.rb
node tests/test_efan_luci_ui.js
node tests/test_config_switch.js
sh tests/test_manual_update_only.sh
sh tests/test_package_upgrade.sh
go -C mihomo test -race -mod=readonly -tags with_gvisor \
  ./transport/x365 ./component/tls ./adapter/outbound ./adapter ./constant
```

## 2026-08-11 历史验收

以下记录对应 0.47.152。当前版本的凭据传递和路由方式见 [Efan 登录与配置流程](efanapp-flow.md)。

### 被测对象

- OpenWrt：24.10.8，`armsr/armv8`，`aarch64_generic`，Docker 原生 ARM64。
- OpenClash：0.47.152 加本仓库 Efan 多 service 实现；最终验收包 `luci-app-openclash_0.47.152-x365_all.ipk` 的 SHA-256 为 `b614bd4b200fd80099bbaf577a552e9755c50ce6ef7a14c411b884a17d4bb920`。
- Mihomo：`4fb29e24`，Linux ARM64，`type: x365`；最终无调试二进制 SHA-256 为 `547797af67ef145db4de9d16a827e986476ffb0e9aa1d15536438343bd17df43`。
- OpenClash 测试容器：完整 LuCI、dnsmasq-full、firewall4、Ruby 3.3 及 OpenClash 运行依赖；不是仅运行转换脚本的最小容器。

x86_64 也完成了 OpenWrt 24.10.8、完整 OpenClash IPK 和修改后 Mihomo 的安装/启动检查；x86 核心 SHA-256 为 `90e82d31e399f46b43f5d6316b391d84a94beed5f5a3b90c1f4cd902558eef14`。ARM Mac 上的 Docker/QEMU x86 模拟环境中，OpenWrt 的 Ruby 3.3 在执行 `ruby -v` 时即发生解释器级段错误，因此真实登录功能验收改在原生 ARM64 容器完成。该限制不发生在 ARM64 容器。

### 真实账号验收结果

| 项目 | 结果 | 证据摘要 |
|---|---|---|
| LuCI 登录端点 | 通过 | HTTP 200，`application/json`，`session_state=logged_in` |
| 路由器记住账号 | 通过 | 后端不传 email 的 `status` 可从路由器缓存发现账号 |
| 全 service 拉取 | 通过 | 测试账号当前返回 1 个 service；1/1 更新成功 |
| 多 service 逻辑 | 通过 | 单元测试模拟 2 个 service，验证分别使用各自 token、分别写文件并合并 |
| 节点转换 | 通过 | 当前 service 转换出 110 个节点，类型全部为 `x365` |
| 单 service YAML | 通过 | 110 个代理、1 个 select、1 个 url-test，目标 Mihomo 校验成功 |
| all YAML | 通过 | 110 个代理、`Efan Services` + service select + url-test，目标 Mihomo 校验成功 |
| 缓存权限 | 通过 | 账号 JSON 与全部 YAML 均为 0600；敏感临时目录为 0700 |
| 密码不缓存 | 通过 | 账号 JSON 无 password key；登录临时文件数为 0 |
| Mihomo 原生代理 | 通过 | 抽测第 1/56/110 个节点，HTTPS 均返回 204 |
| 真实 UDP 回包 | 通过 | DNS（两个目标）、NTP、STUN 均收到并校验有效回包；同一 association 连续 5 包通过 |
| 多节点 UDP | 通过并记录差异 | 分散抽测 5 个节点，4 个通过；1 个在 Mihomo 和官方 core 下均不支持 UDP，但 TCP 均正常 |
| 官方 core 对照 | 通过 | `global` 模式明确绑定节点，DNS/NTP 回包成功，排除规则直连；失败节点的 UDP/TCP 结果与 Mihomo 一致 |
| 分组与节点选择 | 通过 | REST PUT 切换 service 内具体节点均返回 204，`now` 与选择值一致 |
| 完整 OpenClash 启动 | 通过 | 六阶段启动完成，日志为 `OpenClash Start Successful` |
| OpenClash 管理代理 | 通过 | 使用 OpenClash 生成的入口/认证，经 7890 访问 HTTPS 返回 204 |
| 运行中刷新 | 通过 | OpenClash 开启路由器自身代理时仍为 1/1 更新成功，随后代理继续返回 204 |
| 最终 IPK 回装 | 通过 | 强制回装后账号缓存、2 份原始 YAML 和 x365 核心均保留；缓存 token 刷新及目标 Mihomo 校验成功 |
| 重启持久化 | 通过 | 账号/原始 YAML SHA-256 精确一致；状态恢复为已登录；rc.d 自动启动后代理返回 204 |
| 页面状态机 | 通过 | 未登录/登录中/已登录/刷新中/失效/错误的 DOM 状态测试通过；LuCI 状态端点为 JSON |
| 退出清理 | 通过 | LuCI 返回 `logged_out`；账号 JSON 为 0，2 份 YAML 哈希不变，已加载代理继续返回 204 |

### OpenClash 实际运行配置

OpenClash 读取 `efan-${user}-all.yaml` 后生成自己的活动配置。脱敏后的结构验证结果：

- HTTP 7890、SOCKS 7891、redir 7892、mixed 7893、tproxy 7895。
- DNS 监听 7874；REST 控制器监听 9090。
- 110 个代理全部保留 `type: x365` 及 `host`、`path`、`sni`、`transport`、`client-fingerprint`、`reality-opts`、`udp` 字段。
- 3 个组：`Efan Services`、service select、service url-test。
- API host 的精确 DIRECT 规则位于 `MATCH,Efan Services` 之前。
- OpenClash 增加的 dashboard secret 和本地 HTTP/SOCKS authentication 由 OpenClash 自己持久化，不写入 Efan 账号缓存。

### 运行时发现并修复的问题

1. OpenWrt 24.10 的 LuCI ucode bridge 不接受旧式数值 `chmod` 参数。改为字符串 `"0700"`/`"0600"` 后，登录端点由 HTTP 500 恢复为 JSON。
2. OpenWrt Ruby 3.3 在读取空 curl stderr 文件时可能返回 nil。读取结果显式 `to_s` 后，不再误报 network_error。
3. 路由器自身代理会递归接管 API 控制请求。curl 子进程改用 OpenClash 防火墙明确预留的 GID 65534 旁路，并在配置首条加入 API host DIRECT 规则；OpenClash 运行中刷新已通过。
4. OpenClash 会生成自己的本地代理认证。代理验收从 UCI 内部读取该值，不在命令输出、文档或 Git 中暴露。
5. OpenClash 的 7890 是 HTTP 端口，SOCKS5 是 7891，mixed 是 7893。UDP 探测必须使用 7891/7893 并携带 OpenClash 本地认证；使用 7890 得到的控制连接超时不是 UDP 协议结果。
6. Mihomo 创建 UDP PacketConn 后会取消建连 context；x365 stream 必须像 `net.Dialer` 返回的连接一样继续存活。真实服务端还可能等到首个数据报才返回 HTTP 状态，因此响应检查移动到第一次读取。
7. 官方 `x_padding` 不是任意 padding：参数名、100–999 长度以及全 `X` 内容均从官方构造函数和运行时全局模板确认。

### UDP 状态

真实 UDP 服务端回包已经完整确认：

- 官方 core 使用 `global` 模式和明确节点，两个 DNS 目标及 NTP 均回包，TCP 同时为 204。
- 最终无调试 Mihomo 核心经 OpenClash 正式 SOCKS5 入口（含本地认证）完成 DNS、NTP、STUN；响应长度分别按协议校验。
- 同一 UDP association 连续发送 5 个 DNS 包，5 个响应均成功，证明长度帧读取后仍保持对齐。
- 分散抽取 5 个真实节点时 4 个支持 UDP。剩余 1 个节点在 Mihomo 下 UDP 连续失败、TCP 204；官方 core 对相同节点也是 DNS/NTP 全失败、TCP 成功。因此它被记录为节点能力差异，不作为协议回归失败。

本地 HTTP/2 集成测试还覆盖服务端收到首个 UDP 数据报后才返回 HTTP 状态、Dial context 取消后 stream 继续存活、响应首包、两字节大端长度、截断排空、关闭和最大长度。

### 自动化检查

```text
OpenClash Ruby tests: 10 tests, 55 assertions, 0 failures
LuCI state tests:     efan_luci_ui_tests: ok
Mihomo targeted Go:   transport/x365 (-race + vet), adapter/outbound, adapter, constant, component/tls
```

敏感值只进入 LuCI POST body 和权限 0600 的一次性请求文件；后端在成功或失败后均删除该文件。验收响应只读取状态、数量、类型、权限和 HTTP 状态，不输出 token 或真实节点字段。最终真实注销已经删除容器内账号及 service token 缓存，最后有效 YAML 按设计保留。
